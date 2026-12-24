/**
 * 交易创建端点请求级幂等中间件（MS-TOTAL-TRANSACTION-IDEMPOTENCY-01）
 *
 * 挂载位置：认证（auto-routes 挂载层）→ 路由级 requirePermission → 本中间件 → 控制器。
 * 因此 401/403（以及未通过权限校验的请求）不会到达本中间件，更不会占用/新增幂等记录。
 *
 * 流程（仅在携带 X-Idempotency-Key 时生效；未携带直接 next()，既有客户端零感知）：
 *  1. 解析请求头：缺失 ⇒ 放行；非法（空/超 128/控制字符）⇒ 400 IDEMPOTENCY_KEY_INVALID，不截断不忽略；
 *  2. 以 (租户, 服务端固定 action, 键) 进入 request-idempotency.service：
 *     - 首次：在事务内 insertProcessing → next() 到控制器 → 拦截 res.json 拿到响应 →
 *       成功则同事务写 SUCCEEDED + 响应快照并提交；失败响应/异常则回滚（槽记录消失，可重试）；
 *     - 重放：不执行控制器，直接返回首次成功响应（同一正式单号）并加 X-Idempotency-Replayed: true；
 *     - 同键异载荷：409 PAYLOAD_MISMATCH；并发等待超时：409 IDEMPOTENCY_IN_PROGRESS。
 *  3. 事务结束（提交/回滚）后才真正把响应写给客户端：控制器调用 res.json 时只是被拦截记录。
 *
 * 客户端断开/超时（门2 R1 返工后的语义）：
 *  - `res` 的 `close`/`error` 事件只标记"连接已断"，**绝不 settle 事务结果**；
 *  - 事务成败只由领域是否给出明确完成信号决定：控制器调用 `res.json`（成功 2xx+code 0 / 业务失败非 2xx）
 *    或抛错经错误处理返回失败响应；
 *  - 断线后控制器仍继续在原 async 链中执行，其后续 `shared/db` 查询仍在同一环境事务连接上，
 *    随事务一起提交（成功）或回滚（业务失败）；不会出现"前段回滚、后段回落连接池自动提交"的拆裂；
 *  - 事务完成后若连接已断：跳过响应写回（记录 response_discarded_after_completion）；
 *    成功响应对应的 SUCCEEDED 记录已随事务提交，客户端重试同键即可重放首次结果。
 */
import type { NextFunction, Request, RequestHandler, Response } from "express";
import { fail } from "../shared/response";
import logger from "../shared/logger";
import { hashIdempotencyKeyForLog, hashRequestPayload } from "../services/idempotency/canonical-json";
import {
  executeRequestIdempotent,
  parseIdempotencyKey,
  type CapturedHttpResponse,
  type RequestIdempotencyAction,
} from "../services/idempotency/request-idempotency.service";

interface CapturedExecution {
  promise: Promise<CapturedHttpResponse>;
  /** 事务结束、响应写回前恢复 res.json 并移除监听 */
  restore: () => void;
  /** 客户端连接是否已断（只影响能否写回响应，不决定事务成败） */
  isClientGone: () => boolean;
}

function captureDownstreamResponse(res: Response): CapturedExecution {
  let settle!: (value: CapturedHttpResponse) => void;
  let settled = false;
  const promise = new Promise<CapturedHttpResponse>((resolve) => {
    settle = (value: CapturedHttpResponse) => {
      if (!settled) {
        settled = true;
        resolve(value);
      }
    };
  });

  const originalJson = res.json;
  (res as unknown as { json: (body: unknown) => Response }).json = function capturedJson(body: unknown) {
    settle({ statusCode: res.statusCode, body });
    return res;
  } as unknown as Response["json"];

  // 门2 R1：连接关闭/出错只记录标志，不 settle。事务结果只由控制器明确的 res.json / 失败响应决定。
  let clientGone = false;
  const onClose = () => {
    clientGone = true;
  };
  const onError = () => {
    clientGone = true;
  };
  res.once("close", onClose);
  res.once("error", onError);

  const restore = () => {
    (res as unknown as { json: unknown }).json = originalJson;
    res.removeListener("close", onClose);
    res.removeListener("error", onError);
  };

  return {
    promise,
    restore,
    isClientGone: () => clientGone,
  };
}

