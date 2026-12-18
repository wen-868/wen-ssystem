/**
 * 商品档案离线编辑的 outbox 同步闭环：
 *  - 本地保存成功后写入 zx_outbox（稳定幂等键 + 租户边界 + 期望服务端版本）；
 *  - 联网 flush 时提交真实商品更新接口（SPU 更新 / SKU 五档价 / SKU 元数据 / 条码 / 单位链增删改）；
 *  - 提交前读取服务端详情比对 updatedAt，不一致 → conflict（保存服务端快照，不覆盖）；
 *  - 401/403 → failed(auth)，网络/5xx → 退避重试，达到上限 → failed，可人工重置后重试；
 *  - 只有 outbox 真正 done 后才把本地记录置 synced（不伪造“已同步”）。
 * 边界：服务端幂等未在本卡验证（OUTBOX_SERVER_IDEMPOTENCY_VERIFIED=false）。
 */
import {
    addSkuUnit,
    deleteSkuUnit,
    getProductDetail,
    setMarketingTags,
    updateProduct,
    updateSku,
    updateSkuBarcode,
    updateSkuPrice,
    updateSkuUnit,
    type ProductDetail,
    type ProductUpdateParams,
} from '@/api/modules/products'
import type { LocalDatabase } from '../db/types'
import { assertTenantId } from '../session-scope'
import {
    getOutboxRow,
    listOutboxRows,
    type OutboxRow,
    type OutboxStatus,
} from '../repositories/outbox-repo'
import { markProductArchiveSynced, productLocalId } from '../repositories/product-archive'
import { recordConflict } from '../repositories/sync-repo'
import {
    enqueueOutbox,
    flushOutbox,
    resetOutboxOperation,
    OUTBOX_SERVER_IDEMPOTENCY_VERIFIED,
    type EnqueueResult,
    type OutboxFlushReport,
    type OutboxTransportOutcome,
} from './outbox'
import { deleteOutboxRow } from '../repositories/outbox-repo'
import type { ProductArchiveRecord } from '../repositories/product-archive'

export const PRODUCT_OUTBOX_ACTION = 'product.archive.update'
export const PRODUCT_OUTBOX_ENTITY_TYPE = 'product'
export { OUTBOX_SERVER_IDEMPOTENCY_VERIFIED }

export interface ProductArchiveUpdatePayload {
    spuId: number
    skuId: number
    expectedServerUpdatedAt: string
    localUpdatedAt: string
    values: Record<string, unknown>
}

export type ProductUpdateSubmitter = (payload: ProductArchiveUpdatePayload) => Promise<OutboxTransportOutcome>

/** 真实商品接口依赖集合（可由页面注入真实 API 调用，保证按钮门/写调用审计可见） */
export interface ProductSubmitDeps {
    getProductDetail: typeof getProductDetail
    updateProduct: typeof updateProduct
    updateSkuPrice: typeof updateSkuPrice
    updateSku: typeof updateSku
    updateSkuBarcode: typeof updateSkuBarcode
    addSkuUnit: typeof addSkuUnit
    updateSkuUnit: typeof updateSkuUnit
    deleteSkuUnit: typeof deleteSkuUnit
    setMarketingTags: typeof setMarketingTags
}

export const defaultProductSubmitDeps: ProductSubmitDeps = {
    getProductDetail,
    updateProduct,
    updateSkuPrice,
    updateSku,
    updateSkuBarcode,
    addSkuUnit,
    updateSkuUnit,
    deleteSkuUnit,
    setMarketingTags,
}

function cloneJson(value: unknown): unknown {
    if (value === null || value === undefined) return value
    return JSON.parse(JSON.stringify(value))
}

