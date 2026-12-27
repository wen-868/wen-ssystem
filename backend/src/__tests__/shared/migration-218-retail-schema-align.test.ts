/**
 * 迁移 218：补齐 017/074 即时零售表结构漂移
 *
 * 防回退点：
 * - 017 先建表后，074 的 CREATE TABLE IF NOT EXISTS 不再补列；
 * - store_id / sku_id / platform / platform_order_id 缺失导致即时零售接口 500；
 * - 多张租户表的 tenant_id 仍为 VARCHAR(32)，无法承载 36 位 UUID 租户。
 */
import { describe, it, expect } from "vitest";
import { existsSync, readFileSync } from "node:fs";
import { resolve } from "node:path";

const MIGRATIONS_DIR = resolve(__dirname, "../../../../docs/migrations");
const MIG_218 = "218_retail_schema_align.sql";
const MANIFEST = resolve(__dirname, "../../../../deploy/migrations-manifest.txt");

const raw = readFileSync(resolve(MIGRATIONS_DIR, MIG_218), "utf-8").replace(/\r\n/g, "\n");
const executable = raw
  .split("\n")
  .filter((line) => !line.trim().startsWith("--"))
  .join("\n");

describe("迁移 218 · 即时零售表结构对齐", () => {
  it("文件存在、已登记部署清单，且只做条件化结构迁移", () => {
    expect(existsSync(resolve(MIGRATIONS_DIR, MIG_218))).toBe(true);
    expect(readFileSync(MANIFEST, "utf-8")).toContain(MIG_218);
    expect(executable).toContain("information_schema.COLUMNS");
    expect(executable).toContain("PREPARE s218_stmt");
    expect(executable).not.toMatch(/^\s*(DROP|TRUNCATE|DELETE|INSERT|UPDATE|REPLACE)\b/im);
  });

  it("补齐即时零售 5 张旧表的关键列与索引", () => {
    const required = [
      "t_retail_shop_config",
      "t_retail_category",
      "t_retail_product",
      "t_retail_order",
      "t_retail_banner",
      "store_id",
      "sku_id",
      "platform",
      "platform_order_id",
      "idx_retail_shop_store_tenant",
      "idx_retail_category_store_tenant",
      "idx_retail_product_store_tenant",
      "idx_retail_order_store_tenant",
      "idx_retail_banner_store_tenant",
    ];
    for (const token of required) {
      expect(executable).toContain(token);
    }
  });

  it("全部承载租户 UUID 的即时零售/平台表均放宽到 VARCHAR(64)", () => {
    const tenantTables = [
      "t_retail_shop_config",
      "t_retail_category",
      "t_retail_product",
      "t_retail_order",
      "t_retail_order_item",
      "t_platform_config",
      "t_platform_order",
      "t_platform_product_map",
      "t_retail_review",
    ];
    for (const table of tenantTables) {
      expect(executable).toContain(table);
    }
    expect(executable.match(/CHARACTER_MAXIMUM_LENGTH < 64/g)?.length).toBeGreaterThanOrEqual(tenantTables.length);
    expect(executable.match(/VARCHAR\(64\)/g)?.length).toBeGreaterThanOrEqual(tenantTables.length);
  });
});
