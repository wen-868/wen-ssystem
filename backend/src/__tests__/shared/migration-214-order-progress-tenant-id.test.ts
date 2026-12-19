/**
 * MS-TOTAL-ORDER-PROGRESS-TENANT-ID-01
 * 迁移 214：t_order_progress_event.tenant_id VARCHAR(32) → VARCHAR(36)（幂等）
 * 契约：36 位 UUID 租户的 tenant_id 必须完整参与事件键，不做截断
 */
import { describe, it, expect } from "vitest";
import { readFileSync, existsSync, readdirSync } from "node:fs";
import { resolve } from "node:path";
import { splitSqlStatements } from "../../shared/migration";
import { validateAndDerive } from "../../shared/order-progress-contract";

const MIGRATIONS_DIR = resolve(__dirname, "../../../../docs/migrations");
const FILE = "214_order_progress_event_tenant_id_36.sql";

function readSql(file: string) {
  const abs = resolve(MIGRATIONS_DIR, file);
  expect(existsSync(abs), `缺少迁移文件 ${file}`).toBe(true);
  const raw = readFileSync(abs, "utf-8").replace(/\r\n/g, "\n");
  const cleaned = raw
    .split("\n")
    .filter((line) => !line.trim().toUpperCase().startsWith("USE "))
    .join("\n");
  const statements = splitSqlStatements(cleaned);
  return { raw, statements, joined: statements.join("\n") };
}

describe("迁移 214 · t_order_progress_event.tenant_id 扩容 36（幂等）", () => {
  it("文件存在且 214 编号唯一（不撞 212/213 主仓占用号）", () => {
    expect(existsSync(resolve(MIGRATIONS_DIR, FILE))).toBe(true);
    const files = readdirSync(MIGRATIONS_DIR).filter((f) => f.endsWith(".sql"));
    expect(files.filter((f) => f.startsWith("214_"))).toEqual([FILE]);
  });

  it("幂等守卫：information_schema.COLUMNS 判断 < 36 + PREPARE/EXECUTE/DEALLOCATE", () => {
    const mig = readSql(FILE);
    expect(mig.joined).toContain("information_schema.COLUMNS");
    expect(mig.joined).toContain("CHARACTER_MAXIMUM_LENGTH < 36");
    expect(mig.joined).toMatch(/PREPARE\s+\w+\s+FROM/i);
    expect(mig.joined).toMatch(/EXECUTE\s+\w+/i);
    expect(mig.joined).toMatch(/DEALLOCATE\s+PREPARE/i);
  });

  it("只做 MODIFY COLUMN 扩到 VARCHAR(36) NOT NULL，不 DROP 索引/表/唯一键", () => {
    const mig = readSql(FILE);
    expect(mig.joined).toMatch(/MODIFY COLUMN [`]?tenant_id[`]? VARCHAR\(36\) NOT NULL/i);
    expect(mig.joined).not.toMatch(/VARCHAR\(32\)/i);
    expect(mig.joined).not.toMatch(/DROP\s+(INDEX|KEY|TABLE)/i);
    expect(mig.joined).toContain("t_order_progress_event");
  });

  it("跑后核对 SELECT：列宽与索引清单", () => {
    const mig = readSql(FILE);
    const selects = mig.statements.filter((s) => /^SELECT/i.test(s.trim()));
    expect(selects.length).toBeGreaterThanOrEqual(2);
    expect(selects.some((s) => s.includes("information_schema.COLUMNS") && s.includes("CHARACTER_MAXIMUM_LENGTH"))).toBe(true);
    expect(selects.some((s) => s.includes("information_schema.STATISTICS") && s.includes("INDEX_NAME"))).toBe(true);
  });
});

describe("订单进度契约 · 36 位 UUID 租户", () => {
  const UUID = "fa1bb143-b200-44c7-a983-ed94125fd6b4";
  function baseInput(over: Record<string, unknown> = {}) {
    return {
      tenantId: UUID,
      storeId: 26,
      orderFamily: "sale_bill" as const,
      orderNo: "XS-UUID-001",
      businessStage: "CREATED",
      businessStatus: "CREATED",
      actorType: "user" as const,
      actorId: 71,
      upstreamBizKey: "XS-UUID-001",
      startedAt: new Date("2026-12-17T00:00:00Z"),
      endedAt: null,
      visibleTo: ["store_manager"],
      fieldFilter: { hidden_fields: {} },
      ...over,
    };
  }

  it("36 位 UUID tenant_id 通过校验，且源事件键使用完整 UUID（非截断 32 位）", () => {
    const full = validateAndDerive(baseInput());
    const truncated = validateAndDerive(baseInput({ tenantId: UUID.slice(0, 32) }));
    expect(full.sourceEventId).toMatch(/^[0-9a-f]{64}$/);
    expect(full.sourceEventId).not.toBe(truncated.sourceEventId);
    expect(full.eventName).toBe("order.progress.sale_bill.created");
    expect(full.idempotencyKey).toMatch(/^[0-9a-f]{64}$/);
  });

  it("短租户 default 仍通过校验（兼容）", () => {
    const r = validateAndDerive(baseInput({ tenantId: "default" }));
    expect(r.sourceEventId).toMatch(/^[0-9a-f]{64}$/);
  });
});
