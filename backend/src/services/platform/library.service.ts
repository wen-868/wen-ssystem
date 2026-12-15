/**
 * 平台商品库管理服务
 *
 * 功能：SPU/SKU管理、品牌管理、API Key管理
 * 注意：商品库为平台级数据（不带 tenant_id），使用 query() / queryOne() 而非 queryWithTenant
 */

import crypto from "crypto";
import bcrypt from "bcryptjs";
import { query, queryOne, transaction, connExecute } from "../../shared/db";
import { BARCODE_DUPLICATE_MESSAGE, rowErrorMessage } from "../../shared/db-error-message";
import type { ResultSetHeader, RowDataPacket } from "mysql2";

// ─── 类型定义 ─────────────────────────────────────────────────

/** SPU 列表查询参数 */
export interface SpuListParams {
  page: number;
  pageSize: number;
  keyword?: string;
  status?: string;
  brandId?: number;
}

/** SPU 创建数据 */
export interface SpuCreateData {
  name: string;
  brandId?: number;
  categoryName?: string;
  categoryPath?: string;
  origin?: string;
  alcoholContent?: string;
  saleChannels?: string | string[];
  marketingTags?: string | string[];
  sortNo?: number;
  isNew?: boolean;
  isRecommend?: boolean;
  enabled?: boolean;
  shelfLifeOn?: boolean;
  batchOn?: boolean;
  specs?: string;
  unit?: string;
  mainImage?: string;
  imageUrls?: string | string[];
  properties?: string | Record<string, unknown>;
  description?: string;
  detail?: string;
  suggestedRetailPrice?: number;
  source?: string;
  skus?: SkuCreateData[];
}

/** SPU 更新数据 */
export interface SpuUpdateData {
  name?: string;
  brandId?: number;
  categoryName?: string;
  categoryPath?: string;
  origin?: string;
  alcoholContent?: string;
  saleChannels?: string | string[];
  marketingTags?: string | string[];
  sortNo?: number;
  isNew?: boolean;
  isRecommend?: boolean;
  enabled?: boolean;
  shelfLifeOn?: boolean;
  batchOn?: boolean;
  specs?: string;
  unit?: string;
  mainImage?: string;
  imageUrls?: string | string[];
  properties?: string | Record<string, unknown>;
  description?: string;
  detail?: string;
  suggestedRetailPrice?: number;
}

/** SKU 创建数据 */
export interface SkuCreateData {
  skuName?: string;
  barcode?: string;
  boxBarcode?: string;
  volume?: string;
  packaging?: string;
  baseUnit?: string;
  boxUnit?: string;
  boxRatio?: number;
  skuImage?: string;
  temperature?: string;
  traceEnabled?: boolean;
  warningThreshold?: number;
  safetyStock?: number;
  costPrice?: number;
  retailPrice?: number;
  wholesalePrice?: number;
  storePrice?: number;
  miniappPrice?: number;
}

/** SKU 更新数据 */
export interface SkuUpdateData {
  skuName?: string;
  barcode?: string;
  boxBarcode?: string;
  volume?: string;
  packaging?: string;
  baseUnit?: string;
  boxUnit?: string;
  boxRatio?: number;
  skuImage?: string;
  temperature?: string;
  traceEnabled?: boolean;
  warningThreshold?: number;
  safetyStock?: number;
  costPrice?: number;
  retailPrice?: number;
  wholesalePrice?: number;
  storePrice?: number;
  miniappPrice?: number;
  status?: string;
}

/** 品牌查询参数 */
export interface BrandListParams {
  page: number;
  pageSize: number;
  keyword?: string;
}

/** 品牌创建数据 */
export interface BrandCreateData {
  name: string;
  logo?: string;
  description?: string;
  originCountry?: string;
  sortNo?: number;
}

/** 品牌更新数据 */
export interface BrandUpdateData {
  name?: string;
  logo?: string;
  description?: string;
  originCountry?: string;
  sortNo?: number;
  status?: number;
}

/**
 * 品牌授权书数据（C6-1A #27）
 *
 * 三列均来自 178 迁移（`auth_letter_url` / `auth_expired_at` / `auth_status`）。
 * 口径：未上传/未设置一律 NULL，不用空串或 0 冒充（清账卡 §4.4 C1）。
 */
export interface BrandAuthLetterData {
  authLetterUrl?: string;
  authExpiredAt?: string | null;
  authStatus?: string;
}

/** 授权状态枚举（与前端 LibraryBrands.vue 的 brandAuth() 三态一致：已授权/已过期/不适用） */
export const BRAND_AUTH_STATUS = ["AUTHORIZED", "EXPIRED", "NONE"] as const;

/**
 * 类目只读聚合行（S3-110 ①）
 *
 * 一行 = 某租户的一个类目；`productCount` 为该租户挂在该类目下的商品数。
 */
interface PlatformCategoryRow {
  tenantId: string;
  tenantName: string | null;
  categoryId: number | string;
  name: string;
  parentId: number | string | null;
  status: number | string;
  productCount: number | string;
}

/** API Key 创建数据 */
export interface ApiKeyCreateData {
  appName: string;
  allowedIps?: string;
  dailyLimit?: number;
  remark?: string;
}

/** API Key 更新数据 */
export interface ApiKeyUpdateData {
  dailyLimit?: number;
  allowedIps?: string;
  status?: number;
  remark?: string;
}

/** SPU 列表行 */
interface SpuListRow {
  id: number;
  spuCode: string;
  name: string;
  brandId: number | null;
  brandName: string | null;
  categoryName: string | null;
  categoryPath: string | null;
  origin: string | null;
  alcoholContent: string | null;
  saleChannels: unknown;
  marketingTags: unknown;
  sortNo: number | null;
  isNew: number;
  isRecommend: number;
  enabled: number;
  shelfLifeOn: number;
  batchOn: number;
  sourceTenantId: string | null;
  sourceSpuCode: string | null;
  lastSyncedAt: Date | string | null;
  primaryBarcode: string | null;
  skuCount: number;
  specs: string | null;
  unit: string | null;
  mainImage: string | null;
  imageUrls: string | null;
  properties: string | null;
  description: string | null;
  suggestedRetailPrice: number | null;
  status: string;
  source: string;
  submitCount: number;
  hitCount: number;
  reviewedBy: number | null;
  reviewedAt: Date | string | null;
  createdAt: Date | string;
  updatedAt: Date | string;
}

/** SPU 详情行 */
interface SpuDetailRow {
  id: number;
  spuCode: string;
  name: string;
  brandId: number | null;
  brandName: string | null;
  categoryName: string | null;
  categoryPath: string | null;
  origin: string | null;
  alcoholContent: string | null;
  saleChannels: unknown;
  marketingTags: unknown;
  sortNo: number | null;
  isNew: number;
  isRecommend: number;
  enabled: number;
  shelfLifeOn: number;
  batchOn: number;
  sourceTenantId: string | null;
  sourceSpuCode: string | null;
  lastSyncedAt: Date | string | null;
  primaryBarcode: string | null;
  specs: string | null;
  unit: string | null;
  mainImage: string | null;
  imageUrls: string | null;
  properties: string | null;
  description: string | null;
  detail: string | null;
  suggestedRetailPrice: number | null;
  status: string;
  source: string;
  submitCount: number;
  hitCount: number;
  reviewedBy: number | null;
  reviewedAt: Date | string | null;
  createdAt: Date | string;
  updatedAt: Date | string;
}

