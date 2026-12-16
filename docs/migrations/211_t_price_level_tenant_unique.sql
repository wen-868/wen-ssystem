-- 2026-12-16 本卡 MS-TOTAL-TENANT-REGISTER-INSTANT-01
-- 初始化数据表的唯一键由全局单列收敛为 (tenant_id, <code>)，
-- 与 t_payment_method(tenant_id, method_code)同口径：
-- t_price_level.level_code / t_tenant.tenant_code / t_store.store_code 允许各租户独立使用相同编码。
ALTER TABLE t_price_level DROP INDEX level_code;
ALTER TABLE t_price_level ADD UNIQUE KEY uk_price_level_tenant_code (tenant_id, level_code);
ALTER TABLE t_tenant DROP INDEX uk_tenant_code;
ALTER TABLE t_tenant ADD UNIQUE KEY uk_tenant_tenant_code (tenant_id, tenant_code);
ALTER TABLE t_store DROP INDEX uk_store_code;
ALTER TABLE t_store ADD UNIQUE KEY uk_store_tenant_code (tenant_id, store_code);
