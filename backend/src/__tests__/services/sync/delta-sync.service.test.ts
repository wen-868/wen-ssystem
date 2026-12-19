/**
 * delta-sync.service 单元测试（MS-TOTAL-OFFLINE-SYNC-CONTRACT-01 升级版）
 *
 * 覆盖：
 *  - getProductDelta：空/UPSERT/STATUS_CHANGE/DELETE/分页整组/游标/完整单位链/库存快照/storeId/租户隔离
 *  - getInventoryDelta / getMemberDelta：空/变更/游标/租户隔离
 *  - submitOfflineOrders：复用真实 createSaleBill、服务端重算忽略客户端假金额、幂等重放/冲突/失败释放、
 *    错误码映射、认证上下文 storeId、批量错误隔离
 */
import { describe, it, expect, vi, beforeEach } from "vitest";

// ==================== Mock 依赖 ====================
const mocks = vi.hoisted(() => ({
  queryWithTenant: vi.fn(),
  queryOneWithTenant: vi.fn(),
  transaction: vi.fn(),
  createSaleBill: vi.fn(),
}));

vi.mock("../../../shared/db", () => ({
  query: vi.fn(),
  queryOne: vi.fn(),
  queryWithTenant: mocks.queryWithTenant,
  queryOneWithTenant: mocks.queryOneWithTenant,
  transaction: mocks.transaction,
}));

vi.mock("../../../services/store/sale-bill.service", () => ({
  createSaleBill: mocks.createSaleBill,
}));

vi.mock("../../../shared/logger", () => ({
  default: { info: vi.fn(), warn: vi.fn(), error: vi.fn(), debug: vi.fn() },
}));

import {
  getProductDelta,
  getInventoryDelta,
  getMemberDelta,
  submitOfflineOrders,
} from "../../../services/sync/delta-sync.service";
import { AppError } from "../../../shared/app-error";

// ==================== 公共 fixture ====================
const TENANT_A = "tenant-a";
const TENANT_B = "tenant-b";

function buildProductRow(overrides: Record<string, any> = {}) {
  return {
    skuId: 1,
    spuId: 10,
    skuCode: "SKU-001",
    barcode: "6900000000001",
    skuName: "示例白酒 500ml",
    volume: "500ml",
    packaging: "瓶装",
    baseUnit: "瓶",
    boxUnit: "箱",
    boxRatio: 6,
    temperature: "NORMAL",
    traceEnabled: 0,
    skuStatus: 1,
    warningThreshold: 10,
    skuUpdatedAt: "2026-07-19T10:00:00Z",
    spuCode: "SPU-001",
    spuName: "示例白酒",
    categoryId: 1,
    brandId: 2,
    mainImage: "https://example.com/p.png",
    spuStatus: "ON_SALE",
    spuEnabled: 1,
    spuUnit: "瓶",
    origin: "贵州",
    specs: "500ml*6",
    alcoholContent: "53%",
    categoryName: "白酒",
    brandName: "示例品牌",
    retailPrice: 129,
    wholesalePrice: 99,
    costPrice: 60,
    miniappPrice: 119,
    storePrice: 125,
    priceUpdatedAt: "2026-07-19T10:00:00Z",
    deletedAt: null,
    updatedAt: "2026-07-19T10:00:00Z",
    ...overrides,
  };
}

function buildUnitRows(overrides: Record<string, any> = {}) {
  return [
    {
      skuId: 1, unitName: "瓶", ratio: 1, barcode: "6900000000011",
      retailPrice: 129, wholesalePrice: 99, storePrice: 125, miniappPrice: 119,
      isBase: 1, sortNo: 1, status: 1, updatedAt: "2026-07-19T10:00:00Z",
      ...overrides,
    },
    {
      skuId: 1, unitName: "箱", ratio: 6, barcode: "6900000000012",
      retailPrice: 774, wholesalePrice: 594, storePrice: 750, miniappPrice: 714,
      isBase: 0, sortNo: 2, status: 1, updatedAt: "2026-07-19T10:00:00Z",
    },
  ];
}

function buildInventorySnapshots() {
  return [
    {
      storeId: 26, skuId: 1, stockType: "OFFLINE", physicalQty: 100,
      lockedQty: 0, availableQty: 100, updatedAt: "2026-07-19T10:00:00Z",
    },
  ];
}

function buildInventoryRow(overrides: Record<string, any> = {}) {
  return {
    storeId: 1, skuId: 1, stockType: "OFFLINE", physicalQty: 100,
    lockedQty: 0, availableQty: 100, updatedAt: "2026-07-19T10:00:00Z",
    skuName: "示例白酒 500ml", ...overrides,
  };
}

function buildMemberRow(overrides: Record<string, any> = {}) {
  return {
    memberId: 1, name: "张三", mobile: "13900000000", customerType: "RETAIL",
    settlementType: "CASH", points: 100, levelCode: "VIP1", status: 1,
    updatedAt: "2026-07-19T10:00:00Z", ...overrides,
  };
}

/**
 * 安装增量查询 mock：主查询（商品/库存/客户 + hasMore 探针）按队列依次返回；
 * 商品增量附带的单位链（unit_name AS unitName）与库存快照（physicalQty + sku_id IN）走独立固定返回。
 */
function installDeltaMock(queue: any[] = [], units: any[] = [], inventorySnapshots: any[] = []) {
  const q = [...queue];
  mocks.queryWithTenant.mockImplementation(async (sql: string) => {
    const s = String(sql);
    if (s.includes("unit_name AS unitName")) return units;
    if (s.includes("physical_qty AS physicalQty") && s.includes("sku_id IN")) return inventorySnapshots;
    if (
      s.includes("FROM t_product_sku s") ||
      s.includes("FROM t_inventory_balance ib") ||
      s.includes("FROM t_member")
    ) {
      const next = q.shift();
      if (next === undefined) return [];
      return Array.isArray(next) ? next : [next];
    }
    return [];
  });
}