/** 从本地记录构造 outbox payload：去掉本地 _sync 元数据，保留完整商品档案字段 */
export function buildProductArchiveUpdatePayload(
    record: ProductArchiveRecord,
    expectedServerUpdatedAt?: string,
): ProductArchiveUpdatePayload {
    const rawValues = { ...(record.values || {}) }
    const meta = (rawValues._sync as Record<string, unknown> | undefined) || {}
    delete rawValues._sync
    return {
        spuId: Number(rawValues.spuId ?? 0),
        skuId: Number(rawValues.skuId ?? 0),
        expectedServerUpdatedAt: String(expectedServerUpdatedAt ?? meta.serverUpdatedAt ?? rawValues.updatedAt ?? ''),
        localUpdatedAt: String(meta.localUpdatedAt ?? new Date().toISOString()),
        values: cloneJson(rawValues) as Record<string, unknown>,
    }
}

function normalizeIso(value: unknown): string {
    const s = String(value ?? '').trim()
    if (!s) return ''
    const ms = Date.parse(s)
    return Number.isFinite(ms) ? new Date(ms).toISOString() : s
}

function nullableNumber(value: unknown): number | null {
    if (value === null || value === undefined || value === '') return null
    const n = Number(value)
    return Number.isFinite(n) ? n : null
}

function sameNullableNumber(a: unknown, b: unknown): boolean {
    const x = nullableNumber(a)
    const y = nullableNumber(b)
    return x === y
}

function toPriceTier(value: unknown): number | null {
    return nullableNumber(value)
}

interface SpuDesired {
    name: string
    brand?: string
    category?: string
    unit?: string
    specs?: string
    origin?: string
    alcoholContent: number | null
    saleChannels: string[]
    status: 'ON_SALE' | 'OFF_SALE'
    isNew: boolean
    isRecommend: boolean
    enabled: boolean
    shelfLifeOn: boolean
    batchOn: boolean
    mainImage?: string
}

function buildSpuDesired(values: Record<string, unknown>): SpuDesired {
    const statusRaw = values.status
    const spuStatus = String(values.spuStatus ?? '')
    const off = statusRaw === 'OFF_SALE' || statusRaw === 0 || spuStatus === 'OFF_SALE'
    const channels = Array.isArray(values.saleChannels)
        ? values.saleChannels.map((item) => String(item)).filter(Boolean)
        : []
    return {
        name: String(values.spuName ?? '').trim(),
        brand: String(values.brandName ?? '').trim() || undefined,
        category: String(values.categoryName ?? '').trim() || undefined,
        unit: String(values.mainUnit ?? values.baseUnit ?? '').trim() || undefined,
        specs: String(values.specs ?? '').trim() || undefined,
        origin: String(values.origin ?? '').trim() || undefined,
        alcoholContent: alcoholNumber(values.alcoholContent),
        saleChannels: channels,
        status: off ? 'OFF_SALE' : 'ON_SALE',
        isNew: Boolean(values.isNew),
        isRecommend: Boolean(values.isRecommend),
        enabled: values.enabled === undefined ? true : Boolean(values.enabled),
        shelfLifeOn: values.shelfLifeOn === undefined ? true : Boolean(values.shelfLifeOn),
        batchOn: Boolean(values.batchOn),
        mainImage: String(values.mainImage ?? '') || undefined,
    }
}

function normalizeComparable(value: unknown): string {
    if (value === null || value === undefined || value === '') return ''
    if (Array.isArray(value)) return JSON.stringify(value.map((item) => String(item)))
    return String(value)
}

function alcoholNumber(value: unknown): number | null {
    if (value === null || value === undefined || value === '') return null
    const n = parseFloat(String(value))
    return Number.isFinite(n) ? n : null
}

function sameAlcohol(desired: unknown, server: unknown): boolean {
    const a = alcoholNumber(desired)
    const b = alcoholNumber(server)
    if (a === null || b === null) return normalizeComparable(desired) === normalizeComparable(server)
    return Math.abs(a - b) < 1e-9
}

