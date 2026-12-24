/**
 * MS-TOTAL-TRANSACTION-IDEMPOTENCY-01 · 7 类交易创建端点请求级幂等矩阵测试
 *
 * 保真层级：
 *  - 真：7 个真实路由文件与挂载顺序、真实 idempotentCreate 中间件、真实 request-idempotency.service 编排逻辑；
 *  - 桩：控制器（记录调用次数并返回业务 docNo）；持久层（内存幂等存储模拟唯一键冲突/事务回滚/僵死回收）；
 *        权限门（test 头模拟 403）与认证（test 头模拟 401，缺少即 401）。
 * 真库唯一键/事务/并发阻断由隔离 MariaDB + API 证据另行证明。
 */
import { describe, it, expect, vi, beforeEach } from "vitest";
import express from "express";
import request from "supertest";

const h = vi.hoisted(() => {
  type Rec = { payloadHash: string; status: string; responseJson: string | null; updatedMs: number };
  const store = new Map<string, Rec>();
  const calls = new Map<string, unknown[]>();
  const behavior = new Map<string, { delayMs?: number; fail?: boolean }>();
  /** 下一次 markSucceeded 对这些 action 抛错（模拟"成功快照写入失败"） */
  const failMark = new Set<string>();
  /** 下一次 markSucceeded 对这些 action 抛领域侧 ER_DUP_ENTRY（模拟"非幂等槽的唯一键冲突"） */
  const failMarkDup = new Set<string>();
  let seq = 0;

  const keyOf = (tenantId: string, action: string, key: string) => `${tenantId}|${action}|${key}`;

  async function controllerStub(op: string, req: any, res: any) {
    const list = calls.get(op) ?? [];
    list.push(req.body);
    calls.set(op, list);
    const b = behavior.get(op);
    if (b?.delayMs) await new Promise((r) => setTimeout(r, b.delayMs));
    if (b?.fail) {
      res.status(400).json({ code: "400", msg: "模拟业务校验失败", traceId: `tf-${++seq}` });
      return;
    }
    res.json({ code: "0", msg: "成功", data: { docNo: `${op}-${++seq}` }, traceId: `t-${seq}` });
  }

  /** 显式导出名（vitest 的 ESM mock 需要真实导出名，Proxy 无法通过命名导出检查） */
  function controllerMock(op: string, createExport: string, names: string[]) {
    const obj: Record<string, unknown> = {};
    for (const n of names) {
      obj[n] =
        n === createExport
          ? (req: any, res: any) => controllerStub(op, req, res)
          : (_req: any, res: any) => res.json({ code: "0", msg: "成功", data: [] });
    }
    return obj;
  }

  const repo = {
    insertProcessing: async (_conn: any, p: any) => {
      const k = keyOf(p.tenantId, p.action, p.idempotencyKey);
      if (store.has(k)) {
        const err: any = new Error("Duplicate entry for key uk_sync_idempotency");
        err.code = "ER_DUP_ENTRY";
        err.errno = 1062;
        throw err;
      }
      store.set(k, { payloadHash: p.payloadHash, status: "PROCESSING", responseJson: null, updatedMs: Date.now() });
    },
    markSucceeded: async (_conn: any, p: any) => {
      if (failMark.has(p.action)) {
        failMark.delete(p.action);
        throw new Error("simulated snapshot write failure");
      }
      if (failMarkDup.has(p.action)) {
        failMarkDup.delete(p.action);
        const dup: any = new Error("Duplicate entry for key uk_domain_other");
        dup.code = "ER_DUP_ENTRY";
        dup.errno = 1062;
        throw dup;
      }
      const k = keyOf(p.tenantId, p.action, p.idempotencyKey);
      const rec = store.get(k);
      if (!rec || rec.status !== "PROCESSING" || rec.payloadHash !== p.payloadHash) {
        throw new Error("slot update failed");
      }
      rec.status = "SUCCEEDED";
      rec.responseJson = p.responseJson;
      rec.updatedMs = Date.now();
    },
    readRecord: async (tenantId: string, action: string, idempotencyKey: string) => {
      const rec = store.get(keyOf(tenantId, action, idempotencyKey));
      return rec
        ? { payloadHash: rec.payloadHash, status: rec.status, responseJson: rec.responseJson, updatedAt: new Date(rec.updatedMs) }
        : null;
    },
    releaseStaleProcessing: async (tenantId: string, action: string, idempotencyKey: string, staleSeconds: number) => {
      const k = keyOf(tenantId, action, idempotencyKey);
      const rec = store.get(k);
      if (rec && rec.status === "PROCESSING" && rec.updatedMs < Date.now() - staleSeconds * 1000) {
        store.delete(k);
        return true;
      }
      return false;
    },
    deleteFailedRecord: async (tenantId: string, action: string, idempotencyKey: string) => {
      const k = keyOf(tenantId, action, idempotencyKey);
      if (store.get(k)?.status === "FAILED") store.delete(k);
    },
  };

  /** 模拟一个数据库事务：失败时回滚到事务开始前的内存快照 */
  const transaction = async <T>(runner: (conn: any) => Promise<T>): Promise<T> => {
    const snapshot = new Map<string, Rec>();
    for (const [k, v] of store) snapshot.set(k, { ...v });
    try {
      return await runner({});
    } catch (e) {
      store.clear();
      for (const [k, v] of snapshot) store.set(k, v);
      throw e;
    }
  };

  function reset() {
    store.clear();
    calls.clear();
    behavior.clear();
    failMark.clear();
    failMarkDup.clear();
    seq = 0;
  }

  function seedStaleProcessing(tenantId: string, action: string, key: string, payloadHash: string, ageMs: number) {
    store.set(keyOf(tenantId, action, key), {
      payloadHash,
      status: "PROCESSING",
      responseJson: null,
      updatedMs: Date.now() - ageMs,
    });
  }

  return { store, calls, behavior, failMark, failMarkDup, keyOf, repo, transaction, reset, seedStaleProcessing, controllerMock };
});

