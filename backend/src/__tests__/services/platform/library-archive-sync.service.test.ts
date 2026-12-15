import { describe, it, expect, vi, beforeEach } from "vitest";

const mocks = vi.hoisted(() => ({
  query: vi.fn(),
  queryOne: vi.fn(),
  transaction: vi.fn(),
  connQuery: vi.fn(),
  connQueryOne: vi.fn(),
  connExecute: vi.fn(),
}));

vi.mock("../../../shared/db", () => ({
  query: mocks.query,
  queryOne: mocks.queryOne,
  transaction: mocks.transaction,
  connQuery: mocks.connQuery,
  connQueryOne: mocks.connQueryOne,
  connExecute: mocks.connExecute,
}));

import {
  runLibraryArchiveSync,
  type LibraryArchiveSyncResult,
} from "../../../services/platform/library-archive-sync.service";

const TENANT = "product-archive";

interface WriteCall {
  sql: string;
  params: unknown[];
}

let sourceSpus: any[] = [];
let categories: any[] = [];
let sourceSkus: any[] = [];
let sourceUnits: any[] = [];
let mappedSpus: any[] = [];
let mappedLibrarySpu: any = null;
let mappedLibrarySku: any = null;
let barcodeOwner: any = null;
let existingBrand: any = { id: 9, name: "茅台" };
let writes: WriteCall[] = [];

function isWrite(sql: string): boolean {
  return /^\s*(INSERT|UPDATE|DELETE|REPLACE)/i.test(sql);
}

function writtenRows(table: string): WriteCall[] {
  return writes.filter((item) => new RegExp(`^\\s*INSERT\\s+INTO\\s+${table}\\b`, "i").test(item.sql));
}

function insertParamIndex(call: WriteCall, table: string, column: string): number {
  const sql = call.sql.replace(/\r\n/g, "\n").replace(/\s+/g, " ").trim();
  const head = /^(?:INSERT\s+(?:IGNORE\s+)?INTO)\s+(\w+)\s*\(([^)]*)\)\s*VALUES\s*\(/i.exec(sql);
  expect(head, `无法解析 INSERT：${sql}`).not.toBeNull();
  const columns = head![2].split(",").map((c) => c.trim());
  const valuesStart = (head![0] as string).length;
  const rest = sql.slice(valuesStart);
  let depth = 1;
  let current = "";
  const tokens: string[] = [];
  for (const ch of rest) {
    if (ch === "(") depth += 1;
    if (ch === ")") {
      depth -= 1;
      if (depth === 0) {
        tokens.push(current.trim());
        break;
      }
    }
    if (ch === "," && depth === 1) {
      tokens.push(current.trim());
      current = "";
      continue;
    }
    current += ch;
  }
  let paramIndex = 0;
  let target: number | null = null;
  tokens.forEach((token, i) => {
    const marks = (token.match(/\?/g) ?? []).length;
    if (marks > 0 && columns[i] === column) target = paramIndex;
    paramIndex += marks;
  });
  expect(target, `INSERT ${table} 缺少列 ${column}`).not.toBeNull();
  return target as number;
}

function writtenValue(table: string, column: string, rowIndex = 0): unknown {
  const rows = writtenRows(table);
  expect(rows[rowIndex], `缺少 ${table} 插入`).toBeTruthy();
  return rows[rowIndex].params[insertParamIndex(rows[rowIndex], table, column)];
}

function expectWriteParamCountsMatch() {
  for (const write of writes) {
    const placeholders = (write.sql.match(/\?/g) ?? []).length;
    expect(
      placeholders,
      `SQL 占位符数 ${placeholders} 与参数数 ${write.params.length} 不一致：${write.sql}`,
    ).toBe(write.params.length);
  }
}

