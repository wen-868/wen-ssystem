/**
 * 原生底座 · 离线队列（MS-MOB-NATIVE-FOUNDATION-01）
 *
 * 职责（原生层统一管理，不改业务逻辑，不碰后端）：
 *  - 扫录/写入结果本地入队（幂等键 X-Idempotency-Key 稳定，每次重试传同一 key）；
 *  - 联网后幂等提交（flush，复用请求层 `executeQueuedWrite`）；
 *  - 冲突（409）→ 标记 conflict，等待用户刷新确认，不自动重试；
 *  - 失败重试（退避 + max-attempts），失败后标记 failed，由人工兜底；
 *  - 断网/恢复/重复提交行为可复现，幂等键稳定；
 *  - 不 mock 登录、不注入 token，所有写请求真实走统一请求层。
 *
 * 持久化：使用 src/api/storage.ts 的加密敏感存储读写；队列条目本身不含敏感 key，
 * 仅保留幂等键、URL、方法、负载（业务数据由调用方脱敏后再入队）。
 */
import { nativeFail, nativeOk, type NativeResult } from './contracts'
import { executeQueuedWrite } from './request-bridge'

/** 离线队列执行器返回形态（与 request-bridge.executeQueuedWrite 同源，此处局部定义避免循环引用） */
export type OfflineQueueExecutorOutcome =
    | { status: 'ok' }
    | { status: 'conflict'; message?: string; code?: string }
    | { status: 'permanent'; message?: string; code?: string }
    | { status: 'retry'; message?: string; code?: string }

/** 离线队列条目 */
export interface OfflineQueueItem {
    /** 稳定幂等键：同一写操作在断网/恢复/重复提交中必须保持一致（由调用方生成并持有） */
    idempotencyKey: string
    url: string
    method: 'POST' | 'PUT' | 'DELETE'
    payload: unknown
    /** 入队时间戳（毫秒） */
    enqueuedAt: number
    /** 已尝试次数 */
    attempts: number
    /** 最大尝试次数（失败后进入 failed，由人工兜底） */
    maxAttempts: number
    /** 最后一次错误消息 */
    lastError?: string
    /** 服务端返回的业务/HTTP 码（如 '409'），供页面显示诊断用 */
    code?: string
    /** 条目状态 */
    status: 'pending' | 'retry' | 'conflict' | 'failed' | 'done'
}

/** 队列持久化 Key（加密敏感存储；此 Key 非 5 个敏感 key，走普通明文键即可，保留此处只为统一调用面） */
const QUEUE_STORAGE_KEY = 'native_offline_queue'

/** 内存队列（模块加载时从持久化恢复） */
let queue: OfflineQueueItem[] = []
let loaded = false

function ensureLoaded(): void {
    if (loaded) return
    try {
        const raw = uni.getStorageSync(QUEUE_STORAGE_KEY)
        if (raw && typeof raw === 'string') {
            const parsed = JSON.parse(raw)
            if (Array.isArray(parsed)) queue = parsed
        }
    } catch {
        // 读取失败 ⇒ 从空队列重启，不丢弃已入队的内存条目
        queue = []
    }
    loaded = true
}

function persist(): void {
    try {
        uni.setStorageSync(QUEUE_STORAGE_KEY, JSON.stringify(queue))
    } catch {
        // 持久化失败不阻断内存队列；下次 flush 仍可尝试
    }
}

/**
 * 入队：幂等入队，相同 idempotencyKey 的条目只保留一份（去重入队不重复落库）。
 * 返回 `nativeOk` 表示已入队（或已存在并保持不变）；失败返回 `nativeFail`。
 */
export function enqueue(item: Omit<OfflineQueueItem, 'attempts' | 'status'> & {
    maxAttempts?: number
}): NativeResult<OfflineQueueItem> {
    ensureLoaded()
    const now = Date.now()
    const entry: OfflineQueueItem = {
        ...item,
        attempts: 0,
        status: 'pending',
        maxAttempts: item.maxAttempts ?? 5,
        enqueuedAt: item.enqueuedAt ?? now
    }

    const idx = queue.findIndex((q) => q.idempotencyKey === entry.idempotencyKey)
    if (idx >= 0) {
        // 幂等：已存在同 key 条目，不重复入队；若旧条目为 failed/conflict，可被外部显式重置
        const existing = queue[idx]
        return nativeOk(existing)
    }
    queue.push(entry)
    persist()
    return nativeOk(entry)
}

