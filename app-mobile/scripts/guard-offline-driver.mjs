#!/usr/bin/env node
/**
 * MS-MOB-ZXFORM-DB-IMPORT-GRAPH-03 · 离线数据库单入口 AST / 模块导入图守卫
 *
 * 由纯文本扫描升级为 TypeScript AST + 模块导入图 fail-closed 守卫
 * （实现见 scripts/offline-import-graph.mjs）：
 *  - 静态 import / export ... from / import=require / require() / 动态 import()；
 *  - 动态 import：字符串字面量、可静态折叠常量表达式（+ 拼接、模板、const 绑定）、
 *    非字面量动态表达式一律违规；
 *  - 相对路径 / `@/` 别名解析到真实模块，间接 barrel / helper 重导出泄漏按导出污点传播识别；
 *  - 裸驱动依赖只允许白名单边（driver-factory→app-sqlite-driver、database→driver-factory、
 *    test-only→内部模块）；test-only 不得进入生产图；
 *  - 公共 barrel 仅显式命名导出安全能力（禁止 `export * from './database'`）。
 *
 * 旧规则名（self-test 兼容）：import-app-sqlite-driver / import-test-only-entry / bypass-symbol。
 * 用法：
 *   node scripts/guard-offline-driver.mjs            扫描 src 全量 AST 导入图
 *   node scripts/guard-offline-driver.mjs --self-test  正负样本自检
 * 退出码：0 = 零违规且自检通过；1 = 有违规或自检失败。
 */
import {
  BYPASS_SYMBOLS,
  scanBarrelText,
  scanSourceText,
  scanRepo,
  analyzeVirtualRepo,
  formatViolation,
} from './offline-import-graph.mjs'
import { fileURLToPath } from 'node:url'
import { resolve } from 'node:path'

export { BYPASS_SYMBOLS, scanBarrelText, scanSourceText, scanRepo, analyzeVirtualRepo }

