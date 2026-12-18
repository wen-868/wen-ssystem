/**
 * ZXForm 离线层 · APP-PLUS 真实 SQLite 驱动（按 DCloud 官方 plus.sqlite API 契约实现）
 *
 * 官方契约（@dcloudio/types@3.4.28 html5plus/plus.d.ts）：
 *  - openDatabase({ name, path, success, fail })：必须传本地可写路径（推荐 _doc/x.db），无 location；
 *  - executeSql({ name, sql, success, fail })：无 args，成功回调无返回参数（不能依赖 rowsAffected/insertId）；
 *  - selectSql({ name, sql, success, fail })：无 args，成功回调返回行 JSON 数组；
 *  - transaction({ name, operation: begin|commit|rollback, success, fail })；closeDatabase({ name, success, fail })。
 *
 * 参数执行：plus.sqlite 不支持参数绑定，本驱动用 buildSqlWithParams 生成安全 SQL 字面量后再发送。
 * 影响行数：官方成功回调不返回，本驱动 execute 返回 void；仓库成功判据改为事务内查询/预读校验。
 * 运行时通道：只认官方 plus.sqlite；未证实的其它数据库接口不作为通道，探测不到即 SQLITE_UNAVAILABLE。
 *
 * 说明：当前自动化环境（Node/Vitest）无法运行 APP-PLUS 真机运行时，
 * 真机 SQLite 打开/迁移/重开/清理验收如实记 BLOCKED/UNVERIFIED；
 * 注入“官方形状”fake 的自动化只验证驱动逻辑，不代表真机通过。
 */
import { LocalDbError, nowIso, type LocalDatabase, type SqlValue } from './types'
import { buildSqlWithParams } from './sql-literal'

export type AppSqliteRuntimeKind = 'plus.sqlite'

export interface AppSqliteRuntimeProbe {
    kind: AppSqliteRuntimeKind | null
    available: boolean
    reason?: string
}

const DB_NAME_RE = /^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$/
const DB_PATH_RE = /^_doc\/[A-Za-z0-9][A-Za-z0-9_-]{0,63}\.db$/

function isFunction(value: unknown): value is (...args: any[]) => unknown {
    return typeof value === 'function'
}

/** 数据库名校验：禁止路径分隔符/空白/.. 等，避免路径穿越与非法文件名 */
export function assertValidDatabaseName(name: unknown): string {
    if (typeof name !== 'string' || !DB_NAME_RE.test(name)) {
        throw new LocalDbError(
            'INVALID_DB_NAME',
            `非法数据库名（仅允许字母数字开头，字母数字/_/-，1-64 字符；禁止路径分隔符、空白与 ..）: ${String(name)}`,
        )
    }
    return name
}

/** 解析并校验官方要求的本地可写路径：默认 _doc/<name>.db；只接受 _doc/<safe>.db */
export function resolveDatabasePath(name: unknown, path?: unknown): string {
    const safeName = assertValidDatabaseName(name)
    if (path === undefined || path === null || path === '') return `_doc/${safeName}.db`
    if (typeof path !== 'string' || !DB_PATH_RE.test(path)) {
        throw new LocalDbError('INVALID_DB_NAME', `非法数据库路径（必须为 _doc/<name>.db，禁止路径穿越）: ${String(path)}`)
    }
    return path
}

/** 探测 APP-PLUS 官方 SQLite 运行时（plus.sqlite）；不访问 localStorage，不认未证实的其它接口 */
export function probeAppSqliteRuntime(scope: unknown = globalThis): AppSqliteRuntimeProbe {
    const root = scope as Record<string, any> | null | undefined
    const plusSqlite = root?.plus?.sqlite
    if (
        plusSqlite &&
        isFunction(plusSqlite.openDatabase) &&
        isFunction(plusSqlite.executeSql) &&
        isFunction(plusSqlite.selectSql) &&
        isFunction(plusSqlite.transaction)
    ) {
        return { kind: 'plus.sqlite', available: true }
    }
    return {
        kind: null,
        available: false,
        reason: '未探测到 APP-PLUS 官方 plus.sqlite 运行时（openDatabase/executeSql/selectSql/transaction）',
    }
}

export interface AppSqliteDriverOptions {
    name?: string
    /** 官方本地路径，默认 `_doc/<name>.db`；只接受 `_doc/<safe>.db` */
    path?: string
    /** 可注入运行时（测试/适配）；默认从 globalThis 探测 */
    runtime?: unknown
}

export class AppSqliteDriver implements LocalDatabase {
    readonly name: string
    readonly path: string
    readonly driver = 'app-sqlite' as const
    readonly previewOnly = false
    private readonly runtimeScope: unknown
    private opened = false

