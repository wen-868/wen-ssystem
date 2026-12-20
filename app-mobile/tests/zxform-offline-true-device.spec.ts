/**
 * MS-MOB-ZXFORM-OFFLINE-TRUE-DEVICE-01 · 真机离线全链路验收（自动化层）
 *
 * 真实 Android 真机/APP-PLUS 运行时不可得时如实记 BLOCKED/UNVERIFIED（本文件不冒充真机通过）：
 *  - 运行时探测：无 APP-PLUS/无 plus.sqlite/无 adb 设备 → BLOCKED_UNVERIFIED；H5 previewOnly 不得冒充离线；
 *  - 自动化层（node:sqlite 真实 SQL 引擎 + 文件库关闭重开）覆盖：飞行模式冷启动可查可改可保存、
 *    杀进程重启不丢、恢复网络同幂等键只落一单、价格/库存冲突可见不静默 synced、退出/切换租户清理、
 *    1 万商品列表性能原始指标、打印/扫码关联回归、通用表单组件联动与旧键清理关联回归。
 */
import { describe, it, expect, beforeEach, afterEach, vi } from 'vitest'
import { mkdtempSync, rmSync, readFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { performance } from 'node:perf_hooks'
import { createTestDb, type NodeSqliteTestDb } from './helpers/test-db'
import {
    getSchemaVersion,
    clearTenantData,
    countTenantRows,
    TENANT_SCOPED_TABLES,
    H5PreviewDriver,
    applyProductDeltaPage,
    listProductArchiveRecords,
    countProductArchiveRecords,
    findProductArchiveByBarcode,
    getProductArchiveRecord,
    saveProductArchiveLocalEdit,
    productArchiveValuesFromDelta,
    productLocalId,
    saveFormRecord,
    saveSaleLocalDocument,
    getSaleLocalDocument,
    listSaleLocalDocuments,
    enqueueSaleOutbox,
    flushSaleOutbox,
    retrySaleOutboxFailures,
    getSaleOutboxStatus,
    findSkuByBarcode,
    makeSaleIdempotencyKey,
    type ProductDeltaData,
    type ProductDeltaPage,
    type SaleDocumentInput,
    type SaleOrderApiResult,
    type ProductArchiveRecord,
} from '../src/offline/index'
import { openLocalDatabaseWithMigrations, resolveOfflineDriver } from '../src/offline/db/test-only'
import { PRODUCT_ARCHIVE_FORM_KEY, PRODUCT_ARCHIVE_FORM_VERSION } from '../src/zxform/templates/product-archive'
import { computeVirtualWindow } from '../src/zxform/renderer/virtual-list'
import {
    probeTrueDeviceRuntime,
    isOfflineAcceptanceSource,
} from '../src/offline/acceptance/true-device-probe'

const APP_MOBILE_DIR = fileURLToPath(new URL('..', import.meta.url))
const readSrc = (rel: string): string => readFileSync(join(APP_MOBILE_DIR, rel), 'utf8')
const TENANT = 'tenant-true-device'

// 打印失败路径需要最小 uni 环境与请求 mock（仅打印用例使用；离线用例不触达网络）
const printEnv = vi.hoisted(() => {
    const state: { manager: any } = { manager: null }
    ;(globalThis as any).uni = {
        getStorageSync: () => '',
        setStorageSync: () => undefined,
        removeStorageSync: () => undefined,
        showToast: () => undefined,
        requireNativePlugin: () => state.manager,
    }
    return state
})
vi.mock('@/api/request', () => ({
    post: vi.fn(async () => ({ id: 1 })),
    get: vi.fn(async () => ({})),
}))
vi.mock('@/api/modules/sys-config', () => ({
    sysConfigApi: { getAll: vi.fn().mockResolvedValue({ all: [] }) },
}))
vi.mock('@/api/storage', () => ({
    getUser: () => ({ id: 7, storeId: 26 }),
}))
import { PrintError, printSaleBill } from '@/native/print'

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
        spuName: '测试商品A',
        categoryId: 3,
        categoryName: '白酒',
        brandName: '测试品牌',
        origin: '贵州',
        specs: '500ml*6',
        alcoholContent: '52%vol',
        mainImage: '',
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
        ],
        ...overrides,
    }
}

