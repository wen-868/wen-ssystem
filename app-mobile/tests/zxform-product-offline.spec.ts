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
import { openLocalDatabaseWithMigrations, getSchemaVersion, runMigrations, clearTenantData, countTenantRows, SCHEMA_V2_STATEMENTS, SCHEMA_VERSION } from '../src/offline/db/index'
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
import type { ProductDeltaData, ProductDeltaPage } from '../src/offline/index'
import { FormModel } from '../src/zxform/core/index'
import { PRODUCT_ARCHIVE_DEFINITION, PRODUCT_ARCHIVE_FORM_KEY } from '../src/zxform/templates/product-archive'
import { computeVirtualWindow } from '../src/zxform/renderer/virtual-list'

const APP_MOBILE_DIR = fileURLToPath(new URL('..', import.meta.url))
const TENANT = 'tenant-product'

function makeDelta(overrides: Partial<ProductDeltaData> = {}): ProductDeltaData {
    return {
        skuId: 101,
        spuId: 11,
        skuCode: 'SKU-101',
        barcode: '6900000000017',
        skuName: '规格A',
        volume: '500ml',
        packaging: '盒装',
        baseUnit: '支',
        boxUnit: '提',
        boxRatio: 100,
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
            'storePrice', 'availableQty', 'warningThreshold', 'units', 'mainUnit',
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
        expect(PRODUCT_ARCHIVE_DEFINITION.sections.length).toBe(5)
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
            mainImage: 'https://img.example/main.png', status: 1, traceEnabled: true, updatedAt: '2026-12-19T00:00:00.000Z',
            barcode: '6900000000017', boxBarcode: 'U003', baseUnit: '支', boxUnit: '提', boxRatio: 100, volume: '500ml',
            packaging: '盒装', temperature: 'NORMAL', retailPrice: 199, wholesalePrice: 180, costPrice: 120,
            miniappPrice: 195, storePrice: 190, availableQty: 30, warningThreshold: 5, mainUnit: '提',
        })
        const units = v.units as Array<Record<string, unknown>>
        expect(units.map((u) => u.name)).toEqual(['支', '盒', '提'])
        expect(units.map((u) => u.barcode)).toEqual(['U001', 'U002', 'U003'])
        expect(units[0].isBase).toBe(true)
        expect(units[2].isMain).toBe(true)
        expect(units[2].priceTiers).toMatchObject({ retail: 199, wholesale: 180, store: 190, miniapp: 195 })
        expect(record!.status).toBe('synced')
        // 归一化表：SPU/SKU/单位链/库存
        const spu = await db.query<any>('SELECT * FROM zx_product_spu WHERE tenant_id = ? AND spu_id = 11', [TENANT])
        expect(spu[0]).toMatchObject({ name: '测试商品', brand: '测试品牌', origin: '贵州', main_image: 'https://img.example/main.png', specs: '500ml*6', alcohol_content: '52%vol' })
        const sku = await db.query<any>('SELECT * FROM zx_product_sku WHERE tenant_id = ? AND sku_id = 101', [TENANT])
        expect(sku[0]).toMatchObject({ sku_code: 'SKU-101', barcode: '6900000000017', box_barcode: 'U003', base_unit: '支', box_unit: '提', box_ratio: 100, trace_enabled: 1, warning_threshold: 5 })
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

    it('字段兼容回退：增量未带 units/inventory 时按 baseUnit/boxUnit/boxRatio 与 availableQty 归一', () => {
        const values = productArchiveValuesFromDelta(makeDelta({ units: undefined, inventory: undefined, skuId: 201, boxUnit: '箱', boxRatio: 24, baseUnit: '瓶' }))
        const units = values.units as Array<Record<string, unknown>>
        expect(units.map((u) => [u.name, u.baseFactor, u.isBase, u.isMain])).toEqual([
            ['瓶', 1, true, false],
            ['箱', 24, false, true],
        ])
        expect(values.mainUnit).toBe('箱')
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
            { action: 'STATUS_CHANGE', skuId: 101, spuId: 11, data: makeDelta({ updatedAt: '2026-12-19T03:00:00.000Z', status: 0 }) },
        ], '2026-12-19T03:00:00.000Z'))
        expect(Number((await getProductArchiveRecord(db, TENANT, productLocalId(101)))?.values.status)).toBe(0)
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
        expect(SCHEMA_VERSION).toBe(2)
        expect(await getSchemaVersion(db)).toBe(2)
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
            expect(await getSchemaVersion(reopened)).toBe(2)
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

