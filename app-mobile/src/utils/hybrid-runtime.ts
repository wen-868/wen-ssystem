/**
 * H5 混合运行时（仅 App WebView 内启用）。
 *
 * 约束：
 * - 通过受控 Native Bridge 完成一次版本握手 + 白名单上下文获取；
 * - 不读取、不写回、不转发任何长期凭据（access/refresh/csrf token、密码、密钥）；
 * - 仅当 URL 携带受控 `zxHybrid=1`（原生侧注入）且握手成功时启用；普通浏览器 no-op；
 * - 仅登记 3 个库存预警业务端点 + 6 个财务对账业务端点可经原生网关访问，其他请求 fail-closed 拒绝；
 * - 401 由原生去抖清会话并回原生登录页，H5 不再自行 reLaunch，避免重复跳转。
 * - 混合启动失败（握手失败/审批超时/原生未登录）时展示容器内安全错误态，绝不落回不可用的 H5 登录页。
 */
import { ZxNativeBridge, ZxBridgeError } from '../native-bridge'

export interface ZxHybridContext {
  theme?: string
  priceDecimals?: number
  qtyDecimals?: number
  tenantId?: string
  storeId?: string
  userId?: string
  locale?: string
  /** 原生认证态持有的真实权限码（服务端下发），仅用于 H5 既有权限门显隐；非凭据。 */
  permissions?: string[]
  /** 非敏感展示/角色信息，供 H5 长尾页复用既有账号与角色判断；不含凭据。 */
  realName?: string
  roles?: string[]
}

export interface ZxHybridRequestOptions {
  url: string
  method?: string
  data?: unknown
}

/** H5 混合运行时错误（message 只含可安全展示的中文文案）。 */
export class ZxHybridApiError extends Error {
  readonly code: string
  readonly statusCode?: number
  readonly backendCode?: string
  constructor(code: string, message: string, details?: { statusCode?: number; backendCode?: string }) {
    super(message)
    this.name = 'ZxHybridApiError'
    this.code = code
    this.statusCode = details?.statusCode
    this.backendCode = details?.backendCode
  }
}

const HYBRID_MARKER_KEY = 'zx_hybrid_runtime'
const CONTEXT_KEYS = [
  'theme',
  'priceDecimals',
  'qtyDecimals',
  'tenantId',
  'storeId',
  'userId',
  'locale',
  'permissions',
  'realName',
  'roles',
] as const

let bridge: ZxNativeBridge | null = null
let readyPromise: Promise<boolean> | null = null
let hybridActive = false
let hybridContext: ZxHybridContext = {}
let unauthorizedSeen = false
let navigationInterceptorInstalled = false
const HYBRID_NATIVE_OWNED_PATHS = new Set([
  '/pages/sales/sales-create',
  '/pages/sales/purchase-create',
  '/pages/sales/settlement',
  '/pages/sales/returns',
  '/pages/orders/orders',
  '/pages/orders/order-detail',
  '/pages/products/product-detail',
  '/pages-sub/marketing/member/member-detail',
  '/pages-sub/product/suppliers/detail',
])

/** 是否为由原生 Flutter 页面承接的核心业务路由（仅用于混合模式导航分流）。 */
export function isNativeOwnedHybridRoute(rawUrl: string): boolean {
  if (typeof rawUrl !== 'string') return false
  const raw = rawUrl.trim()
  if (!raw || raw.length > 512 || raw.includes('..') || raw.includes('\\') || raw.includes('//') || raw.includes('#')) {
    return false
  }
  const qAt = raw.indexOf('?')
  const path = qAt >= 0 ? raw.slice(0, qAt) : raw
  if (!HYBRID_NATIVE_OWNED_PATHS.has(path)) return false
  if (path === '/pages/products/product-detail') {
    const query = new URLSearchParams(qAt >= 0 ? raw.slice(qAt + 1) : '')
    return Boolean(query.get('id')?.trim())
  }
  return true
}

