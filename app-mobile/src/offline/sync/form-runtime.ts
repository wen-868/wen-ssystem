/**
 * 其余核心表单族离线同步运行时
 *
 * - 生产调用链：本地保存 → outbox 入队 → flush；
 * - 每个族用既有真实业务 API 提交（采购开单/入库、销售退货、采购退货、
 *   收款、付款、盘点/库存调整、客户/供应商主档）；
 * - 提交前对门店 / 供应商 / 客户 / 商品明细做硬校验（0/空不得进入正式接口）；
 * - 提交器剔除 storeName / partyKind 等本地路由辅助字段，只发送后端 zod 契约字段；
 * - 新增族的服务端幂等未由 A2 通用幂等端点覆盖 ⇒ BLOCKED/UNVERIFIED；
 *   客户端稳定幂等键 + outbox 重试仍生效（同键重提交）；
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

function num(v: unknown): number {
    const n = Number(v ?? 0)
    return Number.isFinite(n) ? n : 0
}

function invalid(errorCode: string, errorMsg: string): FormSetSubmitResult {
    return { success: false, errorCode, errorMsg }
}

const MOBILE_RE = /^1[3-9]\d{9}$/

/** 剔除本地展示/路由辅助字段（storeName），只发送后端契约字段 */
function stripStoreName(payload: Record<string, unknown>): Record<string, unknown> {
    const body: Record<string, unknown> = { ...payload }
    delete body.storeName
    return body
}

