import { get, post, put } from '../request'

/** 岗位信息 */
export interface RoleItem {
  id: number
  name: string
  code: string
  remark?: string
  status?: number
}

/** 报表信息 */
export interface ReportItem {
  id: string
  name: string
  category: string
  categoryName: string
}

/** 报表权限项 */
export interface ReportPermission {
  roleId: number
  reportId: string
  canView: boolean
  canExport: boolean
}

/** 门店数据权限 */
export interface StoreDataPermission {
  roleId: number
  scope: 'SELF' | 'ALL' | 'SELECTED'
  storeIds: number[]
}

/** 门店信息 */
export interface StoreInfo {
  id: number
  name: string
  code: string
  address?: string
}

/** 用户信息 */
export interface UserInfo {
  id: number
  name: string
  username: string
  phone?: string
  roleIds?: number[]
  roleNames?: string
  storeId?: number
  storeName?: string
  status?: number
}

/** 权限分配表单 */
export interface PermissionAssignForm {
  userId: number
  roleIds: number[]
  extraPermissions?: string[]
  dataScope?: 'SELF' | 'ALL' | 'SELECTED'
  storeIds?: number[]
}

/** 权限审计日志 */
export interface PermissionAuditLog {
  id: number
  operator: string
  operatorId: number
  operationType: string
  operationTypeName: string
  content: string
  targetUser?: string
  targetRole?: string
  ip: string
  createdAt: string
  detail?: string
}

/** 我的权限 */
export interface MyPermission {
  roles: RoleItem[]
  reportPermissions: {
    reportId: string
    reportName: string
    canView: boolean
    canExport: boolean
  }[]
  dataScope: 'SELF' | 'ALL' | 'SELECTED'
  stores: StoreInfo[]
}

/**
 * 报表目录（静态常量）
 * R94-03 核实：后端无报表清单接口（report-permissions 仅 matrix/data-scope/my/audit-logs/user），
 * 该目录与 t_report_permission_matrix.report_code 语义对齐，仅作矩阵页展示用，不编造接口数据。
 */
const REPORT_CATALOG: ReportItem[] = [
  { id: 'sales_summary', name: '销售汇总报表', category: 'sales', categoryName: '销售报表' },
  { id: 'sales_detail', name: '销售明细报表', category: 'sales', categoryName: '销售报表' },
  { id: 'sales_rank', name: '商品销售排行', category: 'sales', categoryName: '销售报表' },
  { id: 'inventory_summary', name: '库存汇总报表', category: 'inventory', categoryName: '库存报表' },
  { id: 'inventory_detail', name: '库存明细报表', category: 'inventory', categoryName: '库存报表' },
  { id: 'inventory_warning', name: '库存预警报表', category: 'inventory', categoryName: '库存报表' },
  { id: 'purchase_summary', name: '采购汇总报表', category: 'purchase', categoryName: '采购报表' },
  { id: 'purchase_detail', name: '采购明细报表', category: 'purchase', categoryName: '采购报表' },
  { id: 'finance_summary', name: '财务汇总报表', category: 'finance', categoryName: '财务报表' },
  { id: 'finance_profit', name: '利润分析报表', category: 'finance', categoryName: '财务报表' },
  { id: 'customer_summary', name: '客户汇总报表', category: 'customer', categoryName: '客户报表' },
  { id: 'customer_analysis', name: '客户分析报表', category: 'customer', categoryName: '客户报表' },
]

const AUDIT_ACTION_LABELS: Record<string, string> = {
  CREATE: '创建', UPDATE: '修改', DELETE: '删除', APPROVE: '审核', REJECT: '驳回',
  LOGIN: '登录', LOGOUT: '登出', EXPORT: '导出', IMPORT: '导入', CANCEL: '取消', OTHER: '其他',
}
const AUDIT_FIELD_LABELS: Record<string, string> = {
  canView: '可查看', canExport: '可导出', roleIds: '分配岗位', reportId: '报表',
  reportCode: '报表', storeIds: '可查看门店', dataScope: '数据范围',
  extraPermissions: '附加权限', userId: '用户', scope: '数据范围',
}
function auditActionLabel(action?: string, text?: string): string {
  if (text && /[一-龥]/.test(text)) return text
  const code = String(action || '').trim()
  return AUDIT_ACTION_LABELS[code.toUpperCase()] || '操作记录'
}
function formatAuditScalar(value: unknown): string {
  if (value === null || value === undefined || value === '') return '暂无'
  if (typeof value === 'boolean') return value ? '是' : '否'
  if (Array.isArray(value)) return value.length ? value.map((v) => formatAuditScalar(v)).join('、') : '暂无'
  if (typeof value === 'object') {
    return Object.entries(value as Record<string, unknown>)
      .map(([k, v]) => `${AUDIT_FIELD_LABELS[k] || '信息'}：${formatAuditScalar(v)}`)
      .join('；')
  }
  return String(value)
}
/** 格式化变更前后值 */
function formatChangeValue(value: any): string {
  if (value === null || value === undefined || value === '') return ''
  if (typeof value === 'string') return value
  return formatAuditScalar(value)
}
/** 后端审计日志行 → 前端审计日志项 */
function normalizeAuditLog(r: any): PermissionAuditLog {
  const targetRole = r.targetType === 'ROLE' ? (r.targetName ?? '未命名岗位') : undefined
  const targetUser = r.targetType === 'USER' ? (r.targetName ?? '未命名用户') : undefined
  const before = formatChangeValue(r.beforeValue ?? r.before_value)
  const after = formatChangeValue(r.afterValue ?? r.after_value)
  const action = r.action ?? r.operationType ?? ''
  const actionText = auditActionLabel(action, r.actionText ?? r.operationTypeName)
  return {
    id: Number(r.id),
    operator: r.operatorName ?? r.operator ?? '系统',
    operatorId: Number(r.operatorId ?? r.operator_id ?? 0),
    operationType: action,
    operationTypeName: actionText,
    content: r.remark ?? r.content ?? actionText,
    targetUser,
    targetRole,
    ip: r.ip ?? '',
    createdAt: r.createdAt ?? r.created_at ?? '',
    detail: before || after ? `变更前：${before || '暂无'}；变更后：${after || '暂无'}` : undefined,
  }
}

