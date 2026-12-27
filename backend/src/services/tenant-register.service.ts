import { randomUUID } from "node:crypto";
import type { ResultSetHeader, RowDataPacket } from "mysql2";
import type { PoolConnection } from "mysql2/promise";
import { connExecute, connQueryOne, query, queryOne, transaction } from "../shared/db";
import { hashPassword, validatePassword } from "../shared/password";
import { AppError } from "../shared/app-error";
import logger from "../shared/logger";
import { makeBizNo } from "../shared/id";
import { verifySmsCode, isSmsVerifyEnabled, sendSms } from "./sms.service";
import {
  resolveAttributionTarget,
  writeTenantAttribution,
} from "./platform/platform-tenant-attribution.service";
import type {
  AttributionRunner,
  ResolvedAttributionTarget,
} from "./platform/platform-tenant-attribution.service";
import {
  bindTenantAdminToOwnSuperAdmin,
  provisionTenantRbac,
  type SqlRunner,
} from "./platform/tenant-rbac-provision.service";
import { syncApprovedLibraryProductsToTenant } from "./admin/library-copy.service";

export interface TenantRegisterInput {
  // 与前端注册表单字段一致（snake_case）
  company_name: string;
  company_short_name?: string;
  contact_person: string;
  contact_mobile: string;
  contact_email?: string;
  province?: string;
  city?: string;
  district?: string;
  address?: string;
  business_license?: string;
  legal_person?: string;
  industry?: string;
  company_scale?: string;
  admin_username: string;
  admin_password: string;
  admin_real_name: string;
  sms_code?: string;
  /** S3-144 B：注册携带的渠道推广码（可选；NULL=官网自注册，不分配归属） */
  promo_code?: string;
  /** S3-144 B：注册携带的代理商ID（可选；逻辑引用 t_agent.id） */
  agent_id?: number | string;
}

export interface TenantRegisterResult {
  applicationId: number;
  tenantId: string;
  adminUsername: string;
  /** 注册即开通：true 表示账号已写入 t_sys_user，可直接登录 */
  loginReady: boolean;
}

export interface TenantApplication {
  id: number;
  company_name: string;
  contact_person: string;
  contact_mobile: string;
  admin_username: string;
  status: string;
  reject_reason?: string;
  reviewed_at?: string;
  created_at: string;
}

interface IdRow {
  id: number;
}

interface InsertResult {
  insertId: number;
}

interface CountTotalRow {
  total: number;
}

interface TenantApplicationFullRow {
  id: number;
  company_name: string;
  company_short_name: string;
  contact_person: string;
  contact_mobile: string;
  contact_email: string;
  province: string;
  city: string;
  district: string;
  address: string;
  business_license: string;
  legal_person: string;
  industry: string;
  company_scale: string;
  admin_username: string;
  admin_real_name: string;
  status: string;
  reject_reason: string | null;
  reviewed_at: string | null;
  reviewed_by: number | null;
  created_at: string;
}

interface TenantRegisterAppRawRow {
  id: number;
  company_name: string;
  company_short_name: string;
  contact_person: string;
  contact_mobile: string;
  contact_email: string;
  admin_username: string;
  admin_password_hash: string;
  admin_real_name: string;
  status: string;
  /** S3-144：注册申请携带的归因信息（迁移 192 补列） */
  promo_code: string | null;
  agent_id: number | null;
  [key: string]: unknown;
}

/** 开通租户所需的注册资料快照（注册即开通与历史待审申请审批共用） */
interface TenantProvisionSource {
  company_name: string;
  company_short_name: string;
  contact_person: string;
  contact_mobile: string;
  contact_email: string;
  province: string;
  city: string;
  district: string;
  address: string;
  business_license: string;
  legal_person: string;
  industry: string;
  company_scale: string;
  admin_username: string;
  admin_password_hash: string;
  admin_real_name: string;
}

