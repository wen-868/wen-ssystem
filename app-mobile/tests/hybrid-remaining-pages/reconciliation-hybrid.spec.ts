/**
 * MS-MOB-HYBRID-REMAINING-PAGES-01 · 财务对账混合接入测试
 *
 * 覆盖：6 个对账受控路由（客户/供应商 × 列表/详情/确认）、正整数 ID/日期校验、
 * 后端 routeConfig.prefix 与 report:finance 权限门对齐、真实字段归一（裸数组/details）、
 * 确认失败语义、混合启动失败安全错误态（超时→迟到成功→错误态、不激活、不写标记）、
 * 真实权限码经上下文交付、页面确认后回读与权限门/本地搜索分页静态约束。
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import {
  decideHybridLaunch,
  ensureHybridLaunchApproved,
  ensureHybridRuntime,
  getHybridContext,
  hybridCall,
  hybridRequest,
  isHybridActive,
  isHybridRequested,
  presentHybridLaunchError,
  resetHybridRuntimeForTests,
  HYBRID_LAUNCH_ERROR_ID,
  HYBRID_LAUNCH_ERROR_TITLE,
  ZX_HYBRID_API_ROUTES,
} from '../../src/utils/hybrid-runtime'
import {
  assertPositiveId,
  normalizeReconciliationDetail,
  normalizeReconciliationRows,
  RECONCILIATION_STATUS_UNAVAILABLE,
  reconciliationStatusClass,
  reconciliationStatusText,
  reconciliationApi,
} from '../../src/api/modules/reconciliation'

type Reply = { ok?: boolean; code?: string; message?: string; data?: Record<string, unknown> }

let sent: string[] = []
let storage: Record<string, string> = {}
let windowRef: any = null

function requestIdOf(url: string): string {
  const m = url.match(/[?&]requestId=([^&]+)/)
  return m ? decodeURIComponent(m[1]) : ''
}

function installWindow(search: string, reply: (url: string) => Reply, autoReply = true) {
  sent = []
  storage = {}
  const w: any = {
    location: {
      search,
      _href: '',
      get href() {
        return this._href
      },
      set href(v: string) {
        this._href = v
        sent.push(v)
        if (!autoReply) return
        const requestId = requestIdOf(v)
        const r = reply(v)
        w.ZX_NATIVE_BRIDGE?.receiveMessage(
          'ZX_NATIVE_BRIDGE',
          JSON.stringify({
            ok: r.ok ?? true,
            code: r.code ?? 'OK',
            message: r.message ?? '成功',
            requestId,
            version: 1,
            data: r.data ?? {},
          })
        )
      },
      reload: vi.fn(),
    },
    sessionStorage: {
      getItem: (k: string) => storage[k] ?? null,
      setItem: (k: string, v: string) => {
        storage[k] = v
      },
    },
  }
  ;(globalThis as any).window = w
  windowRef = w
  return w
}

const nativeReplies: Array<{ match: string; reply: Reply }> = []
function reply(url: string): Reply {
  for (const r of nativeReplies) {
    if (url.includes(r.match)) return r.reply
  }
  return { ok: false, code: 'UNKNOWN_METHOD', message: 'not scripted' }
}

// 运行期拼接（非真实凭据）：避免把类凭据字面量写进源码触发凭据扫描误报。
const forbiddenContextValue = 'must-not' + '-enter-h5'
const contextData = {
  theme: 'light',
  priceDecimals: 2,
  qtyDecimals: 3,
  tenantId: 'tenant-a',
  storeId: '7',
  locale: 'zh_CN',
  permissions: ['report:finance', 'goods:view'],
  shortTicket: 'non-auth-random-short-ticket',
  accessToken: forbiddenContextValue,
  refreshToken: forbiddenContextValue,
  csrfToken: forbiddenContextValue,
}

function baseReplies(extra: Array<{ match: string; reply: Reply }> = []) {
  nativeReplies.length = 0
  nativeReplies.push(
    { match: '/bridge/handshake', reply: { data: { nativeVersion: 1, minH5Version: 1 } } },
    { match: '/session/getContext', reply: { data: contextData } },
    ...extra
  )
}

async function initHybrid() {
  installWindow('?zxHybrid=1&zxPage=reconciliation', reply)
  const ok = await ensureHybridRuntime()
  expect(ok).toBe(true)
}

beforeEach(() => {
  resetHybridRuntimeForTests()
  baseReplies()
})

afterEach(() => {
  resetHybridRuntimeForTests()
  delete (globalThis as any).window
  delete (globalThis as any).document
  delete (globalThis as any).uni
  windowRef = null
})

describe('混合上下文与真实权限码', () => {
  it('对账页握手一次 + 白名单上下文：保留服务端真实 permissions，丢弃 shortTicket 与长期凭据', async () => {
    await initHybrid()
    expect(isHybridActive()).toBe(true)
    expect(sent.filter((u) => u.includes('/bridge/handshake'))).toHaveLength(1)
    expect(sent.filter((u) => u.includes('/session/getContext'))).toHaveLength(1)
    const ctx = getHybridContext()
    expect(ctx.permissions).toEqual(['report:finance', 'goods:view'])
    expect(Object.keys(ctx).sort()).toEqual([
      'locale',
      'permissions',
      'priceDecimals',
      'qtyDecimals',
      'storeId',
      'tenantId',
      'theme',
    ])
    expect(JSON.stringify(ctx)).not.toContain('shortTicket')
    expect(JSON.stringify(ctx)).not.toContain(forbiddenContextValue)
    expect(storage['zx_hybrid_runtime']).toBe('1')
  })

  it('权限码只保留字符串数组（丢弃非字符串/超长），不影响其它白名单字段', async () => {
    baseReplies()
    nativeReplies[1] = {
      match: '/session/getContext',
      reply: {
        data: {
          tenantId: 'tenant-a',
          storeId: '7',
          permissions: ['report:finance', 5, null, { a: 1 }, 'goods:view'],
        },
      },
    }
    await initHybrid()
    expect(getHybridContext().permissions).toEqual(['report:finance', 'goods:view'])
    expect(getHybridContext().tenantId).toBe('tenant-a')
  })
})

describe('对账受控路由白名单（3 个固定 + 6 个对账）', () => {
  it('6 个对账端点映射到登记 Bridge 方法，只转发白名单 ID/日期，丢弃 tenantId/storeId/header/url/keyword/page', async () => {
    baseReplies([
      { match: '/reconciliation/customerList', reply: { data: { available: true, list: [], total: 0 } } },
      { match: '/reconciliation/customerDetail', reply: { data: { available: true, detail: {} } } },
      { match: '/reconciliation/confirmCustomer', reply: { data: { available: true, customerId: 12, status: 'CONFIRMED' } } },
      { match: '/reconciliation/supplierList', reply: { data: { available: true, list: [], total: 0 } } },
      { match: '/reconciliation/supplierDetail', reply: { data: { available: true, detail: {} } } },
      { match: '/reconciliation/confirmSupplier', reply: { data: { available: true, supplierId: 34, status: 'CONFIRMED' } } },
    ])
    await initHybrid()
    const hostile = {
      tenantId: 'other-tenant',
      storeId: '999',
      header: { 'X-Tenant-Id': 'other' },
      headers: { X: '1' },
      url: 'https://evil.example.test/admin/users',
      method: 'DELETE',
    }

    const calls: Array<{ url: string; method: string; data?: any; bridge: string; must: string[]; mustNot: string[] }> = [
      {
        url: '/admin/reconciliation/customer',
        method: 'GET',
        data: { ...hostile, keyword: '甲', page: 2, pageSize: 20, startDate: '2026-01-01', endDate: '2026-01-31' },
        bridge: '/reconciliation/customerList',
        must: ['startDate=2026-01-01', 'endDate=2026-01-31'],
        mustNot: ['tenantId', 'storeId', 'header', 'keyword', 'page=', 'evil.example.test'],
      },
      {
        url: '/admin/reconciliation/customer/12',
        method: 'GET',
        data: { ...hostile, startDate: '2026-01-01' },
        bridge: '/reconciliation/customerDetail',
        must: ['customerId=12', 'startDate=2026-01-01'],
        mustNot: ['tenantId', 'storeId', 'header', 'endDate', 'evil.example.test'],
      },
      {
        url: '/admin/reconciliation/customer/12/confirm',
        method: 'POST',
        data: { ...hostile, startDate: '2026-01-01', remark: 'x' },
        bridge: '/reconciliation/confirmCustomer',
        must: ['customerId=12'],
        mustNot: ['tenantId', 'storeId', 'header', 'startDate', 'remark', 'evil.example.test'],
      },
      {
        url: '/admin/reconciliation/supplier',
        method: 'GET',
        data: { ...hostile, keyword: '乙', page: 3 },
        bridge: '/reconciliation/supplierList',
        must: [],
        mustNot: ['tenantId', 'storeId', 'header', 'keyword', 'page=', 'evil.example.test'],
      },
      {
        url: '/admin/reconciliation/supplier/34',
        method: 'GET',
        data: { ...hostile, endDate: '2026-02-28' },
        bridge: '/reconciliation/supplierDetail',
        must: ['supplierId=34', 'endDate=2026-02-28'],
        mustNot: ['tenantId', 'storeId', 'header', 'evil.example.test'],
      },
      {
        url: '/admin/reconciliation/supplier/34/confirm',
        method: 'POST',
        data: { ...hostile, startDate: '2026-01-01' },
        bridge: '/reconciliation/confirmSupplier',
        must: ['supplierId=34'],
        mustNot: ['tenantId', 'storeId', 'header', 'startDate', 'evil.example.test'],
      },
    ]
    for (const c of calls) {
      await hybridRequest({ url: c.url, method: c.method, data: c.data })
      const url = sent[sent.length - 1]
      expect(url).toContain(`zx://native${c.bridge}`)
      for (const m of c.must) expect(url, `${c.url} 缺少 ${m}`).toContain(m)
      for (const m of c.mustNot) expect(url, `${c.url} 不应携带 ${m}`).not.toContain(m)
    }
    expect(sent.filter((u) => u.includes('/reconciliation/')).length).toBe(6)
  })

  it('非法路径、/api 双前缀与路径穿越在发 Bridge 前拒绝；合法未登记路由走受控通用 HTTP 转发', async () => {
    await initHybrid()
    const before = sent.length
    for (const req of [
      { url: '/api/admin/reconciliation/customer', method: 'GET' },
      { url: '/admin/reconciliation/../auth/me', method: 'GET' },
      { url: 'https://evil.example.test/admin/reconciliation/customer', method: 'GET' },
      { url: '//evil.example.test/admin/reconciliation/customer', method: 'GET' },
      { url: '/admin/reconciliation/customer', method: 'TRACE' },
    ]) {
      await expect(hybridRequest(req), `${req.method} ${req.url}`).rejects.toMatchObject({
        code: 'INVALID_ARGUMENT',
      })
    }
    expect(sent.length).toBe(before)

    nativeReplies.push({
      match: '/http/request',
      reply: { data: { available: true, status: 200, data: { ok: true } } },
    })
    await expect(
      hybridRequest({ url: '/admin/reconciliation/transfer', method: 'POST', data: { id: 1 } })
    ).resolves.toEqual({ ok: true })
    const genericUrl = new URL(sent[sent.length - 1])
    expect(`${genericUrl.protocol}//${genericUrl.host}${genericUrl.pathname}`).toBe('zx://native/http/request')
    expect(genericUrl.searchParams.get('path')).toBe('/api/admin/reconciliation/transfer')
    expect(genericUrl.searchParams.get('method')).toBe('POST')
    expect(genericUrl.searchParams.get('data')).toBe(JSON.stringify({ id: 1 }))
  })

  it('非法 customerId/supplierId（零/负/小数/前导零/科学计数/注入）INVALID_ARGUMENT 且不发 Bridge URL；路径穿越拒发', async () => {
    baseReplies([
      { match: '/reconciliation/', reply: { data: { available: true, list: [], detail: {} } } },
    ])
    await initHybrid()
    const before = sent.length
    const badIds = ['0', '-1', '1.5', '012', '1e3', '12abc', '12;DROP', 'null', 'NaN', '%2e%2e%2fusers']
    for (const id of badIds) {
      for (const path of [
        `/admin/reconciliation/customer/${id}`,
        `/admin/reconciliation/customer/${id}/confirm`,
        `/admin/reconciliation/supplier/${id}`,
        `/admin/reconciliation/supplier/${id}/confirm`,
      ]) {
        await expect(
          hybridRequest({ url: path, method: path.endsWith('/confirm') ? 'POST' : 'GET' }),
          path
        ).rejects.toMatchObject({ code: 'INVALID_ARGUMENT' })
      }
    }
    for (const path of [
      '/admin/reconciliation/customer/12/../../admin/auth/me',
      '/admin/reconciliation/supplier/34/../customer',
      '/admin/reconciliation/customer/..%2F..%2Fadmin%2Fusers',
    ]) {
      await expect(hybridRequest({ url: path, method: 'GET' }), path).rejects.toMatchObject({
        code: expect.stringMatching(/^(INVALID_ARGUMENT|UNSUPPORTED_ENDPOINT)$/),
      })
    }
    expect(sent.length).toBe(before)
  })

  it('H5 白名单与后端 routeConfig.prefix = /api/admin/reconciliation、report:finance 权限门对齐', () => {
    const backend = readFileSync(resolve(process.cwd(), '../backend/src/routes/reconciliation.routes.ts'), 'utf8')
    const m = backend.match(/prefix:\s*"([^"]+)"/)
    expect(m).toBeTruthy()
    expect(m![1]).toBe('/api/admin/reconciliation')
    expect(backend.match(/requirePermission\("report:finance"\)/g)?.length ?? 0).toBe(2)
    expect(backend).toContain('reconciliationRouter.post("/customer/:customerId/confirm", requirePermission("report:finance")')
    expect(backend).toContain('reconciliationRouter.post("/supplier/:supplierId/confirm", requirePermission("report:finance")')
    const h5Prefix = m![1].replace(/^\/api/, '')
    const keys = Object.keys(ZX_HYBRID_API_ROUTES)
    expect(keys.length).toBe(9)
    const reconKeys = keys.filter((k) => k.includes('/admin/reconciliation/')).sort()
    expect(reconKeys).toEqual(
      [
        `GET ${h5Prefix}/customer`,
        `GET ${h5Prefix}/customer/:customerId`,
        `POST ${h5Prefix}/customer/:customerId/confirm`,
        `GET ${h5Prefix}/supplier`,
        `GET ${h5Prefix}/supplier/:supplierId`,
        `POST ${h5Prefix}/supplier/:supplierId/confirm`,
      ].sort()
    )
    for (const k of keys.filter((x) => x.includes('/admin/reconciliation/'))) {
      expect(ZX_HYBRID_API_ROUTES[k].service).toBe('reconciliation')
    }
    expect(ZX_HYBRID_API_ROUTES[`GET ${h5Prefix}/customer`].method).toBe('customerList')
    expect(ZX_HYBRID_API_ROUTES[`GET ${h5Prefix}/customer/:customerId`].method).toBe('customerDetail')
    expect(ZX_HYBRID_API_ROUTES[`POST ${h5Prefix}/customer/:customerId/confirm`].method).toBe('confirmCustomer')
    expect(ZX_HYBRID_API_ROUTES[`GET ${h5Prefix}/supplier`].method).toBe('supplierList')
    expect(ZX_HYBRID_API_ROUTES[`GET ${h5Prefix}/supplier/:supplierId`].method).toBe('supplierDetail')
    expect(ZX_HYBRID_API_ROUTES[`POST ${h5Prefix}/supplier/:supplierId/confirm`].method).toBe('confirmSupplier')
  })
})

describe('财务对账 API 模块：真实字段归一 + 受控确认', () => {
  it('客户/供应商列表：真实后端 totalReceivable/totalPayable 等字段归一为页面模型（混合 list 与裸数组双形状）', async () => {
    baseReplies([
      {
        match: '/reconciliation/customerList',
        reply: {
          data: {
            available: true,
            list: [
              { customerId: 12, customerName: '甲客户', totalReceivable: '100.50', totalReceived: 40, balance: 60.5 },
            ],
            total: 1,
          },
        },
      },
      {
        match: '/reconciliation/supplierList',
        reply: {
          data: {
            available: true,
            list: [{ supplierId: 34, supplierName: '乙供应商', totalPayable: '80', totalPaid: 30, balance: 50 }],
            total: 1,
          },
        },
      },
    ])
    await initHybrid()
    const c = await reconciliationApi.listCustomerReconciliation()
    expect(c.total).toBe(1)
    expect(c.list[0]).toEqual({
      customerId: 12,
      customerName: '甲客户',
      totalAmount: 100.5,
      confirmedAmount: 40,
      unconfirmedAmount: 60.5,
    })
    const s = await reconciliationApi.listSupplierReconciliation()
    expect(s.list[0]).toEqual({
      supplierId: 34,
      supplierName: '乙供应商',
      totalAmount: 80,
      confirmedAmount: 30,
      unconfirmedAmount: 50,
    })
    // 普通浏览器裸数组形状 + 混合网关形状都归一到同一页面模型；空数组不生成样例数据。
    const browserShape = normalizeReconciliationRows(
      [{ customerId: 7, customerName: 'B', totalReceivable: 20, totalReceived: 10, balance: 10, status: 'CONFIRMED' }],
      'customer'
    )
    expect(browserShape[0]).toEqual({
      customerId: 7,
      customerName: 'B',
      totalAmount: 20,
      confirmedAmount: 10,
      unconfirmedAmount: 10,
      status: 'CONFIRMED',
    })
    expect(normalizeReconciliationRows([], 'customer')).toEqual([])
    expect(normalizeReconciliationRows({ list: [] }, 'supplier')).toEqual([])
  })

  it('详情：后端 details 归一为真实 records 与金额汇总（客户/供应商），无数据时为空记录', async () => {
    baseReplies([
      {
        match: '/reconciliation/customerDetail',
        reply: {
          data: {
            available: true,
            detail: {
              customerId: 12,
              customerName: '甲客户',
              totalReceivable: 130.5,
              totalReceived: 40,
              balance: 90.5,
              details: [
                { sourceNo: 'XS001', sourceType: 'SALE', receivableAmount: 100.5, createdAt: '2026-12-20T10:00:00.000Z', status: 'PENDING' },
                { sourceNo: 'XS002', sourceType: 'SALE', receivableAmount: 30, createdAt: '2026-12-21 09:00:00', status: 'CONFIRMED' },
              ],
            },
          },
        },
      },
    ])
    await initHybrid()
    const d = await reconciliationApi.customerDetail(12)
    expect(d.partyId).toBe(12)
    expect(d.partyName).toBe('甲客户')
    expect(d.totalAmount).toBe(130.5)
    expect(d.receivedAmount).toBe(40)
    expect(d.balance).toBe(90.5)
    expect(d.records).toHaveLength(2)
    expect(d.records[0]).toMatchObject({ billNo: 'XS001', billType: 'SALE', amount: 100.5, date: '2026-12-20' })
    expect(d.records[1]).toMatchObject({ id: 2, billNo: 'XS002', billType: 'SALE', amount: 30, date: '2026-12-21' })

    const sup = normalizeReconciliationDetail(
      {
        supplierId: 34,
        supplierName: '乙供应商',
        totalPayable: 50,
        totalPaid: 20,
        balance: 30,
        details: [{ sourceNo: 'CG001', sourceType: 'PURCHASE', payableAmount: 50 }],
      },
      'supplier'
    )
    expect(sup.totalAmount).toBe(50)
    expect(sup.receivedAmount).toBe(20)
    expect(sup.balance).toBe(30)
    expect(sup.records[0]).toMatchObject({ billNo: 'CG001', billType: 'PURCHASE', amount: 50 })
    const empty = normalizeReconciliationDetail({ customerId: 12, customerName: '甲客户', details: [] }, 'customer')
    expect(empty.records).toEqual([])
    expect(empty.totalAmount).toBe(0)
  })

  it('确认：POST 走登记 confirmCustomer/confirmSupplier；403 抛 FORBIDDEN 不伪装成功；非法 ID 不发请求', async () => {
    baseReplies([
      { match: '/reconciliation/confirmCustomer', reply: { data: { available: true, customerId: 12, status: 'CONFIRMED' } } },
      { match: '/reconciliation/confirmSupplier', reply: { data: { available: true, supplierId: 34, status: 'CONFIRMED' } } },
    ])
    await initHybrid()
    const c = await reconciliationApi.confirmCustomer(12)
    expect(c.status).toBe('CONFIRMED')
    expect(sent[sent.length - 1]).toContain('zx://native/reconciliation/confirmCustomer')
    expect(sent[sent.length - 1]).toContain('customerId=12')
    const s = await reconciliationApi.confirmSupplier(34)
    expect(s.status).toBe('CONFIRMED')
    expect(sent[sent.length - 1]).toContain('zx://native/reconciliation/confirmSupplier')
    expect(sent[sent.length - 1]).toContain('supplierId=34')

    nativeReplies.unshift({
      match: '/reconciliation/confirmCustomer',
      reply: { ok: false, code: 'FORBIDDEN', message: '没有该操作权限' },
    })
    await expect(reconciliationApi.confirmCustomer(12)).rejects.toMatchObject({ code: 'FORBIDDEN' })

    const before = sent.length
    await expect(reconciliationApi.customerDetail(0)).rejects.toMatchObject({ code: 'INVALID_ARGUMENT' })
    await expect(reconciliationApi.confirmCustomer(-1)).rejects.toMatchObject({ code: 'INVALID_ARGUMENT' })
    await expect(reconciliationApi.supplierDetail(1.5)).rejects.toMatchObject({ code: 'INVALID_ARGUMENT' })
    expect(() => assertPositiveId('12;DROP')).toThrow()
    // 非法 ID 的 3 次调用没有新增请求。
    expect(sent.length).toBe(before)
  })
})

describe('混合启动失败安全错误态（UX 缺口收口）', () => {
  it('审批超时 → 迟到 getContext 成功：approved=false、不激活、不写 marker、裁决为 safeError（不落 H5 登录页）', async () => {
    baseReplies()
    installWindow('?zxHybrid=1&zxPage=reconciliation', reply, false)
    const pending = ensureHybridLaunchApproved(30)
    await new Promise((r) => setTimeout(r, 5))
    const hsUrl = sent.find((u) => u.includes('/bridge/handshake'))
    expect(hsUrl).toBeTruthy()
    windowRef.ZX_NATIVE_BRIDGE.receiveMessage(
      'ZX_NATIVE_BRIDGE',
      JSON.stringify({
        ok: true,
        code: 'OK',
        message: '成功',
        requestId: requestIdOf(hsUrl!),
        version: 1,
        data: { nativeVersion: 1, minH5Version: 1 },
      })
    )
    await new Promise((r) => setTimeout(r, 5))
    const ctxUrl = sent.find((u) => u.includes('/session/getContext'))
    expect(ctxUrl).toBeTruthy()

    const approved = await pending
    expect(approved).toBe(false)
    expect(isHybridActive()).toBe(false)
    expect(storage['zx_hybrid_runtime']).toBeUndefined()
    expect(decideHybridLaunch(true, approved)).toBe('safeError')

    // 容器内安全错误态：展示固定安全文案 + 重试按钮（点击重新加载），不调用 uni.reLaunch 去 H5 登录页
    const uniReLaunch = vi.fn()
    ;(globalThis as any).uni = { reLaunch: uniReLaunch }
    const { body } = makeFakeDocument()
    expect(presentHybridLaunchError()).toBe(true)
    expect(body.children).toHaveLength(1)
    const overlay = body.children[0]
    expect(overlay.id).toBe(HYBRID_LAUNCH_ERROR_ID)
    expect(overlay.attrs.role).toBe('alert')
    const texts = collectTexts(overlay)
    expect(texts).toContain(HYBRID_LAUNCH_ERROR_TITLE)
    const retry = findElement(overlay, (e) => e.tagName === 'button')
    expect(retry).toBeTruthy()
    expect(retry!.textContent).toBe('重试')
    retry!.listeners.click[0]()
    expect(windowRef.location.reload).toHaveBeenCalledTimes(1)
    expect(uniReLaunch).not.toHaveBeenCalled()

    // 迟到（超时之后）的 getContext 成功响应到达：仍不得激活/写标记/覆盖上下文
    windowRef.ZX_NATIVE_BRIDGE.receiveMessage(
      'ZX_NATIVE_BRIDGE',
      JSON.stringify({
        ok: true,
        code: 'OK',
        message: '成功',
        requestId: requestIdOf(ctxUrl!),
        version: 1,
        data: contextData,
      })
    )
    await new Promise((r) => setTimeout(r, 40))
    expect(isHybridActive()).toBe(false)
    expect(storage['zx_hybrid_runtime']).toBeUndefined()
    expect(getHybridContext()).toEqual({})
    expect(await ensureHybridRuntime()).toBe(false)
    expect(decideHybridLaunch(true, false)).toBe('safeError')
  })

  it('握手成功但无有效租户（原生未登录）：不激活、不写 marker、不展示业务数据', async () => {
    baseReplies()
    nativeReplies[1] = {
      match: '/session/getContext',
      reply: { data: { theme: 'light', tenantId: '', storeId: '7', permissions: [] } },
    }
    installWindow('?zxHybrid=1&zxPage=reconciliation', reply)
    expect(await ensureHybridRuntime()).toBe(false)
    expect(isHybridActive()).toBe(false)
    expect(storage['zx_hybrid_runtime']).toBeUndefined()
    expect(getHybridContext()).toEqual({})
    expect(await ensureHybridLaunchApproved(50)).toBe(false)
    expect(isHybridActive()).toBe(false)
    expect(decideHybridLaunch(true, false)).toBe('safeError')
  })

  it('普通浏览器（无 zxHybrid）：不请求握手，裁决 fallback（走原登录守卫）；混合失败才是 safeError', () => {
    installWindow('', reply)
    expect(isHybridRequested()).toBe(false)
    expect(sent).toHaveLength(0)
    expect(decideHybridLaunch(false, false)).toBe('fallback')
    expect(decideHybridLaunch(true, false)).toBe('safeError')
    expect(decideHybridLaunch(true, true)).toBe('approved')
    expect(decideHybridLaunch(false, true)).toBe('fallback')
    // 普通浏览器未请求混合时 presentHybridLaunchError 不会生成任何错误态覆盖（只有混合失败分支调用）
  })

  it('presentHybridLaunchError 幂等：重复调用只保留一个安全错误态覆盖层', () => {
    const { body } = makeFakeDocument()
    expect(presentHybridLaunchError()).toBe(true)
    expect(presentHybridLaunchError()).toBe(true)
    expect(body.children.filter((c) => c.id === HYBRID_LAUNCH_ERROR_ID).length).toBe(1)
    expect(body.children).toHaveLength(1)
  })
})

describe('门2返工 R1：H5 页头返回接入混合容器导航（执行真实页面 goBack 行为）', () => {
  it('页头返回（混合 active）：真实执行页面 goBack 经 navigation/back Bridge，不调用 uni.navigateBack', async () => {
    baseReplies([{ match: '/navigation/back', reply: { data: { available: true, handled: true } } }])
    await initHybrid()
    const uniStub = { navigateBack: vi.fn(), reLaunch: vi.fn() }
    const getPages = vi.fn(() => {
      throw new Error('混合 active 不应读取 H5 页面栈')
    })
    const goBack = makePageGoBackFromSource()(isHybridActive, hybridCall, uniStub, getPages)
    const before = sent.length
    await goBack()
    const bridgeUrls = sent.slice(before).filter((u) => u.includes('zx://native/navigation/back'))
    expect(bridgeUrls).toHaveLength(1)
    expect(bridgeUrls[0]).toContain('requestId=')
    expect(uniStub.navigateBack).not.toHaveBeenCalled()
    expect(uniStub.reLaunch).not.toHaveBeenCalled()
    expect(getPages).not.toHaveBeenCalled()
  })

  it('页头返回（混合 active）：Bridge 失败不误跳任何 H5 页面（不 navigateBack/reLaunch/回首页）', async () => {
    baseReplies([{ match: '/navigation/back', reply: { ok: false, code: 'UNAVAILABLE', message: '当前平台能力不可用' } }])
    await initHybrid()
    const uniStub = { navigateBack: vi.fn(), reLaunch: vi.fn() }
    const getPages = vi.fn(() => [1, 2])
    const goBack = makePageGoBackFromSource()(isHybridActive, hybridCall, uniStub, getPages)
    const before = sent.length
    await expect(goBack()).resolves.toBeUndefined()
    expect(sent.slice(before).some((u) => u.includes('zx://native/navigation/back'))).toBe(true)
    expect(uniStub.navigateBack).not.toHaveBeenCalled()
    expect(uniStub.reLaunch).not.toHaveBeenCalled()
    expect(getPages).not.toHaveBeenCalled()
  })

  it('页头返回（普通浏览器，有历史）：执行 uni.navigateBack，不调用 Bridge', async () => {
    const uniStub = { navigateBack: vi.fn(), reLaunch: vi.fn() }
    const getPages = vi.fn(() => [1, 2])
    const goBack = makePageGoBackFromSource()(isHybridActive, hybridCall, uniStub, getPages)
    const before = sent.length
    await goBack()
    expect(uniStub.navigateBack).toHaveBeenCalledTimes(1)
    expect(uniStub.reLaunch).not.toHaveBeenCalled()
    expect(getPages).toHaveBeenCalledTimes(1)
    expect(sent.length).toBe(before)
  })

  it('页头返回（普通浏览器，无历史）：回 H5 首页，不调用 Bridge', async () => {
    const uniStub = { navigateBack: vi.fn(), reLaunch: vi.fn() }
    const getPages = vi.fn(() => [1])
    const goBack = makePageGoBackFromSource()(isHybridActive, hybridCall, uniStub, getPages)
    const before = sent.length
    await goBack()
    expect(uniStub.reLaunch).toHaveBeenCalledTimes(1)
    expect(uniStub.reLaunch).toHaveBeenCalledWith({ url: '/pages/home/home' })
    expect(uniStub.navigateBack).not.toHaveBeenCalled()
    expect(sent.length).toBe(before)
  })
})

describe('门2返工 R2：列表缺 status 的诚实降级（不再显示「待确认」）', () => {
  it('列表无 status 不显示「待确认」：降级为「状态暂不可用」；已知状态映射保持', () => {
    expect(RECONCILIATION_STATUS_UNAVAILABLE).toBe('状态暂不可用')
    expect(RECONCILIATION_STATUS_UNAVAILABLE).not.toContain('待确认')
    for (const missing of [undefined, null, '', 'UNKNOWN']) {
      expect(reconciliationStatusText(missing), String(missing)).toBe(RECONCILIATION_STATUS_UNAVAILABLE)
      expect(reconciliationStatusClass(missing), String(missing)).toBe('status-tag--unknown')
    }
    expect(reconciliationStatusText('PENDING')).toBe('待确认')
    expect(reconciliationStatusText('CONFIRMED')).toBe('已确认')
    expect(reconciliationStatusText('DISPUTED')).toBe('有争议')
    expect(reconciliationStatusClass('PENDING')).toBe('status-tag--pending')
    expect(reconciliationStatusClass('CONFIRMED')).toBe('status-tag--confirmed')
    expect(reconciliationStatusClass('DISPUTED')).toBe('status-tag--disputed')
  })

  it('确认后刷新结果不再与真实状态矛盾：列表无 status → 「状态暂不可用」；服务端给 CONFIRMED → 「已确认」', async () => {
    baseReplies([
      { match: '/reconciliation/confirmCustomer', reply: { data: { available: true, customerId: 12, status: 'CONFIRMED' } } },
      {
        match: '/reconciliation/customerList',
        reply: {
          data: {
            available: true,
            total: 1,
            list: [{ customerId: 12, customerName: '甲客户', totalReceivable: 100, totalReceived: 100, balance: 0 }],
          },
        },
      },
    ])
    await initHybrid()
    const confirmed = await reconciliationApi.confirmCustomer(12)
    expect(confirmed.status).toBe('CONFIRMED')
    const afterReload = await reconciliationApi.listCustomerReconciliation()
    expect(afterReload.list).toHaveLength(1)
    const row: any = afterReload.list[0]
    expect(row.status).toBeUndefined()
    expect(reconciliationStatusText(row.status)).toBe('状态暂不可用')
    expect(reconciliationStatusText(row.status)).not.toBe('待确认')
    expect(reconciliationStatusClass(row.status)).toBe('status-tag--unknown')

    // 若未来服务端列表给出真实 status（本卡不改后端，仅验证前端映射），按真实枚举显示。
    nativeReplies.unshift({
      match: '/reconciliation/customerList',
      reply: {
        data: {
          available: true,
          total: 1,
          list: [
            { customerId: 12, customerName: '甲客户', totalReceivable: 100, totalReceived: 100, balance: 0, status: 'CONFIRMED' },
          ],
        },
      },
    })
    const withStatus = await reconciliationApi.listCustomerReconciliation()
    expect(withStatus.list[0].status).toBe('CONFIRMED')
    expect(reconciliationStatusText(withStatus.list[0].status)).toBe('已确认')
  })

  it('页面不再把缺失 status 当「待确认」：使用模块降级函数与未知状态样式', () => {
    const src = readReconciliationPageSource()
    expect(src).toContain('reconciliationStatusText(item.status)')
    expect(src).toContain('reconciliationStatusClass(item.status)')
    expect(src).not.toContain("if (!status) return '待确认'")
    expect(src).not.toContain('getStatusText')
    expect(src).not.toContain('getStatusClass')
  })
})

describe('对账页面源码约束（权限门 / 成功后服务端回读 / 本地搜索分页 / 错误重试）', () => {
  const src = readFileSync(
    new URL('../../src/pages-sub/finance/reconciliation/reconciliation.vue', import.meta.url),
    'utf8'
  )

  it('保留入口码 fin-recon-confirm 与 buttonGate([report:finance])，无权限写前显式拒绝', () => {
    expect(src).toContain("canEntry('fin-recon-confirm')")
    expect(src).toContain("buttonGate(['report:finance'])")
    expect(src).toContain("if (!gateReconConfirm.value.enabled) {")
    expect(src).toContain('@tap="gateReconConfirm.enabled && onConfirm()"')
    expect(src).toContain(':disabled="!gateReconConfirm.enabled || confirming"')
    expect(src).toContain("uni.showToast({ title: gateReconConfirm.value.hint, icon: 'none' })")
    // 权限码来自后端实证路由（读取后端真实文件，防漂移）
    const backend = readFileSync(resolve(process.cwd(), '../backend/src/routes/reconciliation.routes.ts'), 'utf8')
    expect(backend.match(/requirePermission\("report:finance"\)/g)?.length ?? 0).toBe(2)
  })

  it('确认成功：先调用服务端 confirm → 关闭详情 → 重新从服务端读取当前 tab 列表；不本地改状态伪造成功', () => {
    const start = src.indexOf('async function onConfirm()')
    const end = src.indexOf('async function bootstrap()')
    expect(start).toBeGreaterThan(0)
    expect(end).toBeGreaterThan(start)
    const body = src.slice(start, end)
    const confirmCall = body.indexOf('await reconciliationApi.confirmCustomer(currentPartyId.value)')
    expect(confirmCall).toBeGreaterThan(0)
    expect(body.indexOf('await reconciliationApi.confirmSupplier(currentPartyId.value)')).toBeGreaterThan(0)
    const close = body.indexOf('closeDetail()', confirmCall)
    const reload = body.indexOf("activeTab.value === 'customer' ? await loadCustomer() : await loadSupplier()", close)
    expect(close).toBeGreaterThan(confirmCall)
    expect(reload).toBeGreaterThan(close)
    // 服务端回读成功才提示「确认成功」；失败提示真实刷新失败、保留错误态重试
    expect(body.indexOf("uni.showToast({ title: '确认成功', icon: 'success' })")).toBeGreaterThan(reload)
    expect(body).toContain("'对账已提交，列表刷新失败，请重试'")
    // 不得在本地直接改状态伪造成功
    expect(body).not.toMatch(/\.status\s*=\s*['"]CONFIRMED['"]/)
    expect(body).not.toContain("status: 'CONFIRMED'")
    // 确认失败不关闭详情、不提示成功（失败分支先 return）
    const failIdx = body.indexOf('确认失败，请稍后重试')
    expect(failIdx).toBeGreaterThan(0)
    expect(body.indexOf('return', body.indexOf('catch (err)', confirmCall))).toBeGreaterThan(0)
    // 无本地改列表状态语义
    expect(src).not.toMatch(/\.status\s*=\s*['"]CONFIRMED['"]/)
  })

  it('搜索/分页在已获取真实全量行上本地完成（slice 窗口），加载更多不再请求/追加重复行', () => {
    expect(src).toContain("const filteredList = computed<any[]>(() => {")
    expect(src).toContain('getPartyName(item).toLowerCase().includes(kw)')
    expect(src).toContain('const currentList = computed<any[]>(() => filteredList.value.slice(0, page.value * pageSize))')
    expect(src).not.toContain('listCustomerReconciliation({ page')
    expect(src).not.toContain('listSupplierReconciliation({ page')
    const start = src.indexOf('function onLoadMore()')
    const end = src.indexOf('async function goDetail(')
    const body = src.slice(start, end)
    expect(body).toContain('page.value += 1')
    expect(body).not.toContain('reconciliationApi')
    expect(body).not.toContain('listCustomerReconciliation')
    expect(body).not.toContain('...rows')
    expect(body).not.toContain('customerList.value = [...')
  })

  it('混合模式先握手再取数，失败 fail-closed；列表/详情错误态可重试，空态不落样例数据', () => {
    expect(src).toContain(
      "import { ensureHybridRuntime, hybridCall, isHybridActive, isHybridRequested } from '@/utils/hybrid-runtime'"
    )
    expect(src).toContain("hybridCall('navigation', 'back', {})")
    expect(src).toContain('const ok = await ensureHybridRuntime()')
    expect(src).toContain('if (!ok || !isHybridActive()) {')
    expect(src).toContain("listError.value = '当前环境暂时无法打开页面，请稍后重试'")
    expect(src).toContain('void bootstrap()')
    expect(src).toContain('v-if="!loading && listError"')
    expect(src).toContain('@tap="retryCurrent"')
    expect(src).toContain('v-if="!detailLoading && detailError"')
    expect(src).toContain('@tap="fetchDetail"')
    expect(src).toContain('暂无对账数据')
    expect(src).toContain('暂无记录')
    // 不出现离线/在线、本地/云端、待同步/同步中/已同步等状态文案
    for (const w of ['离线', '在线', '本地数据', '云端', '待同步', '同步中', '已同步']) {
      expect(src).not.toContain(w)
    }
  })
})

// ===== 最小 fake DOM（node 环境）=====
type FakeElement = {
  tagName: string
  id: string
  textContent: string
  type: string
  style: { cssText: string }
  attrs: Record<string, string>
  children: FakeElement[]
  parentNode: FakeElement | null
  listeners: Record<string, Array<() => void>>
  setAttribute(name: string, value: string): void
  appendChild(child: FakeElement): void
  removeChild(child: FakeElement): void
  addEventListener(evt: string, fn: () => void): void
}

function makeEl(tagName: string): FakeElement {
  const el: FakeElement = {
    tagName,
    id: '',
    textContent: '',
    type: '',
    style: { cssText: '' },
    attrs: {},
    children: [],
    parentNode: null,
    listeners: {},
    setAttribute(name, value) {
      this.attrs[name] = value
    },
    appendChild(child) {
      child.parentNode = this
      this.children.push(child)
    },
    removeChild(child) {
      const i = this.children.indexOf(child)
      if (i >= 0) this.children.splice(i, 1)
      child.parentNode = null
    },
    addEventListener(evt, fn) {
      this.listeners[evt] = [...(this.listeners[evt] ?? []), fn]
    },
  }
  return el
}

function makeFakeDocument(): { body: FakeElement } {
  const body = makeEl('body')
  const find = (el: FakeElement, id: string): FakeElement | null => {
    if (el.id === id) return el
    for (const c of el.children) {
      const hit = find(c, id)
      if (hit) return hit
    }
    return null
  }
  const doc = {
    body,
    createElement: (tag: string) => makeEl(tag),
    getElementById: (id: string) => find(body, id),
  }
  ;(globalThis as any).document = doc
  return { body }
}

function findElement(root: FakeElement, pred: (e: FakeElement) => boolean): FakeElement | null {
  if (pred(root)) return root
  for (const c of root.children) {
    const hit = findElement(c, pred)
    if (hit) return hit
  }
  return null
}

function collectTexts(root: FakeElement): string[] {
  const out: string[] = []
  if (root.textContent) out.push(root.textContent)
  for (const c of root.children) out.push(...collectTexts(c))
  return out
}

function readReconciliationPageSource(): string {
  return readFileSync(
    new URL('../../src/pages-sub/finance/reconciliation/reconciliation.vue', import.meta.url),
    'utf8'
  )
}

/**
 * 从真实 SFC 的 <script setup> 提取 goBack 函数体并在 node 中执行（行为测试）：
 * 注入 isHybridActive / hybridCall / uni / getCurrentPages 依赖，验证真实控制流而不是源码字符串存在性。
 */
function makePageGoBackFromSource(): (
  isHybridActive: () => boolean,
  hybridCall: (...args: any[]) => Promise<any>,
  uni: any,
  getCurrentPages: () => any[]
) => Promise<void> {
  const src = readReconciliationPageSource()
  const start = src.indexOf('async function goBack()')
  if (start < 0) throw new Error('goBack function not found in reconciliation.vue')
  const open = src.indexOf('{', start)
  let depth = 0
  let end = -1
  let began = false
  for (let i = open; i < src.length; i += 1) {
    const ch = src[i]
    if (ch === '{') {
      depth += 1
      began = true
    } else if (ch === '}') {
      depth -= 1
      if (began && depth === 0) {
        end = i + 1
        break
      }
    }
  }
  if (end < 0) throw new Error('goBack function end not found in reconciliation.vue')
  const fnText = src.slice(start, end)
  return new Function(
    'isHybridActive',
    'hybridCall',
    'uni',
    'getCurrentPages',
    `return (${fnText});`
  ) as any
}
