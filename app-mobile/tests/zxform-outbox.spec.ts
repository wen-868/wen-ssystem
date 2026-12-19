/**
 * ZXForm outbox 单测：稳定幂等键/同键入队去重/串行 flush/指数退避/冲突/权限失败/人工重置
 */
import { describe, it, expect, beforeEach, afterEach } from 'vitest'
import { createTestDb, type NodeSqliteTestDb } from './helpers/test-db'
import { openLocalDatabaseWithMigrations } from '../src/offline/db/test-only'
import {
    DEFAULT_MAX_ATTEMPTS,
    OUTBOX_SERVER_IDEMPOTENCY_VERIFIED,
    enqueueOutbox,
    flushOutbox,
    getOutboxRow,
    getIdMap,
    listConflicts,
    listOutboxRows,
    makeStableIdempotencyKey,
    outboxCounts,
    resetOutboxOperation,
    resolveConflict,
} from '../src/offline/index'
import type { OutboxOperationInput, OutboxRow, OutboxTransport } from '../src/offline/index'

const TENANT = 'tenant-outbox'

function makeOp(overrides: Partial<OutboxOperationInput> = {}): OutboxOperationInput {
    return {
        tenantId: TENANT,
        action: 'sale.create',
        entityType: 'sale',
        entityId: 'client-1',
        payload: { note: '离线单据', items: [{ skuId: 101, inputUnit: '支', inputQty: 2, unitPrice: 3 }] },
        ...overrides,
    }
}

