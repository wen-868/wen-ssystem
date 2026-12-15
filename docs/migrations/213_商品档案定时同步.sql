-- 迁移编号：213
-- 描述：总台商品中心扩展商品档案字段、完整多单位链与定时同步运行记录
-- 幂等性：建表使用 IF NOT EXISTS；列和索引用 information_schema 检查后动态执行
-- 范围：t_library_spu / t_library_sku / t_library_sku_unit / t_library_archive_sync_run

CREATE TABLE IF NOT EXISTS t_library_sku_unit (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '主键',
  sku_id BIGINT UNSIGNED NOT NULL COMMENT '商品库 SKU ID（关联 t_library_sku）',
  unit_name VARCHAR(32) NOT NULL COMMENT '单位名称（可自定义）',
  ratio DECIMAL(18,6) NOT NULL DEFAULT 1.000000 COMMENT '相对最小基准单位的换算因子',
  barcode VARCHAR(128) DEFAULT NULL COMMENT '该单位独立条码',
  retail_price DECIMAL(12,2) DEFAULT NULL COMMENT '该单位零售价',
  wholesale_price DECIMAL(12,2) DEFAULT NULL COMMENT '该单位批发价',
  store_price DECIMAL(12,2) DEFAULT NULL COMMENT '该单位门店价',
  miniapp_price DECIMAL(12,2) DEFAULT NULL COMMENT '该单位小程序价',
  is_base TINYINT(1) NOT NULL DEFAULT 0 COMMENT '是否商品主单位',
  sort_no INT NOT NULL DEFAULT 0 COMMENT '排序号',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (id),
  UNIQUE KEY uk_library_sku_unit (sku_id, unit_name),
  KEY idx_library_sku_unit_sku (sku_id),
  KEY idx_library_sku_unit_barcode (barcode)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='商品库 SKU 多单位链';

CREATE TABLE IF NOT EXISTS t_library_archive_sync_run (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '主键',
  tenant_id VARCHAR(36) NOT NULL COMMENT '商品档案来源租户',
  trigger_type VARCHAR(16) NOT NULL DEFAULT 'CRON' COMMENT '触发方式：CRON/MANUAL',
  status VARCHAR(16) NOT NULL DEFAULT 'RUNNING' COMMENT '状态：RUNNING/SUCCESS/FAILED/SKIPPED',
  total_spus INT NOT NULL DEFAULT 0 COMMENT '来源商品总数',
  synced_spus INT NOT NULL DEFAULT 0 COMMENT '成功同步商品数',
  skipped_spus INT NOT NULL DEFAULT 0 COMMENT '跳过商品数',
  total_skus INT NOT NULL DEFAULT 0 COMMENT '来源 SKU 总数',
  synced_skus INT NOT NULL DEFAULT 0 COMMENT '成功同步 SKU 数',
  conflicts INT NOT NULL DEFAULT 0 COMMENT '条码或唯一键冲突数',
  error_message TEXT DEFAULT NULL COMMENT '失败原因',
  operator_name VARCHAR(64) DEFAULT NULL COMMENT '手动触发操作人',
  started_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '开始时间',
  finished_at DATETIME DEFAULT NULL COMMENT '结束时间',
  PRIMARY KEY (id),
  KEY idx_archive_sync_started (started_at),
  KEY idx_archive_sync_tenant_status (tenant_id, status)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='商品档案同步总台商品中心运行记录';

SET @s213__spu_category_name_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_spu' AND COLUMN_NAME = 'category_name');
SET @s213__spu_category_name_sql = IF(@s213__spu_category_name_col = 0, 'ALTER TABLE t_library_spu ADD COLUMN category_name VARCHAR(128) DEFAULT NULL COMMENT ''类目名称快照''', 'SELECT ''t_library_spu.category_name 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__spu_category_name_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__spu_category_path_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_spu' AND COLUMN_NAME = 'category_path');
SET @s213__spu_category_path_sql = IF(@s213__spu_category_path_col = 0, 'ALTER TABLE t_library_spu ADD COLUMN category_path VARCHAR(255) DEFAULT NULL COMMENT ''类目路径快照''', 'SELECT ''t_library_spu.category_path 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__spu_category_path_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__spu_origin_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_spu' AND COLUMN_NAME = 'origin');
SET @s213__spu_origin_sql = IF(@s213__spu_origin_col = 0, 'ALTER TABLE t_library_spu ADD COLUMN origin VARCHAR(128) DEFAULT NULL COMMENT ''产地''', 'SELECT ''t_library_spu.origin 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__spu_origin_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__spu_source_code_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_spu' AND COLUMN_NAME = 'source_spu_code');
SET @s213__spu_source_code_sql = IF(@s213__spu_source_code_col = 0, 'ALTER TABLE t_library_spu ADD COLUMN source_spu_code VARCHAR(64) DEFAULT NULL COMMENT ''来源商品编码''', 'SELECT ''t_library_spu.source_spu_code 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__spu_source_code_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__spu_alcohol_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_spu' AND COLUMN_NAME = 'alcohol_content');
SET @s213__spu_alcohol_sql = IF(@s213__spu_alcohol_col = 0, 'ALTER TABLE t_library_spu ADD COLUMN alcohol_content VARCHAR(32) DEFAULT NULL COMMENT ''酒精度数''', 'SELECT ''t_library_spu.alcohol_content 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__spu_alcohol_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__spu_sale_channels_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_spu' AND COLUMN_NAME = 'sale_channels');
SET @s213__spu_sale_channels_sql = IF(@s213__spu_sale_channels_col = 0, 'ALTER TABLE t_library_spu ADD COLUMN sale_channels JSON DEFAULT NULL COMMENT ''可售渠道''', 'SELECT ''t_library_spu.sale_channels 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__spu_sale_channels_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__spu_sort_no_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_spu' AND COLUMN_NAME = 'sort_no');
SET @s213__spu_sort_no_sql = IF(@s213__spu_sort_no_col = 0, 'ALTER TABLE t_library_spu ADD COLUMN sort_no INT NOT NULL DEFAULT 0 COMMENT ''排序号''', 'SELECT ''t_library_spu.sort_no 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__spu_sort_no_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__spu_is_new_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_spu' AND COLUMN_NAME = 'is_new');
SET @s213__spu_is_new_sql = IF(@s213__spu_is_new_col = 0, 'ALTER TABLE t_library_spu ADD COLUMN is_new TINYINT(1) NOT NULL DEFAULT 0 COMMENT ''新品标记''', 'SELECT ''t_library_spu.is_new 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__spu_is_new_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__spu_is_recommend_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_spu' AND COLUMN_NAME = 'is_recommend');
SET @s213__spu_is_recommend_sql = IF(@s213__spu_is_recommend_col = 0, 'ALTER TABLE t_library_spu ADD COLUMN is_recommend TINYINT(1) NOT NULL DEFAULT 0 COMMENT ''推荐标记''', 'SELECT ''t_library_spu.is_recommend 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__spu_is_recommend_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__spu_enabled_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_spu' AND COLUMN_NAME = 'enabled');
SET @s213__spu_enabled_sql = IF(@s213__spu_enabled_col = 0, 'ALTER TABLE t_library_spu ADD COLUMN enabled TINYINT(1) NOT NULL DEFAULT 1 COMMENT ''商品启用状态''', 'SELECT ''t_library_spu.enabled 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__spu_enabled_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__spu_shelf_life_on_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_spu' AND COLUMN_NAME = 'shelf_life_on');
SET @s213__spu_shelf_life_on_sql = IF(@s213__spu_shelf_life_on_col = 0, 'ALTER TABLE t_library_spu ADD COLUMN shelf_life_on TINYINT(1) NOT NULL DEFAULT 1 COMMENT ''保质期开关''', 'SELECT ''t_library_spu.shelf_life_on 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__spu_shelf_life_on_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__spu_batch_on_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_spu' AND COLUMN_NAME = 'batch_on');
SET @s213__spu_batch_on_sql = IF(@s213__spu_batch_on_col = 0, 'ALTER TABLE t_library_spu ADD COLUMN batch_on TINYINT(1) NOT NULL DEFAULT 0 COMMENT ''批次管理开关''', 'SELECT ''t_library_spu.batch_on 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__spu_batch_on_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__spu_marketing_tags_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_spu' AND COLUMN_NAME = 'marketing_tags');
SET @s213__spu_marketing_tags_sql = IF(@s213__spu_marketing_tags_col = 0, 'ALTER TABLE t_library_spu ADD COLUMN marketing_tags JSON DEFAULT NULL COMMENT ''营销标签''', 'SELECT ''t_library_spu.marketing_tags 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__spu_marketing_tags_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__spu_source_tenant_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_spu' AND COLUMN_NAME = 'source_tenant_id');
SET @s213__spu_source_tenant_sql = IF(@s213__spu_source_tenant_col = 0, 'ALTER TABLE t_library_spu ADD COLUMN source_tenant_id VARCHAR(36) DEFAULT NULL COMMENT ''来源租户 ID''', 'SELECT ''t_library_spu.source_tenant_id 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__spu_source_tenant_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__spu_source_spu_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_spu' AND COLUMN_NAME = 'source_spu_id');
SET @s213__spu_source_spu_sql = IF(@s213__spu_source_spu_col = 0, 'ALTER TABLE t_library_spu ADD COLUMN source_spu_id BIGINT UNSIGNED DEFAULT NULL COMMENT ''来源租户 SPU ID''', 'SELECT ''t_library_spu.source_spu_id 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__spu_source_spu_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__spu_last_synced_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_spu' AND COLUMN_NAME = 'last_synced_at');
SET @s213__spu_last_synced_sql = IF(@s213__spu_last_synced_col = 0, 'ALTER TABLE t_library_spu ADD COLUMN last_synced_at DATETIME DEFAULT NULL COMMENT ''最近同步时间''', 'SELECT ''t_library_spu.last_synced_at 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__spu_last_synced_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__sku_box_barcode_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_sku' AND COLUMN_NAME = 'box_barcode');
SET @s213__sku_box_barcode_sql = IF(@s213__sku_box_barcode_col = 0, 'ALTER TABLE t_library_sku ADD COLUMN box_barcode VARCHAR(128) DEFAULT NULL COMMENT ''箱/组合单位条码''', 'SELECT ''t_library_sku.box_barcode 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__sku_box_barcode_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__sku_source_code_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_sku' AND COLUMN_NAME = 'source_sku_code');
SET @s213__sku_source_code_sql = IF(@s213__sku_source_code_col = 0, 'ALTER TABLE t_library_sku ADD COLUMN source_sku_code VARCHAR(64) DEFAULT NULL COMMENT ''来源 SKU 编码''', 'SELECT ''t_library_sku.source_sku_code 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__sku_source_code_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__sku_temperature_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_sku' AND COLUMN_NAME = 'temperature');
SET @s213__sku_temperature_sql = IF(@s213__sku_temperature_col = 0, 'ALTER TABLE t_library_sku ADD COLUMN temperature VARCHAR(32) NOT NULL DEFAULT ''NORMAL'' COMMENT ''温度属性''', 'SELECT ''t_library_sku.temperature 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__sku_temperature_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__sku_trace_enabled_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_sku' AND COLUMN_NAME = 'trace_enabled');
SET @s213__sku_trace_enabled_sql = IF(@s213__sku_trace_enabled_col = 0, 'ALTER TABLE t_library_sku ADD COLUMN trace_enabled TINYINT(1) NOT NULL DEFAULT 0 COMMENT ''是否启用追溯''', 'SELECT ''t_library_sku.trace_enabled 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__sku_trace_enabled_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__sku_warning_threshold_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_sku' AND COLUMN_NAME = 'warning_threshold');
SET @s213__sku_warning_threshold_sql = IF(@s213__sku_warning_threshold_col = 0, 'ALTER TABLE t_library_sku ADD COLUMN warning_threshold INT NOT NULL DEFAULT 0 COMMENT ''库存预警阈值''', 'SELECT ''t_library_sku.warning_threshold 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__sku_warning_threshold_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__sku_safety_stock_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_sku' AND COLUMN_NAME = 'safety_stock');
SET @s213__sku_safety_stock_sql = IF(@s213__sku_safety_stock_col = 0, 'ALTER TABLE t_library_sku ADD COLUMN safety_stock INT NOT NULL DEFAULT 0 COMMENT ''安全库存（预警/补货）''', 'SELECT ''t_library_sku.safety_stock 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__sku_safety_stock_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__sku_cost_price_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_sku' AND COLUMN_NAME = 'cost_price');
SET @s213__sku_cost_price_sql = IF(@s213__sku_cost_price_col = 0, 'ALTER TABLE t_library_sku ADD COLUMN cost_price DECIMAL(12,2) DEFAULT NULL COMMENT ''参考成本价''', 'SELECT ''t_library_sku.cost_price 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__sku_cost_price_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__sku_retail_price_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_sku' AND COLUMN_NAME = 'retail_price');
SET @s213__sku_retail_price_sql = IF(@s213__sku_retail_price_col = 0, 'ALTER TABLE t_library_sku ADD COLUMN retail_price DECIMAL(12,2) DEFAULT NULL COMMENT ''参考零售价''', 'SELECT ''t_library_sku.retail_price 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__sku_retail_price_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__sku_wholesale_price_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_sku' AND COLUMN_NAME = 'wholesale_price');
SET @s213__sku_wholesale_price_sql = IF(@s213__sku_wholesale_price_col = 0, 'ALTER TABLE t_library_sku ADD COLUMN wholesale_price DECIMAL(12,2) DEFAULT NULL COMMENT ''参考批发价''', 'SELECT ''t_library_sku.wholesale_price 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__sku_wholesale_price_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__sku_store_price_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_sku' AND COLUMN_NAME = 'store_price');
SET @s213__sku_store_price_sql = IF(@s213__sku_store_price_col = 0, 'ALTER TABLE t_library_sku ADD COLUMN store_price DECIMAL(12,2) DEFAULT NULL COMMENT ''参考门店价''', 'SELECT ''t_library_sku.store_price 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__sku_store_price_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__sku_miniapp_price_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_sku' AND COLUMN_NAME = 'miniapp_price');
SET @s213__sku_miniapp_price_sql = IF(@s213__sku_miniapp_price_col = 0, 'ALTER TABLE t_library_sku ADD COLUMN miniapp_price DECIMAL(12,2) DEFAULT NULL COMMENT ''参考小程序价''', 'SELECT ''t_library_sku.miniapp_price 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__sku_miniapp_price_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__sku_source_tenant_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_sku' AND COLUMN_NAME = 'source_tenant_id');
SET @s213__sku_source_tenant_sql = IF(@s213__sku_source_tenant_col = 0, 'ALTER TABLE t_library_sku ADD COLUMN source_tenant_id VARCHAR(36) DEFAULT NULL COMMENT ''来源租户 ID''', 'SELECT ''t_library_sku.source_tenant_id 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__sku_source_tenant_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__sku_source_sku_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_sku' AND COLUMN_NAME = 'source_sku_id');
SET @s213__sku_source_sku_sql = IF(@s213__sku_source_sku_col = 0, 'ALTER TABLE t_library_sku ADD COLUMN source_sku_id BIGINT UNSIGNED DEFAULT NULL COMMENT ''来源租户 SKU ID''', 'SELECT ''t_library_sku.source_sku_id 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__sku_source_sku_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__sku_source_spu_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_sku' AND COLUMN_NAME = 'source_spu_id');
SET @s213__sku_source_spu_sql = IF(@s213__sku_source_spu_col = 0, 'ALTER TABLE t_library_sku ADD COLUMN source_spu_id BIGINT UNSIGNED DEFAULT NULL COMMENT ''来源租户 SPU ID''', 'SELECT ''t_library_sku.source_spu_id 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__sku_source_spu_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__sku_last_synced_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_sku' AND COLUMN_NAME = 'last_synced_at');
SET @s213__sku_last_synced_sql = IF(@s213__sku_last_synced_col = 0, 'ALTER TABLE t_library_sku ADD COLUMN last_synced_at DATETIME DEFAULT NULL COMMENT ''最近同步时间''', 'SELECT ''t_library_sku.last_synced_at 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__sku_last_synced_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__sku_box_ratio_need_decimal = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_sku' AND COLUMN_NAME = 'box_ratio' AND (DATA_TYPE <> 'decimal' OR NUMERIC_SCALE < 6));
SET @s213__sku_box_ratio_sql = IF(@s213__sku_box_ratio_need_decimal > 0, 'ALTER TABLE t_library_sku MODIFY COLUMN box_ratio DECIMAL(18,6) DEFAULT NULL COMMENT ''组合单位换算因子（允许小数）''', 'SELECT ''t_library_sku.box_ratio 已支持小数，跳过'' AS result');
PREPARE s213_stmt FROM @s213__sku_box_ratio_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__spu_source_idx = (SELECT COUNT(*) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_spu' AND INDEX_NAME = 'uk_library_source_spu');
SET @s213__spu_source_idx_sql = IF(@s213__spu_source_idx = 0, 'CREATE UNIQUE INDEX uk_library_source_spu ON t_library_spu (source_tenant_id, source_spu_id)', 'SELECT ''uk_library_source_spu 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__spu_source_idx_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SET @s213__sku_source_idx = (SELECT COUNT(*) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_library_sku' AND INDEX_NAME = 'uk_library_source_sku');
SET @s213__sku_source_idx_sql = IF(@s213__sku_source_idx = 0, 'CREATE UNIQUE INDEX uk_library_source_sku ON t_library_sku (source_tenant_id, source_sku_id)', 'SELECT ''uk_library_source_sku 已存在，跳过'' AS result');
PREPARE s213_stmt FROM @s213__sku_source_idx_sql;
EXECUTE s213_stmt;
DEALLOCATE PREPARE s213_stmt;

SELECT '213 product archive sync schema ready' AS result;
