import { z } from "zod";
import { asyncHandler } from "../../middleware/async-handler";
import { ok, fail } from "../../shared/response";
import * as productService from "../../services/admin/product.service";

// ── 辅助函数（集中分支逻辑，减少重复分支统计） ──

/**
 * 商品写接口同时兼容 `/products/:id` 与历史内部命名 `params.spuId`。
 * 路由注册为 `:id` 时，直接读取 `params.spuId` 会得到 undefined，Number(undefined) 变成 NaN，
 * 最终在租户查询里拼出 `Unknown column 'NaN' in 'where clause'` 的 500。
 */
function positiveProductId(req: { params?: Record<string, unknown> }): number | null {
  const raw = req.params?.spuId ?? req.params?.id;
  const id = Number(raw);
  return Number.isInteger(id) && id > 0 ? id : null;
}

/** 从查询参数中提取分页参数（默认 page=1, pageSize=20） */
function getPagination(req: any) {
  return {
    page: Number(req.query.page || 1),
    pageSize: Number(req.query.pageSize || 20),
  };
}

/** 从查询参数中提取字符串（无值返回空串） */
function getQueryString(req: any, key: string): string {
  return String(req.query[key] || "");
}

/** 从请求中提取操作人 ID（默认 0） */
function getOperatorId(req: any): number {
  return req.user!.id ?? 0;
}

export const listProducts = asyncHandler(async (req, res) => {
  const tenantId = req.tenantId!;
  const { page, pageSize } = getPagination(req);
  const keyword = getQueryString(req, "keyword");
  const result = await productService.listProducts(keyword, page, pageSize, tenantId);
  res.json(ok(result));
});

export const getProductByBarcode = asyncHandler(async (req, res) => {
  const tenantId = req.tenantId!;
  const barcode = getQueryString(req, "barcode");
  const result = await productService.findProductByExactBarcode(barcode, tenantId);
  res.json(ok(result));
});

export const getProductDetail = asyncHandler(async (req, res) => {
  const tenantId = req.tenantId!;
  const result = await productService.getProductDetail(Number(req.params.spuId), tenantId);
  res.json(ok(result));
});

export const createProduct = asyncHandler(async (req, res) => {
  const tenantId = req.tenantId!;
  const rawBody = req.body;
  const body = z.object({
    name: z.string(),
    categoryId: z.number(),
    brandId: z.number().int().positive().optional(),
    brand: z.union([z.string(), z.number()]).optional(),
    unit: z.string().optional(),
    specs: z.string().optional(),
    mainImage: z.string().optional(),
    saleChannels: z.array(z.string()).default(["MINIAPP", "STORE"]),
    alcoholContent: z.number().optional(),
    origin: z.string().optional(),
    sortNo: z.number().default(0),
    isNew: z.boolean().default(false),
    isRecommend: z.boolean().default(false),
    description: z.string().optional(),
    skus: z.array(z.object({
      skuName: z.string(),
      barcode: z.string().optional(),
      volume: z.string().optional(),
      packaging: z.string().optional(),
      baseUnit: z.string().optional(),
      boxUnit: z.string().optional(),
      boxRatio: z.number().default(1),
      temperature: z.enum(["NORMAL", "CHILLED"]).default("NORMAL"),
      traceEnabled: z.boolean().default(false),
      warningThreshold: z.number().default(0),
      costPrice: z.number().default(0),
      retailPrice: z.number(),
      wholesalePrice: z.number().nullable().optional(),
      miniappPrice: z.number().nullable().optional(),
      storePrice: z.number().nullable().optional()
    })).min(1)
  }).parse({
    ...rawBody,
    skus: rawBody.skus ?? [{
      skuName: rawBody.skuName,
      barcode: rawBody.barcode,
      volume: rawBody.volume,
      packaging: rawBody.packaging,
      baseUnit: rawBody.baseUnit,
      boxUnit: rawBody.boxUnit,
      retailPrice: rawBody.retailPrice,
      wholesalePrice: rawBody.wholesalePrice,
      miniappPrice: rawBody.miniappPrice,
      storePrice: rawBody.storePrice,
      warningThreshold: rawBody.warningThreshold ?? 0
    }]
  });
  try {
    const result = await productService.createProduct(body, tenantId, rawBody);
    res.json(ok(result));
  } catch (e) {
    // S3-142：商品配额不足 ⇒ 400 + 业务码 "1001"（文案带已用/上限读数）。
    // 不能走 AppError/errorHandler：后者会把 code 归一成 String(statusCode) = "400"，
    // 丢掉业务码；这里与 COPY 调取（library-copy.controller.ts:86）保持同一形态。
    if (e && typeof e === "object" && (e as { businessCode?: string }).businessCode === "1001") {
      res.status(400).json(fail((e as Error).message, "1001"));
      return;
    }
    throw e;
  }
});

