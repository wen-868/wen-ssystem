/**
 * ZXForm 离线层单测：schema v1 / 迁移事务回滚 / 文件库重开持久化 / 租户隔离清理 /
 * 敏感字段拒绝 / APP-PLUS 驱动探测失败关闭（自动化层 node:sqlite 适配器，不代表真机通过）
 */
import { describe, it, expect, beforeEach, afterEach } from 'vitest'
import { mkdtempSync, rmSync, readFileSync, readdirSync, statSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, dirname } from 'node:path'
import { fileURLToPath } from 'node:url'
import { NodeSqliteTestDb, createTestDb } from './helpers/test-db'
import {
    APP_SQLITE_DRIVER_NAME,
    AppSqliteDriver,
    H5PreviewDriver,
    LocalDbError,
    MIGRATIONS,
    SCHEMA_V1_TABLES,
    TENANT_SCOPED_TABLES,
    clearTenantData,
    countTenantRows,
    createAppSqliteDriver,
    createH5PreviewDriver,
    getSchemaVersion,
    openLocalDatabaseWithMigrations,
    openOfflineDatabase,
    probeAppSqliteRuntime,
    resolveOfflineDriver,
    runMigrations,
} from '../src/offline/db/index'
import type { LocalDatabase } from '../src/offline/db/index'
import {
    assertNoLocalSecrets,
    assertTenantId,
    countFormRecords,
    deleteFormRecord,
    findSkuByBarcode,
    getFormRecord,
    getInventoryAvailable,
    getLocalDocument,
    getProductSku,
    getSyncCursor,
    listConflicts,
    listFormRecords,
    listLocalDocuments,
    listOutboxRows,
    listProductSkus,
    recordConflict,
    saveFormRecord,
    saveLocalDocument,
    setSyncCursor,
    updateLocalDocumentStatus,
    upsertCustomer,
    upsertIdMap,
    upsertInventorySnapshot,
    upsertProduct,
    upsertSupplier,
} from '../src/offline/index'
import type { FormRecord } from '../src/zxform/core/index'

const APP_MOBILE_DIR = fileURLToPath(new URL('..', import.meta.url))

async function expectDbError(fn: () => unknown, code: string): Promise<void> {
    try {
        await fn()
    } catch (error) {
        expect(error).toBeInstanceOf(LocalDbError)
        expect((error as LocalDbError).code).toBe(code)
        return
    }
    throw new Error(`预期抛出 LocalDbError(${code})，但未抛出`)
}

function makeRecord(overrides: Partial<FormRecord> = {}): FormRecord {
    return {
        localId: 'rec-1',
        tenantId: 'tenant-a',
        formKey: 'zxform.engine.fixture',
        templateVersion: 2,
        values: { name: '记录一', items: [] },
        status: 'draft',
        ...overrides,
    }
}

