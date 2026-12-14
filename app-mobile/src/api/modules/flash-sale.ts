import { get, post, put, del } from '../request'

/** 管理端秒杀活动（对齐 /api/admin/marketing/flash-sales） */
export interface FlashSaleActivity {
  id: number
  name: string
  productId: number
  skuId: number
  productName?: string
  flashPrice: number
  originalPrice: number
  totalStock: number
  soldCount: number
  limitPerUser: number
  startTime: string
  endTime: string
  status: 'DRAFT' | 'ACTIVE' | 'PAUSED' | 'ENDED' | 'SOLD_OUT' | string
  createdAt?: string
  updatedAt?: string
}

export interface FlashSalePayload {
  name: string
  productId: number
  skuId: number
  flashPrice: number
  originalPrice: number
  totalStock: number
  limitPerUser: number
  startTime: string
  endTime: string
}

function normalize(raw: any): FlashSaleActivity {
  return {
    id: Number(raw?.id ?? 0),
    name: String(raw?.name ?? '未命名秒杀活动'),
    productId: Number(raw?.productId ?? 0),
    skuId: Number(raw?.skuId ?? 0),
    productName: String(raw?.productName ?? raw?.product?.name ?? ''),
    flashPrice: Number(raw?.flashPrice ?? raw?.price ?? 0),
    originalPrice: Number(raw?.originalPrice ?? 0),
    totalStock: Number(raw?.totalStock ?? raw?.quantity ?? 0),
    soldCount: Number(raw?.soldCount ?? 0),
    limitPerUser: Number(raw?.limitPerUser ?? 1),
    startTime: String(raw?.startTime ?? ''),
    endTime: String(raw?.endTime ?? ''),
    status: String(raw?.status ?? 'DRAFT'),
    createdAt: raw?.createdAt,
    updatedAt: raw?.updatedAt,
  }
}

const flashSaleApi = {
  async list(params?: { page?: number; pageSize?: number; status?: string }): Promise<{ list: FlashSaleActivity[]; total: number }> {
    const res: any = await get('/admin/marketing/flash-sales', params)
    const raw = res?.result ?? res ?? {}
    const rows: any[] = raw?.records ?? raw?.list ?? (Array.isArray(raw) ? raw : [])
    return { list: rows.map(normalize), total: Number(raw?.total ?? rows.length) }
  },

  async detail(id: number): Promise<FlashSaleActivity> {
    const res: any = await get(`/admin/marketing/flash-sales/${id}`)
    return normalize(res?.result ?? res ?? {})
  },

  async create(data: FlashSalePayload): Promise<FlashSaleActivity> {
    const res: any = await post('/admin/marketing/flash-sales', data)
    return normalize(res?.result ?? res ?? {})
  },

  async update(id: number, data: FlashSalePayload): Promise<FlashSaleActivity> {
    const res: any = await put(`/admin/marketing/flash-sales/${id}`, data)
    return normalize(res?.result ?? res ?? {})
  },

  async remove(id: number): Promise<void> {
    await del(`/admin/marketing/flash-sales/${id}`)
  },

  async activate(id: number): Promise<void> {
    await post(`/admin/marketing/flash-sales/${id}/activate`)
  },

  async pause(id: number): Promise<void> {
    await post(`/admin/marketing/flash-sales/${id}/pause`)
  },

  /** 小程序商城真实投放列表：判断活动是否已在 C 端可见 */
  async miniappActiveIds(): Promise<Set<number>> {
    const res: any = await get('/miniapp/marketing/flash-sales/active', { page: 1, pageSize: 100 })
    const raw = res?.result ?? res ?? {}
    const rows: any[] = raw?.records ?? raw?.list ?? (Array.isArray(raw) ? raw : [])
    return new Set(rows.map(r => Number(r?.id ?? 0)).filter(Boolean))
  },
}

export { flashSaleApi }
