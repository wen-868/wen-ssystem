import { get, post } from '../request'

/**
 * 财务对账 API 模块（普通浏览器 H5 与 App 混合容器共用）。
 *
 * 后端真实形状（backend/src/services/admin/reconciliation.service.ts）：
 * - 列表：`ok(裸数组)`，行字段为 customerId/customerName/totalReceivable/totalReceived/balance
 *   （供应商为 supplierId/supplierName/totalPayable/totalPaid/balance），无服务端 keyword/page/pageSize。
 * - 详情：`{ customerId, customerName, totalReceivable, totalReceived, balance, details:[...] }`
 *   （供应商为 supplierId/supplierName/totalPayable/totalPaid/balance/details）。
 * - 确认：`{ customerId, status }`（供应商为 supplierId）。
 *
 * 混合模式经原生网关返回 `{ available, list|detail, ... }`；这里按形状归一，页面始终拿页面模型。
 */

/** 客户对账汇总（页面模型） */
export interface CustomerReconciliationItem {
  customerId: number
  customerName: string
  totalAmount: number
  confirmedAmount: number
  unconfirmedAmount: number
  status?: string
}

/** 供应商对账汇总（页面模型） */
export interface SupplierReconciliationItem {
  supplierId: number
  supplierName: string
  totalAmount: number
  confirmedAmount: number
  unconfirmedAmount: number
  status?: string
}

export interface ReconciliationRecord {
  id: number
  billNo: string
  billType: string
  amount: number
  date: string
  remark?: string
}

/** 对账详情（页面模型） */
export interface ReconciliationDetail {
  partyId: number
  partyName: string
  startDate?: string
  endDate?: string
  totalAmount: number
  receivedAmount: number
  balance: number
  records: ReconciliationRecord[]
}

export interface ReconciliationListResult<T> {
  list: T[]
  total: number
}

export interface ReconciliationDateParams {
  startDate?: string
  endDate?: string
}

type PartyKind = 'customer' | 'supplier'

function toNumber(v: unknown): number {
  const n = Number(v)
  return Number.isFinite(n) ? n : 0
}

function toText(v: unknown): string {
  return typeof v === 'string' ? v : v === undefined || v === null ? '' : String(v)
}

/** 只保留 startDate/endDate 两个白名单日期参数（丢弃 page/pageSize/keyword 等后端不支持的字段）。 */
function dateParams(params?: ReconciliationDateParams): Record<string, string> | undefined {
  if (!params) return undefined
  const out: Record<string, string> = {}
  if (params.startDate) out.startDate = params.startDate
  if (params.endDate) out.endDate = params.endDate
  return Object.keys(out).length > 0 ? out : undefined
}

/** 正整数 ID 守卫：非正整数/小数/注入串不发请求（页面模型与路由层双重校验）。 */
export function assertPositiveId(id: unknown): number {
  const n = Number(id)
  if (!Number.isSafeInteger(n) || n <= 0) {
    throw Object.assign(new Error('请求参数无效'), { code: 'INVALID_ARGUMENT' })
  }
  return n
}

/**
 * R2（门2复审）：后端对账列表聚合 SQL 当前不返回 status，不能把「缺失」当成「待确认」。
 * 缺失/空串/未知枚举一律诚实降级为「状态暂不可用」；只有服务端明确下发的三种状态才映射。
 */
export const RECONCILIATION_STATUS_UNAVAILABLE = '状态暂不可用'

export function reconciliationStatusText(status?: unknown): string {
  if (typeof status !== 'string' || !status) return RECONCILIATION_STATUS_UNAVAILABLE
  const map: Record<string, string> = { PENDING: '待确认', CONFIRMED: '已确认', DISPUTED: '有争议' }
  return map[status] ?? RECONCILIATION_STATUS_UNAVAILABLE
}

export function reconciliationStatusClass(status?: unknown): string {
  if (typeof status !== 'string' || !status) return 'status-tag--unknown'
  if (status === 'PENDING') return 'status-tag--pending'
  if (status === 'CONFIRMED') return 'status-tag--confirmed'
  if (status === 'DISPUTED') return 'status-tag--disputed'
  return 'status-tag--unknown'
}

function unwrapListRows(res: any): any[] {
  const raw = res?.result ?? res
  const rows = raw?.list ?? raw?.records ?? (Array.isArray(raw) ? raw : [])
  return Array.isArray(rows) ? rows : []
}

/**
 * 把后端真实列表行（customerId/totalReceivable/totalReceived/balance 等）归一为页面模型。
 * 兼容普通 H5 裸数组与混合网关 `{ available:true, list, total }`；不生成任何样例数据。
 */
export function normalizeReconciliationRows(res: any, kind: PartyKind): any[] {
  return unwrapListRows(res).map((r: any) => {
    const id = r?.[`${kind}Id`] ?? r?.[`${kind}_id`] ?? 0
    const name = r?.[`${kind}Name`] ?? r?.[`${kind}_name`] ?? ''
    const total =
      kind === 'customer'
        ? toNumber(r?.totalReceivable ?? r?.total_receivable ?? r?.totalAmount ?? r?.total_amount ?? 0)
        : toNumber(r?.totalPayable ?? r?.total_payable ?? r?.totalAmount ?? r?.total_amount ?? 0)
    const confirmed =
      kind === 'customer'
        ? toNumber(r?.totalReceived ?? r?.total_received ?? r?.confirmedAmount ?? r?.confirmed_amount ?? 0)
        : toNumber(r?.totalPaid ?? r?.total_paid ?? r?.confirmedAmount ?? r?.confirmed_amount ?? 0)
    const unconfirmed = toNumber(r?.balance ?? r?.unconfirmedAmount ?? r?.unconfirmed_amount ?? 0)
    const status = typeof r?.status === 'string' && r.status ? r.status : undefined
    return {
      [`${kind}Id`]: toNumber(id),
      [`${kind}Name`]: toText(name),
      totalAmount: total,
      confirmedAmount: confirmed,
      unconfirmedAmount: unconfirmed,
      ...(status ? { status } : {}),
    }
  })
}

