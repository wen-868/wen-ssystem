/**
 * 原生底座 · 设备诊断统一入口（MS-MOB-NATIVE-FOUNDATION-01 · R2 返工）
 *
 * R2 返工口径（凌舟门2驳回项）：
 *  - 必须复用既有 `utils/security.ts`（securityCheck/detectRoot/detectDebugger）、
 *    `native/push.ts`（getCurrentPushToken/getCurrentProvider）、
 *    `native/print.ts`（isConnected）、`native/scan.ts`（isScanAvailable）；
 *  - 禁止自行调用 plus.device.isJailbroken / plus.runtime.isDebugMode 等伪 API；
 *  - 探测能力缺失一律 `probe-unavailable`（fail-closed），不得把「返回 false」误报为 safe：
 *    · security.ts 在 H5/小程序下 detectRoot/detectDebugger 恒 false（无法检测）⇒ 必须 probe-unavailable；
 *    · 非 APP-PLUS 环境下 push/print/scan 无原生实现 ⇒ probe-unavailable。
 *  - 不做定位、轨迹或电子围栏；失败不阻断页面（诊断返回对象，不抛异常）。
 */
import { securityCheck, detectRoot, detectDebugger } from '@/utils/security'
import { getCurrentPushToken, getCurrentProvider } from './push'
import { isConnected as printIsConnected } from './print'
import { isScanAvailable } from './scan'

/** 运行平台（条件编译，H5/小程序返回 false） */
function isAppPlus(): boolean {
    return (() => {
        // #ifdef APP-PLUS
        return true
        // #endif
        // #ifndef APP-PLUS
        return false
        // #endif
    })()
}

