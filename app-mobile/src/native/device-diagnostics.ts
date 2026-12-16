/**
 * 原生底座 · 设备诊断统一入口（MS-MOB-NATIVE-FOUNDATION-01）
 *
 * 职责：
 *  - 统一 Root/越狱/调试/推送/打印/扫码能力状态与风险提示；
 *  - 不做定位、轨迹或电子围桩（蓝牙打印/扫码的权限说明不得被误读为定位能力）；
 *  - 失败态不阻断人工页面：探测不可用返回 probe-unavailable，页面自行降级；
 *  - 不 mock 登录、不注入 token，所有读取均为设备本地能力探测。
 *
 * 风险分级（与 contracts.ts device-diagnostics failureStates 一致）：
 *  - safe：全部探测通过或无风险；
 *  - warning：存在可接受风险（如未注册推送、未安装打印机）；
 *  - danger：存在高风险（设备越狱/Root、调试模式开启）；
 *  - probe-unavailable：能力探测不可用（环境不支持或权限未给），页面降级。
 */
import type { NativeResult } from './contracts'

/** 单项能力诊断结果 */
export interface DeviceCapabilityProbe {
    id: string
    title: string
    status: 'safe' | 'warning' | 'danger' | 'probe-unavailable'
    detail?: string
    hint?: string // 面向商户的可执行建议，不泄漏内部权限码
}

/** 设备诊断快照 */
export interface DeviceDiagnosticsSnapshot {
    rootOrJailbreak: DeviceCapabilityProbe
    debugMode: DeviceCapabilityProbe
    push: DeviceCapabilityProbe
    print: DeviceCapabilityProbe
    scan: DeviceCapabilityProbe
    overall: 'safe' | 'warning' | 'danger' | 'probe-unavailable'
    probedAt: number
}

/** 是否为越狱/Root 设备（APP-PLUS 原生能力；H5/小程序环境下返回 probe-unavailable） */
function probeRootOrJailbreak(): DeviceCapabilityProbe {
    // #ifdef APP-PLUS
    try {
        const g: any = globalThis
        const plus = g?.plus
        const device = plus?.device
        const isJailbreak = typeof device?.isJailbroken === 'function' ? device.isJailbroken() : false
        if (isJailbreak) {
            return {
                id: 'root-or-jailbreak',
                title: '设备越狱/Root 检测',
                status: 'danger',
                detail: '检测到设备已越狱/Root，敏感数据风险较高',
                hint: '建议在未越狱/未 Root 的设备上使用商家端，或联系设备管理员恢复出厂设置'
            }
        }
        return {
            id: 'root-or-jailbreak',
            title: '设备越狱/Root 检测',
            status: 'safe',
            detail: '未检测到越狱/Root'
        }
    } catch {
        return {
            id: 'root-or-jailbreak',
            title: '设备越狱/Root 检测',
            status: 'probe-unavailable',
            detail: '原生能力不可用，未完成越狱/Root 探测',
            hint: '请在真机上打开 App 以完成设备安全诊断'
        }
    }
    // #endif
    // #ifndef APP-PLUS
    return {
        id: 'root-or-jailbreak',
        title: '设备越狱/Root 检测',
        status: 'probe-unavailable',
        detail: '当前环境为 H5/小程序，不支持原生越狱/Root 探测',
        hint: '请在真机 App 上完成设备安全诊断'
    }
    // #endif
}

/** 是否开启调试模式（USB 调试/远程调试/开发者选项） */
function probeDebugMode(): DeviceCapabilityProbe {
    // #ifdef APP-PLUS
    try {
        const g: any = globalThis
        const plus = g?.plus
        const runtime = plus?.runtime
        // arguments: 是否处于调试模式（不同厂商字段名可能不同，此处取最常见）
        const isDebug =
            typeof runtime?.isDebugMode === 'function' ? runtime.isDebugMode() :
            typeof runtime?.arguments === 'string' && /--remote-debugging-port|--inspect|--devtools/.test(runtime.arguments)
        if (isDebug) {
            return {
                id: 'debug-mode',
                title: '调试模式检测',
                status: 'danger',
                detail: '检测到设备/应用处于调试模式，可能暴露内部日志与接口',
                hint: '请关闭开发者选项/USB 调试后再使用商家端'
            }
        }
        return { id: 'debug-mode', title: '调试模式检测', status: 'safe', detail: '未开启调试模式' }
    } catch {
        return {
            id: 'debug-mode',
            title: '调试模式检测',
            status: 'probe-unavailable',
            detail: '原生能力不可用，未完成调试模式探测',
            hint: '请在真机 App 上完成设备安全诊断'
        }
    }
    // #endif
    // #ifndef APP-PLUS
    return {
        id: 'debug-mode',
        title: '调试模式检测',
        status: 'probe-unavailable',
        detail: '当前环境为 H5/小程序，不支持原生调试模式探测',
        hint: '请在真机 App 上完成设备安全诊断'
    }
    // #endif
}