function selfTest() {
  const graphFiles = (extra) => new Map(Object.entries({
    'src/offline/db/types.ts': 'export interface LocalDatabase { open(): Promise<void> }',
    'src/offline/db/app-sqlite-driver.ts': "import type { LocalDatabase } from './types'\nexport class AppSqliteDriver implements LocalDatabase { async open() {} }\nexport function probeAppSqliteRuntime() { return { available: false } }\nexport function createAppSqliteDriver() { return new AppSqliteDriver() }",
    'src/offline/db/driver-factory.ts': "import { AppSqliteDriver, probeAppSqliteRuntime } from './app-sqlite-driver'\nexport function resolveOfflineDriver() { probeAppSqliteRuntime(); return new AppSqliteDriver() }",
    'src/offline/db/test-only.ts': "export * from './app-sqlite-driver'\nexport { resolveOfflineDriver } from './driver-factory'\nexport async function openLocalDatabaseWithMigrations() {}",
    'src/offline/db/database.ts': "import { resolveOfflineDriver } from './driver-factory'\nexport async function openOfflineDatabase() { return resolveOfflineDriver() }",
    'src/offline/db/index.ts': "export { openOfflineDatabase } from './database'",
    'src/pages/demo.ts': "import { openOfflineDatabase } from '@/offline/db/database'\nexport async function load() { return openOfflineDatabase() }",
    ...extra,
  }))
  const cases = [
    {
      name: 'barrel re-export AppSqliteDriver',
      violations: scanBarrelText('src/offline/index.ts', "export * from './db/app-sqlite-driver'"),
      expectHit: true,
    },
    {
      name: 'barrel named re-export createAppSqliteDriver',
      violations: scanBarrelText('src/offline/index.ts', "export { createAppSqliteDriver } from './db'"),
      expectHit: true,
    },
    {
      name: 'barrel wildcard database leak',
      violations: scanBarrelText('src/offline/db/index.ts', "export * from './database'"),
      expectHit: true,
    },
    {
      name: 'source import app-sqlite-driver',
      violations: scanSourceText('src/components/Demo.vue', "import { AppSqliteDriver } from '@/offline/db/app-sqlite-driver'"),
      expectHit: true,
    },
    {
      name: 'source call resolveOfflineDriver',
      violations: scanSourceText('src/pages/demo.ts', "import { resolveOfflineDriver } from '@/offline/db/database'\nresolveOfflineDriver(globalThis)"),
      expectHit: true,
    },
    {
      name: 'source call openLocalDatabaseWithMigrations',
      violations: scanSourceText('src/offline/sync/demo.ts', 'await openLocalDatabaseWithMigrations(db)'),
      expectHit: true,
    },
    {
      name: 'source import test-only entry',
      violations: scanSourceText('src/components/Demo.vue', "import { resolveOfflineDriver } from '@/offline/db/test-only'"),
      expectHit: true,
    },
    {
      name: 'clean source text',
      violations: scanSourceText('src/components/Clean.vue', "import { openOfflineDatabase } from '@/offline/db/database'\nopenOfflineDatabase()"),
      expectHit: false,
    },
    {
      name: 'clean db barrel',
      violations: scanBarrelText('src/offline/db/index.ts', "export { openOfflineDatabase } from './database'"),
      expectHit: false,
    },
    {
      name: 'internal driver impl allowed',
      violations: scanSourceText('src/offline/db/app-sqlite-driver.ts', 'export class AppSqliteDriver {}'),
      expectHit: false,
    },
    {
      name: 'dynamic import folded concat to raw driver',
      violations: scanSourceText('src/pages/demo.ts', "export async function load() { return import('@/offline/db/app-' + 'sqlite-driver') }"),
      expectHit: true,
    },
    {
      name: 'dynamic import template const to test-only',
      violations: scanSourceText('src/pages/demo.ts', "const DIR = '@/offline/db/'\nexport async function load() { return import(`${DIR}test-only`) }"),
      expectHit: true,
    },
    {
      name: 'dynamic import non-static expression fail-closed',
      violations: scanSourceText('src/pages/demo.ts', 'export async function load(name: string) { return import(name) }'),
      expectHit: true,
    },
    {
      name: 'dynamic import relative alias to driver-factory',
      violations: scanSourceText('src/pages/demo.ts', "export async function load() { return import('../offline/db/driver-factory') }"),
      expectHit: true,
    },
    {
      name: 'require raw driver',
      violations: scanSourceText('src/pages/demo.ts', "export const raw = require('@/offline/db/app-sqlite-driver')"),
      expectHit: true,
    },
    {
      name: 'helper export * from test-only leakage',
      violations: analyzeVirtualRepo(graphFiles({ 'src/offline/db/helper.ts': "export * from './test-only'" })).violations,
      expectHit: true,
    },
    {
      name: 'indirect helper re-export chain leakage',
      violations: analyzeVirtualRepo(graphFiles({
        'src/offline/db/helper.ts': "export { resolveOfflineDriver as safeName } from './driver-factory'",
        'src/offline/db/indirect.ts': "export * from './helper'",
      })).violations,
      expectHit: true,
    },
    {
      name: 'clean virtual repo sanctioned chain',
      violations: analyzeVirtualRepo(graphFiles({})).violations,
      expectHit: false,
    },
    {
      name: 'safe dynamic import of app module',
      violations: scanSourceText('src/pages/demo.ts', "export async function load() { return import('@/native/print') }"),
      expectHit: false,
    },
  ]
  let passed = 0
  for (const c of cases) {
    const hit = c.violations.length > 0
    if (hit === c.expectHit) passed += 1
    else console.error(`SELF_TEST_FAIL ${c.name} expectHit=${c.expectHit} got=${hit}`)
  }
  return { passed, total: cases.length, ok: passed === cases.length }
}

const isMain = process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)
if (isMain) {
  const args = process.argv.slice(2)
  if (args.includes('--self-test')) {
    const st = selfTest()
    console.log(`GUARD_OFFLINE_DRIVER_SELF_TEST ${st.passed}/${st.total}`)
    process.exit(st.ok ? 0 : 1)
  }
  const result = scanRepo()
  console.log(`GUARD_OFFLINE_IMPORT_GRAPH engine=typescript-ast scanned=${result.scanned} violations=${result.violations.length}`)
  console.log(`GUARD_OFFLINE_DRIVER scanned=${result.scanned} violations=${result.violations.length}`)
  for (const v of result.violations) console.log(formatViolation(v))
  const st = selfTest()
  console.log(`GUARD_OFFLINE_DRIVER_SELF_TEST ${st.passed}/${st.total}`)
  const ok = result.ok && st.ok
  console.log(ok ? 'GUARD_OFFLINE_DRIVER_PASS' : 'GUARD_OFFLINE_DRIVER_FAIL')
  process.exit(ok ? 0 : 1)
}
