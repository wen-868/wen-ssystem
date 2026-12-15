/**
 * 平台商品库管理控制器
 *
 * 处理 SPU/SKU/品牌/API Key 的 HTTP 请求
 */

import { ok, fail } from "../../shared/response";
import { libraryService } from "../../services/platform/library.service";
import {
  getLibraryArchiveSyncStatus,
  listLibraryArchiveSyncRuns,
  runLibraryArchiveSync,
} from "../../services/platform/library-archive-sync.service";
import fs from "node:fs";
import path from "node:path";
import { asyncHandler } from "../../middleware/async-handler";

// ─── SPU 管理 ──────────────────────────────────────────────────

/** SPU 列表 */
export async function listSpus(req: any, res: any) {
  const page = Number(req.query.page || 1);
  const pageSize = Number(req.query.pageSize || 20);
  const keyword = req.query.keyword as string | undefined;
  const status = req.query.status as string | undefined;
  const brandId = req.query.brandId ? Number(req.query.brandId) : undefined;

  const result = await libraryService.getSpus({ page, pageSize, keyword, status, brandId });
  res.json(ok(result));
}

/** SPU 详情 */
export async function getSpu(req: any, res: any) {
  const id = Number(req.params.id);
  if (!id) {
    res.status(400).json(fail("无效的SPU ID", "400"));
    return;
  }

  const spu = await libraryService.getSpuById(id);
  if (!spu) {
    res.status(404).json(fail("SPU不存在", "404"));
    return;
  }
  res.json(ok(spu));
}

/** 创建 SPU */
export async function createSpu(req: any, res: any) {
  const { name, brandId, categoryName, categoryPath, origin, alcoholContent, saleChannels,
          marketingTags, sortNo, isNew, isRecommend, enabled, shelfLifeOn, batchOn,
          specs, unit, mainImage, imageUrls, properties, description, detail,
          suggestedRetailPrice, source, skus } = req.body;

  if (!name) {
    res.status(400).json(fail("缺少必填字段：name", "400"));
    return;
  }

  const result = await libraryService.createSpu({
    name,
    brandId: brandId ? Number(brandId) : undefined,
    categoryName,
    categoryPath,
    origin,
    alcoholContent,
    saleChannels,
    marketingTags,
    sortNo: sortNo !== undefined ? Number(sortNo) : undefined,
    isNew: isNew !== undefined ? Boolean(isNew) : undefined,
    isRecommend: isRecommend !== undefined ? Boolean(isRecommend) : undefined,
    enabled: enabled !== undefined ? Boolean(enabled) : undefined,
    shelfLifeOn: shelfLifeOn !== undefined ? Boolean(shelfLifeOn) : undefined,
    batchOn: batchOn !== undefined ? Boolean(batchOn) : undefined,
    specs,
    unit,
    mainImage,
    imageUrls,
    properties,
    description,
    detail,
    suggestedRetailPrice: suggestedRetailPrice !== undefined ? Number(suggestedRetailPrice) : undefined,
    source,
    skus,
  });

  res.json(ok(result));
}

/** 更新 SPU */
export async function updateSpu(req: any, res: any) {
  const id = Number(req.params.id);
  if (!id) {
    res.status(400).json(fail("无效的SPU ID", "400"));
    return;
  }

  const { name, brandId, categoryName, categoryPath, origin, alcoholContent, saleChannels,
          marketingTags, sortNo, isNew, isRecommend, enabled, shelfLifeOn, batchOn,
          specs, unit, mainImage, imageUrls, properties, description, detail,
          suggestedRetailPrice } = req.body;

  const result = await libraryService.updateSpu(id, {
    name,
    brandId: brandId !== undefined ? Number(brandId) : undefined,
    categoryName,
    categoryPath,
    origin,
    alcoholContent,
    saleChannels,
    marketingTags,
    sortNo: sortNo !== undefined ? Number(sortNo) : undefined,
    isNew: isNew !== undefined ? Boolean(isNew) : undefined,
    isRecommend: isRecommend !== undefined ? Boolean(isRecommend) : undefined,
    enabled: enabled !== undefined ? Boolean(enabled) : undefined,
    shelfLifeOn: shelfLifeOn !== undefined ? Boolean(shelfLifeOn) : undefined,
    batchOn: batchOn !== undefined ? Boolean(batchOn) : undefined,
    specs,
    unit,
    mainImage,
    imageUrls,
    properties,
    description,
    detail,
    suggestedRetailPrice: suggestedRetailPrice !== undefined ? Number(suggestedRetailPrice) : undefined,
  });

  res.json(ok(result));
}