function buildSpuPatch(values: Record<string, unknown>, server: ProductDetail): ProductUpdateParams {
    const desired = buildSpuDesired(values)
    const patch: ProductUpdateParams = {}
    if (desired.name && desired.name !== String(server.name ?? '')) patch.name = desired.name
    if (normalizeComparable(desired.brand) !== normalizeComparable(server.brandName)) patch.brand = desired.brand
    if (normalizeComparable(desired.category) !== normalizeComparable(server.categoryName)) patch.category = desired.category
    if (normalizeComparable(desired.unit) !== normalizeComparable(server.unit)) patch.unit = desired.unit
    if (normalizeComparable(desired.specs) !== normalizeComparable(server.specs)) patch.specs = desired.specs
    if (normalizeComparable(desired.origin) !== normalizeComparable(server.origin)) patch.origin = desired.origin
    if (!sameAlcohol(desired.alcoholContent, server.alcoholContent)) {
        patch.alcoholContent = desired.alcoholContent
    }
    if (normalizeComparable(desired.saleChannels) !== normalizeComparable(server.saleChannels ?? [])) {
        patch.saleChannels = desired.saleChannels
    }
    if (normalizeComparable(desired.status) !== normalizeComparable(server.status)) patch.status = desired.status
    if (desired.isNew !== Boolean(server.isNew)) patch.isNew = desired.isNew
    if (desired.isRecommend !== Boolean(server.isRecommend)) patch.isRecommend = desired.isRecommend
    if (server.enabled === undefined || desired.enabled !== Boolean(server.enabled)) patch.enabled = desired.enabled
    if (server.shelfLifeOn === undefined || desired.shelfLifeOn !== Boolean(server.shelfLifeOn)) {
        patch.shelfLifeOn = desired.shelfLifeOn
    }
    if (server.batchOn === undefined || desired.batchOn !== Boolean(server.batchOn)) patch.batchOn = desired.batchOn
    if (normalizeComparable(desired.mainImage) !== normalizeComparable(server.mainImage)) patch.mainImage = desired.mainImage
    return patch
}

function buildPricePatch(values: Record<string, unknown>, serverSku: any) {
    const patch: Record<string, number> = {}
    const keys = ['costPrice', 'retailPrice', 'wholesalePrice', 'miniappPrice', 'storePrice'] as const
    for (const key of keys) {
        const raw = values[key]
        // 空值/权限剥离（null）不得覆盖服务端真实价格
        if (raw === null || raw === undefined || raw === '') continue
        const desired = Number(raw)
        if (!Number.isFinite(desired)) continue
        const serverValue = nullableNumber(serverSku?.[key])
        if (serverValue !== desired) patch[key] = desired
    }
    return patch
}

function buildSkuPatch(values: Record<string, unknown>, serverSku: any) {
    const patch: Record<string, unknown> = {}
    const desiredName = String(values.skuName ?? '').trim()
    if (desiredName && desiredName !== String(serverSku?.skuName ?? '')) patch.skuName = desiredName
    const desiredBase = String(values.baseUnit ?? '').trim()
    if (desiredBase && desiredBase !== String(serverSku?.baseUnit ?? '')) patch.baseUnit = desiredBase
    const desiredBox = String(values.boxUnit ?? '').trim()
    if (desiredBox !== String(serverSku?.boxUnit ?? '')) patch.boxUnit = desiredBox
    const desiredRatio = Number(values.boxRatio ?? 1) || 1
    if (Math.abs(desiredRatio - Number(serverSku?.boxRatio ?? 1)) > 1e-6) patch.boxRatio = desiredRatio
    if (Boolean(values.traceEnabled) !== (Number(serverSku?.traceEnabled ?? 0) === 1)) {
        patch.traceEnabled = Boolean(values.traceEnabled)
    }
    const desiredWarning = Number(values.warningThreshold ?? 0) || 0
    if (Math.abs(desiredWarning - Number(serverSku?.warningThreshold ?? 0)) > 1e-6) {
        patch.warningThreshold = desiredWarning
    }
    return patch
}

interface ArchiveUnitLike {
    id?: number
    name?: string
    baseFactor?: number
    isBase?: boolean
    isMain?: boolean
    barcode?: string | null
    priceTiers?: Record<string, unknown>
}

