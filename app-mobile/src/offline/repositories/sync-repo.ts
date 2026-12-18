/**
 * 同步辅助仓库：同步游标、冲突记录、本地 ID → 正式单号/服务端 ID 映射
 */
import { nowIso, type LocalDatabase } from '../db/types'
import { assertNoLocalSecrets, assertTenantId, assertTenantOwnership } from '../session-scope'

// ====================== 同步游标 ======================

export async function getSyncCursor(db: LocalDatabase, tenantId: string, dataset: string): Promise<string | null> {
    const tenant = assertTenantId(tenantId)
    const rows = await db.query<{ value: string }>(
        'SELECT cursor AS value FROM zx_sync_cursor WHERE tenant_id = ? AND dataset = ?',
        [tenant, dataset],
    )
    return rows && rows.length > 0 ? rows[0].value : null
}

export async function setSyncCursor(db: LocalDatabase, tenantId: string, dataset: string, cursor: string): Promise<void> {
    const tenant = assertTenantId(tenantId)
    await db.execute(
        `INSERT INTO zx_sync_cursor (tenant_id, dataset, cursor, updated_at) VALUES (?, ?, ?, ?)
         ON CONFLICT(tenant_id, dataset) DO UPDATE SET cursor = excluded.cursor, updated_at = excluded.updated_at`,
        [tenant, dataset, String(cursor ?? ''), nowIso()],
    )
}

// ====================== 冲突记录 ======================

export type ConflictStatus = 'open' | 'resolved'

export interface ConflictInput {
    idempotencyKey: string
    conflictCode: string
    message?: string
    serverVersion?: string
    serverSnapshot?: unknown
}

export interface ConflictRow {
    tenantId: string
    idempotencyKey: string
    conflictCode: string
    message: string | null
    serverVersion: string | null
    serverSnapshot: unknown
    status: ConflictStatus
    resolution: unknown
    createdAt: string
    updatedAt: string
}

interface ConflictDbRow {
    tenant_id: string
    idempotency_key: string
    conflict_code: string
    message: string | null
    server_version: string | null
    server_snapshot_json: string | null
    status: ConflictStatus
    resolution_json: string | null
    created_at: string
    updated_at: string
}

function parseNullableJson(text: string | null): unknown {
    if (!text) return undefined
    try {
        return JSON.parse(text)
    } catch {
        return undefined
    }
}

function toConflict(row: ConflictDbRow): ConflictRow {
    return {
        tenantId: row.tenant_id,
        idempotencyKey: row.idempotency_key,
        conflictCode: row.conflict_code,
        message: row.message,
        serverVersion: row.server_version,
        serverSnapshot: parseNullableJson(row.server_snapshot_json),
        status: row.status,
        resolution: parseNullableJson(row.resolution_json),
        createdAt: row.created_at,
        updatedAt: row.updated_at,
    }
}

export async function recordConflict(db: LocalDatabase, tenantId: string, conflict: ConflictInput): Promise<void> {
    const tenant = assertTenantId(tenantId)
    if (!conflict || typeof conflict.idempotencyKey !== 'string' || typeof conflict.conflictCode !== 'string') {
        throw new Error('冲突记录缺少 idempotencyKey/conflictCode')
    }
    assertNoLocalSecrets(conflict.serverSnapshot)
    const now = nowIso()
    await db.execute(
        `INSERT INTO zx_conflict (tenant_id, idempotency_key, conflict_code, message, server_version, server_snapshot_json, status, resolution_json, created_at, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, 'open', NULL, ?, ?)
         ON CONFLICT(tenant_id, idempotency_key) DO UPDATE SET
            conflict_code = excluded.conflict_code,
            message = excluded.message,
            server_version = excluded.server_version,
            server_snapshot_json = excluded.server_snapshot_json,
            status = 'open',
            resolution_json = NULL,
            updated_at = excluded.updated_at`,
        [
            tenant,
            conflict.idempotencyKey,
            conflict.conflictCode,
            conflict.message ?? null,
            conflict.serverVersion ?? null,
            conflict.serverSnapshot === undefined ? null : JSON.stringify(conflict.serverSnapshot),
            now,
            now,
        ],
    )
}

