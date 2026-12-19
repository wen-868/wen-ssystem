/**
 * 其余核心表单族离线同步运行时
 *
 * - 生产调用链：本地保存 → outbox 入队 → flush；
 * - 每个族用既有真实业务 API 提交（采购开单/入库、销售退货、采购退货、
 *   收款、付款、盘点/库存调整、客户/供应商主档）；
 * - 新增族的服务端幂等未由 A2 通用幂等端点覆盖 ⇒ BLOCKED/UNVERIFIED；
 *   客户端稳定幂等键 + outbox 重试仍生效（同键重提交）。
 * - H5 预览（无 SQLite）只走一次真实在线接口，明确标注 preview，不冒充离线。
 */
import { purchaseApi } from '@/api/modules/purchase'
import { saleReturnApi, purchaseReturnApi } from '@/api/modules/returns'
import { receiptApi } from '@/api/modules/receipts'
import { paymentNewApi } from '@/api/modules/finance'
import { stockCheckApi } from '@/api/modules/stock-check'
import { inventoryApi } from '@/api/modules/inventory'
import { customersApi } from '@/api/modules/customers'
import { supplierApi } from '@/api/modules/suppliers'
import type { LocalDatabase } from '../db/types'
import type { LocalDocument } from '../repositories/local-documents'
import type { FormSetDocKey } from '../repositories/form-documents'
import {
    enqueueFormOutbox,
    flushFormOutbox,
    getFormOutboxStatus,
    retryFormOutboxFailures,
    FORMSET_CONFLICT_CODES,
    type FormSetOutboxDeps,
    type FormSetSubmitResult,
    type FormSetSubmitter,
} from './form-outbox'
import type { OutboxFlushReport, OutboxTransportOutcome } from './outbox'

function unwrap(res: any): any {
    return res && typeof res === 'object' && 'result' in res ? res.result : res
}

function firstString(...values: unknown[]): string {
    for (const v of values) {
        if (v !== null && v !== undefined && String(v).trim() !== '') return String(v)
    }
    return ''
}

function firstId(...values: unknown[]): string | undefined {
    for (const v of values) {
        if (v !== null && v !== undefined && String(v).trim() !== '') return String(v)
    }
    return undefined
}

/** 真实在线提交：按表单族映射既有真实 API */
export function createFormSetSubmitter(): FormSetSubmitter {
    return async (formKey: FormSetDocKey, payload: Record<string, unknown>): Promise<FormSetSubmitResult> => {
        const items = Array.isArray(payload.items) ? (payload.items as Array<Record<string, unknown>>) : []
        try {
            if (formKey === 'purchase.create') {
                const res = unwrap(await purchaseApi.createOrder(payload as any))
                const no = firstString(res?.purchaseNo, res?.orderNo, payload.orderNo)
                return { success: true, serverNo: no, serverId: firstId(res?.id, no), data: res }
            }
            if (formKey === 'purchase.inbound') {
                const res = unwrap(await purchaseApi.createInStock(payload as any))
                const no = firstString(res?.inStockNo, res?.stockNo, res?.orderNo)
                return { success: true, serverNo: no, serverId: firstId(res?.id, no), data: res }
            }
            if (formKey === 'sale.return') {
                const res = unwrap(await saleReturnApi.create(payload as any))
                const no = firstString(res?.returnNo, res?.billNo, res?.no)
                return { success: true, serverNo: no, serverId: firstId(res?.id, no), data: res }
            }
            if (formKey === 'purchase.return') {
                const res = unwrap(await purchaseReturnApi.create(payload as any))
                const no = firstString(res?.returnNo, res?.no, res?.billNo)
                return { success: true, serverNo: no, serverId: firstId(res?.id, no), data: res }
            }
            if (formKey === 'finance.receipt') {
                const res = unwrap(await receiptApi.create(payload as any))
                const no = firstString(res?.receiptNo, res?.no, res?.billNo)
                return { success: true, serverNo: no, serverId: firstId(res?.id, no), data: res }
            }
            if (formKey === 'finance.payment') {
                const res = unwrap(await paymentNewApi.create(payload as any))
                const no = firstString(res?.paymentNo, res?.no, res?.billNo)
                return { success: true, serverNo: no, serverId: firstId(res?.id, no), data: res }
            }
            if (formKey === 'inventory.adjust') {
                const mode = String(payload.adjustMode || 'CHECK')
                if (mode === 'CHECK') {
                    const res = unwrap(await stockCheckApi.create({ title: String(payload.title || '盘点单'), remark: String(payload.remark || '') }))
                    const no = firstString(res?.checkNo, res?.no, res?.id)
                    return { success: true, serverNo: no, serverId: firstId(res?.id, no), data: res }
                }
                // 库存调整：逐行调用既有 /store/inventory/adjust（真实 API）
                const results: unknown[] = []
                const reason = String(payload.reason || payload.remark || '库存调整')
                for (const it of items) {
                    const skuId = Number(it.skuId ?? it.sku_id ?? 0)
                    const change = Number(it.change ?? it.inputQty ?? 0)
                    if (!skuId) continue
                    await inventoryApi.adjust(skuId, change, reason, 'OFFLINE')
                    results.push({ skuId, change })
                }
                return { success: true, serverNo: '', serverId: undefined, data: results }
            }
            if (formKey === 'party.master') {
                const customer = String(payload.partyKind || 'customer') === 'customer'
                const res = customer ? unwrap(await customersApi.create(payload as any)) : unwrap(await supplierApi.create(payload as any))
                const no = firstString(res?.name, payload.name)
                return { success: true, serverNo: no, serverId: firstId(res?.id, res?.supplierId, no), data: res }
            }
            return { success: false, errorCode: 'UNKNOWN_FORM', errorMsg: `未知表单族: ${formKey}` }
        } catch (error: any) {
            const code = String(error?.code || error?.statusCode || '')
            const conflict = FORMSET_CONFLICT_CODES.includes(code) || error?.statusCode === 409
            return {
                success: false,
                errorCode: conflict ? code || 'CONFLICT' : firstString(code, 'FORM_SUBMIT_FAILED'),
                errorMsg: String(error?.message || '提交失败'),
            }
        }
    }
}

