/**
 * H5 混合运行时（仅 App WebView 内启用）。
 *
 * 约束：
 * - 通过受控 Native Bridge 完成一次版本握手 + 白名单上下文获取；
 * - 不读取、不写回、不转发任何长期凭据（access/refresh/csrf token、密码、密钥）；
 * - 仅当 URL 携带受控 `zxHybrid=1`（原生侧注入）且握手成功时启用；普通浏览器 no-op；
 * - 仅登记 3 个库存预警业务端点可经原生网关访问，其他请求 fail-closed 拒绝；
 * - 401 由原生去抖清会话并回原生登录页，H5 不再自行 reLaunch，避免重复跳转。
 */
import { ZxNativeBridge, ZxBridgeError } from '../native-bridge'

export interface ZxHybridContext {
  theme?: string
  priceDecimals?: number
  qtyDecimals?: number
  tenantId?: string
  storeId?: string
  locale?: string
}

export interface ZxHybridRequestOptions {
  url: string
  method?: string
  data?: unknown
}

/** H5 混合运行时错误（message 只含可安全展示的中文文案）。 */
export class ZxHybridApiError extends Error {
  readonly code: string
  constructor(code: string, message: string) {
    super(message)
    this.name = 'ZxHybridApiError'
    this.code = code
  }
}

const HYBRID_MARKER_KEY = 'zx_hybrid_runtime'
const CONTEXT_KEYS = ['theme', 'priceDecimals', 'qtyDecimals', 'tenantId', 'storeId', 'locale'] as const

let bridge: ZxNativeBridge | null = null
let readyPromise: Promise<boolean> | null = null
let hybridActive = false
let hybridContext: ZxHybridContext = {}
let unauthorizedSeen = false

function hasWindow(): boolean {
  return typeof window !== 'undefined' && !!window.location
}

function readMarker(): boolean {
  if (!hasWindow()) return false
  try {
    return window.sessionStorage?.getItem(HYBRID_MARKER_KEY) === '1'
  } catch {
    return false
  }
}

function writeMarker(): void {
  if (!hasWindow()) return
  try {
    window.sessionStorage?.setItem(HYBRID_MARKER_KEY, '1')
  } catch {
    /* 标记写入失败不影响已经建立的 Bridge */
  }
}

/** 仅做「是否请求了混合模式」的判断（不含凭据）。 */
export function isHybridRequested(): boolean {
  if (!hasWindow()) return false
  const search = String(window.location.search || '')
  if (/(?:^|[?&])zxHybrid=1(?:&|$)/.test(search)) return true
  return readMarker()
}

/** 是否已完成混合运行时握手（只有握手成功才为 true）。 */
export function isHybridActive(): boolean {
  return hybridActive
}

export function getHybridContext(): ZxHybridContext {
  return { ...hybridContext }
}

export function hasHybridUnauthorized(): boolean {
  return unauthorizedSeen
}

function sanitizeContext(raw: unknown): ZxHybridContext {
  const src = (raw && typeof raw === 'object' ? raw : {}) as Record<string, unknown>
  const out: ZxHybridContext = {}
  for (const key of CONTEXT_KEYS) {
    const v = src[key]
    if (key === 'priceDecimals' || key === 'qtyDecimals') {
      if (typeof v === 'number' && Number.isFinite(v)) out[key] = v
    } else if (typeof v === 'string') {
      out[key] = v
    }
  }
  // shortTicket 等非白名单字段一律丢弃：它不具备真实业务鉴权能力，不用于 API 访问。
  return out
}

/**
 * 在混合容器内启动时调用：完成一次版本握手 + 白名单上下文获取。
 * 普通浏览器（无 zxHybrid 标记）直接返回 false，不创建任何桥。
 */
export async function ensureHybridRuntime(): Promise<boolean> {
  if (readyPromise) return readyPromise
  readyPromise = (async (): Promise<boolean> => {
    if (!isHybridRequested()) return false
    const candidate = new ZxNativeBridge()
    try {
      await candidate.handshake()
      const ctx = await candidate.call('session', 'getContext', {})
      hybridContext = sanitizeContext(ctx.data)
      candidate.onUnauthorized(() => {
        // 原生已去抖清会话并回原生登录页；H5 只记录状态，不重复跳转。
        unauthorizedSeen = true
      })
      bridge = candidate
      hybridActive = true
      writeMarker()
      return true
    } catch {
      bridge = null
      hybridActive = false
      return false
    }
  })()
  return readyPromise
}