    constructor(options: AppSqliteDriverOptions = {}) {
        this.name = assertValidDatabaseName(options.name ?? 'zxform_offline')
        this.path = resolveDatabasePath(this.name, options.path)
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
        if (!probe.available || probe.kind !== 'plus.sqlite') {
            throw new LocalDbError(
                'SQLITE_UNAVAILABLE',
                `APP-PLUS SQLite 运行时不可用：${probe.reason || '未探测到'}（不会降级到 localStorage）`,
            )
        }
        const sqlite = this.runtime().plus.sqlite
        try {
            await this.invokeVoid((success, fail) =>
                sqlite.openDatabase({ name: this.name, path: this.path, success, fail }),
            )
        } catch (error) {
            throw new LocalDbError('SQLITE_UNAVAILABLE', `plus.sqlite.openDatabase 失败: ${errorMessage(error)}`)
        }
        this.opened = true
    }

    async close(): Promise<void> {
        if (!this.opened) return
        const sqlite = this.runtime().plus.sqlite
        try {
            if (isFunction(sqlite.closeDatabase)) {
                await this.invokeVoid((success, fail) => sqlite.closeDatabase({ name: this.name, success, fail }))
            }
        } catch {
            // 关闭失败不掩盖已打开的连接状态；标记为已关闭由下次 open 重新建立
        }
        this.opened = false
    }

    /**
     * 执行增删改 SQL：参数经 buildSqlWithParams 安全内联为字面量，不向官方 API 传 args；
     * 官方 executeSql 成功回调无返回参数，因此返回 void（不依赖 rowsAffected/insertId）。
     */
    async execute(sql: string, params?: SqlValue[]): Promise<void> {
        this.assertOpen()
        const boundSql = buildSqlWithParams(sql, params)
        const sqlite = this.runtime().plus.sqlite
        await this.invokeVoid((success, fail) =>
            sqlite.executeSql({ name: this.name, sql: boundSql, success, fail }),
        )
    }

    /** 执行查询 SQL：参数安全内联；官方 selectSql 成功回调返回行 JSON 数组 */
    async query<T = Record<string, unknown>>(sql: string, params?: SqlValue[]): Promise<T[]> {
        this.assertOpen()
        const boundSql = buildSqlWithParams(sql, params)
        const sqlite = this.runtime().plus.sqlite
        const rows = await this.invokeRows((success, fail) =>
            sqlite.selectSql({ name: this.name, sql: boundSql, success, fail }),
        )
        return rows as T[]
    }

    async transaction<T>(fn: (tx: LocalDatabase) => Promise<T>): Promise<T> {
        this.assertOpen()
        const sqlite = this.runtime().plus.sqlite
        if (!isFunction(sqlite.transaction)) {
            throw new LocalDbError('SQLITE_UNAVAILABLE', 'plus.sqlite.transaction 不可用，无法保证事务回滚')
        }
        await this.invokeVoid((success, fail) =>
            sqlite.transaction({ name: this.name, operation: 'begin', success, fail }),
        )
        try {
            const result = await fn(this)
            await this.invokeVoid((success, fail) =>
                sqlite.transaction({ name: this.name, operation: 'commit', success, fail }),
            )
            return result
        } catch (error) {
            try {
                await this.invokeVoid((success, fail) =>
                    sqlite.transaction({ name: this.name, operation: 'rollback', success, fail }),
                )
            } catch {
                // 回滚失败时保留原始错误
            }
            throw error
        }
    }

    /** 官方成功回调无返回参数；忽略任何 success 参数，也不要求运行时返回 Promise */
    private invokeVoid(invoke: (success: () => void, fail: (error: unknown) => void) => unknown): Promise<void> {
        return new Promise<void>((resolve, reject) => {
            let settled = false
            const done = (): void => {
                if (settled) return
                settled = true
                resolve()
            }
            const fail = (error: unknown): void => {
                if (settled) return
                settled = true
                reject(error)
            }
            try {
                const returned = invoke(done, fail)
                if (returned && typeof (returned as Promise<unknown>).then === 'function') {
                    const promise = returned as Promise<unknown>
                    promise.then(
                        () => done(),
                        fail,
                    )
                }
            } catch (error) {
                fail(error)
            }
        })
    }

    /** 官方 selectSql 成功回调参数必须是行数组（JSON 对象数组），否则 fail-closed */
    private invokeRows(invoke: (success: (rows: unknown) => void, fail: (error: unknown) => void) => unknown): Promise<unknown[]> {
        return new Promise<unknown[]>((resolve, reject) => {
            let settled = false
            const done = (rows: unknown): void => {
                if (settled) return
                settled = true
                if (!Array.isArray(rows)) {
                    reject(new Error('plus.sqlite.selectSql 成功回调必须返回行数组'))
                    return
                }
                resolve(rows)
            }
            const fail = (error: unknown): void => {
                if (settled) return
                settled = true
                reject(error)
            }
            try {
                const returned = invoke(done, fail)
                if (returned && typeof (returned as Promise<unknown>).then === 'function') {
                    const promise = returned as Promise<unknown>
                    promise.then(done, fail)
                }
            } catch (error) {
                fail(error)
            }
        })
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
