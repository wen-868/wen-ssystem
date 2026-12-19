/**
 * MS-TOTAL-SALE-FULFILLMENT-RBAC-WIRING-01 · 销售单履约 5 个写端点路由级 RBAC 与配送员身份绑定测试
 *
 * 覆盖：
 *  a) 静态：5 个写端点的注册行分别带 requirePermission(权限码) 或 requireAssignedDeliveryOrPermission(配送码)；
 *  b) 守卫：guard-rbac-wiring --strict EXIT 0，5 条不在未登记缺口，身份绑定形态被识别；
 *  c) 角色矩阵/持有者集合：仓库/拣货码覆盖 WAREHOUSE_STAFF / STORE_OPERATOR / STORE_ADMIN / STORE_MANAGER + 租户级 *；
 *     调度/配送码覆盖 STORE_MANAGER / STORE_ADMIN + 租户级 *，不授予 SALES_STAFF / READONLY 等；
 *  d) 路由运行时：未登录 401、无权限 403、合法角色 200；start/complete 被指派配送员本人 200，
 *     非指派 403、跨门店 403、跨租户 404、调度角色 200；身份查询异常 500（失败关闭）。
 */
import { describe, it, expect, vi, beforeEach } from "vitest";
import request from "supertest";
import express from "express";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { spawnSync } from "node:child_process";
import { fail } from "../../shared/response";

const h = vi.hoisted(() => {
  const reached: string[] = [];
  const perms = new Map<number, string[]>();
  const queryOneWithTenant = vi.fn();
  const stub = () => {
    const cache = new Map<string, unknown>();
    return new Proxy(
      {},
      {
        get(_target, prop) {
          if (typeof prop === "symbol" || prop === "then" || prop === "catch" || prop === "finally") return undefined;
          const key = String(prop);
          if (!cache.has(key)) {
            cache.set(key, (_req: any, res: any) => {
              reached.push(key);
              res.json({ success: true, code: "0", msg: "成功", handler: key });
            });
          }
          return cache.get(key);
        },
        has(_target, prop) { return typeof prop !== "symbol"; },
      },
    );
  };
  return { reached, perms, queryOneWithTenant, stub };
});

vi.mock("../../controllers/store/sale-bill.controller", () => h.stub());

vi.mock("../../shared/db", () => ({
  queryOneWithTenant: h.queryOneWithTenant,
  queryWithTenant: vi.fn(),
  queryOne: vi.fn(),
  query: vi.fn(),
  transaction: vi.fn(),
  pool: {},
}));

vi.mock("../../services/admin/rbac.service", async (importOriginal) => {
  const actual = await importOriginal<typeof import("../../services/admin/rbac.service")>();
  return {
    ...actual,
    checkUserPermission: async (userId: number, _tenantId: any, permCode: string) =>
      actual.matchPermission(h.perms.get(userId) ?? [], permCode),
  };
});

import { matchPermission } from "../../services/admin/rbac.service";
import { storeSaleBillRouter } from "../../routes/store-sale-bill.routes";
import {
  PERM_SALE_FULFILLMENT_RECEIVE,
  PERM_SALE_FULFILLMENT_PICK,
  PERM_SALE_FULFILLMENT_DISPATCH,
  PERM_SALE_FULFILLMENT_DELIVER,
} from "../../shared/sale-permission-codes";

const ROLE_PERMS: Record<string, string[]> = {
  SUPER_ADMIN: ["*"],
  OPERATION_ADMIN: ["*"],
  STORE_MANAGER: ["store:*", "sale:*", "customer:*", "inventory:*", "report:*", "dashboard:*", "finance:payment", "goods:price", "finance:daily-settle"],
  STORE_OPERATOR: ["sale:create", "sale:view", "inventory:view", "dashboard:view", "sale:return", "finance:daily-settle", "sale:fulfillment-receive", "sale:fulfillment-pick"],
  WAREHOUSE_STAFF: ["inventory:*", "trace:*", "transfer:*", "stock-check:*", "sale:fulfillment-receive", "sale:fulfillment-pick"],
  STORE_ADMIN: ["product:read", "order:read", "order:write", "inventory:read", "inventory:write", "sale:fulfillment-receive", "sale:fulfillment-pick", "sale:fulfillment-dispatch", "sale:fulfillment-deliver"],
  SALES_STAFF: ["sale:create", "sale:view", "customer:view", "customer:visit", "dashboard:view"],
  FINANCE_STAFF: ["finance:*", "report:*", "customer:statement", "supplier:statement", "dashboard:view"],
  CUSTOMER_SERVICE: ["customer:view", "aftersale:*", "miniapp:*", "notification:view"],
  READONLY: ["*:view"],
};

