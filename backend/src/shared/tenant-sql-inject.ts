/**
 * 租户条件 SQL 改写（MS-TOTAL-TRANSACTION-IDEMPOTENCY-01）
 *
 * config/database.ts 的 queryWithTenant 在连接池路径上使用同名逻辑的私有函数完成 tenant_id 注入。
 * 本次请求级幂等需要让环境事务内的 queryWithTenant 也走同一条事务连接，而 config/database.ts
 * 不在本卡允许修改路径内，因此在 shared 层提供一份逐字等价的改写实现（仅用于环境事务路径）。
 *
 * ⚠️ 口径必须与 config/database.ts 的 injectSelectTenant / injectInsertTenant / injectUpdateTenant /
 *    injectDeleteTenant 保持一致（S3-65 参数位、S3-207 列对列等值、R95-03 ORDER BY 前插入）。
 *    `__tests__/shared/tenant-sql-inject-parity.test.ts` 对两条路径的改写结果做逐例一致性断言，
 *    任何一侧漂移都会让该测试变红。
 */
import { shouldSkipTenantInjection } from "./tenant-scope";

export interface TenantSqlRewrite {
  modifiedSql: string;
  modifiedParams: unknown[];
}

/** 等价于 config/database.ts 的 injectTenantCondition */
export function injectTenantIntoSql(sql: string, params: unknown[], tenantId: string): TenantSqlRewrite {
  const trimmedSql = sql.trim().toUpperCase();

  if (trimmedSql.startsWith("SELECT")) {
    return injectSelectTenant(sql, params, tenantId);
  } else if (trimmedSql.startsWith("INSERT")) {
    return injectInsertTenant(sql, params, tenantId);
  } else if (trimmedSql.startsWith("UPDATE")) {
    return injectUpdateTenant(sql, params, tenantId);
  } else if (trimmedSql.startsWith("DELETE")) {
    return injectDeleteTenant(sql, params, tenantId);
  }

  return { modifiedSql: sql, modifiedParams: params };
}

/** 等价于 config/database.ts 的 injectSelectTenant */
function injectSelectTenant(sql: string, params: unknown[], tenantId: string): TenantSqlRewrite {
  if (shouldSkipTenantInjection(sql)) {
    return { modifiedSql: sql, modifiedParams: params };
  }

  const lowerSql = sql.toLowerCase();
  if (lowerSql.includes("where")) {
    const insertIndex = lowerSql.indexOf("where") + 5;
    const modifiedSql = sql.substring(0, insertIndex) + ` tenant_id = ? AND ` + sql.substring(insertIndex);
    return { modifiedSql, modifiedParams: [tenantId, ...params] };
  } else {
    const clauseMatch = lowerSql.search(/\b(order\s+by|group\s+by|limit|having)\b/);
    if (clauseMatch === -1) {
      const modifiedSql = sql + " WHERE tenant_id = ?";
      return { modifiedSql, modifiedParams: [...params, tenantId] };
    }
    const beforeClause = sql.substring(0, clauseMatch);
    const placeholderCount = (beforeClause.match(/\?/g) || []).length;
    const modifiedSql = beforeClause + " WHERE tenant_id = ? " + sql.substring(clauseMatch);
    return {
      modifiedSql,
      modifiedParams: [...params.slice(0, placeholderCount), tenantId, ...params.slice(placeholderCount)],
    };
  }
}

/** 等价于 config/database.ts 的 injectInsertTenant */
function injectInsertTenant(sql: string, params: unknown[], tenantId: string): TenantSqlRewrite {
  if (shouldSkipTenantInjection(sql)) {
    return { modifiedSql: sql, modifiedParams: params };
  }

  const insertMatch = sql.match(/INSERT\s+INTO\s+(\w+)\s*\(\s*([^)]+)\s*\)\s*VALUES\s*\(\s*([^)]+)\s*\)/i);
  if (insertMatch) {
    const [, tableName, fields, values] = insertMatch;
    const modifiedSql = `INSERT INTO ${tableName} (tenant_id, ${fields}) VALUES (?, ${values})`;
    return { modifiedSql, modifiedParams: [tenantId, ...params] };
  }

  return { modifiedSql: sql, modifiedParams: params };
}

/** 等价于 config/database.ts 的 injectUpdateTenant */
function injectUpdateTenant(sql: string, params: unknown[], tenantId: string): TenantSqlRewrite {
  if (shouldSkipTenantInjection(sql)) {
    return { modifiedSql: sql, modifiedParams: params };
  }

  const lowerSql = sql.toLowerCase();
  if (lowerSql.includes("where")) {
    const insertIndex = lowerSql.indexOf("where") + 5;
    const modifiedSql = sql.substring(0, insertIndex) + ` tenant_id = ? AND ` + sql.substring(insertIndex);
    const placeholdersBeforeWhere = (sql.substring(0, insertIndex).match(/\?/g) || []).length;
    const modifiedParams = [
      ...params.slice(0, placeholdersBeforeWhere),
      tenantId,
      ...params.slice(placeholdersBeforeWhere),
    ];
    return { modifiedSql, modifiedParams };
  } else {
    const modifiedSql = sql + " WHERE tenant_id = ?";
    return { modifiedSql, modifiedParams: [...params, tenantId] };
  }
}

/** 等价于 config/database.ts 的 injectDeleteTenant */
function injectDeleteTenant(sql: string, params: unknown[], tenantId: string): TenantSqlRewrite {
  return injectUpdateTenant(sql, params, tenantId);
}
