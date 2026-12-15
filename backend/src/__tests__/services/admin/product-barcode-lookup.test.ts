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
}));
vi.mock("../../../shared/redis-cache", () => ({
  cacheGet: vi.fn(),
  CacheKeys: { PRODUCT_DETAIL: "product:detail", products: () => "products" },
}));
vi.mock("../../../shared/product-sync", () => ({
  syncProductFullChain: vi.fn(),
  syncProductStatus: vi.fn(),
  syncProductPrice: vi.fn(),
}));
vi.mock("../../../shared/field-sync", () => ({
  detectChangedFields: vi.fn(),
  syncChangedFields: vi.fn(),
}));
vi.mock("../../../shared/id", () => ({ makeBizNo: vi.fn(() => "NO1") }));
vi.mock("../../../shared/logger", () => ({
  default: { info: vi.fn(), warn: vi.fn(), error: vi.fn() },
}));

import {
  findProductByExactBarcode,
  normalizeBarcodeCandidates,
} from "../../../services/admin/product.service";

const PRODUCT_ROW = {
  spuId: 7,
  skuId: 41,
  skuCode: "SKU-123456789012",
  skuName: "验收酒 500ml",
  name: "验收酒",
  barcode: "6901000000041",
  boxBarcode: "16901000000048",
  retailPrice: "100.00",
  availableQty: 12,
};

describe("admin/product.service - 扫码精确条码查询", () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it("空白剥离并展开 UPC-A(12) / EAN-13(前置0) 候选", () => {
    expect(normalizeBarcodeCandidates(" 1234 5678 9012 ")).toEqual([
      "123456789012",
      "0123456789012",
    ]);
    expect(normalizeBarcodeCandidates("0123456789012")).toEqual([
      "0123456789012",
      "123456789012",
    ]);
    expect(normalizeBarcodeCandidates("  \t")).toEqual([]);
    expect(normalizeBarcodeCandidates("ABC-001")).toEqual(["ABC-001"]);
  });

  it("仅按主条码/箱条码/单位条码精确匹配，不按名称或 SKU 编码模糊匹配", async () => {
    mocks.queryWithTenant
      .mockResolvedValueOnce([{ skuId: 41 }])
      .mockResolvedValueOnce([PRODUCT_ROW]);

    const row = await findProductByExactBarcode(" 0123456789012 ", "t1");

    expect(row).toMatchObject({ skuId: 41, skuCode: "SKU-123456789012" });
    const [matchSql, matchParams, matchTenant] = mocks.queryWithTenant.mock.calls[0];
    const sql = String(matchSql);
    expect(sql).toContain("TRIM(COALESCE(s.barcode, '')) IN");
    expect(sql).toContain("TRIM(COALESCE(s.box_barcode, '')) IN");
    expect(sql).toContain("t_product_sku_unit");
    expect(sql).toContain("TRIM(COALESCE(bu.barcode, '')) IN");
    expect(sql).not.toContain("LIKE");
    expect(sql).not.toContain("p.name");
    expect(sql).not.toContain("s.sku_code");
    expect(matchParams).toEqual([
      "t1",
      "0123456789012",
      "123456789012",
      "0123456789012",
      "123456789012",
      "0123456789012",
      "123456789012",
    ]);
    expect(matchTenant).toBe("t1");

    const [detailSql, detailParams] = mocks.queryWithTenant.mock.calls[1];
    expect(String(detailSql)).toContain("WHERE s.id = ? AND p.tenant_id = ?");
    expect(detailParams).toEqual([41, "t1"]);
  });

  it("多条 SKU 精确命中冲突 ⇒ fail-closed 返回 null 且不再查详情", async () => {
    mocks.queryWithTenant.mockResolvedValueOnce([{ skuId: 41 }, { skuId: 42 }]);
    const row = await findProductByExactBarcode("6901000000041", "t1");
    expect(row).toBeNull();
    expect(mocks.queryWithTenant).toHaveBeenCalledTimes(1);
  });

  it("无精确命中 ⇒ 返回 null（即使名称/SKU 编码包含该数字）", async () => {
    mocks.queryWithTenant.mockResolvedValueOnce([]);
    const row = await findProductByExactBarcode("123456789012", "t1");
    expect(row).toBeNull();
    expect(mocks.queryWithTenant).toHaveBeenCalledTimes(1);
  });

  it("空条码直接返回 null，不发查询", async () => {
    const row = await findProductByExactBarcode("   ", "t1");
    expect(row).toBeNull();
    expect(mocks.queryWithTenant).not.toHaveBeenCalled();
  });
});
