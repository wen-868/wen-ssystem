import { get, post } from '../request'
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

/** A2 离线销售单提交响应（POST /api/sync/offline-orders） */
export interface OfflineOrderItemResult {
  skuId?: number
  skuName?: string
  boxQty?: number
  bottleQty?: number
  totalBottleQty?: number
  unitPrice?: number
  subtotalAmount?: number
  unit?: string
  priceType?: string
}

export interface OfflineOrderResult {
  draftNo?: string
  clientId?: string
  idempotencyKey?: string
  success: boolean
  replayed?: boolean
  billNo?: string
  storeId?: number
  businessStatus?: string
  collectionStatus?: string
  fulfillmentStatus?: string
  goodsAmount?: number
  receivableAmount?: number
  receivedAmount?: number
  unreceivedAmount?: number
  errorCode?: string
  errorMsg?: string
  items?: OfflineOrderItemResult[]
}

export interface OfflineOrderBatchResponse {
  totalCount?: number
  successCount?: number
  failureCount?: number
  results?: OfflineOrderResult[]
}

/**
 * 提交离线销售单（A2 契约：`POST /api/sync/offline-orders`）。
 * 服务端要求 `sale:create` 权限；以 `orders[].idempotencyKey` 做通用幂等，
 * 服务端重算单位/数量/金额，客户端金额字段仅作兼容。返回逐单结果与结构化错误码。
 */
export function submitOfflineOrders(orders: Record<string, unknown>[]): Promise<OfflineOrderBatchResponse> {
  return post<OfflineOrderBatchResponse>('/sync/offline-orders', { orders })
}

export const syncApi = { getProductsDelta, submitOfflineOrders }