function desiredUnitsOf(values: Record<string, unknown>): ArchiveUnitLike[] {
    const raw = Array.isArray(values.units) ? values.units : []
    return (raw as ArchiveUnitLike[])
        .map((unit) => {
            const tiers = (unit.priceTiers || {}) as Record<string, unknown>
            return {
                ...unit,
                name: String(unit.name ?? '').trim(),
                baseFactor: Number(unit.baseFactor ?? 1) || 1,
                barcode: unit.barcode ? String(unit.barcode) : null,
                priceTiers: {
                    retail: toPriceTier(tiers.retail),
                    wholesale: toPriceTier(tiers.wholesale),
                    miniapp: toPriceTier(tiers.miniapp),
                    store: toPriceTier(tiers.store),
                },
            }
        })
        .filter((unit) => unit.name)
}

function unitPriceBody(unit: ArchiveUnitLike): Record<string, unknown> {
    const tiers = (unit.priceTiers || {}) as Record<string, unknown>
    return {
        retailPrice: nullableNumber(tiers.retail),
        wholesalePrice: nullableNumber(tiers.wholesale),
        storePrice: nullableNumber(tiers.store),
        miniappPrice: nullableNumber(tiers.miniapp),
    }
}

function unitDiffers(serverUnit: any, unit: ArchiveUnitLike): boolean {
    if (String(serverUnit?.unitName ?? '').trim() !== unit.name) return true
    if (Math.abs(Number(serverUnit?.ratio ?? 0) - Number(unit.baseFactor ?? 0)) > 1e-6) return true
    const serverBarcode = String(serverUnit?.barcode ?? '')
    if (serverBarcode !== String(unit.barcode ?? '')) return true
    const tiers = (unit.priceTiers || {}) as Record<string, unknown>
    if (!sameNullableNumber(serverUnit?.retailPrice, tiers.retail)) return true
    if (!sameNullableNumber(serverUnit?.wholesalePrice, tiers.wholesale)) return true
    if (!sameNullableNumber(serverUnit?.storePrice, tiers.store)) return true
    if (!sameNullableNumber(serverUnit?.miniappPrice, tiers.miniapp)) return true
    return false
}

function classifySubmitError(error: unknown): OutboxTransportOutcome {
    const err = error as { message?: string; statusCode?: number; kind?: string } | null
    const message = String(err?.message || error || '商品更新失败')
    const statusCode = Number(err?.statusCode || 0)
    if (statusCode === 401 || statusCode === 403 || /登录已过期|权限不足|无权限/.test(message)) {
        return { ok: false, kind: 'auth', message }
    }
    if (statusCode === 409 || /冲突|已被更新|并发修改|版本不一致/.test(message)) {
        return { ok: false, kind: 'conflict', conflictCode: 'PRODUCT_CHANGED', message }
    }
    if (statusCode === 400 || /参数|校验|不存在|必填/.test(message)) {
        return { ok: false, kind: 'validation', message }
    }
    if (err?.kind === 'timeout' || /超时|timeout/i.test(message)) {
        return { ok: false, kind: 'timeout', message }
    }
    if (statusCode >= 500 || /服务器|服务繁忙/.test(message)) {
        return { ok: false, kind: 'server', message }
    }
    return { ok: false, kind: 'network', message }
}

/**
 * 真实提交器：把商品档案的一次本地编辑落到现有真实商品接口：
 *  - 先读详情做 updatedAt 冲突判定（不静默覆盖服务端变化）；
 *  - PUT /admin/products/:spuId（SPU 字段）；PUT /admin/products/:skuId/price（五档价）；
 *  - PUT /admin/products/skus/:skuId（SKU 元数据/条码）；单位链按名称对齐后增删改。
 */
