/**
 * 商品档案中心 → 总台商品中心 每日同步服务
 *
 * 来源：独立档案租户的 t_product_spu / t_product_sku / t_product_sku_unit / t_product_category / t_brand
 * 目标：平台级 t_library_brand / t_library_spu / t_library_sku / t_library_sku_unit
 *
 * 同步原则：
 * 1. 只同步已配置的档案租户，不扫描其他租户，避免演示数据和租户经营数据污染公共商品库；
 * 2. 来源映射（source_tenant_id + source_spu_id/source_sku_id）保证重复执行幂等；
 * 3. 条码冲突失败关闭，不覆盖商品中心中已存在的其他商品；
 * 4. 下架或删除的来源商品只下架总台条目，不物理删除历史数据；
 * 5. 每次运行写入 t_library_archive_sync_run，便于总台追踪同步结果。
 */
import {
  query,
  queryOne,
  transaction,
  connQueryOne,
  connExecute,
} from "../../shared/db";
import type { ResultSetHeader, RowDataPacket } from "mysql2";
import type { PoolConnection } from "mysql2/promise";
import { makeBizNo } from "../../shared/id";
import logger from "../../shared/logger";

export const DEFAULT_PRODUCT_ARCHIVE_TENANT_ID = "product-archive";
export const DEFAULT_PRODUCT_ARCHIVE_SYNC_CRON = "15 3 * * *";
export const DEFAULT_PRODUCT_ARCHIVE_SYNC_TIMEZONE = "Asia/Shanghai";

export function getProductArchiveTenantId(): string {
  return (process.env.PRODUCT_ARCHIVE_SOURCE_TENANT_ID || DEFAULT_PRODUCT_ARCHIVE_TENANT_ID).trim();
}

export function getProductArchiveSyncCron(): string {
  return (process.env.PRODUCT_ARCHIVE_SYNC_CRON || DEFAULT_PRODUCT_ARCHIVE_SYNC_CRON).trim();
}

export function getProductArchiveSyncTimezone(): string {
  return (process.env.PRODUCT_ARCHIVE_SYNC_TIMEZONE || DEFAULT_PRODUCT_ARCHIVE_SYNC_TIMEZONE).trim();
}

export type ArchiveSyncTrigger = "CRON" | "MANUAL";
export type ArchiveSyncStatus = "RUNNING" | "SUCCESS" | "FAILED" | "SKIPPED";

export interface ArchiveSyncConflict {
  spuId: number;
  spuName: string;
  skuId?: number;
  barcode?: string | null;
  reason: string;
}

export interface LibraryArchiveSyncResult {
  runId: number;
  tenantId: string;
  status: ArchiveSyncStatus;
  totalSpus: number;
  syncedSpus: number;
  skippedSpus: number;
  totalSkus: number;
  syncedSkus: number;
  conflicts: number;
  conflictDetails: ArchiveSyncConflict[];
  error?: string;
  startedAt: string;
  finishedAt: string;
}

export interface LibraryArchiveSyncRunRow extends RowDataPacket {
  id: number;
  tenantId: string;
  triggerType: string;
  status: ArchiveSyncStatus;
  totalSpus: number;
  syncedSpus: number;
  skippedSpus: number;
  totalSkus: number;
  syncedSkus: number;
  conflicts: number;
  errorMessage: string | null;
  operatorName: string | null;
  startedAt: string | Date;
  finishedAt: string | Date | null;
}

interface SourceSpuRow extends RowDataPacket {
  id: number;
  spuCode: string;
  name: string;
  categoryId: number | null;
  brandId: number | null;
  brand: string | null;
  brandName: string | null;
  brandLogo: string | null;
  brandDescription: string | null;
  brandSortNo: number | string | null;
  brandStatus: number | string | null;
  unit: string | null;
  specs: string | null;
  alcoholContent: string | null;
  origin: string | null;
  mainImage: string | null;
  imageUrls: unknown;
  saleChannels: unknown;
  marketingTags: unknown;
  sortNo: number | string | null;
  isNew: number | string | null;
  isRecommend: number | string | null;
  enabled: number | string | null;
  shelfLifeOn: number | string | null;
  batchOn: number | string | null;
  description: string | null;
  detail: string | null;
  status: string | null;
}

interface SourceCategoryRow extends RowDataPacket {
  id: number;
  name: string;
  parentId: number | null;
}

interface SourceSkuRow extends RowDataPacket {
  id: number;
  spuId: number;
  skuCode: string | null;
  barcode: string | null;
  boxBarcode: string | null;
  skuName: string | null;
  legacySkuName: string | null;
  skuImage: string | null;
  volume: string | null;
  packaging: string | null;
  baseUnit: string | null;
  legacyUnit: string | null;
  boxUnit: string | null;
  boxRatio: number | string | null;
  temperature: string | null;
  traceEnabled: number | string | null;
  warningThreshold: number | string | null;
  safetyStock: number | string | null;
  status: number | string | null;
  costPrice: number | string | null;
  skuCostPrice: number | string | null;
  retailPrice: number | string | null;
  wholesalePrice: number | string | null;
  storePrice: number | string | null;
  miniappPrice: number | string | null;
}

interface SourceUnitRow extends RowDataPacket {
  id: number;
  skuId: number;
  unitName: string;
  ratio: number | string;
  barcode: string | null;
  retailPrice: number | string | null;
  wholesalePrice: number | string | null;
  storePrice: number | string | null;
  miniappPrice: number | string | null;
  isBase: number | string | null;
  sortNo: number | string | null;
}

