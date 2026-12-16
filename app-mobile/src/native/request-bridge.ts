/**
 * 原生底座 · 请求层统一入口（MS-MOB-NATIVE-FOUNDATION-01）
 *
 * 现状：`src/api/request.ts` 已提供三头/CSRF/租户/401 GET-only 重试/错误语义分类。
 * 本文件不改其实现，只收口原生底座调用面，并提供离线队列的"真实写请求执行器"：
 *  - 所有写请求经 `request()` 统一入口（禁止在原生模块直接调 uni.request）；
 *  - 离线队列条目以 `X-Idempotency-Key` 携带稳定幂等键（每次重试传同一个 key）；
 *  - 队列执行失败按 401/403/400|422 → 不可自动重试；409 → 冲突；其余 → 可重试。
 */
import { request, get, post, put, del, buildJsonHeaders, buildSecureHeaders, classifyApiError } from '@/api/request'
import type { OfflineQueueExecutorOutcome, OfflineQueueItem } from './offline-queue'
import { describeUnknownError } from './contracts'

export { request, get, post, put, del, buildJsonHeaders, buildSecureHeaders, classifyApiError }

export const IDEMPOTENCY_HEADER = 'X-Idempotency-Key'

export interface NativeRequestErrorShape {
    statusCode?: number
    kind?: string
    message?: string
}

function statusCodeOf(err: unknown): number | undefined {
    if (!err || typeof err !== 'object') return undefined
    const code = (err as Record<string, unknown>).statusCode
    return typeof code === 'number' ? code : undefined
}

/**
 * 执行一条离线队列写请求。
 * 不抛错：把结果归一成队列可消费的 ok / retry / conflict / permanent。
 * 调用方必须在恢复联网后再调用，且同一条目每次重试携带同一幂等键。
 */
export async function executeQueuedWrite(item: Readonly<OfflineQueueItem>): Promise<OfflineQueueExecutorOutcome> {
    try {
        await request({
            url: item.url,
            method: item.method,
            data: item.payload,
            header: { [IDEMPOTENCY_HEADER]: item.idempotencyKey },
            silent: true
        })
        return { status: 'ok' }
    } catch (err) {
        const statusCode = statusCodeOf(err)
        const message = describeUnknownError(err, '请求失败，请稍后重试')
        if (statusCode === 409) {
            return { status: 'conflict', message: '数据已被其他操作修改，请刷新后确认', code: '409' }
        }
        if (statusCode === 401) {
            return { status: 'permanent', message: '登录已过期，请重新登录后手动重试', code: '401' }
        }
        if (statusCode === 403) {
            return { status: 'permanent', message: '当前账号没有该操作权限', code: '403' }
        }
        if (statusCode === 400 || statusCode === 422) {
            return { status: 'permanent', message, code: String(statusCode) }
        }
        return { status: 'retry', message, code: statusCode === undefined ? undefined : String(statusCode) }
    }
}

/** 生成可直接交给离线队列 `flush()` 的执行器（真实走统一请求层） */
export function createQueuedWriteExecutor(): (item: Readonly<OfflineQueueItem>) => Promise<OfflineQueueExecutorOutcome> {
    return executeQueuedWrite
}