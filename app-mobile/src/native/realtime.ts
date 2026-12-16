/**
 * 原生底座 · 实时连接统一入口（MS-MOB-NATIVE-FOUNDATION-01 · R3 返工）
 *
 * R3 返工口径（凌舟门2驳回项）：
 *  - 必须真正统一既有 AI SSE：`api/modules/ai.ts:streamChat` 是 POST + buildSseHeaders
 *    （鉴权/租户/CSRF），源码明确「POST 请求无法使用 EventSource」；
 *  - 禁止用无鉴权 `new EventSource(url)` 冒充 POST AI SSE；
 *  - AI 流式通道：本模块真实包装 streamChat，透传 message/conversationId，
 *    把 onText/onToolStart/onToolResult/onDone/onError 转成统一订阅者事件，
 *    并持有 AbortController / registerCancel 支持真实取消与断线恢复；
 *  - 通用事件通道：仅当调用方提供真实 GET SSE 端点且显式启用时才用 EventSource，
 *    无真实端点时 connect() 返回 unavailable 并记 BLOCKED，不假装已统一；
 *  - 任何失败只通知订阅者，不阻断人工页面。
 */
import { nativeFail, nativeOk, type NativeResult } from './contracts'
import {
    streamChat,
    type AiChatParams,
    type AiChatHandlers,
    type AiChatControls
} from '@/api/modules/ai'

/** 实时连接状态 */
export type RealtimeStatus =
    | 'idle'
    | 'ai-streaming'
    | 'event-connected'
    | 'reconnecting'
    | 'failed-bounded'
    | 'closed'

/** 统一事件（页面只消费此形态，不感知 ai.ts / EventSource 差异） */
export interface RealtimeEvent {
    type: 'text' | 'tool-start' | 'tool-result' | 'done' | 'error' | 'state' | 'blocked'
    payload?: unknown
}

export type RealtimeListener = (event: RealtimeEvent) => void

/** AI 流式订阅参数（复用 ai.ts 真实契约） */
export interface AiStreamRequest {
    params: AiChatParams
    /** 外部取消信号（H5 fetch AbortSignal） */
    signal?: AbortSignal
    /** 非 H5 的取消注册入口 */
    registerCancel?: (cancel: (() => void) | null) => void
}

/**
 * AI 流式 + 通用事件统一客户端。
 * 构造不再传 sseUrl —— AI 通道天然走 ai.ts 的 POST 端点；通用 GET SSE 只在
 * `enableGenericSse(url)` 显式提供真实端点时才建立，缺省记 BLOCKED。
 */
export class RealtimeClient {
    private status: RealtimeStatus = 'idle'
    private listeners = new Set<RealtimeListener>()
    private controllers = new Set<AbortController>()
    private cancels = new Set<() => void>()
    private genericSseUrl: string | null = null
    private es: EventSource | null = null
    private reconnects = 0
    private maxReconnects = 8
    private baseReconnectMs = 1000
    private reconnectTimer: any = null

    getState(): RealtimeStatus {
        return this.status
    }

    hasListeners(): boolean {
        return this.listeners.size > 0
    }

    subscribe(listener: RealtimeListener): () => void {
        this.listeners.add(listener)
        return () => {
            this.listeners.delete(listener)
            if (this.listeners.size === 0) this.close()
        }
    }

    private notify(event: RealtimeEvent): void {
        for (const listener of [...this.listeners]) {
            try { listener(event) } catch { /* 订阅者异常隔离，不阻断其他订阅者与连接 */ }
        }
    }

    private setState(next: RealtimeStatus): void {
        this.status = next
        this.notify({ type: 'state', payload: { status: next } })
    }

    /**
     * AI 流式对话（真实包装 ai.ts:streamChat）。
     * - 不把失败抛给页面：错误经 notify(error) 推送后 resolve(false)；
     * - signal/registerCancel 透传，支持真实取消；
     * - 同一客户端可并发多路流，各自持有取消入口。
     */
    async streamAiChat(req: AiStreamRequest): Promise<NativeResult<{ completed: boolean }>> {
        const controller = typeof AbortController !== 'undefined' ? new AbortController() : null
        if (controller) this.controllers.add(controller)
        // 合并外部 signal：外部 abort 时同步中止本客户端 controller
        if (req.signal && controller) {
            if (req.signal.aborted) controller.abort()
            else req.signal.addEventListener('abort', () => controller.abort(), { once: true })
        }

        const handlers: AiChatHandlers = {
            onText: (content) => this.notify({ type: 'text', payload: content }),
            onToolStart: (tool) => this.notify({ type: 'tool-start', payload: tool }),
            onToolResult: (event) => this.notify({ type: 'tool-result', payload: event }),
            onDone: (conversationId) => this.notify({ type: 'done', payload: { conversationId } }),
            onError: (message) => this.notify({ type: 'error', payload: { message } })
        }
        const controls: AiChatControls = {
            signal: controller?.signal,
            registerCancel: (cancel) => {
                if (cancel) this.cancels.add(cancel)
                req.registerCancel?.(cancel)
            }
        }

        this.setState('ai-streaming')
        try {
            await streamChat(req.params, handlers, controls)
            return nativeOk({ completed: true })
        } catch (err) {
            const message = err instanceof Error ? err.message : 'AI 流式连接失败'
            this.notify({ type: 'error', payload: { message } })
            return nativeFail({ kind: 'unavailable', message, retryable: true, code: 'ai-stream-failed' })
        } finally {
            if (controller) this.controllers.delete(controller)
            if (this.status === 'ai-streaming') this.setState('idle')
        }
    }

