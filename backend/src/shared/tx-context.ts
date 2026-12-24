/**
 * 请求级环境事务上下文（MS-TOTAL-TRANSACTION-IDEMPOTENCY-01）
 *
 * 背景：交易创建端点的"幂等槽占位 + 领域写入 + 幂等成功快照"必须在同一个数据库事务内提交，
 * 否则进程崩溃/响应丢失时会出现"业务已落单但幂等记录还是 PROCESSING"的窗口，重试会重复建单。
 *
 * 做法：幂等中间件用 AsyncLocalStorage 绑定一条事务连接；`shared/db` 的
 * query / queryWithTenant / transaction 在该异步上下文内自动复用这条连接，
 * 因此内部既有的 `transaction(async conn => ...)` 会变成嵌套（复用外层 conn，不单独提交），
 * 全部写入随外层事务一起提交或回滚。
 *
 * 安全阀：外层事务结束（提交/回滚）后 ctx.active 立即置 false，
 * 任何在上下文内发起但晚于事务结束的异步回调（如错误日志落库）会自动回落到连接池，不会误用已释放的连接。
 *
 * 提交后副作用：外部推送等"不应随事务回滚、也不应提前发生"的动作可通过
 * registerAfterAmbientCommit 注册，由外层事务的提交方在 commit 成功后执行（回滚时不执行）。
 */
import { AsyncLocalStorage } from "node:async_hooks";
import type { PoolConnection } from "mysql2/promise";

export interface AmbientTransactionContext {
  conn: PoolConnection;
  active: boolean;
  afterCommit: Array<() => void>;
}

const storage = new AsyncLocalStorage<AmbientTransactionContext>();

/** 取当前异步上下文里仍处于活动状态的环境事务；没有则返回 undefined。 */
export function getAmbientTransaction(): AmbientTransactionContext | undefined {
  const ctx = storage.getStore();
  return ctx && ctx.active ? ctx : undefined;
}

/**
 * 注册"外层事务提交成功后"才执行的回调（例如外部推送/通知回写）。
 * 仅在活动环境事务内注册成功并返回 true；否则返回 false，调用方应走原有同步路径。
 * 注意：回调在外层事务 commit 之后（且已离开事务上下文）执行，内部查询会回落连接池。
 */
export function registerAfterAmbientCommit(hook: () => void): boolean {
  const ctx = storage.getStore();
  if (!ctx || !ctx.active) return false;
  ctx.afterCommit.push(hook);
  return true;
}

export interface AmbientExecutionResult<T> {
  value: T;
  /** 事务提交成功后由提交方依次执行的副作用回调；事务回滚时应丢弃 */
  afterCommit: Array<() => void>;
}

/** 在环境事务上下文内执行 fn；结束后无论成功失败都立即失活（不会影响外层连接释放）。 */
export function runInAmbientTransaction<T>(conn: PoolConnection, fn: () => Promise<T>): Promise<AmbientExecutionResult<T>> {
  const ctx: AmbientTransactionContext = { conn, active: true, afterCommit: [] };
  return storage.run(ctx, async () => {
    try {
      const value = await fn();
      return { value, afterCommit: ctx.afterCommit };
    } finally {
      ctx.active = false;
    }
  });
}
