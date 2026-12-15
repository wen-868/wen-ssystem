/**
 * 开单主辅单位金额静态门
 *
 * 口径：开单页单价固定显示主单位价；切换辅单位时金额必须用商品 ratio 折算到主单位，
 * 即 total = unitPrice × (quantity × itemCurrentUnitRatio())。
 * 该门防止将来把金额改回 unitPrice × qty（辅单位数量直接乘主单位价，造成错账）。
 */
import { describe, it, expect } from 'vitest'
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

const PAGE_PATH = fileURLToPath(
  new URL('../src/pages/sales/create-sale.vue', import.meta.url),
)

function readPage(): string {
  return readFileSync(PAGE_PATH, 'utf8')
}

describe('开单主辅单位金额换算静态门', () => {
  it('单价显示固定主单位 baseUnit', () => {
    expect(readPage()).toContain('/{{ item.baseUnit || item.unit || \'瓶\' }}')
  })

  it('金额使用商品 ratio 折算到主单位', () => {
    const page = readPage()
    expect(page).toContain('const baseQty = qty * ratio')
    expect(page).toContain('item.total = +(unitPrice * baseQty).toFixed(2)')
  })

  it('提交载荷使用折算后的主单位数量与金额', () => {
    const page = readPage()
    expect(page).toContain('bottleQty: +baseQty.toFixed(6)')
    expect(page).toContain('totalBottleQty: +baseQty.toFixed(6)')
    expect(page).toContain('subtotalAmount: Number(item.total ?? (Number(item.price || 0) * baseQty))')
  })

  it('切换单位不修改固定主单位单价', () => {
    const page = readPage()
    const toggleBody = page.slice(
      page.indexOf('function toggleItemUnit'),
      page.indexOf('/** 提交销售单时的行载荷'),
    )
    expect(toggleBody).not.toMatch(/item\.price\s*=\s*Number\(next\.price/)
  })
})
