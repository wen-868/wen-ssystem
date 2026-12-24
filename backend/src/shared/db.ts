/**
 * shared/db —— 数据库访问统一出口（MS-TOTAL-TRANSACTION-IDEMPOTENCY-01 增补环境事务感知）
 *
 * 原有口径：query / queryWithTenant / transaction 等直接透传 config/database.ts（连接池 + 独立事务）。
 * 本次增补：当请求处于"幂等环境事务"（shared/tx-context.ts 的 AsyncLocalStorage 上下文）内时，
 * 上述函数自动复用该事务连接，使请求处理链内部的 `transaction(async conn => ...)` 变为嵌套复用，
 * 其全部写入与幂等记录在同一事务提交/回滚。上下文之外的行为与原实现逐字一致（直接委托 rawDb）。
 */
export * from "../config/database";

import type mysql from "mysql2/promise";
import type { RowDataPacket, ResultSetHeader } from "mysql2";
import * as rawDb from "../config/database";
import { env } from "../config/env";
import { addTablePrefix } from "./migration";
import { getAmbientTransaction } from "./tx-context";
import { injectTenantIntoSql } from "./tenant-sql-inject";
import { recordQueryExecution } from "../middleware/slow-query-monitor";

function ambientConn() {
  return env.USE_MOCK_DB ? undefined : getAmbientTransaction()?.conn;
}

/** 原始 query（自动补 t_ 前缀）：在环境事务内走事务连接，否则走连接池。 */
export async function query<T = any>(sql: string, params: unknown[] = []) {
  const conn = ambientConn();
  if (!conn) return rawDb.query<T>(sql, params);
  const prefixed = addTablePrefix(sql);
  const start = Date.now();
  const [rows] = await conn.query(prefixed, params as never);
  recordQueryExecution(prefixed, params, Date.now() - start);
  return rows as T[];
}

export async function queryOne<T = any>(sql: string, params: unknown[] = []) {
  const rows = await query<T>(sql, params);
  return rows[0] ?? null;
}

/** 带租户注入的查询：环境事务内用同一套 tenant_id 改写规则后走事务连接。 */
export async function queryWithTenant<T = any>(sql: string, params: unknown[] = [], tenantId: string): Promise<T[]> {
  const conn = ambientConn();
  if (!conn) return rawDb.queryWithTenant<T>(sql, params, tenantId);
  const { modifiedSql, modifiedParams } = injectTenantIntoSql(sql, params, tenantId);
  const [result] = await conn.query(modifiedSql, modifiedParams as never);
  // 与 config/database.ts queryWithTenant 一致：INSERT/UPDATE/DELETE 的 ResultSetHeader 归一化为数组
  const rows = Array.isArray(result) ? result : [result];
  return rows as T[];
}

export async function queryOneWithTenant<T = any>(sql: string, params: unknown[] = [], tenantId: string): Promise<T | null> {
  const rows = await queryWithTenant<T>(sql, params, tenantId);
  return rows[0] ?? null;
}

export async function executeWithTenant(sql: string, params: unknown[] = [], tenantId: string): Promise<void> {
  await queryWithTenant(sql, params, tenantId);
}

/**
 * 事务入口：环境事务内 => 嵌套复用外层连接（不单独提交）；否则开启独立事务。
 */
export async function transaction<T>(runner: (conn: mysql.PoolConnection) => Promise<T>): Promise<T> {
  const conn = ambientConn();
  if (conn) return runner(conn);
  return rawDb.transaction(runner);
}

/**
 * 在事务中执行 SQL（替代 `(conn as any).execute`）。
 *
 * 类型签名与 queryWithTenant 对齐，但接收外部传入的 conn。
 * mysql2 的 PoolConnection.execute 已有完整重载签名，本函数仅做类型转换层，
 * 消除 `(conn as any).execute` 中的 any 逃逸。
 *
 * 注意：
 * 1. PoolConnection 类型必须从 `mysql2/promise` 导入（与 database.ts 的 transaction
 *    回调参数类型一致），从 `mysql2` 导入的 PoolConnection 是 callback 风格，两者不兼容。
 * 2. mysql2 的 execute 方法对 values 参数类型要求严格（ExecuteValues 递归联合类型），
 *    而 queryWithTenant 等对外接口用 unknown[]（与 QueryValues 兼容）。这里用 `as never`
 *    在内部绕过 ExecuteValues 的严格约束，不引入 any，对外保持 unknown[] 接口。
 *
 * 用法：
 *   const [rows] = await connExecute<XxxRow[]>(conn, "SELECT ...", [param]);
 *   const [result] = await connExecute<ResultSetHeader>(conn, "INSERT ...", [param]);
 */
export async function connExecute<T extends RowDataPacket[] | ResultSetHeader>(
  conn: mysql.PoolConnection,
  sql: string,
  params: unknown[] = []
): Promise<[T, unknown]> {
  return (await conn.execute(sql, params as never)) as [T, unknown];
}

/**
 * 在事务中查询多行（替代 `const [rows] = await (conn as any).execute(...)`）。
 *
 * 用法：
 *   const rows = await connQuery<XxxRow[]>(conn, "SELECT ...", [param]);
 */
export async function connQuery<T extends RowDataPacket[]>(
  conn: mysql.PoolConnection,
  sql: string,
  params: unknown[] = []
): Promise<T> {
  const [rows] = await conn.execute(sql, params as never);
  return rows as T;
}

/**
 * 在事务中查询单行（替代 `const [rows] = await (conn as any).execute(...); const x = rows[0]`）。
 *
 * 用法：
 *   const row = await connQueryOne<XxxRow>(conn, "SELECT ... WHERE id = ?", [id]);
 */
export async function connQueryOne<T extends RowDataPacket>(
  conn: mysql.PoolConnection,
  sql: string,
  params: unknown[] = []
): Promise<T | null> {
  const [rows] = await conn.execute(sql, params as never);
  const list = rows as T[];
  return list[0] ?? null;
}