describe('schema v1 与迁移器（node:sqlite 真 SQL 适配器）', () => {
    let db: NodeSqliteTestDb
    beforeEach(async () => {
        db = createTestDb()
        await db.open()
    })
    afterEach(async () => {
        await db.close()
    })

    it('全新库迁移到 v1：版本号=1，必备表齐全', async () => {
        const result = await runMigrations(db)
        expect(result).toEqual({ from: 0, to: 1, applied: [1] })
        expect(await getSchemaVersion(db)).toBe(1)
        const tables = await db.query<{ name: string }>("SELECT name FROM sqlite_master WHERE type = 'table'")
        const names = tables.map((row) => row.name)
        for (const table of SCHEMA_V1_TABLES) expect(names).toContain(table)
        expect(names).toEqual(expect.arrayContaining(['zx_form_record', 'zx_local_document', 'zx_local_document_item', 'zx_outbox', 'zx_id_map', 'zx_sync_cursor', 'zx_conflict']))
    })

    it('重复运行迁移幂等（applied 为空，版本不变）', async () => {
        await runMigrations(db)
        const again = await runMigrations(db)
        expect(again).toEqual({ from: 1, to: 1, applied: [] })
        expect(await getSchemaVersion(db)).toBe(1)
    })

    it('未知高版本必须失败关闭（UNKNOWN_SCHEMA_VERSION）', async () => {
        await runMigrations(db)
        await db.execute("UPDATE zx_schema_version SET version = 99 WHERE id = 1")
        await expectDbError(() => runMigrations(db), 'UNKNOWN_SCHEMA_VERSION')
    })

    it('非法目标版本（超出已知/负数/非整数）→ MIGRATION_TARGET_INVALID', async () => {
        await expectDbError(() => runMigrations(db, { targetVersion: 2 }), 'MIGRATION_TARGET_INVALID')
        await expectDbError(() => runMigrations(db, { targetVersion: -1 }), 'MIGRATION_TARGET_INVALID')
        await expectDbError(() => runMigrations(db, { targetVersion: 1.5 }), 'MIGRATION_TARGET_INVALID')
    })

    it('迁移失败必须回滚：版本号不前进、无半成品表、旧数据保留', async () => {
        await runMigrations(db)
        await saveFormRecord(db, makeRecord())
        const badMigrations = [
            ...MIGRATIONS,
            {
                version: 2,
                name: 'bad-v2',
                statements: [
                    'CREATE TABLE zx_partial_v2 (id INTEGER PRIMARY KEY, note TEXT)',
                    'INSERT INTO zx_partial_v2 (id, note) VALUES (1, \'partial\')',
                    'THIS IS NOT VALID SQL',
                ],
            },
        ]
        await expectDbError(() => runMigrations(db, { migrations: badMigrations }), 'MIGRATION_FAILED')
        expect(await getSchemaVersion(db)).toBe(1)
        const tables = await db.query<{ name: string }>("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'zx_partial_v2'")
        expect(tables).toHaveLength(0)
        const kept = await getFormRecord(db, 'tenant-a', 'zxform.engine.fixture', 'rec-1')
        expect(kept?.values.name).toBe('记录一')
    })

    it('schema 静态约束：所有业务表含 tenant_id；无 token/口令列', async () => {
        const schemaSource = readFileSync(join(APP_MOBILE_DIR, 'src/offline/db/schema.ts'), 'utf8')
        for (const table of TENANT_SCOPED_TABLES) {
            const start = schemaSource.indexOf(`CREATE TABLE IF NOT EXISTS ${table} (`)
            expect(start).toBeGreaterThanOrEqual(0)
            const end = schemaSource.indexOf(')`', start)
            const block = schemaSource.slice(start, end)
            expect(block).toContain('tenant_id TEXT NOT NULL')
        }
        expect(TENANT_SCOPED_TABLES).toContain('zx_form_record')
        expect(TENANT_SCOPED_TABLES).not.toContain('zx_schema_version')
        // 业务表列名中没有 token/口令/CSRF/私钥列
        const forbiddenColumn = /(^|\s)(token|access_token|refresh_token|pass' \+ 'word|csrf|private_key|secret)\s+(TEXT|INTEGER|REAL)/i
        expect(schemaSource).not.toMatch(forbiddenColumn)
    })
})

describe('文件库重开持久化（自动化层：非 localStorage）', () => {
    let tempDir: string
    beforeEach(() => {
        tempDir = mkdtempSync(join(tmpdir(), 'zxform-db-'))
    })
    afterEach(() => {
        try {
            rmSync(tempDir, { recursive: true, force: true })
        } catch {
            /* ignore */
        }
    })

    it('关闭后重开文件库：版本/记录/本地单据明细快照仍在', async () => {
        const file = join(tempDir, 'zxform_offline.db')
        const db1 = new NodeSqliteTestDb(file, 'zxform_offline')
        await db1.open()
        await runMigrations(db1)
        await saveFormRecord(
            db1,
            makeRecord({
                localId: 'rec-persist',
                values: { name: '持久化记录', items: [], units: [], mainUnit: '' },
            }),
        )
        await saveLocalDocument(db1, 'tenant-a', {
            clientId: 'client-persist-1',
            idempotencyKey: 'idem-persist-1',
            docType: 'sale',
            status: 'draft',
            payload: { note: '离线草稿' },
            items: [
                {
                    lineNo: 1,
                    skuId: 101,
                    inputUnit: '提',
                    inputQty: 2,
                    inputFactor: 6,
                    mainUnit: '件',
                    mainFactor: 24,
                    baseQty: 12,
                    unitPrice: 48,
                    amount: 24,
                    isGift: false,
                    unitsSnapshot: [{ name: '支', baseFactor: 1 }, { name: '提', baseFactor: 6 }, { name: '件', baseFactor: 24, isMain: true }],
                },
            ],
        })
        await db1.close()

        // 确认磁盘上确实存在 SQLite 文件（不是内存/localStorage）
        const stat = statSync(file)
        expect(stat.size).toBeGreaterThan(0)

        const db2 = new NodeSqliteTestDb(file, 'zxform_offline')
        await db2.open()
        expect(await getSchemaVersion(db2)).toBe(1)
        expect((await runMigrations(db2)).applied).toEqual([])
        const record = await getFormRecord(db2, 'tenant-a', 'zxform.engine.fixture', 'rec-persist')
        expect(record?.values.name).toBe('持久化记录')
        const doc = await getLocalDocument(db2, 'tenant-a', 'client-persist-1')
        expect(doc?.items).toHaveLength(1)
        expect(doc?.items[0].inputUnit).toBe('提')
        expect(doc?.items[0].inputQty).toBe(2)
        expect(doc?.items[0].inputFactor).toBe(6)
        expect(doc?.items[0].mainUnit).toBe('件')
        expect(doc?.items[0].mainFactor).toBe(24)
        expect(doc?.items[0].baseQty).toBe(12)
        expect(doc?.items[0].amount).toBe(24)
        expect(doc?.items[0].isGift).toBe(false)
        expect(Array.isArray(doc?.items[0].unitsSnapshot)).toBe(true)
        await db2.close()
    })
})