/** 归一为受理的推广码：空白 ⇒ null（NULL=未携带，不写归因）；超长 ⇒ 400（列宽 32） */
function normalizePromoCodeInput(raw: unknown): string | null {
  if (raw === undefined || raw === null) return null;
  const value = String(raw).trim();
  if (!value) return null;
  if (value.length > 32) {
    throw new AppError("推广码格式不正确（最长 32 位）", 400);
  }
  return value;
}

/** 归一为受理的代理商ID：空白 ⇒ null；非正整数 ⇒ 400 */
function normalizeAgentIdInput(raw: unknown): number | null {
  if (raw === undefined || raw === null || String(raw).trim() === "") return null;
  const value = Number(raw);
  if (!Number.isInteger(value) || value <= 0) {
    throw new AppError("代理商ID不合法", 400);
  }
  return value;
}

/**
 * 在调用方事务内完成"开通租户"的全部落库：
 * 租户（启用）→ 归因（如有）→ 管理员账号 → 本租户角色/菜单供给并绑定 SUPER_ADMIN →
 * 租户管理员 → 门店 → 零售/批发价格等级 → 现金/微信/支付宝支付方式。
 *
 * 任一步失败由外层 transaction() 回滚，不留下半成品租户。
 */
async function provisionTenantInTransaction(
  conn: PoolConnection,
  application: TenantProvisionSource,
  reviewerId: number | null,
  attributionTarget: ResolvedAttributionTarget | null
): Promise<{ tenantId: string; tenantCode: string; tenantSource: string }> {
  const tenantId = randomUUID();
  const tenantCode = makeBizNo("T");
  // 租户展示名：t_tenant.name 为 NOT NULL 必填列（2026-09-08 生产实证缺列报错），取简称兜底全称
  // S3-150：t_tenant.tenant_name 是平台租户列表/详情用的展示名（migration 152 新增，可空），
  // 此前审批建租户漏写该列 ⇒ 平台列表名称为空；现与 name 同源写入。
  const displayName = application.company_short_name || application.company_name;
  // 来源列只写既有三取值：带邀请码/代理商 ⇒ INVITATION；官网自注册（未带）⇒ SELF_REGISTER，且不写归因行
  const tenantSource = attributionTarget ? "INVITATION" : "SELF_REGISTER";

  // 1) 创建租户（id 为 UUID，status 为 tinyint：1=启用）
  await connExecute<ResultSetHeader>(
    conn,
    `INSERT INTO t_tenant (
        id, tenant_code, name, tenant_name, company_name, company_short_name,
        contact_person, contact_mobile, contact_email,
        province, city, district, address,
        business_license, legal_person, industry, company_scale,
        source, status, review_status, reviewed_at, reviewed_by
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, 'APPROVED', NOW(), ?)`,
    [
      tenantId, tenantCode, displayName, displayName, application.company_name, application.company_short_name,
      application.contact_person, application.contact_mobile, application.contact_email,
      application.province, application.city, application.district, application.address,
      application.business_license, application.legal_person,
      application.industry, application.company_scale,
      tenantSource, reviewerId
    ]
  );

  // 1.1) S3-144 D：归因行与建租户**同事务**写入（唯一写入口＝platform-tenant-attribution.service）
  if (attributionTarget) {
    const runner: AttributionRunner = {
      queryOne: async (sql, params = []) => {
        const row = await connQueryOne<RowDataPacket>(conn, sql, params);
        return row ? (row as unknown as Record<string, unknown>) : null;
      },
      query: async (sql, params = []) => {
        const [result] = await connExecute<ResultSetHeader>(conn, sql, params);
        return result;
      },
    };
    await writeTenantAttribution({ tenantId, ...attributionTarget }, runner);
  }

  // 2) 创建管理员账号（tenant_id 关联新租户）
  const [userResult] = await connExecute<ResultSetHeader>(
    conn,
    `INSERT INTO t_sys_user (tenant_id, username, password_hash, real_name, mobile, status)
     VALUES (?, ?, ?, ?, ?, 1)`,
    [tenantId, application.admin_username, application.admin_password_hash, application.admin_real_name, application.contact_mobile]
  );
  const userId = userResult.insertId;

  // 3) S3-183（收口总清单第 18 项）：先把 default 的角色/菜单克隆到本租户，再把管理员绑到
  //    **本租户自己的** SUPER_ADMIN 角色行。
  //    改前是"优先当前租户角色，其次 default 全局角色"——新租户此刻在本租户内还没有任何角色行，
  //    于是必然绑到 default 的角色行 ⇒ 跨租户绑定过不了两条按租户匹配的读路径
  //    （auth.service.ts 的 getUserPermissions 用 r.tenant_id = ur.tenant_id、
  //    menu-permission.service.ts 的 getUserMenus 用 r.tenant_id = ?）⇒ permissions=[]、menus=[]，
  //    手机端「功能中心 / 更多功能」整屏空白（真实受害租户 f0cbfe78-…）。
  const rbacRun: SqlRunner = (sql, params) => connExecute<ResultSetHeader>(conn, sql, params);
  await provisionTenantRbac(rbacRun, tenantId);
  await bindTenantAdminToOwnSuperAdmin(rbacRun, tenantId, userId);

  // 4) 记录租户管理员
  await connExecute<ResultSetHeader>(
    conn,
    `INSERT INTO t_tenant_admin (tenant_id, user_id, role, is_primary)
     VALUES (?, ?, 'ADMIN', 1)`,
    [tenantId, userId]
  );

  // 5) 初始化租户默认数据（门店/价格等级/支付方式），保证开通即可使用
  await connExecute<ResultSetHeader>(
    conn,
    `INSERT INTO t_store (
       tenant_id, store_code, name, address, contact, phone,
       delivery_radius, business_status, status,
       fulfillment_delivery_enabled, fulfillment_pickup_enabled
     ) VALUES (?, 'S001', ?, '', ?, ?, 5.00, 'OPEN', 'OPEN', 1, 1)`,
    [tenantId, displayName, application.contact_person, application.contact_mobile]
  );
  await connExecute<ResultSetHeader>(
    conn,
    `INSERT INTO t_price_level (tenant_id, level_code, level_name, discount_rate, min_order_amount, description, sort_order)
     VALUES (?, 'RETAIL', '零售价', 1.0000, 0, '默认零售价格', 1),
            (?, 'WHOLESALE', '批发价', 0.9000, 0, '默认批发价格', 2)`,
    [tenantId, tenantId]
  );
  await connExecute<ResultSetHeader>(
    conn,
    `INSERT INTO t_payment_method (tenant_id, method_name, method_code, status)
     VALUES (?, '现金', 'CASH', 'ACTIVE'),
            (?, '微信支付', 'WECHAT', 'ACTIVE'),
            (?, '支付宝', 'ALIPAY', 'ACTIVE')`,
    [tenantId, tenantId, tenantId]
  );

  // 6) 商品库已审核商品随租户开通一次性落到租户初始态。
  //    客户无需二次录入；对应映射同事务保留，客户后续删除不会触发自动补回。
  const productSync = await syncApprovedLibraryProductsToTenant(conn, {
    tenantId,
    operatorId: reviewerId,
    operatorName: "租户开通初始化",
  });
  logger.info(
    `[租户开通] 默认商品同步 tenantId=${tenantId} total=${productSync.total} ` +
    `created=${productSync.created} skipped=${productSync.skipped}`
  );

  return { tenantId, tenantCode, tenantSource };
}

