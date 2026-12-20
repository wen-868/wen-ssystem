/**
 * MS-MOB-ZXFORM-DB-IMPORT-GRAPH-03 · 裸驱动导入图与构建期守卫补强
 *
 * 覆盖：AST 导入图基线零违规；静态 / 动态 import（字面量、常量折叠、非字面量 fail-closed）/
 * require / type-only / 相对路径与 @ 别名；间接 barrel/helper 重导出污点传播；
 * 构建期 Vite 插件在违规模块图上抛错终止构建、合法链通过、空图/缺链 fail-closed；
 * vite.config.ts 三端构建统一接入；单入口受守护语义不回退。
 */
import { describe, it, expect } from 'vitest'
import { readFileSync, mkdtempSync, mkdirSync, writeFileSync, rmSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { join, dirname } from 'node:path'
import { tmpdir } from 'node:os'
import { scanRepo, scanSourceText, analyzeVirtualRepo } from '../scripts/offline-import-graph.mjs'
import {
    offlineImportGraphPlugin,
    verifyBuildModuleGraph,
    toProjectRel,
    OFFLINE_IMPORT_GRAPH_PLUGIN_NAME,
} from '../scripts/vite-plugin-offline-import-graph.mjs'
import { createTestDb } from './helpers/test-db'
import {
    resetHandleRegistryForTest,
    invalidateAllHandles,
    setCurrentDbTenantId,
} from '../src/offline/db/db-handle-registry'

const APP_MOBILE_DIR = fileURLToPath(new URL('..', import.meta.url)).replace(/\\/g, '/')
const readSrc = (rel: string): string => readFileSync(join(APP_MOBILE_DIR, rel), 'utf8')

/** 最小虚拟仓库：真实受守护单入口链（无任何违规） */
function cleanFiles(extra: Record<string, string> = {}): Map<string, string> {
    return new Map(Object.entries({
        'src/offline/db/types.ts': 'export interface LocalDatabase { open(): Promise<void> }',
        'src/offline/db/app-sqlite-driver.ts': "import type { LocalDatabase } from './types'\nexport class AppSqliteDriver implements LocalDatabase { async open() {} }\nexport function probeAppSqliteRuntime() { return { available: false } }\nexport function createAppSqliteDriver() { return new AppSqliteDriver() }",
        'src/offline/db/driver-factory.ts': "import { AppSqliteDriver, probeAppSqliteRuntime } from './app-sqlite-driver'\nexport function resolveOfflineDriver() { probeAppSqliteRuntime(); return new AppSqliteDriver() }",
        'src/offline/db/test-only.ts': "export * from './app-sqlite-driver'\nexport { resolveOfflineDriver } from './driver-factory'\nexport async function openLocalDatabaseWithMigrations() {}",
        'src/offline/db/database.ts': "import { resolveOfflineDriver } from './driver-factory'\nexport async function openOfflineDatabase() { return resolveOfflineDriver() }",
        'src/offline/db/index.ts': "export { openOfflineDatabase } from './database'",
        'src/pages/demo.ts': "import { openOfflineDatabase } from '@/offline/db/database'\nexport async function load() { return openOfflineDatabase() }",
        ...extra,
    }))
}

function violationsOf(extra: Record<string, string>) {
    return analyzeVirtualRepo(cleanFiles(extra)).violations
}

function makeFixture(): string {
    const root = mkdtempSync(join(tmpdir(), 'zxform-import-graph-'))
    for (const [rel, text] of cleanFiles()) {
        const file = join(root, rel)
        mkdirSync(dirname(file), { recursive: true })
        writeFileSync(file, text, 'utf8')
    }
    return root
}

function absId(root: string, rel: string): string {
    return join(root, rel).replace(/\\/g, '/')
}

function hookInfo(root: string, rel: string, deps: string[], dynamicDeps: string[] = []) {
    return {
        id: absId(root, rel),
        importedIds: deps.map((d) => absId(root, d)),
        dynamicallyImportedIds: dynamicDeps.map((d) => absId(root, d)),
    }
}

function makePlugin(root: string) {
    const logs: string[] = []
    const plugin = offlineImportGraphPlugin({
        projectRoot: root,
        log: (...args: unknown[]) => logs.push(args.map(String).join(' ')),
        error: (...args: unknown[]) => logs.push(args.map(String).join(' ')),
    }) as any
    return { plugin, logs }
}

describe('裸驱动 AST 导入图与构建期守卫', () => {
    it('AST 导入图基线：真实 src 零违规且能识别直接导入/符号引用/相对与别名绕过', () => {
        const result = scanRepo()
        expect(result.ok).toBe(true)
        expect(result.violations).toEqual([])
        expect(result.scanned).toBeGreaterThan(300)

        // 正样本：直接导入裸驱动、从 database 误导入解析函数并调用、相对路径访问内部工厂
        expect(scanSourceText('src/pages/demo.ts', "import { AppSqliteDriver } from '@/offline/db/app-sqlite-driver'").length).toBeGreaterThan(0)
        // 仅按目标模块判定（导入的是非裸驱动符号名的类型，只有 import-forbidden-target 规则能抓到）
        expect(scanSourceText('src/pages/demo.ts', "import type { AppSqliteDriverOptions } from '@/offline/db/app-sqlite-driver'\nexport type Opts = AppSqliteDriverOptions").some((v: any) => v.rule === 'static-forbidden-target')).toBe(true)
        expect(scanSourceText('src/pages/demo.ts', "import { resolveOfflineDriver } from '@/offline/db/database'\nresolveOfflineDriver(globalThis)").length).toBeGreaterThan(0)
        expect(scanSourceText('src/pages/demo.ts', "import { resolveOfflineDriver } from '../offline/db/driver-factory'\nexport const f = resolveOfflineDriver").length).toBeGreaterThan(0)
        expect(scanSourceText('src/pages/demo.ts', "import { AppSqliteDriver } from '../offline/db/app-sqlite-driver'\nvoid AppSqliteDriver").length).toBeGreaterThan(0)
        // 内部测试入口不得被生产源码导入
        expect(scanSourceText('src/pages/demo.ts', "import { resolveOfflineDriver } from '@/offline/db/test-only'\nvoid resolveOfflineDriver").length).toBeGreaterThan(0)
        // 负样本：经公共单入口的合法用法不误报
        expect(scanSourceText('src/pages/demo.ts', "import { openOfflineDatabase } from '@/offline/db/database'\nexport const load = () => openOfflineDatabase()")).toEqual([])
        // 真实仓库经单入口链的受守护调用不误报
        expect(analyzeVirtualRepo(cleanFiles()).violations).toEqual([])
    }, 20000)

    it('动态 import：可折叠常量/模板/相对路径命中违禁目标，非字面量 fail-closed，安全动态导入不误报', () => {
        // 卡 §五.1：拼接字面量绕过
        expect(scanSourceText('src/pages/demo.ts', "export async function load() { return import('@/offline/db/app-' + 'sqlite-driver') }").length).toBeGreaterThan(0)
        // 常量绑定 + 模板字符串折叠
        expect(scanSourceText('src/pages/demo.ts', "const DIR = '@/offline/db/'\nexport async function load() { return import(`${DIR}test-only`) }").length).toBeGreaterThan(0)
        // 括号/类型断言内的折叠表达式
        expect(scanSourceText('src/pages/demo.ts', "export async function load() { return import(('@/offline/db/' + 'driver-factory') as string) }").length).toBeGreaterThan(0)
        // 相对路径动态导入内部工厂
        expect(scanSourceText('src/pages/demo.ts', "export async function load() { return import('../offline/db/driver-factory') }").length).toBeGreaterThan(0)
        // 非字面量动态表达式：无法证明安全 -> fail-closed 违规
        const dynamicVar = scanSourceText('src/pages/demo.ts', 'export async function load(name: string) { return import(name) }')
        expect(dynamicVar.some((v: any) => v.rule === 'dynamic-non-static')).toBe(true)
        // 模板内嵌非常量表达式也不可折叠 -> 违规
        const dynamicTpl = scanSourceText('src/pages/demo.ts', 'export async function load(name: string) { return import(`@/offline/db/${name}`) }')
        expect(dynamicTpl.some((v: any) => v.rule === 'dynamic-non-static')).toBe(true)
        // 安全动态导入（真实 src 已有 import('@/native/print')）不误报
        expect(scanSourceText('src/pages/demo.ts', "export async function load() { return import('@/native/print') }")).toEqual([])

        // Vue SFC 真实 <script setup> 内动态导入同样被 AST 解析
        const sfc = "<template><view /></template>\n<script setup lang=\"ts\">\nconst mod = () => import('@/offline/db/' + 'test-only')\n</script>"
        expect(scanSourceText('src/pages/demo.vue', sfc).length).toBeGreaterThan(0)
    })

    it('间接 barrel/helper 重导出泄漏按导出污点传播识别（含别名与命名空间）', () => {
        // 卡 §五.2：新增 helper 间接 export * from ./test-only
        const helperStar = violationsOf({ 'src/offline/db/helper.ts': "export * from './test-only'" })
        expect(helperStar.some((v: any) => v.file === 'src/offline/db/helper.ts' && v.rule === 'export-forbidden-target')).toBe(true)
        expect(helperStar.some((v: any) => v.rule === 'export-tainted-driver-binding' && String(v.snippet).includes('AppSqliteDriver'))).toBe(true)
        // 二级 helper 再重导出（间接链）
        const chain = violationsOf({
            'src/offline/db/helper.ts': "export * from './test-only'",
            'src/offline/db/indirect.ts': "export * from './helper'",
        })
        expect(chain.some((v: any) => v.file === 'src/offline/db/indirect.ts' && v.rule === 'export-tainted-driver-binding')).toBe(true)
        // 别名重导出：resolveOfflineDriver as safeName
        const alias = violationsOf({ 'src/offline/alias.ts': "export { resolveOfflineDriver as safeName } from '@/offline/db/driver-factory'" })
        expect(alias.some((v: any) => v.rule === 'reexport-raw-symbol')).toBe(true)
        expect(alias.some((v: any) => v.rule === 'export-tainted-driver-binding' && String(v.snippet).includes('safeName'))).toBe(true)
        // 命名空间重导出
        const ns = violationsOf({ 'src/offline/ns.ts': "export * as raw from '@/offline/db/app-sqlite-driver'" })
        expect(ns.some((v: any) => v.rule === 'export-forbidden-target')).toBe(true)
        expect(ns.some((v: any) => v.rule === 'export-tainted-driver-binding' && String(v.snippet).includes('raw'))).toBe(true)
        // 公共 barrel 通配 database 仍禁止
        expect(violationsOf({ 'src/offline/db/index.ts': "export * from './database'" }).some((v: any) => v.rule === 'barrel-wildcard-database')).toBe(true)
        // 仅导入但未重导出的合法消费者不产生污点导出违规
        const consumer = violationsOf({ 'src/pages/consumer.ts': "import { openOfflineDatabase } from '@/offline/db/database'\nexport const load = () => openOfflineDatabase()" })
        expect(consumer).toEqual([])
    })

    it('require()/import=require 与 type-only 导入同样按真实解析结果判定', () => {
        const reqCall = scanSourceText('src/pages/demo.ts', "export const raw = require('@/offline/db/app-sqlite-driver')")
        expect(reqCall.some((v: any) => v.rule === 'require-forbidden-target')).toBe(true)
        const reqNonStatic = scanSourceText('src/pages/demo.ts', 'export const raw = require(name)')
        expect(reqNonStatic.some((v: any) => v.rule === 'require-non-static')).toBe(true)
        const importEquals = scanSourceText('src/pages/demo.ts', "import raw = require('@/offline/db/driver-factory')\nvoid raw")
        expect(importEquals.some((v: any) => v.rule === 'require-forbidden-target')).toBe(true)
        // type-only 导入裸驱动模块也拒绝（源码级引用红线）
        const sfc = "<template><view /></template>\n<script setup lang=\"ts\">\nimport type { AppSqliteDriver } from '@/offline/db/app-sqlite-driver'\ntype Raw = AppSqliteDriver\n</script>"
        expect(scanSourceText('src/pages/demo.vue', sfc).length).toBeGreaterThan(0)
        expect(scanSourceText('src/pages/demo.ts', "import type { LocalDatabase } from '@/offline/db/types'\nexport type X = LocalDatabase")).toEqual([])
    })

    it('构建期插件：违规模块图抛错终止构建，合法链通过，空图/缺链 fail-closed', () => {
        const root = makeFixture()
        try {
            // 合法真实图（模拟 Rollup moduleParsed 采集）：仓内链完整 -> buildEnd 不抛
            const ok = makePlugin(root)
            expect(ok.plugin.name).toBe(OFFLINE_IMPORT_GRAPH_PLUGIN_NAME)
            expect(ok.plugin.apply).toBe('build')
            expect(typeof ok.plugin.buildStart).toBe('function')
            expect(typeof ok.plugin.moduleParsed).toBe('function')
            expect(typeof ok.plugin.buildEnd).toBe('function')
            expect(() => ok.plugin.buildStart()).not.toThrow()
            ok.plugin.moduleParsed(hookInfo(root, 'src/offline/db/database.ts', ['src/offline/db/driver-factory.ts']))
            ok.plugin.moduleParsed(hookInfo(root, 'src/offline/db/driver-factory.ts', ['src/offline/db/app-sqlite-driver.ts']))
            ok.plugin.moduleParsed(hookInfo(root, 'src/offline/db/app-sqlite-driver.ts', []))
            ok.plugin.moduleParsed(hookInfo(root, 'src/pages/demo.ts', ['src/offline/db/database.ts']))
            expect(() => ok.plugin.buildEnd()).not.toThrow()
            expect(ok.logs.some((l) => l.includes('OFFLINE_IMPORT_GRAPH_BUILD_PASS platform='))).toBe(true)
            expect(ok.logs.some((l) => l.includes('OFFLINE_IMPORT_GRAPH_AST'))).toBe(true)

            // 违规真实图：页面直接 import 裸驱动（buildEnd 必须抛错终止构建）
            const bad = makePlugin(root)
            bad.plugin.buildStart()
            bad.plugin.moduleParsed(hookInfo(root, 'src/offline/db/database.ts', ['src/offline/db/driver-factory.ts']))
            bad.plugin.moduleParsed(hookInfo(root, 'src/offline/db/driver-factory.ts', ['src/offline/db/app-sqlite-driver.ts']))
            bad.plugin.moduleParsed(hookInfo(root, 'src/offline/db/app-sqlite-driver.ts', []))
            bad.plugin.moduleParsed(hookInfo(root, 'src/pages/demo.ts', ['src/offline/db/app-sqlite-driver.ts']))
            expect(() => bad.plugin.buildEnd()).toThrow()
            expect(bad.logs.some((l) => l.includes('build-forbidden-raw-edge'))).toBe(true)
            expect(bad.logs.some((l) => l.includes('OFFLINE_IMPORT_GRAPH_BUILD_PASS'))).toBe(false)

            // 动态 import 边进入真实模块图同样是违规边
            const dyn = makePlugin(root)
            dyn.plugin.buildStart()
            dyn.plugin.moduleParsed(hookInfo(root, 'src/offline/db/database.ts', ['src/offline/db/driver-factory.ts']))
            dyn.plugin.moduleParsed(hookInfo(root, 'src/offline/db/driver-factory.ts', ['src/offline/db/app-sqlite-driver.ts']))
            dyn.plugin.moduleParsed(hookInfo(root, 'src/offline/db/app-sqlite-driver.ts', []))
            dyn.plugin.moduleParsed(hookInfo(root, 'src/pages/demo.ts', [], ['src/offline/db/test-only.ts']))
            expect(() => dyn.plugin.buildEnd()).toThrow()

            // 钩子未采集到任何模块（例如未执行 moduleParsed）-> fail-closed
            const empty = makePlugin(root)
            empty.plugin.buildStart()
            expect(() => empty.plugin.buildEnd()).toThrow()
            expect(empty.logs.some((l) => l.includes('build-graph-empty'))).toBe(true)

            // 图中出现 database 但缺少受守护链 -> fail-closed
            const noChain = makePlugin(root)
            noChain.plugin.buildStart()
            noChain.plugin.moduleParsed(hookInfo(root, 'src/offline/db/database.ts', ['src/offline/db/types.ts']))
            noChain.plugin.moduleParsed(hookInfo(root, 'src/pages/demo.ts', ['src/offline/db/database.ts']))
            expect(() => noChain.plugin.buildEnd()).toThrow()
            expect(noChain.logs.some((l) => l.includes('build-sanctioned-chain-missing'))).toBe(true)

            // 过滤 node_modules / 虚拟模块：只统计项目 src 内真实模块
            expect(toProjectRel('\0virtual:mock', root)).toBeNull()
            expect(String(toProjectRel('node_modules/vue/dist/vue.js', root) ?? '')).not.toMatch(/^src\//)
            const verdict = verifyBuildModuleGraph(new Map(), { projectRoot: root })
            expect(verdict.ok).toBe(false)
            expect(verdict.violations.some((v: any) => v.rule === 'build-graph-empty')).toBe(true)
            // 附属小图（不含离线库链）不要求链自证，但必须非空
            const sideBuild = verifyBuildModuleGraph(new Map([
                [absId(root, 'src/pages/demo.ts'), { importedIds: [absId(root, 'src/offline/db/types.ts')], dynamicallyImportedIds: [] }],
            ]), { projectRoot: root })
            expect(sideBuild.ok).toBe(true)
            expect(sideBuild.modules).toBeGreaterThan(0)
        } finally {
            rmSync(root, { recursive: true, force: true })
        }
    })

    it('构建期守卫已接入 vite.config.ts：三端构建统一注册，源码 AST 守卫同周期执行', () => {
        const vite = readSrc('vite.config.ts')
        expect(vite).toContain("from './scripts/vite-plugin-offline-import-graph.mjs'")
        expect(vite).toContain('offlineImportGraphPlugin()')
        const marker = vite.indexOf('offlineImportGraphPlugin(),')
        const pluginsStart = vite.indexOf('plugins: [')
        expect(pluginsStart).toBeGreaterThan(-1)
        expect(marker).toBeGreaterThan(pluginsStart)
        // 插件在 buildStart 同步执行源码 AST 守卫（与构建同周期，不依赖后置 CI）
        const pluginSrc = readSrc('scripts/vite-plugin-offline-import-graph.mjs')
        expect(pluginSrc).toContain('apply: \'build\'')
        expect(pluginSrc).toContain('scanRepo(path.join(projectRoot, \'src\'))')
        expect(pluginSrc).toContain('build-forbidden-raw-edge')
        expect(pluginSrc).toContain('build-sanctioned-chain-missing')
        // 守卫脚本与 check:gates 接线保持
        const pkg = JSON.parse(readSrc('package.json'))
        expect(pkg.scripts['guard:offline-driver']).toBe('node scripts/guard-offline-driver.mjs')
        expect(String(pkg.scripts['check:gates'])).toContain('npm run guard:offline-driver')
        expect(readSrc('scripts/guard-offline-driver.mjs')).toContain('typescript-ast')
    })

    it('单入口打开语义不回退：openOfflineDatabase 返回受守护代理，失效后拒绝读写', async () => {
        resetHandleRegistryForTest()
        setCurrentDbTenantId('tenant-import-graph')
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
})
