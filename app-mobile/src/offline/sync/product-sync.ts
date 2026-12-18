/**
 * 商品增量同步适配：读取 GET /api/sync/products/delta（A2 契约）→ 写入本地 SQLite 商品/单位链/库存快照。
 * 游标：since / until / hasMore 续传，本地游标存 zx_sync_cursor（dataset = products.delta）。
 */
import type { LocalDatabase } from '../db/types'
import { assertTenantId } from '../session-scope'
import { getSyncCursor, setSyncCursor } from '../repositories/sync-repo'
import { applyProductDeltaPage, type ProductDeltaPage } from '../repositories/product-archive'

export const PRODUCT_SYNC_CURSOR_KEY = 'products.delta'
export const PRODUCT_SYNC_DEFAULT_PAGE_SIZE = 100
export const PRODUCT_SYNC_DEFAULT_MAX_PAGES = 200
export const PRODUCT_SYNC_EPOCH = '1970-01-01T00:00:00.000Z'

export interface ProductDeltaFetchParams {
    since: string
    pageSize: number
    storeId?: number
}

export type ProductDeltaFetcher = (params: ProductDeltaFetchParams) => Promise<ProductDeltaPage>

export interface ProductSyncOptions {
    fetchPage: ProductDeltaFetcher
    since?: string
    pageSize?: number
    storeId?: number
    maxPages?: number
}

export interface ProductSyncResult {
    since: string
    cursor: string
    pages: number
    applied: number
    deleted: number
    conflicts: number
    skipped: number
}

export class ProductSyncError extends Error {
    constructor(message: string) {
        super(message)
        this.name = 'ProductSyncError'
    }
}

/**
 * 拉取并应用商品增量（按 until 游标循环到 hasMore=false）。
 * 响应形状非法（changes 不是数组）立即失败并保留原游标。
 */
export async function syncProductArchiveDelta(
    db: LocalDatabase,
    tenantId: string,
    options: ProductSyncOptions,
): Promise<ProductSyncResult> {
    const tenant = assertTenantId(tenantId)
    if (!options || typeof options.fetchPage !== 'function') {
        throw new ProductSyncError('商品增量同步缺少 fetchPage')
    }
    const stored = await getSyncCursor(db, tenant, PRODUCT_SYNC_CURSOR_KEY)
    const sinceStart = options.since ?? stored ?? PRODUCT_SYNC_EPOCH
    const pageSize = Math.max(1, Math.min(500, Math.floor(Number(options.pageSize ?? PRODUCT_SYNC_DEFAULT_PAGE_SIZE))))
    const maxPages = Math.max(1, Math.floor(Number(options.maxPages ?? PRODUCT_SYNC_DEFAULT_MAX_PAGES)))
    let since = sinceStart
    let cursor = sinceStart
    let pages = 0
    let applied = 0
    let deleted = 0
    let conflicts = 0
    let skipped = 0
    for (let i = 0; i < maxPages; i += 1) {
        const request: ProductDeltaFetchParams = { since, pageSize }
        if (options.storeId !== undefined) request.storeId = options.storeId
        const page = await options.fetchPage(request)
        if (!page || !Array.isArray(page.changes)) {
            throw new ProductSyncError('商品增量响应形状非法：缺少 changes 数组')
        }
        const summary = await applyProductDeltaPage(db, tenant, page)
        pages += 1
        applied += summary.applied
        deleted += summary.deleted
        conflicts += summary.conflicts
        skipped += summary.skipped
        const until = typeof page.until === 'string' && page.until ? page.until : since
        cursor = until
        await setSyncCursor(db, tenant, PRODUCT_SYNC_CURSOR_KEY, cursor)
        since = cursor
        if (!page.hasMore) break
    }
    return { since: sinceStart, cursor, pages, applied, deleted, conflicts, skipped }
}