export async function applyTenantRegister(body: TenantRegisterInput): Promise<TenantRegisterResult> {
  // 兼容 camelCase / snake_case 字段（移动端与总台注册均传 camelCase）
  const anyBody = body as unknown as Record<string, unknown>;
  const companyName = (body.company_name || anyBody.companyName || "") as string;
  const contactMobile = (body.contact_mobile || anyBody.contactMobile) as string;
  const adminUsername = (body.admin_username || anyBody.adminUsername) as string;
  const adminPassword = (body.admin_password || anyBody.adminPassword) as string;
  const contactPerson = (body.contact_person || anyBody.contactPerson || contactMobile || "") as string;
  const adminRealName = (body.admin_real_name || anyBody.adminRealName || contactMobile || "") as string;

  // 公司名称非必填：未填时以手机号兜底，保证可注册
  const finalCompanyName = companyName.trim() || `${contactMobile || "新"}商户`;

  // S3-144 B：邀请码/代理商随注册落库，注册即开通时直接用于归因（无效则 400，不建半成品租户）
  const promoCode = normalizePromoCodeInput(body.promo_code ?? anyBody.promoCode);
  const agentId = normalizeAgentIdInput(body.agent_id ?? anyBody.agentId);

  // 手机短信验证码校验（总台开关开启时必填，防止恶意注册；关闭时无需验证码）
  if (!contactMobile) {
    throw new AppError("联系电话不能为空", 400);
  }
  if (await isSmsVerifyEnabled("default")) {
    if (!body.sms_code) {
      throw new AppError("请输入短信验证码", 400);
    }
    await verifySmsCode(contactMobile, body.sms_code, "TENANT_REGISTER", "default");
  }

  const validation = validatePassword(adminPassword);
  if (!validation.valid) {
    throw new AppError(`密码不符合要求：${validation.errors.join("；")}`, 400);
  }

  const existingCompany = await queryOne<IdRow>(
    "SELECT id FROM t_tenant_register_application WHERE company_name = ?",
    [finalCompanyName]
  );
  if (existingCompany) {
    throw new AppError("该公司名称已提交过注册申请", 400);
  }

  const existingMobile = await queryOne<IdRow>(
    "SELECT id FROM t_tenant_register_application WHERE contact_mobile = ?",
    [contactMobile]
  );
  if (existingMobile) {
    throw new AppError("该手机号已提交过注册申请", 400);
  }

  const existingUsername = await queryOne<IdRow>(
    "SELECT id FROM t_tenant_register_application WHERE admin_username = ?",
    [adminUsername]
  );
  if (existingUsername) {
    throw new AppError("该管理员账号已被使用", 400);
  }

  const userExists = await queryOne<IdRow>(
    "SELECT id FROM t_sys_user WHERE username = ?",
    [adminUsername]
  );
  if (userExists) {
    throw new AppError("该管理员账号已被使用", 400);
  }

  // 归因目标在事务前解析：邀请码不存在/已停用 ⇒ 400，不创建任何租户数据
  const attributionTarget = await resolveAttributionTarget({ promoCode, agentId });

  const passwordHash = await hashPassword(adminPassword);

  const companyShortName = (body.company_short_name || anyBody.companyShortName || "") as string;
  const contactEmail = (body.contact_email || anyBody.contactEmail || "") as string;
  const province = (body.province || "") as string;
  const city = (body.city || "") as string;
  const district = (body.district || "") as string;
  const address = (body.address || "") as string;
  const businessLicense = (body.business_license || "") as string;
  const legalPerson = (body.legal_person || anyBody.legalPerson || "") as string;
  const industry = (body.industry || "") as string;
  const companyScale = (body.company_scale || anyBody.companyScale || "") as string;

  let applicationId = 0;
  let tenantId = "";
  let tenantSource = "SELF_REGISTER";

  // 注册即开通：申请记录、租户、管理员、角色/菜单、门店、价格等级、支付方式、初始商品
  // 全部在**同一事务**提交；任一步失败整体回滚，不留下"半成品租户"。
  await transaction(async (conn) => {
    const provision = await provisionTenantInTransaction(
      conn,
      {
        company_name: finalCompanyName,
        company_short_name: companyShortName,
        contact_person: contactPerson,
        contact_mobile: contactMobile,
        contact_email: contactEmail,
        province,
        city,
        district,
        address,
        business_license: businessLicense,
        legal_person: legalPerson,
        industry,
        company_scale: companyScale,
        admin_username: adminUsername,
        admin_password_hash: passwordHash,
        admin_real_name: adminRealName,
      },
      null,
      attributionTarget
    );
    tenantId = provision.tenantId;
    tenantSource = provision.tenantSource;

    // 申请记录保留（供平台审批列表后续管理/审计），注册即开通 ⇒ 状态直接为 APPROVED
    const [applicationResult] = await connExecute<ResultSetHeader>(
      conn,
      `INSERT INTO t_tenant_register_application (
        company_name, company_short_name, contact_person, contact_mobile, contact_email,
        province, city, district, address, business_license, legal_person,
        industry, company_scale, admin_username, admin_password_hash, admin_real_name,
        promo_code, agent_id, status, reviewed_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'APPROVED', NOW())`,
      [
        // 列顺序 = company_name, company_short_name, contact_person, contact_mobile, contact_email
        finalCompanyName, companyShortName, contactPerson, contactMobile, contactEmail,
        province, city, district, address, businessLicense, legalPerson,
        industry, companyScale, adminUsername, passwordHash, adminRealName,
        promoCode, agentId,
      ]
    );
    applicationId = applicationResult.insertId;
  });

  logger.info(
    `[租户注册] 注册即开通 applicationId=${applicationId} tenantId=${tenantId} ` +
    `companyName=${finalCompanyName} adminUsername=${adminUsername} ` +
    `source=${tenantSource} promoCode=${promoCode ?? "-"} agentId=${agentId ?? "-"}`
  );

  return {
    applicationId,
    tenantId,
    adminUsername,
    loginReady: true,
  };
}