/**
 * 审核 SPU（PENDING → APPROVED / REJECTED、APPROVED ↔ OFFLINE）
 *
 * C6-2-T5：成功流转时由服务层在同一落点追加一行审核流水；
 * 这里只把"当前平台令牌主体"（realName 优先，回落 username）与可选 reason 透传下去，
 * 既有请求体/返回体/错误码不变（reason 为可选透传，不填即 NULL）。
 */
export async function reviewSpu(req: any, res: any) {
  const id = Number(req.params.id);
  if (!id) {
    res.status(400).json(fail("无效的SPU ID", "400"));
    return;
  }

  const { status, reason } = req.body;
  if (!status) {
    res.status(400).json(fail("缺少必填字段：status", "400"));
    return;
  }

  // 审核人 ID 从平台认证 token 中获取
  const reviewedBy = req.user?.id;
  if (!reviewedBy) {
    res.status(401).json(fail("无法获取审核人信息", "401"));
    return;
  }

  // 操作人名称取当前平台令牌主体（登录签发的 claims 含 username / realName）
  const operatorName = req.user?.realName ?? req.user?.username ?? null;

  const result = await libraryService.reviewSpu(id, status, Number(reviewedBy), operatorName, reason);
  res.json(ok(result));
}

/**
 * SPU 审核流水（C6-2-T5）
 *
 * GET /api/platform/library/spus/:id/review-logs ⇒ { logs: [...] }（created_at 降序、同秒按 id 降序）
 * SPU 不存在 ⇒ 404（服务层抛出，统一错误中间件出码）；无流水 ⇒ logs: []（诚实空态）。
 */
export async function listSpuReviewLogs(req: any, res: any) {
  const id = Number(req.params.id);
  if (!id) {
    res.status(400).json(fail("无效的SPU ID", "400"));
    return;
  }

  const logs = await libraryService.getSpuReviewLogs(id);
  res.json(ok({ logs }));
}

/** 删除 SPU */
export async function deleteSpu(req: any, res: any) {
  const id = Number(req.params.id);
  if (!id) {
    res.status(400).json(fail("无效的SPU ID", "400"));
    return;
  }

  const result = await libraryService.deleteSpu(id);
  res.json(ok(result));
}

/** 批量导入 SPU */
export async function importSpus(req: any, res: any) {
  const list = req.body;
  if (!Array.isArray(list)) {
    res.status(400).json(fail("请求数据必须为数组", "400"));
    return;
  }

  const result = await libraryService.importSpus(list);
  res.json(ok(result));
}

// ─── SKU 管理 ──────────────────────────────────────────────────

/** SPU 下 SKU 列表 */
export async function listSkusBySpu(req: any, res: any) {
  const spuId = Number(req.params.spuId);
  if (!spuId) {
    res.status(400).json(fail("无效的SPU ID", "400"));
    return;
  }

  const skus = await libraryService.getSkusBySpuId(spuId);
  res.json(ok(skus));
}

