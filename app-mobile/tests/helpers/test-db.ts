// @ts-nocheck
/**
 * 自动化层测试适配器：把 Node 24 自带 node:sqlite 包装成 LocalDatabase。
 * 用于验证 schema v1 SQL / 迁移事务回滚 / 文件库重开持久化 / 租户清理。
 * 注意：这是自动化层真 SQL 引擎验证，不代表 APP-PLUS 真机运行时通过（真机 BLOCKED/UNVERIFIED）。
 */
import { DatabaseSync } from 'node:sqlite'
import type { LocalDatabase, LocalExecuteResult, SqlValue } from '../../src/offline/db/types'

function norm(params?: SqlValue[]): Array<string | number | null | Uint8Array> {
    return (params || []).map((value) => {
        if (value === undefined) return null
        if (typeof value === 'boolean') return value ? 1 : 0
        return value
    })
}

export class NodeSqliteTestDb implements LocalDatabase {
    readonly name: string
    readonly driver = 'app-sqlite' as const
    readonly previewOnly = false
    private readonly path: string
    private db: any = null

    constructor(path = ':memory:', name = 'zxform_test') {
        this.path = path
        this.name = name
    }

    private requireDb(): any {
        if (!this.db) throw new Error('测试数据库未打开')
        return this.db
    }

    async open(): Promise<void> {
        if (this.db) return
        this.db = new DatabaseSync(this.path)
    }

    /** 原样执行 SQL（事务控制语句用） */
    execRaw(sql: string): void {
        this.requireDb().exec(sql)
    }

    async close(): Promise<void> {
        if (!this.db) return
        this.db.close()
        this.db = null
    }

    async execute(sql: string, params?: SqlValue[]): Promise<LocalExecuteResult> {
        const db = this.requireDb()
        const info = db.prepare(sql).run(...norm(params))
        return {
            rowsAffected: Number(info?.changes ?? 0),
            insertId: info?.lastInsertRowid === undefined ? undefined : Number(info.lastInsertRowid),
        }
    }

    async query<T = Record<string, unknown>>(sql: string, params?: SqlValue[]): Promise<T[]> {
        const db = this.requireDb()
        const rows = db.prepare(sql).all(...norm(params))
        return (rows || []).map((row: any) => ({ ...row })) as T[]
    }

    async transaction<T>(fn: (tx: LocalDatabase) => Promise<T>): Promise<T> {
        const db = this.requireDb()
        db.exec('BEGIN')
        try {
            const result = await fn(this)
            db.exec('COMMIT')
            return result
        } catch (error) {
            try {
                db.exec('ROLLBACK')
            } catch {
                /* 回滚失败时保留原始错误 */
            }
            throw error
        }
    }
}

export function createTestDb(path = ':memory:'): NodeSqliteTestDb {
    return new NodeSqliteTestDb(path)
}
