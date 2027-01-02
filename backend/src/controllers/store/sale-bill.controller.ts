import { z } from "zod";
import { asyncHandler } from "../../middleware/async-handler";
import { ok, fail } from "../../shared/response";
import * as saleBillService from "../../services/store/sale-bill.service";
import * as fulfillmentService from "../../services/store/sale-bill-fulfillment.service";
import * as scanPayService from "../../services/payment/scan-pay.service";
import { storeSaleBillItemSchema } from "../../routes/store-sale-bill.routes";
import { AppError } from "../../shared/app-error";
import type { FulfillmentActor } from "../../shared/sale-fulfillment";

/** 从认证上下文解析履约操作人（tenantId/userId/roles/storeId 均来自 JWT，不采信客户端伪造） */
function getFulfillmentActor(req: any): FulfillmentActor {
  const user = req.user;
  const tenantId = req.tenantId ?? user?.tenantId;
  if (!user || !user.id || !tenantId) throw new AppError("缺少认证或租户上下文", 403);
  return {
    userId: Number(user.id),
    username: user.username ?? null,
    realName: user.realName ?? null,
    roles: Array.isArray(user.roles) ? user.roles.map(String) : [],
    tenantId: String(tenantId),
    storeId: user.storeId != null ? Number(user.storeId) : null,
  };
}

const traceCodeGroupSchema = z.object({
  itemId: z.number().int().positive().optional(),
  skuId: z.number().int().positive(),
  codes: z.array(z.string().trim().min(1)).min(1).max(500),
});

// ── 辅助函数（集中分支逻辑，减少重复分支统计） ──

/** 从查询参数中提取分页参数（默认 page=1, pageSize=20） */
function getPagination(req: any) {
  return {
    page: Number(req.query.page || 1),
    pageSize: Number(req.query.pageSize || 20),
  };
}

/** 从请求中提取操作人信息 */
function getOperator(req: any) {
  return {
    id: req.user!.id ?? 0,
    name: req.user!.username ?? "系统用户",
  };
}

/** 从查询参数中提取字符串（无值返回空串） */
function getQueryString(req: any, key: string): string {
  return String(req.query[key] || "");
}

/** 从查询参数中提取可选字符串（有值返回 string，无值返回 null） */
function getQueryStringOrNull(req: any, key: string): string | null {
  return req.query[key] ? String(req.query[key]) : null;
}

/** 从用户信息中提取 storeId（无值返回 null） */
function getStoreIdFromUser(req: any): number | null {
  return req.user?.storeId ?? null;
}

export const listSaleBills = asyncHandler(async (req, res) => {
  const { page, pageSize } = getPagination(req);
  const result = await saleBillService.listSaleBills({
    page,
    pageSize,
    storeId: getStoreIdFromUser(req),
    keyword: getQueryString(req, "keyword"),
    collectionStatus: getQueryStringOrNull(req, "collectionStatus"),
    tenantId: req.tenantId!
  });
  res.json(ok(result));
});

export const getSaleBillDetail = asyncHandler(async (req, res) => {
  const bill = await saleBillService.getSaleBillDetail(req.params.billNo, req.tenantId!);
  if (!bill) { res.status(404).json(fail("销售单不存在", "404")); return; }
  res.json(ok(bill));
});

