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
// R1（门2复审）：启动审批超时即终态失败——置位后，任何迟到的握手/上下文完成都不得
// 再激活运行时、写混合标记或覆盖当前 bridge（避免登录守卫已回退后又变成混合态）。
// 审批超时是权威终态：Bridge 调用即使因自身 10s 超时更晚返回/成功，其结果也被丢弃，
// 不得激活运行时、写标记或覆盖 bridge；之后 ensureHybridRuntime 直接返回 false。
let launchAborted = false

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
  // 审批已超时 → 终态失败：不再启动新握手，也不返回可能迟到的旧成功。
  if (launchAborted) return false
  if (readyPromise) return readyPromise
  readyPromise = (async (): Promise<boolean> => {
    if (!isHybridRequested()) return false
    const candidate = new ZxNativeBridge()
    try {
      await candidate.handshake()
      const ctx = await candidate.call('session', 'getContext', {})
      // 迟到完成（审批已超时）→ 不激活、不写标记、不设置 bridge/上下文。
      if (launchAborted) return false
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
  if (launchAborted) return false
  let timer: ReturnType<typeof setTimeout> | undefined
  const timeout = new Promise<boolean>((resolve) => {
    timer = setTimeout(() => {
      // R1：超时成为终态失败（不是只让本次返回 false）。迟到的握手/上下文完成会被
      // ensureHybridRuntime 的 launchAborted 守卫丢弃，不得激活/写标记/覆盖 bridge。
      launchAborted = true
      resolve(false)
    }, timeoutMs)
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
  launchAborted = false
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

/** H5 Bridge 对单个参数的硬上限（字符数，ZxNativeBridge.rawCall 的 4096 校验）。 */
export const ZX_HYBRID_BRIDGE_ARG_MAX_CHARS = 4096
/** 单次 saveConfig payload 的安全上限（保留余量，严格小于 H5 Bridge 4096 硬限）。 */
export const ZX_HYBRID_CONFIG_CHUNK_MAX_CHARS = 3500
/** 单次 saveConfig 分片最多条数（原生网关上限 200 条；分片后每片 ≤50 条）。 */
export const ZX_HYBRID_CONFIG_CHUNK_MAX_ITEMS = 50

/**
 * R2（门2复审）：批量阈值配置安全分片。
 * 保证每片 JSON.stringify 长度 ≤ maxChars（< 4096 Bridge 硬限）且条数 ≤ maxItems；
 * 禁止把整批 120+ 条一次塞进 zx:// URL 导致 H5 Bridge 客户端直接拒绝。
 */
export function chunkStockWarningConfigs<
  T extends { skuId: number; minQty: number; maxQty: number },
>(
  configs: T[],
  maxChars: number = ZX_HYBRID_CONFIG_CHUNK_MAX_CHARS,
  maxItems: number = ZX_HYBRID_CONFIG_CHUNK_MAX_ITEMS
): T[][] {
  if (maxChars >= ZX_HYBRID_BRIDGE_ARG_MAX_CHARS) {
    throw new ZxHybridApiError('INVALID_ARGUMENT', '分片上限必须小于 Bridge 参数字符上限')
  }
  const chunks: T[][] = []
  let current: T[] = []
  for (const config of configs) {
    const next = [...current, config]
    if (current.length > 0 && (next.length > maxItems || JSON.stringify(next).length > maxChars)) {
      chunks.push(current)
      current = [config]
    } else {
      current = next
    }
    if (current.length === 1 && JSON.stringify(current).length > maxChars) {
      throw new ZxHybridApiError('INVALID_ARGUMENT', '单条阈值配置过大，无法保存')
    }
  }
  if (current.length > 0) chunks.push(current)
  return chunks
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
