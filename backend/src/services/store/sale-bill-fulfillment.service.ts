/**
 * 销售单统一履约流转服务（MS-TOTAL-SALE-FULFILLMENT-FLOW-01）
 *
 * 唯一销售单：t_sale_bill / billNo；唯一进度事件表：t_order_progress_event（order_family='sale_bill'）。
 * 状态机：
 *   WAREHOUSE_PENDING → PICKING → DELIVERY_PENDING → DELIVERY_ASSIGNED → DELIVERING
 *   → COLLECTION_PENDING → COMPLETED（已全额收款时直接 COMPLETED）；VOIDED 仅仓库收单前可作废。
 * 契约：projects/ms/design/MS-SALE-FULFILLMENT-FLOW-CONTRACT-v1.md
 */
import type { PoolConnection } from "mysql2/promise";
import type { RowDataPacket } from "mysql2";
import { queryWithTenant, queryOneWithTenant, transaction } from "../../shared/db";
import { AppError } from "../../shared/app-error";
import { appendOrderProgressEvent, saleBillEvent } from "../../shared/order-progress-events";
import {
  SALE_FULFILLMENT_STAGES,
  FULFILLMENT_STAGE_LABELS,
  SALE_FULFILLMENT_STAGES as STAGES,
  evaluateFulfillmentAction,
  assertFulfillmentRole,
  assertSaleBillStoreAccess,
  hasFulfillmentRole,
  hasTenantWideRole,
  isSaleBillFullyCollected,
  type FulfillmentActor,
  type FulfillmentAction,
} from "../../shared/sale-fulfillment";
import {
  findActiveUsersByRolesInStore,
  findActiveUserById,
  insertStageNotification,
  dispatchSaleNotifications,
  type SaleNotificationTask,
  type EligibleUser,
} from "./sale-bill-notify.service";

// ─── 行类型 ────────────────────────────────────────────────

interface BillRow extends RowDataPacket {
  id: number;
  bill_no: string;
  store_id: number;
  business_status: string;
  collection_status: string;
  receivable_amount: number;
  received_amount: number;
  fulfillment_status: string | null;
  operator_id: number;
  delivery_person_id: number | null;
  delivery_person_name: string | null;
  delivery_person_phone: string | null;
  warehouse_received_at?: Date | string | null;
  picking_completed_at?: Date | string | null;
  delivery_assigned_at?: Date | string | null;
  delivery_started_at?: Date | string | null;
  delivered_at?: Date | string | null;
  warehouse_operator_id?: number | null;
  picker_operator_id?: number | null;
  dispatcher_id?: number | null;
  delivery_remark?: string | null;
}

interface ItemRow extends RowDataPacket {
  id: number;
  sku_id: number;
  sku_name: string;
  total_bottle_qty: number;
  trace_codes: string | string[] | null;
  trace_required?: number | null;
}

interface TraceCodeRow extends RowDataPacket {
  id: number;
  trace_code: string;
  sku_id: number;
  sku_name: string | null;
  code_mode: string | null;
  current_status: string | null;
  expiry_date: Date | string | null;
  fraud_alert: number | null;
  sale_bill_no: string | null;
  sale_bill_occupied_at: Date | string | null;
}

interface DeliveryUserRow extends RowDataPacket {
  id: number;
  real_name: string | null;
  mobile: string | null;
  store_id: number | null;
  status: number;
}

interface CountRow extends RowDataPacket {
  total: number;
}

interface LedgerRow extends RowDataPacket {
  id: number;
}

interface EventRow extends RowDataPacket {
  progress_seq: number;
  event_name: string;
  business_stage: string;
  business_status: string;
  status_reason: string | null;
  actor_type: string;
  actor_id: string | null;
  started_at: Date | string;
  ended_at: Date | string | null;
  created_at: Date | string;
}

interface QueueRow extends RowDataPacket {
  bill_no: string;
  store_id: number;
  customer_name: string | null;
  business_status: string;
  collection_status: string;
  fulfillment_status: string;
  receivable_amount: number;
  received_amount: number;
  delivery_person_id: number | null;
  delivery_person_name: string | null;
  delivery_remark: string | null;
  operator_id: number;
  created_at: Date | string;
  updated_at?: Date | string;
}

// ─── 公共类型 ──────────────────────────────────────────────

export interface TraceCodeGroupInput {
  itemId?: number;
  skuId: number;
  codes: string[];
}

export interface FulfillmentNotificationInfo {
  stage: string;
  recipientId: number;
  notificationId: number;
  fallbackReason: string | null;
}

export interface FulfillmentActionResult {
  billNo: string;
  fulfillmentStatus: string;
  businessStatus: string;
  collectionStatus: string;
  idempotent: boolean;
  notifications: FulfillmentNotificationInfo[];
  deliveryPersonId?: number | null;
  deliveryPersonName?: string | null;
  deliveredAt?: Date | string | null;
}

/** 进度事件可写的新履约阶段（与 FAMILY_STAGES.sale_bill 对齐） */
const FULFILLMENT_EVENT_STAGES: ReadonlySet<string> = new Set([
  "WAREHOUSE_PENDING", "PICKING", "DELIVERY_PENDING", "DELIVERY_ASSIGNED",
  "DELIVERING", "COLLECTION_PENDING",
]);

function emptyNotificationInfo(task: SaleNotificationTask, fallbackReason: string | null): FulfillmentNotificationInfo {
  return {
    stage: task.stage,
    recipientId: task.recipientId,
    notificationId: task.id,
    fallbackReason,
  };
}

