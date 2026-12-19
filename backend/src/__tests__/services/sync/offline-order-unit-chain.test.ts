/**
 * 门2 R1 返工真实回归：离线开单自定义单位链（真实 resolveSkuLine + 真实 createSaleBill）
 *
 * 与 delta-sync.service.test.ts 不同：本文件不 mock createSaleBill，也不 mock unit-calc，
 * 只 mock 数据库/通知边界；submitOfflineOrders → assertOfflineOrderStock → 真实 loadSkuUnitContexts
 * → 真实 resolveSkuLine → 真实 createSaleBill（真实单位链/金额/明细快照/落库 SQL 捕获）。
 *
 * 覆盖 R1 要求：
 *  - 支=1 / 盒=10 / 件=120，主单位=盒，50 元/盒，移动端录 5 件 → 600 支 / 60 盒 / ¥3,000；
 *  - 任意自定义单位/非整除单位链（盒=7 支）、主单位为中间单位（盒）、同 SKU 多行、0 元赠送；
 *  - 超库存拒绝（动态换算后的基准数量汇总，与 remove box_ratio 硬算的区别）；
 *  - 允许负库存 allow_negative_stock_sale=1 继续成立；
 *  - 同步层传给真实 createSaleBill 的 inputUnit/inputQty 与移动端 payload 一致且不被 quantity 覆盖。
 */
import { describe, it, expect, vi, beforeEach } from "vitest";

const mocks = vi.hoisted(() => ({
  queryWithTenant: vi.fn(),
  queryOneWithTenant: vi.fn(),
  query: vi.fn(),
  queryOne: vi.fn(),
  transaction: vi.fn(),
  sendNotificationWithPush: vi.fn(),
}));

vi.mock("../../../shared/db", () => ({
  query: mocks.query,
  queryOne: mocks.queryOne,
  queryWithTenant: mocks.queryWithTenant,
  queryOneWithTenant: mocks.queryOneWithTenant,
  transaction: mocks.transaction,
  pool: {},
}));

vi.mock("../../../services/admin/notification-sender.service", () => ({
  sendNotificationWithPush: mocks.sendNotificationWithPush,
}));

vi.mock("../../../shared/logger", () => ({
  default: { info: vi.fn(), warn: vi.fn(), error: vi.fn(), debug: vi.fn() },
}));

import { submitOfflineOrders } from "../../../services/sync/delta-sync.service";

type UnitRow = { unitName: string; ratio: number; isBase: number; sortNo: number };
type SkuFixture = {
  name: string;
  baseUnit: string;
  boxUnit: string;
  boxRatio: number;
  units: UnitRow[];
  price: number;
};
type Executed = { sql: string; params: any[] };
type IdemRow = { id: number; tenant: string; action: string; key: string; hash: string; status: string; response: string | null };

let fixtures: Map<number, SkuFixture>;
let stock: Map<number, number>;
let allowNegative: boolean;
let executed: Executed[];
let idem: Map<string, IdemRow>;
let seq: number;
const ik = (tenant: string, action: string, key: string) => `${tenant}|${action}|${key}`;

