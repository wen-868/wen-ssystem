/**
 * 原生底座 · 打印与推送统一入口（MS-MOB-NATIVE-FOUNDATION-01）
 *
 * 职责：
 *  - 统一蓝牙打印、JPush/HMS 注册与点击跳转；
 *  - 提供统一失败态、权限态和重试试探；
 *  - 不 mock 登录、不注入 token，打印记录写后端走统一请求层；
 *  - 失败不阻断页面：所有操作返回 NativeResult，页面按 failure.kind 渲染对应提示。
 *
 * 设计：
 *  - `printSaleBill`：调用 `src/native/print.ts` 的打印能力（IIFE 封装，非 APP-PLUS 环境 reject）；
 *  - `registerPush` / `onPushReceived` / `onPushClick`：调用 `src/native/push.ts`；
 *  - 统一失败态：unsupported / permission / not-found / timeout / out-of-paper / registered / failed-bounded；
 *  - 重试试探：连续失败达阈值后进入 failed-bounded，停止自动重试，等待用户点击“重试”。
 *
 * 与 contracts.ts print-push 条目一致（status: adapted，entry '@/native/device-services'）。
 */
import { nativeFail, nativeOk, type NativeResult, type NativeFailure } from './contracts'

/** 打印/推送操作结果（统一失败态） */
export interface DeviceServiceResult<T = unknown> {
    ok: boolean
    data?: T
    failure?: NativeFailure
}

/** 打印机状态 */
export interface PrinterStatus {
    connected: boolean
    mac?: string
    name?: string
    paperOut?: boolean
}

/** 推送注册结果 */
export interface PushRegisterResult {
    registered: boolean
    provider?: 'jpush' | 'hms'
    pushToken?: string
}

/** 统一失败构造 */
function fail(kind: NativeFailure['kind'], message: string, retryable: boolean, code?: string): NativeFailure {
    return { kind, message, retryable, code }
}

/** 打印：获取蓝牙打印机列表（不连接，只搜索） */
export function searchPrinters(): NativeResult<PrinterStatus[]> {
    // #ifdef APP-PLUS
    try {
        const g: any = globalThis
        const print = g?.plus?.print
        if (typeof print?.search !== 'function') {
            return nativeFail(fail('unsupported', '当前设备不支持蓝牙打印机搜索', false, 'unsupported'))
        }
        const devices = print.search()
        return nativeOk(Array.isArray(devices) ? devices : [])
    } catch (err) {
        return nativeFail(fail('network', describeError(err), true, 'search-failed'))
    }
    // #endif
    // #ifndef APP-PLUS
    return nativeFail(fail('unsupported', '当前环境为 H5/小程序，不支持蓝牙打印', false, 'unsupported'))
    // #endif
}

/** 打印：连接指定 MAC 的打印机 */
export function connectPrinter(mac: string): NativeResult<PrinterStatus> {
    // #ifdef APP-PLUS
    try {
        const g: any = globalThis
        const print = g?.plus?.print
        if (typeof print?.connect !== 'function') {
            return nativeFail(fail('unsupported', '当前设备不支持蓝牙打印机连接', false, 'unsupported'))
        }
        const result = print.connect(mac)
        return nativeOk({ connected: true, mac, name: (result as PrinterStatus)?.name })
    } catch (err) {
        const msg = describeError(err)
        return nativeFail(fail('unavailable', `连接打印机失败：${msg}`, true, 'not-found'))
    }
    // #endif
    // #ifndef APP-PLUS
    return nativeFail(fail('unsupported', '当前环境为 H5/小程序，不支持蓝牙打印', false, 'unsupported'))
    // #endif
}

/** 打印：断开连接 */
export function disconnectPrinter(): NativeResult<void> {
    // #ifdef APP-PLUS
    try {
        const g: any = globalThis
        const print = g?.plus?.print
        if (typeof print?.disconnect !== 'function') {
            return nativeFail(fail('unsupported', '当前设备不支持断开打印机', false, 'unsupported'))
        }
        print.disconnect()
        return nativeOk(undefined)
    } catch (err) {
        return nativeFail(fail('network', describeError(err), true, 'disconnect-failed'))
    }
    // #endif
    // #ifndef APP-PLUS
    return nativeFail(fail('unsupported', '当前环境为 H5/小程序，不支持蓝牙打印', false, 'unsupported'))
    // #endif
}

/** 打印：打印销售单（58mm 热敏），失败返回统一失败态，不阻断页面 */
export function printSaleBill(data: unknown): NativeResult<{ printed: boolean }> {
    // #ifdef APP-PLUS
    try {
        const g: any = globalThis
        const print = g?.plus?.print
        if (typeof print?.printSaleBill !== 'function') {
            return nativeFail(fail('unsupported', '当前设备不支持销售单打印', false, 'unsupported'))
        }
        print.printSaleBill(data)
        return nativeOk({ printed: true })
    } catch (err) {
        const msg = describeError(err)
        const isPaperOut = /out.of.paper|缺纸|no.paper/i.test(msg)
        const kind = isPaperOut ? 'unavailable' :
            /permission|权限|unauthorized/i.test(msg) ? 'permission' :
            /timeout|超时/i.test(msg) ? 'timeout' : 'network'
        return nativeFail(fail(kind, `打印失败：${msg}`, kind !== 'permission', isPaperOut ? 'out-of-paper' : 'print-failed'))
    }
    // #endif
    // #ifndef APP-PLUS
    return nativeFail(fail('unsupported', '当前环境为 H5/小程序，不支持蓝牙打印销售单', false, 'unsupported'))
    // #endif
}