function buildResult(
  bill: BillRow,
  idempotent: boolean,
  notifications: FulfillmentNotificationInfo[],
): FulfillmentActionResult {
  return {
    billNo: bill.bill_no,
    fulfillmentStatus: bill.fulfillment_status as string,
    businessStatus: bill.business_status,
    collectionStatus: bill.collection_status,
    idempotent,
    notifications,
    deliveryPersonId: bill.delivery_person_id ?? null,
    deliveryPersonName: bill.delivery_person_name ?? null,
    deliveredAt: bill.delivered_at ?? null,
  };
}

async function loadBillForUpdate(
  conn: PoolConnection,
  billNo: string,
  tenantId: string,
): Promise<BillRow | null> {
  const [rows] = await conn.query<BillRow[]>(
    `SELECT id, bill_no, store_id, business_status, collection_status, receivable_amount, received_amount,
            fulfillment_status, operator_id, delivery_person_id, delivery_person_name, delivery_person_phone,
            warehouse_received_at, picking_completed_at, delivery_assigned_at, delivery_started_at, delivered_at,
            warehouse_operator_id, picker_operator_id, dispatcher_id, delivery_remark
       FROM t_sale_bill WHERE bill_no = ? AND tenant_id = ? FOR UPDATE`,
    [billNo, tenantId],
  );
  return (rows ?? [])[0] ?? null;
}

/** 角色授权：配送员本人可执行 start/complete 配送，其余按动作角色表 */
function assertActionActor(actor: FulfillmentActor, action: FulfillmentAction, bill: BillRow): void {
  if (action === "startDelivery" || action === "completeDelivery") {
    const isAssigned = bill.delivery_person_id != null && Number(bill.delivery_person_id) === Number(actor.userId);
    if (!isAssigned && !hasFulfillmentRole(actor, action)) {
      throw new AppError("仅被指派配送员或门店调度可执行该配送动作", 403);
    }
    return;
  }
  assertFulfillmentRole(actor, action);
}

// ─── 仓库开单通知 ──────────────────────────────────────────

/**
 * 开单后仓库通知（事务内调用）：优先同租户同门店有效 WAREHOUSE_STAFF，
 * 无则 STORE_MANAGER → STORE_ADMIN → 开单人，兜底原因写入正文。
 */
export async function queueWarehouseNotificationOnConn(
  conn: PoolConnection,
  params: {
    tenantId: string;
    billId: number;
    billNo: string;
    storeId: number;
    operatorId: number;
    receivableAmount: number;
  },
): Promise<SaleNotificationTask[]> {
  const { tenantId, billId, billNo, storeId, operatorId, receivableAmount } = params;
  let recipients: EligibleUser[] = [];
  let fallbackReason: string | null = null;
  const chain: Array<{ roles: string[]; label: string }> = [
    { roles: ["WAREHOUSE_STAFF"], label: "WAREHOUSE_STAFF" },
    { roles: ["STORE_MANAGER"], label: "STORE_MANAGER" },
    { roles: ["STORE_ADMIN"], label: "STORE_ADMIN" },
  ];
  for (let i = 0; i < chain.length; i++) {
    recipients = await findActiveUsersByRolesInStore(conn, tenantId, storeId, chain[i].roles);
    if (recipients.length > 0) {
      if (i > 0) fallbackReason = `本门店无有效 WAREHOUSE_STAFF，改用 ${chain[i].label}`;
      break;
    }
  }
  if (recipients.length === 0) {
    const creator = await findActiveUserById(conn, tenantId, operatorId);
    if (creator) {
      recipients = [creator];
      fallbackReason = "本门店无有效 WAREHOUSE_STAFF/STORE_MANAGER/STORE_ADMIN，回落开单人";
    }
  }
  const tasks: SaleNotificationTask[] = [];
  const suffix = fallbackReason ? `（接收人兜底：${fallbackReason}）` : "";
  for (const r of recipients) {
    const task = await insertStageNotification(conn, {
      tenantId,
      billId,
      billNo,
      stage: "WAREHOUSE_PENDING",
      recipientId: r.id,
      title: "新销售单待仓库收单",
      content: `销售单 ${billNo} 已创建，应收 ¥${Number(receivableAmount ?? 0).toFixed(2)}，请仓库收单并拣货。${suffix}`,
    });
    if (task) tasks.push(task);
  }
  return tasks;
}

// ─── 追溯码校验与占用 ──────────────────────────────────────

function parseTraceCodes(raw: string | string[] | null): string[] {
  if (raw == null) return [];
  if (Array.isArray(raw)) return raw.map((x) => String(x));
  try {
    const parsed = JSON.parse(String(raw));
    return Array.isArray(parsed) ? parsed.map((x) => String(x)) : [];
  } catch {
    return [];
  }
}

