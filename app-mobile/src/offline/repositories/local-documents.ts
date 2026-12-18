/**
 * 本地单据仓库：zx_local_document + zx_local_document_item
 * 主表与明细在同一 SQLite 事务内写入；明细保留原录入单位/数量/因子/主单位/基准数量快照。
 */
import { LocalDbError, nowIso, type LocalDatabase } from '../db/types'
import { assertNoLocalSecrets, assertTenantId, assertTenantOwnership } from '../session-scope'

export interface LocalDocumentItemInput {
    lineNo: number
    skuId: number
    inputUnit?: string
    inputQty?: number
    inputFactor?: number
    mainUnit?: string
    mainFactor?: number
    baseQty?: number
    unitPrice?: number
    amount?: number
    isGift?: boolean
    unitsSnapshot?: unknown
    remark?: string
    traceCodes?: string[]
    priceType?: string
    spec?: string
    barcode?: string
}

export interface LocalDocumentInput {
    clientId: string
    idempotencyKey: string
    docType: string
    billNo?: string
    status: string
    rowVersion?: number
    payload: Record<string, unknown>
    items: LocalDocumentItemInput[]
    serverSnapshot?: unknown
    errorCode?: string
}

export interface LocalDocumentItem {
    lineNo: number
    skuId: number
    inputUnit?: string
    inputQty?: number
    inputFactor?: number
    mainUnit?: string
    mainFactor?: number
    baseQty?: number
    unitPrice?: number
    amount?: number
    isGift: boolean
    unitsSnapshot?: unknown
    remark?: string
    traceCodes?: string[]
    priceType?: string
    spec?: string
    barcode?: string
}

export interface LocalDocument extends LocalDocumentInput {
    items: LocalDocumentItem[]
}

interface DocumentRow {
    tenant_id: string
    client_id: string
    idempotency_key: string
    doc_type: string
    bill_no: string | null
    status: string
    row_version: number | string | null
    payload_json: string
    server_snapshot_json: string | null
    error_code: string | null
}

interface ItemRow {
    client_id: string
    line_no: number | string
    sku_id: number | string
    input_unit: string | null
    input_qty: number | string | null
    input_factor: number | string | null
    main_unit: string | null
    main_factor: number | string | null
    base_qty: number | string | null
    unit_price: number | string | null
    amount: number | string | null
    is_gift: number | string
    units_snapshot_json: string | null
    remark: string | null
    trace_codes_json: string | null
    price_type: string | null
    spec: string | null
    barcode: string | null
}

function parseJson<T>(text: string | null, fallback: T): T {
    if (!text) return fallback
    try {
        return JSON.parse(text) as T
    } catch {
        return fallback
    }
}

/**
 * 保存本地单据（主表 + 明细，同一事务）。
 * 同一 clientId 再次保存视为更新（幂等去重）；不同 clientId 使用相同 idempotencyKey 被唯一约束拒绝。
 */