/** SKU 行 */
interface SkuRow {
  id: number;
  spuId: number;
  skuCode: string;
  sourceSkuCode: string | null;
  barcode: string | null;
  boxBarcode: string | null;
  skuName: string | null;
  volume: string | null;
  packaging: string | null;
  baseUnit: string | null;
  boxUnit: string | null;
  boxRatio: number | null;
  skuImage: string | null;
  temperature: string | null;
  traceEnabled: number;
  warningThreshold: number;
  safetyStock: number;
  costPrice: number | string | null;
  retailPrice: number | string | null;
  wholesalePrice: number | string | null;
  storePrice: number | string | null;
  miniappPrice: number | string | null;
  status: string;
  createdAt: Date | string;
  updatedAt: Date | string;
}

/** 商品库 SKU 多单位链行 */
interface LibrarySkuUnitRow {
  id: number;
  skuId: number;
  unitName: string;
  ratio: number | string;
  barcode: string | null;
  retailPrice: number | string | null;
  wholesalePrice: number | string | null;
  storePrice: number | string | null;
  miniappPrice: number | string | null;
  isBase: number;
  sortNo: number;
}

/** 品牌行 */
interface BrandRow {
  id: number;
  name: string;
  logo: string | null;
  description: string | null;
  originCountry: string | null;
  sortNo: number;
  status: number;
  /** C6-1A：授权书 URL（178 迁移加列，NULL=未上传） */
  authLetterUrl: string | null;
  /** C6-1A：授权有效期截止（178 迁移加列，NULL=未设置） */
  authExpiredAt: Date | string | null;
  /** C6-1A：授权状态 AUTHORIZED/EXPIRED/NONE（178 迁移加列，NULL=未设置） */
  authStatus: string | null;
  createdAt: Date | string;
  updatedAt: Date | string;
}

/** API Key 列表行（不含 secret） */
interface ApiKeyListRow {
  id: number;
  appName: string;
  apiKey: string;
  allowedIps: string | null;
  dailyLimit: number;
  todayCount: number;
  lastCalledAt: Date | string | null;
  status: number;
  remark: string | null;
  createdAt: Date | string;
  updatedAt: Date | string;
}

/** API Key 统计行 */
interface ApiKeyStatsRow {
  id: number;
  appName: string;
  apiKey: string;
  dailyLimit: number;
  todayCount: number;
  lastCalledAt: Date | string | null;
  status: number;
  createdAt: Date | string;
}

/** 统计行 */
interface CountRow {
  total: number;
}

/** ID 存在性检查行 */
interface IdRow {
  id: number;
}

/** 状态行 */
interface StatusRow {
  id: number;
  status: string;
}

/** 审核流水行（C6-2-T5，t_library_spu_review_log） */
interface SpuReviewLogRow {
  id: number;
  action: string;
  fromStatus: string | null;
  toStatus: string;
  operatorId: number | null;
  operatorName: string | null;
  reason: string | null;
  createdAt: Date | string;
}

/** INSERT 返回结果行（mysql2 ResultSetHeader 包装） */
interface InsertResult {
  insertId: number;
  affectedRows: number;
}

// ─── 辅助函数 ─────────────────────────────────────────────────

/**
 * 生成 SPU 编码
 * 格式：SPU + YYYYMMDD + 3位随机数字
 */
function generateSpuCode(): string {
  const now = new Date();
  const dateStr = `${now.getFullYear()}${String(now.getMonth() + 1).padStart(2, "0")}${String(now.getDate()).padStart(2, "0")}`;
  const random = String(Math.floor(Math.random() * 900) + 100);
  return `SPU${dateStr}${random}`;
}

/**
 * 生成 API Key
 * 格式：zk_live_ + 32位随机十六进制字符串
 */
function generateApiKey(): string {
  return `zk_live_${crypto.randomBytes(16).toString("hex")}`;
}

/**
 * 生成 SKU 编码
 * 格式：SKU + 时间戳 + 3位随机数字
 */
function generateSkuCode(): string {
  return `SKU${Date.now()}${String(Math.floor(Math.random() * 900) + 100)}`;
}

function jsonParam(raw: unknown): string | null {
  if (raw === null || raw === undefined) return null;
  if (Array.isArray(raw) || typeof raw === "object") return JSON.stringify(raw);
  const text = String(raw).trim();
  return text ? text : null;
}

function boolSql(value: boolean | undefined, fallback: 0 | 1): 0 | 1 {
  if (value === undefined) return fallback;
  return value ? 1 : 0;
}

function parseStringArray(raw: unknown): string[] {
  if (Array.isArray(raw)) return raw.map((item) => String(item ?? "").trim()).filter(Boolean);
  if (typeof raw === "string") {
    const text = raw.trim();
    if (!text) return [];
    try {
      const parsed = JSON.parse(text);
      if (Array.isArray(parsed)) return parsed.map((item) => String(item ?? "").trim()).filter(Boolean);
      return parsed == null || parsed === "" ? [] : [String(parsed)];
    } catch {
      return text.split(/[\n,;]/).map((item) => item.trim()).filter(Boolean);
    }
  }
  return raw == null ? [] : [String(raw)];
}

// ─── SPU 管理 ──────────────────────────────────────────────────

