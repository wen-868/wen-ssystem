import { describe, it, expect, vi, beforeEach } from "vitest";

const mocks = vi.hoisted(() => ({ queryWithTenant: vi.fn() }));
vi.mock("../../shared/db", () => ({ queryWithTenant: mocks.queryWithTenant }));

import {
  loadSkuUnitContexts,
  resolveSkuLine,
  resolveBaseUnitCost,
  getSkuUnitContext,
  attachUnitChainsToItems,
} from "../../shared/unit-calc";

const UNIT_ROWS = [
  { skuId: 1, skuName: "饮料", baseUnit: "盒", boxUnit: "件", boxRatio: 120, unitName: "支", ratio: 1, isBase: 0, sortNo: 1 },
  { skuId: 1, skuName: "饮料", baseUnit: "盒", boxUnit: "件", boxRatio: 120, unitName: "盒", ratio: 10, isBase: 1, sortNo: 0 },
  { skuId: 1, skuName: "饮料", baseUnit: "盒", boxUnit: "件", boxRatio: 120, unitName: "件", ratio: 120, isBase: 0, sortNo: 2 },
];

describe("server unit-calc 动态单位链", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.queryWithTenant.mockResolvedValue(UNIT_ROWS);
  });

  it("从 t_product_sku_unit 读取任意单位链并识别主单位/基准单位", async () => {
    const map = await loadSkuUnitContexts([1], "t1");
    const ctx = getSkuUnitContext(map, 1);
    expect(ctx.mainUnit).toBe("盒");
    expect(ctx.mainFactor).toBe(10);
    expect(ctx.baseUnit).toBe("支");
    expect(ctx.boxUnit).toBe("件");
    expect(ctx.units.map((u) => [u.name, u.baseFactor])).toEqual([
      ["支", 1],
      ["盒", 10],
      ["件", 120],
    ]);
  });

  it("录 5 件 = 600 支 = 60 盒，50 元/盒 → ¥3,000", async () => {
    const map = await loadSkuUnitContexts([1], "t1");
    const ctx = getSkuUnitContext(map, 1);
    const resolved = resolveSkuLine(ctx, { inputUnit: "件", inputQty: 5, totalBottleQty: 1 }, 50);
    expect(resolved.baseQty).toBe(600);
    expect(resolved.amount).toBe(3000);
    // 前端传的 totalBottleQty/mainFactor 不被信任
    expect(resolveSkuLine(ctx, { inputUnit: "件", inputQty: 5 }, 50).baseQty).toBe(600);
  });

  it("入库成本按主单位价 ÷ 主单位因子换算到基准单位", async () => {
    const map = await loadSkuUnitContexts([1], "t1");
    const ctx = getSkuUnitContext(map, 1);
    expect(resolveBaseUnitCost(ctx, 50)).toBe(5);
  });

  it("兼容旧 boxQty + bottleQty 时使用数据库最大组合单位因子", async () => {
    const map = await loadSkuUnitContexts([1], "t1");
    const ctx = getSkuUnitContext(map, 1);
    const resolved = resolveSkuLine(ctx, { boxQty: 1, bottleQty: 0 }, 50);
    expect(resolved.baseQty).toBe(120);
    expect(resolved.amount).toBe(600);
  });

  it("详情行回读完整单位链并保留已落库快照", async () => {
    mocks.queryWithTenant.mockResolvedValueOnce(UNIT_ROWS);
    const items = await attachUnitChainsToItems([
      { skuId: 1, inputUnit: "件", inputQty: 5, factorSnapshot: 120, mainUnit: "盒", mainFactor: 10, baseQty: 600 },
    ], "t1");
    expect(items[0]).toMatchObject({
      inputUnit: "件", inputQty: 5, factorSnapshot: 120, mainUnit: "盒", mainFactor: 10, baseQty: 600,
    });
    expect(items[0].units.map((u: any) => [u.name, u.baseFactor])).toEqual([
      ["支", 1], ["盒", 10], ["件", 120],
    ]);
  });
});
