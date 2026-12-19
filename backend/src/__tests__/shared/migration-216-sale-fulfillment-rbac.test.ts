/**
 * MS-TOTAL-SALE-FULFILLMENT-RBAC-WIRING-01 · 迁移 216 静态契约测试
 * 权限码立码（t_sys_menu）+ 角色授权种子（t_sys_role.permissions）幂等追加 + 回滚边界说明
 */
import { describe, it, expect } from "vitest";
import { readFileSync, existsSync, readdirSync } from "node:fs";
import { resolve } from "node:path";
import { splitSqlStatements } from "../../shared/migration";

const MIGRATIONS_DIR = resolve(__dirname, "../../../../docs/migrations");
const FILE = "216_sale_fulfillment_rbac_codes.sql";
const CODES = [
  "sale:fulfillment-receive",
  "sale:fulfillment-pick",
  "sale:fulfillment-dispatch",
  "sale:fulfillment-deliver",
];

function readSql() {
  const abs = resolve(MIGRATIONS_DIR, FILE);
  expect(existsSync(abs), `缺少迁移文件 ${FILE}`).toBe(true);
  const raw = readFileSync(abs, "utf-8").replace(/\r\n/g, "\n");
  const statements = splitSqlStatements(raw);
  return { raw, statements, joined: statements.join("\n") };
}

describe("迁移 216 · 销售履约路由级权限码与角色授权", () => {
  it("文件存在且 216 编号唯一", () => {
    expect(existsSync(resolve(MIGRATIONS_DIR, FILE))).toBe(true);
    const files = readdirSync(MIGRATIONS_DIR).filter((f) => f.endsWith(".sql"));
    expect(files.filter((f) => f.startsWith("216_"))).toEqual([FILE]);
  });

  it("4 个权限码全部登记 t_sys_menu BUTTON 行，按 (tenant_id, menu_code) NOT EXISTS 幂等", () => {
    const { joined } = readSql();
    for (const code of CODES) expect(joined, `缺权限码 ${code}`).toContain(code);
    expect(joined).toContain("t_sys_menu");
    expect(joined).toContain("'sale'");
    expect(joined).toContain("'CATALOG'");
    expect(joined).toMatch(/NOT EXISTS\s*\(\s*SELECT 1 FROM t_sys_menu d/);
    expect(joined).toContain("'BUTTON'");
  });

  it("角色授权只增不减：JSON_ARRAY_APPEND + JSON_CONTAINS=0 幂等守卫", () => {
    const { joined } = readSql();
    expect(joined).toMatch(/JSON_ARRAY_APPEND\(permissions,\s*'\$',\s*'sale:fulfillment-receive'\)/);
    expect(joined).toMatch(/JSON_ARRAY_APPEND\(permissions,\s*'\$',\s*'sale:fulfillment-pick'\)/);
    expect(joined).toMatch(/JSON_ARRAY_APPEND\(permissions,\s*'\$',\s*'sale:fulfillment-dispatch'\)/);
    expect(joined).toMatch(/JSON_ARRAY_APPEND\(permissions,\s*'\$',\s*'sale:fulfillment-deliver'\)/);
    expect((joined.match(/JSON_CONTAINS\(permissions,\s*JSON_QUOTE\('sale:fulfillment-(receive|pick|dispatch|deliver)'\)\)\s*=\s*0/g) ?? []).length).toBeGreaterThanOrEqual(4);
    expect(joined).not.toMatch(/JSON_REMOVE|DELETE FROM t_sys_role/);
  });

  it("持有者集合覆盖契约合法角色，且不授予 SALES_STAFF / READONLY 等非履约角色", () => {
    const { statements } = readSql();
    // receive/pick 语句的 IN 列表覆盖四个合法角色（必须落到 UPDATE 语句本身，不能拿末尾核对 SELECT 充当证据）
    const receiveStmt = statements.find((s) => s.includes("JSON_ARRAY_APPEND(permissions, '$', 'sale:fulfillment-receive')"))!;
    const pickStmt = statements.find((s) => s.includes("JSON_ARRAY_APPEND(permissions, '$', 'sale:fulfillment-pick')"))!;
    expect(receiveStmt).toBeTruthy();
    expect(pickStmt).toBeTruthy();
    for (const role of ["WAREHOUSE_STAFF", "STORE_OPERATOR", "STORE_ADMIN", "STORE_MANAGER"]) {
      expect(receiveStmt, `receive 漏 ${role}`).toContain(`'${role}'`);
      expect(pickStmt, `pick 漏 ${role}`).toContain(`'${role}'`);
    }
    for (const role of ["SALES_STAFF", "READONLY", "FINANCE_STAFF", "CUSTOMER_SERVICE"]) {
      expect(receiveStmt, `receive 不应授予 ${role}`).not.toContain(role);
      expect(pickStmt, `pick 不应授予 ${role}`).not.toContain(role);
    }
    // dispatch/deliver 仅 STORE_ADMIN / STORE_MANAGER（租户级 * 由权限匹配器兜底）
    const dispatchStmt = readSql().statements.find((s) => s.includes("JSON_ARRAY_APPEND(permissions, '$', 'sale:fulfillment-dispatch')"))!;
    expect(dispatchStmt).toContain("STORE_ADMIN");
    expect(dispatchStmt).toContain("STORE_MANAGER");
    expect(dispatchStmt).not.toContain("WAREHOUSE_STAFF");
    expect(dispatchStmt).not.toContain("STORE_OPERATOR");
    expect(dispatchStmt).not.toContain("SALES_STAFF");
    const deliverStmt = readSql().statements.find((s) => s.includes("JSON_ARRAY_APPEND(permissions, '$', 'sale:fulfillment-deliver')"))!;
    expect(deliverStmt).toContain("STORE_ADMIN");
    expect(deliverStmt).toContain("STORE_MANAGER");
    expect(deliverStmt).not.toContain("SALES_STAFF");
  });

  it("包含回滚边界与执行提醒（生产默认写闸门 block 说明）", () => {
    const { raw } = readSql();
    expect(raw).toContain("回滚边界");
    expect(raw).toContain("MIGRATION_WRITE_GATE=allow");
    expect(raw).toContain("DELETE FROM t_sys_menu WHERE menu_code IN");
  });

  it("跑后核对 SELECT 覆盖权限点与角色授权计数", () => {
    const { statements } = readSql();
    const selects = statements.filter((s) => /^SELECT/i.test(s.trim()));
    expect(selects.some((s) => s.includes("t_sys_menu"))).toBe(true);
    expect(selects.some((s) => s.includes("t_sys_role"))).toBe(true);
    expect(selects.some((s) => s.includes("receive_cnt") && s.includes("deliver_cnt"))).toBe(true);
  });
});