function installHybridNavigationInterceptor(): void {
  if (navigationInterceptorInstalled) return
  if (typeof uni === 'undefined' || typeof (uni as any).addInterceptor !== 'function') return
  navigationInterceptorInstalled = true
  for (const method of ['navigateTo', 'redirectTo', 'reLaunch', 'switchTab']) {
    (uni as any).addInterceptor(method, {
      invoke(args: { url?: unknown }): boolean {
        const url = typeof args?.url === 'string' ? args.url.trim() : ''
        if (!isHybridActive() || !isNativeOwnedHybridRoute(url)) return true
        // 原生承接核心页：由桥推入原生页面栈；取消 WebView 内的重复 H5 表单。
        void hybridCall('navigation', 'open', { path: url }).catch(() => {})
        return false
      },
    })
  }
}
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
    } else if (key === 'permissions' || key === 'roles') {
      if (Array.isArray(v)) {
        out[key] = v.filter((x): x is string => typeof x === 'string').slice(0, 512)
      }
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
      const sanitized = sanitizeContext(ctx.data)
      // 原生未登录/会话无有效租户 → 不进入混合 active 态、不写标记（fail-closed）。
      // 只有真实握手成功且 getContext 带回租户，才可作为已登录运行态。
      if (!sanitized.tenantId) {
        bridge = null
        hybridActive = false
        hybridContext = {}
        return false
      }
      hybridContext = sanitized
      candidate.onUnauthorized(() => {
        // 原生已去抖清会话并回原生登录页；H5 只记录状态，不重复跳转。
        unauthorizedSeen = true
      })
      bridge = candidate
      hybridActive = true
      writeMarker()
      installHybridNavigationInterceptor()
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

/** 启动分支裁决：普通浏览器 → 原登录守卫；混合已批准 → 跳过本地守卫；混合未批准 → 安全错误态（绝不跳 H5 登录页）。 */
export type ZxHybridLaunchDecision = 'approved' | 'fallback' | 'safeError'
export function decideHybridLaunch(hybridRequested: boolean, hybridApproved: boolean): ZxHybridLaunchDecision {
  if (!hybridRequested) return 'fallback'
  return hybridApproved ? 'approved' : 'safeError'
}

export const HYBRID_LAUNCH_ERROR_ID = 'zx-hybrid-launch-error'
export const HYBRID_LAUNCH_ERROR_TITLE = '暂时无法打开该页面'
export const HYBRID_LAUNCH_ERROR_MESSAGE = '应用内连接尚未就绪，暂时无法加载数据。请点击“重试”，或返回上一页。'

/**
 * 混合启动失败（握手失败/超时/原生未登录）时的容器内 fail-closed 安全错误态。
 * 不跳转 H5 登录页（其请求会被 fail-closed 拦截而不可用）；只提供「重试」重新加载当前页。
 * 纯 DOM、文案固定，不包含任何会话/错误详情/凭据。
 */
export function presentHybridLaunchError(): boolean {
  if (typeof document === 'undefined' || !document.body) return false
  try {
    const existing = document.getElementById(HYBRID_LAUNCH_ERROR_ID)
    if (existing && existing.parentNode) existing.parentNode.removeChild(existing)
    const overlay = document.createElement('div')
    overlay.id = HYBRID_LAUNCH_ERROR_ID
    overlay.setAttribute('role', 'alert')
    overlay.style.cssText =
      'position:fixed;inset:0;z-index:99999;display:flex;flex-direction:column;align-items:center;justify-content:center;' +
      'padding:32px;box-sizing:border-box;background:var(--zx-surface-page);color:var(--zx-surface-text);text-align:center;'
    const title = document.createElement('div')
    title.textContent = HYBRID_LAUNCH_ERROR_TITLE
    title.style.cssText = 'font-size:18px;font-weight:600;margin-bottom:12px;color:var(--zx-surface-text);'
    const message = document.createElement('div')
    message.textContent = HYBRID_LAUNCH_ERROR_MESSAGE
    message.style.cssText =
      'font-size:14px;line-height:1.6;max-width:280px;margin-bottom:24px;color:var(--zx-surface-text-secondary);'
    const retry = document.createElement('button')
    retry.setAttribute('type', 'button')
    retry.textContent = '重试'
    retry.style.cssText =
      'min-width:120px;height:40px;border:none;border-radius:8px;background:var(--zx-business-primary);color:var(--zx-surface-inverse);font-size:14px;'
    retry.addEventListener('click', () => {
      try {
        window.location.reload()
      } catch {
        /* 重新加载不可用时保持错误态，不伪造恢复 */
      }
    })
    overlay.appendChild(title)
    overlay.appendChild(message)
    overlay.appendChild(retry)
    document.body.appendChild(overlay)
    return true
  } catch {
    return false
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
  navigationInterceptorInstalled = false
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
      throw new ZxHybridApiError(e.code, e.message, {
        statusCode: e.statusCode,
        backendCode: e.backendCode,
      })
    }
    throw new ZxHybridApiError('INTERNAL_ERROR', '操作失败，请稍后重试')
  }
}

export interface HybridRoute {
  service: string
  method: string
}

/**
 * 显式登记的受控业务端点（3 个库存预警 + 6 个财务对账；其余一律拒绝）。
 * H5 请求路径不含 /api 前缀（API_BASE_H5 自带）；`:customerId` / `:supplierId` 只匹配且必须为正整数。
 */