/** SPU 分页列表 */
async function getSpus(params: SpuListParams) {
  const { page, pageSize, keyword, status, brandId } = params;
  const offset = (page - 1) * pageSize;
  const conditions: string[] = ["1=1"];
  const sqlParams: unknown[] = [];

  if (keyword) {
    conditions.push(
      `(
        s.name LIKE ? OR s.spu_code LIKE ? OR s.category_name LIKE ? OR s.origin LIKE ?
        OR EXISTS (
          SELECT 1 FROM t_library_sku ks
          WHERE ks.spu_id = s.id
            AND (ks.barcode LIKE ? OR ks.box_barcode LIKE ?)
        )
        OR EXISTS (
          SELECT 1 FROM t_library_sku ku
          INNER JOIN t_library_sku_unit kuu ON kuu.sku_id = ku.id
          WHERE ku.spu_id = s.id AND kuu.barcode LIKE ?
        )
      )`
    );
    const like = `%${keyword}%`;
    sqlParams.push(like, like, like, like, like, like, like);
  }
  if (status) {
    conditions.push("s.status = ?");
    sqlParams.push(status);
  }
  if (brandId) {
    conditions.push("s.brand_id = ?");
    sqlParams.push(brandId);
  }

  const where = conditions.join(" AND ");

  const [totalRow, records] = await Promise.all([
    queryOne<CountRow>(
      `SELECT COUNT(*) AS total FROM t_library_spu s WHERE ${where}`,
      sqlParams
    ),
    query<SpuListRow>(
      `SELECT s.id, s.spu_code AS spuCode, s.name, s.brand_id AS brandId,
              b.name AS brandName, s.category_name AS categoryName, s.category_path AS categoryPath,
              s.origin, s.alcohol_content AS alcoholContent, s.sale_channels AS saleChannels,
              s.marketing_tags AS marketingTags, s.sort_no AS sortNo,
              s.is_new AS isNew, s.is_recommend AS isRecommend, s.enabled,
              s.shelf_life_on AS shelfLifeOn, s.batch_on AS batchOn,
              s.specs, s.unit, s.main_image AS mainImage,
              s.image_urls AS imageUrls, s.properties, s.description,
              s.suggested_retail_price AS suggestedRetailPrice,
              s.status, s.source, s.submit_count AS submitCount,
              s.hit_count AS hitCount, s.reviewed_by AS reviewedBy,
              s.reviewed_at AS reviewedAt, s.created_at AS createdAt, s.updated_at AS updatedAt,
              s.source_tenant_id AS sourceTenantId, s.source_spu_code AS sourceSpuCode,
              s.last_synced_at AS lastSyncedAt,
              (SELECT COUNT(*) FROM t_library_sku ks2
               WHERE ks2.spu_id = s.id AND ks2.status = 'APPROVED') AS skuCount,
              (SELECT ks3.barcode FROM t_library_sku ks3
               WHERE ks3.spu_id = s.id
               ORDER BY (ks3.status = 'APPROVED') DESC, ks3.id ASC LIMIT 1) AS primaryBarcode
       FROM t_library_spu s
       LEFT JOIN t_library_brand b ON b.id = s.brand_id
       WHERE ${where}
       ORDER BY s.created_at DESC
       LIMIT ? OFFSET ?`,
      [...sqlParams, pageSize, offset]
    ),
  ]);

  return {
    total: Number(totalRow?.total ?? 0),
    page,
    pageSize,
    records: records.map((row) => ({
      ...row,
      saleChannels: parseStringArray(row.saleChannels),
      marketingTags: parseStringArray(row.marketingTags),
    })),
  };
}

/** SPU 详情（含 SKU 列表） */
async function getSpuById(id: number) {
  const spu = await queryOne<SpuDetailRow>(
    `SELECT s.id, s.spu_code AS spuCode, s.name, s.brand_id AS brandId,
            b.name AS brandName, s.category_name AS categoryName, s.category_path AS categoryPath,
            s.origin, s.alcohol_content AS alcoholContent, s.sale_channels AS saleChannels,
            s.marketing_tags AS marketingTags, s.sort_no AS sortNo,
            s.is_new AS isNew, s.is_recommend AS isRecommend, s.enabled,
            s.shelf_life_on AS shelfLifeOn, s.batch_on AS batchOn,
            s.specs, s.unit, s.main_image AS mainImage,
            s.image_urls AS imageUrls, s.properties, s.description, s.detail,
            s.suggested_retail_price AS suggestedRetailPrice,
            s.status, s.source, s.submit_count AS submitCount,
            s.hit_count AS hitCount, s.reviewed_by AS reviewedBy,
            s.reviewed_at AS reviewedAt, s.created_at AS createdAt, s.updated_at AS updatedAt,
            s.source_tenant_id AS sourceTenantId, s.source_spu_code AS sourceSpuCode,
            s.last_synced_at AS lastSyncedAt
            , (SELECT ks.barcode FROM t_library_sku ks
               WHERE ks.spu_id = s.id
               ORDER BY (ks.status = 'APPROVED') DESC, ks.id ASC LIMIT 1) AS primaryBarcode
     FROM t_library_spu s
     LEFT JOIN t_library_brand b ON b.id = s.brand_id
     WHERE s.id = ?`,
    [id]
  );

  if (!spu) return null;

  // 查询关联 SKU 列表
  const skus = await query<SkuRow>(
    `SELECT id, spu_id AS spuId, sku_code AS skuCode, source_sku_code AS sourceSkuCode,
            barcode, box_barcode AS boxBarcode, sku_name AS skuName,
            volume, packaging, base_unit AS baseUnit, box_unit AS boxUnit,
            box_ratio AS boxRatio, sku_image AS skuImage, temperature,
            trace_enabled AS traceEnabled, warning_threshold AS warningThreshold,
            safety_stock AS safetyStock,
            cost_price AS costPrice, retail_price AS retailPrice,
            wholesale_price AS wholesalePrice, store_price AS storePrice,
            miniapp_price AS miniappPrice,
            status, created_at AS createdAt, updated_at AS updatedAt
     FROM t_library_sku
     WHERE spu_id = ?
     ORDER BY created_at ASC`,
    [id]
  );

  const unitsBySku = await loadUnitsForSkus(skus.map((sku) => Number(sku.id)));
  return {
    ...spu,
    saleChannels: parseStringArray(spu.saleChannels),
    marketingTags: parseStringArray(spu.marketingTags),
    skus: skus.map((sku) => ({ ...sku, units: unitsBySku.get(Number(sku.id)) || [] })),
  };
}

/** 批量加载商品库 SKU 多单位链 */
async function loadUnitsForSkus(skuIds: number[]): Promise<Map<number, LibrarySkuUnitRow[]>> {
  const result = new Map<number, LibrarySkuUnitRow[]>();
  if (skuIds.length === 0) return result;
  const placeholders = skuIds.map(() => "?").join(",");
  const rows = await query<LibrarySkuUnitRow>(
    `SELECT id, sku_id AS skuId, unit_name AS unitName, ratio, barcode,
            retail_price AS retailPrice, wholesale_price AS wholesalePrice,
            store_price AS storePrice, miniapp_price AS miniappPrice,
            is_base AS isBase, sort_no AS sortNo
     FROM t_library_sku_unit
     WHERE sku_id IN (${placeholders})
     ORDER BY is_base DESC, sort_no ASC, id ASC`,
    skuIds,
  );
  for (const row of rows) {
    const key = Number(row.skuId);
    const list = result.get(key) || [];
    list.push(row);
    result.set(key, list);
  }
  return result;
}

