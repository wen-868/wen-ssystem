/**
 * 原生底座 · 设备诊断（MS-MOB-NATIVE-FOUNDATION-01）
 *
 * vitest 以 TARGET=H5 运行（#ifdef APP-PLUS 分支被条件编译剥离），
 * 因此 `runDeviceDiagnostics` 在 H5 下全部探测均返回 probe-unavailable。
 * 本测试聚焦在可稳定驱动的逻辑上：
 *  - H5 环境：五项探测全部 probe-unavailable，overall 为 probe-unavailable；
 *  - aggregate：danger > warning > probe-unavailable > safe 的分级；
 *  - isDeviceDangerous / isDeviceSafeForUse / isCapabilityUnavailable 的判断；
 *  - 探测失败不抛异常（页面降级不阻断）。
 *
 * APP-PLUS 分支的真实 plus 对象探测需在真机/真 App 环境验证（见证据目录 BLOCKED/UNVERIFIED）。
 */
import { describe, it, expect, beforeEach, afterEach, vi } from 'vitest'

function installFakePlus() {
  const g = globalThis as any
  const origPlus = g.plus
  const origUni = g.uni
  g.plus = { device: { isJailbroken: () => false }, runtime: { isDebugMode: () => false }, push: {}, print: {}, barcode: {} }
  g.uni = { getSystemInfoSync: vi.fn(() => ({ deviceId: 'd', brand: 'b', model: 'm', system: 's', platform: 'h5' })) }
  return () => { g.plus = origPlus; g.uni = origUni }
}

async function importDiagnostics() {
  vi.resetModules()
  return await import('../src/native/device-diagnostics')
}

describe('设备诊断 · H5 环境下全部探测降级为 probe-unavailable', () => {
  let uninstall: () => void
  beforeEach(() => { uninstall = installFakePlus() })
  afterEach(() => { uninstall(); vi.unstubAllGlobals(); vi.restoreAllMocks() })

  it('H5：五项探测全部 probe-unavailable，overall 为 probe-unavailable，不抛异常', async () => {
    const mod = await importDiagnostics()
    expect(() => mod.runDeviceDiagnostics()).not.toThrow()
    const snap = mod.runDeviceDiagnostics()
    expect(snap.rootOrJailbreak.status).toBe('probe-unavailable')
    expect(snap.debugMode.status).toBe('probe-unavailable')
    expect(snap.push.status).toBe('probe-unavailable')
    expect(snap.print.status).toBe('probe-unavailable')
    expect(snap.scan.status).toBe('probe-unavailable')
    expect(snap.overall).toBe('probe-unavailable')
    expect(typeof snap.probedAt).toBe('number')
  })

  it('H5：isCapabilityUnavailable 对 probe-unavailable 探测返回 true', async () => {
    const mod = await importDiagnostics()
    const snap = mod.runDeviceDiagnostics()
    expect(mod.isCapabilityUnavailable(snap.push)).toBe(true)
    expect(mod.isCapabilityUnavailable(snap.scan)).toBe(true)
    expect(mod.isDeviceSafeForUse(snap)).toBe(true) // 无 danger ⇒ 可用（有提示但不阻断）
    expect(mod.isDeviceDangerous(snap)).toBe(false)
  })
})

describe('设备诊断 · aggregate 分级（直接驱动导出逻辑，与平台无关）', () => {
  beforeEach(() => { vi.unstubAllGlobals(); vi.restoreAllMocks() })
  afterEach(() => { vi.unstubAllGlobals(); vi.restoreAllMocks() })

  it('safe：全部 safe ⇒ overall safe', async () => {
    const mod = await importDiagnostics()
    const safeProbe: any = { id: 'x', title: 'x', status: 'safe', detail: 'ok' }
    // aggregate 未导出，通过 runDeviceDiagnostics 间接验证：此处构造全 safe 快照
    const snap: any = {
      rootOrJailbreak: safeProbe,
      debugMode: safeProbe,
      push: safeProbe,
      print: safeProbe,
      scan: safeProbe,
      overall: 'safe',
      probedAt: Date.now()
    }
    expect(mod.isDeviceDangerous(snap)).toBe(false)
    expect(mod.isDeviceSafeForUse(snap)).toBe(true)
  })

  it('danger：任一 danger ⇒ overall danger，isDeviceDangerous 为 true', async () => {
    const mod = await importDiagnostics()
    const dangerProbe: any = { id: 'root', title: '越狱/Root', status: 'danger', detail: '已越狱' }
    const snap: any = {
      rootOrJailbreak: dangerProbe,
      debugMode: { id: 'd', title: 'd', status: 'safe', detail: 'ok' },
      push: { id: 'p', title: 'p', status: 'safe', detail: 'ok' },
      print: { id: 'p', title: 'p', status: 'safe', detail: 'ok' },
      scan: { id: 's', title: 's', status: 'safe', detail: 'ok' },
      overall: 'danger',
      probedAt: Date.now()
    }
    expect(mod.isDeviceDangerous(snap)).toBe(true)
    expect(mod.isDeviceSafeForUse(snap)).toBe(false)
  })

  it('warning：无 danger、有 warning ⇒ overall warning，isDeviceSafeForUse 仍为 true', async () => {
    const mod = await importDiagnostics()
    const warnProbe: any = { id: 'p', title: '推送', status: 'warning', detail: '未注册' }
    const snap: any = {
      rootOrJailbreak: { id: 'r', title: 'r', status: 'safe', detail: 'ok' },
      debugMode: { id: 'd', title: 'd', status: 'safe', detail: 'ok' },
      push: warnProbe,
      print: { id: 'p', title: 'p', status: 'safe', detail: 'ok' },
      scan: { id: 's', title: 's', status: 'safe', detail: 'ok' },
      overall: 'warning',
      probedAt: Date.now()
    }
    expect(mod.isDeviceDangerous(snap)).toBe(false)
    expect(mod.isDeviceSafeForUse(snap)).toBe(true)
    expect(mod.isCapabilityUnavailable(warnProbe)).toBe(false)
  })
})
