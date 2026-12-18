/**
 * 销售单本地离线仓库：zx_local_document + zx_local_document_item（doc_type = 'sale_order'）
 *
 * - 主表与明细在同一 SQLite 事务内写入（委托 local-documents）；
 * - 保存临时 client_id（非正式单号）与稳定 idempotency_key（同单据恒定）；
 * - 明细保留原录入单位/数量/因子/主单位/基准数量/单位链快照/追溯码/价格类型；
 * - 本地草稿、列表查询、详情读回、重启恢复（SQLite 持久化）；
 * - 租户隔离：全部查询带 tenant_id，跨租户不可读。
 */
import { LocalDbError, nowIso, type LocalDatabase } from '../db/types'
import { hashText, stableStringify } from '../../zxform/core/registry'
import { assertTenantId } from '../session-scope'
import {
    getLocalDocument,
    listLocalDocuments,
    saveLocalDocument,
    type LocalDocument,
    type LocalDocumentItemInput,
} from './local-documents'

export const SALE_DOC_TYPE = 'sale_order'

export interface SaleDocumentItemInput {
    lineNo?: number
    skuId: number
    skuName?: string
    inputUnit: string
    inputQty: number
    inputFactor: number
    mainUnit: string
    mainFactor: number
    baseQty: number
    unitPrice: number
    amount: number
    isGift?: boolean
    unitsSnapshot?: unknown
    remark?: string
    traceCodes?: string[]
    priceType?: string
    spec?: string
    barcode?: string
    boxQty?: number
    bottleQty?: number
}

export interface SaleDocumentInput {
    clientId?: string
    customerId?: number | null
    customerName?: string
    customerMobile?: string
    storeId?: number | null
    storeName?: string
    saleType?: string
    remark?: string
    discountAmount?: number
    roundingAmount?: number
    inventoryCheck?: boolean
    dueDate?: string
    items: SaleDocumentItemInput[]
    status?: string
}

/** 本地临时单号（UUID 形状；非正式单号） */
export function newSaleClientId(): string {
    const c = (globalThis as any).crypto
    if (c && typeof c.randomUUID === 'function') return String(c.randomUUID())
    const rand = Math.floor(Math.random() * 0xffffffff).toString(16).padStart(8, '0')
    return `sale-${Date.now().toString(36)}-${rand}-${Math.floor(Math.random() * 0xffffff).toString(16)}`
}

/**
 * 稳定幂等键：仅由 租户 + 动作 + 本地单据 clientId 决定，与订单内容无关。
 * 目的：同一 clientId 生命周期内键恒定——服务端已建单但响应丢失时，
 * 客户端编辑后再重试仍用同键；内容变化将由 A2 返回 PAYLOAD_MISMATCH 落为
 * 可见 conflict，绝不删旧键改发新键造成重复开单（门2 R1）。
 * 若业务上确需「编辑后作为新单」，必须显式新建 clientId/本地单据。
 */
export function makeSaleIdempotencyKey(tenantId: string, clientId: string, _orderPayload?: Record<string, unknown>): string {
    const material = stableStringify({
        tenantId: assertTenantId(tenantId),
        action: 'sale.create',
        entityType: SALE_DOC_TYPE,
        entityId: clientId,
    })
    return `zx-op-${hashText(material)}`
}

/** 组装 A2 离线订单契约载荷（不含 idempotencyKey；发送时由 outbox 行注入） */
export function buildSaleOrderPayload(doc: SaleDocumentInput, clientId: string): Record<string, unknown> {
    const items = (doc.items || []).map((item) => ({
        skuId: Number(item.skuId),
        unit: item.inputUnit,
        boxQty: Number(item.boxQty ?? 0),
        bottleQty: Number(item.bottleQty ?? item.inputQty ?? 0),
        quantity: Number(item.inputQty ?? 0),
        unitPrice: Number(item.unitPrice ?? 0),
        priceType: item.priceType || 'RETAIL',
        spec: item.spec || '',
        barcode: item.barcode || '',
        remark: item.remark || '',
        traceCodes: Array.isArray(item.traceCodes) ? item.traceCodes : [],
        // 以下仅作本地快照随请求携带，服务端不作为落账权威
        inputUnit: item.inputUnit,
        inputQty: Number(item.inputQty ?? 0),
        inputFactor: Number(item.inputFactor ?? 1),
        mainUnit: item.mainUnit,
        mainFactor: Number(item.mainFactor ?? 1),
        baseQty: Number(item.baseQty ?? 0),
        amount: Number(item.amount ?? 0),
        isGift: Boolean(item.isGift),
    }))
    return {
        clientId,
        customerId: doc.customerId ?? null,
        customerName: doc.customerName || '',
        customerMobile: doc.customerMobile || '',
        storeId: doc.storeId ?? null,
        storeName: doc.storeName || '',
        saleType: doc.saleType || 'CASH',
        dueDate: doc.dueDate || '',
        remark: doc.remark || '',
        discountAmount: Number(doc.discountAmount ?? 0),
        roundingAmount: Number(doc.roundingAmount ?? 0),
        inventoryCheck: doc.inventoryCheck !== false,
        items,
    }
}

