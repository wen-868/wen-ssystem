/**
 * 返工 R1/R2/R3/R5 官方形状回归（自动化层，仍不代表真机通过）：
 * - R1 openDatabase 传 name+path、不传 location；数据库名/路径校验防穿越；
 * - R2 plus.sqlite executeSql/selectSql 不收 args：参数安全内联为 SQL 字面量 + 注入反测；
 * - R3 executeSql success 回调无返回参数：不依赖 rowsAffected/insertId，仓库用事务内查询校验；
 * - R5 fake 按官方形状实现；uni.openDatabase 不作为已证通道；真机仍 BLOCKED/UNVERIFIED。
 */
import { describe, it, expect } from 'vitest'
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { join } from 'node:path'
import { createTestDb } from './helpers/test-db'
import { createOfficialPlusSqliteRuntime } from './helpers/official-plus-sqlite'
import {
    LocalDbError,
    buildSqlWithParams,
    formatSqlLiteral,
    getSchemaVersion,
    runMigrations,
} from '../src/offline/db/index'
import {
    APP_SQLITE_DRIVER_NAME,
    AppSqliteDriver,
    probeAppSqliteRuntime,
    resolveOfflineDriver,
    openLocalDatabaseWithMigrations,
} from '../src/offline/db/test-only'
import type { SqlValue } from '../src/offline/db/index'
import {
    deleteFormRecord,
    deleteOutboxRow,
    enqueueOutbox,
    getFormRecord,
    getLocalDocument,
    getOutboxRow,
    insertOutboxRow,
    listConflicts,
    recordConflict,
    resolveConflict,
    saveFormRecord,
    saveLocalDocument,
    updateLocalDocumentStatus,
} from '../src/offline/index'
import type { FormRecord } from '../src/zxform/core/index'
import type { OutboxRow } from '../src/offline/index'

const APP_MOBILE_DIR = fileURLToPath(new URL('..', import.meta.url))
const WORKTREE_ROOT = fileURLToPath(new URL('../..', import.meta.url))

function makeRecord(overrides: Partial<FormRecord> = {}): FormRecord {
    return {
        localId: 'official-rec',
        tenantId: 'tenant-official',
        formKey: 'zxform.engine.fixture',
        templateVersion: 2,
        values: { name: '官方形状记录', items: [] },
        status: 'draft',
        ...overrides,
    }
}

function expectDbCode(fn: () => unknown, code: string): void {
    try {
        fn()
    } catch (error) {
        expect(error).toBeInstanceOf(LocalDbError)
        expect((error as LocalDbError).code).toBe(code)
        return
    }
    throw new Error(`预期抛出 LocalDbError(${code})，但未抛出`)
}

async function openOfficialDriver() {
    const backing = createTestDb()
    const { runtime, records } = createOfficialPlusSqliteRuntime(backing)
    const driver = new AppSqliteDriver({ name: APP_SQLITE_DRIVER_NAME, runtime })
    await driver.open()
    await runMigrations(driver)
    return { backing, runtime, records, driver }
}

