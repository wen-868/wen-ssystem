/**
 * ZXForm 离线层 · outbox 同步状态机
 *
 * - 稳定幂等键：同租户+动作+实体+负载（键顺序无关）→ 同键；
 * - 同键入队去重：已存在则不再插入（本地不双发）；
 * - 串行 flush：同一数据库实例的并发 flush 串行执行，且发送前把状态原子置为 sending；
 * - 重试/退避：网络/超时/5xx 按指数退避重试，达到上限标 failed（不丢弃）；
 * - 409 → conflict（保存服务端快照，不自动重试）；401/403 → failed（保留本地数据）；
 * - 人工重置：failed/conflict 可由调用方重置为 pending 后再 flush。
 *
 * 边界声明：以上均为客户端本地幂等/去重；服务端幂等未验证（OUTBOX_SERVER_IDEMPOTENCY_VERIFIED = false）。
 */
import { hashText, stableStringify } from '../../zxform/core/registry'
import { LocalDbError, type LocalDatabase } from '../db/types'
import { assertNoLocalSecrets, assertTenantId } from '../session-scope'
import { getOutboxRow, insertOutboxRow, listOutboxRows, updateOutboxRow, type OutboxRow, type OutboxStatus } from '../repositories/outbox-repo'
import { recordConflict, upsertIdMap } from '../repositories/sync-repo'

/** 明确边界：服务端幂等未在本卡验证 */
export const OUTBOX_SERVER_IDEMPOTENCY_VERIFIED = false
export const DEFAULT_MAX_ATTEMPTS = 5
export const DEFAULT_RETRY_BASE_DELAY = 1000
export const DEFAULT_RETRY_MAX_DELAY = 60000

export interface OutboxOperationInput {
    tenantId: string
    action: string
    entityType: string
    entityId: string
    payload: Record<string, unknown>
}

export type OutboxFailureKind = 'network' | 'timeout' | 'server' | 'conflict' | 'auth' | 'validation'

export type OutboxTransportOutcome =
    | { ok: true; serverNo?: string; serverId?: string; rowVersion?: number }
    | {
          ok: false
          kind: OutboxFailureKind
          message?: string
          conflictCode?: string
          serverVersion?: string
          serverSnapshot?: unknown
      }

export type OutboxTransport = (row: OutboxRow) => OutboxTransportOutcome | Promise<OutboxTransportOutcome>

export interface OutboxFlushReport {
    attempted: number
    succeeded: number
    retried: number
    failed: number
    conflicts: number
    skipped: number
    items: Array<{ idempotencyKey: string; outcome: string; status: OutboxStatus }>
}

/** 稳定幂等键：同输入（负载键顺序无关）恒定；不同负载不同键 */
export function makeStableIdempotencyKey(input: OutboxOperationInput): string {
    const tenantId = assertTenantId(input?.tenantId)
    if (!input.action || !input.entityType || !input.entityId) {
        throw new LocalDbError('INVALID_TENANT', 'outbox 操作缺少 action/entityType/entityId')
    }
    const material = stableStringify({
        tenantId,
        action: input.action,
        entityType: input.entityType,
        entityId: input.entityId,
        payload: input.payload ?? {},
    })
    return `zx-op-${hashText(material)}`
}

function clonePayload(payload: unknown): Record<string, unknown> {
    if (!payload || typeof payload !== 'object' || Array.isArray(payload)) return {}
    return JSON.parse(JSON.stringify(payload)) as Record<string, unknown>
}

export interface EnqueueResult {
    inserted: boolean
    idempotencyKey: string
    row: OutboxRow
}

/**
 * 入队：相同幂等键已存在则直接返回已有行（inserted=false），不重复入队、不覆盖已有状态。
 * 负载中的认证秘密字段一律拒绝入 SQLite。
 */
export async function enqueueOutbox(
    db: LocalDatabase,
    operation: OutboxOperationInput,
    options: { now?: Date; idempotencyKey?: string } = {},
): Promise<EnqueueResult> {
    const tenantId = assertTenantId(operation.tenantId)
    assertNoLocalSecrets(operation.payload)
    // 销售单等需要“按 clientId 稳定、与内容无关”的幂等键时可显式传入；
    // 不传则维持通用 makeStableIdempotencyKey（含 payload）行为，商品 outbox 不受影响。
    const idempotencyKey = options.idempotencyKey || makeStableIdempotencyKey({ ...operation, tenantId })
    const existing = await getOutboxRow(db, tenantId, idempotencyKey)
    if (existing) return { inserted: false, idempotencyKey, row: existing }
    const nowIso = (options.now ?? new Date()).toISOString()
    const row: OutboxRow = {
        idempotencyKey,
        tenantId,
        action: operation.action,
        entityType: operation.entityType,
        entityId: operation.entityId,
        payload: clonePayload(operation.payload),
        status: 'pending',
        attempts: 0,
        nextRetryAt: null,
        lastError: null,
        errorCode: null,
        serverNo: null,
        serverId: null,
        createdAt: nowIso,
        updatedAt: nowIso,
    }
    const inserted = await insertOutboxRow(db, row)
    const stored = (await getOutboxRow(db, tenantId, idempotencyKey)) || row
    return { inserted, idempotencyKey, row: stored }
}

