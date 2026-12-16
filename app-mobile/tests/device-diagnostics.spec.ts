/**
 * 原生底座 · 设备诊断（MS-MOB-NATIVE-FOUNDATION-01 · R2 返工）
 *
 * R2 后 device-diagnostics 复用 security.ts/push.ts/print.ts/scan.ts，
 * runDeviceDiagnostics 改 async；H5/小程序下所有探测返回 probe-unavailable（fail-closed，
 * 不再把 detectRoot() 的 false 误报为 safe）。
 */
import { describe, it, expect, beforeEach, afterEach, vi } from 'vitest'

// mock 既有能力模块，观察是否被真实复用
const securityMock = {
    securityCheck: vi.fn(() => ({ isRooted: false, isJailbroken: false, isDebugging: false, risks: [] })),
    detectRoot: vi.fn(() => ({ isRooted: false, isJailbroken: false, isDebugging: false, risks: [] })),
    detectDebugger: vi.fn(() => false)
}
const pushMock = { getCurrentPushToken: vi.fn(() => ''), getCurrentProvider: vi.fn(() => null) }
const printMock = { isConnected: vi.fn(() => false) }
const scanMock = { isScanAvailable: vi.fn(async () => false) }

vi.mock('../src/utils/security', () => securityMock)
vi.mock('../src/native/push', () => pushMock)
vi.mock('../src/native/print', () => printMock)
vi.mock('../src/native/scan', () => scanMock)

async function importDiag() {
    vi.resetModules()
    return await import('../src/native/device-diagnostics')
}

describe('设备诊断 · R2 fail-closed', () => {
    beforeEach(() => {
        securityMock.detectRoot.mockReturnValue({ isRooted: false, isJailbroken: false, isDebugging: false, risks: [] })
        securityMock.detectDebugger.mockReturnValue(false)
        pushMock.getCurrentPushToken.mockReturnValue('')
        pushMock.getCurrentProvider.mockReturnValue(null)
        printMock.isConnected.mockReturnValue(false)
        scanMock.isScanAvailable.mockResolvedValue(false)
    })
    afterEach(() => { vi.unstubAllGlobals(); vi.restoreAllMocks() })

    it('H5 环境：五项探测全部 probe-unavailable（不误报 safe），不抛异常', async () => {
        const mod = await importDiag()
        const snap = await mod.runDeviceDiagnostics()
        expect(snap.rootOrJailbreak.status).toBe('probe-unavailable')
        expect(snap.debugMode.status).toBe('probe-unavailable')
        expect(snap.push.status).toBe('probe-unavailable')
        expect(snap.print.status).toBe('probe-unavailable')
        expect(snap.scan.status).toBe('probe-unavailable')
        expect(snap.overall).toBe('probe-unavailable')
        // H5 下不得把 detectRoot() 的 false 当 safe
        expect(mod.isDeviceSafeForUse(snap)).toBe(false)
        expect(mod.isDeviceDangerous(snap)).toBe(false)
    })

    it('R2 复用既有探测：H5 下不应调用 security/push/print/scan 的真实探测（能力不可用直接 probe-unavailable）', async () => {
        const mod = await importDiag()
        await mod.runDeviceDiagnostics()
        expect(securityMock.detectRoot).not.toHaveBeenCalled()
        expect(pushMock.getCurrentPushToken).not.toHaveBeenCalled()
        expect(printMock.isConnected).not.toHaveBeenCalled()
        expect(scanMock.isScanAvailable).not.toHaveBeenCalled()
    })

    it('isCapabilityUnavailable / isDeviceDangerous 判定与真实快照一致', async () => {
        const mod = await importDiag()
        const snap = await mod.runDeviceDiagnostics()
        expect(mod.isCapabilityUnavailable(snap.push)).toBe(true)
        expect(mod.isCapabilityUnavailable(snap.scan)).toBe(true)
        // danger 快照判定
        const dangerSnap: any = { ...snap, overall: 'danger' }
        expect(mod.isDeviceDangerous(dangerSnap)).toBe(true)
    })
})