describe('R2 SQL 字面量安全参数（plus.sqlite 官方不支持 args）', () => {
    it('formatSqlLiteral：null/数值/字符串转义/二进制', () => {
        expect(formatSqlLiteral(null)).toBe('NULL')
        expect(formatSqlLiteral(0)).toBe('0')
        expect(formatSqlLiteral(-0)).toBe('0')
        expect(formatSqlLiteral(42)).toBe('42')
        expect(formatSqlLiteral(-3.5)).toBe('-3.5')
        expect(formatSqlLiteral('')).toBe("''")
        expect(formatSqlLiteral("O'Brien")).toBe("'O''Brien'")
        expect(formatSqlLiteral("' OR 1=1 --")).toBe("''' OR 1=1 --'")
        expect(formatSqlLiteral('备注 中文')).toBe("'备注 中文'")
        expect(formatSqlLiteral(new Uint8Array([0, 255]))).toBe("X'00ff'")
    })

    it('formatSqlLiteral：拒绝 NaN/Infinity/NUL/boolean/对象/undefined 等非法类型', () => {
        for (const bad of [NaN, Infinity, -Infinity]) {
            expectDbCode(() => formatSqlLiteral(bad), 'INVALID_SQL_PARAM')
        }
        expectDbCode(() => formatSqlLiteral('a\u0000b'), 'INVALID_SQL_PARAM')
        for (const bad of [true, false, {}, [], undefined, () => 1, BigInt(1)]) {
            expectDbCode(() => formatSqlLiteral(bad as unknown as SqlValue), 'INVALID_SQL_PARAM')
        }
    })

    it('buildSqlWithParams：按顺序替换 ?，不碰字符串/标识符/注释中的 ?', () => {
        const sql = "SELECT '?' AS q, \"a?b\", ? -- ? comment\n FROM t WHERE x = ? /* ? */ AND y = ?"
        const bound = buildSqlWithParams(sql, [1, "two'x", null])
        expect(bound).toBe(
            "SELECT '?' AS q, \"a?b\", 1 -- ? comment\n FROM t WHERE x = 'two''x' /* ? */ AND y = NULL",
        )
        expect(buildSqlWithParams('SELECT 1')).toBe('SELECT 1')
    })

    it('buildSqlWithParams：占位符与参数数量不一致/空 SQL 一律 fail-closed', () => {
        expectDbCode(() => buildSqlWithParams('SELECT ?', []), 'SQL_PLACEHOLDER_MISMATCH')
        expectDbCode(() => buildSqlWithParams('SELECT ? + ?', [1]), 'SQL_PLACEHOLDER_MISMATCH')
        expectDbCode(() => buildSqlWithParams('SELECT 1', [1]), 'SQL_PLACEHOLDER_MISMATCH')
        expectDbCode(() => buildSqlWithParams('   ', []), 'INVALID_SQL_PARAM')
        expectDbCode(() => buildSqlWithParams('SELECT ?', [NaN]), 'INVALID_SQL_PARAM')
    })

    it('真实 SQLite 注入反测：参数化查询字面量转义后无法绕过条件', async () => {
        const { driver } = await openOfficialDriver()
        await driver.execute('CREATE TABLE users (name TEXT NOT NULL)')
        await driver.execute('INSERT INTO users (name) VALUES (?)', ['admin'])
        const injected = await driver.query<{ name: string }>('SELECT name FROM users WHERE name = ?', ["' OR 1=1 --"])
        expect(injected).toEqual([])
        const exact = await driver.query<{ name: string }>('SELECT name FROM users WHERE name = ?', ['admin'])
        expect(exact).toHaveLength(1)
        expect(exact[0].name).toBe('admin')
        const quoted = await driver.query<{ name: string }>('SELECT name FROM users WHERE name = ?', ["O'Brien"])
        expect(quoted).toEqual([])
        // 删除条件同样无法被注入：注入串不匹配任何行
        await driver.execute('DELETE FROM users WHERE name = ?', ["' OR 1=1 --"])
        expect(await driver.query<{ name: string }>('SELECT name FROM users')).toHaveLength(1)
        await driver.close()
    })

    it('最终发送给 plus.sqlite 的 sql 文本已内联字面量，options 无 args 字段', async () => {
        const { driver, records } = await openOfficialDriver()
        await driver.execute('CREATE TABLE t (name TEXT, n REAL, b TEXT)')
        await driver.execute('INSERT INTO t (name, n, b) VALUES (?, ?, ?)', ["O'Brien", 2.5, null])
        const lastExecute = records.execute[records.execute.length - 1]
        expect(lastExecute.sql).toBe("INSERT INTO t (name, n, b) VALUES ('O''Brien', 2.5, NULL)")
        expect('args' in lastExecute).toBe(false)
        expect(Object.keys(lastExecute).sort()).toEqual(['name', 'sql'])
        const rows = await driver.query<{ name: string; n: number; b: string | null }>(
            'SELECT name, n, b FROM t WHERE name = ? AND n = ?',
            ["O'Brien", 2.5],
        )
        expect(rows).toEqual([{ name: "O'Brien", n: 2.5, b: null }])
        const lastSelect = records.select[records.select.length - 1]
        expect(lastSelect.sql).toBe("SELECT name, n, b FROM t WHERE name = 'O''Brien' AND n = 2.5")
        expect('args' in lastSelect).toBe(false)
        expect(Object.keys(lastSelect).sort()).toEqual(['name', 'sql'])
        await driver.close()
    })
})

