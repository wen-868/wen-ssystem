/**
 * MS-MOB-HYBRID-WEBVIEW-SHELL-01 · H5 Native Bridge 客户端契约测试（vitest）
 */
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { describe, it, expect, vi } from 'vitest'
import { ZxNativeBridge, ZxBridgeError } from '../../src/native-bridge/index'
import { ZX_NATIVE_METHODS, findNativeMethod } from '../../src/native-bridge/contract'

function makeBridge(opts: { timeoutMs?: number; now?: () => number } = {}) {
  const sent: string[] = []
  const transport = { send: (url: string) => sent.push(url) }
  const bridge = new ZxNativeBridge({ transport, timeoutMs: opts.timeoutMs ?? 100, now: opts.now })
  return { bridge, sent, transport }
}

function requestIdFrom(url: string): string {
  const m = url.match(/[?&]requestId=([^&]+)/)
  return m ? decodeURIComponent(m[1]) : ''
}

function reply(bridge: ZxNativeBridge, requestId: string, resp: Partial<{ ok: boolean; code: string; message: string; data: Record<string, unknown> }>) {
  const body = {
    ok: resp.ok ?? true,
    code: resp.code ?? 'OK',
    message: resp.message ?? '成功',
    requestId,
    version: 1,
    data: resp.data ?? {},
  }
  bridge.receiveMessage('ZX_NATIVE_BRIDGE', JSON.stringify(body))
}

async function doHandshake(bridge: ZxNativeBridge, sent: string[]) {
  const p = bridge.handshake()
  const url = sent[sent.length - 1]
  reply(bridge, requestIdFrom(url), { data: { nativeVersion: 1, minH5Version: 1, capabilities: { 'phone.dial': 'available' } } })
  await p
}

