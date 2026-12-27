/**
 * MS-MOB-HYBRID-WEBVIEW-SHELL-01 · H5 侧受控 Native Bridge 契约（版本 v1）
 *
 * 协议：`zx://native/<service>/<method>`
 * H5 只能通过本契约声明的白名单方法调用原生能力，不直接依赖 Android。
 * 服务端/原生侧分派规则以 `app-native/lib/src/hybrid/bridge_protocol.dart` 为准。
 */

export const ZX_NATIVE_BRIDGE_VERSION = 1
export const ZX_NATIVE_MIN_H5_VERSION = 1

export interface ZxNativeMethodMeta {
  service: string
  method: string
  version: number
  requiredArgs: string[]
  optionalArgs: string[]
}

export const ZX_NATIVE_METHODS: ReadonlyArray<ZxNativeMethodMeta> = [
  { service: 'bridge', method: 'handshake', version: 1, requiredArgs: [], optionalArgs: ['h5Version'] },
  { service: 'session', method: 'getContext', version: 1, requiredArgs: [], optionalArgs: ['tenantId', 'storeId'] },
  { service: 'session', method: 'refreshTicket', version: 1, requiredArgs: [], optionalArgs: ['tenantId', 'storeId'] },
  { service: 'phone', method: 'dial', version: 1, requiredArgs: ['phoneNumber'], optionalArgs: [] },
  { service: 'scanner', method: 'scan', version: 1, requiredArgs: [], optionalArgs: ['hint'] },
  { service: 'printer', method: 'print', version: 1, requiredArgs: ['docNo'], optionalArgs: [] },
  { service: 'share', method: 'share', version: 1, requiredArgs: ['title'], optionalArgs: [] },
  { service: 'filePicker', method: 'pick', version: 1, requiredArgs: [], optionalArgs: ['accept'] },
  { service: 'filePicker', method: 'download', version: 1, requiredArgs: ['url'], optionalArgs: [] },
  { service: 'camera', method: 'capture', version: 1, requiredArgs: [], optionalArgs: ['format'] },
  { service: 'push', method: 'register', version: 1, requiredArgs: [], optionalArgs: [] },
  { service: 'storage', method: 'secureGet', version: 1, requiredArgs: ['key'], optionalArgs: [] },
  { service: 'storage', method: 'securePut', version: 1, requiredArgs: ['key', 'value'], optionalArgs: [] },
  { service: 'cache', method: 'get', version: 1, requiredArgs: ['key'], optionalArgs: [] },
  { service: 'cache', method: 'put', version: 1, requiredArgs: ['key', 'value'], optionalArgs: [] },
  // 库存预警受控业务方法：语义化操作，由原生网关注入真实会话后调用固定后端端点；不接受任意 URL/header。
  { service: 'stockWarning', method: 'list', version: 1, requiredArgs: [], optionalArgs: [] },
  { service: 'stockWarning', method: 'configs', version: 1, requiredArgs: [], optionalArgs: [] },
  { service: 'stockWarning', method: 'saveConfig', version: 1, requiredArgs: ['payload'], optionalArgs: [] },
  // 财务对账受控业务方法（6 个语义化操作）：不接受任意 URL/方法/header/tenant/store。
  { service: 'reconciliation', method: 'customerList', version: 1, requiredArgs: [], optionalArgs: ['startDate', 'endDate'] },
  { service: 'reconciliation', method: 'customerDetail', version: 1, requiredArgs: ['customerId'], optionalArgs: ['startDate', 'endDate'] },
  { service: 'reconciliation', method: 'confirmCustomer', version: 1, requiredArgs: ['customerId'], optionalArgs: [] },
  { service: 'reconciliation', method: 'supplierList', version: 1, requiredArgs: [], optionalArgs: ['startDate', 'endDate'] },
  { service: 'reconciliation', method: 'supplierDetail', version: 1, requiredArgs: ['supplierId'], optionalArgs: ['startDate', 'endDate'] },
  { service: 'reconciliation', method: 'confirmSupplier', version: 1, requiredArgs: ['supplierId'], optionalArgs: [] },
  // H5 页头返回：与原生返回同语义（WebView 历史优先；无历史关闭容器回原生「我的」）。
  { service: 'navigation', method: 'back', version: 1, requiredArgs: [], optionalArgs: [] },
  // H5 长尾页进入原生承接的核心业务页；仅限原生静态白名单路径，不接受任意 URL。
  { service: 'navigation', method: 'open', version: 1, requiredArgs: ['path'], optionalArgs: [] },
  // 通用受控 HTTP 转发：只允许同源 /api/ 路径和方法白名单；Authorization/租户/CSRF 由原生注入。
  { service: 'http', method: 'request', version: 1, requiredArgs: ['method', 'path'], optionalArgs: ['query', 'data'] },
]

export function findNativeMethod(service: string, method: string): ZxNativeMethodMeta | undefined {
  for (const m of ZX_NATIVE_METHODS) {
    if (m.service === service && m.method === method) return m
  }
  return undefined
}

export function nativeBridgeUri(service: string, method: string): string {
  return `zx://native/${service}/${method}`
}