beforeEach(() => {
  vi.clearAllMocks();
});

// ==================== getProductDelta ====================
describe("delta-sync.service - getProductDelta", () => {
  it("无变更时返回空 changes 列表，只发一次主查询且租户隔离", async () => {
    installDeltaMock([]);
    const res = await getProductDelta("2026-07-19T00:00:00Z", TENANT_A, 1, 100);
    expect(res.changes).toEqual([]);
    expect(res.hasMore).toBe(false);
    expect(res.since).toBe("2026-07-19T00:00:00Z");
    expect(res.until).toBe("2026-07-19T00:00:00Z");
    expect(mocks.queryWithTenant).toHaveBeenCalledTimes(1);
    expect(mocks.queryWithTenant.mock.calls[0][2]).toBe(TENANT_A);
  });

  it("有 UPSERT 变更时返回完整商品字段 + 完整单位链 + 库存快照", async () => {
    installDeltaMock([buildProductRow()], buildUnitRows(), buildInventorySnapshots());
    const res = await getProductDelta("2026-07-19T00:00:00Z", TENANT_A);
    expect(res.changes).toHaveLength(1);
    expect(res.changes[0].action).toBe("UPSERT");
    expect(res.changes[0].skuId).toBe(1);
    expect(res.changes[0].spuId).toBe(10);
    const data = res.changes[0].data!;
    expect(data.skuCode).toBe("SKU-001");
    expect(data.spuCode).toBe("SPU-001");
    expect(data.spuName).toBe("示例白酒");
    expect(data.brandId).toBe(2);
    expect(data.brandName).toBe("示例品牌");
    expect(data.categoryId).toBe(1);
    expect(data.categoryName).toBe("白酒");
    expect(data.origin).toBe("贵州");
    expect(data.specs).toBe("500ml*6");
    expect(data.alcoholContent).toBe("53%");
    expect(data.mainImage).toBe("https://example.com/p.png");
    expect(data.spuStatus).toBe("ON_SALE");
    expect(data.retailPrice).toBe(129);
    expect(data.wholesalePrice).toBe(99);
    expect(data.storePrice).toBe(125);
    expect(data.costPrice).toBe(60);
    expect(data.miniappPrice).toBe(119);
    // 完整单位链（不得只返回遗留 base/box 字段）
    expect(data.units).toHaveLength(2);
    expect(data.units[0]).toMatchObject({
      unitName: "瓶", ratio: 1, isBase: true, barcode: "6900000000011",
      retailPrice: 129, wholesalePrice: 99, storePrice: 125, miniappPrice: 119, sortNo: 1, status: 1,
    });
    expect(data.units[1]).toMatchObject({
      unitName: "箱", ratio: 6, isBase: false, barcode: "6900000000012", sortNo: 2, status: 1,
    });
    // 箱条码取单位链箱单位行
    expect(data.boxBarcode).toBe("6900000000012");
    // 库存快照（真实配套）
    expect(data.inventory).toHaveLength(1);
    expect(data.inventory[0]).toMatchObject({ storeId: 26, availableQty: 100, stockType: "OFFLINE" });
    expect(data.availableQty).toBe(100);
    expect(data.inventoryScope).toBe("ALL_STORES");
    expect(data.storeId).toBeNull();
    expect(data.updatedAt).toBe("2026-07-19T10:00:00.000Z");
    expect(res.until).toBe("2026-07-19T10:00:00.000Z");
    expect(res.hasMore).toBe(false);
    // 主查询 + 单位链 + 库存快照 = 3 次 queryWithTenant
    expect(mocks.queryWithTenant).toHaveBeenCalledTimes(3);
    // 租户过滤必须真实存在于 SQL（去掉租户过滤 ⇒ 测试红）
    expect(String(mocks.queryWithTenant.mock.calls[0][0])).toContain("s.tenant_id = ?");
    const unitCall = mocks.queryWithTenant.mock.calls.find((c) => String(c[0]).includes("unit_name AS unitName"))!;
    expect(String(unitCall[0])).toContain("tenant_id = ?");
    const snapCall = mocks.queryWithTenant.mock.calls.find(
      (c) => String(c[0]).includes("physical_qty AS physicalQty") && String(c[0]).includes("sku_id IN")
    )!;
    expect(String(snapCall[0])).toContain("tenant_id = ?");
  });

  it("未传 storeId 时多门店库存聚合为同一 SKU（availableQty=合计，不重复展开 SKU）", async () => {
    installDeltaMock(
      [buildProductRow()],
      buildUnitRows(),
      [
        { ...buildInventorySnapshots()[0], storeId: 26, availableQty: 40 },
        { ...buildInventorySnapshots()[0], storeId: 27, availableQty: 60 },
      ]
    );
    const res = await getProductDelta("2026-07-19T00:00:00Z", TENANT_A);
    expect(res.changes).toHaveLength(1);
    expect(res.changes[0].data?.inventory).toHaveLength(2);
    expect(res.changes[0].data?.availableQty).toBe(100);
    expect(res.changes[0].data?.inventoryScope).toBe("ALL_STORES");
  });

  it("传 storeId 时主窗口/库存快照都按门店过滤，inventoryScope=STORE", async () => {
    installDeltaMock([buildProductRow()], buildUnitRows(), buildInventorySnapshots());
    const res = await getProductDelta("2026-07-19T00:00:00Z", TENANT_A, 1, 100, { storeId: 26 });
    const data = res.changes[0].data!;
    expect(data.inventoryScope).toBe("STORE");
    expect(data.storeId).toBe(26);
    expect(data.inventory).toEqual([expect.objectContaining({ storeId: 26, availableQty: 100 })]);
    // 主查询参数：[storeId(select changedAt), tenant, since ×4, storeId(EXISTS), since, limit]
    const mainCall = mocks.queryWithTenant.mock.calls.find(
      (c) => String(c[0]).includes("FROM t_product_sku s") && !String(c[0]).includes("unit_name AS unitName")
    )!;
    expect(mainCall[1]).toEqual([26, TENANT_A, "2026-07-19T00:00:00Z", "2026-07-19T00:00:00Z", "2026-07-19T00:00:00Z", "2026-07-19T00:00:00Z", 26, "2026-07-19T00:00:00Z", 101]);
    // 库存快照查询带 storeId 与租户
    const invCall = mocks.queryWithTenant.mock.calls.find((c) => String(c[0]).includes("physical_qty AS physicalQty") && String(c[0]).includes("sku_id IN"))!;
    expect(String(invCall[0])).toContain("AND store_id = ?");
    expect(invCall[1]).toEqual([TENANT_A, 1, 26]);
    expect(invCall[2]).toBe(TENANT_A);
  });

  it("skuStatus = 0 时返回 STATUS_CHANGE 动作", async () => {
    installDeltaMock([buildProductRow({ skuStatus: 0, spuStatus: "ON_SALE" })]);
    const res = await getProductDelta("2026-07-19T00:00:00Z", TENANT_A);
    expect(res.changes[0].action).toBe("STATUS_CHANGE");
    expect(res.changes[0].data?.status).toBe(0);
  });

  it("spuStatus = OFF_SALE 或 spuEnabled = 0 时返回 STATUS_CHANGE", async () => {
    installDeltaMock([buildProductRow({ skuStatus: 1, spuStatus: "OFF_SALE" })]);
    const r1 = await getProductDelta("2026-07-19T00:00:00Z", TENANT_A);
    expect(r1.changes[0].action).toBe("STATUS_CHANGE");
    installDeltaMock([buildProductRow({ skuStatus: 1, spuStatus: "ON_SALE", spuEnabled: 0 })]);
    const r2 = await getProductDelta("2026-07-19T00:00:00Z", TENANT_A);
    expect(r2.changes[0].action).toBe("STATUS_CHANGE");
  });

  it("deletedAt 非空或 spuStatus=DELETED 时返回 DELETE 动作且不返回 data", async () => {
    installDeltaMock([buildProductRow({ deletedAt: "2026-07-19T11:00:00Z" })]);
    const res = await getProductDelta("2026-07-19T00:00:00Z", TENANT_A);
    expect(res.changes[0].action).toBe("DELETE");
    expect(res.changes[0].data).toBeUndefined();
    installDeltaMock([buildProductRow({ spuStatus: "DELETED" })]);
    const res2 = await getProductDelta("2026-07-19T00:00:00Z", TENANT_A);
    expect(res2.changes[0].action).toBe("DELETE");
  });

  it("探针实测 hasMore —— 第 pageSize+1 条更晚时本页正好 pageSize 条且 hasMore=true", async () => {
    const rows = Array.from({ length: 101 }, (_, i) =>
      buildProductRow({
        skuId: i + 1,
        updatedAt: i === 100 ? "2026-07-19T11:00:00Z" : "2026-07-19T10:00:00Z",
      })
    );
    installDeltaMock([rows]);
    const res = await getProductDelta("2026-07-19T00:00:00Z", TENANT_A, 1, 100);
    expect(res.changes).toHaveLength(100);
    expect(res.hasMore).toBe(true);
    expect(res.until).toBe("2026-07-19T10:00:00.000Z");
  });

  it("整组不拆页 —— 第 pageSize+1 条与第 pageSize 条同刻时补齐整组", async () => {
    const probeRows = Array.from({ length: 101 }, (_, i) =>
      buildProductRow({ skuId: i + 1, updatedAt: "2026-07-19T10:00:00Z" })
    );
    const fullGroupRows = Array.from({ length: 120 }, (_, i) =>
      buildProductRow({ skuId: i + 1, updatedAt: "2026-07-19T10:00:00Z" })
    );
    installDeltaMock([probeRows, fullGroupRows, [{ hasMoreRow: 1 }]]);
    const res = await getProductDelta("", TENANT_A, 1, 100);
    expect(res.changes).toHaveLength(120);
    expect(res.until).toBe("2026-07-19T10:00:00.000Z");
    expect(res.hasMore).toBe(true);
    // 3 次主查询（probe/fillTo/hasAfter）+ 单位链 + 库存快照
    expect(mocks.queryWithTenant).toHaveBeenCalledTimes(5);
  });

  it("整组不拆页 —— 末组补齐后没有更晚记录时 hasMore=false", async () => {
    const probeRows = Array.from({ length: 101 }, (_, i) =>
      buildProductRow({ skuId: i + 1, updatedAt: "2026-07-19T10:00:00Z" })
    );
    const fullGroupRows = Array.from({ length: 120 }, (_, i) =>
      buildProductRow({ skuId: i + 1, updatedAt: "2026-07-19T10:00:00Z" })
    );
    installDeltaMock([probeRows, fullGroupRows, []]);
    const res = await getProductDelta("", TENANT_A, 1, 100);
    expect(res.changes).toHaveLength(120);
    expect(res.hasMore).toBe(false);
  });

  it("游标模式 —— page 不参与取数（page=1 与 page=2 的 SQL 与参数完全一致）", async () => {
    installDeltaMock([]);
    await getProductDelta("2026-07-19T00:00:00Z", TENANT_A, 1, 100);
    await getProductDelta("2026-07-19T00:00:00Z", TENANT_A, 2, 100);
    const firstCall = mocks.queryWithTenant.mock.calls[0];
    const secondCall = mocks.queryWithTenant.mock.calls[1];
    expect(secondCall[0]).toBe(firstCall[0]);
    expect(secondCall[1]).toEqual(firstCall[1]);
    expect(String(firstCall[0])).not.toMatch(/OFFSET/i);
  });

  it("until 恒为 ISO 8601 —— Date 对象 / ISO 串 / MySQL DATETIME 文本三种形态", async () => {
    installDeltaMock([
      [
        buildProductRow({ skuId: 1, updatedAt: "2026-07-19T10:00:00Z" }),
        buildProductRow({ skuId: 2, updatedAt: "2026-07-19 10:00:01" }),
        buildProductRow({ skuId: 3, updatedAt: new Date("2026-07-19T10:00:02.500Z") }),
      ],
    ]);
    const res = await getProductDelta("", TENANT_A, 1, 100);
    expect(res.until).toBe("2026-07-19T10:00:02.500Z");
    expect(res.until).toMatch(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/);
  });

  it("边界 —— since 为未来时间时返回空集且 until 回显 since", async () => {
    installDeltaMock([]);
    const res = await getProductDelta("2099-01-01T00:00:00Z", TENANT_A, 1, 100);
    expect(res.changes).toEqual([]);
    expect(res.hasMore).toBe(false);
    expect(res.since).toBe("2099-01-01T00:00:00Z");
    expect(res.until).toBe("2099-01-01T00:00:00Z");
  });

  it("返回数据量小于 pageSize 时 hasMore=false", async () => {
    installDeltaMock([
      Array.from({ length: 50 }, (_, i) => buildProductRow({ skuId: i + 1, updatedAt: "2026-07-19T10:00:00Z" })),
    ]);
    const res = await getProductDelta("2026-07-19T00:00:00Z", TENANT_A, 1, 100);
    expect(res.changes).toHaveLength(50);
    expect(res.hasMore).toBe(false);
  });

  it("租户隔离 — tenantId 透传给 queryWithTenant 且参数首位为租户", async () => {
    installDeltaMock([]);
    await getProductDelta("2026-07-19T00:00:00Z", TENANT_B, 2, 50);
    const callArgs = mocks.queryWithTenant.mock.calls[0];
    expect(callArgs[2]).toBe(TENANT_B);
    expect(callArgs[1][0]).toBe(TENANT_B);
    // tenantId + 5 个 since（SKU/SPU/价格/单位链/库存窗口）+ 探针 limit（pageSize+1），无 offset
    expect(callArgs[1]).toEqual([
      TENANT_B,
      "2026-07-19T00:00:00Z",
      "2026-07-19T00:00:00Z",
      "2026-07-19T00:00:00Z",
      "2026-07-19T00:00:00Z",
      "2026-07-19T00:00:00Z",
      51,
    ]);
    expect(String(callArgs[0])).not.toMatch(/OFFSET/i);
    expect(String(callArgs[0])).toContain("s.tenant_id = ?");
  });

  it("since 为空字符串时使用默认 1970-01-01", async () => {
    installDeltaMock([]);
    const res = await getProductDelta("", TENANT_A);
    expect(res.since).toBe("1970-01-01T00:00:00Z");
    expect(mocks.queryWithTenant.mock.calls[0][1][1]).toBe("1970-01-01T00:00:00Z");
  });

  it("pageSize 超过 500 时按 500 截断", async () => {
    installDeltaMock([]);
    await getProductDelta("", TENANT_A, 1, 1000);
    const params = mocks.queryWithTenant.mock.calls[0][1];
    expect(params[params.length - 1]).toBe(501);
  });

  it("null/undefined 字段被正确兜底，单位链为空时 units=[]、availableQty=0", async () => {
    installDeltaMock(
      [
        buildProductRow({
          barcode: null, volume: null, packaging: null, wholesalePrice: null,
          miniappPrice: null, storePrice: null, categoryName: null, brandName: null,
          origin: null, specs: null, alcoholContent: null, brandId: null, spuCode: null,
        }),
      ],
      [],
      []
    );
    const res = await getProductDelta("", TENANT_A);
    const data = res.changes[0].data!;
    expect(data.barcode).toBeNull();
    expect(data.wholesalePrice).toBeNull();
    expect(data.categoryName).toBeNull();
    expect(data.origin).toBeNull();
    expect(data.units).toEqual([]);
    expect(data.inventory).toEqual([]);
    expect(data.availableQty).toBe(0);
    expect(data.boxBarcode).toBeNull();
  });
});