export const updateProductStatus = asyncHandler(async (req, res) => {
  const tenantId = req.tenantId!;
  const spuId = positiveProductId(req);
  if (spuId === null) {
    res.status(400).json(fail("商品ID无效", "400"));
    return;
  }
  const body = z.object({ status: z.enum(["DRAFT", "ON_SALE", "OFF_SALE"]) }).parse(req.body);
  const result = await productService.updateProductStatus(spuId, body.status, tenantId);
  if (!result) {
    res.status(404).json(fail("商品不存在", "404"));
    return;
  }
  res.json(ok(result));
});

export const updateProduct = asyncHandler(async (req, res) => {
  const tenantId = req.tenantId!;
  const spuId = positiveProductId(req);
  if (spuId === null) {
    res.status(400).json(fail("商品ID无效", "400"));
    return;
  }
  const body = z.object({
    name: z.string().optional(),
    barcode: z.string().optional(),
    category: z.union([z.string(), z.number()]).optional(),
    brandId: z.number().int().positive().nullable().optional(),
    brand: z.union([z.string(), z.number()]).optional(),
    unit: z.string().optional(),
    boxRatio: z.number().optional(),
    specs: z.string().optional(),
    mainImage: z.string().optional(),
    imageUrls: z.union([z.array(z.string()), z.string()]).optional(),
    detail: z.string().optional(),
    alcoholContent: z.number().nullable().optional(),
    origin: z.string().optional(),
    saleChannels: z.array(z.string()).optional(),
    status: z.enum(["DRAFT", "ON_SALE", "OFF_SALE"]).optional(),
    sortNo: z.number().optional(),
    isNew: z.boolean().optional(),
    isRecommend: z.boolean().optional(),
    enabled: z.boolean().optional(),
    shelfLifeOn: z.boolean().optional(),
    batchOn: z.boolean().optional(),
    description: z.string().optional()
  }).parse(req.body);
  const result = await productService.updateProduct(spuId, body, tenantId);
  if (!result) {
    res.status(404).json(fail("商品不存在", "404"));
    return;
  }
  res.json(ok(result));
});

export const updateSku = asyncHandler(async (req, res) => {
  const tenantId = req.tenantId!;
  const skuId = Number(req.params.skuId);
  const body = z.object({
    skuName: z.string().optional(),
    volume: z.string().optional(),
    packaging: z.string().optional(),
    baseUnit: z.string().optional(),
    boxUnit: z.string().optional(),
    boxBarcode: z.string().optional(),
    boxRatio: z.number().optional(),
    temperature: z.enum(["NORMAL", "CHILLED"]).optional(),
    traceEnabled: z.boolean().optional(),
    warningThreshold: z.number().optional(),
  }).parse(req.body);
  const result = await productService.updateSku(skuId, body, tenantId);
  if (!result) {
    res.status(404).json(fail("SKU不存在", "404"));
    return;
  }
  res.json(ok(result));
});

export const addSkuUnit = asyncHandler(async (req, res) => {
  const tenantId = req.tenantId!;
  const skuId = Number(req.params.skuId);
  const body = z.object({
    unitName: z.string().min(1),
    ratio: z.number().positive().default(1),
    barcode: z.string().optional(),
    retailPrice: z.number().nullable().optional(),
    wholesalePrice: z.number().nullable().optional(),
    storePrice: z.number().nullable().optional(),
    miniappPrice: z.number().nullable().optional(),
  }).parse(req.body);
  const result = await productService.addSkuUnit(skuId, body, tenantId);
  if (!result) {
    res.status(404).json(fail("SKU不存在", "404"));
    return;
  }
  res.json(ok(result));
});

