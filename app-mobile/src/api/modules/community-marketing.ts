import { get, post, put, del } from '../request'

// ==================== 拼团活动 ====================

export interface GroupBuyActivity {
  id: number
  name: string
  productId: number
  skuId: number
  productName?: string
  groupPrice: number
  originalPrice: number
  minGroupSize: number
  maxGroupSize: number
  timeLimitHours: number
  totalStock: number
  soldCount: number
  status: 'DRAFT' | 'ACTIVE' | 'PAUSED' | 'ENDED'
  startTime: string
  endTime: string
  createdAt: string
  updatedAt?: string
}

export interface GroupBuyPayload {
  name: string
  productId: number
  skuId: number
  groupPrice: number
  originalPrice: number
  minGroupSize: number
  maxGroupSize: number
  timeLimitHours: number
  totalStock: number
  startTime: string
  endTime: string
}

export interface GroupBuyTeam {
  id: number
  activityId: number
  leaderId: number
  currentSize: number
  targetSize: number
  status: 'PENDING' | 'COMPLETED' | 'FAILED'
  expiresAt: string
  createdAt: string
  activityName?: string
  groupPrice?: number
  message?: string
}

export interface GroupBuyListParams {
  page?: number
  pageSize?: number
  status?: string
  keyword?: string
}

export interface GroupBuyListResult {
  total: number
  page: number
  pageSize: number
  records: GroupBuyActivity[]
}

// ==================== 砍价活动 ====================

export interface BargainActivity {
  id: number
  activityName: string
  activityDesc?: string
  productId: number
  skuId: number
  originalPrice: number
  minPrice: number
  totalStock: number
  soldCount: number
  bargainTimes: number
  timeLimitHours: number
  helpMinAmount: number
  helpMaxAmount: number
  startTime: string
  endTime: string
  status: 'DRAFT' | 'ACTIVE' | 'ENDED'
  createdAt: string
  updatedAt?: string
}

export interface BargainRecord {
  id: number
  activityId: number
  initiatorId: number
  currentPrice: number
  bargainCount: number
  status: 'ONGOING' | 'SUCCESS' | 'FAILED' | 'EXPIRED'
  expiresAt: string
  createdAt: string
}

export interface BargainHelpResult {
  recordId: number
  bargainAmount: number
  currentPrice: number
  bargainCount: number
  status: string
  isSuccess: boolean
}

export interface BargainListParams {
  page?: number
  pageSize?: number
  status?: string
  keyword?: string
}

export interface BargainListResult {
  total: number
  page: number
  pageSize: number
  records: BargainActivity[]
}

// ==================== 秒杀活动 ====================

export interface SeckillActivity {
  id: number
  productId: number
  productName: string
  seckillPrice: number
  originalPrice: number
  seckillStock: number
  availableStock: number
  limitPerUser: number
  startTime: string
  endTime: string
  status: 'DRAFT' | 'ACTIVE' | 'ENDED'
}

export interface SeckillOrderResult {
  orderNo: string
  activityId: number
  productId: number
  productName?: string
  seckillPrice: number
  quantity: number
  totalAmount: number
  status: string
  memberName?: string | null
  memberMobile?: string | null
}

export interface SeckillListParams {
  page?: number
  pageSize?: number
  status?: string
  keyword?: string
}

export interface SeckillListResult {
  total: number
  page: number
  pageSize: number
  records: SeckillActivity[]
}

// ==================== 参与记录（管理端） ====================

export interface ParticipationRecord {
  id: number
  activityId: number
  activityName: string
  memberId?: number
  memberName?: string
  memberMobile?: string
  quantity?: number
  currentPrice?: number
  status: string
  statusText?: string
  participationTime: string
}

export interface ParticipationRecordListResult {
  total: number
  page: number
  pageSize: number
  records: ParticipationRecord[]
}

// ==================== API ====================

