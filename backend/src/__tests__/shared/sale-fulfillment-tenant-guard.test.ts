/**
 * MS-TOTAL-OFFLINE-SYNC-FULFILLMENT-ALIGN-01：履约租户隔离静态守卫
 * 真实 API 已验证跨租户 404/队列隔离；本守卫锁死 SQL 形态，防止 tenant_id 条件被弱化成恒真
 * （mutation M3 把 loadBillForUpdate 的 tenant_id 条件改 OR 1=1 时必须点名红）。
 */
import { describe, it, expect } from "vitest";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";

const WT = resolve(__dirname, "../../../..");
const SERVICE = resolve(WT, "backend/src/services/store/sale-bill-fulfillment.service.ts");
const MW = resolve(WT, "backend/src/middleware/sale-fulfillment-auth.ts");
const read = (p: string) => readFileSync(p, "utf8").replace(/\r\n/g, "\n");

describe("履约租户隔离守卫（静态 SQL 形态）", () => {
  it("loadBillForUpdate 按 bill_no + tenant_id 双条件加锁查询", () => {
    const s = read(SERVICE);
    expect(s).toContain("FROM t_sale_bill WHERE bill_no = ? AND tenant_id = ? FOR UPDATE");
    expect(s).not.toMatch(/tenant_id\s*=\s*\?\s*OR\s*1\s*=\s*1/i);
    expect(s).not.toMatch(/tenant_id\s+is\s+not\s+null/i);
  });

  it("履约详情/明细读取按 b.tenant_id / tenant_id 过滤，不跨租户读单或明细", () => {
    const s = read(SERVICE);
    expect(s).toContain("FROM t_sale_bill b WHERE b.bill_no = ? AND b.tenant_id = ?");
    expect(s).toMatch(/FROM t_sale_bill_item WHERE bill_no = \? AND tenant_id = \? ORDER BY id/);
  });

  it("队列查询 whereSql 含 tenant_id 且强制门店/角色隔离", () => {
    const s = read(SERVICE);
    expect(s).toContain('const where: string[] = ["tenant_id = ?"]');
    expect(s).toContain('where.push("store_id = ?")');
    expect(s).toContain("hasTenantWideRole(actor)");
    expect(s).toContain("actor.tenantId");
  });

  it("配送员身份绑定中间件按 bill_no + 调用者租户查询销售单", () => {
    const m = read(MW);
    expect(m).toContain("FROM t_sale_bill WHERE bill_no = ? AND tenant_id = ?");
    expect(m).not.toMatch(/tenant_id\s*=\s*\?\s*OR\s*1\s*=\s*1/i);
    expect(m).toContain("delivery_person_id");
    expect(m).toContain("userStoreId");
  });
});
