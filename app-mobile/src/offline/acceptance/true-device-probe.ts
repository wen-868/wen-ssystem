/**
 * MS-MOB-ZXFORM-OFFLINE-TRUE-DEVICE-01 · 真机/APP-PLUS 运行时探测判定
 *
 * 只做验收探测，不改业务逻辑：
 *  - 只有「APP-PLUS 运行时 + plus.sqlite / uni.openDatabase 可用 + 已连接真机设备」同时成立才算 PASS；
 *  - 任一条件不满足 → BLOCKED_UNVERIFIED（不得以 H5 previewOnly / localStorage / mock SQLite 冒充）。
 */

export type TrueDeviceVerdict = 'PASS' | 'BLOCKED_UNVERIFIED'

export interface TrueDeviceRuntimeInput {
    platform?: string
    appPlusRuntime?: boolean
    plusSqlite?: boolean
    uniOpenDatabase?: boolean
    adbDevices?: string[]
}

export interface TrueDeviceRuntimeProbe extends TrueDeviceRuntimeInput {
    verdict: TrueDeviceVerdict
    hasRealDevice: boolean
    blockers: string[]
    checkedAt: string
}

export const TRUE_DEVICE_SOURCE = 'app-sqlite-device'

/** 离线验收证据来源判定：只认可 APP-PLUS/真机 SQLite，H5/localStorage/mock 一律不可作为离线通过依据 */
export function isOfflineAcceptanceSource(kind: string): boolean {
    return kind === TRUE_DEVICE_SOURCE
}

export function probeTrueDeviceRuntime(
    input: TrueDeviceRuntimeInput,
    now: () => string = () => new Date().toISOString(),
): TrueDeviceRuntimeProbe {
    const adbDevices = Array.isArray(input.adbDevices) ? input.adbDevices : []
    const attached = adbDevices.filter((serial) => String(serial || '').trim() !== '')
    const blockers: string[] = []
    if (!input.appPlusRuntime) blockers.push('APP-PLUS 运行时不可用')
    if (!input.plusSqlite) blockers.push('plus.sqlite 不可用')
    if (!input.uniOpenDatabase) blockers.push('uni.openDatabase 不可用')
    if (attached.length === 0) blockers.push('无已连接 Android 真机设备（adb devices 为空）')
    const hasRealDevice = Boolean(input.appPlusRuntime && input.plusSqlite && input.uniOpenDatabase && attached.length > 0)
    return {
        ...input,
        platform: input.platform || 'unknown',
        adbDevices: attached,
        hasRealDevice,
        verdict: hasRealDevice ? 'PASS' : 'BLOCKED_UNVERIFIED',
        blockers,
        checkedAt: now(),
    }
}