function todayDateString(now: Date = new Date()): string {
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`;
}

/** 把 mysql2 返回的 DATE（Date 对象或字符串）统一成 YYYY-MM-DD（按本地日历日，避免 UTC 偏移跨日误判） */
export function toDateOnlyString(v: Date | string | null | undefined): string | null {
  if (v == null) return null;
  if (v instanceof Date) {
    const pad = (n: number) => String(n).padStart(2, "0");
    return `${v.getFullYear()}-${pad(v.getMonth() + 1)}-${pad(v.getDate())}`;
  }
  const m = String(v).match(/^(\d{4}-\d{2}-\d{2})/);
  return m ? m[1] : String(v).slice(0, 10);
}

/**
 * 拣货完成：校验并按明细行落追溯码快照。
 * - 每个码校验当前租户、所属 SKU、未过期/未销毁/未仿冒、未被其他单据占用；
 * - 数量按销售明细真实数量校验：ONE_PER_ITEM 逐码=瓶数；ONE_PER_BATCH 每行/每 SKU 组 1 码；
 * - 任一失败抛 400（调用方事务整体回滚）；成功写明细 trace_codes 快照、占用 sale_bill_no、写追溯事件；
 * - 已扣库存（先收款后拣货）则直接置 SOLD 一次；否则 ALLOCATED，待出库扣减时置 SOLD。
 */
async function validateAndAllocateTraceCodes(
  conn: PoolConnection,
  params: {
    tenantId: string;
    billId: number;
    billNo: string;
    storeId: number;
    operatorId: number;
    operatorName: string;
    items: ItemRow[];
    groups: TraceCodeGroupInput[];
  },
): Promise<{ allocatedCodes: string[] }> {
  const { tenantId, billNo, storeId, operatorId, operatorName, items, groups } = params;
  if (!Array.isArray(groups) || groups.length === 0) {
    // 未录码：仅当存在 trace_required=1 的明细时拒绝
    const required = items.filter((it) => Number(it.trace_required ?? 0) === 1);
    if (required.length > 0) {
      throw new AppError(`SKU ${required[0].sku_id} 需录入追溯码`, 400);
    }
    return { allocatedCodes: [] };
  }
  const itemById = new Map<number, ItemRow>();
  for (const it of items) itemById.set(Number(it.id), it);
  const seenCodes = new Set<string>();
  const itemCodes = new Map<number, string[]>();
  const codeRows = new Map<string, TraceCodeRow>();

  const inventoryDeducted = async (): Promise<boolean> => {
    const [rows] = await conn.query<LedgerRow[]>(
      `SELECT id FROM t_inventory_ledger WHERE biz_type = 'SALE_OUT' AND biz_no = ? AND tenant_id = ? LIMIT 1`,
      [billNo, tenantId],
    );
    return (rows ?? []).length > 0;
  };
  let deducted: boolean | null = null;
  const today = todayDateString();

  for (const group of groups) {
    if (!group || !Array.isArray(group.codes) || group.codes.length === 0) {
      throw new AppError("追溯码分组必须提供非空 codes", 400);
    }
    const codes = group.codes.map((c) => String(c ?? "").trim()).filter(Boolean);
    if (codes.length !== group.codes.length) throw new AppError("追溯码不能为空串", 400);
    // 目标明细行
    let targetItems: ItemRow[];
    if (group.itemId != null) {
      const item = itemById.get(Number(group.itemId));
      if (!item) throw new AppError("追溯码分组指向的销售明细不存在", 400);
      if (Number(item.sku_id) !== Number(group.skuId)) {
        throw new AppError("追溯码分组的 SKU 与销售明细不一致", 400);
      }
      targetItems = [item];
    } else {
      targetItems = items.filter((it) => Number(it.sku_id) === Number(group.skuId));
      if (targetItems.length === 0) throw new AppError(`SKU ${group.skuId} 不在该销售单明细中`, 400);
    }
    const requiredQty = targetItems.reduce((sum, it) => sum + Number(it.total_bottle_qty ?? 0), 0);
    if (requiredQty <= 0) throw new AppError("销售明细数量非法，无法匹配追溯码", 400);

    // 逐码校验
    const validated: TraceCodeRow[] = [];
    for (const code of codes) {
      if (seenCodes.has(code)) throw new AppError(`追溯码「${code}」重复提交`, 400);
      seenCodes.add(code);
      const [rows] = await conn.query<TraceCodeRow[]>(
        `SELECT id, trace_code, sku_id, sku_name, code_mode, current_status, expiry_date, fraud_alert,
                sale_bill_no, sale_bill_occupied_at
           FROM t_trace_code WHERE trace_code = ? AND tenant_id = ? FOR UPDATE`,
        [code, tenantId],
      );
      const row = (rows ?? [])[0];
      if (!row) throw new AppError(`追溯码「${code}」不存在`, 400);
      if (Number(row.sku_id) !== Number(group.skuId)) {
        throw new AppError(`追溯码「${code}」不属于 SKU ${group.skuId}`, 400);
      }
      if (Number(row.fraud_alert ?? 0) === 1) {
        throw new AppError(`追溯码「${code}」已被标记为疑似仿冒`, 400);
      }
      if (row.current_status === "DESTROYED" || row.current_status === "EXPIRED" || row.current_status === "RECALLED") {
        throw new AppError(`追溯码「${code}」已失效（${row.current_status}）`, 400);
      }
      if (row.expiry_date) {
        const exp = toDateOnlyString(row.expiry_date);
        if (exp && exp < today) throw new AppError(`追溯码「${code}」已过期`, 400);
      }
      if (row.sale_bill_no && row.sale_bill_no !== billNo) {
        throw new AppError(`追溯码「${code}」已被其他销售单占用`, 400);
      }
      if ((row.current_status === "SOLD" || row.current_status === "WHOLESALE_SOLD") && row.sale_bill_no !== billNo) {
        throw new AppError(`追溯码「${code}」已售出，不能重复占用`, 400);
      }
      if (row.current_status === "DELIVERING" || row.current_status === "DELIVERED") {
        if (row.sale_bill_no !== billNo) {
          throw new AppError(`追溯码「${code}」已被其他配送单占用`, 400);
        }
      }
      validated.push(row);
      codeRows.set(code, row);
    }

    // 数量与模式校验
    const modes = new Set(validated.map((v) => v.code_mode ?? "ONE_PER_ITEM"));
    if (modes.size > 1) throw new AppError("同一追溯码分组内混用不同追溯模式", 400);
    const mode = [...modes][0];
    if (mode === "ONE_PER_BATCH") {
      if (validated.length !== 1) {
        throw new AppError("该 SKU 为按批次追溯（ONE_PER_BATCH），每组只能录入 1 个批次码", 400);
      }
    } else if (validated.length !== requiredQty) {
      throw new AppError(`SKU ${group.skuId} 追溯码数量 ${validated.length} 与销售数量 ${requiredQty} 不一致`, 400);
    }

    // 按明细行落快照
    if (group.itemId != null) {
      const item = targetItems[0];
      const list = itemCodes.get(Number(item.id)) ?? parseTraceCodes(item.trace_codes);
      const merged = [...new Set([...list, ...codes])];
      itemCodes.set(Number(item.id), merged);
    } else if (mode === "ONE_PER_BATCH") {
      for (const item of targetItems) {
        const list = itemCodes.get(Number(item.id)) ?? parseTraceCodes(item.trace_codes);
        itemCodes.set(Number(item.id), [...new Set([...list, codes[0]])]);
      }
    } else {
      // 逐码：按明细行顺序按真实数量切分，保证同 SKU 多行不合并错配
      let cursor = 0;
      for (const item of targetItems) {
        const qty = Number(item.total_bottle_qty ?? 0);
        const slice = codes.slice(cursor, cursor + qty).map((c) => String(c));
        cursor += qty;
        const list = itemCodes.get(Number(item.id)) ?? parseTraceCodes(item.trace_codes);
        itemCodes.set(Number(item.id), [...new Set([...list, ...slice])]);
      }
    }
  }

  // 强制追溯明细必须有码
  for (const it of items) {
    const required = Number(it.trace_required ?? 0) === 1;
    const hasCodes = (itemCodes.get(Number(it.id))?.length ?? 0) > 0;
    if (required && !hasCodes) {
      throw new AppError(`SKU ${it.sku_id} 需录入追溯码`, 400);
    }
  }

  // 落明细快照
  for (const it of items) {
    const codes = itemCodes.get(Number(it.id));
    if (!codes) continue;
    await conn.execute(
      `UPDATE t_sale_bill_item SET trace_codes = ? WHERE id = ? AND bill_no = ? AND tenant_id = ?`,
      [JSON.stringify(codes), it.id, billNo, tenantId],
    );
  }

  if (deducted === null) deducted = await inventoryDeducted();

  // 占用与状态：已扣库存 ⇒ SOLD；否则 ALLOCATED（待出库扣减时 SOLD）
  const allocatedCodes: string[] = [];
  for (const [code, row] of codeRows) {
    const fromStatus = row.current_status;
    const alreadySoldForThisBill = fromStatus === "SOLD" && row.sale_bill_no === billNo;
    if (alreadySoldForThisBill) {
      allocatedCodes.push(code);
      continue;
    }
    const toStatus = deducted ? "SOLD" : "ALLOCATED";
    await conn.execute(
      `UPDATE t_trace_code
          SET sale_bill_no = ?, sale_bill_occupied_at = COALESCE(sale_bill_occupied_at, NOW()),
              current_status = ?, current_location = ?, version = version + 1, updated_at = NOW()
        WHERE trace_code = ? AND tenant_id = ?`,
      [billNo, toStatus, billNo, code, tenantId],
    );
    await conn.execute(
      `INSERT INTO t_trace_event_log
         (trace_code, event_type, from_status, to_status, operator_type, operator_id, operator_name,
          store_id, location, remark, tenant_id)
       VALUES (?, ?, ?, ?, 'WAREHOUSE', ?, ?, ?, ?, ?, ?)`,
      [
        code,
        deducted ? "SOLD" : "ALLOCATED",
        fromStatus,
        toStatus,
        operatorId,
        operatorName,
        storeId,
        billNo,
        deducted ? `销售单出库: ${billNo}` : `销售单拣货占用: ${billNo}`,
        tenantId,
      ],
    );
    allocatedCodes.push(code);
  }
  return { allocatedCodes };
}

/**
 * 首次出库扣减时（offlinePayment / pay-by-code）把该单占用的追溯码置 SOLD 一次。
 * 已 SOLD 的码（开单时录入或已处理）不重复写事件。
 */
export async function markSaleBillTraceCodesSoldOnConn(
  conn: PoolConnection,
  params: {
    tenantId: string;
    billNo: string;
    storeId: number;
    operatorId: number | null;
    operatorName: string | null;
  },
): Promise<string[]> {
  const { tenantId, billNo, storeId, operatorId, operatorName } = params;
  const [rows] = await conn.query<TraceCodeRow[]>(
    `SELECT id, trace_code, sku_id, sku_name, code_mode, current_status, expiry_date, fraud_alert,
            sale_bill_no, sale_bill_occupied_at
       FROM t_trace_code WHERE tenant_id = ? AND sale_bill_no = ? FOR UPDATE`,
    [tenantId, billNo],
  );
  const sold: string[] = [];
  for (const row of rows ?? []) {
    if (row.current_status === "SOLD") continue;
    const fromStatus = row.current_status;
    await conn.execute(
      `UPDATE t_trace_code
          SET current_status = 'SOLD', current_location = ?, version = version + 1, updated_at = NOW()
        WHERE trace_code = ? AND tenant_id = ?`,
      [billNo, row.trace_code, tenantId],
    );
    await conn.execute(
      `INSERT INTO t_trace_event_log
         (trace_code, event_type, from_status, to_status, operator_type, operator_id, operator_name,
          store_id, location, remark, tenant_id)
       VALUES (?, 'SOLD', ?, 'SOLD', 'STORE', ?, ?, ?, ?, ?, ?)`,
      [
        row.trace_code,
        fromStatus,
        operatorId ?? null,
        operatorName ?? "",
        storeId,
        billNo,
        `销售单出库: ${billNo}`,
        tenantId,
      ],
    );
    sold.push(row.trace_code);
  }
  return sold;
}

// ─── 五个履约动作 ──────────────────────────────────────────

async function runAction(
  billNo: string,
  actor: FulfillmentActor,
  action: FulfillmentAction,
  exec: (ctx: {
    conn: PoolConnection;
    bill: BillRow;
    tasks: SaleNotificationTask[];
  }) => Promise<{ bill: BillRow; notifications: FulfillmentNotificationInfo[] }>,
): Promise<FulfillmentActionResult> {
  const out = await transaction(async (conn) => {
    const bill = await loadBillForUpdate(conn, billNo, actor.tenantId);
    if (!bill) throw new AppError("销售单不存在", 404);
    assertSaleBillStoreAccess(actor, Number(bill.store_id));
    assertActionActor(actor, action, bill);
    const evalResult = evaluateFulfillmentAction(action, bill.fulfillment_status);
    if (evalResult.idempotent) {
      return { result: buildResult(bill, true, []), tasks: [] as SaleNotificationTask[] };
    }
    const tasks: SaleNotificationTask[] = [];
    const done = await exec({ conn, bill, tasks });
    return {
      result: buildResult(done.bill, false, done.notifications),
      tasks,
    };
  });
  if (out.tasks.length > 0) await dispatchSaleNotifications(out.tasks);
  return out.result;
}

async function reloadBill(conn: PoolConnection, id: number): Promise<BillRow> {
  const [rows] = await conn.query<BillRow[]>(
    `SELECT id, bill_no, store_id, business_status, collection_status, receivable_amount, received_amount,
            fulfillment_status, operator_id, delivery_person_id, delivery_person_name, delivery_person_phone,
            warehouse_received_at, picking_completed_at, delivery_assigned_at, delivery_started_at, delivered_at,
            warehouse_operator_id, picker_operator_id, dispatcher_id, delivery_remark
       FROM t_sale_bill WHERE id = ?`,
    [id],
  );
  const bill = (rows ?? [])[0];
  if (!bill) throw new AppError("销售单不存在", 404);
  return bill;
}

async function writeStageEvent(
  conn: PoolConnection,
  params: {
    tenantId: string;
    storeId: number;
    billNo: string;
    stage: "WAREHOUSE_PENDING" | "PICKING" | "DELIVERY_PENDING" | "DELIVERY_ASSIGNED" | "DELIVERING" | "COLLECTION_PENDING" | "COMPLETED";
    businessStatus: string;
    actor: FulfillmentActor;
    upstreamBizKey: string;
    statusReason: string;
  },
): Promise<void> {
  await appendOrderProgressEvent(conn, saleBillEvent({
    tenantId: params.tenantId,
    storeId: params.storeId,
    billNo: params.billNo,
    businessStage: params.stage,
    businessStatus: params.businessStatus,
    actorType: "user",
    actorId: params.actor.userId,
    upstreamBizKey: params.upstreamBizKey,
    statusReason: params.statusReason,
    at: new Date(),
  }));
}

/** 仓库收单/开始拣货：WAREHOUSE_PENDING → PICKING */
export async function receiveSaleBill(params: {
  billNo: string;
  actor: FulfillmentActor;
}): Promise<FulfillmentActionResult> {
  const { billNo, actor } = params;
  return runAction(billNo, actor, "receive", async ({ conn, bill }) => {
    await conn.execute(
      `UPDATE t_sale_bill
          SET fulfillment_status = 'PICKING', warehouse_received_at = NOW(), warehouse_operator_id = ?, updated_at = NOW()
        WHERE id = ? AND tenant_id = ?`,
      [actor.userId, bill.id, actor.tenantId],
    );
    const updated = await reloadBill(conn, bill.id);
    await writeStageEvent(conn, {
      tenantId: actor.tenantId, storeId: Number(bill.store_id), billNo,
      stage: "PICKING", businessStatus: updated.business_status, actor,
      upstreamBizKey: `${billNo}:PICKING`, statusReason: "仓库已收单，开始拣货",
    });
    return { bill: updated, notifications: [] };
  });
}

/** 拣货完成并录入追溯码：PICKING → DELIVERY_PENDING */
export async function completeSaleBillPicking(params: {
  billNo: string;
  actor: FulfillmentActor;
  traceCodes?: TraceCodeGroupInput[];
}): Promise<FulfillmentActionResult> {
  const { billNo, actor, traceCodes } = params;
  return runAction(billNo, actor, "completePicking", async ({ conn, bill, tasks }) => {
    const [items] = await conn.query<ItemRow[]>(
      `SELECT id, sku_id, sku_name, total_bottle_qty, trace_codes, trace_required
         FROM t_sale_bill_item WHERE bill_no = ? AND tenant_id = ? ORDER BY id`,
      [billNo, actor.tenantId],
    );
    await validateAndAllocateTraceCodes(conn, {
      tenantId: actor.tenantId,
      billId: bill.id,
      billNo,
      storeId: Number(bill.store_id),
      operatorId: actor.userId,
      operatorName: actor.realName ?? actor.username ?? "",
      items: items ?? [],
      groups: traceCodes ?? [],
    });
    await conn.execute(
      `UPDATE t_sale_bill
          SET fulfillment_status = 'DELIVERY_PENDING', picking_completed_at = NOW(), picker_operator_id = ?, updated_at = NOW()
        WHERE id = ? AND tenant_id = ?`,
      [actor.userId, bill.id, actor.tenantId],
    );
    const updated = await reloadBill(conn, bill.id);
    await writeStageEvent(conn, {
      tenantId: actor.tenantId, storeId: Number(bill.store_id), billNo,
      stage: "DELIVERY_PENDING", businessStatus: updated.business_status, actor,
      upstreamBizKey: `${billNo}:DELIVERY_PENDING`, statusReason: "拣货完成，待配送派单",
    });

    // 通知同租户同门店的 STORE_MANAGER / STORE_ADMIN 进入调度；无则回落开单人并保留原因
    let recipients = await findActiveUsersByRolesInStore(conn, actor.tenantId, Number(bill.store_id), ["STORE_MANAGER", "STORE_ADMIN"]);
    let fallbackReason: string | null = null;
    if (recipients.length === 0) {
      const creator = await findActiveUserById(conn, actor.tenantId, Number(bill.operator_id));
      if (creator) {
        recipients = [creator];
        fallbackReason = "本门店无有效 STORE_MANAGER/STORE_ADMIN，回落开单人";
      }
    }
    const infos: FulfillmentNotificationInfo[] = [];
    const suffix = fallbackReason ? `（接收人兜底：${fallbackReason}）` : "";
    for (const r of recipients) {
      const task = await insertStageNotification(conn, {
        tenantId: actor.tenantId, billId: bill.id, billNo, stage: "DELIVERY_PENDING",
        recipientId: r.id, title: "销售单待配送派单",
        content: `销售单 ${billNo} 已拣货完成，请安排配送员并派单。${suffix}`,
      });
      if (task) {
        tasks.push(task);
        infos.push(emptyNotificationInfo(task, fallbackReason));
      }
    }
    return { bill: updated, notifications: infos };
  });
}

function assertValidDeliveryPerson(user: DeliveryUserRow | undefined, bill: BillRow): DeliveryUserRow {
  if (!user || Number(user.status) !== 1) {
    throw new AppError("配送员不存在或已停用", 400);
  }
  if (user.store_id != null && Number(user.store_id) !== Number(bill.store_id)) {
    throw new AppError("配送员不属于该销售单门店", 400);
  }
  return user;
}

/** 配送派单到人：DELIVERY_PENDING → DELIVERY_ASSIGNED */
export async function assignSaleBillDelivery(params: {
  billNo: string;
  actor: FulfillmentActor;
  deliveryPersonId: number;
  deliveryRemark?: string;
}): Promise<FulfillmentActionResult> {
  const { billNo, actor, deliveryPersonId, deliveryRemark } = params;
  return runAction(billNo, actor, "assignDelivery", async ({ conn, bill, tasks }) => {
    const [users] = await conn.query<DeliveryUserRow[]>(
      `SELECT id, real_name, mobile, store_id, status FROM t_sys_user WHERE id = ? AND tenant_id = ? LIMIT 1`,
      [deliveryPersonId, actor.tenantId],
    );
    const user = assertValidDeliveryPerson((users ?? [])[0], bill);
    await conn.execute(
      `UPDATE t_sale_bill
          SET fulfillment_status = 'DELIVERY_ASSIGNED', delivery_assigned_at = NOW(), dispatcher_id = ?,
              delivery_person_id = ?, delivery_person_name = ?, delivery_person_phone = ?,
              delivery_remark = ?, updated_at = NOW()
        WHERE id = ? AND tenant_id = ?`,
      [
        actor.userId, user.id, user.real_name ?? null, user.mobile ?? null,
        deliveryRemark ?? null, bill.id, actor.tenantId,
      ],
    );
    const updated = await reloadBill(conn, bill.id);
    await writeStageEvent(conn, {
      tenantId: actor.tenantId, storeId: Number(bill.store_id), billNo,
      stage: "DELIVERY_ASSIGNED", businessStatus: updated.business_status, actor,
      upstreamBizKey: `${billNo}:DELIVERY_ASSIGNED`,
      statusReason: `配送已派单给 ${user.real_name ?? user.id}`,
    });
    const infos: FulfillmentNotificationInfo[] = [];
    const task = await insertStageNotification(conn, {
      tenantId: actor.tenantId, billId: bill.id, billNo, stage: "DELIVERY_ASSIGNED",
      recipientId: Number(user.id), title: "配送派单通知",
      content: `销售单 ${billNo} 已派单给你，请及时接单并配送。${deliveryRemark ? `备注：${deliveryRemark}` : ""}`,
    });
    if (task) {
      tasks.push(task);
      infos.push(emptyNotificationInfo(task, null));
    }
    return { bill: updated, notifications: infos };
  });
}

/** 配送员接单/开始配送：DELIVERY_ASSIGNED → DELIVERING */
export async function startSaleBillDelivery(params: {
  billNo: string;
  actor: FulfillmentActor;
}): Promise<FulfillmentActionResult> {
  const { billNo, actor } = params;
  return runAction(billNo, actor, "startDelivery", async ({ conn, bill }) => {
    await conn.execute(
      `UPDATE t_sale_bill SET fulfillment_status = 'DELIVERING', delivery_started_at = NOW(), updated_at = NOW()
        WHERE id = ? AND tenant_id = ?`,
      [bill.id, actor.tenantId],
    );
    const updated = await reloadBill(conn, bill.id);
    await writeStageEvent(conn, {
      tenantId: actor.tenantId, storeId: Number(bill.store_id), billNo,
      stage: "DELIVERING", businessStatus: updated.business_status, actor,
      upstreamBizKey: `${billNo}:DELIVERING`, statusReason: "配送员已接单，开始配送",
    });
    return { bill: updated, notifications: [] };
  });
}

/** 配送送达：DELIVERING → COLLECTION_PENDING（已全额收款则直接 COMPLETED） */
export async function completeSaleBillDelivery(params: {
  billNo: string;
  actor: FulfillmentActor;
}): Promise<FulfillmentActionResult> {
  const { billNo, actor } = params;
  return runAction(billNo, actor, "completeDelivery", async ({ conn, bill, tasks }) => {
    const fullPaid = isSaleBillFullyCollected({
      collectionStatus: bill.collection_status,
      receivableAmount: bill.receivable_amount,
      receivedAmount: bill.received_amount,
    });
    const nextStage = fullPaid ? "COMPLETED" : "COLLECTION_PENDING";
    const nextBusinessStatus = fullPaid ? "COMPLETED" : bill.business_status;
    await conn.execute(
      `UPDATE t_sale_bill
          SET fulfillment_status = ?, business_status = ?, delivered_at = NOW(), updated_at = NOW()
        WHERE id = ? AND tenant_id = ?`,
      [nextStage, nextBusinessStatus, bill.id, actor.tenantId],
    );
    const updated = await reloadBill(conn, bill.id);
    await writeStageEvent(conn, {
      tenantId: actor.tenantId, storeId: Number(bill.store_id), billNo,
      stage: nextStage, businessStatus: updated.business_status, actor,
      upstreamBizKey: `${billNo}:${nextStage}`,
      statusReason: fullPaid ? "已送达且已全额收款，销售单完成" : "已送达，待收款",
    });

    // 通知开单人/收款人；开单人无效则回落配送员并保留兜底原因
    let recipients: EligibleUser[] = [];
    let fallbackReason: string | null = null;
    const creator = await findActiveUserById(conn, actor.tenantId, Number(bill.operator_id));
    if (creator) {
      recipients = [creator];
    } else if (bill.delivery_person_id != null) {
      const dp = await findActiveUserById(conn, actor.tenantId, Number(bill.delivery_person_id));
      if (dp) {
        recipients = [dp];
        fallbackReason = "开单人无效，回落配送员";
      }
    }
    const infos: FulfillmentNotificationInfo[] = [];
    const suffix = fallbackReason ? `（接收人兜底：${fallbackReason}）` : "";
    for (const r of recipients) {
      const task = await insertStageNotification(conn, {
        tenantId: actor.tenantId, billId: bill.id, billNo, stage: nextStage,
        recipientId: r.id,
        title: "销售单已送达",
        content: fullPaid
          ? `销售单 ${billNo} 已送达且已全额收款，订单已完成。${suffix}`
          : `销售单 ${billNo} 已送达客户，待收款。${suffix}`,
      });
      if (task) {
        tasks.push(task);
        infos.push(emptyNotificationInfo(task, fallbackReason));
      }
    }
    return { bill: updated, notifications: infos };
  });
}

// ─── 只读查询 ──────────────────────────────────────────────

/** 销售单履约详情 + 事件轨迹（租户/门店隔离） */
export async function getSaleFulfillmentDetail(billNo: string, actor: FulfillmentActor) {
  const bill = await queryOneWithTenant<BillRow>(
    `SELECT b.id, b.bill_no, b.store_id, b.customer_id, b.customer_name, b.customer_mobile, b.customer_type,
            b.sale_type, b.business_status, b.collection_status, b.receivable_amount, b.received_amount,
            b.unreceived_amount, b.fulfillment_status, b.operator_id, b.operator_name,
            b.warehouse_received_at, b.picking_completed_at, b.delivery_assigned_at, b.delivery_started_at,
            b.delivered_at, b.warehouse_operator_id, b.picker_operator_id, b.dispatcher_id,
            b.delivery_person_id, b.delivery_person_name, b.delivery_person_phone, b.delivery_remark,
            b.remark, b.created_at, b.updated_at
       FROM t_sale_bill b WHERE b.bill_no = ? AND b.tenant_id = ?`,
    [billNo, actor.tenantId],
    actor.tenantId,
  );
  if (!bill) throw new AppError("销售单不存在", 404);
  assertSaleBillStoreAccess(actor, Number(bill.store_id));
  const items = await queryWithTenant<ItemRow>(
    `SELECT id, sku_id, sku_name, sku_spec, unit, barcode, box_qty, bottle_qty, total_bottle_qty,
            unit_price, price_type, subtotal_amount, item_remark, item_discount, trace_codes, trace_required
       FROM t_sale_bill_item WHERE bill_no = ? AND tenant_id = ? ORDER BY id`,
    [billNo, actor.tenantId],
    actor.tenantId,
  );
  const events = await queryWithTenant<EventRow>(
    `SELECT progress_seq, event_name, business_stage, business_status, status_reason,
            actor_type, actor_id, started_at, ended_at, created_at
       FROM t_order_progress_event
      WHERE tenant_id = ? AND order_family = 'sale_bill' AND order_no = ?
      ORDER BY progress_seq ASC`,
    [actor.tenantId, billNo],
    actor.tenantId,
  );
  return {
    bill: { ...bill, fulfillmentStatusLabel: bill.fulfillment_status ? FULFILLMENT_STAGE_LABELS[bill.fulfillment_status] ?? null : null },
    items: (items ?? []).map((it) => ({ ...it, traceCodes: parseTraceCodes(it.trace_codes) })),
    events: events ?? [],
  };
}

/** 按履约状态/门店/配送员查询待办列表（只读，租户/门店隔离；历史 NULL 不进入队列） */
export async function listSaleFulfillmentQueue(
  actor: FulfillmentActor,
  params: {
    fulfillmentStatus?: string | null;
    storeId?: number | null;
    deliveryPersonId?: number | null;
    page?: number;
    pageSize?: number;
  },
) {
  const page = params.page && params.page > 0 ? params.page : 1;
  const pageSize = params.pageSize && params.pageSize > 0 ? Math.min(params.pageSize, 100) : 20;
  const offset = (page - 1) * pageSize;
  let status = params.fulfillmentStatus ? String(params.fulfillmentStatus) : null;
  if (status && !(SALE_FULFILLMENT_STAGES as readonly string[]).includes(status)) {
    throw new AppError(`fulfillmentStatus 非法：${status}`, 400);
  }
  let storeId = params.storeId ?? null;
  if (!hasTenantWideRole(actor)) {
    if (actor.storeId == null) throw new AppError("缺少门店上下文，禁止查询履约队列", 403);
    if (storeId != null && Number(storeId) !== Number(actor.storeId)) {
      throw new AppError("无权查询其他门店履约队列", 403);
    }
    storeId = Number(actor.storeId);
  }
  const deliveryPersonId = params.deliveryPersonId ?? null;
  const where: string[] = ["tenant_id = ?"];
  const args: unknown[] = [actor.tenantId];
  // 默认只查纳入履约的单；NULL 历史单不进入待办队列
  if (status) { where.push("fulfillment_status = ?"); args.push(status); }
  else { where.push("fulfillment_status IS NOT NULL"); }
  if (storeId != null) { where.push("store_id = ?"); args.push(storeId); }
  if (deliveryPersonId != null) { where.push("delivery_person_id = ?"); args.push(deliveryPersonId); }
  const whereSql = where.join(" AND ");
  const records = await queryWithTenant<QueueRow>(
    `SELECT bill_no, store_id, customer_name, business_status, collection_status, fulfillment_status,
            receivable_amount, received_amount, delivery_person_id, delivery_person_name, delivery_remark,
            operator_id, created_at, updated_at
       FROM t_sale_bill WHERE ${whereSql}
      ORDER BY id DESC LIMIT ? OFFSET ?`,
    [...args, pageSize, offset],
    actor.tenantId,
  );
  const totalRow = await queryOneWithTenant<CountRow>(
    `SELECT COUNT(*) AS total FROM t_sale_bill WHERE ${whereSql}`,
    args,
    actor.tenantId,
  );
  return {
    total: Number(totalRow?.total ?? 0),
    page,
    pageSize,
    records: (records ?? []).map((r) => ({
      ...r,
      fulfillmentStatusLabel: FULFILLMENT_STAGE_LABELS[r.fulfillment_status] ?? null,
    })),
  };
}

/** 供收款链路判断：当前履约状态是否能写进进度事件阶段 */
export function fulfillmentStageForPaymentEvent(
  fulfillmentStatus: string | null | undefined,
  paymentSettled: boolean,
): "CREATED" | "COMPLETED" | "WAREHOUSE_PENDING" | "PICKING" | "DELIVERY_PENDING" | "DELIVERY_ASSIGNED" | "DELIVERING" | "COLLECTION_PENDING" {
  if (!fulfillmentStatus || fulfillmentStatus === "NOT_TRACKED") {
    return paymentSettled ? "COMPLETED" : "CREATED";
  }
  if (paymentSettled && fulfillmentStatus === "COLLECTION_PENDING") return "COMPLETED";
  if (FULFILLMENT_EVENT_STAGES.has(fulfillmentStatus)) {
    return fulfillmentStatus as "WAREHOUSE_PENDING" | "PICKING" | "DELIVERY_PENDING" | "DELIVERY_ASSIGNED" | "DELIVERING" | "COLLECTION_PENDING";
  }
  if (fulfillmentStatus === "COMPLETED" && paymentSettled) return "COMPLETED";
  return "CREATED";
}

export const SALE_FULFILLMENT_STAGE_VALUES = STAGES;
