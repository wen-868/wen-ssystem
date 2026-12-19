/**
 * MS-MOB-ZXFORM-PRODUCT-OFFLINE-01：product.archive 单模板 / 商品离线仓库 / 同步适配 /
 * 条码精确查找 / 冲突 / 租户隔离 / 页面接线静态约束（自动化层，不代表真机通过）
 */
import { describe, it, expect, beforeEach, afterEach } from 'vitest'
import { readFileSync, mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { createTestDb, type NodeSqliteTestDb } from './helpers/test-db'
import { getSchemaVersion, runMigrations, clearTenantData, countTenantRows, SCHEMA_V2_STATEMENTS, SCHEMA_VERSION } from '../src/offline/db/index'
import { openLocalDatabaseWithMigrations } from '../src/offline/db/test-only'
import {
    applyProductDeltaPage,
    cacheProductArchiveValues,
    countProductArchiveRecords,
    findProductArchiveByBarcode,
    getProductArchiveAvailableQty,
    getProductArchiveRecord,
    getSyncCursor,
    listConflicts,
    listProductArchiveRecords,
    productArchiveValuesFromDelta,
    productLocalId,
    saveProductArchiveLocalEdit,
    syncProductArchiveDelta,
    PRODUCT_SYNC_CURSOR_KEY,
    ProductSyncError,
} from '../src/offline/index'
import { fetchProductArchivePreview, syncProductsFromServer } from '../src/offline/index'
import type { ProductDeltaData, ProductDeltaPage } from '../src/offline/index'
import { FormModel } from '../src/zxform/core/index'
import { PRODUCT_ARCHIVE_DEFINITION, PRODUCT_ARCHIVE_FORM_KEY } from '../src/zxform/templates/product-archive'
import { computeVirtualWindow } from '../src/zxform/renderer/virtual-list'
import { archiveValuesFromDetail, archiveValuesToProductInfo, createEmptyArchiveValues, diffArchiveValues } from '../src/pages/products/product-archive-mapping'
import type { ProductDetail } from '../src/api/modules/products'

const APP_MOBILE_DIR = fileURLToPath(new URL('..', import.meta.url))
const TENANT = 'tenant-product'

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
        spuUnit: '提',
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
        updatedAt: '2026-12-19T00:00:00.000Z',
        units: [
            { unitName: '支', ratio: 1, isBase: true, barcode: 'U001', retailPrice: 2, wholesalePrice: 1.5, storePrice: 2, miniappPrice: 2, sortNo: 1, status: 1 },
            { unitName: '盒', ratio: 10, barcode: 'U002', retailPrice: 20, wholesalePrice: 18, storePrice: 19, miniappPrice: 19.5, sortNo: 2, status: 1 },
            { unitName: '提', ratio: 100, barcode: 'U003', retailPrice: 199, wholesalePrice: 180, storePrice: 190, miniappPrice: 195, sortNo: 3, status: 1 },
        ],
        inventory: [
            { storeId: 26, stockType: 'OFFLINE', physicalQty: 40, availableQty: 30, updatedAt: '2026-12-19T00:00:00.000Z' },
            { storeId: 29, stockType: 'OFFLINE', physicalQty: 10, availableQty: 8, updatedAt: '2026-12-19T00:00:00.000Z' },
        ],
        ...overrides,
    }
}

function makePage(changes: Array<{ action: string; skuId: number; spuId: number; data?: ProductDeltaData }>, until = '2026-12-19T00:00:00.000Z', hasMore = false): ProductDeltaPage {
    return { since: '1970-01-01T00:00:00.000Z', until, hasMore, changes, inventoryScope: 'ALL_STORES', storeId: null }
}

describe('R4 配置：manifest 启用官方 SQLite 模块（仅新增模块，无其他漂移）', () => {
    it('两个 manifest 的 app-plus.modules 均含 "SQLite": {}，既有 Barcode/Speech/Share 保留', () => {
        for (const rel of ['manifest.json', 'src/manifest.json']) {
            const json = JSON.parse(readFileSync(join(APP_MOBILE_DIR, rel), 'utf8'))
            const modules = json['app-plus'].modules
            expect(modules.SQLite, rel).toEqual({})
            expect(modules.Barcode).toEqual({})
            expect(modules.Speech).toEqual({})
            expect(modules.Share).toEqual({ description: '分享' })
            expect(json['app-plus'].splashscreen).toMatchObject({
                alwaysShowBeforeRender: false,
                waiting: false,
                autoclose: false,
            })
        }
    })
})

