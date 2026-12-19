/**
 * 迁移 217（t_sync_idempotency）形状与幂等性约束
 * 依据：ACTIVE-MS-TOTAL-OFFLINE-SYNC-CONTRACT-01 §一.2（同步幂等记录表 + 幂等迁移 + 新库初始化结构）
 */
import { describe, it, expect } from "vitest";
import { readFileSync, existsSync } from "node:fs";
import { resolve } from "node:path";
import { addTablePrefix, splitSqlStatements } from "../../shared/migration";

const MIGRATIONS_DIR = resolve(__dirname, "../../../../docs/migrations");
const MIG_217 = "217_sync_idempotency.sql";
const INIT_SQL = resolve(__dirname, "../../../../docs/init_database.sql");

function readSql(file: string) {
  const raw = readFileSync(resolve(MIGRATIONS_DIR, file), "utf-8").replace(/\r\n/g, "\n");
  const cleaned = raw
    .split("\n")
    .filter((line) => !line.trim().toUpperCase().startsWith("USE "))
    .join("\n");
  const statements = splitSqlStatements(cleaned);
  return {
    raw,
    statements,
    migrated: statements.map((s) => addTablePrefix(s)),
    joined: statements.map((s) => addTablePrefix(s)).join("\n"),
  };
}

describe("迁移 217 · t_sync_idempotency", () => {
  const mig = readSql(MIG_217);

  it("迁移文件存在且首条可执行语句是 CREATE TABLE IF NOT EXISTS t_sync_idempotency", () => {
    expect(existsSync(resolve(MIGRATIONS_DIR, MIG_217))).toBe(true);
    const first = mig.migrated[0] ?? "";
    expect(first).toContain("CREATE TABLE IF NOT EXISTS t_sync_idempotency");
  });

  it("唯一键 (tenant_id, action, idempotency_key) + 摘要/状态/响应/错误/过期字段齐全", () => {
    const create = mig.migrated[0];
    expect(create).toContain("UNIQUE KEY uk_sync_idempotency (tenant_id, action, idempotency_key)");
    expect(create).toContain("tenant_id VARCHAR(36)");
    expect(create).toContain("action VARCHAR(64)");
    expect(create).toContain("idempotency_key VARCHAR(128)");
    expect(create).toContain("payload_hash CHAR(64)");
    expect(create).toContain("status VARCHAR(16)");
    expect(create).toContain("response_json LONGTEXT");
    expect(create).toContain("response_status VARCHAR(16)");
    expect(create).toContain("error_code VARCHAR(64)");
    expect(create).toContain("error_message VARCHAR(500)");
    expect(create).toContain("created_at DATETIME");
    expect(create).toContain("updated_at DATETIME");
    expect(create).toContain("expires_at DATETIME");
    expect(create).toContain("KEY idx_sync_idem_expires (expires_at)");
  });

  it("幂等且非破坏：仅 CREATE TABLE IF NOT EXISTS + 查询，无 DROP/ALTER/INSERT/UPDATE/DELETE/外键", () => {
    expect(mig.statements.length).toBeGreaterThanOrEqual(1);
    for (const statement of mig.statements) {
      expect(statement).not.toMatch(/^\s*(DROP|ALTER|INSERT|UPDATE|DELETE|REPLACE|CALL)\b/i);
    }
    expect(mig.joined).not.toMatch(/FOREIGN\s+KEY/i);
    expect(mig.joined).not.toMatch(/REFERENCES/i);
    expect(mig.migrated.join("\n")).toContain("CREATE TABLE IF NOT EXISTS t_sync_idempotency");
  });

  it("新库初始化结构 docs/init_database.sql 同步包含 t_sync_idempotency 及唯一键", () => {
    const initRaw = readFileSync(INIT_SQL, "utf-8").replace(/\r\n/g, "\n");
    expect(initRaw).toContain("CREATE TABLE IF NOT EXISTS t_sync_idempotency");
    expect(initRaw).toContain("UNIQUE KEY uk_sync_idempotency (tenant_id, action, idempotency_key)");
  });
});