// ==================== getInventoryDelta ====================
describe("delta-sync.service - getInventoryDelta", () => {
  it("无变更时返回空 changes", async () => {
    installDeltaMock([]);
    const res = await getInventoryDelta("2026-07-19T00:00:00Z", TENANT_A);
    expect(res.changes).toEqual([]);
    expect(res.hasMore).toBe(false);
    expect(res.since).toBe("2026-07-19T00:00:00Z");
    expect(res.until).toBe("2026-07-19T00:00:00Z");
  });

  it("有变更时返回 InventoryDeltaData", async () => {
    installDeltaMock([buildInventoryRow()]);
    const res = await getInventoryDelta("2026-07-19T00:00:00Z", TENANT_A);
    expect(res.changes).toHaveLength(1);
    expect(res.changes[0].action).toBe("UPSERT");
    expect(res.changes[0].data?.storeId).toBe(1);
    expect(res.changes[0].data?.skuId).toBe(1);
    expect(res.changes[0].data?.availableQty).toBe(100);
    expect(res.changes[0].data?.stockType).toBe("OFFLINE");
    expect(res.until).toBe("2026-07-19T10:00:00.000Z");
  });

  it("探针实测 hasMore —— 第 pageSize+1 条更晚时 hasMore=true", async () => {
    const rows = Array.from({ length: 101 }, (_, i) =>
      buildInventoryRow({
        skuId: i + 1,
        updatedAt: i === 100 ? "2026-07-19T11:00:00Z" : "2026-07-19T10:00:00Z",
      })
    );
    installDeltaMock([rows]);
    const res = await getInventoryDelta("", TENANT_A, 1, 100);
    expect(res.changes).toHaveLength(100);
    expect(res.hasMore).toBe(true);
  });

  it("整组不拆页 —— 同 updated_at 组跨页边界时整组补齐", async () => {
    const probeRows = Array.from({ length: 101 }, (_, i) =>
      buildInventoryRow({ skuId: i + 1, updatedAt: "2026-07-19T10:00:00Z" })
    );
    const fullGroupRows = Array.from({ length: 130 }, (_, i) =>
      buildInventoryRow({ skuId: i + 1, updatedAt: "2026-07-19T10:00:00Z" })
    );
    installDeltaMock([probeRows, fullGroupRows, []]);
    const res = await getInventoryDelta("", TENANT_A, 1, 100);
    expect(res.changes).toHaveLength(130);
    expect(res.until).toBe("2026-07-19T10:00:00.000Z");
    expect(res.hasMore).toBe(false);
    expect(mocks.queryWithTenant).toHaveBeenCalledTimes(3);
  });

  it("租户隔离 — tenantId 透传", async () => {
    installDeltaMock([]);
    await getInventoryDelta("2026-07-19T00:00:00Z", TENANT_B);
    const callArgs = mocks.queryWithTenant.mock.calls[0];
    expect(callArgs[2]).toBe(TENANT_B);
    expect(callArgs[1][0]).toBe(TENANT_B);
  });

  it("since 为空时使用默认值", async () => {
    installDeltaMock([]);
    const res = await getInventoryDelta("", TENANT_A);
    expect(res.since).toBe("1970-01-01T00:00:00Z");
    expect(mocks.queryWithTenant.mock.calls[0][1][1]).toBe("1970-01-01T00:00:00Z");
  });
});

