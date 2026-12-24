/**
 * 交易创建端点请求级幂等（MS-TOTAL-TRANSACTION-IDEMPOTENCY-01）
 *
 * 作用域 (tenant_id, action, idempotency_key)：
 *  - action 由服务端按端点固定映射（REQUEST_IDEMPOTENCY_ACTIONS），不接受客户端提交；
 *  - 同键同载荷：首次执行领域逻辑并落库；后续顺序/并发请求只重放首次成功响应（同一正式单号）；
 *  - 同键异载荷：409 PAYLOAD_MISMATCH，不覆盖首次结果、不执行第二次写入；
 *  - 未携带 X-Idempotency-Key：中间件直接放行，既有客户端行为不变。
 *
 * 原子性设计（核心）：
 *   insertProcessing(conn) → 领域创建（环境事务内，全部写入复用同一 conn）→ markSucceeded(conn)
 *   在同一数据库事务内完成并提交。
 *   · 业务已提交但响应丢失/进程重启 ⇒ 事务内已有 SUCCEEDED + 响应快照，重试直接重放；
 *   · 进程在提交前崩溃/业务校验失败/领域异常 ⇒ 整个事务回滚，槽记录不存在，重试可重新执行；
 *   · 并发同键 ⇒ 第二个 INSERT 在唯一索引上等待首个事务；首个提交后它以 ER_DUP_ENTRY 退出并读到
 *     SUCCEEDED 重放；首个回滚则第二个 INSERT 成功并执行一次。唯一约束保证只有一路获得执行权。
 *
 * PROCESSING 僵死接管：
 *   本实现从不提交 PROCESSING 行，因此数据库里可见的 PROCESSING 只可能是旧版本遗留或外部异常写入。
 *   读到时先在数据库侧按 updated_at < NOW()-staleSeconds 条件删除（条件不满足时删除 0 行，不会误伤
 *   正在执行的其它事务持有的行），删除成功才重新抢占执行，避免"半成品成功"被重放。
 */
import logger from "../../shared/logger";
import { transaction } from "../../shared/db";
import { runInAmbientTransaction } from "../../shared/tx-context";
import { hashIdempotencyKeyForLog } from "./canonical-json";
import {
  deleteFailedRecord,
  insertProcessing,
  markSucceeded,
  readRecord,
  releaseStaleProcessing,
} from "./request-idempotency.repo";

/** 7 类交易创建操作的固定服务端 action 标识（与端点一一对应，客户端不可指定） */
export const REQUEST_IDEMPOTENCY_ACTIONS = {
  SALE_BILL_CREATE: "tx.sale_bill.create",
  PURCHASE_ORDER_CREATE: "tx.purchase_order.create",
  PURCHASE_IN_STOCK_CREATE: "tx.purchase_in_stock.create",
  RECEIPT_CREATE: "tx.receipt.create",
  PAYMENT_CREATE: "tx.payment.create",
  SALE_RETURN_CREATE: "tx.sale_return.create",
  PURCHASE_RETURN_CREATE: "tx.purchase_return.create",
} as const;

export type RequestIdempotencyAction =
  (typeof REQUEST_IDEMPOTENCY_ACTIONS)[keyof typeof REQUEST_IDEMPOTENCY_ACTIONS];

/** 交易操作幂等记录保留期：90 天（>= 30 天硬要求，为对账/补单留足重放窗口） */
export const REQUEST_IDEMPOTENCY_TTL_DAYS = 90;
/** 并发等待：轮询次数 × 间隔（默认约 5 秒） */
export const REQUEST_IDEMPOTENCY_WAIT_ATTEMPTS = 50;
export const REQUEST_IDEMPOTENCY_WAIT_MS = 100;
/** 可见 PROCESSING 视为僵死的时间阈值（秒） */
export const REQUEST_IDEMPOTENCY_STALE_SECONDS = 60;
/** 请求头名与数据库列上限 */
export const IDEMPOTENCY_HEADER = "x-idempotency-key";
export const IDEMPOTENCY_KEY_MAX_LENGTH = 128;

export type IdempotencyKeyParse =
  | { kind: "absent" }
  | { kind: "valid"; key: string }
  | { kind: "invalid"; reason: "empty" | "too_long" | "control_chars" };

/**
 * 是否含 ASCII 控制字符（0x00–0x1F 或 0x7F）。
 * 逐码点判断，与正则 /[\u0000-\u001f\u007f]/ 等价，但避免 no-control-regex ESLint 规则报错。
 */
function hasControlChar(value: string): boolean {
  for (const ch of value) {
    const code = ch.codePointAt(0) ?? 0;
    if (code <= 0x1f || code === 0x7f) return true;
  }
  return false;
}

/**
 * 解析 X-Idempotency-Key：
 *  - 未携带（undefined/null）⇒ absent（保持既有行为）；
 *  - 去除首尾空白后为空、超过 128 或含控制字符 ⇒ invalid（稳定 400，不截断、不静默忽略）。
 */
