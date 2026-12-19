/**
 * 同步幂等记录服务（MS-TOTAL-OFFLINE-SYNC-CONTRACT-01）
 *
 * 以服务端 t_sync_idempotency 记录为最终权威，唯一键 (tenant_id, action, idempotency_key)：
 *  - 相同请求摘要重复提交：返回第一次成功结果（replayed=true），不重复执行领域动作；
 *  - 相同幂等键但请求摘要不同：抛 PAYLOAD_MISMATCH（409），不覆盖第一次结果；
 *  - 并发重复请求：仅一个请求能 INSERT 成功执行，另一个等待其完成并返回同一结果；
 *    超过等待窗口仍在处理中返回 SYNC_IN_PROGRESS（409），超时 PROCESSING 可被接管；
 *  - 执行失败：释放 PROCESSING 记录（允许同一幂等键修正后重试），不把半成品响应伪装成成功。
 */
import { createHash } from "node:crypto";
import { queryOneWithTenant, queryWithTenant } from "../../shared/db";
import { AppError } from "../../shared/app-error";

/** 离线销售单提交动作标识（与唯一键 action 列同值） */
export const SYNC_IDEMPOTENCY_ACTION_OFFLINE_ORDER = "sale.offline_order";

/** 幂等记录保留天数（过期清理由运维/定时按 expires_at 回收） */
export const SYNC_IDEMPOTENCY_TTL_DAYS = 7;

/** 等待并发请求完成的轮询次数与间隔（总计约 6 秒） */
export const SYNC_IDEMPOTENCY_WAIT_ATTEMPTS = 30;
export const SYNC_IDEMPOTENCY_WAIT_MS = 200;

/** PROCESSING 记录超过该时长视为僵死可被接管 */
export const SYNC_IDEMPOTENCY_STALE_SECONDS = 60;

export class SyncIdempotencyError extends AppError {
  public readonly code: string;
  constructor(code: string, message: string, statusCode = 409) {
    super(message, statusCode);
    this.name = "SyncIdempotencyError";
    this.code = code;
  }
}

/** 规范化 JSON：对象键排序、忽略 undefined，保证同一请求体摘要稳定 */
export function canonicalSyncJson(value: unknown): string {
  if (value === null) return "null";
  if (value === undefined) return "null";
  if (typeof value === "number") return Number.isFinite(value) ? JSON.stringify(value) : "null";
  if (typeof value === "string" || typeof value === "boolean") return JSON.stringify(value);
  if (Array.isArray(value)) return "[" + value.map((v) => canonicalSyncJson(v)).join(",") + "]";
  if (typeof value === "object") {
    const obj = value as Record<string, unknown>;
    const keys = Object.keys(obj)
      .filter((k) => obj[k] !== undefined)
      .sort();
    return "{" + keys.map((k) => JSON.stringify(k) + ":" + canonicalSyncJson(obj[k])).join(",") + "}";
  }
  return "null";
}

export function hashSyncPayload(payload: unknown): string {
  return createHash("sha256").update(canonicalSyncJson(payload)).digest("hex");
}

interface SyncIdempotencyRow {
  id?: number | string;
  payloadHash?: string;
  payload_hash?: string;
  status?: string;
  responseJson?: string | Record<string, unknown> | null;
  response_json?: string | Record<string, unknown> | null;
  errorCode?: string | null;
  error_code?: string | null;
  errorMessage?: string | null;
  error_message?: string | null;
  updatedAt?: string | Date;
  updated_at?: string | Date;
}

export interface SyncIdempotencyResult<T> {
  /** true = 命中既有成功记录（重放）；false = 本次首次成功执行 */
  replayed: boolean;
  result: T;
}

function isDuplicateKeyError(err: unknown): boolean {
  const e = (err ?? {}) as { code?: string; errno?: number; message?: string };
  return e.code === "ER_DUP_ENTRY" || e.errno === 1062 || /Duplicate entry/i.test(String(e.message ?? ""));
}