interface MappedSpuRow extends RowDataPacket {
  id: number;
  sourceSpuId: number;
  status: string;
}

interface MappedSkuRow extends RowDataPacket {
  id: number;
  status: string;
}

interface IdRow extends RowDataPacket {
  id: number;
}

interface BrandIdRow extends IdRow {
  sortNo?: number | string | null;
  status?: number | string | null;
}

interface NormalizedLibraryUnit {
  unitName: string;
  ratio: number;
  barcode: string | null;
  retailPrice: number | string | null;
  wholesalePrice: number | string | null;
  storePrice: number | string | null;
  miniappPrice: number | string | null;
  isBase: number;
  sortNo: number;
}

interface UpsertSpuOutcome {
  librarySpuId: number | null;
  conflict?: string;
}

interface SyncCounters {
  totalSpus: number;
  syncedSpus: number;
  skippedSpus: number;
  totalSkus: number;
  syncedSkus: number;
  conflicts: number;
}

interface SyncBrandMeta {
  name: string;
  logo?: string | null;
  description?: string | null;
  sortNo?: number | null;
  status?: number | null;
}

interface LibrarySpuWriteParams {
  tenantId: string;
  spu: SourceSpuRow;
  brandId: number;
  specs: string;
  categoryName: string | null;
  categoryPath: string | null;
  imageUrls: string[];
  propertiesJson: string;
  saleChannelsJson: string | null;
  marketingTagsJson: string | null;
  retailPrice: number | null;
}

let activeRun: Promise<LibraryArchiveSyncResult> | null = null;

function toText(value: unknown): string {
  return value === null || value === undefined ? "" : String(value).trim();
}

function toNullableText(value: unknown): string | null {
  const text = toText(value);
  return text ? text : null;
}

function toNullableNumber(value: unknown): number | null {
  if (value === null || value === undefined || value === "") return null;
  const num = Number(value);
  return Number.isFinite(num) ? num : null;
}

function toNumberOrZero(value: unknown): number {
  return toNullableNumber(value) ?? 0;
}

function resolveSkuCostPrice(sku: SourceSkuRow): number | null {
  const configured = toNullableNumber(sku.costPrice);
  if (configured !== null) return configured;
  return toNullableNumber(sku.skuCostPrice);
}

function toBooleanInt(value: unknown, fallback: 0 | 1 = 0): 0 | 1 {
  if (value === null || value === undefined || value === "") return fallback;
  if (typeof value === "string") {
    const text = value.trim().toLowerCase();
    if (["0", "false", "off", "no"].includes(text)) return 0;
    if (["1", "true", "on", "yes"].includes(text)) return 1;
  }
  return Number(value) ? 1 : 0;
}

function normalizeStringArray(raw: unknown): string[] | null {
  if (raw === null || raw === undefined) return null;
  if (Array.isArray(raw)) {
    return raw.map((item) => toText(item)).filter(Boolean);
  }
  if (typeof raw === "string") {
    const text = raw.trim();
    if (!text) return null;
    try {
      const parsed = JSON.parse(text);
      if (Array.isArray(parsed)) return parsed.map((item) => toText(item)).filter(Boolean);
      return parsed === null || parsed === "" ? null : [toText(parsed)].filter(Boolean);
    } catch {
      return text.split(/[\n,;]/).map((item) => item.trim()).filter(Boolean);
    }
  }
  return [toText(raw)].filter(Boolean);
}

function normalizeImageUrls(raw: unknown): string[] {
  if (raw === null || raw === undefined) return [];
  if (Array.isArray(raw)) return raw.map((item) => toText(item)).filter(Boolean);
  if (typeof raw === "string") {
    const text = raw.trim();
    if (!text) return [];
    try {
      const parsed = JSON.parse(text);
      if (Array.isArray(parsed)) return parsed.map((item) => toText(item)).filter(Boolean);
      return parsed ? [String(parsed)] : [];
    } catch {
      return text.split(/[\n,;]/).map((item) => item.trim()).filter(Boolean);
    }
  }
  return [];
}

function isDuplicateEntry(err: unknown): boolean {
  if (!err || typeof err !== "object") return false;
  const e = err as { code?: string; errno?: number; message?: string };
  return e.code === "ER_DUP_ENTRY" || Number(e.errno) === 1062;
}

function duplicateKeyContains(err: unknown, needle: string): boolean {
  return isDuplicateEntry(err) && String((err as { message?: string }).message || "").includes(needle);
}

function buildCategoryPathMap(categories: SourceCategoryRow[]): Map<number, { name: string; path: string }> {
  const byId = new Map<number, SourceCategoryRow>();
  for (const category of categories) byId.set(Number(category.id), category);

  const result = new Map<number, { name: string; path: string }>();
  for (const category of categories) {
    const names: string[] = [];
    const visited = new Set<number>();
    let current: SourceCategoryRow | undefined = byId.get(Number(category.id));
    while (current && !visited.has(Number(current.id))) {
      visited.add(Number(current.id));
      names.unshift(toText(current.name));
      current = current.parentId == null ? undefined : byId.get(Number(current.parentId));
    }
    result.set(Number(category.id), {
      name: toText(category.name),
      path: names.filter(Boolean).join(" / "),
    });
  }
  return result;
}