// 同一数据库实例的 flush 串行链
const flushChains = new WeakMap<object, Promise<void>>()

function retryDelay(attempts: number, baseDelay: number, maxDelay: number): number {
    const exponent = Math.max(0, attempts - 1)
    return Math.min(maxDelay, baseDelay * Math.pow(2, exponent))
}

/**
 * 串行 flush：同一数据库实例并发调用会按调用顺序串联执行（不双发）。
 * 只处理 pending 且到期（nextRetryAt 为空或 <= now）的行。
 */
export async function flushOutbox(
    db: LocalDatabase,
    transport: OutboxTransport,
    options: {
        tenantId: string
        now?: Date
        maxAttempts?: number
        baseDelay?: number
        maxDelay?: number
        actions?: string[]
    },
): Promise<OutboxFlushReport> {
    const tenantId = assertTenantId(options?.tenantId)
    const previous = flushChains.get(db) ?? Promise.resolve()
    const task = previous.then(
        () => runFlush(db, transport, { ...options, tenantId }),
        () => runFlush(db, transport, { ...options, tenantId }),
    )
    const tracked = task.then(
        () => undefined,
        () => undefined,
    )
    flushChains.set(db, tracked)
    try {
        return await task
    } finally {
        if (flushChains.get(db) === tracked) flushChains.delete(db)
    }
}

