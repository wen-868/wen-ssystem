/**
 * ZXForm 离线层 · APP-PLUS 真实 SQLite 驱动
 *
 * 运行时探测优先 plus.sqlite（openDatabase/executeSql/selectSql/transaction），
 * 其次 uni.openDatabase 返回的 database 对象；探测不可用必须明确失败（SqliteUnavailableError），
 * 绝不静默降级到 localStorage / uni.setStorageSync。
 *
 * 说明：当前自动化环境（Node/Vitest）无法运行 APP-PLUS 真机运行时，
 * 真机 SQLite 打开/迁移/重开/清理验收如实记 BLOCKED/UNVERIFIED；
 * 本驱动逻辑可用注入 runtime 的适配器在自动化层验证（不代表真机通过）。
 */
import { LocalDbError, nowIso, normalizeSqlParams, type LocalDatabase, type LocalExecuteResult, type SqlValue } from './types'

export type AppSqliteRuntimeKind = 'plus.sqlite' | 'uni.openDatabase'

export interface AppSqliteRuntimeProbe {
    kind: AppSqliteRuntimeKind | null
    available: boolean
    reason?: string
}

function isFunction(value: unknown): value is (...args: any[]) => unknown {
    return typeof value === 'function'
}

/** 探测 APP-PLUS SQLite 运行时（不访问 localStorage） */
export function probeAppSqliteRuntime(scope: unknown = globalThis): AppSqliteRuntimeProbe {
    const root = scope as Record<string, any> | null | undefined
    const plusSqlite = root?.plus?.sqlite
    if (
        plusSqlite &&
        isFunction(plusSqlite.openDatabase) &&
        isFunction(plusSqlite.executeSql) &&
        isFunction(plusSqlite.selectSql)
    ) {
        return { kind: 'plus.sqlite', available: true }
    }
    const uniApi = root?.uni
    if (uniApi && isFunction(uniApi.openDatabase)) {
        return { kind: 'uni.openDatabase', available: true }
    }
    return {
        kind: null,
        available: false,
        reason: '未探测到 APP-PLUS SQLite 运行时（plus.sqlite / uni.openDatabase）',
    }
}

/** 兼容回调与 Promise 两种形态的运行时调用 */
function callRuntime<T>(invoke: (success: (value: T) => void, fail: (error: unknown) => void) => unknown): Promise<T> {
    return new Promise<T>((resolve, reject) => {
        let settled = false
        const done = (value: T): void => {
            if (settled) return
            settled = true
            resolve(value)
        }
        const fail = (error: unknown): void => {
            if (settled) return
            settled = true
            reject(error)
        }
        try {
            const returned = invoke(done, fail)
            if (returned && typeof (returned as Promise<T>).then === 'function') {
                const promise = returned as Promise<T>
                promise.then(done, fail)
            }
        } catch (error) {
            fail(error)
        }
    })
}

function unwrapRows(result: unknown): unknown[] {
    if (Array.isArray(result)) return result
    if (result && typeof result === 'object') {
        const obj = result as Record<string, unknown>
        if (Array.isArray(obj.rows)) return obj.rows
        if (Array.isArray(obj.result)) return obj.result
        if (Array.isArray(obj.data)) return obj.data
    }
    return []
}

export interface AppSqliteDriverOptions {
    name?: string
    location?: string
    /** 可注入运行时（测试/适配）；默认从 globalThis 探测 */
    runtime?: unknown
}

interface UniDatabaseHandle {
    executeSql?: (sql: string, args: SqlValue[], success: (res: unknown) => void, fail: (err: unknown) => void) => void
    selectSql?: (sql: string, args: SqlValue[], success: (res: unknown) => void, fail: (err: unknown) => void) => void
    transaction?: (
        fn: (tx: unknown) => void,
        success: (res?: unknown) => void,
        fail: (err: unknown) => void,
    ) => void
    close?: () => void
}

