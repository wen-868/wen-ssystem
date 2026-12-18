/**
 * ZXForm 离线库迁移器：事务迁移、schema 版本、未知版本失败关闭。
 */
import { LocalDbError, nowIso, type LocalDatabase } from './types'
import { MIGRATIONS, type SchemaMigration } from './schema'

export interface MigrationResult {
    from: number
    to: number
    applied: number[]
}

const VERSION_TABLE_SQL = `CREATE TABLE IF NOT EXISTS zx_schema_version (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    version INTEGER NOT NULL,
    updated_at TEXT NOT NULL
)`

async function ensureVersionTable(db: LocalDatabase): Promise<void> {
    await db.execute(VERSION_TABLE_SQL)
}

/** 读取当前 schema 版本；全新库无版本表/无记录时返回 0 */
export async function getSchemaVersion(db: LocalDatabase): Promise<number> {
    await ensureVersionTable(db)
    const rows = await db.query<{ version: number | string }>('SELECT version FROM zx_schema_version WHERE id = 1')
    if (!rows || rows.length === 0) return 0
    const version = Number(rows[0].version)
    if (!Number.isFinite(version)) {
        throw new LocalDbError('UNKNOWN_SCHEMA_VERSION', `zx_schema_version 中的版本非法: ${String(rows[0].version)}`)
    }
    return version
}

/**
 * 运行迁移到 targetVersion（默认全部已知迁移的最新版本）。
 * 失败关闭：
 *  - 本地库版本高于当前 App 已知最新版本 → UNKNOWN_SCHEMA_VERSION（不静默丢数据）；
 *  - 目标版本非法或超出已知迁移 → MIGRATION_TARGET_INVALID；
 *  - 任一迁移失败 → 事务回滚并抛 MIGRATION_FAILED（版本号不前进）。
 */
export async function runMigrations(
    db: LocalDatabase,
    options: { targetVersion?: number; migrations?: readonly SchemaMigration[] } = {},
): Promise<MigrationResult> {
    const migrations = [...(options.migrations ?? MIGRATIONS)].sort((a, b) => a.version - b.version)
    const latestKnown = migrations.reduce((max, item) => Math.max(max, item.version), 0)
    const target = options.targetVersion === undefined ? latestKnown : Number(options.targetVersion)
    if (!Number.isInteger(target) || target < 0 || target > latestKnown) {
        throw new LocalDbError(
            'MIGRATION_TARGET_INVALID',
            `非法迁移目标版本: ${String(options.targetVersion)}（已知最新 ${latestKnown}）`,
        )
    }
    await ensureVersionTable(db)
    const current = await getSchemaVersion(db)
    if (current > latestKnown) {
        throw new LocalDbError(
            'UNKNOWN_SCHEMA_VERSION',
            `本地库 schema 版本 ${current} 高于当前 App 已知版本 ${latestKnown}，拒绝继续（fail-closed）`,
        )
    }
    if (current > target) {
        throw new LocalDbError(
            'UNKNOWN_SCHEMA_VERSION',
            `本地库 schema 版本 ${current} 高于目标版本 ${target}，拒绝降级（fail-closed）`,
        )
    }
    const pending = migrations.filter((item) => item.version > current && item.version <= target)
    const applied: number[] = []
    for (const migration of pending) {
        try {
            await db.transaction(async (tx) => {
                for (const statement of migration.statements) {
                    await tx.execute(statement)
                }
                const now = nowIso()
                await tx.execute(
                    `INSERT INTO zx_schema_version (id, version, updated_at) VALUES (1, ?, ?)
                     ON CONFLICT(id) DO UPDATE SET version = excluded.version, updated_at = excluded.updated_at`,
                    [migration.version, now],
                )
            })
        } catch (error) {
            const message = error instanceof Error ? error.message : String(error)
            throw new LocalDbError('MIGRATION_FAILED', `schema 迁移 v${migration.version} 失败并已回滚: ${message}`)
        }
        applied.push(migration.version)
    }
    const after = await getSchemaVersion(db)
    if (after !== target) {
        throw new LocalDbError('MIGRATION_FAILED', `迁移后 schema 版本为 ${after}，与目标 ${target} 不一致`)
    }
    return { from: current, to: after, applied }
}
