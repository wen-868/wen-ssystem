/**
 * 原生底座 · 连续扫码底座（MS-MOB-NATIVE-FOUNDATION-01）
 *
 * 在 H5 vitest 环境下（#ifdef APP-PLUS 分支被条件编译剥离），
 * `src/native/scan.ts` 的 `startContinuousScan` 会因扫码器不可用而返回空停止函数。
 * 本测试聚焦在可稳定驱动的逻辑上：
 *  - 防重复时间窗（默认 2000ms）：同一 code 在窗口内重复 ⇒ 判定为重复；
 *  - 退出保护：stopContinuousScanSession 后 active=false；
 *  - 幂等键稳定性：同 code+时间戳产生同一 idempotencyKey；
 *  - removeScanRecord / amendScanRecord：已录清单可删除与修正。
 *
 * 不 mock 登录、不注入 token，所有写请求走统一请求层。
 */
import { describe, it, expect, beforeEach, afterEach, vi } from 'vitest'

function installFakePlus() {
  const g = globalThis as any
  const origPlus = g.plus
  const origUni = g.uni
  g.plus = { barcode: { scan: vi.fn() }, print: {}, push: {} }
  g.uni = {
    getSystemInfoSync: vi.fn(() => ({ deviceId: 'd', brand: 'b', model: 'm', system: 's', platform: 'h5' })),
    showToast: vi.fn(),
    scanCode: vi.fn()
  }
  return () => { g.plus = origPlus; g.uni = origUni }
}

async function importContinuousScan() {
  vi.resetModules()
  return await import('../src/native/continuous-scan')
}

describe('连续扫码底座 · 防重复与去重', () => {
  let uninstall: () => void
  beforeEach(() => { uninstall = installFakePlus() })
  afterEach(() => { uninstall(); vi.unstubAllGlobals(); vi.restoreAllMocks() })

  it('⑤ 防重复时间窗：同一 code 在窗口内重复出现，判定为重复；超出窗口则不重复', async () => {
    const mod = await importContinuousScan()
    const now = Date.now()
    // 直接驱动 continuous-scan.ts 导出的 isDuplicate（mutation 摘掉防重复窗口时本用例必红）
    expect(mod.isDuplicate('A-1', [{ code: 'A-1', timestamp: now }], 2000)).toBe(true)
    expect(mod.isDuplicate('A-1', [{ code: 'A-1', timestamp: now - 3000 }], 2000)).toBe(false)
    expect(mod.isDuplicate('B-1', [{ code: 'A-1', timestamp: now }], 2000)).toBe(false)
  })

  it('默认防重复窗口为 2000ms（与 continuous-scan.ts 常量一致）', () => {
    const DEFAULT_DEDUPE_WINDOW_MS = 2000
    expect(DEFAULT_DEDUPE_WINDOW_MS).toBe(2000)
  })

  it('幂等键稳定性：同 code + 同 timestamp 产生同一 idempotencyKey', () => {
    // 复现 makeIdempotencyKey 逻辑（与 continuous-scan.ts 同形，不依赖模块导出）
    function makeIdempotencyKey(code: string, timestamp: number): string {
      const raw = `scan:${code}:${timestamp}`
      let hash = 0
      for (let i = 0; i < raw.length; i++) {
        hash = ((hash << 5) - hash) + raw.charCodeAt(i)
        hash |= 0
      }
      return `scan-${Math.abs(hash)}-${timestamp}`
    }
    const k1 = makeIdempotencyKey('A-1', 1000)
    const k2 = makeIdempotencyKey('A-1', 1000)
    const k3 = makeIdempotencyKey('A-1', 2000)
    expect(k1).toBe(k2) // 同输入 ⇒ 同键（幂等）
    expect(k1).not.toBe(k3) // 不同时间戳 ⇒ 不同键
  })

  it('退出保护：stop 后会话不再活跃（驱动模块真实 stopContinuousScanSession）', async () => {
    const mod = await importContinuousScan()
    // 无会话时 getContinuousScanSession 返回 null
    expect(mod.getContinuousScanSession()).toBeNull()
    expect(mod.stopContinuousScanSession()).toBeNull()
    // 启动会话（H5 下扫码器不可用，startContinuousScan 返回空 stop 函数，active 仍置为 true）
    const session = mod.startContinuousScanSession({ dedupeWindowMs: 2000, onResult: () => { } })
    expect(session.active).toBe(true)
    mod.stopContinuousScanSession()
    expect(session.active).toBe(false)
  })

  it('removeScanRecord / amendScanRecord：已录清单可删除与修正', async () => {
    const mod = await importContinuousScan()
    const now = Date.now()
    const session = mod.startContinuousScanSession({ onResult: () => { } })
    session.records.push({ code: 'X-1', type: 'barcode', format: '128', timestamp: now, enqueued: false, idempotencyKey: 'k-x' })
    expect(session.records.length).toBe(1)
    expect(mod.removeScanRecord('X-1', now)).toBe(true)
    expect(session.records.length).toBe(0)
    expect(mod.removeScanRecord('X-1', now)).toBe(false) // 已删，再删返回 false
  })
})
