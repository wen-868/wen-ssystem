import { isValidBaseFactor, normalizeBaseFactor } from "@zhixiang/calc";
import { queryWithTenant, queryOneWithTenant, transaction } from "../../shared/db";
import type { ResultSetHeader, RowDataPacket } from "mysql2/promise";
import logger from "../../shared/logger";
import { makeBizNo } from "../../shared/id";
import { detectChangedFields, syncChangedFields } from "../../shared/field-sync";
import { syncProductFullChain, syncProductStatus, syncProductPrice } from "../../shared/product-sync";
import { cacheGet, CacheKeys } from "../../shared/redis-cache";
import { getProductQuota } from "../platform/tenant-quota.service";

/**
 * S3-142：商品配额不足（业务失败 ⇒ 控制器映射 HTTP 400 + 业务码 "1001"）
 *
 * 口径与 COPY 调取（library-copy.service.ts:485-492）**完全一致**：
 *   · limit === null（无订阅 / 未配上限）⇒ 不拦；
 *   · limit !== null && used >= limit ⇒ 拒绝，文案带"已用 / 上限"读数；
 *   · 计数与写入同一事务（getProductQuota(tenantId, conn)），防并发超卖。
 *
 * 为什么不在服务层直接落 400：错误处理器（middleware/error-handler.ts）会把带 statusCode 的
 * 错误统一映射成 code = String(statusCode)（即 "400"），拿不到业务码 "1001"；
 * 业务码必须由控制器显式落（与 controllers/admin/library-copy.controller.ts:86 同一形态）。
 */
export class ProductQuotaExceededError extends Error {
  public readonly statusCode = 400;
  /** 业务码：与标准 §3.3「租户配额超限」一致 */
  public readonly businessCode = "1001";

  constructor(used: number, limit: number) {
    super(`商品配额不足（已用 ${used} 个 / 上限 ${limit} 个），请升级套餐或清理已有商品后重试`);
    this.name = "ProductQuotaExceededError";
  }
}

/** 规范图片 URL 列表：兼容数组与换行/逗号分隔字符串 */
function normalizeImageUrls(raw?: string[] | string | null): string[] {
  if (!raw) return [];
  if (Array.isArray(raw)) return raw.filter(Boolean);
  return String(raw)
    .split(/[\n,;]/)
    .map((s) => s.trim())
    .filter(Boolean);
}

/**
 * S3-151：条码撞键的统一文案与判定
 *
 * 语义口径（三处统一）：建品 / 批量导入 / 改条码撞键，一律当作**业务错误 400 + 同一句中文文案**，
 * 不得把回库报错原文（如 `Duplicate entry … for key …`）直接抛给前端或写进导入 errors。
 * 键口径：迁移 194 起，t_product_sku 的条码唯一键是 (tenant_id, barcode)（uk_product_sku_tenant_barcode），
 * 即"同租户内条码唯一"；跨租户同条码不再冲突。
 */
const BARCODE_DUPLICATE_MESSAGE = "该条码已被其他商品使用";

/** 回库唯一键撞车判定：只认 1062（ER_DUP_ENTRY），不吞其它错误 */
function isDuplicateEntryError(e: unknown): boolean {
  return (
    typeof e === "object" &&
    e !== null &&
    ((e as { code?: string }).code === "ER_DUP_ENTRY" ||
      (e as { errno?: number }).errno === 1062)
  );
}

/** 撞的偏偏是不是"条码"这一列（同一张表还有 uk_product_sku_code，不能混为一谈） */
function isBarcodeDuplicateError(e: unknown): boolean {
  return isDuplicateEntryError(e) && /barcode/i.test(String((e as { message?: string }).message ?? ""));
}

/** 批量导入单行失败文案：撞键走中文业务文案，其它保留原始信息便于排查 */
function importRowErrorMessage(err: unknown): string {
  if (isBarcodeDuplicateError(err)) return BARCODE_DUPLICATE_MESSAGE;
  if (isDuplicateEntryError(err)) return "商品编码重复，请检查后重试";
  return (err as Error)?.message || "导入失败";
}

// ==================== 类型定义 ====================

/** 商品列表行（含SKU、价格、库存） */
interface ProductListRow {
  spuId: number;
  spuCode: string;
  name: string;
  categoryId: number;
  categoryName: string;
  allowOnlineSale: number | string | null;
  brandId: number | null;
  brandName: string | null;
  unit: string | null;
  specs: string | null;
  alcoholContent: number | string | null;
  origin: string | null;
  mainImage: string | null;
  imageUrls: unknown;
  detail: string | null;
  saleChannels: unknown;
  sortNo: number;
  isNew: number;
  isRecommend: number;
  description: string | null;
  marketingTags: unknown;
  status: string;
  skuId: number;
  skuCode: string;
  skuName: string;
  barcode: string | null;
  boxBarcode: string | null;
  volume: string | null;
  packaging: string | null;
  baseUnit: string | null;
  boxUnit: string | null;
  boxRatio: number;
  temperature: string;
  traceEnabled: number;
  warningThreshold: number;
  retailPrice: number | string;
  wholesalePrice: number | string | null;
  costPrice: number | string;
  miniappPrice: number | string | null;
  storePrice: number | string | null;
  availableQty: number | string;
}

/** 计数 total 行 */
interface CountTotalRow {
  total: number;
}

/** 商品SPU详情行 */
interface ProductSpuRow {
  id: number;
  spuCode: string;
  name: string;
  categoryId: number;
  categoryName: string;
  allowOnlineSale: number | string | null;
  brandId: number | null;
  brandName: string | null;
  unit: string | null;
  specs: string | null;
  alcoholContent: number | string | null;
  origin: string | null;
  mainImage: string | null;
  imageUrls: unknown;
  detail: string | null;
  saleChannels: unknown;
  sortNo: number;
  isNew: number;
  isRecommend: number;
  enabled: number;
  shelfLifeOn: number;
  batchOn: number;
  description: string | null;
  marketingTags: unknown;
  status: string;
  createdAt: string | Date;
  updatedAt: string | Date;
}

/** 商品SKU详情行 */
interface ProductSkuRow {
  id: number;
  skuCode: string;
  skuName: string;
  barcode: string | null;
  volume: string | null;
  packaging: string | null;
  baseUnit: string | null;
  boxUnit: string | null;
  boxRatio: number;
  temperature: string;
  traceEnabled: number;
  warningThreshold: number;
  costPrice: number | string;
  retailPrice: number | string;
  wholesalePrice: number | string | null;
  miniappPrice: number | string | null;
  storePrice: number | string | null;
  availableQty: number | string;
}

