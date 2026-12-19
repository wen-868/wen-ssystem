/**
 * R4 商品离线编辑 outbox 闭环：
 * 本地保存 → 入队（幂等键/租户/期望服务端版本）→ 真实商品接口提交（差异提交/单位链增删改）
 * → 成功置 synced；失败/冲突保留本地数据并可人工重试；服务端冲突不覆盖。
 */
import { describe, it, expect, beforeEach, afterEach, vi } from 'vitest'
import { createTestDb, type NodeSqliteTestDb } from './helpers/test-db'
import {
    applyProductDeltaPage,
    getProductArchiveRecord,
    listConflicts,
    listProductArchiveRecords,
    listOutboxRows,
    productLocalId,
    saveProductArchiveLocalEdit,
    enqueueProductArchiveUpdate,
    flushProductOutbox,
    getProductOutboxStatus,
    retryFailedProductOutbox,
    submitProductArchiveUpdate,
    buildProductArchiveUpdatePayload,
    PRODUCT_OUTBOX_ACTION,
    PRODUCT_OUTBOX_ENTITY_TYPE,
    PRODUCT_SYNC_CURSOR_KEY,
} from '../src/offline/index'
import { openLocalDatabaseWithMigrations } from '../src/offline/db/test-only'
import type { ProductDeltaData, ProductDeltaPage } from '../src/offline/index'
import type { ProductArchiveRecord } from '../src/offline/repositories/product-archive'
import * as productsApi from '@/api/modules/products'

vi.mock('@/api/modules/products', () => ({
    getProductDetail: vi.fn(),
    updateProduct: vi.fn(async () => ({})),
    updateSkuPrice: vi.fn(async () => ({})),
    updateSku: vi.fn(async () => ({})),
    updateSkuBarcode: vi.fn(async () => ({})),
    addSkuUnit: vi.fn(async () => ({})),
    updateSkuUnit: vi.fn(async () => ({})),
    deleteSkuUnit: vi.fn(async () => ({})),
    setMarketingTags: vi.fn(async () => ({})),
    createProduct: vi.fn(),
    uploadImage: vi.fn(),
    listBrands: vi.fn(),
    listUnits: vi.fn(),
    productsApi: {},
}))

const TENANT = 'tenant-outbox'
const T0 = '2026-12-19T00:00:00.000Z'
const T1 = '2026-12-19T01:00:00.000Z'

function makeDelta(overrides: Partial<ProductDeltaData> = {}): ProductDeltaData {
    return {
        skuId: 101,
        spuId: 11,
        skuCode: 'SKU-101',
        spuCode: 'SPU-011',
        barcode: '6900000000017',
        skuName: '规格A',
        volume: '500ml',
        packaging: '盒装',
        baseUnit: '支',
        boxUnit: '提',
        boxRatio: 100,
        spuUnit: '盒',
        spuStatus: 'ON_SALE',
        spuEnabled: 1,
        temperature: 'NORMAL',
        traceEnabled: 1,
        status: 1,
        spuName: '测试商品',
        categoryId: 3,
        categoryName: '白酒',
        brandName: '测试品牌',
        origin: '贵州',
        specs: '500ml*6',
        alcoholContent: '52%vol',
        mainImage: 'https://img.example/main.png',
        retailPrice: 199,
        wholesalePrice: 180,
        costPrice: 120,
        miniappPrice: 195,
        storePrice: 190,
        availableQty: 30,
        warningThreshold: 5,
        updatedAt: T0,
        units: [
            { unitName: '支', ratio: 1, isBase: true, barcode: 'U001', retailPrice: 2, wholesalePrice: 1.5, storePrice: 2, miniappPrice: 2, sortNo: 1, status: 1 },
            { unitName: '盒', ratio: 10, barcode: 'U002', retailPrice: 20, wholesalePrice: 18, storePrice: 19, miniappPrice: 19.5, sortNo: 2, status: 1 },
            { unitName: '提', ratio: 100, barcode: 'U003', retailPrice: 199, wholesalePrice: 180, storePrice: 190, miniappPrice: 195, sortNo: 3, status: 1 },
        ],
        inventory: [{ storeId: 26, stockType: 'OFFLINE', physicalQty: 40, availableQty: 30, updatedAt: T0 }],
        ...overrides,
    }
}

