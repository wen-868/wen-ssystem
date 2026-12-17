/**
 * 原生底座 · 打印与推送统一入口（MS-MOB-NATIVE-FOUNDATION-01 · R1 返工）
 *
 * R1 返工口径（凌舟门2驳回项）：
 *  - 必须真实包装既有 `src/native/print.ts`（PrintManager / HMS BLE）与
 *    `src/native/push.ts`（JPush / HMS Push Kit），禁止调用 `plus.print`/`plus.push` 伪 API；
 *  - 既有能力是 Promise 异步契约，本模块保持异步（async），不得同步伪装成功；
 *  - 打印记录由 print.ts 的 printSaleBill 内部写后端；推送 token 由 push.ts 上报后端；
 *  - 推送点击跳转复用 push.ts 内部的路由映射（PUSH_ROUTE_MAP）与入口权限门（pushTargetAllowed），
 *    本模块不自行 uni.navigateTo 绕过权限门。
 *
 * 统一失败态：unsupported / permission / not-found / timeout / unavailable / network / validation。
 * 失败不阻断页面：所有操作返回 NativeResult，页面按 failure.kind 渲染提示。
 */
import { nativeFail, nativeOk, type NativeResult, type NativeFailure } from './contracts'
import {
    search as printSearch,
    connect as printConnect,
    disconnect as printDisconnect,
    isConnected as printIsConnected,
    printSaleBill as printSaleBillReal,
    PrintError,
    type PrinterDevice,
    type SaleBillPrintData,
    type PrintResult
} from './print'
import {
    registerPush as pushRegister,
    onPushReceived as pushOnReceived,
    onPushClick as pushOnClick,
    unregisterPush as pushUnregister,
    getCurrentPushToken,
    getCurrentProvider,
    autoRegisterPush,
    PUSH_ROUTE_MAP,
    resolvePushRoute,
    isPushTargetAllowed,
    navigateToPushTarget,
    type PushPayload,
    type PushClickResult,
    type PushProvider
} from './push'

/** 统一失败构造 */
function fail(kind: NativeFailure['kind'], message: string, retryable: boolean, code?: string): NativeFailure {
    return { kind, message, retryable, code }
}

/** 打印机状态（复用 print.ts PrinterDevice 语义） */
export interface PrinterStatus {
    connected: boolean
    mac?: string
    name?: string
    paperOut?: boolean
}

/** 推送注册结果（复用 push.ts getCurrentPushToken/getCurrentProvider） */
export interface PushRegisterResult {
    registered: boolean
    provider?: PushProvider
    pushToken?: string
}

/** 把 print.ts 的 PrintError.errorType 映射到统一失败 kind */
function mapPrintError(err: unknown): NativeFailure {
    if (err instanceof PrintError) {
        switch (err.errorType) {
            case 'device_not_supported': return fail('unsupported', err.message, false, err.errorType)
            case 'permission_denied': return fail('permission', err.message, true, err.errorType)
            case 'bluetooth_disabled': return fail('permission', err.message, false, err.errorType)
            case 'device_not_found': return fail('unavailable', err.message, true, err.errorType)
            case 'device_offline': return fail('unavailable', err.message, true, err.errorType)
            case 'disconnected': return fail('unavailable', err.message, true, err.errorType)
            case 'connect_failed': return fail('unavailable', err.message, true, err.errorType)
            case 'print_timeout': return fail('timeout', err.message, true, err.errorType)
            case 'out_of_paper': return fail('unavailable', err.message, false, 'out-of-paper')
            default: return fail('network', err.message, true, err.errorType)
        }
    }
    return fail('network', describeError(err), true, 'print-failed')
}

/** 打印：搜索蓝牙打印机（真实包装 print.ts search，异步） */
export async function searchPrinters(): Promise<NativeResult<PrinterStatus[]>> {
    try {
        const devices: PrinterDevice[] = await printSearch()
        return nativeOk(devices.map((d) => ({ connected: false, mac: d.mac, name: d.name })))
    } catch (err) {
        return nativeFail(mapPrintError(err))
    }
}

/** 打印：连接指定 MAC（真实包装 print.ts connect，异步） */
export async function connectPrinter(mac: string): Promise<NativeResult<PrinterStatus>> {
    if (!mac) return nativeFail(fail('validation', '打印机 MAC 不能为空', false, 'validation'))
    try {
        await printConnect(mac)
        return nativeOk({ connected: true, mac })
    } catch (err) {
        return nativeFail(mapPrintError(err))
    }
}

/** 打印：断开连接（真实包装 print.ts disconnect，异步） */
export async function disconnectPrinter(): Promise<NativeResult<void>> {
    try {
        await printDisconnect()
        return nativeOk(undefined)
    } catch (err) {
        return nativeFail(mapPrintError(err))
    }
}

