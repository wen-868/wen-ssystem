/**
 * MS-MOB-HYBRID-FIRST-H5-PAGE-01 · H5 混合运行时测试（普通浏览器 no-op + App WebView 受控路径）
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import {
  ensureHybridLaunchApproved,
  ensureHybridRuntime,
  getHybridContext,
  hasHybridUnauthorized,
  hybridCall,
  hybridRequest,
  isHybridActive,
  isHybridRequested,
  resetHybridRuntimeForTests,
  chunkStockWarningConfigs,
  ZX_HYBRID_CONFIG_CHUNK_MAX_CHARS,
  ZX_HYBRID_CONFIG_CHUNK_MAX_ITEMS,
  ZX_HYBRID_BRIDGE_ARG_MAX_CHARS,
} from '../../src/utils/hybrid-runtime'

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
  shortTicket: 'non-auth-random-short-ticket',
  accessToken: forbiddenContextValue,
  refreshToken: forbiddenContextValue,
  csrfToken: forbiddenContextValue,
}

async function initHybrid() {
  installWindow('?zxHybrid=1&zxPage=stock-warning', reply)
  const ok = await ensureHybridRuntime()
  expect(ok).toBe(true)
}

beforeEach(() => {
  resetHybridRuntimeForTests()
  nativeReplies.length = 0
  nativeReplies.push(
    { match: '/bridge/handshake', reply: { data: { nativeVersion: 1, minH5Version: 1 } } },
    { match: '/session/getContext', reply: { data: contextData } }
  )
})

afterEach(() => {
  resetHybridRuntimeForTests()
  delete (globalThis as any).window
  delete (globalThis as any).uni
  windowRef = null
})

describe('混合运行时检测与握手', () => {
  it('普通浏览器（无 zxHybrid 标记）：no-op、不创建桥、网络层行为不变', async () => {
    installWindow('', reply)
    expect(isHybridRequested()).toBe(false)
    expect(await ensureHybridRuntime()).toBe(false)
    expect(isHybridActive()).toBe(false)
    expect(windowRef.ZX_NATIVE_BRIDGE).toBeUndefined()
    expect(sent).toHaveLength(0)
    await expect(hybridRequest({ url: '/admin/stock-warnings' })).rejects.toMatchObject({ code: 'UNAVAILABLE' })
  })

  it('App WebView（zxHybrid=1）：完成一次握手 + 白名单上下文，丢弃 shortTicket 与长期凭据', async () => {
    await initHybrid()
    expect(isHybridActive()).toBe(true)
    expect(sent.filter((u) => u.includes('/bridge/handshake'))).toHaveLength(1)
    expect(sent.filter((u) => u.includes('/session/getContext'))).toHaveLength(1)
    const ctx = getHybridContext()
    expect(ctx).toEqual({
      theme: 'light',
      priceDecimals: 2,
      qtyDecimals: 3,
      tenantId: 'tenant-a',
      storeId: '7',
      locale: 'zh_CN',
    })
    expect(Object.keys(ctx).sort()).toEqual(['locale', 'priceDecimals', 'qtyDecimals', 'storeId', 'tenantId', 'theme'])
    expect(JSON.stringify(ctx)).not.toContain('shortTicket')
    expect(JSON.stringify(ctx)).not.toContain(forbiddenContextValue)
    expect(storage['zx_hybrid_runtime']).toBe('1')
    // 再次调用不重复握手
    await ensureHybridRuntime()
    expect(sent.filter((u) => u.includes('/bridge/handshake'))).toHaveLength(1)
  })

  it('握手失败（原生未响应）时 fail-closed，不进入混合模式', async () => {
    installWindow('?zxHybrid=1', () => ({ ok: false, code: 'VERSION_MISMATCH', message: '版本不匹配' }))
    expect(await ensureHybridRuntime()).toBe(false)
    expect(isHybridActive()).toBe(false)
    expect(storage['zx_hybrid_runtime']).toBeUndefined()
  })
})

describe('启动期守卫批准 ensureHybridLaunchApproved（App.vue onLaunch）', () => {
  it('普通 H5（无混合标记）：不批准跳过登录守卫，也不发起任何握手', async () => {
    installWindow('', reply)
    expect(await ensureHybridLaunchApproved(50)).toBe(false)
    expect(sent).toHaveLength(0)
    expect(isHybridActive()).toBe(false)
  })

  it('混合容器 + 真实握手成功 + 原生会话已登录（context 含租户）：批准', async () => {
    installWindow('?zxHybrid=1&zxPage=stock-warning', reply)
    expect(await ensureHybridLaunchApproved(200)).toBe(true)
    expect(isHybridActive()).toBe(true)
    expect(getHybridContext().tenantId).toBe('tenant-a')
  })

  it('混合容器 + 握手失败：不批准（fail-closed 继续走原 H5 登录守卫）', async () => {
    installWindow('?zxHybrid=1', () => ({ ok: false, code: 'VERSION_MISMATCH', message: '版本不匹配' }))
    expect(await ensureHybridLaunchApproved(200)).toBe(false)
    expect(isHybridActive()).toBe(false)
  })

  it('混合容器 + 握手成功但原生未登录（getContext UNAUTHORIZED）：不批准', async () => {
    installWindow('?zxHybrid=1', (url) => {
      if (url.includes('/bridge/handshake')) return { data: { nativeVersion: 1, minH5Version: 1 } }
      return { ok: false, code: 'UNAUTHORIZED', message: '登录已失效，请重新登录' }
    })
    expect(await ensureHybridLaunchApproved(200)).toBe(false)
    expect(isHybridActive()).toBe(false)
  })

  it('混合容器 + 上下文缺租户（原生会话无有效租户）：不批准', async () => {
    installWindow('?zxHybrid=1', (url) => {
      if (url.includes('/bridge/handshake')) return { data: { nativeVersion: 1, minH5Version: 1 } }
      return { data: { theme: 'light', tenantId: '', storeId: '7' } }
    })
    expect(await ensureHybridLaunchApproved(200)).toBe(false)
  })

  it('混合容器 + 握手超时（原生无响应）：限时内 fail-closed 不批准', async () => {
    installWindow('?zxHybrid=1', reply, false)
    const approved = await ensureHybridLaunchApproved(40)
    expect(approved).toBe(false)
    expect(sent.length).toBeGreaterThan(0)
  })
})

describe('门2 R1：审批超时后迟到握手不得激活运行时（终态失败）', () => {
  it('审批超时后迟到的 getContext 成功：approved=false、active=false、不写混合标记', async () => {
    installWindow('?zxHybrid=1', reply, false)
    const pending = ensureHybridLaunchApproved(30)
    // 先即时回复 handshake，让 getContext 请求处于 pending（模拟延迟的 getContext）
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

    // 审批超时先到：返回 false、未激活、未写标记
    const approved = await pending
    expect(approved).toBe(false)
    expect(isHybridActive()).toBe(false)
    expect(storage['zx_hybrid_runtime']).toBeUndefined()

    // 迟到（审批超时之后）的 getContext 成功响应到达：仍不得激活、不得写标记/上下文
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
    // 终态失败：之后也不能再启动运行时
    expect(await ensureHybridRuntime()).toBe(false)
    expect(isHybridActive()).toBe(false)
  })
})

describe('门2 R2：批量阈值保存安全分片（120+ 条）', () => {
  it('120 条配置分片为 [50,50,20]，每片 payload ≤3500 且 < 4096 Bridge 硬限', () => {
    const configs = Array.from({ length: 120 }, (_, i) => ({ skuId: 1000 + i, minQty: 5 + i, maxQty: 0 }))
    const chunks = chunkStockWarningConfigs(configs)
    expect(chunks.map((c) => c.length)).toEqual([50, 50, 20])
    for (const chunk of chunks) {
      expect(chunk.length).toBeLessThanOrEqual(ZX_HYBRID_CONFIG_CHUNK_MAX_ITEMS)
      const len = JSON.stringify(chunk).length
      expect(len).toBeLessThanOrEqual(ZX_HYBRID_CONFIG_CHUNK_MAX_CHARS)
      expect(len).toBeLessThan(ZX_HYBRID_BRIDGE_ARG_MAX_CHARS)
    }
    // 大数字场景仍受字符上限保护（不是只按条数硬切）
    const big = Array.from({ length: 120 }, (_, i) => ({ skuId: 900000000 + i, minQty: 123456 + i, maxQty: 654321 }))
    for (const chunk of chunkStockWarningConfigs(big)) {
      expect(JSON.stringify(chunk).length).toBeLessThanOrEqual(ZX_HYBRID_CONFIG_CHUNK_MAX_CHARS)
    }
  })

  it('端到端：120 条经 batchConfig → request → H5 Bridge 校验 → 3 次 stockWarning/saveConfig 全部发出', async () => {
    installUniShim()
    nativeReplies.length = 0
    nativeReplies.push(
      { match: '/bridge/handshake', reply: { data: { nativeVersion: 1, minH5Version: 1 } } },
      { match: '/session/getContext', reply: { data: contextData } },
      { match: '/stockWarning/saveConfig', reply: { data: { available: true, configured: 50 } } }
    )
    installWindow('?zxHybrid=1&zxPage=stock-warning', reply)
    expect(await ensureHybridRuntime()).toBe(true)
    const before = sent.length
    const { stockWarningApi } = await import('../../src/api/modules/stock-warning')
    const configs = Array.from({ length: 120 }, (_, i) => ({ skuId: 2000 + i, minQty: 10 + i, maxQty: 0 }))
    const result = await stockWarningApi.batchConfig(configs)
    const saveUrls = sent.slice(before).filter((u) => u.includes('/stockWarning/saveConfig'))
    expect(saveUrls).toHaveLength(3)
    const itemCounts = saveUrls.map((u) => {
      const m = u.match(/[?&]payload=([^&]+)/)
      expect(m).toBeTruthy()
      const raw = decodeURIComponent(m![1])
      expect(raw.length).toBeLessThanOrEqual(ZX_HYBRID_CONFIG_CHUNK_MAX_CHARS)
      expect(raw.length).toBeLessThanOrEqual(4096)
      return JSON.parse(raw).length
    })
    expect(itemCounts).toEqual([50, 50, 20])
    expect(itemCounts.reduce((a, b) => a + b, 0)).toBe(120)
    expect(result.configured).toBe(150)
  })

  it('任一分片失败：抛出失败（不返回伪成功、不提示保存成功）', async () => {
    installUniShim()
    let saveCalls = 0
    installWindow('?zxHybrid=1&zxPage=stock-warning', (url) => {
      if (url.includes('/bridge/handshake')) return { data: { nativeVersion: 1, minH5Version: 1 } }
      if (url.includes('/session/getContext')) return { data: contextData }
      if (url.includes('/stockWarning/saveConfig')) {
        saveCalls += 1
        if (saveCalls === 2) return { ok: false, code: 'FORBIDDEN', message: '没有该操作权限' }
        return { data: { available: true, configured: 50 } }
      }
      return { ok: false, code: 'UNKNOWN_METHOD', message: 'not scripted' }
    })
    expect(await ensureHybridRuntime()).toBe(true)
    const { stockWarningApi } = await import('../../src/api/modules/stock-warning')
    await expect(
      stockWarningApi.batchConfig(Array.from({ length: 120 }, (_, i) => ({ skuId: 3000 + i, minQty: 1, maxQty: 0 })))
    ).rejects.toMatchObject({ code: 'FORBIDDEN' })
    // 第 2 片失败后不应再继续发第 3 片；调用方得到真实失败，不返回伪成功
    expect(saveCalls).toBe(2)
  })
})

describe('受控 API 网关（仅登记端点）', () => {
  it('GET /admin/stock-warnings 经 stockWarning/list 返回真实结构', async () => {
    nativeReplies.push({
      match: '/stockWarning/list',
      reply: { data: { available: true, list: [{ skuId: 101, skuName: '甲商品', currentStock: 2, minQty: 5 }], total: 1 } },
    })
    await initHybrid()
    const res = await hybridRequest<any>({ url: '/admin/stock-warnings', method: 'GET' })
    expect(res.list).toHaveLength(1)
    expect(res.list[0].skuId).toBe(101)
    const bridgeUrl = sent[sent.length - 1]
    expect(bridgeUrl).toContain('zx://native/stockWarning/list')
  })

  it('GET configs 与 POST config：saveConfig 只带 configs（不带 storeId），storeId 由原生会话注入', async () => {
    nativeReplies.push({
      match: '/stockWarning/configs',
      reply: { data: { available: true, list: [{ skuId: 101, minQty: 5, maxQty: 0, enabled: 1 }], total: 1 } },
    })
    nativeReplies.push({
      match: '/stockWarning/saveConfig',
      reply: { data: { available: true, configured: 1 } },
    })
    await initHybrid()
    const cfgs = await hybridRequest<any>({ url: '/admin/stock-warnings/configs', method: 'GET' })
    expect(cfgs.list[0].minQty).toBe(5)

    const saved = await hybridRequest<any>({
      url: '/admin/stock-warnings/config',
      method: 'POST',
      data: { storeId: 999, configs: [{ skuId: 101, minQty: 5, maxQty: 0 }] },
    })
    expect(saved.configured).toBe(1)
    const url = sent[sent.length - 1]
    expect(url).toContain('zx://native/stockWarning/saveConfig')
    const m = url.match(/[?&]payload=([^&]+)/)
    expect(m).toBeTruthy()
    const payload = JSON.parse(decodeURIComponent(m![1]))
    expect(payload).toEqual([{ skuId: 101, minQty: 5, maxQty: 0 }])
    // H5 即使夹带 storeId 也不会进入 payload；门店/租户由原生网关从真实会话注入。
    expect(JSON.stringify(payload)).not.toContain('storeId')
    expect(url).not.toContain('999')
  })

  it('非法路径/方法/双前缀/穿越在发 Bridge 前拒绝，不发出 Bridge URL', async () => {
    await initHybrid()
    const before = sent.length
    for (const req of [
      { url: 'https://evil.example.test/api/admin/users', method: 'GET' },
      { url: '//evil.example.test/api/admin/users', method: 'GET' },
      { url: '/api/admin/stock-warnings', method: 'GET' },
      { url: '/admin/../auth/me', method: 'GET' },
      { url: '/admin/stock-warnings', method: 'TRACE' },
    ]) {
      await expect(hybridRequest(req)).rejects.toMatchObject({ code: 'INVALID_ARGUMENT' })
    }
    expect(sent.length).toBe(before)
  })

  it('通用受控 HTTP 转发：GET 查询合并、JSON 体传递、原生解包且不携带长期凭据', async () => {
    nativeReplies.push({
      match: '/http/request',
      reply: { data: { available: true, status: 200, data: { records: [{ id: 1 }], total: 1 } } },
    })
    await initHybrid()
    const res = await hybridRequest<any>({
      url: '/admin/users?role=admin',
      method: 'GET',
      data: { page: 2, empty: '', ids: [1, 2] },
    })
    expect(res).toEqual({ records: [{ id: 1 }], total: 1 })
    const bridgeUrl = sent[sent.length - 1]
    expect(bridgeUrl).toContain('zx://native/http/request?')
    expect(bridgeUrl).not.toContain(forbiddenContextValue)
    const parsed = new URL(bridgeUrl)
    expect(parsed.searchParams.get('method')).toBe('GET')
    expect(parsed.searchParams.get('path')).toBe('/api/admin/users')
    expect(JSON.parse(parsed.searchParams.get('query') ?? '{}')).toEqual({
      role: 'admin',
      page: '2',
      ids: '1,2',
    })
    expect(parsed.searchParams.get('data')).toBeNull()

    nativeReplies.unshift({
      match: '/http/request',
      reply: { data: { available: true, status: 200, data: { id: 9 } } },
    })
    const posted = await hybridRequest<any>({
      url: '/admin/users',
      method: 'POST',
      data: { name: '甲', nested: { active: true } },
    })
    expect(posted).toEqual({ id: 9 })
    const postUrl = new URL(sent[sent.length - 1])
    expect(postUrl.searchParams.get('method')).toBe('POST')
    expect(JSON.parse(postUrl.searchParams.get('data') ?? '{}')).toEqual({
      name: '甲',
      nested: { active: true },
    })
  })

  it('通用受控 HTTP 转发保留后端状态码并触发 401 会话清理回调', async () => {
    await initHybrid()
    nativeReplies.unshift({
      match: '/http/request',
      reply: {
        ok: false,
        code: 'UNAUTHORIZED',
        message: '登录已失效，请重新登录',
        data: { status: 401, backendCode: '401' },
      },
    })
    await expect(hybridRequest({ url: '/admin/users', method: 'GET' })).rejects.toMatchObject({
      code: 'UNAUTHORIZED',
      statusCode: 401,
    })
    expect(hasHybridUnauthorized()).toBe(true)
  })

  it('401 拒绝并标记未授权（原生负责清会话/回登录，H5 不重复跳转）；403 不清会话语义', async () => {
    await initHybrid()
    nativeReplies.push({ match: '/stockWarning/list', reply: { ok: false, code: 'UNAUTHORIZED', message: '登录已失效，请重新登录' } })
    await expect(hybridRequest({ url: '/admin/stock-warnings' })).rejects.toMatchObject({ code: 'UNAUTHORIZED' })
    expect(hasHybridUnauthorized()).toBe(true)
    nativeReplies.length = 0
    nativeReplies.push({ match: '/stockWarning/configs', reply: { ok: false, code: 'FORBIDDEN', message: '没有该操作权限' } })
    await expect(hybridRequest({ url: '/admin/stock-warnings/configs' })).rejects.toMatchObject({ code: 'FORBIDDEN' })
  })

  it('navigation/back 使用登记 Bridge 方法', async () => {
    nativeReplies.push({ match: '/navigation/back', reply: { data: { available: true, handled: true } } })
    await initHybrid()
    const r = await hybridCall('navigation', 'back', {})
    expect(r.handled).toBe(true)
    expect(sent[sent.length - 1]).toContain('zx://native/navigation/back')
  })
})

describe('request.ts 混合模式路由', () => {
  it('混合模式只经 Bridge：专用端点与通用端点均不调用 uni.request，非法路径也不回落', async () => {
    nativeReplies.push({
      match: '/stockWarning/list',
      reply: { data: { available: true, list: [{ skuId: 101, skuName: '甲商品', currentStock: 2, minQty: 5 }], total: 1 } },
    })
    nativeReplies.push({
      match: '/http/request',
      reply: { data: { available: true, status: 200, data: { ok: true } } },
    })
    await initHybrid()
    const uniRequest = vi.fn()
    ;(globalThis as any).uni = {
      request: uniRequest,
      getStorageSync: () => '',
      showToast: vi.fn(),
    }
    const { request } = await import('../../src/api/request')
    const data: any = await request({ url: '/admin/stock-warnings', method: 'GET' })
    expect(data.list[0].skuId).toBe(101)
    expect(uniRequest).not.toHaveBeenCalled()
    const generic: any = await request({ url: '/admin/users', method: 'GET' })
    expect(generic.ok).toBe(true)
    const bridgeCount = sent.length
    await expect(request({ url: 'https://evil.example.test/users', method: 'GET' })).rejects.toMatchObject({
      code: 'INVALID_ARGUMENT',
    })
    expect(sent.length).toBe(bridgeCount)
    expect(uniRequest).not.toHaveBeenCalled()
  })
})

/** storage.ts 模块初始化会读取 uni 存储 API；纯函数测试前先装一个 no-op 代理。 */
function installUniShim(): void {
  ;(globalThis as any).uni = new Proxy(
    { getStorageSync: () => '', setStorageSync: () => undefined, removeStorageSync: () => undefined },
    {
      get(target: any, prop: string) {
        if (prop in target) return target[prop]
        return () => undefined
      },
      set(target: any, prop: string, value: unknown) {
        target[prop] = value
        return true
      },
    }
  )
}

