/**
 * 销售单离线 outbox 同步闭环（A2 `/api/sync/offline-orders`）
 *
 * - 入队：销售单本地保存后把单据写入 zx_outbox（稳定幂等键 = 本地单据 idempotency_key）；
 * - flush：经通用 flushOutbox 串行发送，调用真实 A2 离线订单接口；发送时把 outbox 行
 *   的幂等键注入订单载荷，超时/5xx 重试使用同一幂等键；
 * - 成功：写回正式单号、row_version、服务端快照，更新 zx_id_map（由通用 outbox 完成）；
 * - 409/冲突：保留服务端快照、本地单据标 conflict，可人工处理/重试；
 * - 401/403：保留本地数据不丢失；
 * - 不重复开单、不信任客户端金额（金额由服务端重算，响应以服务端为准）。
 */
import type { LocalDatabase } from '../db/types'
import {
    updateLocalDocumentStatus,
    type LocalDocument,
} from '../repositories/local-documents'
import {
    enqueueOutbox,
    flushOutbox,
    resetOutboxOperation,
    outboxCounts,
    type EnqueueResult,
    type OutboxFlushReport,
    type OutboxTransportOutcome,
} from './outbox'
import { listOutboxRows, updateOutboxRow, type OutboxRow } from '../repositories/outbox-repo'

export const SALE_OUTBOX_ACTION = 'sale.create'
export const SALE_OUTBOX_ENTITY = 'sale_order'

export interface SaleOrderApiResult {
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
    items?: unknown[]
}

export interface SaleOrderSubmitEnvelope {
    totalCount?: number
    successCount?: number
    failureCount?: number
    results?: SaleOrderApiResult[]
}

export type SaleOrderApiCall = (orders: Record<string, unknown>[]) => Promise<SaleOrderSubmitEnvelope>

export interface SaleOutboxDeps {
    submitOfflineOrders: SaleOrderApiCall
}

/** 冲突类错误码（需要人工处理，不自动重试） */
export const SALE_CONFLICT_CODES = [
    'PAYLOAD_MISMATCH',
    'INSUFFICIENT_STOCK',
    'SKU_UNAVAILABLE',
    'CUSTOMER_UNAVAILABLE',
    'PRICE_CHANGED',
    'VERSION_CONFLICT',
    'DUPLICATE_BILL',
    'SYNC_IN_PROGRESS',
]

/**
 * 把本地销售单入队。
 *
 * 幂等键由本地单据提供（makeSaleIdempotencyKey，仅 tenantId+clientId，与内容无关），
 * 同一 clientId 生命周期内恒定：
 *  - 已有 sending/done 行：不改不发（发送中不重复入队；已完成的不重开正式单）；
 *  - 已有 pending/failed/conflict 行且内容变化：同键覆盖 payload 并重置为 pending，
 *    下次 flush 以同键新体提交，由 A2 返回 PAYLOAD_MISMATCH → 本地落 conflict，
 *    绝不删除旧键改发新键规避冲突（门2 R1）。
 */
export async function enqueueSaleOutbox(
    db: LocalDatabase,
    tenantId: string,
    doc: LocalDocument,
): Promise<EnqueueResult> {
    const stableKey = doc.idempotencyKey
    const existing = (await listOutboxRows(db, tenantId)).find(
        (row) =>
            row.action === SALE_OUTBOX_ACTION &&
            row.entityType === SALE_OUTBOX_ENTITY &&
            row.entityId === doc.clientId &&
            row.idempotencyKey === stableKey,
    )
    if (existing && (existing.status === 'sending' || existing.status === 'done')) {
        return { inserted: false, idempotencyKey: existing.idempotencyKey, row: existing }
    }
    const enq = await enqueueOutbox(
        db,
        {
            tenantId,
            action: SALE_OUTBOX_ACTION,
            entityType: SALE_OUTBOX_ENTITY,
            entityId: doc.clientId,
            payload: doc.payload,
        },
        { idempotencyKey: stableKey },
    )
    // 同键已存在（pending/failed/conflict）时覆盖为新内容并重置为 pending：
    // 保持幂等键不变，交由服务端按“同键不同体”判 PAYLOAD_MISMATCH。
    if (!enq.inserted && enq.row.status !== 'sending' && enq.row.status !== 'done') {
        await updateOutboxRow(db, tenantId, stableKey, {
            payload: doc.payload,
            status: 'pending',
            attempts: 0,
            nextRetryAt: null,
            lastError: null,
            errorCode: null,
        })
        const refreshed = (await listOutboxRows(db, tenantId)).find((r) => r.idempotencyKey === stableKey) ?? enq.row
        return { inserted: false, idempotencyKey: stableKey, row: refreshed }
    }
    return enq
}

function classifyError(error: unknown): OutboxTransportOutcome {
    const e = error as { message?: string; code?: string; status?: number }
    const code = String(e?.code || '')
    const msg = String(e?.message || '网络或服务端错误')
    if (SALE_CONFLICT_CODES.includes(code)) {
        return { ok: false, kind: 'conflict', conflictCode: code, message: msg }
    }
    if (code === 'UNAUTHORIZED' || code === 'FORBIDDEN' || e?.status === 401 || e?.status === 403 || /401|403|权限/.test(msg)) {
        return { ok: false, kind: 'auth', message: msg }
    }
    if (e?.status === 409 || /409/.test(msg)) {
        return { ok: false, kind: 'conflict', conflictCode: code || 'CONFLICT', message: msg }
    }
    if (e?.status === 400 || /INVALID_UNIT|INVALID_PAYLOAD|TRACE_CODE_INVALID|IDEMPOTENCY_KEY/.test(msg)) {
        return { ok: false, kind: 'validation', message: msg }
    }
    if (/timeout|超时/i.test(msg)) return { ok: false, kind: 'timeout', message: msg }
    return { ok: false, kind: 'server', message: msg }
}

