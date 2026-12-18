// @ts-nocheck
/**
 * 官方形状的 plus.sqlite fake（仅自动化层；不代表真机通过）
 *
 * 严格按 DCloud 官方 API 形状（@dcloudio/types@3.4.28 html5plus/plus.d.ts）：
 *  - openDatabase({ name, path, success, fail })：必须有 path；传 location 直接 fail；
 *  - executeSql({ name, sql, success, fail })：无 args（传 args 直接 fail）；success 回调**无返回参数**；
 *  - selectSql({ name, sql, success, fail })：无 args；success 回调返回行数组；
 *  - transaction({ name, operation: begin|commit|rollback, success, fail })；
 *  - closeDatabase({ name, success, fail })。
 * 方法返回 void（回调形态），与官方类型一致，不返回 Promise、不返回 rowsAffected/insertId。
 */
import type { NodeSqliteTestDb } from './test-db'

export interface OfficialPlusSqliteRecords {
    open: Array<Record<string, unknown>>
    execute: Array<Record<string, unknown>>
    select: Array<Record<string, unknown>>
    transaction: Array<Record<string, unknown>>
    close: Array<Record<string, unknown>>
}

export function createOfficialPlusSqliteRuntime(backing: NodeSqliteTestDb): {
    runtime: { plus: { sqlite: Record<string, (...args: any[]) => void> } }
    records: OfficialPlusSqliteRecords
} {
    const records: OfficialPlusSqliteRecords = { open: [], execute: [], select: [], transaction: [], close: [] }

    const toRecord = (options: Record<string, unknown>): Record<string, unknown> => {
        const copy: Record<string, unknown> = {}
        for (const key of Object.keys(options || {})) {
            if (key === 'success' || key === 'fail') continue
            copy[key] = options[key]
        }
        return copy
    }

    const sqlite = {
        openDatabase(options: any) {
            records.open.push(toRecord(options))
            if (!options || typeof options !== 'object') {
                options?.fail?.({ message: 'openDatabase options required' })
                return
            }
            if ('location' in options) {
                options.fail?.({ message: 'official plus.sqlite.openDatabase does not accept location' })
                return
            }
            if (typeof options.name !== 'string' || options.name === '') {
                options.fail?.({ message: 'openDatabase name required' })
                return
            }
            if (typeof options.path !== 'string' || options.path === '') {
                options.fail?.({ message: 'openDatabase path required' })
                return
            }
            if (!/^_doc\/[A-Za-z0-9][A-Za-z0-9_-]*\.db$/.test(options.path)) {
                options.fail?.({ message: `openDatabase path must be local writable _doc/<name>.db: ${options.path}` })
                return
            }
            backing.open().then(
                () => options.success?.(),
                (error: unknown) => options.fail?.(error),
            )
        },
        executeSql(options: any) {
            records.execute.push(toRecord(options))
            if (!options || typeof options !== 'object') {
                options?.fail?.({ message: 'executeSql options required' })
                return
            }
            if ('args' in options) {
                options.fail?.({ message: 'official plus.sqlite.executeSql does not accept args' })
                return
            }
            const runOne = (statement: unknown): Promise<void> => {
                if (typeof statement !== 'string' || statement.trim() === '') {
                    return Promise.reject(new Error('executeSql sql must be non-empty string'))
                }
                return backing.execute(statement, [])
            }
            const statements = Array.isArray(options.sql) ? options.sql : [options.sql]
            ;(async () => {
                try {
                    for (const statement of statements) await runOne(statement)
                    // 官方：成功回调无返回参数
                    options.success?.()
                } catch (error) {
                    options.fail?.(error)
                }
            })()
        },
        selectSql(options: any) {
            records.select.push(toRecord(options))
            if (!options || typeof options !== 'object') {
                options?.fail?.({ message: 'selectSql options required' })
                return
            }
            if ('args' in options) {
                options.fail?.({ message: 'official plus.sqlite.selectSql does not accept args' })
                return
            }
            if (typeof options.sql !== 'string' || options.sql.trim() === '') {
                options.fail?.({ message: 'selectSql sql must be non-empty string' })
                return
            }
            backing.query(options.sql, []).then(
                (rows) => options.success?.(rows),
                (error: unknown) => options.fail?.(error),
            )
        },
        transaction(options: any) {
            records.transaction.push(toRecord(options))
            if (!options || typeof options !== 'object') {
                options?.fail?.({ message: 'transaction options required' })
                return
            }
            if (!['begin', 'commit', 'rollback'].includes(options.operation)) {
                options.fail?.({ message: `invalid transaction operation: ${String(options.operation)}` })
                return
            }
            try {
                const statement = options.operation === 'begin' ? 'BEGIN' : options.operation === 'commit' ? 'COMMIT' : 'ROLLBACK'
                backing.execRaw(statement)
                options.success?.()
            } catch (error) {
                options.fail?.(error)
            }
        },
        closeDatabase(options: any) {
            records.close.push(toRecord(options))
            options?.success?.()
        },
    }

    return { runtime: { plus: { sqlite } }, records }
}
