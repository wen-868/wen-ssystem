/**
 * MS-MOB-ZXFORM-DB-IMPORT-GRAPH-03 · 构建期离线数据库单入口红线（H5 / App / 微信小程序）
 *
 * 在 Vite/Rollup 构建真实模块图上执行与源码 AST 守卫同一套白名单规则：
 *  - buildStart：先跑全量 AST 导入图守卫（覆盖动态 import 折叠/非字面量、间接重导出），有违规则构建失败；
 *  - moduleParsed：采集 Rollup 真实解析后的模块导入边（静态 + 动态）；
 *  - buildEnd：校验真实模块图，裸驱动模块只允许白名单边，test-only 不得进入生产图，
 *    且必须观察到 database→driver-factory→app-sqlite-driver 的受守护单入口链（未观察到即 fail-closed，
 *    防止钩子未被调用时构建被误放行）。
 * 任何违规抛错 → 对应构建 EXIT 非 0。
 */
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import {
  scanRepo,
  stripSourceExt,
  isRawModuleBase,
  isRawImportAllowed,
  formatViolation,
} from './offline-import-graph.mjs'

export const OFFLINE_IMPORT_GRAPH_PLUGIN_NAME = 'ache:offline-import-graph'
const DEFAULT_APP_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')

function toPosix(p) {
  return String(p).replace(/\\/g, '/')
}

function rootPrefix(projectRoot) {
  return toPosix(projectRoot).replace(/\/+$/, '')
}

