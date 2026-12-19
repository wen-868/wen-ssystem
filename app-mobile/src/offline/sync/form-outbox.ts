/**
 * 通用业务表单族离线 outbox 同步闭环（purchase.create / purchase.inbound /
 * sale.return / purchase.return / finance.receipt / finance.payment /
 * inventory.adjust / party.master）
 *
 * - 入队：本地保存后写入 zx_outbox（稳定幂等键 = 本地单据 idempotency_key）；
 * - 同 clientId 生命周期内键恒定：sending/done 不改不发；pending/failed/conflict
 *   同键覆盖 payload 重置 pending，绝不删旧键改发新键；
 * - flush：经通用 flushOutbox 串行发送，发送时把 outbox 行键注入载荷；
 * - 成功：写回正式单号/服务端快照，本地单据 synced；冲突：conflict + zx_conflict；
 * - 401/403：保留本地数据；网络/超时：同键重试，达上限标 failed；
 * - 人工重试经 resetOutboxOperation 重置 failed/conflict 后同键重提。
 */
import type { LocalDatabase } from '../db/types'
import { updateLocalDocumentStatus, type LocalDocument } from '../repositories/local-documents'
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
import { docTypeOfFormSet, type FormSetDocKey } from '../repositories/form-documents'

/** 冲突类错误码（需人工处置，不自动重试） */
export const FORMSET_CONFLICT_CODES = [
    'PAYLOAD_MISMATCH',
    'INSUFFICIENT_STOCK',
    'SKU_UNAVAILABLE',
    'CUSTOMER_UNAVAILABLE',
    'PRICE_CHANGED',
    'VERSION_CONFLICT',
    'DUPLICATE_BILL',
    'SYNC_IN_PROGRESS',
    'CONFLICT',
    'DATA_CONFLICT',
    'STOCK_CONFLICT',
]

export interface FormSetSubmitResult {
    success: boolean
    serverNo?: string
    serverId?: string
    replayed?: boolean
    errorCode?: string
    errorMsg?: string
    data?: unknown
}

export type FormSetSubmitter = (
    formKey: FormSetDocKey,
    payload: Record<string, unknown>,
) => Promise<FormSetSubmitResult>

export interface FormSetOutboxDeps {
    submit: FormSetSubmitter
}

/** 把本地单据入队（稳定键；同键覆盖 pending/failed/conflict 的 payload；sending/done 受保护） */
export async function enqueueFormOutbox(
    db: LocalDatabase,
    tenantId: string,
    formKey: FormSetDocKey,
    doc: LocalDocument,
): Promise<EnqueueResult> {
    const stableKey = doc.idempotencyKey
    const entityType = docTypeOfFormSet(formKey)
    const existing = (await listOutboxRows(db, tenantId)).find(
        (row) => row.action === formKey && row.entityType === entityType && row.entityId === doc.clientId && row.idempotencyKey === stableKey,
    )
    if (existing && (existing.status === 'sending' || existing.status === 'done')) {
        return { inserted: false, idempotencyKey: existing.idempotencyKey, row: existing }
    }
    const enq = await enqueueOutbox(
        db,
        { tenantId, action: formKey, entityType, entityId: doc.clientId, payload: doc.payload },
        { idempotencyKey: stableKey },
    )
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
    if (FORMSET_CONFLICT_CODES.includes(code)) return { ok: false, kind: 'conflict', conflictCode: code, message: msg }
    if (code === 'UNAUTHORIZED' || code === 'FORBIDDEN' || e?.status === 401 || e?.status === 403 || /401|403|权限/.test(msg)) {
        return { ok: false, kind: 'auth', message: msg }
    }
    if (e?.status === 409 || /409/.test(msg)) return { ok: false, kind: 'conflict', conflictCode: code || 'CONFLICT', message: msg }
    if (e?.status === 400 || /INVALID_|IDEMPOTENCY_KEY/.test(msg)) return { ok: false, kind: 'validation', message: msg }
    if (/timeout|超时/i.test(msg)) return { ok: false, kind: 'timeout', message: msg }
    return { ok: false, kind: 'server', message: msg }
}

export function createFormSetTransport(
    db: LocalDatabase,
    tenantId: string,
    formKey: FormSetDocKey,
    deps: FormSetOutboxDeps,
): (row: OutboxRow) => Promise<OutboxTransportOutcome> {
    return async (row: OutboxRow): Promise<OutboxTransportOutcome> => {
        let result: FormSetSubmitResult
        try {
            const payload = { ...(row.payload as Record<string, unknown>), idempotencyKey: row.idempotencyKey }
            result = await deps.submit(formKey, payload)
        } catch (error) {
            const outcome = classifyError(error)
            if (outcome.ok === false) {
                await updateLocalDocumentStatus(db, tenantId, row.entityId, {
                    status: outcome.kind === 'conflict' ? 'conflict' : 'failed',
                    errorCode: outcome.conflictCode || outcome.kind.toUpperCase(),
                })
            }
            return outcome
        }
        if (result && result.success) {
            await updateLocalDocumentStatus(db, tenantId, row.entityId, {
                status: 'synced',
                billNo: result.serverNo,
                serverSnapshot: result.data ?? result,
                errorCode: null,
            })
            return { ok: true, serverNo: result.serverNo, serverId: result.serverId ?? result.serverNo }
        }
        const errorCode = String(result?.errorCode || 'FORM_SUBMIT_FAILED')
        const message = String(result?.errorMsg || '单据提交失败')
        if (FORMSET_CONFLICT_CODES.includes(errorCode)) {
            await updateLocalDocumentStatus(db, tenantId, row.entityId, {
                status: 'conflict',
                serverSnapshot: result,
                errorCode,
            })
            return { ok: false, kind: 'conflict', conflictCode: errorCode, message, serverSnapshot: result }
        }
        const kind = /INVALID_/.test(errorCode) ? 'validation' : 'server'
        await updateLocalDocumentStatus(db, tenantId, row.entityId, {
            status: 'failed',
            serverSnapshot: result,
            errorCode,
        })
        return { ok: false, kind, message }
    }
}

export async function flushFormOutbox(
    db: LocalDatabase,
    tenantId: string,
    formKey: FormSetDocKey,
    deps: FormSetOutboxDeps,
): Promise<OutboxFlushReport> {
    const transport = createFormSetTransport(db, tenantId, formKey, deps)
    return flushOutbox(db, transport, { tenantId, actions: [formKey] })
}

export async function retryFormOutboxFailures(
    db: LocalDatabase,
    tenantId: string,
    formKey: FormSetDocKey,
    deps: FormSetOutboxDeps,
): Promise<{ reset: number; report: OutboxFlushReport }> {
    const rows = await listOutboxRows(db, tenantId)
    let reset = 0
    for (const row of rows) {
        if (row.action !== formKey || row.entityType !== docTypeOfFormSet(formKey)) continue
        if (row.status !== 'failed' && row.status !== 'conflict') continue
        if (await resetOutboxOperation(db, tenantId, row.idempotencyKey)) reset += 1
    }
    const report = await flushFormOutbox(db, tenantId, formKey, deps)
    return { reset, report }
}

export async function getFormOutboxStatus(db: LocalDatabase, tenantId: string, formKey: FormSetDocKey) {
    const counts = await outboxCounts(db, tenantId, [formKey])
    const rows = (await listOutboxRows(db, tenantId)).filter(
        (row) => row.action === formKey && row.entityType === docTypeOfFormSet(formKey),
    )
    return { ...counts, total: rows.length, items: rows }
}
