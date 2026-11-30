import { query, queryOne } from "../../shared/db";
import { randomUUID } from "node:crypto";
import { makeBizNo } from "../../shared/id";
import { AppError } from "../../shared/app-error";
import { toTenantStatus, toTenantStatusValue } from "../platform-tenant.service";
// MS-TOTAL-SAAS-TENANT-ID-TYPE-01：启停审计统一入口（与平台面活路径同一真源，
// 不新建表、不新建权限码）
import {
  recordTenantToggleAudit,
  type TenantToggleAuditContext,
} from "../admin/platform-audit-tenant-toggle.service";

export interface Tenant {
  /**
   * MS-TOTAL-SAAS-TENANT-ID-TYPE-01：`t_tenant.id` 是 `VARCHAR(36) PRIMARY KEY`
   * （docs/migrations/029_add_tenant.sql:2），**不是**数字。
   * 原实现声明 `id: number` 并在控制器 `Number(req.params.id)` 强转，
   * 使 `default` / `F1-TENANT-0001` 这类真实存量主键变成 `NaN`，
   * 与 varchar 主键比较时严格模式抛 `Truncated incorrect DOUBLE value` ⇒ HTTP 500。
   * 现统一按字符串传递，与应用层真实主键类型一致。
   */
  id: string;
  tenantCode: string;
  companyName: string;
  companyShortName?: string;
  contactPerson: string;
  contactMobile: string;
  contactEmail?: string;
  province?: string;
  city?: string;
  district?: string;
  address?: string;
  businessLicense?: string;
  legalPerson?: string;
  industry?: string;
  companyScale?: string;
  source: string;
  status: string;
  suspendReason?: string;
  suspendedAt?: Date;
  expireAt?: Date;
  remark?: string;
  createdAt: Date;
  updatedAt: Date;
}

export interface TenantCreateRequest {
  companyName: string;
  companyShortName?: string;
  contactPerson: string;
  contactMobile: string;
  contactEmail?: string;
  province?: string;
  city?: string;
  district?: string;
  address?: string;
  businessLicense?: string;
  legalPerson?: string;
  industry?: string;
  companyScale?: string;
  source?: string;
  remark?: string;
}

export interface TenantUpdateRequest {
  companyName?: string;
  companyShortName?: string;
  contactPerson?: string;
  contactMobile?: string;
  contactEmail?: string;
  province?: string;
  city?: string;
  district?: string;
  address?: string;
  businessLicense?: string;
  legalPerson?: string;
  industry?: string;
  companyScale?: string;
  remark?: string;
  /** MS-TOTAL-SAAS-TENANT-ID-TYPE-01：启停经本真实链写入（严格模式数值归一在服务层完成） */
  status?: "ACTIVE" | "DISABLED" | "EXPIRED";
}

export interface TenantStats {
  totalUsers: number;
  totalStores: number;
  totalProducts: number;
  totalMembers: number;
  recentOrders: number;
}

export interface TenantDetail extends Tenant {
  stats?: TenantStats;
}

export async function listTenants(params: {
  keyword?: string;
  status?: string;
  page: number;
  pageSize: number;
}) {
  const { keyword, status, page, pageSize } = params;
  const conditions: string[] = [];
  const queryParams: unknown[] = [];

  if (keyword) {
    conditions.push("(t.company_name LIKE ? OR t.contact_person LIKE ? OR t.contact_mobile LIKE ?)");
    const kw = `%${String(keyword)}%`;
    queryParams.push(kw, kw, kw);
  }
  if (status) {
    conditions.push("t.status = ?");
    queryParams.push(status);
  }

  const where = conditions.length > 0 ? `WHERE ${conditions.join(" AND ")}` : "";

  const records = await query<Tenant>(
    `SELECT t.id, t.tenant_code AS tenantCode, t.company_name AS companyName,
            t.company_short_name AS companyShortName,
            t.contact_person AS contactPerson, t.contact_mobile AS contactMobile,
            t.contact_email AS contactEmail,
            t.province, t.city, t.district, t.address,
            t.business_license AS businessLicense, t.legal_person AS legalPerson,
            t.industry, t.company_scale AS companyScale,
            t.source, t.status, t.suspend_reason AS suspendReason,
            t.suspended_at AS suspendedAt, t.expire_at AS expireAt,
            t.remark, t.created_at AS createdAt, t.updated_at AS updatedAt
     FROM t_tenant t
     ${where}
     ORDER BY t.created_at DESC
     LIMIT ? OFFSET ?`,
    [...queryParams, pageSize, (page - 1) * pageSize]
  );

  const totalRow = await queryOne<{ total: number }>(
    `SELECT COUNT(*) AS total FROM t_tenant t ${where}`,
    queryParams
  );

  return {
    total: Number(totalRow?.total ?? 0),
    page,
    pageSize,
    records
  };
}

