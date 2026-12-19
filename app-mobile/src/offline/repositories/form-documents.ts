/**
 * 其余核心表单族本地单据仓库（zx_local_document + zx_local_document_item）
 *
 * 一份 formKey（模板族）对应一种 docType；每张本地单据有临时 clientId
 * 与稳定幂等键（仅 tenantId + action + clientId，与订单内容无关）。
 * 主表与明细在同一 SQLite 事务写入；明细保留原录入单位/数量/因子/主单位/基准数量/单位链快照。
 */
import { LocalDbError, type LocalDatabase } from '../db/types'
import { hashText, stableStringify } from '../../zxform/core/registry'
import { assertTenantId } from '../session-scope'
import {
    getLocalDocument,
    listLocalDocuments,
    saveLocalDocument,
    type LocalDocument,
    type LocalDocumentItemInput,
} from './local-documents'

/** 每个模板族对应的本地单据类型（docType / outbox entityType） */
export const FORMSET_DOC_TYPES = {
    'purchase.create': 'purchase_order',
    'purchase.inbound': 'purchase_inbound',
    'sale.return': 'sale_return',
    'purchase.return': 'purchase_return',
    'finance.receipt': 'finance_receipt',
    'finance.payment': 'finance_payment',
    'inventory.adjust': 'inventory_adjust',
    'party.master': 'party_master',
} as const

export type FormSetDocKey = keyof typeof FORMSET_DOC_TYPES

export function docTypeOfFormSet(formKey: FormSetDocKey): string {
    return FORMSET_DOC_TYPES[formKey]
}

/** 本地临时单号（UUID 形状；非正式单号） */
export function newFormSetClientId(formKey?: string): string {
    const c = (globalThis as any).crypto
    const prefix = formKey ? `${formKey.replace(/\./g, '-')}-` : ''
    if (c && typeof c.randomUUID === 'function') return `${prefix}${String(c.randomUUID())}`
    const rand = Math.floor(Math.random() * 0xffffffff).toString(16).padStart(8, '0')
    return `${prefix}${Date.now().toString(36)}-${rand}-${Math.floor(Math.random() * 0xffffff).toString(16)}`
}

/**
 * 稳定幂等键：仅由 tenantId + action(formKey) + entityType(docType) + clientId 决定，
 * 不含 payload —— 同一 clientId 生命周期内恒定，不随内容变化改键。
 */
export function makeFormSetIdempotencyKey(tenantId: string, formKey: FormSetDocKey, clientId: string): string {
    const material = stableStringify({
        tenantId: assertTenantId(tenantId),
        action: formKey,
        entityType: docTypeOfFormSet(formKey),
        entityId: clientId,
    })
    return `zx-op-${hashText(material)}`
}

export interface FormSetDocumentInput {
    formKey: FormSetDocKey
    clientId?: string
    payload: Record<string, unknown>
    items?: LocalDocumentItemInput[]
    status?: string
}

export interface SaveFormLocalResult {
    clientId: string
    idempotencyKey: string
    document: LocalDocument
}

/**
 * 保存本地单据（新建或按 clientId 更新草稿；主表+明细同一事务）。
 * 已同步单据不可再用同 clientId 编辑重提（如需修改须新建单据）。
 */
export async function saveFormSetLocalDocument(
    db: LocalDatabase,
    tenantId: string,
    input: FormSetDocumentInput,
): Promise<SaveFormLocalResult> {
    const tenant = assertTenantId(tenantId)
    if (!input || !input.formKey || !FORMSET_DOC_TYPES[input.formKey]) {
        throw new LocalDbError('INVALID_TENANT', '未知表单族模板')
    }
    const clientId = input.clientId && String(input.clientId).trim() ? String(input.clientId).trim() : newFormSetClientId(input.formKey)
    const existing = await getLocalDocument(db, tenant, clientId)
    if (existing && existing.status === 'synced') {
        throw new LocalDbError(
            'DOCUMENT_ALREADY_SYNCED',
            `本地单据 ${clientId} 已同步（正式单号 ${existing.billNo || '-'}），不可再编辑重提，请新建单据`,
        )
    }
    const idempotencyKey = makeFormSetIdempotencyKey(tenant, input.formKey, clientId)
    await saveLocalDocument(db, tenant, {
        clientId,
        idempotencyKey,
        docType: docTypeOfFormSet(input.formKey),
        status: input.status || 'draft',
        payload: input.payload,
        items: input.items || [],
    })
    const document = await getLocalDocument(db, tenant, clientId)
    if (!document) throw new LocalDbError('INVALID_TENANT', '本地单据保存后读回失败')
    return { clientId, idempotencyKey, document }
}

export async function getFormSetLocalDocument(
    db: LocalDatabase,
    tenantId: string,
    formKey: FormSetDocKey,
    clientId: string,
): Promise<LocalDocument | null> {
    const doc = await getLocalDocument(db, assertTenantId(tenantId), clientId)
    return doc && doc.docType === docTypeOfFormSet(formKey) ? doc : null
}

export async function listFormSetLocalDocuments(
    db: LocalDatabase,
    tenantId: string,
    formKey: FormSetDocKey,
    options: { status?: string; limit?: number } = {},
): Promise<LocalDocument[]> {
    return listLocalDocuments(db, assertTenantId(tenantId), {
        status: options.status,
        docType: docTypeOfFormSet(formKey),
        limit: options.limit ?? 100,
    })
}