function installDb() {
  executed = [];
  idem = new Map();
  seq = 1;
  const fakeConn = {
    execute: vi.fn(async (sql: string, params: any[]) => {
      executed.push({ sql: String(sql), params: Array.isArray(params) ? params : [] });
      return [[], []];
    }),
    query: vi.fn(async () => [[], []]),
  };
  mocks.transaction.mockImplementation(async (cb: (conn: any) => Promise<any>) => cb(fakeConn));

  mocks.queryWithTenant.mockImplementation(async (sql: string, params: any[]) => {
    const s = String(sql);
    if (s.includes("FROM t_sys_config")) return allowNegative ? [{ configValue: "1" }] : [];
    if (s.includes("LEFT JOIN t_product_sku_unit")) {
      const ids = params.slice(0, -1).map(Number);
      return ids.flatMap((skuId) => {
        const fx = fixtures.get(skuId);
        if (!fx) return [];
        return fx.units.map((u) => ({
          skuId, skuName: fx.name, baseUnit: fx.baseUnit, boxUnit: fx.boxUnit, boxRatio: fx.boxRatio,
          unitName: u.unitName, ratio: u.ratio, isBase: u.isBase, sortNo: u.sortNo,
        }));
      });
    }
    if (s.includes("FROM t_inventory_balance") && s.includes("COALESCE(SUM(available_qty)")) {
      const ids = params.slice(2).map(Number);
      return ids.map((skuId) => ({ skuId, availableQty: stock.get(skuId) ?? 0 }));
    }
    if (s.includes("INSERT INTO t_sync_idempotency")) {
      const [tenant, action, key, hash] = params;
      if (idem.has(ik(tenant, action, key))) {
        throw Object.assign(new Error("Duplicate entry"), { code: "ER_DUP_ENTRY", errno: 1062 });
      }
      idem.set(ik(tenant, action, key), { id: seq++, tenant, action, key, hash, status: "PROCESSING", response: null });
      return [{ insertId: seq - 1, affectedRows: 1 }];
    }
    if (s.includes("UPDATE t_sync_idempotency")) {
      const [responseJson, tenant, action, key] = params;
      const row = idem.get(ik(tenant, action, key));
      if (row && row.status === "PROCESSING") {
        row.status = "SUCCEEDED";
        row.response = responseJson;
        return [{ affectedRows: 1 }];
      }
      return [{ affectedRows: 0 }];
    }
    if (s.includes("DELETE FROM t_sync_idempotency")) {
      if (s.includes("status = 'PROCESSING' AND payload_hash = ?")) {
        const [tenant, action, key, hash] = params;
        const id = ik(tenant, action, key);
        const row = idem.get(id);
        if (row && row.status === "PROCESSING" && row.hash === hash) {
          idem.delete(id);
          return [{ affectedRows: 1 }];
        }
      }
      return [{ affectedRows: 0 }];
    }
    return [];
  });

  mocks.queryOneWithTenant.mockImplementation(async (sql: string, params: any[]) => {
    const s = String(sql);
    if (s.includes("FROM t_sync_idempotency")) {
      const [tenant, action, key] = params;
      const row = idem.get(ik(tenant, action, key));
      if (!row) return null;
      return { id: row.id, payloadHash: row.hash, status: row.status, responseJson: row.response, updatedAt: new Date() };
    }
    // createSaleBill 的真实价格查询
    if (s.includes("FROM t_product_sku s JOIN t_product_price pp")) {
      const skuId = Number(params[0]);
      const fx = fixtures.get(skuId);
      if (!fx) return null;
      return {
        sku_name: fx.name, volume: "500ml", packaging: "瓶装", base_unit: fx.baseUnit,
        barcode: `69000000000${skuId}`, retail_price: fx.price, wholesale_price: fx.price, store_price: fx.price,
      };
    }
    return null;
  });
}

beforeEach(() => {
  vi.clearAllMocks();
  fixtures = new Map<number, SkuFixture>([
    [1, {
      name: "测试饮料-整件", baseUnit: "支", boxUnit: "件", boxRatio: 120, price: 50,
      units: [
        { unitName: "支", ratio: 1, isBase: 0, sortNo: 1 },
        { unitName: "盒", ratio: 10, isBase: 1, sortNo: 0 }, // 主单位=中间单位 盒，基准单位=支
        { unitName: "件", ratio: 120, isBase: 0, sortNo: 2 },
      ],
    }],
    [2, {
      name: "测试饮料-非整除", baseUnit: "支", boxUnit: "盒", boxRatio: 7, price: 50,
      units: [
        { unitName: "支", ratio: 1, isBase: 0, sortNo: 1 },
        { unitName: "手", ratio: 3, isBase: 0, sortNo: 2 },
        { unitName: "盒", ratio: 7, isBase: 1, sortNo: 0 }, // 主单位 盒=7支，50 元/盒；2 手=6 支 → 42.86
      ],
    }],
  ]);
  stock = new Map<number, number>([[1, 1000], [2, 1000]]);
  allowNegative = false;
  mocks.sendNotificationWithPush.mockResolvedValue(undefined);
  installDb();
});

/** 复刻 app-mobile buildSaleOrderPayload() 的明细形状（含客户端假快照，服务端必须只信 inputUnit/inputQty + DB 单位链） */
function mobileItem(skuId: number, inputUnit: string, inputQty: number, unitPrice: number) {
  return {
    skuId,
    unit: inputUnit,
    boxQty: 0,
    bottleQty: inputQty,
    quantity: inputQty,
    unitPrice,
    priceType: "RETAIL",
    spec: "",
    barcode: "",
    remark: "",
    traceCodes: [],
    inputUnit,
    inputQty,
    inputFactor: 1,
    mainUnit: "件",
    mainFactor: 1,
    baseQty: 1,
    amount: 1,
    isGift: false,
    totalBottleQty: 1,
    subtotalAmount: 1,
  };
}

function orderOf(key: string, items: any[]) {
  return {
    idempotencyKey: key,
    clientId: `c-${key}`,
    draftNo: `d-${key}`,
    totalAmount: 1,
    items,
  };
}

function plain(value: any): any {
  return JSON.parse(JSON.stringify(value));
}

function billInserts() {
  return executed.filter((e) => /INSERT\s+INTO\s+t_sale_bill\b/i.test(e.sql) || /INSERT\s+INTO\s+t_sale_bill_item\b/i.test(e.sql));
}

