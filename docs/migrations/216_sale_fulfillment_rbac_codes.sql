INSERT INTO t_sys_menu (parent_id, menu_code, menu_name, menu_type, path, component, icon, sort_no, visible, status, tenant_id)
SELECT p.id, c.code, c.name, 'BUTTON', NULL, NULL, NULL, c.sort_no, 1, 1, p.tenant_id
FROM t_sys_menu p
JOIN (
  SELECT 'sale:fulfillment-receive' AS code, '销售履约-仓库收单/拣货完成' AS name, 4 AS sort_no
  UNION ALL SELECT 'sale:fulfillment-pick', '销售履约-拣货完成录码', 5
  UNION ALL SELECT 'sale:fulfillment-dispatch', '销售履约-配送派单', 6
  UNION ALL SELECT 'sale:fulfillment-deliver', '销售履约-配送调度(接单/送达)', 7
) c
WHERE p.menu_code = 'sale'
  AND p.menu_type = 'CATALOG'
  AND p.parent_id IS NULL
  AND NOT EXISTS (
    SELECT 1 FROM t_sys_menu d WHERE d.tenant_id = p.tenant_id AND d.menu_code = c.code
  );

UPDATE t_sys_role
SET permissions = JSON_ARRAY_APPEND(permissions, '$', 'sale:fulfillment-receive')
WHERE role_code IN ('WAREHOUSE_STAFF', 'STORE_OPERATOR', 'STORE_ADMIN', 'STORE_MANAGER')
  AND permissions IS NOT NULL AND JSON_VALID(permissions) = 1 AND JSON_TYPE(permissions) = 'ARRAY'
  AND JSON_CONTAINS(permissions, JSON_QUOTE('sale:fulfillment-receive')) = 0;

UPDATE t_sys_role
SET permissions = JSON_ARRAY_APPEND(permissions, '$', 'sale:fulfillment-pick')
WHERE role_code IN ('WAREHOUSE_STAFF', 'STORE_OPERATOR', 'STORE_ADMIN', 'STORE_MANAGER')
  AND permissions IS NOT NULL AND JSON_VALID(permissions) = 1 AND JSON_TYPE(permissions) = 'ARRAY'
  AND JSON_CONTAINS(permissions, JSON_QUOTE('sale:fulfillment-pick')) = 0;

UPDATE t_sys_role
SET permissions = JSON_ARRAY_APPEND(permissions, '$', 'sale:fulfillment-dispatch')
WHERE role_code IN ('STORE_ADMIN', 'STORE_MANAGER')
  AND permissions IS NOT NULL AND JSON_VALID(permissions) = 1 AND JSON_TYPE(permissions) = 'ARRAY'
  AND JSON_CONTAINS(permissions, JSON_QUOTE('sale:fulfillment-dispatch')) = 0;

UPDATE t_sys_role
SET permissions = JSON_ARRAY_APPEND(permissions, '$', 'sale:fulfillment-deliver')
WHERE role_code IN ('STORE_ADMIN', 'STORE_MANAGER')
  AND permissions IS NOT NULL AND JSON_VALID(permissions) = 1 AND JSON_TYPE(permissions) = 'ARRAY'
  AND JSON_CONTAINS(permissions, JSON_QUOTE('sale:fulfillment-deliver')) = 0;

SELECT CONCAT('216 立码核对：4 码 t_sys_menu 全租户命中 ',
  (SELECT COUNT(*) FROM t_sys_menu WHERE menu_code IN ('sale:fulfillment-receive','sale:fulfillment-pick','sale:fulfillment-dispatch','sale:fulfillment-deliver')),
  ' 行；default 租户命中 ',
  (SELECT COUNT(*) FROM t_sys_menu WHERE tenant_id = 'default' AND menu_code IN ('sale:fulfillment-receive','sale:fulfillment-pick','sale:fulfillment-dispatch','sale:fulfillment-deliver')),
  ' 行') AS result;

