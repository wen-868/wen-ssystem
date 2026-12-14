/**
 * 移动端岗位权限目录（唯一出处）
 *
 * 码来源（均为后端真实在用码）：
 *  - docs/migrations/205_岗位权限种子.sql 的岗位 permissions
 *  - backend/src/shared/*-permission-codes.ts（system / goods / sale / dashboard 等）
 *  - app-mobile/src/config/permission-gates.ts 中已接线的入口码
 *
 * 说明：这里只做“可勾选目录”，不伪造权限；岗位保存仍由
 * PUT /api/admin/system/roles/:id 的 permissions 字段落库。
 */
export interface PermissionCatalogItem {
  code: string
  name: string
  /** 系统内置锁定项（如超管的 *）不可在移动端取消 */
  locked?: boolean
}

export interface PermissionCatalogModule {
  key: string
  name: string
  items: PermissionCatalogItem[]
}

export const PERMISSION_CATALOG: PermissionCatalogModule[] = [
  {
    key: 'sale',
    name: '销售管理',
    items: [
      { code: 'sale:create', name: '开单' },
      { code: 'sale:view', name: '查看销售单' },
      { code: 'sale:return', name: '销售退货' },
      { code: 'sale:void', name: '作废销售单' },
      { code: 'sale:cancel', name: '取消销售单' },
    ],
  },
  {
    key: 'order',
    name: '订单管理',
    items: [
      { code: 'order:read', name: '查看订单' },
      { code: 'order:write', name: '处理订单' },
    ],
  },
  {
    key: 'purchase',
    name: '采购管理',
    items: [
      { code: 'purchase:create', name: '创建采购单' },
      { code: 'purchase:*', name: '全部采购权限' },
    ],
  },
  {
    key: 'supplier',
    name: '供应商管理',
    items: [
      { code: 'supplier:*', name: '全部供应商权限' },
      { code: 'supplier:statement', name: '供应商对账' },
    ],
  },
  {
    key: 'goods',
    name: '商品管理',
    items: [
      { code: 'goods:create', name: '新增商品' },
      { code: 'goods:edit', name: '编辑商品' },
      { code: 'goods:delete', name: '删除商品' },
      { code: 'goods:price', name: '修改价格' },
      { code: 'product:read', name: '查看商品' },
    ],
  },
  {
    key: 'inventory',
    name: '库存管理',
    items: [
      { code: 'inventory:view', name: '查看库存' },
      { code: 'inventory:read', name: '读取库存' },
      { code: 'inventory:write', name: '修改库存' },
      { code: 'inventory:inbound', name: '采购入库' },
      { code: 'inventory:adjust', name: '库存调整' },
      { code: 'inventory:create', name: '创建库存单据' },
      { code: 'inventory:*', name: '全部库存权限' },
    ],
  },
  {
    key: 'stock',
    name: '盘点 · 调拨 · 追溯',
    items: [
      { code: 'stock-check:*', name: '全部盘点权限' },
      { code: 'transfer:*', name: '全部调拨权限' },
      { code: 'trace:*', name: '全部追溯权限' },
    ],
  },
  {
    key: 'customer',
    name: '客户与会员',
    items: [
      { code: 'customer:view', name: '查看客户' },
      { code: 'customer:read', name: '读取客户' },
      { code: 'customer:write', name: '修改客户' },
      { code: 'customer:create', name: '新增客户' },
      { code: 'customer:edit', name: '编辑客户' },
      { code: 'customer:statement', name: '客户对账' },
      { code: 'customer:visit', name: '客户拜访' },
      { code: 'customer:points', name: '积分管理' },
      { code: 'customer:*', name: '全部客户权限' },
    ],
  },
  {
    key: 'data-isolation',
    name: '数据隔离',
    items: [
      { code: 'customer:view:own', name: '只能查看自己的客户' },
      { code: 'customer:edit:own', name: '只能编辑自己的客户' },
      { code: 'sale:view:own', name: '只能查看自己的单据' },
    ],
  },
  {
    key: 'marketing',
    name: '营销管理',
    items: [
      { code: 'marketing:create', name: '营销活动管理' },
    ],
  },
  {
    key: 'finance',
    name: '财务与报表',
    items: [
      { code: 'finance:create', name: '费用 / 财务单' },
      { code: 'finance:payment', name: '收付款' },
      { code: 'finance:daily-settle', name: '每日结账' },
      { code: 'finance:*', name: '全部财务权限' },
      { code: 'report:finance', name: '财务报表' },
      { code: 'report:purchase', name: '采购报表' },
      { code: 'report:*', name: '全部报表权限' },
    ],
  },
  {
    key: 'aftersale',
    name: '售后管理',
    items: [
      { code: 'aftersale:*', name: '全部售后权限' },
    ],
  },
  {
    key: 'miniapp',
    name: '小程序商城',
    items: [
      { code: 'miniapp:*', name: '全部小程序权限' },
    ],
  },
  {
    key: 'notification',
    name: '通知消息',
    items: [
      { code: 'notification:view', name: '查看通知' },
    ],
  },
  {
    key: 'dashboard',
    name: '数据看板',
    items: [
      { code: 'dashboard:view', name: '查看看板' },
      { code: 'dashboard:*', name: '全部看板权限' },
    ],
  },
  {
    key: 'store',
    name: '门店管理',
    items: [
      { code: 'store:*', name: '全部门店权限' },
      { code: 'store:transfer', name: '门店调拨' },
    ],
  },
  {
    key: 'system',
    name: '系统设置',
    items: [
      { code: 'system:role:create', name: '新增岗位' },
      { code: 'system:role:edit', name: '编辑岗位' },
      { code: 'system:user:create', name: '新增员工' },
      { code: 'system:user:edit', name: '编辑员工' },
      { code: 'system:config', name: '系统配置' },
      { code: 'system:alert:handle', name: '预警处理' },
      { code: 'system:alert:rule-edit', name: '预警规则' },
      { code: 'system:alert:check', name: '预警检查' },
      { code: 'system:notification:read', name: '消息已读' },
      { code: 'system:notification:read-all', name: '全部已读' },
      { code: 'system:notification:send', name: '发送消息' },
      { code: 'system:notification:delete', name: '删除消息' },
      { code: 'system:notification:batch-delete', name: '批量删除消息' },
      { code: 'system:sms-template:create', name: '新增短信模板' },
      { code: 'system:sms-template:edit', name: '编辑短信模板' },
      { code: 'system:sms-template:delete', name: '删除短信模板' },
      { code: 'system:archive:execute', name: '执行归档' },
    ],
  },
]