function normalizeLibraryUnits(sku: SourceSkuRow, units: SourceUnitRow[]): NormalizedLibraryUnit[] {
  const sorted = units
    .filter((unit) => toText(unit.unitName))
    .slice()
    .sort((a, b) => Number(Number(b.isBase) === 1) - Number(Number(a.isBase) === 1)
      || Number(a.sortNo || 0) - Number(b.sortNo || 0)
      || Number(a.id) - Number(b.id));

  const positiveRatios = sorted
    .map((unit) => Number(unit.ratio))
    .filter((ratio) => Number.isFinite(ratio) && ratio > 0);
  const minRatio = positiveRatios.length > 0 ? Math.min(...positiveRatios) : 1;

  const seenNames = new Set<string>();
  const normalized: NormalizedLibraryUnit[] = [];
  let hasBase = false;
  for (const unit of sorted) {
    const unitName = toText(unit.unitName);
    const key = unitName.toLowerCase();
    if (seenNames.has(key)) continue;
    seenNames.add(key);

    const rawRatio = Number(unit.ratio);
    const factor = Number.isFinite(rawRatio) && rawRatio > 0 ? rawRatio / minRatio : 1;
    const rounded = Math.round(factor * 1_000_000) / 1_000_000;
    const isBase = !hasBase && Number(unit.isBase) === 1 ? 1 : 0;
    if (isBase === 1) hasBase = true;

    normalized.push({
      unitName,
      ratio: Math.max(rounded, 0.000001),
      barcode: toNullableText(unit.barcode),
      retailPrice: toNullableNumber(unit.retailPrice),
      wholesalePrice: toNullableNumber(unit.wholesalePrice),
      storePrice: toNullableNumber(unit.storePrice),
      miniappPrice: toNullableNumber(unit.miniappPrice),
      isBase,
      sortNo: unit.sortNo === null || unit.sortNo === undefined ? normalized.length : Number(unit.sortNo),
    });
  }

  if (normalized.length === 0) {
    normalized.push({
      unitName: toText(sku.baseUnit) || "单位",
      ratio: 1,
      barcode: toNullableText(sku.barcode),
      retailPrice: toNullableNumber(sku.retailPrice),
      wholesalePrice: toNullableNumber(sku.wholesalePrice),
      storePrice: toNullableNumber(sku.storePrice),
      miniappPrice: toNullableNumber(sku.miniappPrice),
      isBase: 1,
      sortNo: 0,
    });
  } else if (!normalized.some((unit) => unit.isBase === 1)) {
    const expectedBase = toText(sku.baseUnit || sku.legacyUnit).toLowerCase();
    let baseIndex = expectedBase
      ? normalized.findIndex((unit) => unit.unitName.toLowerCase() === expectedBase)
      : -1;
    if (baseIndex < 0) {
      baseIndex = normalized.reduce(
        (best, unit, index) => (unit.ratio < normalized[best].ratio ? index : best),
        0,
      );
    }
    normalized[baseIndex].isBase = 1;
  }

  return normalized;
}

async function ensureLibraryBrand(
  conn: PoolConnection,
  rawName: string,
  meta?: Partial<SyncBrandMeta>,
): Promise<number> {
  const brandName = toText(rawName) || "未指定品牌";
  const logo = toNullableText(meta?.logo);
  const description = toNullableText(meta?.description);
  const sortNo = meta?.sortNo == null || !Number.isFinite(Number(meta.sortNo)) ? null : Number(meta.sortNo);
  const status = meta?.status == null || !Number.isFinite(Number(meta.status)) ? null : (Number(meta.status) ? 1 : 0);
  const hasMeta = meta !== undefined;

  const existing = await connQueryOne<BrandIdRow>(
    conn,
    "SELECT id, sort_no AS sortNo, status FROM t_library_brand WHERE name = ? LIMIT 1",
    [brandName],
  );
  if (existing?.id) {
    if (hasMeta) {
      const nextSortNo = sortNo ?? toNullableNumber(existing.sortNo) ?? 0;
      const nextStatus = status ?? (existing.status == null ? 1 : toBooleanInt(existing.status, 1));
      await connExecute<ResultSetHeader>(
        conn,
        `UPDATE t_library_brand
         SET logo = ?,
             description = ?,
             sort_no = ?,
             status = ?,
             updated_at = NOW()
         WHERE id = ?`,
        [logo, description, nextSortNo, nextStatus, Number(existing.id)],
      );
    }
    return Number(existing.id);
  }

  await connExecute<ResultSetHeader>(
    conn,
    `INSERT IGNORE INTO t_library_brand (name, logo, description, sort_no, status)
     VALUES (?, ?, ?, ?, ?)`,
    [brandName, logo, description, sortNo ?? 0, status ?? 1],
  );
  const created = await connQueryOne<IdRow>(
    conn,
    "SELECT id FROM t_library_brand WHERE name = ? LIMIT 1",
    [brandName],
  );
  if (!created?.id) throw new Error(`无法创建商品库品牌：${brandName}`);
  return Number(created.id);
}

