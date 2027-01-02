import { attachUnitChainsToItems, getSkuUnitContext, loadSkuUnitContexts, resolveSkuLine } from "../../shared/unit-calc";
import { queryWithTenant, queryOneWithTenant, transaction, pool } from "../../shared/db";
import { makeBizNo, makeToken } from "../../shared/id";
import { computeSellingPrice, getPriceType, type CustomerType } from "../../shared/fulfillment";
import { updateTraceCodesBySkuList, verifyTraceCode } from "../../shared/trace-code";
// S3-78：切到「落库 + 推送」入口（原来是只落库的重复写入器；无推送凭据时推送分支自动降级为 no-op）
import { sendNotificationWithPush } from "../admin/notification-sender.service";
// TOTAL-ORDER-PROGRESS-02：订单进度事件底座——与业务状态变更同事务写事件（契约 §8.1）
import { appendOrderProgressEvent, saleBillEvent } from "../../shared/order-progress-events";
import { AppError } from "../../shared/app-error";
import logger from "../../shared/logger";
// MS-TOTAL-TRANSACTION-IDEMPOTENCY-01：处于请求幂等的环境事务时，外部推送/通知回写推迟到事务提交成功后
import { registerAfterAmbientCommit } from "../../shared/tx-context";
import type { ResultSetHeader, RowDataPacket } from "mysql2";
import {
  queueWarehouseNotificationOnConn,
  markSaleBillTraceCodesSoldOnConn,
  fulfillmentStageForPaymentEvent,
} from "./sale-bill-fulfillment.service";
import { dispatchSaleNotifications, type SaleNotificationTask } from "./sale-bill-notify.service";

// ─── 类型定义 ─────────────────────────────────────────────────

/** 销售单列表行 */
interface SaleBillRow {
  billNo: string;
  storeId: number;
  customerId: number;
  customerName: string;
  customerType: string;
  saleType: string;
  businessStatus: string;
  collectionStatus: string;
  receivableAmount: number;
  receivedAmount: number;
  unreceivedAmount: number;
  dueDate: Date | string | null;
  createdAt: Date | string;
}

/** 总数行 */
interface CountRow {
  total: number;
}

/** 销售单行（事务查询用） */
interface SaleBillConnRow extends RowDataPacket {
  bill_no: string;
  store_id: number;
  received_amount: number;
  receivable_amount: number;
  unreceived_amount?: number;
  collection_status: string;
  storeId?: number;
  fulfillment_status?: string | null;
}

/** 库存台账行（事务查询用） */
interface LedgerConnRow extends RowDataPacket {
  id: number;
}

/** 销售单项行（事务查询用） */
interface SaleBillItemConnRow extends RowDataPacket {
  skuId: number;
  sku_id?: number;
  quantity: number;
  total_bottle_qty?: number;
  totalBottleQty?: number;
}

/** 库存余额行（事务查询用） */
interface InventoryBalanceConnRow extends RowDataPacket {
  physicalQty: number;
  availableQty: number;
  physical_qty?: number;
  available_qty?: number;
}

/** 销售单详情行 */
interface SaleBillDetailRow {
  billNo: string;
  storeId: number;
  customerId: number;
  customerName: string;
  customerType: string;
  saleType: string;
  businessStatus: string;
  collectionStatus: string;
  goodsAmount: number;
  discountAmount: number;
  roundingAmount: number;
  receivableAmount: number;
  receivedAmount: number;
  unreceivedAmount: number;
  dueDate: Date | string | null;
  remark: string;
  createdAt: Date | string;
  operatorId: number;
  operatorName: string | null;
  auditorId: number | null;
  auditorName: string | null;
  salesmanId: number | null;
  salesmanName: string | null;
  fulfillmentStatus?: string | null;
  warehouseReceivedAt?: Date | string | null;
  pickingCompletedAt?: Date | string | null;
  deliveryAssignedAt?: Date | string | null;
  deliveryStartedAt?: Date | string | null;
  deliveredAt?: Date | string | null;
  warehouseOperatorId?: number | null;
  pickerOperatorId?: number | null;
  dispatcherId?: number | null;
  deliveryPersonId?: number | null;
  deliveryPersonName?: string | null;
  deliveryPersonPhone?: string | null;
  deliveryRemark?: string | null;
}

/** 销售单项行 */
interface SaleBillItemRow {
  skuId: number;
  skuName: string;
  boxQty: number;
  bottleQty: number;
  totalBottleQty: number;
  unitPrice: number;
  subtotalAmount: number;
  inputUnit?: string | null;
  inputQty?: number | string | null;
  factorSnapshot?: number | string | null;
  mainUnit?: string | null;
  mainFactor?: number | string | null;
  baseQty?: number | string | null;
}

/** 会员行 */
interface MemberRow {
  id: number;
  name: string;
  mobile: string;
  customer_type: string;
}

/** 商品价格行 */
interface ProductPriceRow {
  sku_name: string;
  volume?: string | null;
  packaging?: string | null;
  base_unit?: string | null;
  barcode?: string | null;
  retail_price: number;
  wholesale_price: number;
  store_price: number;
}

/** 未收金额行 */
interface UnreceivedRow {
  bill_no: string;
  unreceived_amount: number;
}

/** 逾期账单行 */
interface OverdueBillRow {
  billNo: string;
  storeId: number;
  customerId: number;
  customerName: string;
  customerMobile: string;
  saleType: string;
  dueDate: Date | string;
  collectionStatus: string;
  receivableAmount: number;
  receivedAmount: number;
  unreceivedAmount: number;
  createdAt: Date | string;
  overdueDays: number;
}

/** 分享链接行 */
interface CollectionLinkRow {
  link_no: string;
  source_no: string;
  status: string;
  amount: number;
  paid_amount: number;
}

/** 链接渠道统计行 */
interface LinkChannelRow {
  channel: string;
  cnt: number;
}

/** 金额统计行 */
interface AmountRow {
  amount: number;
}

/** 计数行 */
interface CntRow {
  cnt: number;
}

export async function listSaleBills(params: {
  page: number; pageSize: number; storeId: number | null;
  keyword: string; collectionStatus: string | null; tenantId: string;
}) {
  const { page, pageSize, storeId, keyword, collectionStatus, tenantId } = params;
  const offset = (page - 1) * pageSize;
  const kw = `%${keyword}%`;
  const records = await queryWithTenant<SaleBillRow>(
    `SELECT bill_no AS billNo, store_id AS storeId, customer_id AS customerId, customer_name AS customerName,
            customer_type AS customerType, sale_type AS saleType, business_status AS businessStatus, 
            collection_status AS collectionStatus, receivable_amount AS receivableAmount, 
            received_amount AS receivedAmount, unreceived_amount AS unreceivedAmount,
            due_date AS dueDate, created_at AS createdAt
     FROM t_sale_bill
     WHERE tenant_id = ?
       AND (? IS NULL OR store_id = ?)
       AND (? IS NULL OR collection_status = ?)
       AND (bill_no LIKE ? OR customer_name LIKE ? OR customer_mobile LIKE ?)
     ORDER BY id DESC
     LIMIT ? OFFSET ?`,
    [tenantId, storeId, storeId, collectionStatus, collectionStatus, kw, kw, kw, pageSize, offset],
    tenantId
  );
  const total = await queryOneWithTenant<CountRow>(
    `SELECT COUNT(*) AS total FROM t_sale_bill
     WHERE tenant_id = ?
       AND (? IS NULL OR store_id = ?)
       AND (? IS NULL OR collection_status = ?)
       AND (bill_no LIKE ? OR customer_name LIKE ? OR customer_mobile LIKE ?)`,
    [tenantId, storeId, storeId, collectionStatus, collectionStatus, kw, kw, kw],
    tenantId
  );
  return { total: total?.total ?? 0, page, pageSize, records };
}