describe('R1 openDatabase 官方形状：name+path，无 location；名称/路径防穿越', () => {
    it('默认与自定义 path 传给 openDatabase；options 含 path 不含 location', async () => {
        const backing = createTestDb()
        const { runtime, records } = createOfficialPlusSqliteRuntime(backing)
        const driver = new AppSqliteDriver({ runtime })
        expect(driver.name).toBe('zxform_offline')
        expect(driver.path).toBe('_doc/zxform_offline.db')
        await driver.open()
        expect(records.open).toHaveLength(1)
        expect(records.open[0]).toEqual({ name: 'zxform_offline', path: '_doc/zxform_offline.db' })
        expect('location' in records.open[0]).toBe(false)
        await driver.close()
        expect(records.close[0]).toEqual({ name: 'zxform_offline' })

        const custom = new AppSqliteDriver({ name: 'zxform_tenant_a', path: '_doc/custom.db', runtime })
        expect(custom.path).toBe('_doc/custom.db')
        await custom.open()
        expect(records.open[1]).toEqual({ name: 'zxform_tenant_a', path: '_doc/custom.db' })
        expect('location' in records.open[1]).toBe(false)
        await custom.close()
        await backing.close()
    })

    it('非法数据库名/路径被拒绝（INVALID_DB_NAME）', () => {
        for (const badName of ['', '../evil', 'a/b', 'a\\b', 'x y', '.hidden', 'a..b', 'a.b', 'a'.repeat(65), '中文名']) {
            expectDbCode(() => new AppSqliteDriver({ name: badName, runtime: {} }), 'INVALID_DB_NAME')
        }
        for (const badPath of ['_www/x.db', '_doc/../x.db', 'C:/x.db', '/sdcard/x.db', '_doc/a/b.db', '_doc/x.txt', 'x.db', '_doc/.db']) {
            expectDbCode(() => new AppSqliteDriver({ name: 'zxform_offline', path: badPath, runtime: {} }), 'INVALID_DB_NAME')
        }
        expect(new AppSqliteDriver({ name: 'zxform_offline', path: '_doc/ok_1.db', runtime: {} }).path).toBe('_doc/ok_1.db')
    })
})