export async function getTenantDetail(id: number | string): Promise<TenantDetail | null> {
  const record = await queryOne<Tenant>(
    `SELECT t.id, t.tenant_code AS tenantCode, t.company_name AS companyName,
            t.company_short_name AS companyShortName,
            t.contact_person AS contactPerson, t.contact_mobile AS contactMobile,
            t.contact_email AS contactEmail,
            t.province, t.city, t.district, t.address,
            t.business_license AS businessLicense, t.legal_person AS legalPerson,
            t.industry, t.company_scale AS companyScale,
            t.source, t.status, t.suspend_reason AS suspendReason,
            t.suspended_at AS suspendedAt, t.expire_at AS expireAt,
            t.remark, t.created_at AS createdAt, t.updated_at AS updatedAt
     FROM t_tenant t
     WHERE t.id = ?`,
    [id]
  );

  if (!record) {
    return null;
  }

  const stats = await queryOne<TenantStats>(
    `SELECT
       COALESCE((SELECT COUNT(*) FROM t_sys_user WHERE tenant_id = ?), 0) AS totalUsers,
       COALESCE((SELECT COUNT(*) FROM t_store WHERE tenant_id = ?), 0) AS totalStores,
       COALESCE((SELECT COUNT(*) FROM t_product_spu WHERE tenant_id = ?), 0) AS totalProducts,
       COALESCE((SELECT COUNT(*) FROM t_member WHERE tenant_id = ?), 0) AS totalMembers,
       COALESCE((SELECT COUNT(*) FROM t_sale_bill WHERE tenant_id = ? AND DATE(created_at) >= DATE_SUB(NOW(), INTERVAL 30 DAY)), 0) AS recentOrders
     `,
    [id, id, id, id, id]
  );

  return { ...record, stats: stats ?? undefined };
}

export async function createTenant(body: TenantCreateRequest): Promise<Tenant> {
  const tenantCode = makeBizNo("T");
  // S3-183-F1（收口总清单第 48 项）：t_tenant.id 是 varchar(36) NOT NULL 且**无默认值**，
  // 原 INSERT 不写 id ⇒ MySQL 1364 ⇒ 被 error-handler 映射成 400「缺少必填参数：id」
  // （生产实测 POST /api/saas/tenants 400）。口径照主链路 services/platform-tenant.service.ts：
  // 应用层 randomUUID() 生成主键。
  // 同一处还有第二个 NOT NULL 无默认列 `name`（本机同构库实测：补上 id 后立刻报
  // 400「缺少必填参数：name」）⇒ 必须一并写入；`tenant_name` / `contact_name` 是
  // `name` / `contact_person` 的同义列，平台租户清单（GET /api/platform/tenants）正是读这两列，
  // 主链路也是同写，缺了会建出一个在清单里没有名字/联系人的租户。
  const tenantId = randomUUID();

  await query(
    `INSERT INTO t_tenant (
      id, tenant_code, name, tenant_name, company_name, company_short_name,
      contact_name, contact_person, contact_mobile, contact_email,
      province, city, district, address,
      business_license, legal_person, industry, company_scale,
      source, status, remark
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?)`,
    [
      tenantId, tenantCode, body.companyName, body.companyName, body.companyName, body.companyShortName || null,
      body.contactPerson, body.contactPerson, body.contactMobile, body.contactEmail || null,
      body.province || null, body.city || null, body.district || null, body.address || null,
      body.businessLicense || null, body.legalPerson || null,
      body.industry || null, body.companyScale || null,
      body.source || "MANUAL", body.remark || null
    ]
  );

  // 按**生成的主键**取回真实落库行：varchar 主键无 AUTO_INCREMENT ⇒ insertId 恒 0，
  // 沿用原写法会取不到行（接口 200 但 data 为 null）
  const newTenant = await getTenantDetail(tenantId);
  return newTenant!;
}