export async function approveTenantApplication(applicationId: number, reviewerId: number): Promise<{ tenantId: string; applicationId: number }> {
  const application = await queryOne<TenantRegisterAppRawRow>(
    `SELECT * FROM t_tenant_register_application WHERE id = ? AND status = 'PENDING'`,
    [applicationId]
  );

  if (!application) {
    throw new AppError("申请不存在或已处理", 404);
  }

  // S3-144 B/C：先解析归因目标（越早失败越好）——邀请码不存在/已停用 ⇒ 400，不建"没有归因的半成品租户"
  const attributionTarget = await resolveAttributionTarget({
    promoCode: application.promo_code ?? null,
    agentId: application.agent_id ?? null,
  });

  let tenantId = "";
  let tenantSource = "";
  await transaction(async (conn) => {
    const provision = await provisionTenantInTransaction(
      conn,
      {
        company_name: String(application.company_name),
        company_short_name: String(application.company_short_name),
        contact_person: String(application.contact_person),
        contact_mobile: String(application.contact_mobile),
        contact_email: String(application.contact_email),
        province: String(application.province),
        city: String(application.city),
        district: String(application.district),
        address: String(application.address),
        business_license: String(application.business_license),
        legal_person: String(application.legal_person),
        industry: String(application.industry),
        company_scale: String(application.company_scale),
        admin_username: String(application.admin_username),
        admin_password_hash: String(application.admin_password_hash),
        admin_real_name: String(application.admin_real_name),
      },
      reviewerId,
      attributionTarget
    );
    tenantId = provision.tenantId;
    tenantSource = provision.tenantSource;

    // 更新申请状态（保留历史待审申请的平台审批入口）
    await connExecute<ResultSetHeader>(
      conn,
      `UPDATE t_tenant_register_application SET status = 'APPROVED', reviewed_at = NOW(), reviewed_by = ? WHERE id = ?`,
      [reviewerId, applicationId]
    );
  });

  logger.info(
    `[租户注册审核] 申请通过 applicationId=${applicationId} tenantId=${tenantId} ` +
    `source=${tenantSource} attribution=${attributionTarget ? attributionTarget.attributionType : "none"}`
  );

  // 审核结果短信通知（短信开关关闭/未配置时不阻塞审核，静默跳过）
  try {
    if (await isSmsVerifyEnabled("default")) {
      await sendSms({
        mobile: application.contact_mobile,
        templateCode: await getRegisterResultTemplateCode("default"),
        templateParam: { companyName: application.company_name, status: "审核通过" },
        tenantId: "default",
      });
      logger.info(`[租户注册审核] 已发送通过通知 mobile=${application.contact_mobile}`);
    }
  } catch (e: any) {
    logger.warn(`[租户注册审核] 短信通知发送失败（不影响审核结果）：${e?.message || e}`);
  }

  return { tenantId, applicationId };
}