export const createSaleBill = asyncHandler(async (req, res) => {
  const body = z.object({
    storeId: z.number().optional(),
    customerId: z.number().nullable().optional(),
    customerName: z.string().optional(),
    customerMobile: z.string().optional(),
    discountAmount: z.number().default(0),
    roundingAmount: z.number().default(0),
    remark: z.string().optional(),
    internalRemark: z.string().optional(),
    operatorId: z.number().nullable().optional(),
    operatorName: z.string().optional(),
    auditorId: z.number().nullable().optional(),
    auditorName: z.string().optional(),
    salesmanId: z.number().nullable().optional(),
    salesmanName: z.string().optional(),
    saleType: z.enum(["CASH", "CREDIT"]).default("CASH"),
    // 到店自提不进入仓库/拣货/配送，创建后直接进入收银台待收款。
    fulfillmentType: z.enum(["DELIVERY", "PICKUP"]).default("DELIVERY"),
    dueDate: z.string().optional(),
    items: z.array(storeSaleBillItemSchema).min(1)
  }).parse(req.body);
  const { id } = getOperator(req);
  const result = await saleBillService.createSaleBill({
    ...body,
    storeId: body.storeId ?? req.user?.storeId ?? 1,
    customerId: body.customerId ?? null,
    userId: id,
    // 收银员/制单人快照：未显式传入时默认当前登录人
    operatorId: body.operatorId ?? id,
    operatorName: body.operatorName ?? (req as any).user?.realName ?? (req as any).user?.username ?? null,
    tenantId: req.tenantId!
  });
  res.json(ok(result));
});

export const createCollectionLink = asyncHandler(async (req, res) => {
  const body = z.object({
    shareChannel: z.enum(["MINIAPP_CARD", "LINK", "IMAGE", "QR_CODE"]).default("LINK"),
    amount: z.number(),
    taxEnabled: z.boolean().default(false),
    taxRate: z.number().min(0).max(1).default(0),
    expireHours: z.number().default(72),
    remark: z.string().optional()
  }).parse(req.body);
  const result = await saleBillService.createCollectionLink({
    billNo: req.params.billNo,
    shareChannel: body.shareChannel,
    amount: body.amount,
    taxEnabled: body.taxEnabled,
    taxRate: body.taxRate,
    expireHours: body.expireHours,
    remark: body.remark,
    userId: getOperator(req).id,
    tenantId: req.tenantId!
  });
  res.json(ok(result));
});

export const offlinePayment = asyncHandler(async (req, res) => {
  const body = z.object({
    amount: z.number(),
    paymentMethod: z.enum(["CASH", "TRANSFER", "OTHER_WECHAT", "ALIPAY", "WECHAT", "BALANCE", "BOX"]),
    remark: z.string().optional()
  }).parse(req.body);
  const { id, name } = getOperator(req);
  const result = await saleBillService.offlinePayment({
    billNo: req.params.billNo, amount: body.amount,
    paymentMethod: body.paymentMethod, remark: body.remark,
    userId: id, username: name,
    tenantId: req.tenantId!
  });
  res.json(ok(result));
});

export const paymentOnSaleBill = asyncHandler(async (req, res) => {
  const body = z.object({
    amount: z.number().positive(),
    paymentMethod: z.enum(["CASH", "TRANSFER", "OTHER_WECHAT", "ALIPAY", "WECHAT", "BALANCE", "BOX"]),
    remark: z.string().optional()
  }).parse(req.body);
  const { id, name } = getOperator(req);
  const result = await saleBillService.paymentOnSaleBill({
    billNo: req.params.billNo, amount: body.amount,
    paymentMethod: body.paymentMethod, remark: body.remark,
    userId: id, username: name,
    tenantId: req.tenantId!
  });
  res.json(ok(result));
});

/** 收银台付款码反扫收款（扫码枪扫顾客付款码） */
export const paySaleBillByCode = asyncHandler(async (req, res) => {
  const body = z.object({
    amount: z.number().positive(),
    authCode: z.string().trim().regex(/^\d{16,24}$/, "付款码应为 16~24 位纯数字"),
  }).parse(req.body);
  const { id, name } = getOperator(req);
  const result = await scanPayService.payByCode({
    billNo: req.params.billNo,
    amount: body.amount,
    authCode: body.authCode,
    deviceIp: req.ip || "127.0.0.1",
    userId: id,
    username: name,
    tenantId: req.tenantId!,
  });
  res.json(ok(result));
});

/** 收银台支付渠道状态（微信/支付宝/收款盒子是否可用） */
export const listPosChannels = asyncHandler(async (req, res) => {
  const result = await scanPayService.getPosChannels(req.tenantId!);
  res.json(ok(result));
});