export interface FormSetSyncDeps {
    submit?: FormSetSubmitter
}

function resolveDeps(deps: FormSetSyncDeps = {}): FormSetOutboxDeps {
    return { submit: deps.submit ?? createFormSetSubmitter() }
}

export async function syncFormOutboxFromServer(
    db: LocalDatabase,
    tenantId: string,
    formKey: FormSetDocKey,
    deps: FormSetSyncDeps = {},
): Promise<{ report: OutboxFlushReport; items: Array<{ idempotencyKey: string; status: string; serverNo: string | null; errorCode: string | null }> }> {
    const resolved = resolveDeps(deps)
    const report = await flushFormOutbox(db, tenantId, formKey, resolved)
    const status = await getFormOutboxStatus(db, tenantId, formKey)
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

export async function enqueueAndFlushForm(
    db: LocalDatabase,
    tenantId: string,
    formKey: FormSetDocKey,
    doc: LocalDocument,
    deps: FormSetSyncDeps = {},
): Promise<{ enqueued: boolean; idempotencyKey: string; outcome: OutboxTransportOutcome | null; report: OutboxFlushReport }> {
    const enq = await enqueueFormOutbox(db, tenantId, formKey, doc)
    const resolved = resolveDeps(deps)
    const report = await flushFormOutbox(db, tenantId, formKey, resolved)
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

export async function retryFormSync(
    db: LocalDatabase,
    tenantId: string,
    formKey: FormSetDocKey,
    deps: FormSetSyncDeps = {},
): Promise<{ reset: number; report: OutboxFlushReport }> {
    return retryFormOutboxFailures(db, tenantId, formKey, resolveDeps(deps))
}

/** H5 预览（无 SQLite）：只走一次真实在线提交，不写本地、不冒充离线 */
export async function submitFormPreview(
    formKey: FormSetDocKey,
    payload: Record<string, unknown>,
    deps: FormSetSyncDeps = {},
): Promise<OutboxTransportOutcome> {
    const resolved = resolveDeps(deps)
    try {
        const result = await resolved.submit(formKey, payload)
        if (result.success) return { ok: true, serverNo: result.serverNo, serverId: result.serverId ?? result.serverNo }
        const code = String(result.errorCode || 'FORM_SUBMIT_FAILED')
        return {
            ok: false,
            kind: FORMSET_CONFLICT_CODES.includes(code) ? 'conflict' : 'server',
            conflictCode: FORMSET_CONFLICT_CODES.includes(code) ? code : undefined,
            message: result.errorMsg || '提交失败',
            serverSnapshot: result,
        }
    } catch (error) {
        return { ok: false, kind: 'network', message: error instanceof Error ? error.message : String(error) }
    }
}