/** 单项能力诊断结果 */
export interface DeviceCapabilityProbe {
    id: string
    title: string
    status: 'safe' | 'warning' | 'danger' | 'probe-unavailable'
    detail?: string
    hint?: string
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

/** 无法探测时的统一结果（fail-closed，不误报安全） */
function unavailable(id: string, title: string, reason: string): DeviceCapabilityProbe {
    return {
        id, title,
        status: 'probe-unavailable',
        detail: reason,
        hint: '请在真机 App 上完成该项安全诊断'
    }
}

/** Root/越狱：复用 security.ts detectRoot；非 APP-PLUS 一律 probe-unavailable */
function probeRootOrJailbreak(): DeviceCapabilityProbe {
    if (!isAppPlus()) {
        return unavailable('root-or-jailbreak', '设备越狱/Root 检测', '当前环境（H5/小程序）无原生 Root/越狱探测能力')
    }
    try {
        const result = detectRoot()
        if (result.isRooted || result.isJailbroken) {
            return {
                id: 'root-or-jailbreak', title: '设备越狱/Root 检测', status: 'danger',
                detail: result.risks.join('；') || '检测到设备已越狱/Root',
                hint: '建议在未越狱/Root 的设备上使用商家端'
            }
        }
        return {
            id: 'root-or-jailbreak', title: '设备越狱/Root 检测', status: 'safe',
            detail: '原生探测未发现越狱/Root（基于 security.ts detectRoot）'
        }
    } catch {
        return unavailable('root-or-jailbreak', '设备越狱/Root 检测', 'security.ts detectRoot 调用异常，未完成探测')
    }
}

/** 调试模式：复用 security.ts detectDebugger；非 APP-PLUS 一律 probe-unavailable */
function probeDebugMode(): DeviceCapabilityProbe {
    if (!isAppPlus()) {
        return unavailable('debug-mode', '调试模式检测', '当前环境（H5/小程序）无原生调试器探测能力')
    }
    try {
        const isDebugging = detectDebugger()
        if (isDebugging) {
            return {
                id: 'debug-mode', title: '调试模式检测', status: 'danger',
                detail: '检测到调试器附加', hint: '请关闭开发者选项/USB 调试后再使用商家端'
            }
        }
        return { id: 'debug-mode', title: '调试模式检测', status: 'safe', detail: '原生探测未发现调试器附加' }
    } catch {
        return unavailable('debug-mode', '调试模式检测', 'security.ts detectDebugger 调用异常，未完成探测')
    }
}

/** 推送：复用 push.ts 的 token/provider 状态；非 APP-PLUS probe-unavailable */
function probePush(): DeviceCapabilityProbe {
    if (!isAppPlus()) {
        return unavailable('push', '推送服务', '当前环境（H5/小程序）无原生推送实现')
    }
    try {
        const token = getCurrentPushToken()
        const provider = getCurrentProvider()
        if (token) {
            return { id: 'push', title: '推送服务', status: 'safe', detail: `推送已注册（${provider ?? '未知provider'}）` }
        }
        return {
            id: 'push', title: '推送服务', status: 'warning',
            detail: '推送未注册，推送消息将不送达',
            hint: '登录后由 push.ts 自动注册，或在设置中重新注册推送'
        }
    } catch {
        return unavailable('push', '推送服务', 'push.ts 状态读取异常，未完成探测')
    }
}

/** 打印：复用 print.ts isConnected（原生连接缓存）；非 APP-PLUS probe-unavailable */
function probePrint(): DeviceCapabilityProbe {
    if (!isAppPlus()) {
        return unavailable('print', '蓝牙打印机', '当前环境（H5/小程序）无原生蓝牙打印实现')
    }
    try {
        if (printIsConnected()) {
            return { id: 'print', title: '蓝牙打印机', status: 'safe', detail: '已连接打印机（print.ts 状态）' }
        }
        return {
            id: 'print', title: '蓝牙打印机', status: 'warning',
            detail: '未连接打印机，单据无法打印',
            hint: '前往「设置 → 打印管理」搜索并连接蓝牙打印机'
        }
    } catch {
        return unavailable('print', '蓝牙打印机', 'print.ts 连接状态读取异常，未完成探测')
    }
}

/** 扫码：复用 scan.ts isScanAvailable（原生插件 + 相机权限）；H5 probe-unavailable */
async function probeScan(): Promise<DeviceCapabilityProbe> {
    if (!isAppPlus()) {
        return unavailable('scan', '扫码能力', '当前环境（H5/小程序）无原生扫码插件')
    }
    try {
        const available = await isScanAvailable()
        if (available) {
            return { id: 'scan', title: '扫码能力', status: 'safe', detail: '原生扫码可用（scan.ts 探测）' }
        }
        return {
            id: 'scan', title: '扫码能力', status: 'warning',
            detail: '原生扫码插件不可用或相机权限未授予',
            hint: '请在真机上授予相机权限，或检查 ZXing 原生插件是否已集成'
        }
    } catch {
        return unavailable('scan', '扫码能力', 'scan.ts isScanAvailable 调用异常，未完成探测')
    }
}

/** 聚合整体风险：danger > warning > probe-unavailable > safe */
function aggregate(statuses: DeviceCapabilityProbe[]): 'safe' | 'warning' | 'danger' | 'probe-unavailable' {
    let worst: 'safe' | 'warning' | 'danger' | 'probe-unavailable' = 'safe'
    const rank: Record<string, number> = { safe: 0, 'probe-unavailable': 1, warning: 2, danger: 3 }
    for (const s of statuses) if (rank[s.status] > rank[worst]) worst = s.status
    return worst
}

/**
 * 执行全部能力探测，返回设备诊断快照。
 * 因 scan.ts isScanAvailable 为异步，本函数改为 async（调用方 await）；
 * 所有探测失败都返回 probe-unavailable 对象，不抛异常、不阻断页面。
 */
export async function runDeviceDiagnostics(): Promise<DeviceDiagnosticsSnapshot> {
    const rootOrJailbreak = probeRootOrJailbreak()
    const debugMode = probeDebugMode()
    const push = probePush()
    const print = probePrint()
    const scan = await probeScan()
    const overall = aggregate([rootOrJailbreak, debugMode, push, print, scan])
    return { rootOrJailbreak, debugMode, push, print, scan, overall, probedAt: Date.now() }
}

/** 判定设备是否满足最低安全门槛（不越狱/Root、不调试模式；探测不可用视为不可用而非安全） */
export function isDeviceSafeForUse(snapshot: DeviceDiagnosticsSnapshot): boolean {
    return snapshot.rootOrJailbreak.status === 'safe' && snapshot.debugMode.status === 'safe'
}

export function isCapabilityUnavailable(probe: DeviceCapabilityProbe): boolean {
    return probe.status === 'probe-unavailable'
}

export function isDeviceDangerous(snapshot: DeviceDiagnosticsSnapshot): boolean {
    return snapshot.overall === 'danger'
}