interface TestUser { name: string; roles: string[]; perms: string[]; storeId: number | null; tenantId: string }
const USERS: Record<number, TestUser> = {
  9001: { name: "readonly", roles: ["READONLY"], perms: ROLE_PERMS.READONLY, storeId: 1, tenantId: "t1" },
  9002: { name: "super_admin", roles: ["SUPER_ADMIN"], perms: ROLE_PERMS.SUPER_ADMIN, storeId: 1, tenantId: "t1" },
  9010: { name: "delivery_assigned", roles: ["SALES_STAFF"], perms: ROLE_PERMS.SALES_STAFF, storeId: 1, tenantId: "t1" },
  9011: { name: "warehouse", roles: ["WAREHOUSE_STAFF"], perms: ROLE_PERMS.WAREHOUSE_STAFF, storeId: 1, tenantId: "t1" },
  9012: { name: "store_operator", roles: ["STORE_OPERATOR"], perms: ROLE_PERMS.STORE_OPERATOR, storeId: 1, tenantId: "t1" },
  9013: { name: "store_admin", roles: ["STORE_ADMIN"], perms: ROLE_PERMS.STORE_ADMIN, storeId: 1, tenantId: "t1" },
  9014: { name: "store_manager", roles: ["STORE_MANAGER"], perms: ROLE_PERMS.STORE_MANAGER, storeId: 1, tenantId: "t1" },
  9015: { name: "sales_staff", roles: ["SALES_STAFF"], perms: ROLE_PERMS.SALES_STAFF, storeId: 1, tenantId: "t1" },
  9016: { name: "other_store_delivery", roles: ["SALES_STAFF"], perms: ROLE_PERMS.SALES_STAFF, storeId: 2, tenantId: "t1" },
  9017: { name: "cross_tenant_user", roles: ["SALES_STAFF"], perms: ROLE_PERMS.SALES_STAFF, storeId: 1, tenantId: "t2" },
  9018: { name: "operation_admin", roles: ["OPERATION_ADMIN"], perms: ROLE_PERMS.OPERATION_ADMIN, storeId: 1, tenantId: "t1" },
};

const A_PATH = "/api/store/sale-bills/BILL1/fulfillment";
const ROUTES = {
  receive: `${A_PATH}/receive`,
  picking: `${A_PATH}/picking-complete`,
  assign: `${A_PATH}/assign-delivery`,
  start: `${A_PATH}/start-delivery`,
  complete: `${A_PATH}/complete-delivery`,
};
const ROUTE_SPECS = [
  { key: "receive", path: "/:billNo/fulfillment/receive", middleware: `requirePermission(PERM_SALE_FULFILLMENT_RECEIVE)` },
  { key: "picking", path: "/:billNo/fulfillment/picking-complete", middleware: `requirePermission(PERM_SALE_FULFILLMENT_PICK)` },
  { key: "assign", path: "/:billNo/fulfillment/assign-delivery", middleware: `requirePermission(PERM_SALE_FULFILLMENT_DISPATCH)` },
  { key: "start", path: "/:billNo/fulfillment/start-delivery", middleware: `requireAssignedDeliveryOrPermission(PERM_SALE_FULFILLMENT_DELIVER)` },
  { key: "complete", path: "/:billNo/fulfillment/complete-delivery", middleware: `requireAssignedDeliveryOrPermission(PERM_SALE_FULFILLMENT_DELIVER)` },
] as const;

function buildApp() {
  const app = express();
  app.use(express.json());
  app.use((req: any, res: any, next: any) => {
    const raw = req.headers["x-test-user"];
    const uid = raw ? Number(raw) : NaN;
    const u = USERS[uid];
    if (!u) { res.status(401).json(fail("未登录", "401")); return; }
    req.user = { id: uid, username: u.name, realName: u.name, roles: [...u.roles], storeId: u.storeId, tenantId: u.tenantId };
    req.tenantId = u.tenantId;
    next();
  });
  app.use("/api/store/sale-bills", storeSaleBillRouter);
  return app;
}
const app = buildApp();

beforeEach(() => {
  h.reached.length = 0;
  h.perms.clear();
  for (const [id, u] of Object.entries(USERS)) h.perms.set(Number(id), [...u.perms]);
  h.queryOneWithTenant.mockReset();
  h.queryOneWithTenant.mockImplementation(async (_sql: string, params: any[], tenantId: string) => {
    if (params?.[0] === "BILL1" && tenantId === "t1") {
      return { id: 1, store_id: 1, delivery_person_id: 9010 };
    }
    // BILL2：被指派配送员本人是 store2 的 9016，但单据属于 store1（跨门店，即使 id 命中也不得放行）
    if (params?.[0] === "BILL2" && tenantId === "t1") {
      return { id: 2, store_id: 1, delivery_person_id: 9016 };
    }
    return null;
  });
});