// ==================== getMemberDelta ====================
describe("delta-sync.service - getMemberDelta", () => {
  it("无变更时返回空 changes", async () => {
    installDeltaMock([]);
    const res = await getMemberDelta("2026-07-19T00:00:00Z", TENANT_A);
    expect(res.changes).toEqual([]);
    expect(res.hasMore).toBe(false);
    expect(res.since).toBe("2026-07-19T00:00:00Z");
    expect(res.until).toBe("2026-07-19T00:00:00Z");
  });

  it("有变更时返回 MemberDeltaData", async () => {
    installDeltaMock([buildMemberRow()]);
    const res = await getMemberDelta("2026-07-19T00:00:00Z", TENANT_A);
    expect(res.changes).toHaveLength(1);
    expect(res.changes[0].action).toBe("UPSERT");
    expect(res.changes[0].data?.memberId).toBe(1);
    expect(res.changes[0].data?.name).toBe("张三");
    expect(res.changes[0].data?.mobile).toBe("13900000000");
    expect(res.changes[0].data?.customerType).toBe("RETAIL");
    expect(res.changes[0].data?.points).toBe(100);
  });

  it("status = 0 时返回 STATUS_CHANGE", async () => {
    installDeltaMock([buildMemberRow({ status: 0 })]);
    const res = await getMemberDelta("2026-07-19T00:00:00Z", TENANT_A);
    expect(res.changes[0].action).toBe("STATUS_CHANGE");
    expect(res.changes[0].data?.status).toBe(0);
  });

  it("探针实测 hasMore —— 第 pageSize+1 条更晚时 hasMore=true", async () => {
    const rows = Array.from({ length: 101 }, (_, i) =>
      buildMemberRow({
        memberId: i + 1,
        updatedAt: i === 100 ? "2026-07-19T11:00:00Z" : "2026-07-19T10:00:00Z",
      })
    );
    installDeltaMock([rows]);
    const res = await getMemberDelta("", TENANT_A, 1, 100);
    expect(res.changes).toHaveLength(100);
    expect(res.hasMore).toBe(true);
    expect(res.until).toBe("2026-07-19T10:00:00.000Z");
  });

  it("游标模式 —— page 不参与取数（page=1 与 page=5 的 SQL 与参数完全一致）", async () => {
    installDeltaMock([]);
    await getMemberDelta("2026-07-19T00:00:00Z", TENANT_A, 1, 100);
    await getMemberDelta("2026-07-19T00:00:00Z", TENANT_A, 5, 100);
    const firstCall = mocks.queryWithTenant.mock.calls[0];
    const secondCall = mocks.queryWithTenant.mock.calls[1];
    expect(secondCall[0]).toBe(firstCall[0]);
    expect(secondCall[1]).toEqual(firstCall[1]);
    expect(String(firstCall[0])).not.toMatch(/OFFSET/i);
  });

  it("租户隔离 — tenantId 透传", async () => {
    installDeltaMock([]);
    await getMemberDelta("2026-07-19T00:00:00Z", TENANT_B);
    const callArgs = mocks.queryWithTenant.mock.calls[0];
    expect(callArgs[2]).toBe(TENANT_B);
    expect(callArgs[1][0]).toBe(TENANT_B);
  });
});