SELECT role_code,
  SUM(JSON_CONTAINS(permissions, JSON_QUOTE('sale:fulfillment-receive'))) AS receive_cnt,
  SUM(JSON_CONTAINS(permissions, JSON_QUOTE('sale:fulfillment-pick'))) AS pick_cnt,
  SUM(JSON_CONTAINS(permissions, JSON_QUOTE('sale:fulfillment-dispatch'))) AS dispatch_cnt,
  SUM(JSON_CONTAINS(permissions, JSON_QUOTE('sale:fulfillment-deliver'))) AS deliver_cnt
FROM t_sys_role
WHERE role_code IN ('WAREHOUSE_STAFF','STORE_OPERATOR','STORE_ADMIN','STORE_MANAGER','SALES_STAFF','READONLY','FINANCE_STAFF','CUSTOMER_SERVICE')
GROUP BY role_code ORDER BY role_code;

-- ============================================
-- 迁移编号：216
-- 单号：MS-TOTAL-SALE-FULFILLMENT-RBAC-WIRING-01
-- 描述：销售单统一履约 5 个写端点的路由级权限码立码与角色授权种子（幂等）
-- 前置：MS-TOTAL-SALE-FULFILLMENT-FLOW-01 门2 功能通过、RBAC 裁定采用"新增显式权限码 + 配送员身份绑定双通道"
--
-- 一、权限码与合法角色（与卡面 §三.2 契约一致）
--   sale:fulfillment-receive  -> WAREHOUSE_STAFF / STORE_OPERATOR / STORE_ADMIN / STORE_MANAGER（SUPER_ADMIN / OPERATION_ADMIN 经 * 通配）
--   sale:fulfillment-pick     -> 同上
--   sale:fulfillment-dispatch -> STORE_ADMIN / STORE_MANAGER（租户级 * 通配）
--   sale:fulfillment-deliver  -> STORE_ADMIN / STORE_MANAGER（租户级 * 通配）；被指派配送员本人走 requireAssignedDeliveryOrPermission 身份绑定通道，不依赖权限码
--   不授予：SALES_STAFF / FINANCE_STAFF / CUSTOMER_SERVICE / READONLY / PURCHASER / PURCHASE_STAFF 等非履约角色
--
-- 二、幂等性
--   菜单：按 (tenant_id, menu_code) NOT EXISTS 守卫，已存在跳过（父行 = sale CATALOG，沿用 204/207 的租户菜单克隆口径）
--   角色授权：只增不减，JSON_CONTAINS(...)=0 才 JSON_ARRAY_APPEND，重复执行 affectedRows=0
--   新租户由 tenant-rbac-provision.service 从 default 租户克隆角色行，本迁移更新 default 后新租户自动继承
--
-- 三、回滚边界（仅当需要整体撤销本卡授权时由门2/业主执行，生产未自动执行）
--   菜单：DELETE FROM t_sys_menu WHERE menu_code IN ('sale:fulfillment-receive','sale:fulfillment-pick','sale:fulfillment-dispatch','sale:fulfillment-deliver')
--   角色：对每个角色用 JSON_REMOVE(permissions, JSON_UNQUOTE(JSON_SEARCH(permissions,'one','sale:fulfillment-*'))) 移除对应码，或从备份 t_sys_role.permissions 回滚
--   回滚前必须先下线/回退路由层 requirePermission / requireAssignedDeliveryOrPermission 接线，否则合法角色会被打成 403
--
-- 四、执行提醒
--   本文件含 INSERT/UPDATE 数据写语句，后端启动期默认 MIGRATION_WRITE_GATE=block 会跳过写语句；
--   部署/新库需以 MIGRATION_WRITE_GATE=allow 启动或 node scripts/run-migration.mjs docs/migrations/216_sale_fulfillment_rbac_codes.sql 执行
--   本迁移只登记权限码与角色授权，不改配送员身份绑定逻辑与既有迁移 215 结构
-- ============================================
