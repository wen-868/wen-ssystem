/**
 * MS-MOB-NATIVE-FIVE-PAGES-01 · 五大主页面原生化回归
 * 覆盖：五页原生组件接线/无 iframe·web-view、五 Tab 壳层、功能页两入口与权限/无权限/加载/重试态、
 * 首页/商品/我的状态位（loading/空/错误/重试）、AI 空态/错误/重试/停止、功能页无新增硬编码颜色或时长。
 */
import { describe, it, expect } from 'vitest'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { isEntryVisible } from '@/config/permission-gates'

const read = (p: string): string => readFileSync(resolve(__dirname, p), 'utf8')
const home = read('../src/pages/home/home.vue')
const products = read('../src/pages/products/products.vue')
const aiChat = read('../src/pages/ai-chat/ai-chat.vue')
const functions = read('../src/pages/functions/functions.vue')
const profile = read('../src/pages/profile/profile.vue')
const tabBar = read('../src/components/app-tab-bar.vue')

describe('五大主页面原生化（MS-MOB-NATIVE-FIVE-PAGES-01）', () => {
  it('① 五页均为原生 Vue 页面/组件，无 iframe / web-view / 静态整页包装，均挂载 app-tab-bar', () => {
    for (const src of [home, products, aiChat, functions, profile]) {
      expect(src).not.toContain('<iframe')
      expect(src).not.toContain('<web-view')
      expect(src).toContain('<app-tab-bar')
    }
    expect(profile).toContain(':current="\'profile\'"')
  })

  it('② 五大 Tab 路由与选中态在 app-tab-bar 中保持正确', () => {
    const routes = [
      "switchTab('/pages/home/home')",
      "switchTab('/pages/products/products')",
      "switchTab('/pages/ai-chat/ai-chat')",
      "switchTab('/pages/functions/functions')",
      "switchTab('/pages/profile/profile')",
    ]
    let last = -1
    for (const r of routes) {
      const at = tabBar.indexOf(r)
      expect(at).toBeGreaterThan(last)
      last = at
    }
    expect(tabBar).toContain("current === 'home'")
    expect(tabBar).toContain("current === 'products'")
    expect(tabBar).toContain("current === 'functions'")
    expect(tabBar).toContain("current === 'profile'")
    expect(functions).toContain(':current="\'functions\'"')
  })

  it('③ 功能页保留完整业务入口，并保留权限过滤、搜索、无权限与重试态', () => {
    expect(functions).toContain("label: '销售开单'")
    expect(functions).toContain("path: '/pages/sales/sales-create'")
    expect(functions).toContain("label: '采购开单'")
    expect(functions).toContain("path: '/pages/sales/purchase-create'")
    expect(functions).toContain("label: '收付款'")
    expect(functions).toContain("label: '退货单'")
    expect(functions).toContain("from '@/config/function-menu'")
    expect(functions).toContain('hotActions')
    expect(functions).toContain('dataTools')
    expect(functions).toContain('filterGroupsByPermissionGate')
    expect(functions).toContain('filterGroupsByCodes')
    expect(functions).toContain('搜索功能、订单、客户')
    expect(functions).toContain('高频功能')
    expect(functions).toContain('数据 · 工具')
    expect(functions).toContain('func-group')
    expect(functions).toContain('canAnyEntry(')
    expect(functions).toContain('@tap="retryMenus"')
    expect(functions).toContain('@tap="menuStore.dismissBanner()"')
    // 无权限态：入口码门在无权限时关闭，持有对应码时放行（与 functions.vue canAnyEntry 同一真相源）
    const q = { hasSession: true, requestState: 'ok' as const }
    expect(isEntryVisible('sale-create-hold', { ...q, permissions: [] })).toBe(false)
    expect(isEntryVisible('sale-receipt-sub', { ...q, permissions: [] })).toBe(false)
    expect(isEntryVisible('sale-create-hold', { ...q, permissions: ['sale:create'] })).toBe(true)
    expect(isEntryVisible('purchase-sub-order', { ...q, permissions: [] })).toBe(false)
    expect(isEntryVisible('purchase-sub-order', { ...q, permissions: ['purchase:create'] })).toBe(true)
    expect(isEntryVisible('purchase-sub-inbound', { ...q, permissions: [] })).toBe(false)
    expect(isEntryVisible('purchase-sub-inbound', { ...q, permissions: ['inventory:inbound'] })).toBe(true)
  })

  it('④ 首页/商品/我的具备 loading / 空态 / 错误 / 重试状态位，AI 具备空态 / 错误 / 重试 / 停止', () => {
    expect(home).toContain('homeLoading')
    expect(home).toContain('homeLoadError')
    expect(home).toContain('homeErrorText')
    expect(home).toContain('@tap="retryHome"')
    expect(home).toContain('暂无未完成订单')
    expect(home).toContain('加载中…')
    expect(home).toContain('重试')

    expect(products).toContain('const loadError = ref(\'\')')
    expect(products).toContain('productErrorText')
    expect(products).toContain('@tap="retryProducts"')
    expect(products).toContain('暂无商品数据')
    expect(products).toContain('state-loading')

    expect(profile).toContain('profileLoading')
    expect(profile).toContain('profileLoadError')
    expect(profile).toContain('@tap="retryProfile"')

    expect(aiChat).toContain('retryAiMessage')
    expect(aiChat).toContain('ai-retry-btn')
    expect(aiChat).toContain('stopGeneration')
    expect(aiChat).toContain('msg.streaming')
    expect(aiChat).toContain('welcomeText')
  })

  it('⑤ 功能页统一消费主题/动效令牌，不新增硬编码颜色或时长', () => {
    expect(functions).toContain("from '@/motion'")
    expect(functions).toContain('revealFromElement')
    expect(functions).not.toMatch(/#[0-9a-fA-F]{3,8}\b/)
    expect(functions).not.toMatch(/\b\d+(?:\.\d+)?m?s\b/)
    expect(functions).toContain('$uni-color-primary')
    expect(functions).toContain('$uni-bg-color')
    expect(functions).toContain('$uni-spacing-')
  })

  it('⑥ 商品 Tab 切换不闪底部加载提示条：缓存态静默刷新，首次加载延迟显示', () => {
    expect(products).toContain('const loadingVisible = ref(false)')
    expect(products).toContain('void loadProducts({ silent: true })')
    expect(products).toContain('v-if="loadingVisible && productList.length === 0"')
    expect(products).toContain('v-else-if="!loading && visibleProducts.length === 0"')
    expect(products).toContain('}, 220)')
    expect(products).not.toContain('<view class="state-loading" v-if="loading">')
    // 加载态占据列表区居中显示，不能作为底部提示条挤在 Tab 栏上方
    expect(products).toMatch(/\.state-loading\s*\{[\s\S]*?flex:\s*1;/)
  })
})