export class AppSqliteDriver implements LocalDatabase {
    readonly name: string
    readonly driver = 'app-sqlite' as const
    readonly previewOnly = false
    private readonly location: string
    private readonly runtimeScope: unknown
    private kind: AppSqliteRuntimeKind | null = null
    private opened = false
    private uniDb: UniDatabaseHandle | null = null

    constructor(options: AppSqliteDriverOptions = {}) {
        this.name = options.name || 'zxform_offline'
        this.location = options.location || 'default'
        this.runtimeScope = options.runtime ?? globalThis
    }

    static probe(scope: unknown = globalThis): AppSqliteRuntimeProbe {
        return probeAppSqliteRuntime(scope)
    }

    private runtime(): Record<string, any> {
        return (this.runtimeScope as Record<string, any>) || {}
    }

    async open(): Promise<void> {
        if (this.opened) return
        const probe = probeAppSqliteRuntime(this.runtimeScope)
        if (!probe.available || !probe.kind) {
            throw new LocalDbError(
                'SQLITE_UNAVAILABLE',
                `APP-PLUS SQLite 运行时不可用：${probe.reason || '未探测到'}（不会降级到 localStorage）`,
            )
        }
        const root = this.runtime()
        if (probe.kind === 'plus.sqlite') {
            const sqlite = root.plus.sqlite
            try {
                await callRuntime<unknown>((success, fail) => {
                    const ret = sqlite.openDatabase({
                        name: this.name,
                        location: this.location,
                        success,
                        fail,
                    })
                    return ret
                })
            } catch (error) {
                throw new LocalDbError('SQLITE_UNAVAILABLE', `plus.sqlite.openDatabase 失败: ${errorMessage(error)}`)
            }
            this.kind = 'plus.sqlite'
            this.opened = true
            return
        }
        // uni.openDatabase 形态：返回 database 对象（含 executeSql/selectSql）
        const uniApi = root.uni
        try {
            const db = await callRuntime<UniDatabaseHandle>((success, fail) => {
                const ret = uniApi.openDatabase({
                    name: this.name,
                    path: `_doc/${this.name}.db`,
                    success: (handle: UniDatabaseHandle) => success(handle),
                    fail,
                })
                return ret
            })
            if (!db || !isFunction(db.executeSql) || !isFunction(db.selectSql)) {
                throw new Error('uni.openDatabase 未返回可用的 database 对象（缺少 executeSql/selectSql）')
            }
            this.uniDb = db
            this.kind = 'uni.openDatabase'
            this.opened = true
        } catch (error) {
            throw new LocalDbError('SQLITE_UNAVAILABLE', `uni.openDatabase 失败: ${errorMessage(error)}`)
        }
    }

    async close(): Promise<void> {
        if (!this.opened) return
        const root = this.runtime()
        try {
            if (this.kind === 'plus.sqlite') {
                const sqlite = root.plus.sqlite
                if (isFunction(sqlite.closeDatabase)) {
                    await callRuntime<unknown>((success, fail) => sqlite.closeDatabase({ name: this.name, success, fail }))
                }
            } else if (this.uniDb && isFunction(this.uniDb.close)) {
                const handle = this.uniDb
                if (handle && isFunction(handle.close)) handle.close()
            }
        } catch {
            // 关闭失败不掩盖已打开的连接状态；标记为已关闭由下次 open 重新建立
        }
        this.uniDb = null
        this.opened = false
        this.kind = null
    }