interface HandlerContext {
  action: RequestIdempotencyAction;
  tenantId: string;
  idempotencyKey: string;
  payloadHash: string;
}

async function handleIdempotentCreate(
  res: Response,
  next: NextFunction,
  ctx: HandlerContext
): Promise<void> {
  const captured = captureDownstreamResponse(res);
  let outcome: Awaited<ReturnType<typeof executeRequestIdempotent<unknown>>>;
  try {
    outcome = await executeRequestIdempotent<unknown>({
      tenantId: ctx.tenantId,
      action: ctx.action,
      idempotencyKey: ctx.idempotencyKey,
      payloadHash: ctx.payloadHash,
      execute: async () => {
        // 在环境事务上下文内继续执行后续中间件/控制器；控制器调用 res.json 时被拦截并 resolve
        next();
        return captured.promise;
      },
    });
  } finally {
    captured.restore();
  }

  const clientGone = captured.isClientGone();
  if (outcome.kind === "payload_mismatch" || outcome.kind === "in_progress") {
    if (clientGone) {
      logger.info(
        `[request-idempotency] response_discarded_after_completion ${JSON.stringify({
          action: ctx.action,
          tenantId: ctx.tenantId,
          keyHash: hashIdempotencyKeyForLog(ctx.idempotencyKey),
          outcome: outcome.kind,
          statusCode: 409,
        })}`
      );
      return;
    }
    if (outcome.kind === "payload_mismatch") {
      res.status(409).json(fail("幂等键已被不同的请求内容使用，请核对请求体后重试", "PAYLOAD_MISMATCH"));
    } else {
      res.status(409).json(fail("相同幂等键的请求正在处理中，请稍后重试", "IDEMPOTENCY_IN_PROGRESS"));
    }
    return;
  }
  if (outcome.kind === "replayed") {
    res.setHeader("X-Idempotency-Replayed", "true");
  }
  if (clientGone) {
    // 事务已按领域结果提交/回滚，只是连接已断无法写回响应；成功记录已提交，重试同键可重放。
    logger.info(
      `[request-idempotency] response_discarded_after_completion ${JSON.stringify({
        action: ctx.action,
        tenantId: ctx.tenantId,
        keyHash: hashIdempotencyKeyForLog(ctx.idempotencyKey),
        outcome: outcome.kind,
        statusCode: outcome.statusCode,
      })}`
    );
    return;
  }
  try {
    res.status(outcome.statusCode).json(outcome.body);
  } catch (err) {
    logger.warn(
      `[request-idempotency] response_write_failed: ${err instanceof Error ? err.message : String(err)}`
    );
  }
}

/**
 * 为交易创建端点生成请求级幂等中间件。
 * @param action 服务端按端点固定映射的操作标识（REQUEST_IDEMPOTENCY_ACTIONS）
 */
export function idempotentCreate(action: RequestIdempotencyAction): RequestHandler {
  return (req: Request, res: Response, next: NextFunction) => {
    const parsed = parseIdempotencyKey(req.headers["x-idempotency-key"] as string | string[] | undefined);
    if (parsed.kind === "absent") {
      next();
      return;
    }
    if (parsed.kind === "invalid") {
      res
        .status(400)
        .json(fail("X-Idempotency-Key 非法：去除首尾空白后须为 1-128 个字符且不含控制字符", "IDEMPOTENCY_KEY_INVALID"));
      return;
    }

    const rawTenant = (req as unknown as { tenantId?: unknown }).tenantId;
    const tenantId = rawTenant === undefined || rawTenant === null ? "" : String(rawTenant).trim();
    if (!tenantId) {
      // 认证上下文缺失：失败关闭，不消费键
      res.status(401).json(fail("未认证，不能使用幂等键", "401"));
      return;
    }

    const payloadHash = hashRequestPayload(req.body ?? {});
    void handleIdempotentCreate(res, next, {
      action,
      tenantId,
      idempotencyKey: parsed.key,
      payloadHash,
    }).catch((err: unknown) => {
      logger.error(`[request-idempotency] failed: ${err instanceof Error ? err.message : String(err)}`);
      if (!res.headersSent && !res.writableEnded && !res.destroyed) {
        // 交回 Express 全局错误处理：领域唯一键冲突等保持无幂等头时一致的 4xx 映射，其它异常按既有 500 口径
        next(err);
      }
    });
  };
}