/**
 * 更新租户（真实生产链 `PUT /api/saas/tenants/:id`
 * → controllers/saas/tenant.controller.ts::updateTenant → 本函数）。
 *
 * MS-TOTAL-SAAS-TENANT-ID-TYPE-01（本卡目标）：
 *   · `id` 统一为**字符串**，与 `t_tenant.id VARCHAR(36)` 主键同型 —— 去掉原
 *     `Number(req.params.id)` 强转链路上的类型错配（非数字主键 ⇒ NaN ⇒
 *     严格模式 `Truncated incorrect DOUBLE value` ⇒ 500）。
 *   · `body.status`（ACTIVE/DISABLED/EXPIRED）在**严格模式**下归一为 `t_tenant.status`
 *     数值（TINYINT），禁止关闭 `STRICT_TRANS_TABLES` 绕过 1366；归一走唯一映射点
 *     `toTenantStatusValue`，映射不到 ⇒ 400，不静默落脏值。
 *   · 状态变更（含同状态重复提交）经唯一审计入口 `recordTenantToggleAudit` 落
 *     TENANT_TOGGLE 行，operator 由控制器从 req.user 构造的 `auditCtx` 注入，禁止落 0/空。
 *   · 纯资料更新（无 status）不得误记 TENANT_TOGGLE。
 *   · 审计写失败不阻断业务（统一入口内 catch + 计数）。
 */
export async function updateTenant(
  id: string,
  body: TenantUpdateRequest,
  auditCtx?: TenantToggleAuditContext
): Promise<Tenant | null> {
  const ctx: TenantToggleAuditContext = auditCtx ?? {
    operatorId: 0,
    operatorName: "",
    source: "system",
    traceId: randomUUID(),
  };

  // 留痕前置读：同时取 id/name/status，供 404 判定与审计 from 值
  const existing = await queryOne<{ id: string; tenantName: string | null; status: number | string | null }>(
    "SELECT id, tenant_name AS tenantName, status FROM t_tenant WHERE id = ?",
    [id]
  );
  if (!existing) {
    if (body.status !== undefined) {
      await recordTenantToggleAudit({
        operatorId: ctx.operatorId,
        operatorName: ctx.operatorName,
        targetTenantId: String(id),
        fromStatus: null,
        toStatus: String(body.status),
        result: "FAILED",
        failReason: "tenant_not_found(404)",
        source: ctx.source,
        traceId: ctx.traceId,
        ip: ctx.ip,
      });
    }
    return null;
  }

  const updates: string[] = [];
  const params: unknown[] = [];

  const fieldMap: Record<string, string> = {
    companyName: "company_name",
    companyShortName: "company_short_name",
    contactPerson: "contact_person",
    contactMobile: "contact_mobile",
    contactEmail: "contact_email",
    province: "province",
    city: "city",
    district: "district",
    address: "address",
    businessLicense: "business_license",
    legalPerson: "legal_person",
    industry: "industry",
    companyScale: "company_scale",
    remark: "remark",
  };

  for (const [key, column] of Object.entries(fieldMap)) {
    const value = (body as Record<string, unknown>)[key];
    if (value !== undefined) {
      updates.push(`${column} = ?`);
      params.push(value || null);
    }
  }

  // ── status 启停分支（严格模式数值归一 + 统一审计） ──
  if (body.status !== undefined) {
    // EXPIRED 是"到期停用"的**原因**语义，落到 DISABLED(0)；与 S3-192 唯一可写值域一致
    const normalized = body.status === "EXPIRED" ? "DISABLED" : body.status;
    const statusValue = toTenantStatusValue(normalized);
    if (statusValue === null) {
      await recordTenantToggleAudit({
        operatorId: ctx.operatorId,
        operatorName: ctx.operatorName,
        targetTenantId: String(id),
        targetTenantName: existing.tenantName ?? null,
        fromStatus: toTenantStatus(existing.status),
        toStatus: String(body.status),
        result: "FAILED",
        failReason: "invalid_status(400)",
        source: ctx.source,
        traceId: ctx.traceId,
        ip: ctx.ip,
      });
      throw new AppError("无效的状态值，仅允许 ACTIVE / DISABLED", 400);
    }
    // 严格模式安全：写入 TINYINT 数值，绝不把 'ACTIVE'/'DISABLED' 字符串塞进数值列（1366 根因）
    updates.push("status = ?");
    params.push(statusValue);
  }

  if (updates.length > 0) {
    params.push(id);
    await query(
      `UPDATE t_tenant SET ${updates.join(", ")}, updated_at = NOW() WHERE id = ?`,
      params
    );
  }

  // 仅当请求带 status 才记 TENANT_TOGGLE（纯资料更新不误记）
  if (body.status !== undefined) {
    const fromStatus = toTenantStatus(existing.status);
    // 以库内真实值为准回读，出口口径统一（不凭入参臆断）
    const after = await queryOne<{ status: number | string | null }>(
      "SELECT status FROM t_tenant WHERE id = ?",
      [id]
    );
    const toStatus = after ? toTenantStatus(after.status) : fromStatus;
    await recordTenantToggleAudit({
      operatorId: ctx.operatorId,
      operatorName: ctx.operatorName,
      targetTenantId: String(id),
      targetTenantName: existing.tenantName ?? null,
      fromStatus,
      toStatus,
      result: "SUCCESS",
      // 同状态重复提交：切换前后一致 ⇒ no-op，SUCCESS + duplicate=true（不误判 404）
      duplicate: fromStatus === toStatus,
      source: ctx.source,
      traceId: ctx.traceId,
      ip: ctx.ip,
    });
  }

  return getTenantDetail(id);
}