export const listOverdueBills = asyncHandler(async (req, res) => {
  const { page, pageSize } = getPagination(req);
  const result = await saleBillService.listOverdueBills({
    page,
    pageSize,
    storeId: getStoreIdFromUser(req),
    tenantId: req.tenantId!
  });
  res.json(ok(result));
});

export const checkOverdueBills = asyncHandler(async (req, res) => {
  const result = await saleBillService.checkOverdueBills(getStoreIdFromUser(req), req.tenantId!);
  res.json(ok(result));
});

// ── 销售单统一履约（MS-TOTAL-SALE-FULFILLMENT-FLOW-01）────────────────

/** 履约详情 + 事件轨迹 */
export const getSaleBillFulfillmentDetail = asyncHandler(async (req, res) => {
  const actor = getFulfillmentActor(req);
  const result = await fulfillmentService.getSaleFulfillmentDetail(req.params.billNo, actor);
  res.json(ok(result));
});

/** 按履约状态/门店/配送员查询待办列表 */
export const listSaleBillFulfillmentQueue = asyncHandler(async (req, res) => {
  const actor = getFulfillmentActor(req);
  const q = z.object({
    fulfillmentStatus: z.string().optional(),
    storeId: z.coerce.number().int().positive().optional(),
    deliveryPersonId: z.coerce.number().int().positive().optional(),
    page: z.coerce.number().int().min(1).optional(),
    pageSize: z.coerce.number().int().min(1).max(100).optional(),
  }).parse(req.query);
  const result = await fulfillmentService.listSaleFulfillmentQueue(actor, {
    fulfillmentStatus: q.fulfillmentStatus ?? null,
    storeId: q.storeId ?? null,
    deliveryPersonId: q.deliveryPersonId ?? null,
    page: q.page,
    pageSize: q.pageSize,
  });
  res.json(ok(result));
});

/** 仓库收单/开始拣货 WAREHOUSE_PENDING → PICKING */
export const receiveSaleBillFulfillment = asyncHandler(async (req, res) => {
  const actor = getFulfillmentActor(req);
  const result = await fulfillmentService.receiveSaleBill({ billNo: req.params.billNo, actor });
  res.json(ok(result));
});

/** 拣货完成并录入追溯码 PICKING → DELIVERY_PENDING */
export const completeSaleBillPicking = asyncHandler(async (req, res) => {
  const actor = getFulfillmentActor(req);
  const body = z.object({
    traceCodes: z.array(traceCodeGroupSchema).max(200).optional(),
  }).parse(req.body ?? {});
  const result = await fulfillmentService.completeSaleBillPicking({
    billNo: req.params.billNo,
    actor,
    traceCodes: body.traceCodes,
  });
  res.json(ok(result));
});

/** 配送派单到人 DELIVERY_PENDING → DELIVERY_ASSIGNED */
export const assignSaleBillDelivery = asyncHandler(async (req, res) => {
  const actor = getFulfillmentActor(req);
  const body = z.object({
    deliveryPersonId: z.number().int().positive(),
    deliveryRemark: z.string().max(255).optional(),
  }).parse(req.body);
  const result = await fulfillmentService.assignSaleBillDelivery({
    billNo: req.params.billNo,
    actor,
    deliveryPersonId: body.deliveryPersonId,
    deliveryRemark: body.deliveryRemark,
  });
  res.json(ok(result));
});

/** 配送员接单/开始配送 DELIVERY_ASSIGNED → DELIVERING */
export const startSaleBillDelivery = asyncHandler(async (req, res) => {
  const actor = getFulfillmentActor(req);
  const result = await fulfillmentService.startSaleBillDelivery({ billNo: req.params.billNo, actor });
  res.json(ok(result));
});

/** 配送送达 DELIVERING → COLLECTION_PENDING / COMPLETED */
export const completeSaleBillDelivery = asyncHandler(async (req, res) => {
  const actor = getFulfillmentActor(req);
  const result = await fulfillmentService.completeSaleBillDelivery({ billNo: req.params.billNo, actor });
  res.json(ok(result));
});