/** 把 Rollup 模块 id / 依赖 id 归一化为相对 app-mobile 的路径；非项目内模块返回 null */
export function toProjectRel(rawId, projectRoot = DEFAULT_APP_ROOT) {
  if (typeof rawId !== 'string' || rawId.length === 0) return null
  if (rawId.startsWith('\0')) return null
  let id = rawId.split('?')[0]
  if (id.startsWith('/@fs/')) id = id.slice(4)
  id = toPosix(id)
  if (/^\/[A-Za-z]:\//.test(id)) id = id.slice(1)
  if (!/^[A-Za-z]:\//.test(id) && !id.startsWith('/')) {
    id = path.posix.normalize(path.posix.join(rootPrefix(projectRoot), id))
  }
  const root = rootPrefix(projectRoot)
  const lowerId = id.toLowerCase()
  const lowerRoot = root.toLowerCase()
  if (lowerId === lowerRoot) return ''
  if (lowerId.startsWith(`${lowerRoot}/`)) return id.slice(root.length + 1)
  return null
}

/**
 * 校验 Rollup 真实模块图（可单测：moduleGraph = Map<rawId, { importedIds, dynamicallyImportedIds }>）
 * @returns {{ ok: boolean, modules: number, edges: number, violations: Array<{file:string,rule:string,line:number,snippet:string,detail?:string}> }}
 */
export function verifyBuildModuleGraph(moduleGraph, options = {}) {
  const projectRoot = options.projectRoot ?? DEFAULT_APP_ROOT
  const modules = new Set()
  const edges = []
  const seenEdge = new Set()
  const violations = []
  for (const [rawId, info] of moduleGraph || []) {
    const importer = toProjectRel(rawId, projectRoot)
    if (!importer || !importer.startsWith('src/')) continue
    modules.add(importer)
    const deps = [...(info?.importedIds || []), ...(info?.dynamicallyImportedIds || [])]
    for (const depRaw of deps) {
      const dep = toProjectRel(depRaw, projectRoot)
      if (!dep || !dep.startsWith('src/')) continue
      modules.add(dep)
      const key = `${importer} -> ${dep}`
      if (seenEdge.has(key)) continue
      seenEdge.add(key)
      edges.push({ importer, target: dep })
    }
  }
  if (modules.size === 0) {
    violations.push({
      file: '<build>', rule: 'build-graph-empty', line: 0, snippet: 'moduleGraph',
      detail: '真实模块图为空：构建期钩子未采集到任何 src 模块，fail-closed',
    })
  }
  for (const m of modules) {
    if (stripSourceExt(m) === 'src/offline/db/test-only') {
      violations.push({
        file: m, rule: 'build-test-only-present', line: 0, snippet: 'test-only',
        detail: '测试专用裸驱动入口不得进入生产构建模块图',
      })
    }
  }
  for (const e of edges) {
    if (isRawModuleBase(e.target) && !isRawImportAllowed(e.importer, e.target)) {
      violations.push({
        file: e.importer, rule: 'build-forbidden-raw-edge', line: 0,
        snippet: `-> ${e.target}`,
        detail: `构建真实模块图出现非白名单裸驱动边 ${e.importer} -> ${e.target}`,
      })
    }
  }
  const hasEdge = (from, to) => edges.some((e) => stripSourceExt(e.importer) === from && stripSourceExt(e.target) === to)
  const chainBases = new Set([
    'src/offline/db/database',
    'src/offline/db/driver-factory',
    'src/offline/db/app-sqlite-driver',
  ])
  const touchesOfflineChain = [...modules].some((m) => chainBases.has(stripSourceExt(m)))
  if (touchesOfflineChain) {
    const hasDatabase = [...modules].some((m) => stripSourceExt(m) === 'src/offline/db/database')
    const hasFactoryEdge = hasEdge('src/offline/db/database', 'src/offline/db/driver-factory')
    const hasDriverEdge = hasEdge('src/offline/db/driver-factory', 'src/offline/db/app-sqlite-driver')
    if (!hasDatabase || !hasFactoryEdge || !hasDriverEdge) {
      violations.push({
        file: '<build>', rule: 'build-sanctioned-chain-missing', line: 0,
        snippet: 'database->driver-factory->app-sqlite-driver',
        detail: '构建模块图未观察到受守护单入口链，钩子可能未执行或链被改写，fail-closed',
      })
    }
  }
  return { ok: violations.length === 0, modules: modules.size, edges: edges.length, violations }
}

/**
 * Vite 构建插件：在 H5 / App / mp-weixin 的每次 buildStart→moduleParsed→buildEnd 全周期校验。
 */
export function offlineImportGraphPlugin(options = {}) {
  const projectRoot = options.projectRoot ?? DEFAULT_APP_ROOT
  const log = options.log ?? ((...args) => console.log(...args))
  const logError = options.error ?? ((...args) => console.error(...args))
  let graph = new Map()
  let astScanned = 0
  return {
    name: OFFLINE_IMPORT_GRAPH_PLUGIN_NAME,
    apply: 'build',
    enforce: 'pre',
    buildStart() {
      graph = new Map()
      astScanned = 0
      const platform = process.env.UNI_PLATFORM || 'unknown'
      const result = scanRepo(path.join(projectRoot, 'src'))
      astScanned = result.scanned
      log(`OFFLINE_IMPORT_GRAPH_AST platform=${platform} scanned=${result.scanned} violations=${result.violations.length}`)
      if (!result.ok) {
        for (const v of result.violations) logError(`OFFLINE_IMPORT_GRAPH_VIOLATION ${formatViolation(v)}`)
        throw new Error(`[offline-import-graph] AST 源码导入图守卫失败 platform=${platform} violations=${result.violations.length}（fail-closed）`)
      }
    },
    moduleParsed(info) {
      graph.set(info.id, {
        importedIds: [...(info.importedIds || [])],
        dynamicallyImportedIds: [...(info.dynamicallyImportedIds || [])],
      })
    },
    buildEnd(error) {
      if (error) return
      const platform = process.env.UNI_PLATFORM || 'unknown'
      const verdict = verifyBuildModuleGraph(graph, { projectRoot })
      log(`OFFLINE_IMPORT_GRAPH_BUILD platform=${platform} astScanned=${astScanned} modules=${verdict.modules} edges=${verdict.edges} violations=${verdict.violations.length}`)
      if (process.env.OFFLINE_IMPORT_GRAPH_DEBUG === '1') {
        for (const [rawId, info] of graph) {
          const rel = toProjectRel(rawId, projectRoot)
          if (!rel || !rel.startsWith('src/')) continue
          if (!rel.includes('offline/db') && !rel.includes('native/print')) continue
          const deps = [...(info.importedIds || []), ...(info.dynamicallyImportedIds || [])]
            .map((d) => toProjectRel(d, projectRoot))
            .filter(Boolean)
            .filter((d) => d.startsWith('src/offline/db'))
          log(`OFFLINE_IMPORT_GRAPH_DEBUG module=${rel} deps=[${deps.join(', ')}]`)
        }
      }
      if (!verdict.ok) {
        for (const v of verdict.violations) logError(`OFFLINE_IMPORT_GRAPH_VIOLATION ${formatViolation(v)}`)
        throw new Error(`[offline-import-graph] 构建模块图守卫失败 platform=${platform} violations=${verdict.violations.length}（fail-closed）`)
      }
      log(`OFFLINE_IMPORT_GRAPH_BUILD_PASS platform=${platform}`)
    },
  }
}

export default offlineImportGraphPlugin