function makePage(data: ProductDeltaData): ProductDeltaPage {
    return {
        since: '1970-01-01T00:00:00.000Z',
        until: T0,
        hasMore: false,
        changes: [{ action: 'UPSERT', skuId: data.skuId, spuId: data.spuId, data }],
        inventoryScope: 'ALL_STORES',
        storeId: null,
    }
}

function mockDetail(overrides: Record<string, unknown> = {}, skuOverrides: Record<string, unknown> = {}) {
    return {
        id: 11,
        name: '测试商品',
        categoryId: 3,
        categoryName: '白酒',
        brandName: '测试品牌',
        unit: '盒',
        specs: '500ml*6',
        origin: '贵州',
        alcoholContent: '52%vol',
        mainImage: 'https://img.example/main.png',
        status: 'ON_SALE',
        isNew: 0,
        isRecommend: 0,
        enabled: 1,
        shelfLifeOn: 1,
        batchOn: 0,
        marketingTags: [],
        saleChannels: [],
        createdAt: '2026-12-18T00:00:00.000Z',
        updatedAt: T0,
        skus: [{
            id: 101,
            skuCode: 'SKU-101',
            skuName: '规格A',
            barcode: '6900000000017',
            boxBarcode: 'U003',
            baseUnit: '支',
            boxUnit: '提',
            boxRatio: 100,
            traceEnabled: 1,
            warningThreshold: 5,
            costPrice: '120',
            retailPrice: '199',
            wholesalePrice: '180',
            miniappPrice: '195',
            storePrice: '190',
            availableQty: 30,
            units: [
                { id: 1, unitName: '支', ratio: '1', barcode: 'U001', retailPrice: '2', wholesalePrice: '1.5', miniappPrice: '2', storePrice: '2', isBase: 1 },
                { id: 2, unitName: '盒', ratio: '10', barcode: 'U002', retailPrice: '20', wholesalePrice: '18', miniappPrice: '19.5', storePrice: '19', isBase: 0 },
                { id: 3, unitName: '提', ratio: '100', barcode: 'U003', retailPrice: '199', wholesalePrice: '180', miniappPrice: '195', storePrice: '190', isBase: 0 },
            ],
            ...skuOverrides,
        }],
        ...overrides,
    }
}