    /** 真实取消所有进行中的 AI 流（H5 AbortController + 非 H5 registerCancel 双通道） */
    cancelAiStream(): void {
        for (const c of this.controllers) { try { c.abort() } catch { /* 忽略 */ } }
        this.controllers.clear()
        for (const c of this.cancels) { try { c() } catch { /* 忽略 */ } }
        this.cancels.clear()
        if (this.status === 'ai-streaming') this.setState('idle')
    }

    /**
     * 通用 GET SSE 通道：仅在存在真实端点时启用。
     * 无端点时返回 unavailable 并推送 blocked 事件 —— 不冒充已统一 AI SSE。
     */
    connectGenericSse(sseUrl: string): NativeResult<void> {
        if (!sseUrl) {
            this.notify({ type: 'blocked', payload: { reason: '无真实 GET SSE 端点；AI 流式请用 streamAiChat（POST+鉴权）' } })
            return nativeFail({
                kind: 'unavailable',
                message: '通用事件通道无真实 GET SSE 端点（BLOCKED）；AI 流式请用 streamAiChat',
                retryable: false,
                code: 'no-real-sse-endpoint'
            })
        }
        this.genericSseUrl = sseUrl
        this.reconnects = 0
        this.openSse()
        return nativeOk(undefined)
    }

    private openSse(): void {
        if (typeof EventSource === 'undefined' || !this.genericSseUrl) {
            this.notify({ type: 'blocked', payload: { reason: 'EventSource 不可用或无端点' } })
            return
        }
        try {
            this.es = new EventSource(this.genericSseUrl)
        } catch {
            this.handleFailure('通用 SSE 连接创建失败')
            return
        }
        this.es.onopen = () => {
            this.reconnects = 0
            if (this.reconnectTimer) { clearTimeout(this.reconnectTimer); this.reconnectTimer = null }
            this.setState('event-connected')
        }
        this.es.onmessage = (evt: MessageEvent) => {
            let payload: unknown = evt.data
            try { payload = JSON.parse(evt.data) } catch { /* 保留原始文本 */ }
            this.notify({ type: 'text', payload })
        }
        this.es.onerror = () => {
            this.es?.close()
            this.es = null
            this.handleFailure('通用 SSE 连接错误')
        }
    }

    private handleFailure(reason: string): void {
        if (this.status === 'closed') return
        this.notify({ type: 'error', payload: { reason } })
        this.setState('reconnecting')
        if (this.reconnects >= this.maxReconnects) {
            this.setState('failed-bounded')
            return
        }
        this.reconnects += 1
        const delay = Math.min(this.baseReconnectMs * 2 ** (this.reconnects - 1), 30000)
        this.reconnectTimer = setTimeout(() => {
            if (this.status !== 'closed') this.openSse()
        }, delay)
    }

    /** 显式关闭（页面卸载/退出） */
    close(): void {
        this.cancelAiStream()
        this.status = 'closed'
        this.reconnects = 0
        if (this.reconnectTimer) { clearTimeout(this.reconnectTimer); this.reconnectTimer = null }
        if (this.es) { this.es.close(); this.es = null }
        this.genericSseUrl = null
    }
}

/** 按标识复用客户端（AI 通道与通用通道各一个实例，不按 url 混淆） */
const clients = new Map<string, RealtimeClient>()

export function getRealtimeClient(channel: 'ai' | 'generic' = 'ai'): RealtimeClient {
    let client = clients.get(channel)
    if (!client) { client = new RealtimeClient(); clients.set(channel, client) }
    return client
}

export function releaseRealtimeClient(channel: 'ai' | 'generic'): void {
    const client = clients.get(channel)
    if (client) { client.close(); clients.delete(channel) }
}

/** 无通道处于 failed-bounded 即视为健康（失败只通知，不阻断页面） */
export function realtimeHealthy(): boolean {
    for (const client of clients.values()) {
        if (client.getState() === 'failed-bounded') return false
    }
    return true
}
