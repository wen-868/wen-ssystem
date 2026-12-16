/**
 * 原生底座 · 打印与推送统一入口（MS-MOB-NATIVE-FOUNDATION-01 · R1 返工）
 *
 * R1 后 device-services 必须真实包装既有 print.ts / push.ts，禁止 plus.print / plus.push 伪 API：
 *  - 搜索/连接/打印真实调用 print.ts 异步契约，PrintError 映射统一失败 kind；
 *  - 推送注册/监听/注销真实转发 push.ts，token 上报由 push.ts 完成；
 *  - 推送点击路由复用 push.ts 的 resolvePushRoute / isPushTargetAllowed / navigateToPushTarget，
 *    权限门拒绝时不得跳转（不自行 uni.navigateTo 绕过）；
 *  - 源码不得出现 plus.print / plus.push 调用。
 */
import { describe, it, expect, beforeEach, afterEach, vi } from 'vitest'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'

const m = vi.hoisted(() => {
    class PrintError extends Error {
        readonly errorType: string
        constructor(errorType: string, message: string) {
            super(message)
            this.name = 'PrintError'
            this.errorType = errorType
        }
    }
    return {
        PrintError,
        print: {
            search: vi.fn(),
            connect: vi.fn(),
            disconnect: vi.fn(),
            isConnected: vi.fn(() => false),
            printSaleBill: vi.fn()
        },
        push: {
            registerPush: vi.fn(),
            autoRegisterPush: vi.fn(),
            onPushReceived: vi.fn(),
            onPushClick: vi.fn(),
            unregisterPush: vi.fn(),
            getCurrentPushToken: vi.fn(() => ''),
            getCurrentProvider: vi.fn(() => null as string | null),
            resolvePushRoute: vi.fn(),
            isPushTargetAllowed: vi.fn(() => true),
            navigateToPushTarget: vi.fn(() => true)
        }
    }
})

vi.mock('../src/native/print', () => ({
    search: (...a: any[]) => m.print.search(...a),
    connect: (...a: any[]) => m.print.connect(...a),
    disconnect: (...a: any[]) => m.print.disconnect(...a),
    isConnected: () => m.print.isConnected(),
    printSaleBill: (...a: any[]) => m.print.printSaleBill(...a),
    PrintError: m.PrintError
}))

vi.mock('../src/native/push', () => ({
    registerPush: (...a: any[]) => m.push.registerPush(...a),
    autoRegisterPush: (...a: any[]) => m.push.autoRegisterPush(...a),
    onPushReceived: (...a: any[]) => m.push.onPushReceived(...a),
    onPushClick: (...a: any[]) => m.push.onPushClick(...a),
    unregisterPush: (...a: any[]) => m.push.unregisterPush(...a),
    getCurrentPushToken: () => m.push.getCurrentPushToken(),
    getCurrentProvider: () => m.push.getCurrentProvider(),
    PUSH_ROUTE_MAP: {},
    resolvePushRoute: (...a: any[]) => m.push.resolvePushRoute(...a),
    isPushTargetAllowed: (...a: any[]) => m.push.isPushTargetAllowed(...a),
    navigateToPushTarget: (...a: any[]) => m.push.navigateToPushTarget(...a)
}))

async function importServices() {
    vi.resetModules()
    return await import('../src/native/device-services')
}