describe('R4 本地编辑进入 outbox 同步闭环', () => {
    let db: NodeSqliteTestDb
    beforeEach(async () => {
        vi.clearAllMocks()
        db = (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
        await applyProductDeltaPage(db, TENANT, makePage(makeDelta()))
    })
    afterEach(async () => {
        await db.close()
    })

    async function saveEdit(patch: Record<string, unknown>, expected = T0) {
        const saved = await saveProductArchiveLocalEdit(db, TENANT, productLocalId(101), {
            values: { ...patch },
            expectedServerUpdatedAt: expected,
        })
        expect(saved.ok).toBe(true)
        return saved.record as ProductArchiveRecord
    }

    it('本地保存 → 入队（稳定幂等键/租户/期望服务端版本）；flush 成功后才置 synced', async () => {
        const record = await saveEdit({ spuName: '本地改名', retailPrice: 188 })
        const enq = await enqueueProductArchiveUpdate(db, TENANT, record)
        expect(enq.inserted).toBe(true)
        expect(enq.idempotencyKey.startsWith('zx-op-')).toBe(true)
        expect(enq.row).toMatchObject({
            tenantId: TENANT,
            action: PRODUCT_OUTBOX_ACTION,
            entityType: PRODUCT_OUTBOX_ENTITY_TYPE,
            entityId: productLocalId(101),
            status: 'pending',
        })
        expect((enq.row.payload as any).values.spuName).toBe('本地改名')
        expect((enq.row.payload as any).values._sync).toBeUndefined()
        expect((enq.row.payload as any).expectedServerUpdatedAt).toBe(T0)
        expect((await getProductArchiveRecord(db, TENANT, productLocalId(101)))?.status).toBe('draft')

        const submitted: any[] = []
        const report = await flushProductOutbox(db, TENANT, {
            submit: async (payload) => {
                submitted.push(payload)
                return { ok: true, serverId: '101', serverNo: T1 }
            },
        })
        expect(report).toMatchObject({ attempted: 1, succeeded: 1, failed: 0, conflicts: 0 })
        expect(submitted).toHaveLength(1)
        expect(submitted[0]).toMatchObject({ spuId: 11, skuId: 101, expectedServerUpdatedAt: T0 })
        expect(submitted[0].values.spuName).toBe('本地改名')
        expect(submitted[0].values.retailPrice).toBe(188)
        const stored = await getProductArchiveRecord(db, TENANT, productLocalId(101))
        expect(stored?.status).toBe('synced')
        expect((stored?.values._sync as any).localDirty).toBe(false)
        expect((stored?.values._sync as any).serverUpdatedAt).toBe(T1)
        expect((await getProductOutboxStatus(db, TENANT)).done).toBe(1)
    })

    it('网络失败按退避重试；达到上限标 failed；人工重置后 flush 成功（本地数据不丢、不伪造已同步）', async () => {
        const record = await saveEdit({ spuName: '待同步改名' })
        await enqueueProductArchiveUpdate(db, TENANT, record)
        const failed = await flushProductOutbox(db, TENANT, {
            maxAttempts: 1,
            submit: async () => ({ ok: false, kind: 'network', message: '网络不可用' }),
        })
        expect(failed).toMatchObject({ attempted: 1, failed: 1, succeeded: 0 })
        const afterFail = await getProductArchiveRecord(db, TENANT, productLocalId(101))
        expect(afterFail?.status).toBe('draft')
        expect((afterFail?.values._sync as any).localDirty).toBe(true)
        expect(afterFail?.values.spuName).toBe('待同步改名')
        const status = await getProductOutboxStatus(db, TENANT)
        expect(status.failed).toBe(1)
        expect(status.items[0]).toMatchObject({ status: 'failed', errorCode: 'MAX_ATTEMPTS' })

        const retried = await retryFailedProductOutbox(db, TENANT, {
            submit: async () => ({ ok: true, serverId: '101', serverNo: T1 }),
        })
        expect(retried).toMatchObject({ attempted: 1, succeeded: 1 })
        const afterRetry = await getProductArchiveRecord(db, TENANT, productLocalId(101))
        expect(afterRetry?.status).toBe('synced')
        expect(afterRetry?.values.spuName).toBe('待同步改名')
    })

    it('服务端冲突 → outbox conflict + zx_conflict，保留本地修改且不标 synced', async () => {
        const record = await saveEdit({ spuName: '冲突本地改名' })
        await enqueueProductArchiveUpdate(db, TENANT, record)
        const report = await flushProductOutbox(db, TENANT, {
            submit: async () => ({
                ok: false,
                kind: 'conflict',
                conflictCode: 'PRODUCT_CHANGED',
                message: '服务端已更新',
                serverVersion: T1,
                serverSnapshot: { skuId: 101 },
            }),
        })
        expect(report).toMatchObject({ conflicts: 1, succeeded: 0 })
        const stored = await getProductArchiveRecord(db, TENANT, productLocalId(101))
        expect(stored?.status).toBe('draft')
        expect(stored?.values.spuName).toBe('冲突本地改名')
        expect((stored?.values._sync as any).localDirty).toBe(true)
        const status = await getProductOutboxStatus(db, TENANT)
        expect(status.conflict).toBe(1)
        expect(status.items[0].errorCode).toBe('PRODUCT_CHANGED')
        const conflicts = await listConflicts(db, TENANT, 'open')
        expect(conflicts.some((c) => c.conflictCode === 'PRODUCT_CHANGED')).toBe(true)
    })

    it('401/403 鉴权失败 → failed(AUTH) 保留本地数据（不自动重试、不覆盖）', async () => {
        const record = await saveEdit({ spuName: '鉴权失败' })
        await enqueueProductArchiveUpdate(db, TENANT, record)
        const report = await flushProductOutbox(db, TENANT, {
            submit: async () => ({ ok: false, kind: 'auth', message: '登录已过期' }),
        })
        expect(report).toMatchObject({ failed: 1, retried: 0 })
        const status = await getProductOutboxStatus(db, TENANT)
        expect(status.items[0]).toMatchObject({ status: 'failed', errorCode: 'AUTH' })
        expect((await getProductArchiveRecord(db, TENANT, productLocalId(101)))?.values.spuName).toBe('鉴权失败')
    })

    it('新编辑覆盖同商品旧 pending 操作（同一时刻仅一条待同步负载），避免旧负载重复提交', async () => {
        const first = await saveEdit({ spuName: '第一版本地名' })
        const enq1 = await enqueueProductArchiveUpdate(db, TENANT, first)
        const second = await saveEdit({ spuName: '第二版本地名' })
        const enq2 = await enqueueProductArchiveUpdate(db, TENANT, second)
        const rows = (await listOutboxRows(db, TENANT)).filter((row) => row.action === PRODUCT_OUTBOX_ACTION)
        expect(rows).toHaveLength(1)
        expect(rows[0].idempotencyKey).toBe(enq2.idempotencyKey)
        expect(rows[0].idempotencyKey).not.toBe(enq1.idempotencyKey)
        expect((rows[0].payload as any).values.spuName).toBe('第二版本地名')
    })

    it('租户隔离：outbox 状态/入队/flush 按 tenant 隔离', async () => {
        await applyProductDeltaPage(db, 'tenant-other', makePage(makeDelta({ spuName: '其他租户商品' })))
        const otherSaved = await saveProductArchiveLocalEdit(db, 'tenant-other', productLocalId(101), {
            values: { spuName: '其他租户改名' },
            expectedServerUpdatedAt: T0,
        })
        await enqueueProductArchiveUpdate(db, 'tenant-other', otherSaved.record as ProductArchiveRecord)
        const mine = await saveEdit({ spuName: '本租户改名' })
        await enqueueProductArchiveUpdate(db, TENANT, mine)
        expect((await getProductOutboxStatus(db, TENANT)).pending).toBe(1)
        expect((await getProductOutboxStatus(db, 'tenant-other')).pending).toBe(1)
        const submitted: string[] = []
        const report = await flushProductOutbox(db, TENANT, {
            submit: async (payload) => {
                submitted.push(String(payload.values.spuName))
                return { ok: true, serverNo: T1 }
            },
        })
        expect(report.attempted).toBe(1)
        expect(submitted).toEqual(['本租户改名'])
        expect((await getProductOutboxStatus(db, 'tenant-other')).pending).toBe(1)
        const otherRows = await listProductArchiveRecords(db, 'tenant-other')
        expect(otherRows[0].values.spuName).toBe('其他租户改名')
    })

    it('buildProductArchiveUpdatePayload 不带本地 _sync 元数据、保留完整单位链字段', () => {
        const payload = buildProductArchiveUpdatePayload({
            localId: productLocalId(101),
            tenantId: TENANT,
            formKey: 'product.archive',
            templateVersion: 1,
            status: 'draft',
            values: {
                ...(makeDelta() as any),
                spuName: '档案值',
                units: [{ name: '支', baseFactor: 1, isBase: true, barcode: 'U1', priceTiers: { retail: 2 } }],
                _sync: { localDirty: true, serverUpdatedAt: T0, localUpdatedAt: T1 },
            },
        })
        expect(payload.expectedServerUpdatedAt).toBe(T0)
        expect(payload.localUpdatedAt).toBe(T1)
        expect(payload.values._sync).toBeUndefined()
        expect((payload.values.units as any[])[0].barcode).toBe('U1')
        expect(payload.values.spuName).toBe('档案值')
    })
})

describe('R4 真实提交器 submitProductArchiveUpdate：差异提交 + 服务端冲突判定 + 单位链对齐', () => {
    beforeEach(() => {
        vi.clearAllMocks()
    })

    function payloadOf(values: Record<string, unknown>, expected = T0) {
        return {
            spuId: 11,
            skuId: 101,
            expectedServerUpdatedAt: expected,
            localUpdatedAt: T1,
            values: {
                spuName: '测试商品',
                categoryName: '白酒',
                brandName: '测试品牌',
                mainUnit: '盒',
                status: 'ON_SALE',
                saleChannels: [],
                isNew: false,
                isRecommend: false,
                enabled: true,
                shelfLifeOn: true,
                batchOn: false,
                mainImage: 'https://img.example/main.png',
                specs: '500ml*6',
                origin: '贵州',
                alcoholContent: '52%vol',
                skuName: '规格A',
                baseUnit: '支',
                boxUnit: '提',
                boxRatio: 100,
                traceEnabled: true,
                warningThreshold: 5,
                barcode: '6900000000017',
                retailPrice: 199,
                wholesalePrice: 180,
                costPrice: 120,
                miniappPrice: 195,
                storePrice: 190,
                units: [
                    { name: '支', baseFactor: 1, isBase: true, barcode: 'U001', priceTiers: { retail: 2, wholesale: 1.5, miniapp: 2, store: 2 } },
                    { name: '盒', baseFactor: 10, isBase: false, barcode: 'U002', priceTiers: { retail: 20, wholesale: 18, miniapp: 19.5, store: 19 } },
                    { name: '提', baseFactor: 100, isBase: false, barcode: 'U003', priceTiers: { retail: 199, wholesale: 180, miniapp: 195, store: 190 } },
                ],
                ...values,
            },
        }
    }

    it('服务端 updatedAt 与本地基线不一致 → 直接 conflict，零写请求', async () => {
        vi.mocked(productsApi.getProductDetail).mockResolvedValue(mockDetail({ updatedAt: T1 }) as any)
        const outcome = await submitProductArchiveUpdate(payloadOf({ spuName: '本地改名' }, T0))
        expect(outcome).toMatchObject({ ok: false, kind: 'conflict', conflictCode: 'PRODUCT_CHANGED', serverVersion: T1 })
        expect(productsApi.updateProduct).not.toHaveBeenCalled()
        expect(productsApi.updateSkuPrice).not.toHaveBeenCalled()
        expect(productsApi.updateSku).not.toHaveBeenCalled()
    })

    it('只改基础零售价：仅调用 updateSkuPrice 对应字段，不带 SPU/SKU/单位写', async () => {
        const detail = mockDetail()
        vi.mocked(productsApi.getProductDetail)
            .mockResolvedValueOnce(detail as any)
            .mockResolvedValueOnce(mockDetail({ updatedAt: T1 }) as any)
        const outcome = await submitProductArchiveUpdate(payloadOf({
            spuName: '测试商品', categoryName: '白酒', brandName: '测试品牌', mainUnit: '盒',
            status: 'ON_SALE', saleChannels: [], isNew: false, isRecommend: false, enabled: true,
            shelfLifeOn: true, batchOn: false, mainImage: 'https://img.example/main.png',
            specs: '500ml*6', origin: '贵州', alcoholContent: '52%vol',
            skuName: '规格A', baseUnit: '支', boxUnit: '提', boxRatio: 100, traceEnabled: true, warningThreshold: 5,
            barcode: '6900000000017', retailPrice: 188, wholesalePrice: 180, costPrice: 120, miniappPrice: 195, storePrice: 190,
            units: [
                { name: '支', baseFactor: 1, isBase: true, barcode: 'U001', priceTiers: { retail: 2, wholesale: 1.5, miniapp: 2, store: 2 } },
                { name: '盒', baseFactor: 10, isBase: false, barcode: 'U002', priceTiers: { retail: 20, wholesale: 18, miniapp: 19.5, store: 19 } },
                { name: '提', baseFactor: 100, isBase: false, barcode: 'U003', priceTiers: { retail: 199, wholesale: 180, miniapp: 195, store: 190 } },
            ],
        }))
        expect(outcome).toEqual({ ok: true, serverId: '101', serverNo: T1 })
        expect(productsApi.updateProduct).not.toHaveBeenCalled()
        expect(productsApi.updateSkuPrice).toHaveBeenCalledTimes(1)
        expect(productsApi.updateSkuPrice).toHaveBeenCalledWith(101, { retailPrice: 188 })
        expect(productsApi.updateSku).not.toHaveBeenCalled()
        expect(productsApi.updateSkuBarcode).not.toHaveBeenCalled()
        expect(productsApi.updateSkuUnit).not.toHaveBeenCalled()
        expect(productsApi.addSkuUnit).not.toHaveBeenCalled()
        expect(productsApi.deleteSkuUnit).not.toHaveBeenCalled()
    })

    it('单位链按服务端单位行 id 对齐：更新辅单位、新增辅单位、删除已移除辅单位', async () => {
        vi.mocked(productsApi.getProductDetail)
            .mockResolvedValueOnce(mockDetail() as any)
            .mockResolvedValueOnce(mockDetail({ updatedAt: T1 }) as any)
        const outcome = await submitProductArchiveUpdate(payloadOf({
            spuName: '测试商品', categoryName: '白酒', brandName: '测试品牌', mainUnit: '提',
            status: 'ON_SALE', saleChannels: ['STORE_RETAIL'], isNew: false, isRecommend: false, enabled: true,
            shelfLifeOn: true, batchOn: false, mainImage: 'https://img.example/main.png',
            specs: '500ml*6', origin: '贵州', alcoholContent: '52%vol',
            skuName: '规格A', baseUnit: '支', boxUnit: '提', boxRatio: 100, traceEnabled: true, warningThreshold: 5,
            barcode: '6900000000017', retailPrice: 199, wholesalePrice: 180, costPrice: 120, miniappPrice: 195, storePrice: 190,
            warningThresholdValue: 5,
            units: [
                { name: '支', baseFactor: 1, isBase: true, barcode: 'U001-NEW', priceTiers: { retail: 2, wholesale: 1.5, miniapp: 2, store: 2 } },
                { name: '盒', baseFactor: 10, isBase: false, barcode: 'U002', priceTiers: { retail: 20, wholesale: 18, miniapp: 19.5, store: 19 } },
                { name: '件', baseFactor: 1000, isBase: false, barcode: 'U004', priceTiers: { retail: 1800, wholesale: 1700, miniapp: 1790, store: 1750 } },
            ],
        }))
        expect(outcome.ok).toBe(true)
        // 主单位/渠道变化 → SPU 更新（仅差异字段）
        expect(productsApi.updateProduct).toHaveBeenCalledTimes(1)
        expect(productsApi.updateProduct).toHaveBeenCalledWith(11, { unit: '提', saleChannels: ['STORE_RETAIL'] })
        // 单位链：base row(支) 条码变化 → update；盒不变 → 不调用；件新增 → add；提移除 → delete
        expect(productsApi.updateSkuUnit).toHaveBeenCalledWith(101, 1, {
            unitName: '支',
            ratio: 1,
            barcode: 'U001-NEW',
            retailPrice: 2,
            wholesalePrice: 1.5,
            storePrice: 2,
            miniappPrice: 2,
        })
        expect(productsApi.addSkuUnit).toHaveBeenCalledWith(101, {
            unitName: '件',
            ratio: 1000,
            barcode: 'U004',
            retailPrice: 1800,
            wholesalePrice: 1700,
            storePrice: 1750,
            miniappPrice: 1790,
        })
        expect(productsApi.deleteSkuUnit).toHaveBeenCalledWith(101, 3)
        expect(productsApi.updateSkuUnit).not.toHaveBeenCalledWith(101, 2, expect.anything())
    })

    it('接口异常分类：403 → auth；参数校验 → validation；500/网络 → 可重试 server/network', async () => {
        vi.mocked(productsApi.getProductDetail).mockResolvedValue(mockDetail() as any)
        vi.mocked(productsApi.updateProduct).mockRejectedValueOnce(Object.assign(new Error('权限不足'), { statusCode: 403 }))
        expect(await submitProductArchiveUpdate(payloadOf({ spuName: '改名' }))).toMatchObject({ ok: false, kind: 'auth' })
        vi.mocked(productsApi.updateProduct).mockRejectedValueOnce(new Error('参数校验失败'))
        expect(await submitProductArchiveUpdate(payloadOf({ spuName: '改名' }))).toMatchObject({ ok: false, kind: 'validation' })
        vi.mocked(productsApi.updateProduct).mockRejectedValueOnce(Object.assign(new Error('服务器繁忙'), { statusCode: 500 }))
        expect(await submitProductArchiveUpdate(payloadOf({ spuName: '改名' }))).toMatchObject({ ok: false, kind: 'server' })
    })

    it('营销标签变化：调用真实 setMarketingTags(spuId, tags) 落服务端', async () => {
        vi.mocked(productsApi.getProductDetail)
            .mockResolvedValueOnce(mockDetail() as any)
            .mockResolvedValueOnce(mockDetail({ updatedAt: T1, marketingTags: ['新品', '热销'] }) as any)
        const outcome = await submitProductArchiveUpdate(payloadOf({ marketingTags: ['新品', '热销'] }))
        expect(outcome.ok).toBe(true)
        expect(productsApi.setMarketingTags).toHaveBeenCalledTimes(1)
        expect(productsApi.setMarketingTags).toHaveBeenCalledWith(11, ['新品', '热销'])
        expect(productsApi.updateProduct).not.toHaveBeenCalled()
    })
})