async function insertLibrarySpu(
  conn: PoolConnection,
  params: LibrarySpuWriteParams,
): Promise<ResultSetHeader> {
  for (let attempt = 0; attempt < 3; attempt += 1) {
    const spuCode = makeBizNo("LSPU");
    try {
      const [result] = await connExecute<ResultSetHeader>(
        conn,
        `INSERT INTO t_library_spu
           (spu_code, name, brand_id, specs, unit, main_image, image_urls, properties,
            sale_channels, marketing_tags, description, detail, suggested_retail_price,
            status, source, category_name, category_path, origin, alcohol_content,
            sort_no, is_new, is_recommend, enabled, shelf_life_on, batch_on,
            source_spu_code, source_tenant_id, source_spu_id, last_synced_at)
         VALUES (?, ?, ?, ?, ?, ?, CAST(? AS JSON), CAST(? AS JSON),
                 CAST(? AS JSON), CAST(? AS JSON), ?, ?, ?, 'APPROVED', 'ARCHIVE_SYNC',
                 ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NOW())`,
        [
          spuCode,
          params.spu.name,
          params.brandId,
          params.specs,
          toNullableText(params.spu.unit),
          toNullableText(params.spu.mainImage),
          JSON.stringify(params.imageUrls),
          params.propertiesJson,
          params.saleChannelsJson,
          params.marketingTagsJson,
          toNullableText(params.spu.description),
          toNullableText(params.spu.detail),
          params.retailPrice,
          params.categoryName,
          params.categoryPath,
          toNullableText(params.spu.origin),
          toNullableText(params.spu.alcoholContent),
          toNumberOrZero(params.spu.sortNo),
          toBooleanInt(params.spu.isNew),
          toBooleanInt(params.spu.isRecommend),
          toBooleanInt(params.spu.enabled, 1),
          toBooleanInt(params.spu.shelfLifeOn, 1),
          toBooleanInt(params.spu.batchOn),
          toNullableText(params.spu.spuCode),
          params.tenantId,
          Number(params.spu.id),
        ],
      );
      return result;
    } catch (err) {
      if (duplicateKeyContains(err, "uk_spu_code")) continue;
      throw err;
    }
  }
  throw new Error("商品库 SPU 编码生成冲突，请稍后重试");
}

async function upsertLibrarySpu(
  conn: PoolConnection,
  params: LibrarySpuWriteParams,
): Promise<UpsertSpuOutcome> {
  const mapped = await connQueryOne<IdRow>(
    conn,
    "SELECT id FROM t_library_spu WHERE source_tenant_id = ? AND source_spu_id = ? LIMIT 1",
    [params.tenantId, Number(params.spu.id)],
  );

  if (mapped?.id) {
    await connExecute<ResultSetHeader>(
      conn,
      `UPDATE t_library_spu
       SET name = ?, brand_id = ?, specs = ?, unit = ?, main_image = ?,
           image_urls = CAST(? AS JSON), properties = CAST(? AS JSON),
           sale_channels = CAST(? AS JSON), marketing_tags = CAST(? AS JSON),
           description = ?, detail = ?, suggested_retail_price = ?,
           status = 'APPROVED',
           source = 'ARCHIVE_SYNC', category_name = ?, category_path = ?, origin = ?,
           alcohol_content = ?, sort_no = ?, is_new = ?, is_recommend = ?,
           enabled = ?, shelf_life_on = ?, batch_on = ?, source_spu_code = ?,
           last_synced_at = NOW(), updated_at = NOW()
       WHERE id = ?`,
      [
        params.spu.name,
        params.brandId,
        params.specs,
        toNullableText(params.spu.unit),
        toNullableText(params.spu.mainImage),
        JSON.stringify(params.imageUrls),
        params.propertiesJson,
        params.saleChannelsJson,
        params.marketingTagsJson,
        toNullableText(params.spu.description),
        toNullableText(params.spu.detail),
        params.retailPrice,
        params.categoryName,
        params.categoryPath,
        toNullableText(params.spu.origin),
        toNullableText(params.spu.alcoholContent),
        toNumberOrZero(params.spu.sortNo),
        toBooleanInt(params.spu.isNew),
        toBooleanInt(params.spu.isRecommend),
        toBooleanInt(params.spu.enabled, 1),
        toBooleanInt(params.spu.shelfLifeOn, 1),
        toBooleanInt(params.spu.batchOn),
        toNullableText(params.spu.spuCode),
        Number(mapped.id),
      ],
    );
    return { librarySpuId: Number(mapped.id) };
  }

  try {
    const result = await insertLibrarySpu(conn, params);
    return { librarySpuId: Number(result.insertId) };
  } catch (err) {
    if (isDuplicateEntry(err)) {
      return {
        librarySpuId: null,
        conflict: "商品名称 + 品牌 + 规格与商品中心已有商品冲突",
      };
    }
    throw err;
  }
}

