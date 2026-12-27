SET @s218_shop_store_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_shop_config' AND COLUMN_NAME = 'store_id');
SET @s218_shop_store_ddl = IF(@s218_shop_store_col = 0, 'ALTER TABLE `t_retail_shop_config` ADD COLUMN `store_id` BIGINT NULL COMMENT ''门店ID'' AFTER `id`', 'SELECT ''SKIP t_retail_shop_config.store_id'' AS s218_step');
PREPARE s218_stmt FROM @s218_shop_store_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_shop_tenant_need = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_shop_config' AND COLUMN_NAME = 'tenant_id' AND CHARACTER_MAXIMUM_LENGTH < 64);
SET @s218_shop_tenant_coll = (SELECT COLLATION_NAME FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_shop_config' AND COLUMN_NAME = 'tenant_id' LIMIT 1);
SET @s218_shop_tenant_ddl = IF(@s218_shop_tenant_need > 0, CONCAT('ALTER TABLE `t_retail_shop_config` MODIFY COLUMN `tenant_id` VARCHAR(64) NOT NULL COLLATE ', COALESCE(@s218_shop_tenant_coll, 'utf8mb4_unicode_ci')), 'SELECT ''SKIP t_retail_shop_config.tenant_id >= 64'' AS s218_step');
PREPARE s218_stmt FROM @s218_shop_tenant_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_shop_idx = (SELECT COUNT(*) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_shop_config' AND INDEX_NAME = 'idx_retail_shop_store_tenant');
SET @s218_shop_idx_ddl = IF(@s218_shop_idx = 0, 'ALTER TABLE `t_retail_shop_config` ADD KEY `idx_retail_shop_store_tenant` (`tenant_id`, `store_id`)', 'SELECT ''SKIP idx_retail_shop_store_tenant'' AS s218_step');
PREPARE s218_stmt FROM @s218_shop_idx_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_cat_store_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_category' AND COLUMN_NAME = 'store_id');
SET @s218_cat_store_ddl = IF(@s218_cat_store_col = 0, 'ALTER TABLE `t_retail_category` ADD COLUMN `store_id` BIGINT NULL COMMENT ''门店ID'' AFTER `id`', 'SELECT ''SKIP t_retail_category.store_id'' AS s218_step');
PREPARE s218_stmt FROM @s218_cat_store_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_cat_tenant_need = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_category' AND COLUMN_NAME = 'tenant_id' AND CHARACTER_MAXIMUM_LENGTH < 64);
SET @s218_cat_tenant_coll = (SELECT COLLATION_NAME FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_category' AND COLUMN_NAME = 'tenant_id' LIMIT 1);
SET @s218_cat_tenant_ddl = IF(@s218_cat_tenant_need > 0, CONCAT('ALTER TABLE `t_retail_category` MODIFY COLUMN `tenant_id` VARCHAR(64) NOT NULL COLLATE ', COALESCE(@s218_cat_tenant_coll, 'utf8mb4_unicode_ci')), 'SELECT ''SKIP t_retail_category.tenant_id >= 64'' AS s218_step');
PREPARE s218_stmt FROM @s218_cat_tenant_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_cat_idx = (SELECT COUNT(*) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_category' AND INDEX_NAME = 'idx_retail_category_store_tenant');
SET @s218_cat_idx_ddl = IF(@s218_cat_idx = 0, 'ALTER TABLE `t_retail_category` ADD KEY `idx_retail_category_store_tenant` (`tenant_id`, `store_id`)', 'SELECT ''SKIP idx_retail_category_store_tenant'' AS s218_step');
PREPARE s218_stmt FROM @s218_cat_idx_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_prod_sku_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_product' AND COLUMN_NAME = 'sku_id');
SET @s218_prod_sku_ddl = IF(@s218_prod_sku_col = 0, 'ALTER TABLE `t_retail_product` ADD COLUMN `sku_id` BIGINT NULL COMMENT ''本地SKU ID'' AFTER `product_id`', 'SELECT ''SKIP t_retail_product.sku_id'' AS s218_step');
PREPARE s218_stmt FROM @s218_prod_sku_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_prod_store_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_product' AND COLUMN_NAME = 'store_id');
SET @s218_prod_store_ddl = IF(@s218_prod_store_col = 0, 'ALTER TABLE `t_retail_product` ADD COLUMN `store_id` BIGINT NULL COMMENT ''门店ID'' AFTER `sku_id`', 'SELECT ''SKIP t_retail_product.store_id'' AS s218_step');
PREPARE s218_stmt FROM @s218_prod_store_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_prod_tenant_need = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_product' AND COLUMN_NAME = 'tenant_id' AND CHARACTER_MAXIMUM_LENGTH < 64);
SET @s218_prod_tenant_coll = (SELECT COLLATION_NAME FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_product' AND COLUMN_NAME = 'tenant_id' LIMIT 1);
SET @s218_prod_tenant_ddl = IF(@s218_prod_tenant_need > 0, CONCAT('ALTER TABLE `t_retail_product` MODIFY COLUMN `tenant_id` VARCHAR(64) NOT NULL COLLATE ', COALESCE(@s218_prod_tenant_coll, 'utf8mb4_unicode_ci')), 'SELECT ''SKIP t_retail_product.tenant_id >= 64'' AS s218_step');
PREPARE s218_stmt FROM @s218_prod_tenant_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_prod_idx = (SELECT COUNT(*) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_product' AND INDEX_NAME = 'idx_retail_product_store_tenant');
SET @s218_prod_idx_ddl = IF(@s218_prod_idx = 0, 'ALTER TABLE `t_retail_product` ADD KEY `idx_retail_product_store_tenant` (`tenant_id`, `store_id`)', 'SELECT ''SKIP idx_retail_product_store_tenant'' AS s218_step');
PREPARE s218_stmt FROM @s218_prod_idx_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_order_store_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_order' AND COLUMN_NAME = 'store_id');
SET @s218_order_store_ddl = IF(@s218_order_store_col = 0, 'ALTER TABLE `t_retail_order` ADD COLUMN `store_id` BIGINT NULL COMMENT ''门店ID'' AFTER `user_id`', 'SELECT ''SKIP t_retail_order.store_id'' AS s218_step');
PREPARE s218_stmt FROM @s218_order_store_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_order_platform_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_order' AND COLUMN_NAME = 'platform');
SET @s218_order_platform_ddl = IF(@s218_order_platform_col = 0, 'ALTER TABLE `t_retail_order` ADD COLUMN `platform` VARCHAR(20) NULL COMMENT ''来源平台'' AFTER `cancel_reason`', 'SELECT ''SKIP t_retail_order.platform'' AS s218_step');
PREPARE s218_stmt FROM @s218_order_platform_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_order_platform_no_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_order' AND COLUMN_NAME = 'platform_order_id');
SET @s218_order_platform_no_ddl = IF(@s218_order_platform_no_col = 0, 'ALTER TABLE `t_retail_order` ADD COLUMN `platform_order_id` VARCHAR(64) NULL COMMENT ''平台订单号'' AFTER `platform`', 'SELECT ''SKIP t_retail_order.platform_order_id'' AS s218_step');
PREPARE s218_stmt FROM @s218_order_platform_no_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_order_tenant_need = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_order' AND COLUMN_NAME = 'tenant_id' AND CHARACTER_MAXIMUM_LENGTH < 64);
SET @s218_order_tenant_coll = (SELECT COLLATION_NAME FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_order' AND COLUMN_NAME = 'tenant_id' LIMIT 1);
SET @s218_order_tenant_ddl = IF(@s218_order_tenant_need > 0, CONCAT('ALTER TABLE `t_retail_order` MODIFY COLUMN `tenant_id` VARCHAR(64) NOT NULL COLLATE ', COALESCE(@s218_order_tenant_coll, 'utf8mb4_unicode_ci')), 'SELECT ''SKIP t_retail_order.tenant_id >= 64'' AS s218_step');
PREPARE s218_stmt FROM @s218_order_tenant_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_order_idx = (SELECT COUNT(*) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_order' AND INDEX_NAME = 'idx_retail_order_store_tenant');
SET @s218_order_idx_ddl = IF(@s218_order_idx = 0, 'ALTER TABLE `t_retail_order` ADD KEY `idx_retail_order_store_tenant` (`tenant_id`, `store_id`)', 'SELECT ''SKIP idx_retail_order_store_tenant'' AS s218_step');
PREPARE s218_stmt FROM @s218_order_idx_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_item_tenant_need = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_order_item' AND COLUMN_NAME = 'tenant_id' AND CHARACTER_MAXIMUM_LENGTH < 64);
SET @s218_item_tenant_coll = (SELECT COLLATION_NAME FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_order_item' AND COLUMN_NAME = 'tenant_id' LIMIT 1);
SET @s218_item_tenant_ddl = IF(@s218_item_tenant_need > 0, CONCAT('ALTER TABLE `t_retail_order_item` MODIFY COLUMN `tenant_id` VARCHAR(64) NOT NULL COLLATE ', COALESCE(@s218_item_tenant_coll, 'utf8mb4_unicode_ci')), 'SELECT ''SKIP t_retail_order_item.tenant_id >= 64'' AS s218_step');
PREPARE s218_stmt FROM @s218_item_tenant_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_banner_store_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_banner' AND COLUMN_NAME = 'store_id');
SET @s218_banner_store_ddl = IF(@s218_banner_store_col = 0, 'ALTER TABLE `t_retail_banner` ADD COLUMN `store_id` BIGINT NULL COMMENT ''门店ID'' AFTER `status`', 'SELECT ''SKIP t_retail_banner.store_id'' AS s218_step');
PREPARE s218_stmt FROM @s218_banner_store_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_banner_idx = (SELECT COUNT(*) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_banner' AND INDEX_NAME = 'idx_retail_banner_store_tenant');
SET @s218_banner_idx_ddl = IF(@s218_banner_idx = 0, 'ALTER TABLE `t_retail_banner` ADD KEY `idx_retail_banner_store_tenant` (`tenant_id`, `store_id`)', 'SELECT ''SKIP idx_retail_banner_store_tenant'' AS s218_step');
PREPARE s218_stmt FROM @s218_banner_idx_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_platform_cfg_tenant_need = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_platform_config' AND COLUMN_NAME = 'tenant_id' AND CHARACTER_MAXIMUM_LENGTH < 64);
SET @s218_platform_cfg_tenant_coll = (SELECT COLLATION_NAME FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_platform_config' AND COLUMN_NAME = 'tenant_id' LIMIT 1);
SET @s218_platform_cfg_tenant_ddl = IF(@s218_platform_cfg_tenant_need > 0, CONCAT('ALTER TABLE `t_platform_config` MODIFY COLUMN `tenant_id` VARCHAR(64) NOT NULL COLLATE ', COALESCE(@s218_platform_cfg_tenant_coll, 'utf8mb4_unicode_ci')), 'SELECT ''SKIP t_platform_config.tenant_id >= 64'' AS s218_step');
PREPARE s218_stmt FROM @s218_platform_cfg_tenant_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_platform_order_tenant_need = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_platform_order' AND COLUMN_NAME = 'tenant_id' AND CHARACTER_MAXIMUM_LENGTH < 64);
SET @s218_platform_order_tenant_coll = (SELECT COLLATION_NAME FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_platform_order' AND COLUMN_NAME = 'tenant_id' LIMIT 1);
SET @s218_platform_order_tenant_ddl = IF(@s218_platform_order_tenant_need > 0, CONCAT('ALTER TABLE `t_platform_order` MODIFY COLUMN `tenant_id` VARCHAR(64) NOT NULL COLLATE ', COALESCE(@s218_platform_order_tenant_coll, 'utf8mb4_unicode_ci')), 'SELECT ''SKIP t_platform_order.tenant_id >= 64'' AS s218_step');
PREPARE s218_stmt FROM @s218_platform_order_tenant_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_platform_map_tenant_need = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_platform_product_map' AND COLUMN_NAME = 'tenant_id' AND CHARACTER_MAXIMUM_LENGTH < 64);
SET @s218_platform_map_tenant_coll = (SELECT COLLATION_NAME FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_platform_product_map' AND COLUMN_NAME = 'tenant_id' LIMIT 1);
SET @s218_platform_map_tenant_ddl = IF(@s218_platform_map_tenant_need > 0, CONCAT('ALTER TABLE `t_platform_product_map` MODIFY COLUMN `tenant_id` VARCHAR(64) NOT NULL COLLATE ', COALESCE(@s218_platform_map_tenant_coll, 'utf8mb4_unicode_ci')), 'SELECT ''SKIP t_platform_product_map.tenant_id >= 64'' AS s218_step');
PREPARE s218_stmt FROM @s218_platform_map_tenant_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SET @s218_review_tenant_need = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_review' AND COLUMN_NAME = 'tenant_id' AND CHARACTER_MAXIMUM_LENGTH < 64);
SET @s218_review_tenant_coll = (SELECT COLLATION_NAME FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_retail_review' AND COLUMN_NAME = 'tenant_id' LIMIT 1);
SET @s218_review_tenant_ddl = IF(@s218_review_tenant_need > 0, CONCAT('ALTER TABLE `t_retail_review` MODIFY COLUMN `tenant_id` VARCHAR(64) NOT NULL COLLATE ', COALESCE(@s218_review_tenant_coll, 'utf8mb4_unicode_ci')), 'SELECT ''SKIP t_retail_review.tenant_id >= 64'' AS s218_step');
PREPARE s218_stmt FROM @s218_review_tenant_ddl; EXECUTE s218_stmt; DEALLOCATE PREPARE s218_stmt;

SELECT TABLE_NAME, COLUMN_NAME, COLUMN_TYPE, CHARACTER_MAXIMUM_LENGTH
FROM information_schema.COLUMNS
WHERE TABLE_SCHEMA = DATABASE()
  AND TABLE_NAME IN (
    't_retail_shop_config','t_retail_category','t_retail_product','t_retail_order',
    't_retail_order_item','t_retail_banner','t_platform_config','t_platform_order',
    't_platform_product_map','t_retail_review'
  )
  AND COLUMN_NAME IN ('store_id','sku_id','platform','platform_order_id','tenant_id')
ORDER BY TABLE_NAME, ORDINAL_POSITION;

-- 编号 218｜MS-MOB-HYBRID-RELEASE-01 发布阻断修复
-- 017 与 074 重复建 t_retail_* 表。空库按迁移顺序执行时 017 先建表，074 的
-- CREATE TABLE IF NOT EXISTS 不再补列，导致正式环境缺少 store_id/sku_id/platform
-- 且部分 tenant_id 仍为 32 位，无法承载 36 位 UUID 租户。
-- 本迁移只在信息架构确认列缺失或列宽不足时 ALTER，不改写业务数据，可重复执行。