/** 真实在线提交：按表单族映射既有真实 API（契约字段与后端 zod 对齐） */
export function createFormSetSubmitter(): FormSetSubmitter {
    return async (formKey: FormSetDocKey, payload: Record<string, unknown>): Promise<FormSetSubmitResult> => {
        const items = Array.isArray(payload.items) ? (payload.items as Array<Record<string, unknown>>) : []
        try {
            if (formKey === 'purchase.create') {
                if (num(payload.supplierId) <= 0) return invalid('INVALID_SUPPLIER', '请选择供应商')
                if (num(payload.storeId) <= 0) return invalid('INVALID_STORE', '请选择门店（无可用门店时不可提交）')
                if (items.length === 0) return invalid('INVALID_ITEMS', '请至少添加一个商品')
                const body = stripStoreName(payload)
                const res = unwrap(await purchaseApi.createOrder(body as any))
                const no = firstString(res?.purchaseNo, res?.orderNo, res?.no)
                return { success: true, serverNo: no, serverId: firstId(res?.id, res?.orderId, no), data: res }
            }
            if (formKey === 'purchase.inbound') {
                if (num(payload.supplier_id) <= 0) return invalid('INVALID_SUPPLIER', '请选择供应商')
                if (num(payload.store_id) <= 0) return invalid('INVALID_STORE', '请选择门店（无可用门店时不可提交）')
                if (items.length === 0) return invalid('INVALID_ITEMS', '请至少添加一个商品')
                const body = stripStoreName(payload)
                const res = unwrap(await purchaseApi.createInStock(body as any))
                const no = firstString(res?.inStockNo, res?.stockNo, res?.orderNo)
                return { success: true, serverNo: no, serverId: firstId(res?.id, res?.stockId, no), data: res }
            }
            if (formKey === 'sale.return') {
                if (num(payload.storeId) <= 0) return invalid('INVALID_STORE', '请选择门店（无可用门店时不可提交）')
                if (items.length === 0) return invalid('INVALID_ITEMS', '请至少添加一个商品')
                const body = stripStoreName(payload)
                const res = unwrap(await saleReturnApi.create(body as any))
                const no = firstString(res?.returnNo, res?.billNo, res?.no)
                return { success: true, serverNo: no, serverId: firstId(res?.id, no), data: res }
            }
            if (formKey === 'purchase.return') {
                if (num(payload.supplier_id) <= 0) return invalid('INVALID_SUPPLIER', '请选择供应商')
                if (num(payload.store_id) <= 0) return invalid('INVALID_STORE', '请选择门店（无可用门店时不可提交）')
                if (items.length === 0) return invalid('INVALID_ITEMS', '请至少添加一个商品')
                const body = stripStoreName(payload)
                const res = unwrap(await purchaseReturnApi.create(body as any))
                const no = firstString(res?.returnNo, res?.no, res?.billNo)
                return { success: true, serverNo: no, serverId: firstId(res?.id, no), data: res }
            }
            if (formKey === 'finance.receipt') {
                if (num(payload.customerId) <= 0) return invalid('INVALID_CUSTOMER', '请选择收款客户')
                if (num(payload.amount) <= 0) return invalid('INVALID_AMOUNT', '收款金额必须大于 0')
                const res = unwrap(await receiptApi.create(payload as any))
                const no = firstString(res?.receiptNo, res?.no, res?.billNo)
                return { success: true, serverNo: no, serverId: firstId(res?.id, no), data: res }
            }
            if (formKey === 'finance.payment') {
                if (num(payload.supplierId) <= 0) return invalid('INVALID_SUPPLIER', '请选择供应商')
                if (num(payload.amount) <= 0) return invalid('INVALID_AMOUNT', '付款金额必须大于 0')
                const res = unwrap(await paymentNewApi.create(payload as any))
                const no = firstString(res?.paymentNo, res?.no, res?.billNo)
                return { success: true, serverNo: no, serverId: firstId(res?.id, no), data: res }
            }
            if (formKey === 'inventory.adjust') {
                const storeId = num(payload.storeId)
                if (storeId <= 0) return invalid('INVALID_STORE', '请选择门店（无可用门店时不可提交）')
                const mode = String(payload.adjustMode || 'CHECK')
                if (mode !== 'ADJUST') {
                    // CHECK（盘点）：真实接口 POST /admin/stock-checks 只收 { storeId, remark }；
                    // 模板在 CHECK 模式已隐藏明细，标题并入备注持久化（不静默丢弃用户输入）。
                    const title = String(payload.title || '').trim()
                    const remarkRaw = String(payload.remark || '').trim()
                    const remark = [title, remarkRaw].filter(Boolean).join(' · ')
                    const res = unwrap(await stockCheckApi.create({ storeId, remark }))
                    const no = firstString(res?.checkNo, res?.no, res?.id)
                    return { success: true, serverNo: no, serverId: firstId(res?.checkId, res?.id, no), data: res }
                }
                // ADJUST（库存调整）：逐行调用既有 /store/inventory/adjust（真实 API，带所选门店）
                if (items.length === 0) return invalid('INVALID_ITEMS', '请至少添加一个商品')
                const results: unknown[] = []
                const reason = String(payload.reason || payload.title || payload.remark || '库存调整')
                for (const it of items) {
                    const skuId = num(it.skuId ?? it.sku_id)
                    const change = num(it.change ?? it.inputQty)
                    if (!skuId) continue
                    await inventoryApi.adjust(skuId, change, reason, 'OFFLINE', storeId)
                    results.push({ skuId, change })
                }
                if (results.length === 0) return invalid('INVALID_ITEMS', '商品明细缺少有效 SKU')
                return { success: true, serverNo: '', serverId: undefined, data: results }
            }
            if (formKey === 'party.master') {
                // partyKind 仅用于本地路由，绝不发送给后端
                const kindRaw = payload.partyKind
                const body: Record<string, unknown> = { ...payload }
                delete body.partyKind
                if (!String(body.name || '').trim()) return invalid('INVALID_NAME', '请填写名称')
                const isCustomer = String(kindRaw || 'customer') === 'customer'
                if (isCustomer) {
                    if (!MOBILE_RE.test(String(body.mobile || ''))) return invalid('INVALID_MOBILE', '手机号格式不正确')
                    // 客户/会员新增：member-detail.vue 同款真实契约 POST /store/members/manage
                    const res = unwrap(await customersApi.createMemberManage(body as any))
                    const no = firstString(res?.name, body.name)
                    return { success: true, serverNo: no, serverId: firstId(res?.id, res?.memberId, res?.member_id), data: res }
                }
                const res = unwrap(await supplierApi.create(body as any))
                const no = firstString(res?.name, body.name)
                return { success: true, serverNo: no, serverId: firstId(res?.id, res?.supplierId), data: res }
            }
            return invalid('UNKNOWN_FORM', `未知表单族: ${formKey}`)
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
