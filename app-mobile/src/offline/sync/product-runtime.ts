/**
 * 商品增量同步运行时：
 *  - 生产调用链由页面/运行时经 syncApi.getProductsDelta 拉取 A2 增量，再走 syncProductArchiveDelta 落 SQLite；
 *  - H5 预览（无真实 SQLite）只做一次内存预览同步（明确标记 previewOnly，不冒充离线）；
 *  - 所有错误向上抛出，由页面显示可读状态与重试入口，不静默吞掉。
 */
import { syncApi } from '@/api/modules/sync'
import type { LocalDatabase } from '../db/types'
import { productArchiveValuesFromDelta, productLocalId, type ProductDeltaPage } from '../repositories/product-archive'
import {
    PRODUCT_SYNC_EPOCH,
    PRODUCT_SYNC_DEFAULT_MAX_PAGES,
    PRODUCT_SYNC_DEFAULT_PAGE_SIZE,
    syncProductArchiveDelta,
    type ProductDeltaFetcher,
    type ProductDeltaFetchParams,
    type ProductSyncResult,
} from './product-sync'

/** 默认生产 fetcher：真实 GET /api/sync/products/delta（A2 契约） */
export function createProductsDeltaFetcher(): ProductDeltaFetcher {
    return (params: ProductDeltaFetchParams) =>
        syncApi.getProductsDelta({
            since: params.since,
            pageSize: params.pageSize,
            storeId: params.storeId,
        })
}

export interface RuntimeProductSyncOptions {
    since?: string
    pageSize?: number
    storeId?: number
    maxPages?: number
    fetchPage?: ProductDeltaFetcher
}

/** 页面运行时入口：拉取增量 → 写 SQLite 商品/单位链/库存快照 → 持久化游标 */
export async function syncProductsFromServer(
    db: LocalDatabase,
    tenantId: string,
    options: RuntimeProductSyncOptions = {},
): Promise<ProductSyncResult> {
    return syncProductArchiveDelta(db, tenantId, {
        fetchPage: options.fetchPage ?? createProductsDeltaFetcher(),
        since: options.since,
        pageSize: options.pageSize ?? PRODUCT_SYNC_DEFAULT_PAGE_SIZE,
        storeId: options.storeId,
        maxPages: options.maxPages ?? PRODUCT_SYNC_DEFAULT_MAX_PAGES,
    })
}

export interface PreviewProductRecord {
    localId: string
    formKey: 'product.archive'
    values: Record<string, unknown>
}

/**
 * 无 SQLite 时的只读预览：同样调用真实 A2 增量接口并套用同一归一函数，
 * 但不持久化游标/记录。调用方必须按 previewOnly 标注，不得作为离线通过依据。
 */
export async function fetchProductArchivePreview(
    options: { fetchPage?: ProductDeltaFetcher; pageSize?: number; maxPages?: number; storeId?: number } = {},
): Promise<PreviewProductRecord[]> {
    const fetchPage = options.fetchPage ?? createProductsDeltaFetcher()
    const pageSize = Math.max(1, Math.min(500, Math.floor(Number(options.pageSize ?? PRODUCT_SYNC_DEFAULT_PAGE_SIZE))))
    const maxPages = Math.max(1, Math.floor(Number(options.maxPages ?? PRODUCT_SYNC_DEFAULT_MAX_PAGES)))
    const records = new Map<string, PreviewProductRecord>()
    let since = PRODUCT_SYNC_EPOCH
    for (let i = 0; i < maxPages; i += 1) {
        const params: ProductDeltaFetchParams = { since, pageSize }
        if (options.storeId !== undefined) params.storeId = options.storeId
        const page: ProductDeltaPage = await fetchPage(params)
        if (!page || !Array.isArray(page.changes)) {
            throw new Error('商品增量响应形状非法：缺少 changes 数组')
        }
        for (const change of page.changes) {
            const skuId = Number(change?.skuId)
            const spuId = Number(change?.spuId ?? change?.data?.spuId ?? 0)
            if (!Number.isInteger(skuId) || skuId <= 0) continue
            const localId = productLocalId(skuId)
            if (change.action === 'DELETE') {
                records.delete(localId)
                continue
            }
            const data = { ...(change.data ?? {}), skuId, spuId: Number(change.data?.spuId ?? spuId) }
            records.set(localId, {
                localId,
                formKey: 'product.archive',
                values: productArchiveValuesFromDelta(data, {
                    inventoryScope: page.inventoryScope,
                    storeId: page.storeId,
                }),
            })
        }
        const until = typeof page.until === 'string' && page.until ? page.until : since
        if (until === since && page.hasMore) {
            throw new Error('商品增量游标未前进（until 与 since 相同且 hasMore=true）')
        }
        since = until
        if (!page.hasMore) break
    }
    return [...records.values()]
}