const reportPermissionApi = {
  /** 获取岗位列表 */
  async getRoles(): Promise<RoleItem[]> {
    // R94-03：原 /admin/report-permissions/roles 不存在；岗位列表真实接口为 /admin/system/roles（rbac.routes.ts）
    const res: any = await get('/admin/system/roles')
    const rows: any[] = res?.list ?? res?.records ?? (Array.isArray(res) ? res : [])
    return rows.map((r: any) => ({
      id: r.id,
      name: r.name ?? '',
      code: r.code ?? r.roleCode ?? r.role_code ?? '',
      remark: r.remark ?? r.description,
      status: r.status != null ? Number(r.status) : 1,
    }))
  },

  /** 获取报表列表（静态目录，见 REPORT_CATALOG 注释） */
  async getReports(): Promise<ReportItem[]> {
    return REPORT_CATALOG
  },

  /** 获取权限矩阵 */
  async getPermissionMatrix(): Promise<ReportPermission[]> {
    const res: any = await get('/admin/report-permissions/matrix')
    const rows: any[] = res?.list ?? res?.records ?? (Array.isArray(res) ? res : [])
    return rows.map((r: any) => ({
      roleId: r.roleId ?? r.role_id,
      reportId: r.reportCode ?? r.report_code,
      canView: !!(r.canView ?? r.can_view ?? 1),
      canExport: !!(r.canExport ?? r.can_export ?? 0),
    }))
  },

  /** 保存权限矩阵 */
  async savePermissionMatrix(permissions: ReportPermission[]): Promise<any> {
    return put('/admin/report-permissions/matrix', {
      permissions: permissions.map((p) => ({
        roleId: p.roleId,
        reportCode: p.reportId,
        canView: p.canView,
        canExport: p.canExport,
      })),
    })
  },

  /** 批量设置权限（POST /admin/report-permissions/batch） */
  async batchSetPermission(params: {
    roleIds: number[]
    reportIds: string[]
    canView?: boolean
    canExport?: boolean
  }): Promise<any> {
    return post('/admin/report-permissions/batch', {
      roleIds: params.roleIds,
      reportCodes: params.reportIds,
      canView: params.canView ?? true,
      canExport: params.canExport ?? false,
    })
  },

  /** 获取门店数据权限 */
  async getStoreDataPermission(roleId: number): Promise<StoreDataPermission> {
    // R94-03：原 /admin/report-permissions/store-data/:roleId 不存在；真实接口为 /admin/report-permissions/data-scope
    const res: any = await get('/admin/report-permissions/data-scope', { roleId })
    const rows: any[] = res?.list ?? res?.records ?? (Array.isArray(res) ? res : [])
    const row = rows.find((r: any) => Number(r.roleId ?? r.role_id) === Number(roleId)) ?? rows[0] ?? {}
    return {
      roleId: Number(row.roleId ?? row.role_id ?? roleId),
      scope: row.scope ?? row.dataScope ?? 'SELF',
      storeIds: Array.isArray(row.storeIds) ? row.storeIds : [],
    }
  },

  /** 保存门店数据权限 */
  async saveStoreDataPermission(data: StoreDataPermission): Promise<any> {
    // R94-03：真实接口为 PUT /admin/report-permissions/data-scope（body: configs[]）
    return put('/admin/report-permissions/data-scope', {
      configs: [{
        roleId: data.roleId,
        scope: data.scope,
        storeIds: data.storeIds,
      }],
    })
  },

  /** 获取门店列表 */
  async getStores(): Promise<StoreInfo[]> {
    // R94-03：原 /admin/report-permissions/stores 不存在；门店列表真实接口为 /admin/system/stores
    const res: any = await get('/admin/system/stores')
    const rows: any[] = res?.records ?? res?.list ?? (Array.isArray(res) ? res : [])
    return rows.map((r: any) => ({
      id: r.id,
      name: r.name ?? '',
      code: r.storeCode ?? r.store_code ?? '',
      address: r.address,
    }))
  },

  /** 获取用户列表 */
  async getUsers(params?: { keyword?: string; page?: number; pageSize?: number }): Promise<{ list: UserInfo[]; total: number }> {
    // R94-03：原 /admin/report-permissions/users 不存在；员工列表真实接口为 /admin/staff
    const res: any = await get('/admin/staff', params)
    const raw = res?.result ?? res
    const rows: any[] = raw?.records ?? raw?.list ?? (Array.isArray(raw) ? raw : [])
    return {
      list: rows.map((r: any) => ({
        id: r.id ?? r.staffId,
        name: r.realName ?? r.name ?? '',
        username: r.username ?? '',
        phone: r.phone ?? r.mobile,
        roleIds: Array.isArray(r.roleIds) ? r.roleIds : undefined,
        roleNames: r.roleNames ?? r.role_names,
        storeId: r.storeId ?? r.store_id,
        storeName: r.storeName ?? r.store_name,
        status: r.status != null ? Number(r.status) : 1,
      })),
      total: raw?.total ?? rows.length,
    }
  },

  /** 获取用户权限详情 */
  async getUserPermission(userId: number): Promise<{
    user: UserInfo
    roles: RoleItem[]
    extraPermissions: string[]
    dataScope: 'SELF' | 'ALL' | 'SELECTED'
    storeIds: number[]
  }> {
    // R94-03：原 /admin/report-permissions/users/:userId 不存在；真实接口为 /admin/report-permissions/user/:userId
    const res: any = await get(`/admin/report-permissions/user/${userId}`)
    const raw = res?.result ?? res
    const reports: any[] = raw?.reports ?? []
    return {
      user: { id: Number(raw?.userId ?? userId), name: '', username: '' },
      roles: [],
      extraPermissions: [],
      dataScope: 'SELF',
      storeIds: [],
      // 保留后端返回的报表权限明细（reportCode/canView/canExport/storeScope），页面按需取用
      ...(reports.length ? { _reports: reports } : {}),
    }
  },

  /** 保存用户权限分配 */
  async saveUserPermission(data: PermissionAssignForm): Promise<any> {
    // R94-03：真实接口为 PUT /admin/report-permissions/user/:userId（body: permissions[]）
    return put(`/admin/report-permissions/user/${data.userId}`, {
      permissions: (data.roleIds ?? []).map((roleId) => ({
        roleId,
        reportCode: '',
        canView: true,
        canExport: false,
      })),
      operatorName: '',
    })
  },

  /** 权限审计日志列表 */
  async getAuditLogs(params?: {
    page?: number
    pageSize?: number
    operator?: string
    operationType?: string
    startTime?: string
    endTime?: string
    keyword?: string
  }): Promise<{ list: PermissionAuditLog[]; total: number }> {
    const res: any = await get('/admin/report-permissions/audit-logs', params)
    const raw = res?.result ?? res
    const rows: any[] = raw?.records ?? raw?.list ?? (Array.isArray(raw) ? raw : [])
    return {
      list: rows.map(normalizeAuditLog),
      total: raw?.total ?? rows.length,
    }
  },

  /** 权限审计日志详情（GET /admin/report-permissions/audit-logs/:id） */
  async getAuditLogDetail(id: number): Promise<PermissionAuditLog> {
    const res: any = await get(`/admin/report-permissions/audit-logs/${id}`)
    const raw = res?.result ?? res
    return normalizeAuditLog(raw)
  },

  /** 获取操作类型（静态枚举，与后端审计 action 语义对齐） */
  async getAuditTypes(): Promise<{ value: string; label: string }[]> {
    return [
      { value: 'ROLE_PERMISSION_CHANGE', label: '岗位权限变更' },
      { value: 'DATA_SCOPE_CHANGE', label: '数据范围变更' },
      { value: 'USER_ROLE_ASSIGN', label: '用户岗位分配' },
      { value: 'USER_PERMISSION_CHANGE', label: '用户权限变更' },
      { value: 'ROLE_CREATE', label: '岗位创建' },
      { value: 'ROLE_DELETE', label: '岗位删除' },
    ]
  },

  /** 获取我的权限 */
  async getMyPermission(): Promise<MyPermission> {
    const res: any = await get('/admin/report-permissions/my')
    const raw = res?.result ?? res
    const reports: any[] = raw?.reports ?? []
    return {
      roles: [],
      reportPermissions: reports.map((r: any) => ({
        reportId: r.reportCode ?? r.report_code ?? '',
        reportName: r.reportName ?? r.report_name ?? r.reportCode ?? '',
        canView: !!(r.canView ?? r.can_view ?? 1),
        canExport: !!(r.canExport ?? r.can_export ?? 0),
      })),
      dataScope: raw?.dataScope ?? 'SELF',
      stores: Array.isArray(raw?.stores) ? raw.stores.map((s: any) => ({
        id: s.id,
        name: s.name ?? '',
        code: s.storeCode ?? s.store_code ?? '',
        address: s.address,
      })) : [],
    }
  },
}

export { reportPermissionApi }
