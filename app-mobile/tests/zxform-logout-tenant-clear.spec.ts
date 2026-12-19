/**
 * MS-MOB-ZXFORM-LOGOUT-TENANT-CLEAR-01 · 退出登录/切换租户本地数据清理接线
 *
 * 覆盖：logout() 以当前 tenantId 调用统一清理入口、清空当前租户 14 张业务表、保留其他租户、
 * 不触碰认证秘密存储、清理失败 fail-closed（不静默 reLaunch）、H5 previewOnly 明确跳过不伪造成功、
 * 切换租户复用同一清理入口且新租户不混旧数据、非法 tenantId 不绕过守卫、openOfflineDatabase 等待清理。
 */
import { describe, it, expect, beforeEach, afterEach, vi } from 'vitest'
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { join } from 'node:path'
import { createPinia, setActivePinia } from 'pinia'
import { createTestDb, type NodeSqliteTestDb } from './helpers/test-db'
import {
    applyProductDeltaPage,
    saveSaleLocalDocument,
    enqueueSaleOutbox,
    countTenantRows,
    TENANT_SCOPED_TABLES,
    type ProductDeltaData,
    type ProductDeltaPage,
    type SaleDocumentInput,
} from '../src/offline/index'
import { openLocalDatabaseWithMigrations } from '../src/offline/db/test-only'
import {
    clearTenantLocalData,
    listTenantCleanupAudit,
    clearTenantCleanupAudit,
} from '../src/offline/cleanup/tenant-cleanup'
import {
    waitForPendingTenantCleanup,
    getPendingTenantCleanup,
} from '../src/offline/cleanup/pending-cleanup'

const h = vi.hoisted(() => {
    const storageCalls = {
        setToken: 0, removeToken: 0, setUser: 0, removeUser: 0, setTenant: 0, removeTenant: 0,
        setCsrfToken: 0, removeCsrfToken: 0, clearSavedCredentials: 0, setRememberMe: 0,
    }
    const uniCalls = {
        showToast: [] as any[],
        reLaunch: [] as any[],
        removeStorageSync: [] as string[],
        setStorageSync: [] as string[],
        getStorageSync: [] as string[],
    }
    const storageState: { user: any; tenant: any } = { user: null, tenant: null }
    const dbControl: { openImpl: (() => Promise<any>) | null; openCalls: number; closeCalls: number } = {
        openImpl: null, openCalls: 0, closeCalls: 0,
    }
    const loginState: { next: any; calls: any[] } = { next: null, calls: [] }
    ;(globalThis as any).uni = {
        getStorageSync: (k: string) => { uniCalls.getStorageSync.push(k); return '' },
        setStorageSync: (k: string, v: any) => { uniCalls.setStorageSync.push(k); void v },
        removeStorageSync: (k: string) => { uniCalls.removeStorageSync.push(k) },
        showToast: (opts: any) => { uniCalls.showToast.push(opts) },
        reLaunch: (opts: any) => { uniCalls.reLaunch.push(opts) },
    }
    return { storageCalls, uniCalls, storageState, dbControl, loginState }
})

vi.mock('@/api/storage', () => ({
    setToken: vi.fn(() => { h.storageCalls.setToken += 1 }),
    removeToken: vi.fn(() => { h.storageCalls.removeToken += 1 }),
    setUser: vi.fn(() => { h.storageCalls.setUser += 1 }),
    removeUser: vi.fn(() => { h.storageCalls.removeUser += 1 }),
    setTenant: vi.fn(() => { h.storageCalls.setTenant += 1 }),
    removeTenant: vi.fn(() => { h.storageCalls.removeTenant += 1 }),
    setCsrfToken: vi.fn(() => { h.storageCalls.setCsrfToken += 1 }),
    removeCsrfToken: vi.fn(() => { h.storageCalls.removeCsrfToken += 1 }),
    clearSavedCredentials: vi.fn(() => { h.storageCalls.clearSavedCredentials += 1 }),
    setRememberMe: vi.fn(() => { h.storageCalls.setRememberMe += 1 }),
    getUser: vi.fn(() => h.storageState.user),
    getTenant: vi.fn(() => h.storageState.tenant),
}))

vi.mock('@/api/modules/auth', () => ({
    authApi: {
        login: vi.fn(async (params: any) => { h.loginState.calls.push(params); return h.loginState.next }),
        getProfile: vi.fn(async () => ({})),
    },
}))

