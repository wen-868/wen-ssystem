/**
 * 开单多单位金额标准算法门
 *
 * 统一口径：所有端共用 @zhixiang/calc 纯算法，不另写页面内公式。
 *  - 基准单位：最小计算单位（瓶），库存/数量/金额全部按基准数量计算。
 *  - 主单位：前端默认展示/报价单位，可为箱/包/瓶任意一层。
 *  - 录入数量 × 录入单位因子 = 基准数量；金额 = 主单位价 × 基准数量 ÷ 主单位因子。
 *  - 抹零不进入开单计算，仅财务整单结算处理。
 */
import { describe, it, expect } from 'vitest'
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import {
  calcLineAmount,
  calcLineFromInput,
  calcSalesTotals,
  calcSettlementRoundOff,
  decomposeBaseQuantity,
  formatBaseQuantity,
  getBaseUnit,
  normalizeBaseFactor,
  resolveMainUnit,
  toBaseQuantity,
  unitFactorOf,
} from '@zhixiang/calc'

const PAGE_PATH = fileURLToPath(
  new URL('../src/pages/sales/create-sale.vue', import.meta.url),
)
const PRODUCT_DETAIL_PATH = fileURLToPath(
  new URL('../src/pages/products/product-detail.vue', import.meta.url),
)

function readPage(): string {
  return readFileSync(PAGE_PATH, 'utf8')
}

function readProductDetail(): string {
  return (
    readFileSync(PRODUCT_DETAIL_PATH, 'utf8') +
    readFileSync(
      new URL('../src/pages/products/components/ZxProductArchiveDetail.vue', import.meta.url),
      'utf8',
    ) +
    readFileSync(
      new URL('../src/pages/products/product-archive-bridge.ts', import.meta.url),
      'utf8',
    )
  )
}

const DRINK_UNITS = [
  { name: '瓶', baseFactor: 1, isBase: true },
  { name: '包', baseFactor: 6 },
  { name: '箱', baseFactor: 24 },
]

describe('开单多单位金额换算标准门', () => {
  it('开单页统一引用共享算法且单价显示主单位', () => {
    const page = readPage()
    expect(page).toContain("from '@zhixiang/calc'")
    expect(page).toContain("/{{ item.baseUnit || item.unit || '' }}")
    expect(page).toContain('inputUnit: item.unit')
    // 库存拆解展示必须真正接到业务页面，且不再固定追加单位（避免 6盒5支盒）
    const detail = readProductDetail()
    expect(detail).toContain('formatBaseQuantity')
    expect(detail).toContain('stockBreakdown')
    expect(detail).not.toMatch(/stockBreakdown[\s\S]{0,120}\{\{\s*form\.unit\s*\}\}/)
    // 单据详情必须恢复完整单位链，单单位也展示当前单位
    expect(page).toContain('function parseDetailUnits')
    expect(page).toContain('units: parseDetailUnits(item, {')
    expect(page).toContain("'unit-capsule--static': !hasUnitToggle(item)")
    expect(page).toContain("return item.mainUnit || item.baseUnit")
  })

  it('录入数量按单位因子换算基准数量，金额按主单位价计算', () => {
    const page = readPage()
    expect(page).toContain('const baseQty = toBaseQuantity(qty, inputFactor)')
    expect(page).toContain('item.total = calcLineAmount(unitPrice, baseQty, mainFactor)')
    // 129 元/瓶，主单位瓶，录 6 箱（1 箱=6 瓶）→ 36 瓶 = 4644 元
    const packFactor = unitFactorOf([{ name: '瓶', ratio: 1 }, { name: '箱', ratio: 6 }], '箱')
    expect(packFactor).toBe(6)
    expect(toBaseQuantity(6, packFactor)).toBe(36)
    expect(calcLineAmount(129, 36, 1)).toBe(4644)
    // 主单位箱，50 元/箱，1 箱=24 瓶：录入 24 瓶正好 50 元，不产生逐瓶舍入误差
    expect(resolveMainUnit(DRINK_UNITS, '箱')?.name).toBe('箱')
    expect(calcLineFromInput({ units: DRINK_UNITS, mainUnit: '箱', unit: '瓶', quantity: 24, price: 50 }).amount).toBe(50)
    expect(calcLineAmount(50, 1, 24)).toBe(2.08)
    // 主单位为中间单位“包”，录入 2 包 = 12 瓶；89 瓶按主单位包拆解为 14包5瓶
    expect(calcLineFromInput({ units: DRINK_UNITS, mainUnit: '包', unit: '包', quantity: 2, price: 15 }).baseQty).toBe(12)
    expect(formatBaseQuantity(89, DRINK_UNITS, '包')).toBe('14包5瓶')
    expect(formatBaseQuantity(89, DRINK_UNITS, '箱')).toBe('3箱2包5瓶')
    expect(decomposeBaseQuantity(13, DRINK_UNITS, '瓶')).toEqual([{ unit: '瓶', quantity: 13, baseFactor: 1 }])
    expect(normalizeBaseFactor(6)).toBe(6)
    expect(normalizeBaseFactor(1 / 6)).toBeCloseTo(1 / 6)
    expect(normalizeBaseFactor(0.5)).toBe(0.5)
    // 任意自定义单位（不写死瓶/箱）：支、盒、件；主单位为中间单位“盒”
    const customUnits = [
      { name: '支', baseFactor: 1, isBase: true },
      { name: '盒', baseFactor: 10 },
      { name: '件', baseFactor: 120 },
    ]
    expect(resolveMainUnit(customUnits, '盒')?.name).toBe('盒')
    expect(calcLineFromInput({ units: customUnits, mainUnit: '盒', unit: '件', quantity: 5, price: 50 })).toMatchObject({
      baseQty: 600,
      mainQty: 60,
      amount: 3000,
    })
    expect(formatBaseQuantity(65, customUnits, '盒')).toBe('6盒5支')
    // 主单位(isBase)可以是中间单位“盒”，基准单位仍自动取最小的“支”
    const mainMiddleUnits = [
      { name: '支', baseFactor: 1 },
      { name: '盒', baseFactor: 10, isBase: true },
      { name: '件', baseFactor: 120 },
    ]
    expect(getBaseUnit(mainMiddleUnits)?.name).toBe('支')
    expect(resolveMainUnit(mainMiddleUnits)?.name).toBe('盒')
    // 主单位为中间单位“包”时，基准计算单位仍是数值最小的“瓶”
    expect(calcLineFromInput({ units: DRINK_UNITS, mainUnit: '包', unit: '瓶', quantity: 12, price: 15 })).toMatchObject({
      baseQty: 12,
      mainQty: 2,
      amount: 30,
    })
  })

  it('提交载荷使用折算后的基准数量与主单位金额快照', () => {
    const page = readPage()
    expect(page).toContain('bottleQty: baseQty')
    expect(page).toContain('totalBottleQty: baseQty')
    expect(page).toContain('subtotalAmount: calcLineAmount(Number(item.price || 0), baseQty, mainFactor)')
    expect(page).toContain('mainFactor,')
    expect(page).toContain('inputFactor,')
  })

  it('税额统一走标准汇总，抹零仅在财务整单结算处理', () => {
    const page = readPage()
    expect(page).toContain('calcSalesTotals({')
    const sale = calcSalesTotals({
      goodsAmount: 1499,
      taxEnabled: true,
      taxRatePercent: 13,
      shipping: 0,
      kind: 'sale_order',
    })
    expect(sale.taxAmount).toBe(194.87)
    expect(sale.totalAmount).toBe(1693.87)
    expect(calcSettlementRoundOff(1693.87, 'both')).toBe(0.87)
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
