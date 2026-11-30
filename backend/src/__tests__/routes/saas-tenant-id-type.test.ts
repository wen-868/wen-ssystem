/**
 * MS-TOTAL-SAAS-TENANT-ID-TYPE-01 · saas 真实链主键类型契约测试（路由级）
 *
 * 端点：`PUT /api/saas/tenants/:id`（真实路由 saas-tenant.routes.ts 的 `PUT /:id`）
 *   → 真实控制器 controllers/saas/tenant.controller.ts::updateTenant
 *   → 真实 service services/saas/tenant.service.ts::updateTenant
 *   → 真实统一审计入口 recordTenantToggleAudit
 * 仅 mock 数据库底座与审计底座（不 mock 控制器/service，确保走真实链路）。
 *
 * 判据（对应卡面 §三）：
 *  ① 非数字 id（`default` / `F1-TENANT-0001` / UUID）⇒ 不再 500，按 200 返回；
 *     且 SQL 参数里是**原字符串**，绝不是 NaN；
 *  ② 数字 id 同样 200（不因去掉强转而回退）；
 *  ③ 不存在 id ⇒ 404（业务语义不变）；
 *  ④ 启停审计 operator/traceId 完整且与响应同值，禁止落 0/空；
 *  ⑤ 严格模式：status 落 TINYINT 数值，不写字符串（1366 根因）。
 */
import { vi, describe, it, beforeEach, expect } from "vitest";
import express from "express";
import request from "supertest";

const dbMocks = vi.hoisted(() => ({
  query: vi.fn(),
  queryOne: vi.fn(),
}));

