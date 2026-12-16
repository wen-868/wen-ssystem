-- 2026-12-16 本卡 MS-TOTAL-TENANT-REGISTER-INSTANT-01（R1/R2 返工版）
-- 初始化数据表的编码唯一键由全局单列收敛为 (tenant_id, <code>)，与 t_payment_method(tenant_id, method_code) 同口径：
--   t_price_level.level_code -> (tenant_id, level_code)
--   t_store.store_code      -> (tenant_id, store_code)
-- t_tenant.tenant_code 保持原有 uk_tenant_code 全局唯一，本迁移不改动 t_tenant（R1）。
-- 本文件幂等（R2）：runMigrations 每次启动全量执行，先以 information_schema.STATISTICS 判存在性再 PREPARE/EXECUTE，
-- 重复执行不产生 "Can't DROP INDEX" 报错（写法参照 125 / 169）。

-- ── t_price_level：drop 旧全局唯一 level_code（仅当存在）
SET @s211_level_old = (SELECT COUNT(*) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_price_level' AND INDEX_NAME = 'level_code');
SET @s211_ddl = IF(@s211_level_old > 0, 'ALTER TABLE `t_price_level` DROP INDEX `level_code`', 'SELECT ''SKIP t_price_level.level_code'' AS s211_step');
PREPARE s211_stmt FROM @s211_ddl; EXECUTE s211_stmt; DEALLOCATE PREPARE s211_stmt;

-- ── t_price_level：add 新 (tenant_id, level_code) 唯一键（仅当不存在）
SET @s211_level_new = (SELECT COUNT(*) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_price_level' AND INDEX_NAME = 'uk_price_level_tenant_code');
SET @s211_ddl = IF(@s211_level_new = 0, 'ALTER TABLE `t_price_level` ADD UNIQUE KEY `uk_price_level_tenant_code` (`tenant_id`, `level_code`)', 'SELECT ''SKIP t_price_level.uk_price_level_tenant_code'' AS s211_step');
PREPARE s211_stmt FROM @s211_ddl; EXECUTE s211_stmt; DEALLOCATE PREPARE s211_stmt;

-- ── t_store：drop 旧全局唯一 uk_store_code（仅当存在）
SET @s211_store_old = (SELECT COUNT(*) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_store' AND INDEX_NAME = 'uk_store_code');
SET @s211_ddl = IF(@s211_store_old > 0, 'ALTER TABLE `t_store` DROP INDEX `uk_store_code`', 'SELECT ''SKIP t_store.uk_store_code'' AS s211_step');
PREPARE s211_stmt FROM @s211_ddl; EXECUTE s211_stmt; DEALLOCATE PREPARE s211_stmt;

-- ── t_store：add 新 (tenant_id, store_code) 唯一键（仅当不存在）
SET @s211_store_new = (SELECT COUNT(*) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_store' AND INDEX_NAME = 'uk_store_tenant_code');
SET @s211_ddl = IF(@s211_store_new = 0, 'ALTER TABLE `t_store` ADD UNIQUE KEY `uk_store_tenant_code` (`tenant_id`, `store_code`)', 'SELECT ''SKIP t_store.uk_store_tenant_code'' AS s211_step');
PREPARE s211_stmt FROM @s211_ddl; EXECUTE s211_stmt; DEALLOCATE PREPARE s211_stmt;