/** 创建 SPU（同时创建关联 SKU） */
async function createSpu(data: SpuCreateData) {
  const result = await transaction(async (conn) => {
    // 生成 spu_code，检查唯一性
    let spuCode = generateSpuCode();
    const [existing] = await conn.query<(IdRow & RowDataPacket)[]>(
      "SELECT id FROM t_library_spu WHERE spu_code = ?",
      [spuCode]
    );
    // 极小概率碰撞，再生成一次
    if (existing.length > 0) {
      spuCode = generateSpuCode();
    }

    // 如果有品牌 ID，检查品牌是否存在
    if (data.brandId) {
      const [brand] = await conn.query<(IdRow & RowDataPacket)[]>(
        "SELECT id FROM t_library_brand WHERE id = ?",
        [data.brandId]
      );
      if (brand.length === 0) {
        throw Object.assign(new Error("品牌不存在"), { statusCode: 400 });
      }
    }

    // 插入 SPU
    const [insertResult] = await connExecute<ResultSetHeader>(
      conn,
      `INSERT INTO t_library_spu
       (spu_code, name, brand_id, category_name, category_path, origin,
        specs, unit, main_image, image_urls, properties, sale_channels, marketing_tags,
        alcohol_content, sort_no, is_new, is_recommend, enabled, shelf_life_on, batch_on,
        description, detail, suggested_retail_price, status, source)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, CAST(? AS JSON), CAST(? AS JSON),
               CAST(? AS JSON), CAST(? AS JSON), ?, ?, ?, ?, ?, ?, ?,
               ?, ?, ?, 'PENDING', ?)`,
      [
        spuCode,
        data.name,
        data.brandId ?? null,
        data.categoryName ?? null,
        data.categoryPath ?? null,
        data.origin ?? null,
        data.specs ?? null,
        data.unit ?? null,
        data.mainImage ?? null,
        jsonParam(data.imageUrls),
        jsonParam(data.properties),
        jsonParam(data.saleChannels),
        jsonParam(data.marketingTags),
        data.alcoholContent ?? null,
        data.sortNo ?? 0,
        boolSql(data.isNew, 0),
        boolSql(data.isRecommend, 0),
        boolSql(data.enabled, 1),
        boolSql(data.shelfLifeOn, 1),
        boolSql(data.batchOn, 0),
        data.description ?? null,
        data.detail ?? null,
        data.suggestedRetailPrice ?? null,
        data.source ?? "OFFICIAL",
      ]
    );

    const spuId = insertResult.insertId;

    // 批量插入 SKU
    if (data.skus && data.skus.length > 0) {
      for (const sku of data.skus) {
        const skuCode = generateSkuCode();
        await connExecute<ResultSetHeader>(
          conn,
          `INSERT INTO t_library_sku
           (spu_id, sku_code, barcode, box_barcode, sku_name, volume, packaging,
            base_unit, box_unit, box_ratio, sku_image, temperature, trace_enabled,
            warning_threshold, safety_stock, cost_price, retail_price, wholesale_price, store_price,
            miniapp_price, status)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'PENDING')`,
          [
            spuId,
            skuCode,
            sku.barcode ?? null,
            sku.boxBarcode ?? null,
            sku.skuName ?? null,
            sku.volume ?? null,
            sku.packaging ?? null,
            sku.baseUnit ?? null,
            sku.boxUnit ?? null,
            sku.boxRatio ?? null,
            sku.skuImage ?? null,
            sku.temperature ?? "NORMAL",
            boolSql(sku.traceEnabled, 0),
            sku.warningThreshold ?? 0,
            sku.safetyStock ?? 0,
            sku.costPrice ?? null,
            sku.retailPrice ?? null,
            sku.wholesalePrice ?? null,
            sku.storePrice ?? null,
            sku.miniappPrice ?? null,
          ]
        );
      }
    }

    return { id: spuId, spuCode };
  });

  return result;
}

/** 更新 SPU */
async function updateSpu(id: number, data: SpuUpdateData) {
  const existing = await queryOne<IdRow>(
    "SELECT id FROM t_library_spu WHERE id = ?",
    [id]
  );
  if (!existing) {
    throw Object.assign(new Error("SPU不存在"), { statusCode: 404 });
  }

  const fields: string[] = [];
  const values: unknown[] = [];

  if (data.name !== undefined) {
    fields.push("name = ?");
    values.push(data.name);
  }
  if (data.brandId !== undefined) {
    fields.push("brand_id = ?");
    values.push(data.brandId);
  }
  if (data.categoryName !== undefined) {
    fields.push("category_name = ?");
    values.push(data.categoryName);
  }
  if (data.categoryPath !== undefined) {
    fields.push("category_path = ?");
    values.push(data.categoryPath);
  }
  if (data.origin !== undefined) {
    fields.push("origin = ?");
    values.push(data.origin);
  }
  if (data.alcoholContent !== undefined) {
    fields.push("alcohol_content = ?");
    values.push(data.alcoholContent);
  }
  if (data.saleChannels !== undefined) {
    fields.push("sale_channels = CAST(? AS JSON)");
    values.push(jsonParam(data.saleChannels));
  }
  if (data.marketingTags !== undefined) {
    fields.push("marketing_tags = CAST(? AS JSON)");
    values.push(jsonParam(data.marketingTags));
  }
  if (data.sortNo !== undefined) {
    fields.push("sort_no = ?");
    values.push(data.sortNo);
  }
  if (data.isNew !== undefined) {
    fields.push("is_new = ?");
    values.push(boolSql(data.isNew, 0));
  }
  if (data.isRecommend !== undefined) {
    fields.push("is_recommend = ?");
    values.push(boolSql(data.isRecommend, 0));
  }
  if (data.enabled !== undefined) {
    fields.push("enabled = ?");
    values.push(boolSql(data.enabled, 1));
  }
  if (data.shelfLifeOn !== undefined) {
    fields.push("shelf_life_on = ?");
    values.push(boolSql(data.shelfLifeOn, 1));
  }
  if (data.batchOn !== undefined) {
    fields.push("batch_on = ?");
    values.push(boolSql(data.batchOn, 0));
  }
  if (data.specs !== undefined) {
    fields.push("specs = ?");
    values.push(data.specs);
  }
  if (data.unit !== undefined) {
    fields.push("unit = ?");
    values.push(data.unit);
  }
  if (data.mainImage !== undefined) {
    fields.push("main_image = ?");
    values.push(data.mainImage);
  }
  if (data.imageUrls !== undefined) {
    fields.push("image_urls = CAST(? AS JSON)");
    values.push(jsonParam(data.imageUrls));
  }
  if (data.properties !== undefined) {
    fields.push("properties = CAST(? AS JSON)");
    values.push(jsonParam(data.properties));
  }
  if (data.description !== undefined) {
    fields.push("description = ?");
    values.push(data.description);
  }
  if (data.detail !== undefined) {
    fields.push("detail = ?");
    values.push(data.detail);
  }
  if (data.suggestedRetailPrice !== undefined) {
    fields.push("suggested_retail_price = ?");
    values.push(data.suggestedRetailPrice);
  }

  if (fields.length === 0) {
    return { id, updated: true };
  }

  values.push(id);
  await query(
    `UPDATE t_library_spu SET ${fields.join(", ")} WHERE id = ?`,
    values
  );

  return { id, updated: true };
}

/**
 * SPU 状态机（S3-110 ②，凌舟裁定 C6-1B Q2）
 *
 * 允许的流转：`PENDING → APPROVED / REJECTED`（审核，保持不变）、`APPROVED ↔ OFFLINE`（上下架）。
 * 修复前的实现只有 `PENDING → APPROVED / REJECTED` 一条边且要求当前状态必须是 PENDING
 * ⇒ 已发布商品下架、已下架商品重新上架**必然 400**；OFFLINE 只能人工改库到达，
 * 连带 deleteSpu 的「仅 OFFLINE 可删」也无法经 API 到达。
 * 未列出的流转（如 PENDING → OFFLINE、APPROVED → REJECTED）一律 400，不放开。
 */
const SPU_STATUS_TRANSITIONS: Record<string, readonly string[]> = {
  PENDING: ["APPROVED", "REJECTED"],
  APPROVED: ["OFFLINE"],
  OFFLINE: ["APPROVED"]
};

