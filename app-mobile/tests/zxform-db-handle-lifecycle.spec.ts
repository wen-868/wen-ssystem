/**
 * MS-MOB-ZXFORM-DB-HANDLE-LIFECYCLE-01 · 切租户本地数据库句柄生命周期收口
 *
 * 覆盖：openOfflineDatabase 返回受守护代理，绑定会话租户与 epoch；
 * 退出登录/切换租户 invalidateAllHandles 后，旧句柄的 query/execute/transaction
 * 失败关闭，不得静默返回旧租户数据；新租户打开的新句柄绑定新 tenantId；
 * 未注册句柄（外部测试适配器）不受守卫管辖。
 *
 * 自动化层（node:sqlite 测试适配器），不代表 APP-PLUS 真机通过；真机 HANDLE 生命周期
 * BLOCKED/UNVERIFIED，见运行时探测。
 */
import { describe, it, expect, beforeEach, afterEach, vi } from 'vitest'
import { mkdtempSync, rmSync, readFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { createTestDb, type NodeSqliteTestDb } from './helpers/test-db'
import {
    openOfflineDatabase,
    closeOfflineDatabase,
} from '../src/offline/db/database'
import { openLocalDatabaseWithMigrations } from '../src/offline/db/test-only'
import {
    invalidateAllHandles,
    setCurrentDbTenantId,
    getCurrentDbEpoch,
    registerOpen,
    wrapDatabase,
    listOpenHandles,
    resetHandleRegistryForTest,
} from '../src/offline/db/db-handle-registry'
const TENANT_A = 'tenant-lifecycle-a'
const TENANT_B = 'tenant-lifecycle-b'
const APP_MOBILE_DIR = fileURLToPath(new URL('..', import.meta.url))

async function openFreshDb(): Promise<NodeSqliteTestDb> {
    const dir = mkdtempSync(join(tmpdir(), 'zxform-lifecycle-'))
    const file = join(dir, 'lifecycle.db')
    const db = createTestDb(file)
    await db.open()
    return db
}

async function openGuarded(db: NodeSqliteTestDb, tenantId: string) {
    setCurrentDbTenantId(tenantId)
    return openOfflineDatabase({ driver: db })
}

function resetHandles(): void {
    // 重置全局守卫状态（测试间隔离）
    ;(globalThis as any).__lifecycle_reset = true
}

describe('DB 句柄生命周期守卫', () => {
    beforeEach(() => {
        resetHandleRegistryForTest()
        setCurrentDbTenantId(null)
    })

    it('旧句柄在退出/切租户后失效：query/execute/transaction 均抛 DB_HANDLE_INVALIDATED', async () => {
        const db = await openFreshDb()
        try {
            setCurrentDbTenantId(TENANT_A)
            const guarded = await openOfflineDatabase({ driver: db })
            // 失效前可用
            const rows = await guarded.query<{ [key: string]: number }>('SELECT 1 AS cnt')
            expect(rows[0].cnt ?? rows[0]['1']).toBe(1)

            // 退出登录/切换租户：使全部句柄失效
            invalidateAllHandles()

            await expect(guarded.query('SELECT 1')).rejects.toMatchObject({
                code: 'DB_HANDLE_INVALIDATED',
            })
            await expect(guarded.execute('SELECT 1')).rejects.toMatchObject({
                code: 'DB_HANDLE_INVALIDATED',
            })
            await expect(
                guarded.transaction(async (tx) => {
                    await tx.execute('SELECT 1')
                }),
            ).rejects.toMatchObject({ code: 'DB_HANDLE_INVALIDATED' })
            await db.close()
        } finally {
            rmSync(db.name, { recursive: true, force: true })
        }
    })

    it('切换租户后新句柄绑定新 tenantId，旧句柄失效，新句柄可用', async () => {
        const dbA = await openFreshDb()
        const dbB = await openFreshDb()
        try {
            setCurrentDbTenantId(TENANT_A)
            const handleA = await openOfflineDatabase({ driver: dbA })
            const rowsA = await handleA.query<{ [key: string]: number }>('SELECT 1 AS cnt')
            expect(rowsA[0].cnt ?? rowsA[0]['1']).toBe(1)

            setCurrentDbTenantId(TENANT_B)
            const handleB = await openOfflineDatabase({ driver: dbB })
            await expect(handleB.query('SELECT 2 AS cnt')).resolves.toMatchObject([{ cnt: 2 }])

            // 旧句柄 A 失效（租户已切换，句柄租户与当前不一致）
            const errA = await handleA.query('SELECT 1').catch((e: any) => e)
            expect(errA.code).toMatch(/DB_HANDLE_INVALIDATED|TENANT_SCOPE_VIOLATION/)
            // 新句柄 B 仍可用
            const rowsB = await handleB.query<{ [key: string]: number }>('SELECT 2 AS cnt')
            expect(rowsB[0].cnt ?? rowsB[0]['2']).toBe(2)

            await dbA.close()
            await dbB.close()
        } finally {
            rmSync(dbA.name, { recursive: true, force: true })
            rmSync(dbB.name, { recursive: true, force: true })
        }
    })

    it('close() 移除句柄；重新打开注册新句柄，不与已关闭句柄混淆', async () => {
        const db = await openFreshDb()
        try {
            setCurrentDbTenantId(TENANT_A)
            const guarded = await openOfflineDatabase({ driver: db })
            await expect(guarded.query('SELECT 1 AS cnt')).resolves.toMatchObject([{ cnt: 1 }])
            expect(listOpenHandles()).toHaveLength(1)

            await closeOfflineDatabase(guarded)
            expect(listOpenHandles()).toHaveLength(0)

            // 重新打开：新句柄注册，可用
            const guarded2 = await openOfflineDatabase({ driver: db })
            await expect(guarded2.query('SELECT 7 AS cnt')).resolves.toMatchObject([{ cnt: 7 }])
            expect(listOpenHandles()).toHaveLength(1)
            await db.close()
        } finally {
            rmSync(db.name, { recursive: true, force: true })
        }
    })

    it('未注册句柄不受守卫管辖：外部测试适配器在 invalidate 后仍可用', async () => {
        const db = await openFreshDb()
        try {
            // 不走 openOfflineDatabase，不注册守卫
            await expect(db.query('SELECT 9')).resolves.toHaveLength(1)
            invalidateAllHandles()
            await expect(db.query('SELECT 9')).resolves.toHaveLength(1)
            await db.close()
        } finally {
            rmSync(db.name, { recursive: true, force: true })
        }
    })

    it('cross-tenant 并存被拒绝：同一时刻只允许一个租户的句柄集合', async () => {
        const dbA = await openFreshDb()
        const dbB = await openFreshDb()
        try {
            setCurrentDbTenantId(TENANT_A)
            await openOfflineDatabase({ driver: dbA })
            // 当前租户仍为 TENANT_A，尝试打开 TENANT_B 的句柄应被拒绝
            await expect(openOfflineDatabase({ driver: dbB, tenantId: TENANT_B })).rejects.toMatchObject(
                {
                    code: 'TENANT_SCOPE_VIOLATION',
                },
            )
            await dbA.close()
            await dbB.close()
        } finally {
            rmSync(dbA.name, { recursive: true, force: true })
            rmSync(dbB.name, { recursive: true, force: true })
        }
    })

    it('registerOpen / wrapDatabase 静态守卫：句柄注册并绑定租户，失效后 query 抛', async () => {
        const db = { open: vi.fn(), close: vi.fn(), execute: vi.fn(), query: vi.fn(), transaction: vi.fn() } as any
        setCurrentDbTenantId(TENANT_A)
        const guarded = wrapDatabase(db, TENANT_A)
        expect(listOpenHandles()).toHaveLength(1)
        invalidateAllHandles()
        await expect(guarded.execute('SELECT 1')).rejects.toMatchObject({ code: 'DB_HANDLE_INVALIDATED' })
    })

    it('getCurrentDbEpoch 在 invalidate 后递增', () => {
        const e0 = getCurrentDbEpoch()
        invalidateAllHandles()
        expect(getCurrentDbEpoch()).toBe(e0 + 1)
    })

    it('openOfflineDatabase 等待旧租户清理完成：pending 未决时不得打开新句柄', async () => {
        const { setPendingTenantCleanup } = await import('../src/offline/cleanup/pending-cleanup')
        let cleanupDone = false
        let release!: () => void
        const pending = new Promise<void>((resolve) => {
            release = () => { cleanupDone = true; resolve() }
        })
        setPendingTenantCleanup(pending)
        const db = await openFreshDb()
        try {
            setCurrentDbTenantId(TENANT_A)
            let opened = false
            const opening = openOfflineDatabase({ driver: db }).then(() => { opened = true })
            await new Promise((r) => setTimeout(r, 30))
            expect(opened).toBe(false)
            expect(cleanupDone).toBe(false)
            release()
            await opening
            expect(opened).toBe(true)
            expect(cleanupDone).toBe(true)
            await db.close()
        } finally {
            setPendingTenantCleanup(null)
            rmSync(db.name, { recursive: true, force: true })
        }
    })

    it('clearTenantData 只清当前租户：守卫删除其他租户数据必须红', async () => {
        const { clearTenantLocalData } = await import('../src/offline/cleanup/tenant-cleanup')
        const { applyProductDeltaPage, listProductArchiveRecords } = await import('../src/offline/index')
        // 静态守卫：clearTenantData 必须带 WHERE tenant_id = ?，不得全表删除
        const dbSrc = readFileSync(join(APP_MOBILE_DIR, 'src/offline/db/database.ts'), 'utf8')
        expect(dbSrc).toContain('DELETE FROM ${table} WHERE tenant_id = ?')
        expect(dbSrc).not.toContain('DELETE FROM ${table}`)')

        // 行为：A/B 两租户各写一条；清理 A 后 A 空、B 仍在
        const dbA = (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
        const dbB = (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
        try {
            await applyProductDeltaPage(dbA, TENANT_A, makeDeltaPage(1))
            await applyProductDeltaPage(dbB, TENANT_B, makeDeltaPage(2))
            expect(await listProductArchiveRecords(dbA, TENANT_A, { limit: 10 })).toHaveLength(1)

            const res = await clearTenantLocalData(TENANT_A, { openDb: async () => dbA, closeDb: async () => undefined })
            expect(res).toMatchObject({ ok: true, status: 'cleared', tenantId: TENANT_A })
            expect(await listProductArchiveRecords(dbA, TENANT_A, { limit: 10 })).toHaveLength(0)
            expect(await listProductArchiveRecords(dbB, TENANT_B, { limit: 10 })).toHaveLength(1)
            await dbA.close()
            await dbB.close()
        } finally {
            // 内存库无需删除文件
        }
    })

    function makeDeltaPage(skuId: number) {
        return {
            since: '1970-01-01T00:00:00.000Z',
            until: '2026-12-20T00:00:00.000Z',
            hasMore: false,
            changes: [{
                action: 'UPSERT',
                skuId,
                spuId: skuId,
                data: {
                    skuId, spuId: skuId, skuCode: `SKU-${skuId}`, barcode: `69${String(skuId).padStart(11, '0')}`,
                    skuName: '规格', spuName: '商品', baseUnit: '支', boxUnit: '提', boxRatio: 100,
                    retailPrice: 10, wholesalePrice: 8, costPrice: 5, miniappPrice: 9, storePrice: 9,
                    availableQty: 10, warningThreshold: 2, updatedAt: '2026-12-20T00:00:00.000Z',
                    units: [{ unitName: '支', ratio: 1, isBase: true, sortNo: 1, status: 1 }],
                    inventory: [{ storeId: 26, stockType: 'OFFLINE', physicalQty: 10, availableQty: 10, updatedAt: '2026-12-20T00:00:00.000Z' }],
                },
            }],
            inventoryScope: 'ALL_STORES' as const,
            storeId: null,
        }
    }
})