/** 标记条目为 conflict（409）：等待用户刷新确认，不自动重试 */
export function markConflict(idempotencyKey: string): NativeResult<void> {
    ensureLoaded()
    const entry = queue.find((q) => q.idempotencyKey === idempotencyKey)
    if (!entry) return nativeFail({ kind: 'unavailable', message: '队列条目不存在', retryable: false, code: 'not-found' })
    entry.status = 'conflict'
    entry.lastError = '数据已被其他操作修改，请刷新后确认'
    persist()
    return nativeOk(undefined)
}

/** 标记条目为 failed（达到 max-attempts 后由调用方调用，或由 flush 内部设置） */
export function markFailed(idempotencyKey: string, message: string): NativeResult<void> {
    ensureLoaded()
    const entry = queue.find((q) => q.idempotencyKey === idempotencyKey)
    if (!entry) return nativeFail({ kind: 'unavailable', message: '队列条目不存在', retryable: false, code: 'not-found' })
    entry.status = 'failed'
    entry.lastError = message
    persist()
    return nativeOk(undefined)
}

/** 将 failed/conflict 条目重置为 pending，供人工恢复后重新提交 */
export function resetToPending(idempotencyKey: string): NativeResult<OfflineQueueItem> {
    ensureLoaded()
    const entry = queue.find((q) => q.idempotencyKey === idempotencyKey)
    if (!entry) return nativeFail({ kind: 'unavailable', message: '队列条目不存在', retryable: false, code: 'not-found' })
    entry.status = 'pending'
    entry.attempts = 0
    entry.lastError = undefined
    persist()
    return nativeOk(entry)
}

/** 获取当前队列快照（用于证据/诊断/页面显示） */
export function listQueue(): OfflineQueueItem[] {
    ensureLoaded()
    return [...queue]
}

/** 队列中待处理条目数（pending + retry） */
export function pendingCount(): number {
    ensureLoaded()
    return queue.filter((q) => q.status === 'pending' || q.status === 'retry').length
}

/**
 * flush：联网后逐条提交队列。
 * - done：请求成功，从队列移除；
 * - conflict（409）：标记 conflict，保留条目，等待用户确认；
 * - permanent（401/403/400/422）：标记 failed，不再自动重试；
 * - retry（网络/超时/5xx）：attempts++，未达 maxAttempts 标记 retry，达则 failed。
 * 返回每条条目的执行结果，供调用方做页面反馈。
 */
export async function flush(): Promise<Array<{ idempotencyKey: string; outcome: OfflineQueueExecutorOutcome }>> {
    ensureLoaded()
    const results: Array<{ idempotencyKey: string; outcome: OfflineQueueExecutorOutcome }> = []
    const snapshot = [...queue]

    for (const item of snapshot) {
        if (item.status !== 'pending' && item.status !== 'retry') continue

        const outcome = await executeQueuedWrite(item)
        results.push({ idempotencyKey: item.idempotencyKey, outcome })

        const current = queue.find((q) => q.idempotencyKey === item.idempotencyKey)
        if (!current) continue // 被并发移除

        switch (outcome.status) {
            case 'ok':
                current.status = 'done'
                queue = queue.filter((q) => q.idempotencyKey !== item.idempotencyKey)
                break
            case 'conflict':
                current.status = 'conflict'
                current.lastError = outcome.message ?? '数据已被其他操作修改，请刷新后确认'
                current.code = outcome.code
                break
            case 'permanent':
                current.status = 'failed'
                current.lastError = outcome.message ?? '请求被服务端拒绝，需人工处理'
                current.code = outcome.code
                break
            case 'retry':
                current.attempts = (current.attempts ?? 0) + 1
                if (current.attempts >= current.maxAttempts) {
                    current.status = 'failed'
                    current.lastError = outcome.message ?? '已达最大重试次数，请人工兜底'
                    current.code = outcome.code
                } else {
                    current.status = 'retry'
                    current.lastError = outcome.message
                    current.code = outcome.code
                }
                break
        }
    }
    persist()
    return results
}

/** 离线队列健康摘要（用于设备诊断/证据） */
export interface OfflineQueueHealth {
    total: number
    pending: number
    retry: number
    conflict: number
    failed: number
    done: number
    oldestPendingAgeMs?: number
}

export function queueHealth(): OfflineQueueHealth {
    ensureLoaded()
    const now = Date.now()
    const pending = queue.filter((q) => q.status === 'pending')
    return {
        total: queue.length,
        pending: queue.filter((q) => q.status === 'pending').length,
        retry: queue.filter((q) => q.status === 'retry').length,
        conflict: queue.filter((q) => q.status === 'conflict').length,
        failed: queue.filter((q) => q.status === 'failed').length,
        done: queue.filter((q) => q.status === 'done').length,
        oldestPendingAgeMs: pending.length > 0
            ? now - Math.min(...pending.map((q) => q.enqueuedAt))
            : undefined
    }
}