describe('product.archive 单模板：一份 FormDefinition 承载 N 条商品记录', () => {
    it('模板字段完整覆盖各交付字段与动态单位链', () => {
        expect(PRODUCT_ARCHIVE_DEFINITION.formKey).toBe('product.archive')
        expect(PRODUCT_ARCHIVE_DEFINITION.version).toBe(1)
        const keys = PRODUCT_ARCHIVE_DEFINITION.sections.flatMap((section) => section.fields.map((field) => field.key))
        for (const key of [
            'spuId', 'skuId', 'spuName', 'skuName', 'skuCode', 'categoryId', 'categoryName', 'brandName', 'origin', 'specs',
            'alcoholContent', 'mainImage', 'status', 'traceEnabled', 'updatedAt', 'barcode', 'boxBarcode', 'baseUnit', 'boxUnit',
            'boxRatio', 'volume', 'packaging', 'temperature', 'retailPrice', 'wholesalePrice', 'costPrice', 'miniappPrice',
            'storePrice', 'availableQty', 'warningThreshold', 'units', 'mainUnit', 'spuCode', 'skuStatus', 'enabled',
            'shelfLifeOn', 'batchOn', 'isNew', 'isRecommend', 'createdAt', 'saleChannels', 'marketingTags',
        ]) {
            expect(keys, `缺少模板字段 ${key}`).toContain(key)
        }
        const unitsField = PRODUCT_ARCHIVE_DEFINITION.sections.flatMap((s) => s.fields).find((f) => f.key === 'units')
        expect(unitsField?.type).toBe('unitChain')
    })

    it('同一模板对象承载多条商品记录：模型共享 definition、值互不干扰', () => {
        const valuesA = productArchiveValuesFromDelta(makeDelta({ skuId: 101, spuName: '商品A' }))
        const valuesB = productArchiveValuesFromDelta(makeDelta({ skuId: 102, spuName: '商品B' }))
        const modelA = new FormModel({ definition: PRODUCT_ARCHIVE_DEFINITION, tenantId: TENANT, localId: productLocalId(101), values: valuesA })
        const modelB = new FormModel({ definition: PRODUCT_ARCHIVE_DEFINITION, tenantId: TENANT, localId: productLocalId(102), values: valuesB })
        expect(modelA.definition).toBe(PRODUCT_ARCHIVE_DEFINITION)
        expect(modelB.definition).toBe(PRODUCT_ARCHIVE_DEFINITION)
        modelA.setValue('spuName', '只改A')
        expect(modelB.getValue('spuName')).toBe('商品B')
        expect(PRODUCT_ARCHIVE_DEFINITION.sections.length).toBe(8)
    })

    it('1 万条商品记录不一次性生成全部结构：单模板 + 虚拟窗口只渲染少量行', () => {
        const win = computeVirtualWindow({ total: 10000, itemHeight: 96, viewportHeight: 560, scrollTop: 96 * 3000, overscan: 4 })
        expect(win.visibleCount).toBeLessThan(20)
        expect(win.totalHeight).toBe(960000)
        expect(win.startIndex).toBeGreaterThan(2990)
        // 单模板定义只有一份对象；不随商品数量复制
        expect(new Set([PRODUCT_ARCHIVE_DEFINITION, PRODUCT_ARCHIVE_DEFINITION]).size).toBe(1)
    })
})