beforeEach(() => {
  vi.clearAllMocks();
  writes = [];
  existingBrand = { id: 9, name: "茅台" };
  mappedLibrarySpu = null;
  mappedLibrarySku = null;
  barcodeOwner = null;

  categories = [
    { id: 10, name: "白酒", parentId: null },
    { id: 11, name: "酱香型", parentId: 10 },
  ];
  sourceSpus = [
    {
      id: 101,
      spuCode: "SPU-ARCHIVE-101",
      name: "飞天茅台 53度",
      categoryId: 11,
      brandId: 21,
      brand: "茅台",
      brandName: "茅台",
      brandLogo: "https://example.test/brand-logo.png",
      brandDescription: "贵州茅台品牌档案",
      brandSortNo: 8,
      brandStatus: 1,
      unit: "盒",
      specs: "500ml×6盒/箱",
      alcoholContent: "53",
      origin: "贵州仁怀",
      mainImage: "https://example.test/main.jpg",
      imageUrls: ["https://example.test/1.jpg"],
      saleChannels: ["MINIAPP", "STORE"],
      marketingTags: ["HOT", "RECOMMEND"],
      sortNo: 5,
      isNew: 1,
      isRecommend: 1,
      shelfLifeOn: 1,
      batchOn: 1,
      description: "商品简介",
      detail: "<p>商品详情</p>",
      status: "ON_SALE",
      enabled: 1,
    },
  ];
  sourceSkus = [
    {
      id: 201,
      spuId: 101,
      skuCode: "SKU-201",
      barcode: "6900000000201",
      boxBarcode: "6900000001201",
      skuName: "500ml 单支",
      legacySkuName: "500ml 单支（旧字段）",
      skuImage: "https://example.test/sku.jpg",
      volume: "500ml",
      packaging: "单支",
      baseUnit: "盒",
      legacyUnit: "瓶",
      boxUnit: "件",
      boxRatio: 12,
      temperature: "CHILLED",
      traceEnabled: 1,
      warningThreshold: 15,
      safetyStock: 20,
      status: 1,
      costPrice: "30.00",
      skuCostPrice: "28.00",
      retailPrice: "50.00",
      wholesalePrice: "45.00",
      storePrice: "50.00",
      miniappPrice: "49.90",
    },
  ];
  sourceUnits = [
    { id: 1, skuId: 201, unitName: "支", ratio: 1, barcode: "6900000000101", retailPrice: 5, wholesalePrice: null, storePrice: null, miniappPrice: null, isBase: 0, sortNo: 1 },
    { id: 2, skuId: 201, unitName: "盒", ratio: 10, barcode: "6900000000201", retailPrice: 50, wholesalePrice: 45, storePrice: 50, miniappPrice: 49.9, isBase: 1, sortNo: 2 },
    { id: 3, skuId: 201, unitName: "件", ratio: 120, barcode: "6900000001201", retailPrice: 600, wholesalePrice: 540, storePrice: 600, miniappPrice: 599, isBase: 0, sortNo: 3 },
  ];
  mappedSpus = [];

  mocks.queryOne.mockImplementation(async (sql: string) => {
    if (sql.includes("FROM t_tenant WHERE id")) return { id: TENANT };
    return null;
  });

  mocks.query.mockImplementation(async (sql: string, params: unknown[] = []) => {
    if (isWrite(sql)) {
      writes.push({ sql, params });
      if (sql.includes("INSERT INTO t_library_archive_sync_run")) {
        // 真实 mysql2 的 INSERT 返回 ResultSetHeader 对象；单测也按真实形态返回，防止只适配数组 mock。
        return { insertId: 77, affectedRows: 1 };
      }
      return [{ affectedRows: 1 }];
    }
    if (sql.includes("FROM t_product_sku_unit")) return sourceUnits;
    if (sql.includes("FROM t_product_sku s")) return sourceSkus;
    if (sql.includes("FROM t_product_category")) return categories;
    if (sql.includes("FROM t_product_spu p")) return sourceSpus;
    if (sql.includes("FROM t_library_spu")) return mappedSpus;
    return [];
  });

  mocks.transaction.mockImplementation(async (runner: any) => runner({}));
  mocks.connQuery.mockImplementation(async () => []);
  mocks.connQueryOne.mockImplementation(async (_conn: unknown, sql: string) => {
    if (sql.includes("FROM t_library_brand WHERE name")) return existingBrand;
    if (sql.includes("FROM t_library_spu WHERE source_tenant_id")) return mappedLibrarySpu;
    if (sql.includes("FROM t_library_sku WHERE source_tenant_id")) return mappedLibrarySku;
    if (sql.includes("FROM t_library_sku WHERE barcode")) return barcodeOwner;
    return null;
  });
  mocks.connExecute.mockImplementation(async (_conn: unknown, sql: string, params: unknown[] = []) => {
    writes.push({ sql, params });
    if (sql.includes("INSERT INTO t_library_spu")) return [{ insertId: 301, affectedRows: 1 }, undefined];
    if (sql.includes("INSERT INTO t_library_sku")) return [{ insertId: 401, affectedRows: 1 }, undefined];
    return [{ insertId: 500 + writes.length, affectedRows: 1 }, undefined];
  });
});