export async function saveLocalDocument(db: LocalDatabase, tenantId: string, doc: LocalDocumentInput): Promise<void> {
    const tenant = assertTenantId(tenantId)
    if (!doc || typeof doc.clientId !== 'string' || doc.clientId.trim() === '') {
        throw new LocalDbError('INVALID_TENANT', '本地单据缺少 clientId')
    }
    if (typeof doc.idempotencyKey !== 'string' || doc.idempotencyKey.trim() === '') {
        throw new LocalDbError('INVALID_TENANT', '本地单据缺少 idempotencyKey')
    }
    assertNoLocalSecrets(doc.payload)
    assertNoLocalSecrets(doc.items)
    const now = nowIso()
    await db.transaction(async (tx) => {
        const existing = await tx.query<{ client_id: string; idempotency_key: string }>(
            'SELECT client_id, idempotency_key FROM zx_local_document WHERE tenant_id = ? AND client_id = ?',
            [tenant, doc.clientId],
        )
        const idem = await tx.query<{ client_id: string }>(
            'SELECT client_id FROM zx_local_document WHERE tenant_id = ? AND idempotency_key = ?',
            [tenant, doc.idempotencyKey],
        )
        if (idem.length > 0 && idem[0].client_id !== doc.clientId) {
            throw new LocalDbError('TENANT_SCOPE_VIOLATION', `idempotencyKey 已被其他本地单据占用: ${doc.idempotencyKey}`)
        }
        if (existing.length > 0) {
            await tx.execute(
                `UPDATE zx_local_document SET idempotency_key = ?, doc_type = ?, bill_no = ?, status = ?, row_version = ?,
                    payload_json = ?, server_snapshot_json = ?, error_code = ?, updated_at = ?
                 WHERE tenant_id = ? AND client_id = ?`,
                [
                    doc.idempotencyKey,
                    doc.docType,
                    doc.billNo ?? null,
                    doc.status,
                    doc.rowVersion ?? null,
                    JSON.stringify(doc.payload ?? {}),
                    doc.serverSnapshot === undefined ? null : JSON.stringify(doc.serverSnapshot),
                    doc.errorCode ?? null,
                    now,
                    tenant,
                    doc.clientId,
                ],
            )
            await tx.execute('DELETE FROM zx_local_document_item WHERE tenant_id = ? AND client_id = ?', [tenant, doc.clientId])
        } else {
            await tx.execute(
                `INSERT INTO zx_local_document
                    (tenant_id, client_id, idempotency_key, doc_type, bill_no, status, row_version, payload_json, server_snapshot_json, error_code, created_at, updated_at)
                 VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
                [
                    tenant,
                    doc.clientId,
                    doc.idempotencyKey,
                    doc.docType,
                    doc.billNo ?? null,
                    doc.status,
                    doc.rowVersion ?? null,
                    JSON.stringify(doc.payload ?? {}),
                    doc.serverSnapshot === undefined ? null : JSON.stringify(doc.serverSnapshot),
                    doc.errorCode ?? null,
                    now,
                    now,
                ],
            )
        }
        for (const item of doc.items || []) {
            await tx.execute(
                `INSERT INTO zx_local_document_item
                    (tenant_id, client_id, line_no, sku_id, input_unit, input_qty, input_factor, main_unit, main_factor, base_qty, unit_price, amount, is_gift, units_snapshot_json, remark, trace_codes_json, price_type, spec, barcode)
                 VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
                [
                    tenant,
                    doc.clientId,
                    item.lineNo,
                    item.skuId,
                    item.inputUnit ?? null,
                    item.inputQty ?? null,
                    item.inputFactor ?? null,
                    item.mainUnit ?? null,
                    item.mainFactor ?? null,
                    item.baseQty ?? null,
                    item.unitPrice ?? null,
                    item.amount ?? null,
                    item.isGift ? 1 : 0,
                    item.unitsSnapshot === undefined ? null : JSON.stringify(item.unitsSnapshot),
                    item.remark ?? null,
                    item.traceCodes === undefined ? null : JSON.stringify(item.traceCodes),
                    item.priceType ?? null,
                    item.spec ?? null,
                    item.barcode ?? null,
                ],
            )
        }
        await tx.execute('UPDATE zx_local_document SET updated_at = ? WHERE tenant_id = ? AND client_id = ?', [now, tenant, doc.clientId])
    })
}

function rowToItem(row: ItemRow): LocalDocumentItem {
    return {
        lineNo: Number(row.line_no),
        skuId: Number(row.sku_id),
        inputUnit: row.input_unit ?? undefined,
        inputQty: row.input_qty === null ? undefined : Number(row.input_qty),
        inputFactor: row.input_factor === null ? undefined : Number(row.input_factor),
        mainUnit: row.main_unit ?? undefined,
        mainFactor: row.main_factor === null ? undefined : Number(row.main_factor),
        baseQty: row.base_qty === null ? undefined : Number(row.base_qty),
        unitPrice: row.unit_price === null ? undefined : Number(row.unit_price),
        amount: row.amount === null ? undefined : Number(row.amount),
        isGift: Number(row.is_gift) === 1,
        unitsSnapshot: row.units_snapshot_json ? parseJson<unknown>(row.units_snapshot_json, undefined) : undefined,
        remark: row.remark ?? undefined,
        traceCodes: row.trace_codes_json ? parseJson<string[]>(row.trace_codes_json, []) : undefined,
        priceType: row.price_type ?? undefined,
        spec: row.spec ?? undefined,
        barcode: row.barcode ?? undefined,
    }
}