describe('商品离线数据层：增量写入 / 完整字段 / 单位链 / 库存 / 查询 / 精确条码 / 冲突 / 租户', () => {
    let db: NodeSqliteTestDb
    beforeEach(async () => {
        db = (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
    })
    afterEach(async () => {
        await db.close()
    })

    it('applyProductDeltaPage：写入 SPU/SKU/完整单位链（含单位条码/价格档）/库存快照 + product.archive 记录', async () => {
        const summary = await applyProductDeltaPage(db, TENANT, makePage([{ action: 'UPDATE', skuId: 101, spuId: 11, data: makeDelta() }]))
        expect(summary).toMatchObject({ changes: 1, applied: 1, conflicts: 0, deleted: 0, cursor: '2026-12-19T00:00:00.000Z' })
        const record = await getProductArchiveRecord(db, TENANT, productLocalId(101))
        expect(record).not.toBeNull()
        const v = record!.values
        expect(v).toMatchObject({
            spuId: 11, skuId: 101, spuName: '测试商品', skuName: '规格A', skuCode: 'SKU-101', categoryId: 3,
            categoryName: '白酒', brandName: '测试品牌', origin: '贵州', specs: '500ml*6', alcoholContent: '52%vol',
            mainImage: 'https://img.example/main.png', status: 'ON_SALE', skuStatus: 1, spuStatus: 'ON_SALE',
            enabled: true, traceEnabled: true, updatedAt: '2026-12-19T00:00:00.000Z',
            barcode: '6900000000017', boxBarcode: 'U003', baseUnit: '支', boxUnit: '提', boxRatio: 100, volume: '500ml',
            packaging: '盒装', temperature: 'NORMAL', retailPrice: 199, wholesalePrice: 180, costPrice: 120,
            miniappPrice: 195, storePrice: 190, availableQty: 30, warningThreshold: 5, mainUnit: '提',
            mainUnitSource: 'spuUnit',
        })
        const units = v.units as Array<Record<string, unknown>>
        expect(units.map((u) => u.name)).toEqual(['支', '盒', '提'])
        expect(units.map((u) => u.barcode)).toEqual(['U001', 'U002', 'U003'])
        expect(units[0].isBase).toBe(true)
        expect(units[2].isMain).toBe(true)
        expect(units[1].isMain).toBe(false)
        expect(units[2].priceTiers).toMatchObject({ retail: 199, wholesale: 180, store: 190, miniapp: 195 })
        expect(record!.status).toBe('synced')
        // 归一化表：SPU/SKU/单位链/库存
        const spu = await db.query<any>('SELECT * FROM zx_product_spu WHERE tenant_id = ? AND spu_id = 11', [TENANT])
        expect(spu[0]).toMatchObject({ name: '测试商品', brand: '测试品牌', origin: '贵州', main_image: 'https://img.example/main.png', specs: '500ml*6', alcohol_content: '52%vol' })
        const sku = await db.query<any>('SELECT * FROM zx_product_sku WHERE tenant_id = ? AND sku_id = 101', [TENANT])
        expect(sku[0]).toMatchObject({ sku_code: 'SKU-101', barcode: '6900000000017', box_barcode: 'U003', base_unit: '支', box_unit: '提', box_ratio: 100, trace_enabled: 1, warning_threshold: 5, main_unit: '提' })
        expect(JSON.parse(sku[0].price_tiers_json)).toMatchObject({ retail: 199, wholesale: 180, cost: 120, miniapp: 195, store: 190 })
        const unitRows = await db.query<any>('SELECT * FROM zx_product_sku_unit WHERE tenant_id = ? AND sku_id = 101 ORDER BY sort_no ASC', [TENANT])
        expect(unitRows).toHaveLength(3)
        expect(unitRows.map((u) => [u.unit_name, u.unit_barcode, u.base_factor, u.is_main])).toEqual([
            ['支', 'U001', 1, 0],
            ['盒', 'U002', 10, 0],
            ['提', 'U003', 100, 1],
        ])
        const inv = await db.query<any>('SELECT * FROM zx_inventory_snapshot WHERE tenant_id = ? AND sku_id = 101 ORDER BY store_id ASC', [TENANT])
        expect(inv.map((r) => [Number(r.store_id), Number(r.available_qty)])).toEqual([[26, 30], [29, 8]])
        expect(await getProductArchiveAvailableQty(db, TENANT, 101)).toBe(38)
    })

    it('字段兼容回退：增量未带 units/inventory 时按 baseUnit/boxUnit/boxRatio 归一，并明确标记降级来源', () => {
        const values = productArchiveValuesFromDelta(makeDelta({ units: undefined, inventory: undefined, spuUnit: undefined, skuId: 201, boxUnit: '箱', boxRatio: 24, baseUnit: '瓶' }))
        const units = values.units as Array<Record<string, unknown>>
        expect(units.map((u) => [u.name, u.baseFactor, u.isBase, u.isMain])).toEqual([
            ['瓶', 1, true, true],
            ['箱', 24, false, false],
        ])
        expect(values.mainUnit).toBe('瓶')
        expect(values.mainUnitSource).toBe('legacy-unit-fallback')
    })

    it('R3 主单位读取真实 spuUnit 配置：主单位可为中间单位，不按数组位置/大小推断', () => {
        const mid = productArchiveValuesFromDelta(makeDelta({ spuUnit: '盒', baseUnit: '支', boxUnit: '提' }))
        expect(mid.mainUnit).toBe('盒')
        expect(mid.mainUnitSource).toBe('spuUnit')
        expect((mid.units as Array<Record<string, unknown>>).map((u) => [u.name, u.isMain])).toEqual([
            ['支', false],
            ['盒', true],
            ['提', false],
        ])
        const reversed = productArchiveValuesFromDelta(makeDelta({
            spuUnit: '支',
            units: [
                { unitName: '提', ratio: 100, isBase: false, barcode: 'U3' },
                { unitName: '盒', ratio: 10, isBase: false, barcode: 'U2' },
                { unitName: '支', ratio: 1, isBase: true, barcode: 'U1' },
            ],
        }))
        expect(reversed.mainUnit).toBe('支')
        expect((reversed.units as Array<Record<string, unknown>>).map((u) => [u.name, u.isMain])).toEqual([
            ['提', false],
            ['盒', false],
            ['支', true],
        ])
    })

    it('同步适配：按 since/until/hasMore 游标翻页，持久化游标，形状非法 fail-closed', async () => {
        const calls: Array<{ since: string; pageSize: number }> = []
        const page1 = makePage([{ action: 'UPDATE', skuId: 101, spuId: 11, data: makeDelta() }], '2026-12-19T00:00:01.000Z', true)
        const page2 = makePage([{ action: 'UPDATE', skuId: 102, spuId: 12, data: makeDelta({ skuId: 102, spuId: 12, skuName: '规格B', barcode: '6900000000024', spuName: '商品B' }) }], '2026-12-19T00:00:02.000Z', false)
        const result = await syncProductArchiveDelta(db, TENANT, {
            pageSize: 2,
            fetchPage: async (params) => {
                calls.push({ since: params.since, pageSize: params.pageSize })
                return params.since === '2026-12-19T00:00:01.000Z' ? page2 : page1
            },
        })
        expect(calls.map((c) => c.since)).toEqual(['1970-01-01T00:00:00.000Z', '2026-12-19T00:00:01.000Z'])
        expect(calls.map((c) => c.pageSize)).toEqual([2, 2])
        expect(result).toMatchObject({ pages: 2, applied: 2, deleted: 0, conflicts: 0, cursor: '2026-12-19T00:00:02.000Z' })
        expect(await getSyncCursor(db, TENANT, PRODUCT_SYNC_CURSOR_KEY)).toBe('2026-12-19T00:00:02.000Z')
        expect(await countProductArchiveRecords(db, TENANT)).toBe(2)
        // 第二次同步从持久化游标续传
        const secondCalls: string[] = []
        await syncProductArchiveDelta(db, TENANT, {
            fetchPage: async (params) => {
                secondCalls.push(params.since)
                return makePage([], params.since, false)
            },
        })
        expect(secondCalls).toEqual(['2026-12-19T00:00:02.000Z'])
        await expect(
            syncProductArchiveDelta(db, TENANT, { fetchPage: async () => ({}) as never }),
        ).rejects.toBeInstanceOf(ProductSyncError)
    })

    it('离线查询：列表分页 / 关键字 / 分类过滤 / 计数', async () => {
        await applyProductDeltaPage(db, TENANT, makePage([
            { action: 'UPDATE', skuId: 101, spuId: 11, data: makeDelta({ skuId: 101, spuId: 11, spuName: '茅台迎宾', barcode: '6900000000017', categoryId: 3 }) },
            { action: 'UPDATE', skuId: 102, spuId: 12, data: makeDelta({ skuId: 102, spuId: 12, spuName: '五粮液', barcode: '6900000000024', categoryId: 4 }) },
            { action: 'UPDATE', skuId: 103, spuId: 13, data: makeDelta({ skuId: 103, spuId: 13, spuName: '青岛啤酒', barcode: '6900000000031', categoryId: 3, brandName: '青岛' }) },
        ]))
        expect(await countProductArchiveRecords(db, TENANT)).toBe(3)
        expect((await listProductArchiveRecords(db, TENANT)).length).toBe(3)
        expect((await listProductArchiveRecords(db, TENANT, { keyword: '五粮' })).map((r) => r.values.spuName)).toEqual(['五粮液'])
        expect((await listProductArchiveRecords(db, TENANT, { keyword: '6900000000031' })).map((r) => r.values.spuName)).toEqual(['青岛啤酒'])
        expect((await listProductArchiveRecords(db, TENANT, { categoryId: 3 })).length).toBe(2)
        expect((await listProductArchiveRecords(db, TENANT, { limit: 1, offset: 1 })).length).toBe(1)
    })

    it('条码精确查找：SKU 条码 / 箱条码 / 单位条码命中；部分串、名称、SKU 编码不兜底；租户隔离', async () => {
        await applyProductDeltaPage(db, TENANT, makePage([{ action: 'UPDATE', skuId: 101, spuId: 11, data: makeDelta() }]))
        expect((await findProductArchiveByBarcode(db, TENANT, '6900000000017'))?.values.skuId).toBe(101)
        expect((await findProductArchiveByBarcode(db, TENANT, 'U003'))?.values.skuId).toBe(101)
        expect((await findProductArchiveByBarcode(db, TENANT, 'U002'))?.values.skuId).toBe(101)
        // 模糊/部分串不得命中
        expect(await findProductArchiveByBarcode(db, TENANT, '690000000001')).toBeNull()
        expect(await findProductArchiveByBarcode(db, TENANT, 'U00')).toBeNull()
        // 名称/SKU 编码不得兜底
        expect(await findProductArchiveByBarcode(db, TENANT, '测试商品')).toBeNull()
        expect(await findProductArchiveByBarcode(db, TENANT, 'SKU-101')).toBeNull()
        // 其他租户读不到
        expect(await findProductArchiveByBarcode(db, 'tenant-other', '6900000000017')).toBeNull()
        expect(await getProductArchiveRecord(db, 'tenant-other', productLocalId(101))).toBeNull()
        expect((await listProductArchiveRecords(db, 'tenant-other')).length).toBe(0)
    })

    it('本地编辑保存：通过模板校验并更新归一化表；expectedServerUpdatedAt 不一致即冲突且不覆盖', async () => {
        await applyProductDeltaPage(db, TENANT, makePage([{ action: 'UPDATE', skuId: 101, spuId: 11, data: makeDelta() }]))
        const okResult = await saveProductArchiveLocalEdit(db, TENANT, productLocalId(101), {
            values: { spuName: '本地改名', retailPrice: 188, boxBarcode: 'U003' },
            expectedServerUpdatedAt: '2026-12-19T00:00:00.000Z',
        })
        expect(okResult.ok).toBe(true)
        expect(okResult.record?.status).toBe('draft')
        expect(okResult.record?.values.spuName).toBe('本地改名')
        expect((okResult.record?.values._sync as any).localDirty).toBe(true)
        const sku = await db.query<any>('SELECT * FROM zx_product_sku WHERE tenant_id = ? AND sku_id = 101', [TENANT])
        expect(Number(sku[0].price)).toBe(188)
        const spu = await db.query<any>('SELECT * FROM zx_product_spu WHERE tenant_id = ? AND spu_id = 11', [TENANT])
        expect(spu[0].name).toBe('本地改名')

        // 校验失败：空名称 / 负零售价
        const emptyName = await saveProductArchiveLocalEdit(db, TENANT, productLocalId(101), { values: { spuName: '' }, expectedServerUpdatedAt: '2026-12-19T00:00:00.000Z' })
        expect(emptyName.ok).toBe(false)
        expect(emptyName.code).toBe('VALIDATION')
        expect(emptyName.errors?.spuName?.length).toBeGreaterThan(0)
        const negative = await saveProductArchiveLocalEdit(db, TENANT, productLocalId(101), { values: { retailPrice: -1 }, expectedServerUpdatedAt: '2026-12-19T00:00:00.000Z' })
        expect(negative.ok).toBe(false)
        expect(negative.errors?.retailPrice?.length).toBeGreaterThan(0)

        // 服务端已更新（更新时间变化）→ 本地编辑基于旧基线必须冲突，不覆盖服务端/本地值
        const before = await getProductArchiveRecord(db, TENANT, productLocalId(101))
        expect(before?.values.spuName).toBe('本地改名')
        const delta2 = makeDelta({ updatedAt: '2026-12-19T01:00:00.000Z', spuName: '服务端新名' })
        const applied = await applyProductDeltaPage(db, TENANT, makePage([{ action: 'UPDATE', skuId: 101, spuId: 11, data: delta2 }], '2026-12-19T01:00:00.000Z'))
        expect(applied.conflicts).toBe(1)
        const after = await getProductArchiveRecord(db, TENANT, productLocalId(101))
        expect(after?.status).toBe('conflict')
        expect(after?.values.spuName).toBe('本地改名')
        expect((after?.values._sync as any).conflict.code).toBe('PRODUCT_CHANGED')
        const conflicts = await listConflicts(db, TENANT, 'open')
        expect(conflicts.some((c) => c.conflictCode === 'PRODUCT_CHANGED')).toBe(true)
    })

    it('非脏记录被服务端更新正常覆盖；DELETE 清理归一化表与记录；STATUS_CHANGE 更新状态', async () => {
        await applyProductDeltaPage(db, TENANT, makePage([{ action: 'UPDATE', skuId: 101, spuId: 11, data: makeDelta() }]))
        const updated = await applyProductDeltaPage(db, TENANT, makePage([
            { action: 'UPDATE', skuId: 101, spuId: 11, data: makeDelta({ updatedAt: '2026-12-19T02:00:00.000Z', spuName: '服务端改名', status: 1 }) },
        ], '2026-12-19T02:00:00.000Z'))
        expect(updated.applied).toBe(1)
        expect((await getProductArchiveRecord(db, TENANT, productLocalId(101)))?.values.spuName).toBe('服务端改名')
        await applyProductDeltaPage(db, TENANT, makePage([
            { action: 'STATUS_CHANGE', skuId: 101, spuId: 11, data: makeDelta({ updatedAt: '2026-12-19T03:00:00.000Z', status: 0, spuStatus: 'OFF_SALE', spuEnabled: 0 }) },
        ], '2026-12-19T03:00:00.000Z'))
        const statusChanged = await getProductArchiveRecord(db, TENANT, productLocalId(101))
        expect(statusChanged?.values.status).toBe('OFF_SALE')
        expect(Number(statusChanged?.values.skuStatus)).toBe(0)
        const deleted = await applyProductDeltaPage(db, TENANT, makePage([{ action: 'DELETE', skuId: 101, spuId: 11 }], '2026-12-19T04:00:00.000Z'))
        expect(deleted.deleted).toBe(1)
        expect(await getProductArchiveRecord(db, TENANT, productLocalId(101))).toBeNull()
        expect((await db.query('SELECT * FROM zx_product_sku WHERE tenant_id = ? AND sku_id = 101', [TENANT])).length).toBe(0)
        expect((await db.query('SELECT * FROM zx_product_sku_unit WHERE tenant_id = ? AND sku_id = 101', [TENANT])).length).toBe(0)
        expect((await db.query('SELECT * FROM zx_inventory_snapshot WHERE tenant_id = ? AND sku_id = 101', [TENANT])).length).toBe(0)
    })

    it('租户隔离与清理：同 skuId 不同租户互不串读；clearTenantData 只清当前租户商品数据', async () => {
        await applyProductDeltaPage(db, TENANT, makePage([{ action: 'UPDATE', skuId: 101, spuId: 11, data: makeDelta({ spuName: '租户A商品' }) }]))
        await applyProductDeltaPage(db, 'tenant-b', makePage([{ action: 'UPDATE', skuId: 101, spuId: 11, data: makeDelta({ spuName: '租户B商品' }) }]))
        expect((await getProductArchiveRecord(db, TENANT, productLocalId(101)))?.values.spuName).toBe('租户A商品')
        expect((await getProductArchiveRecord(db, 'tenant-b', productLocalId(101)))?.values.spuName).toBe('租户B商品')
        expect((await findProductArchiveByBarcode(db, TENANT, '6900000000017'))?.values.spuName).toBe('租户A商品')
        expect((await findProductArchiveByBarcode(db, 'tenant-b', '6900000000017'))?.values.spuName).toBe('租户B商品')
        await clearTenantData(db, TENANT)
        for (const table of ['zx_form_record', 'zx_product_spu', 'zx_product_sku', 'zx_product_sku_unit', 'zx_inventory_snapshot']) {
            expect(await countTenantRows(db, table, TENANT), table).toBe(0)
        }
        expect(await countTenantRows(db, 'zx_form_record', 'tenant-b')).toBe(1)
        expect((await getProductArchiveRecord(db, 'tenant-b', productLocalId(101)))?.values.spuName).toBe('租户B商品')
    })

    it('schema v2：迁移到版本 2；商品扩展列与条码索引存在；重复迁移幂等', async () => {
        expect(SCHEMA_VERSION).toBe(3)
        expect(await getSchemaVersion(db)).toBe(3)
        expect((await runMigrations(db)).applied).toEqual([])
        const spuCols = (await db.query<any>('PRAGMA table_info(zx_product_spu)')).map((c) => c.name)
        expect(spuCols).toEqual(expect.arrayContaining(['main_image', 'specs', 'alcohol_content']))
        const skuCols = (await db.query<any>('PRAGMA table_info(zx_product_sku)')).map((c) => c.name)
        expect(skuCols).toEqual(expect.arrayContaining(['sku_code', 'base_unit', 'box_unit', 'box_ratio', 'price_tiers_json', 'warning_threshold', 'trace_enabled']))
        const unitCols = (await db.query<any>('PRAGMA table_info(zx_product_sku_unit)')).map((c) => c.name)
        expect(unitCols).toEqual(expect.arrayContaining(['price_tiers_json', 'sort_no', 'status']))
        const indexes = (await db.query<any>("SELECT name FROM sqlite_master WHERE type = 'index'")).map((i) => i.name)
        expect(indexes).toEqual(expect.arrayContaining(['idx_zx_product_sku_box_barcode', 'idx_zx_product_sku_unit_barcode', 'idx_zx_product_sku_barcode']))
        expect(SCHEMA_V2_STATEMENTS.length).toBeGreaterThanOrEqual(16)
    })

    it('文件库关闭重开后：商品档案与单位链/库存仍在，可按条码离线读取', async () => {
        const dir = mkdtempSync(join(tmpdir(), 'zxform-product-'))
        const file = join(dir, 'product_offline.db')
        try {
            const fileDb = createTestDb(file)
            await fileDb.open()
            await runMigrations(fileDb)
            await applyProductDeltaPage(fileDb, TENANT, makePage([{ action: 'UPDATE', skuId: 101, spuId: 11, data: makeDelta({ spuName: '持久化商品' }) }]))
            await fileDb.close()

            const reopened = createTestDb(file)
            await reopened.open()
            expect(await getSchemaVersion(reopened)).toBe(3)
            const record = await getProductArchiveRecord(reopened, TENANT, productLocalId(101))
            expect(record?.values.spuName).toBe('持久化商品')
            expect((record?.values.units as unknown[]).length).toBe(3)
            expect((await findProductArchiveByBarcode(reopened, TENANT, 'U003'))?.values.skuName).toBe('规格A')
            await reopened.close()
        } finally {
            try {
                rmSync(dir, { recursive: true, force: true })
            } catch {
                /* ignore */
            }
        }
    })
})

describe('R1 运行时接线：真实调用 A2 增量并落 SQLite / 预览明确标记非离线', () => {
    let db: NodeSqliteTestDb
    beforeEach(async () => {
        db = (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
    })
    afterEach(async () => {
        await db.close()
    })

    it('syncProductsFromServer：经 fetcher 拉增量 → 写 SQLite 商品/单位链/库存 → 游标持久化', async () => {
        const calls: string[] = []
        const page: ProductDeltaPage = makePage([
            { action: 'UPDATE', skuId: 101, spuId: 11, data: makeDelta({ spuUnit: '盒' }) },
        ], '2026-12-19T00:00:10.000Z')
        const result = await syncProductsFromServer(db, TENANT, {
            fetchPage: async (params) => {
                calls.push(params.since)
                return page
            },
        })
        expect(calls).toEqual(['1970-01-01T00:00:00.000Z'])
        expect(result).toMatchObject({ applied: 1, pages: 1, cursor: '2026-12-19T00:00:10.000Z' })
        expect(await getSyncCursor(db, TENANT, PRODUCT_SYNC_CURSOR_KEY)).toBe('2026-12-19T00:00:10.000Z')
        const record = await getProductArchiveRecord(db, TENANT, productLocalId(101))
        expect(record?.values.mainUnit).toBe('盒')
        expect(record?.values.units).toHaveLength(3)
    })

    it('fetchProductArchivePreview：无 SQLite 时仍走同一 A2 增量归一（内存预览，DELETE 生效，不落库）', async () => {
        const pages: ProductDeltaPage[] = [
            makePage([
                { action: 'UPDATE', skuId: 101, spuId: 11, data: makeDelta({ spuUnit: '盒' }) },
                { action: 'UPDATE', skuId: 102, spuId: 12, data: makeDelta({ skuId: 102, spuId: 12, spuUnit: '提' }) },
            ], '2026-12-19T00:00:01.000Z', true),
            makePage([{ action: 'DELETE', skuId: 102, spuId: 12 }], '2026-12-19T00:00:02.000Z', false),
        ]
        let index = 0
        const records = await fetchProductArchivePreview({ fetchPage: async () => pages[index++] })
        expect(records.map((r) => r.values.skuId)).toEqual([101])
        expect(records[0].values.mainUnit).toBe('盒')
        expect(records[0].values.units).toHaveLength(3)
        expect(await countProductArchiveRecords(db, TENANT)).toBe(0)
    })

    it('运行时生产 fetcher 真调用 syncApi.getProductsDelta（源码约束）', () => {
        const runtime = readFileSync(join(APP_MOBILE_DIR, 'src/offline/sync/product-runtime.ts'), 'utf8')
        expect(runtime).toContain("from '@/api/modules/sync'")
        expect(runtime).toContain('syncApi.getProductsDelta')
        expect(runtime).toContain('syncProductArchiveDelta')
        expect(runtime).toContain('since: params.since')
        expect(runtime).toContain('pageSize: params.pageSize')
        expect(runtime).toContain('storeId: params.storeId')
    })
})

describe('R2/R3 完整字段与权威主单位：详情映射 → SQLite 落库 → 读回', () => {
    function makeDetail(overrides: Partial<ProductDetail> = {}): ProductDetail {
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
            marketingTags: ['新品'],
            saleChannels: ['STORE_RETAIL'],
            createdAt: '2026-12-18T00:00:00.000Z',
            updatedAt: '2026-12-19T00:00:00.000Z',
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
            }],
            ...overrides,
        }
    }

    it('主单位为中间单位「盒」：详情映射 → cacheProductArchiveValues → SQLite 读回完整单位链/条码/价格档/列表字段', async () => {
        const db = (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
        try {
            const detail = makeDetail()
            const values = archiveValuesFromDetail(detail)
            expect(values.mainUnit).toBe('盒')
            expect(values.mainUnitSource).toBe('spuUnit')
            expect(values.unitSource).toBe('spu-units')
            expect((values.units as Array<Record<string, any>>).map((u) => [u.name, u.isBase, u.isMain, u.barcode])).toEqual([
                ['支', true, false, 'U001'],
                ['盒', false, true, 'U002'],
                ['提', false, false, 'U003'],
            ])
            expect((values.units as Array<Record<string, any>>)[1].priceTiers).toEqual({ retail: 20, wholesale: 18, miniapp: 19.5, store: 19 })
            await cacheProductArchiveValues(db, TENANT, values)
            const record = await getProductArchiveRecord(db, TENANT, productLocalId(101))
            expect(record?.values.mainUnit).toBe('盒')
            expect(record?.values.mainUnitSource).toBe('spuUnit')
            expect((record?.values.units as Array<Record<string, any>>).map((u) => u.barcode)).toEqual(['U001', 'U002', 'U003'])
            const skuRow = await db.query<any>('SELECT * FROM zx_product_sku WHERE tenant_id = ? AND sku_id = 101', [TENANT])
            expect(skuRow[0].main_unit).toBe('盒')
            const unitRows = await db.query<any>('SELECT * FROM zx_product_sku_unit WHERE tenant_id = ? AND sku_id = 101 ORDER BY sort_no ASC', [TENANT])
            expect(unitRows.map((u) => [u.unit_name, u.unit_barcode, u.is_base, u.is_main])).toEqual([
                ['支', 'U001', 1, 0],
                ['盒', 'U002', 0, 1],
                ['提', 'U003', 0, 0],
            ])
            expect((await findProductArchiveByBarcode(db, TENANT, 'U002'))?.values.skuId).toBe(101)
            const info = archiveValuesToProductInfo(record!.values as Record<string, unknown>)
            expect(info).toMatchObject({ skuId: 101, spuId: 11, mainUnit: '盒', baseUnit: '支', boxUnit: '提', boxRatio: 100 })
            expect(info.units).toHaveLength(3)
            expect(info.units?.[1]).toMatchObject({ name: '盒', barcode: 'U002', isMain: true })
            expect(info.marketingTags).toEqual(['新品'])
            expect(info.saleChannels).toEqual(['STORE_RETAIL'])
        } finally {
            await db.close()
        }
    })

    it('详情接口明确缺 units[] 时才降级并标记来源（不覆盖正常 A2 units[]）', () => {
        const detail = makeDetail()
        detail.skus[0].units = []
        const values = archiveValuesFromDetail(detail)
        expect(values.unitSource).toBe('legacy-unit-fallback')
        expect(values.mainUnit).toBe('盒')
        expect((values.units as Array<Record<string, any>>).map((u) => u.name)).toEqual(['支'])
        const normal = archiveValuesFromDetail(makeDetail())
        expect(normal.unitSource).toBe('spu-units')
    })

    it('diffArchiveValues 区分基础五档价 / 主数据 / 单位增删（逐动作权限门判据）', () => {
        const base = createEmptyArchiveValues()
        base.retailPrice = 10
        base.units = [{ name: '支', baseFactor: 1, isBase: true, priceTiers: { retail: 10 } }]
        expect(diffArchiveValues(base, { ...base, retailPrice: 12 })).toMatchObject({ basePriceChanged: true, dataChanged: false, any: true })
        expect(diffArchiveValues(base, { ...base, spuName: '改名' })).toMatchObject({ basePriceChanged: false, dataChanged: true, any: true })
        const added = { ...base, units: [...(base.units as any[]), { name: '盒', baseFactor: 10, priceTiers: { retail: 100 } }] }
        expect(diffArchiveValues(base, added)).toMatchObject({ addedUnits: true, removedUnits: false, dataChanged: true })
        const removed = { ...base, units: [] }
        expect(diffArchiveValues(base, removed)).toMatchObject({ addedUnits: false, removedUnits: true, dataChanged: true })
    })
})