/** 为 SPU 添加 SKU */
export async function addSku(req: any, res: any) {
  const spuId = Number(req.params.spuId);
  if (!spuId) {
    res.status(400).json(fail("无效的SPU ID", "400"));
    return;
  }

  const { skuName, barcode, boxBarcode, volume, packaging, baseUnit, boxUnit, boxRatio,
          skuImage, temperature, traceEnabled, warningThreshold, safetyStock, costPrice, retailPrice,
          wholesalePrice, storePrice, miniappPrice } = req.body;

  const result = await libraryService.addSku(spuId, {
    skuName,
    barcode,
    boxBarcode,
    volume,
    packaging,
    baseUnit,
    boxUnit,
    boxRatio: boxRatio !== undefined ? Number(boxRatio) : undefined,
    skuImage,
    temperature,
    traceEnabled: traceEnabled !== undefined ? Boolean(traceEnabled) : undefined,
    warningThreshold: warningThreshold !== undefined ? Number(warningThreshold) : undefined,
    safetyStock: safetyStock !== undefined ? Number(safetyStock) : undefined,
    costPrice: costPrice !== undefined ? Number(costPrice) : undefined,
    retailPrice: retailPrice !== undefined ? Number(retailPrice) : undefined,
    wholesalePrice: wholesalePrice !== undefined ? Number(wholesalePrice) : undefined,
    storePrice: storePrice !== undefined ? Number(storePrice) : undefined,
    miniappPrice: miniappPrice !== undefined ? Number(miniappPrice) : undefined,
  });

  res.json(ok(result));
}

/** 更新 SKU */
export async function updateSku(req: any, res: any) {
  const id = Number(req.params.id);
  if (!id) {
    res.status(400).json(fail("无效的SKU ID", "400"));
    return;
  }

  const { skuName, barcode, boxBarcode, volume, packaging, baseUnit, boxUnit, boxRatio,
          skuImage, temperature, traceEnabled, warningThreshold, safetyStock, costPrice, retailPrice,
          wholesalePrice, storePrice, miniappPrice, status } = req.body;

  const result = await libraryService.updateSku(id, {
    skuName,
    barcode,
    boxBarcode,
    volume,
    packaging,
    baseUnit,
    boxUnit,
    boxRatio: boxRatio !== undefined ? Number(boxRatio) : undefined,
    skuImage,
    temperature,
    traceEnabled: traceEnabled !== undefined ? Boolean(traceEnabled) : undefined,
    warningThreshold: warningThreshold !== undefined ? Number(warningThreshold) : undefined,
    safetyStock: safetyStock !== undefined ? Number(safetyStock) : undefined,
    costPrice: costPrice !== undefined ? Number(costPrice) : undefined,
    retailPrice: retailPrice !== undefined ? Number(retailPrice) : undefined,
    wholesalePrice: wholesalePrice !== undefined ? Number(wholesalePrice) : undefined,
    storePrice: storePrice !== undefined ? Number(storePrice) : undefined,
    miniappPrice: miniappPrice !== undefined ? Number(miniappPrice) : undefined,
    status,
  });

  res.json(ok(result));
}

/** 删除 SKU */
export async function deleteSku(req: any, res: any) {
  const id = Number(req.params.id);
  if (!id) {
    res.status(400).json(fail("无效的SKU ID", "400"));
    return;
  }

  const result = await libraryService.deleteSku(id);
  res.json(ok(result));
}

// ─── 类目（只读聚合） ──────────────────────────────────────────

/**
 * 类目只读聚合（S3-110 ①）
 *
 * GET /api/platform/library/categories：跨租户列出 t_product_category
 * 及其租户名与挂载商品数。无入参、无写入（鉴权由路由级 requirePlatformAuth 兜住）。
 */
export async function listCategories(_req: any, res: any) {
  const result = await libraryService.getCategoryOverview();
  res.json(ok(result));
}

// ─── 品牌管理 ──────────────────────────────────────────────────

/** 品牌列表 */
export async function listBrands(req: any, res: any) {
  const page = Number(req.query.page || 1);
  const pageSize = Number(req.query.pageSize || 20);
  const keyword = req.query.keyword as string | undefined;

  const result = await libraryService.getBrands({ page, pageSize, keyword });
  res.json(ok(result));
}