export function parseIdempotencyKey(headerValue: string | string[] | undefined | null): IdempotencyKeyParse {
  if (headerValue === undefined || headerValue === null) return { kind: "absent" };
  const raw = Array.isArray(headerValue) ? headerValue.join(",") : headerValue;
  const key = raw.trim();
  if (key.length === 0) return { kind: "invalid", reason: "empty" };
  if (key.length > IDEMPOTENCY_KEY_MAX_LENGTH) return { kind: "invalid", reason: "too_long" };
  if (hasControlChar(key)) return { kind: "invalid", reason: "control_chars" };
  return { kind: "valid", key };
}

export interface CapturedHttpResponse<T = unknown> {
  statusCode: number;
  body: T;
}

export interface ExecuteRequestIdempotentParams<T> {
  tenantId: string;
  action: RequestIdempotencyAction;
  idempotencyKey: string;
  payloadHash: string;
  /** 在环境事务内执行领域处理器（中间件里即 next() 到控制器并拦截 res.json） */
  execute: () => Promise<CapturedHttpResponse<T>>;
  ttlDays?: number;
  waitAttempts?: number;
  waitMs?: number;
  staleSeconds?: number;
}

export type RequestIdempotentOutcome<T> =
  | { kind: "executed"; statusCode: number; body: T }
  | { kind: "replayed"; statusCode: number; body: T }
  | { kind: "payload_mismatch" }
  | { kind: "in_progress" };

/** 领域处理器返回了失败响应：用它触发事务回滚，再把原响应交还中间件。 */
class IdempotentHandlerFailure extends Error {
  public readonly statusCode: number;
  public readonly body: unknown;
  constructor(statusCode: number, body: unknown) {
    super(`idempotent handler returned non-success status ${statusCode}`);
    this.name = "IdempotentHandlerFailure";
    this.statusCode = statusCode;
    this.body = body;
  }
}

/**
 * 幂等槽唯一键冲突（仅包裹 insertProcessing 的 ER_DUP_ENTRY）。
 * 其它位置的唯一键冲突（领域写入 / 快照更新）绝不按"已有幂等记录"处理：
 * 原样抛出，由中间件交回 Express 错误处理（保持无幂等头时一致的错误语义），
 * 不会被误判为已有记录并重试至 IDEMPOTENCY_IN_PROGRESS。
 */
class IdempotencySlotOccupiedError extends Error {
  constructor() {
    super("idempotency slot already occupied");
    this.name = "IdempotencySlotOccupiedError";
  }
}

function isDuplicateKeyError(err: unknown): boolean {
  const e = (err ?? {}) as { code?: string; errno?: number; message?: string };
  return e.code === "ER_DUP_ENTRY" || e.errno === 1062 || /Duplicate entry/i.test(String(e.message ?? ""));
}

function isLockWaitError(err: unknown): boolean {
  const e = (err ?? {}) as { code?: string; errno?: number };
  return e.code === "ER_LOCK_WAIT_TIMEOUT" || e.code === "ER_LOCK_DEADLOCK" || e.errno === 1205 || e.errno === 1213;
}

/** 成功响应判定：HTTP 2xx 且业务包装 code（若有）为 "0" */
export function isIdempotentSuccess(statusCode: number, body: unknown): boolean {
  if (!(statusCode >= 200 && statusCode < 300)) return false;
  if (body && typeof body === "object" && "code" in (body as Record<string, unknown>)) {
    return String((body as { code?: unknown }).code) === "0";
  }
  return true;
}

