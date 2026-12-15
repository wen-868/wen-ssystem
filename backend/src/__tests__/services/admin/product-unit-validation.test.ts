import { describe, it, expect, vi, beforeEach } from "vitest";

const mocks = vi.hoisted(() => ({
  queryOneWithTenant: vi.fn(),
  queryWithTenant: vi.fn(),
}));

vi.mock("../../../shared/db", () => ({
  queryWithTenant: mocks.queryWithTenant,
  queryOneWithTenant: mocks.queryOneWithTenant,
  transaction: vi.fn(),
}));
vi.mock("../../../shared/redis-cache", () => ({
  cacheGet: vi.fn(),
  CacheKeys: { PRODUCT_DETAIL: "product:detail" },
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

import { addSkuUnit, updateSkuUnit } from "../../../services/admin/product.service";

describe("product unit factor validation", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.queryOneWithTenant.mockResolvedValue({ id: 1, is_base: 0 });
  });

  it.each([0, -5])("拒绝非正数换算因子 %s", async (ratio) => {
    await expect(addSkuUnit(1, { unitName: "盒", ratio }, "t1")).rejects.toMatchObject({ statusCode: 400 });
    await expect(updateSkuUnit(1, 2, { ratio }, "t1")).rejects.toMatchObject({ statusCode: 400 });
  });

  it("拒绝小数换算因子 10.5", async () => {
    await expect(addSkuUnit(1, { unitName: "盒", ratio: 10.5 }, "t1")).rejects.toMatchObject({ statusCode: 400 });
    await expect(updateSkuUnit(1, 2, { ratio: 10.5 }, "t1")).rejects.toMatchObject({ statusCode: 400 });
  });

  it("主单位为中间单位时遗留 box_ratio 按 1 maxUnit = N mainUnit 写入", async () => {
    mocks.queryOneWithTenant.mockResolvedValueOnce({ id: 2, is_base: 0 });
    mocks.queryWithTenant.mockImplementation(async (sql: string) => {
      if (String(sql).includes("FROM t_product_sku_unit")) {
        return [
          { unit_name: "支", ratio: 1, barcode: null, is_base: 0 },
          { unit_name: "盒", ratio: 10, barcode: null, is_base: 1 },
          { unit_name: "件", ratio: 120, barcode: "690001", is_base: 0 },
        ];
      }
      return { affectedRows: 1 };
    });
    await updateSkuUnit(1, 2, { ratio: 10 }, "t1");
    const legacyUpdate = mocks.queryWithTenant.mock.calls.find((call: any[]) => String(call[0]).includes("SET base_unit = ?"));
    expect(legacyUpdate).toBeTruthy();
    expect(legacyUpdate![1].slice(0, 3)).toEqual(["盒", "件", 12]);
  });

  it("非整除自定义单位链保留小数 box_ratio（件=25 / 盒=10 ⇒ 2.5）", async () => {
    mocks.queryOneWithTenant.mockResolvedValueOnce({ id: 2, is_base: 0 });
    mocks.queryWithTenant.mockImplementation(async (sql: string) => {
      if (String(sql).includes("FROM t_product_sku_unit")) {
        return [
          { unit_name: "支", ratio: 1, barcode: null, is_base: 0 },
          { unit_name: "盒", ratio: 10, barcode: null, is_base: 1 },
          { unit_name: "件", ratio: 25, barcode: null, is_base: 0 },
        ];
      }
      return { affectedRows: 1 };
    });
    await updateSkuUnit(1, 2, { ratio: 10 }, "t1");
    const legacyUpdate = mocks.queryWithTenant.mock.calls.find((call: any[]) => String(call[0]).includes("SET base_unit = ?"));
    expect(legacyUpdate).toBeTruthy();
    expect(legacyUpdate![1].slice(0, 3)).toEqual(["盒", "件", 2.5]);
  });
});
