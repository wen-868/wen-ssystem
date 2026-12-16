/**
 * 原生底座 · 实时连接统一入口（MS-MOB-NATIVE-FOUNDATION-01）
 *
 * 职责：
 *  - 统一 AI SSE、后端变化刷新与断线恢复入口；
 *  - 实时连接失败不得阻断人工页面（失败态 isolated，页面自行降级）；
 *  - 断线恢复：指数退避重连，次数达上限后进入 failed-bounded，停止自动重连；
 *  - 不 mock 登录、不注入 token，所有写请求走统一请求层；
 *  - 页面卸载必须显式断开，避免后台连接残留。
 *
 * 设计：
 *  - `RealtimeClient`：单例，内部维护 EventSource/SSE 连接、重连计时器、订阅者回调集；
 *  - 状态机：connecting → connected → reconnecting → failed-bounded / closed；
 *  - 页面只订阅回调，连接/断开由底座统一调度，页面崩溃或卸载不影响连接生命周期；
 *  - 所有错误只向订阅者推送，不抛向页面主线程，保证人工页面不被阻断。
 */
import { nativeFail, nativeOk, type NativeResult } from './contracts'

/** 实时连接状态 */
export type RealtimeStatus =
    | 'connecting'
    | 'connected'
    | 'reconnecting'
    | 'failed-bounded'
    | 'closed'

/** 连接事件载荷 */
export interface RealtimeEvent {
    type: 'message' | 'reconnected' | 'disconnected' | 'failed' | 'error'
    payload?: unknown
    /** 后端下发的 traceId，供页面关联日志 */
    traceId?: string
}

/** 订阅者回调 */
export type RealtimeListener = (event: RealtimeEvent) => void

/** SSE 消息信封（与后端 `src/shared/sse.ts` / AI SSE 信令同源，仅消费） */
export interface SseEnvelope {
    event?: string
    data?: unknown
    traceId?: string
}

interface RealtimeClientOptions {
    /** SSE 端点（由调用方/页面按业务传入，如 `/api/ai/stream` 或 `/api/admin/events`） */
    sseUrl: string
    /** 最大自动重连次数，达上限进入 failed-bounded */
    maxReconnects?: number
    /** 首次重连延迟（毫秒），之后指数退避 */
    baseReconnectMs?: number
}

const DEFAULT_MAX_RECONNECTS = 8
const DEFAULT_BASE_RECONNECT_MS = 1000

/** 单例连接客户端（页面按实例区分 AI 通道与后端刷新通道） */
export class RealtimeClient {
    private status: RealtimeStatus = 'closed'
    private es: EventSource | null = null
    private reconnectTimer: any = null
    private reconnects = 0
    private listeners = new Set<RealtimeListener>()
    private readonly options: Required<RealtimeClientOptions>

    constructor(options: RealtimeClientOptions) {
        this.options = {
            sseUrl: options.sseUrl,
            maxReconnects: options.maxReconnects ?? DEFAULT_MAX_RECONNECTS,
            baseReconnectMs: options.baseReconnectMs ?? DEFAULT_BASE_RECONNECT_MS
        }
    }

    /** 当前连接状态（页面据此展示连接/断线/重连中提示，不阻断操作） */
    getState(): RealtimeStatus {
        return this.status
    }

    /** 是否已订阅者（页面卸载后应调用 destroy） */
    hasListeners(): boolean {
        return this.listeners.size > 0
    }

    /** 订阅连接事件；页面卸载时必须返回的 unsubscribe 被调用 */
    subscribe(listener: RealtimeListener): () => void {
        this.listeners.add(listener)
        // 立即推送当前状态，便于页面同步展示
        if (this.status !== 'closed') {
            listener({ type: this.status === 'connected' ? 'message' : 'disconnected', payload: { status: this.status } })
        }
        return () => {
            this.listeners.delete(listener)
            if (this.listeners.size === 0 && this.status !== 'closed') {
                this.close()
            }
        }
    }