describe("R1 真实自定义单位链回归（真实 resolveSkuLine + 真实 createSaleBill）", () => {
  it("支=1/盒=10/件=120，主单位盒，50 元/盒，移动端录 5 件 → 600 支 / 60 盒 / ¥3,000，保留 inputUnit/inputQty", async () => {
    const res = await submitOfflineOrders(
      [orderOf("R1-5JIAN", [mobileItem(1, "件", 5, 50)])] as any,
      "tenant-r1", 7, { storeId: 26, username: "r1", realName: "R1操作员" }
    );
    const r: any = res.results[0];
    expect(r.success).toBe(true);
    expect(r.errorCode).toBeUndefined();
    expect(r.receivableAmount).toBe(3000);
    expect(r.goodsAmount).toBe(3000);
    expect(r.replayed).toBe(false);
    expect(typeof r.billNo).toBe("string");
    const item: any = r.items[0];
    expect(item).toMatchObject({
      skuId: 1,
      inputUnit: "件",
      inputQty: 5,
      mainUnit: "盒",
      mainFactor: 10,
      factorSnapshot: 120,
      baseQty: 600,
      totalBottleQty: 600,
      unit: "盒",
      unitPrice: 50,
      subtotalAmount: 3000,
      priceType: "RETAIL",
    });
    expect(item.bottleQty).toBe(600);
    expect(plain(item.units)).toEqual([
      { name: "支", baseFactor: 1, isBase: false, isMain: false },
      { name: "盒", baseFactor: 10, isBase: true, isMain: false },
      { name: "件", baseFactor: 120, isBase: false, isMain: false },
    ]);
    // 真实 createSaleBill 已落账 SQL（不是 mock 返回）：单据 + 明细
    expect(mocks.transaction).toHaveBeenCalledTimes(1);
    expect(billInserts().length).toBeGreaterThanOrEqual(2);
    // 幂等成功记录保存的是真实服务端结果 3000/600
    const row = [...idem.values()][0];
    expect(row.status).toBe("SUCCEEDED");
    expect(JSON.parse(row.response || "{}").receivableAmount).toBe(3000);
  });

  it("超库存拒绝按动态换算后的基准数量：5 件=600 支，库存 599 → INSUFFICIENT_STOCK 零副作用；同键修正为 1 件后重试成功", async () => {
    stock.set(1, 599);
    const res = await submitOfflineOrders(
      [orderOf("R1-STOCK", [mobileItem(1, "件", 5, 50)])] as any,
      "tenant-r1", 7, { storeId: 26 }
    );
    const r: any = res.results[0];
    expect(r.success).toBe(false);
    expect(r.errorCode).toBe("INSUFFICIENT_STOCK");
    expect(r.errorMsg).toContain("600");
    expect(r.errorMsg).toContain("599");
    // 库存校验发生在 createSaleBill 之前：不进入事务、不写单据/明细、幂等记录释放
    expect(mocks.transaction).not.toHaveBeenCalled();
    expect(billInserts()).toHaveLength(0);
    expect(idem.size).toBe(0);
    expect(stock.get(1)).toBe(599);

    // 同键修正后重试（1 件=120 支 ≤ 599）成功，证明失败记录已释放
    const retry = await submitOfflineOrders(
      [orderOf("R1-STOCK", [mobileItem(1, "件", 1, 50)])] as any,
      "tenant-r1", 7, { storeId: 26 }
    );
    const rr: any = retry.results[0];
    expect(rr.success).toBe(true);
    expect(rr.receivableAmount).toBe(600);
    expect(rr.items[0]).toMatchObject({ inputUnit: "件", inputQty: 1, baseQty: 120, totalBottleQty: 120, subtotalAmount: 600, mainUnit: "盒", mainFactor: 10 });
  });

  it("非整除自定义单位链：支=1/手=3/盒=7（主单位盒=7支），50 元/盒，2 手=6 支 → 42.86；库存 5 拒绝、6 通过", async () => {
    stock.set(2, 5);
    const fail = await submitOfflineOrders(
      [orderOf("R1-NONDIV-FAIL", [mobileItem(2, "手", 2, 50)])] as any,
      "tenant-r1", 7, { storeId: 26 }
    );
    const rf: any = fail.results[0];
    expect(rf.success).toBe(false);
    expect(rf.errorCode).toBe("INSUFFICIENT_STOCK");
    expect(rf.errorMsg).toContain("6");
    expect(mocks.transaction).not.toHaveBeenCalled();
    expect(billInserts()).toHaveLength(0);

    stock.set(2, 6);
    const ok = await submitOfflineOrders(
      [orderOf("R1-NONDIV-OK", [mobileItem(2, "手", 2, 50)])] as any,
      "tenant-r1", 7, { storeId: 26 }
    );
    const ro: any = ok.results[0];
    expect(ro.success).toBe(true);
    expect(ro.receivableAmount).toBe(42.86);
    expect(ro.goodsAmount).toBe(42.86);
    expect(ro.items[0]).toMatchObject({
      inputUnit: "手", inputQty: 2, mainUnit: "盒", mainFactor: 7, factorSnapshot: 3,
      baseQty: 6, totalBottleQty: 6, unitPrice: 50, subtotalAmount: 42.86, unit: "盒",
    });
  });

  it("同 SKU 多行：1 件(120 支)+2 盒(20 支) 汇总 140 支；库存 139 拒绝、140 通过；金额 600+100=700", async () => {
    const items = [mobileItem(1, "件", 1, 50), mobileItem(1, "盒", 2, 50)];
    stock.set(1, 139);
    const fail = await submitOfflineOrders(
      [orderOf("R1-MULTIROW", items)] as any,
      "tenant-r1", 7, { storeId: 26 }
    );
    const rf: any = fail.results[0];
    expect(rf.success).toBe(false);
    expect(rf.errorCode).toBe("INSUFFICIENT_STOCK");
    // 若逐行校验，120≤139 且 20≤139 都会通过；只有按 SKU 汇总 140>139 才会拒绝
    expect(rf.errorMsg).toContain("140");
    expect(rf.errorMsg).toContain("139");
    expect(mocks.transaction).not.toHaveBeenCalled();
    expect(billInserts()).toHaveLength(0);

    stock.set(1, 140);
    const ok = await submitOfflineOrders(
      [orderOf("R1-MULTIROW", items)] as any,
      "tenant-r1", 7, { storeId: 26 }
    );
    const ro: any = ok.results[0];
    expect(ro.success).toBe(true);
    expect(ro.receivableAmount).toBe(700);
    expect(ro.items).toHaveLength(2);
    expect(ro.items[0]).toMatchObject({ inputUnit: "件", inputQty: 1, baseQty: 120, totalBottleQty: 120, subtotalAmount: 600 });
    expect(ro.items[1]).toMatchObject({ inputUnit: "盒", inputQty: 2, baseQty: 20, totalBottleQty: 20, subtotalAmount: 100 });
  });

  it("0 元赠送行仍按动态单位链计入库存需求：2 盒=20 支；库存 19 拒绝、20 通过且金额 0", async () => {
    stock.set(1, 19);
    const fail = await submitOfflineOrders(
      [orderOf("R1-GIFT", [mobileItem(1, "盒", 2, 0)])] as any,
      "tenant-r1", 7, { storeId: 26 }
    );
    const rf: any = fail.results[0];
    expect(rf.success).toBe(false);
    expect(rf.errorCode).toBe("INSUFFICIENT_STOCK");
    expect(rf.errorMsg).toContain("20");
    expect(mocks.transaction).not.toHaveBeenCalled();

    stock.set(1, 20);
    const ok = await submitOfflineOrders(
      [orderOf("R1-GIFT-OK", [mobileItem(1, "盒", 2, 0)])] as any,
      "tenant-r1", 7, { storeId: 26 }
    );
    const ro: any = ok.results[0];
    expect(ro.success).toBe(true);
    expect(ro.receivableAmount).toBe(0);
    expect(ro.goodsAmount).toBe(0);
    expect(ro.items[0]).toMatchObject({ inputUnit: "盒", inputQty: 2, baseQty: 20, totalBottleQty: 20, unitPrice: 0, subtotalAmount: 0 });
  });

  it("允许负库存 allow_negative_stock_sale=1：库存为 0 时 5 件仍成功（按动态单位链 600 支 / ¥3,000）", async () => {
    allowNegative = true;
    stock.set(1, 0);
    const ok = await submitOfflineOrders(
      [orderOf("R1-NEG", [mobileItem(1, "件", 5, 50)])] as any,
      "tenant-r1", 7, { storeId: 26 }
    );
    const ro: any = ok.results[0];
    expect(ro.success).toBe(true);
    expect(ro.receivableAmount).toBe(3000);
    expect(ro.items[0]).toMatchObject({ inputUnit: "件", inputQty: 5, baseQty: 600, totalBottleQty: 600, mainUnit: "盒", mainFactor: 10 });
    expect(mocks.transaction).toHaveBeenCalledTimes(1);
  });

  it("未知 SKU 仍交 createSaleBill 抛 SKU_UNAVAILABLE（前置校验 fallbackMissing:false 不误报库存不足）", async () => {
    const res = await submitOfflineOrders(
      [orderOf("R1-UNKNOWN", [mobileItem(999, "件", 1, 50)])] as any,
      "tenant-r1", 7, { storeId: 26 }
    );
    const r: any = res.results[0];
    expect(r.success).toBe(false);
    expect(r.errorCode).toBe("SKU_UNAVAILABLE");
    expect(r.errorMsg).toContain("SKU不存在");
    expect(billInserts()).toHaveLength(0);
  });
});
