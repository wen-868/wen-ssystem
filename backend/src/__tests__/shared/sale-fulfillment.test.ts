/**
 * MS-TOTAL-SALE-FULFILLMENT-FLOW-01 · 销售单统一履约状态机纯函数测试
 */
import { describe, it, expect } from "vitest";
import {
  SALE_FULFILLMENT_STAGES,
  evaluateFulfillmentAction,
  assertFulfillmentRole,
  assertSaleBillStoreAccess,
  hasFulfillmentRole,
  canAccessSaleBillStore,
  isSaleBillFullyCollected,
  fulfillmentStageRank,
  type FulfillmentActor,
  type FulfillmentAction,
} from "../../shared/sale-fulfillment";
import { AppError } from "../../shared/app-error";

const actor = (roles: string[], storeId: number | null = 1): FulfillmentActor => ({
  userId: 7, username: "u", realName: "测试用户", roles, tenantId: "t1", storeId,
});

function expectStatus(fn: () => unknown, status: number, msgPart?: string) {
  try {
    fn();
  } catch (e) {
    expect(e).toBeInstanceOf(AppError);
    expect((e as AppError).statusCode).toBe(status);
    if (msgPart) expect((e as AppError).message).toContain(msgPart);
    return;
  }
  throw new Error("expected throw");
}

describe("sale-fulfillment 状态机值域与顺序", () => {
  it("值域固定且互斥（8 个阶段）", () => {
    expect([...SALE_FULFILLMENT_STAGES]).toEqual([
      "WAREHOUSE_PENDING", "PICKING", "DELIVERY_PENDING", "DELIVERY_ASSIGNED",
      "DELIVERING", "COLLECTION_PENDING", "COMPLETED", "VOIDED",
    ]);
    expect(new Set(SALE_FULFILLMENT_STAGES).size).toBe(8);
  });

  it("阶段顺序递增：WAREHOUSE_PENDING < PICKING < ... < COMPLETED，VOIDED 不入顺序", () => {
    const ranks = ["WAREHOUSE_PENDING", "PICKING", "DELIVERY_PENDING", "DELIVERY_ASSIGNED", "DELIVERING", "COLLECTION_PENDING", "COMPLETED"]
      .map((s) => fulfillmentStageRank(s));
    for (let i = 1; i < ranks.length; i++) expect(ranks[i]).toBeGreaterThan(ranks[i - 1]);
    expect(fulfillmentStageRank("VOIDED")).toBe(0);
  });
});

describe("evaluateFulfillmentAction · 严格前置 / 跳阶段必拒 / 重复幂等", () => {
  const chain: Array<{ action: FulfillmentAction; prior: string; result: string }> = [
    { action: "receive", prior: "WAREHOUSE_PENDING", result: "PICKING" },
    { action: "completePicking", prior: "PICKING", result: "DELIVERY_PENDING" },
    { action: "assignDelivery", prior: "DELIVERY_PENDING", result: "DELIVERY_ASSIGNED" },
    { action: "startDelivery", prior: "DELIVERY_ASSIGNED", result: "DELIVERING" },
    { action: "completeDelivery", prior: "DELIVERING", result: "COLLECTION_PENDING" },
  ];

  it.each(chain)("$action 在前置阶段 $prior 可执行，在结果阶段 $result 幂等", ({ action, prior, result }) => {
    expect(evaluateFulfillmentAction(action, prior)).toEqual({ idempotent: false });
    expect(evaluateFulfillmentAction(action, result)).toEqual({ idempotent: true });
  });

  it.each(chain)("$action 跳阶段（早于前置 $prior）必拒 409", ({ action, prior }) => {
    const priorRank = fulfillmentStageRank(prior);
    for (const stage of SALE_FULFILLMENT_STAGES) {
      if (fulfillmentStageRank(stage) === 0 || fulfillmentStageRank(stage) >= priorRank) continue;
      expectStatus(() => evaluateFulfillmentAction(action, stage), 409);
    }
  });

  it("历史存量 NULL / NOT_TRACKED 不能推进（409）", () => {
    expectStatus(() => evaluateFulfillmentAction("receive", null), 409);
    expectStatus(() => evaluateFulfillmentAction("receive", "NOT_TRACKED"), 409);
  });

  it("VOIDED 后不能继续任何履约动作（409）", () => {
    for (const { action } of chain) {
      expectStatus(() => evaluateFulfillmentAction(action, "VOIDED"), 409);
    }
  });

  it("completeDelivery 在 COLLECTION_PENDING / COMPLETED 重复调用幂等，不重复写事件", () => {
    expect(evaluateFulfillmentAction("completeDelivery", "COLLECTION_PENDING")).toEqual({ idempotent: true });
    expect(evaluateFulfillmentAction("completeDelivery", "COMPLETED")).toEqual({ idempotent: true });
  });
});