/** 合法的目标状态全集（用于把「状态值非法」与「流转非法」区分开报错） */
const SPU_TARGET_STATUSES: readonly string[] = ["APPROVED", "REJECTED", "OFFLINE"];

/**
 * SPU 状态流转（审核 / 上下架）
 *
 * 列名沿用既有 reviewed_by / reviewed_at（不新增列、不改既有列定义）：
 * 两者记录「最近一次状态流转的操作人与时间」。
 *
 * C6-2-T5：成功流转后在同一处追加一行审核流水（t_library_spu_review_log，迁移 183）。
 * 既有语义一字不改 —— 合法转移集合、返回体、错误码全部保持原样，只是"成功时多写一行流水"。
 */
async function reviewSpu(
  id: number,
  status: string,
  reviewedBy: number,
  operatorName?: string | null,
  reason?: string | null
) {
  if (!SPU_TARGET_STATUSES.includes(status)) {
    throw Object.assign(
      new Error("无效的状态值，仅允许 APPROVED / REJECTED / OFFLINE"),
      { statusCode: 400 }
    );
  }

  const spu = await queryOne<StatusRow>(
    "SELECT id, status FROM t_library_spu WHERE id = ?",
    [id]
  );
  if (!spu) {
    throw Object.assign(new Error("SPU不存在"), { statusCode: 404 });
  }

  const allowedTargets = SPU_STATUS_TRANSITIONS[String(spu.status)] ?? [];
  if (!allowedTargets.includes(status)) {
    throw Object.assign(
      new Error(
        `SPU 当前状态 ${spu.status} 不允许流转为 ${status}` +
        `（允许：${allowedTargets.length > 0 ? allowedTargets.join(" / ") : "无"}）`
      ),
      { statusCode: 400 }
    );
  }

  // S3-121：状态变更（UPDATE）与审核流水（INSERT）必须在**同一事务**内 ——
  // 否则 INSERT 失败会留下"状态已改、流水缺失"的半成功。
  // 两条语句的 SQL 与参数一字不改，只把执行入口换成事务连接 conn；
  // 不吞错：写流水失败即整体失败并整体回滚（不用 try/catch 把失败洗成 200，红线④）。
  await transaction(async (conn) => {
    await connExecute<ResultSetHeader>(
      conn,
      `UPDATE t_library_spu SET status = ?, reviewed_by = ?, reviewed_at = NOW(), updated_at = NOW()
       WHERE id = ?`,
      [status, reviewedBy, id]
    );

    // C6-2-T5 流水留痕：action 由真实转移推导，前后状态取真实值，操作人取当前平台令牌主体。
    await connExecute<ResultSetHeader>(
      conn,
      `INSERT INTO t_library_spu_review_log
         (spu_id, action, from_status, to_status, operator_id, operator_name, reason)
       VALUES (?, ?, ?, ?, ?, ?, ?)`,
      [
        id,
        deriveReviewAction(status),
        normalizeReviewLogText(spu.status, 16),
        normalizeReviewLogText(status, 16),
        reviewedBy,
        normalizeReviewLogText(operatorName, 64),
        normalizeReviewLogText(reason, 255)
      ]
    );
  });

  return { id, status, reviewedBy };
}

/**
 * 审核流水动作推导（C6-2-T5 派单卡交付物③ 逐字口径）
 *
 * 既有状态机只有三条目标边（PENDING → APPROVED / REJECTED、APPROVED ↔ OFFLINE）：
 *   → OFFLINE  ⇒ OFFLINE（下架）
 *   → REJECTED ⇒ REJECT（驳回）
 *   → APPROVED ⇒ APPROVE（PENDING 审核通过，或 OFFLINE 重新上架）
 * SUBMIT（提交审核）当前无写点 —— 既有代码没有"提交审核"入口，故不产生该动作值。
 */
function deriveReviewAction(toStatus: string): "APPROVE" | "REJECT" | "OFFLINE" {
  if (toStatus === "OFFLINE") return "OFFLINE";
  if (toStatus === "REJECTED") return "REJECT";
  return "APPROVE";
}

/**
 * 流水文本列归一化：去首尾空白后为空 ⇒ NULL（不得用空串冒充"未填写"）；
 * 超出列宽 ⇒ 截断到列宽（VARCHAR 列口径由迁移 183 钉死，详见本单回传卡"风险与自我报备"）。
 */
function normalizeReviewLogText(value: string | null | undefined, maxLength: number): string | null {
  if (value === null || value === undefined) return null;
  const text = String(value).trim();
  if (text === "") return null;
  return text.slice(0, maxLength);
}

/**
 * SPU 审核流水读取（C6-2-T5 交付物②）
 *
 * GET /api/platform/library/spus/:id/review-logs 的唯一落点：
 *   - SPU 不存在 ⇒ 抛 404（不返回空数组冒充"无流水"）；
 *   - 无流水 ⇒ 空数组（诚实空态，零假数据）；
 *   - 排序：created_at 降序，同秒按 id 降序（最新在最前）。
 */
async function getSpuReviewLogs(spuId: number) {
  const spu = await queryOne<IdRow>(
    "SELECT id FROM t_library_spu WHERE id = ?",
    [spuId]
  );
  if (!spu) {
    throw Object.assign(new Error("SPU不存在"), { statusCode: 404 });
  }

  return query<SpuReviewLogRow>(
    `SELECT id, action, from_status AS fromStatus, to_status AS toStatus,
            operator_id AS operatorId, operator_name AS operatorName,
            reason, created_at AS createdAt
     FROM t_library_spu_review_log
     WHERE spu_id = ?
     ORDER BY created_at DESC, id DESC`,
    [spuId]
  );
}

/** 删除 SPU（仅 OFFLINE 状态可删） */
async function deleteSpu(id: number) {
  const spu = await queryOne<StatusRow>(
    "SELECT id, status FROM t_library_spu WHERE id = ?",
    [id]
  );
  if (!spu) {
    throw Object.assign(new Error("SPU不存在"), { statusCode: 404 });
  }
  if (spu.status !== "OFFLINE") {
    throw Object.assign(new Error("仅下线状态的SPU可以删除"), { statusCode: 400 });
  }

  // 事务中同时删除关联 SKU
  await transaction(async (conn) => {
    await connExecute<ResultSetHeader>(conn, "DELETE FROM t_library_sku WHERE spu_id = ?", [id]);
    await connExecute<ResultSetHeader>(conn, "DELETE FROM t_library_spu WHERE id = ?", [id]);
  });

  return { id, deleted: true };
}

