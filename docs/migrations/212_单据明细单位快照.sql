-- ============================================
-- 迁移编号：212
-- 描述：单据明细补齐自定义单位快照列（录入单位/数量/因子快照/主单位/基准数量）
-- 幂等性：逐表逐列检查 information_schema.COLUMNS，仅缺列时 ALTER；可重复执行。
-- 覆盖：t_sale_bill_item / t_sale_return_item / t_purchase_order_item /
--       t_purchase_in_stock_item / t_purchase_return_item
-- 回滚：逐列 DROP COLUMN（保留 total_bottle_qty 兼容旧逻辑）。
-- ============================================

SET @s212__sale_bill_item_input_unit_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_sale_bill_item' AND COLUMN_NAME = 'input_unit');
SET @s212__sale_bill_item_input_unit_sql = IF(@s212__sale_bill_item_input_unit_col = 0, 'ALTER TABLE t_sale_bill_item ADD COLUMN input_unit VARCHAR(32) DEFAULT NULL COMMENT ''录入单位快照''', 'SELECT ''t_sale_bill_item.input_unit 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__sale_bill_item_input_unit_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__sale_bill_item_input_qty_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_sale_bill_item' AND COLUMN_NAME = 'input_qty');
SET @s212__sale_bill_item_input_qty_sql = IF(@s212__sale_bill_item_input_qty_col = 0, 'ALTER TABLE t_sale_bill_item ADD COLUMN input_qty DECIMAL(18,6) DEFAULT NULL COMMENT ''录入数量快照''', 'SELECT ''t_sale_bill_item.input_qty 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__sale_bill_item_input_qty_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__sale_bill_item_factor_snapshot_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_sale_bill_item' AND COLUMN_NAME = 'factor_snapshot');
SET @s212__sale_bill_item_factor_snapshot_sql = IF(@s212__sale_bill_item_factor_snapshot_col = 0, 'ALTER TABLE t_sale_bill_item ADD COLUMN factor_snapshot DECIMAL(18,6) DEFAULT NULL COMMENT ''录入单位转基准单位换算因子快照''', 'SELECT ''t_sale_bill_item.factor_snapshot 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__sale_bill_item_factor_snapshot_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__sale_bill_item_main_unit_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_sale_bill_item' AND COLUMN_NAME = 'main_unit');
SET @s212__sale_bill_item_main_unit_sql = IF(@s212__sale_bill_item_main_unit_col = 0, 'ALTER TABLE t_sale_bill_item ADD COLUMN main_unit VARCHAR(32) DEFAULT NULL COMMENT ''主单位快照''', 'SELECT ''t_sale_bill_item.main_unit 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__sale_bill_item_main_unit_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__sale_bill_item_main_factor_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_sale_bill_item' AND COLUMN_NAME = 'main_factor');
SET @s212__sale_bill_item_main_factor_sql = IF(@s212__sale_bill_item_main_factor_col = 0, 'ALTER TABLE t_sale_bill_item ADD COLUMN main_factor DECIMAL(18,6) DEFAULT NULL COMMENT ''主单位转基准单位换算因子快照''', 'SELECT ''t_sale_bill_item.main_factor 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__sale_bill_item_main_factor_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__sale_bill_item_base_qty_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_sale_bill_item' AND COLUMN_NAME = 'base_qty');
SET @s212__sale_bill_item_base_qty_sql = IF(@s212__sale_bill_item_base_qty_col = 0, 'ALTER TABLE t_sale_bill_item ADD COLUMN base_qty DECIMAL(18,6) DEFAULT NULL COMMENT ''基准数量快照''', 'SELECT ''t_sale_bill_item.base_qty 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__sale_bill_item_base_qty_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__sale_return_item_input_unit_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_sale_return_item' AND COLUMN_NAME = 'input_unit');
SET @s212__sale_return_item_input_unit_sql = IF(@s212__sale_return_item_input_unit_col = 0, 'ALTER TABLE t_sale_return_item ADD COLUMN input_unit VARCHAR(32) DEFAULT NULL COMMENT ''录入单位快照''', 'SELECT ''t_sale_return_item.input_unit 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__sale_return_item_input_unit_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__sale_return_item_input_qty_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_sale_return_item' AND COLUMN_NAME = 'input_qty');
SET @s212__sale_return_item_input_qty_sql = IF(@s212__sale_return_item_input_qty_col = 0, 'ALTER TABLE t_sale_return_item ADD COLUMN input_qty DECIMAL(18,6) DEFAULT NULL COMMENT ''录入数量快照''', 'SELECT ''t_sale_return_item.input_qty 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__sale_return_item_input_qty_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__sale_return_item_factor_snapshot_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_sale_return_item' AND COLUMN_NAME = 'factor_snapshot');
SET @s212__sale_return_item_factor_snapshot_sql = IF(@s212__sale_return_item_factor_snapshot_col = 0, 'ALTER TABLE t_sale_return_item ADD COLUMN factor_snapshot DECIMAL(18,6) DEFAULT NULL COMMENT ''录入单位转基准单位换算因子快照''', 'SELECT ''t_sale_return_item.factor_snapshot 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__sale_return_item_factor_snapshot_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__sale_return_item_main_unit_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_sale_return_item' AND COLUMN_NAME = 'main_unit');
SET @s212__sale_return_item_main_unit_sql = IF(@s212__sale_return_item_main_unit_col = 0, 'ALTER TABLE t_sale_return_item ADD COLUMN main_unit VARCHAR(32) DEFAULT NULL COMMENT ''主单位快照''', 'SELECT ''t_sale_return_item.main_unit 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__sale_return_item_main_unit_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__sale_return_item_main_factor_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_sale_return_item' AND COLUMN_NAME = 'main_factor');
SET @s212__sale_return_item_main_factor_sql = IF(@s212__sale_return_item_main_factor_col = 0, 'ALTER TABLE t_sale_return_item ADD COLUMN main_factor DECIMAL(18,6) DEFAULT NULL COMMENT ''主单位转基准单位换算因子快照''', 'SELECT ''t_sale_return_item.main_factor 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__sale_return_item_main_factor_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__sale_return_item_base_qty_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_sale_return_item' AND COLUMN_NAME = 'base_qty');
SET @s212__sale_return_item_base_qty_sql = IF(@s212__sale_return_item_base_qty_col = 0, 'ALTER TABLE t_sale_return_item ADD COLUMN base_qty DECIMAL(18,6) DEFAULT NULL COMMENT ''基准数量快照''', 'SELECT ''t_sale_return_item.base_qty 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__sale_return_item_base_qty_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__purchase_order_item_input_unit_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_purchase_order_item' AND COLUMN_NAME = 'input_unit');
SET @s212__purchase_order_item_input_unit_sql = IF(@s212__purchase_order_item_input_unit_col = 0, 'ALTER TABLE t_purchase_order_item ADD COLUMN input_unit VARCHAR(32) DEFAULT NULL COMMENT ''录入单位快照''', 'SELECT ''t_purchase_order_item.input_unit 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__purchase_order_item_input_unit_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__purchase_order_item_input_qty_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_purchase_order_item' AND COLUMN_NAME = 'input_qty');
SET @s212__purchase_order_item_input_qty_sql = IF(@s212__purchase_order_item_input_qty_col = 0, 'ALTER TABLE t_purchase_order_item ADD COLUMN input_qty DECIMAL(18,6) DEFAULT NULL COMMENT ''录入数量快照''', 'SELECT ''t_purchase_order_item.input_qty 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__purchase_order_item_input_qty_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__purchase_order_item_factor_snapshot_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_purchase_order_item' AND COLUMN_NAME = 'factor_snapshot');
SET @s212__purchase_order_item_factor_snapshot_sql = IF(@s212__purchase_order_item_factor_snapshot_col = 0, 'ALTER TABLE t_purchase_order_item ADD COLUMN factor_snapshot DECIMAL(18,6) DEFAULT NULL COMMENT ''录入单位转基准单位换算因子快照''', 'SELECT ''t_purchase_order_item.factor_snapshot 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__purchase_order_item_factor_snapshot_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__purchase_order_item_main_unit_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_purchase_order_item' AND COLUMN_NAME = 'main_unit');
SET @s212__purchase_order_item_main_unit_sql = IF(@s212__purchase_order_item_main_unit_col = 0, 'ALTER TABLE t_purchase_order_item ADD COLUMN main_unit VARCHAR(32) DEFAULT NULL COMMENT ''主单位快照''', 'SELECT ''t_purchase_order_item.main_unit 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__purchase_order_item_main_unit_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__purchase_order_item_main_factor_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_purchase_order_item' AND COLUMN_NAME = 'main_factor');
SET @s212__purchase_order_item_main_factor_sql = IF(@s212__purchase_order_item_main_factor_col = 0, 'ALTER TABLE t_purchase_order_item ADD COLUMN main_factor DECIMAL(18,6) DEFAULT NULL COMMENT ''主单位转基准单位换算因子快照''', 'SELECT ''t_purchase_order_item.main_factor 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__purchase_order_item_main_factor_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__purchase_order_item_base_qty_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_purchase_order_item' AND COLUMN_NAME = 'base_qty');
SET @s212__purchase_order_item_base_qty_sql = IF(@s212__purchase_order_item_base_qty_col = 0, 'ALTER TABLE t_purchase_order_item ADD COLUMN base_qty DECIMAL(18,6) DEFAULT NULL COMMENT ''基准数量快照''', 'SELECT ''t_purchase_order_item.base_qty 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__purchase_order_item_base_qty_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__purchase_in_stock_item_input_unit_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_purchase_in_stock_item' AND COLUMN_NAME = 'input_unit');
SET @s212__purchase_in_stock_item_input_unit_sql = IF(@s212__purchase_in_stock_item_input_unit_col = 0, 'ALTER TABLE t_purchase_in_stock_item ADD COLUMN input_unit VARCHAR(32) DEFAULT NULL COMMENT ''录入单位快照''', 'SELECT ''t_purchase_in_stock_item.input_unit 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__purchase_in_stock_item_input_unit_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__purchase_in_stock_item_input_qty_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_purchase_in_stock_item' AND COLUMN_NAME = 'input_qty');
SET @s212__purchase_in_stock_item_input_qty_sql = IF(@s212__purchase_in_stock_item_input_qty_col = 0, 'ALTER TABLE t_purchase_in_stock_item ADD COLUMN input_qty DECIMAL(18,6) DEFAULT NULL COMMENT ''录入数量快照''', 'SELECT ''t_purchase_in_stock_item.input_qty 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__purchase_in_stock_item_input_qty_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__purchase_in_stock_item_factor_snapshot_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_purchase_in_stock_item' AND COLUMN_NAME = 'factor_snapshot');
SET @s212__purchase_in_stock_item_factor_snapshot_sql = IF(@s212__purchase_in_stock_item_factor_snapshot_col = 0, 'ALTER TABLE t_purchase_in_stock_item ADD COLUMN factor_snapshot DECIMAL(18,6) DEFAULT NULL COMMENT ''录入单位转基准单位换算因子快照''', 'SELECT ''t_purchase_in_stock_item.factor_snapshot 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__purchase_in_stock_item_factor_snapshot_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__purchase_in_stock_item_main_unit_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_purchase_in_stock_item' AND COLUMN_NAME = 'main_unit');
SET @s212__purchase_in_stock_item_main_unit_sql = IF(@s212__purchase_in_stock_item_main_unit_col = 0, 'ALTER TABLE t_purchase_in_stock_item ADD COLUMN main_unit VARCHAR(32) DEFAULT NULL COMMENT ''主单位快照''', 'SELECT ''t_purchase_in_stock_item.main_unit 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__purchase_in_stock_item_main_unit_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__purchase_in_stock_item_main_factor_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_purchase_in_stock_item' AND COLUMN_NAME = 'main_factor');
SET @s212__purchase_in_stock_item_main_factor_sql = IF(@s212__purchase_in_stock_item_main_factor_col = 0, 'ALTER TABLE t_purchase_in_stock_item ADD COLUMN main_factor DECIMAL(18,6) DEFAULT NULL COMMENT ''主单位转基准单位换算因子快照''', 'SELECT ''t_purchase_in_stock_item.main_factor 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__purchase_in_stock_item_main_factor_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__purchase_in_stock_item_base_qty_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_purchase_in_stock_item' AND COLUMN_NAME = 'base_qty');
SET @s212__purchase_in_stock_item_base_qty_sql = IF(@s212__purchase_in_stock_item_base_qty_col = 0, 'ALTER TABLE t_purchase_in_stock_item ADD COLUMN base_qty DECIMAL(18,6) DEFAULT NULL COMMENT ''基准数量快照''', 'SELECT ''t_purchase_in_stock_item.base_qty 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__purchase_in_stock_item_base_qty_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__purchase_return_item_input_unit_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_purchase_return_item' AND COLUMN_NAME = 'input_unit');
SET @s212__purchase_return_item_input_unit_sql = IF(@s212__purchase_return_item_input_unit_col = 0, 'ALTER TABLE t_purchase_return_item ADD COLUMN input_unit VARCHAR(32) DEFAULT NULL COMMENT ''录入单位快照''', 'SELECT ''t_purchase_return_item.input_unit 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__purchase_return_item_input_unit_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__purchase_return_item_input_qty_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_purchase_return_item' AND COLUMN_NAME = 'input_qty');
SET @s212__purchase_return_item_input_qty_sql = IF(@s212__purchase_return_item_input_qty_col = 0, 'ALTER TABLE t_purchase_return_item ADD COLUMN input_qty DECIMAL(18,6) DEFAULT NULL COMMENT ''录入数量快照''', 'SELECT ''t_purchase_return_item.input_qty 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__purchase_return_item_input_qty_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__purchase_return_item_factor_snapshot_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_purchase_return_item' AND COLUMN_NAME = 'factor_snapshot');
SET @s212__purchase_return_item_factor_snapshot_sql = IF(@s212__purchase_return_item_factor_snapshot_col = 0, 'ALTER TABLE t_purchase_return_item ADD COLUMN factor_snapshot DECIMAL(18,6) DEFAULT NULL COMMENT ''录入单位转基准单位换算因子快照''', 'SELECT ''t_purchase_return_item.factor_snapshot 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__purchase_return_item_factor_snapshot_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__purchase_return_item_main_unit_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_purchase_return_item' AND COLUMN_NAME = 'main_unit');
SET @s212__purchase_return_item_main_unit_sql = IF(@s212__purchase_return_item_main_unit_col = 0, 'ALTER TABLE t_purchase_return_item ADD COLUMN main_unit VARCHAR(32) DEFAULT NULL COMMENT ''主单位快照''', 'SELECT ''t_purchase_return_item.main_unit 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__purchase_return_item_main_unit_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__purchase_return_item_main_factor_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_purchase_return_item' AND COLUMN_NAME = 'main_factor');
SET @s212__purchase_return_item_main_factor_sql = IF(@s212__purchase_return_item_main_factor_col = 0, 'ALTER TABLE t_purchase_return_item ADD COLUMN main_factor DECIMAL(18,6) DEFAULT NULL COMMENT ''主单位转基准单位换算因子快照''', 'SELECT ''t_purchase_return_item.main_factor 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__purchase_return_item_main_factor_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__purchase_return_item_base_qty_col = (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_purchase_return_item' AND COLUMN_NAME = 'base_qty');
SET @s212__purchase_return_item_base_qty_sql = IF(@s212__purchase_return_item_base_qty_col = 0, 'ALTER TABLE t_purchase_return_item ADD COLUMN base_qty DECIMAL(18,6) DEFAULT NULL COMMENT ''基准数量快照''', 'SELECT ''t_purchase_return_item.base_qty 已存在，跳过'' AS result');
PREPARE s212_stmt FROM @s212__purchase_return_item_base_qty_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SET @s212__product_sku_box_ratio_need_decimal = (
  SELECT COUNT(*) FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE()
    AND TABLE_NAME = 't_product_sku'
    AND COLUMN_NAME = 'box_ratio'
    AND (DATA_TYPE <> 'decimal' OR NUMERIC_SCALE < 6)
);
SET @s212__product_sku_box_ratio_sql = IF(
  @s212__product_sku_box_ratio_need_decimal > 0,
  'ALTER TABLE t_product_sku MODIFY COLUMN box_ratio DECIMAL(18,6) NOT NULL DEFAULT 1.000000 COMMENT ''箱瓶换算比例（1组合单位=N主单位，允许小数）''',
  'SELECT ''t_product_sku.box_ratio 已支持小数，跳过'' AS result'
);
PREPARE s212_stmt FROM @s212__product_sku_box_ratio_sql;
EXECUTE s212_stmt;
DEALLOCATE PREPARE s212_stmt;

SELECT '212 document item unit snapshot columns ready' AS result;
