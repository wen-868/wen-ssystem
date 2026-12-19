/**
 * MS-MOB-ZXFORM-DB-IMPORT-GRAPH-03 · 离线数据库单入口 AST / 模块导入图守卫引擎
 *
 * 目标：把「生产代码只能经受守护 openOfflineDatabase 打开离线库」从文本规则升级为
 * TypeScript AST + 模块导入图 fail-closed 红线：
 *  1) 静态 import / export-from / import=require / require() / 动态 import() 全部解析；
 *     动态 import 支持字符串字面量、可静态折叠常量表达式（+ 拼接、模板、const 绑定）；
 *     非字面量/不可折叠动态表达式一律违规（fail-closed）。
 *  2) 解析相对路径与 `@/` 别名到真实模块，覆盖间接 barrel/helper 重导出泄漏。
 *  3) 只允许白名单边访问裸驱动模块：
 *       driver-factory  -> app-sqlite-driver
 *       database        -> driver-factory
 *       test-only       -> app-sqlite-driver / driver-factory（测试专用，不得进入生产图）
 *     其它任何生产模块直接或间接引用裸驱动依赖即失败关闭。
 *  4) 导出污点传播：任何非源模块（公共 barrel、新增 helper、间接重导出）暴露裸驱动/
 *     工厂/解析/测试专用打开符号即违规。
 *
 * 说明：文件扩展名探测用文件系统真实文件集合；单文件语法级 API（scanSourceText /
 * scanBarrelText）保留给既有守卫 spec 与自检。
 */
import ts from 'typescript'
import { readFileSync, readdirSync, statSync } from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const HERE = path.dirname(fileURLToPath(import.meta.url))
export const APP_MOBILE_DIR = path.resolve(HERE, '..')
export const SRC_ROOT = path.join(APP_MOBILE_DIR, 'src')

export const BYPASS_SYMBOLS = Object.freeze([
  'AppSqliteDriver',
  'createAppSqliteDriver',
  'resolveOfflineDriver',
  'openLocalDatabaseWithMigrations',
  'probeAppSqliteRuntime',
])

const RAW_SYMBOL_SET = new Set(BYPASS_SYMBOLS)

/** 裸驱动 / 工厂 / 测试专用入口模块（相对 app-mobile，无扩展名） */
export const RAW_MODULE_BASES = Object.freeze([
  'src/offline/db/app-sqlite-driver',
  'src/offline/db/driver-factory',
  'src/offline/db/test-only',
])

/** 允许直接 import 裸驱动模块的（importer → 目标）白名单边 */
export const ALLOWED_RAW_IMPORTERS = Object.freeze({
  'src/offline/db/app-sqlite-driver': Object.freeze(['src/offline/db/driver-factory', 'src/offline/db/test-only']),
  'src/offline/db/driver-factory': Object.freeze(['src/offline/db/database', 'src/offline/db/test-only']),
  'src/offline/db/test-only': Object.freeze([]),
})

/** 允许 export ... from 裸驱动模块的白名单边（仅测试专用入口） */
export const ALLOWED_RAW_EXPORT_FROM = Object.freeze({
  'src/offline/db/app-sqlite-driver': Object.freeze(['src/offline/db/test-only']),
  'src/offline/db/driver-factory': Object.freeze(['src/offline/db/test-only']),
  'src/offline/db/test-only': Object.freeze([]),
})

/** 可以合法导出/引用裸驱动符号的源模块 / 单入口实现模块 */
const RAW_ORIGIN_BASES = new Set(RAW_MODULE_BASES)
const RAW_SYMBOL_ALLOWED_BASES = new Set([...RAW_MODULE_BASES, 'src/offline/db/database'])
const BARREL_RELS = new Set(['src/offline/index.ts', 'src/offline/db/index.ts'])

const SOURCE_EXT_RE = /\.(?:ts|tsx|mts|cts|js|jsx|mjs|cjs|vue)$/i
const SCRIPT_EXT = /\.[^./]+$/