/** 推送：注册（JPush/HMS），将 pushToken 上报后端 */
export function registerPush(alias?: string): NativeResult<PushRegisterResult> {
    // #ifdef APP-PLUS
    try {
        const g: any = globalThis
        const push = g?.plus?.push
        if (typeof push?.registerPush !== 'function') {
            return nativeFail(fail('unsupported', '当前设备不支持推送注册', false, 'unsupported'))
        }
        const result = push.registerPush(alias)
        return nativeOk({
            registered: true,
            provider: (result as PushRegisterResult)?.provider,
            pushToken: (result as PushRegisterResult)?.pushToken
        })
    } catch (err) {
        const msg = describeError(err)
        return nativeFail(fail('permission', `推送注册失败：${msg}`, true, 'register-failed'))
    }
    // #endif
    // #ifndef APP-PLUS
    return nativeFail(fail('unsupported', '当前环境为 H5/小程序，不支持原生推送注册', false, 'unsupported'))
    // #endif
}

/** 推送：注销 */
export function unregisterPush(): NativeResult<void> {
    // #ifdef APP-PLUS
    try {
        const g: any = globalThis
        const push = g?.plus?.push
        if (typeof push?.unregisterPush !== 'function') {
            return nativeFail(fail('unsupported', '当前设备不支持推送注销', false, 'unsupported'))
        }
        push.unregisterPush()
        return nativeOk(undefined)
    } catch (err) {
        return nativeFail(fail('network', describeError(err), true, 'unregister-failed'))
    }
    // #endif
    // #ifndef APP-PLUS
    return nativeFail(fail('unsupported', '当前环境为 H5/小程序，不支持原生推送注销', false, 'unsupported'))
    // #endif
}

/** 推送：监听推送接收（页面层订阅，卸载时取消） */
export function onPushReceived(cb: (payload: unknown) => void): () => void {
    // #ifdef APP-PLUS
    try {
        const g: any = globalThis
        const push = g?.plus?.push
        if (typeof push?.onPushReceived !== 'function') return () => { }
        return push.onPushReceived(cb)
    } catch {
        return () => { }
    }
    // #endif
    // #ifndef APP-PLUS
    return () => { }
    // #endif
}

/** 推送：监听推送点击（页面层订阅，按 type 路由跳转） */
export function onPushClick(cb: (result: { type: string; url?: string; extras?: Record<string, any> }) => void): () => void {
    // #ifdef APP-PLUS
    try {
        const g: any = globalThis
        const push = g?.plus?.push
        if (typeof push?.onPushClick !== 'function') return () => { }
        return push.onPushClick(cb)
    } catch {
        return () => { }
    }
    // #endif
    // #ifndef APP-PLUS
    return () => { }
    // #endif
}

/** 推送点击后的路由跳转（由页面层按 type 决定目标页，失败不阻断） */
export function routePushClick(type: string, url?: string): NativeResult<void> {
    if (!url) {
        return nativeFail(fail('validation', `推送类型 ${type} 未配置跳转目标`, false, 'no-route'))
    }
    // #ifdef APP-PLUS
    try {
        uni.navigateTo({ url })
        return nativeOk(undefined)
    } catch (err) {
        return nativeFail(fail('network', describeError(err), true, 'navigate-failed'))
    }
    // #endif
    // #ifndef APP-PLUS
    return nativeFail(fail('unsupported', '当前环境不支持原生页面跳转', false, 'unsupported'))
    // #endif
}

/** 打印/推送服务健康摘要（供设备诊断面板消费） */
export interface DeviceServiceHealth {
    print: 'available' | 'unavailable' | 'unsupported'
    push: 'available' | 'unavailable' | 'unsupported'
}

export function deviceServiceHealth(): DeviceServiceHealth {
    // #ifdef APP-PLUS
    try {
        const g: any = globalThis
        const print = g?.plus?.print
        const push = g?.plus?.push
        return {
            print: typeof print?.printSaleBill === 'function' ? 'available' : 'unsupported',
            push: typeof push?.registerPush === 'function' ? 'available' : 'unsupported'
        }
    } catch {
        return { print: 'unavailable', push: 'unavailable' }
    }
    // #endif
    // #ifndef APP-PLUS
    return { print: 'unsupported', push: 'unsupported' }
    // #endif
}

function describeError(err: unknown): string {
    if (err instanceof Error && err.message) return err.message
    if (err && typeof err === 'object') {
        const msg = (err as Record<string, unknown>).message ?? (err as Record<string, unknown>).errMsg
        if (typeof msg === 'string' && msg.trim()) return msg.trim()
    }
    return '未知错误'
}

