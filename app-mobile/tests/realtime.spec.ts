/**
 * 原生底座 · 实时连接（MS-MOB-NATIVE-FOUNDATION-01）
 *
 * 驱动 `src/native/realtime.ts` 的真实逻辑：SSE 连接状态机、订阅者回调、指数退避重连、
 * failed-bounded 上限、页面卸载不阻断、连接失败不阻断人工页面。
 *
 * 构造全局 EventSource stub，动态 import realtime 后直接驱动 RealtimeClient 实例。
 *
 * 反测面（门必须能红）：
 *  ④ 实时连接失败阻断人工页面必须红：
 *     “连接失败只向订阅者推送事件，不抛向页面主线程，页面操作仍可继续” ⇒
 *     改成连接失败时抛异常/阻塞页面必红。
 *  ⑤ failed-bounded：达最大重连次数后进入 failed-bounded，停止自动重连 ⇒ 摘掉上限判断必红。
 */
import { describe, it, expect, beforeEach, afterEach, vi } from 'vitest'

interface FakeEventSource {
  url: string
  onopen: ((evt: Event) => void) | null
  onmessage: ((evt: MessageEvent) => void) | null
  onerror: ((evt: Event) => void) | null
  closed: boolean
  close: () => void
  triggerOpen: () => void
  triggerMessage: (data: string) => void
  triggerError: () => void
}

const instances: FakeEventSource[] = []

function installFakeEventSource() {
  const orig = (globalThis as any).EventSource
  // Ctor 实例自身即 fake：realtime.ts 赋给 this.onopen/onerror 的处理器直接留在实例上，
  // triggerOpen/triggerError 调用同一实例的处理器，避免双层对象导致处理器丢失。
  const Ctor = class EventSource implements FakeEventSource {
    url: string
    onopen: ((evt: Event) => void) | null = null
    onmessage: ((evt: MessageEvent) => void) | null = null
    onerror: ((evt: Event) => void) | null = null
    closed = false
    constructor(url: string) {
      this.url = url
      instances.push(this as unknown as FakeEventSource)
    }
    close() { this.closed = true }
    triggerOpen() { this.onopen?.(new Event('open')) }
    triggerMessage(data: string) { this.onmessage?.(new MessageEvent('message', { data })) }
    triggerError() { this.onerror?.(new Event('error')) }
  }
  ;(globalThis as any).EventSource = Ctor
  return () => {
    if (orig === undefined) delete (globalThis as any).EventSource
    else (globalThis as any).EventSource = orig
    instances.length = 0
  }
}

async function importRealtime() {
  vi.resetModules()
  return await import('../src/native/realtime')
}

describe('实时连接 · 状态机与订阅者', () => {
  let uninstall: () => void
  beforeEach(() => { uninstall = installFakeEventSource() })
  afterEach(() => { uninstall(); vi.unstubAllGlobals(); vi.restoreAllMocks() })

  it('connect：首次连接进入 connecting，open 后进入 connected，通知订阅者', async () => {
    const mod = await importRealtime()
    const client = new mod.RealtimeClient({ sseUrl: '/api/ai/stream' })
    const events: any[] = []
    client.subscribe((e) => events.push(e))

    client.connect()
    expect(client.getState()).toBe('connecting')
    expect(instances.length).toBe(1)

    instances[instances.length - 1].triggerOpen()
    expect(client.getState()).toBe('connected')
    const msgEvents = events.filter((e) => e.type === 'message')
    expect(msgEvents.some((e) => e.payload && (e.payload as any).status === 'connected')).toBe(true)
    client.close()
  })

  it('connect：已连接时幂等，不重复打开 EventSource', async () => {
    const mod = await importRealtime()
    const client = new mod.RealtimeClient({ sseUrl: '/api/ai/stream' })
    client.connect()
    instances[instances.length - 1].triggerOpen()
    client.connect()
    expect(instances.length).toBe(1)
    client.close()
  })

  it('订阅者抛异常不得打断其他订阅者或连接本身', async () => {
    const mod = await importRealtime()
    const client = new mod.RealtimeClient({ sseUrl: '/api/ai/stream' })
    const goodEvents: any[] = []
    client.subscribe(() => { throw new Error('订阅者崩溃') })
    client.subscribe((e) => goodEvents.push(e))
    client.connect()
    instances[instances.length - 1].triggerOpen()
    expect(goodEvents.length).toBeGreaterThan(0)
    expect(client.getState()).toBe('connected')
    client.close()
  })

  it('④ 连接失败不阻断页面：onerror 只推送 error 事件，不抛向主线程，页面可继续调用 connect', async () => {
    const mod = await importRealtime()
    const client = new mod.RealtimeClient({ sseUrl: '/api/ai/stream' })
    const errors: any[] = []
    client.subscribe((e) => { if (e.type === 'error') errors.push(e) })
    client.connect()
    instances[instances.length - 1].triggerError()
    expect(client.getState()).toBe('reconnecting')
    expect(errors.length).toBeGreaterThan(0)
    // 页面仍可调用 connect（不会抛）
    const r = client.connect()
    expect(r.ok).toBe(true)
    client.close()
  })

  it('⑤ failed-bounded：达最大重连次数后进入 failed-bounded，停止自动重连', async () => {
    const mod = await importRealtime()
    const client = new mod.RealtimeClient({ sseUrl: '/api/ai/stream', maxReconnects: 2, baseReconnectMs: 10000 })
    const failedEvents: any[] = []
    client.subscribe((e) => { if (e.type === 'failed') failedEvents.push(e) })
    client.connect()
    // 连续触发错误，快过重连定时器（baseReconnectMs=10000），使 reconnects 累积到上限
    const latest = () => instances[instances.length - 1]
    latest().triggerError()
    latest().triggerError()
    latest().triggerError()
    expect(client.getState()).toBe('failed-bounded')
    expect(failedEvents.length).toBeGreaterThan(0)
    const r = client.connect()
    expect(r.ok).toBe(false)
    expect((r as any).failure?.code).toBe('failed-bounded')
    client.close()
  })

  it('getRealtimeClient：同一 sseUrl 返回单例实例', async () => {
    const mod = await importRealtime()
    const a = mod.getRealtimeClient({ sseUrl: '/api/shared' })
    const b = mod.getRealtimeClient({ sseUrl: '/api/shared' })
    expect(a).toBe(b)
    const c = mod.getRealtimeClient({ sseUrl: '/api/other' })
    expect(c).not.toBe(a)
    mod.releaseRealtimeClient('/api/shared')
    mod.releaseRealtimeClient('/api/other')
  })

  it('realtimeHealthy：任一通道 failed-bounded ⇒ 整体不健康', async () => {
    const mod = await importRealtime()
    expect(mod.realtimeHealthy()).toBe(true)
    // realtimeHealthy 只遍历 getRealtimeClient 登记的单例 Map，故必须用 getRealtimeClient 创建
    const client = mod.getRealtimeClient({ sseUrl: '/api/x', maxReconnects: 1, baseReconnectMs: 10000 })
    client.connect()
    const latest = () => instances[instances.length - 1]
    latest().triggerError()
    latest().triggerError()
    expect(client.getState()).toBe('failed-bounded')
    expect(mod.realtimeHealthy()).toBe(false)
    mod.releaseRealtimeClient('/api/x')
  })
})
