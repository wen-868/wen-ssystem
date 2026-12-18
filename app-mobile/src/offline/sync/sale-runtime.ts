/**
 * 销售单离线同步运行时：
 * - 生产调用链经 syncApi.submitOfflineOrders 调 A2 `/api/sync/offline-orders`；
 * - 本地 SQLite 存在时：保存到本地单据 → 入 outbox → flush；
 * - H5 预览（无 SQLite）只走一次真实在线接口，明确标记 preview（不冒充离线）；
 * - 错误向上抛出/落可读状态，由页面暴露重试入口。
 */
import { syncApi } from '@/api/modules/sync'
import type { LocalDatabase } from '../db/types'
import type { LocalDocument } from '../repositories/local-documents'
import {
    enqueueSaleOutbox,
    flushSaleOutbox,
    getSaleOutboxStatus,
    retrySaleOutboxFailures,
    type SaleOrderApiCall,
    type SaleOutboxDeps,
} from './sale-outbox'
import type { OutboxFlushReport, OutboxTransportOutcome } from './outbox'

/** 默认生产 submitter：真实 POST /api/sync/offline-orders（A2 契约） */
export function createSaleOrderSubmitter(): SaleOrderApiCall {
    return (orders) => syncApi.submitOfflineOrders(orders)
}

export interface SaleSyncDeps extends Partial<SaleOutboxDeps> {
    submitOfflineOrders?: SaleOrderApiCall
}

function resolveDeps(deps: SaleSyncDeps = {}): SaleOutboxDeps {
    return { submitOfflineOrders: deps.submitOfflineOrders ?? createSaleOrderSubmitter() }
}

export interface SaleOutboxStatusItem {
    idempotencyKey: string
    status: string
    serverNo: string | null
    errorCode: string | null
}

/**
 * 前台恢复/联网/自动触发：串行 flush 本租户 sale.create outbox，并回读行状态。
 */
export async function syncSaleOutboxFromServer(
    db: LocalDatabase,
    tenantId: string,
    deps: SaleSyncDeps = {},
): Promise<{ report: OutboxFlushReport; items: SaleOutboxStatusItem[] }> {
    const resolved = resolveDeps(deps)
    const report = await flushSaleOutbox(db, tenantId, resolved)
    const status = await getSaleOutboxStatus(db, tenantId)
    return {
        report,
        items: status.items.map((row) => ({
            idempotencyKey: row.idempotencyKey,
            status: row.status,
            serverNo: row.serverNo,
            errorCode: row.errorCode,
        })),
    }
}

/** 本地保存后入队并 flush（同 clientId 旧 pending/failed/conflict 行被新编辑取代） */
export async function enqueueAndFlushSale(
    db: LocalDatabase,
    tenantId: string,
    doc: LocalDocument,
    deps: SaleSyncDeps = {},
): Promise<{
    enqueued: boolean
    idempotencyKey: string
    outcome: OutboxTransportOutcome | null
    report: OutboxFlushReport
}> {
    const enq = await enqueueSaleOutbox(db, tenantId, doc)
    const resolved = resolveDeps(deps)
    const report = await flushSaleOutbox(db, tenantId, resolved)
    const row = report.items.find((it) => it.idempotencyKey === enq.idempotencyKey)
    let outcome: OutboxTransportOutcome | null = null
    if (row) {
        if (row.status === 'done') outcome = { ok: true }
        else if (row.status === 'conflict') outcome = { ok: false, kind: 'conflict' }
        else if (row.status === 'failed') outcome = { ok: false, kind: 'server' }
        else outcome = { ok: false, kind: 'network' }
    }
    return { enqueued: enq.inserted, idempotencyKey: enq.idempotencyKey, outcome, report }
}

/** 人工重试：重置 failed/conflict 的销售单 outbox 行后再 flush（同幂等键重提） */
export async function retrySaleSync(
    db: LocalDatabase,
    tenantId: string,
    deps: SaleSyncDeps = {},
): Promise<{ reset: number; report: OutboxFlushReport }> {
    const resolved = resolveDeps(deps)
    return retrySaleOutboxFailures(db, tenantId, resolved)
}

/**
 * 无 SQLite 的 H5 预览：只走一次真实在线提交（A2 接口），不写本地、不冒充离线。
 * 返回 A2 逐单结果，调用方按 preview 标注。
 */
export async function submitSaleOrderPreview(
    order: Record<string, unknown>,
    deps: SaleSyncDeps = {},
): Promise<OutboxTransportOutcome> {
    const resolved = resolveDeps(deps)
    try {
        const envelope = await resolved.submitOfflineOrders([order])
        const result = envelope?.results?.[0]
        if (result && result.success) {
            return { ok: true, serverNo: result.billNo, serverId: result.billNo }
        }
        const errorCode = String(result?.errorCode || 'ORDER_CREATE_FAILED')
        const conflict = ['PAYLOAD_MISMATCH', 'INSUFFICIENT_STOCK', 'SKU_UNAVAILABLE', 'CUSTOMER_UNAVAILABLE', 'PRICE_CHANGED', 'VERSION_CONFLICT', 'DUPLICATE_BILL', 'SYNC_IN_PROGRESS'].includes(errorCode)
        return {
            ok: false,
            kind: conflict ? 'conflict' : 'server',
            message: result?.errorMsg || '离线订单提交失败',
            conflictCode: conflict ? errorCode : undefined,
            serverSnapshot: result,
        }
    } catch (error) {
        return { ok: false, kind: 'network', message: error instanceof Error ? error.message : String(error) }
    }
}