vi.mock("../../services/idempotency/request-idempotency.repo", () => h.repo);
vi.mock("../../shared/db", () => ({
  transaction: h.transaction,
  queryWithTenant: vi.fn(async () => []),
  queryOneWithTenant: vi.fn(async () => null),
  query: vi.fn(async () => []),
  queryOne: vi.fn(async () => null),
  executeWithTenant: vi.fn(async () => undefined),
  pool: {},
}));
vi.mock("../../middleware/rbac-auth", () => ({
  requirePermission: (_perm: string) => (req: any, res: any, next: any) => {
    if (req.headers["x-test-forbidden"] === "1") {
      res.status(403).json({ code: "403", msg: "无权限", traceId: "tf-403" });
      return;
    }
    next();
  },
}));
vi.mock("../../middleware/sale-fulfillment-auth", () => ({
  requireAssignedDeliveryOrPermission: () => (_req: any, _res: any, next: any) => next(),
}));
vi.mock("../../controllers/store/sale-bill.controller", () =>
  h.controllerMock("sale_bill", "createSaleBill", [
    "listSaleBills", "getSaleBillDetail", "createSaleBill", "createCollectionLink", "offlinePayment",
    "paymentOnSaleBill", "paySaleBillByCode", "listPosChannels", "listOverdueBills", "checkOverdueBills",
    "getSaleBillFulfillmentDetail", "listSaleBillFulfillmentQueue", "receiveSaleBillFulfillment",
    "completeSaleBillPicking", "assignSaleBillDelivery", "startSaleBillDelivery", "completeSaleBillDelivery",
  ])
);
vi.mock("../../controllers/admin/purchase.controller", () =>
  h.controllerMock("purchase_order", "createPurchaseOrder", [
    "listPurchaseOrders", "getPurchaseOrderDetail", "createPurchaseOrder", "submitPurchaseOrder",
    "approvePurchaseOrder", "cancelPurchaseOrder", "updatePurchaseOrder", "deletePurchaseOrder", "purchaseInStock",
  ])
);
vi.mock("../../controllers/purchase-in-stock.controller", () =>
  h.controllerMock("purchase_in_stock", "create", ["list", "getDetail", "create", "approve", "voidStock"])
);
vi.mock("../../controllers/admin/receipt.controller", () =>
  h.controllerMock("receipt", "createReceipt", [
    "createReceipt", "listReceipts", "getReceiptDetail", "writeoffReceipt", "voidReceipt",
  ])
);
vi.mock("../../controllers/admin/payment-new.controller", () =>
  h.controllerMock("payment", "createPayment", [
    "createPayment", "listPayments", "getPaymentDetail", "writeoffPayment", "voidPayment",
  ])
);
vi.mock("../../controllers/admin/sale-return.controller", () =>
  h.controllerMock("sale_return", "createSaleReturn", [
    "listSaleReturns", "getSaleReturnDetail", "createSaleReturn", "approveSaleReturn", "rejectSaleReturn",
    "refundSaleReturn", "getSaleBillForReturn",
  ])
);
vi.mock("../../controllers/purchase-return.controller", () =>
  h.controllerMock("purchase_return", "create", ["list", "getDetail", "create", "approve", "voidReturn"])
);