describe('device-services · R1 包装真实 print/push', () => {
    beforeEach(() => {
        vi.clearAllMocks()
        m.print.search.mockResolvedValue([{ mac: 'AA:BB', name: 'P1' }])
        m.print.connect.mockResolvedValue(undefined)
        m.print.disconnect.mockResolvedValue(undefined)
        m.print.isConnected.mockReturnValue(false)
        m.print.printSaleBill.mockResolvedValue({ success: true })
        m.push.registerPush.mockResolvedValue('jpush-token')
        m.push.autoRegisterPush.mockResolvedValue('auto-token')
        m.push.unregisterPush.mockResolvedValue(undefined)
        m.push.getCurrentPushToken.mockReturnValue('')
        m.push.getCurrentProvider.mockReturnValue(null)
        m.push.resolvePushRoute.mockReturnValue(undefined)
        m.push.isPushTargetAllowed.mockReturnValue(true)
        m.push.navigateToPushTarget.mockReturnValue(true)
    })
    afterEach(() => { vi.unstubAllGlobals(); vi.restoreAllMocks() })

    it('searchPrinters 真实包装 print.ts search（异步映射）', async () => {
        const mod = await importServices()
        const r = await mod.searchPrinters()
        expect(r.ok).toBe(true)
        expect(m.print.search).toHaveBeenCalledTimes(1)
        expect((r as any).data).toEqual([{ connected: false, mac: 'AA:BB', name: 'P1' }])
    })

    it('connectPrinter 校验空 MAC；PrintError(bluetooth_disabled) 映射为 permission', async () => {
        const mod = await importServices()
        const empty = await mod.connectPrinter('')
        expect(empty.ok).toBe(false)
        expect((empty as any).failure.kind).toBe('validation')
        expect(m.print.connect).not.toHaveBeenCalled()

        m.print.connect.mockRejectedValue(new m.PrintError('bluetooth_disabled', '蓝牙未开启'))
        const r = await mod.connectPrinter('AA:BB')
        expect(r.ok).toBe(false)
        expect((r as any).failure.kind).toBe('permission')
        expect((r as any).failure.code).toBe('bluetooth_disabled')
        expect(m.print.connect).toHaveBeenCalledWith('AA:BB')
    })

    it('PrintError(device_not_supported) 映射 unsupported；printSaleBill 成功/失败真实返回', async () => {
        const mod = await importServices()
        m.print.search.mockRejectedValue(new m.PrintError('device_not_supported', '非 App 端'))
        const search = await mod.searchPrinters()
        expect((search as any).failure.kind).toBe('unsupported')

        m.print.printSaleBill.mockResolvedValue({ success: true })
        const ok = await mod.printSaleBill({} as any)
        expect(ok.ok).toBe(true)
        expect((ok as any).data.printed).toBe(true)

        m.print.printSaleBill.mockResolvedValue({ success: false, error: '缺纸' })
        const failed = await mod.printSaleBill({} as any)
        expect(failed.ok).toBe(false)
        expect(m.print.printSaleBill).toHaveBeenCalled()
    })

    it('registerPush 真实包装 autoRegisterPush/registerPush，读 push.ts provider/token', async () => {
        const mod = await importServices()
        m.push.getCurrentProvider.mockReturnValue('jpush')
        const auto = await mod.registerPush()
        expect(auto.ok).toBe(true)
        expect(m.push.autoRegisterPush).toHaveBeenCalledTimes(1)
        expect((auto as any).data.registered).toBe(true)
        expect((auto as any).data.provider).toBe('jpush')

        const withAlias = await mod.registerPush('merchant_1_2')
        expect(m.push.registerPush).toHaveBeenCalledWith('merchant_1_2')
        expect(withAlias.ok).toBe(true)

        await mod.unregisterPush()
        expect(m.push.unregisterPush).toHaveBeenCalledTimes(1)
    })

    it('routePushClick：权限门拒绝时不跳转；通过后经 navigateToPushTarget 执行', async () => {
        const mod = await importServices()
        m.push.resolvePushRoute.mockReturnValue('/pages-sub/marketing/marketing/coupons')
        m.push.isPushTargetAllowed.mockReturnValue(false)
        m.push.navigateToPushTarget.mockClear()

        const denied = mod.routePushClick('marketing')
        expect(denied.ok).toBe(false)
        expect((denied as any).failure.kind).toBe('permission')
        expect((denied as any).failure.code).toBe('push-route-gate')
        expect(m.push.navigateToPushTarget).not.toHaveBeenCalled()
        expect(m.push.isPushTargetAllowed).toHaveBeenCalledWith('/pages-sub/marketing/marketing/coupons')

        m.push.isPushTargetAllowed.mockReturnValue(true)
        const allowed = mod.routePushClick('marketing')
        expect(allowed.ok).toBe(true)
        expect(m.push.navigateToPushTarget).toHaveBeenCalledWith('/pages-sub/marketing/marketing/coupons')
    })

    it('routePushClick：未知 type 且无 url ⇒ validation/no-route', async () => {
        const mod = await importServices()
        m.push.resolvePushRoute.mockReturnValue(undefined)
        const r = mod.routePushClick('unknown')
        expect(r.ok).toBe(false)
        expect((r as any).failure.kind).toBe('validation')
        expect((r as any).failure.code).toBe('no-route')
        expect(m.push.navigateToPushTarget).not.toHaveBeenCalled()
    })

    it('onPushReceived/onPushClick 真实转发 push.ts 监听', async () => {
        const mod = await importServices()
        const received = vi.fn()
        const clicked = vi.fn()
        mod.onPushReceived(received)
        mod.onPushClick(clicked)
        expect(m.push.onPushReceived).toHaveBeenCalledWith(received)
        expect(m.push.onPushClick).toHaveBeenCalledWith(clicked)
    })

    it('deviceServiceHealth / pushStatus 读真实状态（isConnected / token）', async () => {
        const mod = await importServices()
        m.print.isConnected.mockReturnValue(true)
        m.push.getCurrentPushToken.mockReturnValue('tok')
        m.push.getCurrentProvider.mockReturnValue('jpush')
        expect(mod.isPrinterConnected()).toBe(true)
        expect(mod.deviceServiceHealth()).toEqual({ print: 'available', push: 'available' })
        expect(mod.pushStatus().registered).toBe(true)
        expect(mod.pushStatus().provider).toBe('jpush')
    })

    it('源码不得调用 plus.print / plus.push 伪 API（注释剔除后仍无）', () => {
        const src = readFileSync(resolve(__dirname, '../src/native/device-services.ts'), 'utf8')
        const code = src
            .replace(/\/\*[\s\S]*?\*\//g, '')
            .replace(/(^|\s)\/\/.*$/gm, '')
        expect(code).not.toMatch(/plus\.print/)
        expect(code).not.toMatch(/plus\.push/)
    })
})