function makePage(changes: Array<{ action: string; skuId: number; spuId: number; data?: ProductDeltaData }>, until = '2026-12-19T00:00:00.000Z', hasMore = false): ProductDeltaPage {
    return { since: '1970-01-01T00:00:00.000Z', until, hasMore, changes, inventoryScope: 'ALL_STORES', storeId: null }
}

function makeInput(overrides: Partial<SaleDocumentInput> = {}): SaleDocumentInput {
    return {
        clientId: 'client-device-1',
        customerId: 7,
        customerName: '离线客户',
        customerMobile: '13800000000',
        storeId: 26,
        storeName: '测试门店',
        saleType: 'CASH',
        remark: '飞行模式离线开单',
        items: [
            {
                lineNo: 1,
                skuId: 101,
                skuName: '规格A',
                inputUnit: '提',
                inputQty: 1,
                inputFactor: 100,
                mainUnit: '盒',
                mainFactor: 10,
                baseQty: 100,
                unitPrice: 199,
                amount: 1990,
                isGift: false,
                unitsSnapshot: [
                    { name: '支', baseFactor: 1, isBase: true },
                    { name: '盒', baseFactor: 10, isMain: true },
                    { name: '提', baseFactor: 100 },
                ],
                traceCodes: ['TRACE-1'],
                priceType: 'RETAIL',
                spec: '500ml*6',
                barcode: '6900000000017',
            },
            {
                lineNo: 2,
                skuId: 101,
                skuName: '规格A',
                inputUnit: '盒',
                inputQty: 0,
                inputFactor: 10,
                mainUnit: '盒',
                mainFactor: 10,
                baseQty: 0,
                unitPrice: 0,
                amount: 0,
                isGift: true,
                unitsSnapshot: [{ name: '支', baseFactor: 1, isBase: true }],
                priceType: 'RETAIL',
            },
        ],
        ...overrides,
    }
}

function makeOkResult(over: Partial<SaleOrderApiResult> = {}): SaleOrderApiResult {
    return {
        success: true,
        replayed: false,
        clientId: 'client-device-1',
        billNo: 'XS202612200001',
        storeId: 26,
        businessStatus: 'COMPLETED',
        collectionStatus: 'UNPAID',
        fulfillmentStatus: 'COMPLETED',
        goodsAmount: 1990,
        receivableAmount: 1990,
        ...over,
    }
}

describe('真机/APP-PLUS 运行时探测与离线证据来源（H5/localStorage/mock 不得冒充）', () => {
    it('真机/APP-PLUS 运行时探测：无真机/无 APP-PLUS → BLOCKED/UNVERIFIED，不伪 PASS', () => {
        const none = probeTrueDeviceRuntime({ platform: 'node', appPlusRuntime: false, plusSqlite: false, uniOpenDatabase: false, adbDevices: [] })
        expect(none.verdict).toBe('BLOCKED_UNVERIFIED')
        expect(none.hasRealDevice).toBe(false)
        expect(none.blockers.join('|')).toContain('APP-PLUS 运行时不可用')
        expect(none.blockers.join('|')).toContain('无已连接 Android 真机设备')

        // 有 APP-PLUS 但无已连接真机 / 无 plus.sqlite 也不得判 PASS
        const noDevice = probeTrueDeviceRuntime({ platform: 'android', appPlusRuntime: true, plusSqlite: true, uniOpenDatabase: true, adbDevices: ['  '] })
        expect(noDevice.verdict).toBe('BLOCKED_UNVERIFIED')
        const noSqlite = probeTrueDeviceRuntime({ platform: 'android', appPlusRuntime: true, plusSqlite: false, uniOpenDatabase: true, adbDevices: ['R58M123ABC'] })
        expect(noSqlite.verdict).toBe('BLOCKED_UNVERIFIED')
        expect(noSqlite.blockers.join('|')).toContain('plus.sqlite 不可用')

        const ok = probeTrueDeviceRuntime({ platform: 'android', appPlusRuntime: true, plusSqlite: true, uniOpenDatabase: true, adbDevices: ['R58M123ABC'] })
        expect(ok.verdict).toBe('PASS')
        expect(ok.hasRealDevice).toBe(true)
        expect(ok.blockers).toEqual([])
        // 离线验收证据来源只认 APP-PLUS/真机 SQLite
        expect(isOfflineAcceptanceSource('app-sqlite-device')).toBe(true)
        for (const kind of ['h5-preview', 'localStorage', 'mock-sqlite', 'fake-plus-sqlite']) {
            expect(isOfflineAcceptanceSource(kind), kind).toBe(false)
        }
    })

    it('H5 预览不得冒充真机离线：previewOnly=true 且 execute/query/transaction 拒绝 PREVIEW_ONLY', async () => {
        const driver = new H5PreviewDriver()
        expect(driver.driver).toBe('h5-preview')
        expect(driver.previewOnly).toBe(true)
        await driver.open()
        await expect(driver.execute('CREATE TABLE t (id INTEGER)')).rejects.toMatchObject({ code: 'PREVIEW_ONLY' })
        await expect(driver.query('SELECT 1')).rejects.toMatchObject({ code: 'PREVIEW_ONLY' })
        await expect(driver.transaction(async () => 1)).rejects.toMatchObject({ code: 'PREVIEW_ONLY' })
        await driver.close()
        // 无 APP-PLUS 运行时 → 驱动解析为 previewOnly，不是真机 SQLite
        const resolved = resolveOfflineDriver({})
        expect(resolved.previewOnly).toBe(true)
        expect(resolved.driver).not.toBe('app-sqlite')
        // 静态：离线/开单页面不得用 localStorage 假离线
        for (const rel of ['src/offline/sync/sale-runtime.ts', 'src/offline/repositories/sale-documents.ts', 'src/offline/sync/sale-outbox.ts']) {
            expect(readSrc(rel), rel).not.toContain('localStorage')
        }
    })
})

