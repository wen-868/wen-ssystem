/**
 * MS-MOB-NATIVE-THEME-CENTER-01 · 硬编码存量只降不升门禁（R2 返工）
 *
 * 事实来源：scripts/theme-hardcode-scan.mjs 实时扫描 src；
 * 基线：scripts/theme-hardcode-baseline.json（R1–R3 返工后实测）。
 * 硬编码颜色或时长总量高于基线即红；新增硬编码不得扩散。
 */
import { describe, it, expect } from 'vitest'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { scanHardcodes } from '../scripts/theme-hardcode-scan.mjs'

const SRC = resolve(__dirname, '../src')
const BASELINE = JSON.parse(readFileSync(resolve(__dirname, '../scripts/theme-hardcode-baseline.json'), 'utf8'))
const current = scanHardcodes(SRC)

describe('主题中心 · 硬编码存量只降不升门禁', () => {
  it('硬编码颜色总数不得高于基线', () => {
    expect(current.totals.hardcodedHexColors, `当前 ${current.totals.hardcodedHexColors} > 基线 ${BASELINE.hardcodedHexColors}`)
      .toBeLessThanOrEqual(BASELINE.hardcodedHexColors)
  })

  it('硬编码时长总数不得高于基线', () => {
    expect(current.totals.hardcodedDurations, `当前 ${current.totals.hardcodedDurations} > 基线 ${BASELINE.hardcodedDurations}`)
      .toBeLessThanOrEqual(BASELINE.hardcodedDurations)
  })

  it('扫描器/基线有效（防止空跑或零值假绿）', () => {
    expect(current.totals.files).toBeGreaterThan(100)
    expect(BASELINE.hardcodedHexColors).toBeGreaterThan(0)
    expect(BASELINE.hardcodedDurations).toBeGreaterThan(0)
    expect(BASELINE.baselineOf).toBe('MS-MOB-NATIVE-THEME-CENTER-01 R1–R3 返工后实测（实测即基线）')
  })
})
