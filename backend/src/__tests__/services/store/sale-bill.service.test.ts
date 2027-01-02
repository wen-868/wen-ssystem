import { describe, it, expect, vi, beforeEach } from "vitest";

const mocks = vi.hoisted(() => ({
  queryWithTenant: vi.fn(),
  queryOneWithTenant: vi.fn(),
  transaction: vi.fn(),
}));

vi.mock("../../../shared/db", () => ({
  queryWithTenant: mocks.queryWithTenant,
  queryOneWithTenant: mocks.queryOneWithTenant,
  transaction: mocks.transaction,
  pool: {},
}));

vi.mock("../../../shared/fulfillment", () => ({
  computeSellingPrice: vi.fn(),
  getPriceType: vi.fn(),
}));

vi.mock("../../../shared/trace-code", () => ({
  updateTraceCodesBySkuList: vi.fn(),
  verifyTraceCode: vi.fn(),
}));

vi.mock("../../../shared/id", () => ({
  makeBizNo: vi.fn(() => "XS20260815001"),
  makeToken: vi.fn(() => "token"),
}));

// S3-78：通知入口已收敛到「落库 + 推送」版（原 ../notification.service 重复写入器已删除）
vi.mock("../../../services/admin/notification-sender.service", () => ({
  sendNotificationWithPush: vi.fn().mockResolvedValue({ notificationId: 1, pushResults: [] }),
  sendNotification: vi.fn().mockResolvedValue(1),
}));

import { listSaleBills, getSaleBillDetail, createSaleBill } from "../../../services/store/sale-bill.service";