// ==================== submitOfflineOrders ====================
describe("delta-sync.service - submitOfflineOrders（复用真实开单服务 + 服务端幂等）", () => {
  interface IdemRow {
    id: number;
    tenant: string;
    action: string;
    key: string;
    hash: string;
    status: "PROCESSING" | "SUCCEEDED" | "FAILED";
    response: string | null;
  }
  let idem: Map<string, IdemRow>;
  let seq: number;
  const ik = (tenant: string, action: string, key: string) => `${tenant}|${action}|${key}`;

  function installOrderMock() {
    idem = new Map();
    seq = 1;
    mocks.queryWithTenant.mockImplementation(async (sql: string, params: any[]) => {
      const s = String(sql);
      // 集成适配：离线开单提交层库存前置校验（同租户/同门店）——默认库存充足；允许负库存配置默认关闭
      // 前置校验现复用真实 loadSkuUnitContexts/resolveSkuLine：这里提供覆盖旧测试 unit 字段与移动端
      // inputUnit=inputUnit/inputQty 的单位链（支/瓶=1、盒=10、箱/件=120，主单位盒）；
      // 自定义单位链的真实 resolveSkuLine/createSaleBill 回归见 offline-order-unit-chain.test.ts。
      if (s.includes("FROM t_sys_config")) return [];
      if (s.includes("LEFT JOIN t_product_sku_unit")) {
        return params.slice(0, -1).flatMap((rawId) => {
          const skuId = Number(rawId);
          return [
            { skuId, skuName: "示例白酒", baseUnit: "支", boxUnit: "箱", boxRatio: 120, unitName: "支", ratio: 1, isBase: 0, sortNo: 1 },
            { skuId, skuName: "示例白酒", baseUnit: "支", boxUnit: "箱", boxRatio: 120, unitName: "瓶", ratio: 1, isBase: 0, sortNo: 2 },
            { skuId, skuName: "示例白酒", baseUnit: "支", boxUnit: "箱", boxRatio: 120, unitName: "盒", ratio: 10, isBase: 1, sortNo: 0 },
            { skuId, skuName: "示例白酒", baseUnit: "支", boxUnit: "箱", boxRatio: 120, unitName: "箱", ratio: 120, isBase: 0, sortNo: 4 },
            { skuId, skuName: "示例白酒", baseUnit: "支", boxUnit: "箱", boxRatio: 120, unitName: "件", ratio: 120, isBase: 0, sortNo: 3 },
          ];
        });
      }
      if (s.includes("FROM t_inventory_balance") && s.includes("COALESCE(SUM(available_qty)")) {
        return params.slice(2).map((id) => ({ skuId: Number(id), availableQty: 999999 }));
      }
      if (s.includes("INSERT INTO t_sync_idempotency")) {
        const [tenant, action, key, hash] = params;
        if (idem.has(ik(tenant, action, key))) {
          throw Object.assign(new Error("Duplicate entry"), { code: "ER_DUP_ENTRY", errno: 1062 });
        }
        idem.set(ik(tenant, action, key), {
          id: seq++, tenant, action, key, hash, status: "PROCESSING", response: null,
        });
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
          return [{ affectedRows: 0 }];
        }
        return [{ affectedRows: 0 }];
      }
      return [];
    });
    mocks.queryOneWithTenant.mockImplementation(async (sql: string, params: any[]) => {
      if (String(sql).includes("FROM t_sync_idempotency")) {
        const [tenant, action, key] = params;
        const row = idem.get(ik(tenant, action, key));
        if (!row) return null;
        return {
          id: row.id, payloadHash: row.hash, status: row.status,
          responseJson: row.response, updatedAt: new Date(),
        };
      }
      return null;
    });
  }

  function buildCreated(overrides: Record<string, any> = {}) {
    return {
      billNo: "XS20261219001",
      storeId: 26,
      billId: 9001,
      businessStatus: "CREATED",
      collectionStatus: "UNPAID",
      fulfillmentStatus: "WAREHOUSE_PENDING",
      receivableAmount: 774,
      receivedAmount: 0,
      unreceivedAmount: 774,
      items: [
        {
          skuId: 1, skuName: "示例白酒", boxQty: 1, bottleQty: 6, totalBottleQty: 6,
          unitPrice: 129, subtotalAmount: 774, priceType: "RETAIL", unit: "瓶",
        },
      ],
      notifications: [],
      ...overrides,
    };
  }

  function buildOrderItem(overrides: Record<string, any> = {}) {
    return {
      skuId: 1,
      skuName: "示例白酒",
      boxQty: 1,
      bottleQty: 6,
      // 客户端伪造的汇总与金额：服务端必须忽略
      totalBottleQty: 1,
      unitPrice: 129,
      priceType: "RETAIL",
      subtotalAmount: 1,
      ...overrides,
    };
  }

  function buildOrder(overrides: Record<string, any> = {}) {
    return {
      draftNo: "DRAFT-001",
      items: [buildOrderItem()],
      totalAmount: 1, // 客户端伪造合计：服务端必须忽略
      createdAt: "2026-07-19T10:00:00Z",
      ...overrides,
    };
  }

  beforeEach(() => {
    installOrderMock();
    mocks.createSaleBill.mockReset();
    mocks.createSaleBill.mockResolvedValue(buildCreated());
  });

  it("全部成功 — 复用 createSaleBill，忽略客户端假金额/假汇总，返回正式单号与服务端金额", async () => {
    const orders = [buildOrder(), buildOrder({ draftNo: "DRAFT-002" })];
    const res = await submitOfflineOrders(orders, TENANT_A, 1, { storeId: 26 });
    expect(res.totalCount).toBe(2);
    expect(res.successCount).toBe(2);
    expect(res.failureCount).toBe(0);
    expect(mocks.createSaleBill).toHaveBeenCalledTimes(2);
    const arg = mocks.createSaleBill.mock.calls[0][0];
    expect(arg).toMatchObject({
      storeId: 26,
      tenantId: TENANT_A,
      userId: 1,
      operatorId: 1,
      saleType: "CASH",
      discountAmount: 0,
      roundingAmount: 0,
    });
    // 客户端伪造的 totalBottleQty / subtotalAmount / totalAmount 不作为落账输入
    expect(arg.items[0]).toMatchObject({ skuId: 1, boxQty: 1, bottleQty: 6, totalBottleQty: 0, unitPrice: 129 });
    expect(arg.items[0].subtotalAmount).toBeUndefined();
    expect(arg.totalAmount).toBeUndefined();
    // 响应返回正式单号与服务端金额（774），不是客户端伪造的 1
    expect(res.results[0]).toMatchObject({
      draftNo: "DRAFT-001",
      clientId: "DRAFT-001",
      idempotencyKey: "DRAFT-001",
      success: true,
      replayed: false,
      billNo: "XS20261219001",
      receivableAmount: 774,
    });
    expect(res.results[1].billNo).toBe("XS20261219001");
    expect(mocks.transaction).not.toHaveBeenCalled();
  });

  it("同幂等键同请求体重复提交 → 返回首次结果（replayed=true），不重复开单", async () => {
    const order = buildOrder({ idempotencyKey: "IDEM-001", clientId: "CLIENT-001" });
    const r1 = await submitOfflineOrders([order], TENANT_A, 1, { storeId: 26 });
    const r2 = await submitOfflineOrders([{ ...order }], TENANT_A, 1, { storeId: 26 });
    expect(r1.results[0].success).toBe(true);
    expect(r1.results[0].replayed).toBe(false);
    expect(r2.results[0].success).toBe(true);
    expect(r2.results[0].replayed).toBe(true);
    expect(r2.results[0].billNo).toBe(r1.results[0].billNo);
    expect(r2.results[0].receivableAmount).toBe(774);
    expect(mocks.createSaleBill).toHaveBeenCalledTimes(1);
  });

  it("同幂等键但请求体不同 → PAYLOAD_MISMATCH（不覆盖首次结果、不二次开单）", async () => {
    const order = buildOrder({ idempotencyKey: "IDEM-002" });
    const r1 = await submitOfflineOrders([order], TENANT_A, 1);
    expect(r1.results[0].success).toBe(true);
    const r2 = await submitOfflineOrders(
      [buildOrder({ idempotencyKey: "IDEM-002", items: [buildOrderItem({ bottleQty: 12 })] })],
      TENANT_A,
      1
    );
    expect(r2.results[0].success).toBe(false);
    expect(r2.results[0].errorCode).toBe("PAYLOAD_MISMATCH");
    expect(r2.results[0].errorMsg).toContain("不同");
    expect(mocks.createSaleBill).toHaveBeenCalledTimes(1);
  });

  it("库存不足 → INSUFFICIENT_STOCK；失败释放幂等记录，同键可重试成功", async () => {
    mocks.createSaleBill
      .mockRejectedValueOnce(new AppError("库存不足，无法开单（SKU 1 可用库存 3，本单合计 6）", 409))
      .mockResolvedValueOnce(buildCreated());
    const order = buildOrder({ idempotencyKey: "IDEM-STOCK" });
    const r1 = await submitOfflineOrders([order], TENANT_A, 1);
    expect(r1.results[0].success).toBe(false);
    expect(r1.results[0].errorCode).toBe("INSUFFICIENT_STOCK");
    expect(r1.results[0].errorMsg).toContain("库存不足");

    const r2 = await submitOfflineOrders([order], TENANT_A, 1);
    expect(r2.results[0].success).toBe(true);
    expect(mocks.createSaleBill).toHaveBeenCalledTimes(2);
  });

  it("SKU 不存在 → SKU_UNAVAILABLE；错误隔离，其他订单仍成功", async () => {
    mocks.createSaleBill
      .mockRejectedValueOnce(new AppError("SKU不存在：999", 400))
      .mockResolvedValueOnce(buildCreated({ billNo: "XS20261219002" }));
    const orders = [
      buildOrder({ draftNo: "DRAFT-BAD", items: [buildOrderItem({ skuId: 999 })] }),
      buildOrder({ draftNo: "DRAFT-OK" }),
    ];
    const res = await submitOfflineOrders(orders, TENANT_A, 1);
    expect(res.totalCount).toBe(2);
    expect(res.successCount).toBe(1);
    expect(res.failureCount).toBe(1);
    expect(res.results[0]).toMatchObject({ success: false, errorCode: "SKU_UNAVAILABLE" });
    expect(res.results[1]).toMatchObject({ success: true, billNo: "XS20261219002" });
  });

  it("幂等键缺失 → IDEMPOTENCY_KEY_REQUIRED；明细为空 → INVALID_PAYLOAD；均不调用开单服务", async () => {
    const r1 = await submitOfflineOrders([{ items: [buildOrderItem()] } as any], TENANT_A, 1);
    expect(r1.results[0].success).toBe(false);
    expect(r1.results[0].errorCode).toBe("IDEMPOTENCY_KEY_REQUIRED");
    const r2 = await submitOfflineOrders([buildOrder({ draftNo: "DRAFT-NO-ITEMS", items: [] })], TENANT_A, 1);
    expect(r2.results[0].success).toBe(false);
    expect(r2.results[0].errorCode).toBe("INVALID_PAYLOAD");
    expect(r2.results[0].errorMsg).toContain("明细");
    expect(mocks.createSaleBill).not.toHaveBeenCalled();
  });

  it("认证上下文 storeId 优先：忽略订单体里的 storeId", async () => {
    await submitOfflineOrders([buildOrder({ storeId: 999 })], TENANT_A, 1, { storeId: 26, username: "cashier" });
    const arg = mocks.createSaleBill.mock.calls[0][0];
    expect(arg.storeId).toBe(26);
    expect(arg.operatorName).toBe("cashier");
  });

  it("租户隔离：同一幂等键在不同租户各自独立执行，幂等表查询/写入均带 tenant_id", async () => {
    const order = buildOrder({ idempotencyKey: "IDEM-SHARED" });
    await submitOfflineOrders([order], TENANT_A, 1);
    await submitOfflineOrders([order], TENANT_B, 2);
    // 第三路在 TENANT_A 重放：触发幂等记录的按租户读取（证明 SELECT WHERE 带 tenant_id）
    const replayA = await submitOfflineOrders([order], TENANT_A, 1);
    expect(replayA.results[0].replayed).toBe(true);
    expect(mocks.createSaleBill).toHaveBeenCalledTimes(2);
    expect(mocks.createSaleBill.mock.calls[0][0].tenantId).toBe(TENANT_A);
    expect(mocks.createSaleBill.mock.calls[1][0].tenantId).toBe(TENANT_B);
    const insertCall = mocks.queryWithTenant.mock.calls.find((c) => String(c[0]).includes("INSERT INTO t_sync_idempotency"))!;
    expect(String(insertCall[0])).toContain("tenant_id, action, idempotency_key");
    expect(insertCall[1][0]).toBe(TENANT_A);
    expect(insertCall[2]).toBe(TENANT_A);
    const selectCall = mocks.queryOneWithTenant.mock.calls.find((c) => String(c[0]).includes("FROM t_sync_idempotency"))!;
    expect(String(selectCall[0])).toContain("WHERE tenant_id = ? AND action = ? AND idempotency_key = ?");
    expect(selectCall[1][0]).toBe(TENANT_A);
    expect(selectCall[2]).toBe(TENANT_A);
  });

  it("真实单位字段透传：unit/quantity 别名/0 元赠送/自定义规格", async () => {
    mocks.createSaleBill.mockResolvedValueOnce(
      buildCreated({
        receivableAmount: 650,
        items: [
          { skuId: 1, skuName: "示例白酒", boxQty: 1, bottleQty: 6, totalBottleQty: 6, unitPrice: 100, subtotalAmount: 600, unit: "箱", priceType: "RETAIL" },
          { skuId: 1, skuName: "示例白酒", boxQty: 0, bottleQty: 1, totalBottleQty: 1, unitPrice: 0, subtotalAmount: 0, unit: "瓶", priceType: "RETAIL" },
        ],
      })
    );
    const order = buildOrder({
      idempotencyKey: "IDEM-UNIT",
      items: [
        { skuId: 1, unit: "箱", boxQty: 1, unitPrice: 100, subtotalAmount: 1, totalBottleQty: 1 },
        { skuId: 1, unit: "瓶", quantity: 1, unitPrice: 0, subtotalAmount: 0, totalBottleQty: 1 },
      ],
    });
    const res = await submitOfflineOrders([order], TENANT_A, 1);
    expect(res.results[0].success).toBe(true);
    const arg = mocks.createSaleBill.mock.calls[0][0];
    expect(arg.items[0]).toMatchObject({ unit: "箱", boxQty: 1, bottleQty: 0, unitPrice: 100, totalBottleQty: 0 });
    expect(arg.items[1]).toMatchObject({ unit: "瓶", boxQty: 0, bottleQty: 1, unitPrice: 0, totalBottleQty: 0 });
    expect(res.results[0].receivableAmount).toBe(650);
  });

  it("移动端真实 payload：inputUnit/inputQty 原样透传给 createSaleBill（不被 quantity 覆盖或丢弃）", async () => {
    // 复刻 app-mobile buildSaleOrderPayload()：unit=inputUnit、quantity=inputQty、bottleQty 同值，
    // 另带客户端 inputFactor/mainUnit/mainFactor/baseQty/amount/totalBottleQty 假快照（服务端不得信任）。
    const mobilePayloadItem = {
      skuId: 1,
      unit: "件",
      boxQty: 0,
      bottleQty: 5,
      quantity: 5,
      unitPrice: 50,
      priceType: "RETAIL",
      spec: "",
      barcode: "",
      remark: "",
      traceCodes: [],
      inputUnit: "件",
      inputQty: 5,
      inputFactor: 1,
      mainUnit: "盒",
      mainFactor: 1,
      baseQty: 1,
      amount: 1,
      isGift: false,
      totalBottleQty: 1,
      subtotalAmount: 1,
    };
    const order = buildOrder({ idempotencyKey: "IDEM-MOBILE-UNIT", items: [mobilePayloadItem] });
    const res = await submitOfflineOrders([order], TENANT_A, 1, { storeId: 26 });
    expect(res.results[0].success).toBe(true);
    const arg = mocks.createSaleBill.mock.calls[0][0];
    expect(arg.items[0]).toMatchObject({
      skuId: 1,
      unit: "件",
      inputUnit: "件",
      inputQty: 5,
      boxQty: 0,
      bottleQty: 5,
      unitPrice: 50,
      totalBottleQty: 0,
    });
    // 客户端假快照（mainFactor/baseQty/amount/subtotalAmount）不进入落账入参
    expect((arg.items[0] as any).mainFactor).toBeUndefined();
    expect((arg.items[0] as any).baseQty).toBeUndefined();
    expect((arg.items[0] as any).inputFactor).toBeUndefined();
    expect((arg.items[0] as any).subtotalAmount).toBeUndefined();
  });

  it("空订单列表 — 返回 totalCount=0", async () => {
    const res = await submitOfflineOrders([], TENANT_A, 1);
    expect(res.totalCount).toBe(0);
    expect(res.successCount).toBe(0);
    expect(res.failureCount).toBe(0);
    expect(res.results).toEqual([]);
    expect(mocks.queryWithTenant).not.toHaveBeenCalled();
    expect(mocks.createSaleBill).not.toHaveBeenCalled();
  });
});

// ==================== AppError 集成测试 ====================
describe("delta-sync.service - AppError 集成", () => {
  it("AppError 实例化带 statusCode", () => {
    const err = new AppError("测试错误", 409);
    expect(err.statusCode).toBe(409);
    expect(err.message).toBe("测试错误");
    expect(err.name).toBe("AppError");
  });
});