describe('R3 官方 executeSql 成功回调无返回参数：不依赖 rowsAffected/insertId', () => {
    it('driver.execute 成功返回 undefined；仓库写入/删除/冲突/状态在官方无参回调下行为正确', async () => {
        const { driver, backing } = await openOfficialDriver()
        // driver.execute 只表示执行成功，返回 void（fake success 回调无返回参数）
        expect(await driver.execute('CREATE TABLE probe (id INTEGER PRIMARY KEY, name TEXT)')).toBeUndefined()
        expect(await driver.execute('INSERT INTO probe (id, name) VALUES (?, ?)', [1, 'x'])).toBeUndefined()
        expect((await driver.query<{ name: string }>('SELECT name FROM probe WHERE id = ?', [1]))[0].name).toBe('x')

        // 表单记录：保存、读回、删除返回 true、再删返回 false
        await saveFormRecord(driver, makeRecord({ localId: 'del-1' }))
        expect((await getFormRecord(driver, 'tenant-official', 'zxform.engine.fixture', 'del-1'))?.values.name).toBe('官方形状记录')
        expect(await deleteFormRecord(driver, 'tenant-official', 'zxform.engine.fixture', 'del-1')).toBe(true)
        expect(await deleteFormRecord(driver, 'tenant-official', 'zxform.engine.fixture', 'del-1')).toBe(false)

        // outbox：入队/去重/更新/删除不依赖 rowsAffected
        const op = {
            tenantId: 'tenant-official',
            action: 'sale.create',
            entityType: 'sale',
            entityId: 'client-official-1',
            payload: { note: '官方形状' },
        }
        const enqueued = await enqueueOutbox(driver, op)
        expect(enqueued.inserted).toBe(true)
        expect((await enqueueOutbox(driver, op)).inserted).toBe(false)
        expect((await getOutboxRow(driver, 'tenant-official', enqueued.idempotencyKey))?.status).toBe('pending')
        expect(await deleteOutboxRow(driver, 'tenant-official', enqueued.idempotencyKey)).toBe(true)
        expect(await deleteOutboxRow(driver, 'tenant-official', enqueued.idempotencyKey)).toBe(false)

        // insertOutboxRow 直接插入：首次 true、重复 false（事务内查询判定，不看 rowsAffected）
        const directRow: OutboxRow = {
            idempotencyKey: 'direct-key-1',
            tenantId: 'tenant-official',
            action: 'sale.create',
            entityType: 'sale',
            entityId: 'client-direct-1',
            payload: { a: 1 },
            status: 'pending',
            attempts: 0,
            nextRetryAt: null,
            lastError: null,
            errorCode: null,
            serverNo: null,
            serverId: null,
            createdAt: '2026-12-19T00:00:00.000Z',
            updatedAt: '2026-12-19T00:00:00.000Z',
        }
        expect(await insertOutboxRow(driver, directRow)).toBe(true)
        expect(await insertOutboxRow(driver, directRow)).toBe(false)
        expect(await deleteOutboxRow(driver, 'tenant-official', 'direct-key-1')).toBe(true)

        // 冲突记录：resolveConflict 先查存在性再更新，不依赖 rowsAffected
        await recordConflict(driver, 'tenant-official', { idempotencyKey: 'conflict-1', conflictCode: 'VERSION_CONFLICT' })
        expect((await listConflicts(driver, 'tenant-official', 'open')).length).toBe(1)
        expect(await resolveConflict(driver, 'tenant-official', 'conflict-1', { ok: true })).toBe(true)
        expect((await listConflicts(driver, 'tenant-official', 'open')).length).toBe(0)
        expect(await resolveConflict(driver, 'tenant-official', 'missing-conflict', { ok: true })).toBe(false)

        // 本地单据状态更新：存在返回 true、不存在返回 false
        await saveLocalDocument(driver, 'tenant-official', {
            clientId: 'client-doc-1',
            idempotencyKey: 'idem-doc-1',
            docType: 'sale',
            status: 'draft',
            payload: { note: '单据' },
            items: [{ lineNo: 1, skuId: 101, inputUnit: '颗', inputQty: 3, baseQty: 3, isGift: false }],
        })
        expect(await updateLocalDocumentStatus(driver, 'tenant-official', 'client-doc-1', { status: 'synced', billNo: 'XS-1' })).toBe(true)
        expect((await getLocalDocument(driver, 'tenant-official', 'client-doc-1'))?.status).toBe('synced')
        expect(await updateLocalDocumentStatus(driver, 'tenant-official', 'client-missing', { status: 'synced' })).toBe(false)

        await driver.close()
        await backing.close()
    })

    it('仓库源码不再引用 rowsAffected/insertId（不把官方不存在的回调字段当成功判据）', () => {
        for (const rel of [
            'src/offline/repositories/form-records.ts',
            'src/offline/repositories/local-documents.ts',
            'src/offline/repositories/outbox-repo.ts',
            'src/offline/repositories/sync-repo.ts',
            'src/offline/repositories/master-data.ts',
            'src/offline/db/database.ts',
            'src/offline/sync/outbox.ts',
        ]) {
            const text = readFileSync(join(APP_MOBILE_DIR, rel), 'utf8')
            expect(text, rel).not.toMatch(/rowsAffected\s*(\?\?|\.|\))/)
            expect(text, rel).not.toMatch(/insertId\s*(\?\?|\.|\))/)
        }
        const driverSource = readFileSync(join(APP_MOBILE_DIR, 'src/offline/db/app-sqlite-driver.ts'), 'utf8')
        expect(driverSource).toContain('Promise<void>')
        expect(driverSource).not.toMatch(/result\?\.rowsAffected|result\.rowsAffected/)
    })
})

