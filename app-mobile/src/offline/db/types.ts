/**
 * ZXForm 离线层 · 统一数据库接口 LocalDatabase
 *
 * 隔离 APP-PLUS 真实 SQLite 驱动、H5 仅开发预览适配与测试适配器。
 * H5 预览适配（previewOnly=true）不得作为离线验收依据；APP-PLUS 驱动探测不可用必须失败关闭。
 */

export type SqlValue = string | number | null | Uint8Array

export interface LocalExecuteResult {
    rowsAffected: number
    insertId?: number
}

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
    | 'TENANT_SCOPE_VIOLATION'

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
    execute(sql: string, params?: SqlValue[]): Promise<LocalExecuteResult>
    query<T = Record<string, unknown>>(sql: string, params?: SqlValue[]): Promise<T[]>
    transaction<T>(fn: (tx: LocalDatabase) => Promise<T>): Promise<T>
}

/** 参数归一化：布尔转 0/1，undefined 转 null，避免驱动不接受 undefined */
export function normalizeSqlParams(params?: SqlValue[]): Array<string | number | null | Uint8Array> {
    if (!params) return []
    return params.map((value) => {
        if (value === undefined) return null
        if (typeof value === 'boolean') return value ? 1 : 0
        return value
    })
}

/** ISO 时间字符串（统一写入 updated_at/created_at） */
export function nowIso(): string {
    return new Date().toISOString()
}