import { storeSaleBillRouter } from "../../routes/store-sale-bill.routes";
import { purchaseRouter } from "../../routes/purchase.routes";
import { purchaseInStockRouter } from "../../routes/purchase-in-stock.routes";
import { receiptRouter } from "../../routes/receipt.routes";
import { paymentNewRouter } from "../../routes/payment-new.routes";
import { saleReturnRouter } from "../../routes/sale-return.routes";
import { purchaseReturnRouter } from "../../routes/purchase-return.routes";
import { REQUEST_IDEMPOTENCY_ACTIONS } from "../../services/idempotency/request-idempotency.service";
import { hashRequestPayload } from "../../services/idempotency/canonical-json";

interface RouteRow {
  name: string;
  op: string;
  action: string;
  prefix: string;
  router: express.Router;
  /** 该创建路由当前是否有路由级 requirePermission（既有基线口径，本卡不改） */
  gated: boolean;
  body: Record<string, unknown>;
}

const ROUTES: RouteRow[] = [
  {
    name: "POST /api/store/sale-bills",
    op: "sale_bill",
    action: REQUEST_IDEMPOTENCY_ACTIONS.SALE_BILL_CREATE,
    prefix: "/api/store/sale-bills",
    router: storeSaleBillRouter,
    gated: true,
    body: { storeId: 1, items: [{ skuId: 11, inputUnit: "件", inputQty: 1, unitPrice: 100 }] },
  },
  {
    name: "POST /api/admin/purchase-orders",
    op: "purchase_order",
    action: REQUEST_IDEMPOTENCY_ACTIONS.PURCHASE_ORDER_CREATE,
    prefix: "/api/admin/purchase-orders",
    router: purchaseRouter,
    gated: true,
    body: { supplierId: 1, supplierName: "供应商", storeId: 1, items: [{ skuId: 11, skuName: "商品", unitPrice: 10 }] },
  },
  {
    name: "POST /api/admin/purchase-in-stocks",
    op: "purchase_in_stock",
    action: REQUEST_IDEMPOTENCY_ACTIONS.PURCHASE_IN_STOCK_CREATE,
    prefix: "/api/admin/purchase-in-stocks",
    router: purchaseInStockRouter,
    gated: true,
    body: { supplier_id: 1, supplier_name: "供应商", store_id: 1, items: [{ sku_id: 11, sku_name: "商品", unit_price: 10, input_qty: 1 }] },
  },
  {
    name: "POST /api/admin/receipts",
    op: "receipt",
    action: REQUEST_IDEMPOTENCY_ACTIONS.RECEIPT_CREATE,
    prefix: "/api/admin/receipts",
    router: receiptRouter,
    gated: true,
    body: { customerId: 1, receiptType: "SALE", amount: 100 },
  },
  {
    name: "POST /api/admin/payments-new",
    op: "payment",
    action: REQUEST_IDEMPOTENCY_ACTIONS.PAYMENT_CREATE,
    prefix: "/api/admin/payments-new",
    router: paymentNewRouter,
    gated: false,
    body: { supplierId: 1, paymentType: "PURCHASE", amount: 100 },
  },
  {
    name: "POST /api/store/sale-returns",
    op: "sale_return",
    action: REQUEST_IDEMPOTENCY_ACTIONS.SALE_RETURN_CREATE,
    prefix: "/api/store/sale-returns",
    router: saleReturnRouter,
    gated: false,
    body: { storeId: 1, items: [{ skuId: 11, skuName: "商品", inputQty: 1, unitPrice: 10 }] },
  },
  {
    name: "POST /api/admin/sale-returns",
    op: "sale_return",
    action: REQUEST_IDEMPOTENCY_ACTIONS.SALE_RETURN_CREATE,
    prefix: "/api/admin/sale-returns",
    router: saleReturnRouter,
    gated: false,
    body: { storeId: 1, items: [{ skuId: 11, skuName: "商品", inputQty: 1, unitPrice: 10 }] },
  },
  {
    name: "POST /api/admin/purchase-returns",
    op: "purchase_return",
    action: REQUEST_IDEMPOTENCY_ACTIONS.PURCHASE_RETURN_CREATE,
    prefix: "/api/admin/purchase-returns",
    router: purchaseReturnRouter,
    gated: true,
    body: { order_no: "CG001", supplier_id: 1, supplier_name: "供应商", store_id: 1, items: [{ sku_id: 11, sku_name: "商品", unit_price: 10, input_qty: 1 }] },
  },
];

