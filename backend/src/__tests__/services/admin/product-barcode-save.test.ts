import { describe, it, expect, vi, beforeEach } from "vitest";

const mocks = vi.hoisted(() => ({
  queryWithTenant: vi.fn(),
  queryOneWithTenant: vi.fn(),
  transaction: vi.fn(),
  cacheGet: vi.fn(),
}));

vi.mock("../../../shared/db", () => ({
  queryWithTenant: mocks.queryWithTenant,
  queryOneWithTenant: mocks.queryOneWithTenant,
  transaction: mocks.transaction,
}));
vi.mock("../../../shared/redis-cache", () => ({
  cacheGet: mocks.cacheGet,
  CacheKeys: { PRODUCT_DETAIL: "product:detail" },
}));
vi.mock("../../../shared/product-sync", () => ({
  syncProductFullChain: vi.fn(),
  syncProductStatus: vi.fn(),
  syncProductPrice: vi.fn(),
}));
vi.mock("../../../shared/field-sync", () => ({
  detectChangedFields: vi.fn(() => []),
  syncChangedFields: vi.fn(),
}));
vi.mock("../../../shared/id", () => ({ makeBizNo: vi.fn(() => "NO1") }));
vi.mock("../../../shared/logger", () => ({
  default: { info: vi.fn(), warn: vi.fn(), error: vi.fn() },
}));

import { updateProduct, updateSkuBarcode } from "../../../services/admin/product.service";

describe("商品条码保存", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.queryWithTenant.mockResolvedValue({ affectedRows: 1 });
    mocks.queryOneWithTenant.mockResolvedValue({ id: 1 });
  });

  it("只修改条码时 updateProduct 也不能提前 return", async () => {
    mocks.queryOneWithTenant
      .mockResolvedValueOnce({ id: 1, name: "示例白酒" })
      .mockResolvedValueOnce({ id: 101 });
    await updateProduct(1, { barcode: " 6951234567890 " }, "t1");
    expect(mocks.queryWithTenant).toHaveBeenCalledWith(
      "UPDATE t_product_sku SET barcode = ?, updated_at = NOW() WHERE id = ? AND tenant_id = ?",
      ["6951234567890", 101, "t1"],
      "t1",
    );
    expect(mocks.queryWithTenant).toHaveBeenCalledWith(
      "UPDATE t_product_sku_unit SET barcode = ? WHERE sku_id = ? AND is_base = 1 AND tenant_id = ?",
      ["6951234567890", 101, "t1"],
      "t1",
    );
  });

  it("updateSkuBarcode 同步 SKU 与基础单位行并带租户条件", async () => {
    await updateSkuBarcode(101, " 6951234567890 ", "t1");
    expect(mocks.queryWithTenant).toHaveBeenCalledWith(
      "UPDATE t_product_sku SET barcode = ?, updated_at = NOW() WHERE id = ? AND tenant_id = ?",
      ["6951234567890", 101, "t1"],
      "t1",
    );
    expect(mocks.queryWithTenant).toHaveBeenCalledWith(
      "UPDATE t_product_sku_unit SET barcode = ? WHERE sku_id = ? AND is_base = 1 AND tenant_id = ?",
      ["6951234567890", 101, "t1"],
      "t1",
    );
  });
});