export async function getSaleBillDetail(billNo: string, tenantId: string) {
  const bill = await queryOneWithTenant<SaleBillDetailRow>(
    `SELECT bill_no AS billNo, store_id AS storeId, customer_id AS customerId, customer_name AS customerName,
            customer_type AS customerType, sale_type AS saleType, business_status AS businessStatus, 
            collection_status AS collectionStatus, goods_amount AS goodsAmount, discount_amount AS discountAmount,
            rounding_amount AS roundingAmount, receivable_amount AS receivableAmount, 
            received_amount AS receivedAmount, unreceived_amount AS unreceivedAmount,
            due_date AS dueDate, remark, created_at AS createdAt,
            operator_id AS operatorId, operator_name AS operatorName,
            auditor_id AS auditorId, auditor_name AS auditorName,
            salesman_id AS salesmanId, salesman_name AS salesmanName,
            fulfillment_status AS fulfillmentStatus, warehouse_received_at AS warehouseReceivedAt,
            picking_completed_at AS pickingCompletedAt, delivery_assigned_at AS deliveryAssignedAt,
            delivery_started_at AS deliveryStartedAt, delivered_at AS deliveredAt,
            warehouse_operator_id AS warehouseOperatorId, picker_operator_id AS pickerOperatorId,
            dispatcher_id AS dispatcherId, delivery_person_id AS deliveryPersonId,
            delivery_person_name AS deliveryPersonName, delivery_person_phone AS deliveryPersonPhone,
            delivery_remark AS deliveryRemark
     FROM t_sale_bill WHERE bill_no = ? AND tenant_id = ?`,
    [billNo, tenantId],
    tenantId
  );
  if (!bill) return null;
  const rawItems = await queryWithTenant<SaleBillItemRow>(
    `SELECT sku_id AS skuId, sku_name AS skuName, sku_spec AS skuSpec, unit, barcode,
            box_qty AS boxQty, bottle_qty AS bottleQty, total_bottle_qty AS totalBottleQty,
            unit_price AS unitPrice, subtotal_amount AS subtotalAmount,
            input_unit AS inputUnit, input_qty AS inputQty, factor_snapshot AS factorSnapshot,
            main_unit AS mainUnit, main_factor AS mainFactor, base_qty AS baseQty,
            item_remark AS remark, item_discount AS itemDiscount, trace_codes AS traceCodes
     FROM t_sale_bill_item WHERE bill_no = ?`,
    [billNo],
    tenantId
  );
  const items = await attachUnitChainsToItems(rawItems as any[], tenantId);
  return { ...bill, items };
}