export async function listConflicts(db: LocalDatabase, tenantId: string, status?: ConflictStatus): Promise<ConflictRow[]> {
    const tenant = assertTenantId(tenantId)
    const rows = status
        ? await db.query<ConflictDbRow>('SELECT * FROM zx_conflict WHERE tenant_id = ? AND status = ? ORDER BY updated_at DESC', [tenant, status])
        : await db.query<ConflictDbRow>('SELECT * FROM zx_conflict WHERE tenant_id = ? ORDER BY updated_at DESC', [tenant])
    return (rows || []).map((row) => {
        assertTenantOwnership(row.tenant_id, tenant)
        return toConflict(row)
    })
}

export async function resolveConflict(
    db: LocalDatabase,
    tenantId: string,
    idempotencyKey: string,
    resolution: unknown = { handled: true },
): Promise<boolean> {
    const tenant = assertTenantId(tenantId)
    // 官方 executeSql 成功回调无返回参数：事务内先查询存在性，再更新并返回是否处理成功
    return db.transaction(async (tx) => {
        const rows = await tx.query<{ idempotency_key: string }>(
            'SELECT idempotency_key FROM zx_conflict WHERE tenant_id = ? AND idempotency_key = ?',
            [tenant, idempotencyKey],
        )
        if (!rows || rows.length === 0) return false
        await tx.execute(
            "UPDATE zx_conflict SET status = 'resolved', resolution_json = ?, updated_at = ? WHERE tenant_id = ? AND idempotency_key = ?",
            [JSON.stringify(resolution ?? { handled: true }), nowIso(), tenant, idempotencyKey],
        )
        return true
    })
}

// ====================== 本地 ID → 服务端 ID / 正式单号 映射 ======================

export interface IdMapInput {
    entityType: string
    clientId: string
    serverId?: string | null
    serverNo?: string | null
}

export interface IdMapRow {
    tenantId: string
    entityType: string
    clientId: string
    serverId: string | null
    serverNo: string | null
    createdAt: string
}

export async function upsertIdMap(db: LocalDatabase, tenantId: string, mapping: IdMapInput): Promise<void> {
    const tenant = assertTenantId(tenantId)
    await db.execute(
        `INSERT INTO zx_id_map (tenant_id, entity_type, client_id, server_id, server_no, created_at) VALUES (?, ?, ?, ?, ?, ?)
         ON CONFLICT(tenant_id, entity_type, client_id) DO UPDATE SET server_id = excluded.server_id, server_no = excluded.server_no`,
        [tenant, mapping.entityType, mapping.clientId, mapping.serverId ?? null, mapping.serverNo ?? null, nowIso()],
    )
}

export async function getIdMap(
    db: LocalDatabase,
    tenantId: string,
    entityType: string,
    clientId: string,
): Promise<IdMapRow | null> {
    const tenant = assertTenantId(tenantId)
    const rows = await db.query<{
        tenant_id: string
        entity_type: string
        client_id: string
        server_id: string | null
        server_no: string | null
        created_at: string
    }>(
        'SELECT tenant_id, entity_type, client_id, server_id, server_no, created_at FROM zx_id_map WHERE tenant_id = ? AND entity_type = ? AND client_id = ?',
        [tenant, entityType, clientId],
    )
    if (!rows || rows.length === 0) return null
    assertTenantOwnership(rows[0].tenant_id, tenant)
    const row = rows[0]
    return {
        tenantId: row.tenant_id,
        entityType: row.entity_type,
        clientId: row.client_id,
        serverId: row.server_id,
        serverNo: row.server_no,
        createdAt: row.created_at,
    }
}