    async execute(sql: string, params?: SqlValue[]): Promise<LocalExecuteResult> {
        this.assertOpen()
        const args = normalizeSqlParams(params)
        if (this.kind === 'plus.sqlite') {
            const sqlite = this.runtime().plus.sqlite
            const result = await this.invokePlus((success, fail) =>
                sqlite.executeSql({ name: this.name, sql, args, success, fail }),
            )
            return {
                rowsAffected: Number((result as Record<string, any> | undefined)?.rowsAffected ?? 0),
                insertId: (result as Record<string, any> | undefined)?.insertId,
            }
        }
        const db = this.uniDb
        if (!db || !isFunction(db.executeSql)) throw new LocalDbError('DB_NOT_OPEN', 'uni database 对象未就绪')
        const result = await callRuntime<unknown>((success, fail) => {
            const ret = db.executeSql!(sql, args, success, fail)
            return ret
        })
        return {
            rowsAffected: Number((result as Record<string, any> | undefined)?.rowsAffected ?? 0),
            insertId: (result as Record<string, any> | undefined)?.insertId,
        }
    }

    async query<T = Record<string, unknown>>(sql: string, params?: SqlValue[]): Promise<T[]> {
        this.assertOpen()
        const args = normalizeSqlParams(params)
        if (this.kind === 'plus.sqlite') {
            const sqlite = this.runtime().plus.sqlite
            const result = await this.invokePlus((success, fail) =>
                sqlite.selectSql({ name: this.name, sql, args, success, fail }),
            )
            return unwrapRows(result) as T[]
        }
        const db = this.uniDb
        if (!db || !isFunction(db.selectSql)) throw new LocalDbError('DB_NOT_OPEN', 'uni database 对象未就绪')
        const result = await callRuntime<unknown>((success, fail) => db.selectSql!(sql, args, success, fail))
        return unwrapRows(result) as T[]
    }

    async transaction<T>(fn: (tx: LocalDatabase) => Promise<T>): Promise<T> {
        this.assertOpen()
        if (this.kind === 'plus.sqlite') {
            const sqlite = this.runtime().plus.sqlite
            if (!isFunction(sqlite.transaction)) {
                throw new LocalDbError('SQLITE_UNAVAILABLE', 'plus.sqlite.transaction 不可用，无法保证事务回滚')
            }
            await this.invokePlus((success, fail) => sqlite.transaction({ name: this.name, operation: 'begin', success, fail }))
            try {
                const result = await fn(this)
                await this.invokePlus((success, fail) =>
                    sqlite.transaction({ name: this.name, operation: 'commit', success, fail }),
                )
                return result
            } catch (error) {
                try {
                    await this.invokePlus((success, fail) =>
                        sqlite.transaction({ name: this.name, operation: 'rollback', success, fail }),
                    )
                } catch {
                    // 回滚失败时保留原始错误
                }
                throw error
            }
        }
        // uni.openDatabase：通过 SQL 事务语句保证回滚
        await this.execute('BEGIN')
        try {
            const result = await fn(this)
            await this.execute('COMMIT')
            return result
        } catch (error) {
            try {
                await this.execute('ROLLBACK')
            } catch {
                // 回滚失败时保留原始错误
            }
            throw error
        }
    }

    private invokePlus<T>(invoke: (success: (value: T) => void, fail: (error: unknown) => void) => unknown): Promise<T> {
        return callRuntime<T>(invoke)
    }

    private assertOpen(): void {
        if (!this.opened) throw new LocalDbError('DB_NOT_OPEN', '数据库尚未打开（请先 await open()）')
    }
}

function errorMessage(error: unknown): string {
    if (error instanceof Error) return error.message
    if (typeof error === 'string') return error
    if (error && typeof error === 'object') {
        const obj = error as Record<string, unknown>
        if (typeof obj.message === 'string') return obj.message
        try {
            return JSON.stringify(obj)
        } catch {
            return '未知错误'
        }
    }
    return '未知错误'
}

/** 便捷创建 APP-PLUS SQLite 驱动 */
export function createAppSqliteDriver(options: AppSqliteDriverOptions = {}): AppSqliteDriver {
    return new AppSqliteDriver(options)
}

/** 给迁移器/仓库用的时间常量源 */
export const APP_SQLITE_DRIVER_NAME = 'zxform_offline'
export const APP_DB_TIME = nowIso