/**
 * 启动期守卫批准（供 App.vue onLaunch 使用）：
 * 只有「混合运行态请求 + 真实 Bridge 握手成功 + 原生会话已登录（getContext 返回租户）」
 * 才返回 true；未请求、握手失败/超时、未登录一律 false（调用方继续走普通 H5 登录守卫，fail-closed）。
 * 不以 URL 参数、UA、localStorage 标记单独作为跳过登录守卫的依据。
 */
export async function ensureHybridLaunchApproved(timeoutMs = 3000): Promise<boolean> {
  if (!isHybridRequested()) return false
  let timer: ReturnType<typeof setTimeout> | undefined
  const timeout = new Promise<boolean>((resolve) => {
    timer = setTimeout(() => resolve(false), timeoutMs)
  })
  const verify = (async (): Promise<boolean> => {
    const ok = await ensureHybridRuntime()
    if (!ok || !hybridActive) return false
    return !!getHybridContext().tenantId
  })()
  try {
    return await Promise.race([verify, timeout])
  } finally {
    if (timer !== undefined) clearTimeout(timer)
  }
}

/** 仅测试用：重置模块级运行时状态。 */
export function resetHybridRuntimeForTests(): void {
  bridge = null
  readyPromise = null
  hybridActive = false
  hybridContext = {}
  unauthorizedSeen = false
}

/** 调用登记的受控 Bridge 方法（非业务 API）。 */
export async function hybridCall(
  service: string,
  method: string,
  args: Record<string, unknown> = {}
): Promise<Record<string, unknown>> {
  if (!hybridActive || !bridge) {
    throw new ZxHybridApiError('UNAVAILABLE', '当前不在混合容器内')
  }
  try {
    const resp = await bridge.call(service, method, args)
    return resp.data ?? {}
  } catch (e) {
    if (e instanceof ZxBridgeError) {
      throw new ZxHybridApiError(e.code, e.message)
    }
    throw new ZxHybridApiError('INTERNAL_ERROR', '操作失败，请稍后重试')
  }
}

interface HybridRoute {
  service: string
  method: string
}

/** 显式登记的受控业务端点（只有这三个；其余一律拒绝）。 */
export const ZX_HYBRID_API_ROUTES: Readonly<Record<string, HybridRoute>> = {
  'GET /admin/stock-warnings': { service: 'stockWarning', method: 'list' },
  'GET /admin/stock-warnings/configs': { service: 'stockWarning', method: 'configs' },
  'POST /admin/stock-warnings/config': { service: 'stockWarning', method: 'saveConfig' },
}

/**
 * 把 H5 请求层（request.ts）在混合模式下接到原生受控网关。
 * 只允许登记的方法/路径；不接受任意 URL、任意 header、任意 HTTP 方法。
 */
export async function hybridRequest<T = unknown>(options: ZxHybridRequestOptions): Promise<T> {
  if (!hybridActive || !bridge) {
    throw new ZxHybridApiError('UNAVAILABLE', '当前不在混合容器内')
  }
  const method = String(options.method || 'GET').toUpperCase()
  const path = String(options.url || '').split('?')[0]
  const route = ZX_HYBRID_API_ROUTES[`${method} ${path}`]
  if (!route) {
    throw new ZxHybridApiError('UNSUPPORTED_ENDPOINT', '当前操作暂不支持')
  }
  const args: Record<string, unknown> = {}
  if (route.method === 'saveConfig') {
    const data = (options.data && typeof options.data === 'object' ? options.data : {}) as Record<string, unknown>
    const configs = Array.isArray(data.configs) ? data.configs : []
    // 原生网关只接受 [{skuId,minQty,maxQty}] 严格形状；storeId 由原生会话注入。
    args.payload = JSON.stringify(configs)
  }
  try {
    const resp = await bridge.call(route.service, route.method, args)
    return (resp.data ?? {}) as T
  } catch (e) {
    if (e instanceof ZxBridgeError) {
      throw new ZxHybridApiError(e.code, e.message)
    }
    throw new ZxHybridApiError('INTERNAL_ERROR', '操作失败，请稍后重试')
  }
}
