import { get } from '../request'
import type { ProductDeltaPage } from '@/offline/repositories/product-archive'

/** 增量商品（GET /api/sync/products/delta；A2 契约：since 游标 / until / hasMore / changes） */
export interface ProductsDeltaQuery {
  since?: string
  pageSize?: number
  storeId?: number
}

export function getProductsDelta(params: ProductsDeltaQuery = {}): Promise<ProductDeltaPage> {
  const query: Record<string, unknown> = {}
  if (params.since) query.since = params.since
  if (params.pageSize) query.pageSize = Math.max(1, Math.min(500, Number(params.pageSize) || 100))
  if (params.storeId !== undefined) query.storeId = Number(params.storeId)
  return get<ProductDeltaPage>('/sync/products/delta', query)
}

export const syncApi = { getProductsDelta }
