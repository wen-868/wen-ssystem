/**
 * MS-TOTAL-SALE-FULFILLMENT-FLOW-01 · 迁移 215 静态契约与进度阶段白名单测试
 */
import { describe, it, expect } from "vitest";
import { readFileSync, existsSync, readdirSync } from "node:fs";
import { resolve } from "node:path";
import { splitSqlStatements } from "../../shared/migration";
import { FAMILY_STAGES, validateAndDerive } from "../../shared/order-progress-contract";
import { saleBillEvent } from "../../shared/order-progress-events";
import { makeSourceEventId } from "../../shared/order-progress-contract";

const MIGRATIONS_DIR = resolve(__dirname, "../../../../docs/migrations");
const FILE = "215_sale_bill_fulfillment.sql";

function readSql(file: string) {
  const abs = resolve(MIGRATIONS_DIR, file);
  expect(existsSync(abs), `缺少迁移文件 ${file}`).toBe(true);
  const raw = readFileSync(abs, "utf-8").replace(/\r\n/g, "\n");
  const statements = splitSqlStatements(raw);
  return { raw, statements, joined: statements.join("\n") };
}

describe("迁移 215 · 销售单统一履约字段（幂等）", () => {
  it("文件存在且 215 编号唯一", () => {
    expect(existsSync(resolve(MIGRATIONS_DIR, FILE))).toBe(true);
    const files = readdirSync(MIGRATIONS_DIR).filter((f) => f.endsWith(".sql"));
    expect(files.filter((f) => f.startsWith("215_"))).toEqual([FILE]);
  });

  it("全部 ADD COLUMN / ADD INDEX 先查 information_schema 再 PREPARE/EXECUTE/DEALLOCATE，不 DROP", () => {
    const mig = readSql(FILE);
    expect(mig.joined).toContain("information_schema.COLUMNS");
    expect(mig.joined).toContain("information_schema.STATISTICS");
    expect(mig.joined).toMatch(/PREPARE\s+\w+\s+FROM/i);
    expect(mig.joined).toMatch(/EXECUTE\s+\w+/i);
    expect(mig.joined).toMatch(/DEALLOCATE\s+PREPARE/i);
    expect(mig.joined).not.toMatch(/DROP\s+(INDEX|KEY|TABLE|COLUMN)/i);
  });

  it("t_sale_bill 必增履约字段与索引", () => {
    const { joined } = readSql(FILE);
    for (const col of [
      "fulfillment_status", "warehouse_received_at", "picking_completed_at", "delivery_assigned_at",
      "delivery_started_at", "delivered_at", "warehouse_operator_id", "picker_operator_id",
      "dispatcher_id", "delivery_person_id", "delivery_person_name", "delivery_person_phone", "delivery_remark",
    ]) {
      expect(joined, `缺列 ${col}`).toContain(`\`${col}\``);
    }
    expect(joined).toContain("idx_sale_bill_fulfillment");
    expect(joined).toContain("idx_sale_bill_delivery_person");
  });

  it("t_trace_code 销售单占用列 + t_notification 阶段通知幂等唯一键", () => {
    const { joined } = readSql(FILE);
    expect(joined).toContain("sale_bill_no");
    expect(joined).toContain("sale_bill_occupied_at");
    expect(joined).toContain("idx_trace_code_sale_bill");
    expect(joined).toContain("related_no");
    expect(joined).toContain("biz_stage");
    expect(joined).toContain("push_status");
    expect(joined).toContain("push_error");
    expect(joined).toContain("uk_notification_sale_bill_stage");
    expect(joined).toMatch(/ADD UNIQUE KEY `uk_notification_sale_bill_stage`/);
  });

  it("跑后核对 SELECT 覆盖三张表", () => {
    const mig = readSql(FILE);
    const selects = mig.statements.filter((s) => /^SELECT/i.test(s.trim()));
    expect(selects.filter((s) => s.includes("t_sale_bill")).length).toBeGreaterThanOrEqual(2);
    expect(selects.some((s) => s.includes("t_trace_code"))).toBe(true);
    expect(selects.some((s) => s.includes("t_notification"))).toBe(true);
  });
});

describe("进度契约 · sale_bill 履约阶段白名单与事件派生", () => {
  const FULFILLMENT = [
    "WAREHOUSE_PENDING", "PICKING", "DELIVERY_PENDING", "DELIVERY_ASSIGNED",
    "DELIVERING", "COLLECTION_PENDING",
  ];

  it("FAMILY_STAGES.sale_bill 同时包含既有基础阶段与新增履约阶段", () => {
    for (const s of ["DRAFT", "CREATED", "COMPLETED", "VOIDED", "RETURNED", ...FULFILLMENT]) {
      expect(FAMILY_STAGES.sale_bill, `缺阶段 ${s}`).toContain(s);
    }
    expect(new Set(FAMILY_STAGES.sale_bill).size).toBe(FAMILY_STAGES.sale_bill.length);
  });

  it.each(FULFILLMENT)("履约阶段 %s 可写入合法事件，事件名按机制派生", (stage) => {
    const input = saleBillEvent({
      tenantId: "t1", storeId: 1, billNo: "XS1",
      businessStage: stage as never, businessStatus: "CREATED",
      actorType: "user", actorId: 7, upstreamBizKey: `XS1:${stage}`, at: new Date("2026-12-17T00:00:00Z"),
    });
    const derived = validateAndDerive(input);
    expect(derived.eventName).toBe(`order.progress.sale_bill.${stage.toLowerCase()}`);
    expect(derived.sourceEventId).toHaveLength(64);
  });

  it("COMPLETED 终态必带 ended_at；中间履约阶段 ended_at 为空", () => {
    const done = saleBillEvent({
      tenantId: "t1", storeId: 1, billNo: "XS1", businessStage: "COMPLETED", businessStatus: "COMPLETED",
      actorType: "user", actorId: 7, upstreamBizKey: "XS1:COMPLETED", at: new Date("2026-12-17T00:00:00Z"),
    });
    expect(done.endedAt).toBeInstanceOf(Date);
    const mid = saleBillEvent({
      tenantId: "t1", storeId: 1, billNo: "XS1", businessStage: "DELIVERING", businessStatus: "CREATED",
      actorType: "user", actorId: 7, upstreamBizKey: "XS1:DELIVERING", at: new Date("2026-12-17T00:00:00Z"),
    });
    expect(mid.endedAt).toBeNull();
  });

  it("36 位 UUID 租户完整参与 source_event_id，不截断", () => {
    const uuid = "fa1bb143-b200-44c7-a983-ed94125fd6b4";
    const id = makeSourceEventId({
      tenantId: uuid, orderFamily: "sale_bill", orderNo: "XS1",
      businessStage: "PICKING", actorKey: "7", upstreamBizKey: "XS1:PICKING",
    });
    expect(id).toHaveLength(64);
    const different = makeSourceEventId({
      tenantId: uuid.slice(0, 32), orderFamily: "sale_bill", orderNo: "XS1",
      businessStage: "PICKING", actorKey: "7", upstreamBizKey: "XS1:PICKING",
    });
    expect(id).not.toBe(different);
  });
});