vi.mock('@/offline/db/database', async (importOriginal) => {
    const actual = await importOriginal<any>()
    return {
        ...actual,
        openOfflineDatabase: vi.fn(async () => {
            h.dbControl.openCalls += 1
            if (h.dbControl.openImpl) return await h.dbControl.openImpl()
            throw new Error('test db not configured')
        }),
        closeOfflineDatabase: vi.fn(async () => {
            h.dbControl.closeCalls += 1
        }),
    }
})

import { useUserStore } from '../src/stores/user'

const APP_MOBILE_DIR = fileURLToPath(new URL('..', import.meta.url))
const readSrc = (rel: string): string => readFileSync(join(APP_MOBILE_DIR, rel), 'utf8')
const TENANT_A = 'tenant-logout-a'
const TENANT_B = 'tenant-logout-b'
const TENANT_C = 'tenant-logout-c'

function makeDelta(skuId: number, barcode: string): ProductDeltaData {
    return {
        skuId, spuId: skuId, skuCode: `SKU-${skuId}`, spuCode: `SPU-${skuId}`, barcode,
        skuName: '规格A', volume: '500ml', packaging: '盒装', baseUnit: '支', boxUnit: '提', boxRatio: 100,
        spuUnit: '提', spuStatus: 'ON_SALE', spuEnabled: 1, temperature: 'NORMAL', traceEnabled: 1, status: 1,
        spuName: `商品${skuId}`, categoryId: 3, categoryName: '白酒', brandName: '品牌', origin: '贵州',
        specs: '500ml*6', alcoholContent: '52%vol', mainImage: '', retailPrice: 199, wholesalePrice: 180,
        costPrice: 120, miniappPrice: 195, storePrice: 190, availableQty: 30, warningThreshold: 5,
        updatedAt: '2026-12-19T00:00:00.000Z',
        units: [{ unitName: '支', ratio: 1, isBase: true, barcode: `U${skuId}`, retailPrice: 2, wholesalePrice: 1.5, storePrice: 2, miniappPrice: 2, sortNo: 1, status: 1 }],
        inventory: [{ storeId: 26, stockType: 'OFFLINE', physicalQty: 40, availableQty: 30, updatedAt: '2026-12-19T00:00:00.000Z' }],
    }
}

function makePage(skuId: number, barcode: string): ProductDeltaPage {
    return {
        since: '1970-01-01T00:00:00.000Z', until: '2026-12-19T00:00:00.000Z', hasMore: false,
        changes: [{ action: 'UPSERT', skuId, spuId: skuId, data: makeDelta(skuId, barcode) }],
        inventoryScope: 'ALL_STORES', storeId: null,
    }
}

function makeSaleInput(clientId: string): SaleDocumentInput {
    return {
        clientId, customerId: 7, customerName: '清理测试客户', customerMobile: '13800000000',
        storeId: 26, storeName: '测试门店', saleType: 'CASH', remark: '清理测试',
        items: [{
            lineNo: 1, skuId: 101, skuName: '规格A', inputUnit: '提', inputQty: 1, inputFactor: 100,
            mainUnit: '盒', mainFactor: 10, baseQty: 100, unitPrice: 199, amount: 1990, isGift: false,
            unitsSnapshot: [{ name: '支', baseFactor: 1, isBase: true }], priceType: 'RETAIL',
        }],
    }
}

async function seedTenant(db: NodeSqliteTestDb, tenantId: string, clientId: string, skuId: number): Promise<void> {
    await applyProductDeltaPage(db, tenantId, makePage(skuId, `69${String(skuId).padStart(11, '0')}`))
    const saved = await saveSaleLocalDocument(db, tenantId, makeSaleInput(clientId))
    await enqueueSaleOutbox(db, tenantId, saved.document)
}

