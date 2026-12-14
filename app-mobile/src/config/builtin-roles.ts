/**
 * 内置岗位模板（唯一出处）
 *
 * 用途：岗位管理页展示 9 个内置岗位；已存在的直接进入编辑，未存在的按此模板创建。
 * 权限码均为后端真实权限码；创建仍走 POST /api/admin/system/roles。
 */
export interface BuiltinRole {
  key: string
  name: string
  code: string
  description: string
  permissions: string[]
  dataScope: 'ALL' | 'DEPARTMENT' | 'STORE' | 'SELF'
  /** 兼容库里既有的岗位编码 */
  aliases?: string[]
}

export const BUILTIN_ROLES: BuiltinRole[] = [
  {
    key: 'super-admin',
    name: '超级管理员',
    code: 'SUPER_ADMIN',
    description: '拥有系统全部权限',
    permissions: ['*'],
    dataScope: 'ALL',
    aliases: ['SUPER_ADMIN'],
  },
  {
    key: 'admin',
    name: '管理员',
    code: 'ADMIN',
    description: '日常经营管理权限',
    permissions: [
      'sale:*', 'purchase:*', 'inventory:*', 'customer:*', 'finance:*',
      'report:*', 'marketing:*', 'store:*', 'dashboard:*',
      'system:user:create', 'system:user:edit', 'system:role:create',
      'system:role:edit', 'system:config',
    ],
    dataScope: 'ALL',
    aliases: ['ADMIN', 'OPERATION_ADMIN'],
  },
  {
    key: 'sales-manager',
    name: '销售经理',
    code: 'SALES_MANAGER',
    description: '管理销售、客户与销售报表',
    permissions: ['sale:*', 'customer:*', 'inventory:view', 'report:*', 'dashboard:*', 'finance:payment'],
    dataScope: 'STORE',
    aliases: ['SALES_MANAGER'],
  },
  {
    key: 'sales-staff',
    name: '业务员',
    code: 'SALES_STAFF',
    description: '开单、跟进自己的客户',
    permissions: [
      'sale:create', 'sale:view', 'sale:view:own',
      'customer:view', 'customer:view:own', 'customer:edit:own',
      'customer:visit', 'dashboard:view',
    ],
    dataScope: 'SELF',
    aliases: ['SALES_STAFF', 'SALESMAN'],
  },
  {
    key: 'warehouse-staff',
    name: '仓管员',
    code: 'WAREHOUSE_STAFF',
    description: '库存、出入库、盘点与调拨',
    permissions: ['inventory:*', 'trace:*', 'transfer:*', 'stock-check:*'],
    dataScope: 'STORE',
    aliases: ['WAREHOUSE_STAFF'],
  },
  {
    key: 'delivery-staff',
    name: '配送员',
    code: 'DELIVERY_STAFF',
    description: '查看订单并处理配送',
    permissions: ['sale:view', 'order:read', 'order:write', 'inventory:view', 'dashboard:view'],
    dataScope: 'SELF',
    aliases: ['DELIVERY_STAFF'],
  },
  {
    key: 'cashier',
    name: '收银员',
    code: 'CASHIER',
    description: '开单收款与客户查询',
    permissions: ['sale:create', 'sale:view', 'finance:payment', 'customer:view', 'dashboard:view'],
    dataScope: 'STORE',
    aliases: ['CASHIER'],
  },
  {
    key: 'clerk',
    name: '文员',
    code: 'CLERK',
    description: '客户资料与单据查询',
    permissions: ['customer:view', 'customer:create', 'customer:edit', 'sale:view', 'inventory:view', 'dashboard:view'],
    dataScope: 'STORE',
    aliases: ['CLERK'],
  },
  {
    key: 'finance',
    name: '财务',
    code: 'FINANCE_STAFF',
    description: '收付款、对账与财务报表',
    permissions: ['finance:*', 'report:*', 'customer:statement', 'supplier:statement', 'dashboard:view'],
    dataScope: 'ALL',
    aliases: ['FINANCE_STAFF', 'FINANCE_ADMIN'],
  },
]
