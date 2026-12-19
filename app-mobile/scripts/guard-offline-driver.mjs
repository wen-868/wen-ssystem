#!/usr/bin/env node
/**
 * MS-MOB-ZXFORM-DB-DRIVER-BYPASS-02 · 离线数据库单入口（受守护打开）静态 fail-closed 守卫
 *
 * 目标：生产代码只能经 openOfflineDatabase 获得受句柄生命周期守卫的代理；
 * 裸 SQLite 驱动类/工厂/解析函数/测试专用打开函数不得从公共导出入口暴露，
 * 生产 src（排除 src/offline/db 内部实现）不得直接导入 app-sqlite-driver、调用
 * resolveOfflineDriver / openLocalDatabaseWithMigrations / 构造 AppSqliteDriver。
 *
 * 规则：
 *  A) 公共 barrel（src/offline/index.ts、src/offline/db/index.ts）不得出现绕过符号
 *     （AppSqliteDriver / createAppSqliteDriver / resolveOfflineDriver /
 *       openLocalDatabaseWithMigrations / probeAppSqliteRuntime / app-sqlite-driver /
 *       test-only / driver-factory），db/index.ts 不得用通配 `export * from './database'`；
 *  B) 扫描 src/**\/*.{ts,vue}（排除 src/offline/db/**）：禁止直接导入 app-sqlite-driver /
 *     test-only / driver-factory 路径，禁止出现裸驱动构造/解析/迁移打开符号。
 *
 * 用法：
 *   node scripts/guard-offline-driver.mjs          扫描本仓 src（含 --src 同义）
 *   node scripts/guard-offline-driver.mjs --self-test  正负样本自检（证扫描器有分辨力）
 * 退出码：0 = 零违规且自检通过；1 = 有违规或自检失败。
 */
import { readFileSync, readdirSync, statSync } from 'node:fs'
import { dirname, join, resolve, relative } from 'node:path'
import { fileURLToPath } from 'node:url'

const HERE = dirname(fileURLToPath(import.meta.url))
const APP_MOBILE = resolve(HERE, '..')
const SRC_ROOT = join(APP_MOBILE, 'src')

export const BYPASS_SYMBOLS = [
  'AppSqliteDriver',
  'createAppSqliteDriver',
  'resolveOfflineDriver',
  'openLocalDatabaseWithMigrations',
  'probeAppSqliteRuntime',
]

const FORBIDDEN_PATH_TOKENS = ['app-sqlite-driver', 'db/test-only', 'test-only', 'driver-factory']

const BARRELS = ['src/offline/index.ts', 'src/offline/db/index.ts']

function lineOf(text, index) {
  let line = 1
  for (let i = 0; i < index; i++) if (text.charCodeAt(i) === 10) line += 1
  return line
}

function pushMatches(violations, relPath, text, patterns) {
  for (const [rule, regex] of patterns) {
    regex.lastIndex = 0
    let m
    while ((m = regex.exec(text)) !== null) {
      violations.push({ file: relPath, rule, line: lineOf(text, m.index), snippet: m[0].slice(0, 80) })
      if (m[0].length === 0) regex.lastIndex += 1
    }
  }
}

/**
 * 检查公共 barrel 文本是否暴露绕过入口。
 * relPath 为相对 app-mobile 的路径，如 src/offline/index.ts。
 */
export function scanBarrelText(relPath, text) {
  const violations = []
  const normalized = relPath.replace(/\\/g, '/')
  if (!BARRELS.includes(normalized)) return violations
  pushMatches(violations, normalized, text, [
    ['barrel-bypass-symbol', /\b(?:AppSqliteDriver|createAppSqliteDriver|resolveOfflineDriver|openLocalDatabaseWithMigrations|probeAppSqliteRuntime)\b/g],
    ['barrel-bypass-path', /(?:app-sqlite-driver|test-only|driver-factory)/g],
  ])
  if (normalized === 'src/offline/db/index.ts') {
    pushMatches(violations, normalized, text, [
      ['barrel-wildcard-database', /export\s+\*\s+from\s+['"]\.\/database['"]/g],
    ])
  }
  return violations
}

/** 检查生产源码文本（非 barrel 文件）是否绕过受守护入口 */
export function scanSourceText(relPath, text) {
  const violations = []
  const normalized = relPath.replace(/\\/g, '/')
  if (normalized.startsWith('src/offline/db/')) return violations
  if (BARRELS.includes(normalized)) {
    // barrel 自身按 barrel 规则判定（同时仍不允许裸驱动路径/符号）
  }
  // 禁止的导入路径
  pushMatches(violations, normalized, text, [
    ['import-app-sqlite-driver', /from\s+['"][^'"]*app-sqlite-driver[^'"]*['"]/g],
    ['import-test-only-entry', /from\s+['"][^'"]*(?:test-only|driver-factory)[^'"]*['"]/g],
  ])
  // 禁止的绕过符号 / 裸驱动构造
  pushMatches(violations, normalized, text, [
    ['bypass-symbol', /\b(?:AppSqliteDriver|createAppSqliteDriver|resolveOfflineDriver|openLocalDatabaseWithMigrations|probeAppSqliteRuntime)\b/g],
  ])
  return violations
}

function walkSrc(dir, out = []) {
  for (const name of readdirSync(dir)) {
    const full = join(dir, name)
    const st = statSync(full)
    if (st.isDirectory()) walkSrc(full, out)
    else out.push(full)
  }
  return out
}

/** 扫描本仓 src（生产入口与业务源码） */
export function scanRepo(srcRoot = SRC_ROOT) {
  const violations = []
  for (const file of walkSrc(srcRoot)) {
    if (!/\.(?:ts|vue|tsx|js|jsx|mjs)$/.test(file)) continue
    const rel = relative(join(srcRoot, '..'), file).replace(/\\/g, '/')
    const text = readFileSync(file, 'utf8')
    if (rel.startsWith('src/offline/db/')) {
      // 内部实现由公共 barrel 规则约束其对外暴露面；其自身允许导入裸驱动
      for (const v of scanBarrelText(rel, text)) violations.push(v)
      continue
    }
    for (const v of scanBarrelText(rel, text)) violations.push(v)
    for (const v of scanSourceText(rel, text)) violations.push(v)
  }
  return { ok: violations.length === 0, scanned: walkSrc(srcRoot).length, violations }
}

function selfTest() {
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
  console.log(`GUARD_OFFLINE_DRIVER scanned=${result.scanned} violations=${result.violations.length}`)
  for (const v of result.violations) {
    console.log(`VIOLATION ${v.file}:${v.line} rule=${v.rule} snippet=${v.snippet}`)
  }
  const st = selfTest()
  console.log(`GUARD_OFFLINE_DRIVER_SELF_TEST ${st.passed}/${st.total}`)
  const ok = result.ok && st.ok
  console.log(ok ? 'GUARD_OFFLINE_DRIVER_PASS' : 'GUARD_OFFLINE_DRIVER_FAIL')
  process.exit(ok ? 0 : 1)
}