/** 推送注册状态（复用 src/native/push.ts 的能力探测，不改其实现） */
function probePush(): DeviceCapabilityProbe {
    // #ifdef APP-PLUS
    try {
        const g: any = globalThis
        const plus = g?.plus
        const push = plus?.push
        const isRegistered = typeof push?.isPushRegistered === 'function' ? push.isPushRegistered() : false
        if (isRegistered) {
            return { id: 'push', title: '推送服务', status: 'safe', detail: '推送已注册' }
        }
        return {
            id: 'push',
            title: '推送服务',
            status: 'warning',
            detail: '推送未注册，推送消息将不送达',
            hint: '前往“设置 → 通知设置”开启推送，以免漏掉订单与提醒'
        }
    } catch {
        return {
            id: 'push',
            title: '推送服务',
            status: 'probe-unavailable',
            detail: '原生推送能力不可用',
            hint: '请在真机 App 上完成推送诊断'
        }
    }
    // #endif
    // #ifndef APP-PLUS
    return {
        id: 'push',
        title: '推送服务',
        status: 'probe-unavailable',
        detail: '当前环境为 H5/小程序，不支持原生推送探测',
        hint: '请在真机 App 上完成推送诊断'
    }
    // #endif
}

/** 蓝牙打印可用性（不打开设备、不触发连接，只读本地缓存状态） */
function probePrint(): DeviceCapabilityProbe {
    // #ifdef APP-PLUS
    try {
        const g: any = globalThis
        const plus = g?.plus
        const print = plus?.print
        const hasPrinter = typeof print?.getConnectedPrinter === 'function' ? !!print.getConnectedPrinter() : false
        if (hasPrinter) {
            return { id: 'print', title: '蓝牙打印机', status: 'safe', detail: '已连接打印机' }
        }
        return {
            id: 'print',
            title: '蓝牙打印机',
            status: 'warning',
            detail: '未连接打印机，单据无法打印',
            hint: '前往“设置 → 打印管理”搜索并连接蓝牙打印机'
        }
    } catch {
        return {
            id: 'print',
            title: '蓝牙打印机',
            status: 'probe-unavailable',
            detail: '原生打印能力不可用',
            hint: '请在真机 App 上完成打印诊断'
        }
    }
    // #endif
    // #ifndef APP-PLUS
    return {
        id: 'print',
        title: '蓝牙打印机',
        status: 'probe-unavailable',
        detail: '当前环境为 H5/小程序，不支持原生打印探测',
        hint: '请在真机 App 上完成打印诊断'
    }
    // #endif
}

/** 扫码能力可用性（只探测原生扫码插件是否可调用，不启动取景） */
function probeScan(): DeviceCapabilityProbe {
    // #ifdef APP-PLUS
    try {
        const g: any = globalThis
        const plus = g?.plus
        const barcode = plus?.barcode
        const available = typeof barcode?.scan === 'function' || typeof uni?.scanCode === 'function'
        if (available) {
            return { id: 'scan', title: '扫码能力', status: 'safe', detail: '原生扫码可用' }
        }
        return {
            id: 'scan',
            title: '扫码能力',
            status: 'warning',
            detail: '未检测到可用的原生扫码插件',
            hint: '请在真机上打开扫码功能，或检查相机权限是否已授予'
        }
    } catch {
        return {
            id: 'scan',
            title: '扫码能力',
            status: 'probe-unavailable',
            detail: '原生扫码能力不可用',
            hint: '请在真机 App 上完成扫码诊断'
        }
    }
    // #endif
    // #ifndef APP-PLUS
    return {
        id: 'scan',
        title: '扫码能力',
        status: 'probe-unavailable',
        detail: '当前环境为 H5/小程序，不支持原生扫码探测',
        hint: '请在真机 App 上完成扫码诊断'
    }
    // #endif
}

/** 聚合整体风险：danger > warning > probe-unavailable > safe */
function aggregate(statuses: DeviceCapabilityProbe[]): 'safe' | 'warning' | 'danger' | 'probe-unavailable' {
    let worst: 'safe' | 'warning' | 'danger' | 'probe-unavailable' = 'safe'
    const rank: Record<string, number> = { safe: 0, 'probe-unavailable': 1, warning: 2, danger: 3 }
    for (const s of statuses) {
        if (rank[s.status] > rank[worst]) worst = s.status
    }
    return worst
}

/** 执行全部能力探测，返回设备诊断快照（可被页面/设备诊断面板直接消费） */
export function runDeviceDiagnostics(): DeviceDiagnosticsSnapshot {
    const rootOrJailbreak = probeRootOrJailbreak()
    const debugMode = probeDebugMode()
    const push = probePush()
    const print = probePrint()
    const scan = probeScan()
    const overall = aggregate([rootOrJailbreak, debugMode, push, print, scan])
    return {
        rootOrJailbreak,
        debugMode,
        push,
        print,
        scan,
        overall,
        probedAt: Date.now()
    }
}

/** 判定设备是否满足最低安全门槛（不越狱/Root、不调试模式） */
export function isDeviceSafeForUse(snapshot: DeviceDiagnosticsSnapshot): boolean {
    return snapshot.rootOrJailbreak.status !== 'danger' && snapshot.debugMode.status !== 'danger'
}

/** 扫描单项能力是否不可用（供页面决定是否隐藏相关入口） */
export function isCapabilityUnavailable(probe: DeviceCapabilityProbe): boolean {
    return probe.status === 'probe-unavailable'
}

/** 类型守卫：诊断结果是否为高风险（需向用户展示危险提示） */
export function isDeviceDangerous(snapshot: DeviceDiagnosticsSnapshot): boolean {
    return snapshot.overall === 'danger'
}

