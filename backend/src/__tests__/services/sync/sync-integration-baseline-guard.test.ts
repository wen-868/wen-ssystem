/**
 * MS-TOTAL-OFFLINE-SYNC-CONTRACT-INTEGRATION-01 集成守卫（静态断言）
 *
 * 锁定的回归面：
 *  - 当前基线已有迁移 212/213 与基线表结构不被 A2 集成覆盖/丢失；
 *  - 迁移 217/218 按序保留，最高编号 218，不复用更高编号；
 *  - 迁移 217 幂等建表 + 唯一键 (tenant_id, action, idempotency_key)，docs/init_database.sql 同步；
 *  - 离线订单必须复用 createSaleBill（源码不得直接 INSERT t_sale_bill 绕过领域服务）；
 *  - 增量必须加载单位链/库存并使用幂等执行器；
 *  - 路由 offline-orders 必须挂 requirePermission("sale:create")。
 */
import { describe, it, expect } from "vitest";
import { readFileSync, readdirSync, existsSync } from "node:fs";
import { resolve } from "node:path";

const WT = resolve(__dirname, "../../../../..");
const MIG_DIR = resolve(WT, "docs/migrations");
const INIT_SQL = resolve(WT, "docs/init_database.sql");
const DELTA_SRC = resolve(WT, "backend/src/services/sync/delta-sync.service.ts");
const SYNC_ROUTES = resolve(WT, "backend/src/routes/sync.routes.ts");
const C6_TEST = resolve(WT, "backend/src/__tests__/shared/migration-c6-4-1.test.ts");
const read = (p: string) => readFileSync(p, "utf8").replace(/\r\n/g, "\n");

describe("集成守卫 · 当前基线迁移与启动/权限资产不被回退", () => {
  it("当前基线已有迁移 212/213 完好（A2 集成不得覆盖/删除）", () => {
    const f212 = resolve(MIG_DIR, "212_单据明细单位快照.sql");
    const f213 = resolve(MIG_DIR, "213_商品档案定时同步.sql");
    expect(existsSync(f212)).toBe(true);
    expect(existsSync(f213)).toBe(true);
    const s212 = read(f212);
    expect(s212).toContain("212 document item unit snapshot columns ready");
    expect(s212).toContain("MODIFY COLUMN box_ratio DECIMAL(18,6)");
    expect(s212).toContain("t_sale_bill_item");
    const s213 = read(f213);
    expect(s213).toContain("213 product archive sync schema ready");
    expect(s213).toContain("CREATE TABLE IF NOT EXISTS t_library_sku_unit");
    expect(s213).toContain("CREATE TABLE IF NOT EXISTS t_library_archive_sync_run");
  });

  it("当前迁移链最高编号 = 218（217/218 不复用更高编号）且测试期望一致", () => {
    const files = readdirSync(MIG_DIR).filter((f) => f.endsWith(".sql"));
    const numbers = files
      .map((f) => (/^(\d{3})_/.exec(f) ?? [])[1])
      .filter((v): v is string => !!v)
      .map(Number);
    expect(Math.max(...numbers)).toBe(218);
    expect(files.filter((f) => f.startsWith("217_"))).toEqual(["217_sync_idempotency.sql"]);
    expect(files.filter((f) => f.startsWith("218_"))).toEqual(["218_retail_schema_align.sql"]);
    const c6 = read(C6_TEST);
    expect(c6).toMatch(/const EXPECTED_MAX_MIGRATION = 218;/);
    expect(c6).not.toMatch(/const EXPECTED_MAX_MIGRATION = 213;/);
  });

  it("init_database.sql 保留当前基线表结构并同步 t_sync_idempotency（唯一键完好）", () => {
    const init = read(INIT_SQL);
    expect(init).toContain("CREATE TABLE IF NOT EXISTS t_store_status_log");
    expect(init).toContain("CREATE TABLE IF NOT EXISTS t_sync_idempotency");
    expect(init).toContain("UNIQUE KEY uk_sync_idempotency (tenant_id, action, idempotency_key)");
    expect(init).toContain("payload_hash CHAR(64) NOT NULL");
  });

  it("迁移 217 幂等建表（CREATE TABLE IF NOT EXISTS + 唯一键，无破坏性写）", () => {
    const mig = read(resolve(MIG_DIR, "217_sync_idempotency.sql"));
    expect(mig).toContain("CREATE TABLE IF NOT EXISTS t_sync_idempotency");
    expect(mig).toContain("UNIQUE KEY uk_sync_idempotency (tenant_id, action, idempotency_key)");
    expect(mig).not.toMatch(/^\s*(DROP|ALTER|UPDATE|DELETE|REPLACE)\b/im);
  });
});