export async function submitProductArchiveUpdate(
    payload: ProductArchiveUpdatePayload,
    deps: Partial<ProductSubmitDeps> = {},
): Promise<OutboxTransportOutcome> {
    const api: ProductSubmitDeps = { ...defaultProductSubmitDeps, ...deps }
    const spuId = Number(payload?.spuId)
    const skuId = Number(payload?.skuId)
    const values = payload?.values || {}
    if (!Number.isInteger(spuId) || spuId <= 0 || !Number.isInteger(skuId) || skuId <= 0) {
        return { ok: false, kind: 'validation', message: '商品主键非法（spuId/skuId 必须为正整数）' }
    }
    let server: ProductDetail
    try {
        server = await api.getProductDetail(spuId)
    } catch (error) {
        return classifySubmitError(error)
    }
    const serverUpdatedAt = String(server?.updatedAt ?? '')
    const expected = normalizeIso(payload.expectedServerUpdatedAt)
    if (expected && serverUpdatedAt && normalizeIso(serverUpdatedAt) !== expected) {
        return {
            ok: false,
            kind: 'conflict',
            conflictCode: 'PRODUCT_CHANGED',
            message: `商品 ${skuId} 服务端已更新（本地基线 ${payload.expectedServerUpdatedAt}，服务端 ${serverUpdatedAt}），请先同步/人工处理`,
            serverVersion: serverUpdatedAt,
            serverSnapshot: server,
        }
    }
    const serverSku = (server?.skus || []).find((item) => Number(item?.id) === skuId)
    if (!serverSku) {
        return { ok: false, kind: 'validation', message: `服务端未找到 SKU ${skuId}（商品 ${spuId}）` }
    }
    const skuItem = { id: skuId }
    try {
        const spuPatch = buildSpuPatch(values, server)
        if (Object.keys(spuPatch).length > 0) await api.updateProduct(spuId, spuPatch)
        const pricePatch = buildPricePatch(values, serverSku)
        if (Object.keys(pricePatch).length > 0) await api.updateSkuPrice(skuItem.id, pricePatch)
        const skuPatch = buildSkuPatch(values, serverSku)
        if (Object.keys(skuPatch).length > 0) await api.updateSku(skuItem.id, skuPatch as any)
        const nextBarcode = String(values.barcode ?? '').trim()
        if (nextBarcode !== String(serverSku.barcode ?? '').trim()) {
            await api.updateSkuBarcode(skuId, nextBarcode)
        }
        const nextTags = Array.isArray(values.marketingTags)
            ? values.marketingTags.map((tag) => String(tag)).filter(Boolean)
            : []
        const serverTags = Array.isArray(server.marketingTags) ? server.marketingTags.map((tag) => String(tag)) : []
        if (JSON.stringify(nextTags) !== JSON.stringify(serverTags)) {
            await api.setMarketingTags(spuId, nextTags)
        }
        // 单位链 reconcile：以服务端现有单位行 id 为准；按名称对齐后更新/新增/删除。
        const serverUnits: any[] = Array.isArray((serverSku as any).units) ? ((serverSku as any).units as any[]) : []
        const desired = desiredUnitsOf(values)
        const desiredBaseName = desired.find((unit) => unit.isBase)?.name || ''
        const serverBase = serverUnits.find((unit) => Number(unit.isBase) === 1)
        const renamedBase =
            desiredBaseName && serverBase && String(serverBase.unitName ?? '') !== desiredBaseName
                ? desiredBaseName
                : ''
        if (renamedBase && Number(serverBase.id) > 0) {
            await api.updateSkuUnit(skuId, Number(serverBase.id), { unitName: renamedBase })
            serverBase.unitName = renamedBase
        }
        for (const unit of desired) {
            const existing = serverUnits.find((row) => String(row.unitName ?? '').trim() === unit.name)
            if (existing) {
                if (Number(existing.id) > 0 && unitDiffers(existing, unit)) {
                    await api.updateSkuUnit(skuId, Number(existing.id), {
                        unitName: unit.name,
                        ratio: unit.baseFactor,
                        barcode: unit.barcode ?? '',
                        ...unitPriceBody(unit),
                    })
                }
                continue
            }
            // 基础单位行由服务端商品基础单位维护；只在无 base 行时跳过，辅单位走新增接口
            if (unit.isBase) continue
            await api.addSkuUnit(skuId, {
                unitName: unit.name!,
                ratio: unit.baseFactor,
                barcode: unit.barcode ?? '',
                ...unitPriceBody(unit),
            })
        }
        for (const serverUnit of serverUnits) {
            if (Number(serverUnit.isBase) === 1) continue
            const name = String(serverUnit.unitName ?? '').trim()
            if (!desired.some((unit) => unit.name === name) && Number(serverUnit.id) > 0) {
                await api.deleteSkuUnit(skuId, Number(serverUnit.id))
            }
        }
        const refreshed = await api.getProductDetail(spuId)
        return {
            ok: true,
            serverId: String(skuId),
            serverNo: String(refreshed?.updatedAt ?? serverUpdatedAt ?? ''),
        }
    } catch (error) {
        return classifySubmitError(error)
    }
}

