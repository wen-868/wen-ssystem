import { z } from "zod";
import { v4 as uuid } from "uuid";
import { asyncHandler } from "../../middleware/async-handler";
import { ok, fail } from "../../shared/response";
import * as tenantService from "../../services/saas/tenant.service";
// MS-TOTAL-SAAS-TENANT-ID-TYPE-01：来源归一与平台面活路径/中央守卫同一真源
import { normalizeTenantToggleSource } from "../../services/admin/platform-audit-tenant-toggle.service";

/**
 * MS-TOTAL-SAAS-TENANT-ID-TYPE-01：路由参数 `:id` 的**唯一取值口径**。
 *
 * `t_tenant.id` 是 `VARCHAR(36) PRIMARY KEY`（docs/migrations/029_add_tenant.sql:2），
 * 真实存量值形如 `default` / `F1-TENANT-0001` / UUID —— 全部是字符串。
 * 原实现 `Number(req.params.id)` 把它们变成 `NaN`，与 varchar 主键比较时
 * 严格模式抛 `Truncated incorrect DOUBLE value` ⇒ HTTP 500。
 * 故此处一律按字符串原样传递，不再做任何数值强转。
 */
function tenantIdParam(req: { params: Record<string, string | undefined> }): string {
  return String(req.params.id ?? "");
}

export const listTenants = asyncHandler(async (req, res) => {
  const { keyword, status, page = 1, pageSize = 20 } = req.query;
  const result = await tenantService.listTenants({
    keyword: keyword as string | undefined,
    status: status as string | undefined,
    page: Number(page),
    pageSize: Number(pageSize),
  });
  res.json(ok(result));
});

export const getTenantDetail = asyncHandler(async (req, res) => {
  const tenantId = tenantIdParam(req as any);
  const result = await tenantService.getTenantDetail(tenantId);
  if (!result) {
    res.status(404).json(fail("租户不存在", "404"));
    return;
  }
  res.json(ok(result));
});

export const createTenant = asyncHandler(async (req, res) => {
  const body = z.object({
    companyName: z.string().min(1).max(200),
    companyShortName: z.string().max(100).optional(),
    contactPerson: z.string().min(1).max(50),
    contactMobile: z.string().regex(/^1[3-9]\d{9}$/),
    contactEmail: z.string().email().optional(),
    province: z.string().max(50).optional(),
    city: z.string().max(50).optional(),
    district: z.string().max(50).optional(),
    address: z.string().max(500).optional(),
    businessLicense: z.string().max(100).optional(),
    legalPerson: z.string().max(50).optional(),
    industry: z.string().max(50).optional(),
    companyScale: z.string().max(50).optional(),
    source: z.string().max(50).optional(),
    remark: z.string().max(500).optional(),
  }).parse(req.body);

  const result = await tenantService.createTenant(body);
  res.json(ok(result));
});

/**
 * 更新租户（真实生产链 `PUT /api/saas/tenants/:id`）
 *
 * MS-TOTAL-SAAS-TENANT-ID-TYPE-01：`id` 按字符串原样下传（`t_tenant.id VARCHAR(36)`），
 * 不再 `Number()` 强转；非数字主键（`default` / `F1-TENANT-0001`）因此不再 500。
 * 启停（body.status）的操作者上下文在此从 req 构造并下传 service：
 *   · operator：req.user（id/username/realName）；
 *   · source：x-platform-source 头 / body.source 归一（缺省 api）；
 *   · traceId：控制器生成并覆盖到响应体，保证「响应 ↔ 审计行」同值；
 *   · ip：req.ip。
 */
export const updateTenant = asyncHandler(async (req, res) => {
  const tenantId = tenantIdParam(req as any);
  const body = z.object({
    companyName: z.string().min(1).max(200).optional(),
    companyShortName: z.string().max(100).optional(),
    contactPerson: z.string().min(1).max(50).optional(),
    contactMobile: z.string().regex(/^1[3-9]\d{9}$/).optional(),
    contactEmail: z.string().email().optional(),
    province: z.string().max(50).optional(),
    city: z.string().max(50).optional(),
    district: z.string().max(50).optional(),
    address: z.string().max(500).optional(),
    businessLicense: z.string().max(100).optional(),
    legalPerson: z.string().max(50).optional(),
    industry: z.string().max(50).optional(),
    companyScale: z.string().max(50).optional(),
    remark: z.string().max(500).optional(),
    // 启停经本真实链写入（严格模式数值归一在 service 层）
    status: z.enum(["ACTIVE", "DISABLED", "EXPIRED"]).optional(),
  }).parse(req.body);

  const traceId = uuid();
  const result = await tenantService.updateTenant(tenantId, body, {
    operatorId: (req as any).user?.id ?? 0,
    operatorName: String((req as any).user?.username ?? (req as any).user?.realName ?? ""),
    source: normalizeTenantToggleSource(req as any),
    traceId,
    ip: typeof req.ip === "string" ? req.ip : null,
  });
  if (!result) {
    res.status(404).json({ ...fail("租户不存在", "404"), traceId });
    return;
  }
  res.json({ ...ok(result), traceId });
});

export const auditTenant = asyncHandler(async (req, res) => {
  const tenantId = tenantIdParam(req as any);
  // S3-192（收口总清单第 59 项）：入参值域收敛到**唯一可写值域** ACTIVE / DISABLED。
  // 原枚举含 SUSPENDED、EXPIRED、PENDING —— 这正是 G2 门禁（guard-tenant-status）头部记录的
  // 根因形态「controller 的 Zod 枚举另有一套」；且服务层已按方案 (b) 对越界值 400，
  // 若这里仍放行，会出现"校验通过但服务层 400"的自相矛盾，同时 DISABLED 反被拦在门外。
  const body = z.object({
    status: z.enum(["ACTIVE", "DISABLED"]),
    remark: z.string().max(500).optional(),
  }).parse(req.body);

  const result = await tenantService.auditTenant(tenantId, body);
  if (!result) {
    res.status(404).json(fail("租户不存在", "404"));
    return;
  }
  res.json(ok(result));
});

export const toggleTenantStatus = asyncHandler(async (req, res) => {
  const tenantId = tenantIdParam(req as any);
  // S3-192：同上，启停入参只允许 ACTIVE / DISABLED（与 platform/tenant.controller.ts:62 强校验一致）
  const body = z.object({
    status: z.enum(["ACTIVE", "DISABLED"]),
  }).parse(req.body);

  const result = await tenantService.toggleTenantStatus(tenantId, body.status);
  if (!result) {
    res.status(404).json(fail("租户不存在", "404"));
    return;
  }
  res.json(ok(result));
});

export const getTenantStatistics = asyncHandler(async (req, res) => {
  const result = await tenantService.getTenantStatistics();
  res.json(ok(result));
});