describe("角色与门店隔离", () => {
  it("WAREHOUSE_STAFF 可收单/拣货，不可派单", () => {
    const a = actor(["WAREHOUSE_STAFF"]);
    expect(hasFulfillmentRole(a, "receive")).toBe(true);
    expect(hasFulfillmentRole(a, "completePicking")).toBe(true);
    expect(hasFulfillmentRole(a, "assignDelivery")).toBe(false);
    expectStatus(() => assertFulfillmentRole(a, "assignDelivery"), 403);
  });

  it("STORE_MANAGER 可派单/配送；SALES_STAFF / READONLY 无履约写权限", () => {
    const mgr = actor(["STORE_MANAGER"]);
    expect(hasFulfillmentRole(mgr, "assignDelivery")).toBe(true);
    expect(hasFulfillmentRole(mgr, "startDelivery")).toBe(true);
    expect(hasFulfillmentRole(actor(["SALES_STAFF"]), "receive")).toBe(false);
    expect(hasFulfillmentRole(actor(["READONLY"]), "completePicking")).toBe(false);
    expectStatus(() => assertFulfillmentRole(actor(["READONLY"]), "receive"), 403);
  });

  it("SUPER_ADMIN / OPERATION_ADMIN 租户级角色全动作放行且不受门店限制", () => {
    for (const r of ["SUPER_ADMIN", "OPERATION_ADMIN"]) {
      const a = actor([r], 9);
      expect(hasFulfillmentRole(a, "assignDelivery")).toBe(true);
      expect(canAccessSaleBillStore(a, 1)).toBe(true);
      expect(() => assertSaleBillStoreAccess(a, 1)).not.toThrow();
    }
  });

  it("同门店可访问；跨门店 403；无门店上下文 403", () => {
    expect(canAccessSaleBillStore(actor(["STORE_MANAGER"], 1), 1)).toBe(true);
    expect(canAccessSaleBillStore(actor(["STORE_MANAGER"], 1), 2)).toBe(false);
    expectStatus(() => assertSaleBillStoreAccess(actor(["STORE_MANAGER"], 1), 2), 403);
    expect(canAccessSaleBillStore(actor(["STORE_MANAGER"], null), 1)).toBe(false);
  });
});

describe("收款完成判定", () => {
  it("PAID 或 已收>=应收 或 0 元单 视为全额收齐；部分收款为 false", () => {
    expect(isSaleBillFullyCollected({ collectionStatus: "PAID", receivableAmount: 100, receivedAmount: 100 })).toBe(true);
    expect(isSaleBillFullyCollected({ collectionStatus: "UNPAID", receivableAmount: 100, receivedAmount: 100 })).toBe(true);
    expect(isSaleBillFullyCollected({ collectionStatus: "PARTIAL", receivableAmount: 100, receivedAmount: 60 })).toBe(false);
    expect(isSaleBillFullyCollected({ collectionStatus: "UNPAID", receivableAmount: 0, receivedAmount: 0 })).toBe(true);
  });
});
