/**
 * 环境事务路径的租户 SQL 改写（shared/tenant-sql-inject.ts）与连接池路径（config/database.ts
 * 的 queryWithTenant）逐例一致性测试：两条路径对同一 SQL 产生的改写 SQL 与参数序列必须完全相同。
 * 任一侧漂移 ⇒ 本测试变红，防止环境事务内出现租户条件差异。
 */
import { describe, it, expect, vi, afterEach } from "vitest";
import { injectTenantIntoSql } from "../../shared/tenant-sql-inject";

const CASES: Array<{ name: string; sql: string; params: unknown[] }> = [
  { name: "SELECT 带 WHERE", sql: "SELECT * FROM sys_user WHERE id = ?", params: [7] },
  { name: "SELECT 无 WHERE 带 ORDER BY/LIMIT", sql: "SELECT * FROM sys_user ORDER BY id DESC LIMIT ?", params: [10] },
  { name: "SELECT JOIN 列对列等值", sql: "SELECT a.id FROM sale_bill a JOIN member b ON a.customer_id = b.id WHERE a.id = ?", params: [1] },
  { name: "SELECT 已显式绑定租户", sql: "SELECT * FROM sys_user WHERE id = ? AND tenant_id = ?", params: [7, "t"] },
  { name: "INSERT 未写 tenant_id", sql: "INSERT INTO sys_user (id, name) VALUES (?, ?)", params: [1, "n"] },
  { name: "INSERT 已写 tenant_id 列", sql: "INSERT INTO t_receipt (receipt_no, tenant_id) VALUES (?, ?)", params: ["SK1", "t"] },
  { name: "UPDATE SET 带占位符（S3-65 参数位）", sql: "UPDATE sys_user SET password_hash = ?, updated_at = NOW() WHERE id = ?", params: ["hash", 9] },
  { name: "UPDATE WHERE 已显式绑定租户", sql: "UPDATE t_sale_return SET approval_instance_no = ? WHERE return_no = ? AND tenant_id = ?", params: ["SP1", "TH1", "t"] },
  { name: "UPDATE 无 WHERE", sql: "UPDATE sys_user SET name = ?", params: ["x"] },
  { name: "DELETE 带 WHERE", sql: "DELETE FROM sys_user WHERE id = ?", params: [3] },
];

describe("shared/tenant-sql-inject 与 config/database 连接池路径逐例一致", () => {
  afterEach(() => {
    vi.unstubAllEnvs();
    vi.resetModules();
  });

  it("同一 SQL/参数/租户下，改写结果逐字相同", async () => {
    vi.stubEnv("USE_MOCK_DB", "false");
    vi.resetModules();
    const db = await import("../../config/database");
    const captured: Array<{ sql: string; params: unknown[] }> = [];
    const spy = vi.spyOn(db.pool, "query").mockImplementation(async (sql: unknown, params: unknown) => {
      captured.push({ sql: String(sql), params: (params as unknown[]) ?? [] });
      return [[{ ok: 1 }], []] as never;
    });
    try {
      expect(CASES.length).toBeGreaterThanOrEqual(10);
      for (const c of CASES) {
        captured.length = 0;
        await db.queryWithTenant(c.sql, c.params, "tenant-z");
        expect(captured.length, c.name).toBe(1);
        const actual = injectTenantIntoSql(c.sql, c.params, "tenant-z");
        expect(actual.modifiedSql, c.name).toBe(captured[0].sql);
        expect(actual.modifiedParams, c.name).toEqual(captured[0].params);
      }
    } finally {
      spy.mockRestore();
    }
  });
});