describe('native bridge contract', () => {
  it('白名单包含 27 个方法，phone/dial、库存预警、对账、返回/原生跳转与受控 HTTP 转发已登记', () => {
    expect(ZX_NATIVE_METHODS.length).toBe(27)
    const dial = findNativeMethod('phone', 'dial')
    expect(dial).toBeTruthy()
    expect(dial!.requiredArgs).toContain('phoneNumber')
    expect(findNativeMethod('stockWarning', 'list')).toBeTruthy()
    expect(findNativeMethod('stockWarning', 'configs')).toBeTruthy()
    expect(findNativeMethod('stockWarning', 'saveConfig')!.requiredArgs).toContain('payload')
    expect(findNativeMethod('navigation', 'back')).toBeTruthy()
    const navOpen = findNativeMethod('navigation', 'open')
    expect(navOpen).toBeTruthy()
    expect(navOpen!.requiredArgs).toEqual(['path'])
    expect(findNativeMethod('reconciliation', 'customerList')!.optionalArgs).toEqual(['startDate', 'endDate'])
    expect(findNativeMethod('reconciliation', 'customerDetail')!.requiredArgs).toEqual(['customerId'])
    expect(findNativeMethod('reconciliation', 'confirmCustomer')!.requiredArgs).toEqual(['customerId'])
    expect(findNativeMethod('reconciliation', 'supplierList')!.optionalArgs).toEqual(['startDate', 'endDate'])
    expect(findNativeMethod('reconciliation', 'supplierDetail')!.requiredArgs).toEqual(['supplierId'])
    expect(findNativeMethod('reconciliation', 'confirmSupplier')!.requiredArgs).toEqual(['supplierId'])
    const httpRequest = findNativeMethod('http', 'request')
    expect(httpRequest).toBeTruthy()
    expect(httpRequest!.requiredArgs).toEqual(['method', 'path'])
    expect(httpRequest!.optionalArgs).toEqual(['query', 'data'])
    expect(findNativeMethod('bridge', 'nonexistent')).toBeUndefined()
  })

  it('未握手调用业务方法被拒绝（NOT_HANDSHAKED），不发送 URL', async () => {
    const { bridge, sent } = makeBridge()
    await expect(bridge.call('phone', 'dial', { phoneNumber: '13800000000' })).rejects.toMatchObject({
      code: 'NOT_HANDSHAKED',
    })
    expect(sent).toHaveLength(0)
  })

  it('未知方法被拒绝（UNKNOWN_METHOD）', async () => {
    const { bridge, sent } = makeBridge()
    await doHandshake(bridge, sent)
    await expect(bridge.call('bridge', 'eval', { code: 'alert(1)' })).rejects.toMatchObject({
      code: 'UNKNOWN_METHOD',
    })
    expect(sent).toHaveLength(1)
  })

  it('入参 schema 校验：缺必填/多余字段/对象值被拒（INVALID_ARGUMENT）', async () => {
    const { bridge, sent } = makeBridge()
    await doHandshake(bridge, sent)
    await expect(bridge.call('phone', 'dial', {})).rejects.toMatchObject({ code: 'INVALID_ARGUMENT' })
    await expect(bridge.call('phone', 'dial', { phoneNumber: '138', extra: 'x' })).rejects.toMatchObject({
      code: 'INVALID_ARGUMENT',
    })
    await expect(bridge.call('phone', 'dial', { phoneNumber: { a: 1 } })).rejects.toMatchObject({
      code: 'INVALID_ARGUMENT',
    })
  })

  it('握手成功后调用 phone/dial：URL 携带 requestId 与参数，响应按 requestId 匹配', async () => {
    const { bridge, sent } = makeBridge()
    await doHandshake(bridge, sent)
    const p = bridge.call('phone', 'dial', { phoneNumber: '13800000000' })
    const url = sent[sent.length - 1]
    expect(url.startsWith('zx://native/phone/dial?')).toBe(true)
    expect(url).toContain('requestId=')
    expect(url).toContain('phoneNumber=13800000000')
    expect(url).not.toContain('13800000000&token')
    reply(bridge, requestIdFrom(url), { data: { invoked: 'phone.dial', available: true } })
    const resp = await p
    expect(resp.ok).toBe(true)
    expect(resp.data?.invoked).toBe('phone.dial')
  })

  it('超时返回 TIMEOUT', async () => {
    const { bridge, sent } = makeBridge({ timeoutMs: 5 })
    await doHandshake(bridge, sent)
    await expect(bridge.call('phone', 'dial', { phoneNumber: '13800000000' })).rejects.toMatchObject({
      code: 'TIMEOUT',
    })
  })

  it('取消未完成调用返回 CANCELLED', async () => {
    const { bridge, sent } = makeBridge({ timeoutMs: 5000 })
    await doHandshake(bridge, sent)
    const p = bridge.call('phone', 'dial', { phoneNumber: '13800000000' })
    const url = sent[sent.length - 1]
    expect(bridge.cancel(requestIdFrom(url))).toBe(true)
    await expect(p).rejects.toMatchObject({ code: 'CANCELLED' })
  })

  it('401 去重：去抖窗口内只通知一次，窗口外再次通知', async () => {
    let now = 1000
    const { bridge, sent } = makeBridge({ now: () => now, timeoutMs: 5000 })
    await doHandshake(bridge, sent)
    const handler = vi.fn()
    bridge.onUnauthorized(handler)

    const p1 = bridge.call('scanner', 'scan', {})
    reply(bridge, requestIdFrom(sent[sent.length - 1]), { ok: false, code: 'UNAUTHORIZED', message: '登录已失效，请重新登录' })
    await expect(p1).rejects.toMatchObject({ code: 'UNAUTHORIZED' })

    const p2 = bridge.call('scanner', 'scan', {})
    now += 100
    reply(bridge, requestIdFrom(sent[sent.length - 1]), { ok: false, code: 'UNAUTHORIZED', message: '登录已失效，请重新登录' })
    await expect(p2).rejects.toMatchObject({ code: 'UNAUTHORIZED' })
    expect(handler).toHaveBeenCalledTimes(1)

    now += 2000
    const p3 = bridge.call('scanner', 'scan', {})
    reply(bridge, requestIdFrom(sent[sent.length - 1]), { ok: false, code: 'UNAUTHORIZED', message: '登录已失效，请重新登录' })
    await expect(p3).rejects.toMatchObject({ code: 'UNAUTHORIZED' })
    expect(handler).toHaveBeenCalledTimes(2)
  })

  it('handshake 原生版本过低被拒绝（VERSION_MISMATCH）', async () => {
    const { bridge, sent } = makeBridge()
    const p = bridge.handshake()
    reply(bridge, requestIdFrom(sent[sent.length - 1]), { data: { nativeVersion: 0, minH5Version: 0 } })
    await expect(p).rejects.toMatchObject({ code: 'VERSION_MISMATCH' })
    expect(bridge.isHandshaked).toBe(false)
  })

  it('能力不可用返回 UNAVAILABLE，不伪造成功', async () => {
    const { bridge, sent } = makeBridge()
    await doHandshake(bridge, sent)
    const p = bridge.call('scanner', 'scan', {})
    reply(bridge, requestIdFrom(sent[sent.length - 1]), {
      ok: false,
      code: 'UNAVAILABLE',
      message: '当前平台能力不可用',
      data: { available: false, status: 'unavailable' },
    })
    await expect(p).rejects.toMatchObject({ code: 'UNAVAILABLE' })
    expect(bridge.isHandshaked).toBe(true)
  })

  it('客户端不使用 eval / new Function / 动态反射', () => {
    const dir = resolve(process.cwd(), 'src/native-bridge')
    const src = ['index.ts', 'contract.ts']
      .map((f) => readFileSync(resolve(dir, f), 'utf8'))
      .join('\n')
    expect(src.includes('eval(')).toBe(false)
    expect(src.includes('new Function')).toBe(false)
    expect(src.includes('window[')).toBe(false)
  })

  it('客户端不硬编码 token 赋值到 URL（仅白名单业务参数）', async () => {
    const { bridge, sent } = makeBridge()
    await doHandshake(bridge, sent)
    const p = bridge.call('session', 'getContext', {})
    const url = sent[sent.length - 1]
    expect(url.startsWith('zx://native/session/getContext?')).toBe(true)
    expect(url).not.toMatch(/token=|secret=|pass=|csrf=/i)
    reply(bridge, requestIdFrom(url), { data: { tenantId: 't-1', shortTicket: 'st-1' } })
    const resp = await p
    expect(resp.data?.shortTicket).toBe('st-1')
  })
})