function outboxPayload(row: OutboxRow): ProductArchiveUpdatePayload {
    const payload = (row.payload || {}) as unknown as ProductArchiveUpdatePayload
    return {
        spuId: Number(payload.spuId ?? 0),
        skuId: Number(payload.skuId ?? payload.values?.skuId ?? 0),
        expectedServerUpdatedAt: String(payload.expectedServerUpdatedAt ?? ''),
        localUpdatedAt: String(payload.localUpdatedAt ?? ''),
        values: (payload.values || {}) as Record<string, unknown>,
    }
}

export interface ProductOutboxFlushOptions {
    now?: Date
    maxAttempts?: number
    baseDelay?: number
    maxDelay?: number
    /** 测试/适配器注入真实提交器；生产默认 submitProductArchiveUpdate */
    submit?: ProductUpdateSubmitter
}

/**
 * 清理同一商品的旧未发送操作（pending/failed/conflict），避免旧负载与新编辑重复提交；
 * sending 中的操作保留（等待本次 flush 结果）。
 */
async function supersedeProductOutbox(db: LocalDatabase, tenantId: string, entityId: string): Promise<void> {
    const rows = await listOutboxRows(db, tenantId)
    for (const row of rows) {
        if (row.action !== PRODUCT_OUTBOX_ACTION || row.entityType !== PRODUCT_OUTBOX_ENTITY_TYPE || row.entityId !== entityId) continue
        if (row.status === 'done' || row.status === 'sending') continue
        await deleteOutboxRow(db, tenantId, row.idempotencyKey)
    }
}

/** 本地编辑保存成功后入队（可重复调用：已有 sending 返回该行，不重复入队） */
export async function enqueueProductArchiveUpdate(
    db: LocalDatabase,
    tenantId: string,
    record: ProductArchiveRecord,
): Promise<EnqueueResult> {
    const tenant = assertTenantId(tenantId)
    const payload = buildProductArchiveUpdatePayload(record)
    if (!Number.isInteger(payload.skuId) || payload.skuId <= 0) {
        throw new Error('商品档案缺少有效 skuId，无法入队同步')
    }
    const entityId = productLocalId(payload.skuId)
    const rows = await listOutboxRows(db, tenant)
    const sending = rows.find(
        (row) => row.action === PRODUCT_OUTBOX_ACTION && row.entityId === entityId && row.status === 'sending',
    )
    if (sending) return { inserted: false, idempotencyKey: sending.idempotencyKey, row: sending }
    await supersedeProductOutbox(db, tenant, entityId)
    return enqueueOutbox(db, {
        tenantId: tenant,
        action: PRODUCT_OUTBOX_ACTION,
        entityType: PRODUCT_OUTBOX_ENTITY_TYPE,
        entityId,
        payload: payload as unknown as Record<string, unknown>,
    })
}