function buildApp(): express.Express {
  const app = express();
  app.use(express.json());
  // 模拟 auto-routes 挂载层认证：无 x-test-tenant 即 401（在路由之前）
  app.use((req: any, res: any, next: any) => {
    const t = req.headers["x-test-tenant"];
    if (t === undefined) {
      res.status(401).json({ code: "401", msg: "未登录", traceId: "t-401" });
      return;
    }
    req.tenantId = String(t);
    req.user = { id: 1, username: "tester", realName: "Tester", storeId: 1 };
    next();
  });
  for (const r of ROUTES) app.use(r.prefix, r.router);
  app.use((err: any, _req: any, res: any, _next: any) => {
    res.status(err?.statusCode ?? 500).json({ code: String(err?.statusCode ?? 500), msg: err?.message ?? "err" });
  });
  return app;
}

const app = buildApp();
const callCache = new Map<string, express.Express>();
const getApp = () => callCache.get("a") ?? (callCache.set("a", app), app);

let keySeq = 0;
function nextKey(label: string): string {
  return `idem-${label}-${Date.now()}-${++keySeq}`;
}

function post(row: RouteRow, opts: { key?: string; body?: unknown; tenant?: string; forbidden?: boolean } = {}) {
  const req = request(getApp()).post(row.prefix);
  const tenant = opts.tenant ?? "tenant-A";
  if (tenant !== "__none__") req.set("x-test-tenant", tenant);
  if (opts.key !== undefined) req.set("X-Idempotency-Key", opts.key);
  if (opts.forbidden) req.set("x-test-forbidden", "1");
  return req.send(opts.body ?? row.body);
}

beforeEach(() => {
  h.reset();
});

