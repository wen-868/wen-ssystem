/**
 * 原生底座 · 离线队列（MS-MOB-NATIVE-FOUNDATION-01）
 *
 * 驱动 `src/native/offline-queue.ts` 的真实逻辑：幂等入队、断网/恢复/重复提交、
 * 冲突与失败重试，不 mock 登录、不注入 token，所有写请求走统一请求层。
 *
 * 构造 uni 运行时 stub，动态 import 离线队列模块后直接调用导出函数，
 * 以内存模拟存储代替 uni.setStorageSync/getStorageSync。
 *
 * 反测面（门必须能红）：
 *  ① 离线队列重复提交造成双写必须红：
 *     “幂等入队：相同 idempotencyKey 只保留一份，不重复入队” ⇒ 摘掉去重逻辑必红。
 *  ② flush 重复提交造成双写必须红：
 *     同一条目 done 后从队列移除；再 flush 不得重复执行该条目 ⇒ 摘掉移除逻辑必红。
 *  ③ 409 冲突必须标记 conflict 而不自动重试 ⇒ 摘掉 conflict 分支必红。
 *  ④ 超过 maxAttempts 必须标记 failed 而不再重试 ⇒ 摘掉 attempts 计数逻辑必红。
 *  ⑤ resetToPending 必须把 failed/conflict 重置为 pending ⇒ 摘掉重置逻辑必红。
 */
import { describe, it, expect, beforeEach, afterEach, vi } from 'vitest'

interface StorageStub {
  map: Map<string, string>
  getItem: (key: string) => string | null
  setItem: (key: string, value: string) => void
  removeItem: (key: string) => void
  clear: () => void
}

function createStorageStub(): StorageStub {
  const map = new Map<string, string>()
  return {
    map,
    getItem: (key: string) => map.get(key) ?? null,
    setItem: (key: string, value: string) => { map.set(key, value) },
    removeItem: (key: string) => { map.delete(key) },
    clear: () => { map.clear() }
  }
}

function makeUni(storage: StorageStub) {
  return {
    getStorageSync: vi.fn((key: string) => storage.getItem(key) ?? ''),
    setStorageSync: vi.fn((key: string, value: string) => { storage.setItem(key, value) }),
    removeStorageSync: vi.fn((key: string) => { storage.removeItem(key) })
  }
}

async function importOfflineQueue(storage: StorageStub) {
  vi.resetModules()
  vi.stubGlobal('uni', makeUni(storage) as any)
  return await import('../src/native/offline-queue')
}

describe('离线队列 · 幂等入队与去重', () => {
  let storage: StorageStub
  beforeEach(async () => { storage = createStorageStub() })
  afterEach(() => { vi.unstubAllGlobals(); vi.restoreAllMocks() })

  it('① 幂等入队：相同 idempotencyKey 只保留一份，不重复入队', async () => {
    const mod = await importOfflineQueue(storage)
    const r1 = mod.enqueue({ idempotencyKey: 'k-1', url: '/api/a', method: 'POST', payload: { x: 1 } })
    const r2 = mod.enqueue({ idempotencyKey: 'k-1', url: '/api/a', method: 'POST', payload: { x: 2 } })
    expect(r1.ok).toBe(true)
    expect(r2.ok).toBe(true)
    // 条目只有一份，第二次入队不覆盖 payload（保持不变）
    expect(r2.data.payload).toEqual({ x: 1 })
    expect(mod.listQueue().length).toBe(1)
    expect(mod.pendingCount()).toBe(1)
  })

  it('不同 idempotencyKey 可并列入队', async () => {
    const mod = await importOfflineQueue(storage)
    mod.enqueue({ idempotencyKey: 'k-a', url: '/api/a', method: 'POST', payload: {} })
    mod.enqueue({ idempotencyKey: 'k-b', url: '/api/b', method: 'POST', payload: {} })
    expect(mod.listQueue().length).toBe(2)
    expect(mod.pendingCount()).toBe(2)
  })

  it('入队后持久化，重新加载仍可读取', async () => {
    const mod = await importOfflineQueue(storage)
    mod.enqueue({ idempotencyKey: 'k-persist', url: '/api/c', method: 'POST', payload: {} })
    // 模拟模块重新加载（uni storage 未变）
    const mod2 = await importOfflineQueue(storage)
    expect(mod2.listQueue().length).toBe(1)
    expect(mod2.listQueue()[0].idempotencyKey).toBe('k-persist')
  })
})