const communityMarketingApi = {
  // ---- 拼团（管理端真实接口 /api/admin/marketing/group-buys） ----
  async adminListGroupBuys(params?: GroupBuyListParams): Promise<GroupBuyListResult> {
    const res: any = await get('/admin/marketing/group-buys', params)
    const raw = res?.result ?? res ?? {}
    const rows: any[] = raw?.records ?? raw?.list ?? (Array.isArray(raw) ? raw : [])
    return {
      total: Number(raw?.total ?? rows.length),
      page: Number(raw?.page ?? params?.page ?? 1),
      pageSize: Number(raw?.pageSize ?? params?.pageSize ?? 20),
      records: rows.map(mapGroupBuy),
    }
  },

  async adminGetGroupBuy(id: number): Promise<GroupBuyActivity> {
    const res: any = await get(`/admin/marketing/group-buys/${id}`)
    return mapGroupBuy(res?.result ?? res ?? {})
  },

  async createGroupBuyActivity(data: GroupBuyPayload): Promise<GroupBuyActivity> {
    const res: any = await post('/admin/marketing/group-buys', data)
    return mapGroupBuy(res?.result ?? res ?? data)
  },

  async updateGroupBuyActivity(id: number, data: GroupBuyPayload): Promise<GroupBuyActivity> {
    const res: any = await put(`/admin/marketing/group-buys/${id}`, data)
    return mapGroupBuy(res?.result ?? res ?? data)
  },

  async deleteGroupBuyActivity(id: number): Promise<void> {
    await del(`/admin/marketing/group-buys/${id}`)
  },

  async activateGroupBuyActivity(id: number): Promise<void> {
    await post(`/admin/marketing/group-buys/${id}/activate`)
  },

  /** 小程序商城真实投放列表：判断拼团活动是否已在 C 端可见 */
  async miniappActiveGroupBuyIds(): Promise<Set<number>> {
    const res: any = await get('/miniapp/marketing/group-buys/active')
    const raw = res?.result ?? res ?? {}
    const rows: any[] = raw?.records ?? raw?.list ?? (Array.isArray(raw) ? raw : [])
    return new Set(rows.map(r => Number(r?.id ?? 0)).filter(Boolean))
  },

  // ---- 拼团（C 端参与） ----
  async listGroupBuys(params?: GroupBuyListParams): Promise<GroupBuyListResult> {
    const res: any = await get('/marketing/group-buy', params)
    return (res?.result ?? res) as GroupBuyListResult
  },

  async getGroupBuy(id: number): Promise<GroupBuyActivity> {
    const res: any = await get(`/marketing/group-buy/${id}`)
    return (res?.result ?? res) as GroupBuyActivity
  },

  async startGroupBuy(activityId: number, quantity = 1): Promise<GroupBuyTeam> {
    const res: any = await post(`/marketing/group-buy/${activityId}/start`, { quantity })
    return (res?.result ?? res) as GroupBuyTeam
  },

  async joinGroupBuy(teamId: number, quantity = 1): Promise<any> {
    const res: any = await post(`/marketing/group-buy/${teamId}/join`, { quantity })
    return res?.result ?? res
  },

  // ---- 砍价 ----
  async listBargains(params?: BargainListParams): Promise<BargainListResult> {
    const res: any = await get('/marketing/bargain', params)
    return (res?.result ?? res) as BargainListResult
  },

  async getBargain(id: number): Promise<BargainActivity> {
    const res: any = await get(`/marketing/bargain/${id}`)
    return (res?.result ?? res) as BargainActivity
  },

  async startBargain(activityId: number): Promise<BargainRecord> {
    const res: any = await post(`/marketing/bargain/${activityId}/start`, {})
    return (res?.result ?? res) as BargainRecord
  },

  async helpBargain(recordId: number, helperName?: string): Promise<BargainHelpResult> {
    const res: any = await post(`/marketing/bargain/${recordId}/help`, { helperName })
    return (res?.result ?? res) as BargainHelpResult
  },

  // ---- 秒杀 ----
  async listSeckills(params?: SeckillListParams): Promise<SeckillListResult> {
    const res: any = await get('/marketing/seckill', params)
    return (res?.result ?? res) as SeckillListResult
  },

  async getSeckill(id: number): Promise<SeckillActivity> {
    const res: any = await get(`/marketing/seckill/${id}`)
    return (res?.result ?? res) as SeckillActivity
  },

  async buySeckill(activityId: number, quantity = 1): Promise<SeckillOrderResult> {
    const res: any = await post(`/marketing/seckill/${activityId}/buy`, { quantity })
    return (res?.result ?? res) as SeckillOrderResult
  },

  /** 秒杀订单支付确认（POST /api/marketing/seckill/:orderNo/pay） */
  async paySeckillOrder(orderNo: string): Promise<{ orderNo: string; status: string }> {
    const res: any = await post(`/marketing/seckill/${orderNo}/pay`, {})
    return (res?.result ?? res) as { orderNo: string; status: string }
  },

  /** 秒杀订单取消（POST /api/marketing/seckill/:orderNo/cancel，回补库存） */
  async cancelSeckillOrder(orderNo: string, reason?: string): Promise<{ orderNo: string; status: string }> {
    const res: any = await post(`/marketing/seckill/${orderNo}/cancel`, { reason })
    return (res?.result ?? res) as { orderNo: string; status: string }
  },

  // ---- 结束活动（R100-02：POST /api/marketing/*/:id/end） ----
  async endGroupBuy(id: number): Promise<{ id: number; status: string }> {
    const res: any = await post(`/marketing/group-buy/${id}/end`)
    return (res?.result ?? res) as { id: number; status: string }
  },

  async endBargain(id: number): Promise<{ id: number; status: string }> {
    const res: any = await post(`/marketing/bargain/${id}/end`)
    return (res?.result ?? res) as { id: number; status: string }
  },

  async endSeckill(id: number): Promise<{ id: number; status: string }> {
    const res: any = await post(`/marketing/seckill/${id}/end`)
    return (res?.result ?? res) as { id: number; status: string }
  },

  // ---- 参与记录（R100-02：GET /api/marketing/*/:id/records） ----
  async getGroupBuyRecords(activityId: number, params?: { page?: number; pageSize?: number }): Promise<ParticipationRecordListResult> {
    const res: any = await get(`/marketing/group-buy/${activityId}/records`, { page: 1, pageSize: 20, ...params })
    return (res?.result ?? res) as ParticipationRecordListResult
  },

  async getBargainRecords(activityId: number, params?: { page?: number; pageSize?: number }): Promise<ParticipationRecordListResult> {
    const res: any = await get(`/marketing/bargain/${activityId}/records`, { page: 1, pageSize: 20, ...params })
    return (res?.result ?? res) as ParticipationRecordListResult
  },

  async getSeckillRecords(activityId: number, params?: { page?: number; pageSize?: number }): Promise<ParticipationRecordListResult> {
    const res: any = await get(`/marketing/seckill/${activityId}/records`, { page: 1, pageSize: 20, ...params })
    return (res?.result ?? res) as ParticipationRecordListResult
  },
}