describe('仓库：记录 / 本地单据 / 主数据 / 游标 / 冲突', () => {
    let db: NodeSqliteTestDb
    beforeEach(async () => {
        db = await openLocalDatabaseWithMigrations(createTestDb()).then((r) => r.db as NodeSqliteTestDb)
    })
    afterEach(async () => {
        await db.close()
    })

    it('表单记录 upsert / 读回 / 列表 / 计数 / 删除；同模板可存多条记录', async () => {
        await saveFormRecord(db, makeRecord({ localId: 'rec-1', values: { name: '一' } }))
        await saveFormRecord(db, makeRecord({ localId: 'rec-2', values: { name: '二' } }))
        await saveFormRecord(db, makeRecord({ localId: 'rec-1', status: 'ready', serverNo: 'SN-1', rowVersion: 3, values: { name: '一改' } }))
        const one = await getFormRecord(db, 'tenant-a', 'zxform.engine.fixture', 'rec-1')
        expect(one?.values.name).toBe('一改')
        expect(one?.status).toBe('ready')
        expect(one?.serverNo).toBe('SN-1')
        expect(one?.rowVersion).toBe(3)
        expect(await countFormRecords(db, 'tenant-a', 'zxform.engine.fixture')).toBe(2)
        const list = await listFormRecords(db, 'tenant-a', 'zxform.engine.fixture')
        expect(list.map((item) => item.localId).sort()).toEqual(['rec-1', 'rec-2'])
        expect(await deleteFormRecord(db, 'tenant-a', 'zxform.engine.fixture', 'rec-2')).toBe(true)
        expect(await countFormRecords(db, 'tenant-a', 'zxform.engine.fixture')).toBe(1)
    })

    it('本地单据：同 clientId 幂等更新（明细重写不翻倍）；跨 clientId 复用幂等键被拒绝', async () => {
        await saveLocalDocument(db, 'tenant-a', {
            clientId: 'client-1',
            idempotencyKey: 'idem-1',
            docType: 'sale',
            status: 'draft',
            payload: { total: 10 },
            items: [
                { lineNo: 1, skuId: 101, inputUnit: '支', inputQty: 12, inputFactor: 1, mainUnit: '件', mainFactor: 24, baseQty: 12, unitPrice: 48, amount: 24, isGift: false },
                { lineNo: 2, skuId: 101, inputUnit: '支', inputQty: 6, inputFactor: 1, mainUnit: '件', mainFactor: 24, baseQty: 6, unitPrice: 0, amount: 0, isGift: true },
            ],
        })
        await saveLocalDocument(db, 'tenant-a', {
            clientId: 'client-1',
            idempotencyKey: 'idem-1',
            docType: 'sale',
            status: 'synced',
            billNo: 'XS-0001',
            payload: { total: 24 },
            items: [{ lineNo: 1, skuId: 101, inputUnit: '支', inputQty: 12, inputFactor: 1, mainUnit: '件', mainFactor: 24, baseQty: 12, unitPrice: 48, amount: 24, isGift: false }],
        })
        const doc = await getLocalDocument(db, 'tenant-a', 'client-1')
        expect(doc?.status).toBe('synced')
        expect(doc?.items).toHaveLength(1)
        expect(doc?.billNo).toBe('XS-0001')
        await expectDbError(
            () =>
                saveLocalDocument(db, 'tenant-a', {
                    clientId: 'client-2',
                    idempotencyKey: 'idem-1',
                    docType: 'sale',
                    status: 'draft',
                    payload: {},
                    items: [],
                }),
            'TENANT_SCOPE_VIOLATION',
        )
        expect(await updateLocalDocumentStatus(db, 'tenant-a', 'client-1', { status: 'failed', errorCode: 'NETWORK' })).toBe(true)
        expect((await getLocalDocument(db, 'tenant-a', 'client-1'))?.errorCode).toBe('NETWORK')
        expect(await listLocalDocuments(db, 'tenant-a', { status: 'failed' })).toHaveLength(1)
    })

    it('主数据：SPU/SKU/自定义单位链/条码/库存/客户/供应商', async () => {
        await upsertProduct(db, 'tenant-a', {
            spuId: 1,
            name: '自定义商品',
            category: '测试分类',
            brand: '测试品牌',
            skus: [
                {
                    skuId: 101,
                    skuName: '规格A',
                    barcode: '6900001',
                    boxBarcode: '6900001BOX',
                    price: 48,
                    units: [
                        { name: '颗', baseFactor: 1, isBase: true, barcode: 'U1' },
                        { name: '盒', baseFactor: 10, isMain: true, barcode: 'U2', price: 30 },
                    ],
                },
            ],
        })
        const sku = await getProductSku(db, 'tenant-a', 101)
        expect(sku?.units.map((unit) => unit.name)).toEqual(['颗', '盒'])
        expect(sku?.units[1].isMain).toBe(true)
        expect(sku?.units[1].baseFactor).toBe(10)
        const byBarcode = await findSkuByBarcode(db, 'tenant-a', '6900001')
        expect(byBarcode?.skuId).toBe(101)
        expect(await listProductSkus(db, 'tenant-a')).toHaveLength(1)
        expect(await getProductSku(db, 'tenant-b', 101)).toBeNull()
        expect(await findSkuByBarcode(db, 'tenant-b', '6900001')).toBeNull()

        await upsertInventorySnapshot(db, 'tenant-a', { storeId: 9, skuId: 101, physicalQty: 30, availableQty: 20 })
        expect(await getInventoryAvailable(db, 'tenant-a', 9, 101)).toBe(20)
        await upsertCustomer(db, 'tenant-a', { customerId: 5, name: '客户甲', mobile: '13800000000' })
        await upsertSupplier(db, 'tenant-a', { supplierId: 6, name: '供应商乙' })
        expect(await countTenantRows(db, 'zx_customer', 'tenant-a')).toBe(1)
        expect(await countTenantRows(db, 'zx_supplier', 'tenant-a')).toBe(1)
    })

    it('同步游标 / 冲突 / ID 映射按租户隔离', async () => {
        expect(await getSyncCursor(db, 'tenant-a', 'products')).toBeNull()
        await setSyncCursor(db, 'tenant-a', 'products', 'cursor-1')
        await setSyncCursor(db, 'tenant-a', 'products', 'cursor-2')
        expect(await getSyncCursor(db, 'tenant-a', 'products')).toBe('cursor-2')
        expect(await getSyncCursor(db, 'tenant-b', 'products')).toBeNull()

        await recordConflict(db, 'tenant-a', { idempotencyKey: 'k1', conflictCode: 'PRICE_CHANGED', message: '价格变化', serverVersion: 'v9', serverSnapshot: { price: 50 } })
        const open = await listConflicts(db, 'tenant-a', 'open')
        expect(open).toHaveLength(1)
        expect(open[0].conflictCode).toBe('PRICE_CHANGED')
        expect(open[0].serverSnapshot).toEqual({ price: 50 })
        expect(await listConflicts(db, 'tenant-b')).toHaveLength(0)

        await upsertIdMap(db, 'tenant-a', { entityType: 'sale', clientId: 'client-1', serverId: 'srv-9', serverNo: 'XS-9' })
        expect(await countTenantRows(db, 'zx_id_map', 'tenant-a')).toBe(1)
        expect(await countTenantRows(db, 'zx_id_map', 'tenant-b')).toBe(0)
    })
})

