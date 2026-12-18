/**
 * 商品档案离线仓库（product.archive 一份模板 + N 条 SQLite 记录）
 *
 * - 增量同步（GET /api/sync/products/delta 契约）写入商品/单位链/库存快照 + 通用记录表；
 * - 离线查询/详情读取/本地编辑/精确条码查找/冲突提示；
 * - 所有读写按 tenant_id 隔离；本地编辑不静默覆盖服务端更新（冲突落 zx_conflict 并置记录 conflict）。
 */
import { LocalDbError, nowIso, type LocalDatabase } from '../db/types'
import { assertNoLocalSecrets, assertTenantId, assertTenantOwnership } from '../session-scope'
import { deleteFormRecord, getFormRecord, listFormRecords, saveFormRecord } from './form-records'
import { recordConflict } from './sync-repo'
import type { FormRecord, FormUnitInput } from '../../zxform/core/types'
import { FormModel } from '../../zxform/core/model'
import {
    PRODUCT_ARCHIVE_DEFINITION,
    PRODUCT_ARCHIVE_FORM_KEY,
    PRODUCT_ARCHIVE_FORM_VERSION,
} from '../../zxform/templates/product-archive'

export interface ProductDeltaUnit {
    id?: number
    unitName?: string
    name?: string
    ratio?: number
    baseFactor?: number
    isBase?: boolean
    isMain?: boolean
    barcode?: string | null
    retailPrice?: number | null
    wholesalePrice?: number | null
    storePrice?: number | null
    miniappPrice?: number | null
    sortNo?: number
    status?: number
}

export interface ProductDeltaInventory {
    storeId?: number
    stockType?: string
    physicalQty?: number
    lockedQty?: number
    availableQty?: number
    updatedAt?: string
}

/** 与 backend getProductDelta（A2 契约）对齐的商品增量字段 */
export interface ProductDeltaData {
    skuId: number
    spuId: number
    skuCode?: string
    barcode?: string | null
    boxBarcode?: string | null
    skuName?: string
    spuCode?: string | null
    volume?: string | null
    packaging?: string | null
    baseUnit?: string
    boxUnit?: string
    boxRatio?: number
    temperature?: string
    traceEnabled?: number
    status?: number
    spuStatus?: string | null
    spuEnabled?: number | null
    spuName?: string
    categoryId?: number
    categoryName?: string | null
    brandId?: number | null
    brandName?: string | null
    origin?: string | null
    specs?: string | null
    alcoholContent?: string | null
    mainImage?: string | null
    retailPrice?: number
    wholesalePrice?: number | null
    costPrice?: number
    miniappPrice?: number | null
    storePrice?: number | null
    availableQty?: number
    warningThreshold?: number
    updatedAt?: string
    /** SPU 主单位（权威字段，可为任意单位；缺省时明确标记降级来源） */
    spuUnit?: string | null
    /** A2 契约：完整单位链（unitName/ratio/baseFactor/isBase/barcode/价格档/排序/状态） */
    units?: ProductDeltaUnit[]
    /** A2 契约：库存快照（每门店一条；storeId 过滤时为该门店） */
    inventory?: ProductDeltaInventory[]
}

export interface ProductDeltaChange {
    action: string
    skuId: number
    spuId: number
    data?: ProductDeltaData
}

export interface ProductDeltaPage {
    since?: string
    until?: string
    hasMore?: boolean
    changes: ProductDeltaChange[]
    inventoryScope?: string
    storeId?: number | null
}

export interface ProductArchiveSyncMeta {
    action?: string
    serverUpdatedAt?: string
    localUpdatedAt?: string
    localDirty?: boolean
    conflict?: { code: string; message: string; serverUpdatedAt?: string } | null
    storeId?: number | null
    inventoryScope?: string | null
}

export interface ProductArchiveRecord extends FormRecord {
    values: Record<string, unknown> & { _sync?: ProductArchiveSyncMeta }
}

export interface ProductArchivePatch {
    values: Record<string, unknown>
    /** 本地编辑基于的服务端更新时间；与库中不一致即冲突（不静默覆盖） */
    expectedServerUpdatedAt?: string
}

export interface ProductArchiveEditResult {
    ok: boolean
    code?: 'PRODUCT_CHANGED' | 'VALIDATION' | 'NOT_FOUND'
    message?: string
    errors?: Record<string, string[]>
    record?: ProductArchiveRecord
}

export interface ProductDeltaApplySummary {
    changes: number
    applied: number
    deleted: number
    conflicts: number
    skipped: number
    cursor: string | null
}

export function productLocalId(skuId: number | string): string {
    return `product-${String(skuId)}`
}

