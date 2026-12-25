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