describe('离线队列 · 状态机：conflict / failed / retry / done', () => {
  let storage: StorageStub
  beforeEach(async () => { storage = createStorageStub() })
  afterEach(() => { vi.unstubAllGlobals(); vi.restoreAllMocks() })

  it('② markConflict：409 条目标记 conflict，不自动重试，flush 时跳过', async () => {
    const mod = await importOfflineQueue(storage)
    mod.enqueue({ idempotencyKey: 'k-conf', url: '/api/a', method: 'POST', payload: {} })
    const r = mod.markConflict('k-conf')
    expect(r.ok).toBe(true)
    expect(mod.listQueue()[0].status).toBe('conflict')
    expect(mod.pendingCount()).toBe(0) // conflict 不计入 pending
    // flush 跳过 conflict 条目
    const results = await mod.flush()
    expect(results.length).toBe(0)
    expect(mod.listQueue()[0].status).toBe('conflict') // 仍保留，等待用户确认
  })

  it('② markFailed：达到 maxAttempts 后标记 failed，不再自动重试', async () => {
    const mod = await importOfflineQueue(storage)
    mod.enqueue({ idempotencyKey: 'k-fail', url: '/api/a', method: 'POST', payload: {}, maxAttempts: 1 })
    // 直接标记 failed（模拟 flush 内部达到 maxAttempts 后的行为）
    const r = mod.markFailed('k-fail', '网络超时')
    expect(r.ok).toBe(true)
    expect(mod.listQueue()[0].status).toBe('failed')
    expect(mod.listQueue()[0].lastError).toBe('网络超时')
    expect(mod.pendingCount()).toBe(0)
  })

  it('② resetToPending：把 failed/conflict 重置为 pending，供人工恢复后重新提交', async () => {
    const mod = await importOfflineQueue(storage)
    mod.enqueue({ idempotencyKey: 'k-reset', url: '/api/a', method: 'POST', payload: {} })
    mod.markFailed('k-reset', '先前失败')
    expect(mod.listQueue()[0].status).toBe('failed')
    const r = mod.resetToPending('k-reset')
    expect(r.ok).toBe(true)
    expect(mod.listQueue()[0].status).toBe('pending')
    expect(mod.listQueue()[0].attempts).toBe(0)
    expect(mod.listQueue()[0].lastError).toBeUndefined()
    expect(mod.pendingCount()).toBe(1)
  })

  it('② queueHealth：聚合各状态条目数与最旧 pending 年龄', async () => {
    const mod = await importOfflineQueue(storage)
    mod.enqueue({ idempotencyKey: 'k-1', url: '/api/a', method: 'POST', payload: {}, enqueuedAt: 1000 })
    mod.enqueue({ idempotencyKey: 'k-2', url: '/api/b', method: 'POST', payload: {}, enqueuedAt: 2000 })
    mod.markConflict('k-2')
    const h = mod.queueHealth()
    expect(h.total).toBe(2)
    expect(h.pending).toBe(1)
    expect(h.conflict).toBe(1)
    expect(h.oldestPendingAgeMs).toBeGreaterThan(0)
  })
})