export async function createSaleBill(params: {
  storeId: number; customerId: number | null; customerName?: string;
  customerMobile?: string; discountAmount: number; roundingAmount: number;
  remark?: string; internalRemark?: string; saleType: "CASH" | "CREDIT";
  fulfillmentType?: "DELIVERY" | "PICKUP";
  dueDate?: string; items: Array<{
    skuId: number; boxQty: number; bottleQty: number;
    totalBottleQty: number; unitPrice?: number; priceType?: string;
    inputUnit?: string; inputQty?: number;
    mainUnit?: string; mainFactor?: number;
    spec?: string; unit?: string; barcode?: string;
    remark?: string; discount?: number; traceCodes?: string[];
  }>;
  userId: number; tenantId: string;
  operatorId?: number | null; operatorName?: string;
  auditorId?: number | null; auditorName?: string;
  salesmanId?: number | null; salesmanName?: string;
}) {
  const { tenantId, userId, storeId, customerId, customerName, customerMobile,
    discountAmount, roundingAmount, remark, internalRemark, saleType, dueDate, items,
    operatorId, operatorName, auditorId, auditorName, salesmanId, salesmanName } = params;
  const isPickup = params.fulfillmentType === "PICKUP";
  const initialFulfillmentStage = isPickup ? "COLLECTION_PENDING" : "WAREHOUSE_PENDING";
  // 服务端按数据库完整单位链独立重算数量与金额，前端因子/快照仅作展示参考
  const unitContexts = await loadSkuUnitContexts(items.map((it) => it.skuId), tenantId);
  const out = await transaction(async (conn) => {
    const billNo = makeBizNo("XS");
    const member = customerId
      ? await queryOneWithTenant<MemberRow>("SELECT id, name, mobile, customer_type FROM t_member WHERE id = ? AND tenant_id = ?", [customerId, tenantId], tenantId)
      : null;
    let goodsAmount = 0;
    const itemSnapshots: Array<{
      skuId: number; skuName: string; boxQty: number; bottleQty: number;
      totalBottleQty: number; unitPrice: number; priceType: string;
      subtotalAmount: number; skuSpec?: string | null; unit?: string | null;
      mainUnit?: string; mainFactor?: number;
      inputUnit?: string; inputQty?: number; factorSnapshot?: number; baseQty?: number;
      units?: Array<{ name: string; baseFactor: number; isBase: boolean; isMain: boolean }>;
      barcode?: string | null; itemRemark?: string | null; itemDiscount?: number;
      traceCodes?: string[];
    }> = [];
    for (const item of items) {
      // 同 SKU 多行独立开单：显式 unitPrice=0 为赠送价（合法），负数/非有限值必须拒绝
      if (item.unitPrice !== undefined && (!Number.isFinite(item.unitPrice) || item.unitPrice < 0)) {
        throw new AppError("单价不能为负数", 400);
      }
      const price = await queryOneWithTenant<ProductPriceRow>(
        `SELECT s.sku_name, s.volume, s.packaging, s.base_unit, s.barcode,
                pp.retail_price, pp.wholesale_price, pp.store_price
         FROM t_product_sku s JOIN t_product_price pp ON pp.sku_id = s.id AND pp.tenant_id = s.tenant_id
         WHERE s.id = ? AND s.tenant_id = ?`,
        [item.skuId, tenantId],
        tenantId
      );
      // S3-181：客户传入的 skuId 在本租户查不到（无商品或无可售价格）属**入参错误**，
      // 原先抛裸 Error（无 statusCode）⇒ 落进全局"未知错误"分支 ⇒ 500。改为 400。
      if (!price) throw new AppError(`SKU不存在：${item.skuId}`, 400);
      const customerType = member?.customer_type ?? "RETAIL";
      const computedPrice = item.unitPrice ?? computeSellingPrice(customerType as CustomerType, price.wholesale_price, price.store_price, price.retail_price);
      const unitCtx = getSkuUnitContext(unitContexts, item.skuId);
      const resolved = resolveSkuLine(unitCtx, item, computedPrice);
      const subtotal = resolved.amount;
      goodsAmount += subtotal;
      // 规格快照：净含量 + 包装（如 "500ml 瓶装"），前端传入优先
      const spec = item.spec || [price.volume, price.packaging].filter(Boolean).join(" ") || null;
      itemSnapshots.push({
        ...item,
        skuName: price.sku_name,
        boxQty: 0,
        bottleQty: resolved.baseQty,
        totalBottleQty: resolved.baseQty,
        unitPrice: computedPrice,
        subtotalAmount: subtotal,
        priceType: item.priceType ?? getPriceType(customerType as CustomerType),
        skuSpec: spec,
        unit: resolved.mainUnit,
        mainUnit: resolved.mainUnit,
        mainFactor: resolved.mainFactor,
        inputUnit: resolved.inputUnit,
        inputQty: resolved.inputQty,
        factorSnapshot: resolved.inputFactor,
        baseQty: resolved.baseQty,
        units: unitCtx.units.map((u) => ({ name: u.name, baseFactor: u.baseFactor, isBase: !!u.isBase, isMain: !!u.isMain })),
        barcode: item.barcode || price.barcode || null,
        itemRemark: item.remark || null,
        itemDiscount: item.discount ?? 0,
      });
    }
    const receivableAmount = Math.max(0, goodsAmount - discountAmount - roundingAmount);
    const billInsertRaw: unknown = await conn.execute<ResultSetHeader>(
      `INSERT INTO t_sale_bill (bill_no, store_id, customer_id, customer_name, customer_mobile, customer_type,
                              sale_type, business_status, collection_status, goods_amount, discount_amount, rounding_amount,
                              receivable_amount, received_amount, unreceived_amount, due_date, operator_id, operator_name,
                              auditor_id, auditor_name, salesman_id, salesman_name, remark, internal_remark, tenant_id,
                              fulfillment_status)
       VALUES (?, ?, ?, ?, ?, ?, ?, 'CREATED', 'UNPAID', ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        billNo, storeId, customerId ?? null, member?.name ?? customerName ?? null, member?.mobile ?? customerMobile ?? null,
        member?.customer_type ?? "RETAIL", saleType, goodsAmount, discountAmount, roundingAmount, receivableAmount, receivableAmount,
        saleType === "CREDIT" ? dueDate ?? null : null, operatorId ?? userId, operatorName ?? null,
        auditorId ?? null, auditorName ?? null, salesmanId ?? null, salesmanName ?? null,
        remark ?? null, internalRemark ?? null, tenantId, initialFulfillmentStage
      ]
    );
    const billInsert = (Array.isArray(billInsertRaw) ? billInsertRaw[0] : billInsertRaw) as ResultSetHeader | undefined;
    const billId = Number(billInsert?.insertId ?? 0);
    for (const item of itemSnapshots) {
      await conn.execute(
        `INSERT INTO t_sale_bill_item (bill_no, sku_id, sku_name, sku_spec, unit, barcode,
                box_qty, bottle_qty, total_bottle_qty, unit_price, price_type, subtotal_amount,
                item_remark, item_discount, trace_codes,
                input_unit, input_qty, factor_snapshot, main_unit, main_factor, base_qty, tenant_id)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        [billNo, item.skuId, item.skuName, item.skuSpec ?? null, item.unit ?? "瓶", item.barcode ?? null,
         item.boxQty, item.bottleQty, item.totalBottleQty, item.unitPrice, item.priceType, item.subtotalAmount,
         item.itemRemark ?? null, item.itemDiscount ?? 0,
         item.traceCodes && item.traceCodes.length > 0 ? JSON.stringify(item.traceCodes) : null,
         item.inputUnit ?? item.unit ?? null,
         item.inputQty ?? item.bottleQty ?? 0,
         item.factorSnapshot ?? 1,
         item.mainUnit ?? item.unit ?? null,
         item.mainFactor ?? 1,
         item.baseQty ?? item.totalBottleQty ?? 0,
         tenantId]
      );
    }

    // R9-2: 出库自动更新追溯码
    const skuIds = [...new Set(itemSnapshots.map(it => it.skuId))];
    if (skuIds.length > 0) {
      await updateTraceCodesBySkuList(conn, tenantId, billNo, skuIds);
    }

    // 用户录入的追溯码：校验存在且未出库，标记 SOLD 并绑定销售单
    const userTraceCodes = [
      ...new Set(itemSnapshots.flatMap((it) => it.traceCodes ?? []).filter(Boolean)),
    ];
    if (userTraceCodes.length > 0) {
      for (const code of userTraceCodes) {
        const verify = await verifyTraceCode(conn, tenantId, code);
        if (!verify.valid) {
          // S3-181：客户传入的追溯码不可用同属入参错误 ⇒ 400（原先裸 Error ⇒ 500）
          throw new AppError(`追溯码「${code}」${verify.message}`, 400);
        }
        await conn.execute(
          `UPDATE t_trace_code
           SET current_status = 'SOLD', current_location = ?, sale_bill_no = ?,
               sale_bill_occupied_at = COALESCE(sale_bill_occupied_at, NOW()),
               version = version + 1, updated_at = NOW()
           WHERE trace_code = ? AND tenant_id = ?`,
          [billNo, billNo, code, tenantId],
        );
        await conn.execute(
          `INSERT INTO t_trace_event_log (trace_code, event_type, from_status, to_status,
             operator_type, location, remark, tenant_id)
           VALUES (?, 'SOLD', NULL, 'SOLD', 'SYSTEM', ?, ?, ?)`,
          [code, billNo, `销售单出库: ${billNo}`, tenantId],
        );
      }
    }

    // TOTAL-ORDER-PROGRESS-02：开单事件（同事务，契约 §8.1；upstream=单号本身，重试同键 ⇒ 幂等）
    await appendOrderProgressEvent(conn, saleBillEvent({
      tenantId, storeId, billNo,
      businessStage: "CREATED",
      businessStatus: "CREATED",
      actorType: userId ? "user" : "system",
      actorId: userId ?? operatorId ?? "sale-bill-create",
      upstreamBizKey: billNo,
      at: new Date(),
    }));

    // MS-TOTAL-SALE-FULFILLMENT-FLOW-01：开单自动进入 WAREHOUSE_PENDING，生成仓库站内通知（同事务幂等），
    // 并写履约阶段事件（同事务）。外部推送在事务提交后执行，失败不回滚销售单。
    // 到店自提无需仓库收单、拣货与配送：不生成仓库通知，直接进入收银台待收款；
    // 收银台完成收款时 offlinePayment 会结清销售单、扣减库存并置 COMPLETED。
    const tasks: SaleNotificationTask[] = isPickup
      ? []
      : await queueWarehouseNotificationOnConn(conn, {
          tenantId,
          billId,
          billNo,
          storeId,
          operatorId: operatorId ?? userId,
          receivableAmount,
        });
    await appendOrderProgressEvent(conn, saleBillEvent({
      tenantId, storeId, billNo,
      businessStage: initialFulfillmentStage,
      businessStatus: "CREATED",
      actorType: userId ? "user" : "system",
      actorId: userId ?? operatorId ?? "sale-bill-create",
      upstreamBizKey: `${billNo}:${initialFulfillmentStage}`,
      statusReason: isPickup ? "销售单到店自提，直接进入收银台收款" : "销售单创建后自动进入待仓库收单",
      at: new Date(),
    }));

    // 销售单创建通知（真实数据源，供工作台消息中心展示）
    try {
      await sendNotificationWithPush({
        recipientId: userId,
        recipientType: "ADMIN",
        title: "销售单已创建",
        content: `销售单 ${billNo} 创建成功，客户：${member?.name ?? customerName ?? "散客"}，应收 ¥${receivableAmount.toFixed(2)}`,
        type: "ORDER",
        relatedType: "sale_bill",
        tenantId,
      });
    } catch (e) {
      logger.warn(`[sale-bill] 创建通知失败: ${(e as Error).message}`);
    }

    return {
      result: {
        billNo, storeId, billId, businessStatus: "CREATED", collectionStatus: "UNPAID",
        fulfillmentStatus: initialFulfillmentStage, receivableAmount, receivedAmount: 0, unreceivedAmount: receivableAmount,
        items: itemSnapshots,
        notifications: tasks.map((t) => ({ stage: t.stage, recipientId: t.recipientId, notificationId: t.id })),
      },
      tasks,
    };
  });
  // MS-TOTAL-TRANSACTION-IDEMPOTENCY-01：环境事务内（幂等中间件包裹）不在此处同步推送——
  // 注册为"提交后副作用"，由外层事务提交成功后执行（回滚则不执行），避免"已推送但单据回滚"的窗口；
  // 非环境事务（既有直接调用路径）行为不变：仍在此处 await。
  const deferredToCommit = registerAfterAmbientCommit(() => {
    void dispatchSaleNotifications(out.tasks).catch((e) =>
      logger.warn(`[sale-bill] 提交后通知推送失败: ${e instanceof Error ? e.message : String(e)}`)
    );
  });
  if (!deferredToCommit) {
    await dispatchSaleNotifications(out.tasks);
  }
  return out.result;
}

