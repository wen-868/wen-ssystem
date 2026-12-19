/**
 * ZXForm 离线层 · 数据库打开/驱动选择/迁移/租户清理入口
 */
import { AppSqliteDriver, probeAppSqliteRuntime } from './app-sqlite-driver'
import { H5PreviewDriver } from './h5-preview-driver'
import { runMigrations, type MigrationResult } from './migrations'
import { TENANT_SCOPED_TABLES } from './schema'
import { LocalDbError, type LocalDatabase } from './types'
import { assertTenantId, assertTenantOwnership } from '../session-scope'
import { cleanupLegacySaleOutboxKeys } from '../sync/legacy-outbox'
import { waitForPendingTenantCleanup } from '../cleanup/pending-cleanup'
import {
    registerOpen,
    wrapDatabase,
    getCurrentDbTenantId,
} from './db-handle-registry'

export interface OpenOfflineDatabaseOptions {
    driver?: LocalDatabase
    /** APP-PLUS 驱动是否自动执行迁移（默认 true） */
    runMigrations?: boolean
    runtime?: unknown
    /** 清理入口内部打开库时跳过等待自身登记的旧租户清理（避免自等待） */
    skipPendingCleanup?: boolean
    /** 显式绑定的租户；不提供时使用当前会话租户 setCurrentDbTenantId */
    tenantId?: string | null
}

/**
 * 选择离线驱动：
 *  - 探测到 APP-PLUS SQLite 运行时 → AppSqliteDriver（真实驱动）；
 *  - 否则 → H5PreviewDriver（previewOnly=true，仅开发预览，不得当作离线通过）。
 */
export function resolveOfflineDriver(runtime: unknown = globalThis): LocalDatabase {
    const probe = probeAppSqliteRuntime(runtime)
    if (probe.available) return new AppSqliteDriver({ runtime })
    return new H5PreviewDriver()
}

/**
 * 打开离线数据库：
 *  - APP-PLUS 真实驱动：open 后自动执行迁移（失败关闭）；
 *  - H5 预览驱动：只 open，不执行 SQL/迁移（previewOnly），不会冒充离线库。
 */
export async function openOfflineDatabase(options: OpenOfflineDatabaseOptions = {}): Promise<LocalDatabase> {
    // 切换租户：确保旧租户本地清理完成后再以新租户打开/读取本地库
    if (!options.skipPendingCleanup) await waitForPendingTenantCleanup()
    const driver = options.driver ?? resolveOfflineDriver(options.runtime ?? globalThis)
    await driver.open()
    if (!driver.previewOnly && options.runMigrations !== false) {
        await runMigrations(driver)
        // MS-MOB-ZXFORM-FORM-SET-02 前置：幂等清理旧版内容相关幂等键残留（不影响 sending/done/其他 action/其他租户）
        await cleanupLegacySaleOutboxKeys(driver)
    }
    // 句柄生命周期治理：仅对 APP-PLUS 真实驱动包装（会持久化，需失效守卫）；
    // H5 previewOnly 不持久化、不冒充离线，无需句柄守卫（保持原始实例，兼容既有预览契约）；
    // skipPendingCleanup 标记的是内部清理等特权操作，跳过守卫以避免跨租户并存检查阻断旧租户清理。
    if (driver.previewOnly || options.skipPendingCleanup) return driver
    return wrapDatabase(driver, options.tenantId ?? getCurrentDbTenantId())
}

/** 打开由测试/适配器提供的 LocalDatabase 并迁移（APP 驱动语义） */
export async function openLocalDatabaseWithMigrations(
    db: LocalDatabase,
    options: { targetVersion?: number } = {},
): Promise<{ db: LocalDatabase; migration: MigrationResult }> {
    await db.open()
    const migration = await runMigrations(db, { targetVersion: options.targetVersion })
    if (options.targetVersion === undefined) {
        await cleanupLegacySaleOutboxKeys(db)
    }
    return { db, migration }
}

/** 关闭数据库（失败不抛出，避免阻断退出） */
export async function closeOfflineDatabase(db: LocalDatabase | null | undefined): Promise<void> {
    if (!db) return
    try {
        await db.close()
    } catch {
        // 关闭失败不阻断退出
    }
}

/**
 * 退出登录/切换租户清理：按 tenantId 删除所有该租户本地业务数据（同一事务）。
 * 不删除其他租户数据，也不触碰任何认证秘密存储。
 */
export async function clearTenantData(db: LocalDatabase, tenantId: string): Promise<void> {
    const tenant = assertTenantId(tenantId)
    if (db.previewOnly) {
        throw new LocalDbError('PREVIEW_ONLY', 'H5 预览驱动不支持租户业务数据清理')
    }
    await db.transaction(async (tx) => {
        for (const table of TENANT_SCOPED_TABLES) {
            await tx.execute(`DELETE FROM ${table} WHERE tenant_id = ?`, [tenant])
        }
    })
}

/** 统计某租户在指定表的数据量（测试/诊断） */
export async function countTenantRows(db: LocalDatabase, table: string, tenantId: string): Promise<number> {
    if (!TENANT_SCOPED_TABLES.includes(table)) {
        throw new LocalDbError('INVALID_TENANT', `未知业务表: ${table}`)
    }
    assertTenantId(tenantId)
    const rows = await db.query<{ cnt: number | string }>(`SELECT COUNT(*) AS cnt FROM ${table} WHERE tenant_id = ?`, [tenantId])
    return Number(rows[0]?.cnt ?? 0)
}

/** 校验读取行的租户归属（仓库层统一出口） */
export function verifyRowTenant(row: Record<string, unknown> | null | undefined, tenantId: string): void {
    if (!row) return
    assertTenantOwnership(row.tenant_id ?? row.tenantId, tenantId)
}
