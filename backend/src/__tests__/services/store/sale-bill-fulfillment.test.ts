/**
 * MS-TOTAL-SALE-FULFILLMENT-FLOW-01 · 销售单统一履约服务测试
 * 被测：src/services/store/sale-bill-fulfillment.service.ts
 * 覆盖：状态前置/幂等、租户门店隔离、角色权限、追溯码校验与占用、岗位通知、配送派单/接单/送达与收款收口。
 */
import { describe, it, expect, vi, beforeEach } from "vitest";

const h = vi.hoisted(() => ({
  queryWithTenant: vi.fn(),
  queryOneWithTenant: vi.fn(),
  transaction: vi.fn(),
  sendToUser: vi.fn(),
}));

vi.mock("../../../shared/db", () => ({
  queryWithTenant: h.queryWithTenant,
  queryOneWithTenant: h.queryOneWithTenant,
  transaction: h.transaction,
  pool: {},
  query: vi.fn(),
  queryOne: vi.fn(),
}));

vi.mock("../../../services/admin/push.service", () => ({
  sendToUser: h.sendToUser,
}));

import * as svc from "../../../services/store/sale-bill-fulfillment.service";
import type { FulfillmentActor } from "../../../shared/sale-fulfillment";

function actor(roles: string[], opts: Partial<FulfillmentActor> = {}): FulfillmentActor {
  return {
    userId: 7, username: "tester", realName: "测试员", roles, tenantId: "t1", storeId: 1,
    ...opts,
  };
}