export async function createCollectionLink(params: {
  billNo: string; shareChannel: string; amount: number;
  taxEnabled: boolean; taxRate: number; expireHours: number;
  remark?: string; userId: number; tenantId: string;
}) {
  const { billNo, shareChannel, amount, taxEnabled, taxRate, expireHours, remark, userId, tenantId } = params;
  const bill = await queryOneWithTenant<UnreceivedRow>("SELECT bill_no, unreceived_amount FROM t_sale_bill WHERE bill_no = ? AND tenant_id = ?", [billNo, tenantId], tenantId);
  // S3-184（收口总清单第 45 项）：写路径裸 throw（无 statusCode）⇒ 500。缺资源 ⇒ 404；入参非法 ⇒ 400。
  if (!bill) throw new AppError("销售单不存在", 404);
  if (amount <= 0 || amount > Number(bill.unreceived_amount)) throw new AppError("收款金额必须大于0且不能超过未收金额", 400);
  const linkNo = makeBizNo("SK");
  const token = makeToken();
  const taxAmount = taxEnabled ? Number((amount * taxRate).toFixed(2)) : 0;
  await queryWithTenant(
    `INSERT INTO t_collection_link (link_no, source_type, source_no, amount, paid_amount, status, share_channel, share_user_id, expire_at, token, tax_enabled, tax_rate, tax_amount, tenant_id)
     VALUES (?, 'SALE_BILL', ?, ?, 0, 'PENDING', ?, ?, DATE_ADD(NOW(), INTERVAL ? HOUR), ?, ?, ?, ?, ?)`,
    [linkNo, billNo, amount, shareChannel, userId, expireHours, token, taxEnabled ? 1 : 0, taxRate, taxAmount, tenantId],
    tenantId
  );
  await queryWithTenant(
    `UPDATE t_sale_bill SET collection_status = 'SHARED', share_collection_count = share_collection_count + 1, last_share_time = NOW(), locked_amount_flag = 1 WHERE bill_no = ? AND tenant_id = ?`,
    [billNo, tenantId],
    tenantId
  );
  return { linkNo, sourceType: "SALE_BILL", sourceNo: billNo, amount, taxEnabled, taxRate, taxAmount, paidAmount: 0, status: "PENDING", shareUrl: `/share/collections/${token}`, token };
}