/** 获取注册结果通知模板（用途 TENANT_REGISTER_RESULT） */
async function getRegisterResultTemplateCode(tenantId: string): Promise<string> {
  const row = await queryOne<{ code: string }>(
    `SELECT code FROM t_sms_template
     WHERE tenant_id = ? AND purpose = 'TENANT_REGISTER_RESULT' AND status = 'ENABLED'
     ORDER BY id DESC LIMIT 1`,
    [tenantId]
  );
  if (!row?.code) {
    throw new AppError(`短信模板未配置（用途：TENANT_REGISTER_RESULT）`, 500);
  }
  return row.code;
}

export async function rejectTenantApplication(applicationId: number, reviewerId: number, rejectReason: string): Promise<{ applicationId: number }> {
  const application = await queryOne<IdRow>(
    `SELECT id FROM t_tenant_register_application WHERE id = ? AND status = 'PENDING'`,
    [applicationId]
  );

  if (!application) {
    throw new AppError("申请不存在或已处理", 404);
  }

  await query(
    `UPDATE t_tenant_register_application SET status = 'REJECTED', reject_reason = ?, reviewed_at = NOW(), reviewed_by = ? WHERE id = ?`,
    [rejectReason, reviewerId, applicationId]
  );

  logger.info(`[租户注册审核] 申请驳回 applicationId=${applicationId} reason=${rejectReason}`);

  return { applicationId };
}

