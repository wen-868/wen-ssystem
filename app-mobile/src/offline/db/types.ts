/**
 * ZXForm 离线层 · 统一数据库接口 LocalDatabase
 *
 * 隔离 APP-PLUS 真实 SQLite 驱动、H5 仅开发预览适配与测试适配器。
 * H5 预览适配（previewOnly=true）不得作为离线验收依据；APP-PLUS 驱动探测不可用必须失败关闭。
 *
 * 语义约定（对齐 DCloud 官方 plus.sqlite）：
 *  - execute(sql, params)：成功只表示 SQL 已执行，返回 void；官方 executeSql 成功回调无返回参数，
 *    不使用 rowsAffected/insertId 作为成功判据。需要判断行是否存在/受影响时，由仓库在事务内查询校验。
 *  - query(sql, params)：返回行数组（官方 selectSql 成功回调返回 JSON 对象数组）。
 */

export type SqlValue = string | number | null | Uint8Array

/** 离线数据库错误码 */
export type LocalDbErrorCode =
    | 'SQLITE_UNAVAILABLE'
    | 'UNKNOWN_SCHEMA_VERSION'
    | 'MIGRATION_TARGET_INVALID'
    | 'MIGRATION_FAILED'
    | 'PREVIEW_ONLY'
    | 'SECRET_IN_LOCAL_DB'
    | 'INVALID_TENANT'
    | 'DB_NOT_OPEN'
    | 'DB_HANDLE_INVALIDATED'
    | 'TENANT_SCOPE_VIOLATION'
    | 'DOCUMENT_ALREADY_SYNCED'
    | 'INVALID_DB_NAME'
    | 'INVALID_SQL_PARAM'
    | 'SQL_PLACEHOLDER_MISMATCH'

export class LocalDbError extends Error {
    readonly code: LocalDbErrorCode

    constructor(code: LocalDbErrorCode, message: string) {
        super(message)
        this.name = 'LocalDbError'
        this.code = code
        Object.setPrototypeOf(this, LocalDbError.prototype)
    }
}

/** 统一数据库接口 */
export interface LocalDatabase {
    readonly name: string
    /** 驱动标识：app-sqlite（APP-PLUS 真实 SQLite）或 h5-preview（仅开发预览） */
    readonly driver: 'app-sqlite' | 'h5-preview'
    /** true 表示仅供 H5 开发预览，不得作为离线通过依据 */
    readonly previewOnly: boolean
    open(): Promise<void>
    close(): Promise<void>
    /** 执行增删改 SQL；成功返回 void（不提供 rowsAffected/insertId） */
    execute(sql: string, params?: SqlValue[]): Promise<void>
    query<T = Record<string, unknown>>(sql: string, params?: SqlValue[]): Promise<T[]>
    transaction<T>(fn: (tx: LocalDatabase) => Promise<T>): Promise<T>
}

/** ISO 时间字符串（统一写入 updated_at/created_at） */
export function nowIso(): string {
    return new Date().toISOString()
}