describe('outbox 幂等键与入队去重', () => {
    let db: NodeSqliteTestDb
    beforeEach(async () => {
        db = (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
    })
    afterEach(async () => {
        await db.close()
    })

    it('稳定幂等键：负载键顺序无关；不同负载/租户/实体不同键', () => {
        const key1 = makeStableIdempotencyKey(
            makeOp({ payload: { b: 1, a: { d: 4, c: 3 }, list: [{ y: 2, x: 1 }] } }),
        )
        const key2 = makeStableIdempotencyKey(
            makeOp({ payload: { list: [{ x: 1, y: 2 }], a: { c: 3, d: 4 }, b: 1 } }),
        )
        expect(key1).toBe(key2)
        expect(key1).toMatch(/^zx-op-[0-9a-f]{16}$/)
        expect(makeStableIdempotencyKey(makeOp({ payload: { b: 2 } }))).not.toBe(makeStableIdempotencyKey(makeOp({ payload: { b: 1 } })))
        expect(makeStableIdempotencyKey(makeOp({ tenantId: 'tenant-b' }))).not.toBe(makeStableIdempotencyKey(makeOp()))
        expect(makeStableIdempotencyKey(makeOp({ entityId: 'client-2' }))).not.toBe(makeStableIdempotencyKey(makeOp()))
    })

    it('同键入队去重：重复入队不新增行、不覆盖已有状态', async () => {
        const first = await enqueueOutbox(db, makeOp())
        expect(first.inserted).toBe(true)
        expect(first.row.status).toBe('pending')
        const second = await enqueueOutbox(db, makeOp())
        expect(second.inserted).toBe(false)
        expect(second.idempotencyKey).toBe(first.idempotencyKey)
        const rows = await listOutboxRows(db, TENANT)
        expect(rows).toHaveLength(1)
        expect(rows[0].attempts).toBe(0)
    })

    it('不同租户同样的负载各自成行（不跨租户去重）', async () => {
        await enqueueOutbox(db, makeOp({ tenantId: 'tenant-1' }))
        await enqueueOutbox(db, makeOp({ tenantId: 'tenant-2' }))
        expect(await listOutboxRows(db, 'tenant-1')).toHaveLength(1)
        expect(await listOutboxRows(db, 'tenant-2')).toHaveLength(1)
    })

    it('敏感字段拒绝入队（SECRET_IN_LOCAL_DB）', async () => {
        await expect(enqueueOutbox(db, makeOp({ payload: { accessToken: 'abc' } }))).rejects.toMatchObject({
            code: 'SECRET_IN_LOCAL_DB',
        })
        await expect(enqueueOutbox(db, makeOp({ payload: { nested: { csrfToken: 'x' } } }))).rejects.toMatchObject({
            code: 'SECRET_IN_LOCAL_DB',
        })
        expect(await listOutboxRows(db, TENANT)).toHaveLength(0)
    })

    it('服务端幂等未验证的边界常量明确为 false', () => {
        expect(OUTBOX_SERVER_IDEMPOTENCY_VERIFIED).toBe(false)
        expect(DEFAULT_MAX_ATTEMPTS).toBe(5)
    })
})

describe('outbox 串行 flush 与结果处理', () => {
    let db: NodeSqliteTestDb
    beforeEach(async () => {
        db = (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
    })
    afterEach(async () => {
        await db.close()
    })

    it('并发调用 flushOutbox 串行执行：同一操作只发送一次', async () => {
        const enqueued = await enqueueOutbox(db, makeOp())
        const calls: string[] = []
        const transport: OutboxTransport = async (row) => {
            calls.push(row.idempotencyKey)
            await new Promise((resolve) => setTimeout(resolve, 5))
            return { ok: true, serverNo: 'SN-0001', serverId: 'srv-1', rowVersion: 1 }
        }
        const now = new Date('2026-12-19T00:00:00.000Z')
        const [first, second] = await Promise.all([
            flushOutbox(db, transport, { tenantId: TENANT, now }),
            flushOutbox(db, transport, { tenantId: TENANT, now }),
        ])
        expect(calls).toEqual([enqueued.idempotencyKey])
        expect(first.attempted + second.attempted).toBe(1)
        expect(first.succeeded + second.succeeded).toBe(1)
        const row = await getOutboxRow(db, TENANT, enqueued.idempotencyKey)
        expect(row?.status).toBe('done')
        expect(row?.serverNo).toBe('SN-0001')
    })

    it('成功：done + 正式单号/服务端 ID 写入 id_map；计数正确', async () => {
        const enqueued = await enqueueOutbox(db, makeOp())
        const transport: OutboxTransport = () => ({ ok: true, serverNo: 'XS-0002', serverId: 'srv-2' })
        const report = await flushOutbox(db, transport, { tenantId: TENANT })
        expect(report).toMatchObject({ attempted: 1, succeeded: 1, failed: 0, conflicts: 0, retried: 0, skipped: 0 })
        expect(report.items[0]).toEqual({ idempotencyKey: enqueued.idempotencyKey, outcome: 'ok', status: 'done' })
        const row = await getOutboxRow(db, TENANT, enqueued.idempotencyKey)
        expect(row).toMatchObject({ status: 'done', serverNo: 'XS-0002', serverId: 'srv-2', nextRetryAt: null, lastError: null })
        const mapping = await getIdMap(db, TENANT, 'sale', 'client-1')
        expect(mapping).toMatchObject({ serverNo: 'XS-0002', serverId: 'srv-2' })
        expect(await outboxCounts(db, TENANT)).toMatchObject({ pending: 0, done: 1, failed: 0, conflict: 0 })
        // 已完成的操作不再被重复发送
        const calls: number[] = []
        await flushOutbox(
            db,
            () => {
                calls.push(1)
                return { ok: true }
            },
            { tenantId: TENANT },
        )
        expect(calls).toHaveLength(0)
    })

    it('网络失败：指数退避重试；未到期跳过；达到上限 failed；人工重置后可再发', async () => {
        const enqueued = await enqueueOutbox(db, makeOp())
        const key = enqueued.idempotencyKey
        const t0 = new Date('2026-12-19T00:00:00.000Z')
        const at = (offset: number) => new Date(t0.getTime() + offset)
        let calls = 0
        const failing: OutboxTransport = () => {
            calls += 1
            return { ok: false, kind: 'network', message: '网络超时' }
        }
        // 第 1 次：attempts=1，next = t0 + 1000
        const r1 = await flushOutbox(db, failing, { tenantId: TENANT, now: t0 })
        expect(r1.retried).toBe(1)
        expect(calls).toBe(1)
        let row = await getOutboxRow(db, TENANT, key)
        expect(row).toMatchObject({ status: 'pending', attempts: 1, errorCode: 'NETWORK' })
        expect(row?.nextRetryAt).toBe(at(1000).toISOString())

        // 未到期：跳过且不调用 transport
        const skipped = await flushOutbox(db, failing, { tenantId: TENANT, now: at(500) })
        expect(skipped.skipped).toBe(1)
        expect(skipped.attempted).toBe(0)
        expect(calls).toBe(1)

        // 到期后第 2 次：attempts=2，退避 2000
        await flushOutbox(db, failing, { tenantId: TENANT, now: at(1000) })
        row = await getOutboxRow(db, TENANT, key)
        expect(row?.attempts).toBe(2)
        expect(row?.nextRetryAt).toBe(at(3000).toISOString())

        // 第 3 次：退避 4000
        await flushOutbox(db, failing, { tenantId: TENANT, now: at(3000) })
        row = await getOutboxRow(db, TENANT, key)
        expect(row?.attempts).toBe(3)
        expect(row?.nextRetryAt).toBe(at(7000).toISOString())

        // 第 4 次：退避 8000
        await flushOutbox(db, failing, { tenantId: TENANT, now: at(7000) })
        row = await getOutboxRow(db, TENANT, key)
        expect(row?.attempts).toBe(4)
        expect(row?.nextRetryAt).toBe(at(15000).toISOString())

        // 第 5 次：达到上限 → failed（不丢弃）
        const maxed = await flushOutbox(db, failing, { tenantId: TENANT, now: at(15000) })
        expect(maxed.failed).toBe(1)
        expect(calls).toBe(5)
        row = await getOutboxRow(db, TENANT, key)
        expect(row).toMatchObject({ status: 'failed', attempts: 5, errorCode: 'MAX_ATTEMPTS', nextRetryAt: null })
        expect(row?.payload).toEqual(makeOp().payload)

        // 失败终态不自动重试
        const again = await flushOutbox(db, failing, { tenantId: TENANT, now: at(999999) })
        expect(again.attempted).toBe(0)
        expect(calls).toBe(5)

        // 人工重置 → pending，attempts 清零，可再次发送成功
        expect(await resetOutboxOperation(db, TENANT, key)).toBe(true)
        row = await getOutboxRow(db, TENANT, key)
        expect(row).toMatchObject({ status: 'pending', attempts: 0, nextRetryAt: null, errorCode: null })
        const ok = await flushOutbox(db, () => ({ ok: true, serverNo: 'XS-RETRY' }), { tenantId: TENANT })
        expect(ok.succeeded).toBe(1)
        expect((await getOutboxRow(db, TENANT, key))?.status).toBe('done')
    })

    it('409 冲突：保存服务端快照到 zx_conflict，状态 conflict，不自动重试；人工重置可重提', async () => {
        const enqueued = await enqueueOutbox(db, makeOp())
        const key = enqueued.idempotencyKey
        let calls = 0
        const conflictTransport: OutboxTransport = () => {
            calls += 1
            return {
                ok: false,
                kind: 'conflict',
                conflictCode: 'PRICE_CHANGED',
                message: '服务端价格已变化',
                serverVersion: 'v7',
                serverSnapshot: { price: 5.5, rowVersion: 7 },
            }
        }
        const report = await flushOutbox(db, conflictTransport, { tenantId: TENANT })
        expect(report.conflicts).toBe(1)
        const row = await getOutboxRow(db, TENANT, key)
        expect(row).toMatchObject({ status: 'conflict', errorCode: 'PRICE_CHANGED', nextRetryAt: null })
        const conflicts = await listConflicts(db, TENANT, 'open')
        expect(conflicts).toHaveLength(1)
        expect(conflicts[0]).toMatchObject({ idempotencyKey: key, conflictCode: 'PRICE_CHANGED', serverVersion: 'v7' })
        expect(conflicts[0].serverSnapshot).toEqual({ price: 5.5, rowVersion: 7 })
        // 冲突不自动重试
        await flushOutbox(db, conflictTransport, { tenantId: TENANT })
        expect(calls).toBe(1)
        // 人工处置后可重置并重提
        expect(await resolveConflict(db, TENANT, key, { action: 'accepted-server-price' })).toBe(true)
        expect(await listConflicts(db, TENANT, 'open')).toHaveLength(0)
        expect(await resetOutboxOperation(db, TENANT, key)).toBe(true)
        const ok = await flushOutbox(db, () => ({ ok: true, serverNo: 'XS-CONFLICT-OK' }), { tenantId: TENANT })
        expect(ok.succeeded).toBe(1)
        expect((await getOutboxRow(db, TENANT, key))?.status).toBe('done')
    })

    it('401/403 权限失败：failed（errorCode=AUTH），本地数据保留，不自动重试', async () => {
        const enqueued = await enqueueOutbox(db, makeOp())
        const key = enqueued.idempotencyKey
        let calls = 0
        const authTransport: OutboxTransport = () => {
            calls += 1
            return { ok: false, kind: 'auth', message: '401 未授权' }
        }
        const report = await flushOutbox(db, authTransport, { tenantId: TENANT })
        expect(report.failed).toBe(1)
        const row = await getOutboxRow(db, TENANT, key)
        expect(row).toMatchObject({ status: 'failed', errorCode: 'AUTH', nextRetryAt: null })
        expect(row?.payload).toEqual(makeOp().payload)
        await flushOutbox(db, authTransport, { tenantId: TENANT })
        expect(calls).toBe(1)
        expect(await resetOutboxOperation(db, TENANT, key)).toBe(true)
        // 非 failed/conflict 状态不可重置
        expect(await resetOutboxOperation(db, TENANT, key)).toBe(false)
    })

    it('校验失败（400/422）→ failed（errorCode=VALIDATION），不自动重试', async () => {
        const enqueued = await enqueueOutbox(db, makeOp())
        const report = await flushOutbox(db, () => ({ ok: false, kind: 'validation', message: '字段非法' }), { tenantId: TENANT })
        expect(report.failed).toBe(1)
        expect(await getOutboxRow(db, TENANT, enqueued.idempotencyKey)).toMatchObject({
            status: 'failed',
            errorCode: 'VALIDATION',
            lastError: '字段非法',
        })
    })

    it('transport 抛异常按网络失败处理（不丢单）', async () => {
        const enqueued = await enqueueOutbox(db, makeOp())
        const throwing: OutboxTransport = () => {
            throw new Error('连接被重置')
        }
        const report = await flushOutbox(db, throwing, { tenantId: TENANT })
        expect(report.retried).toBe(1)
        const row = await getOutboxRow(db, TENANT, enqueued.idempotencyKey)
        expect(row?.status).toBe('pending')
        expect(row?.attempts).toBe(1)
        expect(row?.lastError).toContain('连接被重置')
    })

    it('多租户 outbox 隔离：flush 只处理指定租户', async () => {
        await enqueueOutbox(db, makeOp({ tenantId: 'tenant-1' }))
        await enqueueOutbox(db, makeOp({ tenantId: 'tenant-2' }))
        const seen: string[] = []
        const transport: OutboxTransport = (row: OutboxRow) => {
            seen.push(row.tenantId)
            return { ok: true, serverNo: 'SN' }
        }
        const report = await flushOutbox(db, transport, { tenantId: 'tenant-1' })
        expect(report.attempted).toBe(1)
        expect(seen).toEqual(['tenant-1'])
        expect(await listOutboxRows(db, 'tenant-2')).toHaveLength(1)
        expect((await getOutboxRow(db, 'tenant-2', (await listOutboxRows(db, 'tenant-2'))[0].idempotencyKey))?.status).toBe('pending')
    })
})