export async function offlinePayment(params: {
  billNo: string; amount: number; paymentMethod: string;
  remark?: string; transactionId?: string; authCode?: string;
  userId: number; username: string; tenantId: string;
}) {
  const { billNo, amount, paymentMethod, remark, transactionId, authCode, userId, username, tenantId } = params;
  // 系统设置「允许负库存销售」：开启时出库允许扣成负数；关闭时库存不足才拦截（默认关闭）
  const stockSetting = await queryOneWithTenant<{ configValue?: string | number | null }>(
    "SELECT config_value AS configValue FROM t_sys_config WHERE config_key = 'allow_negative_stock_sale' AND tenant_id = ? LIMIT 1",
    [tenantId],
    tenantId
  ).catch(() => null);
  const stockSettingValue = String(stockSetting?.configValue ?? '').trim().toLowerCase();
  const allowNegativeStockSale = stockSettingValue === '1' || stockSettingValue === 'true';
  return transaction(async (conn) => {
    const [rows] = await conn.query<SaleBillConnRow[]>(
      "SELECT bill_no, store_id, received_amount, receivable_amount, collection_status, fulfillment_status FROM t_sale_bill WHERE bill_no = ? AND tenant_id = ? FOR UPDATE",
      [billNo, tenantId]
    );
    const bill = rows[0];
    if (!bill) throw new AppError("销售单不存在", 404);
    const existingDeductRows = await conn.query<LedgerConnRow[]>(
      "SELECT id FROM t_inventory_ledger WHERE biz_type = 'SALE_OUT' AND biz_no = ? AND tenant_id = ? LIMIT 1",
      [billNo, tenantId]
    );
    const alreadyDeducted = existingDeductRows[0].length > 0;
    const received = Number(bill.received_amount) + amount;
    const receivable = Number(bill.receivable_amount);
    if (amount <= 0 || amount > Math.max(receivable - Number(bill.received_amount), 0)) throw new AppError("收款金额不合法", 400);
    const status = received >= receivable ? "PAID" : "PARTIAL";
    // 先送达后收款：已送达待收款（COLLECTION_PENDING）且本次全额付清 ⇒ 履约与业务状态同时收口 COMPLETED；
    // 未送达（履约仍在更早阶段）时只记收款，不置 business_status=COMPLETED。
    const completesFulfillment = status === "PAID" && bill.fulfillment_status === "COLLECTION_PENDING";
    await conn.execute(
      `UPDATE t_sale_bill SET received_amount = ?, unreceived_amount = GREATEST(receivable_amount - ?, 0), collection_status = ?, last_payment_time = NOW()
        ${completesFulfillment ? ", fulfillment_status = 'COMPLETED', business_status = 'COMPLETED'" : ""}
        WHERE bill_no = ? AND tenant_id = ?`,
      [received, received, status, billNo, tenantId]
    );
    const payNo = makeBizNo("ZF");
    await conn.execute(
      `INSERT INTO t_payment_order (pay_no, source_type, source_no, channel, amount, status, paid_at, transaction_id, auth_code, tenant_id) VALUES (?, 'SALE_BILL', ?, ?, ?, 'SUCCESS', NOW(), ?, ?, ?)`,
      [payNo, billNo, paymentMethod, amount, transactionId || "", authCode || "", tenantId]
    );
    // TOTAL-ORDER-PROGRESS-02：收款事件（同事务）。upstream 优先取渠道交易号（稳定上游业务号），
    // 无渠道号时退化为本次收款流水号；结清 ⇒ COMPLETED 终态，部分收款 ⇒ 仍为 CREATED（业务状态携 PARTIAL 真值）。
    await appendOrderProgressEvent(conn, saleBillEvent({
      tenantId, storeId: Number(bill.store_id ?? bill.storeId), billNo,
      businessStage: fulfillmentStageForPaymentEvent(bill.fulfillment_status, status === "PAID"),
      businessStatus: status === "PAID" ? "PAID" : status,
      actorType: userId ? "user" : "system",
      actorId: userId ?? "offline-payment",
      upstreamBizKey: transactionId || payNo,
      statusReason: completesFulfillment
        ? "销售单收款已结清且履约完成"
        : (status === "PAID" ? "线下收款已结清" : "线下收款部分入账"),
      at: new Date(),
    }));
    if (!alreadyDeducted) {
      // 同 SKU 多行：按 SKU 汇总数量，每 SKU 只扣一次、只写一条 SALE_OUT 流水（幂等键仍为 SALE_OUT:{billNo}:{skuId}）。
      const [items] = await conn.query<SaleBillItemConnRow[]>(
        `SELECT sku_id AS skuId, SUM(total_bottle_qty) AS quantity
         FROM t_sale_bill_item
         WHERE bill_no = ? AND tenant_id = ?
         GROUP BY sku_id
         ORDER BY sku_id`,
        [billNo, tenantId]
      );
      // 兜底再按 SKU 合并（mock/异常返回多行时同样只扣一次、不撞幂等键）
      const qtyBySku = new Map<number, number>();
      for (const item of items) {
        const skuId = Number(item.skuId ?? item.sku_id);
        const qty = Number(item.quantity ?? item.total_bottle_qty ?? item.totalBottleQty ?? 0);
        if (!Number.isFinite(skuId) || !Number.isFinite(qty) || qty <= 0) continue;
        qtyBySku.set(skuId, (qtyBySku.get(skuId) ?? 0) + qty);
      }
      for (const [skuId, quantity] of qtyBySku) {
        const [inventoryRows] = await conn.query<InventoryBalanceConnRow[]>(
          `SELECT physical_qty AS physicalQty, available_qty AS availableQty FROM t_inventory_balance WHERE store_id = ? AND sku_id = ? AND stock_type = 'OFFLINE' AND tenant_id = ? FOR UPDATE`,
          [bill.store_id, skuId, tenantId]
        );
        const inventory = inventoryRows[0];
        const beforeQty = Number(inventory?.availableQty ?? 0);
        // 当前库存状态不允许本次出库 ⇒ 409（与"入参非法"区分：金额/单号都对，是货物状态冲突）
        // 未允许负库存销售且库存不足才拦截 ⇒ 409（允许负库存时按真实库存扣减到负数）
        if (!allowNegativeStockSale && beforeQty < quantity) throw new AppError("库存不足，无法完成收款出库", 409);
        const afterQty = beforeQty - quantity;
        await conn.execute(
          `UPDATE t_inventory_balance SET physical_qty = physical_qty - ?, available_qty = available_qty - ?, updated_at = NOW() WHERE store_id = ? AND sku_id = ? AND stock_type = 'OFFLINE' AND tenant_id = ?`,
          [quantity, quantity, bill.store_id ?? bill.storeId, skuId, tenantId]
        );
        await conn.execute(
          `INSERT INTO t_inventory_ledger (ledger_no, store_id, sku_id, stock_type, biz_type, biz_no, change_qty, before_qty, after_qty, before_locked_qty, after_locked_qty, operator_id, idempotency_key, remark, tenant_id) VALUES (?, ?, ?, 'OFFLINE', 'SALE_OUT', ?, ?, ?, ?, 0, 0, ?, ?, ?, ?)`,
          [makeBizNo("IL"), bill.store_id ?? bill.storeId, skuId, billNo, -quantity, beforeQty, afterQty, userId ?? null, `SALE_OUT:${billNo}:${skuId}`, remark ?? "线下收款销售出库", tenantId]
        );
      }
      // MS-TOTAL-SALE-FULFILLMENT-FLOW-01：首次出库扣减时把本单已占用的追溯码置 SOLD 一次。
      await markSaleBillTraceCodesSoldOnConn(conn, {
        tenantId,
        billNo,
        storeId: Number(bill.store_id ?? bill.storeId),
        operatorId: userId ?? null,
        operatorName: username ?? null,
      });
    }
    return { billNo, receivedAmount: received, collectionStatus: status };
  });
}

export async function paymentOnSaleBill(params: {
  billNo: string; amount: number; paymentMethod: string;
  remark?: string; transactionId?: string; authCode?: string;
  userId: number; username: string; tenantId: string;
}) {
  const { billNo, amount, paymentMethod, remark, transactionId, authCode, userId, username, tenantId } = params;
  return transaction(async (conn) => {
    const [rows] = await conn.query<SaleBillConnRow[]>(
      `SELECT bill_no, store_id, received_amount, receivable_amount, unreceived_amount, collection_status, fulfillment_status FROM t_sale_bill WHERE bill_no = ? AND tenant_id = ? FOR UPDATE`,
      [billNo, tenantId]
    );
    const bill = rows[0];
    if (!bill) throw new AppError("销售单不存在", 404);
    const received = Number(bill.received_amount) + amount;
    const receivable = Number(bill.receivable_amount);
    if (amount <= 0 || amount > Math.max(receivable - Number(bill.received_amount), 0)) throw new AppError("收款金额不合法", 400);
    const status = received >= receivable ? "PAID" : "PARTIAL";
    const completesFulfillment = status === "PAID" && bill.fulfillment_status === "COLLECTION_PENDING";
    await conn.execute(
      `UPDATE t_sale_bill SET received_amount = ?, unreceived_amount = GREATEST(receivable_amount - ?, 0), collection_status = ?, last_payment_time = NOW()
        ${completesFulfillment ? ", fulfillment_status = 'COMPLETED', business_status = 'COMPLETED'" : ""}
        WHERE bill_no = ? AND tenant_id = ?`,
      [received, received, status, billNo, tenantId]
    );
    const payNo = makeBizNo("ZF");
    await conn.execute(
      `INSERT INTO t_payment_order (pay_no, source_type, source_no, channel, amount, status, paid_at, transaction_id, auth_code, tenant_id) VALUES (?, 'SALE_BILL', ?, ?, ?, 'SUCCESS', NOW(), ?, ?, ?)`,
      [payNo, billNo, paymentMethod, amount, transactionId || "", authCode || "", tenantId]
    );
    // TOTAL-ORDER-PROGRESS-02：销售单页收款事件（同事务）。已纳入履约的单据按当前履约阶段记事件，
    // 仅在已送达（COLLECTION_PENDING）且本次全额付清时写 COMPLETED；未送达不得误标业务完成。
    await appendOrderProgressEvent(conn, saleBillEvent({
      tenantId, storeId: Number(bill.store_id ?? bill.storeId), billNo,
      businessStage: fulfillmentStageForPaymentEvent(bill.fulfillment_status, status === "PAID"),
      businessStatus: status,
      actorType: userId ? "user" : "system",
      actorId: userId ?? "sale-bill-page-payment",
      upstreamBizKey: transactionId || payNo,
      statusReason: completesFulfillment
        ? "销售单收款已结清且履约完成"
        : (status === "PAID" ? "销售单收款已结清" : "销售单收款部分入账"),
      at: new Date(),
    }));
    await conn.execute(
      `INSERT INTO t_operation_log (operator_id, operator_name, module, action, biz_no, after_data, tenant_id) VALUES (?, ?, 'SALE_BILL', 'PAYMENT', ?, ?, ?)`,
      [userId ?? null, username ?? "系统用户", billNo, JSON.stringify({ amount, received, status }), tenantId]
    );
    return { billNo, receivedAmount: received, collectionStatus: status };
  });
}

