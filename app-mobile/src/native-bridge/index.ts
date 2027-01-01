/**
 * MS-MOB-HYBRID-WEBVIEW-SHELL-01 · H5 侧受控 Native Bridge 客户端（v1）
 *
 * 约束：
 * - 只通过 `zx://native/<service>/<method>` 协议调用白名单方法，不 eval、不反射；
 * - 所有入参经契约 schema 校验；超时可取消；容器不返回假成功；
 * - 401（UNAUTHORIZED）会通知订阅者，并在去抖窗口内去重；
 * - 不向 URL 写 token/密码/密钥（只写业务参数）；
 * - 原生未注入接收器或不在 App WebView 时明确失败，不伪造完成。
 */
import {
  ZX_NATIVE_BRIDGE_VERSION,
  ZX_NATIVE_MIN_H5_VERSION,
  findNativeMethod,
  nativeBridgeUri,
} from './contract'

export interface ZxBridgeResponse {
  ok: boolean
  code: string
  message: string
  requestId: string
  version: number
  data?: Record<string, unknown>
}

export interface ZxNativeTransport {
  send(url: string): void
}

export interface ZxNativeReceiverWindow {
  ZX_NATIVE_BRIDGE?: {
    receiveMessage: (channel: string, payload: string) => void
  }
}

export interface ZxNativeBridgeOptions {
  transport?: ZxNativeTransport
  timeoutMs?: number
  targetWindow?: ZxNativeReceiverWindow | null
  now?: () => number
  unauthorizedDebounceMs?: number
}

export class ZxBridgeError extends Error {
  readonly code: string
  readonly statusCode?: number
  readonly backendCode?: string
  constructor(
    code: string,
    message: string,
    details?: { statusCode?: number; backendCode?: string }
  ) {
    super(message)
    this.name = 'ZxBridgeError'
    this.code = code
    this.statusCode = details?.statusCode
    this.backendCode = details?.backendCode
  }
}

interface Pending {
  resolve: (r: ZxBridgeResponse) => void
  reject: (e: Error) => void
  timer: ReturnType<typeof setTimeout>
}

export class ZxNativeBridge {
  private readonly transport: ZxNativeTransport
  private readonly timeoutMs: number
  private readonly now: () => number
  private readonly unauthorizedDebounceMs: number
  private readonly pending = new Map<string, Pending>()
  private readonly unauthorizedHandlers = new Set<() => void>()
  private handshaked = false
  private nativeVersion = 0
  private seq = 0
  private lastUnauthorizedAt: number | null = null

  constructor(options: ZxNativeBridgeOptions = {}) {
    this.timeoutMs = options.timeoutMs ?? 10000
    this.now = options.now ?? (() => Date.now())
    this.unauthorizedDebounceMs = options.unauthorizedDebounceMs ?? 1500
    this.transport =
      options.transport ??
      {
        send: (url: string) => {
          if (typeof window !== 'undefined' && window.location) {
            window.location.href = url
            return
          }
          throw new ZxBridgeError('UNAVAILABLE', '当前环境不支持原生桥')
        },
      }
    const target = options.targetWindow ?? (typeof window !== 'undefined' ? (window as unknown as ZxNativeReceiverWindow) : null)
    if (target) {
      target.ZX_NATIVE_BRIDGE = {
        receiveMessage: (channel: string, payload: string) => this.receiveMessage(channel, payload),
      }
    }
  }

  get isHandshaked(): boolean {
    return this.handshaked
  }

  get negotiatedNativeVersion(): number {
    return this.nativeVersion
  }

  onUnauthorized(handler: () => void): () => void {
    this.unauthorizedHandlers.add(handler)
    return () => {
      this.unauthorizedHandlers.delete(handler)
    }
  }

  /** 原生注入的受控接收器回调：只处理结构化 JSON 响应。 */
  receiveMessage(channel: string, payload: string): void {
    if (channel !== 'ZX_NATIVE_BRIDGE') return
    let resp: ZxBridgeResponse
    try {
      const parsed = JSON.parse(payload) as ZxBridgeResponse
      if (!parsed || typeof parsed.requestId !== 'string') return
      resp = parsed
    } catch {
      return
    }
    const p = this.pending.get(resp.requestId)
    if (!p) return
    clearTimeout(p.timer)
    this.pending.delete(resp.requestId)
    if (resp.code === 'UNAUTHORIZED') this.notifyUnauthorized()
    p.resolve(resp)
  }

  private notifyUnauthorized(): void {
    const now = this.now()
    const last = this.lastUnauthorizedAt
    if (last !== null && now - last < this.unauthorizedDebounceMs) return
    this.lastUnauthorizedAt = now
    for (const h of this.unauthorizedHandlers) {
      try {
        h()
      } catch {
        /* 订阅者异常不影响响应投递 */
      }
    }
  }