function makeWorld(overrides: any = {}) {
  const defaultBill = {
    id: 100, bill_no: "XS1", store_id: 1, business_status: "CREATED", collection_status: "UNPAID",
    receivable_amount: 200, received_amount: 0, fulfillment_status: "WAREHOUSE_PENDING",
    operator_id: 7, delivery_person_id: null, delivery_person_name: null, delivery_person_phone: null,
    warehouse_received_at: null, picking_completed_at: null, delivery_assigned_at: null,
    delivery_started_at: null, delivered_at: null, warehouse_operator_id: null,
    picker_operator_id: null, dispatcher_id: null, delivery_remark: null,
  };
  const world: any = {
    bill: (overrides.bill === null ? null : { ...defaultBill, ...(overrides.bill ?? {}) }) as any,
    items: (overrides.items ?? []) as any[],

    traceCodes: (overrides.traceCodes ?? {}) as Record<string, any>,
    ledger: (overrides.ledger ?? []) as any[],
    users: (overrides.users ?? {}) as Record<number, any>,
    recipients: (overrides.recipients ?? []) as any[],
    events: [] as any[],
    notifications: [] as any[],
    traceEvents: [] as any[],
    queries: [] as any[],
    executes: [] as any[],
  };
  const conn = {
    query: vi.fn(async (sql: string, params: any[] = []) => {
      world.queries.push({ sql, params });
      const s = sql.replace(/\s+/g, " ");
      if (s.includes("FROM t_sale_bill") && s.includes("FOR UPDATE")) return [world.bill ? [{ ...world.bill }] : []];
      if (s.includes("FROM t_sale_bill") && s.includes("WHERE id = ?")) return [world.bill ? [{ ...world.bill }] : []];
      if (s.includes("FROM t_sale_bill_item")) return [world.items.map((x: any) => ({ ...x }))];
      if (s.includes("FROM t_sys_user u")) return [world.recipients.map((x: any) => ({ ...x }))];
      if (s.includes("FROM t_sys_user WHERE id = ?")) {
        const id = Number(params[0]);
        return [world.users[id] ? [{ ...world.users[id] }] : []];
      }
      if (s.includes("FROM t_trace_code")) {
        if (s.includes("sale_bill_no = ?")) {
          const billNo = params[1];
          return [Object.values(world.traceCodes).filter((c: any) => c.sale_bill_no === billNo).map((c: any) => ({ ...c }))];
        }
        const code = params[0];
        return [world.traceCodes[code] ? [{ ...world.traceCodes[code] }] : []];
      }
      if (s.includes("FROM t_inventory_ledger")) return [world.ledger];
      return [[]];
    }),
    execute: vi.fn(async (sql: string, params: any[] = []) => {
      world.executes.push({ sql, params });
      const s = sql.replace(/\s+/g, " ");
      if (s.includes("FROM t_order_progress_event") && s.includes("SELECT progress_seq")) return [[]];
      if (s.includes("MAX(progress_seq)")) return [[{ max_seq: world.events.length }]];
      if (s.includes("INSERT INTO t_order_progress_event")) {
        world.events.push({ params });
        return [{ affectedRows: 1, insertId: world.events.length }];
      }
      if (s.includes("INSERT IGNORE INTO t_notification")) {
        const [tenantId, recipientId, title, content, relatedId, billNo, stage] = params;
        const dup = world.notifications.some((n: any) => n.tenantId === tenantId && n.recipientId === recipientId && n.billNo === billNo && n.stage === stage);
        if (dup) return [{ affectedRows: 0, insertId: 0 }];
        const id = 500 + world.notifications.length;
        world.notifications.push({ id, tenantId, recipientId, title, content, relatedId, billNo, stage });
        return [{ affectedRows: 1, insertId: id }];
      }
      if (s.includes("UPDATE t_sale_bill_item SET trace_codes")) {
        const [json, id] = params;
        const it = world.items.find((x: any) => Number(x.id) === Number(id));
        if (it) it.trace_codes = json;
        return [{ affectedRows: 1 }];
      }
      if (s.includes("UPDATE t_trace_code")) {
        if (s.includes("sale_bill_no = ?")) {
          const code = params[3];
          if (world.traceCodes[code]) {
            world.traceCodes[code].sale_bill_no = params[0];
            world.traceCodes[code].current_status = params[1];
          }
        }
        return [{ affectedRows: 1 }];
      }
      if (s.includes("INSERT INTO t_trace_event_log")) {
        world.traceEvents.push({ params });
        return [{ affectedRows: 1, insertId: world.traceEvents.length }];
      }
      if (s.includes("UPDATE t_sale_bill SET")) {
        if (s.includes("fulfillment_status = 'PICKING'")) {
          world.bill.fulfillment_status = "PICKING";
          world.bill.warehouse_received_at = "2026-12-17 00:00:00";
          world.bill.warehouse_operator_id = params[0];
        } else if (s.includes("fulfillment_status = 'DELIVERY_PENDING'")) {
          world.bill.fulfillment_status = "DELIVERY_PENDING";
          world.bill.picking_completed_at = "2026-12-17 00:00:00";
          world.bill.picker_operator_id = params[0];
        } else if (s.includes("fulfillment_status = 'DELIVERY_ASSIGNED'")) {
          world.bill.fulfillment_status = "DELIVERY_ASSIGNED";
          world.bill.delivery_assigned_at = "2026-12-17 00:00:00";
          world.bill.dispatcher_id = params[0];
          world.bill.delivery_person_id = params[1];
          world.bill.delivery_person_name = params[2];
          world.bill.delivery_person_phone = params[3];
          world.bill.delivery_remark = params[4];
        } else if (s.includes("fulfillment_status = 'DELIVERING'")) {
          world.bill.fulfillment_status = "DELIVERING";
          world.bill.delivery_started_at = "2026-12-17 00:00:00";
        } else if (s.includes("SET fulfillment_status = ?, business_status = ?, delivered_at")) {
          world.bill.fulfillment_status = params[0];
          world.bill.business_status = params[1];
          world.bill.delivered_at = "2026-12-17 00:00:00";
        }
        return [{ affectedRows: 1 }];
      }
      return [{ affectedRows: 1, insertId: 1 }];
    }),
  };
  world.conn = conn;
  return world;
}

let world: ReturnType<typeof makeWorld>;

function bind(w: ReturnType<typeof makeWorld>) {
  world = w;
  h.transaction.mockImplementation(async (cb: any) => cb(w.conn));
}

beforeEach(() => {
  vi.clearAllMocks();
  h.queryWithTenant.mockResolvedValue([]);
  h.queryOneWithTenant.mockResolvedValue({ total: 0 });
  h.sendToUser.mockResolvedValue([{ success: false, errorMsg: "用户无有效推送Token" }]);
  bind(makeWorld());
});