/** 批量导入 SPU */
async function importSpus(list: SpuCreateData[]) {
  let successCount = 0;
  let failCount = 0;
  const errors: { index: number; name: string; reason: string }[] = [];

  for (let i = 0; i < list.length; i++) {
    const item = list[i];
    if (!item.name) {
      failCount++;
      errors.push({ index: i, name: item.name || "未知", reason: "缺少商品名称" });
      continue;
    }
    try {
      await createSpu(item);
      successCount++;
    } catch (err: unknown) {
      failCount++;
      // S3-155：撞唯一键不得把回库报错原文回给调用方（条码/其它键分别给商品库领域文案）
      const reason = rowErrorMessage(err, {
        barcodeMessage: BARCODE_DUPLICATE_MESSAGE,
        dupMessage: "商品库中已存在相同编码或同名同品牌同规格的商品",
      });
      errors.push({ index: i, name: item.name, reason });
    }
  }

  return { total: list.length, successCount, failCount, errors };
}

// ─── 类目（只读聚合） ──────────────────────────────────────────

/**
 * 类目只读聚合（S3-110 ①，凌舟裁定 C6-1B Q1）
 *
 * 只读：全程单条 SELECT，不写入任何表（含 t_platform_config）。
 * 平台侧跨租户聚合 `t_product_category`，左连 `t_tenant` 取租户展示名
 * （`tenant_name` 优先、缺省回退 `company_name`，与 platform-monitor-ops.service.ts 同口径），
 * 左连 `t_product_spu` 按 (tenant_id, category_id) 计数得「挂载商品数」
 * （口径同 category.service.remove 的「该分类下有商品」判定：按租户 + 分类计数，不额外过滤商品状态）。
 * 商品库为平台级数据，与同文件既有查询一致使用 `query()`（不注入 tenant_id 过滤）。
 */
async function getCategoryOverview() {
  return query<PlatformCategoryRow>(
    `SELECT c.tenant_id AS tenantId,
            COALESCE(t.tenant_name, t.company_name) AS tenantName,
            c.id AS categoryId,
            c.name AS name,
            c.parent_id AS parentId,
            c.status AS status,
            COALESCE(p.product_count, 0) AS productCount
     FROM t_product_category c
     LEFT JOIN t_tenant t ON t.id = c.tenant_id
     LEFT JOIN (
       SELECT tenant_id, category_id, COUNT(*) AS product_count
       FROM t_product_spu
       GROUP BY tenant_id, category_id
     ) p ON p.tenant_id = c.tenant_id AND p.category_id = c.id
     ORDER BY c.tenant_id ASC, c.sort_no ASC, c.id ASC`,
    []
  );
}

// ─── SKU 管理 ──────────────────────────────────────────────────

/** 获取 SPU 下的 SKU 列表 */
async function getSkusBySpuId(spuId: number) {
  const skus = await query<SkuRow>(
    `SELECT id, spu_id AS spuId, sku_code AS skuCode, source_sku_code AS sourceSkuCode,
            barcode, box_barcode AS boxBarcode, sku_name AS skuName,
            volume, packaging, base_unit AS baseUnit, box_unit AS boxUnit,
            box_ratio AS boxRatio, sku_image AS skuImage, temperature,
            trace_enabled AS traceEnabled, warning_threshold AS warningThreshold,
            safety_stock AS safetyStock,
            cost_price AS costPrice, retail_price AS retailPrice,
            wholesale_price AS wholesalePrice, store_price AS storePrice,
            miniapp_price AS miniappPrice,
            status, created_at AS createdAt, updated_at AS updatedAt
     FROM t_library_sku
     WHERE spu_id = ?
     ORDER BY created_at ASC`,
    [spuId]
  );
  const unitsBySku = await loadUnitsForSkus(skus.map((sku) => Number(sku.id)));
  return skus.map((sku) => ({ ...sku, units: unitsBySku.get(Number(sku.id)) || [] }));
}

/** 为 SPU 添加 SKU */
async function addSku(spuId: number, data: SkuCreateData) {
  // 检查 SPU 是否存在
  const spu = await queryOne<IdRow>(
    "SELECT id FROM t_library_spu WHERE id = ?",
    [spuId]
  );
  if (!spu) {
    throw Object.assign(new Error("SPU不存在"), { statusCode: 404 });
  }

  // 如果有 barcode，检查唯一性
  if (data.barcode) {
    const existing = await queryOne<IdRow>(
      "SELECT id FROM t_library_sku WHERE barcode = ?",
      [data.barcode]
    );
    if (existing) {
      throw Object.assign(new Error("条码已存在"), { statusCode: 400 });
    }
  }

  // 生成 SKU 编码
  const skuCode = generateSkuCode();

  const result = await query<InsertResult>(
    `INSERT INTO t_library_sku
     (spu_id, sku_code, barcode, box_barcode, sku_name, volume, packaging,
      base_unit, box_unit, box_ratio, sku_image, temperature, trace_enabled,
      warning_threshold, safety_stock, cost_price, retail_price, wholesale_price, store_price,
      miniapp_price, status)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'PENDING')`,
    [
      spuId,
      skuCode,
      data.barcode ?? null,
      data.boxBarcode ?? null,
      data.skuName ?? null,
      data.volume ?? null,
      data.packaging ?? null,
      data.baseUnit ?? null,
      data.boxUnit ?? null,
      data.boxRatio ?? null,
      data.skuImage ?? null,
      data.temperature ?? "NORMAL",
      boolSql(data.traceEnabled, 0),
      data.warningThreshold ?? 0,
      data.safetyStock ?? 0,
      data.costPrice ?? null,
      data.retailPrice ?? null,
      data.wholesalePrice ?? null,
      data.storePrice ?? null,
      data.miniappPrice ?? null,
    ]
  );

  const insertResult = result as unknown as InsertResult;
  return { id: insertResult.insertId, skuCode };
}

/** 更新 SKU */
async function updateSku(id: number, data: SkuUpdateData) {
  const existing = await queryOne<IdRow>(
    "SELECT id FROM t_library_sku WHERE id = ?",
    [id]
  );
  if (!existing) {
    throw Object.assign(new Error("SKU不存在"), { statusCode: 404 });
  }

  // 如果更新 barcode，检查唯一性
  if (data.barcode) {
    const dup = await queryOne<IdRow>(
      "SELECT id FROM t_library_sku WHERE barcode = ? AND id != ?",
      [data.barcode, id]
    );
    if (dup) {
      throw Object.assign(new Error("条码已存在"), { statusCode: 400 });
    }
  }

  const fields: string[] = [];
  const values: unknown[] = [];

  if (data.skuName !== undefined) {
    fields.push("sku_name = ?");
    values.push(data.skuName);
  }
  if (data.barcode !== undefined) {
    fields.push("barcode = ?");
    values.push(data.barcode);
  }
  if (data.boxBarcode !== undefined) {
    fields.push("box_barcode = ?");
    values.push(data.boxBarcode);
  }
  if (data.volume !== undefined) {
    fields.push("volume = ?");
    values.push(data.volume);
  }
  if (data.packaging !== undefined) {
    fields.push("packaging = ?");
    values.push(data.packaging);
  }
  if (data.baseUnit !== undefined) {
    fields.push("base_unit = ?");
    values.push(data.baseUnit);
  }
  if (data.boxUnit !== undefined) {
    fields.push("box_unit = ?");
    values.push(data.boxUnit);
  }
  if (data.boxRatio !== undefined) {
    fields.push("box_ratio = ?");
    values.push(data.boxRatio);
  }
  if (data.skuImage !== undefined) {
    fields.push("sku_image = ?");
    values.push(data.skuImage);
  }
  if (data.temperature !== undefined) {
    fields.push("temperature = ?");
    values.push(data.temperature);
  }
  if (data.traceEnabled !== undefined) {
    fields.push("trace_enabled = ?");
    values.push(boolSql(data.traceEnabled, 0));
  }
  if (data.warningThreshold !== undefined) {
    fields.push("warning_threshold = ?");
    values.push(data.warningThreshold);
  }
  if (data.safetyStock !== undefined) {
    fields.push("safety_stock = ?");
    values.push(data.safetyStock);
  }
  if (data.costPrice !== undefined) {
    fields.push("cost_price = ?");
    values.push(data.costPrice);
  }
  if (data.retailPrice !== undefined) {
    fields.push("retail_price = ?");
    values.push(data.retailPrice);
  }
  if (data.wholesalePrice !== undefined) {
    fields.push("wholesale_price = ?");
    values.push(data.wholesalePrice);
  }
  if (data.storePrice !== undefined) {
    fields.push("store_price = ?");
    values.push(data.storePrice);
  }
  if (data.miniappPrice !== undefined) {
    fields.push("miniapp_price = ?");
    values.push(data.miniappPrice);
  }
  if (data.status !== undefined) {
    fields.push("status = ?");
    values.push(data.status);
  }

  if (fields.length === 0) {
    return { id, updated: true };
  }

  values.push(id);
  await query(
    `UPDATE t_library_sku SET ${fields.join(", ")} WHERE id = ?`,
    values
  );

  return { id, updated: true };
}

