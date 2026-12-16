#!/usr/bin/env node
/**
 * MS-MOB-NATIVE-THEME-CENTER-01 · 硬编码存量扫描器（只降不升门禁的事实来源）
 *
 * 扫描 app-mobile/src 下 .vue/.ts/.scss（不含 static 静态启动页 HTML），统计：
 *  - 硬编码 hex 颜色数量；
 *  - 硬编码时长（数字 + ms/s）数量；
 *  - 业务主色/品牌色字面量出现次数。
 * 结果供 tests/theme-hardcode-gate.spec.ts 与基线对比：高于基线即红。
 */
import { readFileSync, readdirSync, statSync } from 'node:fs'
import { join, relative, dirname } from 'node:path'
import { fileURLToPath } from 'node:url'

const PRIMARY_LITERALS = ['#2563EB', '#1D4ED8', '#22289a', '#4f46e5', '#4338ca', '#6366f1']

function walk(dir, acc = []) {
  for (const name of readdirSync(dir)) {
    if (name === 'node_modules' || name === 'dist' || name === 'static') continue
    const p = join(dir, name)
    const st = statSync(p)
    if (st.isDirectory()) walk(p, acc)
    else if (/\.(vue|ts|scss)$/.test(name)) acc.push(p)
  }
  return acc
}

/** 扫描给定 src 目录，返回硬编码存量统计（确定性） */
export function scanHardcodes(srcDir) {
  const files = walk(srcDir)
  const primaryLiteralCounts = Object.fromEntries(PRIMARY_LITERALS.map((k) => [k, 0]))
  const durationTokens = new Map()
  const perFile = []
  let totalHex = 0
  let totalDuration = 0

  for (const file of files) {
    const text = readFileSync(file, 'utf8')
    const rel = relative(srcDir, file).replace(/\\/g, '/')
    const hexHits = text.match(/#[0-9a-fA-F]{3,8}\b/g) || []
    const durHits = text.match(/\b\d+(?:\.\d+)?m?s\b/g) || []
    for (const k of PRIMARY_LITERALS) {
      const m = text.match(new RegExp(k, 'gi'))
      if (m) primaryLiteralCounts[k] += m.length
    }
    for (const d of durHits) durationTokens.set(d, (durationTokens.get(d) || 0) + 1)
    totalHex += hexHits.length
    totalDuration += durHits.length
    if (hexHits.length > 0 || durHits.length > 0) {
      perFile.push({ file: rel, hex: hexHits.length, durations: durHits.length })
    }
  }
  perFile.sort((a, b) => (b.hex + b.durations) - (a.hex + a.durations))
  return {
    scannedFiles: files.length,
    totals: { files: files.length, hardcodedHexColors: totalHex, hardcodedDurations: totalDuration },
    primaryLiteralCounts,
    topFiles: perFile.slice(0, 25),
    durationTokenCounts: Object.fromEntries([...durationTokens.entries()].sort((a, b) => b[1] - a[1]).slice(0, 20)),
  }
}

const isMain = process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]
if (isMain) {
  const srcDir = process.argv[2] || join(dirname(fileURLToPath(import.meta.url)), '..', 'src')
  console.log(JSON.stringify(scanHardcodes(srcDir), null, 2))
}