function normalizeRel(rel) {
  return String(rel).replace(/\\/g, '/').replace(/^\.\//, '')
}

/** 去掉扩展名（保留 /index 与目录结构） */
export function stripSourceExt(rel) {
  return normalizeRel(rel).replace(SOURCE_EXT_RE, '')
}

function baseOf(rel) {
  return stripSourceExt(rel)
}

export function isRawModuleBase(rel) {
  return RAW_MODULE_BASES.includes(stripSourceExt(rel))
}

/** 目标为裸驱动模块时，只有白名单边允许；非裸驱动目标恒允许 */
export function isRawImportAllowed(importerRel, targetRel) {
  const targetBase = stripSourceExt(targetRel)
  if (!RAW_MODULE_BASES.includes(targetBase)) return true
  const importerBase = stripSourceExt(importerRel)
  return (ALLOWED_RAW_IMPORTERS[targetBase] || []).includes(importerBase)
}

function isRawExportFromAllowed(importerRel, targetRel) {
  const targetBase = stripSourceExt(targetRel)
  if (!RAW_MODULE_BASES.includes(targetBase)) return true
  const importerBase = stripSourceExt(importerRel)
  return (ALLOWED_RAW_EXPORT_FROM[targetBase] || []).includes(importerBase)
}

function lineOf(sf, node) {
  return sf.getLineAndCharacterOfPosition(node.getStart(sf)).line + 1
}

function snippetOf(sf, node, max = 100) {
  return node.getText(sf).replace(/\s+/g, ' ').slice(0, max)
}

function scriptBlocks(rel, text) {
  if (!/\.vue$/i.test(rel)) return [text]
  const blocks = []
  const re = /<script\b[^>]*>([\s\S]*?)<\/script>/gi
  let m
  while ((m = re.exec(text)) !== null) {
    const contentStart = m.index + m[0].indexOf('>') + 1
    let newlines = 0
    for (let i = 0; i < contentStart; i++) if (text.charCodeAt(i) === 10) newlines += 1
    blocks.push('\n'.repeat(newlines) + m[1])
  }
  // 兼容既有自检/单文件 API 直接传入裸 TS 文本并使用 .vue 文件名
  return blocks.length > 0 ? blocks : [text]
}

function scriptKindFor(rel) {
  if (/\.tsx$/i.test(rel)) return ts.ScriptKind.TSX
  if (/\.jsx$/i.test(rel)) return ts.ScriptKind.JSX
  if (/\.(?:js|mjs|cjs)$/i.test(rel)) return ts.ScriptKind.JS
  return ts.ScriptKind.TS
}

/** 收集文件内 const 字符串常量；同名冲突/不可求值标记为不可用（返回 null） */
function collectConstEnv(sf) {
  const candidates = []
  const visit = (node) => {
    if (ts.isVariableDeclarationList(node) && (node.flags & ts.NodeFlags.Const) !== 0) {
      for (const decl of node.declarations) {
        if (decl.initializer && ts.isIdentifier(decl.name)) {
          candidates.push({ name: decl.name.text, init: decl.initializer })
        }
      }
    }
    ts.forEachChild(node, visit)
  }
  visit(sf)
  const env = new Map()
  const ambiguous = new Set()
  for (let pass = 0; pass < candidates.length + 1; pass++) {
    let changed = false
    for (const c of candidates) {
      if (ambiguous.has(c.name)) continue
      const v = evaluateString(c.init, env)
      if (v === null) continue
      if (env.has(c.name)) {
        if (env.get(c.name) !== v) {
          ambiguous.add(c.name)
          env.delete(c.name)
          changed = true
        }
      } else {
        env.set(c.name, v)
        changed = true
      }
    }
    if (!changed) break
  }
  return env
}

/** 静态字符串折叠：字面量、模板、+ 拼接、const 绑定、括号/断言 */
export function evaluateString(expr, env = new Map()) {
  if (!expr) return null
  if (ts.isStringLiteral(expr) || ts.isNoSubstitutionTemplateLiteral(expr)) return expr.text
  if (ts.isTemplateExpression(expr)) {
    let out = expr.head.text
    for (const span of expr.templateSpans) {
      const v = evaluateString(span.expression, env)
      if (v === null) return null
      out += v + span.literal.text
    }
    return out
  }
  if (ts.isParenthesizedExpression(expr)) return evaluateString(expr.expression, env)
  if (ts.isAsExpression(expr) || ts.isSatisfiesExpression(expr) || ts.isNonNullExpression(expr)) {
    return evaluateString(expr.expression, env)
  }
  if (expr.kind === ts.SyntaxKind.TypeAssertionExpression) return evaluateString(expr.expression, env)
  if (ts.isBinaryExpression(expr) && expr.operatorToken.kind === ts.SyntaxKind.PlusToken) {
    const left = evaluateString(expr.left, env)
    const right = evaluateString(expr.right, env)
    return left === null || right === null ? null : left + right
  }
  if (ts.isIdentifier(expr)) {
    const v = env.get(expr.text)
    return v === undefined ? null : v
  }
  return null
}

function leftmostIdentifier(expr) {
  let cur = expr
  for (;;) {
    if (ts.isParenthesizedExpression(cur) || ts.isAsExpression(cur) || ts.isNonNullExpression(cur) || ts.isSatisfiesExpression(cur)) {
      cur = cur.expression
    } else if (cur.kind === ts.SyntaxKind.TypeAssertionExpression) {
      cur = cur.expression
    } else if (ts.isPropertyAccessExpression(cur)) {
      cur = cur.expression
    } else {
      break
    }
  }
  return ts.isIdentifier(cur) ? cur.text : null
}

function isRawSymbolRef(expr) {
  const id = leftmostIdentifier(expr)
  return id !== null && RAW_SYMBOL_SET.has(id)
}

/** 解析模块说明符：@/ 别名 → src/；相对路径 → 归一化。裸包名返回 null */
function candidateBase(fromRel, spec) {
  const s = String(spec)
  if (s.startsWith('@/')) return normalizeRel(`src/${s.slice(2)}`)
  if (s.startsWith('./') || s.startsWith('../')) {
    return normalizeRel(path.posix.join(path.posix.dirname(normalizeRel(fromRel)), s))
  }
  if (s.startsWith('/')) return normalizeRel(s.replace(/^\/+/, ''))
  return null
}

function resolveSpec(fromRel, spec, filesMap) {
  const base = candidateBase(fromRel, spec)
  if (base === null) return null
  if (filesMap) {
    const tries = [
      base,
      `${base}.ts`, `${base}.tsx`, `${base}.mts`, `${base}.cts`,
      `${base}.js`, `${base}.jsx`, `${base}.mjs`, `${base}.cjs`, `${base}.vue`,
      `${base}/index.ts`, `${base}/index.tsx`, `${base}/index.js`, `${base}/index.vue`, `${base}/index.mjs`,
    ]
    for (const t of tries) if (filesMap.has(t)) return t
  }
  return base
}

function analyzeModule(rel, text) {
  const info = {
    rel,
    imports: [],
    importBindings: [],
    exportStars: [],
    exportNamespaces: [],
    reexportNamed: [],
    localExportNamed: [],
    ownRawExports: new Set(),
    defaultRaw: false,
    symbolUsages: [],
  }
  for (const script of scriptBlocks(rel, text)) {
    const sf = ts.createSourceFile(`${rel}${SCRIPT_EXT.test(rel) ? '' : '.ts'}`, script, ts.ScriptTarget.Latest, true, scriptKindFor(rel))
    const env = collectConstEnv(sf)
    for (const stmt of sf.statements) {
      if (ts.isImportDeclaration(stmt) && stmt.moduleSpecifier && ts.isStringLiteral(stmt.moduleSpecifier)) {
        const spec = stmt.moduleSpecifier.text
        info.imports.push({ kind: 'static', spec, static: true, line: lineOf(sf, stmt), snippet: snippetOf(sf, stmt) })
        const clause = stmt.importClause
        if (clause) {
          if (clause.name) info.importBindings.push({ spec, importedName: 'default', localName: clause.name.text })
          if (clause.namedBindings) {
            if (ts.isNamespaceImport(clause.namedBindings)) {
              info.importBindings.push({ spec, importedName: '*', localName: clause.namedBindings.name.text })
            } else if (ts.isNamedImports(clause.namedBindings)) {
              for (const el of clause.namedBindings.elements) {
                info.importBindings.push({
                  spec,
                  importedName: (el.propertyName ?? el.name).text,
                  localName: el.name.text,
                })
              }
            }
          }
        }
      } else if (ts.isImportEqualsDeclaration(stmt)) {
        const ref = stmt.moduleReference
        if (ts.isExternalModuleReference(ref) && ref.expression && ts.isStringLiteral(ref.expression)) {
          const spec = ref.expression.text
          info.imports.push({ kind: 'require', spec, static: true, line: lineOf(sf, stmt), snippet: snippetOf(sf, stmt) })
          info.importBindings.push({ spec, importedName: '*', localName: stmt.name.text })
        }
      } else if (ts.isExportDeclaration(stmt)) {
        const spec = stmt.moduleSpecifier && ts.isStringLiteral(stmt.moduleSpecifier) ? stmt.moduleSpecifier.text : null
        const line = lineOf(sf, stmt)
        if (stmt.exportClause && ts.isNamedExports(stmt.exportClause)) {
          for (const el of stmt.exportClause.elements) {
            const importedName = (el.propertyName ?? el.name).text
            const exportedName = el.name.text
            if (spec) info.reexportNamed.push({ spec, importedName, exportedName, line, snippet: snippetOf(sf, stmt) })
            else info.localExportNamed.push({ localName: importedName, exportedName, line, snippet: snippetOf(sf, stmt) })
          }
        } else if (stmt.exportClause && ts.isNamespaceExport(stmt.exportClause)) {
          if (spec) info.exportNamespaces.push({ spec, exportedName: stmt.exportClause.name.text, line, snippet: snippetOf(sf, stmt) })
        } else if (!stmt.exportClause && spec) {
          info.exportStars.push({ spec, line, snippet: snippetOf(sf, stmt) })
        }
      } else if (ts.isExportAssignment(stmt)) {
        if (isRawSymbolRef(stmt.expression)) info.defaultRaw = true
      } else {
        const mods = ts.canHaveModifiers(stmt) ? ts.getModifiers(stmt) : undefined
        const isExported = Boolean(mods && mods.some((m) => m.kind === ts.SyntaxKind.ExportKeyword))
        if (isExported) {
          if (ts.isClassDeclaration(stmt) || ts.isFunctionDeclaration(stmt) || ts.isInterfaceDeclaration(stmt) || ts.isTypeAliasDeclaration(stmt) || ts.isEnumDeclaration(stmt)) {
            const name = stmt.name?.text
            if (name && RAW_SYMBOL_SET.has(name)) info.ownRawExports.add(name)
          } else if (ts.isVariableStatement(stmt)) {
            for (const d of stmt.declarationList.declarations) {
              if (d.initializer && ts.isIdentifier(d.name) && RAW_SYMBOL_SET.has(d.name.text)) info.ownRawExports.add(d.name.text)
            }
          }
        }
      }
    }
    const visit = (node) => {
      if (ts.isCallExpression(node)) {
        const isDynamicImport = node.expression.kind === ts.SyntaxKind.ImportKeyword
        const isRequire = ts.isIdentifier(node.expression) && node.expression.text === 'require'
        if (isDynamicImport || isRequire) {
          const arg = node.arguments[0]
          const folded = arg ? evaluateString(arg, env) : null
          info.imports.push({
            kind: isDynamicImport ? 'dynamic' : 'require',
            spec: folded,
            static: folded !== null,
            line: lineOf(sf, node),
            snippet: snippetOf(sf, node),
          })
        }
      }
      if (ts.isIdentifier(node) && RAW_SYMBOL_SET.has(node.text)) {
        info.symbolUsages.push({ name: node.text, line: lineOf(sf, node) })
      }
      ts.forEachChild(node, visit)
    }
    visit(sf)
  }
  return info
}

function addViolation(violations, seen, v) {
  const key = `${v.file}|${v.rule}|${v.line}|${v.snippet}`
  if (seen.has(key)) return
  seen.add(key)
  violations.push(v)
}

/** 对内存中的模块集合（rel → 源码文本，rel 形如 src/...）执行完整导入图与导出污点分析 */
export function analyzeVirtualRepo(filesMap) {
  const violations = []
  const seen = new Set()
  const modules = new Map()
  for (const [rel, text] of filesMap) modules.set(normalizeRel(rel), analyzeModule(normalizeRel(rel), text))

  // ---------- 第一层：直接导入 / 动态导入 / require / 重导出路径 ----------
  for (const info of modules.values()) {
    const rel = info.rel
    for (const imp of info.imports) {
      if ((imp.kind === 'dynamic' || imp.kind === 'require') && !imp.static) {
        addViolation(violations, seen, {
          file: rel, rule: `${imp.kind}-non-static`, line: imp.line,
          snippet: imp.snippet,
          detail: '动态导入/require 说明符不可静态折叠，fail-closed 拒绝',
        })
        continue
      }
      const target = resolveSpec(rel, imp.spec, filesMap)
      if (target && isRawModuleBase(target) && !isRawImportAllowed(rel, target)) {
        addViolation(violations, seen, {
          file: rel, rule: `${imp.kind}-forbidden-target`, line: imp.line,
          snippet: imp.snippet,
          detail: `禁止 ${imp.kind} 裸驱动模块 ${stripSourceExt(target)}（仅限白名单边）`,
        })
      }
    }
    for (const group of [info.exportStars, info.exportNamespaces, info.reexportNamed]) {
      for (const ex of group) {
        const target = resolveSpec(rel, ex.spec, filesMap)
        if (target && isRawModuleBase(target) && !isRawExportFromAllowed(rel, target)) {
          addViolation(violations, seen, {
            file: rel, rule: 'export-forbidden-target', line: ex.line,
            snippet: ex.snippet,
            detail: `禁止从裸驱动模块 ${stripSourceExt(target)} 重导出（仅 test-only 例外）`,
          })
        }
      }
    }
    if (baseOf(rel) === 'src/offline/db/index') {
      for (const ex of info.exportStars) {
        const target = resolveSpec(rel, ex.spec, filesMap)
        if ((target && stripSourceExt(target) === 'src/offline/db/database') || ex.spec === './database') {
          addViolation(violations, seen, {
            file: rel, rule: 'barrel-wildcard-database', line: ex.line, snippet: ex.snippet,
            detail: '公共 barrel 必须显式命名导出 database 安全能力，禁止 export * 泄漏',
          })
        }
      }
    }
  }

  // ---------- 第二层：裸驱动符号引用 / 重导出命名 ----------
  for (const info of modules.values()) {
    const rel = info.rel
    const base = baseOf(rel)
    if (!RAW_SYMBOL_ALLOWED_BASES.has(base)) {
      for (const usage of info.symbolUsages) {
        addViolation(violations, seen, {
          file: rel, rule: 'bypass-symbol-usage', line: usage.line, snippet: usage.name,
          detail: `生产模块不得引用裸驱动符号 ${usage.name}`,
        })
      }
    }
    if (!RAW_ORIGIN_BASES.has(base)) {
      for (const ex of info.reexportNamed) {
        if (RAW_SYMBOL_SET.has(ex.importedName) || RAW_SYMBOL_SET.has(ex.exportedName)) {
          addViolation(violations, seen, {
            file: rel, rule: 'reexport-raw-symbol', line: ex.line, snippet: ex.snippet,
            detail: `重导出裸驱动符号 ${ex.importedName} as ${ex.exportedName}`,
          })
        }
      }
      for (const ex of info.localExportNamed) {
        if (RAW_SYMBOL_SET.has(ex.localName) || RAW_SYMBOL_SET.has(ex.exportedName)) {
          addViolation(violations, seen, {
            file: rel, rule: 'export-raw-symbol', line: ex.line, snippet: ex.snippet,
            detail: `导出裸驱动符号 ${ex.localName} as ${ex.exportedName}`,
          })
        }
      }
    }
  }

  // ---------- 第三层：导出绑定污点传播（间接 barrel / helper 泄漏） ----------
  const tainted = new Map()
  const rawLocal = new Map()
  for (const info of modules.values()) {
    tainted.set(info.rel, new Set())
    rawLocal.set(info.rel, new Set(RAW_SYMBOL_SET))
  }
  let changed = true
  while (changed) {
    changed = false
    for (const info of modules.values()) {
      const rel = info.rel
      const t = tainted.get(rel)
      const local = rawLocal.get(rel)
      for (const name of info.ownRawExports) {
        if (!t.has(name)) { t.add(name); changed = true }
      }
      if (info.defaultRaw && !t.has('default')) { t.add('default'); changed = true }
      for (const b of info.importBindings) {
        const target = resolveSpec(rel, b.spec, filesMap)
        if (!target) continue
        const targetTaint = tainted.get(target) || new Set()
        const raw = isRawModuleBase(target) || (b.importedName === '*' ? targetTaint.size > 0 : targetTaint.has(b.importedName))
        if (raw && !local.has(b.localName)) { local.add(b.localName); changed = true }
      }
      for (const ex of info.localExportNamed) {
        if (local.has(ex.localName) && !t.has(ex.exportedName)) { t.add(ex.exportedName); changed = true }
      }
      for (const ex of info.reexportNamed) {
        const target = resolveSpec(rel, ex.spec, filesMap)
        const targetTaint = (target && tainted.get(target)) || new Set()
        if (targetTaint.has(ex.importedName) && !t.has(ex.exportedName)) { t.add(ex.exportedName); changed = true }
      }
      for (const ex of info.exportNamespaces) {
        const target = resolveSpec(rel, ex.spec, filesMap)
        const targetTaint = (target && tainted.get(target)) || new Set()
        if (targetTaint.size > 0 && !t.has(ex.exportedName)) { t.add(ex.exportedName); changed = true }
      }
      for (const ex of info.exportStars) {
        const target = resolveSpec(rel, ex.spec, filesMap)
        const targetTaint = (target && tainted.get(target)) || new Set()
        for (const name of targetTaint) {
          if (name === 'default') continue
          if (!t.has(name)) { t.add(name); changed = true }
        }
      }
    }
  }
  for (const info of modules.values()) {
    const rel = info.rel
    if (RAW_ORIGIN_BASES.has(baseOf(rel))) continue
    const leaked = [...tainted.get(rel)]
    if (leaked.length > 0) {
      addViolation(violations, seen, {
        file: rel, rule: 'export-tainted-driver-binding', line: 1,
        snippet: leaked.join(','),
        detail: `非白名单模块对外暴露裸驱动绑定: ${leaked.join(', ')}`,
      })
    }
  }

  return { ok: violations.length === 0, scanned: modules.size, violations }
}

function walkSourceFiles(dir, out = []) {
  for (const name of readdirSync(dir)) {
    const full = path.join(dir, name)
    const st = statSync(full)
    if (st.isDirectory()) walkSourceFiles(full, out)
    else if (SOURCE_EXT_RE.test(name) && !name.endsWith('.css')) out.push(full)
  }
  return out
}

function readFileMap(srcRoot) {
  const filesMap = new Map()
  const parent = path.dirname(srcRoot)
  for (const file of walkSourceFiles(srcRoot)) {
    const rel = normalizeRel(path.relative(parent, file))
    filesMap.set(rel, readFileSync(file, 'utf8'))
  }
  return filesMap
}

/** 扫描真实源码树（默认 app-mobile/src） */
export function scanRepo(srcRoot = SRC_ROOT) {
  const filesMap = readFileMap(srcRoot)
  return analyzeVirtualRepo(filesMap)
}

/** 单文件源码级扫描（不依赖文件系统；用于自检与既有守卫 spec） */
export function scanSourceText(relPath, text) {
  const rel = normalizeRel(relPath)
  return analyzeVirtualRepo(new Map([[rel, text]])).violations
}

/** 公共 barrel 规则扫描（其它文件按旧契约返回空） */
export function scanBarrelText(relPath, text) {
  const rel = normalizeRel(relPath)
  if (!BARREL_RELS.has(rel)) return []
  return analyzeVirtualRepo(new Map([[rel, text]])).violations
}

export function formatViolation(v) {
  return `VIOLATION ${v.file}:${v.line} rule=${v.rule} snippet=${v.snippet}${v.detail ? ` | ${v.detail}` : ''}`
}
