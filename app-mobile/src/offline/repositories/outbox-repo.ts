/**
 * outbox 持久化仓库：zx_outbox（业务待同步操作，不以 localStorage 替代）
 * 边界声明：本地“同键入队去重 / 串行 flush”不等于“服务端已幂等”；服务端幂等未验证。
 */
import { LocalDbError, nowIso, type LocalDatabase } from '../db/types'
import { assertNoLocalSecrets, assertTenantId, assertTenantOwnership } from '../session-scope'

export type OutboxStatus = 'pending' | 'sending' | 'done' | 'failed' | 'conflict'

export interface OutboxRow {
    idempotencyKey: string
    tenantId: string
    action: string
    entityType: string
    entityId: string
    payload: Record<string, unknown>
    status: OutboxStatus
    attempts: number
    nextRetryAt: string | null
    lastError: string | null
    errorCode: string | null
    serverNo: string | null
    serverId: string | null
    createdAt: string
    updatedAt: string
}

interface OutboxDbRow {
    idempotency_key: string
    tenant_id: string
    action: string
    entity_type: string
    entity_id: string
    payload_json: string
    status: OutboxStatus
    attempts: number | string
    next_retry_at: string | null
    last_error: string | null
    error_code: string | null
    server_no: string | null
    server_id: string | null
    created_at: string
    updated_at: string
}

function parsePayload(text: string): Record<string, unknown> {
    try {
        const parsed = JSON.parse(text)
        return parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? (parsed as Record<string, unknown>) : {}
    } catch {
        return {}
    }
}

function toOutboxRow(row: OutboxDbRow): OutboxRow {
    return {
        idempotencyKey: row.idempotency_key,
        tenantId: row.tenant_id,
        action: row.action,
        entityType: row.entity_type,
        entityId: row.entity_id,
        payload: parsePayload(row.payload_json),
        status: row.status,
        attempts: Number(row.attempts ?? 0),
        nextRetryAt: row.next_retry_at ?? null,
        lastError: row.last_error ?? null,
        errorCode: row.error_code ?? null,
        serverNo: row.server_no ?? null,
        serverId: row.server_id ?? null,
        createdAt: row.created_at,
        updatedAt: row.updated_at,
    }
}

const SELECT_COLUMNS = `idempotency_key, tenant_id, action, entity_type, entity_id, payload_json, status, attempts, next_retry_at,
    last_error, error_code, server_no, server_id, created_at, updated_at`

/**
 * 插入待同步操作（同 idempotency_key 已存在则不插入，返回是否真正插入）。
 * 官方 executeSql 成功回调无返回参数：在事务内先查询再插入，用查询结果判断 inserted，不依赖 rowsAffected。
 */
