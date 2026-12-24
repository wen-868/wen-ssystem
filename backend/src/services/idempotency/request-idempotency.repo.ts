/**
 * 交易请求幂等的持久化访问（复用 217 t_sync_idempotency，不新增 schema）
 *
 * 记录键：(tenant_id, action, idempotency_key)，action 由服务端按端点固定映射（tx.*），
 * 与离线同步的 `sale.offline_order` 记录互不干扰。
 *
 * 关键不变量：本模块的 insertProcessing / markSucceeded 只接收"调用方事务的 conn"，
 * 由 request-idempotency.service 把它们与领域写入放进同一个事务：
 *  - 事务提交 ⇒ 幂等记录为 SUCCEEDED 且含首次响应快照；
 *  - 事务回滚 ⇒ 槽记录一起消失，绝不存在"可见的 PROCESSING"或"无单据的 SUCCEEDED"。
 */
import type { PoolConnection } from "mysql2/promise";
import { queryOneWithTenant, queryWithTenant } from "../../shared/db";

export interface IdempotencyRecordRow {
  payloadHash: string;
  status: string;
  responseJson: string | null;
  updatedAt: Date | string | null;
}

export interface AcquireSlotParams {
  tenantId: string;
  action: string;
  idempotencyKey: string;
  payloadHash: string;
  ttlDays: number;
}

/** 抢占执行权：唯一键冲突（ER_DUP_ENTRY）由调用方识别为"已有记录/并发占位"。 */
export async function insertProcessing(conn: PoolConnection, params: AcquireSlotParams): Promise<void> {
  await conn.execute(
    `INSERT INTO t_sync_idempotency (tenant_id, action, idempotency_key, payload_hash, status, expires_at)
     VALUES (?, ?, ?, ?, 'PROCESSING', DATE_ADD(NOW(), INTERVAL ? DAY))`,
    [params.tenantId, params.action, params.idempotencyKey, params.payloadHash, params.ttlDays]
  );
}

/**
 * 在调用方事务内把槽置为 SUCCEEDED 并写入首次响应 JSON。
 * 必须恰好命中 1 行；否则抛错让整个事务回滚（fail-closed，避免业务落单却没有可重放快照）。
 */
export async function markSucceeded(
  conn: PoolConnection,
  params: { tenantId: string; action: string; idempotencyKey: string; payloadHash: string; responseJson: string }
): Promise<void> {
  const [result] = await conn.execute(
    `UPDATE t_sync_idempotency
     SET status = 'SUCCEEDED', response_json = ?, response_status = 'SUCCESS',
         error_code = NULL, error_message = NULL, updated_at = NOW()
     WHERE tenant_id = ? AND action = ? AND idempotency_key = ? AND payload_hash = ? AND status = 'PROCESSING'`,
    [params.responseJson, params.tenantId, params.action, params.idempotencyKey, params.payloadHash]
  );
  const affected = Number((result as { affectedRows?: number } | undefined)?.affectedRows ?? 0);
  if (affected !== 1) {
    throw new Error(`幂等槽状态更新失败（affectedRows=${affected}），已回滚本次业务事务`);
  }
}

/** 读取既有记录（事务之外，连接池）。 */
export async function readRecord(
  tenantId: string,
  action: string,
  idempotencyKey: string
): Promise<IdempotencyRecordRow | null> {
  return queryOneWithTenant<IdempotencyRecordRow>(
    `SELECT payload_hash AS payloadHash, status, response_json AS responseJson, updated_at AS updatedAt
     FROM t_sync_idempotency
     WHERE tenant_id = ? AND action = ? AND idempotency_key = ?`,
    [tenantId, action, idempotencyKey],
    tenantId
  );
}

/**
 * 回收僵死 PROCESSING（仅当 updated_at 早于 staleSeconds 才删除）。
 * 说明：本实现从不提交 PROCESSING 行，因此可见的僵死 PROCESSING 只可能由旧版本/异常装置遗留；
 * 回收后重新抢占并执行一次。条件删除由数据库裁决，不依赖应用服务器时钟。
 */
export async function releaseStaleProcessing(
  tenantId: string,
  action: string,
  idempotencyKey: string,
  staleSeconds: number
): Promise<boolean> {
  const rows = await queryWithTenant<{ affectedRows?: number }>(
    `DELETE FROM t_sync_idempotency
     WHERE tenant_id = ? AND action = ? AND idempotency_key = ? AND status = 'PROCESSING'
       AND updated_at < DATE_SUB(NOW(), INTERVAL ? SECOND)`,
    [tenantId, action, idempotencyKey, staleSeconds],
    tenantId
  );
  const head = rows?.[0] as { affectedRows?: number } | undefined;
  return Number(head?.affectedRows ?? 0) > 0;
}

/** 清理历史 FAILED 记录（本实现不写 FAILED，仅兼容旧版本遗留）。 */
export async function deleteFailedRecord(tenantId: string, action: string, idempotencyKey: string): Promise<void> {
  await queryWithTenant(
    `DELETE FROM t_sync_idempotency
     WHERE tenant_id = ? AND action = ? AND idempotency_key = ? AND status = 'FAILED'`,
    [tenantId, action, idempotencyKey],
    tenantId
  );
}
