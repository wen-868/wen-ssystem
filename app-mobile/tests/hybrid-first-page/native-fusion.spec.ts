import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import {
  ensureHybridRuntime,
  isHybridActive,
  isNativeOwnedHybridRoute,
  resetHybridRuntimeForTests,
} from '../../src/utils/hybrid-runtime'

type Reply = { data?: Record<string, unknown> }

let sent: string[] = []
let interceptors: Record<string, { invoke: (args: { url?: string }) => boolean }> = {}

function requestIdOf(url: string): string {
  const m = url.match(/[?&]requestId=([^&]+)/)
  return m ? decodeURIComponent(m[1]) : ''
}

function installWindow() {
  sent = []
  const storage: Record<string, string> = {}
  const w: any = {
    location: {
      search: '?zxHybrid=1&zxPage=h5:functions',
      _href: '',
      get href() {
        return this._href
      },
      set href(v: string) {
        this._href = v
        sent.push(v)
        const requestId = requestIdOf(v)
        let data: Record<string, unknown> = {}
        if (v.includes('/bridge/handshake')) {
          data = { nativeVersion: 1, minH5Version: 1 }
        } else if (v.includes('/session/getContext')) {
          data = {
            tenantId: 'tenant-a',
            storeId: '7',
            userId: 'u-1',
            realName: '张三',
            roles: ['ADMIN'],
            permissions: ['sale:create'],
          }
        } else if (v.includes('/navigation/open')) {
          data = { available: true, handled: true }
        }
        w.ZX_NATIVE_BRIDGE?.receiveMessage(
          'ZX_NATIVE_BRIDGE',
          JSON.stringify({
            ok: true,
            code: 'OK',
            message: '成功',
            requestId,
            version: 1,
            data,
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
  return w
}

function installUni() {
  interceptors = {}
  ;(globalThis as any).uni = {
    addInterceptor(name: string, value: any) {
      interceptors[name] = value
    },
  }
}

beforeEach(() => {
  resetHybridRuntimeForTests()
  installWindow()
  installUni()
})

afterEach(() => {
  resetHybridRuntimeForTests()
  delete (globalThis as any).window
  delete (globalThis as any).uni
})

describe('H5 长尾页与原生核心页融合', () => {
  it('原生承接路径白名单精确匹配，拒绝外部 URL、穿越与其它 H5 路径', () => {
    expect(isNativeOwnedHybridRoute('/pages/orders/orders')).toBe(true)
    expect(isNativeOwnedHybridRoute('/pages/sales/returns?doc=pur_return')).toBe(true)
    expect(isNativeOwnedHybridRoute('/pages-sub/marketing/member/member-detail?id=12')).toBe(true)
    expect(isNativeOwnedHybridRoute('/pages/products/product-detail?id=12')).toBe(true)
    expect(isNativeOwnedHybridRoute('/pages/products/product-detail')).toBe(false)
    for (const bad of [
      '',
      'https://evil.example.test/pages/orders/orders',
      '//evil.example.test/pages/orders/orders',
      '/pages/sales/sales-create/../secret',
      '/pages/functions/functions',
      '/pages/profile/edit',
    ]) {
      expect(isNativeOwnedHybridRoute(bad), bad).toBe(false)
    }
  })

  it('混合握手后安装导航拦截：核心路径经 navigation/open 交还原生，普通 H5 长尾继续 H5 内导航', async () => {
    const ok = await ensureHybridRuntime()
    expect(ok).toBe(true)
    expect(isHybridActive()).toBe(true)
    expect(Object.keys(interceptors)).toEqual(
      expect.arrayContaining([
        'navigateTo',
        'redirectTo',
        'reLaunch',
        'switchTab',
      ]),
    )
    const before = sent.length
    const nativeResult = interceptors.navigateTo.invoke({
      url: '/pages/sales/sales-create',
    })
    expect(nativeResult).toBe(false)
    await new Promise((r) => setTimeout(r, 0))
    const bridgeUrl = sent.slice(before).find((u) => u.includes('/navigation/open'))
    expect(bridgeUrl).toBeTruthy()
    expect(decodeURIComponent(bridgeUrl!)).toContain('path=/pages/sales/sales-create')

    const h5Result = interceptors.navigateTo.invoke({
      url: '/pages-sub/admin/settings/settings',
    })
    expect(h5Result).toBe(true)
    expect(
      sent.slice(before).filter((u) => u.includes('/navigation/open')),
    ).toHaveLength(1)
  })

  it('H5 统一返回组件与功能页在混合容器内走原生返回，普通浏览器保留原逻辑', () => {
    const back = readFileSync(
      fileURLToPath(new URL('../../src/components/back-button.vue', import.meta.url)),
      'utf8',
    )
    expect(back).toContain("hybridCall('navigation', 'back', {})")
    expect(back).toContain('if (isHybridActive())')
    expect(back).toContain("emit('click')")

    const functions = readFileSync(
      fileURLToPath(new URL('../../src/pages/functions/functions.vue', import.meta.url)),
      'utf8',
    )
    expect(functions).toContain(':show-back="hybridRequested"')
    expect(functions).toContain('<app-tab-bar v-if="!hybridRequested"')
    expect(functions).toContain("hybridCall('navigation', 'back', {})")

    const app = readFileSync(
      fileURLToPath(new URL('../../src/App.vue', import.meta.url)),
      'utf8',
    )
    expect(app).toContain('realName: hybridContext.realName')
    expect(app).toContain('roles: Array.isArray(hybridContext.roles)')
  })
})