describe('自动化层离线全链路（真实 SQLite 引擎；不代表 APP-PLUS 真机通过）', () => {
    let db: NodeSqliteTestDb
    beforeEach(async () => {
        db = (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
        printEnv.manager = null
    })
    afterEach(async () => {
        await db.close()
    })

    it('飞行模式冷启动可查可改可保存，杀进程重启恢复：本地单据主表/明细/outbox 与商品编辑不丢', async () => {
        const dir = mkdtempSync(join(tmpdir(), 'zxform-true-device-'))
        const file = join(dir, 'offline.db')
        try {
            const fileDb = createTestDb(file)
            await fileDb.open()
            await openLocalDatabaseWithMigrations(fileDb)
            // 增量落库两份商品（离线可用数据）
            const applied = await applyProductDeltaPage(fileDb, TENANT, makePage([
                { action: 'UPSERT', skuId: 101, spuId: 11, data: makeDelta() },
                { action: 'UPSERT', skuId: 102, spuId: 12, data: makeDelta({ skuId: 102, spuId: 12, skuName: '规格B', spuName: '测试商品B', barcode: '6900000000018' }) },
            ]))
            expect(applied.applied).toBe(2)
            // 断网：可查（列表 + 精确条码）
            const list = await listProductArchiveRecords(fileDb, TENANT, { limit: 50 })
            expect(list).toHaveLength(2)
            const byBarcode = await findProductArchiveByBarcode(fileDb, TENANT, '6900000000017')
            expect(byBarcode?.values.skuId).toBe(101)
            // 断网：可改（本地编辑保存，不触达网络）
            const edited = await saveProductArchiveLocalEdit(fileDb, TENANT, productLocalId(101), {
                values: { spuName: '离线改名商品', retailPrice: 188 },
                expectedServerUpdatedAt: '2026-12-19T00:00:00.000Z',
            })
            expect(edited.ok).toBe(true)
            expect((await getProductArchiveRecord(fileDb, TENANT, productLocalId(101)))?.values.spuName).toBe('离线改名商品')
            // 断网：开单可保存并进入离线 outbox（不发送）
            const saved = await saveSaleLocalDocument(fileDb, TENANT, makeInput())
            await enqueueSaleOutbox(fileDb, TENANT, saved.document)
            expect(await getSaleOutboxStatus(fileDb, TENANT)).toMatchObject({ pending: 1, total: 1 })
            await fileDb.close()

            // 杀进程重启：重新打开同一文件库（无网络、无重放逻辑），数据仍在
            const reopened = createTestDb(file)
            await reopened.open()
            expect(await getSchemaVersion(reopened)).toBe(3)
            expect((await getProductArchiveRecord(reopened, TENANT, productLocalId(101)))?.values.spuName).toBe('离线改名商品')
            const doc = await getSaleLocalDocument(reopened, TENANT, 'client-device-1')
            expect(doc).not.toBeNull()
            expect(doc!.status).toBe('draft')
            expect(doc!.idempotencyKey).toBe(saved.idempotencyKey)
            expect(doc!.items).toHaveLength(2)
            expect(doc!.items[0].traceCodes).toEqual(['TRACE-1'])
            const outbox = await reopened.query<any>('SELECT * FROM zx_outbox WHERE tenant_id = ?', [TENANT])
            expect(outbox).toHaveLength(1)
            expect(outbox[0].status).toBe('pending')
            expect(outbox[0].idempotency_key).toBe(saved.idempotencyKey)
            await reopened.close()
        } finally {
            rmSync(dir, { recursive: true, force: true })
        }
    })

    it('恢复网络后同幂等键重放只落一单：超时失败后同键重试，服务端按 key 去重、本地单据 synced 同单号', async () => {
        const saved = await saveSaleLocalDocument(db, TENANT, makeInput({ clientId: 'client-network' }))
        await enqueueSaleOutbox(db, TENANT, saved.document)
        const keys: string[] = []
        const billsByKey = new Map<string, SaleOrderApiResult>()
        let failFirst = true
        const submit = async (orders: Record<string, unknown>[]) => {
            const key = String(orders[0].idempotencyKey)
            keys.push(key)
            if (failFirst) {
                failFirst = false
                throw Object.assign(new Error('timeout'), { code: 'TIMEOUT' })
            }
            if (!billsByKey.has(key)) {
                billsByKey.set(key, makeOkResult({ idempotencyKey: key, clientId: String(orders[0].clientId), billNo: 'XS-NET-1' }))
            }
            const bill = billsByKey.get(key)!
            return { totalCount: 1, successCount: 1, failureCount: 0, results: [{ ...bill, replayed: false }] }
        }
        // 第一次发送超时：不得标 synced
        const r1 = await flushSaleOutbox(db, TENANT, { submitOfflineOrders: submit })
        expect(r1.attempted).toBe(1)
        expect((await getSaleLocalDocument(db, TENANT, 'client-network'))!.status).not.toBe('synced')
        // 退避到期后恢复网络再次 flush：同幂等键
        await db.execute('UPDATE zx_outbox SET next_retry_at = ? WHERE tenant_id = ?', ['2000-01-01T00:00:00.000Z', TENANT])
        const r2 = await flushSaleOutbox(db, TENANT, { submitOfflineOrders: submit })
        expect(r2.succeeded).toBe(1)
        expect(keys).toHaveLength(2)
        expect(keys[0]).toBe(saved.idempotencyKey)
        expect(keys[1]).toBe(saved.idempotencyKey)
        expect(keys[0]).toBe(makeSaleIdempotencyKey(TENANT, 'client-network'))
        // 服务端只生成一张正式单
        expect(billsByKey.size).toBe(1)
        const doc = await getSaleLocalDocument(db, TENANT, 'client-network')
        expect(doc!.status).toBe('synced')
        expect(doc!.billNo).toBe('XS-NET-1')
        // 已完成后再次 flush 不再发送、不再建单
        const r3 = await flushSaleOutbox(db, TENANT, { submitOfflineOrders: submit })
        expect(r3.attempted).toBe(0)
        expect(keys).toHaveLength(2)
        expect(billsByKey.size).toBe(1)
    })

    it('服务端库存/价格变化冲突可见：不静默标 synced，本地 conflict + zx_conflict 记录且再次 flush 不自动提交', async () => {
        const priceDoc = await saveSaleLocalDocument(db, TENANT, makeInput({ clientId: 'client-price-conflict' }))
        const stockDoc = await saveSaleLocalDocument(db, TENANT, makeInput({ clientId: 'client-stock-conflict' }))
        await enqueueSaleOutbox(db, TENANT, priceDoc.document)
        await enqueueSaleOutbox(db, TENANT, stockDoc.document)
        let calls = 0
        const report = await flushSaleOutbox(db, TENANT, {
            submitOfflineOrders: async (orders) => {
                calls += 1
                const key = String(orders[0].idempotencyKey)
                const clientId = String(orders[0].clientId)
                if (clientId === 'client-price-conflict') {
                    return { results: [{ success: false, idempotencyKey: key, clientId, errorCode: 'PRICE_CHANGED', errorMsg: '服务端零售价已变化：199 → 209' }] }
                }
                return { results: [{ success: false, idempotencyKey: key, clientId, errorCode: 'INSUFFICIENT_STOCK', errorMsg: '服务端库存不足：可用 30 → 0' }] }
            },
        })
        expect(calls).toBe(2)
        expect(report.conflicts).toBe(2)
        const price = await getSaleLocalDocument(db, TENANT, 'client-price-conflict')
        expect(price!.status).toBe('conflict')
        expect(price!.status).not.toBe('synced')
        expect(price!.errorCode).toBe('PRICE_CHANGED')
        expect(price!.billNo).toBeFalsy()
        expect(price!.payload.items).toHaveLength(2)
        const stock = await getSaleLocalDocument(db, TENANT, 'client-stock-conflict')
        expect(stock!.status).toBe('conflict')
        expect(stock!.errorCode).toBe('INSUFFICIENT_STOCK')
        const conflicts = await db.query<any>('SELECT * FROM zx_conflict WHERE tenant_id = ? ORDER BY conflict_code', [TENANT])
        expect(conflicts).toHaveLength(2)
        expect(conflicts.map((c) => c.conflict_code).sort()).toEqual(['INSUFFICIENT_STOCK', 'PRICE_CHANGED'])
        expect(conflicts.every((c) => String(c.message || '').length > 0)).toBe(true)
        const outbox = await db.query<any>('SELECT * FROM zx_outbox WHERE tenant_id = ?', [TENANT])
        expect(outbox.every((r) => r.status === 'conflict')).toBe(true)
        // 冲突行不自动重试：再次 flush 不触达服务端、不静默转 synced
        const again = await flushSaleOutbox(db, TENANT, {
            submitOfflineOrders: async () => {
                calls += 1
                return { results: [makeOkResult({ clientId: 'should-not-send' })] }
            },
        })
        expect(calls).toBe(2)
        expect(again.attempted).toBe(0)
        expect((await getSaleLocalDocument(db, TENANT, 'client-price-conflict'))!.status).toBe('conflict')
        // 人工重试（同幂等键）在服务端仍冲突时保持冲突可见
        const retried = await retrySaleOutboxFailures(db, TENANT, {
            submitOfflineOrders: async (orders) => ({
                results: [{ success: false, idempotencyKey: String(orders[0].idempotencyKey), clientId: String(orders[0].clientId), errorCode: 'PRICE_CHANGED', errorMsg: '价格仍不一致' }],
            }),
        })
        expect(retried.reset).toBe(2)
        expect((await getSaleLocalDocument(db, TENANT, 'client-price-conflict'))!.status).toBe('conflict')
    })

    it('退出登录/切换租户清理原子性：clearTenantData 清空当前租户全部本地业务表，其他租户与新租户不混旧数据', async () => {
        const OTHER = 'tenant-true-device-other'
        // 租户 A：商品 + 销售单 + outbox + 冲突
        await applyProductDeltaPage(db, TENANT, makePage([{ action: 'UPSERT', skuId: 101, spuId: 11, data: makeDelta() }]))
        const docA = await saveSaleLocalDocument(db, TENANT, makeInput({ clientId: 'client-a' }))
        await enqueueSaleOutbox(db, TENANT, docA.document)
        await flushSaleOutbox(db, TENANT, {
            submitOfflineOrders: async (orders) => ({
                results: [{ success: false, idempotencyKey: String(orders[0].idempotencyKey), clientId: String(orders[0].clientId), errorCode: 'INSUFFICIENT_STOCK', errorMsg: '库存不足' }],
            }),
        })
        // 租户 B 也有自己的数据
        await applyProductDeltaPage(db, OTHER, makePage([{ action: 'UPSERT', skuId: 201, spuId: 21, data: makeDelta({ skuId: 201, spuId: 21, barcode: '6900000000027', skuName: 'B商品' }) }]))
        await saveSaleLocalDocument(db, OTHER, makeInput({ clientId: 'client-b' }))

        // 退出登录/切换租户：清空当前租户 A
        await clearTenantData(db, TENANT)
        for (const table of TENANT_SCOPED_TABLES) {
            expect(await countTenantRows(db, table, TENANT), `租户 A 表 ${table} 未清空`).toBe(0)
        }
        expect(await getSaleLocalDocument(db, TENANT, 'client-a')).toBeNull()
        expect(await getProductArchiveRecord(db, TENANT, productLocalId(101))).toBeNull()
        expect(await listSaleLocalDocuments(db, TENANT)).toHaveLength(0)
        // 其他租户 B 不受影响
        expect(await countTenantRows(db, 'zx_local_document', OTHER)).toBe(1)
        expect(await getSaleLocalDocument(db, OTHER, 'client-b')).not.toBeNull()
        expect(await countTenantRows(db, 'zx_form_record', OTHER)).toBe(1)
        // 新租户 C 登录：看不到 A/B 的任何旧数据
        expect(await listSaleLocalDocuments(db, 'tenant-true-device-new')).toHaveLength(0)
        expect(await countTenantRows(db, 'zx_local_document', 'tenant-true-device-new')).toBe(0)
        expect(await countTenantRows(db, 'zx_form_record', 'tenant-true-device-new')).toBe(0)
    })

    it('1 万商品列表加载/滚动/搜索性能原始指标（真实 SQLite 自动层）', async () => {
        const TOTAL = 10000
        const base = makeDelta()
        await db.transaction(async (tx) => {
            for (let i = 1; i <= TOTAL; i += 1) {
                const values = productArchiveValuesFromDelta(
                    { ...base, skuId: i, spuId: i, skuName: `规格${i}`, spuName: `性能商品${i}`, skuCode: `SKU-${i}`, barcode: `69${String(i).padStart(11, '0')}`, updatedAt: `2026-12-19T00:00:00.${String(i % 1000).padStart(3, '0')}Z` },
                    { inventoryScope: 'ALL_STORES', storeId: null },
                )
                await saveFormRecord(tx, {
                    localId: productLocalId(i),
                    tenantId: TENANT,
                    formKey: PRODUCT_ARCHIVE_FORM_KEY,
                    templateVersion: PRODUCT_ARCHIVE_FORM_VERSION,
                    values,
                    status: 'synced',
                    updatedAt: '2026-12-19T00:00:00.000Z',
                })
            }
        })
        const tCount0 = performance.now()
        const count = await countProductArchiveRecords(db, TENANT)
        const countMs = performance.now() - tCount0
        expect(count).toBe(TOTAL)
        const tFirst0 = performance.now()
        const firstPage = await listProductArchiveRecords(db, TENANT, { limit: 50, offset: 0 })
        const firstPageMs = performance.now() - tFirst0
        expect(firstPage).toHaveLength(50)
        const tOffset0 = performance.now()
        const offsetPage = await listProductArchiveRecords(db, TENANT, { limit: 50, offset: 5000 })
        const offsetPageMs = performance.now() - tOffset0
        expect(offsetPage).toHaveLength(50)
        const tSearch0 = performance.now()
        const searched = await listProductArchiveRecords(db, TENANT, { keyword: '性能商品9999', limit: 50, offset: 0 })
        const searchMs = performance.now() - tSearch0
        expect(searched.some((r: ProductArchiveRecord) => Number(r.values.skuId) === 9999)).toBe(true)
        // 滚动虚拟窗口只渲染可见行，不为 1 万条一次性生成结构
        const win = computeVirtualWindow({ total: TOTAL, itemHeight: 96, viewportHeight: 560, scrollTop: 96 * 5000, overscan: 4 })
        expect(win.visibleCount).toBeLessThan(20)
        expect(win.totalHeight).toBe(960000)
        const heapUsedMB = Math.round((process.memoryUsage().heapUsed / 1024 / 1024) * 100) / 100
        const metrics = {
            total: TOTAL,
            countMs: Math.round(countMs * 100) / 100,
            firstPageMs: Math.round(firstPageMs * 100) / 100,
            offsetPageMs: Math.round(offsetPageMs * 100) / 100,
            searchMs: Math.round(searchMs * 100) / 100,
            virtualVisibleCount: win.visibleCount,
            heapUsedMB,
        }
        console.log(`OFFLINE_10K_METRICS=${JSON.stringify(metrics)}`)
        expect(countMs).toBeLessThan(1000)
        expect(firstPageMs).toBeLessThan(2000)
        expect(offsetPageMs).toBeLessThan(2000)
        expect(searchMs).toBeLessThan(5000)
        expect(heapUsedMB).toBeLessThan(512)
    }, 30000)

    it('打印/扫码关联回归：扫码识别本地商品，打印失败有错误回调且不丢离线单据与 outbox', async () => {
        await applyProductDeltaPage(db, TENANT, makePage([{ action: 'UPSERT', skuId: 101, spuId: 11, data: makeDelta() }]))
        // 扫码：SKU 条码与单位条码均可精确识别到本地商品
        const bySkuBarcode = await findProductArchiveByBarcode(db, TENANT, '6900000000017')
        expect(bySkuBarcode?.values.skuId).toBe(101)
        const byUnitBarcode = await findProductArchiveByBarcode(db, TENANT, 'U002')
        expect(byUnitBarcode?.values.skuId).toBe(101)
        const sku = await findSkuByBarcode(db, TENANT, '6900000000017')
        expect(Number(sku?.skuId)).toBe(101)
        // 离线单据 + outbox 待同步
        const saved = await saveSaleLocalDocument(db, TENANT, makeInput({ clientId: 'client-print' }))
        await enqueueSaleOutbox(db, TENANT, saved.document)
        // 打印失败（无原生打印模块 → PrintError 错误回调），不得丢单据/不改 outbox 状态
        const printData = {
            storeName: '测试门店',
            billNo: 'XS-PRINT-1',
            createdAt: '2026-12-20 00:00:00',
            cashierName: '收银员',
            items: [{ name: '规格A', quantity: 1, unitPrice: 199, subtotal: 199 }],
            totalAmount: 199,
            discount: 0,
            payableAmount: 199,
            paymentMethod: '现金',
            paidAmount: 199,
        }
        let caught: unknown = null
        try {
            await printSaleBill(printData as any)
        } catch (error) {
            caught = error
        }
        expect(caught).toBeInstanceOf(PrintError)
        const doc = await getSaleLocalDocument(db, TENANT, 'client-print')
        expect(doc).not.toBeNull()
        expect(doc!.status).toBe('draft')
        expect(doc!.items).toHaveLength(2)
        expect(await getSaleOutboxStatus(db, TENANT)).toMatchObject({ pending: 1, total: 1 })
        // 静态：开单页打印失败只提示错误，不写本地单据/队列
        const page = readSrc('src/pages/sales/components/ZxSaleCreate.vue')
        const start = page.indexOf('async function printBill')
        const block = page.slice(start, page.indexOf('async function handlePageShow', start))
        expect(block).toContain('catch')
        expect(block).toContain('showToast')
        expect(block).not.toContain('saveSaleLocalDocument')
        expect(block).not.toContain('deleteOutboxRow')
    })

    it('通用表单组件联动与旧键清理关联回归：离线单据跟随同一渲染链，旧 outbox 键清理不误伤稳定键', async () => {
        const section = readSrc('src/zxform/renderer/ZxFormSection.vue')
        expect(section).toContain("import ZxFormField from './ZxFormField.vue'")
        expect(section).toContain('<ZxFormField')
        expect(section).toContain('<ZxFormLineItems')
        const salePage = readSrc('src/pages/sales/components/ZxSaleCreate.vue')
        expect(salePage).toContain('<ZxFormSection')
        const formSetPage = readSrc('src/components/ZxFormSetPage.vue')
        expect(formSetPage).toContain('<ZxFormSection')
        expect(formSetPage).not.toContain('ai-form-bridge')
        // 旧 outbox 旧键清理：同租户 sale.create 旧内容和相关键被清理，稳定键与 sending/done 保留
        const saved = await saveSaleLocalDocument(db, TENANT, makeInput({ clientId: 'client-legacy' }))
        await enqueueSaleOutbox(db, TENANT, saved.document)
        const legacy = await import('../src/offline/sync/legacy-outbox')
        const legacyKey = legacy.makeLegacySaleIdempotencyKey(TENANT, 'client-legacy', saved.document.payload)
        expect(legacyKey).not.toBe(saved.idempotencyKey)
        await db.execute(
            `INSERT INTO zx_outbox (tenant_id, idempotency_key, action, entity_type, entity_id, payload_json, status, attempts, created_at, updated_at)
             VALUES (?, ?, 'sale.create', 'sale_order', ?, ?, 'pending', 0, '2026-12-19T00:00:00.000Z', '2026-12-19T00:00:00.000Z')`,
            [TENANT, legacyKey, 'client-legacy', JSON.stringify(saved.document.payload)],
        )
        const cleaned = await legacy.cleanupLegacySaleOutboxKeys(db)
        expect(cleaned.removed).toBeGreaterThanOrEqual(1)
        const rows = await db.query<any>('SELECT idempotency_key, status FROM zx_outbox WHERE tenant_id = ?', [TENANT])
        expect(rows.some((r) => r.idempotency_key === saved.idempotencyKey)).toBe(true)
        expect(rows.some((r) => r.idempotency_key === legacyKey)).toBe(false)
    })
})
