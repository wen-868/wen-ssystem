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
 */
import { AsyncLocalStorage } from "node:async_hooks";
import type { PoolConnection } from "mysql2/promise";

export interface AmbientTransactionContext {
  conn: PoolConnection;
  active: boolean;
}

const storage = new AsyncLocalStorage<AmbientTransactionContext>();

/** 取当前异步上下文里仍处于活动状态的环境事务；没有则返回 undefined。 */
export function getAmbientTransaction(): AmbientTransactionContext | undefined {
  const ctx = storage.getStore();
  return ctx && ctx.active ? ctx : undefined;
}

/** 在环境事务上下文内执行 fn；结束后无论成功失败都立即失活（不会影响外层连接释放）。 */
export function runInAmbientTransaction<T>(conn: PoolConnection, fn: () => Promise<T>): Promise<T> {
  const ctx: AmbientTransactionContext = { conn, active: true };
  return storage.run(ctx, async () => {
    try {
      return await fn();
    } finally {
      ctx.active = false;
    }
  });
}
