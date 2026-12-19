/**
 * 销售单统一履约状态机 · 常量与纯函数（MS-TOTAL-SALE-FULFILLMENT-FLOW-01）
 *
 * 唯一契约：projects/ms/design/MS-SALE-FULFILLMENT-FLOW-CONTRACT-v1.md
 * 状态机：
 *   WAREHOUSE_PENDING → PICKING → DELIVERY_PENDING → DELIVERY_ASSIGNED → DELIVERING
 *   → COLLECTION_PENDING → COMPLETED（VOIDED 仅仓库收单前可作废）
 * 历史存量：fulfillment_status = NULL / NOT_TRACKED，不进入待仓库队列。
 */
import { AppError } from "./app-error";

export const SALE_FULFILLMENT_STAGES = [
  "WAREHOUSE_PENDING",
  "PICKING",
  "DELIVERY_PENDING",
  "DELIVERY_ASSIGNED",
  "DELIVERING",
  "COLLECTION_PENDING",
  "COMPLETED",
  "VOIDED",
] as const;

export type SaleFulfillmentStage = (typeof SALE_FULFILLMENT_STAGES)[number];

/** 履约流转顺序（VOIDED 仅允许仓库收单前，不参与顺序推进） */
export const FULFILLMENT_STAGE_ORDER: Record<string, number> = {
  WAREHOUSE_PENDING: 1,
  PICKING: 2,
  DELIVERY_PENDING: 3,
  DELIVERY_ASSIGNED: 4,
  DELIVERING: 5,
  COLLECTION_PENDING: 6,
  COMPLETED: 7,
};

export const FULFILLMENT_STAGE_LABELS: Record<string, string> = {
  WAREHOUSE_PENDING: "待仓库收单",
  PICKING: "拣货中",
  DELIVERY_PENDING: "待配送派单",
  DELIVERY_ASSIGNED: "已派单待接单",
  DELIVERING: "配送中",
  COLLECTION_PENDING: "已送达待收款",
  COMPLETED: "已完成",
  VOIDED: "已作废",
};

export type FulfillmentAction =
  | "receive"
  | "completePicking"
  | "assignDelivery"
  | "startDelivery"
  | "completeDelivery";

/** 动作执行前必须处于的履约阶段（前置阶段） */
export const ACTION_REQUIRED_STAGE: Record<FulfillmentAction, SaleFulfillmentStage> = {
  receive: "WAREHOUSE_PENDING",
  completePicking: "PICKING",
  assignDelivery: "DELIVERY_PENDING",
  startDelivery: "DELIVERY_ASSIGNED",
  completeDelivery: "DELIVERING",
};

/** 动作成功后进入的阶段（completeDelivery 可能直接 COMPLETED，由调用方按收款真值判定） */
export const ACTION_RESULT_STAGE: Record<Exclude<FulfillmentAction, "completeDelivery">, SaleFulfillmentStage> = {
  receive: "PICKING",
  completePicking: "DELIVERY_PENDING",
  assignDelivery: "DELIVERY_ASSIGNED",
  startDelivery: "DELIVERING",
};

/** 各动作允许的角色（租户/门店隔离另行强制；SUPER_ADMIN/OPERATION_ADMIN 在判断内放行） */
export const FULFILLMENT_ACTION_ROLES: Record<FulfillmentAction, readonly string[]> = {
  receive: ["WAREHOUSE_STAFF", "STORE_MANAGER", "STORE_ADMIN", "STORE_OPERATOR"],
  completePicking: ["WAREHOUSE_STAFF", "STORE_MANAGER", "STORE_ADMIN", "STORE_OPERATOR"],
  assignDelivery: ["STORE_MANAGER", "STORE_ADMIN"],
  startDelivery: ["STORE_MANAGER", "STORE_ADMIN"],
  completeDelivery: ["STORE_MANAGER", "STORE_ADMIN"],
};