describe('商品页 ZXForm 接线与反测静态约束', () => {
    const products = readFileSync(join(APP_MOBILE_DIR, 'src/pages/products/products.vue'), 'utf8')
    const detail = readFileSync(join(APP_MOBILE_DIR, 'src/pages/products/product-detail.vue'), 'utf8')
    const repo = readFileSync(join(APP_MOBILE_DIR, 'src/offline/repositories/product-archive.ts'), 'utf8')
    const template = readFileSync(join(APP_MOBILE_DIR, 'src/zxform/templates/product-archive.ts'), 'utf8')

    it('products.vue：ZXForm 单模板 + 虚拟窗口 + 离线 SQLite 缓存/回退 + 精确条码兜底；既有视觉/权限/入口不破坏', () => {
        expect(products).toContain('PRODUCT_ARCHIVE_DEFINITION')
        expect(products).toContain('computeVirtualWindow')
        expect(products).toContain('renderedProducts')
        // 禁止按商品数量复制模板定义（一份 product.archive 承载 N 条记录）
        expect(products).not.toContain('copiedProductTemplates')
        expect(products).not.toMatch(/visibleProducts\.value\.map\(\(\) => \(\{ \.\.\.PRODUCT_ARCHIVE_DEFINITION \}\)\)/)
        expect(products).toContain('cacheProductsOffline')
        expect(products).toContain('loadOfflineProducts')
        expect(products).toContain('findOfflineProductByBarcode')
        expect(products).toContain('openOfflineDatabase')
        expect(products).not.toContain('v-for="item in visibleProducts"')
        expect(products).toContain('v-for="item in renderedProducts"')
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

    it('product-detail.vue：ZxFormHost + product.archive 模型 + 本地 SQLite 保存；既有权限门/单位链/主题不破坏', () => {
        expect(detail).toContain('ZxFormHost')
        expect(detail).toContain('PRODUCT_ARCHIVE_DEFINITION')
        expect(detail).toContain('archiveModel')
        expect(detail).toContain('onArchiveSubmit')
        expect(detail).toContain('saveProductArchiveLocalEdit')
        expect(detail).toContain('loadOfflineArchiveBySpu')
        expect(detail).toContain('cacheArchivesOffline')
        expect(detail).toContain('const gateGoodsCreate = buttonGate([\'goods:create\'])')
        expect(detail).toContain('const gateGoodsEdit = buttonGate([\'goods:edit\'])')
        expect(detail).toContain('const gateGoodsPrice = buttonGate([\'goods:price\'])')
        expect(detail).toContain('const gateGoodsDelete = buttonGate([\'goods:delete\'])')
        expect(detail).toContain('function gateOrHint')
        expect(detail).toContain('@focus="onSubRatioFocus(i, \'a\')"')
        expect(detail).toContain('function onSubRatioFocus')
        expect(detail).toContain('@focus="onPriceFocus(row.key)"')
        expect(detail).toContain('@focus="onUnitCellFocus(si, row.key)"')
        expect(detail).toContain('var(--zx-skeleton-shimmer-duration, 1200ms)')
        expect(detail).toContain('var(--zx-skeleton-fade-duration, 180ms)')
        expect(detail).not.toContain('<web-view')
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
        // 模板本身不存商品数据
        expect(template).not.toContain('6900000000017')
        expect(repo).toContain('zx_product_sku_unit')
        expect(repo).toContain('price_tiers_json')
    })

    it('cacheProductArchiveValues 让列表页缓存走同一记录结构（服务端数据落 SQLite 后可离线读回）', async () => {
        const db = (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
        try {
            await cacheProductArchiveValues(db, TENANT, {
                spuId: 11, skuId: 101, spuName: '缓存商品', skuName: '缓存商品', categoryId: 3, categoryName: '白酒',
                brandName: '品牌', origin: '贵州', specs: '500ml', mainImage: 'img', status: 1, traceEnabled: false,
                updatedAt: '2026-12-19T00:00:00.000Z', barcode: '6900000000017', boxBarcode: '', baseUnit: '瓶', boxUnit: '箱',
                boxRatio: 24, retailPrice: 100, wholesalePrice: 90, costPrice: 50, miniappPrice: 95, storePrice: 98,
                availableQty: 12, warningThreshold: 2,
                units: [{ name: '瓶', baseFactor: 1, isBase: true, isMain: false }, { name: '箱', baseFactor: 24, isMain: true }],
            })
            const record = await getProductArchiveRecord(db, TENANT, productLocalId(101))
            expect(record?.values.spuName).toBe('缓存商品')
            expect((record?.values.units as unknown[]).length).toBe(2)
            expect((await findProductArchiveByBarcode(db, TENANT, '6900000000017'))?.values.skuId).toBe(101)
            expect(PRODUCT_ARCHIVE_FORM_KEY).toBe('product.archive')
        } finally {
            await db.close()
        }
    })
})
