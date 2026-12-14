import { get, post, put } from '../request'

export interface Expense {
  /**
   * 业务标识：后端 expense 路由全部以 expense_no 作为路径参数。
   */
  id: string
  expenseNo: string
  expenseType: string
  category: string
  typeName: string
  amount: number
  payee: string
  paymentMethod: string
  invoiceNo: string
  date: string
  status: 'PENDING' | 'APPROVED' | 'VOIDED' | 'REJECTED'
  statusName: string
  remark: string
  submitterName: string
  createdAt: string
}

export interface ExpenseSummary {
  totalAmount: number
  byCategory: Array<{
    expenseType: string
    totalAmount: number
    count: number
  }>
}

const EXPENSE_STATUS_LABEL: Record<string, string> = {
  PENDING: '待审核',
  APPROVED: '已通过',
  REJECTED: '已驳回',
  VOIDED: '已作废',
}

const EXPENSE_TYPE_LABEL: Record<string, string> = {
  DAILY: '日常费用',
  PURCHASE: '采购支出',
  SALARY: '工资薪酬',
  RENT: '房租水电',
  TRANSPORT: '物流运输',
  MARKETING: '营销费用',
  OTHER: '其他',
}

export function expenseTypeName(value?: string): string {
  const key = String(value || '')
  return EXPENSE_TYPE_LABEL[key] || key || '未分类'
}

/**
 * 费用行映射：
 * - amount 为 DECIMAL，mysql2 可能返回字符串，必须 Number()
 * - 后端列表返回 expenseNo/expenseType/category/payee/paymentMethod/status/expenseDate
 */
function mapExpense(r: any): Expense {
  const expenseNo = String(r.expenseNo ?? r.expense_no ?? '')
  const status = String(r.status ?? 'PENDING')
  const expenseType = String(r.expenseType ?? r.expense_type ?? '')
  const category = String(r.category ?? '')
  return {
    id: expenseNo,
    expenseNo,
    expenseType,
    category,
    typeName: category || expenseTypeName(expenseType),
    amount: Number(r.amount ?? 0),
    payee: String(r.payee ?? ''),
    paymentMethod: String(r.paymentMethod ?? r.payment_method ?? ''),
    invoiceNo: String(r.invoiceNo ?? r.invoice_no ?? ''),
    date: String(r.expenseDate ?? r.expense_date ?? r.createdAt ?? r.created_at ?? ''),
    status: status as Expense['status'],
    statusName: EXPENSE_STATUS_LABEL[status] ?? status,
    remark: String(r.remark ?? ''),
    submitterName: String(r.operatorName ?? r.operator_name ?? ''),
    createdAt: String(r.createdAt ?? r.created_at ?? ''),
  }
}

export interface ExpenseType {
  value: string
  label: string
}

export interface ExpenseForm {
  /** 兼容旧新增页：细节见 create() 的字段转换 */
  type?: string
  expenseType?: string
  category?: string
  amount: number
  date?: string
  expenseDate?: string
  payee?: string
  paymentMethod?: string
  invoiceNo?: string
  remark?: string
}

const expenseApi = {
  async list(params?: {
    page?: number
    pageSize?: number
    expenseType?: string
    status?: string
  }): Promise<{ list: Expense[]; total: number }> {
    const res: any = await get('/admin/expenses', params)
    const raw = res?.result ?? res
    const rows: any[] = raw?.records ?? raw?.list ?? (Array.isArray(raw) ? raw : [])
    return {
      list: rows.map(mapExpense),
      total: Number(raw?.total ?? rows.length),
    }
  },

  async summary(params?: { startDate?: string; endDate?: string }): Promise<ExpenseSummary> {
    const res: any = await get('/admin/expenses/summary', params)
    const raw = res?.result ?? res ?? {}
    return {
      totalAmount: Number(raw?.totalAmount ?? 0),
      byCategory: (raw?.byCategory ?? []).map((r: any) => ({
        expenseType: String(r.expenseType ?? ''),
        totalAmount: Number(r.totalAmount ?? 0),
        count: Number(r.cnt ?? r.count ?? 0),
      })),
    }
  },

  async getDetail(expenseNo: string): Promise<Expense> {
    const res: any = await get(`/admin/expenses/${expenseNo}`)
    return mapExpense(res?.result ?? res ?? {})
  },

  async create(data: ExpenseForm): Promise<Expense> {
    const payload = {
      expenseType: data.expenseType || data.type || 'DAILY',
      category: data.category || '',
      amount: Number(data.amount || 0),
      payee: data.payee,
      paymentMethod: data.paymentMethod,
      invoiceNo: data.invoiceNo,
      expenseDate: data.expenseDate || data.date,
      remark: data.remark,
    }
    const res: any = await post('/admin/expenses', payload)
    return mapExpense(res?.result ?? res ?? {})
  },

  async update(expenseNo: string, data: ExpenseForm): Promise<Expense> {
    const payload = {
      expenseType: data.expenseType || data.type || 'DAILY',
      category: data.category || '',
      amount: Number(data.amount || 0),
      payee: data.payee,
      paymentMethod: data.paymentMethod,
      invoiceNo: data.invoiceNo,
      expenseDate: data.expenseDate || data.date,
      remark: data.remark,
    }
    const res: any = await put(`/admin/expenses/${expenseNo}`, payload)
    return mapExpense(res?.result ?? res ?? {})
  },

  async approve(expenseNo: string): Promise<void> {
    await post(`/admin/expenses/${expenseNo}/approve`)
  },

  /**
   * 后端真实动作为 void：将费用单置为 VOIDED。
   * 原前端命名 reject 仅为展示兼容，不再伪造 REJECTED 状态。
   */
  async reject(expenseNo: string, reason?: string): Promise<void> {
    await post(`/admin/expenses/${expenseNo}/void`, { reason })
  },

  async getTypes(): Promise<ExpenseType[]> {
    return [
      { value: 'DAILY', label: '日常费用' },
      { value: 'PURCHASE', label: '采购支出' },
      { value: 'SALARY', label: '工资薪酬' },
      { value: 'RENT', label: '房租水电' },
      { value: 'TRANSPORT', label: '物流运输' },
      { value: 'MARKETING', label: '营销费用' },
      { value: 'OTHER', label: '其他' },
    ]
  },
}

export { expenseApi }