export async function insertOutboxRow(db: LocalDatabase, row: OutboxRow): Promise<boolean> {
    const tenantId = assertTenantId(row.tenantId)
    assertNoLocalSecrets(row.payload)
    const now = nowIso()
    return db.transaction(async (tx) => {
        const existing = await tx.query<{ idempotency_key: string }>(
            'SELECT idempotency_key FROM zx_outbox WHERE idempotency_key = ?',
            [row.idempotencyKey],
        )
        if (existing && existing.length > 0) return false
        await tx.execute(
            `INSERT INTO zx_outbox
                (idempotency_key, tenant_id, action, entity_type, entity_id, payload_json, status, attempts, next_retry_at, last_error, error_code, server_no, server_id, created_at, updated_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
            [
                row.idempotencyKey,
                tenantId,
                row.action,
                row.entityType,
                row.entityId,
                JSON.stringify(row.payload ?? {}),
                row.status,
                row.attempts,
                row.nextRetryAt ?? null,
                row.lastError ?? null,
                row.errorCode ?? null,
                row.serverNo ?? null,
                row.serverId ?? null,
                row.createdAt || now,
                row.updatedAt || now,
            ],
        )
        return true
    })
}

export async function getOutboxRow(db: LocalDatabase, tenantId: string, idempotencyKey: string): Promise<OutboxRow | null> {
    const tenant = assertTenantId(tenantId)
    const rows = await db.query<OutboxDbRow>(
        `SELECT ${SELECT_COLUMNS} FROM zx_outbox WHERE tenant_id = ? AND idempotency_key = ?`,
        [tenant, idempotencyKey],
    )
    if (!rows || rows.length === 0) return null
    assertTenantOwnership(rows[0].tenant_id, tenant)
    return toOutboxRow(rows[0])
}

export async function listOutboxRows(
    db: LocalDatabase,
    tenantId: string,
    statuses?: OutboxStatus[],
): Promise<OutboxRow[]> {
    const tenant = assertTenantId(tenantId)
    if (statuses && statuses.length > 0) {
        const placeholders = statuses.map(() => '?').join(', ')
        const rows = await db.query<OutboxDbRow>(
            `SELECT ${SELECT_COLUMNS} FROM zx_outbox WHERE tenant_id = ? AND status IN (${placeholders}) ORDER BY created_at ASC, idempotency_key ASC`,
            [tenant, ...statuses],
        )
        return (rows || []).map((row) => {
            assertTenantOwnership(row.tenant_id, tenant)
            return toOutboxRow(row)
        })
    }
    const rows = await db.query<OutboxDbRow>(
        `SELECT ${SELECT_COLUMNS} FROM zx_outbox WHERE tenant_id = ? ORDER BY created_at ASC, idempotency_key ASC`,
        [tenant],
    )
    return (rows || []).map((row) => {
        assertTenantOwnership(row.tenant_id, tenant)
        return toOutboxRow(row)
    })
}

export interface OutboxPatch {
    status?: OutboxStatus
    attempts?: number
    nextRetryAt?: string | null
    lastError?: string | null
    errorCode?: string | null
    serverNo?: string | null
    serverId?: string | null
    /** 仅同键内容更新场景使用：覆盖待发送负载，让服务端按同键不同体返回 PAYLOAD_MISMATCH */
    payload?: Record<string, unknown>
}

export async function updateOutboxRow(
    db: LocalDatabase,
    tenantId: string,
    idempotencyKey: string,
    patch: OutboxPatch,
): Promise<boolean> {
    const tenant = assertTenantId(tenantId)
    const existing = await getOutboxRow(db, tenant, idempotencyKey)
    if (!existing) return false
    if (patch.status === undefined && patch.attempts === undefined && patch.nextRetryAt === undefined && patch.payload === undefined) {
        throw new LocalDbError('INVALID_TENANT', 'outbox 更新缺少可更新字段')
    }
    if (patch.payload !== undefined) assertNoLocalSecrets(patch.payload)
    await db.execute(
        `UPDATE zx_outbox SET status = ?, attempts = ?, next_retry_at = ?, last_error = ?, error_code = ?, server_no = ?, server_id = ?, payload_json = ?, updated_at = ?
         WHERE tenant_id = ? AND idempotency_key = ?`,
        [
            patch.status ?? existing.status,
            patch.attempts ?? existing.attempts,
            patch.nextRetryAt === undefined ? existing.nextRetryAt : patch.nextRetryAt,
            patch.lastError === undefined ? existing.lastError : patch.lastError,
            patch.errorCode === undefined ? existing.errorCode : patch.errorCode,
            patch.serverNo === undefined ? existing.serverNo : patch.serverNo,
            patch.serverId === undefined ? existing.serverId : patch.serverId,
            patch.payload === undefined ? JSON.stringify(existing.payload) : JSON.stringify(patch.payload),
            nowIso(),
            tenant,
            idempotencyKey,
        ],
    )
    // 已通过预读确认行存在；官方无 rowsAffected，返回 true 表示更新已执行
    return true
}

export async function deleteOutboxRow(db: LocalDatabase, tenantId: string, idempotencyKey: string): Promise<boolean> {
    const tenant = assertTenantId(tenantId)
    return db.transaction(async (tx) => {
        const rows = await tx.query<{ idempotency_key: string }>(
            'SELECT idempotency_key FROM zx_outbox WHERE tenant_id = ? AND idempotency_key = ?',
            [tenant, idempotencyKey],
        )
        if (!rows || rows.length === 0) return false
        await tx.execute('DELETE FROM zx_outbox WHERE tenant_id = ? AND idempotency_key = ?', [tenant, idempotencyKey])
        return true
    })
}