/** flush 商品 outbox：成功后真实置本地记录 synced；冲突/失败状态保留可查 */
export async function flushProductOutbox(
    db: LocalDatabase,
    tenantId: string,
    options: ProductOutboxFlushOptions = {},
): Promise<OutboxFlushReport> {
    const tenant = assertTenantId(tenantId)
    const submit = options.submit ?? submitProductArchiveUpdate
    return flushOutbox(
        db,
        async (row) => {
            if (row.action !== PRODUCT_OUTBOX_ACTION) {
                return { ok: true, serverId: row.entityId, serverNo: row.serverNo ?? undefined }
            }
            const payload = outboxPayload(row)
            const outcome = await submit(payload)
            if (outcome.ok) {
                const localId = productLocalId(Number(payload.skuId))
                try {
                    const synced = await markProductArchiveSynced(db, tenant, localId, String(outcome.serverNo ?? ''))
                    if (!synced) {
                        // 记录已被增量删除：不回滚服务端成功结果
                    }
                } catch {
                    // 本地回写失败不改变服务端已确认事实；下次 delta 同步会纠正本地游标
                }
            }
            return outcome
        },
        {
            tenantId: tenant,
            now: options.now,
            maxAttempts: options.maxAttempts,
            baseDelay: options.baseDelay,
            maxDelay: options.maxDelay,
        },
    )
}

export interface ProductOutboxStatus {
    pending: number
    sending: number
    failed: number
    conflict: number
    done: number
    total: number
    items: Array<{
        idempotencyKey: string
        entityId: string
        status: OutboxStatus
        attempts: number
        lastError: string | null
        errorCode: string | null
        nextRetryAt: string | null
    }>
}

/** 商品待同步/同步中/失败/冲突真实状态（页面状态条与重试入口用） */
export async function getProductOutboxStatus(db: LocalDatabase, tenantId: string): Promise<ProductOutboxStatus> {
    const tenant = assertTenantId(tenantId)
    const rows = (await listOutboxRows(db, tenant)).filter(
        (row) => row.action === PRODUCT_OUTBOX_ACTION && row.entityType === PRODUCT_OUTBOX_ENTITY_TYPE,
    )
    const status: ProductOutboxStatus = { pending: 0, sending: 0, failed: 0, conflict: 0, done: 0, total: rows.length, items: [] }
    for (const row of rows) {
        if (row.status === 'pending') status.pending += 1
        else if (row.status === 'sending') status.sending += 1
        else if (row.status === 'failed') status.failed += 1
        else if (row.status === 'conflict') status.conflict += 1
        else if (row.status === 'done') status.done += 1
        status.items.push({
            idempotencyKey: row.idempotencyKey,
            entityId: row.entityId,
            status: row.status,
            attempts: row.attempts,
            lastError: row.lastError,
            errorCode: row.errorCode,
            nextRetryAt: row.nextRetryAt,
        })
    }
    return status
}

/** 人工兜底：把 failed/conflict 的商品 outbox 重置为 pending 后再 flush */
export async function retryFailedProductOutbox(
    db: LocalDatabase,
    tenantId: string,
    options: ProductOutboxFlushOptions = {},
): Promise<OutboxFlushReport> {
    const tenant = assertTenantId(tenantId)
    const rows = await listOutboxRows(db, tenant)
    for (const row of rows) {
        if (row.action !== PRODUCT_OUTBOX_ACTION || row.entityType !== PRODUCT_OUTBOX_ENTITY_TYPE) continue
        if (row.status === 'failed' || row.status === 'conflict') {
            await resetOutboxOperation(db, tenant, row.idempotencyKey)
            if (row.status === 'conflict') {
                await recordConflict(db, tenant, {
                    idempotencyKey: `${row.idempotencyKey}:manual-retry`,
                    conflictCode: 'MANUAL_RETRY',
                    message: `人工重试商品同步（原错误 ${row.errorCode || '-'}）`,
                })
            }
        }
    }
    return flushProductOutbox(db, tenant, options)
}

/** 读取单条 outbox（诊断） */
export async function getProductOutboxRow(db: LocalDatabase, tenantId: string, key: string): Promise<OutboxRow | null> {
    return getOutboxRow(db, assertTenantId(tenantId), key)
}