/** 删除 SKU */
async function deleteSku(id: number) {
  const existing = await queryOne<IdRow>(
    "SELECT id FROM t_library_sku WHERE id = ?",
    [id]
  );
  if (!existing) {
    throw Object.assign(new Error("SKU不存在"), { statusCode: 404 });
  }

  await query("DELETE FROM t_library_sku WHERE id = ?", [id]);
  return { id, deleted: true };
}

// ─── 品牌管理 ──────────────────────────────────────────────────

/** 品牌分页列表 */
async function getBrands(params: BrandListParams) {
  const { page, pageSize, keyword } = params;
  const offset = (page - 1) * pageSize;
  const conditions: string[] = ["1=1"];
  const sqlParams: unknown[] = [];

  if (keyword) {
    conditions.push("(name LIKE ? OR origin_country LIKE ?)");
    const like = `%${keyword}%`;
    sqlParams.push(like, like);
  }

  const where = conditions.join(" AND ");

  const [totalRow, records] = await Promise.all([
    queryOne<CountRow>(
      `SELECT COUNT(*) AS total FROM t_library_brand WHERE ${where}`,
      sqlParams
    ),
    query<BrandRow>(
      `SELECT id, name, logo, description, origin_country AS originCountry,
              sort_no AS sortNo, status,
              auth_letter_url AS authLetterUrl, auth_expired_at AS authExpiredAt,
              auth_status AS authStatus,
              created_at AS createdAt, updated_at AS updatedAt
       FROM t_library_brand
       WHERE ${where}
       ORDER BY sort_no ASC, created_at DESC
       LIMIT ? OFFSET ?`,
      [...sqlParams, pageSize, offset]
    ),
  ]);

  return {
    total: Number(totalRow?.total ?? 0),
    page,
    pageSize,
    records,
  };
}

/** 创建品牌 */
async function createBrand(data: BrandCreateData) {
  // 检查品牌名唯一性
  const existing = await queryOne<IdRow>(
    "SELECT id FROM t_library_brand WHERE name = ?",
    [data.name]
  );
  if (existing) {
    throw Object.assign(new Error("品牌名称已存在"), { statusCode: 400 });
  }

  const result = await query<InsertResult>(
    `INSERT INTO t_library_brand (name, logo, description, origin_country, sort_no, status)
     VALUES (?, ?, ?, ?, ?, 1)`,
    [
      data.name,
      data.logo ?? null,
      data.description ?? null,
      data.originCountry ?? null,
      data.sortNo ?? 0,
    ]
  );

  const insertResult = result as unknown as InsertResult;
  return { id: insertResult.insertId };
}

/** 更新品牌 */
async function updateBrand(id: number, data: BrandUpdateData) {
  const existing = await queryOne<IdRow>(
    "SELECT id FROM t_library_brand WHERE id = ?",
    [id]
  );
  if (!existing) {
    throw Object.assign(new Error("品牌不存在"), { statusCode: 404 });
  }

  // 如果更新名称，检查唯一性
  if (data.name) {
    const dup = await queryOne<IdRow>(
      "SELECT id FROM t_library_brand WHERE name = ? AND id != ?",
      [data.name, id]
    );
    if (dup) {
      throw Object.assign(new Error("品牌名称已存在"), { statusCode: 400 });
    }
  }

  const fields: string[] = [];
  const values: unknown[] = [];

  if (data.name !== undefined) {
    fields.push("name = ?");
    values.push(data.name);
  }
  if (data.logo !== undefined) {
    fields.push("logo = ?");
    values.push(data.logo);
  }
  if (data.description !== undefined) {
    fields.push("description = ?");
    values.push(data.description);
  }
  if (data.originCountry !== undefined) {
    fields.push("origin_country = ?");
    values.push(data.originCountry);
  }
  if (data.sortNo !== undefined) {
    fields.push("sort_no = ?");
    values.push(data.sortNo);
  }
  if (data.status !== undefined) {
    fields.push("status = ?");
    values.push(data.status);
  }

  if (fields.length === 0) {
    return { id, updated: true };
  }

  values.push(id);
  await query(
    `UPDATE t_library_brand SET ${fields.join(", ")} WHERE id = ?`,
    values
  );

  return { id, updated: true };
}

/**
 * 更新品牌授权书信息（C6-1A #27：POST /api/platform/library/brands/:id/auth-letter）
 *
 * 清账依据：C6-0 §三.1 #27（LibraryBrands.vue:253）「无品牌授权书上传端点/列」，
 * 落地方式 = 178 迁移 INSTANT 加列（C1 三列）+ 复用既有上传通道写 URL（裁定 R4：不引入 OSS）。
 * 只写传入的字段，未传入的一律不动（避免用 NULL 覆盖既有授权信息）。
 */