function pickResult(envelope: SaleOrderSubmitEnvelope, row: OutboxRow): SaleOrderApiResult | undefined {
    const results = Array.isArray(envelope?.results) ? envelope.results : []
    return (
        results.find((r) => r.idempotencyKey && r.idempotencyKey === row.idempotencyKey) ||
        results.find((r) => r.clientId && r.clientId === row.entityId) ||
        results[0]
    )
}

/**
 * 类构造：把 A2 离线订单提交器包装成通用 outbox transport。
 * 发送时把 outbox 行的幂等键注入订单；响应按服务端结果更新本地单据状态。
 */
export function createSaleOrderTransport(
    db: LocalDatabase,
    tenantId: string,
    deps: SaleOutboxDeps,
): (row: OutboxRow) => Promise<OutboxTransportOutcome> {
    return async (row: OutboxRow): Promise<OutboxTransportOutcome> => {
        let envelope: SaleOrderSubmitEnvelope
        try {
            const order = { ...(row.payload as Record<string, unknown>), idempotencyKey: row.idempotencyKey }
            envelope = await deps.submitOfflineOrders([order])
        } catch (error) {
            const outcome = classifyError(error)
            if (outcome.ok === false) {
                const localStatus = outcome.kind === 'conflict' ? 'conflict' : 'failed'
                await updateLocalDocumentStatus(db, tenantId, row.entityId, {
                    status: localStatus,
                    errorCode: outcome.conflictCode || outcome.kind.toUpperCase(),
                })
            }
            return outcome
        }
        const result = pickResult(envelope, row)
        if (result && result.success) {
            await updateLocalDocumentStatus(db, tenantId, row.entityId, {
                status: 'synced',
                billNo: result.billNo,
                rowVersion: typeof (result as any).rowVersion === 'number' ? (result as any).rowVersion : undefined,
                serverSnapshot: result,
                errorCode: null,
            })
            return { ok: true, serverNo: result.billNo, serverId: result.billNo }
        }
        const errorCode = String(result?.errorCode || 'ORDER_CREATE_FAILED')
        const message = String(result?.errorMsg || '离线订单提交失败')
        if (SALE_CONFLICT_CODES.includes(errorCode)) {
            await updateLocalDocumentStatus(db, tenantId, row.entityId, {
                status: 'conflict',
                serverSnapshot: result,
                errorCode,
            })
            return { ok: false, kind: 'conflict', conflictCode: errorCode, message, serverSnapshot: result }
        }
        const kind = /INVALID_|TRACE_CODE|IDEMPOTENCY/.test(errorCode) ? 'validation' : 'server'
        await updateLocalDocumentStatus(db, tenantId, row.entityId, {
            status: 'failed',
            serverSnapshot: result,
            errorCode,
        })
        return { ok: false, kind, message }
    }
}

/** 串行 flush 当前租户销售单 outbox（其他动作行由调用方各自 flush；此处只处理 sale.create） */
export async function flushSaleOutbox(
    db: LocalDatabase,
    tenantId: string,
    deps: SaleOutboxDeps,
): Promise<OutboxFlushReport> {
    const transport = createSaleOrderTransport(db, tenantId, deps)
    return flushOutbox(db, transport, { tenantId, actions: [SALE_OUTBOX_ACTION] })
}

/** 重新入队人工重试：仅当本地单据仍处于 failed/conflict 且 outbox 行可重置 */
export async function retrySaleDocument(
    db: LocalDatabase,
    tenantId: string,
    idempotencyKey: string,
    deps: SaleOutboxDeps,
): Promise<{ ok: boolean; message?: string }> {
    const reset = await resetOutboxOperation(db, tenantId, idempotencyKey)
    if (!reset) return { ok: false, message: '当前状态不可重试' }
    const report = await flushSaleOutbox(db, tenantId, deps)
    return { ok: report.failed === 0, message: report.conflicts > 0 ? '存在冲突，请人工处理' : undefined }
}

/**
 * 人工重试入口：把本租户所有 failed/conflict 的销售单 outbox 行经
 * resetOutboxOperation 重置为 pending，再串行 flush；返回重置数与 flush 报告。
 */
export async function retrySaleOutboxFailures(
    db: LocalDatabase,
    tenantId: string,
    deps: SaleOutboxDeps,
): Promise<{ reset: number; report: OutboxFlushReport }> {
    const rows = await listOutboxRows(db, tenantId)
    let reset = 0
    for (const row of rows) {
        if (row.action !== SALE_OUTBOX_ACTION || row.entityType !== SALE_OUTBOX_ENTITY) continue
        if (row.status !== 'failed' && row.status !== 'conflict') continue
        if (await resetOutboxOperation(db, tenantId, row.idempotencyKey)) reset += 1
    }
    const report = await flushSaleOutbox(db, tenantId, deps)
    return { reset, report }
}

export async function getSaleOutboxStatus(db: LocalDatabase, tenantId: string) {
    // 只统计 sale.create：商品等其他 action 的 outbox 不得混入销售同步状态条（门2 R2）
    const counts = await outboxCounts(db, tenantId, [SALE_OUTBOX_ACTION])
    const rows = (await listOutboxRows(db, tenantId)).filter((row) => row.action === SALE_OUTBOX_ACTION)
    return { ...counts, total: rows.length, items: rows }
}
