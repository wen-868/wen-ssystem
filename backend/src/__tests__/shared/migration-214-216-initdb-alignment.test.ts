/**
 * MS-TOTAL-OFFLINE-SYNC-FULFILLMENT-ALIGN-01：214/215/216 对齐当前基线（含 217/210/212/213）守卫
 * - 214/215/216 编号唯一、最高仍为 217、不复用/不删除既有迁移；
 * - docs/init_database.sql 与 215 结构一致，同时保留 217 与当前基线单位快照列；
 * - 214/215 幂等守卫存在、216 只增不删且带 NOT EXISTS/JSON_CONTAINS 幂等条件。
 */
import { describe, it, expect } from "vitest";
import { readFileSync, readdirSync, existsSync } from "node:fs";
import { resolve } from "node:path";

const WT = resolve(__dirname, "../../../..");
const MIG = resolve(WT, "docs/migrations");
const INIT = resolve(WT, "docs/init_database.sql");
const read = (p: string) => readFileSync(p, "utf8").replace(/\r\n/g, "\n");

describe("214/215/216 对齐当前基线 · 编号与幂等", () => {
  it("保留 210/212/213/214-217，新增 218，最高编号为 218 且编号唯一", () => {
    const files = readdirSync(MIG).filter((f) => f.endsWith(".sql"));
    for (const prefix of ["210_", "212_", "213_", "214_", "215_", "216_", "217_", "218_"]) {
      expect(files.filter((f) => f.startsWith(prefix)), `${prefix} 应唯一`).toHaveLength(1);
    }
    const max = Math.max(...files.map((f) => Number(/^(\d{3})_/.exec(f)?.[1] ?? 0)));
    expect(max).toBe(218);
  });

  it("214 幂等扩列：CHARACTER_MAXIMUM_LENGTH < 36 + PREPARE/EXECUTE，不改 209 既有语义", () => {
    const s = read(resolve(MIG, "214_order_progress_event_tenant_id_36.sql"));
    expect(s).toContain("CHARACTER_MAXIMUM_LENGTH < 36");
    expect(s).toContain("MODIFY COLUMN `tenant_id` VARCHAR(36)");
    expect(s).toContain("PREPARE s214_stmt FROM @s214_ddl");
    expect(s).not.toMatch(/^\s*(DROP|TRUNCATE|DELETE)\b/im);
    expect(existsSync(resolve(MIG, "209_订单进度事件表.sql"))).toBe(true);
  });

  it("215 幂等加列/索引：13 个履约列 + 2 索引 + 追溯 2 列 + 通知 4 列/唯一键，全部 information_schema 守卫且不 DROP", () => {
    const s = read(resolve(MIG, "215_sale_bill_fulfillment.sql"));
    for (const col of ["fulfillment_status", "warehouse_received_at", "picking_completed_at", "delivery_assigned_at", "delivery_started_at", "delivered_at", "warehouse_operator_id", "picker_operator_id", "dispatcher_id", "delivery_person_id", "delivery_person_name", "delivery_person_phone", "delivery_remark"]) {
      expect(s).toContain("`" + col + "`");
    }
    for (const idx of ["idx_sale_bill_fulfillment", "idx_sale_bill_delivery_person", "idx_trace_code_sale_bill", "uk_notification_sale_bill_stage", "idx_notification_related_no"]) {
      expect(s).toContain(idx);
    }
    expect(s).toContain("information_schema.COLUMNS");
    expect(s).toContain("information_schema.STATISTICS");
    expect(s).toContain("PREPARE s215 FROM @ddl");
    // 每个 ADD COLUMN/ADD INDEX 都必须带 IF(COUNT(*)=0, ...) 幂等守卫（24 条，不得少）
    expect(s.match(/IF\(COUNT\(\*\)=0,/g)?.length ?? 0).toBe(24);
    expect(s.match(/PREPARE s215 FROM @ddl/g)?.length ?? 0).toBe(24);
    expect(s).not.toMatch(/^\s*(DROP|TRUNCATE|DELETE|UPDATE)\b/im);
  });

  it("216 权限码只增：菜单 NOT EXISTS、角色 JSON_CONTAINS=0 才 APPEND，无 DROP/DELETE/整表覆盖", () => {
    const s = read(resolve(MIG, "216_sale_fulfillment_rbac_codes.sql"));
    for (const code of ["sale:fulfillment-receive", "sale:fulfillment-pick", "sale:fulfillment-dispatch", "sale:fulfillment-deliver"]) {
      expect(s).toContain(code);
    }
    expect(s).toContain("NOT EXISTS");
    expect(s.match(/JSON_CONTAINS\(permissions, JSON_QUOTE\('sale:fulfillment-/g)?.length ?? 0).toBeGreaterThanOrEqual(4);
    expect(s.match(/JSON_ARRAY_APPEND\(permissions/g)?.length ?? 0).toBe(4);
    expect(s).not.toMatch(/^\s*(DROP|DELETE|TRUNCATE)\b/im);
    expect(s).not.toMatch(/SET\s+permissions\s*=\s*JSON_ARRAY\(/i);
  });
});

describe("docs/init_database.sql 与 214/215/216/217 一致", () => {
  const init = read(INIT);
  it("init 含 215 的履约列/索引、追溯占用列、通知幂等列/唯一键", () => {
    for (const col of ["fulfillment_status", "warehouse_received_at", "picking_completed_at", "delivery_assigned_at", "delivery_started_at", "delivered_at", "warehouse_operator_id", "picker_operator_id", "dispatcher_id", "delivery_person_id", "delivery_person_name", "delivery_person_phone", "delivery_remark", "sale_bill_no", "sale_bill_occupied_at", "biz_stage", "push_status", "push_error"]) {
      expect(init).toContain(col);
    }
    for (const idx of ["idx_sale_bill_fulfillment", "idx_sale_bill_delivery_person", "idx_trace_code_sale_bill", "uk_notification_sale_bill_stage", "idx_notification_related_no"]) {
      expect(init).toContain(idx);
    }
  });

  it("init 保留 217 幂等表与当前基线单位快照列/box_ratio DECIMAL(18,6)（不被旧版覆盖）", () => {
    expect(init).toContain("CREATE TABLE IF NOT EXISTS t_sync_idempotency");
    expect(init).toContain("UNIQUE KEY uk_sync_idempotency (tenant_id, action, idempotency_key)");
    expect(init).toContain("input_unit VARCHAR(32)");
    expect(init).toContain("factor_snapshot DECIMAL(18,6)");
    expect(init).toContain("box_ratio DECIMAL(18,6) NOT NULL DEFAULT 1.000000");
    expect(init).toContain("CREATE TABLE IF NOT EXISTS t_store_status_log");
  });

  it("init 若含 t_order_progress_event 则 tenant_id 必须为 VARCHAR(36)；不含时由迁移 209+214 建/扩", () => {
    const m = init.match(/CREATE TABLE IF NOT EXISTS t_order_progress_event \(([\s\S]*?)\) ENGINE=/);
    if (m) {
      expect(m[1]).toMatch(/tenant_id\s+VARCHAR\(36\)/);
    } else {
      expect(read(resolve(MIG, "209_订单进度事件表.sql"))).toContain("t_order_progress_event");
      expect(read(resolve(MIG, "214_order_progress_event_tenant_id_36.sql"))).toContain("VARCHAR(36)");
    }
  });
});