export async function auditTenant(id: string, body: {
  status: string;
  remark?: string;
}): Promise<Tenant | null> {
  // S3-192（收口总清单第 59 项）：t_tenant.status 的**唯一可写值域 = ACTIVE / DISABLED**。
  //  · 原实现把入参原样写库：SUSPENDED 分支与 else 分支（任意值，如 PENDING）都会落库；
  //    且字符串写进 `t_tenant.status`（TINYINT，见 S3-150 口径）在严格模式报 1366 ⇒ 端点 500。
  //  · 现按凌舟裁定的方案 (b)：非 ACTIVE / DISABLED 的入参**直接 400 拒绝**，不静默改写、不落脏值；
  //    "暂停 / 到期停用"是**原因**不是状态 —— 由既有列 suspend_reason + suspended_at 表达，
  //    status 一律落 DISABLED（库值 0，取自唯一映射点 toTenantStatusValue）。
  const statusValue = toTenantStatusValue(body.status);
  if (statusValue === null) {
    throw new AppError("无效的状态值，仅允许 ACTIVE / DISABLED", 400);
  }

  const existing = await queryOne<{ id: number; status: string }>(
    "SELECT id, status FROM t_tenant WHERE id = ?",
    [id]
  );
  if (!existing) {
    return null;
  }

  const updates: string[] = [];
  const params: unknown[] = [];

  if (statusValue === 0) {
    // DISABLED（原 SUSPENDED 的落库语义：记停用原因与时间）
    updates.push("status = ?", "suspend_reason = ?", "suspended_at = NOW()");
    params.push(statusValue, body.remark || null);
  } else {
    updates.push("status = ?", "suspend_reason = NULL", "suspended_at = NULL");
    params.push(statusValue);
  }

  params.push(id);
  await query(
    `UPDATE t_tenant SET ${updates.join(", ")}, updated_at = NOW() WHERE id = ?`,
    params
  );

  return getTenantDetail(id);
}

export async function toggleTenantStatus(id: string, status: string): Promise<Tenant | null> {
  // S3-192：与 auditTenant 同域同口径 —— 可写值域 ACTIVE / DISABLED，非法直接 400；
  // 且**写入库值**（TINYINT 1/0）。原实现 `[status, id]` 把字符串写进数值列 ⇒ 严格模式 1366 → 500。
  const statusValue = toTenantStatusValue(status);
  if (statusValue === null) {
    throw new AppError("无效的状态值，仅允许 ACTIVE / DISABLED", 400);
  }

  const existing = await queryOne<{ id: number; status: string }>(
    "SELECT id, status FROM t_tenant WHERE id = ?",
    [id]
  );
  if (!existing) {
    return null;
  }

  await query(
    "UPDATE t_tenant SET status = ?, updated_at = NOW() WHERE id = ?",
    [statusValue, id]
  );

  return getTenantDetail(id);
}

interface TenantStatsRow {
  totalTenants: number;
  activeTenants: number;
  suspendedTenants: number;
  expiredTenants: number;
  todayNewTenants: number;
}

export async function getTenantStatistics(): Promise<{
  totalTenants: number;
  activeTenants: number;
  suspendedTenants: number;
  expiredTenants: number;
  todayNewTenants: number;
}> {
  const stats = await queryOne<TenantStatsRow>(
    `SELECT
       COALESCE((SELECT COUNT(*) FROM t_tenant), 0) AS totalTenants,
       COALESCE((SELECT COUNT(*) FROM t_tenant WHERE status = 'ACTIVE'), 0) AS activeTenants,
       COALESCE((SELECT COUNT(*) FROM t_tenant WHERE status = 'SUSPENDED'), 0) AS suspendedTenants,
       COALESCE((SELECT COUNT(*) FROM t_tenant WHERE status = 'EXPIRED'), 0) AS expiredTenants,
       COALESCE((SELECT COUNT(*) FROM t_tenant WHERE DATE(created_at) = CURDATE()), 0) AS todayNewTenants
     `
  );

  return {
    totalTenants: Number(stats?.totalTenants ?? 0),
    activeTenants: Number(stats?.activeTenants ?? 0),
    suspendedTenants: Number(stats?.suspendedTenants ?? 0),
    expiredTenants: Number(stats?.expiredTenants ?? 0),
    todayNewTenants: Number(stats?.todayNewTenants ?? 0),
  };
}