describe("集成守卫 · 离线同步必须走真实领域服务与幂等/单位链/权限门", () => {
  it("delta-sync.service 复用 createSaleBill，源码无直接 INSERT t_sale_bill 绕过", () => {
    const src = read(DELTA_SRC);
    expect(src).toMatch(/import\s*\{\s*createSaleBill\s*\}\s*from\s*"\.\.\/store\/sale-bill\.service"/);
    expect(src).toContain("await createSaleBill({");
    expect(src).not.toMatch(/INSERT\s+INTO\s+t_sale_bill\b/i);
    expect(src).not.toMatch(/INSERT\s+INTO\s+t_sale_bill_item\b/i);
  });

  it("delta-sync.service 使用通用幂等执行器（executeSyncIdempotent + 租户+动作+幂等键）", () => {
    const src = read(DELTA_SRC);
    expect(src).toContain("executeSyncIdempotent");
    expect(src).toContain("SYNC_IDEMPOTENCY_ACTION_OFFLINE_ORDER");
    expect(src).not.toMatch(/CREATE TABLE.*t_sync_idempotency/);
  });

  it("商品增量加载完整单位链（t_product_sku_unit）与库存（t_inventory_balance），并带租户条件", () => {
    const src = read(DELTA_SRC);
    expect(src).toContain("loadProductUnitsBySkuIds");
    expect(src).toContain("FROM t_product_sku_unit");
    expect(src).toContain("FROM t_inventory_balance");
    expect(src).toContain("s.tenant_id = ?");
    expect(src).toContain("ib.tenant_id = ?");
  });

  it("offline-orders 路由行级 requirePermission(\"sale:create\")（与在线开单同码）", () => {
    const src = read(SYNC_ROUTES);
    expect(src).toContain('requirePermission("sale:create")');
    expect(src).toMatch(/router\.post\(\s*"\/offline-orders"\s*,\s*requirePermission\("sale:create"\)/);
  });

  it("R1：离线明细保留 inputUnit/inputQty；库存前置校验复用 loadSkuUnitContexts+resolveSkuLine 动态单位链，不再按 box_ratio 硬算", () => {
    const src = read(DELTA_SRC);
    const normalizeFn = src.slice(src.indexOf("function normalizeOfflineOrderItems"), src.indexOf("async function assertOfflineOrderStock"));
    expect(normalizeFn).toContain("inputUnit");
    expect(normalizeFn).toContain("inputQty");
    expect(normalizeFn).toContain("rawInputUnit");
    expect(normalizeFn).toContain("rawInputQty");
    expect(src).toContain('import { loadSkuUnitContexts, resolveSkuLine } from "../../shared/unit-calc"');
    const stockFn = src.slice(src.indexOf("async function assertOfflineOrderStock"), src.indexOf("export async function submitOfflineOrders"));
    expect(stockFn).toContain("loadSkuUnitContexts(skuIds, tenantId, { fallbackMissing: false })");
    expect(stockFn).toContain("resolveSkuLine(ctx, it, 0)");
    expect(stockFn).not.toMatch(/box_ratio|boxRatio/);
    expect(stockFn).not.toMatch(/Number\(it\.boxQty/);
  });
});