async function freshDb(): Promise<NodeSqliteTestDb> {
    return (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
}

function loginResult(tenantId: string, token = 'tok-1') {
    return {
        token,
        csrfToken: 'csrf-1',
        user: { id: 1, username: 'u', realName: 'U', avatar: '', roles: ['ADMIN'], storeId: 9, tenantId, permissions: ['*'] },
    } as any
}

function resetSpies(): void {
    for (const key of Object.keys(h.storageCalls) as Array<keyof typeof h.storageCalls>) h.storageCalls[key] = 0
    h.uniCalls.showToast.length = 0
    h.uniCalls.reLaunch.length = 0
    h.uniCalls.removeStorageSync.length = 0
    h.uniCalls.setStorageSync.length = 0
    h.uniCalls.getStorageSync.length = 0
    h.storageState.user = null
    h.storageState.tenant = null
    h.dbControl.openImpl = null
    h.dbControl.openCalls = 0
    h.dbControl.closeCalls = 0
    h.loginState.next = null
    h.loginState.calls.length = 0
    clearTenantCleanupAudit()
}

describe('退出登录本地租户清理接线（logout → 统一清理入口）', () => {
    let db: NodeSqliteTestDb
    beforeEach(async () => {
        resetSpies()
        setActivePinia(createPinia())
        db = await freshDb()
    })
    afterEach(async () => {
        await db.close().catch(() => undefined)
    })

    it('logout() 以当前 tenantId 调用清理入口：清空当前租户 14 表、保留其他租户、认证清理与跳转保留', async () => {
        await seedTenant(db, TENANT_A, 'client-a', 101)
        await seedTenant(db, TENANT_B, 'client-b', 201)
        const store = useUserStore()
        store.applyLoginResult(loginResult(TENANT_A))
        h.dbControl.openImpl = async () => db
        clearTenantCleanupAudit()

        const ok = await store.logout()
        expect(ok).toBe(true)
        const audit = listTenantCleanupAudit()
        expect(audit).toHaveLength(1)
        expect(audit[0]).toMatchObject({ ok: true, status: 'cleared', tenantId: TENANT_A, clearedTables: TENANT_SCOPED_TABLES.length })
        expect(h.dbControl.openCalls).toBe(1)
        expect(h.dbControl.closeCalls).toBe(1)

        for (const table of TENANT_SCOPED_TABLES) {
            expect(await countTenantRows(db, table, TENANT_A), `当前租户表 ${table} 未清空`).toBe(0)
        }
        // 其他租户数据保留
        expect(await countTenantRows(db, 'zx_local_document', TENANT_B)).toBe(1)
        expect(await countTenantRows(db, 'zx_form_record', TENANT_B)).toBe(1)
        expect(await countTenantRows(db, 'zx_outbox', TENANT_B)).toBe(1)
        // 既有退出行为保留：认证态清除 + 记住凭证清除 + 回登录页
        expect(h.storageCalls.removeToken).toBeGreaterThan(0)
        expect(h.storageCalls.removeUser).toBeGreaterThan(0)
        expect(h.storageCalls.removeTenant).toBeGreaterThan(0)
        expect(h.storageCalls.removeCsrfToken).toBeGreaterThan(0)
        expect(h.storageCalls.clearSavedCredentials).toBeGreaterThan(0)
        expect(h.storageCalls.setRememberMe).toBeGreaterThan(0)
        expect(h.uniCalls.reLaunch).toHaveLength(1)
        expect(String(h.uniCalls.reLaunch[0].url)).toContain('/pages/login/login?logout=1')
        expect(store.token).toBe('')
        expect(store.user).toBeNull()
        expect(store.tenant).toBeNull()
    })

    it('logout() 清理失败 fail-closed：不 reLaunch、不清认证态，保留登录态并给出用户可见错误', async () => {
        const store = useUserStore()
        store.applyLoginResult(loginResult(TENANT_A))
        h.dbControl.openImpl = async () => ({
            previewOnly: false,
            transaction: async () => { throw Object.assign(new Error('SQLITE_IOERR: disk full'), { code: 'SQLITE_IOERR' }) },
            close: async () => undefined,
        })
        clearTenantCleanupAudit()

        const ok = await store.logout()
        expect(ok).toBe(false)
        const audit = listTenantCleanupAudit()
        expect(audit[audit.length - 1]).toMatchObject({ ok: false, status: 'failed', tenantId: TENANT_A, code: 'SQLITE_IOERR' })
        expect(h.uniCalls.reLaunch).toHaveLength(0)
        expect(h.storageCalls.removeToken).toBe(0)
        expect(h.storageCalls.clearSavedCredentials).toBe(0)
        expect(store.token).toBe('tok-1')
        expect(store.user).not.toBeNull()
        expect(store.tenant?.id).toBe(TENANT_A)
        expect(h.uniCalls.showToast.length).toBeGreaterThan(0)
        expect(String(h.uniCalls.showToast[h.uniCalls.showToast.length - 1].title)).toContain('SQLITE_IOERR')
    })

    it('logout() H5 previewOnly：明确跳过并记录，不伪造 cleared 成功，退出流程继续', async () => {
        const store = useUserStore()
        store.applyLoginResult(loginResult(TENANT_A))
        const transactionSpy = vi.fn(async () => { throw new Error('previewOnly 不得执行事务') })
        h.dbControl.openImpl = async () => ({ previewOnly: true, transaction: transactionSpy, close: async () => undefined })
        clearTenantCleanupAudit()

        const ok = await store.logout()
        expect(ok).toBe(true)
        const audit = listTenantCleanupAudit()
        expect(audit).toHaveLength(1)
        expect(audit[0].status).toBe('skipped_preview')
        expect(audit[0].status).not.toBe('cleared')
        expect(audit[0].message).toContain('previewOnly')
        expect(audit[0].clearedTables).toBeUndefined()
        expect(transactionSpy).not.toHaveBeenCalled()
        expect(h.uniCalls.reLaunch).toHaveLength(1)
        expect(store.token).toBe('')
    })
})

describe('统一清理入口：作用域 / 守卫 / 不触碰认证存储', () => {
    let db: NodeSqliteTestDb
    beforeEach(async () => {
        resetSpies()
        db = await freshDb()
    })
    afterEach(async () => {
        await db.close().catch(() => undefined)
    })

    it('clearTenantLocalData 只清当前租户：14 表清空、其他租户保留、非法/空 tenantId 不绕过守卫', async () => {
        await seedTenant(db, TENANT_A, 'client-a', 101)
        await seedTenant(db, TENANT_B, 'client-b', 201)
        const res = await clearTenantLocalData(TENANT_A, { openDb: async () => db, closeDb: async () => undefined })
        expect(res).toMatchObject({ ok: true, status: 'cleared', tenantId: TENANT_A, clearedTables: TENANT_SCOPED_TABLES.length })
        for (const table of TENANT_SCOPED_TABLES) expect(await countTenantRows(db, table, TENANT_A)).toBe(0)
        expect(await countTenantRows(db, 'zx_local_document', TENANT_B)).toBe(1)
        expect(await countTenantRows(db, 'zx_form_record', TENANT_B)).toBe(1)

        // 空租户：明确 no_tenant，不打开库、不删除任何数据
        let opened = false
        const empty = await clearTenantLocalData('   ', { openDb: async () => { opened = true; return db } })
        expect(empty).toMatchObject({ ok: true, status: 'no_tenant', tenantId: null })
        expect(opened).toBe(false)
        expect(await countTenantRows(db, 'zx_local_document', TENANT_B)).toBe(1)

        // 非法 tenantId（含控制字符）：assertTenantId 拒绝，不打开库、不删除任何数据
        opened = false
        const invalid = await clearTenantLocalData('bad\u0001tenant', { openDb: async () => { opened = true; return db } })
        expect(invalid).toMatchObject({ ok: false, status: 'failed', code: 'INVALID_TENANT' })
        expect(opened).toBe(false)
        expect(await countTenantRows(db, 'zx_local_document', TENANT_B)).toBe(1)

        // 清理失败：返回 failed，不抛错、不假报成功
        const failed = await clearTenantLocalData(TENANT_B, { openDb: async () => { throw new Error('DB_OPEN_FAILED') } })
        expect(failed).toMatchObject({ ok: false, status: 'failed', tenantId: TENANT_B })
        expect(failed.message).toContain('DB_OPEN_FAILED')
        expect(await countTenantRows(db, 'zx_local_document', TENANT_B)).toBe(1)
    })

    it('clearTenantLocalData 不触碰认证秘密存储与 localStorage：仅清理租户业务表', async () => {
        await seedTenant(db, TENANT_A, 'client-a', 101)
        resetSpies()
        const res = await clearTenantLocalData(TENANT_A, { openDb: async () => db, closeDb: async () => undefined })
        expect(res.status).toBe('cleared')
        for (const key of Object.keys(h.storageCalls) as Array<keyof typeof h.storageCalls>) {
            expect(h.storageCalls[key], `清理入口不得触碰认证存储 ${key}`).toBe(0)
        }
        expect(h.uniCalls.removeStorageSync).toHaveLength(0)
        expect(h.uniCalls.setStorageSync).toHaveLength(0)
        const src = readSrc('src/offline/cleanup/tenant-cleanup.ts')
        for (const forbidden of ['removeToken', 'removeUser', 'removeTenant', 'clearSavedCredentials', 'removeStorageSync', 'localStorage', 'sessionStorage']) {
            expect(src, `清理入口不得引用 ${forbidden}`).not.toContain(forbidden)
        }
    })
})

describe('切换租户 / 登录新租户复用同一清理入口', () => {
    let db: NodeSqliteTestDb
    beforeEach(async () => {
        resetSpies()
        setActivePinia(createPinia())
        db = await freshDb()
    })
    afterEach(async () => {
        await db.close().catch(() => undefined)
    })

    it('applyLoginResult 切换租户：清理旧租户（同一入口）、新租户读不到旧数据、同租户登录不清理；login() 同链路', async () => {
        await seedTenant(db, TENANT_A, 'client-a', 101)
        await seedTenant(db, TENANT_B, 'client-b', 201)
        const store = useUserStore()
        h.dbControl.openImpl = async () => db
        store.applyLoginResult(loginResult(TENANT_A))
        // 同租户登录：不得清理本租户数据
        clearTenantCleanupAudit()
        store.applyLoginResult(loginResult(TENANT_A, 'tok-same'))
        await waitForPendingTenantCleanup()
        expect(listTenantCleanupAudit()).toHaveLength(0)
        expect(await countTenantRows(db, 'zx_local_document', TENANT_A)).toBe(1)

        // 切换租户 A → B：登记 pending 清理，复用同一入口清理旧租户 A
        store.applyLoginResult(loginResult(TENANT_B, 'tok-2'))
        expect(getPendingTenantCleanup()).not.toBeNull()
        await waitForPendingTenantCleanup()
        expect(getPendingTenantCleanup()).toBeNull()
        const audit = listTenantCleanupAudit()
        expect(audit).toHaveLength(1)
        expect(audit[0]).toMatchObject({ ok: true, status: 'cleared', tenantId: TENANT_A })
        for (const table of TENANT_SCOPED_TABLES) expect(await countTenantRows(db, table, TENANT_A)).toBe(0)
        // 新租户 B 自己的数据保留、读不到 A 的旧数据
        expect(await countTenantRows(db, 'zx_local_document', TENANT_B)).toBe(1)
        expect(store.tenant?.id).toBe(TENANT_B)

        // 登录新租户 C（store.login → authApi.login → applyLoginResult）：同链路清理旧租户 B
        h.loginState.next = loginResult(TENANT_C, 'tok-3')
        await store.login('u', 'p', false)
        await waitForPendingTenantCleanup()
        expect(h.loginState.calls).toHaveLength(1)
        const audit2 = listTenantCleanupAudit()
        expect(audit2).toHaveLength(2)
        expect(audit2[1]).toMatchObject({ ok: true, status: 'cleared', tenantId: TENANT_B })
        for (const table of TENANT_SCOPED_TABLES) expect(await countTenantRows(db, table, TENANT_B)).toBe(0)
        expect(await countTenantRows(db, 'zx_local_document', TENANT_C)).toBe(0)
        expect(store.tenant?.id).toBe(TENANT_C)
        expect(store.token).toBe('tok-3')
    })

    it('静态守卫：logout 源码真实接入清理入口、失败关闭不 reLaunch；database 打开前等待 pending 清理', () => {
        const userSrc = readSrc('src/stores/user.ts')
        expect(userSrc).toContain("from '@/offline/cleanup/tenant-cleanup'")
        expect(userSrc).toContain('await clearTenantLocalData(currentTenantId)')
        expect(userSrc).toContain('if (!cleanup.ok)')
        expect(userSrc).toContain('return false')
        expect(userSrc).toContain('scheduleTenantSwitchCleanup(previousTenantId, nextTenantId)')
        // 失败分支必须先于认证态清理与 reLaunch
        const cleanupIdx = userSrc.indexOf('await clearTenantLocalData(currentTenantId)')
        const failIdx = userSrc.indexOf('if (!cleanup.ok)')
        const removeIdx = userSrc.indexOf('removeToken()')
        const relaunchIdx = userSrc.indexOf("reLaunch({ url: '/pages/login/login?logout=1'")
        expect(cleanupIdx).toBeGreaterThan(0)
        expect(failIdx).toBeGreaterThan(cleanupIdx)
        expect(removeIdx).toBeGreaterThan(failIdx)
        expect(relaunchIdx).toBeGreaterThan(failIdx)
        expect(userSrc).toContain("reLaunch({ url: '/pages/login/login?logout=1', noTransition: true })")
        const profileSrc = readSrc('src/pages/profile/profile.vue')
        expect(profileSrc).toContain('userStore.logout()')
        const cleanupSrc = readSrc('src/offline/cleanup/tenant-cleanup.ts')
        expect(cleanupSrc).toContain('assertTenantId(raw)')
        expect(cleanupSrc).toContain('await clearTenantData(db, id)')
        expect(cleanupSrc).toContain('openOfflineDatabase({ skipPendingCleanup: true })')
        expect(cleanupSrc).toContain('closeOfflineDatabase(db)')
        expect(cleanupSrc).toContain("status: 'skipped_preview'")
        const dbSrc = readSrc('src/offline/db/database.ts')
        expect(dbSrc).toContain('waitForPendingTenantCleanup()')
        expect(dbSrc).toContain('skipPendingCleanup')
    })
})