function numOrNull(value: unknown): number | null {
    if (value === null || value === undefined || value === '') return null
    const n = Number(value)
    return Number.isFinite(n) ? n : null
}

function strOrNull(value: unknown): string | null {
    if (value === null || value === undefined) return null
    const s = String(value)
    return s === '' ? null : s
}

/** 把 A2 增量字段归一成 product.archive 记录值（含完整动态单位链与价格档） */
export function productArchiveValuesFromDelta(data: ProductDeltaData, page: Pick<ProductDeltaPage, 'inventoryScope' | 'storeId'> = {}): Record<string, unknown> {
    const baseUnit = strOrNull(data.baseUnit) || ''
    const boxUnit = strOrNull(data.boxUnit) || ''
    const boxRatio = Number(data.boxRatio ?? 1) || 1
    let units: Array<FormUnitInput & { barcode?: string | null; priceTiers?: Record<string, number | null>; id?: number }>
    let mainUnitSource: 'spuUnit' | 'baseUnit-fallback' | 'legacy-unit-fallback'
    if (Array.isArray(data.units) && data.units.length > 0) {
        units = data.units.map((unit) => {
            const name = String(unit.unitName ?? unit.name ?? '').trim()
            return {
                name,
                baseFactor: Number(unit.ratio ?? unit.baseFactor ?? 1) || 1,
                isBase: Boolean(unit.isBase),
                isMain: false,
                barcode: unit.barcode ?? null,
                priceTiers: {
                    retail: numOrNull(unit.retailPrice),
                    wholesale: numOrNull(unit.wholesalePrice),
                    miniapp: numOrNull(unit.miniappPrice),
                    store: numOrNull(unit.storePrice),
                },
                sortNo: unit.sortNo,
                status: unit.status,
                id: unit.id,
            } as never
        })
        const declaredMain = strOrNull(data.spuUnit)
        if (declaredMain && units.some((unit) => unit.name === declaredMain)) {
            mainUnitSource = 'spuUnit'
        } else {
            mainUnitSource = 'baseUnit-fallback'
        }
    } else {
        units = []
        if (baseUnit) units.push({ name: baseUnit, baseFactor: 1, isBase: true, isMain: !boxUnit })
        if (boxUnit && boxRatio > 1) units.push({ name: boxUnit, baseFactor: boxRatio, isBase: false, isMain: false })
        mainUnitSource = 'legacy-unit-fallback'
    }
    if (units.length > 0 && !units.some((unit) => unit.isBase)) units[0].isBase = true
    // 主单位只认商品/SKU 的真实主单位配置（spuUnit），缺失时才明确降级到 baseUnit；
    // 绝不按单位数组位置/大小推断主单位。
    const declaredMain = strOrNull(data.spuUnit)
    const mainUnit =
        (declaredMain && units.some((unit) => unit.name === declaredMain) ? declaredMain : '') ||
        (baseUnit && units.some((unit) => unit.name === baseUnit) ? baseUnit : '') ||
        units[0]?.name ||
        ''
    for (const unit of units) unit.isMain = unit.name === mainUnit
    const boxUnitRecord = units.find((unit) => unit.name === boxUnit)
    const boxBarcode = strOrNull(data.boxBarcode) || strOrNull(boxUnitRecord?.barcode) || ''
    const skuStatus = Number(data.status ?? 1)
    const spuStatus = strOrNull(data.spuStatus) || (skuStatus === 0 ? 'OFF_SALE' : 'ON_SALE')
    const spuEnabled =
        data.spuEnabled === undefined || data.spuEnabled === null
            ? spuStatus === 'ON_SALE'
            : Number(data.spuEnabled) !== 0
    const inventory = inventoryRowsOf(data, page)
    const availableQty =
        data.availableQty !== undefined && data.availableQty !== null
            ? Number(data.availableQty)
            : inventory.reduce((sum, inv) => sum + Number(inv.availableQty ?? 0), 0)
    return {
        spuId: Number(data.spuId ?? 0),
        skuId: Number(data.skuId ?? 0),
        spuCode: strOrNull(data.spuCode) || '',
        spuName: String(data.spuName ?? ''),
        skuName: String(data.skuName ?? ''),
        skuCode: String(data.skuCode ?? ''),
        categoryId: Number(data.categoryId ?? 0),
        categoryName: strOrNull(data.categoryName) || '',
        brandId: numOrNull(data.brandId),
        brandName: strOrNull(data.brandName) || '',
        origin: strOrNull(data.origin) || '',
        specs: strOrNull(data.specs) || '',
        alcoholContent: strOrNull(data.alcoholContent) || '',
        mainImage: strOrNull(data.mainImage) || '',
        status: spuStatus,
        skuStatus,
        spuStatus,
        enabled: spuEnabled,
        shelfLifeOn: true,
        batchOn: false,
        isNew: false,
        isRecommend: false,
        saleChannels: [],
        marketingTags: [],
        traceEnabled: Number(data.traceEnabled ?? 0) === 1,
        createdAt: '',
        updatedAt: String(data.updatedAt ?? ''),
        barcode: strOrNull(data.barcode) || '',
        boxBarcode,
        baseUnit,
        boxUnit,
        boxRatio,
        volume: strOrNull(data.volume) || '',
        packaging: strOrNull(data.packaging) || '',
        temperature: String(data.temperature ?? 'NORMAL'),
        retailPrice: Number(data.retailPrice ?? 0),
        wholesalePrice: Number(data.wholesalePrice ?? 0),
        costPrice: Number(data.costPrice ?? 0),
        miniappPrice: Number(data.miniappPrice ?? 0),
        storePrice: Number(data.storePrice ?? 0),
        availableQty,
        warningThreshold: Number(data.warningThreshold ?? 0),
        units,
        mainUnit,
        mainUnitSource,
        priceTiers: {
            retail: numOrNull(data.retailPrice),
            wholesale: numOrNull(data.wholesalePrice),
            cost: numOrNull(data.costPrice),
            miniapp: numOrNull(data.miniappPrice),
            store: numOrNull(data.storePrice),
        },
        inventoryScope: page.inventoryScope ?? null,
        inventory,
    }
}