function call(method: "get" | "post", url: string, uid?: number) {
  const r = request(app)[method](url);
  if (uid) r.set("x-test-user", String(uid));
  return r.send({});
}

describe("销售履约 RBAC · 静态形状（注册行级）", () => {
  const routesSrc = readFileSync(fileURLToPath(new URL("../../routes/store-sale-bill.routes.ts", import.meta.url)), "utf8");
  it.each(ROUTE_SPECS)("$key 注册行带正确授权中间件", (spec) => {
    const escaped = spec.path.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    const re = new RegExp(`\\.post\\(\\s*"${escaped}"`);
    const lines = routesSrc.split(/\r?\n/).map((l) => l.trim()).filter((l) => !l.startsWith("//") && re.test(l));
    expect(lines).toHaveLength(1);
    expect(lines[0]).toContain(spec.middleware);
  });

  it("5 个动作的权限码常量值与契约一致", () => {
    expect(PERM_SALE_FULFILLMENT_RECEIVE).toBe("sale:fulfillment-receive");
    expect(PERM_SALE_FULFILLMENT_PICK).toBe("sale:fulfillment-pick");
    expect(PERM_SALE_FULFILLMENT_DISPATCH).toBe("sale:fulfillment-dispatch");
    expect(PERM_SALE_FULFILLMENT_DELIVER).toBe("sale:fulfillment-deliver");
  });
});

describe("销售履约 RBAC · 持有者集合覆盖合法角色", () => {
  it.each([PERM_SALE_FULFILLMENT_RECEIVE, PERM_SALE_FULFILLMENT_PICK])("%s 覆盖仓库/拣货合法角色，不覆盖 SALES_STAFF/READONLY", (code) => {
    expect(matchPermission(ROLE_PERMS.WAREHOUSE_STAFF, code)).toBe(true);
    expect(matchPermission(ROLE_PERMS.STORE_OPERATOR, code)).toBe(true);
    expect(matchPermission(ROLE_PERMS.STORE_ADMIN, code)).toBe(true);
    expect(matchPermission(ROLE_PERMS.STORE_MANAGER, code)).toBe(true);
    expect(matchPermission(ROLE_PERMS.SUPER_ADMIN, code)).toBe(true);
    expect(matchPermission(ROLE_PERMS.OPERATION_ADMIN, code)).toBe(true);
    expect(matchPermission(ROLE_PERMS.SALES_STAFF, code)).toBe(false);
    expect(matchPermission(ROLE_PERMS.READONLY, code)).toBe(false);
    expect(matchPermission(ROLE_PERMS.FINANCE_STAFF, code)).toBe(false);
    expect(matchPermission(ROLE_PERMS.CUSTOMER_SERVICE, code)).toBe(false);
  });

  it.each([PERM_SALE_FULFILLMENT_DISPATCH, PERM_SALE_FULFILLMENT_DELIVER])("%s 仅覆盖调度角色 + 租户级 *，不覆盖仓库/操作员/销售/只读", (code) => {
    expect(matchPermission(ROLE_PERMS.STORE_MANAGER, code)).toBe(true);
    expect(matchPermission(ROLE_PERMS.STORE_ADMIN, code)).toBe(true);
    expect(matchPermission(ROLE_PERMS.SUPER_ADMIN, code)).toBe(true);
    expect(matchPermission(ROLE_PERMS.OPERATION_ADMIN, code)).toBe(true);
    expect(matchPermission(ROLE_PERMS.WAREHOUSE_STAFF, code)).toBe(false);
    expect(matchPermission(ROLE_PERMS.STORE_OPERATOR, code)).toBe(false);
    expect(matchPermission(ROLE_PERMS.SALES_STAFF, code)).toBe(false);
    expect(matchPermission(ROLE_PERMS.READONLY, code)).toBe(false);
  });
});