describe("MS-TOTAL-TRANSACTION-IDEMPOTENCY-01 · 7 类端点幂等矩阵", () => {
  for (const row of ROUTES) {
    describe(row.name, () => {
      it("无 X-Idempotency-Key：保持既有行为，每次都调用控制器且不写幂等记录", async () => {
        const a = await post(row);
        const b = await post(row);
        expect(a.status).toBe(200);
        expect(b.status).toBe(200);
        expect(a.body.data.docNo).not.toBe(b.body.data.docNo);
        expect(h.calls.get(row.op)?.length).toBe(2);
        expect(h.store.size).toBe(0);
        expect(a.headers["x-idempotency-replayed"]).toBeUndefined();
      });

      it("同键串行两次：只调用领域创建一次，第二次重放首次响应（同一单号 + X-Idempotency-Replayed）", async () => {
        const key = nextKey("serial");
        const a = await post(row, { key });
        const b = await post(row, { key });
        expect(a.status).toBe(200);
        expect(b.status).toBe(200);
        expect(a.body.code).toBe("0");
        expect(b.body.data.docNo).toBe(a.body.data.docNo);
        expect(b.body.traceId).toBe(a.body.traceId);
        expect(b.headers["x-idempotency-replayed"]).toBe("true");
        expect(a.headers["x-idempotency-replayed"]).toBeUndefined();
        expect(h.calls.get(row.op)?.length).toBe(1);
        expect(h.store.size).toBe(1);
        expect([...h.store.values()][0].status).toBe("SUCCEEDED");
      });

      it("同键并发两次：领域只执行一次，两路都得到同一单号", async () => {
        h.behavior.set(row.op, { delayMs: 60 });
        const key = nextKey("concurrent");
        const [a, b] = await Promise.all([post(row, { key }), post(row, { key })]);
        expect(a.status).toBe(200);
        expect(b.status).toBe(200);
        expect(a.body.data.docNo).toBe(b.body.data.docNo);
        expect(h.calls.get(row.op)?.length).toBe(1);
        const records = [...h.store.values()];
        expect(records.length).toBe(1);
        expect(records[0].status).toBe("SUCCEEDED");
      });

      it("同键不同载荷：409 PAYLOAD_MISMATCH，首次结果不被覆盖，不执行第二次写入", async () => {
        const key = nextKey("mismatch");
        const a = await post(row, { key });
        expect(a.status).toBe(200);
        const changed = { ...row.body, __tampered: true };
        const b = await post(row, { key, body: changed });
        expect(b.status).toBe(409);
        expect(b.body.code).toBe("PAYLOAD_MISMATCH");
        expect(h.calls.get(row.op)?.length).toBe(1);
        // 首次记录与响应快照未被覆盖：再用原始载荷仍重放首次结果
        const c = await post(row, { key });
        expect(c.status).toBe(200);
        expect(c.body.data.docNo).toBe(a.body.data.docNo);
        expect(h.calls.get(row.op)?.length).toBe(1);
      });

      it("请求体键顺序不同但语义相同：摘要一致，按同载荷重放", async () => {
        const key = nextKey("keyorder");
        const a = await post(row, { key });
        expect(a.status).toBe(200);
        const reordered: Record<string, unknown> = {};
        for (const k of Object.keys(row.body).reverse()) reordered[k] = row.body[k];
        const b = await post(row, { key, body: reordered });
        expect(b.status).toBe(200);
        expect(b.body.data.docNo).toBe(a.body.data.docNo);
        expect(h.calls.get(row.op)?.length).toBe(1);
      });

      it("跨租户同键：各自独立执行与落库，响应不串租户", async () => {
        const key = nextKey("tenant");
        const a = await post(row, { key, tenant: "tenant-A" });
        const b = await post(row, { key, tenant: "tenant-B" });
        expect(a.status).toBe(200);
        expect(b.status).toBe(200);
        expect(b.body.data.docNo).not.toBe(a.body.data.docNo);
        expect(h.calls.get(row.op)?.length).toBe(2);
        expect(h.store.size).toBe(2);
      });

      it("401 未认证：不写幂等记录，不执行领域", async () => {
        const key = nextKey("401");
        const res = await post(row, { key, tenant: "__none__" });
        expect(res.status).toBe(401);
        expect(h.calls.get(row.op)).toBeUndefined();
        expect(h.store.size).toBe(0);
      });

      it("403 无权限：不写幂等记录，不执行领域", async () => {
        const key = nextKey("403");
        const res = await post(row, { key, forbidden: true });
        if (row.gated) {
          expect(res.status).toBe(403);
          expect(h.calls.get(row.op)).toBeUndefined();
          expect(h.store.size).toBe(0);
        } else {
          // 既有基线该路由未挂路由级 requirePermission（本卡不改权限语义），请求按既有口径到达领域
          expect(res.status).toBe(200);
          expect(h.calls.get(row.op)?.length).toBe(1);
        }
      });

      it("领域失败后回滚：不留可重放成功记录；同一键同一载荷修正后重试成功", async () => {
        h.behavior.set(row.op, { fail: true });
        const key = nextKey("failretry");
        const a = await post(row, { key });
        expect(a.status).toBe(400);
        expect(a.headers["x-idempotency-replayed"]).toBeUndefined();
        expect(h.calls.get(row.op)?.length).toBe(1);
        expect(h.store.size).toBe(0);

        h.behavior.delete(row.op);
        const b = await post(row, { key });
        expect(b.status).toBe(200);
        expect(h.calls.get(row.op)?.length).toBe(2);
        expect([...h.store.values()][0].status).toBe("SUCCEEDED");

        const c = await post(row, { key });
        expect(c.status).toBe(200);
        expect(c.body.data.docNo).toBe(b.body.data.docNo);
        expect(h.calls.get(row.op)?.length).toBe(2);
      });

      it("PROCESSING 僵死接管：超过 stale 窗口后回收并只执行一次，之后正常重放", async () => {
        const key = nextKey("stale");
        const payloadHash = hashRequestPayload(row.body);
        h.seedStaleProcessing("tenant-A", row.action, key, payloadHash, 120_000);
        const a = await post(row, { key });
        expect(a.status).toBe(200);
        expect(h.calls.get(row.op)?.length).toBe(1);
        expect(h.store.size).toBe(1);
        expect([...h.store.values()][0].status).toBe("SUCCEEDED");
        const b = await post(row, { key });
        expect(b.status).toBe(200);
        expect(b.body.data.docNo).toBe(a.body.data.docNo);
        expect(h.calls.get(row.op)?.length).toBe(1);
      });

      it("PROCESSING 僵死但载荷不同：按异载荷 409 处理，不接管执行", async () => {
        const key = nextKey("stalediff");
        h.seedStaleProcessing("tenant-A", row.action, key, "0".repeat(64), 120_000);
        const res = await post(row, { key });
        expect(res.status).toBe(409);
        expect(res.body.code).toBe("PAYLOAD_MISMATCH");
        expect(h.calls.get(row.op)).toBeUndefined();
      });
    });
  }

  it("非法幂等键（超过 128 / 全空白）：稳定 400 IDEMPOTENCY_KEY_INVALID，不截断、不忽略、不写记录", async () => {
    const row = ROUTES[0];
    const long = await post(row, { key: "k".repeat(129) });
    expect(long.status).toBe(400);
    expect(long.body.code).toBe("IDEMPOTENCY_KEY_INVALID");
    expect(h.calls.get(row.op)).toBeUndefined();
    expect(h.store.size).toBe(0);

    const blank = await post(row, { key: "   " });
    expect(blank.status).toBe(400);
    expect(blank.body.code).toBe("IDEMPOTENCY_KEY_INVALID");
    expect(h.store.size).toBe(0);

    // 128 字符边界合法；首尾空白被去除
    const okKey = "m".repeat(128);
    const first = await post(row, { key: `  ${okKey}  ` });
    expect(first.status).toBe(200);
    const replay = await post(row, { key: okKey });
    expect(replay.status).toBe(200);
    expect(replay.headers["x-idempotency-replayed"]).toBe("true");
    expect(h.calls.get(row.op)?.length).toBe(1);
  });

  it("销售退货双挂载（/api/store 与 /api/admin）共用同一服务端 action：跨挂载同键同载荷重放首次结果", async () => {
    const storeRow = ROUTES.find((r) => r.prefix === "/api/store/sale-returns")!;
    const adminRow = ROUTES.find((r) => r.prefix === "/api/admin/sale-returns")!;
    expect(storeRow.action).toBe(adminRow.action);
    const key = nextKey("dual");
    const a = await post(storeRow, { key });
    expect(a.status).toBe(200);
    const b = await post(adminRow, { key, body: storeRow.body });
    expect(b.status).toBe(200);
    expect(b.body.data.docNo).toBe(a.body.data.docNo);
    expect(b.headers["x-idempotency-replayed"]).toBe("true");
    expect(h.calls.get("sale_return")?.length).toBe(1);
  });

  it("响应丢失恢复：首次已提交但客户端未收到响应，同键重试直接重放首次成功响应且不再写库", async () => {
    const row = ROUTES[4]; // payments-new
    const key = nextKey("lost");
    const first = await post(row, { key });
    expect(first.status).toBe(200);
    const before = JSON.stringify([...h.store.entries()]);
    // 客户端"没收到"首响应，用同键同体重试
    const retry = await post(row, { key });
    expect(retry.status).toBe(200);
    expect(retry.body.data.docNo).toBe(first.body.data.docNo);
    expect(retry.headers["x-idempotency-replayed"]).toBe("true");
    expect(h.calls.get(row.op)?.length).toBe(1);
    expect(JSON.stringify([...h.store.entries()])).toBe(before);
  });

  it("服务端固定 operation：客户端在请求体里伪造 operation/action 不会改变作用域", async () => {
    const row = ROUTES[1]; // purchase-orders
    const key = nextKey("forgeop");
    const a = await post(row, { key });
    expect(a.status).toBe(200);
    const forged = await post(row, {
      key,
      body: { ...row.body, operation: "tx.purchase_return.create", action: "tx.purchase_return.create" },
    });
    // 伪造的 operation 只是请求体字段 → 摘要不同 → 409，而不是切换到别的 action 重新执行
    expect(forged.status).toBe(409);
    expect(forged.body.code).toBe("PAYLOAD_MISMATCH");
    expect(h.calls.get(row.op)?.length).toBe(1);
  });

  it("原子性（M10 反测）：成功快照写入失败 ⇒ 业务与幂等槽一起回滚，不留可重放成功记录；修正后同键重试只落一单", async () => {
    const row = ROUTES[0];
    const key = nextKey("atomic");
    h.failMark.add(row.action);
    const first = await post(row, { key });
    // 快照写不进去 ⇒ 事务整体回滚并失败关闭（500），绝不能让业务提交成功却留着 PROCESSING
    expect(first.status).toBe(500);
    expect(h.store.size).toBe(0);
    // 修正后同键同载荷重试：只有这一次真正成功并落一条 SUCCEEDED
    const retry = await post(row, { key });
    expect(retry.status).toBe(200);
    expect(h.store.size).toBe(1);
    expect([...h.store.values()][0].status).toBe("SUCCEEDED");
    // 之后重放首次成功响应，不再执行领域
    const replay = await post(row, { key });
    expect(replay.status).toBe(200);
    expect(replay.body.data.docNo).toBe(retry.body.data.docNo);
    expect(replay.headers["x-idempotency-replayed"]).toBe("true");
    expect(h.calls.get(row.op)?.length).toBe(2); // 首次失败 1 次 + 重试成功 1 次
  });

  it("非幂等槽的唯一键冲突（领域/快照侧 ER_DUP_ENTRY）不被误判为已有记录：不重试、不返回 409 in_progress", async () => {
    const row = ROUTES[0];
    const key = nextKey("domaindup");
    h.failMarkDup.add(row.action);
    const res = await post(row, { key });
    // 事务回滚 + 原样交回 Express 错误处理（本测试 app 统一 500）；绝不能当成"幂等槽已存在"重试
    expect(res.status).toBe(500);
    expect(h.calls.get(row.op)?.length).toBe(1);
    expect(h.store.size).toBe(0);
  });
});