function inventoryRowsOf(data: ProductDeltaData, page: Pick<ProductDeltaPage, 'inventoryScope' | 'storeId'>): ProductDeltaInventory[] {
    if (Array.isArray(data.inventory)) return data.inventory
    return [
        {
            storeId: page.storeId ?? 0,
            stockType: 'OFFLINE_FALLBACK',
            physicalQty: Number(data.availableQty ?? 0),
            lockedQty: 0,
            availableQty: Number(data.availableQty ?? 0),
            updatedAt: data.updatedAt,
        },
    ]
}

async function writeNormalizedProduct(
    tx: LocalDatabase,
    tenantId: string,
    values: Record<string, unknown>,
    data: ProductDeltaData,
    page: Pick<ProductDeltaPage, 'inventoryScope' | 'storeId'>,
): Promise<void> {
    const now = nowIso()
    const skuId = Number(values.skuId)
    const spuId = Number(values.spuId)
    if (!Number.isInteger(skuId) || skuId <= 0) throw new LocalDbError('INVALID_TENANT', '商品 SKU 主键非法')
    await tx.execute(
        `INSERT INTO zx_product_spu (tenant_id, spu_id, name, category, brand, origin, spec, status, updated_at, main_image, specs, alcohol_content)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(tenant_id, spu_id) DO UPDATE SET
            name = excluded.name, category = excluded.category, brand = excluded.brand, origin = excluded.origin, spec = excluded.spec,
            status = excluded.status, updated_at = excluded.updated_at, main_image = excluded.main_image, specs = excluded.specs,
            alcohol_content = excluded.alcohol_content`,
        [
            tenantId,
            spuId,
            String(values.spuName ?? ''),
            String(values.categoryName ?? ''),
            String(values.brandName ?? ''),
            String(values.origin ?? ''),
            String(values.specs ?? ''),
            String(values.spuStatus ?? values.status ?? 'ON_SALE') === 'ON_SALE' ? 1 : 0,
            String(values.updatedAt ?? now),
            String(values.mainImage ?? ''),
            String(values.specs ?? ''),
            String(values.alcoholContent ?? ''),
        ],
    )
    await tx.execute(
        `INSERT INTO zx_product_sku
            (tenant_id, sku_id, spu_id, sku_name, barcode, box_barcode, price, status, updated_at, sku_code, volume, packaging,
             base_unit, box_unit, box_ratio, temperature, trace_enabled, price_tiers_json, warning_threshold, main_unit)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(tenant_id, sku_id) DO UPDATE SET
            spu_id = excluded.spu_id, sku_name = excluded.sku_name, barcode = excluded.barcode, box_barcode = excluded.box_barcode,
            price = excluded.price, status = excluded.status, updated_at = excluded.updated_at, sku_code = excluded.sku_code,
            volume = excluded.volume, packaging = excluded.packaging, base_unit = excluded.base_unit, box_unit = excluded.box_unit,
            box_ratio = excluded.box_ratio, temperature = excluded.temperature, trace_enabled = excluded.trace_enabled,
            price_tiers_json = excluded.price_tiers_json, warning_threshold = excluded.warning_threshold,
            main_unit = excluded.main_unit`,
        [
            tenantId,
            skuId,
            spuId,
            String(values.skuName ?? ''),
            strOrNull(values.barcode),
            strOrNull(values.boxBarcode),
            Number(values.retailPrice ?? 0),
            Number(values.skuStatus ?? (values.status === 'ON_SALE' || Number(values.status) === 1 ? 1 : 0)),
            String(values.updatedAt ?? now),
            String(values.skuCode ?? ''),
            String(values.volume ?? ''),
            String(values.packaging ?? ''),
            String(values.baseUnit ?? ''),
            String(values.boxUnit ?? ''),
            Number(values.boxRatio ?? 1),
            String(values.temperature ?? 'NORMAL'),
            values.traceEnabled ? 1 : 0,
            JSON.stringify(values.priceTiers ?? null),
            Number(values.warningThreshold ?? 0),
            String(values.mainUnit ?? ''),
        ],
    )
    await tx.execute('DELETE FROM zx_product_sku_unit WHERE tenant_id = ? AND sku_id = ?', [tenantId, skuId])
    const units = Array.isArray(values.units) ? (values.units as Array<Record<string, unknown>>) : []
    for (const [index, unit] of units.entries()) {
        await tx.execute(
            `INSERT INTO zx_product_sku_unit
                (tenant_id, sku_id, unit_name, base_factor, is_base, is_main, unit_barcode, price, price_tiers_json, sort_no, status)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
            [
                tenantId,
                skuId,
                String(unit.name ?? ''),
                Number(unit.baseFactor ?? 1) || 1,
                unit.isBase ? 1 : 0,
                unit.isMain ? 1 : 0,
                strOrNull(unit.barcode),
                numOrNull((unit.priceTiers as Record<string, unknown> | undefined)?.retail),
                JSON.stringify(unit.priceTiers ?? null),
                unit.sortNo === undefined ? index : Number(unit.sortNo),
                unit.status === undefined ? 1 : Number(unit.status),
            ],
        )
    }
    for (const inv of inventoryRowsOf(data, page)) {
        await tx.execute(
            `INSERT INTO zx_inventory_snapshot (tenant_id, store_id, sku_id, stock_type, physical_qty, locked_qty, available_qty, updated_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?)
             ON CONFLICT(tenant_id, store_id, sku_id, stock_type) DO UPDATE SET
                physical_qty = excluded.physical_qty, locked_qty = excluded.locked_qty,
                available_qty = excluded.available_qty, updated_at = excluded.updated_at`,
            [
                tenantId,
                Number(inv.storeId ?? 0),
                skuId,
                String(inv.stockType ?? 'OFFLINE'),
                Number(inv.physicalQty ?? inv.availableQty ?? 0),
                Number(inv.lockedQty ?? 0),
                Number(inv.availableQty ?? 0),
                String(inv.updatedAt ?? values.updatedAt ?? now),
            ],
        )
    }
}

async function deleteNormalizedProduct(tx: LocalDatabase, tenantId: string, skuId: number, spuId: number, keepSpuId?: number): Promise<void> {
    await tx.execute('DELETE FROM zx_product_sku_unit WHERE tenant_id = ? AND sku_id = ?', [tenantId, skuId])
    await tx.execute('DELETE FROM zx_inventory_snapshot WHERE tenant_id = ? AND sku_id = ?', [tenantId, skuId])
    await tx.execute('DELETE FROM zx_product_sku WHERE tenant_id = ? AND sku_id = ?', [tenantId, skuId])
    const remaining = await tx.query<{ cnt: number | string }>(
        'SELECT COUNT(*) AS cnt FROM zx_product_sku WHERE tenant_id = ? AND spu_id = ?',
        [tenantId, keepSpuId ?? spuId],
    )
    if (Number(remaining[0]?.cnt ?? 0) === 0) {
        await tx.execute('DELETE FROM zx_product_spu WHERE tenant_id = ? AND spu_id = ?', [tenantId, keepSpuId ?? spuId])
    }
}

function toArchiveRecord(record: FormRecord | null): ProductArchiveRecord | null {
    return record ? (record as ProductArchiveRecord) : null
}

/**
 * 应用一页商品增量：
 *  - INSERT/UPDATE/STATUS_CHANGE：写入归一化表 + product.archive 记录（status=synced）；
 *  - DELETE：清理归一化表与记录；
 *  - 本地已编辑且服务端更新时间变化：不覆盖本地值，落 zx_conflict 并把记录置 conflict。
 */
export async function applyProductDeltaPage(
    db: LocalDatabase,
    tenantId: string,
    page: ProductDeltaPage,
): Promise<ProductDeltaApplySummary> {
    const tenant = assertTenantId(tenantId)
    const changes = Array.isArray(page?.changes) ? page.changes : []
    const summary: ProductDeltaApplySummary = {
        changes: changes.length,
        applied: 0,
        deleted: 0,
        conflicts: 0,
        skipped: 0,
        cursor: page?.until ?? null,
    }
    for (const change of changes) {
        const skuId = Number(change?.skuId)
        const spuId = Number(change?.spuId ?? change?.data?.skuId ?? 0)
        if (!Number.isInteger(skuId) || skuId <= 0) {
            summary.skipped += 1
            continue
        }
        const localId = productLocalId(skuId)
        if (change.action === 'DELETE') {
            await db.transaction(async (tx) => {
                await deleteNormalizedProduct(tx, tenant, skuId, spuId, spuId)
            })
            await deleteFormRecord(db, tenant, PRODUCT_ARCHIVE_FORM_KEY, localId)
            summary.deleted += 1
            continue
        }
        const data: ProductDeltaData = { ...(change.data ?? { skuId, spuId }), skuId, spuId: Number(change.data?.spuId ?? spuId) }
        const serverUpdatedAt = String(data.updatedAt ?? page.until ?? '')
        const existing = toArchiveRecord(await getFormRecord(db, tenant, PRODUCT_ARCHIVE_FORM_KEY, localId))
        if (existing) {
            assertTenantOwnership(existing.tenantId, tenant)
            const meta = existing.values?._sync ?? {}
            if (meta.localDirty && meta.serverUpdatedAt !== serverUpdatedAt) {
                const message = `商品 ${skuId} 本地已编辑且服务端已更新（本地基线 ${meta.serverUpdatedAt ?? '-'}，服务端 ${serverUpdatedAt || '-'}）`
                await recordConflict(db, tenant, {
                    idempotencyKey: `product:${skuId}:${serverUpdatedAt}`,
                    conflictCode: 'PRODUCT_CHANGED',
                    message,
                    serverVersion: serverUpdatedAt,
                    serverSnapshot: data,
                })
                const conflictValues = {
                    ...existing.values,
                    _sync: { ...meta, conflict: { code: 'PRODUCT_CHANGED', message, serverUpdatedAt } },
                }
                await saveFormRecord(db, { ...existing, status: 'conflict', values: conflictValues })
                summary.conflicts += 1
                continue
            }
        }
        const values = productArchiveValuesFromDelta(data, page)
        values._sync = {
            action: change.action,
            serverUpdatedAt,
            localUpdatedAt: nowIso(),
            localDirty: false,
            conflict: null,
            storeId: page.storeId ?? null,
            inventoryScope: page.inventoryScope ?? null,
        } satisfies ProductArchiveSyncMeta
        assertNoLocalSecrets(values)
        await db.transaction(async (tx) => {
            await writeNormalizedProduct(tx, tenant, values, data, page)
            await saveFormRecord(tx, {
                localId,
                tenantId: tenant,
                formKey: PRODUCT_ARCHIVE_FORM_KEY,
                templateVersion: PRODUCT_ARCHIVE_FORM_VERSION,
                values,
                status: 'synced',
                updatedAt: nowIso(),
            })
        })
        summary.applied += 1
    }
    return summary
}

/** 读取单条商品档案记录 */
export async function getProductArchiveRecord(db: LocalDatabase, tenantId: string, localId: string): Promise<ProductArchiveRecord | null> {
    const tenant = assertTenantId(tenantId)
    const record = await getFormRecord(db, tenant, PRODUCT_ARCHIVE_FORM_KEY, localId)
    return record ? toArchiveRecord(record) : null
}

export interface ProductArchiveListOptions {
    keyword?: string
    categoryId?: number
    limit?: number
    offset?: number
}

function matchesKeyword(record: ProductArchiveRecord, keyword: string): boolean {
    const q = keyword.trim().toLowerCase()
    if (!q) return true
    const v = record.values || {}
    return (
        String(v.spuName ?? '').toLowerCase().includes(q) ||
        String(v.skuName ?? '').toLowerCase().includes(q) ||
        String(v.barcode ?? '').toLowerCase().includes(q) ||
        String(v.brandName ?? '').toLowerCase().includes(q)
    )
}

/** 离线商品列表（一份模板 N 条记录；按更新时间倒序分页） */
export async function listProductArchiveRecords(
    db: LocalDatabase,
    tenantId: string,
    options: ProductArchiveListOptions = {},
): Promise<ProductArchiveRecord[]> {
    const tenant = assertTenantId(tenantId)
    const limit = Math.max(1, Math.min(10000, Math.floor(Number(options.limit ?? 50))))
    const offset = Math.max(0, Math.floor(Number(options.offset ?? 0)))
    const keyword = String(options.keyword ?? '').trim()
    const categoryId = options.categoryId === undefined ? undefined : Number(options.categoryId)
    const raw = await listFormRecords(db, tenant, PRODUCT_ARCHIVE_FORM_KEY, {
        limit: keyword || (categoryId !== undefined && categoryId !== 0) ? 10000 : limit,
        offset: keyword || (categoryId !== undefined && categoryId !== 0) ? 0 : offset,
    })
    let records = raw
        .map((row) => toArchiveRecord(row))
        .filter((row): row is ProductArchiveRecord => row !== null)
    if (keyword) records = records.filter((record) => matchesKeyword(record, keyword))
    if (categoryId !== undefined && categoryId !== 0) {
        records = records.filter((record) => Number(record.values?.categoryId ?? -1) === categoryId)
    }
    if (keyword || (categoryId !== undefined && categoryId !== 0)) records = records.slice(offset, offset + limit)
    return records
}

export async function countProductArchiveRecords(db: LocalDatabase, tenantId: string): Promise<number> {
    const tenant = assertTenantId(tenantId)
    const rows = await db.query<{ cnt: number | string }>(
        'SELECT COUNT(*) AS cnt FROM zx_form_record WHERE tenant_id = ? AND form_key = ?',
        [tenant, PRODUCT_ARCHIVE_FORM_KEY],
    )
    return Number(rows[0]?.cnt ?? 0)
}

/**
 * 条码精确查找（只认 sku.barcode / sku.box_barcode / 单位链 unit_barcode 的精确相等；
 * 不做 LIKE 模糊匹配、不做名称/SKU 编码兜底）。
 */
export async function findProductArchiveByBarcode(
    db: LocalDatabase,
    tenantId: string,
    rawBarcode: string,
): Promise<ProductArchiveRecord | null> {
    const tenant = assertTenantId(tenantId)
    const barcode = String(rawBarcode ?? '').trim()
    if (!barcode) return null
    const skuRows = await db.query<{ sku_id: number | string; tenant_id: string }>(
        'SELECT tenant_id, sku_id FROM zx_product_sku WHERE tenant_id = ? AND (barcode = ? OR box_barcode = ?) LIMIT 1',
        [tenant, barcode, barcode],
    )
    let skuId: number | null = null
    if (skuRows && skuRows.length > 0) {
        assertTenantOwnership(skuRows[0].tenant_id, tenant)
        skuId = Number(skuRows[0].sku_id)
    } else {
        const unitRows = await db.query<{ sku_id: number | string; tenant_id: string }>(
            'SELECT s.tenant_id AS tenant_id, s.sku_id AS sku_id FROM zx_product_sku_unit s WHERE s.tenant_id = ? AND s.unit_barcode = ? LIMIT 1',
            [tenant, barcode],
        )
        if (unitRows && unitRows.length > 0) {
            assertTenantOwnership(unitRows[0].tenant_id, tenant)
            skuId = Number(unitRows[0].sku_id)
        }
    }
    if (skuId === null || !Number.isFinite(skuId)) return null
    const record = await getFormRecord(db, tenant, PRODUCT_ARCHIVE_FORM_KEY, productLocalId(skuId))
    if (!record) return null
    assertTenantOwnership(record.tenantId, tenant)
    return toArchiveRecord(record)
}

/**
 * 本地编辑保存：
 *  - 若 expectedServerUpdatedAt 与记录中 serverUpdatedAt 不一致 → 冲突（落 zx_conflict + 记录 conflict，不覆盖）；
 *  - 通过 product.archive 模板 FormModel 校验（必填/价格非负）；
 *  - 保存记录（localDirty=true, status=draft）并更新归一化表的可编辑字段。
 */
export async function saveProductArchiveLocalEdit(
    db: LocalDatabase,
    tenantId: string,
    localId: string,
    patch: ProductArchivePatch,
): Promise<ProductArchiveEditResult> {
    const tenant = assertTenantId(tenantId)
    const existing = toArchiveRecord(await getFormRecord(db, tenant, PRODUCT_ARCHIVE_FORM_KEY, localId))
    if (!existing) return { ok: false, code: 'NOT_FOUND', message: '本地商品档案不存在' }
    const meta = existing.values?._sync ?? {}
    if (patch.expectedServerUpdatedAt !== undefined && meta.serverUpdatedAt !== patch.expectedServerUpdatedAt) {
        const message = `商品 ${existing.values.skuId} 已被服务端更新（本地基线 ${patch.expectedServerUpdatedAt || '-'}，服务端 ${meta.serverUpdatedAt || '-'}），请先同步`
        await recordConflict(db, tenant, {
            idempotencyKey: `product:${String(existing.values.skuId)}:local-edit:${nowIso()}`,
            conflictCode: 'PRODUCT_CHANGED',
            message,
            serverVersion: meta.serverUpdatedAt ?? '',
        })
        await saveFormRecord(db, {
            ...existing,
            status: 'conflict',
            values: { ...existing.values, _sync: { ...meta, conflict: { code: 'PRODUCT_CHANGED', message, serverUpdatedAt: meta.serverUpdatedAt } } },
        })
        return { ok: false, code: 'PRODUCT_CHANGED', message, record: existing }
    }
    const nextValues: Record<string, unknown> = { ...existing.values, ...(patch.values || {}) }
    nextValues.spuId = existing.values.spuId
    nextValues.skuId = existing.values.skuId
    assertNoLocalSecrets(nextValues)
    const model = new FormModel({ definition: PRODUCT_ARCHIVE_DEFINITION, values: nextValues })
    const validation = model.validate()
    if (!validation.valid) {
        return { ok: false, code: 'VALIDATION', message: '商品档案校验未通过', errors: validation.errors }
    }
    nextValues._sync = {
        ...meta,
        localDirty: true,
        localUpdatedAt: nowIso(),
        conflict: null,
    }
    const saved: ProductArchiveRecord = {
        ...existing,
        values: nextValues,
        status: 'draft',
        updatedAt: nowIso(),
    }
    const deltaForNormalized: ProductDeltaData = {
        skuId: Number(nextValues.skuId),
        spuId: Number(nextValues.spuId),
        skuName: String(nextValues.skuName ?? ''),
        skuCode: String(nextValues.skuCode ?? ''),
        spuName: String(nextValues.spuName ?? ''),
        categoryId: Number(nextValues.categoryId ?? 0),
        categoryName: String(nextValues.categoryName ?? ''),
        brandName: String(nextValues.brandName ?? ''),
        origin: String(nextValues.origin ?? ''),
        specs: String(nextValues.specs ?? ''),
        alcoholContent: String(nextValues.alcoholContent ?? ''),
        mainImage: String(nextValues.mainImage ?? ''),
        status: Number(nextValues.skuStatus ?? (nextValues.status === 'ON_SALE' || Number(nextValues.status) === 1 ? 1 : 0)),
        traceEnabled: nextValues.traceEnabled ? 1 : 0,
        updatedAt: String(nextValues.updatedAt ?? ''),
        barcode: strOrNull(nextValues.barcode),
        baseUnit: String(nextValues.baseUnit ?? ''),
        boxUnit: String(nextValues.boxUnit ?? ''),
        boxRatio: Number(nextValues.boxRatio ?? 1),
        volume: String(nextValues.volume ?? ''),
        packaging: String(nextValues.packaging ?? ''),
        temperature: String(nextValues.temperature ?? 'NORMAL'),
        retailPrice: Number(nextValues.retailPrice ?? 0),
        wholesalePrice: Number(nextValues.wholesalePrice ?? 0),
        costPrice: Number(nextValues.costPrice ?? 0),
        miniappPrice: Number(nextValues.miniappPrice ?? 0),
        storePrice: Number(nextValues.storePrice ?? 0),
        availableQty: Number(nextValues.availableQty ?? 0),
        warningThreshold: Number(nextValues.warningThreshold ?? 0),
        units: Array.isArray(nextValues.units) ? (nextValues.units as ProductDeltaUnit[]) : [],
        inventory: Array.isArray(existing.values.inventory)
            ? (existing.values.inventory as ProductDeltaInventory[])
            : [],
    }
    await db.transaction(async (tx) => {
        await writeNormalizedProduct(tx, tenant, nextValues, deltaForNormalized, { storeId: meta.storeId ?? null, inventoryScope: meta.inventoryScope ?? undefined })
        await saveFormRecord(tx, saved)
    })
    return { ok: true, record: saved }
}

/**
 * 供详情页缓存服务端商品详情（archiveValuesFromDetail 产出的完整 A2 形状），
 * 走同一 product.archive 记录结构；已有本地脏编辑时绝不覆盖。
 */
export async function cacheProductArchiveValues(
    db: LocalDatabase,
    tenantId: string,
    values: Record<string, unknown>,
): Promise<void> {
    const tenant = assertTenantId(tenantId)
    const skuId = Number(values.skuId)
    if (!Number.isInteger(skuId) || skuId <= 0) return
    const localId = productLocalId(skuId)
    const existing = await getFormRecord(db, tenant, PRODUCT_ARCHIVE_FORM_KEY, localId)
    if (existing && (existing.values?._sync as ProductArchiveSyncMeta | undefined)?.localDirty) {
        return
    }
    const normalized = { ...values }
    if (!normalized._sync) {
        normalized._sync = {
            action: 'DETAIL_CACHE',
            serverUpdatedAt: String(values.updatedAt ?? ''),
            localUpdatedAt: nowIso(),
            localDirty: false,
            conflict: null,
            storeId: null,
            inventoryScope: null,
        } satisfies ProductArchiveSyncMeta
    }
    const delta: ProductDeltaData = {
        skuId,
        spuId: Number(values.spuId ?? 0),
        spuName: String(values.spuName ?? values.name ?? ''),
        skuName: String(values.skuName ?? values.name ?? ''),
        skuCode: String(values.skuCode ?? ''),
        categoryId: Number(values.categoryId ?? 0),
        categoryName: String(values.categoryName ?? ''),
        brandName: String(values.brandName ?? ''),
        origin: String(values.origin ?? ''),
        specs: String(values.specs ?? ''),
        mainImage: String(values.mainImage ?? values.image ?? ''),
        status: Number(values.skuStatus ?? (values.status === 'ON_SALE' || Number(values.status) === 1 ? 1 : 0)),
        traceEnabled: values.traceEnabled ? 1 : 0,
        updatedAt: String(values.updatedAt ?? ''),
        barcode: strOrNull(values.barcode),
        baseUnit: String(values.baseUnit ?? ''),
        boxUnit: String(values.boxUnit ?? ''),
        boxRatio: Number(values.boxRatio ?? 1),
        retailPrice: Number(values.retailPrice ?? values.price ?? 0),
        wholesalePrice: Number(values.wholesalePrice ?? 0),
        costPrice: Number(values.costPrice ?? 0),
        miniappPrice: Number(values.miniappPrice ?? 0),
        storePrice: Number(values.storePrice ?? 0),
        availableQty: Number(values.availableQty ?? values.stock ?? 0),
        warningThreshold: Number(values.warningThreshold ?? 0),
        units: Array.isArray(values.units) ? (values.units as ProductDeltaUnit[]) : [],
        inventory: Array.isArray(values.inventory) ? (values.inventory as ProductDeltaInventory[]) : [],
    }
    await db.transaction(async (tx) => {
        await writeNormalizedProduct(tx, tenant, normalized, delta, {
            storeId: (values._sync as ProductArchiveSyncMeta | undefined)?.storeId ?? null,
            inventoryScope: (values._sync as ProductArchiveSyncMeta | undefined)?.inventoryScope ?? 'ALL_STORES',
        })
        await saveFormRecord(tx, {
            localId,
            tenantId: tenant,
            formKey: PRODUCT_ARCHIVE_FORM_KEY,
            templateVersion: PRODUCT_ARCHIVE_FORM_VERSION,
            values: normalized,
            status: existing && (existing.values?._sync as ProductArchiveSyncMeta | undefined)?.localDirty ? 'draft' : 'synced',
            serverNo: existing?.serverNo,
            rowVersion: existing?.rowVersion,
            updatedAt: nowIso(),
        })
    })
}

/**
 * 服务端确认同步成功后更新本地记录：清除 localDirty/conflict、写回服务端更新时间。
 * 只有真实上游成功（outbox done）才调用，不在本地编辑时伪造成已同步。
 */
export async function markProductArchiveSynced(
    db: LocalDatabase,
    tenantId: string,
    localId: string,
    serverUpdatedAt: string,
): Promise<ProductArchiveRecord | null> {
    const tenant = assertTenantId(tenantId)
    const existing = toArchiveRecord(await getFormRecord(db, tenant, PRODUCT_ARCHIVE_FORM_KEY, localId))
    if (!existing) return null
    const meta = existing.values?._sync ?? {}
    const nextValues: Record<string, unknown> = {
        ...existing.values,
        updatedAt: serverUpdatedAt || existing.values.updatedAt || '',
        _sync: {
            ...meta,
            localDirty: false,
            conflict: null,
            serverUpdatedAt: serverUpdatedAt || meta.serverUpdatedAt || '',
            localUpdatedAt: nowIso(),
        } satisfies ProductArchiveSyncMeta,
    }
    const saved: ProductArchiveRecord = {
        ...existing,
        status: 'synced',
        serverNo: serverUpdatedAt || existing.serverNo,
        values: nextValues,
        updatedAt: nowIso(),
    }
    await saveFormRecord(db, saved)
    return saved
}

/** 读取某 SKU 本地库存合计（门店聚合） */
export async function getProductArchiveAvailableQty(db: LocalDatabase, tenantId: string, skuId: number): Promise<number> {
    const tenant = assertTenantId(tenantId)
    const rows = await db.query<{ total: number | string | null }>(
        "SELECT SUM(available_qty) AS total FROM zx_inventory_snapshot WHERE tenant_id = ? AND sku_id = ? AND stock_type = 'OFFLINE'",
        [tenant, skuId],
    )
    return Number(rows[0]?.total ?? 0)
}
