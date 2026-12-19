/**
 * MS-MOB-ZXFORM-LOGOUT-TENANT-CLEAR-01 · 退出登录/切换租户本地业务数据清理统一入口
 *
 * - 退出登录（stores/user.ts logout）与切换租户（applyLoginResult 检测到租户变化）复用本入口；
 * - 使用当前 tenantId：以原始驱动打开 → clearTenantData（assertTenantId + 单事务按 tenant_id
 *   删除 TENANT_SCOPED_TABLES 14 张业务表）→ 关闭；清理是特权操作，不经句柄守卫的跨租户并存检查；
 * - 只清理当前租户业务表：不触碰认证秘密存储（api/storage / uni storage），不删其他租户数据；
 * - H5 previewOnly 无本地 SQLite：明确返回 skipped_preview 并记录，不伪造 cleared 成功；
 * - 失败关闭：清理异常返回 ok=false（failed + code + message）并留审计记录，由 logout 中止退出。
 */
import type { LocalDatabase } from '../db/types'
import { openOfflineDatabase, closeOfflineDatabase } from '../db/database'
import { clearTenantData, TENANT_SCOPED_TABLES } from '../db/index'
import { assertTenantId } from '../session-scope'
import { setPendingTenantCleanup } from './pending-cleanup'

export type TenantCleanupStatus = 'cleared' | 'skipped_preview' | 'no_tenant' | 'failed'

export interface TenantCleanupResult {
    ok: boolean
    status: TenantCleanupStatus
    tenantId: string | null
    code?: string
    message: string
    clearedTables?: number
    at: string
}

export interface ClearTenantLocalDataOptions {
    /** 测试/适配器可注入数据库打开/关闭；默认 openOfflineDatabase → closeOfflineDatabase */
    openDb?: () => Promise<LocalDatabase>
    closeDb?: (db: LocalDatabase) => Promise<void> | void
    now?: () => string
}

const AUDIT_LIMIT = 50
const auditLog: TenantCleanupResult[] = []

function record(result: TenantCleanupResult): TenantCleanupResult {
    auditLog.push(result)
    if (auditLog.length > AUDIT_LIMIT) auditLog.shift()
    return result
}

/** 清理审计记录（仅内存队列；测试/诊断用，不含任何口令/令牌） */
export function listTenantCleanupAudit(): TenantCleanupResult[] {
    return auditLog.slice()
}

export function clearTenantCleanupAudit(): void {
    auditLog.length = 0
}

/**
 * 清理指定租户的本地业务数据（统一入口）。
 * 不删除认证秘密存储；不触碰其他租户；不绕过 assertTenantId。
 */
export async function clearTenantLocalData(
    tenantId: string | null | undefined,
    options: ClearTenantLocalDataOptions = {},
): Promise<TenantCleanupResult> {
    const at = (options.now || (() => new Date().toISOString()))()
    const raw = String(tenantId ?? '').trim()
    if (!raw) {
        return record({
            ok: true,
            status: 'no_tenant',
            tenantId: null,
            message: '当前无租户，跳过本地业务数据清理',
            at,
        })
    }
    let db: LocalDatabase | null = null
    try {
        // 租户守卫：非法 tenantId 直接失败（不绕过 assertTenantId）
        const id = assertTenantId(raw)
        // 退出登录/切换租户：以当前（旧）tenantId 打开库进行清理。
        // skipPendingCleanup 标记内部特权清理操作：跳过 pending wait 与句柄守卫，
        // 使新租户已切换时仍能清理旧租户数据（clearTenantData 按显式 tenantId 删除）。
        db = await (options.openDb ? options.openDb() : openOfflineDatabase({ skipPendingCleanup: true }))
        if (!db) {
            return record({
                ok: false,
                status: 'failed',
                tenantId: id,
                code: 'NO_LOCAL_DB',
                message: '本地离线库不可用，无法清理租户数据',
                at,
            })
        }
        if (db.previewOnly) {
            // H5 previewOnly 无本地 SQLite：明确跳过并记录，不伪造清理成功
            return record({
                ok: true,
                status: 'skipped_preview',
                tenantId: id,
                message: 'H5 previewOnly 无本地 SQLite：已明确跳过离线租户清理（未执行删除，不视为已清理）',
                at,
            })
        }
        await clearTenantData(db, id)
        return record({
            ok: true,
            status: 'cleared',
            tenantId: id,
            clearedTables: TENANT_SCOPED_TABLES.length,
            message: '已清理当前租户本地业务数据',
            at,
        })
    } catch (error: any) {
        return record({
            ok: false,
            status: 'failed',
            tenantId: raw,
            code: String(error?.code || 'TENANT_CLEANUP_FAILED'),
            message: String(error?.message || '本地租户数据清理失败'),
            at,
        })
    } finally {
        if (db) {
            try {
                await (options.closeDb ? options.closeDb(db) : closeOfflineDatabase(db))
            } catch {
                /* 关闭失败不覆盖清理结果；数据库下一次打开仍会重新初始化 */
            }
        }
    }
}

let pendingToken = 0

/**
 * 切换租户：复用与 logout 相同的清理入口清理上一个租户的本地业务数据。
 * 同租户/无旧租户不清理；清理登记为 pending，openOfflineDatabase 正常打开前会等待完成。
 */
export function scheduleTenantSwitchCleanup(
    previousTenantId: string | null | undefined,
    nextTenantId: string | null | undefined,
    options: ClearTenantLocalDataOptions = {},
): Promise<TenantCleanupResult> | null {
    const prev = String(previousTenantId ?? '').trim()
    const next = String(nextTenantId ?? '').trim()
    if (!prev || prev === next) return null
    const token = ++pendingToken
    const run = clearTenantLocalData(prev, options)
    const tracked = run.finally(() => {
        if (token === pendingToken) setPendingTenantCleanup(null)
    })
    setPendingTenantCleanup(tracked)
    return tracked
}

