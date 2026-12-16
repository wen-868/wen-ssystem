/**
 * 原生底座 · 实时连接（MS-MOB-NATIVE-FOUNDATION-01 · R3 返工）
 *
 * R3 后 realtime.ts 真实包装 ai.ts:streamChat（POST + 鉴权头），不再是无鉴权 EventSource。
 * 本测试用 vi.mock 替换 ai.ts 的 streamChat 观察真实调用契约，验证：
 *  - 订阅者事件转换（text/done/error/state）与异常隔离；
 *  - signal / registerCancel 取消通道透传（真实 AbortController + 非 H5 registerCancel）；
 *  - 失败只通知不抛给页面（返回 NativeResult.fail，不阻断人工页面）；
 *  - 通用 GET SSE 无真实端点时返回 unavailable + blocked（不冒充 AI SSE）；
 *  - getRealtimeClient 按 ai/generic 通道单例，realtimeHealthy 只认 failed-bounded。
 */
import { describe, it, expect, beforeEach, afterEach, vi } from 'vitest'

// mock ai.ts 的 streamChat，观察调用参数并触发 handlers
const streamChatMock = vi.fn()
vi.mock('../src/api/modules/ai', () => ({
    streamChat: (...args: any[]) => streamChatMock(...args)
}))

async function importRealtime() {
    vi.resetModules()
    return await import('../src/native/realtime')
}

describe('实时连接 · AI SSE 统一入口（R3）', () => {
    beforeEach(() => { streamChatMock.mockReset(); streamChatMock.mockResolvedValue(undefined) })
    afterEach(() => { vi.unstubAllGlobals(); vi.restoreAllMocks() })

    it('streamAiChat 真实调用 ai.ts streamChat，透传 params 与 handlers', async () => {
        const mod = await importRealtime()
        const client = new mod.RealtimeClient()
        const events: any[] = []
        client.subscribe((e) => events.push(e))

        streamChatMock.mockImplementation(async (_params: any, handlers: any) => {
            handlers.onText('hello')
            handlers.onToolStart('tool-x')
            handlers.onToolResult({ event: 'tool' })
            handlers.onDone('conv-1')
        })
        const r = await client.streamAiChat({ params: { message: 'hi' } })
        expect(r.ok).toBe(true)
        expect(streamChatMock).toHaveBeenCalledTimes(1)
        const [params, handlers, controls] = streamChatMock.mock.calls[0]
        expect(params).toEqual({ message: 'hi' })
        expect(typeof handlers.onText).toBe('function')
        expect(controls.signal).toBeInstanceOf(AbortSignal)
        expect(events.some((e) => e.type === 'text' && e.payload === 'hello')).toBe(true)
        expect(events.some((e) => e.type === 'done')).toBe(true)
        client.close()
    })

    it('④ 失败不阻断页面：streamChat reject 只推 error 事件，返回 fail 不抛', async () => {
        const mod = await importRealtime()
        const client = new mod.RealtimeClient()
        const errors: any[] = []
        client.subscribe((e) => { if (e.type === 'error') errors.push(e) })
        streamChatMock.mockRejectedValue(new Error('SSE 断线'))

        const r = await client.streamAiChat({ params: { message: 'x' } })
        expect(r.ok).toBe(false)
        expect((r as any).failure.kind).toBe('unavailable')
        expect((r as any).failure.code).toBe('ai-stream-failed')
        expect(errors.length).toBeGreaterThan(0)
        // 页面仍可继续调用（不被阻断）
        streamChatMock.mockResolvedValue(undefined)
        const r2 = await client.streamAiChat({ params: { message: 'y' } })
        expect(r2.ok).toBe(true)
        client.close()
    })

    it('订阅者抛异常隔离，不影响其他订阅者与流', async () => {
        const mod = await importRealtime()
        const client = new mod.RealtimeClient()
        const good: any[] = []
        client.subscribe(() => { throw new Error('订阅者崩溃') })
        client.subscribe((e) => good.push(e))
        streamChatMock.mockImplementation(async (_p: any, h: any) => { h.onText('ok') })
        const r = await client.streamAiChat({ params: { message: 'z' } })
        expect(r.ok).toBe(true)
        expect(good.some((e) => e.type === 'text')).toBe(true)
        client.close()
    })

    it('取消通道透传：外部 signal abort ⇒ controls.signal 被 abort；registerCancel 被收集', async () => {
        const mod = await importRealtime()
        const client = new mod.RealtimeClient()
        const ext = new AbortController()
        const registered: any[] = []
        streamChatMock.mockImplementation(async () => { /* 挂起直到取消 */ })
        const p = client.streamAiChat({
            params: { message: 'cancel-me' },
            signal: ext.signal,
            registerCancel: (c) => registered.push(c)
        })
        // 等 streamAiChat 进入 mock
        await new Promise((r) => setTimeout(r, 10))
        const controls = streamChatMock.mock.calls[0][2]
        expect(controls.signal.aborted).toBe(false)
        ext.abort()
        expect(controls.signal.aborted).toBe(true)
        // registerCancel 由 mock 触发
        controls.registerCancel(() => { registered.push('cancel-fn') })
        expect(registered.length).toBeGreaterThan(0)
        streamChatMock.mockResolvedValue(undefined)
        await p
        client.cancelAiStream()
        client.close()
    })

    it('通用 GET SSE 无真实端点：返回 unavailable + blocked，不冒充 AI SSE', async () => {
        const mod = await importRealtime()
        const client = new mod.RealtimeClient()
        const blocked: any[] = []
        client.subscribe((e) => { if (e.type === 'blocked') blocked.push(e) })
        const r = client.connectGenericSse('')
        expect(r.ok).toBe(false)
        expect((r as any).failure.code).toBe('no-real-sse-endpoint')
        expect(blocked.length).toBeGreaterThan(0)
        expect(client.getState()).not.toBe('event-connected')
        client.close()
    })

    it('getRealtimeClient 按 ai/generic 通道单例', async () => {
        const mod = await importRealtime()
        const a = mod.getRealtimeClient('ai')
        const a2 = mod.getRealtimeClient('ai')
        const g = mod.getRealtimeClient('generic')
        expect(a).toBe(a2)
        expect(g).not.toBe(a)
        mod.releaseRealtimeClient('ai')
        mod.releaseRealtimeClient('generic')
    })

    it('realtimeHealthy：无 failed-bounded 通道为 true', async () => {
        const mod = await importRealtime()
        expect(mod.realtimeHealthy()).toBe(true)
        const c = mod.getRealtimeClient('ai')
        c.close()
        expect(mod.realtimeHealthy()).toBe(true)
        mod.releaseRealtimeClient('ai')
    })
})