/** SKU 多单位行（t_product_sku_unit） */
interface SkuUnitRow {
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

/** 商品SPU全部字段行（用于 update 对比） */
interface ProductSpuFullRow {
  id: number;
  name: string;
  category_id: number;
  brand_id: number | null;
  unit: string | null;
  status: string;
  [key: string]: unknown;
}

/** 商品SPU状态行 */
interface ProductSpuStatusRow {
  id: number;
  name: string;
  status: string;
}

/** 价格历史行 */
interface PriceHistoryRow {
  id: number;
  skuId: number;
  priceType: string;
  oldPrice: number | string | null;
  newPrice: number | string | null;
  actionType: string;
  operatorId: number;
  operatorName: string | null;
  source: string;
  createdAt: string | Date;
}

/** SKU SPU ID 行 */
interface SkuSpuIdRow {
  spu_id: number;
}

/** INSERT 结果行（mysql2 OkPacket） */
interface InsertOkPacket {
  insertId: number;
  affectedRows: number;
}

/** 商品价格行 */
interface ProductPriceRow {
  id: number;
  sku_id: number;
  cost_price: number | string;
  retail_price: number | string;
  wholesale_price: number | string | null;
  miniapp_price: number | string | null;
  store_price: number | string | null;
  tenant_id: string;
  [key: string]: unknown;
}

/** 扫码条码归一：去空白；UPC-A(12位) 与 EAN-13(前置0) 互为等价候选 */
export function normalizeBarcodeCandidates(raw: unknown): string[] {
  const base = String(raw ?? "").replace(/\s+/g, "").trim();
  if (!base) return [];
  const list = [base];
  if (/^\d{12}$/.test(base)) list.push(`0${base}`);
  if (/^0\d{12}$/.test(base)) list.push(base.slice(1));
  return [...new Set(list)];
}

/**
 * 扫码精确查询当前租户商品（SKU 粒度）。
 * 仅接受主条码 / 箱条码 / 单位条码字段的精确匹配（含 UPC-A/EAN-13 互认）；
 * 名称、SKU 编码包含数字不参与匹配；多条 SKU 精确冲突时 fail-closed 返回 null。
 */
export async function findProductByExactBarcode(rawBarcode: string, tenantId: string) {
  const candidates = normalizeBarcodeCandidates(rawBarcode);
  if (candidates.length === 0) return null;
  const placeholders = candidates.map(() => "?").join(",");
  const matchRows = await queryWithTenant<{ skuId: number | string }>(
    `SELECT DISTINCT s.id AS skuId
     FROM t_product_sku s
     JOIN t_product_spu p ON p.id = s.spu_id
     WHERE p.tenant_id = ? AND (
       TRIM(COALESCE(s.barcode, '')) IN (${placeholders})
       OR TRIM(COALESCE(s.box_barcode, '')) IN (${placeholders})
       OR EXISTS (
         SELECT 1 FROM t_product_sku_unit bu
         WHERE bu.sku_id = s.id AND bu.tenant_id = s.tenant_id AND bu.status = 1
           AND TRIM(COALESCE(bu.barcode, '')) IN (${placeholders})
       )
     )
     LIMIT 2`,
    [tenantId, ...candidates, ...candidates, ...candidates],
    tenantId
  );
  const matched = Array.isArray(matchRows) ? matchRows : [];
  if (matched.length !== 1) return null;
  const skuId = Number(matched[0]?.skuId);
  if (!Number.isFinite(skuId) || skuId <= 0) return null;
  const rows = await queryWithTenant<ProductListRow>(
    `SELECT p.id AS spuId, p.spu_code AS spuCode, p.name, p.category_id AS categoryId,
            pc.name AS categoryName, pc.allow_online_sale AS allowOnlineSale,
            p.brand_id AS brandId, b.name AS brandName, p.unit, p.specs,
            p.alcohol_content AS alcoholContent, p.origin, p.main_image AS mainImage,
            p.image_urls AS imageUrls, p.detail, p.sale_channels AS saleChannels,
            p.sort_no AS sortNo, p.is_new AS isNew, p.is_recommend AS isRecommend,
            p.description, p.marketing_tags AS marketingTags, p.status,
            p.enabled, p.shelf_life_on AS shelfLifeOn, p.batch_on AS batchOn,
            s.id AS skuId, s.sku_code AS skuCode, s.sku_name AS skuName, s.barcode, s.box_barcode AS boxBarcode,
            s.volume, s.packaging, s.base_unit AS baseUnit, s.box_unit AS boxUnit,
            s.box_ratio AS boxRatio, s.temperature, s.trace_enabled AS traceEnabled,
            s.warning_threshold AS warningThreshold,
            pp.retail_price AS retailPrice, pp.wholesale_price AS wholesalePrice,
            pp.cost_price AS costPrice, pp.miniapp_price AS miniappPrice,
            pp.store_price AS storePrice,
            COALESCE(ib.available_qty, 0) AS availableQty
     FROM t_product_sku s
     JOIN t_product_spu p ON p.id = s.spu_id
     JOIN t_product_price pp ON pp.sku_id = s.id
     LEFT JOIN t_product_category pc ON pc.id = p.category_id
     LEFT JOIN t_brand b ON b.id = p.brand_id
     LEFT JOIN t_inventory_balance ib ON ib.sku_id = s.id AND ib.stock_type = 'OFFLINE'
     WHERE s.id = ? AND p.tenant_id = ?
     LIMIT 1`,
    [skuId, tenantId],
    tenantId
  );
  const list = Array.isArray(rows) ? rows : [];
  return list[0] ?? null;
}

export async function listProducts(keyword: string, page: number, pageSize: number, tenantId: string) {
  // 有搜索关键词时不使用缓存
  if (keyword) {
    // 归一化：去首尾空格；条码/编码匹配用原值精确判断
    const kw = keyword.trim();
    const like = `%${kw}%`;
    const offset = (page - 1) * pageSize;
    const records = await queryWithTenant<ProductListRow>(
      `SELECT p.id AS spuId, p.spu_code AS spuCode, p.name, p.category_id AS categoryId,
              pc.name AS categoryName, pc.allow_online_sale AS allowOnlineSale,
              p.brand_id AS brandId, b.name AS brandName, p.unit, p.specs,
              p.alcohol_content AS alcoholContent, p.origin, p.main_image AS mainImage,
              p.image_urls AS imageUrls, p.detail, p.sale_channels AS saleChannels,
              p.sort_no AS sortNo, p.is_new AS isNew, p.is_recommend AS isRecommend,
              p.description, p.marketing_tags AS marketingTags, p.status,
              p.enabled, p.shelf_life_on AS shelfLifeOn, p.batch_on AS batchOn,
              s.id AS skuId, s.sku_code AS skuCode, s.sku_name AS skuName, s.barcode, s.box_barcode AS boxBarcode,
              s.volume, s.packaging, s.base_unit AS baseUnit, s.box_unit AS boxUnit,
              s.box_ratio AS boxRatio, s.temperature, s.trace_enabled AS traceEnabled,
              s.warning_threshold AS warningThreshold,
              pp.retail_price AS retailPrice, pp.wholesale_price AS wholesalePrice,
              pp.cost_price AS costPrice, pp.miniapp_price AS miniappPrice,
              pp.store_price AS storePrice,
              COALESCE(ib.available_qty, 0) AS availableQty
       FROM t_product_sku s
       JOIN t_product_spu p ON p.id = s.spu_id
       JOIN t_product_price pp ON pp.sku_id = s.id
       LEFT JOIN t_product_category pc ON pc.id = p.category_id
       LEFT JOIN t_brand b ON b.id = p.brand_id
       LEFT JOIN t_inventory_balance ib ON ib.sku_id = s.id AND ib.stock_type = 'OFFLINE'
       WHERE p.tenant_id = ? AND (
         p.name LIKE ? OR s.sku_name LIKE ? OR s.sku_code LIKE ?
         OR TRIM(COALESCE(s.barcode, '')) LIKE ? OR TRIM(COALESCE(s.box_barcode, '')) LIKE ?
         OR EXISTS (
           SELECT 1 FROM t_product_sku_unit bu
           WHERE bu.sku_id = s.id AND bu.tenant_id = s.tenant_id AND bu.status = 1
             AND TRIM(COALESCE(bu.barcode, '')) LIKE ?
         )
       )
       ORDER BY CASE
         WHEN TRIM(COALESCE(s.barcode, '')) = ? THEN 0
         WHEN TRIM(COALESCE(s.box_barcode, '')) = ? THEN 0
         WHEN EXISTS (
           SELECT 1 FROM t_product_sku_unit bu
           WHERE bu.sku_id = s.id AND bu.tenant_id = s.tenant_id AND bu.status = 1
             AND TRIM(COALESCE(bu.barcode, '')) = ?
         ) THEN 0
         WHEN s.sku_code = ? THEN 1
         WHEN p.name = ? THEN 2
         WHEN s.sku_name = ? THEN 3
         WHEN p.name LIKE ? THEN 4
         WHEN s.sku_name LIKE ? THEN 5
         ELSE 6 END, p.id DESC, s.id DESC
       LIMIT ? OFFSET ?`,
      [tenantId, like, like, like, like, like, like, kw, kw, kw, kw, kw, kw, like, like, pageSize, offset],
      tenantId
    );
    const totalRow = await queryOneWithTenant<CountTotalRow>(
      `SELECT COUNT(*) AS total
       FROM t_product_sku s
       JOIN t_product_spu p ON p.id = s.spu_id
       WHERE p.tenant_id = ? AND (
         p.name LIKE ? OR s.sku_name LIKE ? OR s.sku_code LIKE ?
         OR TRIM(COALESCE(s.barcode, '')) LIKE ? OR TRIM(COALESCE(s.box_barcode, '')) LIKE ?
         OR EXISTS (
           SELECT 1 FROM t_product_sku_unit bu
           WHERE bu.sku_id = s.id AND bu.tenant_id = s.tenant_id AND bu.status = 1
             AND TRIM(COALESCE(bu.barcode, '')) LIKE ?
         )
       )`,
      [tenantId, like, like, like, like, like, like],
      tenantId
    );
    return { total: totalRow?.total ?? 0, page, pageSize, records };
  }

  // 无搜索关键词时使用缓存
  return cacheGet(CacheKeys.products(tenantId, page, pageSize), async () => {
    const offset = (page - 1) * pageSize;
    const records = await queryWithTenant<ProductListRow>(
      `SELECT p.id AS spuId, p.spu_code AS spuCode, p.name, p.category_id AS categoryId,
              pc.name AS categoryName, pc.allow_online_sale AS allowOnlineSale,
              p.brand_id AS brandId, b.name AS brandName, p.unit, p.specs,
              p.alcohol_content AS alcoholContent, p.origin, p.main_image AS mainImage,
              p.image_urls AS imageUrls, p.detail, p.sale_channels AS saleChannels,
              p.sort_no AS sortNo, p.is_new AS isNew, p.is_recommend AS isRecommend,
              p.description, p.marketing_tags AS marketingTags, p.status,
              p.enabled, p.shelf_life_on AS shelfLifeOn, p.batch_on AS batchOn,
              s.id AS skuId, s.sku_code AS skuCode, s.sku_name AS skuName, s.barcode, s.box_barcode AS boxBarcode,
              s.volume, s.packaging, s.base_unit AS baseUnit, s.box_unit AS boxUnit,
              s.box_ratio AS boxRatio, s.temperature, s.trace_enabled AS traceEnabled,
              s.warning_threshold AS warningThreshold,
              pp.retail_price AS retailPrice, pp.wholesale_price AS wholesalePrice,
              pp.cost_price AS costPrice, pp.miniapp_price AS miniappPrice,
              pp.store_price AS storePrice,
              COALESCE(ib.available_qty, 0) AS availableQty
       FROM t_product_sku s
       JOIN t_product_spu p ON p.id = s.spu_id
       JOIN t_product_price pp ON pp.sku_id = s.id
       LEFT JOIN t_product_category pc ON pc.id = p.category_id
       LEFT JOIN t_brand b ON b.id = p.brand_id
       LEFT JOIN t_inventory_balance ib ON ib.sku_id = s.id AND ib.stock_type = 'OFFLINE'
       WHERE p.tenant_id = ?
       ORDER BY p.id DESC, s.id DESC
       LIMIT ? OFFSET ?`,
      [tenantId, pageSize, offset],
      tenantId
    );
    const totalRow = await queryOneWithTenant<CountTotalRow>(
      `SELECT COUNT(*) AS total FROM t_product_sku s JOIN t_product_spu p ON p.id = s.spu_id WHERE p.tenant_id = ?`,
      [tenantId],
      tenantId
    );
    return { total: totalRow?.total ?? 0, page, pageSize, records };
  }, 300);
}

export async function getProductDetail(spuId: number, tenantId: string) {
  const spu = await queryOneWithTenant<ProductSpuRow>(
    `SELECT p.id, p.spu_code AS spuCode, p.name, p.category_id AS categoryId,
            pc.name AS categoryName, pc.allow_online_sale AS allowOnlineSale,
            p.brand_id AS brandId, b.name AS brandName, p.unit, p.specs,
            p.alcohol_content AS alcoholContent, p.origin,
            p.main_image AS mainImage, p.image_urls AS imageUrls, p.detail,
            p.sale_channels AS saleChannels, p.sort_no AS sortNo,
            p.is_new AS isNew, p.is_recommend AS isRecommend,
            p.enabled, p.shelf_life_on AS shelfLifeOn, p.batch_on AS batchOn,
            p.description, p.marketing_tags AS marketingTags, p.status, p.created_at AS createdAt, p.updated_at AS updatedAt
     FROM t_product_spu p
     LEFT JOIN t_product_category pc ON pc.id = p.category_id
     LEFT JOIN t_brand b ON b.id = p.brand_id
     WHERE p.id = ? AND p.tenant_id = ?`,
    [spuId, tenantId], tenantId
  );
  if (!spu) throw Object.assign(new Error("商品不存在"), { statusCode: 404 });

  const skus = await queryWithTenant<ProductSkuRow>(
    `SELECT s.id, s.sku_code AS skuCode, s.sku_name AS skuName, s.barcode, s.box_barcode AS boxBarcode,
            s.volume, s.packaging, s.base_unit AS baseUnit, s.box_unit AS boxUnit,
            s.box_ratio AS boxRatio, s.temperature, s.trace_enabled AS traceEnabled,
            s.warning_threshold AS warningThreshold,
            pp.cost_price AS costPrice, pp.retail_price AS retailPrice,
            pp.wholesale_price AS wholesalePrice, pp.miniapp_price AS miniappPrice,
            pp.store_price AS storePrice,
            COALESCE(ib.available_qty, 0) AS availableQty
     FROM t_product_sku s
     LEFT JOIN t_product_price pp ON pp.sku_id = s.id
     LEFT JOIN t_inventory_balance ib ON ib.sku_id = s.id AND ib.stock_type = 'OFFLINE'
     WHERE s.spu_id = ? AND s.tenant_id = ?
     ORDER BY s.id ASC`,
    [spuId, tenantId], tenantId
  );

  // 加载 SKU 多单位（基础单位为库存单位，非基础单位价格为空时按 基础价×换算 推导）
  const unitMap = new Map<number, SkuUnitRow[]>();
  if (skus.length > 0) {
    const placeholders = skus.map(() => "?").join(",");
    const unitRows = await queryWithTenant<SkuUnitRow>(
      `SELECT id, sku_id AS skuId, unit_name AS unitName, ratio, barcode,
              retail_price AS retailPrice, wholesale_price AS wholesalePrice,
              store_price AS storePrice, miniapp_price AS miniappPrice,
              is_base AS isBase, sort_no AS sortNo
       FROM t_product_sku_unit
       WHERE sku_id IN (${placeholders}) AND tenant_id = ? AND status = 1
       ORDER BY is_base DESC, sort_no ASC, id ASC`,
      [...skus.map((s) => s.id), tenantId],
      tenantId,
    );
    for (const u of unitRows) {
      const list = unitMap.get(u.skuId) || [];
      list.push(u);
      unitMap.set(u.skuId, list);
    }
  }

  const skusWithUnits = skus.map((s) => {
    const sourceUnits = unitMap.get(s.id) || [];
    // 旧商品/新建商品可能缺少基础单位行：详情始终补齐基础单位列，避免前端把辅单位误当基础单位
    if (!sourceUnits.some((u) => Number(u.isBase) === 1)) {
      sourceUnits.unshift({
        id: 0,
        skuId: s.id,
        unitName: (s as any).baseUnit || "单位",
        ratio: 1,
        barcode: (s as any).barcode ?? null,
        retailPrice: s.retailPrice,
        wholesalePrice: s.wholesalePrice,
        storePrice: s.storePrice,
        miniappPrice: s.miniappPrice,
        isBase: 1,
        sortNo: 0,
      });
    }
    // 商品所有单位动态规范为绝对基准因子（1 单位 = N 个最小基准单位），主单位(isBase)也可以是 N 倍
    const rawFactors = sourceUnits.map((u) => {
      const f = normalizeBaseFactor(u.ratio);
      return f > 0 ? f : 1;
    });
    const minFactor = Math.min(...rawFactors);
    const factors = rawFactors.map((f) => {
      const scaled = f / minFactor;
      const rounded = Math.round(scaled);
      return Math.abs(scaled - rounded) < 1e-4 ? rounded : Math.round(scaled * 10000) / 10000;
    });
    const mainIndex = Math.max(0, sourceUnits.findIndex((u) => Number(u.isBase) === 1));
    const mainFactor = factors[mainIndex] || 1;
    const units = sourceUnits.map((u, idx) => {
      const factor = factors[idx] || 1;
      u.ratio = factor;
      if (Number(u.isBase) === 1) {
        // 主单位价以 SKU 价格（t_product_price）为准；主单位可为任意自定义单位
        u.retailPrice = s.retailPrice;
        u.wholesalePrice = s.wholesalePrice;
        u.storePrice = s.storePrice;
        u.miniappPrice = s.miniappPrice;
      } else {
        // 辅单位价 = 主单位价 × (辅单位基准因子 ÷ 主单位基准因子)
        const scale = factor / mainFactor;
        const derive = (v: number | string | null | undefined, base: number | string | null | undefined) =>
          v === null || v === undefined ? Number(base || 0) * scale : v;
        u.retailPrice = derive(u.retailPrice, s.retailPrice);
        u.wholesalePrice = derive(u.wholesalePrice, s.wholesalePrice);
        u.storePrice = derive(u.storePrice, s.storePrice);
        u.miniappPrice = derive(u.miniappPrice, s.miniappPrice);
      }
      return u;
    });
    return { ...s, units };
  });

  return { ...spu, skus: skusWithUnits };
}

export async function createProduct(body: {
  name: string;
  categoryId: number;
  brandId?: number;
  brand?: string | number;
  unit?: string;
  specs?: string;
  mainImage?: string;
  imageUrls?: string[];
  saleChannels: string[];
  alcoholContent?: number;
  origin?: string;
  sortNo?: number;
  isNew?: boolean;
  isRecommend?: boolean;
  description?: string;
  detail?: string;
  skus: Array<{
    skuName: string;
    barcode?: string;
    volume?: string;
    packaging?: string;
    baseUnit?: string;
    boxUnit?: string;
    boxRatio: number;
    temperature: "NORMAL" | "CHILLED";
    traceEnabled: boolean;
    warningThreshold: number;
    costPrice: number;
    retailPrice: number;
    wholesalePrice?: number | null;
    miniappPrice?: number | null;
    storePrice?: number | null;
  }>;
}, tenantId: string, rawBody: Record<string, unknown>) {
  try {
    const result = await transaction(async (conn) => {
      // S3-142：商品配额校验（口径与 COPY 调取一致）——
      // 计数与后续 INSERT 落在**同一事务**内（防并发建品同时放行造成超卖）；
      // limit === null（无订阅 / 未配上限）⇒ 不设上限、不拦。
      const quota = await getProductQuota(tenantId, conn);
      if (quota.limit !== null && quota.used >= quota.limit) {
        throw new ProductQuotaExceededError(quota.used, quota.limit);
      }

      // 品牌解析：优先 brandId；前端传自定义品牌名或数字品牌 ID 时都在租户品牌库沉淀。
      let resolvedBrandId: number | null = null;
      let resolvedBrandName: string | null = null;
      const candidateBrandId = typeof body.brand === "number" ? body.brand : body.brandId;
      if (candidateBrandId != null) {
        const [brandRows] = await conn.query<RowDataPacket[]>(
          "SELECT id, name FROM t_brand WHERE id = ? AND tenant_id = ? LIMIT 1",
          [candidateBrandId, tenantId],
        );
        const brandRow = brandRows[0] as { id: number; name: string } | undefined;
        if (!brandRow) {
          throw Object.assign(new Error("品牌不存在"), { statusCode: 400 });
        }
        resolvedBrandId = Number(brandRow.id);
        resolvedBrandName = brandRow.name;
      } else if (typeof body.brand === "string" && body.brand.trim()) {
        const brandName = body.brand.trim();
        const [brandRows] = await conn.query<RowDataPacket[]>(
          "SELECT id, name FROM t_brand WHERE name = ? AND tenant_id = ? LIMIT 1",
          [brandName, tenantId],
        );
        const existingBrand = brandRows[0] as { id: number; name: string } | undefined;
        if (existingBrand) {
          resolvedBrandId = Number(existingBrand.id);
          resolvedBrandName = existingBrand.name;
        } else {
          const [brandInsert] = await conn.query<ResultSetHeader>(
            "INSERT INTO t_brand (name, sort_no, tenant_id) VALUES (?, 0, ?)",
            [brandName, tenantId],
          );
          resolvedBrandId = Number(brandInsert.insertId);
          resolvedBrandName = brandName;
        }
      }

      const spuCode = makeBizNo("SPU");
      const [spuResult] = await conn.query<ResultSetHeader>(
        `INSERT INTO t_product_spu (spu_code, name, category_id, brand_id, brand, unit, specs,
         main_image, image_urls, sale_channels, alcohol_content, origin, sort_no, is_new, is_recommend,
         description, detail, status, tenant_id)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, CAST(? AS JSON), CAST(? AS JSON), ?, ?, ?, ?, ?, ?, ?, 'DRAFT', ?)`,
        [spuCode, body.name, body.categoryId,
          resolvedBrandId, resolvedBrandName, body.unit ?? null, body.specs ?? null,
          body.mainImage ?? null, JSON.stringify(normalizeImageUrls(body.imageUrls)),
          JSON.stringify(body.saleChannels),
          body.alcoholContent ?? null, body.origin ?? null,
          body.sortNo ?? 0, body.isNew ? 1 : 0, body.isRecommend ? 1 : 0,
          body.description ?? null, body.detail ?? null, tenantId]
      );
      const spuId = spuResult.insertId as number;
      let firstSkuId: number | null = null;
      for (const sku of body.skus) {
        const skuCode = makeBizNo("SKU");
        const [skuResult] = await conn.query<ResultSetHeader>(
          `INSERT INTO t_product_sku (spu_id, sku_code, barcode, sku_name, volume, packaging,
           base_unit, box_unit, box_ratio, temperature, trace_enabled, warning_threshold, tenant_id)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
          [spuId, skuCode, sku.barcode ?? null, sku.skuName,
            sku.volume ?? null, sku.packaging ?? null,
            sku.baseUnit ?? '瓶', sku.boxUnit ?? '箱',
            sku.boxRatio, sku.temperature, sku.traceEnabled ? 1 : 0, sku.warningThreshold, tenantId]
        );
        const skuId = skuResult.insertId as number;
        firstSkuId ??= skuId;
        await conn.query(
          `INSERT INTO t_product_price (sku_id, cost_price, retail_price, wholesale_price, miniapp_price, store_price, tenant_id)
           VALUES (?, ?, ?, ?, ?, ?, ?)`,
          [skuId, sku.costPrice, sku.retailPrice, sku.wholesalePrice ?? null, sku.miniappPrice ?? null, sku.storePrice ?? null, tenantId]
        );
        // 同步写入基础单位行，保证商品详情/多单位保存有稳定的基础单位（is_base=1）
        await conn.query(
          `INSERT IGNORE INTO t_product_sku_unit
           (sku_id, unit_name, ratio, barcode, retail_price, wholesale_price, store_price, miniapp_price, is_base, sort_no, tenant_id)
           VALUES (?, ?, 1, ?, ?, ?, ?, ?, 1, 1, ?)`,
          [skuId, sku.baseUnit ?? "瓶", sku.barcode ?? null, sku.retailPrice, sku.wholesalePrice ?? null, sku.storePrice ?? null, sku.miniappPrice ?? null, tenantId]
        );
        if (rawBody.initialQty !== undefined) {
          await conn.query(
            `INSERT INTO t_inventory_balance (store_id, sku_id, stock_type, physical_qty, locked_qty, available_qty, tenant_id)
             VALUES (1, ?, ?, ?, 0, ?, ?)
             ON DUPLICATE KEY UPDATE physical_qty = VALUES(physical_qty), available_qty = VALUES(available_qty), updated_at = NOW()`,
            [skuId, rawBody.stockType ?? "OFFLINE", rawBody.initialQty, rawBody.initialQty, tenantId]
          );
        }
      }
      return { id: spuId, spuId, skuId: firstSkuId, spuCode };
    });
    return result;
  } catch (e: unknown) {
    // S3-151：同租户内条码重复 ⇒ 业务错误 400 + 中文文案（此前无 try/catch，直接落 500）
    if (isBarcodeDuplicateError(e)) {
      throw Object.assign(new Error(BARCODE_DUPLICATE_MESSAGE), { statusCode: 400 });
    }
    throw e;
  }
}

export async function updateProductStatus(spuId: number, status: string, tenantId: string) {
  const result = await queryWithTenant("UPDATE t_product_spu SET status = ?, updated_at = NOW() WHERE id = ? AND tenant_id = ?", [status, spuId, tenantId], tenantId);
  if (!result || (result as unknown as { affectedRows: number }).affectedRows === 0) {
    return null;
  }

  syncProductStatus(spuId, status, tenantId).catch(err => {
    logger.error("[ProductSync] 状态同步异常:", err.message);
  });

  return { spuId, status };
}

export async function updateProduct(spuId: number, body: {
  name?: string;
  barcode?: string;
  category?: string | number;
  brand?: string | number;
  brandId?: number | null;
  unit?: string;
  boxRatio?: number;
  specs?: string;
  mainImage?: string;
  imageUrls?: string[] | string;
  detail?: string;
  alcoholContent?: number | null;
  origin?: string;
  saleChannels?: string[];
  status?: "DRAFT" | "ON_SALE" | "OFF_SALE";
  sortNo?: number;
  isNew?: boolean;
  isRecommend?: boolean;
  enabled?: boolean;
  shelfLifeOn?: boolean;
  batchOn?: boolean;
  description?: string;
}, tenantId: string) {
  const existing = await queryOneWithTenant<ProductSpuFullRow>("SELECT * FROM t_product_spu WHERE id = ? AND tenant_id = ?", [spuId, tenantId], tenantId);
  if (!existing) {
    return null;
  }

  // 品牌/分类契约：controller zod 只收字符串名（brand/category），落库前解析为对应 id。
  // 原实现把 category 字符串直写 int 外键列 category_id、brand 字符串被整体丢弃，均为缺陷，此处修正。
  let categoryId: number | undefined;
  if (body.category !== undefined && body.category !== "") {
    if (typeof body.category === "number") {
      const cat = await queryOneWithTenant<{ id: number }>(
        `SELECT id FROM t_product_category WHERE id = ? AND tenant_id = ? AND status = 1 LIMIT 1`,
        [body.category, tenantId], tenantId
      );
      if (cat) categoryId = Number(cat.id);
    } else {
      const cat = await queryOneWithTenant<{ id: number }>(
        `SELECT id FROM t_product_category WHERE name = ? AND tenant_id = ? AND status = 1 LIMIT 1`,
        [body.category, tenantId], tenantId
      );
      if (cat) categoryId = Number(cat.id); // 非库内分类不改动原值，避免写入无效 id
    }
  }

  let brandName: string | null | undefined;
  let brandId: number | null | undefined;
  const explicitBrandId = body.brandId !== undefined
    ? body.brandId
    : (typeof body.brand === "number" ? body.brand : undefined);

  if (explicitBrandId !== undefined) {
    if (explicitBrandId === null) {
      brandId = null;
      brandName = null;
    } else {
      const brand = await queryOneWithTenant<{ id: number; name: string }>(
        `SELECT id, name FROM t_brand WHERE id = ? AND tenant_id = ? LIMIT 1`,
        [explicitBrandId, tenantId], tenantId
      );
      if (!brand) {
        throw Object.assign(new Error("品牌不存在"), { statusCode: 400 });
      }
      brandId = Number(brand.id);
      brandName = brand.name;
    }
  } else if (body.brand !== undefined) {
    brandName = String(body.brand || "").trim();
    if (brandName) {
      let brand = await queryOneWithTenant<{ id: number; name: string }>(
        `SELECT id, name FROM t_brand WHERE name = ? AND tenant_id = ? LIMIT 1`,
        [brandName, tenantId], tenantId
      );
      if (!brand) {
        // 自定义品牌名：自动沉淀进租户品牌库（对齐原稿 f-drop-custom 语义）
        const ins = await queryWithTenant<{ insertId: number }>(
          `INSERT INTO t_brand (name, sort_no, tenant_id) VALUES (?, 0, ?)`,
          [brandName, tenantId], tenantId
        );
        brand = { id: (ins as unknown as { insertId: number }).insertId, name: brandName };
      }
      brandId = Number(brand.id);
      brandName = brand.name;
    } else {
      brandId = null; // 传空串视为清空品牌
    }
  }

  const sets: string[] = [];
  const params: unknown[] = [];
  if (body.name !== undefined) { sets.push("name = ?"); params.push(body.name); }
  if (categoryId !== undefined) { sets.push("category_id = ?"); params.push(categoryId); }
  if (brandId !== undefined || brandName !== undefined) {
    sets.push("brand_id = ?");
    params.push(brandId ?? null);
    sets.push("brand = ?");
    params.push(brandName ?? null);
  }
  if (body.unit !== undefined) { sets.push("unit = ?"); params.push(body.unit); }
  if (body.specs !== undefined) { sets.push("specs = ?"); params.push(body.specs); }
  if (body.mainImage !== undefined) { sets.push("main_image = ?"); params.push(body.mainImage); }
  if (body.imageUrls !== undefined) {
    sets.push("image_urls = CAST(? AS JSON)");
    params.push(JSON.stringify(normalizeImageUrls(body.imageUrls)));
  }
  if (body.detail !== undefined) { sets.push("detail = ?"); params.push(body.detail); }
  if (body.alcoholContent !== undefined) { sets.push("alcohol_content = ?"); params.push(body.alcoholContent); }
  if (body.origin !== undefined) { sets.push("origin = ?"); params.push(body.origin); }
  if (body.saleChannels !== undefined) {
    sets.push("sale_channels = CAST(? AS JSON)");
    params.push(JSON.stringify(body.saleChannels));
  }
  if (body.status !== undefined) { sets.push("status = ?"); params.push(body.status); }
  if (body.sortNo !== undefined) { sets.push("sort_no = ?"); params.push(body.sortNo); }
  if (body.isNew !== undefined) { sets.push("is_new = ?"); params.push(body.isNew ? 1 : 0); }
  if (body.isRecommend !== undefined) { sets.push("is_recommend = ?"); params.push(body.isRecommend ? 1 : 0); }
  if (body.enabled !== undefined) { sets.push("enabled = ?"); params.push(body.enabled ? 1 : 0); }
  if (body.shelfLifeOn !== undefined) { sets.push("shelf_life_on = ?"); params.push(body.shelfLifeOn ? 1 : 0); }
  if (body.batchOn !== undefined) { sets.push("batch_on = ?"); params.push(body.batchOn ? 1 : 0); }
  if (body.description !== undefined) { sets.push("description = ?"); params.push(body.description); }
  const hasSkuPatch = body.barcode !== undefined || body.boxRatio !== undefined;
  if (sets.length === 0 && !hasSkuPatch) { return { spuId }; }
  if (sets.length > 0) {
    sets.push("updated_at = NOW()");
    params.push(spuId, tenantId);
    await queryWithTenant(`UPDATE t_product_spu SET ${sets.join(", ")} WHERE id = ? AND tenant_id = ?`, params, tenantId);
  }

  if (body.barcode !== undefined) {
    // SPU 更新只带 spuId 时定位首个 SKU，避免 WHERE spu_id 批量改多个 SKU 触发条码唯一键冲突
    const trimmedBarcode = body.barcode.trim() || null;
    const targetSku = await queryOneWithTenant<{ id: number }>(
      "SELECT id FROM t_product_sku WHERE spu_id = ? AND tenant_id = ? ORDER BY id ASC LIMIT 1",
      [spuId, tenantId],
      tenantId,
    );
    if (targetSku?.id) {
      await queryWithTenant(
        "UPDATE t_product_sku SET barcode = ?, updated_at = NOW() WHERE id = ? AND tenant_id = ?",
        [trimmedBarcode, targetSku.id, tenantId],
        tenantId,
      );
      // 基础单位行同步条码，避免商品详情/单位表仍显示旧条码
      await queryWithTenant(
        "UPDATE t_product_sku_unit SET barcode = ? WHERE sku_id = ? AND is_base = 1 AND tenant_id = ?",
        [trimmedBarcode, targetSku.id, tenantId],
        tenantId,
      );
    }
  }
  if (body.boxRatio !== undefined) {
    await queryWithTenant("UPDATE t_product_sku SET box_ratio = ? WHERE spu_id = ? AND tenant_id = ?", [body.boxRatio, spuId, tenantId], tenantId);
  }
  if (sets.length === 0) return { spuId };

  const changedFields = detectChangedFields<Record<string, unknown>>(body, {
    name: existing.name,
    category: categoryId ?? existing.category_id,
    brand: brandName !== undefined ? brandName : existing.brand,
    brandId: brandId !== undefined ? brandId : existing.brand_id,
    unit: existing.unit,
    status: existing.status,
    enabled: !!existing.enabled,
    shelfLifeOn: !!existing.shelfLifeOn,
    batchOn: !!existing.batchOn
  });
  if (changedFields.length > 0) {
    syncChangedFields("product_spu", spuId, changedFields, tenantId).catch(err => {
      logger.error("[FieldSync] 商品字段同步异常:", err.message);
    });

    syncProductFullChain(spuId, changedFields, tenantId).then(summary => {
      if (summary.failCount > 0) {
        logger.warn(`[ProductSync] 全链路同步部分失败: ${summary.failCount}/${summary.totalTargets}`, summary.stages.filter(s => !s.success));
      }
    }).catch(err => {
      logger.error("[ProductSync] 全链路同步异常:", err.message);
    });
  }

  return { spuId };
}

export async function disableProduct(spuId: number, tenantId: string) {
  const existing = await queryOneWithTenant<ProductSpuStatusRow>("SELECT id, name, status FROM t_product_spu WHERE id = ? AND tenant_id = ?", [spuId, tenantId], tenantId);
  if (!existing) {
    throw Object.assign(new Error("商品不存在"), { statusCode: 404 });
  }
  if (existing.status === "OFF_SALE") {
    throw Object.assign(new Error("商品已停售"), { statusCode: 400 });
  }
  await queryWithTenant("UPDATE t_product_spu SET status = 'OFF_SALE', updated_at = NOW() WHERE id = ? AND tenant_id = ?", [spuId, tenantId], tenantId);
  return { spuId, name: existing.name };
}

/** 价格历史查询的挡位（缺省保持既有行为：最近 50 条、倒序） */
export interface ProductPriceHistoryQuery {
  /** 价格等级 = 日志 price_type：COST/RETAIL/WHOLESALE/MINIAPP/STORE，缺省返回全部等级 */
  priceLevel?: string;
  /** 起始日期（含），YYYY-MM-DD */
  dateStart?: string;
  /** 截止日期（含），YYYY-MM-DD */
  dateEnd?: string;
  /** 返回条数上限，缺省 50、上限 500 */
  limit?: number;
}

/**
 * 价格变更历史（S3-204 需求 2.2：价格时间序列读接口）
 *
 * S3-204 增量（**唯一实现，不另起重复接口**）：
 *   · 新增可选筛选 priceLevel / dateStart / dateEnd / limit（不传 = 既有行为，老调用方零影响）；
 *   · 每条记录同时给出**归一化字段** date（YYYY-MM-DD HH:mm:ss）/ priceLevel（= price_type）/
 *     price（= new_price），供 AI 底座按 `[{ date, priceLevel, price }]` 直接消费；
 *   · 新增 operatorName（LEFT JOIN t_sys_user，同租户）与 source（admin=后台改价 / ai=AI 改价）。
 * 租户隔离：走 queryWithTenant，SQL 显式带 tenant_id 条件。
 */
export async function getProductPriceHistory(
  skuId: number,
  tenantId: string,
  options: ProductPriceHistoryQuery = {}
) {
  const conditions = ["ppl.sku_id = ?", "ppl.tenant_id = ?"];
  const params: unknown[] = [skuId, tenantId];

  if (options.priceLevel) {
    conditions.push("ppl.price_type = ?");
    params.push(options.priceLevel);
  }
  if (options.dateStart) {
    conditions.push("DATE(ppl.created_at) >= ?");
    params.push(options.dateStart);
  }
  if (options.dateEnd) {
    conditions.push("DATE(ppl.created_at) <= ?");
    params.push(options.dateEnd);
  }

  // 缺省 50（既有行为）；非有限值回落 50；其余收敛到 [1, 500]（控制器已按正整数校验，此处为兜底）
  const limit =
    options.limit === undefined || !Number.isFinite(options.limit)
      ? 50
      : Math.min(Math.max(Math.trunc(options.limit), 1), 500);
  params.push(limit);

  const rows = await queryWithTenant<PriceHistoryRow>(
    `SELECT ppl.id, ppl.sku_id AS skuId, ppl.price_type AS priceType, ppl.old_price AS oldPrice,
            ppl.new_price AS newPrice, ppl.action_type AS actionType, ppl.operator_id AS operatorId,
            u.real_name AS operatorName, ppl.source AS source, ppl.created_at AS createdAt
     FROM t_product_price_log ppl
     LEFT JOIN t_sys_user u ON u.id = ppl.operator_id AND u.tenant_id = ppl.tenant_id
     WHERE ${conditions.join(" AND ")}
     ORDER BY ppl.id DESC
     LIMIT ?`,
    params,
    tenantId
  );

  const records = rows.map((row) => ({
    ...row,
    // 归一化字段：契约出参 [{ date, priceLevel, price }]（见 docs/API接口文档.md）
    date: toDateTimeString(row.createdAt),
    priceLevel: row.priceType,
    price: row.newPrice === null ? null : Number(row.newPrice)
  }));

  return { records };
}

/** 价格历史时间字段归一化：DATETIME → 'YYYY-MM-DD HH:mm:ss'（本地时区口径，与 MySQL DATETIME 同源） */
function toDateTimeString(value: string | Date): string {
  const d = value instanceof Date ? value : new Date(String(value).replace(" ", "T"));
  if (Number.isNaN(d.getTime())) return String(value);
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;
}

export async function updateProductPrice(skuId: number, body: {
  costPrice?: number;
  retailPrice?: number;
  wholesalePrice?: number | null;
  miniappPrice?: number | null;
  storePrice?: number | null;
  /** 改价来源（S3-204）：admin=后台改价（工作台/移动端，默认）/ ai=AI 底座改价，写进 t_product_price_log.source */
  source?: "admin" | "ai";
}, tenantId: string, userId: number) {
  const result = await transaction(async (conn) => {
    const [oldRows] = await conn.query<RowDataPacket[]>("SELECT * FROM t_product_price WHERE sku_id = ? AND tenant_id = ?", [skuId, tenantId]);
    const oldPrice = oldRows[0] as ProductPriceRow;
    if (!oldPrice) throw Object.assign(new Error("SKU价格不存在"), { statusCode: 404 });
    const changes = [
      ["COST", oldPrice.cost_price, body.costPrice],
      ["RETAIL", oldPrice.retail_price, body.retailPrice],
      ["WHOLESALE", oldPrice.wholesale_price, body.wholesalePrice],
      ["MINIAPP", oldPrice.miniapp_price, body.miniappPrice],
      ["STORE", oldPrice.store_price, body.storePrice]
    ].filter(([, oldValue, newValue]) => newValue !== undefined && Number(oldValue ?? 0) !== Number(newValue ?? 0));
    await conn.query(
      `UPDATE t_product_price
       SET cost_price = COALESCE(?, cost_price),
           retail_price = COALESCE(?, retail_price),
           wholesale_price = ?,
           miniapp_price = ?,
           store_price = ?
       WHERE sku_id = ? AND tenant_id = ?`,
      [
        body.costPrice ?? null,
        body.retailPrice ?? null,
        body.wholesalePrice === undefined ? oldPrice.wholesale_price : body.wholesalePrice,
        body.miniappPrice === undefined ? oldPrice.miniapp_price : body.miniappPrice,
        body.storePrice === undefined ? oldPrice.store_price : body.storePrice,
        skuId,
        tenantId
      ]
    );
    for (const [priceType, oldValue, newValue] of changes) {
      await conn.query(
        `INSERT INTO t_product_price_log (sku_id, operator_id, price_type, old_price, new_price, action_type, source, tenant_id)
         VALUES (?, ?, ?, ?, ?, 'UPDATE', ?, ?)`,
        [skuId, userId, priceType, oldValue ?? null, newValue ?? null, body.source ?? "admin", tenantId]
      );
    }
    return { skuId };
  });

  if (body.costPrice !== undefined || body.retailPrice !== undefined || body.wholesalePrice !== undefined) {
    const changedTypes: string[] = [];
    if (body.costPrice !== undefined) changedTypes.push("costPrice");
    if (body.retailPrice !== undefined) changedTypes.push("retailPrice");
    if (body.wholesalePrice !== undefined) changedTypes.push("wholesalePrice");

    const skuInfo = await queryOneWithTenant<SkuSpuIdRow>(
      "SELECT spu_id FROM t_product_sku WHERE id = ? AND tenant_id = ?",
      [skuId, tenantId],
      tenantId
    );

    if (skuInfo?.spu_id) {
      syncProductPrice(skuInfo.spu_id, changedTypes, tenantId).catch(err => {
        logger.error("[ProductSync] 价格同步异常:", err.message);
      });
    }
  }

  return result;
}

/**
 * 更新 SKU 条码（商品档案维护：每个 SKU 可录入/修改条码）
 * 注意：t_product_sku.barcode 有唯一约束，重复条码需提示
 */
export async function updateSkuBarcode(
  skuId: number,
  barcode: string,
  tenantId: string,
) {
  const trimmed = (barcode || "").trim();
  try {
    const result = await queryWithTenant(
      `UPDATE t_product_sku SET barcode = ?, updated_at = NOW() WHERE id = ? AND tenant_id = ?`,
      [trimmed || null, skuId, tenantId],
      tenantId,
    );
    if ((result as { affectedRows?: number }).affectedRows === 0) {
      throw Object.assign(new Error("SKU 不存在"), { statusCode: 404 });
    }
    await queryWithTenant(
      `UPDATE t_product_sku_unit SET barcode = ? WHERE sku_id = ? AND is_base = 1 AND tenant_id = ?`,
      [trimmed || null, skuId, tenantId],
      tenantId,
    );
    return { skuId, barcode: trimmed || null };
  } catch (e: any) {
    // 唯一键冲突：条码已存在
    if (e?.code === "ER_DUP_ENTRY") {
      throw Object.assign(new Error("该条码已被其他商品使用"), {
        statusCode: 400,
      });
    }
    throw e;
  }
}

/**
 * 更新 SKU 档案（商品详情页 SKU 列表逐行维护）
 * 支持：规格名称 / 净含量 / 包装 / 基础单位 / 组合单位 / 箱瓶比 / 温层 / 追溯开关 / 库存预警
 */
export async function updateSku(
  skuId: number,
  body: {
    skuName?: string;
    volume?: string;
    packaging?: string;
    baseUnit?: string;
    boxUnit?: string;
    boxBarcode?: string;
    boxRatio?: number;
    temperature?: "NORMAL" | "CHILLED";
    traceEnabled?: boolean;
    warningThreshold?: number;
  },
  tenantId: string,
) {
  const existing = await queryOneWithTenant<{ id: number }>(
    "SELECT id FROM t_product_sku WHERE id = ? AND tenant_id = ?",
    [skuId, tenantId],
    tenantId,
  );
  if (!existing) return null;

  const sets: string[] = [];
  const params: unknown[] = [];
  if (body.skuName !== undefined) { sets.push("sku_name = ?"); params.push(body.skuName); }
  if (body.volume !== undefined) { sets.push("volume = ?"); params.push(body.volume); }
  if (body.packaging !== undefined) { sets.push("packaging = ?"); params.push(body.packaging); }
  if (body.baseUnit !== undefined) { sets.push("base_unit = ?"); params.push(body.baseUnit); }
  if (body.boxUnit !== undefined) { sets.push("box_unit = ?"); params.push(body.boxUnit); }
  if (body.boxBarcode !== undefined) { sets.push("box_barcode = ?"); params.push(body.boxBarcode || null); }
  if (body.boxRatio !== undefined) { sets.push("box_ratio = ?"); params.push(body.boxRatio); }
  if (body.temperature !== undefined) { sets.push("temperature = ?"); params.push(body.temperature); }
  if (body.traceEnabled !== undefined) { sets.push("trace_enabled = ?"); params.push(body.traceEnabled ? 1 : 0); }
  if (body.warningThreshold !== undefined) { sets.push("warning_threshold = ?"); params.push(body.warningThreshold); }
  if (sets.length === 0) return { skuId };

  sets.push("updated_at = NOW()");
  params.push(skuId, tenantId);
  await queryWithTenant(
    `UPDATE t_product_sku SET ${sets.join(", ")} WHERE id = ? AND tenant_id = ?`,
    params,
    tenantId,
  );
  return { skuId };
}

/** 校验单位换算因子：必须为正整数（1 单位 = N 个最小基准单位） */
function parseUnitRatioInput(raw: unknown, fallback?: number): number {
  const value = raw === undefined || raw === null || raw === "" ? fallback : Number(raw)
  if (value === undefined) throw Object.assign(new Error("换算比例不能为空"), { statusCode: 400 });
  if (!Number.isFinite(value) || value <= 0) {
    throw Object.assign(new Error("换算比例必须大于 0"), { statusCode: 400 });
  }
  if (!isValidBaseFactor(value)) {
    throw Object.assign(new Error("换算比例必须为正整数"), { statusCode: 400 });
  }
  return normalizeBaseFactor(value);
}

/** 同步 SKU 遗留字段（base_unit/box_unit/box_ratio/box_barcode），保证销售/库存旧流程可用 */
async function syncSkuLegacyUnits(skuId: number, tenantId: string) {
  const units = await queryWithTenant<{ unit_name: string; ratio: number | string; barcode: string | null; is_base: number }>(
    `SELECT unit_name, ratio, barcode, is_base FROM t_product_sku_unit
     WHERE sku_id = ? AND tenant_id = ? AND status = 1
     ORDER BY is_base DESC, sort_no ASC, id ASC`,
    [skuId, tenantId],
    tenantId,
  );
  const mainUnit = units.find((u) => u.is_base);
  const allNormalized = units.map((u) => ({ ...u, factor: normalizeBaseFactor(u.ratio) }));
  const positiveFactors = allNormalized.map((u) => u.factor).filter((f) => f > 0);
  const minFactor = positiveFactors.length ? Math.min(...positiveFactors) : 1;
  const normalized = allNormalized.map((u) => ({ ...u, factor: u.factor / minFactor }));
  // 兼容列只保留最大组合单位（如 瓶→包→箱 时取箱的因子 24）
  const boxUnit = normalized
    .slice()
    .sort((a, b) => b.factor - a.factor)[0];
  const mainFactor = normalized.find((u) => u.is_base)?.factor || 1;
  // 遗留口径：1 最大组合单位 = N 个 base_unit（通常 base_unit 即主单位），不能直接写绝对最小单位因子
  const legacyBoxRatio = boxUnit && mainFactor > 0 ? boxUnit.factor / mainFactor : 1;
  await queryWithTenant(
    `UPDATE t_product_sku
     SET base_unit = ?, box_unit = ?, box_ratio = ?, box_barcode = ?
     WHERE id = ? AND tenant_id = ?`,
    [
      mainUnit?.unit_name ?? "单位",
      boxUnit?.unit_name ?? mainUnit?.unit_name ?? "单位",
      legacyBoxRatio,
      boxUnit?.barcode ?? null,
      skuId,
      tenantId,
    ],
    tenantId,
  );
}

/** 确保 SKU 存在基础单位行（历史/新建商品缺基础单位时补充，供多单位换算与详情展示） */
async function ensureBaseSkuUnit(skuId: number, tenantId: string) {
  const base = await queryOneWithTenant<{ id: number }>(
    "SELECT id FROM t_product_sku_unit WHERE sku_id = ? AND tenant_id = ? AND is_base = 1 LIMIT 1",
    [skuId, tenantId],
    tenantId,
  );
  if (base) return;
  const sku = await queryOneWithTenant<{
    baseUnit: string | null;
    barcode: string | null;
    retailPrice: number | string | null;
    wholesalePrice: number | string | null;
    storePrice: number | string | null;
    miniappPrice: number | string | null;
  }>(
    `SELECT s.base_unit AS baseUnit, s.barcode,
            pp.retail_price AS retailPrice, pp.wholesale_price AS wholesalePrice,
            pp.store_price AS storePrice, pp.miniapp_price AS miniappPrice
     FROM t_product_sku s
     LEFT JOIN t_product_price pp ON pp.sku_id = s.id AND pp.tenant_id = s.tenant_id
     WHERE s.id = ? AND s.tenant_id = ? LIMIT 1`,
    [skuId, tenantId],
    tenantId,
  );
  if (!sku) return;
  await queryWithTenant(
    `INSERT IGNORE INTO t_product_sku_unit
     (sku_id, unit_name, ratio, barcode, retail_price, wholesale_price, store_price, miniapp_price, is_base, sort_no, tenant_id)
     VALUES (?, ?, 1, ?, ?, ?, ?, ?, 1, 0, ?)`,
    [skuId, sku.baseUnit || "瓶", sku.barcode ?? null, sku.retailPrice ?? null,
      sku.wholesalePrice ?? null, sku.storePrice ?? null, sku.miniappPrice ?? null, tenantId],
    tenantId,
  );
}

/** 新增 SKU 单位（多单位增加） */
export async function addSkuUnit(
  skuId: number,
  body: {
    unitName: string;
    ratio?: number;
    barcode?: string;
    retailPrice?: number | null;
    wholesalePrice?: number | null;
    storePrice?: number | null;
    miniappPrice?: number | null;
  },
  tenantId: string,
) {
  const sku = await queryOneWithTenant<{ id: number }>(
    "SELECT id FROM t_product_sku WHERE id = ? AND tenant_id = ?",
    [skuId, tenantId],
    tenantId,
  );
  if (!sku) return null;
  const unitName = (body.unitName || "").trim();
  if (!unitName) throw Object.assign(new Error("单位名称不能为空"), { statusCode: 400 });
  const ratio = parseUnitRatioInput(body.ratio, 1);
  await ensureBaseSkuUnit(skuId, tenantId);
  try {
    const result = await queryWithTenant<{ insertId: number }>(
      `INSERT INTO t_product_sku_unit
       (sku_id, unit_name, ratio, barcode, retail_price, wholesale_price, store_price, miniapp_price, is_base, sort_no, tenant_id)
       SELECT ?, ?, ?, ?, ?, ?, ?, ?, 0, COALESCE(MAX(sort_no), 0) + 1, ?
       FROM t_product_sku_unit WHERE sku_id = ?`,
      [skuId, unitName, ratio, body.barcode?.trim() || null,
        body.retailPrice ?? null, body.wholesalePrice ?? null,
        body.storePrice ?? null, body.miniappPrice ?? null,
        tenantId, skuId],
      tenantId,
    );
    const unitId = (result as unknown as Record<string, unknown>).insertId as number;
    await syncSkuLegacyUnits(skuId, tenantId);
    return { skuId, unitId };
  } catch (e: any) {
    if (e?.code === "ER_DUP_ENTRY") {
      throw Object.assign(new Error("该单位已存在"), { statusCode: 400 });
    }
    throw e;
  }
}

/** 更新 SKU 单位（名称/换算/条码/单位价格） */
export async function updateSkuUnit(
  skuId: number,
  unitId: number,
  body: {
    unitName?: string;
    ratio?: number;
    barcode?: string;
    retailPrice?: number | null;
    wholesalePrice?: number | null;
    storePrice?: number | null;
    miniappPrice?: number | null;
  },
  tenantId: string,
) {
  const existing = await queryOneWithTenant<{ id: number; is_base: number }>(
    "SELECT id, is_base FROM t_product_sku_unit WHERE id = ? AND sku_id = ? AND tenant_id = ?",
    [unitId, skuId, tenantId],
    tenantId,
  );
  if (!existing) return null;

  const sets: string[] = [];
  const params: unknown[] = [];
  if (body.unitName !== undefined) {
    const unitName = (body.unitName || "").trim();
    if (!unitName) throw Object.assign(new Error("单位名称不能为空"), { statusCode: 400 });
    sets.push("unit_name = ?");
    params.push(unitName);
  }
  if (body.ratio !== undefined) {
    const ratio = parseUnitRatioInput(body.ratio);
    sets.push("ratio = ?");
    params.push(ratio);
  }
  if (body.barcode !== undefined) { sets.push("barcode = ?"); params.push(body.barcode?.trim() || null); }
  if (body.retailPrice !== undefined) { sets.push("retail_price = ?"); params.push(body.retailPrice); }
  if (body.wholesalePrice !== undefined) { sets.push("wholesale_price = ?"); params.push(body.wholesalePrice); }
  if (body.storePrice !== undefined) { sets.push("store_price = ?"); params.push(body.storePrice); }
  if (body.miniappPrice !== undefined) { sets.push("miniapp_price = ?"); params.push(body.miniappPrice); }
  if (sets.length === 0) return { unitId };

  sets.push("updated_at = NOW()");
  params.push(unitId, skuId, tenantId);
  await queryWithTenant(
    `UPDATE t_product_sku_unit SET ${sets.join(", ")} WHERE id = ? AND sku_id = ? AND tenant_id = ?`,
    params,
    tenantId,
  );
  await syncSkuLegacyUnits(skuId, tenantId);
  return { unitId };
}

/** 删除 SKU 单位（基础单位不可删除） */
export async function deleteSkuUnit(skuId: number, unitId: number, tenantId: string) {
  const existing = await queryOneWithTenant<{ id: number; is_base: number }>(
    "SELECT id, is_base FROM t_product_sku_unit WHERE id = ? AND sku_id = ? AND tenant_id = ?",
    [unitId, skuId, tenantId],
    tenantId,
  );
  if (!existing) return null;
  if (existing.is_base) {
    throw Object.assign(new Error("基础单位（库存单位）不可删除，可修改名称"), { statusCode: 400 });
  }
  await queryWithTenant(
    "DELETE FROM t_product_sku_unit WHERE id = ? AND sku_id = ? AND tenant_id = ?",
    [unitId, skuId, tenantId],
    tenantId,
  );
  await syncSkuLegacyUnits(skuId, tenantId);
  return { unitId };
}

// 商品导入
export async function importProducts(
  rows: Array<Record<string, string>>,
  tenantId: string
) {
  const errors: Array<{ row: number; message: string }> = [];
  let successCount = 0;

  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    const rowNum = i + 1;
    try {
      if (!row.name || !row.skuName) {
        errors.push({ row: rowNum, message: "商品名称和SKU名称为必填项" });
        continue;
      }
      await transaction(async (conn) => {
        const spuCode = makeBizNo("SPU");
        const [spuResult] = await conn.query<ResultSetHeader>(
          `INSERT INTO t_product_spu (spu_code, name, category_id, brand_id, unit, specs,
           main_image, sale_channels, alcohol_content, origin, sort_no, is_new, is_recommend,
           description, status, tenant_id)
           VALUES (?, ?, ?, ?, ?, ?, ?, CAST(? AS JSON), ?, ?, ?, ?, ?, ?, 'DRAFT', ?)`,
          [spuCode, row.name, Number(row.categoryId) || 1,
            row.brandId ? Number(row.brandId) : null, row.unit ?? null, row.specs ?? null,
            row.mainImage ?? null, JSON.stringify(["STORE", "MINIAPP"]),
            row.alcoholContent ? Number(row.alcoholContent) : null, row.origin ?? null,
            Number(row.sortNo) || 0, row.isNew === '1' ? 1 : 0, row.isRecommend === '1' ? 1 : 0,
            row.description ?? null, tenantId]
        );
        const spuId = spuResult.insertId as number;
        const skuCode = makeBizNo("SKU");
        const [skuResult] = await conn.query<ResultSetHeader>(
          `INSERT INTO t_product_sku (spu_id, sku_code, barcode, sku_name, volume, packaging,
           base_unit, box_unit, box_ratio, temperature, trace_enabled, warning_threshold, tenant_id)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
          [spuId, skuCode, row.barcode ?? null, row.skuName,
            row.volume ?? null, row.packaging ?? null,
            row.baseUnit ?? '瓶', row.boxUnit ?? '箱',
            Number(row.boxRatio) || 1, row.temperature || 'NORMAL',
            row.traceEnabled === '1' ? 1 : 0, Number(row.warningThreshold) || 0, tenantId]
        );
        const skuId = skuResult.insertId as number;
        await conn.query(
          `INSERT INTO t_product_price (sku_id, cost_price, retail_price, wholesale_price, miniapp_price, store_price, tenant_id)
           VALUES (?, ?, ?, ?, ?, ?, ?)`,
          [skuId, Number(row.costPrice) || 0, Number(row.retailPrice) || 0,
            row.wholesalePrice ? Number(row.wholesalePrice) : null,
            row.miniappPrice ? Number(row.miniappPrice) : null,
            row.storePrice ? Number(row.storePrice) : null, tenantId]
        );
      });
      successCount++;
    } catch (err: unknown) {
      // S3-151：撞键一律输出中文业务文案，不得把回库报错原文（Duplicate entry … for key …）写进 errors
      errors.push({ row: rowNum, message: importRowErrorMessage(err) });
    }
  }
  return { successCount, failCount: errors.length, errors };
}

// 营销标签设置
export async function setMarketingTags(spuId: number, tags: string[], tenantId: string) {
  await queryWithTenant(
    "UPDATE t_product_spu SET marketing_tags = ? WHERE id = ? AND tenant_id = ?",
    [JSON.stringify(tags), spuId, tenantId],
    tenantId
  );
  return { spuId, marketingTags: tags };
}