describe('混合请求 fail-closed 与 App.vue 守卫边界', () => {
  it('混合请求但握手未完成：request.ts 拒绝，不回落 uni.request', async () => {
    installWindow('?zxHybrid=1', reply, false)
    const uniRequest = vi.fn()
    ;(globalThis as any).uni = { request: uniRequest, getStorageSync: () => '' }
    const { request } = await import('../../src/api/request')
    await expect(request({ url: '/admin/stock-warnings', method: 'GET' })).rejects.toMatchObject({
      code: 'UNAVAILABLE',
    })
    expect(uniRequest).not.toHaveBeenCalled()
  })

  it('App.vue：混合失败 → 容器内安全错误态且不跳 H5 登录页；仅批准分支跳过守卫并注入真实权限；普通 H5 登录守卫原样保留；不写伪 token', () => {
    const src = readFileSync(new URL('../../src/App.vue', import.meta.url), 'utf8')
    // 引入统一运行时批准/安全错误态/启动裁决函数（与 hybrid-runtime 同源）
    expect(src).toContain("from '@/utils/hybrid-runtime'")
    for (const name of [
      'decideHybridLaunch',
      'ensureHybridLaunchApproved',
      'getHybridContext',
      'isHybridRequested',
      'presentHybridLaunchError',
    ]) {
      expect(src).toContain(name)
    }
    // 普通 H5 登录守卫仍在，且公共分享页例外未改
    expect(src).toContain("if (!token) {")
    expect(src).toContain("uni.reLaunch({ url: '/pages/login/login' })")
    expect(src).toContain("const token = uni.getStorageSync('merchant_token')")
    expect(src).toContain('if (publicShare) return')
    // 混合批准与启动裁决必须在启动副作用与登录守卫之前计算
    const approvalCalc = src.indexOf(
      'const hybridApproved = hybridRequested ? await ensureHybridLaunchApproved() : false'
    )
    const decisionCalc = src.indexOf('const hybridDecision = decideHybridLaunch(hybridRequested, hybridApproved)')
    const safeError = src.indexOf("if (hybridDecision === 'safeError') {")
    const errorPresent = src.indexOf('presentHybridLaunchError()')
    const theme = src.indexOf('applyUITheme()')
    const checkAppUpdate = src.indexOf('if (!hybridApproved) checkAppUpdate()')
    const approvedBranch = src.indexOf("if (hybridDecision === 'approved') {")
    const tokenCheck = src.indexOf("const token = uni.getStorageSync('merchant_token')")
    expect(approvalCalc).toBeGreaterThan(0)
    expect(decisionCalc).toBeGreaterThan(approvalCalc)
    expect(safeError).toBeGreaterThan(decisionCalc)
    expect(errorPresent).toBeGreaterThan(safeError)
    expect(theme).toBeGreaterThan(errorPresent)
    expect(checkAppUpdate).toBeGreaterThan(theme)
    expect(approvedBranch).toBeGreaterThan(checkAppUpdate)
    expect(approvedBranch).toBeLessThan(tokenCheck)
    expect(tokenCheck).toBeGreaterThan(checkAppUpdate)
    // safeError 分支必须在进入 H5 登录守卫前 return：展示容器内安全错误态，绝不 reLaunch 到 H5 登录死页
    const safeSeg = src.slice(safeError, theme)
    expect(safeSeg).toContain('presentHybridLaunchError()')
    expect(safeSeg).toContain('return')
    expect(safeSeg).not.toContain('reLaunch({')
    // 只有批准（握手成功 + 原生已登录）才 return；权限码只从原生会话上下文进入内存中的 H5 既有权限门
    const approvedSeg = src.slice(approvedBranch, tokenCheck)
    expect(approvedSeg).toContain('getHybridContext()')
    expect(approvedSeg).toContain('userStore.user = {')
    expect(approvedSeg).toContain(
      'permissions: Array.isArray(hybridContext.permissions) ? [...hybridContext.permissions] : []'
    )
    expect(approvedSeg).toContain('void loadBusinessSettings()')
    expect(approvedSeg).toContain('return')
    expect(approvedSeg).not.toContain('setStorageSync')
    // 不得再按 hybridRequested（未握手成功的 URL 标记）跳过更新检查等启动副作用
    expect(src).not.toContain('if (!hybridRequested) checkAppUpdate()')
    // 不得写伪 token / 不得把 shortTicket 当鉴权 / 不得把长期凭据写 storage
    expect(src).not.toMatch(/setStorageSync\(\s*['"]merchant_token['"]/)
    expect(src).not.toMatch(/localStorage\.setItem\(\s*['"]merchant_token['"]/)
    expect(src).not.toContain('shortTicket')
    // 既有 UI 运行时初始化在原登录守卫之前照常执行
    expect(src.indexOf('initH5PickerInteraction()')).toBeGreaterThan(0)
    expect(src.indexOf('initH5PickerInteraction()')).toBeLessThan(tokenCheck)
    expect(src.indexOf('initGlobalMotion()')).toBeLessThan(tokenCheck)
    expect(src.indexOf('initGlobalNumberInput()')).toBeLessThan(tokenCheck)
    // 普通 H5 的业务设置/用户态恢复仍保留在原处
    expect(src).toContain('void loadBusinessSettings()')
    expect(src).toContain('userStore.init().catch(')
  })
})

describe('库存预警真实字段映射（后端 stock-warning.service 返回形状）', () => {
  it('list 行：currentStock→stock、minQty→safetyStock、库存不足差额、skuId 保留', async () => {
    installUniShim()
    const { mapWarning } = await import('../../src/api/modules/stock-warning')
    const item = mapWarning({
      skuId: 101,
      skuName: '甲商品',
      storeId: 7,
      storeName: '一店',
      currentStock: 2,
      minQty: 5,
      maxQty: 0,
      warningLevel: 'LOW',
      safetyStock: null,
    })
    expect(item.productId).toBe(101)
    expect(item.skuId).toBe('101')
    expect(item.productName).toBe('甲商品')
    expect(item.stock).toBe(2)
    expect(item.safetyStock).toBe(5)
    expect(item.shortage).toBe(3)
    expect(item.warningLevel).toBe('LOW')
  })

  it('configs 行：skuId/minQty/maxQty/enabled → productId/safetyStock/maxQty/enabled', async () => {
    installUniShim()
    const { mapConfig } = await import('../../src/api/modules/stock-warning')
    const cfg = mapConfig({ id: 1, skuId: 101, skuName: '甲商品', minQty: 5, maxQty: 20, enabled: 1 })
    expect(cfg.productId).toBe(101)
    expect(cfg.skuId).toBe(101)
    expect(cfg.productName).toBe('甲商品')
    expect(cfg.safetyStock).toBe(5)
    expect(cfg.maxQty).toBe(20)
    expect(cfg.enabled).toBe(1)
  })
})
