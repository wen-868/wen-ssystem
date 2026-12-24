import { Router } from "express";
import type { RouteConfig } from "../shared/auto-routes";
import { requirePermission } from "../middleware/rbac-auth";
import { requireAssignedDeliveryOrPermission } from "../middleware/sale-fulfillment-auth";
import {
  PERM_SALE_FULFILLMENT_RECEIVE,
  PERM_SALE_FULFILLMENT_PICK,
  PERM_SALE_FULFILLMENT_DISPATCH,
  PERM_SALE_FULFILLMENT_DELIVER,
} from "../shared/sale-permission-codes";
import * as saleBillController from "../controllers/store/sale-bill.controller";
import { idempotentCreate } from "../middleware/request-idempotency";
import { REQUEST_IDEMPOTENCY_ACTIONS } from "../services/idempotency/request-idempotency.service";
export { storeSaleBillItemSchema, normalizeStoreSaleBillItem } from "../schemas/store-sale-bill";

export const storeSaleBillRouter = Router();
export const storePosChannelRouter = Router();

storeSaleBillRouter.get("/", saleBillController.listSaleBills);
// MS-TOTAL-TRANSACTION-IDEMPOTENCY-01：创建销售单支持请求头 X-Idempotency-Key（权限门之后接入，401/403 不占用键）
storeSaleBillRouter.post("/", requirePermission("sale:create"), idempotentCreate(REQUEST_IDEMPOTENCY_ACTIONS.SALE_BILL_CREATE), saleBillController.createSaleBill);
storeSaleBillRouter.get("/overdue", saleBillController.listOverdueBills);
storeSaleBillRouter.get("/overdue/check", saleBillController.checkOverdueBills);
// MS-TOTAL-SALE-FULFILLMENT-FLOW-01：销售单统一履约（路由顺序：静态 /fulfillment/queue 在 /:billNo 之前）。
// MS-TOTAL-SALE-FULFILLMENT-RBAC-WIRING-01：5 个履约写端点补齐路由级授权门（权限码与种子见
// shared/sale-permission-codes.ts 与 docs/migrations/216_sale_fulfillment_rbac_codes.sql）：
//   · receive / picking-complete → 仓库/拣货权限码（requirePermission 中间件），覆盖 WAREHOUSE_STAFF / STORE_MANAGER / STORE_ADMIN / STORE_OPERATOR 与租户级 *；
//   · assign-delivery → 调度权限码（requirePermission 中间件），覆盖 STORE_MANAGER / STORE_ADMIN 与租户级 *；
//   · start-delivery / complete-delivery → requireAssignedDeliveryOrPermission(配送码)：具备调度权限者放行，否则按认证上下文做
//     "被指派配送员本人 + 同租户 + 同门店"失败关闭身份绑定（guard 识别为 identity-binding 形态）。
// 服务层仍保留角色矩阵、租户/门店隔离与配送员本人校验，作为纵深防御。
storeSaleBillRouter.get("/fulfillment/queue", saleBillController.listSaleBillFulfillmentQueue);
storeSaleBillRouter.get("/:billNo/fulfillment", saleBillController.getSaleBillFulfillmentDetail);
storeSaleBillRouter.post("/:billNo/fulfillment/receive", requirePermission(PERM_SALE_FULFILLMENT_RECEIVE), saleBillController.receiveSaleBillFulfillment);
storeSaleBillRouter.post("/:billNo/fulfillment/picking-complete", requirePermission(PERM_SALE_FULFILLMENT_PICK), saleBillController.completeSaleBillPicking);
storeSaleBillRouter.post("/:billNo/fulfillment/assign-delivery", requirePermission(PERM_SALE_FULFILLMENT_DISPATCH), saleBillController.assignSaleBillDelivery);
storeSaleBillRouter.post("/:billNo/fulfillment/start-delivery", requireAssignedDeliveryOrPermission(PERM_SALE_FULFILLMENT_DELIVER), saleBillController.startSaleBillDelivery);
storeSaleBillRouter.post("/:billNo/fulfillment/complete-delivery", requireAssignedDeliveryOrPermission(PERM_SALE_FULFILLMENT_DELIVER), saleBillController.completeSaleBillDelivery);
storeSaleBillRouter.get("/:billNo", saleBillController.getSaleBillDetail);
storeSaleBillRouter.post("/:billNo/collection-link", saleBillController.createCollectionLink);
// S3-233（B 类收编第一批 · 销售域）：线下收款挂 `sale:create`（收款族按"页面角色含收银员 ⇒ 用覆盖收银员的码"）。
// 依据门 = permission-gates.ts 的 `sale-bill-offline-pay`（销售单详情页「线下收款」按钮，:163）。
// 同族先例：`POST /:billNo/pay-by-code`（:24，付款码收款）与 `POST /`（创建销售单）均为 `sale:create`。
storeSaleBillRouter.post("/:billNo/offline-payment", requirePermission("sale:create"), saleBillController.offlinePayment);
storeSaleBillRouter.post("/:billNo/payment", saleBillController.paymentOnSaleBill);
// S3-224（第 43 项 B2 批 6 · 销售域接线）：付款码收款挂 `sale:create`。
// 使用者 = admin-web `pos/CashierView.vue:1628`（页面 `router/index.ts:259` 角色含 **STORE_OPERATOR**）
// ⇒ 生产持有里只有 `sale:create` 覆盖收银员（`finance:payment` 不含收银员，`sale:edit/void` 亦不含）。
// ⚠️ 同文件 `POST /:billNo/payment` 被 G0 `NOT_IN_G0` 锁定（READONLY 仍 200）⇒ 本批不接；
// `/:billNo/collection-link`、`/:billNo/offline-payment` 有 app-mobile 写调用点（孤岛页 / 经首页快捷入口
// 无条件可达的 `pages/orders/orders.vue` → `pages-sub/order/sales/sale-detail.vue:172`）⇒ 使用者集合不可枚举（B 类）。
storeSaleBillRouter.post("/:billNo/pay-by-code", requirePermission("sale:create"), saleBillController.paySaleBillByCode);
storePosChannelRouter.get("/channels", saleBillController.listPosChannels);

// S3-195：原以**根前缀** `"/api/store"` 注册 ⇒ 整段 `/api/store/**` 先套认证 + CSRF。现按「只声明自己
//   拥有的路径段」拆成 `/api/store/sale-bills` 与 `/api/store/payment`，对外 URL 逐字不变
//   （`/overdue`、`/overdue/check` 两行仍排在 `/:billNo` 之前，顺序语义不变）。
export const routeConfigs: RouteConfig[] = [
  { prefix: "/api/store/sale-bills", router: storeSaleBillRouter, auth: "requireAuthWithTenant" },
  { prefix: "/api/store/payment", router: storePosChannelRouter, auth: "requireAuthWithTenant" },
];