async function upsertLibrarySku(
  conn: PoolConnection,
  params: {
    tenantId: string;
    librarySpuId: number;
    spu: SourceSpuRow;
    sku: SourceSkuRow;
    units: NormalizedLibraryUnit[];
  },
): Promise<{ librarySkuId: number | null; conflict?: string }> {
  const barcode = toNullableText(params.sku.barcode);
  if (!barcode) {
    return { librarySkuId: null, conflict: "SKU 缺少真实商品条码，未同步" };
  }

  const mapped = await connQueryOne<MappedSkuRow>(
    conn,
    "SELECT id, status FROM t_library_sku WHERE source_tenant_id = ? AND source_sku_id = ? LIMIT 1",
    [params.tenantId, Number(params.sku.id)],
  );

  let librarySkuId: number | null = null;
  const skuName = toText(params.sku.skuName)
    || toText(params.sku.legacySkuName)
    || toText(params.spu.name)
    || barcode;
  const baseUnit = toText(params.sku.baseUnit) || toText(params.sku.legacyUnit) || null;
  const resolvedCostPrice = resolveSkuCostPrice(params.sku);
  const boxRatio = toNullableNumber(params.sku.boxRatio);

  if (mapped?.id) {
    try {
      await connExecute<ResultSetHeader>(
        conn,
        `UPDATE t_library_sku
         SET spu_id = ?, barcode = ?, box_barcode = ?, source_sku_code = ?,
             sku_name = ?, volume = ?, packaging = ?, base_unit = ?, box_unit = ?,
             box_ratio = ?, sku_image = ?, temperature = ?, trace_enabled = ?,
             warning_threshold = ?, safety_stock = ?, cost_price = ?, retail_price = ?, wholesale_price = ?,
             store_price = ?, miniapp_price = ?, status = 'APPROVED',
             source_spu_id = ?,
             last_synced_at = NOW(), updated_at = NOW()
         WHERE id = ?`,
        [
          params.librarySpuId,
          barcode,
          toNullableText(params.sku.boxBarcode),
          toNullableText(params.sku.skuCode),
          skuName,
          toNullableText(params.sku.volume),
          toNullableText(params.sku.packaging),
          baseUnit,
          toNullableText(params.sku.boxUnit),
          boxRatio,
          toNullableText(params.sku.skuImage),
          toText(params.sku.temperature) || "NORMAL",
          toBooleanInt(params.sku.traceEnabled),
          toNumberOrZero(params.sku.warningThreshold),
          toNumberOrZero(params.sku.safetyStock),
          resolvedCostPrice,
          toNullableNumber(params.sku.retailPrice),
          toNullableNumber(params.sku.wholesalePrice),
          toNullableNumber(params.sku.storePrice),
          toNullableNumber(params.sku.miniappPrice),
          Number(params.spu.id),
          Number(mapped.id),
        ],
      );
      librarySkuId = Number(mapped.id);
    } catch (err) {
      if (isDuplicateEntry(err)) {
        return { librarySkuId: null, conflict: `条码 ${barcode} 已被商品中心其他 SKU 使用` };
      }
      throw err;
    }
  } else {
    const barcodeOwner = await connQueryOne<IdRow>(
      conn,
      "SELECT id FROM t_library_sku WHERE barcode = ? LIMIT 1",
      [barcode],
    );
    if (barcodeOwner?.id) {
      return { librarySkuId: null, conflict: `条码 ${barcode} 已被商品中心其他 SKU 使用` };
    }

    for (let attempt = 0; attempt < 3; attempt += 1) {
      const skuCode = makeBizNo("LSKU");
      try {
        const [result] = await connExecute<ResultSetHeader>(
          conn,
          `INSERT INTO t_library_sku
             (spu_id, sku_code, barcode, box_barcode, sku_name, volume, packaging,
              base_unit, box_unit, box_ratio, sku_image, temperature, trace_enabled,
              warning_threshold, safety_stock, cost_price, retail_price, wholesale_price,
              store_price, miniapp_price, status, source_sku_code,
              source_tenant_id, source_sku_id, source_spu_id, last_synced_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?,
                   'APPROVED', ?, ?, ?, ?, NOW())`,
          [
            params.librarySpuId,
            skuCode,
            barcode,
            toNullableText(params.sku.boxBarcode),
            skuName,
            toNullableText(params.sku.volume),
            toNullableText(params.sku.packaging),
            baseUnit,
            toNullableText(params.sku.boxUnit),
            boxRatio,
            toNullableText(params.sku.skuImage),
            toText(params.sku.temperature) || "NORMAL",
            toBooleanInt(params.sku.traceEnabled),
            toNumberOrZero(params.sku.warningThreshold),
            toNumberOrZero(params.sku.safetyStock),
            resolvedCostPrice,
            toNullableNumber(params.sku.retailPrice),
            toNullableNumber(params.sku.wholesalePrice),
            toNullableNumber(params.sku.storePrice),
            toNullableNumber(params.sku.miniappPrice),
            toNullableText(params.sku.skuCode),
            params.tenantId,
            Number(params.sku.id),
            Number(params.spu.id),
          ],
        );
        librarySkuId = Number(result.insertId);
        break;
      } catch (err) {
        if (duplicateKeyContains(err, "uk_sku_code")) continue;
        if (isDuplicateEntry(err)) {
          return { librarySkuId: null, conflict: `条码 ${barcode} 已被商品中心其他 SKU 使用` };
        }
        throw err;
      }
    }
  }

  if (!librarySkuId) return { librarySkuId: null, conflict: "无法生成商品库 SKU 编码" };

  await connExecute<ResultSetHeader>(
    conn,
    "DELETE FROM t_library_sku_unit WHERE sku_id = ?",
    [librarySkuId],
  );
  for (const unit of params.units) {
    await connExecute<ResultSetHeader>(
      conn,
      `INSERT INTO t_library_sku_unit
         (sku_id, unit_name, ratio, barcode, retail_price, wholesale_price,
          store_price, miniapp_price, is_base, sort_no)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        librarySkuId,
        unit.unitName,
        unit.ratio,
        unit.barcode,
        unit.retailPrice,
        unit.wholesalePrice,
        unit.storePrice,
        unit.miniappPrice,
        unit.isBase,
        unit.sortNo,
      ],
    );
  }

  return { librarySkuId };
}

async function markStaleLibrarySkusOffline(
  conn: PoolConnection,
  tenantId: string,
  sourceSpuId: number,
  activeSourceSkuIds: number[],
): Promise<void> {
  const params: unknown[] = [tenantId, sourceSpuId];
  let activeClause = "";
  if (activeSourceSkuIds.length > 0) {
    activeClause = ` AND (source_sku_id IS NULL OR source_sku_id NOT IN (${activeSourceSkuIds.map(() => "?").join(",")}))`;
    params.push(...activeSourceSkuIds);
  }
  await connExecute<ResultSetHeader>(
    conn,
    `UPDATE t_library_sku
     SET status = 'OFFLINE', last_synced_at = NOW(), updated_at = NOW()
     WHERE source_tenant_id = ? AND source_spu_id = ?${activeClause}`,
    params,
  );
}

async function createSyncRun(
  tenantId: string,
  triggerType: ArchiveSyncTrigger,
  operatorName: string | null,
): Promise<number> {
  const result = await query<ResultSetHeader>(
    `INSERT INTO t_library_archive_sync_run
       (tenant_id, trigger_type, status, operator_name)
     VALUES (?, ?, 'RUNNING', ?)`,
    [tenantId, triggerType, operatorName],
  );
  const raw = result as unknown as ResultSetHeader | ResultSetHeader[];
  const header = Array.isArray(raw) ? raw[0] : raw;
  return Number(header?.insertId ?? 0);
}

async function finishSyncRun(
  runId: number,
  status: ArchiveSyncStatus,
  counters: SyncCounters,
  errorMessage?: string | null,
): Promise<void> {
  if (!runId) return;
  await query(
    `UPDATE t_library_archive_sync_run
     SET status = ?, total_spus = ?, synced_spus = ?, skipped_spus = ?,
         total_skus = ?, synced_skus = ?, conflicts = ?, error_message = ?,
         finished_at = NOW()
     WHERE id = ?`,
    [
      status,
      counters.totalSpus,
      counters.syncedSpus,
      counters.skippedSpus,
      counters.totalSkus,
      counters.syncedSkus,
      counters.conflicts,
      errorMessage ? errorMessage.slice(0, 2000) : null,
      runId,
    ],
  );
}

async function runInternal(options: {
  tenantId: string;
  triggerType: ArchiveSyncTrigger;
  operatorName: string | null;
}): Promise<LibraryArchiveSyncResult> {
  const { tenantId, triggerType, operatorName } = options;
  const startedAt = new Date();
  const counters: SyncCounters = {
    totalSpus: 0,
    syncedSpus: 0,
    skippedSpus: 0,
    totalSkus: 0,
    syncedSkus: 0,
    conflicts: 0,
  };
  const conflictDetails: ArchiveSyncConflict[] = [];
  const runId = await createSyncRun(tenantId, triggerType, operatorName);

  try {
    const tenant = await queryOne<IdRow>("SELECT id FROM t_tenant WHERE id = ? LIMIT 1", [tenantId]);
    if (!tenant) {
      await finishSyncRun(runId, "SKIPPED", counters, `来源租户不存在：${tenantId}`);
      return {
        runId,
        tenantId,
        status: "SKIPPED",
        ...counters,
        conflictDetails,
        error: `来源租户不存在：${tenantId}`,
        startedAt: startedAt.toISOString(),
        finishedAt: new Date().toISOString(),
      };
    }

    const [spus, categories, skus, units, mappedSpus] = await Promise.all([
      query<SourceSpuRow>(
        `SELECT p.id, p.spu_code AS spuCode, p.name, p.category_id AS categoryId,
                p.brand_id AS brandId, p.brand, b.name AS brandName,
                b.logo AS brandLogo, b.description AS brandDescription,
                b.sort_no AS brandSortNo, b.status AS brandStatus,
                p.unit, p.specs, p.alcohol_content AS alcoholContent, p.origin,
                p.main_image AS mainImage, p.image_urls AS imageUrls,
                p.sale_channels AS saleChannels, p.marketing_tags AS marketingTags,
                p.sort_no AS sortNo, p.is_new AS isNew, p.is_recommend AS isRecommend,
                p.enabled, p.shelf_life_on AS shelfLifeOn, p.batch_on AS batchOn,
                p.description, p.detail, p.status
         FROM t_product_spu p
         LEFT JOIN t_brand b ON b.id = p.brand_id AND b.tenant_id = p.tenant_id
         WHERE p.tenant_id = ?
         ORDER BY p.id ASC`,
        [tenantId],
      ),
      query<SourceCategoryRow>(
        `SELECT id, name, parent_id AS parentId
         FROM t_product_category
         WHERE tenant_id = ?
         ORDER BY id ASC`,
        [tenantId],
      ),
      query<SourceSkuRow>(
        `SELECT s.id, s.spu_id AS spuId, s.sku_code AS skuCode, s.barcode,
                s.box_barcode AS boxBarcode, s.sku_name AS skuName, s.name AS legacySkuName,
                s.image AS skuImage, s.volume, s.packaging,
                s.base_unit AS baseUnit, s.unit AS legacyUnit, s.box_unit AS boxUnit,
                s.box_ratio AS boxRatio, s.temperature, s.trace_enabled AS traceEnabled,
                s.warning_threshold AS warningThreshold, s.safety_stock AS safetyStock, s.status,
                pp.cost_price AS costPrice, s.cost_price AS skuCostPrice,
                pp.retail_price AS retailPrice,
                pp.wholesale_price AS wholesalePrice,
                pp.store_price AS storePrice, pp.miniapp_price AS miniappPrice
         FROM t_product_sku s
         LEFT JOIN t_product_price pp ON pp.sku_id = s.id AND pp.tenant_id = s.tenant_id
         WHERE s.tenant_id = ?
         ORDER BY s.spu_id ASC, s.id ASC`,
        [tenantId],
      ),
      query<SourceUnitRow>(
        `SELECT id, sku_id AS skuId, unit_name AS unitName, ratio, barcode,
                retail_price AS retailPrice, wholesale_price AS wholesalePrice,
                store_price AS storePrice, miniapp_price AS miniappPrice,
                is_base AS isBase, sort_no AS sortNo
         FROM t_product_sku_unit
         WHERE tenant_id = ? AND status = 1
         ORDER BY sku_id ASC, is_base DESC, sort_no ASC, id ASC`,
        [tenantId],
      ),
      query<MappedSpuRow>(
        `SELECT id, source_spu_id AS sourceSpuId, status
         FROM t_library_spu
         WHERE source_tenant_id = ? AND source_spu_id IS NOT NULL`,
        [tenantId],
      ),
    ]);

    const categoryMap = buildCategoryPathMap(categories);
    const skuMap = new Map<number, SourceSkuRow[]>();
    for (const sku of skus) {
      const list = skuMap.get(Number(sku.spuId)) || [];
      list.push(sku);
      skuMap.set(Number(sku.spuId), list);
    }
    const unitMap = new Map<number, SourceUnitRow[]>();
    for (const unit of units) {
      const list = unitMap.get(Number(unit.skuId)) || [];
      list.push(unit);
      unitMap.set(Number(unit.skuId), list);
    }

    counters.totalSpus = spus.length;
    const activeSourceSpuIds = new Set<number>();

    for (const spu of spus) {
      const sourceSpuId = Number(spu.id);
      const isActive = Number(spu.enabled ?? 1) === 1 && toText(spu.status).toUpperCase() !== "OFF_SALE";
      if (!isActive) {
        counters.skippedSpus += 1;
        continue;
      }
      activeSourceSpuIds.add(sourceSpuId);

      const category = spu.categoryId != null ? categoryMap.get(Number(spu.categoryId)) : undefined;
      const categoryName = category?.name ?? null;
      const categoryPath = category?.path ?? null;
      const saleChannels = normalizeStringArray(spu.saleChannels);
      const marketingTags = normalizeStringArray(spu.marketingTags);
      const sourceBrandRecordName = toText(spu.brandName);
      const sourceBrandName = sourceBrandRecordName || toText(spu.brand) || "未指定品牌";
      const sourceSkus = skuMap.get(sourceSpuId) || [];
      const activeSkus = sourceSkus.filter((sku) => Number(sku.status ?? 1) === 1);
      counters.totalSkus += activeSkus.length;

      const firstSku = activeSkus[0];
      const properties: Record<string, unknown> = {
        sourceSpuCode: toNullableText(spu.spuCode),
        brand: {
          name: sourceBrandName,
          logo: toNullableText(spu.brandLogo),
          description: toNullableText(spu.brandDescription),
        },
        category: {
          name: categoryName,
          path: categoryPath,
        },
        saleChannels,
        marketingTags,
        sortNo: toNumberOrZero(spu.sortNo),
        isNew: toBooleanInt(spu.isNew),
        isRecommend: toBooleanInt(spu.isRecommend),
        enabled: toBooleanInt(spu.enabled, 1),
        shelfLifeOn: toBooleanInt(spu.shelfLifeOn, 1),
        batchOn: toBooleanInt(spu.batchOn),
      };
      if (toNullableText(spu.alcoholContent)) properties.alcoholContent = toNullableText(spu.alcoholContent);
      if (toNullableText(spu.origin)) properties.origin = toNullableText(spu.origin);
      if (categoryName) properties.categoryName = categoryName;
      if (categoryPath) properties.categoryPath = categoryPath;

      try {
        const outcome = await transaction(async (conn) => {
          const brandId = await ensureLibraryBrand(
            conn,
            sourceBrandName,
            sourceBrandRecordName
              ? {
                  name: sourceBrandRecordName,
                  logo: spu.brandLogo,
                  description: spu.brandDescription,
                  sortNo: toNullableNumber(spu.brandSortNo),
                  status: toNullableNumber(spu.brandStatus),
                }
              : undefined,
          );
          const specs = toText(spu.specs) || toText(spu.unit) || "未填写规格";
          const upserted = await upsertLibrarySpu(conn, {
            tenantId,
            spu,
            brandId,
            specs,
            categoryName,
            categoryPath,
            imageUrls: normalizeImageUrls(spu.imageUrls),
            propertiesJson: JSON.stringify(properties),
            saleChannelsJson: saleChannels === null ? null : JSON.stringify(saleChannels),
            marketingTagsJson: marketingTags === null ? null : JSON.stringify(marketingTags),
            retailPrice: toNullableNumber(firstSku?.retailPrice),
          });
          if (!upserted.librarySpuId) {
            return {
              librarySpuId: null,
              syncedSkus: 0,
              conflicts: [{
                spuId: sourceSpuId,
                spuName: spu.name,
                reason: upserted.conflict || "商品主档同步冲突",
              }],
            };
          }

          const localConflicts: ArchiveSyncConflict[] = [];
          let syncedSkus = 0;
          const activeSourceSkuIds: number[] = [];
          for (const sku of activeSkus) {
            const libraryUnits = normalizeLibraryUnits(sku, unitMap.get(Number(sku.id)) || []);
            const result = await upsertLibrarySku(conn, {
              tenantId,
              librarySpuId: upserted.librarySpuId,
              spu,
              sku,
              units: libraryUnits,
            });
            if (result.librarySkuId) {
              syncedSkus += 1;
              activeSourceSkuIds.push(Number(sku.id));
            } else {
              localConflicts.push({
                spuId: sourceSpuId,
                spuName: spu.name,
                skuId: Number(sku.id),
                barcode: toNullableText(sku.barcode),
                reason: result.conflict || "SKU 同步冲突",
              });
            }
          }

          await markStaleLibrarySkusOffline(conn, tenantId, sourceSpuId, activeSourceSkuIds);
          return {
            librarySpuId: upserted.librarySpuId,
            syncedSkus,
            conflicts: localConflicts,
          };
        });

        if (outcome.librarySpuId) counters.syncedSpus += 1;
        else counters.skippedSpus += 1;
        counters.syncedSkus += outcome.syncedSkus;
        counters.conflicts += outcome.conflicts.length;
        conflictDetails.push(...outcome.conflicts);
      } catch (err) {
        counters.skippedSpus += 1;
        const reason = err instanceof Error ? err.message : String(err);
        counters.conflicts += 1;
        conflictDetails.push({ spuId: sourceSpuId, spuName: spu.name, reason });
        logger.error(`[商品档案同步] SPU ${sourceSpuId} 同步失败：${reason}`);
      }
    }

    for (const mapped of mappedSpus) {
      const sourceSpuId = Number(mapped.sourceSpuId);
      if (activeSourceSpuIds.has(sourceSpuId)) continue;
      await query(
        `UPDATE t_library_spu
         SET status = 'OFFLINE', last_synced_at = NOW(), updated_at = NOW()
         WHERE id = ? AND source_tenant_id = ?`,
        [Number(mapped.id), tenantId],
      );
      await query(
        `UPDATE t_library_sku
         SET status = 'OFFLINE', last_synced_at = NOW(), updated_at = NOW()
         WHERE source_tenant_id = ? AND source_spu_id = ?`,
        [tenantId, sourceSpuId],
      );
    }

    await finishSyncRun(runId, "SUCCESS", counters);
    const finishedAt = new Date();
    logger.info(
      `[商品档案同步] 完成 tenant=${tenantId} SPU ${counters.syncedSpus}/${counters.totalSpus} SKU ${counters.syncedSkus}/${counters.totalSkus} conflicts=${counters.conflicts}`,
    );
    return {
      runId,
      tenantId,
      status: "SUCCESS",
      ...counters,
      conflictDetails,
      startedAt: startedAt.toISOString(),
      finishedAt: finishedAt.toISOString(),
    };
  } catch (err) {
    const reason = err instanceof Error ? err.message : String(err);
    await finishSyncRun(runId, "FAILED", counters, reason).catch((logErr) => {
      logger.error("[商品档案同步] 写失败运行记录异常:", logErr);
    });
    logger.error(`[商品档案同步] 运行失败：${reason}`);
    throw err;
  }
}

/**
 * 执行一次商品档案同步。同一进程内正在执行时直接返回 SKIPPED，避免重复运行。
 */
export async function runLibraryArchiveSync(
  options: {
    triggerType?: ArchiveSyncTrigger;
    operatorName?: string | null;
    tenantId?: string;
  } = {},
): Promise<LibraryArchiveSyncResult> {
  if (activeRun) {
    const now = new Date().toISOString();
    const tenantId = options.tenantId || getProductArchiveTenantId();
    return {
      runId: 0,
      tenantId,
      status: "SKIPPED",
      totalSpus: 0,
      syncedSpus: 0,
      skippedSpus: 0,
      totalSkus: 0,
      syncedSkus: 0,
      conflicts: 0,
      conflictDetails: [],
      error: "商品档案同步正在运行，本次触发已跳过",
      startedAt: now,
      finishedAt: now,
    };
  }

  const tenantId = (options.tenantId || getProductArchiveTenantId()).trim();
  const task = runInternal({
    tenantId,
    triggerType: options.triggerType || "CRON",
    operatorName: toNullableText(options.operatorName),
  });
  activeRun = task;
  try {
    return await task;
  } finally {
    activeRun = null;
  }
}

export async function listLibraryArchiveSyncRuns(limit = 20): Promise<LibraryArchiveSyncRunRow[]> {
  const safeLimit = Math.max(1, Math.min(100, Number(limit) || 20));
  return query<LibraryArchiveSyncRunRow>(
    `SELECT id, tenant_id AS tenantId, trigger_type AS triggerType, status,
            total_spus AS totalSpus, synced_spus AS syncedSpus, skipped_spus AS skippedSpus,
            total_skus AS totalSkus, synced_skus AS syncedSkus, conflicts,
            error_message AS errorMessage, operator_name AS operatorName,
            started_at AS startedAt, finished_at AS finishedAt
     FROM t_library_archive_sync_run
     ORDER BY id DESC
     LIMIT ?`,
    [safeLimit],
  );
}

export async function getLibraryArchiveSyncStatus() {
  const latest = await queryOne<LibraryArchiveSyncRunRow>(
    `SELECT id, tenant_id AS tenantId, trigger_type AS triggerType, status,
            total_spus AS totalSpus, synced_spus AS syncedSpus, skipped_spus AS skippedSpus,
            total_skus AS totalSkus, synced_skus AS syncedSkus, conflicts,
            error_message AS errorMessage, operator_name AS operatorName,
            started_at AS startedAt, finished_at AS finishedAt
     FROM t_library_archive_sync_run
     ORDER BY id DESC
     LIMIT 1`,
  );
  return {
    sourceTenantId: getProductArchiveTenantId(),
    cron: getProductArchiveSyncCron(),
    timezone: getProductArchiveSyncTimezone(),
    latestRun: latest,
  };
}