describe('R5 官方形状 fake / 官方类型契约 / 通道收敛', () => {
    it('fake 严格按官方形状：传 location 或 args 会被 fake 拒绝', async () => {
        const backing = createTestDb()
        const { runtime } = createOfficialPlusSqliteRuntime(backing)
        const sqlite = (runtime as any).plus.sqlite
        await expect(
            new Promise<void>((resolve, reject) =>
                sqlite.openDatabase({ name: 'x', location: 'default', success: resolve, fail: reject }),
            ),
        ).rejects.toMatchObject({ message: expect.stringContaining('location') })
        await expect(
            new Promise<void>((resolve, reject) =>
                sqlite.executeSql({ name: 'x', sql: 'SELECT 1', args: [1], success: resolve, fail: reject }),
            ),
        ).rejects.toMatchObject({ message: expect.stringContaining('args') })
        await expect(
            new Promise<void>((resolve, reject) =>
                sqlite.selectSql({ name: 'x', sql: 'SELECT 1', args: [], success: resolve, fail: reject }),
            ),
        ).rejects.toMatchObject({ message: expect.stringContaining('args') })
    })

    it('fake 的 executeSql success 回调无返回参数：回调实参长度为 0', async () => {
        const backing = createTestDb()
        await backing.open()
        const official = createOfficialPlusSqliteRuntime(backing)
        const sqlite = (official.runtime as any).plus.sqlite
        let argCount = -1
        await new Promise<void>((resolve, reject) => {
            sqlite.executeSql({
                name: 'zxform_offline',
                sql: 'CREATE TABLE t (a INTEGER)',
                success: (...args: unknown[]) => {
                    argCount = args.length
                    resolve()
                },
                fail: reject,
            })
        })
        expect(argCount).toBe(0)
        await backing.close()
    })

    it('事务使用官方 name/operation 回调：begin/commit 提交、异常时 rollback 回滚', async () => {
        const { driver, records } = await openOfficialDriver()
        const txStart = records.transaction.length
        await driver.transaction(async (tx) => {
            await tx.execute('CREATE TABLE tx_probe (id INTEGER PRIMARY KEY, name TEXT)')
            await tx.execute('INSERT INTO tx_probe (id, name) VALUES (?, ?)', [1, 'committed'])
        })
        expect(records.transaction.slice(txStart).map((item) => item.operation)).toEqual(['begin', 'commit'])
        expect(await driver.query<{ name: string }>('SELECT name FROM tx_probe')).toHaveLength(1)

        await expect(
            driver.transaction(async (tx) => {
                await tx.execute('INSERT INTO tx_probe (id, name) VALUES (?, ?)', [2, 'rolled-back'])
                throw new Error('boom')
            }),
        ).rejects.toThrow('boom')
        expect(records.transaction.slice(txStart).map((item) => item.operation)).toEqual(['begin', 'commit', 'begin', 'rollback'])
        const rows = await driver.query<{ id: number }>('SELECT id FROM tx_probe ORDER BY id ASC')
        expect(rows.map((row) => Number(row.id))).toEqual([1])
        await driver.close()
    })

    it('官方类型契约（锁定的 @dcloudio/types@3.4.28）与驱动源码一致', () => {
        const dts = readFileSync(join(WORKTREE_ROOT, 'node_modules/@dcloudio/types/html5plus/plus.d.ts'), 'utf8')
        const blockOf = (name: string): string => {
            const start = dts.indexOf(`interface ${name} {`)
            expect(start, name).toBeGreaterThanOrEqual(0)
            const end = dts.indexOf('\n}', start)
            return dts.slice(start, end)
        }
        const openBlock = blockOf('PlusSqliteOpenDatabaseOptions')
        expect(openBlock).toContain('path?:')
        expect(openBlock).not.toContain('location')
        const executeBlock = blockOf('PlusSqliteExecuteSqlOptions')
        expect(executeBlock).not.toMatch(/\bargs\?:/)
        expect(executeBlock).toContain('回调函数无返回参数')
        const selectBlock = blockOf('PlusSqliteSelectSqlOptions')
        expect(selectBlock).not.toMatch(/\bargs\?:/)
        expect(selectBlock).toContain('JSON对象数组')

        const driverSource = readFileSync(join(APP_MOBILE_DIR, 'src/offline/db/app-sqlite-driver.ts'), 'utf8')
        expect(driverSource).toContain('sqlite.openDatabase({ name: this.name, path: this.path, success, fail })')
        expect(driverSource).not.toMatch(/location\s*:/)
        expect(driverSource).toContain('sqlite.executeSql({ name: this.name, sql: boundSql, success, fail })')
        expect(driverSource).toContain('sqlite.selectSql({ name: this.name, sql: boundSql, success, fail })')
        expect(driverSource).not.toMatch(/executeSql\(\{[^}]*\bargs\b/)
        expect(driverSource).not.toMatch(/selectSql\(\{[^}]*\bargs\b/)
    })

    it('通道只认官方 plus.sqlite：仅 uni.openDatabase 的运行时必须 SQLITE_UNAVAILABLE，不兜底', async () => {
        const uniOnly = { uni: { openDatabase() {}, executeSql() {}, selectSql() {} } }
        expect(probeAppSqliteRuntime(uniOnly)).toMatchObject({ kind: null, available: false })
        const driver = new AppSqliteDriver({ runtime: uniOnly })
        await expect(driver.open()).rejects.toMatchObject({ code: 'SQLITE_UNAVAILABLE' })
        expect(resolveOfflineDriver(uniOnly).previewOnly).toBe(true)
        expect(resolveOfflineDriver(uniOnly).driver).toBe('h5-preview')
    })

    it('当前 Node 环境仍无真实 APP-PLUS 运行时（真机验收 BLOCKED/UNVERIFIED，不用 fake 冒充）', () => {
        const probe = probeAppSqliteRuntime(globalThis)
        expect(probe.available).toBe(false)
        expect(probe.kind).toBeNull()
    })
})

// 让未直接使用的导入保持显式（避免误删）
void openLocalDatabaseWithMigrations
void getSchemaVersion
