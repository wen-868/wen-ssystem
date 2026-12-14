import { query, queryOne, transaction } from "../../shared/db";

import { randomUUID } from "node:crypto";
import { makeBizNo } from "../../shared/id";
// S3-150 口径对齐：t_tenant.status 是 TINYINT（1/0），对外唯一口径为字符串 —— 读写统一走映射
import { toTenantStatus, toTenantStatusValue } from "../platform-tenant.service";
import { syncApprovedLibraryProductsToTenant } from "./library-copy.service";

// ==================== 类型定义 ====================

/** 租户口径行 */
interface TenantRow {
  id: number;
  tenantCode: string;
  companyName: string;
  companyShortName: string | null;
  contactPerson: string;
  contactMobile: string;
  contactEmail: string | null;
  province: string | null;
  city: string | null;
  district: string | null;
  address: string | null;
  businessLicense: string | null;
  legalPerson: string | null;
  industry: string | null;
  companyScale: string | null;
  source: string;
  status: string;
  suspendReason: string | null;
  suspendedAt: string | Date | null;
  expireAt: string | Date | null;
  remark: string | null;
  createdAt: string | Date;
  updatedAt: string | Date;
}

/** 租户简要行（更新后返回） */
interface TenantBriefRow {
  id: number;
  tenantCode: string;
  companyName: string;
  contactPerson: string;
  contactMobile: string;
  status: string;
  updatedAt: string | Date;
}

/** 租户状态行 */
interface TenantStatusRow {
  id: number;
  tenantCode: string;
  companyName: string;
  status: string;
  suspendReason: string | null;
  suspendedAt: string | Date | null;
}

/** 租户ID行（存在性校验） */
interface TenantIdRow {
  id: number;
}

/** 租户ID+状态行（状态变更校验） */
interface TenantIdStatusRow {
  id: number;
  status: string;
}

/** 租户模块权限行 */
interface TenantModuleRow {
  moduleCode: string;
  moduleName: string;
  enabled: number;
  grantedBy: string | null;
  grantedAt: string | Date | null;
  expireAt: string | Date | null;
  remark?: string | null;
}

/** 计数 total 行 */
interface CountTotalRow {
  total: number;
}