function parseStoredResponse<T>(responseJson: string | null): T {
  if (responseJson === null || responseJson === undefined) {
    throw new Error("幂等记录缺少首次响应快照，拒绝伪造重放");
  }
  try {
    return (typeof responseJson === "string" ? JSON.parse(responseJson) : responseJson) as T;
  } catch {
    throw new Error("幂等记录响应快照损坏，拒绝伪造重放");
  }
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function log(event: string, fields: Record<string, unknown>): void {
  logger.info(`[request-idempotency] ${event} ${JSON.stringify(fields)}`);
}

type WaitOutcome<T> =
  | { kind: "succeeded"; body: T }
  | { kind: "released" }
  | { kind: "mismatch" }
  | { kind: "timeout" };

async function waitForCompletion<T>(
  params: { tenantId: string; action: string; idempotencyKey: string; payloadHash: string },
  attempts: number,
  waitMs: number
): Promise<WaitOutcome<T>> {
  for (let i = 0; i < attempts; i++) {
    await sleep(waitMs);
    const row = await readRecord(params.tenantId, params.action, params.idempotencyKey);
    if (!row) return { kind: "released" };
    if (String(row.payloadHash) !== params.payloadHash) return { kind: "mismatch" };
    if (row.status === "SUCCEEDED") return { kind: "succeeded", body: parseStoredResponse<T>(row.responseJson) };
    if (row.status === "FAILED") return { kind: "released" };
  }
  return { kind: "timeout" };
}

/**
 * 在服务端幂等边界内执行一次交易创建。
 * 返回 executed/replayed 的成功响应，或 payload_mismatch / in_progress 的 409 语义。
 * 其它异常（数据库不可用、幂等快照损坏、槽状态更新失败等）原样抛出，由上层按 5xx 处理。
 */
export async function executeRequestIdempotent<T>(
  params: ExecuteRequestIdempotentParams<T>
): Promise<RequestIdempotentOutcome<T>> {
  const {
    tenantId,
    action,
    idempotencyKey,
    payloadHash,
    execute,
    ttlDays = REQUEST_IDEMPOTENCY_TTL_DAYS,
    waitAttempts = REQUEST_IDEMPOTENCY_WAIT_ATTEMPTS,
    waitMs = REQUEST_IDEMPOTENCY_WAIT_MS,
    staleSeconds = REQUEST_IDEMPOTENCY_STALE_SECONDS,
  } = params;
  const logFields = { action, tenantId, keyHash: hashIdempotencyKeyForLog(idempotencyKey) };

  for (let attempt = 0; attempt < 4; attempt++) {
    // ① 抢占执行权 + 领域写入 + 成功快照，全部在同一事务内
    let firstResponse: CapturedHttpResponse<T> | null = null;
    let afterCommit: Array<() => void> = [];
    try {
      const txResult = await transaction(async (conn) => {
        try {
          await insertProcessing(conn, { tenantId, action, idempotencyKey, payloadHash, ttlDays });
        } catch (err) {
          // 仅"插入幂等槽"撞唯一键才是已有记录/并发占位；其它位置的 ER_DUP_ENTRY 不得误判
          if (isDuplicateKeyError(err)) throw new IdempotencySlotOccupiedError();
          throw err;
        }
        return runInAmbientTransaction(conn, async () => {
          const res = await execute();
          if (!isIdempotentSuccess(res.statusCode, res.body)) {
            throw new IdempotentHandlerFailure(res.statusCode, res.body);
          }
          await markSucceeded(conn, {
            tenantId,
            action,
            idempotencyKey,
            payloadHash,
            responseJson: JSON.stringify(res.body ?? null),
          });
          return res;
        });
      });
      firstResponse = txResult.value;
      afterCommit = txResult.afterCommit;
    } catch (err) {
      if (err instanceof IdempotentHandlerFailure) {
        log("rolled_back", { ...logFields, outcome: "failed_response_rolled_back", statusCode: err.statusCode });
        return { kind: "executed", statusCode: err.statusCode, body: err.body as T };
      }
      if (isLockWaitError(err)) {
        log("in_progress", { ...logFields, outcome: "lock_wait_timeout" });
        return { kind: "in_progress" };
      }
      if (!(err instanceof IdempotencySlotOccupiedError)) throw err;

      // ② 已有记录（或并发请求先插入）：核对摘要与状态
      const existing = await readRecord(tenantId, action, idempotencyKey);
      if (!existing) continue; // 上一路刚回滚释放 ⇒ 重新抢占

      if (String(existing.payloadHash) !== payloadHash) {
        log("payload_mismatch", { ...logFields, outcome: "payload_mismatch" });
        return { kind: "payload_mismatch" };
      }
      if (existing.status === "SUCCEEDED") {
        log("replayed", { ...logFields, outcome: "replayed", via: "serial" });
        return { kind: "replayed", statusCode: 200, body: parseStoredResponse<T>(existing.responseJson) };
      }
      if (existing.status === "FAILED") {
        await deleteFailedRecord(tenantId, action, idempotencyKey);
        continue;
      }

      // ③ PROCESSING：仅当数据库判定已过 staleSeconds 才回收（本实现不会提交 PROCESSING）
      const released = await releaseStaleProcessing(tenantId, action, idempotencyKey, staleSeconds);
      if (released) {
        log("stale_takeover", { ...logFields, outcome: "stale_processing_released" });
        continue;
      }

      // ④ 并发等待首位请求提交并重放其结果
      const outcome = await waitForCompletion<T>({ tenantId, action, idempotencyKey, payloadHash }, waitAttempts, waitMs);
      if (outcome.kind === "succeeded") {
        log("replayed", { ...logFields, outcome: "replayed", via: "concurrent_wait" });
        return { kind: "replayed", statusCode: 200, body: outcome.body };
      }
      if (outcome.kind === "mismatch") {
        log("payload_mismatch", { ...logFields, outcome: "payload_mismatch", via: "concurrent_wait" });
        return { kind: "payload_mismatch" };
      }
      if (outcome.kind === "released") continue;
      log("in_progress", { ...logFields, outcome: "wait_timeout" });
      return { kind: "in_progress" };
    }

    // 首次执行成功并已提交
    if (firstResponse) {
      // 提交成功后才执行"提交后副作用"（如外部推送/通知回写）；注册回调失败不影响已提交结果
      for (const hook of afterCommit) {
        try {
          hook();
        } catch (err) {
          logger.warn(
            `[request-idempotency] after_commit_hook_failed ${JSON.stringify({
              ...logFields,
              message: err instanceof Error ? err.message : String(err),
            })}`
          );
        }
      }
      log("succeeded", { ...logFields, outcome: "first_success", statusCode: firstResponse.statusCode });
      return { kind: "executed", statusCode: firstResponse.statusCode, body: firstResponse.body };
    }
  }

  log("in_progress", { ...logFields, outcome: "attempts_exhausted" });
  return { kind: "in_progress" };
}