export const ZX_HYBRID_API_ROUTES: Readonly<Record<string, HybridRoute>> = {
  'GET /admin/stock-warnings': { service: 'stockWarning', method: 'list' },
  'GET /admin/stock-warnings/configs': { service: 'stockWarning', method: 'configs' },
  'POST /admin/stock-warnings/config': { service: 'stockWarning', method: 'saveConfig' },
  'GET /admin/reconciliation/customer': { service: 'reconciliation', method: 'customerList' },
  'GET /admin/reconciliation/customer/:customerId': { service: 'reconciliation', method: 'customerDetail' },
  'POST /admin/reconciliation/customer/:customerId/confirm': { service: 'reconciliation', method: 'confirmCustomer' },
  'GET /admin/reconciliation/supplier': { service: 'reconciliation', method: 'supplierList' },
  'GET /admin/reconciliation/supplier/:supplierId': { service: 'reconciliation', method: 'supplierDetail' },
  'POST /admin/reconciliation/supplier/:supplierId/confirm': { service: 'reconciliation', method: 'confirmSupplier' },
}

/** 对账详情/确认的受控 ID 参数名（只从受控路由路径取，不接受 body 里的 ID/租户/门店）。 */
const RECON_ID_ARG: Readonly<Record<string, string>> = {
  customerDetail: 'customerId',
  confirmCustomer: 'customerId',
  supplierDetail: 'supplierId',
  confirmSupplier: 'supplierId',
}
const RECON_DATE_METHODS = new Set(['customerList', 'supplierList', 'customerDetail', 'supplierDetail'])
const HYBRID_HTTP_METHODS = new Set(['GET', 'POST', 'PUT', 'PATCH', 'DELETE'])

function isPositiveIntegerId(raw: unknown): raw is string {
  if (typeof raw !== 'string') return false
  if (!/^[1-9]\d{0,15}$/.test(raw)) return false
  return Number.isSafeInteger(Number(raw)) && Number(raw) > 0
}

function serializeQueryValue(value: unknown): string {
  if (value === undefined || value === null) return ''
  if (Array.isArray(value)) return value.map((item) => String(item)).join(',')
  if (typeof value === 'object') return JSON.stringify(value)
  return String(value)
}

function parseQueryString(raw: string): Record<string, string> {
  const out: Record<string, string> = {}
  if (!raw) return out
  for (const part of raw.split('&')) {
    if (!part) continue
    const eq = part.indexOf('=')
    const rawKey = eq >= 0 ? part.slice(0, eq) : part
    const rawVal = eq >= 0 ? part.slice(eq + 1) : ''
    let key = rawKey
    let value = rawVal
    try {
      key = decodeURIComponent(rawKey.replace(/\+/g, ' '))
      value = decodeURIComponent(rawVal.replace(/\+/g, ' '))
    } catch {
      // 非法编码不做猜测，直接由上层按 INVALID_ARGUMENT 拒绝。
      throw new ZxHybridApiError('INVALID_ARGUMENT', '请求参数无效')
    }
    if (key) out[key] = value
  }
  return out
}

function isJsonBody(value: unknown): boolean {
  if (value === null || typeof value !== 'object') return true
  if (Array.isArray(value)) return true
  const proto = Object.getPrototypeOf(value)
  return proto === Object.prototype || proto === null
}

function normalizeGenericApiPath(raw: string): string | null {
  if (!raw || raw.length > 500) return null
  if (!raw.startsWith('/') || raw.startsWith('//') || raw.startsWith('/api/') || raw === '/api') return null
  if (raw.includes('..') || raw.includes('\\') || raw.includes('#') || /\s/.test(raw)) return null
  if (!/^\/[A-Za-z0-9_\-./:]+$/.test(raw)) return null
  return `/api${raw}`
}

function buildGenericHttpArgs(
  method: string,
  rawUrl: string,
  data: unknown
): { path: string; query?: string; data?: string } {
  if (!HYBRID_HTTP_METHODS.has(method)) {
    throw new ZxHybridApiError('INVALID_ARGUMENT', '不支持的请求方法')
  }
  if (typeof rawUrl !== 'string' || rawUrl.includes('#')) {
    throw new ZxHybridApiError('INVALID_ARGUMENT', '不受支持的请求路径')
  }
  const qAt = rawUrl.indexOf('?')
  const rawPath = qAt >= 0 ? rawUrl.slice(0, qAt) : rawUrl
  const rawQuery = qAt >= 0 ? rawUrl.slice(qAt + 1) : ''
  const path = normalizeGenericApiPath(rawPath)
  if (!path) {
    throw new ZxHybridApiError('INVALID_ARGUMENT', '不受支持的请求路径')
  }
  const query = parseQueryString(rawQuery)
  if (method === 'GET' || method === 'DELETE') {
    if (data !== undefined && data !== null) {
      if (!isJsonBody(data) || typeof data !== 'object' || Array.isArray(data)) {
        throw new ZxHybridApiError('UNSUPPORTED_ENDPOINT', '当前请求参数类型暂不支持')
      }
      for (const [key, value] of Object.entries(data as Record<string, unknown>)) {
        if (value !== undefined && value !== null && value !== '') {
          query[key] = serializeQueryValue(value)
        }
      }
    }
    return {
      path,
      ...(Object.keys(query).length > 0 ? { query: JSON.stringify(query) } : {}),
    }
  }
  if (!isJsonBody(data)) {
    throw new ZxHybridApiError('UNSUPPORTED_ENDPOINT', '当前请求内容类型暂不支持')
  }
  return {
    path,
    ...(Object.keys(query).length > 0 ? { query: JSON.stringify(query) } : {}),
    ...(data !== undefined && data !== null ? { data: JSON.stringify(data) } : {}),
  }
}