function parseResponse<T>(row: SyncIdempotencyRow): T {
  const raw = row.responseJson ?? row.response_json;
  if (raw === null || raw === undefined) return null as T;
  if (typeof raw === "string") {
    try {
      return JSON.parse(raw) as T;
    } catch {
      throw new SyncIdempotencyError("IDEMPOTENCY_RECORD_CORRUPT", "幂等记录响应内容损坏，请人工核对", 409);
    }
  }
  return raw as unknown as T;
}

async function readRecord(
  tenantId: string,
  action: string,
  idempotencyKey: string
): Promise<SyncIdempotencyRow | null> {
  return queryOneWithTenant<SyncIdempotencyRow>(
    `SELECT id, payload_hash AS payloadHash, status,
            response_json AS responseJson, response_status AS responseStatus,
            error_code AS errorCode, error_message AS errorMessage,
            updated_at AS updatedAt
     FROM t_sync_idempotency
     WHERE tenant_id = ? AND action = ? AND idempotency_key = ?`,
    [tenantId, action, idempotencyKey],
    tenantId
  );
}

async function releaseProcessing(
  tenantId: string,
  action: string,
  idempotencyKey: string,
  payloadHash: string
): Promise<void> {
  try {
    await queryWithTenant(
      `DELETE FROM t_sync_idempotency
       WHERE tenant_id = ? AND action = ? AND idempotency_key = ? AND status = 'PROCESSING' AND payload_hash = ?`,
      [tenantId, action, idempotencyKey, payloadHash],
      tenantId
    );
  } catch {
    // 释放失败不掩盖原始业务错误（僵死 PROCESSING 由超时接管兜底）
  }
}