/** 销售单取消行（事务查询用） */
interface SaleBillCancelConnRow extends RowDataPacket {
  bill_no: string;
  store_id: number;
  business_status: string;
  collection_status: string;
  receivable_amount: number;
  received_amount: number;
  unreceived_amount: number;
  void_source: string | null;
  void_reason: string | null;
  fulfillment_status: string | null;
}

/** 出库流水汇总行（取消回滚用） */
interface SaleOutSumConnRow extends RowDataPacket {
  sku_id: number;
  out_qty: number;
}

/** 库存余额行（取消回滚用） */
interface CancelBalanceConnRow extends RowDataPacket {
  physical_qty: number;
  available_qty: number;
}

/** 计数行（取消回滚用） */
interface CancelCntConnRow extends RowDataPacket {
  cnt: number;
}

/**
 * S3-209：销售单取消（作废 + 库存回滚 + 应收/提成口径收口，**同一事务**）
 *
 * 哪里有问题：全仓销售单**没有取消入口**（`store-sale-bill.routes.ts` 里 `cancel|void|revoke` 0 命中；
 *   全仓唯一 `revoke` 是撤销收款链接；`POST /api/admin/orders/:orderNo/cancel` 只覆盖 ORD 即时零售订单）
 *   ⇒ AI 底座 `cancelSalesOrder`（能力矩阵 P04，P0）在 MS 侧无端点可调。
 *
 * 口径（与派单卡 §二 一致）：
 *   · 仅 `UNPAID` / `PARTIAL`（= 卡面 `PARTIAL_PAID`，本库 `collection_status` 的既有取值）可取消；
 *     `PAID` ⇒ 400「已结清需走冲销流程」（**冲销流程不在本单**）。
 *   · 幂等：已 `VOIDED` ⇒ 返回既有结果，**绝不二次回滚库存**（状态判据 + 流水幂等键双保险）。
 *   · 原子性：作废 + 库存回滚 + 操作日志同事务，任一步失败整体回滚。
 *   · 租户隔离：本函数走 `transaction()`，**事务路径不经** `config/database.ts` 的租户注入器
 *     （S3-207 §七.4 已报备）⇒ 逐句**显式** `tenant_id = ?` 谓词，不依赖隐式注入。
 *
 * 为什么库存回滚按 `SALE_OUT` 流水反向（而不是按明细数量）：
 *   销售单的库存扣减发生在**收款出库**（`offlinePayment` / `paymentOnSaleBill` 写 `SALE_OUT` 流水），
 *   未出库的单既没有扣减也没有可回滚的库存 ⇒ 必须按流水真值回滚，否则会给未出库的单凭空加库存。
 *   回滚流水 `biz_type = 'SALE_CANCEL'`（正数），与既有 `RETURN_IN`（退货入库）同族、互不混淆。
 *
 * 为什么同时把 `collection_status` 置 `CLOSED`：
 *   `checkOverdueBills`（同文件 L526）的判据是 `collection_status IN ('UNPAID','PARTIAL')` 且
 *   **不带** `business_status` 过滤 ⇒ 只置 `VOIDED` 的话，已作废单仍会被逾期扫描翻成 `OVERDUE`。
 *   `CLOSED` 是 `t_sale_bill.collection_status` 既有值域内的取值（init_database.sql:718）。
 *
 * 出参：`status` 是**接口语义层**的取消结果（`CANCELLED`，与 AI 底座契约 / 派单卡一致），
 *   落库真值仍是 `business_status = 'VOIDED'`（本库既有值域 DRAFT/CREATED/COMPLETED/VOIDED/RETURNED，
 *   全仓 6 处统计口径均以 `NOT IN ('DRAFT','VOIDED')` 为准，写 `CANCELLED` 会让作废单继续计入
 *   应收/提成/销售统计）⇒ 两个字段同时返回，避免口径漂移。
 */