/** 方法 + 路径 → 登记路由；未登记一律 null（fail-closed）。 */
function matchHybridRoute(
  method: string,
  path: string
): { route: HybridRoute; params: Record<string, string> } | null {
  const direct = ZX_HYBRID_API_ROUTES[`${method} ${path}`]
  if (direct) return { route: direct, params: {} }
  const pathSegments = path.split('/')
  for (const key of Object.keys(ZX_HYBRID_API_ROUTES)) {
    const sep = key.indexOf(' ')
    if (sep <= 0) continue
    const pattern = key.slice(sep + 1)
    if (key.slice(0, sep) !== method) continue
    const patternSegments = pattern.split('/')
    if (patternSegments.length !== pathSegments.length) continue
    const params: Record<string, string> = {}
    let matched = true
    for (let i = 0; i < patternSegments.length; i += 1) {
      const seg = patternSegments[i]
      if (seg.startsWith(':')) {
        params[seg.slice(1)] = pathSegments[i]
      } else if (seg !== pathSegments[i]) {
        matched = false
        break
      }
    }
    if (matched) return { route: ZX_HYBRID_API_ROUTES[key], params }
  }
  return null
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
  const rawUrl = String(options.url || '')
  const path = rawUrl.split('?')[0]
  const matched = matchHybridRoute(method, path)
  if (!matched) {
    const args = buildGenericHttpArgs(method, rawUrl, options.data)
    try {
      const resp = await bridge.call('http', 'request', {
        method,
        path: args.path,
        ...(args.query ? { query: args.query } : {}),
        ...(args.data ? { data: args.data } : {}),
      })
      const payload = (resp.data ?? {}) as Record<string, unknown>
      return (('data' in payload ? payload.data : payload) ?? null) as T
    } catch (e) {
      if (e instanceof ZxBridgeError) {
        throw new ZxHybridApiError(e.code, e.message, {
          statusCode: e.statusCode,
          backendCode: e.backendCode,
        })
      }
      throw new ZxHybridApiError('INTERNAL_ERROR', '操作失败，请稍后重试')
    }
  }
  const route = matched.route
  const args: Record<string, unknown> = {}
  if (route.method === 'saveConfig') {
    const data = (options.data && typeof options.data === 'object' ? options.data : {}) as Record<string, unknown>
    const configs = Array.isArray(data.configs) ? data.configs : []
    // 原生网关只接受 [{skuId,minQty,maxQty}] 严格形状；storeId 由原生会话注入。
    args.payload = JSON.stringify(configs)
  }
  if (route.service === 'reconciliation') {
    const idArg = RECON_ID_ARG[route.method]
    if (idArg) {
      const rawId = matched.params[idArg]
      if (!isPositiveIntegerId(rawId)) {
        // 非法/零/负/小数/注入串/路径穿越：在发 Bridge 之前拒绝，不发 HTTP。
        throw new ZxHybridApiError('INVALID_ARGUMENT', '请求参数无效')
      }
      args[idArg] = Number(rawId)
    }
    if (RECON_DATE_METHODS.has(route.method)) {
      const data = (options.data && typeof options.data === 'object' && !Array.isArray(options.data)
        ? options.data
        : {}) as Record<string, unknown>
      // 只转发白名单日期参数；tenantId/storeId/header/url/method 等一律丢弃。
      for (const key of ['startDate', 'endDate']) {
        const v = data[key]
        if (v !== undefined && v !== null && v !== '') args[key] = v
      }
    }
  }
  try {
    const resp = await bridge.call(route.service, route.method, args)
    return (resp.data ?? {}) as T
  } catch (e) {
    if (e instanceof ZxBridgeError) {
      throw new ZxHybridApiError(e.code, e.message, {
        statusCode: e.statusCode,
        backendCode: e.backendCode,
      })
    }
    throw new ZxHybridApiError('INTERNAL_ERROR', '操作失败，请稍后重试')
  }
}