/** 租户级管理角色（不受门店归属限制） */
export const TENANT_WIDE_ROLES: readonly string[] = ["SUPER_ADMIN", "OPERATION_ADMIN"];

export interface FulfillmentActor {
  userId: number;
  username?: string | null;
  realName?: string | null;
  roles: string[];
  tenantId: string;
  storeId?: number | null;
}

export function hasTenantWideRole(actor: FulfillmentActor): boolean {
  return actor.roles.some((r) => TENANT_WIDE_ROLES.includes(r));
}

export function hasFulfillmentRole(actor: FulfillmentActor, action: FulfillmentAction): boolean {
  if (hasTenantWideRole(actor)) return true;
  return actor.roles.some((r) => FULFILLMENT_ACTION_ROLES[action].includes(r));
}

/** 门店隔离：非租户级用户只能操作本门店单据；返回是否可访问 */
export function canAccessSaleBillStore(actor: FulfillmentActor, storeId: number): boolean {
  if (hasTenantWideRole(actor)) return true;
  if (actor.storeId == null) return false;
  return Number(actor.storeId) === Number(storeId);
}

export function assertFulfillmentRole(actor: FulfillmentActor, action: FulfillmentAction): void {
  if (!hasFulfillmentRole(actor, action)) {
    throw new AppError("无权限执行该履约动作", 403);
  }
}

export function assertSaleBillStoreAccess(actor: FulfillmentActor, storeId: number): void {
  if (!canAccessSaleBillStore(actor, storeId)) {
    throw new AppError("无权访问该门店销售单", 403);
  }
}

/** 稳定阶段排序（未知/null 返回 0） */
export function fulfillmentStageRank(stage: string | null | undefined): number {
  if (!stage) return 0;
  return FULFILLMENT_STAGE_ORDER[stage] ?? 0;
}

/**
 * 动作前置判定：
 * - 当前为 null / NOT_TRACKED → 409（历史销售单未纳入履约）
 * - 当前 VOIDED → 409
 * - 当前阶段早于前置阶段 → 409（禁止跳阶段）
 * - 当前阶段 >= 动作结果阶段 → idempotent=true（重复调用返回当前状态，不再写事件/通知）
 * - 当前阶段 == 前置阶段 → 可执行
 */
export function evaluateFulfillmentAction(
  action: FulfillmentAction,
  currentStage: string | null | undefined,
): { idempotent: boolean } {
  if (!currentStage || currentStage === "NOT_TRACKED") {
    throw new AppError("该销售单为历史存量单，未纳入履约流程", 409);
  }
  if (currentStage === "VOIDED") {
    throw new AppError("销售单已作废，不能继续履约", 409);
  }
  const required = ACTION_REQUIRED_STAGE[action];
  const requiredRank = fulfillmentStageRank(required);
  const currentRank = fulfillmentStageRank(currentStage);
  if (currentRank === 0) {
    throw new AppError(`销售单履约状态非法：${currentStage}`, 409);
  }
  if (currentRank < requiredRank) {
    throw new AppError(`当前履约状态为 ${currentStage}，不能执行该动作（需先到 ${required}）`, 409);
  }
  if (currentRank > requiredRank) {
    // 动作已经完成（或已推进到更后阶段）→ 幂等返回当前状态
    return { idempotent: true };
  }
  return { idempotent: false };
}

/** 收款是否已全额收齐（含 0 元单） */
export function isSaleBillFullyCollected(params: {
  collectionStatus: string | null | undefined;
  receivableAmount: number | string | null | undefined;
  receivedAmount: number | string | null | undefined;
}): boolean {
  if (params.collectionStatus === "PAID") return true;
  const receivable = Number(params.receivableAmount ?? 0);
  const received = Number(params.receivedAmount ?? 0);
  if (!Number.isFinite(receivable) || !Number.isFinite(received)) return false;
  return receivable <= 0 ? true : received >= receivable;
}
