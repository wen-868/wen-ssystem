import { describe, it, expect, vi } from 'vitest'
import { existsSync, readFileSync, readdirSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

vi.mock('../src/api/modules/sys-config', () => ({
  sysConfigApi: { getAll: vi.fn().mockResolvedValue({ all: [] }) },
}))

import {
  BUSINESS_SETTING_KEYS,
  businessSettingsState,
  decimalModeSetting,
  formatPriceNumber,
  formatQuantityNumber,
  mergeBusinessSettingsCache,
} from '../src/utils/business-settings'

const read = (rel: string) =>
  readFileSync(fileURLToPath(new URL(rel, import.meta.url)), 'utf8')

describe('全局业务规则：小数位 / 负库存 / 客户价格', () => {
  it('价格/数量小数位固定按位显示，自适应自动去末尾 0', () => {
    expect(decimalModeSetting({ [BUSINESS_SETTING_KEYS.priceDecimalPlaces]: '2' }, BUSINESS_SETTING_KEYS.priceDecimalPlaces)).toBe(2)
    expect(decimalModeSetting({ [BUSINESS_SETTING_KEYS.priceDecimalPlaces]: 'auto' }, BUSINESS_SETTING_KEYS.priceDecimalPlaces)).toBe('auto')
    expect(formatPriceNumber(12, { price_decimal_places: '2' })).toBe('12.00')
    expect(formatPriceNumber(12.5, { price_decimal_places: '2' })).toBe('12.50')
    expect(formatPriceNumber(12, { price_decimal_places: '0' })).toBe('12')
    expect(formatPriceNumber(12.5, { price_decimal_places: '0' })).toBe('13')
    expect(formatPriceNumber(12, { price_decimal_places: 'auto' })).toBe('12')
    expect(formatPriceNumber(12.5, { price_decimal_places: 'auto' })).toBe('12.5')
    expect(formatQuantityNumber(5, { quantity_decimal_places: '0' })).toBe('5')
    expect(formatQuantityNumber(5.25, { quantity_decimal_places: '2' })).toBe('5.25')
    expect(formatQuantityNumber(5.25, { quantity_decimal_places: 'auto' })).toBe('5.25')
  })

  it('设置页提供自适应选项，保存后全局响应式状态立即更新', () => {
    const settings = read('../src/pages-sub/admin/settings/settings.vue')
    expect(settings).toContain("options: ['auto', '0', '1', '2', '3', '4']")
    expect(settings).toContain("'自适应'")
    mergeBusinessSettingsCache({ price_decimal_places: 'auto', quantity_decimal_places: '2' })
    expect(businessSettingsState.price_decimal_places).toBe('auto')
    expect(businessSettingsState.quantity_decimal_places).toBe('2')
  })

  it('负库存设置关联开单：采购单永不拦截库存，销售单仅关闭负库存时拦截', () => {
    const page = read('../src/pages/sales/create-sale.vue')
    expect(page).toContain("if (docMain.value === 'sale' && !allowNegativeStock.value)")
    expect(page).toContain('if (docMain.value !== \'sale\' || allowNegativeStock.value) return true')
  })

  it('客户性质带出对应价格：批发客户用批发价，零售客户用零售价', () => {
    const page = read('../src/pages/sales/create-sale.vue')
    expect(page).toContain('function productPriceForCustomer')
    expect(page).toContain("level === 'WHOLESALE' ? pair.wholesale : pair.retail")
    expect(page).toContain('repriceSaleItemsForCustomer()')
    expect(page).toContain('customerType=${encodeURIComponent(customerPriceLevel.value)}')
    const picker = read('../src/pages/products/product-select.vue')
    expect(picker).toContain(':customer-type="customerType"')
    const products = read('../src/pages/products/products.vue')
    expect(products).toContain('function priceForCustomer')
    expect(products).toContain('pickedAmount = computed')
    expect(products).toContain('@input="onKeywordInput"')
    expect(products).toContain('function onKeywordInput')
    expect(products).not.toContain('text-decoration: line-through;')
    const productCard = read('../src/pages/products/components/ZxProductArchiveCard.vue')
    expect(productCard).not.toContain('text-decoration: line-through;')
  })

  it('会员/供应商表单样式同步，备注不重复，右上角新增统一全局 + 号', () => {
    const member = read('../src/pages-sub/marketing/member/member-detail.vue')
    expect(member).toContain('.f-inp {')
    expect(member).toContain('font-size: $zx-info-label-font;')
    expect(member).not.toContain('<text class="f-label tag-field-label">备注</text>')
    expect(member).toContain('font-size: $zx-info-name-font;')
    const supplier = read('../src/pages-sub/product/suppliers/detail.vue')
    expect(supplier).not.toContain('<text class="f-label tag-field-label">备注</text>')
    expect(supplier).toContain('<picker')
    expect(supplier).toContain('@change="onSupplyTypePick"')
    expect(supplier).not.toContain('v-for="cat in SUP_CATS"')
    for (const rel of [
      '../src/pages/products/products.vue',
      '../src/pages-sub/product/suppliers/suppliers.vue',
      '../src/pages-sub/marketing/member/member-list.vue',
    ]) {
      expect(read(rel)).toContain('<header-add-button')
    }
    // 报表与单据金额保留原始数值，模板按响应式全局小数位渲染
    for (const rel of [
      '../src/pages-sub/finance/reports/customer-reports.vue',
      '../src/pages-sub/finance/reports/inventory-reports.vue',
      '../src/pages-sub/finance/reports/sales-reports.vue',
      '../src/pages-sub/finance/reports/reports.vue',
      '../src/pages-sub/finance/reports/purchase-reports.vue',
      '../src/pages-sub/finance/purchase/orders.vue',
      '../src/pages-sub/order/sales/sale-bills.vue',
    ]) {
      const page = read(rel)
      expect(page).toContain('function fmtMoney(value: any): string { return formatMoneyNumber(value, businessSettingsState) }')
      expect(page).not.toMatch(/¥\{\{\s*(summary\.|item\.)(totalAmount|totalSales|totalValue|profit|avgPrice|avgOrder|amount|salesAmount)\s*\}\}/)
    }
    // 订单中心（MS-MOB-ZXFORM-CORE-LISTS-01）：金额统一经共享格式出口（全局小数位）渲染，不再在页面内直出
    const orderListAdapter = read('../src/zxform/lists/order-center-list.ts')
    expect(orderListAdapter).toContain('zxMoneySymbol(item.totalAmount)')
    expect(read('../src/components/zx-record-list/format.ts')).toContain('formatMoneyNumber(n, businessSettingsState)')
    expect(read('../src/pages-sub/order/order-center/order-center.vue')).not.toMatch(/¥\{\{\s*(summary\.|item\.)totalAmount/)
    const format = read('../src/utils/format.ts')
    expect(format).toContain('formatPriceInput(n, businessSettingsState)')
    expect(read('../src/pages-sub/product/price-anomaly/price-anomaly.vue')).toContain('fmtAmount(item.costPrice)')
    // 数量统一走 formatQuantityNumber，趋势金额不再写死 toFixed(1)
    const totalReport = read('../src/pages-sub/finance/reports/reports.vue')
    expect(totalReport).toContain('function fmtQty(value: any): string { return formatQuantityNumber(value, businessSettingsState) }')
    expect(totalReport).toContain('fmtQty(item.soldQty)')
    expect(totalReport).not.toContain('.toFixed(1)')
    expect(totalReport).toContain('formatMoneyNumber(num / 10000, businessSettingsState)')
    expect(read('../src/pages-sub/finance/reports/inventory-reports.vue')).toContain('fmtQty(summary.totalQty)')
    expect(read('../src/pages-sub/finance/reports/inventory-reports.vue')).toContain('fmtQty(item.qty)')
    expect(read('../src/pages-sub/finance/instant-retail/orders.vue')).toContain('fmtQty(goods.qty)')
    expect(read('../src/pages-sub/finance/instant-retail/orders.vue')).toContain('fmtPriceMoney(goods.price)')
    expect(read('../src/pages/sales/share-preview.vue')).toContain('fmtQty(item.quantity)')
    expect(read('../src/pages-sub/finance/loss-gain/loss-gain-detail.vue')).toContain('fmtQty(item.quantity)')
    expect(read('../src/pages-sub/finance/loss-gain/loss-gain-report.vue')).toContain('fmtQty(item.totalQty)')
    // 首页动画数字监听全局设置
    const animated = read('../src/motion/components/animated-number.vue')
    expect(animated).toContain('businessSettingsState.price_decimal_places')
    expect(animated).toContain('display.value = format(current)')
    // 营销详情金额统一格式化
    for (const rel of [
      '../src/pages-sub/marketing/marketing/seckill-detail.vue',
      '../src/pages-sub/marketing/marketing/group-buy-detail.vue',
      '../src/pages-sub/marketing/marketing/bargain-detail.vue',
      '../src/pages-sub/marketing/marketing/coupons.vue',
    ]) {
      expect(read(rel)).toContain('function money(v: any): string { return formatMoneyNumber(v, businessSettingsState) }')
    }
  })

  it('静态回归：业务模板禁止未格式化金额、库存/数量直出', () => {
    const roots = [
      fileURLToPath(new URL('../src/pages', import.meta.url)),
      fileURLToPath(new URL('../src/pages-sub', import.meta.url)),
    ]
    const walk = (dir: string): string[] =>
      readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
        const full = `${dir}/${entry.name}`
        if (entry.isDirectory()) return walk(full)
        return entry.isFile() && entry.name.endsWith('.vue') ? [full] : []
      })
    const rawMoney: string[] = []
    const rawQty: string[] = []
    const qtyField = /(?:^|[^A-Za-z0-9_])(?:qty|quantity|stock|safetyStock|shortage|limitPerUser|pickedQty|totalQty|availableStock|totalStock|soldCount|availableQty|physicalQty|suggestQty|remaining|systemQty|actualQty|diffQty)(?:[^A-Za-z0-9_]|$)/i
    const moneyFormatter = /\b(?:fmt[A-Za-z0-9_]*|format[A-Za-z0-9_]*|money|toChinese[A-Za-z0-9_]*)\s*\(/
    const qtyFormatter = /\b(?:(?:fmt|format)[A-Za-z0-9_]*(?:Qty|Quantity)|formatQuantityNumber|formatQuantity)\s*\(/i
    const isSafeMoneyExpr = (expr: string) =>
      expr === 'chinesePayable' || moneyFormatter.test(expr)
    const isSafeQtyExpr = (expr: string) => {
      // 金额函数内部用数量参与计算（如 单价 × 数量）时，输出的是已格式化金额，不是原始数量直出
      if (qtyFormatter.test(expr) || moneyFormatter.test(expr)) return true
      const stripped = expr.replace(/'.*?'|".*?"/g, "''")
      if (!stripped.includes('?')) return false
      const branches = stripped.split('?').slice(1).join('?').split(':')
      return branches.every((b) => !/[A-Za-z0-9_]/.test(b.replace(/''/g, '')))
    }
    // 自证门禁本身能识别典型绕过写法，避免允许列表再次误放行
    expect(isSafeMoneyExpr('item.price')).toBe(false)
    expect(isSafeMoneyExpr('fmtMoney(item.amount)')).toBe(true)
    expect(isSafeQtyExpr('item.stock')).toBe(false)
    expect(isSafeQtyExpr('fmtQty(item.stock)')).toBe(true)
    for (const file of roots.flatMap(walk)) {
      const template = readFileSync(file, 'utf8').split('<script', 1)[0]
      for (const match of template.matchAll(/¥\s*\{\{([\s\S]*?)\}\}/g)) {
        const expr = match[1].trim()
        if (!isSafeMoneyExpr(expr)) {
          rawMoney.push(`${file}: ${expr}`)
        }
      }
      for (const match of template.matchAll(/\{\{([\s\S]*?)\}\}/g)) {
        const expr = match[1].trim()
        if (!qtyField.test(expr)) continue
        if (isSafeQtyExpr(expr)) continue
        rawQty.push(`${file}: ${expr}`)
      }
    }
    expect(rawMoney).toEqual([])
    expect(rawQty).toEqual([])
  })

  it('版本号单一来源：config/version.ts 与 manifest/package 及运行时常量一致', () => {
    const versionSrc = read('../src/config/version.ts')
    expect(versionSrc).toContain("export const APP_VERSION = '1.0.8'")
    expect(versionSrc).toContain('export const APP_VERSION_CODE = 108')
    const envManifest = read('../../app-native/pubspec.yaml')
    expect(envManifest).toContain('version: 1.0.8+108')
    const pkg = JSON.parse(read('../package.json'))
    const manifest = JSON.parse(read('../manifest.json'))
    const srcManifest = JSON.parse(read('../src/manifest.json'))
    expect(pkg.version).toBe('1.0.8')
    expect(manifest.versionName).toBe('1.0.8')
    expect(String(manifest.versionCode)).toBe('108')
    expect(srcManifest.versionName).toBe('1.0.8')
    expect(String(srcManifest.versionCode)).toBe('108')
    const update = read('../src/utils/update.ts')
    expect(update).toContain("import { APP_VERSION } from '../config/version'")
    expect(update).toContain('const H5_LOCAL_VERSION = APP_VERSION')
    expect(update).not.toContain('"1.0.2"')
    const push = read('../src/native/push.ts')
    expect(push).toContain("import { APP_VERSION } from '@/config/version'")
    expect(push).not.toContain("const APP_VERSION = '1.0.2'")
  })

  it('HBuilderX 根 manifest 与 src manifest 同步，图标路径在项目根可解析', () => {
    const rootManifest = JSON.parse(read('../manifest.json'))
    const srcManifest = JSON.parse(read('../src/manifest.json'))
    expect(rootManifest).toEqual(srcManifest)

    const icons = rootManifest['app-plus'].distribute.icons
    const collect = (node: any): string[] => {
      if (typeof node === 'string') return [node]
      if (!node || typeof node !== 'object') return []
      return Object.values(node).flatMap(collect)
    }
    const iconPaths = collect(icons)
    expect(iconPaths.length).toBeGreaterThanOrEqual(8)
    for (const rel of new Set(iconPaths)) {
      expect(existsSync(fileURLToPath(new URL(`../${rel}`, import.meta.url))), rel).toBe(true)
    }

    // 原生启动界面不再使用 DCloud 通用启动图（logo + 应用名 + 转圈），
    // 改为无图标纯过渡底色，避免与品牌启动页叠加成两段启动画面。
    const splash = rootManifest['app-plus'].distribute.splashscreen
    expect(splash.androidStyle).toBe('default')
    expect(splash.android).toEqual({
      hdpi: 'static/splash/hdpi.png',
      xhdpi: 'static/splash/xhdpi.png',
      xxhdpi: 'static/splash/xxhdpi.png',
    })
    const expectedSplashSizes: Record<string, [number, number]> = {
      hdpi: [480, 762],
      xhdpi: [720, 1184],
      xxhdpi: [1080, 1776],
    }
    for (const [key, rel] of Object.entries(splash.android)) {
      const png = readFileSync(fileURLToPath(new URL(`../${rel}`, import.meta.url)))
      expect(png.subarray(1, 4).toString('ascii')).toBe('PNG')
      const [width, height] = expectedSplashSizes[key]
      expect(png.readUInt32BE(16)).toBe(width)
      expect(png.readUInt32BE(20)).toBe(height)
    }
  })

  it('采购开单流转按 采购单→验收→入库 分步推进，转换时保留商品与供应商（真实订单状态驱动）', () => {
    const page = read('../src/pages/sales/create-sale.vue')
    const flow = read('../src/native/order-flow.ts')
    expect(page).toContain('async function handoffPurchaseToReview')
    expect(page).toContain('purchaseApi.submitOrder(')
    expect(page).toContain('purchaseApi.approveOrder(')
    expect(page).toContain('purchaseApi.inStockOrder(')
    expect(page).toContain('nextPurchaseFlowAction(')
    expect(page).toContain("flowActionLabel('purchase', next)")
    expect(page).toContain("'去付款'")
    expect(page).toContain('loadPurchaseFlowState(')
    // 动作文案由原生流程容器统一提供（采购单 → 提交验收 → 确认验收 → 采购入库）
    expect(flow).toContain("action: 'createOrder'")
    expect(flow).toContain("action: 'submitOrder'")
    expect(flow).toContain("action: 'approveOrder'")
    expect(flow).toContain("action: 'inStock'")
    expect(page).toContain('saleItems.splice(0, saleItems.length, ...snapshot.items)')
  })
})