async function releaseStaleProcessing(
  tenantId: string,
  action: string,
  idempotencyKey: string,
  staleSeconds: number
): Promise<boolean> {
  const rows = await queryWithTenant<Record<string, unknown>>(
    `DELETE FROM t_sync_idempotency
     WHERE tenant_id = ? AND action = ? AND idempotency_key = ? AND status = 'PROCESSING'
       AND updated_at < DATE_SUB(NOW(), INTERVAL ? SECOND)`,
    [tenantId, action, idempotencyKey, staleSeconds],
    tenantId
  );
  const head = rows?.[0] as { affectedRows?: number } | undefined;
  return Number(head?.affectedRows ?? 0) > 0;
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

type WaitOutcome<T> =
  | { kind: "succeeded"; result: T }
  | { kind: "released" }
  | { kind: "mismatch" }
  | { kind: "timeout" };

async function waitForCompletion<T>(
  tenantId: string,
  action: string,
  idempotencyKey: string,
  payloadHash: string,
  attempts: number,
  waitMs: number
): Promise<WaitOutcome<T>> {
  for (let i = 0; i < attempts; i++) {
    await sleep(waitMs);
    const row = await readRecord(tenantId, action, idempotencyKey);
    if (!row) return { kind: "released" };
    const rowHash = String(row.payloadHash ?? row.payload_hash ?? "");
    if (rowHash !== payloadHash) return { kind: "mismatch" };
    if (row.status === "SUCCEEDED") return { kind: "succeeded", result: parseResponse<T>(row) };
    if (row.status === "FAILED") return { kind: "released" };
  }
  return { kind: "timeout" };
}

export interface ExecuteSyncIdempotentParams<T> {
  tenantId: string;
  action: string;
  idempotencyKey: string;
  payloadHash: string;
  execute: () => Promise<T>;
  ttlDays?: number;
  waitAttempts?: number;
  waitMs?: number;
  staleSeconds?: number;
}

/**
 * 在服务端幂等边界内执行一次同步动作。
 *
 * 关键不变量：
 *  1. 只有 INSERT 到唯一键成功的请求才执行 `execute()`（并发下仅一路成功执行）；
 *  2. `execute()` 失败 ⇒ 删除 PROCESSING 记录并原样抛出（允许重试，不存半成品）；
 *  3. 成功 ⇒ 在同一记录写入 status=SUCCEEDED 与 response_json，后续重放直接返回该 JSON。
 */
export async function executeSyncIdempotent<T>(
  params: ExecuteSyncIdempotentParams<T>
): Promise<SyncIdempotencyResult<T>> {
  const {
    tenantId,
    action,
    idempotencyKey,
    payloadHash,
    execute,
    ttlDays = SYNC_IDEMPOTENCY_TTL_DAYS,
    waitAttempts = SYNC_IDEMPOTENCY_WAIT_ATTEMPTS,
    waitMs = SYNC_IDEMPOTENCY_WAIT_MS,
    staleSeconds = SYNC_IDEMPOTENCY_STALE_SECONDS,
  } = params;

  for (let attempt = 0; attempt < 4; attempt++) {
    // ① 抢占执行权：唯一键冲突即说明已有记录（或并发请求先插入）
    let acquired = false;
    try {
      await queryWithTenant(
        `INSERT INTO t_sync_idempotency (tenant_id, action, idempotency_key, payload_hash, status, expires_at)
         VALUES (?, ?, ?, ?, 'PROCESSING', DATE_ADD(NOW(), INTERVAL ? DAY))`,
        [tenantId, action, idempotencyKey, payloadHash, ttlDays],
        tenantId
      );
      acquired = true;
    } catch (err) {
      if (!isDuplicateKeyError(err)) throw err;
    }

    if (acquired) {
      let result: T;
      try {
        result = await execute();
      } catch (err) {
        await releaseProcessing(tenantId, action, idempotencyKey, payloadHash);
        throw err;
      }
      await queryWithTenant(
        `UPDATE t_sync_idempotency
         SET status = 'SUCCEEDED', response_json = ?, response_status = 'SUCCESS',
             error_code = NULL, error_message = NULL, updated_at = NOW()
         WHERE tenant_id = ? AND action = ? AND idempotency_key = ?`,
        [JSON.stringify(result), tenantId, action, idempotencyKey],
        tenantId
      );
      return { replayed: false, result };
    }

    // ② 已存在记录：核对摘要与状态
    const existing = await readRecord(tenantId, action, idempotencyKey);
    if (!existing) continue; // 上一路失败已释放 ⇒ 重新抢占

    const existingHash = String(existing.payloadHash ?? existing.payload_hash ?? "");
    if (existingHash !== payloadHash) {
      throw new SyncIdempotencyError(
        "PAYLOAD_MISMATCH",
        "幂等键已被不同的请求内容使用，请核对请求体后重试",
        409
      );
    }
    if (existing.status === "SUCCEEDED") {
      return { replayed: true, result: parseResponse<T>(existing) };
    }
    if (existing.status === "FAILED") {
      await queryWithTenant(
        `DELETE FROM t_sync_idempotency
         WHERE tenant_id = ? AND action = ? AND idempotency_key = ? AND status = 'FAILED'`,
        [tenantId, action, idempotencyKey],
        tenantId
      );
      continue;
    }

    // ③ 并发处理中：等待先到请求完成并重放其结果
    const outcome = await waitForCompletion<T>(
      tenantId,
      action,
      idempotencyKey,
      payloadHash,
      waitAttempts,
      waitMs
    );
    if (outcome.kind === "succeeded") return { replayed: true, result: outcome.result };
    if (outcome.kind === "mismatch") {
      throw new SyncIdempotencyError(
        "PAYLOAD_MISMATCH",
        "幂等键已被不同的请求内容使用，请核对请求体后重试",
        409
      );
    }
    if (outcome.kind === "released") continue;

    // ④ 等待超时：若记录已僵死（超过 staleSeconds）则接管重试，否则返回处理中
    const released = await releaseStaleProcessing(tenantId, action, idempotencyKey, staleSeconds);
    if (released) continue;
    throw new SyncIdempotencyError(
      "SYNC_IN_PROGRESS",
      "相同幂等键的请求正在处理中，请稍后重试",
      409
    );
  }

  throw new SyncIdempotencyError(
    "SYNC_IN_PROGRESS",
    "相同幂等键的请求正在处理中，请稍后重试",
    409
  );
}