describe('R5 商品列表/详情主渲染路径：ZXForm 原生组件（非附加展示区）', () => {
    const readSrc = (rel: string) => readFileSync(join(APP_MOBILE_DIR, rel), 'utf8')
    const products = readSrc('src/pages/products/products.vue')
    const detail = readSrc('src/pages/products/product-detail.vue')
    const card = readSrc('src/pages/products/components/ZxProductArchiveCard.vue')
    const editor = readSrc('src/pages/products/components/ZxProductArchiveDetail.vue')
    const mapping = readSrc('src/pages/products/product-archive-mapping.ts')
    const repo = readSrc('src/offline/repositories/product-archive.ts')
    const template = readSrc('src/zxform/templates/product-archive.ts')
    const outbox = readSrc('src/offline/sync/product-outbox.ts')

    it('products.vue：列表卡片由 product.archive 驱动 ZXProductArchiveCard 渲染，增量同步真实接入，无旧 DTO 缓存', () => {
        expect(products).toContain("import ZxProductArchiveCard from './components/ZxProductArchiveCard.vue'")
        expect(products).toContain('<ZxProductArchiveCard')
        expect(products).toContain(':record="item.archiveRecord"')
        expect(products).toContain('const syncResult = await syncProductsFromServer(db, tenantId)')
        expect(products).toContain('fetchProductArchivePreview')
        expect(products).toContain('await flushProductOutbox(db, tenantId)')
        expect(products).toContain('getProductOutboxStatus')
        expect(products).toContain('<ZxFormStateBanner')
        expect(products).not.toContain('archiveUnitsOf')
        expect(products).not.toContain('productInfoToArchiveValues')
        expect(products).not.toContain('cacheProductsOffline')
        expect(products).not.toContain('copiedProductTemplates')
        expect(products).not.toMatch(/productsApi\.list\(/)
        expect(products).toContain('computeVirtualWindow')
        expect(products).toContain('renderedProducts')
        expect(products).toContain(':key="item.id"')
        expect(products).toContain('@tap="onProductTap(item)"')
        expect(products).toContain('goDetail(product.spuId)')
        expect(products).toContain('goDetail(matched.spuId)')
        expect(products).toContain('function priceForCustomer')
        expect(products).toContain('pickedAmount = computed')
        expect(products).toContain('<header-add-button')
        expect(products).toContain('<app-tab-bar')
        expect(products).not.toContain('<web-view')
        expect(products).not.toContain('<iframe')
    })

    it('ZxProductArchiveCard.vue：用 product.archive 模板构建 FormModel/FormView 渲染商品卡片', () => {
        expect(card).toContain('PRODUCT_ARCHIVE_DEFINITION')
        expect(card).toContain('new FormModel(')
        expect(card).toContain('buildFormView(')
        expect(card).toContain('data-zxform-component="ZxProductArchiveCard"')
        expect(card).toContain(':data-zxform-template="templateTag"')
        expect(card).toContain('class="product-card"')
        expect(card).toContain('fields.spuName')
        expect(card).not.toContain('v-for="item in visibleProducts"')
    })

    it('product-detail.vue：主渲染为 ZxProductArchiveDetail（product.archive）而非附加 ZxFormHost；保存走本地 outbox 闭环', () => {
        expect(detail).toContain("import ZxProductArchiveDetail from './components/ZxProductArchiveDetail.vue'")
        expect(detail).toContain('<ZxProductArchiveDetail')
        expect(detail).toContain(':model="archiveModel"')
        expect(detail).toContain('PRODUCT_ARCHIVE_DEFINITION')
        expect(detail).toContain('archiveModel')
        expect(detail).toContain('saveProductArchiveLocalEdit')
        expect(detail).toContain('const enq = await enqueueProductArchiveUpdate(db, tenantId, saveResult.record)')
        expect(detail).toContain('await flushProductOutbox(db, tenantId, { submit: productSubmitter })')
        expect(detail).toContain('getProductOutboxStatus')
        expect(detail).toContain('const result = await syncProductsFromServer(db, tenantId)')
        expect(detail).toContain('<ZxFormStateBanner')
        expect(detail).not.toContain('<ZxFormHost')
        expect(detail).not.toContain('onArchiveSubmit')
        expect(detail).toContain("const gateGoodsCreate = buttonGate(['goods:create'])")
        expect(detail).toContain("const gateGoodsEdit = buttonGate(['goods:edit'])")
        expect(detail).toContain("const gateGoodsPrice = buttonGate(['goods:price'])")
        expect(detail).toContain("const gateGoodsDelete = buttonGate(['goods:delete'])")
        expect(detail).toContain('function gateOrHint')
        expect(detail).toContain('var(--zx-skeleton-shimmer-duration, 1200ms)')
        expect(detail).toContain('var(--zx-skeleton-fade-duration, 180ms)')
        expect(detail).not.toContain('<web-view')
    })

    it('ZxProductArchiveDetail.vue：薄壳由 product.archive 模板字段驱动通用 ZxFormSection/ZxFormField/ZxFormUnitChain（无逐字段模板、无页面专属表单 SCSS）', () => {
        const section = readSrc('src/zxform/renderer/ZxFormSection.vue')
        const field = readSrc('src/zxform/renderer/ZxFormField.vue')
        const unitChain = readSrc('src/zxform/renderer/ZxFormUnitChain.vue')
        const sharedScss = readSrc('src/zxform/renderer/zxform-archive-fields.scss')
        const bridge = readSrc('src/pages/products/product-archive-bridge.ts')
        // 页面是薄壳：只循环模板分区，调用通用渲染组件
        expect(editor).toContain('import ZxFormSection')
        expect(editor).toContain('<ZxFormSection')
        expect(editor).toContain('v-for="section in view.sections"')
        expect(editor).toContain(':section="section"')
        expect(editor).toContain(':bridge="bridge"')
        expect(editor).toContain('data-zxform-component="ZxProductArchiveDetail"')
        expect(editor).toContain(':data-zxform-template="templateTag"')
        expect(editor).toContain('buildFormView(props.model)')
        expect(editor).toContain('PRODUCT_ARCHIVE_DEFINITION')
        expect(editor).toContain('zxf-fields')
        // 页面不得再逐字段手写渲染器
        expect(editor).not.toContain('hasSection(')
        expect(editor).not.toContain('hasField(')
        expect(editor).not.toContain("onSubRatioFocus(i, 'a')")
        expect(editor).not.toContain('onPriceFocus(row.key)')
        expect(editor).not.toContain('product-detail.scss')
        expect(editor).not.toContain('localStorage')
        expect(editor).not.toContain('<web-view')
        expect(editor).not.toContain('<iframe')
        // 通用层承载字段渲染与共享样式
        expect(section).toContain('ZxFormField')
        expect(section).toContain('ZxFormUnitChain')
        expect(section).toContain("@import './zxform-archive-fields.scss'")
        expect(field).toContain("field.type === 'priceMatrix'")
        expect(field).toContain("field.type === 'image'")
        expect(field).toContain("field.type === 'chips'")
        expect(unitChain).toContain('rich')
        expect(sharedScss).toContain('.zxf-fields')
        // 业务逻辑保留在字段桥接器（字段扩展），不在页面模板里
        expect(bridge).toContain('function onSubRatioFocus')
        expect(bridge).toContain('SYSTEM_PRICE_TYPES')
        expect(bridge).toContain('function unitFactor')
    })

    it('R2/R3 映射：详情映射使用真实 units[]/价格档/条码，主单位读 d.unit，不按数组位置/大小推断', () => {
        expect(mapping).toContain('skuItem.units')
        expect(mapping).toContain('priceTiers')
        expect(mapping).toContain('barcode')
        expect(mapping).toContain('d.unit')
        expect(mapping).not.toContain('index === list.length - 1')
        expect(mapping).not.toContain('list.length - 1')
        expect(mapping).not.toContain('archiveUnitsOf')
        expect(mapping).toContain('legacy-unit-fallback')
        expect(mapping).toContain('unitSource')
    })

    it('离线仓库真实走 SQLite：无 localStorage 假离线；条码仅精确匹配（无 LIKE/无名称兜底）；单位链动态', () => {
        expect(repo).not.toMatch(/localStorage\s*\./)
        expect(repo).not.toMatch(/uni\.setStorageSync\s*\(/)
        expect(repo).toContain('barcode = ? OR box_barcode = ?')
        expect(repo).toContain('unit_barcode = ?')
        expect(repo).not.toMatch(/LIKE\s+\?/i)
        expect(repo).toContain("assertTenantOwnership(skuRows[0].tenant_id, tenant)")
        expect(template).toContain("type: 'unitChain'")
        expect(template).not.toContain("name: '瓶'")
        expect(template).not.toContain("name: '箱'")
        expect(template).not.toContain('6900000000017')
        expect(repo).toContain('zx_product_sku_unit')
        expect(repo).toContain('price_tiers_json')
        expect(repo).toContain('main_unit')
        expect(repo).toContain('locked_qty')
    })

    it('R4 outbox 闭环：真实商品更新接口 + 冲突判定 + 失败/冲突状态 + 不伪造已同步', () => {
        expect(outbox).toContain('getProductDetail')
        expect(outbox).toContain("from '@/api/modules/products'")
        expect(outbox).toContain('updateProduct(')
        expect(outbox).toContain('updateSkuPrice(')
        expect(outbox).toContain('updateSku(')
        expect(outbox).toContain('updateSkuBarcode(')
        expect(outbox).toContain('addSkuUnit(')
        expect(outbox).toContain('updateSkuUnit(')
        expect(outbox).toContain('deleteSkuUnit(')
        expect(outbox).toContain('enqueueOutbox(')
        expect(outbox).toContain('flushOutbox(')
        expect(outbox).toContain('markProductArchiveSynced(')
        expect(outbox).toContain("conflictCode: 'PRODUCT_CHANGED'")
        expect(outbox).toContain('OUTBOX_SERVER_IDEMPOTENCY_VERIFIED')
        expect(repo).toContain('markProductArchiveSynced')
        expect(products).toContain('flushProductOutbox')
        expect(detail).toContain('enqueueProductArchiveUpdate')
        expect(detail).toContain('flushProductOutbox')
        expect(detail).toContain('已保存到本地')
        expect(detail).toContain('经服务端确认同步')
    })
})