describe("store/sale-bill.service", () => {
  beforeEach(() => {
    vi.resetAllMocks();
  });

  it("listSaleBills：分页销售单列表", async () => {
    mocks.queryWithTenant.mockResolvedValueOnce([{ billNo: "XS001", receivableAmount: 100 }]);
    mocks.queryOneWithTenant.mockResolvedValueOnce({ total: 1 });
    const result = await listSaleBills({ page: 1, pageSize: 20, storeId: 1, keyword: "", collectionStatus: null, tenantId: "t1" });
    expect(result.total).toBe(1);
    expect(result.records[0].billNo).toBe("XS001");
  });

  it("getSaleBillDetail：返回销售单详情含明细", async () => {
    mocks.queryOneWithTenant.mockResolvedValueOnce({ billNo: "XS001", receivableAmount: 100 });
    mocks.queryWithTenant.mockResolvedValueOnce([{ skuId: 1, skuName: "酒", totalBottleQty: 2 }]);
    const detail = await getSaleBillDetail("XS001", "t1");
    expect(detail?.billNo).toBe("XS001");
    expect(detail?.items).toHaveLength(1);
  });

  it("getSaleBillDetail：单不存在返回 null", async () => {
    mocks.queryOneWithTenant.mockResolvedValueOnce(null);
    expect(await getSaleBillDetail("NOPE", "t1")).toBeNull();
  });

  it("createSaleBill：明细 INSERT 显式带 tenant_id（B-2b 修复点 1）", async () => {
    mocks.queryOneWithTenant
      .mockResolvedValueOnce({ id: 5, name: "张三", mobile: "13800000001", customer_type: "RETAIL" })
      .mockResolvedValueOnce({
        sku_name: "示例白酒", volume: "500ml", packaging: "瓶装",
        base_unit: "瓶", barcode: "6900000000001",
        retail_price: 100, wholesale_price: 80, store_price: 90,
      });
    const mockConn = { execute: vi.fn().mockResolvedValue([{}]) };
    mocks.transaction.mockImplementation(async (cb: any) => cb(mockConn));

    await createSaleBill({
      storeId: 1,
      customerId: 5,
      discountAmount: 0,
      roundingAmount: 0,
      saleType: "CASH",
      items: [{ skuId: 1, boxQty: 1, bottleQty: 6, totalBottleQty: 6 }],
      userId: 1,
      tenantId: "t1",
    });

    const itemInsert = mockConn.execute.mock.calls.find((call: any[]) => String(call[0]).includes("t_sale_bill_item"));
    expect(itemInsert).toBeDefined();
    expect(String(itemInsert![0])).toMatch(/tenant_id/);
    expect(itemInsert![1][itemInsert![1].length - 1]).toBe("t1");
  });

  it("createSaleBill：到店自提直接进入 COLLECTION_PENDING，不进入仓库流转", async () => {
    mocks.queryOneWithTenant
      .mockResolvedValueOnce({ id: 5, name: "散客", mobile: "", customer_type: "RETAIL" })
      .mockResolvedValueOnce({
        sku_name: "示例白酒", volume: "500ml", packaging: "瓶装",
        base_unit: "瓶", barcode: "6900000000001",
        retail_price: 100, wholesale_price: 80, store_price: 90,
      });
    const mockConn = { execute: vi.fn().mockResolvedValue([{}]), query: vi.fn().mockResolvedValue([[]]) };
    mocks.transaction.mockImplementation(async (cb: any) => cb(mockConn));

    const res = await createSaleBill({
      storeId: 1,
      customerId: 5,
      discountAmount: 0,
      roundingAmount: 0,
      saleType: "CASH",
      fulfillmentType: "PICKUP",
      items: [{ skuId: 1, boxQty: 0, bottleQty: 1, totalBottleQty: 1 }],
      userId: 1,
      tenantId: "t1",
    });

    expect(res.fulfillmentStatus).toBe("COLLECTION_PENDING");
    const billInsert = mockConn.execute.mock.calls.find((call: any[]) =>
      String(call[0]).includes("INSERT INTO t_sale_bill ("));
    expect(billInsert).toBeDefined();
    expect(billInsert![1][billInsert![1].length - 1]).toBe("COLLECTION_PENDING");
    // 自提单不生成仓库收单通知（正常配送路径仍进入待仓库队列）。
    expect(
      mockConn.execute.mock.calls.some((call: any[]) =>
        String(call[0]).includes("t_notification") && String(call[1]).includes("WAREHOUSE_PENDING")),
    ).toBe(false);
  });

  it("createSaleBill：服务端按数据库单位链重算金额，不信任前端 totalBottleQty/mainFactor", async () => {
    mocks.queryWithTenant.mockResolvedValueOnce([
      { skuId: 1, skuName: "饮料", baseUnit: "盒", boxUnit: "件", boxRatio: 120, unitName: "支", ratio: 1, isBase: 0, sortNo: 1 },
      { skuId: 1, skuName: "饮料", baseUnit: "盒", boxUnit: "件", boxRatio: 120, unitName: "盒", ratio: 10, isBase: 1, sortNo: 0 },
      { skuId: 1, skuName: "饮料", baseUnit: "盒", boxUnit: "件", boxRatio: 120, unitName: "件", ratio: 120, isBase: 0, sortNo: 2 },
    ]);
    mocks.queryOneWithTenant
      .mockResolvedValueOnce({ id: 5, name: "张三", mobile: "13800000001", customer_type: "RETAIL" })
      .mockResolvedValueOnce({
        sku_name: "饮料", volume: "", packaging: "",
        base_unit: "盒", barcode: "6900000000001",
        retail_price: 50, wholesale_price: 50, store_price: 50,
      });
    const mockConn = { execute: vi.fn().mockResolvedValue([{}]) };
    mocks.transaction.mockImplementation(async (cb: any) => cb(mockConn));

    await createSaleBill({
      storeId: 1,
      customerId: 5,
      discountAmount: 0,
      roundingAmount: 0,
      saleType: "CASH",
      items: [{
        skuId: 1, boxQty: 0, bottleQty: 0, totalBottleQty: 1, mainFactor: 999,
        inputUnit: "件", inputQty: 5, unitPrice: 50,
      }],
      userId: 1,
      tenantId: "t1",
    });

    const itemInsert = mockConn.execute.mock.calls.find((call: any[]) => String(call[0]).includes("t_sale_bill_item"));
    expect(itemInsert![1][8]).toBe(600); // total_bottle_qty 基准数量 = 5件×120支
    expect(itemInsert![1][11]).toBe(3000); // subtotal = 50元/盒 × 60盒
  });

  it("自定义单位 瓢/桶 全链路写入并回读快照（5瓢=35滴，96元/桶=¥70）", async () => {
    mocks.queryWithTenant.mockResolvedValueOnce([
      { skuId: 1, skuName: "酱油", baseUnit: "桶", boxUnit: "桶", boxRatio: 48, unitName: "滴", ratio: 1, isBase: 0, sortNo: 1 },
      { skuId: 1, skuName: "酱油", baseUnit: "桶", boxUnit: "桶", boxRatio: 48, unitName: "瓢", ratio: 7, isBase: 0, sortNo: 2 },
      { skuId: 1, skuName: "酱油", baseUnit: "桶", boxUnit: "桶", boxRatio: 48, unitName: "桶", ratio: 48, isBase: 1, sortNo: 0 },
    ]);
    mocks.queryOneWithTenant
      .mockResolvedValueOnce({ id: 5, name: "张三", mobile: "13800000001", customer_type: "RETAIL" })
      .mockResolvedValueOnce({
        sku_name: "酱油", volume: "", packaging: "",
        base_unit: "桶", barcode: "6900000000002",
        retail_price: 96, wholesale_price: 96, store_price: 96,
      });
    const mockConn = { execute: vi.fn().mockResolvedValue([{}]) };
    mocks.transaction.mockImplementation(async (cb: any) => cb(mockConn));

    await createSaleBill({
      storeId: 1,
      customerId: 5,
      discountAmount: 0,
      roundingAmount: 0,
      saleType: "CASH",
      items: [{
        skuId: 1, boxQty: 0, bottleQty: 0, totalBottleQty: 0,
        inputUnit: "瓢", inputQty: 5, unitPrice: 96,
      }],
      userId: 1,
      tenantId: "t1",
    });

    const itemInsert = mockConn.execute.mock.calls.find((call: any[]) => String(call[0]).includes("t_sale_bill_item"));
    expect(String(itemInsert![0])).toContain("input_unit");
    expect(itemInsert![1][8]).toBe(35); // 5瓢 × 7滴
    expect(itemInsert![1][11]).toBe(70); // 96元/桶 × 35滴 / 48滴
    expect(itemInsert![1][15]).toBe("瓢");
    expect(itemInsert![1][16]).toBe(5);
    expect(itemInsert![1][17]).toBe(7);
    expect(itemInsert![1][18]).toBe("桶");
    expect(itemInsert![1][19]).toBe(48);
    expect(itemInsert![1][20]).toBe(35);

    // 回读：服务端详情查询必须返回录入单位/数量/因子/主单位/基准数量快照
    mocks.queryOneWithTenant.mockResolvedValueOnce({
      billNo: "XS20260815001", storeId: 1, receivableAmount: 70, goodsAmount: 70,
    });
    mocks.queryWithTenant.mockResolvedValueOnce([{
      skuId: 1, skuName: "酱油", unit: "桶", boxQty: 0, bottleQty: 35, totalBottleQty: 35,
      unitPrice: 96, subtotalAmount: 70, inputUnit: "瓢", inputQty: 5,
      factorSnapshot: 7, mainUnit: "桶", mainFactor: 48, baseQty: 35,
    }]);
    mocks.queryWithTenant.mockResolvedValueOnce([
      { skuId: 1, skuName: "酱油", baseUnit: "桶", boxUnit: "桶", boxRatio: 48, unitName: "滴", ratio: 1, isBase: 0, sortNo: 1 },
      { skuId: 1, skuName: "酱油", baseUnit: "桶", boxUnit: "桶", boxRatio: 48, unitName: "瓢", ratio: 7, isBase: 0, sortNo: 2 },
      { skuId: 1, skuName: "酱油", baseUnit: "桶", boxUnit: "桶", boxRatio: 48, unitName: "桶", ratio: 48, isBase: 1, sortNo: 0 },
    ]);
    const detail = await getSaleBillDetail("XS20260815001", "t1");
    const itemSql = mocks.queryWithTenant.mock.calls.find((call: any[]) => String(call[0]).includes("FROM t_sale_bill_item"));
    expect(String(itemSql![0])).toContain("input_unit AS inputUnit");
    expect(detail?.items[0]).toMatchObject({
      inputUnit: "瓢", inputQty: 5, factorSnapshot: 7, mainUnit: "桶", mainFactor: 48, baseQty: 35,
      totalBottleQty: 35, subtotalAmount: 70,
    });
    expect(detail?.items[0].units.map((u: any) => [u.name, u.baseFactor])).toEqual([
      ["滴", 1], ["瓢", 7], ["桶", 48],
    ]);
  });
});