export async function cancelSaleBill(params: {
  billNo: string;
  reason?: string;
  source: "admin" | "ai";
  userId: number | null;
  username: string;
  tenantId: string;
}) {
  const { billNo, reason, source, userId, username, tenantId } = params;
  return transaction(async (conn) => {
    const [bills] = await conn.query<SaleBillCancelConnRow[]>(
      `SELECT bill_no, store_id, business_status, collection_status,
              receivable_amount, received_amount, unreceived_amount, void_source, void_reason, fulfillment_status
       FROM t_sale_bill WHERE bill_no = ? AND tenant_id = ? FOR UPDATE`,
      [billNo, tenantId]
    );
    const bill = bills[0];
    // 租户隔离：别租户的单在这里就是"不存在"（不泄露存在性）
    if (!bill) throw new AppError("销售单不存在", 404);

    // 幂等：已作废 ⇒ 返回既有结果，不再回滚（回滚与否以已写入的 SALE_CANCEL 流水为准）
    if (bill.business_status === "VOIDED") {
      const [done] = await conn.query<CancelCntConnRow[]>(
        `SELECT COUNT(*) AS cnt FROM t_inventory_ledger
         WHERE biz_type = 'SALE_CANCEL' AND biz_no = ? AND tenant_id = ?`,
        [billNo, tenantId]
      );
      return {
        billNo,
        status: "CANCELLED",
        businessStatus: "VOIDED",
        collectionStatus: bill.collection_status,
        reversedStock: Number(done[0]?.cnt ?? 0) > 0,
        reversedItems: [] as Array<{ skuId: number; quantity: number }>,
        source: bill.void_source ?? source,
        reason: bill.void_reason ?? reason ?? null,
        idempotent: true,
      };
    }
    // 已退货：退货入库已把库存加回过一次，再取消就是二次回滚
    if (bill.business_status === "RETURNED") throw new AppError("该销售单已退货，不能取消", 400);
    // MS-TOTAL-SALE-FULFILLMENT-FLOW-01：仓库已收单/开始拣货后禁止直接取消，只能走退货/冲销，避免留下半履约状态。
    // 历史存量单 fulfillment_status=NULL 不在此列，保持既有取消口径。
    if (bill.fulfillment_status && bill.fulfillment_status !== "WAREHOUSE_PENDING" && bill.fulfillment_status !== "VOIDED") {
      throw new AppError("销售单已进入仓库履约流程，不能直接取消，请走退货或冲销流程", 400);
    }
    if (bill.collection_status === "PAID") throw new AppError("该销售单已结清，不能直接取消，需走冲销流程", 400);
    if (bill.collection_status !== "UNPAID" && bill.collection_status !== "PARTIAL") {
      throw new AppError(`该销售单当前收款状态（${bill.collection_status}）不支持取消，仅未收款或部分收款可取消`, 400);
    }

    // ① 库存回滚：按确实出过库的 SALE_OUT 流水反向（ISSUE：SALE_OUT 的 change_qty 为负 ⇒ 取反即回滚量）
    const [outs] = await conn.query<SaleOutSumConnRow[]>(
      `SELECT sku_id, SUM(change_qty) AS out_qty FROM t_inventory_ledger
       WHERE biz_type = 'SALE_OUT' AND biz_no = ? AND tenant_id = ? AND stock_type = 'OFFLINE'
       GROUP BY sku_id`,
      [billNo, tenantId]
    );
    const reversedItems: Array<{ skuId: number; quantity: number }> = [];
    for (const row of outs) {
      const qty = -Number(row.out_qty ?? 0);
      if (qty <= 0) continue;
      const [balances] = await conn.query<CancelBalanceConnRow[]>(
        `SELECT physical_qty, available_qty FROM t_inventory_balance
         WHERE store_id = ? AND sku_id = ? AND stock_type = 'OFFLINE' AND tenant_id = ? FOR UPDATE`,
        [bill.store_id, row.sku_id, tenantId]
      );
      const beforeQty = Number(balances[0]?.physical_qty ?? 0);
      const afterQty = beforeQty + qty;
      await conn.execute(
        `UPDATE t_inventory_balance
         SET physical_qty = physical_qty + ?, available_qty = available_qty + ?, updated_at = NOW()
         WHERE store_id = ? AND sku_id = ? AND stock_type = 'OFFLINE' AND tenant_id = ?`,
        [qty, qty, bill.store_id, row.sku_id, tenantId]
      );
      // 幂等键有唯一索引 uk_inventory_ledger_idempotency 兜底 ⇒ 同单同 SKU 只可能回滚一次
      await conn.execute(
        `INSERT INTO t_inventory_ledger (ledger_no, store_id, sku_id, stock_type, biz_type, biz_no,
                change_qty, before_qty, after_qty, before_locked_qty, after_locked_qty,
                operator_id, idempotency_key, remark, tenant_id)
         VALUES (?, ?, ?, 'OFFLINE', 'SALE_CANCEL', ?, ?, ?, ?, 0, 0, ?, ?, ?, ?)`,
        [
          makeBizNo("IL"),
          bill.store_id,
          row.sku_id,
          billNo,
          qty,
          beforeQty,
          afterQty,
          userId ?? null,
          `SALE_CANCEL:${billNo}:${row.sku_id}`,
          `销售单取消回滚库存: ${billNo}`,
          tenantId,
        ]
      );
      reversedItems.push({ skuId: row.sku_id, quantity: qty });
    }

    // ② 作废 + 收款状态收口（应收/提成统计均按 business_status 过滤 ⇒ 置 VOIDED 即自动出表）
    const trackedFulfillment = !!bill.fulfillment_status;
    await conn.execute(
      `UPDATE t_sale_bill
       SET business_status = 'VOIDED', collection_status = 'CLOSED',
           void_reason = ?, void_source = ?, updated_at = NOW()${trackedFulfillment ? ", fulfillment_status = 'VOIDED'" : ""}
       WHERE bill_no = ? AND tenant_id = ?`,
      [reason ?? null, source, billNo, tenantId]
    );

    // ③ 操作日志（来源 source = admin|ai 可追溯，AI 发起的取消必须可区分）
    await conn.execute(
      `INSERT INTO t_operation_log (operator_id, operator_name, module, action, biz_no, before_data, after_data, tenant_id)
       VALUES (?, ?, 'SALE_BILL', 'CANCEL', ?, ?, ?, ?)`,
      [
        userId ?? null,
        username ?? "系统用户",
        billNo,
        JSON.stringify({
          businessStatus: bill.business_status,
          collectionStatus: bill.collection_status,
          receivedAmount: Number(bill.received_amount ?? 0),
          unreceivedAmount: Number(bill.unreceived_amount ?? 0),
        }),
        JSON.stringify({
          businessStatus: "VOIDED",
          collectionStatus: "CLOSED",
          source,
          reason: reason ?? null,
          reversedStock: reversedItems.length > 0,
          reversedItems,
        }),
        tenantId,
      ]
    );

    // ④ 作废事件（同事务，契约 §8.1）。upstream=单号+VOIDED 复合稳定键 ⇒ 重复取消幂等命中；
    //    actor：source=ai ⇒ AI 底座发起（actor_type=ai），否则操作人 user/admin。
    await appendOrderProgressEvent(conn, saleBillEvent({
      tenantId, storeId: Number(bill.store_id), billNo,
      businessStage: "VOIDED",
      businessStatus: "VOIDED",
      actorType: source === "ai" ? "ai" : (userId ? "user" : "system"),
      actorId: userId ?? (source === "ai" ? "ai-cancel-sales-order" : "sale-bill-cancel"),
      upstreamBizKey: `${billNo}:VOIDED`,
      statusReason: reason ? `作废收款口径 CLOSED：${reason}` : "作废，收款状态收口 CLOSED",
      at: new Date(),
    }));

    return {
      billNo,
      status: "CANCELLED",
      businessStatus: "VOIDED",
      collectionStatus: "CLOSED",
      reversedStock: reversedItems.length > 0,
      reversedItems,
      source,
      reason: reason ?? null,
      idempotent: false,
    };
  });
}