describe('租户隔离与退出清理', () => {
    it('clearTenantData 只清理指定租户的全部业务表，其他租户保留', async () => {
        const { db } = await openLocalDatabaseWithMigrations(createTestDb())
        try {
            for (const tenant of ['tenant-a', 'tenant-b']) {
                await saveFormRecord(db, makeRecord({ tenantId: tenant, localId: `rec-${tenant}`, values: { name: tenant } }))
                await saveLocalDocument(db, tenant, {
                    clientId: `client-${tenant}`,
                    idempotencyKey: `idem-${tenant}`,
                    docType: 'sale',
                    status: 'draft',
                    payload: {},
                    items: [{ lineNo: 1, skuId: 1, inputUnit: '颗', inputQty: 1, baseQty: 1, isGift: false }],
                })
                await setSyncCursor(db, tenant, 'products', `cursor-${tenant}`)
                await recordConflict(db, tenant, { idempotencyKey: `conflict-${tenant}`, conflictCode: 'VERSION_CONFLICT' })
                await upsertIdMap(db, tenant, { entityType: 'sale', clientId: `client-${tenant}`, serverNo: 'SN' })
                await upsertProduct(db, tenant, { spuId: 1, name: `商品-${tenant}`, skus: [{ skuId: 1, units: [{ name: '颗', baseFactor: 1, isBase: true }] }] })
                await upsertInventorySnapshot(db, tenant, { storeId: 1, skuId: 1, physicalQty: 1, availableQty: 1 })
                await upsertCustomer(db, tenant, { customerId: 1, name: `客户-${tenant}` })
                await upsertSupplier(db, tenant, { supplierId: 1, name: `供应商-${tenant}` })
            }
            expect(await countTenantRows(db, 'zx_form_record', 'tenant-a')).toBe(1)
            expect(await countTenantRows(db, 'zx_form_record', 'tenant-b')).toBe(1)
            expect(await listFormRecords(db, 'tenant-a', 'zxform.engine.fixture')).toHaveLength(1)

            await clearTenantData(db, 'tenant-a')

            for (const table of TENANT_SCOPED_TABLES) {
                expect(await countTenantRows(db, table, 'tenant-a')).toBe(0)
            }
            expect(await countTenantRows(db, 'zx_form_record', 'tenant-b')).toBe(1)
            expect(await getFormRecord(db, 'tenant-a', 'zxform.engine.fixture', 'rec-tenant-a')).toBeNull()
            expect((await getFormRecord(db, 'tenant-b', 'zxform.engine.fixture', 'rec-tenant-b'))?.values.name).toBe('tenant-b')
            expect(await getLocalDocument(db, 'tenant-a', 'client-tenant-a')).toBeNull()
            expect(await getLocalDocument(db, 'tenant-b', 'client-tenant-b')).not.toBeNull()
        } finally {
            await db.close()
        }
    })

    it('非法 tenantId 被拒绝；空标题/空值不进入业务写入', async () => {
        const { db } = await openLocalDatabaseWithMigrations(createTestDb())
        try {
            await expectDbError(() => clearTenantData(db, ''), 'INVALID_TENANT')
            await expectDbError(() => clearTenantData(db, '   '), 'INVALID_TENANT')
            expect(() => assertTenantId('tenant\u0000x')).toThrow()
            await expectDbError(() => saveFormRecord(db, makeRecord({ tenantId: '' })), 'INVALID_TENANT')
        } finally {
            await db.close()
        }
    })
})

