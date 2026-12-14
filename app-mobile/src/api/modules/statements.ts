import { get, post, put } from '../request'

export type StatementStatus = 'DRAFT' | 'CONFIRMED' | 'PAID'

export interface Statement {
  id: number
  statementNo: string
  customerId: number
  customerName: string
  customerMobile?: string
  statementType?: string
  periodStart: string
  periodEnd: string
  openingBalance: number
  totalSales: number
  totalReturns: number
  totalPayments: number
  closingBalance: number
  status: StatementStatus
  statusLabel: string
  remark: string
  confirmedAt?: string
  createdAt: string
}

export interface StatementQuery {
  page: number
  pageSize: number
  customerId?: number
  status?: string
  startDate?: string
  endDate?: string
}

export interface StatementListResponse {
  list: Statement[]
  total: number
}

const STATUS_LABEL: Record<string, string> = {
  DRAFT: '草稿',
  CONFIRMED: '已确认',
  PAID: '已结清',
}

function mapStatement(r: any): Statement {
  const status = String(r.status ?? r.statement_status ?? 'DRAFT') as StatementStatus
  return {
    id: Number(r.id ?? 0),
    statementNo: String(r.statement_no ?? r.statementNo ?? ''),
    customerId: Number(r.customer_id ?? r.customerId ?? 0),
    customerName: String(r.customer_name ?? r.customerName ?? ''),
    customerMobile: r.customer_mobile ?? r.customerMobile,
    statementType: r.statement_type ?? r.statementType,
    periodStart: String(r.start_date ?? r.periodStart ?? ''),
    periodEnd: String(r.end_date ?? r.periodEnd ?? ''),
    openingBalance: Number(r.opening_balance ?? r.openingBalance ?? 0),
    totalSales: Number(r.total_sales ?? r.totalSales ?? 0),
    totalReturns: Number(r.total_returns ?? r.totalReturns ?? 0),
    totalPayments: Number(r.total_payments ?? r.totalPayments ?? 0),
    closingBalance: Number(r.closing_balance ?? r.closingBalance ?? 0),
    status,
    statusLabel: STATUS_LABEL[status] || status,
    remark: String(r.remark ?? ''),
    confirmedAt: r.confirmed_at ?? r.confirmedAt,
    createdAt: String(r.created_at ?? r.createdAt ?? ''),
  }
}

export const statementApi = {
  async getList(query: StatementQuery): Promise<StatementListResponse> {
    const res: any = await get('/store/customer-statements', {
      page: query.page,
      pageSize: query.pageSize,
      customer_id: query.customerId || undefined,
      status: query.status || undefined,
      start_date: query.startDate || undefined,
      end_date: query.endDate || undefined,
    })
    const raw = res?.result ?? res
    const rows: any[] = Array.isArray(raw) ? raw : (raw?.records ?? raw?.list ?? [])
    return {
      list: rows.map(mapStatement),
      total: Number(raw?.total ?? rows.length),
    }
  },

  async getDetail(statementNo: string): Promise<Statement & { sales?: any[]; returns?: any[]; payments?: any[] }> {
    const res: any = await get(`/store/customer-statements/${encodeURIComponent(statementNo)}`)
    const raw = res?.result ?? res ?? {}
    return {
      ...mapStatement(raw),
      sales: raw.sales ?? [],
      returns: raw.returns ?? [],
      payments: raw.payments ?? [],
    }
  },

  async create(data: any): Promise<any> {
    return post('/store/customer-statements', data)
  },

  async update(id: number, data: any): Promise<any> {
    return put(`/store/customer-statements/${id}`, data)
  },

  async confirm(statementNo: string): Promise<void> {
    await post(`/store/customer-statements/${encodeURIComponent(statementNo)}/confirm`)
  },

  async markPaid(statementNo: string): Promise<void> {
    await post(`/store/customer-statements/${encodeURIComponent(statementNo)}/paid`)
  },
}