/** 创建品牌 */
export async function createBrand(req: any, res: any) {
  const { name, logo, description, originCountry, sortNo } = req.body;

  if (!name) {
    res.status(400).json(fail("缺少必填字段：name", "400"));
    return;
  }

  const result = await libraryService.createBrand({
    name,
    logo,
    description,
    originCountry,
    sortNo: sortNo !== undefined ? Number(sortNo) : undefined,
  });

  res.json(ok(result));
}

/** 更新品牌 */
export async function updateBrand(req: any, res: any) {
  const id = Number(req.params.id);
  if (!id) {
    res.status(400).json(fail("无效的品牌 ID", "400"));
    return;
  }

  const { name, logo, description, originCountry, sortNo, status } = req.body;

  const result = await libraryService.updateBrand(id, {
    name,
    logo,
    description,
    originCountry,
    sortNo: sortNo !== undefined ? Number(sortNo) : undefined,
    status: status !== undefined ? Number(status) : undefined,
  });

  res.json(ok(result));
}

/** 删除品牌 */
export async function deleteBrand(req: any, res: any) {
  const id = Number(req.params.id);
  if (!id) {
    res.status(400).json(fail("无效的品牌 ID", "400"));
    return;
  }

  const result = await libraryService.deleteBrand(id);
  res.json(ok(result));
}

// ─── 品牌授权书（C6-1A #27） ────────────────────────────────────

/** 品牌授权书存储目录（backend/storage/brand-auth-letters，与商品图同款既有上传通道） */
export function brandAuthLetterDir(): string {
  const candidates = [
    process.cwd(),
    path.resolve(process.cwd(), ".."),
    path.resolve(process.cwd(), "../.."),
  ];
  let base = process.cwd();
  for (const c of candidates) {
    if (fs.existsSync(path.join(c, "backend")) && fs.existsSync(path.join(c, "docs"))) {
      base = path.join(c, "backend");
      break;
    }
  }
  const dir = path.join(base, "storage", "brand-auth-letters");
  fs.mkdirSync(dir, { recursive: true });
  return dir;
}

/** 授权书允许的扩展名（授权书常见为图片或 PDF） */
const AUTH_LETTER_EXT = new Set([".jpg", ".jpeg", ".png", ".webp", ".pdf"]);

/**
 * POST /api/platform/library/brands/:id/auth-letter —— 上传品牌授权书
 *
 * 清账依据：C6-0 §三.1 #27（LibraryBrands.vue:253）「无品牌授权书上传端点/列」。
 * 通道：复用既有上传范式（multer 内存存储 + backend/storage 落盘 + /uploads 静态挂载，
 * 与 `product-image.controller.ts` 同构），不引入 OSS/对象存储（凌舟裁定 C6-0-R4）。
 * 落库：178 迁移新增的 auth_letter_url / auth_expired_at / auth_status 三列；
 * 表单字段兼容 `file` 与 `letter` 两个名字（前端实现对上游 TODO 的口径未定，两种都收）。
 */