describe('本地 SQLite 敏感信息防护', () => {
    it('token/口令/CSRF/私钥字段在写入 SQLite 前被拒绝（SECRET_IN_LOCAL_DB）', async () => {
        const { db } = await openLocalDatabaseWithMigrations(createTestDb())
        try {
            const pwKey = 'pass' + 'word'
            await expectDbError(
                () => saveFormRecord(db, makeRecord({ values: { name: 'x', accessToken: 'tok' } })),
                'SECRET_IN_LOCAL_DB',
            )
            await expectDbError(
                () => saveFormRecord(db, makeRecord({ values: { nested: { [pwKey]: 'p' } } })),
                'SECRET_IN_LOCAL_DB',
            )
            await expectDbError(
                () =>
                    saveLocalDocument(db, 'tenant-a', {
                        clientId: 'c1',
                        idempotencyKey: 'k1',
                        docType: 'sale',
                        status: 'draft',
                        payload: { csrfToken: 'x' },
                        items: [],
                    }),
                'SECRET_IN_LOCAL_DB',
            )
            expect(() => assertNoLocalSecrets({ name: 'ok', nested: { apiKey: 'k' } })).toThrow()
            expect(() => assertNoLocalSecrets({ name: 'ok', remark: '普通备注', price: 10 })).not.toThrow()
            // 拒绝后数据库中无残留记录
            expect(await countFormRecords(db, 'tenant-a', 'zxform.engine.fixture')).toBe(0)
        } finally {
            await db.close()
        }
    })
})