const auditMocks = vi.hoisted(() => ({
  recordTenantToggleAudit: vi.fn(),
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

// 只替换审计底座（真实审计入口 recordTenantToggleAudit 仍走真身，验证其入参）
vi.mock("../../services/admin/platform-audit-log.service", () => ({
  insertPlatformAuditLog: vi.fn(async () => 1),
  listAuditLogs: vi.fn(),
  getAuditLogById: vi.fn(),
}));

vi.mock("../../services/admin/platform-audit-tenant-toggle.service", async (orig) => {
  const actual = await (orig as () => Promise<Record<string, unknown>>)();
  return {
    ...actual,
    recordTenantToggleAudit: auditMocks.recordTenantToggleAudit,
  };
});

import { saasTenantRouter } from "../../routes/saas-tenant.routes";

const SUPER_USER = { id: 7, username: "super01", realName: "超管01" };

/** t_tenant 预读（SELECT id, tenant_name AS tenantName, status）出队队列 */
let preSelectQueue: Array<Record<string, unknown> | null> = [];
/** t_tenant 回读（SELECT status）出队队列 */
let readBackQueue: Array<Record<string, unknown> | null> = [];
/** getTenantDetail 的出队队列（预读行 + stats） */
let detailQueue: Array<Record<string, unknown> | null> = [];

function buildApp() {
  const app = express();
  app.use(express.json());
  app.use((req: any, _res, next) => {
    req.user = { ...SUPER_USER };
    // supertest 的 IncomingMessage 上 req.ip 是只读 getter，只能重定义描述符
    Object.defineProperty(req, "ip", { value: "127.0.0.1", configurable: true });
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

beforeEach(() => {
  vi.clearAllMocks();
  preSelectQueue = [];
  readBackQueue = [];
  detailQueue = [];

  dbMocks.query.mockResolvedValue({ affectedRows: 1 });
  dbMocks.queryOne.mockImplementation(async (sql: string) => {
    const s = String(sql);
    if (s.includes("tenant_name AS tenantName")) {
      return preSelectQueue.shift() ?? null;
    }
    if (s.includes("SELECT status FROM t_tenant")) {
      return readBackQueue.shift() ?? null;
    }
    if (s.includes("tenant_code AS tenantCode")) {
      return detailQueue.shift() ?? null;
    }
    if (s.includes("totalUsers")) {
      return { totalUsers: 0, totalStores: 0, totalProducts: 0, totalMembers: 0, recentOrders: 0 };
    }
    return null;
  });
});

const NON_NUMERIC_IDS = ["default", "F1-TENANT-0001", "0f8fad5b-d9cb-469f-a165-70867728950e"];

describe("PUT /api/saas/tenants/:id · 主键类型（VARCHAR(36)）", () => {
  it("① 非数字 id 不再 500：真实链返回 200，且 SQL 参数为原字符串", async () => {
    for (const id of NON_NUMERIC_IDS) {
      vi.clearAllMocks();
      preSelectQueue = [{ id, tenantName: "存量租户", status: 1 }];
      readBackQueue = [{ status: 0 }];
      detailQueue = [{ id, tenantCode: "T001", companyName: "存量租户", status: "DISABLED" }];

      const res = await request(app)
        .put(`/api/saas/tenants/${encodeURIComponent(id)}`)
        .send({ status: "DISABLED" });

      expect(res.status).toBe(200);
      expect(res.body.code).toBe("0");

      // 预读参数是原字符串（NaN 会触发严格模式 Truncated incorrect DOUBLE value）
      const preParams = dbMocks.queryOne.mock.calls[0][1] as unknown[];
      expect(preParams).toEqual([id]);
      expect(preParams[0]).not.toBe(NaN);

      // UPDATE 的 WHERE 参数同样是原字符串
      const updateCall = (dbMocks.query.mock.calls as Array<[string, unknown[]]>)
        .find(([sql]) => String(sql).startsWith("UPDATE t_tenant SET"));
      expect(updateCall).toBeDefined();
      const updateParams = updateCall![1];
      expect(updateParams[updateParams.length - 1]).toBe(id);
    }
  });

  it("② 数字 id 仍 200（去掉强转不造成回退）", async () => {
    preSelectQueue = [{ id: "1", tenantName: "数字主键租户", status: 1 }];
    readBackQueue = [{ status: 0 }];
    detailQueue = [{ id: "1", tenantCode: "T002", companyName: "数字主键租户", status: "DISABLED" }];

    const res = await request(app).put("/api/saas/tenants/1").send({ status: "DISABLED" });
    expect(res.status).toBe(200);
    expect((dbMocks.queryOne.mock.calls[0][1] as unknown[])[0]).toBe("1");
  });

  it("③ 不存在 id ⇒ 404（业务语义不变）", async () => {
    preSelectQueue = [null];
    const res = await request(app)
      .put("/api/saas/tenants/no-such-tenant")
      .send({ status: "DISABLED" });
    expect(res.status).toBe(404);
  });

  it("④ 启停审计 operator/traceId 完整，且 traceId 与响应同值", async () => {
    preSelectQueue = [{ id: "F1-TENANT-0001", tenantName: "存量租户", status: 1 }];
    readBackQueue = [{ status: 0 }];
    detailQueue = [{ id: "F1-TENANT-0001", status: "DISABLED" }];

    const res = await request(app)
      .put("/api/saas/tenants/F1-TENANT-0001")
      .set("x-platform-source", "ui")
      .send({ status: "DISABLED" });

    expect(res.status).toBe(200);
    expect(auditMocks.recordTenantToggleAudit).toHaveBeenCalledTimes(1);

    const audit = auditMocks.recordTenantToggleAudit.mock.calls[0][0] as Record<string, any>;
    expect(audit).toMatchObject({
      operatorId: 7,
      operatorName: "super01",
      targetTenantId: "F1-TENANT-0001",
      fromStatus: "ACTIVE",
      toStatus: "DISABLED",
      result: "SUCCESS",
      source: "ui",
    });
    // 禁止落 0/空操作者
    expect(audit.operatorId).not.toBe(0);
    expect(audit.operatorName).not.toBe("");
    // 四方一致：响应 traceId === 审计行 traceId
    expect(audit.traceId).toBeTruthy();
    expect(res.body.traceId).toBe(audit.traceId);
  });

  it("⑤ 严格模式：status 落 TINYINT 数值，不写 'DISABLED' 字符串", async () => {
    preSelectQueue = [{ id: "default", tenantName: "默认租户", status: 1 }];
    readBackQueue = [{ status: 0 }];
    detailQueue = [{ id: "default", status: "DISABLED" }];

    await request(app).put("/api/saas/tenants/default").send({ status: "DISABLED" });

    const updateCall = (dbMocks.query.mock.calls as Array<[string, unknown[]]>)
      .find(([sql]) => String(sql).startsWith("UPDATE t_tenant SET"));
    expect(updateCall).toBeDefined();
    const [sql, params] = updateCall!;
    expect(sql).toContain("status = ?");
    // 写入值必须是数字 0（TINYINT），不是字符串
    expect(params[0]).toBe(0);
    expect(sql).not.toContain("'DISABLED'");
  });
});