describe('离线队列 · flush 与重复提交防护', () => {
  let storage: StorageStub
  beforeEach(async () => { storage = createStorageStub() })
  afterEach(() => { vi.unstubAllGlobals(); vi.restoreAllMocks() })

  it('③ flush：ok 条目从队列移除，不再重复执行（防双写）', async () => {
    vi.resetModules()
    vi.stubGlobal('uni', makeUni(storage) as any)
    const mod = await import('../src/native/offline-queue')
    mod.enqueue({ idempotencyKey: 'k-ok', url: '/api/a', method: 'POST', payload: {} })
    const exec = await import('../src/native/request-bridge')
    const spy = vi.spyOn(exec, 'executeQueuedWrite').mockResolvedValue({ status: 'ok' })
    const results = await mod.flush()
    expect(results.length).toBe(1)
    expect(results[0].outcome.status).toBe('ok')
    expect(mod.listQueue().length).toBe(0) // done 后从队列移除
    // 再次 flush 不得重复执行（队列已空）
    const results2 = await mod.flush()
    expect(results2.length).toBe(0)
    expect(spy).toHaveBeenCalledTimes(1)
    spy.mockRestore()
  })

  it('③ flush：permanent（401/403/400/422）标记 failed，不再自动重试', async () => {
    vi.resetModules()
    vi.stubGlobal('uni', makeUni(storage) as any)
    const mod = await import('../src/native/offline-queue')
    mod.enqueue({ idempotencyKey: 'k-perm', url: '/api/a', method: 'POST', payload: {} })
    const exec = await import('../src/native/request-bridge')
    vi.spyOn(exec, 'executeQueuedWrite').mockResolvedValue({ status: 'permanent', message: '400', code: '400' })
    const results = await mod.flush()
    expect(results[0].outcome.status).toBe('permanent')
    expect(mod.listQueue()[0].status).toBe('failed')
    expect(mod.pendingCount()).toBe(0)
  })

  it('④ flush：retry 达 maxAttempts 后标记 failed，未达则保持 retry', async () => {
    vi.resetModules()
    vi.stubGlobal('uni', makeUni(storage) as any)
    const mod = await import('../src/native/offline-queue')
    mod.enqueue({ idempotencyKey: 'k-retry', url: '/api/a', method: 'POST', payload: {}, maxAttempts: 2 })
    const exec = await import('../src/native/request-bridge')
    vi.spyOn(exec, 'executeQueuedWrite').mockResolvedValue({ status: 'retry', message: 'timeout' })
    // 第 1 次 flush：attempts=1，保持 retry
    await mod.flush()
    expect(mod.listQueue()[0].status).toBe('retry')
    expect(mod.listQueue()[0].attempts).toBe(1)
    // 第 2 次 flush：attempts=2 达 maxAttempts，标记 failed
    await mod.flush()
    expect(mod.listQueue()[0].status).toBe('failed')
    expect(mod.listQueue()[0].attempts).toBe(2)
    expect(mod.pendingCount()).toBe(0)
  })

  it('⑤ flush：conflict（409）标记 conflict，不自动重试，条目保留', async () => {
    vi.resetModules()
    vi.stubGlobal('uni', makeUni(storage) as any)
    const mod = await import('../src/native/offline-queue')
    mod.enqueue({ idempotencyKey: 'k-conf2', url: '/api/a', method: 'POST', payload: {} })
    const exec = await import('../src/native/request-bridge')
    vi.spyOn(exec, 'executeQueuedWrite').mockResolvedValue({ status: 'conflict', message: '409', code: '409' })
    const results = await mod.flush()
    expect(results[0].outcome.status).toBe('conflict')
    expect(mod.listQueue()[0].status).toBe('conflict')
    expect(mod.listQueue()[0].code).toBe('409')
    expect(mod.pendingCount()).toBe(0) // conflict 不计入 pending
  })

  // ———————— R5 返工新增 ————————
  it('R5 并发 flush 串行锁：两次并发 flush 不得对同一条目双发', async () => {
    vi.resetModules()
    vi.stubGlobal('uni', makeUni(storage) as any)
    const mod = await import('../src/native/offline-queue')
    mod.enqueue({ idempotencyKey: 'k-concurrent', url: '/api/a', method: 'POST', payload: {} })
    const exec = await import('../src/native/request-bridge')
    // 第一条执行器挂起，制造 in-flight 窗口
    let release: (v: any) => void = () => { }
    const gate = new Promise((r) => { release = r })
    const spy = vi.spyOn(exec, 'executeQueuedWrite').mockImplementation(async () => {
      await gate
      return { status: 'ok' }
    })
    const first = mod.flush() // 启动但被 gate 挂起
    await new Promise((r) => setTimeout(r, 10))
    expect(mod.isFlushing()).toBe(true)
    const second = await mod.flush() // 并发第二次 ⇒ 应被锁跳过
    expect(second.length).toBe(0)
    expect(spy).toHaveBeenCalledTimes(1) // 只有一次真实执行 ⇒ 无双发
    release(undefined)
    const firstResults = await first
    expect(firstResults.length).toBe(1)
    expect(mod.isFlushing()).toBe(false)
    expect(mod.listQueue().length).toBe(0)
    spy.mockRestore()
  })

  it('R5 敏感 payload 拒绝：token/口令/csrf 字段明文落盘前 fail-closed', async () => {
    const mod = await importOfflineQueue(storage)
    expect(mod.assertNoSensitivePayload({ token: 'x' }).ok).toBe(false)
    expect(mod.assertNoSensitivePayload({ password: 'x' }).ok).toBe(false)
    expect(mod.assertNoSensitivePayload({ nested: { csrf: 'x' } }).ok).toBe(false)
    expect(mod.assertNoSensitivePayload({ billNo: 'XS1', amount: 1 }).ok).toBe(true)
    const r = mod.enqueue({ idempotencyKey: 'k-sensitive', url: '/api/a', method: 'POST', payload: { token: 'x' } })
    expect(r.ok).toBe(false)
    expect((r as any).failure.code).toBe('sensitive-payload')
    expect(mod.listQueue().length).toBe(0) // 未入队
  })

  it('R5 幂等头契约边界：serverVerified=false（本地不双发 ≠ 服务端幂等已验证）', async () => {
    const mod = await importOfflineQueue(storage)
    const contract = mod.idempotencyContract()
    expect(contract.header).toBe('X-Idempotency-Key')
    expect(contract.serverVerified).toBe(false)
    expect(contract.note).toContain('服务端幂等')
  })
})
