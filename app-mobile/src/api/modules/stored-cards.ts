import { get, post } from '../request'

export interface StoredCard {
  cardNo: string
  id?: number | string
  memberName: string
  memberMobile: string
  memberId?: number | string
  balance: number
  totalRecharge?: number
  totalConsume?: number
  status: 'active' | 'locked' | 'disabled'
  statusText?: string
  createdAt?: string
  updatedAt?: string
}

export interface StoredCardListParams {
  page?: number
  pageSize?: number
  keyword?: string
  status?: string
  customerId?: number | string
}

export interface StoredCardListResult {
  list: StoredCard[]
  total: number
  page: number
  pageSize: number
}

export interface MemberOption {
  id: number
  name: string
  mobile: string
  customerType?: string
  totalPoints?: number
}

export interface RechargeRecord {
  id: number
  cardNo: string
  memberName: string
  amount: number
  operator?: string
  createTime: string
}

export interface ConsumeRecord {
  id: number
  cardNo: string
  memberName: string
  amount: number
  orderNo?: string
  createTime: string
}

function mapCard(r: any): StoredCard {
  const rawStatus = String(r.status ?? 'ACTIVE').toUpperCase()
  const status: StoredCard['status'] =
    rawStatus === 'FROZEN' || rawStatus === 'LOCKED'
      ? 'locked'
      : rawStatus === 'DISABLED'
        ? 'disabled'
        : 'active'
  return {
    cardNo: r.cardNo ?? r.card_no ?? '',
    id: r.cardNo ?? r.card_no ?? r.id,
    memberName: r.customerName ?? r.customer_name ?? r.memberName ?? '',
    memberMobile: r.memberMobile ?? r.mobile ?? r.phone ?? '',
    memberId: r.customerId ?? r.customer_id ?? r.memberId,
    balance: Number(r.balance ?? 0),
    totalRecharge: Number(r.totalRecharge ?? r.total_recharge ?? 0),
    totalConsume: Number(r.totalConsume ?? r.total_consume ?? 0),
    status,
    statusText: r.statusText ?? r.status_text ?? (status === 'locked' ? '冻结' : status === 'disabled' ? '停用' : '正常'),
    createdAt: r.createdAt ?? r.created_at,
    updatedAt: r.updatedAt ?? r.updated_at,
  }
}

const storedCardApi = {
  async list(params?: StoredCardListParams): Promise<StoredCardListResult> {
    // 真实接口：GET /admin/store-value-cards?customerId=xxx
    // 后端要求按会员查卡；不传 customerId 时 mock 会错误命中门店列表，前端不再裸调。
    if (!params?.customerId) {
      return { list: [], total: 0, page: params?.page ?? 1, pageSize: params?.pageSize ?? 20 }
    }
    const res: any = await get('/admin/store-value-cards', {
      customerId: params.customerId,
      status: params.status ? String(params.status).toUpperCase() : undefined,
      page: params.page ?? 1,
      pageSize: params.pageSize ?? 20,
    })
    const raw = res?.result ?? res
    const rows: any[] = raw?.records ?? raw?.list ?? (Array.isArray(raw) ? raw : [])
    let list = rows.map(mapCard)
    const keyword = (params.keyword || '').trim().toLowerCase()
    if (keyword) {
      list = list.filter((item) =>
        [item.cardNo, item.memberName, item.memberMobile]
          .some((value) => String(value || '').toLowerCase().includes(keyword))
      )
    }
    return {
      list,
      total: keyword ? list.length : (raw?.total ?? list.length),
      page: raw?.page ?? params?.page ?? 1,
      pageSize: raw?.pageSize ?? params?.pageSize ?? 20,
    }
  },

  async searchMembers(keyword: string): Promise<MemberOption[]> {
    // 复用会员管理真实接口：GET /store/members/manage?keyword=xxx
    const res: any = await get('/store/members/manage', { page: 1, pageSize: 20, keyword })
    const raw = res?.data ?? res?.result ?? res ?? {}
    const rows: any[] = raw?.records ?? raw?.list ?? (Array.isArray(raw) ? raw : [])
    return rows.map((r: any) => ({
      id: Number(r.id ?? r.customerId ?? r.memberId ?? 0),
      name: r.name ?? r.nickname ?? r.customerName ?? '会员',
      mobile: r.mobile ?? r.phone ?? '',
      customerType: r.customerType,
      totalPoints: Number(r.totalPoints ?? r.points ?? 0),
    }))
  },

  async detail(cardNo: string): Promise<StoredCard> {
    const res: any = await get(`/admin/store-value-cards/${cardNo}`)
    return mapCard(res?.result ?? res)
  },

  async createCard(data: { customerId: number; customerName: string; initialAmount: number }): Promise<any> {
    return post('/admin/store-value-cards', data)
  },

  async recharge(cardNo: string, amount: number, payMethod = 'CASH'): Promise<void> {
    return post(`/admin/store-value-cards/${cardNo}/recharge`, { amount, payMethod })
  },

  async lock(cardNo: string): Promise<void> {
    return post(`/admin/store-value-cards/${cardNo}/freeze`)
  },

  async unlock(cardNo: string): Promise<void> {
    return post(`/admin/store-value-cards/${cardNo}/unfreeze`)
  },

  async rechargeRecords(params?: { page?: number; pageSize?: number; cardNo?: string }): Promise<{ list: RechargeRecord[]; total: number }> {
    const res: any = await get(`/admin/store-value-cards/${params?.cardNo ?? ''}/transactions`, { page: params?.page, pageSize: params?.pageSize })
    return mapTransactions(res, 'RECHARGE')
  },

  async consumeRecords(params?: { page?: number; pageSize?: number; cardNo?: string }): Promise<{ list: ConsumeRecord[]; total: number }> {
    const res: any = await get(`/admin/store-value-cards/${params?.cardNo ?? ''}/transactions`, { page: params?.page, pageSize: params?.pageSize })
    return mapTransactions(res, 'CONSUME')
  }
}

function mapTransactions(res: any, type: string): { list: any[]; total: number } {
  const raw = res?.result ?? res
  const rows: any[] = raw?.records ?? raw?.list ?? (Array.isArray(raw) ? raw : [])
  const filtered = rows.filter((r: any) => !type || String(r.type).toUpperCase() === type)
  return {
    list: filtered.map((r: any) => ({
      id: r.transNo ?? r.id,
      cardNo: r.cardNo ?? r.card_no ?? '',
      memberName: r.customerName ?? r.memberName ?? '',
      amount: Number(r.amount ?? 0),
      operator: r.operatorName ?? r.operator_name,
      orderNo: r.sourceNo ?? r.source_no,
      createTime: r.createdAt ?? r.created_at ?? '',
    })),
    total: raw?.total ?? filtered.length,
  }
}

export { storedCardApi }