export async function getLocalDocument(db: LocalDatabase, tenantId: string, clientId: string): Promise<LocalDocument | null> {
    const tenant = assertTenantId(tenantId)
    const rows = await db.query<DocumentRow>(
        `SELECT tenant_id, client_id, idempotency_key, doc_type, bill_no, status, row_version, payload_json, server_snapshot_json, error_code
         FROM zx_local_document WHERE tenant_id = ? AND client_id = ?`,
        [tenant, clientId],
    )
    if (!rows || rows.length === 0) return null
    assertTenantOwnership(rows[0].tenant_id, tenant)
    const row = rows[0]
    const itemRows = await db.query<ItemRow>(
        `SELECT client_id, line_no, sku_id, input_unit, input_qty, input_factor, main_unit, main_factor, base_qty, unit_price, amount, is_gift, units_snapshot_json, remark, trace_codes_json, price_type, spec, barcode
         FROM zx_local_document_item WHERE tenant_id = ? AND client_id = ? ORDER BY line_no ASC`,
        [tenant, clientId],
    )
    return {
        clientId: row.client_id,
        idempotencyKey: row.idempotency_key,
        docType: row.doc_type,
        billNo: row.bill_no ?? undefined,
        status: row.status,
        rowVersion: row.row_version === null ? undefined : Number(row.row_version),
        payload: parseJson<Record<string, unknown>>(row.payload_json, {}),
        items: (itemRows || []).map(rowToItem),
        serverSnapshot: row.server_snapshot_json ? parseJson<unknown>(row.server_snapshot_json, undefined) : undefined,
        errorCode: row.error_code ?? undefined,
    }
}

export async function listLocalDocuments(
    db: LocalDatabase,
    tenantId: string,
    options: { status?: string; docType?: string; limit?: number } = {},
): Promise<LocalDocument[]> {
    const tenant = assertTenantId(tenantId)
    const clauses = ['tenant_id = ?']
    const params: Array<string | number> = [tenant]
    if (options.status) {
        clauses.push('status = ?')
        params.push(options.status)
    }
    if (options.docType) {
        clauses.push('doc_type = ?')
        params.push(options.docType)
    }
    const limit = Math.max(1, Math.min(1000, Math.floor(Number(options.limit ?? 100))))
    const rows = await db.query<{ client_id: string }>(
        `SELECT client_id FROM zx_local_document WHERE ${clauses.join(' AND ')} ORDER BY updated_at DESC LIMIT ?`,
        [...params, limit],
    )
    const docs: LocalDocument[] = []
    for (const row of rows || []) {
        const doc = await getLocalDocument(db, tenant, row.client_id)
        if (doc) docs.push(doc)
    }
    return docs
}

/** 更新本地单据状态（同步成功/冲突/失败等） */
export async function updateLocalDocumentStatus(
    db: LocalDatabase,
    tenantId: string,
    clientId: string,
    patch: { status?: string; billNo?: string; rowVersion?: number; serverSnapshot?: unknown; errorCode?: string | null },
): Promise<boolean> {
    const tenant = assertTenantId(tenantId)
    const existing = await getLocalDocument(db, tenant, clientId)
    if (!existing) return false
    const now = nowIso()
    await db.execute(
        `UPDATE zx_local_document SET status = ?, bill_no = ?, row_version = ?, server_snapshot_json = ?, error_code = ?, updated_at = ?
         WHERE tenant_id = ? AND client_id = ?`,
        [
            patch.status ?? existing.status,
            patch.billNo ?? existing.billNo ?? null,
            patch.rowVersion ?? existing.rowVersion ?? null,
            patch.serverSnapshot === undefined
                ? existing.serverSnapshot === undefined
                    ? null
                    : JSON.stringify(existing.serverSnapshot)
                : JSON.stringify(patch.serverSnapshot),
            patch.errorCode === undefined ? existing.errorCode ?? null : patch.errorCode,
            now,
            tenant,
            clientId,
        ],
    )
    // 已通过预读确认单据存在；官方 executeSql 无 rowsAffected，返回 true 表示更新已执行
    return true
}