export const uploadBrandAuthLetter = asyncHandler(async (req: any, res: any) => {
  const id = Number(req.params.id);
  if (!Number.isInteger(id) || id <= 0) {
    res.status(400).json(fail("无效的品牌 ID", "400"));
    return;
  }

  // multer 用 .fields() 时文件落在 req.files（按字段名分组）；两种形态都取，避免字段名口径分歧
  const files = req.files as Record<string, Array<{ originalname?: string; buffer: Buffer }>> | undefined;
  const file = req.file ?? files?.file?.[0] ?? files?.letter?.[0];
  if (!file) {
    res.status(400).json(fail("请选择授权书文件（表单字段名 file 或 letter）", "400"));
    return;
  }
  const ext = path.extname(file.originalname || "").toLowerCase();
  if (!AUTH_LETTER_EXT.has(ext)) {
    res.status(400).json(fail("仅支持 jpg/png/webp/pdf 授权书文件", "400"));
    return;
  }

  const filename = `brand-${id}-${Date.now()}-${Math.round(Math.random() * 100000)}${ext}`;
  fs.writeFileSync(path.join(brandAuthLetterDir(), filename), file.buffer);

  const relativePath = `/uploads/brand-auth-letter/${filename}`;
  const host = req.get("host") || "saas.onepan.cn";
  const proto = req.headers["x-forwarded-proto"] === "https" || req.secure ? "https" : "http";
  const url = `${proto}://${host}${relativePath}`;

  const authExpiredAt =
    typeof req.body?.authExpiredAt === "string" && req.body.authExpiredAt.trim() !== ""
      ? req.body.authExpiredAt.trim()
      : undefined;
  const authStatus =
    typeof req.body?.authStatus === "string" && req.body.authStatus.trim() !== ""
      ? req.body.authStatus.trim()
      : "AUTHORIZED";

  const result = await libraryService.updateBrandAuthLetter(id, {
    authLetterUrl: url,
    authExpiredAt,
    authStatus
  });

  res.json(ok({ ...result, url, path: relativePath }));
});

// ─── API Key 管理 ──────────────────────────────────────────────

/** API Key 列表 */
export async function listApiKeys(req: any, res: any) {
  const result = await libraryService.getApiKeys();
  res.json(ok(result));
}

/** 创建 API Key */
export async function createApiKey(req: any, res: any) {
  const { appName, allowedIps, dailyLimit, remark } = req.body;

  if (!appName) {
    res.status(400).json(fail("缺少必填字段：appName", "400"));
    return;
  }

  const result = await libraryService.createApiKey({
    appName,
    allowedIps,
    dailyLimit: dailyLimit !== undefined ? Number(dailyLimit) : undefined,
    remark,
  });

  res.json(ok(result));
}

/** 更新 API Key */
export async function updateApiKey(req: any, res: any) {
  const id = Number(req.params.id);
  if (!id) {
    res.status(400).json(fail("无效的 API Key ID", "400"));
    return;
  }

  const { dailyLimit, allowedIps, status, remark } = req.body;

  const result = await libraryService.updateApiKey(id, {
    dailyLimit: dailyLimit !== undefined ? Number(dailyLimit) : undefined,
    allowedIps,
    status: status !== undefined ? Number(status) : undefined,
    remark,
  });

  res.json(ok(result));
}

/** 吊销 API Key */
export async function deleteApiKey(req: any, res: any) {
  const id = Number(req.params.id);
  if (!id) {
    res.status(400).json(fail("无效的 API Key ID", "400"));
    return;
  }

  const result = await libraryService.deleteApiKey(id);
  res.json(ok(result));
}

/** API Key 调用统计 */
export async function getApiKeyStats(req: any, res: any) {
  const id = Number(req.params.id);
  if (!id) {
    res.status(400).json(fail("无效的 API Key ID", "400"));
    return;
  }

  const result = await libraryService.getApiKeyStats(id);
  res.json(ok(result));
}

// ─── 商品档案 → 总台商品中心定时同步 ───────────────────────────

/** 手动执行一次商品档案同步 */
export async function runArchiveSync(req: any, res: any) {
  const operatorName = req.user?.realName ?? req.user?.username ?? null;
  const result = await runLibraryArchiveSync({
    triggerType: "MANUAL",
    operatorName,
  });
  res.json(ok(result));
}

/** 查询最近同步运行记录 */
export async function listArchiveSyncRuns(req: any, res: any) {
  const limit = Math.max(1, Math.min(100, Number(req.query?.limit || 20)));
  const rows = await listLibraryArchiveSyncRuns(limit);
  res.json(ok({ records: rows }));
}

/** 查询同步配置与最近一次运行状态 */
export async function getArchiveSyncStatus(_req: any, res: any) {
  const result = await getLibraryArchiveSyncStatus();
  res.json(ok(result));
}
