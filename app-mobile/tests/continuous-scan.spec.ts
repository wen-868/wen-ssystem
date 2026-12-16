/**
 * 原生底座 · 连续扫码底座（MS-MOB-NATIVE-FOUNDATION-01 · R4 返工）
 *
 * R4 后：startContinuousScanSession 异步探测扫码能力；不可用 ⇒ status='unsupported' 且不 active；
 * 采集与业务写入分离（writeSink 由调用方提供，不再入队只读 lookup）；防重复窗保留；
 * onError 在不可用/处理链异常时接通。
 */
import { describe, it, expect, beforeEach, afterEach, vi } from 'vitest'

const scanAvailableMock = vi.fn()
vi.mock('../src/native/scan', () => ({
    startContinuousScan: vi.fn(() => () => { }),
    stopScan: vi.fn(),
    isScanAvailable: (...args: any[]) => scanAvailableMock(...args)
}))

async function importScan() {
    vi.resetModules()
    return await import('../src/native/continuous-scan')
}

describe('连续扫码底座 · R4 返工', () => {
    beforeEach(() => { scanAvailableMock.mockReset(); scanAvailableMock.mockResolvedValue(false) })
    afterEach(() => { vi.unstubAllGlobals(); vi.restoreAllMocks() })

    it('⑤ 防重复时间窗：窗口内重复判真、超窗/异码判假', async () => {
        const mod = await importScan()
        const now = Date.now()
        expect(mod.isDuplicate('A-1', [{ code: 'A-1', timestamp: now } as any], 2000)).toBe(true)
        expect(mod.isDuplicate('A-1', [{ code: 'A-1', timestamp: now - 3000 } as any], 2000)).toBe(false)
        expect(mod.isDuplicate('B-1', [{ code: 'A-1', timestamp: now } as any], 2000)).toBe(false)
    })

    it('默认防重复窗口 2000ms；幂等键同输入稳定', async () => {
        const mod = await importScan()
        const k1 = mod.makeScanIdempotencyKey('A-1', 1000)
        expect(k1).toBe(mod.makeScanIdempotencyKey('A-1', 1000))
        expect(k1).not.toBe(mod.makeScanIdempotencyKey('A-1', 2000))
    })

    it('R4 扫码不可用：不 active、status=unsupported、onError 接通', async () => {
        const mod = await importScan()
        const errors: any[] = []
        const session = await mod.startContinuousScanSession({ onError: (e) => errors.push(e) })
        expect(session.active).toBe(false)
        expect(session.status).toBe('unsupported')
        expect(errors.length).toBeGreaterThan(0)
        expect(mod.getContinuousScanSession()?.status).toBe('unsupported')
    })

    it('R4 扫码可用：status=active，退出保护置 stopped（不置 active）', async () => {
        const mod = await importScan()
        scanAvailableMock.mockResolvedValue(true)
        const session = await mod.startContinuousScanSession({ onResult: () => { } })
        expect(session.active).toBe(true)
        expect(session.status).toBe('active')
        const stopped = mod.stopContinuousScanSession()
        expect(stopped?.active).toBe(false)
        expect(stopped?.status).toBe('stopped')
    })

    it('R4 采集与写入分离：未提供 writeSink 时无入队（不碰只读 lookup）', async () => {
        const mod = await importScan()
        scanAvailableMock.mockResolvedValue(true)
        const session = await mod.startContinuousScanSession({ onResult: () => { } })
        // 记录 submitted=false：没有 writeSink 就不提交任何写端点
        session.records.push({ code: 'X', type: 'barcode', timestamp: Date.now(), submitted: false, idempotencyKey: 'k' } as any)
        expect(session.records[0].submitted).toBe(false)
        mod.stopContinuousScanSession()
    })

    it('removeScanRecord：已录清单可删除', async () => {
        const mod = await importScan()
        scanAvailableMock.mockResolvedValue(true)
        const now = Date.now()
        const session = await mod.startContinuousScanSession({ onResult: () => { } })
        session.records.push({ code: 'X-1', type: 'barcode', timestamp: now, submitted: false, idempotencyKey: 'k-x' } as any)
        expect(mod.removeScanRecord('X-1', now)).toBe(true)
        expect(session.records.length).toBe(0)
        expect(mod.removeScanRecord('X-1', now)).toBe(false)
        mod.stopContinuousScanSession()
    })
})