  /** 取消一次未完成的调用。 */
  cancel(requestId: string): boolean {
    const p = this.pending.get(requestId)
    if (!p) return false
    clearTimeout(p.timer)
    this.pending.delete(requestId)
    p.reject(new ZxBridgeError('CANCELLED', '调用已取消'))
    return true
  }

  /** 先完成版本/能力握手，再允许业务方法调用。 */
  async handshake(): Promise<Record<string, unknown>> {
    const resp = await this.rawCall('bridge', 'handshake', { h5Version: ZX_NATIVE_MIN_H5_VERSION })
    if (!resp.ok) throw new ZxBridgeError(resp.code, resp.message)
    const data = resp.data ?? {}
    const nativeVersion = Number(data.nativeVersion ?? 0)
    const minH5Version = Number(data.minH5Version ?? 0)
    if (nativeVersion < ZX_NATIVE_BRIDGE_VERSION) {
      throw new ZxBridgeError('VERSION_MISMATCH', '原生版本过低，请升级 App')
    }
    if (minH5Version > ZX_NATIVE_MIN_H5_VERSION) {
      throw new ZxBridgeError('VERSION_MISMATCH', 'H5 版本与新版本不匹配')
    }
    this.handshaked = true
    this.nativeVersion = nativeVersion
    return data
  }

  /** 调用白名单 Bridge 方法；调用前必须 handshake。 */
  async call(
    service: string,
    method: string,
    args: Record<string, unknown> = {}
  ): Promise<ZxBridgeResponse> {
    const resp = await this.rawCall(service, method, args)
    if (!resp.ok) {
      const data = (resp.data && typeof resp.data === 'object' ? resp.data : {}) as Record<string, unknown>
      const rawStatus = Number(data.status)
      throw new ZxBridgeError(resp.code, resp.message, {
        statusCode: Number.isFinite(rawStatus) && rawStatus > 0 ? rawStatus : undefined,
        backendCode: typeof data.backendCode === 'string' ? data.backendCode : undefined,
      })
    }
    return resp
  }

  private async rawCall(
    service: string,
    method: string,
    args: Record<string, unknown>
  ): Promise<ZxBridgeResponse> {
    const meta = findNativeMethod(service, method)
    if (!meta) throw new ZxBridgeError('UNKNOWN_METHOD', '未登记的 Bridge 方法')
    if (meta.version !== ZX_NATIVE_BRIDGE_VERSION) {
      throw new ZxBridgeError('VERSION_MISMATCH', 'Bridge 方法版本不匹配')
    }
    const isHandshake = service === 'bridge' && method === 'handshake'
    if (!this.handshaked && !isHandshake) {
      throw new ZxBridgeError('NOT_HANDSHAKED', '尚未完成能力握手')
    }
    const allowed = new Set([...meta.requiredArgs, ...meta.optionalArgs])
    for (const key of Object.keys(args)) {
      if (!allowed.has(key)) throw new ZxBridgeError('INVALID_ARGUMENT', `不受支持的入参字段：${key}`)
    }
    for (const key of meta.requiredArgs) {
      const v = args[key]
      if (v === undefined || v === null || String(v).trim() === '') {
        throw new ZxBridgeError('INVALID_ARGUMENT', `缺少必填参数：${key}`)
      }
    }
    for (const [key, v] of Object.entries(args)) {
      if (v !== null && typeof v === 'object') {
        throw new ZxBridgeError('INVALID_ARGUMENT', `参数类型不符：${key}`)
      }
      const maxChars =
        service === 'http' && method === 'request'
          ? key === 'data'
            ? 200000
            : key === 'query'
              ? 8192
              : key === 'path'
                ? 512
                : 4096
          : service === 'cache' && method === 'put' && key === 'value'
            ? 700000
            : 4096
      if (String(v).length > maxChars) {
        throw new ZxBridgeError('INVALID_ARGUMENT', `参数过长：${key}`)
      }
    }
    const requestId = `h5-${++this.seq}-${this.now()}`
    const query = [
      `requestId=${encodeURIComponent(requestId)}`,
      ...Object.entries(args).map(([k, v]) => `${encodeURIComponent(k)}=${encodeURIComponent(String(v))}`),
    ].join('&')
    const url = `${nativeBridgeUri(service, method)}?${query}`
    return await new Promise<ZxBridgeResponse>((resolve, reject) => {
      const timer = setTimeout(() => {
        if (this.pending.delete(requestId)) {
          reject(new ZxBridgeError('TIMEOUT', 'Bridge 调用超时'))
        }
      }, service === 'http' && method === 'request' ? Math.max(this.timeoutMs, 35000) : this.timeoutMs)
      this.pending.set(requestId, { resolve, reject, timer })
      try {
        this.transport.send(url)
      } catch (e) {
        const p = this.pending.get(requestId)
        if (p) {
          clearTimeout(p.timer)
          this.pending.delete(requestId)
        }
        reject(e instanceof Error ? e : new ZxBridgeError('UNAVAILABLE', '当前环境不支持原生桥'))
      }
    })
  }
}