async function updateBrandAuthLetter(id: number, data: BrandAuthLetterData) {
  const existing = await queryOne<IdRow>(
    "SELECT id FROM t_library_brand WHERE id = ?",
    [id]
  );
  if (!existing) {
    throw Object.assign(new Error("品牌不存在"), { statusCode: 404 });
  }

  if (data.authStatus !== undefined && !(BRAND_AUTH_STATUS as readonly string[]).includes(data.authStatus)) {
    throw Object.assign(
      new Error("授权状态只能是 AUTHORIZED/EXPIRED/NONE"),
      { statusCode: 400 }
    );
  }
  if (
    data.authExpiredAt !== undefined &&
    data.authExpiredAt !== null &&
    !/^\d{4}-\d{2}-\d{2}([ T]\d{2}:\d{2}(:\d{2})?)?$/.test(data.authExpiredAt)
  ) {
    throw Object.assign(new Error("授权有效期格式应为 YYYY-MM-DD"), { statusCode: 400 });
  }

  const fields: string[] = [];
  const values: unknown[] = [];
  if (data.authLetterUrl !== undefined) {
    fields.push("auth_letter_url = ?");
    values.push(data.authLetterUrl);
  }
  if (data.authExpiredAt !== undefined) {
    fields.push("auth_expired_at = ?");
    values.push(data.authExpiredAt);
  }
  if (data.authStatus !== undefined) {
    fields.push("auth_status = ?");
    values.push(data.authStatus);
  }

  if (fields.length === 0) {
    return { id, updated: false };
  }

  values.push(id);
  await query(
    `UPDATE t_library_brand SET ${fields.join(", ")} WHERE id = ?`,
    values
  );

  const row = await queryOne<{
    authLetterUrl: string | null;
    authExpiredAt: Date | string | null;
    authStatus: string | null;
  }>(
    `SELECT auth_letter_url AS authLetterUrl, auth_expired_at AS authExpiredAt,
            auth_status AS authStatus
     FROM t_library_brand WHERE id = ?`,
    [id]
  );

  return {
    id,
    updated: true,
    authLetterUrl: row?.authLetterUrl ?? null,
    authExpiredAt: row?.authExpiredAt ?? null,
    authStatus: row?.authStatus ?? null
  };
}

/** 删除品牌（检查 SPU 引用） */
async function deleteBrand(id: number) {
  const existing = await queryOne<IdRow>(
    "SELECT id FROM t_library_brand WHERE id = ?",
    [id]
  );
  if (!existing) {
    throw Object.assign(new Error("品牌不存在"), { statusCode: 404 });
  }

  // 检查是否有 SPU 引用此品牌
  const refCount = await queryOne<CountRow>(
    "SELECT COUNT(*) AS total FROM t_library_spu WHERE brand_id = ?",
    [id]
  );
  if (refCount && refCount.total > 0) {
    throw Object.assign(new Error(`该品牌下有 ${refCount.total} 个商品SPU，无法删除`), { statusCode: 400 });
  }

  await query("DELETE FROM t_library_brand WHERE id = ?", [id]);
  return { id, deleted: true };
}

// ─── API Key 管理 ──────────────────────────────────────────────

/** API Key 列表（不返回 api_secret） */
async function getApiKeys() {
  const rows = await query<ApiKeyListRow>(
    `SELECT id, app_name AS appName, api_key AS apiKey,
            allowed_ips AS allowedIps, daily_limit AS dailyLimit,
            today_count AS todayCount, last_called_at AS lastCalledAt,
            status, remark, created_at AS createdAt, updated_at AS updatedAt
     FROM t_library_api_key
     ORDER BY created_at DESC`
  );
  return rows;
}

/** 创建 API Key */
async function createApiKey(data: ApiKeyCreateData) {
  // 生成 API Key 和 Secret
  const apiKey = generateApiKey();
  const apiSecretRaw = crypto.randomBytes(24).toString("hex");
  const apiSecretHash = await bcrypt.hash(apiSecretRaw, 10);

  const result = await query<InsertResult>(
    `INSERT INTO t_library_api_key
     (app_name, api_key, api_secret, allowed_ips, daily_limit, today_count, status, remark)
     VALUES (?, ?, ?, ?, ?, 0, 1, ?)`,
    [
      data.appName,
      apiKey,
      apiSecretHash,
      data.allowedIps ?? null,
      data.dailyLimit ?? 1000,
      data.remark ?? null,
    ]
  );

  const insertResult = result as unknown as InsertResult;
  // 明文 secret 仅此一次返回，后续不可查
  return {
    id: insertResult.insertId,
    apiKey,
    apiSecret: apiSecretRaw,
  };
}

/** 更新 API Key（限额/IP/状态） */
async function updateApiKey(id: number, data: ApiKeyUpdateData) {
  const existing = await queryOne<IdRow>(
    "SELECT id FROM t_library_api_key WHERE id = ?",
    [id]
  );
  if (!existing) {
    throw Object.assign(new Error("API Key不存在"), { statusCode: 404 });
  }

  const fields: string[] = [];
  const values: unknown[] = [];

  if (data.dailyLimit !== undefined) {
    fields.push("daily_limit = ?");
    values.push(data.dailyLimit);
  }
  if (data.allowedIps !== undefined) {
    fields.push("allowed_ips = ?");
    values.push(data.allowedIps);
  }
  if (data.status !== undefined) {
    fields.push("status = ?");
    values.push(data.status);
  }
  if (data.remark !== undefined) {
    fields.push("remark = ?");
    values.push(data.remark);
  }

  if (fields.length === 0) {
    return { id, updated: true };
  }

  values.push(id);
  await query(
    `UPDATE t_library_api_key SET ${fields.join(", ")} WHERE id = ?`,
    values
  );

  return { id, updated: true };
}

/** 吊销 API Key */
async function deleteApiKey(id: number) {
  const existing = await queryOne<IdRow>(
    "SELECT id FROM t_library_api_key WHERE id = ?",
    [id]
  );
  if (!existing) {
    throw Object.assign(new Error("API Key不存在"), { statusCode: 404 });
  }

  await query("DELETE FROM t_library_api_key WHERE id = ?", [id]);
  return { id, deleted: true };
}

/** API Key 调用统计 */
async function getApiKeyStats(id: number) {
  const keyRow = await queryOne<ApiKeyStatsRow>(
    `SELECT id, app_name AS appName, api_key AS apiKey,
            daily_limit AS dailyLimit, today_count AS todayCount,
            last_called_at AS lastCalledAt, status,
            created_at AS createdAt
     FROM t_library_api_key WHERE id = ?`,
    [id]
  );
  if (!keyRow) {
    throw Object.assign(new Error("API Key不存在"), { statusCode: 404 });
  }

  return keyRow;
}

// ─── 导出服务类 ─────────────────────────────────────────────

class LibraryService {
  // SPU 管理
  getSpus = getSpus;
  getSpuById = getSpuById;
  createSpu = createSpu;
  updateSpu = updateSpu;
  reviewSpu = reviewSpu;
  getSpuReviewLogs = getSpuReviewLogs;
  deleteSpu = deleteSpu;
  importSpus = importSpus;

  // 类目（只读聚合）
  getCategoryOverview = getCategoryOverview;

  // SKU 管理
  getSkusBySpuId = getSkusBySpuId;
  addSku = addSku;
  updateSku = updateSku;
  deleteSku = deleteSku;

  // 品牌管理
  getBrands = getBrands;
  createBrand = createBrand;
  updateBrand = updateBrand;
  updateBrandAuthLetter = updateBrandAuthLetter;
  deleteBrand = deleteBrand;

  // API Key 管理
  getApiKeys = getApiKeys;
  createApiKey = createApiKey;
  updateApiKey = updateApiKey;
  deleteApiKey = deleteApiKey;
  getApiKeyStats = getApiKeyStats;
}

export const libraryService = new LibraryService();
