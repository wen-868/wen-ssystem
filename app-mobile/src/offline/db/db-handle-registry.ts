/**
 * ZXForm 离线层 · 本地数据库句柄生命周期治理（MS-MOB-ZXFORM-DB-HANDLE-LIFECYCLE-01）
 *
 * 问题：父卡已用 pending wait 保护「新打开本地数据库」路径，但切换租户/退出登录前
 * 已经持有旧 DB 句柄的页面仍可能继续用旧句柄读写，绕过 clearTenantLocalData 的租户隔离。
 *
 * 机制：
 *  - 每次 openOfflineDatabase 打开驱动时，通过 registerOpen 把句柄绑定当前 tenantId 与全局 epoch；
 *  - 退出登录/切换租户时调用 invalidateAllHandles，递增 epoch 并标记所有已注册句柄失效；
 *  - wrapDatabase 返回的代理对 query/execute/transaction 做守卫：句柄失效、epoch 不匹配或租户不一致时
 *    失败关闭（抛出 LocalDbError），不得静默返回旧租户数据；
 *  - transaction 内的 tx 同样被包装为同租户代理，守卫嵌套一致。
 *
 * 未注册的句柄（外部测试适配器等）不受本守卫管辖，避免影响既有测试。
 */
import { LocalDbError, type LocalDatabase, type SqlValue } from './types'

export interface HandleInfo {
    tenantId: string | null
    epoch: number
    invalidated: boolean
}

let currentEpoch = 0
let currentTenantId: string | null = null
const handleMap = new Map<LocalDatabase, HandleInfo>()

export function getCurrentDbEpoch(): number {
    return currentEpoch
}

export function getCurrentDbTenantId(): string | null {
    return currentTenantId
}

export function setCurrentDbTenantId(tenantId: string | null): void {
    currentTenantId = tenantId === null || tenantId === undefined ? null : String(tenantId)
}

/** 打开驱动时注册句柄：绑定 tenantId 与当前 epoch；同一时刻只允许一个租户的句柄集合共存 */
export function registerOpen(db: LocalDatabase, tenantId: string | null): void {
    const id = tenantId === null || tenantId === undefined ? null : String(tenantId)
    if (currentTenantId !== null && id !== null && id !== currentTenantId) {
        throw new LocalDbError(
            'TENANT_SCOPE_VIOLATION',
            `跨租户数据库句柄不允许共存：当前租户 ${currentTenantId}，新句柄租户 ${id}`,
        )
    }
    if (currentTenantId === null && id !== null) {
        currentTenantId = id
    }
    handleMap.set(db, { tenantId: id, epoch: currentEpoch, invalidated: false })
}

/** 退出登录/切换租户：递增 epoch、清空当前租户、标记全部已注册句柄失效 */
export function invalidateAllHandles(): void {
    currentEpoch += 1
    currentTenantId = null
    for (const info of handleMap.values()) {
        info.invalidated = true
    }
}

/** 守卫：句柄失效/epoch 不匹配/租户不一致时抛出，调用方不得静默继续 */
export function assertHandleValid(db: LocalDatabase): void {
    const info = handleMap.get(db)
    if (!info) return // 未注册句柄（外部测试适配器等）不受本守卫管辖
    if (info.invalidated || info.epoch !== currentEpoch) {
        throw new LocalDbError(
            'DB_HANDLE_INVALIDATED',
            '数据库句柄已因退出登录/切换租户失效，请重新打开数据库',
        )
    }
    if (info.tenantId !== null && currentTenantId !== null && info.tenantId !== currentTenantId) {
        throw new LocalDbError(
            'TENANT_SCOPE_VIOLATION',
            `句柄租户 ${info.tenantId} 与当前租户 ${currentTenantId} 不一致`,
        )
    }
}

/** 包装驱动为受守护的 LocalDatabase：query/execute/transaction 前先 assertHandleValid；transaction 内 tx 同样包装 */
export function wrapDatabase(db: LocalDatabase, tenantId: string | null): LocalDatabase {
    registerOpen(db, tenantId)
    const handler: ProxyHandler<LocalDatabase> = {
        get(target, prop) {
            if (prop === 'execute') {
                return async (sql: string, params?: SqlValue[]) => {
                    assertHandleValid(target)
                    return target.execute(sql, params)
                }
            }
            if (prop === 'query') {
                return async <T = Record<string, unknown>>(sql: string, params?: SqlValue[]) => {
                    assertHandleValid(target)
                    return target.query<T>(sql, params)
                }
            }
            if (prop === 'transaction') {
                return async <T = unknown>(fn: (tx: LocalDatabase) => Promise<T>) => {
                    assertHandleValid(target)
                    return target.transaction((tx) => fn(wrapDatabase(tx, tenantId)))
                }
            }
            if (prop === 'close') {
                return () => {
                    handleMap.delete(target)
                    return target.close()
                }
            }
            return Reflect.get(target, prop)
        },
    }
    return new Proxy<LocalDatabase>(db as LocalDatabase, handler)
}

export function unregisterHandle(db: LocalDatabase): void {
    handleMap.delete(db)
}

/** 仅用于测试：重置句柄注册表与 epoch，确保测试间隔离 */
export function resetHandleRegistryForTest(): void {
    handleMap.clear()
    currentEpoch = 0
    currentTenantId = null
}

export function listOpenHandles(): Array<{ tenantId: string | null; epoch: number; invalidated: boolean }> {
    return [...handleMap.values()].filter((info) => !info.invalidated)
}