/** 打印：是否已连接（真实读 print.ts 缓存状态，非伪 API） */
export function isPrinterConnected(): boolean {
    return printIsConnected()
}

/**
 * 打印销售单（真实包装 print.ts printSaleBill，异步）。
 * print.ts 内部会构造 58mm 模板、带 30s 超时、并写后端打印记录 —— 本模块不重复实现。
 */
export async function printSaleBill(data: SaleBillPrintData): Promise<NativeResult<{ printed: boolean; result?: PrintResult }>> {
    try {
        const result = await printSaleBillReal(data)
        if (!result.success) {
            return nativeFail(fail('network', result.error || '打印失败', true, 'print-failed'))
        }
        return nativeOk({ printed: true, result })
    } catch (err) {
        return nativeFail(mapPrintError(err))
    }
}

/** 推送：注册（真实包装 push.ts registerPush/autoRegisterPush，异步；token 上报由 push.ts 完成） */
export async function registerPush(alias?: string): Promise<NativeResult<PushRegisterResult>> {
    try {
        const pushToken = alias ? await pushRegister(alias) : await autoRegisterPush()
        return nativeOk({
            registered: !!pushToken,
            provider: getCurrentProvider() ?? undefined,
            pushToken
        })
    } catch (err) {
        const msg = describeError(err)
        const kind: NativeFailure['kind'] = /未登录|alias/i.test(msg) ? 'validation' :
            /权限|permission|unauthorized/i.test(msg) ? 'permission' : 'unavailable'
        return nativeFail(fail(kind, `推送注册失败：${msg}`, kind !== 'validation', 'register-failed'))
    }
}

/** 推送：注销（真实包装 push.ts unregisterPush，异步） */
export async function unregisterPush(): Promise<NativeResult<void>> {
    try {
        await pushUnregister()
        return nativeOk(undefined)
    } catch (err) {
        return nativeFail(fail('network', describeError(err), true, 'unregister-failed'))
    }
}

/** 推送：监听接收（真实转发 push.ts onPushReceived；push.ts 不支持取消，返回空函数保持接口形态） */
export function onPushReceived(cb: (payload: PushPayload) => void): () => void {
    pushOnReceived(cb)
    return () => { /* push.ts 的 onPushReceived 无取消 API；监听器随应用生命周期存在 */ }
}

/** 推送：监听点击（真实转发 push.ts onPushClick；路由与权限门由 push.ts 内部处理） */
export function onPushClick(cb: (result: PushClickResult) => void): () => void {
    pushOnClick(cb)
    return () => { /* push.ts 的 onPushClick 无取消 API */ }
}

/**
 * 推送点击后的路由跳转 —— 复用 push.ts 的映射与权限门，不自行 navigateTo。
 * 解析 url（入参 url 优先，否则按 type 查 PUSH_ROUTE_MAP），
 * 权限门用 push.ts 导出的 isPushTargetAllowed（内部读 PUSH_ROUTE_GATE + 用户权限码），
 * 通过后由 push.ts 导出的 navigateToPushTarget 执行跳转（同一实现，不绕过门）。
 */
export function routePushClick(type: string, url?: string): NativeResult<void> {
    const target = url || resolvePushRoute(type)
    if (!target) return nativeFail(fail('validation', `推送类型 ${type} 未配置跳转目标`, false, 'no-route'))
    if (!isPushTargetAllowed(target)) {
        return nativeFail(fail('permission', '无权限查看该推送目标', false, 'push-route-gate'))
    }
    return navigateToPushTarget(target)
        ? nativeOk(undefined)
        : nativeFail(fail('network', '推送目标跳转失败', true, 'navigate-failed'))
}

/** 推送当前 token/provider 摘要（真实读 push.ts 缓存） */
export function pushStatus(): PushRegisterResult {
    return {
        registered: !!getCurrentPushToken(),
        provider: getCurrentProvider() ?? undefined,
        pushToken: getCurrentPushToken()
    }
}

/** 打印/推送服务健康摘要（基于真实能力，非 plus 伪 API） */
export interface DeviceServiceHealth {
    print: 'available' | 'unavailable' | 'unsupported'
    push: 'available' | 'unavailable' | 'unsupported'
}

export function deviceServiceHealth(): DeviceServiceHealth {
    return {
        print: printIsConnected() ? 'available' : 'unsupported',
        push: getCurrentPushToken() ? 'available' : 'unsupported'
    }
}

function describeError(err: unknown): string {
    if (err instanceof Error && err.message) return err.message
    if (err && typeof err === 'object') {
        const record = err as Record<string, unknown>
        const msg = record.errMsg ?? record.message ?? record.msg
        if (typeof msg === 'string' && msg.trim()) return msg.trim()
    }
    return '未知错误'
}

// 避免未使用告警：PUSH_ROUTE_MAP 供测试与页面核对映射存在性
export { PUSH_ROUTE_MAP }