describe("销售履约 RBAC · 路由运行时（未登录 401 / 无权限 403 / 合法角色 200）", () => {
  it.each(Object.entries(ROUTES))("%s：未登录 401 且不达业务层", (_k, path) => {
    return call("post", path).then((res) => {
      expect(res.status).toBe(401);
      expect(h.reached).toEqual([]);
    });
  });

  const cases: Array<{ key: string; path: string; allowed: number[]; denied: number[] }> = [
    { key: "receive", path: ROUTES.receive, allowed: [9002, 9011, 9012, 9013, 9014, 9018], denied: [9001, 9015, 9016, 9017] },
    { key: "picking", path: ROUTES.picking, allowed: [9002, 9011, 9012, 9013, 9014, 9018], denied: [9001, 9015, 9016, 9017] },
    { key: "assign", path: ROUTES.assign, allowed: [9002, 9013, 9014, 9018], denied: [9001, 9011, 9012, 9015, 9016, 9017] },
  ];
  it.each(cases)("$key：合法角色 200，非授权用户 403 且不达业务层", async ({ path, allowed, denied }) => {
    for (const uid of allowed) {
      h.reached.length = 0;
      const res = await call("post", path, uid);
      expect(res.status, `${USERS[uid].name} 应通过 ${path}`).toBe(200);
      expect(h.reached.length, `${USERS[uid].name} 应到达控制器`).toBeGreaterThan(0);
    }
    for (const uid of denied) {
      h.reached.length = 0;
      const res = await call("post", path, uid);
      expect(res.status, `${USERS[uid].name} 应被 403 ${path}`).toBe(403);
      expect(h.reached, `${USERS[uid].name} 不得到达业务层`).toEqual([]);
    }
  });

  it.each([ROUTES.start, ROUTES.complete])("%s：被指派配送员本人 200；调度/租户级角色 200；非指派/只读 403", async (path) => {
    // 9010 = BILL1.delivery_person_id，无调度权限码 → 走身份绑定通道
    h.reached.length = 0;
    expect((await call("post", path, 9010)).status).toBe(200);
    expect(h.reached.length).toBeGreaterThan(0);
    for (const uid of [9002, 9013, 9014, 9018]) {
      h.reached.length = 0;
      expect((await call("post", path, uid)).status, `${USERS[uid].name} 应通过`).toBe(200);
    }
    for (const uid of [9001, 9015, 9011, 9012]) {
      h.reached.length = 0;
      const res = await call("post", path, uid);
      expect(res.status, `${USERS[uid].name} 应 403`).toBe(403);
      expect(h.reached).toEqual([]);
    }
  });

  it("start/complete：跨门店配送员 403、跨租户 404、身份查询异常 500（失败关闭）", async () => {
    let res = await call("post", ROUTES.start, 9016);
    expect(res.status).toBe(403);
    expect(h.reached).toEqual([]);
    res = await call("post", ROUTES.complete, 9016);
    expect(res.status).toBe(403);
    // 即使 delivery_person_id 恰好等于 userId，跨门店仍必须 403（门店归属过滤不能被绕过）
    res = await call("post", "/api/store/sale-bills/BILL2/fulfillment/start-delivery", 9016);
    expect(res.status).toBe(403);
    expect(h.reached).toEqual([]);
    res = await call("post", "/api/store/sale-bills/BILL2/fulfillment/complete-delivery", 9016);
    expect(res.status).toBe(403);
    expect(h.reached).toEqual([]);
    res = await call("post", ROUTES.start, 9017);
    expect(res.status).toBe(404);
    expect(h.reached).toEqual([]);
    h.queryOneWithTenant.mockRejectedValueOnce(new Error("db down"));
    res = await call("post", ROUTES.start, 9010);
    expect(res.status).toBe(500);
    expect(h.reached).toEqual([]);
  });
});

describe("销售履约 RBAC · guard-rbac-wiring --strict 收口", () => {
  const guardPath = fileURLToPath(new URL("../../../scripts/guard-rbac-wiring.mjs", import.meta.url));
  const result = spawnSync(process.execPath, [guardPath, "--strict"], { encoding: "utf8" });
  const out = `${result.stdout ?? ""}\n${result.stderr ?? ""}`;

  it("strict EXIT 0，5 条履约写端点不再出现在未登记缺口", () => {
    expect(result.status, out).toBe(0);
    expect(out).toContain("未登记 0 条");
    for (const p of ["receive", "picking-complete", "assign-delivery", "start-delivery", "complete-delivery"]) {
      expect(out).not.toMatch(new RegExp(`未登记：store-sale-bill\\.routes\\.ts:\\d+ POST /api/store/sale-bills/:billNo/fulfillment/${p}`));
    }
  });

  it("身份绑定授权形态被显式建模（identity-binding 2 处）", () => {
    expect(out).toContain("身份绑定 2 处");
    expect(out).toContain("start-delivery");
    expect(out).toContain("complete-delivery");
  });
});
