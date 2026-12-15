import { get } from '../request'

export interface OperationLog {
  id: number
  operator: string
  operatorId: number
  operationType: string
  operationTypeName: string
  content: string
  module: string
  moduleName: string
  ip: string
  createdAt: string
  bizNo?: string
  beforeData?: string
  afterData?: string
}

export interface OperationType {
  value: string
  label: string
}

export interface OperationLogStatistics {
  todayCount: number
  weekCount: number
  moduleDistribution: Array<{ module: string; cnt: number }>
  actionDistribution: Array<{ action: string; cnt: number }>
}

/** 后端操作日志行 → 前端日志项 */
const ACTION_LABELS: Record<string, string> = {
  CREATE: '创建',
  UPDATE: '修改',
  DELETE: '删除',
  APPROVE: '审核',
  REJECT: '驳回',
  LOGIN: '登录',
  LOGOUT: '登出',
  EXPORT: '导出',
  IMPORT: '导入',
  PRINT: '打印',
  CANCEL: '取消',
  STATUS_CHANGE: '状态变更',
  REMARK: '备注',
  SETTLE: '结算',
  RECEIVE: '收款',
  PAY: '付款',
  TRANSFER: '调拨',
  OTHER: '其他',
}

const MODULE_LABELS: Record<string, string> = {
  ORDER: '订单',
  SALE: '销售',
  SALES: '销售',
  PURCHASE: '采购',
  PRODUCT: '商品',
  INVENTORY: '库存',
  CUSTOMER: '客户',
  SUPPLIER: '供应商',
  FINANCE: '财务',
  MARKETING: '营销',
  SYSTEM: '系统',
  AUTH: '认证',
  USER: '用户',
  STORE: '门店',
  REPORT: '报表',
  SETTLEMENT: '结算',
}

function actionLabel(action?: string): string {
  const code = String(action || '').trim()
  if (!code) return '其他'
  return ACTION_LABELS[code.toUpperCase()] || ACTION_LABELS[code] || code
}

function moduleLabel(module?: string): string {
  const code = String(module || '').trim()
  if (!code) return ''
  return MODULE_LABELS[code.toUpperCase()] || (/^[A-Z_]+$/.test(code) ? '其他' : code)
}

/** 后端操作日志行 → 前端日志项 */
function normalizeLog(r: any): OperationLog {
  const action = r.action ?? r.operationType ?? ''
  const actionText = actionLabel(action)
  const bizNo = r.bizNo ?? r.biz_no ?? undefined
  return {
    id: Number(r.id),
    operator: r.operatorName ?? r.operator ?? '系统',
    operatorId: Number(r.operatorId ?? r.operator_id ?? 0),
    operationType: action,
    operationTypeName: r.actionText && /[一-龥]/.test(r.actionText) ? r.actionText : actionText,
    content: r.remark ?? r.content ?? (action ? `${actionText}${bizNo ? ' ' + bizNo : ''}` : ''),
    module: r.module ?? '',
    moduleName: moduleLabel(r.module ?? r.moduleName ?? ''),
    ip: r.ip ?? '',
    createdAt: r.createdAt ?? r.created_at ?? '',
    bizNo,
    beforeData: r.beforeValue !== undefined ? JSON.stringify(r.beforeValue) : (r.beforeData ?? r.before_data ?? undefined),
    afterData: r.afterValue !== undefined ? JSON.stringify(r.afterValue) : (r.afterData ?? r.after_data ?? undefined),
  }
}

const operationLogApi = {
  async list(params?: {
    page?: number
    pageSize?: number
    startTime?: string
    endTime?: string
    operatorName?: string
    operationType?: string
    keyword?: string
    module?: string
    bizNo?: string
  }): Promise<{ list: OperationLog[]; total: number }> {
    // 后端真实查询参数：module / action / operatorName / bizNo / dateStart / dateEnd
    const query: Record<string, unknown> = {
      page: params?.page,
      pageSize: params?.pageSize,
      module: params?.module || undefined,
      action: params?.operationType || undefined,
      operatorName: params?.operatorName || params?.keyword || undefined,
      bizNo: params?.bizNo || undefined,
      dateStart: params?.startTime || undefined,
      dateEnd: params?.endTime || undefined,
    }
    const res: any = await get('/admin/operation-logs', query)
    const raw = res?.result ?? res
    const rows: any[] = raw?.records ?? raw?.list ?? (Array.isArray(raw) ? raw : [])
    const reportedTotal = Number(raw?.total ?? 0)
    return {
      list: rows.map(normalizeLog),
      total: Number.isFinite(reportedTotal) && reportedTotal >= rows.length ? reportedTotal : rows.length,
    }
  },

  async getDetail(id: number): Promise<OperationLog> {
    const res: any = await get(`/admin/operation-logs/${id}`)
    const raw = res?.result ?? res
    return normalizeLog(raw)
  },

  async getTypes(): Promise<OperationType[]> {
    const res: any = await get('/admin/operation-logs/types')
    const raw = res?.result ?? res
    return raw?.list ?? (Array.isArray(raw) ? raw : [])
  },

  async statistics(): Promise<OperationLogStatistics> {
    const res: any = await get('/admin/operation-logs/statistics')
    const raw = res?.result ?? res ?? {}
    return {
      todayCount: Number(raw.todayCount ?? 0),
      weekCount: Number(raw.weekCount ?? 0),
      moduleDistribution: Array.isArray(raw.moduleDistribution) ? raw.moduleDistribution : [],
      actionDistribution: Array.isArray(raw.actionDistribution) ? raw.actionDistribution : [],
    }
  }
}

export { operationLogApi }