export async function listTenantApplications(params: {
  status?: string;
  page?: number;
  pageSize?: number;
}): Promise<{ items: TenantApplication[]; total: number; page: number; pageSize: number }> {
  const { status, page = 1, pageSize = 20 } = params;
  const offset = (page - 1) * pageSize;
  const conditions: string[] = [];
  const values: unknown[] = [];

  if (status) {
    conditions.push("status = ?");
    values.push(status);
  }

  const where = conditions.length > 0 ? `WHERE ${conditions.join(" AND ")}` : "";

  const [totalResult, rows] = await Promise.all([
    queryOne<CountTotalRow>(`SELECT COUNT(*) AS total FROM t_tenant_register_application ${where}`, values),
    query<TenantApplication>(
      `SELECT id, company_name, contact_person, contact_mobile, admin_username,
              status, reject_reason, reviewed_at, created_at
       FROM t_tenant_register_application ${where}
       ORDER BY id DESC LIMIT ? OFFSET ?`,
      [...values, pageSize, offset]
    )
  ]);

  return {
    items: rows as TenantApplication[],
    total: Number(totalResult?.total || 0),
    page,
    pageSize
  };
}

export async function getTenantApplication(applicationId: number): Promise<TenantApplication | null> {
  const row = await queryOne<TenantApplicationFullRow>(
    `SELECT id, company_name, company_short_name, contact_person, contact_mobile,
            contact_email, province, city, district, address,
            business_license, legal_person, industry, company_scale, admin_username,
            admin_real_name, status, reject_reason, reviewed_at, reviewed_by, created_at
     FROM t_tenant_register_application WHERE id = ?`,
    [applicationId]
  );
  return row ? (row as unknown as TenantApplication) : null;
}