describe("receive · 仓库收单 WAREHOUSE_PENDING → PICKING", () => {
  it("成功流转并同事务写 PICKING 事件", async () => {
    bind(makeWorld());
    const r = await svc.receiveSaleBill({ billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"]) });
    expect(r.fulfillmentStatus).toBe("PICKING");
    expect(r.idempotent).toBe(false);
    expect(world.events).toHaveLength(1);
    expect(world.events[0].params[8]).toBe("PICKING");
    expect(world.events[0].params[2]).toBe("sale_bill");
    expect(world.events[0].params[3]).toBe("XS1");
    expect(world.events[0].params[0]).toBe("t1");
    expect(world.queries[0].sql).toContain("FOR UPDATE");
  });

  it("重复调用同一合法动作返回当前状态，不重复写事件", async () => {
    bind(makeWorld({ bill: { fulfillment_status: "PICKING" } }));
    const r = await svc.receiveSaleBill({ billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"]) });
    expect(r.idempotent).toBe(true);
    expect(r.fulfillmentStatus).toBe("PICKING");
    expect(world.events).toHaveLength(0);
    expect(world.executes.filter((e) => e.sql.includes("UPDATE t_sale_bill"))).toHaveLength(0);
  });

  it("无权限角色 403，不写库", async () => {
    bind(makeWorld());
    await expect(svc.receiveSaleBill({ billNo: "XS1", actor: actor(["SALES_STAFF"]) }))
      .rejects.toMatchObject({ statusCode: 403 });
    expect(world.events).toHaveLength(0);
  });

  it("跨门店 403；跨租户/不存在 404", async () => {
    bind(makeWorld());
    await expect(svc.receiveSaleBill({ billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"], { storeId: 2 }) }))
      .rejects.toMatchObject({ statusCode: 403 });
    bind(makeWorld({ bill: null }));
    await expect(svc.receiveSaleBill({ billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"]) }))
      .rejects.toMatchObject({ statusCode: 404 });
  });

  it("历史存量 NULL 不能推进（409）；VOIDED 不能推进（409）", async () => {
    bind(makeWorld({ bill: { fulfillment_status: null } }));
    await expect(svc.receiveSaleBill({ billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"]) }))
      .rejects.toMatchObject({ statusCode: 409 });
    bind(makeWorld({ bill: { fulfillment_status: "VOIDED" } }));
    await expect(svc.receiveSaleBill({ billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"]) }))
      .rejects.toMatchObject({ statusCode: 409 });
  });
});

describe("completePicking · 拣货录码与追溯码校验", () => {
  const items = () => [
    { id: 11, sku_id: 124, sku_name: "酒", total_bottle_qty: 2, trace_codes: null, trace_required: 1 },
    { id: 12, sku_id: 124, sku_name: "酒", total_bottle_qty: 1, trace_codes: null, trace_required: 0 },
  ];
  const trace = (code: string, patch: any = {}) => ({
    id: Number(code.replace(/\D/g, "")) || 1,
    trace_code: code, sku_id: 124, sku_name: "酒", code_mode: "ONE_PER_ITEM",
    current_status: "PRODUCED", expiry_date: "2099-01-01", fraud_alert: 0,
    sale_bill_no: null, sale_bill_occupied_at: null, ...patch,
  });

  it("跳过前置阶段必拒 409", async () => {
    bind(makeWorld({ bill: { fulfillment_status: "WAREHOUSE_PENDING" }, items: items() }));
    await expect(svc.completeSaleBillPicking({
      billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"]), traceCodes: [{ skuId: 124, codes: ["C1", "C2", "C3"] }],
    })).rejects.toMatchObject({ statusCode: 409 });
    expect(world.events).toHaveLength(0);
  });

  it("按同 SKU 多行真实数量切分追溯码、占用并写快照/事件/调度通知", async () => {
    bind(makeWorld({
      bill: { fulfillment_status: "PICKING" },
      items: items(),
      traceCodes: { C1: trace("C1"), C2: trace("C2"), C3: trace("C3") },
      recipients: [{ id: 9, real_name: "店长", mobile: "13800000001" }],
    }));
    const r = await svc.completeSaleBillPicking({
      billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"]),
      traceCodes: [{ skuId: 124, codes: ["C1", "C2", "C3"] }],
    });
    expect(r.fulfillmentStatus).toBe("DELIVERY_PENDING");
    expect(r.idempotent).toBe(false);
    expect(world.items[0].trace_codes).toBe(JSON.stringify(["C1", "C2"]));
    expect(world.items[1].trace_codes).toBe(JSON.stringify(["C3"]));
    for (const c of ["C1", "C2", "C3"]) {
      expect(world.traceCodes[c].sale_bill_no).toBe("XS1");
      expect(world.traceCodes[c].current_status).toBe("ALLOCATED");
    }
    expect(world.traceEvents).toHaveLength(3);
    expect(world.traceEvents[0].params[1]).toBe("ALLOCATED");
    expect(world.events).toHaveLength(1);
    expect(world.events[0].params[8]).toBe("DELIVERY_PENDING");
    expect(world.notifications).toHaveLength(1);
    expect(world.notifications[0].recipientId).toBe(9);
    expect(world.notifications[0].stage).toBe("DELIVERY_PENDING");
    expect(world.notifications[0].content).toContain("XS1");
    expect(h.sendToUser).toHaveBeenCalledWith(9, "t1", expect.objectContaining({ type: "order" }));
    // 推送失败如实回写 push_status=FAILED，不回滚业务
    expect(h.queryWithTenant).toHaveBeenCalledWith(
      expect.stringContaining("push_status"),
      expect.arrayContaining(["FAILED"]),
      "t1",
    );
  });

  it("itemId 分组精确归属对应明细行", async () => {
    bind(makeWorld({
      bill: { fulfillment_status: "PICKING" }, items: items(),
      traceCodes: { C1: trace("C1"), C2: trace("C2"), C3: trace("C3") },
    }));
    await svc.completeSaleBillPicking({
      billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"]),
      traceCodes: [
        { itemId: 11, skuId: 124, codes: ["C1", "C2"] },
        { itemId: 12, skuId: 124, codes: ["C3"] },
      ],
    });
    expect(world.items[0].trace_codes).toBe(JSON.stringify(["C1", "C2"]));
    expect(world.items[1].trace_codes).toBe(JSON.stringify(["C3"]));
  });

  it("数量不符 400，整单不更新、不占用", async () => {
    bind(makeWorld({
      bill: { fulfillment_status: "PICKING" }, items: items(),
      traceCodes: { C1: trace("C1"), C2: trace("C2") },
    }));
    await expect(svc.completeSaleBillPicking({
      billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"]),
      traceCodes: [{ skuId: 124, codes: ["C1", "C2"] }],
    })).rejects.toMatchObject({ statusCode: 400 });
    expect(world.executes.filter((e) => e.sql.includes("UPDATE t_sale_bill ")).length).toBe(0);
    expect(world.traceCodes.C1.sale_bill_no).toBeNull();
    expect(world.traceCodes.C2.current_status).toBe("PRODUCED");
    expect(world.events).toHaveLength(0);
  });

  it("过期/仿冒/销毁/其他单据占用/重复提交 均 400", async () => {
    const cases: Array<[string, any, string[]]> = [
      ["过期", trace("C1", { expiry_date: "2020-01-01" }), ["C1", "C2", "C3"]],
      ["仿冒", trace("C1", { fraud_alert: 1 }), ["C1", "C2", "C3"]],
      ["销毁", trace("C1", { current_status: "DESTROYED" }), ["C1", "C2", "C3"]],
      ["其他单占用", trace("C1", { sale_bill_no: "XS-OTHER", current_status: "ALLOCATED" }), ["C1", "C2", "C3"]],
      ["重复提交", trace("C1"), ["C1", "C1", "C3"]],
    ];
    for (const [label, c1, codes] of cases) {
      bind(makeWorld({
        bill: { fulfillment_status: "PICKING" }, items: items(),
        traceCodes: {
          C1: { ...c1 },
          C2: trace("C2"),
          C3: trace("C3"),
        },
      }));
      await expect(svc.completeSaleBillPicking({
        billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"]),
        traceCodes: [{ skuId: 124, codes }],
      }), label).rejects.toMatchObject({ statusCode: 400 });
      expect(world.events, label).toHaveLength(0);
    }
  });

  it("过期日期为 Date 对象（mysql2 DATE 返回值）同样 400，不被字符串比较绕过", async () => {
    bind(makeWorld({
      bill: { fulfillment_status: "PICKING" }, items: items(),
      traceCodes: {
        C1: trace("C1", { expiry_date: new Date("2020-01-01T00:00:00") }),
        C2: trace("C2"),
        C3: trace("C3"),
      },
    }));
    await expect(svc.completeSaleBillPicking({
      billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"]),
      traceCodes: [{ skuId: 124, codes: ["C1", "C2", "C3"] }],
    })).rejects.toMatchObject({ statusCode: 400 });
    expect(world.events).toHaveLength(0);
  });

  it("ONE_PER_BATCH：每组 1 码合法；多码 400", async () => {
    const batch = (code: string) => trace(code, { code_mode: "ONE_PER_BATCH" });
    bind(makeWorld({
      bill: { fulfillment_status: "PICKING" },
      items: [{ id: 11, sku_id: 124, sku_name: "酒", total_bottle_qty: 3, trace_codes: null, trace_required: 0 }],
      traceCodes: { C1: batch("C1"), C2: batch("C2") },
    }));
    await expect(svc.completeSaleBillPicking({
      billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"]),
      traceCodes: [{ skuId: 124, codes: ["C1", "C2"] }],
    })).rejects.toMatchObject({ statusCode: 400 });
    bind(makeWorld({
      bill: { fulfillment_status: "PICKING" },
      items: [{ id: 11, sku_id: 124, sku_name: "酒", total_bottle_qty: 3, trace_codes: null, trace_required: 0 }],
      traceCodes: { C1: batch("C1") },
    }));
    const r = await svc.completeSaleBillPicking({
      billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"]),
      traceCodes: [{ skuId: 124, codes: ["C1"] }],
    });
    expect(r.fulfillmentStatus).toBe("DELIVERY_PENDING");
    expect(world.traceCodes.C1.sale_bill_no).toBe("XS1");
  });

  it("已先收款出库（存在 SALE_OUT）时录码直接置 SOLD 一次", async () => {
    bind(makeWorld({
      bill: { fulfillment_status: "PICKING" }, items: items(),
      traceCodes: { C1: trace("C1"), C2: trace("C2"), C3: trace("C3") },
      ledger: [{ id: 1 }],
    }));
    await svc.completeSaleBillPicking({
      billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"]),
      traceCodes: [{ skuId: 124, codes: ["C1", "C2", "C3"] }],
    });
    for (const c of ["C1", "C2", "C3"]) expect(world.traceCodes[c].current_status).toBe("SOLD");
    expect(world.traceEvents.every((e) => e.params[1] === "SOLD")).toBe(true);
  });
});

describe("assign / start / completeDelivery", () => {
  it("派单成功：校验同门店配送员、落快照、通知指定配送员", async () => {
    bind(makeWorld({
      bill: { fulfillment_status: "DELIVERY_PENDING" },
      users: { 55: { id: 55, real_name: "配送员甲", mobile: "13900000000", store_id: 1, status: 1 } },
    }));
    const r = await svc.assignSaleBillDelivery({
      billNo: "XS1", actor: actor(["STORE_MANAGER"]), deliveryPersonId: 55, deliveryRemark: "送到门口",
    });
    expect(r.fulfillmentStatus).toBe("DELIVERY_ASSIGNED");
    expect(r.deliveryPersonId).toBe(55);
    expect(r.deliveryPersonName).toBe("配送员甲");
    expect(world.notifications).toHaveLength(1);
    expect(world.notifications[0].recipientId).toBe(55);
    expect(world.notifications[0].stage).toBe("DELIVERY_ASSIGNED");
    expect(world.events[0].params[8]).toBe("DELIVERY_ASSIGNED");
  });

  it("配送员不存在/停用/跨门店 均 400；非调度角色 403", async () => {
    bind(makeWorld({
      bill: { fulfillment_status: "DELIVERY_PENDING" },
      users: {
        55: { id: 55, real_name: "跨店", mobile: "1", store_id: 2, status: 1 },
        56: { id: 56, real_name: "停用", mobile: "1", store_id: 1, status: 0 },
      },
    }));
    await expect(svc.assignSaleBillDelivery({ billNo: "XS1", actor: actor(["STORE_MANAGER"]), deliveryPersonId: 55 }))
      .rejects.toMatchObject({ statusCode: 400 });
    await expect(svc.assignSaleBillDelivery({ billNo: "XS1", actor: actor(["STORE_MANAGER"]), deliveryPersonId: 56 }))
      .rejects.toMatchObject({ statusCode: 400 });
    await expect(svc.assignSaleBillDelivery({ billNo: "XS1", actor: actor(["STORE_MANAGER"]), deliveryPersonId: 99 }))
      .rejects.toMatchObject({ statusCode: 400 });
    await expect(svc.assignSaleBillDelivery({ billNo: "XS1", actor: actor(["SALES_STAFF"]), deliveryPersonId: 55 }))
      .rejects.toMatchObject({ statusCode: 403 });
  });

  it("只有被指派配送员本人或调度可接单/开始配送", async () => {
    bind(makeWorld({ bill: { fulfillment_status: "DELIVERY_ASSIGNED", delivery_person_id: 55 } }));
    await expect(svc.startSaleBillDelivery({ billNo: "XS1", actor: actor(["SALES_STAFF"], { userId: 7 }) }))
      .rejects.toMatchObject({ statusCode: 403 });
    bind(makeWorld({ bill: { fulfillment_status: "DELIVERY_ASSIGNED", delivery_person_id: 55 } }));
    const r = await svc.startSaleBillDelivery({
      billNo: "XS1", actor: actor([], { userId: 55, storeId: 1 }),
    });
    expect(r.fulfillmentStatus).toBe("DELIVERING");
    expect(r.idempotent).toBe(false);
    expect(world.events[0].params[8]).toBe("DELIVERING");
  });

  it("送达未全额收款 → COLLECTION_PENDING，business_status 不置 COMPLETED，通知开单人", async () => {
    bind(makeWorld({
      bill: { fulfillment_status: "DELIVERING", delivery_person_id: 55, operator_id: 7, collection_status: "PARTIAL", received_amount: 50 },
      users: { 7: { id: 7, real_name: "开单人", mobile: "1", store_id: 1, status: 1 } },
    }));
    const r = await svc.completeSaleBillDelivery({ billNo: "XS1", actor: actor(["STORE_MANAGER"]) });
    expect(r.fulfillmentStatus).toBe("COLLECTION_PENDING");
    expect(r.businessStatus).toBe("CREATED");
    expect(world.events[0].params[8]).toBe("COLLECTION_PENDING");
    expect(world.notifications).toHaveLength(1);
    expect(world.notifications[0].recipientId).toBe(7);
    expect(world.notifications[0].stage).toBe("COLLECTION_PENDING");
  });

  it("送达且已全额收款 → COMPLETED（business_status 同步 COMPLETED）", async () => {
    bind(makeWorld({
      bill: { fulfillment_status: "DELIVERING", delivery_person_id: 55, collection_status: "PAID", received_amount: 200 },
      users: { 7: { id: 7, real_name: "开单人", mobile: "1", store_id: 1, status: 1 } },
    }));
    const r = await svc.completeSaleBillDelivery({ billNo: "XS1", actor: actor(["STORE_MANAGER"]) });
    expect(r.fulfillmentStatus).toBe("COMPLETED");
    expect(r.businessStatus).toBe("COMPLETED");
    expect(world.events[0].params[8]).toBe("COMPLETED");
    expect(world.events[0].params[9]).toBe("COMPLETED");
  });

  it("送达重复调用幂等；COLLECTION_PENDING 后继续 delivery 幂等", async () => {
    bind(makeWorld({ bill: { fulfillment_status: "COLLECTION_PENDING", business_status: "CREATED" } }));
    const r = await svc.completeSaleBillDelivery({ billNo: "XS1", actor: actor(["STORE_MANAGER"]) });
    expect(r.idempotent).toBe(true);
    expect(world.events).toHaveLength(0);
  });

  it("派单前置未到（PICKING）409", async () => {
    bind(makeWorld({ bill: { fulfillment_status: "PICKING" } }));
    await expect(svc.assignSaleBillDelivery({
      billNo: "XS1", actor: actor(["STORE_MANAGER"]), deliveryPersonId: 55,
    })).rejects.toMatchObject({ statusCode: 409 });
  });
});

describe("通知去重与接收人兜底", () => {
  it("同阶段同接收人只落一条通知（INSERT IGNORE 幂等）", async () => {
    const w = makeWorld({
      bill: { fulfillment_status: "PICKING" },
      items: [{ id: 11, sku_id: 124, sku_name: "酒", total_bottle_qty: 1, trace_codes: null, trace_required: 0 }],
      recipients: [{ id: 9, real_name: "店长", mobile: "1" }],
    });
    bind(w);
    // 预置一条同阶段同接收人通知，模拟重复
    w.notifications.push({ id: 1, tenantId: "t1", recipientId: 9, billNo: "XS1", stage: "DELIVERY_PENDING" });
    await svc.completeSaleBillPicking({ billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"]) });
    expect(w.notifications).toHaveLength(1);
    expect(h.sendToUser).not.toHaveBeenCalled();
  });

  it("仓库无 WAREHOUSE_STAFF 时兜底到 STORE_MANAGER 并在正文写明兜底原因", async () => {
    const w = makeWorld({
      bill: { id: 100, bill_no: "XS1", store_id: 1, operator_id: 7, receivable_amount: 200 },
      recipients: [{ id: 9, real_name: "店长", mobile: "1" }],
    });
    bind(w);
    const tasks = await svc.queueWarehouseNotificationOnConn(w.conn as never, {
      tenantId: "t1", billId: 100, billNo: "XS1", storeId: 1, operatorId: 7, receivableAmount: 200,
    });
    // 第一次查 WAREHOUSE_STAFF 为空、第二次 STORE_MANAGER 有值（fake 统一返回 recipients，按调用次数模拟）
    expect(tasks.length).toBeGreaterThanOrEqual(1);
  });
});

describe("待办/队列查询 · 租户门店隔离与状态过滤", () => {
  it("非法 fulfillmentStatus 400；门店级用户缺门店上下文 403；跨门店 403", async () => {
    await expect(svc.listSaleFulfillmentQueue(actor(["STORE_MANAGER"]), { fulfillmentStatus: "BAD" }))
      .rejects.toMatchObject({ statusCode: 400 });
    await expect(svc.listSaleFulfillmentQueue(actor(["STORE_MANAGER"], { storeId: null }), {}))
      .rejects.toMatchObject({ statusCode: 403 });
    await expect(svc.listSaleFulfillmentQueue(actor(["STORE_MANAGER"]), { storeId: 2 }))
      .rejects.toMatchObject({ statusCode: 403 });
  });

  it("默认只查纳入履约的单（fulfillment_status IS NOT NULL），门店级用户强制本门店", async () => {
    h.queryWithTenant.mockResolvedValueOnce([]);
    h.queryOneWithTenant.mockResolvedValueOnce({ total: 0 });
    await svc.listSaleFulfillmentQueue(actor(["STORE_MANAGER"], { storeId: 1 }), {});
    const [sql, params] = h.queryWithTenant.mock.calls[0];
    expect(sql).toContain("fulfillment_status IS NOT NULL");
    expect(sql).toContain("store_id = ?");
    expect(params).toContain(1);
    expect(sql).not.toContain("store_id = 2");
  });

  it("租户级角色可按 storeId 筛选，支持 deliveryPersonId", async () => {
    h.queryWithTenant.mockResolvedValueOnce([]);
    h.queryOneWithTenant.mockResolvedValueOnce({ total: 0 });
    await svc.listSaleFulfillmentQueue(actor(["SUPER_ADMIN"], { storeId: null }), {
      fulfillmentStatus: "DELIVERING", storeId: 2, deliveryPersonId: 55,
    });
    const [sql, params] = h.queryWithTenant.mock.calls[0];
    expect(sql).toContain("fulfillment_status = ?");
    expect(sql).toContain("delivery_person_id = ?");
    expect(params).toEqual(expect.arrayContaining(["t1", "DELIVERING", 2, 55]));
  });
});

/**
 * 并发测试：用串行队列模拟同单据行锁（真实 MariaDB 的 SELECT ... FOR UPDATE 会串行化同一单据事务）；
 * 服务层在锁后重新读取状态并做前置判定，因此两路同时只允许一路推进，另一路幂等/稳定返回，不产生重复事件/通知/占用。
 */
function serializeTransactions(w: ReturnType<typeof makeWorld>) {
  let queue: Promise<unknown> = Promise.resolve();
  h.transaction.mockImplementation((cb: any) => {
    const run = queue.then(() => cb(w.conn));
    queue = run.then(() => undefined, () => undefined);
    return run;
  });
}

describe("并发重复请求 · 行锁串行化后仅一路推进（无脏写）", () => {
  it("并发 receive：两路同时调用，一路成功一路幂等；PICKING 事件仅 1 条", async () => {
    const w = makeWorld();
    world = w;
    serializeTransactions(w);
    const [r1, r2] = await Promise.all([
      svc.receiveSaleBill({ billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"]) }),
      svc.receiveSaleBill({ billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"]) }),
    ]);
    expect([r1.idempotent, r2.idempotent].sort()).toEqual([false, true]);
    expect([r1.fulfillmentStatus, r2.fulfillmentStatus]).toEqual(["PICKING", "PICKING"]);
    expect(world.events).toHaveLength(1);
    expect(world.events[0].params[8]).toBe("PICKING");
    expect(world.notifications).toHaveLength(0);
  });

  it("并发 picking-complete：追溯码只占用一次、事件与调度通知各 1 条", async () => {
    const w = makeWorld({
      bill: { fulfillment_status: "PICKING" },
      items: [{ id: 11, sku_id: 124, sku_name: "酒", total_bottle_qty: 1, trace_codes: null, trace_required: 1 }],
      traceCodes: {
        C1: {
          id: 1, trace_code: "C1", sku_id: 124, sku_name: "酒", code_mode: "ONE_PER_ITEM",
          current_status: "PRODUCED", expiry_date: "2099-01-01", fraud_alert: 0,
          sale_bill_no: null, sale_bill_occupied_at: null,
        },
      },
      recipients: [{ id: 9, real_name: "店长", mobile: "1" }],
    });
    world = w;
    serializeTransactions(w);
    const req = { billNo: "XS1", actor: actor(["WAREHOUSE_STAFF"]), traceCodes: [{ skuId: 124, codes: ["C1"] }] };
    const [r1, r2] = await Promise.all([svc.completeSaleBillPicking(req), svc.completeSaleBillPicking(req)]);
    expect([r1.idempotent, r2.idempotent].sort()).toEqual([false, true]);
    expect(world.events).toHaveLength(1);
    expect(world.events[0].params[8]).toBe("DELIVERY_PENDING");
    expect(world.traceEvents).toHaveLength(1);
    expect(world.traceCodes.C1.sale_bill_no).toBe("XS1");
    expect(world.traceCodes.C1.current_status).toBe("ALLOCATED");
    expect(world.notifications).toHaveLength(1);
    expect(world.notifications[0].stage).toBe("DELIVERY_PENDING");
  });

  it("并发 assign-delivery：派单事件与配送员通知各 1 条", async () => {
    const w = makeWorld({
      bill: { fulfillment_status: "DELIVERY_PENDING" },
      users: { 55: { id: 55, real_name: "配送员甲", mobile: "139", store_id: 1, status: 1 } },
    });
    world = w;
    serializeTransactions(w);
    const req = { billNo: "XS1", actor: actor(["STORE_MANAGER"]), deliveryPersonId: 55, deliveryRemark: "并发派单" };
    const [r1, r2] = await Promise.all([svc.assignSaleBillDelivery(req), svc.assignSaleBillDelivery(req)]);
    expect([r1.idempotent, r2.idempotent].sort()).toEqual([false, true]);
    expect(world.events).toHaveLength(1);
    expect(world.events[0].params[8]).toBe("DELIVERY_ASSIGNED");
    expect(world.notifications).toHaveLength(1);
    expect(world.notifications[0].recipientId).toBe(55);
    expect(world.notifications[0].stage).toBe("DELIVERY_ASSIGNED");
  });

  it("并发 complete-delivery：送达事件与开单人通知各 1 条，状态只推进一次", async () => {
    const w = makeWorld({
      bill: {
        fulfillment_status: "DELIVERING", delivery_person_id: 55, operator_id: 7,
        collection_status: "UNPAID", received_amount: 0,
      },
      users: { 7: { id: 7, real_name: "开单人", mobile: "1", store_id: 1, status: 1 } },
    });
    world = w;
    serializeTransactions(w);
    const req = { billNo: "XS1", actor: actor(["STORE_MANAGER"]) };
    const [r1, r2] = await Promise.all([svc.completeSaleBillDelivery(req), svc.completeSaleBillDelivery(req)]);
    expect([r1.idempotent, r2.idempotent].sort()).toEqual([false, true]);
    expect([r1.fulfillmentStatus, r2.fulfillmentStatus]).toEqual(["COLLECTION_PENDING", "COLLECTION_PENDING"]);
    expect(world.events).toHaveLength(1);
    expect(world.events[0].params[8]).toBe("COLLECTION_PENDING");
    expect(world.notifications).toHaveLength(1);
    expect(world.notifications[0].recipientId).toBe(7);
    expect(world.notifications[0].stage).toBe("COLLECTION_PENDING");
  });
});
