/**
 * TOTAL-TENANT-TOGGLE-AUDIT-TRAIL-01-F1 · saas 真实链启停审计契约测试（路由级）
 *
 * 端点：PUT /api/saas/tenants/:id（口径裁定 2026-11-26 点名的真实生产链之二）
 *   真实路由 `saas-tenant.routes.ts` 的 `PUT /:id`
 *   → 真实控制器 `controllers/saas/tenant.controller.ts::updateTenant`
 *   → 真实 service `services/saas/tenant.service.ts::updateTenant`
 *   → 真实统一审计入口 recordTenantToggleAudit（仅 mock shared/db 与审计底座）
 *
 * 判据：
 *  ① 启停写入：status 以 TINYINT 数值落库（严格模式不塞 'ACTIVE'/'DISABLED' 字符串，避免 1366）；
 *  ② 审计行 operator 取 req.user 非 0/空，target/from-to/source/traceId 完整，traceId 与响应一致；
 *  ③ 同状态重复 ⇒ SUCCESS + duplicate=true（不误判 404）；
 *  ④ 纯资料更新（无 status）⇒ 不误记 TENANT_TOGGLE；
 *  ⑤ EXPIRED ⇒ 归一为 DISABLED(0)；
 *  ⑥ 未知租户 ⇒ 404 + FAILED 审计行。
 */
import { vi, describe, it, beforeEach, expect } from "vitest";
import express from "express";
import request from "supertest";

const dbMocks = vi.hoisted(() => ({
  query: vi.fn(),
  queryOne: vi.fn(),
}));

vi.mock("../../shared/db", () => ({
  query: dbMocks.query,
  queryOne: dbMocks.queryOne,
  transaction: vi.fn(),
  connExecute: vi.fn(),
}));

vi.mock("../../shared/logger", () => ({
  default: { error: vi.fn(), warn: vi.fn(), info: vi.fn(), debug: vi.fn() },
}));

vi.mock("../../middleware/auth", () => ({
  requirePlatformAuth: (_req: unknown, _res: unknown, next: () => void) => next(),
  requireAuth: vi.fn(),
  requireAuthWithTenant: [],
  requireRoles: () => (_req: unknown, _res: unknown, next: () => void) => next(),
  signPlatformToken: vi.fn(() => "stub"),
}));

vi.mock("../../middleware/csrf", () => ({
  csrfMiddleware: (_req: unknown, _res: unknown, next: () => void) => next(),
  generateCsrfToken: vi.fn(() => "test-csrf"),
}));

vi.mock("../../services/admin/platform-audit-log.service", () => ({
  insertPlatformAuditLog: vi.fn(async () => 1),
  listAuditLogs: vi.fn(),
  getAuditLogById: vi.fn(),
}));

import { insertPlatformAuditLog } from "../../services/admin/platform-audit-log.service";
import { saasTenantRouter } from "../../routes/saas-tenant.routes";

const SUPER_USER = { id: 7, username: "super01", realName: "超管01" };

/** t_tenant 预读（SELECT id, tenant_name, status）出队队列 */
let preSelectQueue: Array<Record<string, unknown> | null> = [];
/** t_tenant 回读（SELECT status）出队队列 */
let readBackQueue: Array<Record<string, unknown> | null> = [];

function buildApp() {
  const app = express();
  app.use(express.json());
  app.use((req: any, _res, next) => {
    req.user = { ...SUPER_USER };
    next();
  });
  app.use("/api/saas/tenants", saasTenantRouter);
  app.use((err: any, _req: any, res: any, _next: any) => {
    const status = err?.statusCode || 500;
    res.status(status).json({ code: String(status), msg: err?.message || "服务器内部错误" });
  });
  return app;
}

const app = buildApp();

const auditRows = () =>
  (insertPlatformAuditLog as unknown as { mock: { calls: Array<[Record<string, any>]> } }).mock.calls
    .map((c) => c[0])
    .filter((r) => r && r.action === "TENANT_TOGGLE");

beforeEach(() => {
  vi.clearAllMocks();
  preSelectQueue = [];
  readBackQueue = [];
  dbMocks.query.mockResolvedValue({ affectedRows: 1, insertId: 1 });
  dbMocks.queryOne.mockImplementation(async (sql: unknown) => {
    const s = String(sql);
    // 回读仅投影 status（先判，避免被预读条件误吃）
    if (s.includes("SELECT status FROM t_tenant")) return readBackQueue.shift() ?? null;
    // 预读：SELECT id, tenant_name, status FROM t_tenant
    if (s.includes("tenant_name")) return preSelectQueue.shift() ?? null;
    // getTenantDetail 详情投影（tenant_code AS tenantCode）
    if (s.includes("tenant_code AS tenantCode")) {
      return {
        id: 3,
        tenantCode: "T003",
        companyName: "saas租户",
        contactPerson: "张三",
        contactMobile: "13800000000",
        source: "api",
        status: "ACTIVE",
        createdAt: new Date(),
        updatedAt: new Date(),
      };
    }
    // 详情统计聚合
    if (s.includes("totalUsers")) {
      return { totalUsers: 0, totalStores: 0, totalProducts: 0, totalMembers: 0, recentOrders: 0 };
    }
    return null;
  });
});

