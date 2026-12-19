SET @s214_need = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_order_progress_event' AND COLUMN_NAME = 'tenant_id' AND CHARACTER_MAXIMUM_LENGTH < 36);
SET @s214_ddl = IF(@s214_need > 0, 'ALTER TABLE `t_order_progress_event` MODIFY COLUMN `tenant_id` VARCHAR(36) NOT NULL COMMENT ''租户ID（查询侧强制 WHERE tenant_id = ?）''', 'SELECT ''SKIP t_order_progress_event.tenant_id already >= 36'' AS s214_step');
PREPARE s214_stmt FROM @s214_ddl; EXECUTE s214_stmt; DEALLOCATE PREPARE s214_stmt;
SELECT COLUMN_TYPE, CHARACTER_MAXIMUM_LENGTH, IS_NULLABLE FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_order_progress_event' AND COLUMN_NAME = 'tenant_id';
SELECT INDEX_NAME, NON_UNIQUE, GROUP_CONCAT(COLUMN_NAME ORDER BY SEQ_IN_INDEX) AS index_cols FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_order_progress_event' GROUP BY INDEX_NAME, NON_UNIQUE ORDER BY INDEX_NAME;

-- 2026-12-17 本卡 MS-TOTAL-ORDER-PROGRESS-TENANT-ID-01（门2 后继）
-- t_order_progress_event.tenant_id 由 VARCHAR(32) 扩容为 VARCHAR(36)，与 t_tenant.id 的 36 位 UUID 租户口径一致。
-- 幂等：先查 information_schema.COLUMNS 的 CHARACTER_MAXIMUM_LENGTH 是否小于 36，仅需要时 MODIFY COLUMN。
-- MODIFY COLUMN 仅改列宽，不 DROP 任何索引，保留既有 PRIMARY / uk_source_event / uk_idempotency / uk_order_seq / idx_tenant_order / idx_created。
-- 历史迁移 209 的既有执行语义不改动，本迁移可在已有库与全新库重复执行。