describe("library-archive-sync.service", () => {
  it("完整同步名称、品牌、分类路径、产地、规格、多单位链和单位价格", async () => {
    const result: LibraryArchiveSyncResult = await runLibraryArchiveSync({
      triggerType: "MANUAL",
      operatorName: "档案管理员",
    });

    expect(result.status).toBe("SUCCESS");
    expect(result.runId).toBe(77);
    expect(result.totalSpus).toBe(1);
    expect(result.syncedSpus).toBe(1);
    expect(result.totalSkus).toBe(1);
    expect(result.syncedSkus).toBe(1);
    expect(result.conflicts).toBe(0);

    const spuRows = writtenRows("t_library_spu");
    expect(spuRows).toHaveLength(1);
    expect(writtenValue("t_library_spu", "name")).toBe("飞天茅台 53度");
    expect(writtenValue("t_library_spu", "brand_id")).toBe(9);
    expect(writtenValue("t_library_spu", "category_name")).toBe("酱香型");
    expect(writtenValue("t_library_spu", "category_path")).toBe("白酒 / 酱香型");
    expect(writtenValue("t_library_spu", "origin")).toBe("贵州仁怀");
    expect(writtenValue("t_library_spu", "alcohol_content")).toBe("53");
    expect(writtenValue("t_library_spu", "sale_channels")).toContain("MINIAPP");
    expect(writtenValue("t_library_spu", "sale_channels")).toContain("STORE");
    expect(writtenValue("t_library_spu", "marketing_tags")).toContain("HOT");
    expect(writtenValue("t_library_spu", "sort_no")).toBe(5);
    expect(writtenValue("t_library_spu", "is_new")).toBe(1);
    expect(writtenValue("t_library_spu", "is_recommend")).toBe(1);
    expect(writtenValue("t_library_spu", "enabled")).toBe(1);
    expect(writtenValue("t_library_spu", "shelf_life_on")).toBe(1);
    expect(writtenValue("t_library_spu", "batch_on")).toBe(1);
    expect(writtenValue("t_library_spu", "specs")).toBe("500ml×6盒/箱");
    expect(writtenValue("t_library_spu", "unit")).toBe("盒");
    expect(writtenValue("t_library_spu", "source_spu_code")).toBe("SPU-ARCHIVE-101");
    expect(writtenValue("t_library_spu", "source_tenant_id")).toBe(TENANT);
    expect(writtenValue("t_library_spu", "source_spu_id")).toBe(101);
    expect(String(writtenValue("t_library_spu", "properties"))).toContain('"alcoholContent":"53"');
    expect(String(writtenValue("t_library_spu", "properties"))).toContain('"origin":"贵州仁怀"');

    const skuRows = writtenRows("t_library_sku");
    expect(skuRows).toHaveLength(1);
    expect(writtenValue("t_library_sku", "barcode")).toBe("6900000000201");
    expect(writtenValue("t_library_sku", "box_barcode")).toBe("6900000001201");
    expect(writtenValue("t_library_sku", "sku_name")).toBe("500ml 单支");
    expect(writtenValue("t_library_sku", "source_sku_code")).toBe("SKU-201");
    expect(writtenValue("t_library_sku", "sku_image")).toBe("https://example.test/sku.jpg");
    expect(writtenValue("t_library_sku", "volume")).toBe("500ml");
    expect(writtenValue("t_library_sku", "packaging")).toBe("单支");
    expect(writtenValue("t_library_sku", "base_unit")).toBe("盒");
    expect(writtenValue("t_library_sku", "box_unit")).toBe("件");
    expect(Number(writtenValue("t_library_sku", "box_ratio"))).toBe(12);
    expect(writtenValue("t_library_sku", "temperature")).toBe("CHILLED");
    expect(writtenValue("t_library_sku", "trace_enabled")).toBe(1);
    expect(writtenValue("t_library_sku", "warning_threshold")).toBe(15);
    expect(writtenValue("t_library_sku", "safety_stock")).toBe(20);
    expect(writtenValue("t_library_sku", "cost_price")).toBe(30);
    expect(writtenValue("t_library_sku", "retail_price")).toBe(50);
    expect(writtenValue("t_library_sku", "wholesale_price")).toBe(45);
    expect(writtenValue("t_library_sku", "store_price")).toBe(50);
    expect(writtenValue("t_library_sku", "miniapp_price")).toBe(49.9);
    expect(writtenValue("t_library_sku", "source_tenant_id")).toBe(TENANT);
    expect(writtenValue("t_library_sku", "source_sku_id")).toBe(201);
    expect(writtenValue("t_library_sku", "source_spu_id")).toBe(101);

    const unitRows = writtenRows("t_library_sku_unit");
    expect(unitRows).toHaveLength(3);
    expect(unitRows.map((row) => row.params)).toEqual([
      [401, "盒", 10, "6900000000201", 50, 45, 50, 49.9, 1, 2],
      [401, "支", 1, "6900000000101", 5, null, null, null, 0, 1],
      [401, "件", 120, "6900000001201", 600, 540, 600, 599, 0, 3],
    ]);

    const runWrites = writes.filter((w) => w.sql.includes("t_library_archive_sync_run"));
    expect(runWrites).toHaveLength(2);
    expect(runWrites[1].params.slice(0, 7)).toEqual(["SUCCESS", 1, 1, 0, 1, 1, 0]);

    const brandUpdate = writes.find((w) => /^\s*UPDATE\s+t_library_brand\b/i.test(w.sql));
    expect(brandUpdate).toBeTruthy();
    expect(brandUpdate!.params).toEqual([
      "https://example.test/brand-logo.png",
      "贵州茅台品牌档案",
      8,
      1,
      9,
    ]);
    expectWriteParamCountsMatch();
  });

  it("重复同步更新已有映射时写全字段，并把重新启用的总台条目恢复为 APPROVED", async () => {
    mappedLibrarySpu = { id: 301, status: "OFFLINE" };
    mappedLibrarySku = { id: 401, status: "OFFLINE" };

    const result = await runLibraryArchiveSync({ triggerType: "MANUAL" });

    expect(result.status).toBe("SUCCESS");
    expect(result.syncedSpus).toBe(1);
    expect(result.syncedSkus).toBe(1);
    const spuUpdate = writes.find((w) => /^\s*UPDATE\s+t_library_spu\b/i.test(w.sql));
    const skuUpdate = writes.find((w) => /^\s*UPDATE\s+t_library_sku\b/i.test(w.sql));
    expect(spuUpdate?.sql).toContain("status = 'APPROVED'");
    expect(spuUpdate?.sql).toContain("sale_channels = CAST(? AS JSON)");
    expect(spuUpdate?.sql).toContain("marketing_tags = CAST(? AS JSON)");
    expect(spuUpdate?.sql).toContain("source_spu_code = ?");
    expect(spuUpdate?.sql).toContain("shelf_life_on = ?");
    expect(spuUpdate?.sql).toContain("batch_on = ?");
    expect(skuUpdate?.sql).toContain("status = 'APPROVED'");
    expect(skuUpdate?.sql).toContain("source_sku_code = ?");
    expect(skuUpdate?.sql).toContain("temperature = ?");
    expect(skuUpdate?.sql).toContain("trace_enabled = ?");
    expect(skuUpdate?.sql).toContain("warning_threshold = ?");
    expect(skuUpdate?.sql).toContain("safety_stock = ?");
    expect(skuUpdate?.sql).toContain("cost_price = ?");
    expect(skuUpdate?.sql).toContain("retail_price = ?");
    expect(skuUpdate?.sql).toContain("wholesale_price = ?");
    expect(skuUpdate?.sql).toContain("store_price = ?");
    expect(skuUpdate?.sql).toContain("miniapp_price = ?");
    expectWriteParamCountsMatch();
  });

  it("兼容数组形态的 INSERT 返回值，仍能拿到同步运行 ID", async () => {
    mocks.query.mockImplementation(async (sql: string, params: unknown[] = []) => {
      if (isWrite(sql)) {
        writes.push({ sql, params });
        if (sql.includes("INSERT INTO t_library_archive_sync_run")) {
          return [{ insertId: 88, affectedRows: 1 }];
        }
        return [{ affectedRows: 1 }];
      }
      if (sql.includes("FROM t_product_sku_unit")) return sourceUnits;
      if (sql.includes("FROM t_product_sku s")) return sourceSkus;
      if (sql.includes("FROM t_product_category")) return categories;
      if (sql.includes("FROM t_product_spu p")) return sourceSpus;
      if (sql.includes("FROM t_library_spu")) return mappedSpus;
      return [];
    });

    const result = await runLibraryArchiveSync({ triggerType: "MANUAL" });

    expect(result.runId).toBe(88);
  });

  it("条码缺失时不写 SKU，并记录冲突仍保留商品主档", async () => {
    sourceSkus[0].barcode = "";

    const result = await runLibraryArchiveSync({ triggerType: "CRON" });

    expect(result.status).toBe("SUCCESS");
    expect(result.syncedSpus).toBe(1);
    expect(result.syncedSkus).toBe(0);
    expect(result.conflicts).toBe(1);
    expect(result.conflictDetails[0].reason).toContain("缺少真实商品条码");
    expect(writtenRows("t_library_sku")).toHaveLength(0);
  });

  it("条码已被商品中心其他商品占用时失败关闭，不覆盖原 SKU", async () => {
    barcodeOwner = { id: 999 };

    const result = await runLibraryArchiveSync({ triggerType: "CRON" });

    expect(result.status).toBe("SUCCESS");
    expect(result.syncedSkus).toBe(0);
    expect(result.conflicts).toBe(1);
    expect(result.conflictDetails[0].reason).toContain("已被商品中心其他 SKU 使用");
    expect(writtenRows("t_library_sku")).toHaveLength(0);
  });

  it("来源 SPU 下架或删除时只下架总台映射条目", async () => {
    sourceSpus[0].enabled = 0;
    mappedSpus = [{ id: 301, sourceSpuId: 101, status: "APPROVED" }];

    const result = await runLibraryArchiveSync({ triggerType: "CRON" });

    expect(result.status).toBe("SUCCESS");
    expect(result.skippedSpus).toBe(1);
    const offlineSpu = mocks.query.mock.calls.find(
      (call) => String(call[0]).includes("UPDATE t_library_spu") && String(call[0]).includes("status = 'OFFLINE'"),
    );
    const offlineSku = mocks.query.mock.calls.find(
      (call) => String(call[0]).includes("UPDATE t_library_sku") && String(call[0]).includes("status = 'OFFLINE'"),
    );
    expect(offlineSpu).toBeTruthy();
    expect(offlineSku).toBeTruthy();
  });

  it("来源单位表没有 is_base 标记时，按 SKU 主单位名称识别主单位", async () => {
    sourceUnits = [
      { id: 1, skuId: 201, unitName: "支", ratio: 1, barcode: "6900000000101", retailPrice: 5, wholesalePrice: null, storePrice: null, miniappPrice: null, isBase: 0, sortNo: 1 },
      { id: 2, skuId: 201, unitName: "盒", ratio: 10, barcode: "6900000000201", retailPrice: 50, wholesalePrice: 45, storePrice: 50, miniappPrice: 49.9, isBase: 0, sortNo: 2 },
      { id: 3, skuId: 201, unitName: "件", ratio: 120, barcode: "6900000001201", retailPrice: 600, wholesalePrice: 540, storePrice: 600, miniappPrice: 599, isBase: 0, sortNo: 3 },
    ];
    sourceSkus[0].baseUnit = "盒";

    const result = await runLibraryArchiveSync({ triggerType: "MANUAL" });

    expect(result.syncedSkus).toBe(1);
    const unitRows = writtenRows("t_library_sku_unit");
    const boxRow = unitRows.find((row) => row.params[1] === "盒");
    expect(boxRow?.params[8]).toBe(1);
    const otherRows = unitRows.filter((row) => row.params[1] !== "盒");
    expect(otherRows.every((row) => row.params[8] === 0)).toBe(true);
  });

  it("来源租户不存在时返回 SKIPPED，不伪造同步成功", async () => {
    mocks.queryOne.mockImplementation(async () => null);

    const result = await runLibraryArchiveSync({ triggerType: "CRON" });

    expect(result.status).toBe("SKIPPED");
    expect(result.error).toContain("来源租户不存在");
    expect(writtenRows("t_library_spu")).toHaveLength(0);
  });
});