export interface SaveSaleLocalResult {
    clientId: string
    idempotencyKey: string
    document: LocalDocument
}

/**
 * 保存销售单到本地 SQLite（新建或按 clientId 更新草稿；主表+明细同一事务）。
 * 同一 clientId 再次保存幂等键恒定（仅由 tenantId+clientId 决定，与内容是否变化无关）；
 * 内容变化后同键重提由 A2 判 PAYLOAD_MISMATCH，须显式新建 clientId 才算新单。
 */
export async function saveSaleLocalDocument(
    db: LocalDatabase,
    tenantId: string,
    input: SaleDocumentInput,
): Promise<SaveSaleLocalResult> {
    const tenant = assertTenantId(tenantId)
    if (!input || !Array.isArray(input.items)) {
        throw new LocalDbError('INVALID_TENANT', '销售单缺少明细')
    }
    const clientId = input.clientId && String(input.clientId).trim() ? String(input.clientId).trim() : newSaleClientId()
    // 已同步的本地单据不可再用同一 clientId 重开一张正式单（如需修改须新建单据）
    const existing = await getLocalDocument(db, tenant, clientId)
    if (existing && existing.status === 'synced') {
        throw new LocalDbError('DOCUMENT_ALREADY_SYNCED', `本地单据 ${clientId} 已同步（正式单号 ${existing.billNo || '-'}），不可再编辑重提，请新建单据`)
    }
    const orderPayload = buildSaleOrderPayload(input, clientId)
    const idempotencyKey = makeSaleIdempotencyKey(tenant, clientId, orderPayload)
    const items: LocalDocumentItemInput[] = input.items.map((item, index) => ({
        lineNo: Number(item.lineNo ?? index + 1),
        skuId: Number(item.skuId),
        inputUnit: item.inputUnit,
        inputQty: Number(item.inputQty),
        inputFactor: Number(item.inputFactor),
        mainUnit: item.mainUnit,
        mainFactor: Number(item.mainFactor),
        baseQty: Number(item.baseQty),
        unitPrice: Number(item.unitPrice),
        amount: Number(item.amount),
        isGift: Boolean(item.isGift),
        unitsSnapshot: item.unitsSnapshot,
        remark: item.remark,
        traceCodes: item.traceCodes,
        priceType: item.priceType,
        spec: item.spec,
        barcode: item.barcode,
    }))
    await saveLocalDocument(db, tenant, {
        clientId,
        idempotencyKey,
        docType: SALE_DOC_TYPE,
        status: input.status || 'draft',
        payload: orderPayload,
        items,
    })
    const document = await getLocalDocument(db, tenant, clientId)
    if (!document) throw new LocalDbError('INVALID_TENANT', '销售单本地保存后读回失败')
    return { clientId, idempotencyKey, document }
}

export async function getSaleLocalDocument(db: LocalDatabase, tenantId: string, clientId: string): Promise<LocalDocument | null> {
    const doc = await getLocalDocument(db, assertTenantId(tenantId), clientId)
    return doc && doc.docType === SALE_DOC_TYPE ? doc : null
}

export async function listSaleLocalDocuments(
    db: LocalDatabase,
    tenantId: string,
    options: { status?: string; limit?: number } = {},
): Promise<LocalDocument[]> {
    return listLocalDocuments(db, assertTenantId(tenantId), {
        status: options.status,
        docType: SALE_DOC_TYPE,
        limit: options.limit ?? 100,
    })
}
