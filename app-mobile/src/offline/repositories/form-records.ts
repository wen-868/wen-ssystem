/**
 * 通用表单记录仓库：zx_form_record（一份模板 + N 条数据；按租户/模板隔离）
 */
import { LocalDbError, nowIso, type LocalDatabase } from '../db/types'
import { assertNoLocalSecrets, assertTenantId, assertTenantOwnership } from '../session-scope'
import { ZxFormError, type FormRecord, type FormRecordStatus } from '../../zxform/core/types'

interface FormRecordRow {
    tenant_id: string
    form_key: string
    template_version: number | string
    local_id: string
    values_json: string
    status: FormRecordStatus
    server_id: string | null
    server_no: string | null
    row_version: number | string | null
    updated_at: string
}

function parseValues(text: string): Record<string, unknown> {
    try {
        const parsed = JSON.parse(text)
        return parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? (parsed as Record<string, unknown>) : {}
    } catch {
        return {}
    }
}

function toFormRecord(row: FormRecordRow): FormRecord {
    return {
        localId: row.local_id,
        tenantId: row.tenant_id,
        formKey: row.form_key,
        templateVersion: Number(row.template_version),
        values: parseValues(row.values_json),
        status: row.status,
        serverId: row.server_id ?? undefined,
        serverNo: row.server_no ?? undefined,
        rowVersion: row.row_version === null || row.row_version === undefined ? undefined : Number(row.row_version),
        updatedAt: row.updated_at,
    }
}

function assertRecordShape(record: FormRecord): void {
    if (!record || typeof record.localId !== 'string' || record.localId.trim() === '') {
        throw new LocalDbError('INVALID_TENANT', '表单记录缺少 localId')
    }
    if (typeof record.formKey !== 'string' || record.formKey.trim() === '') {
        throw new LocalDbError('INVALID_TENANT', '表单记录缺少 formKey')
    }
    if (!Number.isInteger(Number(record.templateVersion)) || Number(record.templateVersion) < 1) {
        throw new ZxFormError('UNKNOWN_TEMPLATE_VERSION', `表单记录模板版本非法: ${String(record.templateVersion)}`)
    }
}

/** 保存（新增或按 tenant_id+form_key+local_id 更新）一条表单记录 */
export async function saveFormRecord(db: LocalDatabase, record: FormRecord): Promise<void> {
    const tenantId = assertTenantId(record.tenantId)
    assertRecordShape(record)
    assertNoLocalSecrets(record.values)
    const now = nowIso()
    const updatedAt = record.updatedAt || now
    await db.execute(
        `INSERT INTO zx_form_record
            (tenant_id, form_key, template_version, local_id, values_json, status, server_id, server_no, row_version, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(tenant_id, form_key, local_id) DO UPDATE SET
            template_version = excluded.template_version,
            values_json = excluded.values_json,
            status = excluded.status,
            server_id = excluded.server_id,
            server_no = excluded.server_no,
            row_version = excluded.row_version,
            updated_at = excluded.updated_at`,
        [
            tenantId,
            record.formKey,
            Number(record.templateVersion),
            record.localId,
            JSON.stringify(record.values ?? {}),
            record.status,
            record.serverId ?? null,
            record.serverNo ?? null,
            record.rowVersion ?? null,
            updatedAt,
        ],
    )
}

export async function getFormRecord(
    db: LocalDatabase,
    tenantId: string,
    formKey: string,
    localId: string,
): Promise<FormRecord | null> {
    const tenant = assertTenantId(tenantId)
    const rows = await db.query<FormRecordRow>(
        `SELECT tenant_id, form_key, template_version, local_id, values_json, status, server_id, server_no, row_version, updated_at
         FROM zx_form_record WHERE tenant_id = ? AND form_key = ? AND local_id = ?`,
        [tenant, formKey, localId],
    )
    if (!rows || rows.length === 0) return null
    assertTenantOwnership(rows[0].tenant_id, tenant)
    return toFormRecord(rows[0])
}

export async function listFormRecords(
    db: LocalDatabase,
    tenantId: string,
    formKey: string,
    options: { limit?: number; offset?: number } = {},
): Promise<FormRecord[]> {
    const tenant = assertTenantId(tenantId)
    const limit = Math.max(1, Math.min(10000, Math.floor(Number(options.limit ?? 200))))
    const offset = Math.max(0, Math.floor(Number(options.offset ?? 0)))
    const rows = await db.query<FormRecordRow>(
        `SELECT tenant_id, form_key, template_version, local_id, values_json, status, server_id, server_no, row_version, updated_at
         FROM zx_form_record WHERE tenant_id = ? AND form_key = ?
         ORDER BY updated_at DESC, local_id ASC LIMIT ? OFFSET ?`,
        [tenant, formKey, limit, offset],
    )
    return (rows || []).map((row) => {
        assertTenantOwnership(row.tenant_id, tenant)
        return toFormRecord(row)
    })
}

export async function countFormRecords(db: LocalDatabase, tenantId: string, formKey: string): Promise<number> {
    const tenant = assertTenantId(tenantId)
    const rows = await db.query<{ cnt: number | string }>(
        'SELECT COUNT(*) AS cnt FROM zx_form_record WHERE tenant_id = ? AND form_key = ?',
        [tenant, formKey],
    )
    return Number(rows[0]?.cnt ?? 0)
}

export async function deleteFormRecord(db: LocalDatabase, tenantId: string, formKey: string, localId: string): Promise<boolean> {
    const tenant = assertTenantId(tenantId)
    // 官方 executeSql 成功回调无返回参数：在事务内查询确认存在后再删除，用查询结果判断是否删除成功
    return db.transaction(async (tx) => {
        const rows = await tx.query<{ local_id: string }>(
            'SELECT local_id FROM zx_form_record WHERE tenant_id = ? AND form_key = ? AND local_id = ?',
            [tenant, formKey, localId],
        )
        if (!rows || rows.length === 0) return false
        await tx.execute('DELETE FROM zx_form_record WHERE tenant_id = ? AND form_key = ? AND local_id = ?', [
            tenant,
            formKey,
            localId,
        ])
        return true
    })
}
