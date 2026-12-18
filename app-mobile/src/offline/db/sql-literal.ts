/**
 * plus.sqlite 官方 executeSql/selectSql 不支持参数绑定（只有 name/sql/success/fail），
 * 因此这里按 SqlValue 类型把参数严格转成 SQL 字面量并内联进 SQL 文本：
 *  - 字符串：单引号包裹、内部单引号双写（''），拒绝 NUL 字符；
 *  - 数值：仅接受有限数值（拒绝 NaN/Infinity/-Infinity），-0 归一为 0；
 *  - null → NULL；Uint8Array → X'hex'；
 *  - 其他类型（boolean/object/undefined/function 等）一律拒绝（fail-closed）；
 *  - 占位符 ? 只在字符串/标识符/注释之外替换，数量必须与参数数量一致。
 */
import { LocalDbError, type SqlValue } from './types'

/** 把单个 SqlValue 转成安全 SQL 字面量 */
export function formatSqlLiteral(value: SqlValue): string {
    if (value === null) return 'NULL'
    if (typeof value === 'number') {
        if (!Number.isFinite(value)) {
            throw new LocalDbError('INVALID_SQL_PARAM', `SQL 数值参数必须为有限数值: ${String(value)}`)
        }
        if (Object.is(value, -0)) return '0'
        return String(value)
    }
    if (typeof value === 'string') {
        if (value.indexOf('\u0000') >= 0) {
            throw new LocalDbError('INVALID_SQL_PARAM', 'SQL 字符串参数不允许包含 NUL 字符')
        }
        return `'${value.replace(/'/g, "''")}'`
    }
    if (value instanceof Uint8Array) {
        let hex = ''
        for (const byte of value) hex += byte.toString(16).padStart(2, '0')
        return `X'${hex}'`
    }
    throw new LocalDbError('INVALID_SQL_PARAM', `不支持的 SQL 参数类型: ${typeof value}`)
}

function skipQuoted(sql: string, start: number, quote: string): number {
    let i = start + 1
    while (i < sql.length) {
        if (sql[i] === quote) {
            if (sql[i + 1] === quote) {
                i += 2
                continue
            }
            return i + 1
        }
        i += 1
    }
    return i
}

/**
 * 把 sql 中的 ? 占位符替换为参数对应的安全字面量；字符串/标识符/注释里的 ? 不替换。
 * 占位符与参数数量不一致时抛 SQL_PLACEHOLDER_MISMATCH（fail-closed）。
 */
export function buildSqlWithParams(sql: string, params?: SqlValue[]): string {
    if (typeof sql !== 'string' || sql.trim() === '') {
        throw new LocalDbError('INVALID_SQL_PARAM', 'SQL 不能为空')
    }
    const values = params ?? []
    const out: string[] = []
    let paramIndex = 0
    let i = 0
    while (i < sql.length) {
        const ch = sql[i]
        if (ch === "'" || ch === '"' || ch === '`') {
            const end = skipQuoted(sql, i, ch)
            out.push(sql.slice(i, end))
            i = end
            continue
        }
        if (ch === '-' && sql[i + 1] === '-') {
            const nl = sql.indexOf('\n', i + 2)
            const end = nl < 0 ? sql.length : nl + 1
            out.push(sql.slice(i, end))
            i = end
            continue
        }
        if (ch === '/' && sql[i + 1] === '*') {
            const close = sql.indexOf('*/', i + 2)
            const end = close < 0 ? sql.length : close + 2
            out.push(sql.slice(i, end))
            i = end
            continue
        }
        if (ch === '?') {
            if (paramIndex >= values.length) {
                throw new LocalDbError('SQL_PLACEHOLDER_MISMATCH', `SQL 占位符数量多于参数数量（参数 ${values.length} 个）`)
            }
            out.push(formatSqlLiteral(values[paramIndex]))
            paramIndex += 1
            i += 1
            continue
        }
        out.push(ch)
        i += 1
    }
    if (paramIndex !== values.length) {
        throw new LocalDbError(
            'SQL_PLACEHOLDER_MISMATCH',
            `SQL 占位符数量(${paramIndex})与参数数量(${values.length})不一致`,
        )
    }
    return out.join('')
}