    /** 发起/恢复连接；已连接时幂等返回 */
    connect(): NativeResult<void> {
        if (this.status === 'connected' || this.status === 'connecting') {
            return nativeOk(undefined)
        }
        if (this.status === 'failed-bounded') {
            return nativeFail({
                kind: 'unavailable',
                message: '实时连接已达最大重连次数，请在页面上手动点击“重连”',
                retryable: true,
                code: 'failed-bounded'
            })
        }
        this.status = 'connecting'
        this.reconnects = 0
        this.openSse()
        return nativeOk(undefined)
    }

    /** 显式关闭（页面卸载/用户退出时调用） */
    close(): void {
        this.status = 'closed'
        this.reconnects = 0
        if (this.reconnectTimer) {
            clearTimeout(this.reconnectTimer)
            this.reconnectTimer = null
        }
        if (this.es) {
            this.es.close()
            this.es = null
        }
        this.notify({ type: 'disconnected', payload: { status: 'closed' } })
    }

    private openSse(): void {
        if (typeof EventSource === 'undefined') {
            this.handleFailure('环境不支持 EventSource')
            return
        }
        try {
            this.es = new EventSource(this.options.sseUrl)
        } catch (err) {
            this.handleFailure(describeError(err))
            return
        }

        this.es.onopen = () => {
            this.status = 'connected'
            this.reconnects = 0
            if (this.reconnectTimer) { clearTimeout(this.reconnectTimer); this.reconnectTimer = null }
            this.notify({ type: 'message', payload: { status: 'connected' } })
        }

        this.es.onmessage = (evt: MessageEvent) => {
            let parsed: SseEnvelope | null = null
            try {
                parsed = JSON.parse(evt.data) as SseEnvelope
            } catch {
                parsed = { data: evt.data }
            }
            this.notify({ type: 'message', payload: parsed, traceId: parsed?.traceId })
        }

        this.es.onerror = (evt: Event) => {
            // EventSource onerror 既会在连接建立失败时触发，也会在断线后触发；
            // 先关闭当前连接，再按退避策略重连。
            this.es?.close()
            this.es = null
            this.handleFailure('SSE 连接错误')
        }
    }

    private handleFailure(reason: string): void {
        if (this.status === 'closed') return
        this.status = 'reconnecting'
        this.notify({ type: 'error', payload: { reason } })

        if (this.reconnects >= this.options.maxReconnects) {
            this.status = 'failed-bounded'
            this.notify({ type: 'failed', payload: { reason, maxReconnects: this.options.maxReconnects } })
            return
        }
        this.reconnects += 1
        const delayMs = Math.min(this.options.baseReconnectMs * 2 ** (this.reconnects - 1), 30000)
        this.reconnectTimer = setTimeout(() => {
            if (this.status === 'closed') return
            this.openSse()
        }, delayMs)
    }

    private notify(event: RealtimeEvent): void {
        // 订阅者抛异常不得打断其他订阅者或连接本身
        for (const listener of [...this.listeners]) {
            try { listener(event) } catch { /* 忽略订阅者侧异常，连接本身保持可用 */ }
        }
    }
}

function describeError(err: unknown): string {
    if (err instanceof Error && err.message) return err.message
    if (err && typeof err === 'object') {
        const msg = (err as Record<string, unknown>).message ?? (err as Record<string, unknown>).errMsg
        if (typeof msg === 'string' && msg.trim()) return msg.trim()
    }
    return '未知错误'
}

/** 已创建的客户端实例（按 sseUrl 复用，避免页面重复打开同一通道） */
const instances = new Map<string, RealtimeClient>()

/** 获取或创建指定 SSE 端点的实时连接客户端（单例） */
export function getRealtimeClient(options: RealtimeClientOptions): RealtimeClient {
    let client = instances.get(options.sseUrl)
    if (!client) {
        client = new RealtimeClient(options)
        instances.set(options.sseUrl, client)
    }
    return client
}

/** 关闭并移除指定端点的客户端（页面卸载/用户退出时调用） */
export function releaseRealtimeClient(sseUrl: string): void {
    const client = instances.get(sseUrl)
    if (client) {
        client.close()
        instances.delete(sseUrl)
    }
}

/** 当前所有通道是否均处于非失败态（供设备诊断/页面顶部状态条读取） */
export function realtimeHealthy(): boolean {
    for (const client of instances.values()) {
        if (client.getState() === 'failed-bounded') return false
    }
    return true
}