export const updateSkuUnit = asyncHandler(async (req, res) => {
  const tenantId = req.tenantId!;
  const skuId = Number(req.params.skuId);
  const unitId = Number(req.params.unitId);
  const body = z.object({
    unitName: z.string().min(1).optional(),
    ratio: z.number().positive().optional(),
    barcode: z.string().optional(),
    retailPrice: z.number().nullable().optional(),
    wholesalePrice: z.number().nullable().optional(),
    storePrice: z.number().nullable().optional(),
    miniappPrice: z.number().nullable().optional(),
  }).parse(req.body);
  const result = await productService.updateSkuUnit(skuId, unitId, body, tenantId);
  if (!result) {
    res.status(404).json(fail("单位不存在", "404"));
    return;
  }
  res.json(ok(result));
});

export const deleteSkuUnit = asyncHandler(async (req, res) => {
  const tenantId = req.tenantId!;
  const skuId = Number(req.params.skuId);
  const unitId = Number(req.params.unitId);
  const result = await productService.deleteSkuUnit(skuId, unitId, tenantId);
  if (!result) {
    res.status(404).json(fail("单位不存在", "404"));
    return;
  }
  res.json(ok(result));
});

export const disableProduct = asyncHandler(async (req, res) => {
  const tenantId = req.tenantId!;
  const spuId = positiveProductId(req);
  if (spuId === null) {
    res.status(400).json(fail("商品ID无效", "400"));
    return;
  }
  const result = await productService.disableProduct(spuId, tenantId);
  res.json(ok(result));
});

export const getProductPriceHistory = asyncHandler(async (req, res) => {
  const tenantId = req.tenantId!;
  const query = z.object({
    // 价格等级 = 日志 price_type；大小写不敏感，统一收敛为大写（契约取值 COST/RETAIL/WHOLESALE/MINIAPP/STORE）
    priceLevel: z.string().trim().min(1).max(32).transform((v) => v.toUpperCase()).optional(),
    // 日期区间：MS 既有命名 dateStart/dateEnd，同时兼容需求单里的 start/end
    dateStart: z.string().optional(),
    dateEnd: z.string().optional(),
    start: z.string().optional(),
    end: z.string().optional(),
    limit: z.coerce.number().int().positive().max(500).optional()
  }).parse(req.query);
  const result = await productService.getProductPriceHistory(Number(req.params.skuId), tenantId, {
    priceLevel: query.priceLevel,
    dateStart: query.dateStart ?? query.start,
    dateEnd: query.dateEnd ?? query.end,
    limit: query.limit
  });
  res.json(ok(result));
});

export const updateProductPrice = asyncHandler(async (req, res) => {
  const tenantId = req.tenantId!;
  const skuId = Number(req.params.skuId);
  const body = z.object({
    costPrice: z.number().optional(),
    retailPrice: z.number().optional(),
    wholesalePrice: z.number().nullable().optional(),
    miniappPrice: z.number().nullable().optional(),
    storePrice: z.number().nullable().optional(),
    // S3-204：改价来源标记（缺省 admin=后台改价）；AI 底座改价时传 ai，落进价格日志 source 列
    source: z.enum(["admin", "ai"]).optional()
  }).parse(req.body);
  const result = await productService.updateProductPrice(skuId, body, tenantId, getOperatorId(req));
  res.json(ok(result));
});

export const updateSkuBarcode = asyncHandler(async (req, res) => {
  const tenantId = req.tenantId!;
  const skuId = Number(req.params.skuId);
  const body = z.object({
    barcode: z.string().max(128).default(""),
  }).parse(req.body);
  const result = await productService.updateSkuBarcode(skuId, body.barcode, tenantId);
  res.json(ok(result));
});

export const importProducts = asyncHandler(async (req, res) => {
  const tenantId = req.tenantId!;
  const rows = req.body.rows;
  if (!Array.isArray(rows) || rows.length === 0) {
    res.status(400).json(fail("请提供有效的导入数据", "400"));
    return;
  }
  const result = await productService.importProducts(rows, tenantId);
  res.json(ok(result));
});

export const setMarketingTags = asyncHandler(async (req, res) => {
  const tenantId = req.tenantId!;
  const body = z.object({
    tags: z.array(z.string()),
  }).parse(req.body);
  const result = await productService.setMarketingTags(Number(req.params.spuId), body.tags, tenantId);
  res.json(ok(result));
});
