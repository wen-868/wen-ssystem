SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_sale_bill` ADD COLUMN `fulfillment_status` VARCHAR(32) DEFAULT NULL COMMENT ''履约状态：WAREHOUSE_PENDING/PICKING/DELIVERY_PENDING/DELIVERY_ASSIGNED/DELIVERING/COLLECTION_PENDING/COMPLETED/VOIDED；历史存量 NULL=NOT_TRACKED''', 'SELECT ''SKIP t_sale_bill.fulfillment_status'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_sale_bill' AND COLUMN_NAME='fulfillment_status');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_sale_bill` ADD COLUMN `warehouse_received_at` DATETIME DEFAULT NULL COMMENT ''仓库收单时间''', 'SELECT ''SKIP t_sale_bill.warehouse_received_at'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_sale_bill' AND COLUMN_NAME='warehouse_received_at');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_sale_bill` ADD COLUMN `picking_completed_at` DATETIME DEFAULT NULL COMMENT ''拣货完成时间''', 'SELECT ''SKIP t_sale_bill.picking_completed_at'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_sale_bill' AND COLUMN_NAME='picking_completed_at');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_sale_bill` ADD COLUMN `delivery_assigned_at` DATETIME DEFAULT NULL COMMENT ''配送派单时间''', 'SELECT ''SKIP t_sale_bill.delivery_assigned_at'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_sale_bill' AND COLUMN_NAME='delivery_assigned_at');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_sale_bill` ADD COLUMN `delivery_started_at` DATETIME DEFAULT NULL COMMENT ''开始配送时间''', 'SELECT ''SKIP t_sale_bill.delivery_started_at'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_sale_bill' AND COLUMN_NAME='delivery_started_at');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_sale_bill` ADD COLUMN `delivered_at` DATETIME DEFAULT NULL COMMENT ''送达时间''', 'SELECT ''SKIP t_sale_bill.delivered_at'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_sale_bill' AND COLUMN_NAME='delivered_at');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_sale_bill` ADD COLUMN `warehouse_operator_id` BIGINT UNSIGNED DEFAULT NULL COMMENT ''仓库收单操作人''', 'SELECT ''SKIP t_sale_bill.warehouse_operator_id'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_sale_bill' AND COLUMN_NAME='warehouse_operator_id');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_sale_bill` ADD COLUMN `picker_operator_id` BIGINT UNSIGNED DEFAULT NULL COMMENT ''拣货操作人''', 'SELECT ''SKIP t_sale_bill.picker_operator_id'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_sale_bill' AND COLUMN_NAME='picker_operator_id');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_sale_bill` ADD COLUMN `dispatcher_id` BIGINT UNSIGNED DEFAULT NULL COMMENT ''配送调度人''', 'SELECT ''SKIP t_sale_bill.dispatcher_id'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_sale_bill' AND COLUMN_NAME='dispatcher_id');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_sale_bill` ADD COLUMN `delivery_person_id` BIGINT UNSIGNED DEFAULT NULL COMMENT ''配送员ID''', 'SELECT ''SKIP t_sale_bill.delivery_person_id'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_sale_bill' AND COLUMN_NAME='delivery_person_id');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_sale_bill` ADD COLUMN `delivery_person_name` VARCHAR(64) DEFAULT NULL COMMENT ''配送员姓名快照''', 'SELECT ''SKIP t_sale_bill.delivery_person_name'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_sale_bill' AND COLUMN_NAME='delivery_person_name');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_sale_bill` ADD COLUMN `delivery_person_phone` VARCHAR(32) DEFAULT NULL COMMENT ''配送员电话快照''', 'SELECT ''SKIP t_sale_bill.delivery_person_phone'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_sale_bill' AND COLUMN_NAME='delivery_person_phone');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_sale_bill` ADD COLUMN `delivery_remark` VARCHAR(255) DEFAULT NULL COMMENT ''配送备注''', 'SELECT ''SKIP t_sale_bill.delivery_remark'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_sale_bill' AND COLUMN_NAME='delivery_remark');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_sale_bill` ADD INDEX `idx_sale_bill_fulfillment` (`tenant_id`,`store_id`,`fulfillment_status`)', 'SELECT ''SKIP idx_sale_bill_fulfillment'' AS s215_step') FROM information_schema.STATISTICS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_sale_bill' AND INDEX_NAME='idx_sale_bill_fulfillment');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_sale_bill` ADD INDEX `idx_sale_bill_delivery_person` (`tenant_id`,`delivery_person_id`,`fulfillment_status`)', 'SELECT ''SKIP idx_sale_bill_delivery_person'' AS s215_step') FROM information_schema.STATISTICS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_sale_bill' AND INDEX_NAME='idx_sale_bill_delivery_person');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_trace_code` ADD COLUMN `sale_bill_no` VARCHAR(64) DEFAULT NULL COMMENT ''占用该追溯码的销售单号''', 'SELECT ''SKIP t_trace_code.sale_bill_no'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_trace_code' AND COLUMN_NAME='sale_bill_no');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_trace_code` ADD COLUMN `sale_bill_occupied_at` DATETIME DEFAULT NULL COMMENT ''销售单占用追溯码时间''', 'SELECT ''SKIP t_trace_code.sale_bill_occupied_at'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_trace_code' AND COLUMN_NAME='sale_bill_occupied_at');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_trace_code` ADD INDEX `idx_trace_code_sale_bill` (`sale_bill_no`)', 'SELECT ''SKIP idx_trace_code_sale_bill'' AS s215_step') FROM information_schema.STATISTICS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_trace_code' AND INDEX_NAME='idx_trace_code_sale_bill');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_notification` ADD COLUMN `related_no` VARCHAR(64) DEFAULT NULL COMMENT ''关联业务单号（如销售单号）''', 'SELECT ''SKIP t_notification.related_no'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_notification' AND COLUMN_NAME='related_no');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_notification` ADD COLUMN `biz_stage` VARCHAR(32) DEFAULT NULL COMMENT ''业务阶段（通知幂等维度）''', 'SELECT ''SKIP t_notification.biz_stage'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_notification' AND COLUMN_NAME='biz_stage');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_notification` ADD COLUMN `push_status` VARCHAR(16) DEFAULT NULL COMMENT ''外部推送状态：PENDING/SENT/FAILED''', 'SELECT ''SKIP t_notification.push_status'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_notification' AND COLUMN_NAME='push_status');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_notification` ADD COLUMN `push_error` VARCHAR(255) DEFAULT NULL COMMENT ''外部推送失败原因''', 'SELECT ''SKIP t_notification.push_error'' AS s215_step') FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_notification' AND COLUMN_NAME='push_error');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_notification` ADD UNIQUE KEY `uk_notification_sale_bill_stage` (`tenant_id`,`related_type`,`related_no`,`biz_stage`,`recipient_id`)', 'SELECT ''SKIP uk_notification_sale_bill_stage'' AS s215_step') FROM information_schema.STATISTICS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_notification' AND INDEX_NAME='uk_notification_sale_bill_stage');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SET @ddl = (SELECT IF(COUNT(*)=0, 'ALTER TABLE `t_notification` ADD INDEX `idx_notification_related_no` (`tenant_id`,`related_type`,`related_no`)', 'SELECT ''SKIP idx_notification_related_no'' AS s215_step') FROM information_schema.STATISTICS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_notification' AND INDEX_NAME='idx_notification_related_no');
PREPARE s215 FROM @ddl; EXECUTE s215; DEALLOCATE PREPARE s215;
SELECT COLUMN_NAME, COLUMN_TYPE, IS_NULLABLE FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_sale_bill' AND COLUMN_NAME IN ('fulfillment_status','warehouse_received_at','picking_completed_at','delivery_assigned_at','delivery_started_at','delivered_at','warehouse_operator_id','picker_operator_id','dispatcher_id','delivery_person_id','delivery_person_name','delivery_person_phone','delivery_remark') ORDER BY ORDINAL_POSITION;
SELECT INDEX_NAME, GROUP_CONCAT(COLUMN_NAME ORDER BY SEQ_IN_INDEX) AS index_cols FROM information_schema.STATISTICS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_sale_bill' AND INDEX_NAME IN ('idx_sale_bill_fulfillment','idx_sale_bill_delivery_person') GROUP BY INDEX_NAME ORDER BY INDEX_NAME;
SELECT COLUMN_NAME, COLUMN_TYPE FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_trace_code' AND COLUMN_NAME IN ('sale_bill_no','sale_bill_occupied_at') ORDER BY ORDINAL_POSITION;
SELECT COLUMN_NAME, COLUMN_TYPE FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_notification' AND COLUMN_NAME IN ('related_no','biz_stage','push_status','push_error') ORDER BY ORDINAL_POSITION;
SELECT INDEX_NAME, NON_UNIQUE, GROUP_CONCAT(COLUMN_NAME ORDER BY SEQ_IN_INDEX) AS index_cols FROM information_schema.STATISTICS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='t_notification' AND INDEX_NAME IN ('uk_notification_sale_bill_stage','idx_notification_related_no') GROUP BY INDEX_NAME, NON_UNIQUE ORDER BY INDEX_NAME;

-- 2026-12-17 MS-TOTAL-SALE-FULFILLMENT-FLOW-01
-- 1) t_sale_bill 销售单统一履约字段与索引；历史存量 fulfillment_status 保持 NULL（NOT_TRACKED），新单创建时写 WAREHOUSE_PENDING，不误入待仓库队列。
-- 2) t_trace_code 销售单占用列 sale_bill_no/sale_bill_occupied_at，拣货完成占用、出库扣减时置 SOLD 一次且仅一次。
-- 3) t_notification 增加 related_no/biz_stage/push_status/push_error 与幂等唯一键，同一阶段同一接收人只落一条通知，外部推送状态如实记录。
-- 幂等：所有 ADD COLUMN/ADD INDEX 均先查 information_schema 再经 PREPARE/EXECUTE 执行，已有库与全新库可重复执行；不 DROP 任何既有列/索引/数据。
