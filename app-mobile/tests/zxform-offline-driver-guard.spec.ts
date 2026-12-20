/**
 * MS-MOB-ZXFORM-DB-DRIVER-BYPASS-02 · 封死裸 SQLite 驱动旁路与单入口守卫
 *
 * 覆盖：公共导出入口不暴露裸驱动/驱动工厂/解析函数/测试专用打开函数；
 * 测试专用入口仅对测试可见；生产源码静态守卫零违规且有正负样本分辨力；
 * 经公共 openOfflineDatabase 打开的受守护代理语义不回退；守卫已接入 check:gates。
 */
import { describe, it, expect } from 'vitest'
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { join } from 'node:path'
import { createTestDb } from './helpers/test-db'
import {
    scanBarrelText,
    scanSourceText,
    scanRepo,
    BYPASS_SYMBOLS,
} from '../scripts/guard-offline-driver.mjs'
import {
    resetHandleRegistryForTest,
    invalidateAllHandles,
    setCurrentDbTenantId,
} from '../src/offline/db/db-handle-registry'

const APP_MOBILE_DIR = fileURLToPath(new URL('..', import.meta.url))
const readSrc = (rel: string): string => readFileSync(join(APP_MOBILE_DIR, rel), 'utf8')

describe('裸 SQLite 驱动旁路封死与单入口守卫', () => {
    it('公共 barrel 不暴露裸驱动/绕过入口；测试专用入口提供裸驱动能力', async () => {
        const offline = await import('../src/offline/index')
        const dbBarrel = await import('../src/offline/db/index')
        const testOnly = await import('../src/offline/db/test-only')

        for (const sym of BYPASS_SYMBOLS) {
            expect(Object.prototype.hasOwnProperty.call(offline, sym), `offline/index 不应导出 ${sym}`).toBe(false)
            expect(Object.prototype.hasOwnProperty.call(dbBarrel, sym), `offline/db/index 不应导出 ${sym}`).toBe(false)
            expect(Object.prototype.hasOwnProperty.call(testOnly, sym), `test-only 应提供 ${sym}`).toBe(true)
        }
        expect(typeof offline.openOfflineDatabase).toBe('function')
        expect(typeof dbBarrel.openOfflineDatabase).toBe('function')
        expect(typeof offline.openOfflineDatabase).toBe('function')
        // 两个 barrel 文本均不得出现绕过符号/路径（含 wildcard database 泄漏）
        expect(scanBarrelText('src/offline/index.ts', readSrc('src/offline/index.ts'))).toEqual([])
        expect(scanBarrelText('src/offline/db/index.ts', readSrc('src/offline/db/index.ts'))).toEqual([])
    })

    it('生产源码静态守卫：零绕过违规，且对裸驱动导入/调用有分辨力', () => {
        const result = scanRepo()
        expect(result.ok).toBe(true)
        expect(result.violations).toEqual([])
        expect(result.scanned).toBeGreaterThan(0)

        // 正样本：每类绕过必须被抓出
        expect(scanSourceText('src/components/Demo.vue', "import { AppSqliteDriver } from '@/offline/db/app-sqlite-driver'").length).toBeGreaterThan(0)
        expect(scanSourceText('src/pages/demo.ts', "import { resolveOfflineDriver } from '@/offline/db/database'\nresolveOfflineDriver(globalThis)").length).toBeGreaterThan(0)
        expect(scanSourceText('src/offline/sync/demo.ts', 'await openLocalDatabaseWithMigrations(db)').length).toBeGreaterThan(0)
        expect(scanSourceText('src/components/Demo.vue', "import { resolveOfflineDriver } from '@/offline/db/test-only'").length).toBeGreaterThan(0)
        expect(scanBarrelText('src/offline/index.ts', "export * from './db/app-sqlite-driver'").length).toBeGreaterThan(0)
        expect(scanBarrelText('src/offline/db/index.ts', "export { AppSqliteDriver } from './app-sqlite-driver'").length).toBeGreaterThan(0)
        expect(scanBarrelText('src/offline/db/index.ts', "export * from './database'").length).toBeGreaterThan(0)
        // 负样本：经单入口的合法用法不误报
        expect(scanSourceText('src/components/Clean.vue', "import { openOfflineDatabase } from '@/offline/db/database'\nopenOfflineDatabase()").length).toBe(0)
        expect(scanBarrelText('src/offline/db/index.ts', "export { openOfflineDatabase } from './database'").length).toBe(0)
    }, 20000)

    it('单入口打开语义不回退：openOfflineDatabase 返回受守护代理，失效后拒绝读写', async () => {
        resetHandleRegistryForTest()
        setCurrentDbTenantId('tenant-bypass')
        const db = createTestDb()
        try {
            const offline = await import('../src/offline/index')
            const guarded = await offline.openOfflineDatabase({ driver: db })
            const rows = await guarded.query<{ [key: string]: number }>('SELECT 1 AS v')
            expect(rows[0].v ?? rows[0]['1']).toBe(1)

            invalidateAllHandles()
            await expect(guarded.query('SELECT 1')).rejects.toMatchObject({ code: 'DB_HANDLE_INVALIDATED' })
            await expect(guarded.execute('SELECT 1')).rejects.toMatchObject({ code: 'DB_HANDLE_INVALIDATED' })
        } finally {
            resetHandleRegistryForTest()
            await db.close().catch(() => undefined)
        }
    })

    it('生产模块仍经单入口：页面/组件/桥接只导入 openOfflineDatabase，不出现裸驱动符号', () => {
        const prodFiles = [
            'src/components/ZxFormSetPage.vue',
            'src/components/AiFormConfirmCard.vue',
            'src/pages/sales/components/ZxSaleCreate.vue',
            'src/pages/products/products.vue',
            'src/pages/products/product-detail.vue',
        ]
        for (const rel of prodFiles) {
            const src = readSrc(rel)
            expect(src, `${rel} 应经 openOfflineDatabase`).toContain('openOfflineDatabase')
            expect(scanSourceText(rel, src), `${rel} 不应出现裸驱动旁路`).toEqual([])
        }
        // 同步/仓库/清理模块仍可通过公共 barrel 取得安全能力
        const offline = readSrc('src/offline/index.ts')
        expect(offline).toContain("export * from './db'")
        expect(offline).toContain("export * from './repositories'")
        expect(offline).toContain("export * from './sync'")
    })

    it('守卫已接入 check:gates：package.json 含 guard:offline-driver 并被串联执行', () => {
        const pkg = JSON.parse(readSrc('package.json'))
        expect(pkg.scripts['guard:offline-driver']).toBe('node scripts/guard-offline-driver.mjs')
        expect(String(pkg.scripts['check:gates'])).toContain('npm run guard:offline-driver')
        const guardSrc = readSrc('scripts/guard-offline-driver.mjs')
        expect(guardSrc).toContain('GUARD_OFFLINE_DRIVER_PASS')
        expect(guardSrc).toContain("import-app-sqlite-driver")
    })
})