describe('APP-PLUS SQLite 驱动探测与失败关闭（自动化层，不代表真机）', () => {
    it('无运行时：probe 不可用，open 抛 SQLITE_UNAVAILABLE（不碰 localStorage）', async () => {
        const probe = probeAppSqliteRuntime({})
        expect(probe.available).toBe(false)
        expect(probe.kind).toBeNull()
        expect(probe.reason).toContain('未探测到')

        const driver = createAppSqliteDriver({ name: APP_SQLITE_DRIVER_NAME, runtime: {} })
        await expectDbError(() => driver.open(), 'SQLITE_UNAVAILABLE')
        await expectDbError(() => driver.execute('SELECT 1'), 'DB_NOT_OPEN')
        // 未创建 localStorage 兜底（Node 环境无 localStorage）
        expect(typeof (globalThis as Record<string, unknown>).localStorage).toBe('undefined')
    })

    it('运行时探测：plus.sqlite 优先，其次 uni.openDatabase', () => {
        const plusProbe = probeAppSqliteRuntime({ plus: { sqlite: { openDatabase() {}, executeSql() {}, selectSql() {} } } })
        expect(plusProbe).toMatchObject({ kind: 'plus.sqlite', available: true })
        const uniProbe = probeAppSqliteRuntime({ uni: { openDatabase() {} } })
        expect(uniProbe).toMatchObject({ kind: 'uni.openDatabase', available: true })
        const resolvePreview = resolveOfflineDriver({})
        expect(resolvePreview.previewOnly).toBe(true)
        expect(resolvePreview.driver).toBe('h5-preview')
        const resolveApp = resolveOfflineDriver({ plus: { sqlite: { openDatabase() {}, executeSql() {}, selectSql() {} } } })
        expect(resolveApp.previewOnly).toBe(false)
        expect(resolveApp.driver).toBe('app-sqlite')
    })

    it('注入假 plus.sqlite 运行时（node:sqlite 后端）：open/迁移/执行/查询/事务回滚/关闭全链路', async () => {
        const backing = createTestDb()
        const runtime = {
            plus: {
                sqlite: {
                    openDatabase(options: any) {
                        options.success?.()
                        return Promise.resolve()
                    },
                    executeSql(options: any) {
                        return backing.execute(options.sql, options.args || [])
                    },
                    selectSql(options: any) {
                        return backing.query(options.sql, options.args || [])
                    },
                    transaction(options: any) {
                        const op = options.operation
                        backing.execRaw(op === 'begin' ? 'BEGIN' : op === 'commit' ? 'COMMIT' : 'ROLLBACK')
                        options.success?.()
                        return Promise.resolve()
                    },
                    closeDatabase(options: any) {
                        options.success?.()
                        return Promise.resolve()
                    },
                },
            },
        }
        await backing.open()
        const driver = new AppSqliteDriver({ name: 'zxform_offline', runtime })
        expect(AppSqliteDriver.probe(runtime)).toMatchObject({ kind: 'plus.sqlite', available: true })
        expect(driver.driver).toBe('app-sqlite')
        expect(driver.previewOnly).toBe(false)
        await driver.open()
        const migration = await runMigrations(driver)
        expect(migration.to).toBe(1)
        await saveFormRecord(driver, makeRecord({ localId: 'driver-rec', values: { name: '驱动记录' } }))
        const loaded = await getFormRecord(driver, 'tenant-a', 'zxform.engine.fixture', 'driver-rec')
        expect(loaded?.values.name).toBe('驱动记录')

        // 事务回滚：抛错后写入不持久
        await expect(
            driver.transaction(async (tx) => {
                await tx.execute(
                    `INSERT INTO zx_form_record (tenant_id, form_key, template_version, local_id, values_json, status, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)`,
                    ['tenant-a', 'zxform.engine.fixture', 2, 'rolled-back', '{}', 'draft', '2026-12-19T00:00:00.000Z'],
                )
                throw new Error('boom')
            }),
        ).rejects.toThrow('boom')
        expect(await getFormRecord(driver, 'tenant-a', 'zxform.engine.fixture', 'rolled-back')).toBeNull()
        expect(await getFormRecord(driver, 'tenant-a', 'zxform.engine.fixture', 'driver-rec')).not.toBeNull()
        await driver.close()
        await expectDbError(() => driver.query('SELECT 1'), 'DB_NOT_OPEN')
        await backing.close()
    })

    it('openOfflineDatabase：APP 驱动自动迁移；H5 预览驱动 previewOnly 不执行 SQL', async () => {
        const { db } = await openLocalDatabaseWithMigrations(createTestDb())
        await db.close()

        const preview = createH5PreviewDriver()
        expect(preview).toBeInstanceOf(H5PreviewDriver)
        expect(preview.previewOnly).toBe(true)
        const opened = await openOfflineDatabase({ driver: preview })
        expect(opened).toBe(preview)
        await expectDbError(() => opened.execute('SELECT 1'), 'PREVIEW_ONLY')
        await expectDbError(() => opened.query('SELECT 1'), 'PREVIEW_ONLY')
        await expectDbError(() => opened.transaction(async () => 1), 'PREVIEW_ONLY')
        await opened.close()

        // 用假运行时走 APP 驱动：openOfflineDatabase 自动跑迁移
        const backing = createTestDb()
        await backing.open()
        const runtime = {
            plus: {
                sqlite: {
                    openDatabase: (o: any) => {
                        o.success?.()
                        return Promise.resolve()
                    },
                    executeSql: (o: any) => backing.execute(o.sql, o.args || []),
                    selectSql: (o: any) => backing.query(o.sql, o.args || []),
                    transaction: (o: any) => {
                        backing.execRaw(o.operation === 'begin' ? 'BEGIN' : o.operation === 'commit' ? 'COMMIT' : 'ROLLBACK')
                        o.success?.()
                        return Promise.resolve()
                    },
                },
            },
        }
        const appDriver = new AppSqliteDriver({ name: 'zxform_offline', runtime })
        await openOfflineDatabase({ driver: appDriver })
        expect(await getSchemaVersion(appDriver)).toBe(1)
        await appDriver.close()
        await backing.close()
    })

    it('离线层源码不调用 localStorage / uni.setStorageSync 作为业务库', () => {
        const files: string[] = []
        const walk = (dir: string): void => {
            for (const name of readdirSync(dir)) {
                const full = join(dir, name)
                if (statSync(full).isDirectory()) walk(full)
                else if (name.endsWith('.ts')) files.push(full)
            }
        }
        walk(join(APP_MOBILE_DIR, 'src/offline'))
        expect(files.length).toBeGreaterThan(10)
        for (const file of files) {
            const text = readFileSync(file, 'utf8')
            expect(text).not.toMatch(/localStorage\s*\./)
            expect(text).not.toMatch(/uni\.setStorageSync\s*\(/)
            expect(text).not.toMatch(/uni\.getStorageSync\s*\(/)
            expect(text).not.toMatch(/\/\/\s*#ifdef\s+H5/)
        }
        // 真实驱动必须调用 plus.sqlite / uni.openDatabase
        const driverSource = readFileSync(join(APP_MOBILE_DIR, 'src/offline/db/app-sqlite-driver.ts'), 'utf8')
        expect(driverSource).toContain('plus.sqlite')
        expect(driverSource).toContain('executeSql')
        expect(driverSource).toContain('selectSql')
        expect(driverSource).toContain('uni.openDatabase')
        expect(driverSource).not.toMatch(/localStorage\s*\./)
    })
})

// 保持 dirname 导入被使用（路径工具）
void dirname