function normalizeRecords(details: any[]): ReconciliationRecord[] {
  return details.map((d: any, index: number) => {
    const rawDate = d?.date ?? d?.createdAt ?? d?.created_at ?? d?.dueDate ?? d?.due_date ?? ''
    return {
      id: Number.isFinite(Number(d?.id)) && Number(d?.id) > 0 ? Number(d.id) : index + 1,
      billNo: toText(d?.billNo ?? d?.bill_no ?? d?.sourceNo ?? d?.source_no ?? ''),
      billType: toText(d?.billType ?? d?.bill_type ?? d?.sourceType ?? d?.source_type ?? ''),
      amount: toNumber(d?.amount ?? d?.receivableAmount ?? d?.payableAmount ?? d?.receivable_amount ?? 0),
      date: toText(rawDate).slice(0, 10),
      ...(typeof d?.remark === 'string' && d.remark ? { remark: d.remark } : {}),
    }
  })
}

/**
 * 把后端真实详情（totalReceivable/totalReceived/details 等）归一为页面模型。
 * 兼容普通 H5 对象与混合网关 `{ available:true, detail }`；无数据时返回真实空记录，不回退样例。
 */
export function normalizeReconciliationDetail(res: any, kind: PartyKind): ReconciliationDetail {
  const raw = res?.detail ?? res?.result ?? res ?? {}
  const partyId = toNumber(raw?.[`${kind}Id`] ?? raw?.[`${kind}_id`] ?? raw?.partyId ?? 0)
  const partyName = toText(raw?.[`${kind}Name`] ?? raw?.[`${kind}_name`] ?? raw?.partyName ?? '')
  const total =
    kind === 'customer'
      ? toNumber(raw?.totalReceivable ?? raw?.total_receivable ?? raw?.totalAmount ?? 0)
      : toNumber(raw?.totalPayable ?? raw?.total_payable ?? raw?.totalAmount ?? 0)
  const received =
    kind === 'customer'
      ? toNumber(raw?.totalReceived ?? raw?.total_received ?? raw?.receivedAmount ?? 0)
      : toNumber(raw?.totalPaid ?? raw?.total_paid ?? raw?.receivedAmount ?? 0)
  const rawRecords = Array.isArray(raw?.records) ? raw.records : Array.isArray(raw?.details) ? raw.details : []
  return {
    partyId,
    partyName,
    ...(typeof raw?.startDate === 'string' && raw.startDate ? { startDate: raw.startDate } : {}),
    ...(typeof raw?.endDate === 'string' && raw.endDate ? { endDate: raw.endDate } : {}),
    totalAmount: total,
    receivedAmount: received,
    balance: toNumber(raw?.balance ?? 0),
    records: normalizeRecords(rawRecords),
  }
}

const reconciliationApi = {
  /** 客户对账单列表（后端不支持服务端搜索/分页，只带日期过滤；搜索/分页由页面本地完成） */
  async listCustomerReconciliation(params?: ReconciliationDateParams): Promise<ReconciliationListResult<CustomerReconciliationItem>> {
    const res: any = await get('/admin/reconciliation/customer', dateParams(params))
    const raw = res?.result ?? res
    const rows = normalizeReconciliationRows(res, 'customer')
    return { list: rows, total: Number(raw?.total ?? rows.length) }
  },

  /** 客户对账详情 */
  async customerDetail(customerId: number, params?: ReconciliationDateParams): Promise<ReconciliationDetail> {
    const id = assertPositiveId(customerId)
    const res: any = await get(`/admin/reconciliation/customer/${id}`, dateParams(params))
    return normalizeReconciliationDetail(res, 'customer')
  },

  /** 客户对账确认（服务端 report:finance 权限校验；返回服务端结果，不在本地伪造状态） */
  async confirmCustomer(customerId: number): Promise<any> {
    const id = assertPositiveId(customerId)
    return post(`/admin/reconciliation/customer/${id}/confirm`, {})
  },

  /** 供应商对账单列表（搜索/分页本地完成） */
  async listSupplierReconciliation(params?: ReconciliationDateParams): Promise<ReconciliationListResult<SupplierReconciliationItem>> {
    const res: any = await get('/admin/reconciliation/supplier', dateParams(params))
    const raw = res?.result ?? res
    const rows = normalizeReconciliationRows(res, 'supplier')
    return { list: rows, total: Number(raw?.total ?? rows.length) }
  },

  /** 供应商对账详情 */
  async supplierDetail(supplierId: number, params?: ReconciliationDateParams): Promise<ReconciliationDetail> {
    const id = assertPositiveId(supplierId)
    const res: any = await get(`/admin/reconciliation/supplier/${id}`, dateParams(params))
    return normalizeReconciliationDetail(res, 'supplier')
  },

  /** 供应商对账确认（服务端 report:finance 权限校验；返回服务端结果，不在本地伪造状态） */
  async confirmSupplier(supplierId: number): Promise<any> {
    const id = assertPositiveId(supplierId)
    return post(`/admin/reconciliation/supplier/${id}/confirm`, {})
  },
}

export { reconciliationApi }