// ========== 租户列表 ==========
export async function listTenants(params: {
  keyword?: string; status?: string; page: number; pageSize: number;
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
    // S3-150/S3-176 B0：对外字符串口径 ⇒ DB TINYINT。
    // 非法值**必须 400**：原先"不加过滤条件 ⇒ 返回全量"是 fail-open
    // （客户端以为筛了「已停用」，实际拿到全部租户）。
    const statusVal = toTenantStatusValue(status);
    if (statusVal === null) {
      throw Object.assign(new Error("非法的租户状态筛选值"), { statusCode: 400 });
    }
    conditions.push("t.status = ?");
    queryParams.push(statusVal);
  }

  const where = conditions.length > 0 ? `WHERE ${conditions.join(" AND ")}` : "";

  const records = await query<TenantRow>(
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

  const totalRow = await queryOne<CountTotalRow>(
    `SELECT COUNT(*) AS total FROM t_tenant t ${where}`,
    queryParams
  );

  return {
    total: Number(totalRow?.total ?? 0),
    page,
    pageSize,
    records: records.map((r) => ({ ...r, status: toTenantStatus(r.status) }))
  };
}

// ========== 租户详情 ==========
export async function getTenantDetail(tenantId: number) {
  const record = await queryOne<TenantRow>(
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
    [tenantId]
  );

  if (!record) {
    throw Object.assign(new Error("租户不存在"), { statusCode: 404 });
  }

  const modules = await query<TenantModuleRow>(
    `SELECT module_code AS moduleCode, module_name AS moduleName,
            enabled, granted_by AS grantedBy, granted_at AS grantedAt,
            expire_at AS expireAt
     FROM t_tenant_module_access
     WHERE tenant_id = ?
     ORDER BY module_code`,
    [tenantId]
  );

  // S3-150：出口映射为对外字符串口径
  return { ...record, status: toTenantStatus(record.status), modules };
}

// ========== 创建租户 ==========
export async function createTenant(body: {
  companyName: string; companyShortName?: string;
  contactPerson: string; contactMobile: string; contactEmail?: string;
  province?: string; city?: string; district?: string; address?: string;
  businessLicense?: string; legalPerson?: string; industry?: string;
  companyScale?: string; source: string; remark?: string;
}, userId: number, username: string) {
  const tenantCode = makeBizNo("T");
  // S3-183-F1（收口总清单第 48 项）：t_tenant.id 是 varchar(36) NOT NULL 且**无默认值**，
  // 原 INSERT 不写 id ⇒ MySQL 1364 ⇒ 被 error-handler 映射成 400「缺少必填参数：id」
  // （生产实测 POST /api/platform/tenants-management 400）。口径照主链路
  // services/platform-tenant.service.ts：应用层 randomUUID() 生成主键。
  // 同一处还有第二个 NOT NULL 无默认列 `name`（本机同构库实测：补上 id 后立刻报
  // 400「缺少必填参数：name」）⇒ 必须一并写入；`tenant_name` / `contact_name` 是
  // `name` / `contact_person` 的同义列，平台租户清单（GET /api/platform/tenants）正是读这两列，
  // 主链路也是同写，缺了会建出一个在清单里没有名字/联系人的租户。
  const tenantId = randomUUID();

  await transaction(async (conn) => {
    await conn.execute(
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
        body.source, body.remark || null
      ]
    );

    // 操作日志的 tenant_id 必须写**真实租户主键**：varchar 主键无 AUTO_INCREMENT ⇒ insertId 恒 0，
    // 沿用原写法会把日志写成 tenant_id='0'（脏数据）
    await conn.execute(
      `INSERT INTO t_operation_log (module, action, target_id, target_type, user_id, user_name, detail, tenant_id)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
      ["tenant", "CREATE", tenantCode, "tenant", userId, username,
        `创建租户: ${tenantCode}, 公司: ${body.companyName}`, tenantId]
    );
    await syncApprovedLibraryProductsToTenant(conn, {
      tenantId,
      operatorId: userId,
      operatorName: username,
    });
  });

  return { tenant_code: tenantCode, id: tenantId };
}

// ========== 更新租户 ==========
export async function updateTenant(tenantId: number, body: {
  companyName?: string; companyShortName?: string;
  contactPerson?: string; contactMobile?: string; contactEmail?: string;
  province?: string; city?: string; district?: string; address?: string;
  businessLicense?: string; legalPerson?: string; industry?: string;
  companyScale?: string; remark?: string;
}, userId: number, username: string) {
  const existing = await queryOne<TenantIdRow>(
    "SELECT id FROM t_tenant WHERE id = ?",
    [tenantId]
  );
  if (!existing) {
    throw Object.assign(new Error("租户不存在"), { statusCode: 404 });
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

  if (updates.length > 0) {
    params.push(tenantId);
    await query(
      `UPDATE t_tenant SET ${updates.join(", ")}, updated_at = NOW() WHERE id = ?`,
      params
    );

    await query(
      `INSERT INTO t_operation_log (module, action, target_id, target_type, user_id, user_name, detail, tenant_id)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
      ["tenant", "UPDATE", String(tenantId), "tenant", userId, username,
        `更新租户信息: ${tenantId}`, tenantId]
    );
  }

  const record = await queryOne<TenantBriefRow>(
    `SELECT id, tenant_code AS tenantCode, company_name AS companyName,
            contact_person AS contactPerson, contact_mobile AS contactMobile,
            status, updated_at AS updatedAt
     FROM t_tenant WHERE id = ?`,
    [tenantId]
  );

  return record;
}

// ========== 停用/启用租户 ==========
export async function changeTenantStatus(tenantId: number, body: {
  status: string; reason?: string;
}, userId: number, username: string) {
  const existing = await queryOne<TenantIdStatusRow>(
    "SELECT id, status FROM t_tenant WHERE id = ?",
    [tenantId]
  );
  if (!existing) {
    throw Object.assign(new Error("租户不存在"), { statusCode: 404 });
  }

  // S3-150/S3-176 B0：对外字符串口径 ⇒ DB TINYINT（ACTIVE→1；DISABLED→0，停用原因单独落列）
  const statusValue = toTenantStatusValue(body.status);
  if (statusValue === null) {
    throw Object.assign(new Error("非法的租户状态值"), { statusCode: 400 });
  }

  const updates: string[] = ["status = ?", "updated_at = NOW()"];
  const params: unknown[] = [statusValue];

  // S3-176 B0：可写状态统一为 ACTIVE/DISABLED —— 停用原因随 DISABLED 一起记
  //   （沿用原 SUSPENDED 的列语义 suspend_reason / suspended_at，功能不丢）
  if (body.status === "DISABLED") {
    updates.push("suspend_reason = ?", "suspended_at = NOW()");
    params.push(body.reason || null, new Date());
  } else if (body.status === "ACTIVE") {
    updates.push("suspend_reason = NULL", "suspended_at = NULL");
  }

  params.push(tenantId);
  await query(
    `UPDATE t_tenant SET ${updates.join(", ")} WHERE id = ?`,
    params
  );

  await query(
    `INSERT INTO t_operation_log (module, action, target_id, target_type, user_id, user_name, detail, tenant_id)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
    ["tenant", "STATUS_CHANGE", String(tenantId), "tenant", userId, username,
      `租户状态变更: ${existing.status} -> ${body.status}`, tenantId]
  );

  const record = await queryOne<TenantStatusRow>(
    `SELECT id, tenant_code AS tenantCode, company_name AS companyName,
            status, suspend_reason AS suspendReason, suspended_at AS suspendedAt
     FROM t_tenant WHERE id = ?`,
    [tenantId]
  );

  // S3-150：出口映射为对外字符串口径
  return record ? { ...record, status: toTenantStatus(record.status) } : record;
}

// ========== 获取租户模块访问权限 ==========
export async function getTenantModules(tenantId: number) {
  const modules = await query<TenantModuleRow>(
    `SELECT module_code AS moduleCode, module_name AS moduleName,
            enabled, granted_by AS grantedBy, granted_at AS grantedAt,
            expire_at AS expireAt, remark
     FROM t_tenant_module_access
     WHERE tenant_id = ?
     ORDER BY module_code`,
    [tenantId]
  );

  return { total: modules.length, records: modules };
}

// ========== 设置租户模块访问权限 ==========
export async function setTenantModules(tenantId: number, body: {
  modules: Array<{
    moduleCode: string; moduleName: string; enabled: number;
    grantedBy: string; expireAt?: string; remark?: string;
  }>;
}, userId: number, username: string) {
  const existing = await queryOne<TenantIdRow>(
    "SELECT id FROM t_tenant WHERE id = ?",
    [tenantId]
  );
  if (!existing) {
    throw Object.assign(new Error("租户不存在"), { statusCode: 404 });
  }

  await transaction(async (conn) => {
    for (const mod of body.modules) {
      await conn.execute(
        `INSERT INTO t_tenant_module_access (tenant_id, module_code, module_name, enabled, granted_by, expire_at, remark)
         VALUES (?, ?, ?, ?, ?, ?, ?)
         ON DUPLICATE KEY UPDATE
           module_name = VALUES(module_name),
           enabled = VALUES(enabled),
           granted_by = VALUES(granted_by),
           expire_at = VALUES(expire_at),
           remark = VALUES(remark),
           updated_at = NOW()`,
        [tenantId, mod.moduleCode, mod.moduleName, mod.enabled, mod.grantedBy,
          mod.expireAt || null, mod.remark || null]
      );
    }

    await conn.execute(
      `INSERT INTO t_operation_log (module, action, target_id, target_type, user_id, user_name, detail, tenant_id)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
      ["tenant", "MODULE_UPDATE", String(tenantId), "tenant", userId, username,
        `更新租户模块权限: ${tenantId}`, tenantId]
    );
  });

  const modules = await query<TenantModuleRow>(
    `SELECT module_code AS moduleCode, module_name AS moduleName,
            enabled, granted_by AS grantedBy, expire_at AS expireAt
     FROM t_tenant_module_access
     WHERE tenant_id = ?
     ORDER BY module_code`,
    [tenantId]
  );

  return { total: modules.length, records: modules };
}