export async function listOverdueBills(params: {
  page: number; pageSize: number; storeId: number | null; tenantId: string;
}) {
  const { page, pageSize, storeId, tenantId } = params;
  const offset = (page - 1) * pageSize;
  const records = await queryWithTenant<OverdueBillRow>(
    `SELECT bill_no AS billNo, store_id AS storeId, customer_id AS customerId, customer_name AS customerName,
            customer_mobile AS customerMobile, sale_type AS saleType, due_date AS dueDate,
            collection_status AS collectionStatus, receivable_amount AS receivableAmount,
            received_amount AS receivedAmount, unreceived_amount AS unreceivedAmount,
            created_at AS createdAt, DATEDIFF(CURDATE(), due_date) AS overdueDays
     FROM t_sale_bill
     WHERE tenant_id = ? AND sale_type = 'CREDIT' AND due_date IS NOT NULL AND due_date < CURDATE()
       AND collection_status IN ('UNPAID', 'PARTIAL') AND business_status = 'CREATED'
       AND (? IS NULL OR store_id = ?)
     ORDER BY due_date ASC LIMIT ? OFFSET ?`,
    [tenantId, storeId, storeId, pageSize, offset],
    tenantId
  );
  const total = await queryOneWithTenant<CountRow>(
    `SELECT COUNT(*) AS total FROM t_sale_bill WHERE tenant_id = ? AND sale_type = 'CREDIT' AND due_date IS NOT NULL AND due_date < CURDATE() AND collection_status IN ('UNPAID', 'PARTIAL') AND business_status = 'CREATED' AND (? IS NULL OR store_id = ?)`,
    [tenantId, storeId, storeId],
    tenantId
  );
  return { total: total?.total ?? 0, page, pageSize, records };
}

export async function checkOverdueBills(storeId: number | null, tenantId: string) {
  let sql = `SELECT bill_no AS billNo, store_id AS storeId, customer_name AS customerName, due_date AS dueDate, receivable_amount AS receivableAmount, unreceived_amount AS unreceivedAmount, collection_status AS collectionStatus FROM t_sale_bill WHERE tenant_id = ? AND sale_type = 'CREDIT' AND collection_status IN ('UNPAID', 'PARTIAL') AND due_date IS NOT NULL AND due_date < CURDATE()`;
  const params: unknown[] = [tenantId];
  if (storeId) { sql += ` AND store_id = ?`; params.push(storeId); }
  sql += ` ORDER BY due_date ASC LIMIT 100`;
  const overdueBills = await queryWithTenant<OverdueBillRow>(sql, params, tenantId);
  if (overdueBills.length > 0) {
    const billNos = overdueBills.map((b) => b.billNo);
    await queryWithTenant(
      `UPDATE t_sale_bill SET collection_status = 'OVERDUE' WHERE bill_no IN (${billNos.map(() => '?').join(',')}) AND tenant_id = ? AND collection_status IN ('UNPAID', 'PARTIAL')`,
      [...billNos, tenantId],
      tenantId
    );
  }
  return { count: overdueBills.length, overdueBills };
}

/** 批量分享链接结果项 */
interface CollectionLinkResult {
  billNo: string;
  linkNo: string;
  token: string;
  amount: number;
  status: string;
  shareUrl: string;
}

// 批量生成分享链接
export async function batchCreateCollectionLinks(params: {
  billNos: string[]; shareChannel: string; amount?: number;
  taxEnabled: boolean; taxRate: number; expireHours: number;
  userId: number; tenantId: string;
}) {
  const { billNos, shareChannel, amount, taxEnabled, taxRate, expireHours, userId, tenantId } = params;
  const results: CollectionLinkResult[] = [];
  for (const billNo of billNos) {
    const bill = await queryOneWithTenant<UnreceivedRow>("SELECT bill_no, unreceived_amount FROM t_sale_bill WHERE bill_no = ? AND tenant_id = ?", [billNo, tenantId], tenantId);
    if (!bill) continue;
    const linkAmount = amount ?? Number(bill.unreceived_amount);
    if (linkAmount <= 0 || linkAmount > Number(bill.unreceived_amount)) continue;
    const linkNo = makeBizNo("SK");
    const token = makeToken();
    const taxAmount = taxEnabled ? Number((linkAmount * taxRate).toFixed(2)) : 0;
    await queryWithTenant(
      `INSERT INTO t_collection_link (link_no, source_type, source_no, amount, paid_amount, status, share_channel, share_user_id, expire_at, token, tax_enabled, tax_rate, tax_amount, tenant_id)
       VALUES (?, 'SALE_BILL', ?, ?, 0, 'PENDING', ?, ?, DATE_ADD(NOW(), INTERVAL ? HOUR), ?, ?, ?, ?, ?)`,
      [linkNo, billNo, linkAmount, shareChannel, userId, expireHours, token, taxEnabled ? 1 : 0, taxRate, taxAmount, tenantId],
      tenantId
    );
    await queryWithTenant(
      `UPDATE t_sale_bill SET collection_status = 'SHARED', share_collection_count = share_collection_count + 1, last_share_time = NOW(), locked_amount_flag = 1 WHERE bill_no = ? AND tenant_id = ?`,
      [billNo, tenantId],
      tenantId
    );
    results.push({ billNo, linkNo, token, amount: linkAmount, status: "PENDING", shareUrl: `/share/collections/${token}` });
  }
  return { count: results.length, links: results };
}

// 撤销分享链接
export async function revokeCollectionLink(linkNo: string, tenantId: string) {
  const link = await queryOneWithTenant<CollectionLinkRow>(
    "SELECT link_no, source_no, status, amount, paid_amount FROM t_collection_link WHERE link_no = ? AND tenant_id = ?",
    [linkNo, tenantId],
    tenantId
  );
  if (!link) throw new Error("分享链接不存在");
  if (link.status === "REVOKED") throw new Error("链接已撤销");
  if (link.status === "PAID") throw new Error("已支付的链接不可撤销");
  await queryWithTenant(
    "UPDATE t_collection_link SET status = 'REVOKED' WHERE link_no = ? AND tenant_id = ?",
    [linkNo, tenantId],
    tenantId
  );
  return { linkNo, status: "REVOKED" };
}

// 分享链接统计
export async function getCollectionLinkStats(tenantId: string) {
  const total = await queryOneWithTenant<CountRow>(
    "SELECT COUNT(*) AS total FROM t_collection_link WHERE tenant_id = ?", [tenantId], tenantId
  );
  const paid = await queryOneWithTenant<CntRow>(
    "SELECT COUNT(*) AS cnt FROM t_collection_link WHERE tenant_id = ? AND status = 'PAID'", [tenantId], tenantId
  );
  const revoked = await queryOneWithTenant<CntRow>(
    "SELECT COUNT(*) AS cnt FROM t_collection_link WHERE tenant_id = ? AND status = 'REVOKED'", [tenantId], tenantId
  );
  const channels = await queryWithTenant<LinkChannelRow>(
    `SELECT share_channel AS channel, COUNT(*) AS cnt
     FROM t_collection_link WHERE tenant_id = ?
     GROUP BY share_channel`,
    [tenantId],
    tenantId
  );
  const totalAmount = await queryOneWithTenant<AmountRow>(
    "SELECT COALESCE(SUM(paid_amount), 0) AS amount FROM t_collection_link WHERE tenant_id = ?",
    [tenantId], tenantId
  );
  const totalValue = total?.total ?? 0;
  return {
    total: totalValue,
    paidCount: paid?.cnt ?? 0,
    revokedCount: revoked?.cnt ?? 0,
    totalPaidAmount: totalAmount?.amount ?? 0,
    paymentRate: totalValue > 0 ? ((paid?.cnt ?? 0) / totalValue * 100).toFixed(1) + "%" : "0%",
    channels
  };
}