function mapGroupBuy(r: any): GroupBuyActivity {
  return {
    id: Number(r?.id ?? 0),
    name: String(r?.name ?? ''),
    productId: Number(r?.productId ?? r?.product_id ?? 0),
    skuId: Number(r?.skuId ?? r?.sku_id ?? 0),
    productName: r?.productName ?? r?.product_name ?? undefined,
    groupPrice: Number(r?.groupPrice ?? r?.group_price ?? 0),
    originalPrice: Number(r?.originalPrice ?? r?.original_price ?? 0),
    minGroupSize: Number(r?.minGroupSize ?? r?.min_group_size ?? 0),
    maxGroupSize: Number(r?.maxGroupSize ?? r?.max_group_size ?? 0),
    timeLimitHours: Number(r?.timeLimitHours ?? r?.time_limit_hours ?? 0),
    totalStock: Number(r?.totalStock ?? r?.total_stock ?? 0),
    soldCount: Number(r?.soldCount ?? r?.sold_count ?? 0),
    status: String(r?.status ?? 'DRAFT') as GroupBuyActivity['status'],
    startTime: String(r?.startTime ?? r?.start_time ?? ''),
    endTime: String(r?.endTime ?? r?.end_time ?? ''),
    createdAt: String(r?.createdAt ?? r?.created_at ?? ''),
    updatedAt: r?.updatedAt ?? r?.updated_at ?? undefined,
  }
}

export { communityMarketingApi }