describe("TOTAL-TENANT-TOGGLE-AUDIT-TRAIL-01-F1 · saas 真实链启停审计", () => {
  it("① 启停以 TINYINT 数值落库（严格模式安全，不塞字符串）", async () => {
    preSelectQueue = [{ id: 3, tenant_name: "saas租户", status: 1 }];
    readBackQueue = [{ status: 0 }];

    const res = await request(app).put("/api/saas/tenants/3").send({ status: "DISABLED" });

    expect(res.status).toBe(200);
    const updateCall = (dbMocks.query.mock.calls as Array<[string, unknown[]]>).find((c) =>
      String(c[0]).includes("UPDATE t_tenant SET")
    );
    expect(updateCall).toBeTruthy();
    // 数值 0，而非字符串 'DISABLED'
    expect(updateCall?.[1]).toContain(0);
    expect(updateCall?.[1]).not.toContain("DISABLED");
  });

  it("② 审计 operator 取 req.user 非 0/空，from/to/source/trace 完整且 traceId 与响应一致", async () => {
    preSelectQueue = [{ id: 3, tenant_name: "saas租户", status: 1 }];
    readBackQueue = [{ status: 0 }];

    const res = await request(app).put("/api/saas/tenants/3").send({ status: "DISABLED" });

    expect(res.status).toBe(200);
    const rows = auditRows();
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({
      adminId: 7,
      adminName: "super01",
      action: "TENANT_TOGGLE",
      targetType: "tenant",
      targetId: "3",
    });
    expect(rows[0].adminId).not.toBe(0);
    expect(String(rows[0].adminName)).not.toBe("");
    expect(rows[0].detail).toMatchObject({
      result: "SUCCESS",
      fromStatus: "ACTIVE",
      toStatus: "DISABLED",
      targetTenantName: "saas租户",
      source: "api",
      traceId: res.body.traceId,
      duplicate: false,
    });
  });

  it("③ 同状态重复 ⇒ SUCCESS + duplicate=true（不误判 404）", async () => {
    preSelectQueue = [{ id: 3, tenant_name: "saas租户", status: 0 }];
    readBackQueue = [{ status: 0 }];

    const res = await request(app).put("/api/saas/tenants/3").send({ status: "DISABLED" });

    expect(res.status).toBe(200);
    const rows = auditRows();
    expect(rows).toHaveLength(1);
    expect(rows[0].detail).toMatchObject({
      result: "SUCCESS",
      fromStatus: "DISABLED",
      toStatus: "DISABLED",
      duplicate: true,
    });
  });

  it("④ 纯资料更新（无 status）⇒ 不误记 TENANT_TOGGLE", async () => {
    preSelectQueue = [{ id: 3, tenant_name: "saas租户", status: 1 }];

    const res = await request(app).put("/api/saas/tenants/3").send({ companyName: "改名公司" });

    expect(res.status).toBe(200);
    expect(auditRows()).toHaveLength(0);
  });

  it("⑤ EXPIRED ⇒ 归一为 DISABLED(0)", async () => {
    preSelectQueue = [{ id: 3, tenant_name: "saas租户", status: 1 }];
    readBackQueue = [{ status: 0 }];

    const res = await request(app).put("/api/saas/tenants/3").send({ status: "EXPIRED" });

    expect(res.status).toBe(200);
    const updateCall = (dbMocks.query.mock.calls as Array<[string, unknown[]]>).find((c) =>
      String(c[0]).includes("UPDATE t_tenant SET")
    );
    expect(updateCall?.[1]).toContain(0);
    expect(auditRows()[0].detail).toMatchObject({ result: "SUCCESS", toStatus: "DISABLED" });
  });

  it("⑥ 未知租户 ⇒ 404 + FAILED 审计行（tenant_not_found）", async () => {
    preSelectQueue = [null];

    const res = await request(app).put("/api/saas/tenants/999").send({ status: "DISABLED" });

    expect(res.status).toBe(404);
    const rows = auditRows();
    expect(rows).toHaveLength(1);
    expect(rows[0].detail).toMatchObject({
      result: "FAILED",
      failReason: "tenant_not_found(404)",
      targetTenantId: "999",
    });
  });
});