async function runFlush(
    db: LocalDatabase,
    transport: OutboxTransport,
    options: {
        tenantId: string
        now?: Date
        maxAttempts?: number
        baseDelay?: number
        maxDelay?: number
        actions?: string[]
    },
): Promise<OutboxFlushReport> {
    const tenantId = options.tenantId
    const now = options.now ?? new Date()
    const nowMs = now.getTime()
    const maxAttempts = Math.max(1, Math.floor(Number(options.maxAttempts ?? DEFAULT_MAX_ATTEMPTS)))
    const baseDelay = Math.max(0, Number(options.baseDelay ?? DEFAULT_RETRY_BASE_DELAY))
    const maxDelay = Math.max(baseDelay, Number(options.maxDelay ?? DEFAULT_RETRY_MAX_DELAY))
    const report: OutboxFlushReport = {
        attempted: 0,
        succeeded: 0,
        retried: 0,
        failed: 0,
        conflicts: 0,
        skipped: 0,
        items: [],
    }
    const pendingRows = await listOutboxRows(db, tenantId, ['pending'])
    const rows = options.actions && options.actions.length > 0
        ? pendingRows.filter((r) => options.actions!.includes(r.action))
        : pendingRows
    for (const listed of rows) {
        if (listed.nextRetryAt) {
            const dueMs = Date.parse(listed.nextRetryAt)
            if (Number.isFinite(dueMs) && dueMs > nowMs) {
                report.skipped += 1
                report.items.push({ idempotencyKey: listed.idempotencyKey, outcome: 'not_due', status: listed.status })
                continue
            }
        }
        // 发送前重新读取并原子置为 sending：即便外部重复触发也只发送一次
        const fresh = await getOutboxRow(db, tenantId, listed.idempotencyKey)
        if (!fresh || fresh.status !== 'pending') {
            report.skipped += 1
            report.items.push({ idempotencyKey: listed.idempotencyKey, outcome: 'not_pending', status: fresh?.status ?? 'failed' })
            continue
        }
        const updated = await updateOutboxRow(db, tenantId, fresh.idempotencyKey, { status: 'sending' })
        // 官方 executeSql 无 rowsAffected：更新后用真实查询回读确认已进入 sending，再发送
        const claimedRow = updated ? await getOutboxRow(db, tenantId, fresh.idempotencyKey) : null
        if (!claimedRow || claimedRow.status !== 'sending') {
            report.skipped += 1
            report.items.push({ idempotencyKey: fresh.idempotencyKey, outcome: 'claim_failed', status: claimedRow?.status ?? fresh.status })
            continue
        }
        report.attempted += 1
        let outcome: OutboxTransportOutcome
        try {
            outcome = await transport(fresh)
        } catch (error) {
            outcome = { ok: false, kind: 'network', message: error instanceof Error ? error.message : String(error) }
        }
        if (outcome && outcome.ok) {
            await updateOutboxRow(db, tenantId, fresh.idempotencyKey, {
                status: 'done',
                nextRetryAt: null,
                lastError: null,
                errorCode: null,
                serverNo: outcome.serverNo ?? null,
                serverId: outcome.serverId ?? null,
            })
            await upsertIdMap(db, tenantId, {
                entityType: fresh.entityType,
                clientId: fresh.entityId,
                serverId: outcome.serverId ?? null,
                serverNo: outcome.serverNo ?? null,
            })
            report.succeeded += 1
            report.items.push({ idempotencyKey: fresh.idempotencyKey, outcome: 'ok', status: 'done' })
            continue
        }
        const failure = outcome ?? { ok: false as const, kind: 'network' as const, message: 'transport 未返回结果' }
        if (failure.kind === 'conflict') {
            const conflictCode = failure.conflictCode || 'CONFLICT'
            await updateOutboxRow(db, tenantId, fresh.idempotencyKey, {
                status: 'conflict',
                nextRetryAt: null,
                lastError: failure.message ?? null,
                errorCode: conflictCode,
            })
            await recordConflict(db, tenantId, {
                idempotencyKey: fresh.idempotencyKey,
                conflictCode,
                message: failure.message,
                serverVersion: failure.serverVersion,
                serverSnapshot: failure.serverSnapshot,
            })
            report.conflicts += 1
            report.items.push({ idempotencyKey: fresh.idempotencyKey, outcome: 'conflict', status: 'conflict' })
            continue
        }
        if (failure.kind === 'auth' || failure.kind === 'validation') {
            await updateOutboxRow(db, tenantId, fresh.idempotencyKey, {
                status: 'failed',
                nextRetryAt: null,
                lastError: failure.message ?? null,
                errorCode: failure.kind === 'auth' ? 'AUTH' : 'VALIDATION',
            })
            report.failed += 1
            report.items.push({
                idempotencyKey: fresh.idempotencyKey,
                outcome: failure.kind,
                status: 'failed',
            })
            continue
        }
        // 网络/超时/5xx：重试 + 指数退避；达到上限标 failed（不丢弃）
        const attempts = fresh.attempts + 1
        if (attempts >= maxAttempts) {
            await updateOutboxRow(db, tenantId, fresh.idempotencyKey, {
                status: 'failed',
                attempts,
                nextRetryAt: null,
                lastError: failure.message ?? null,
                errorCode: 'MAX_ATTEMPTS',
            })
            report.failed += 1
            report.items.push({ idempotencyKey: fresh.idempotencyKey, outcome: 'max_attempts', status: 'failed' })
        } else {
            const delay = retryDelay(attempts, baseDelay, maxDelay)
            await updateOutboxRow(db, tenantId, fresh.idempotencyKey, {
                status: 'pending',
                attempts,
                nextRetryAt: new Date(nowMs + delay).toISOString(),
                lastError: failure.message ?? null,
                errorCode: failure.kind.toUpperCase(),
            })
            report.retried += 1
            report.items.push({ idempotencyKey: fresh.idempotencyKey, outcome: 'retry_scheduled', status: 'pending' })
        }
    }
    return report
}

/** 人工重置 failed/conflict 操作为 pending（可再次 flush）；其他状态返回 false */
export async function resetOutboxOperation(db: LocalDatabase, tenantId: string, idempotencyKey: string): Promise<boolean> {
    const tenant = assertTenantId(tenantId)
    const row = await getOutboxRow(db, tenant, idempotencyKey)
    if (!row) return false
    if (row.status !== 'failed' && row.status !== 'conflict') return false
    return updateOutboxRow(db, tenant, idempotencyKey, {
        status: 'pending',
        attempts: 0,
        nextRetryAt: null,
        lastError: null,
        errorCode: null,
    })
}

/**
 * 某租户待同步/发送中/冲突/失败数量（状态条用）。
 * 可选 actions 过滤：销售状态条只统计 sale.create，避免混入商品 outbox（门2 R2）。
 */
export async function outboxCounts(
    db: LocalDatabase,
    tenantId: string,
    actions?: string[],
): Promise<Record<'pending' | 'sending' | 'done' | 'failed' | 'conflict', number>> {
    const tenant = assertTenantId(tenantId)
    const rows = await listOutboxRows(db, tenant)
    const counts = { pending: 0, sending: 0, done: 0, failed: 0, conflict: 0 }
    for (const row of rows) {
        if (actions && actions.length > 0 && !actions.includes(row.action)) continue
        if (row.status in counts) counts[row.status] += 1
    }
    return counts
}
