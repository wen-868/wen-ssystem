/**
 * idem-disconnect-harness.ts —— "处理中断线"原子性真实库验证装置（MS-TOTAL-TRANSACTION-IDEMPOTENCY-01 · 门2 R1）
 *
 * 用途：用真实的 Express + 真实的 idempotentCreate 中间件 + 真实的 MariaDB（隔离库），验证
 *       "控制器第一段写入后客户端断开/超时，控制器仍在原 async 链中继续执行第二段写入" 的事务完整性：
 *       - 成功路径：两段写入 + 幂等 SUCCEEDED 快照随同一事务提交（不会出现前段回滚、后段回落连接池自动提交）；
 *       - 失败路径：第二段业务失败时两段整体回滚、无残片、无成功幂等记录。
 *
 * 运行：`npx tsx scripts/idem-disconnect-harness.ts`（backend 目录），需先配置隔离 DB_* 环境变量。
 * 可选环境变量：PORT（默认 18261）、PROBE_DELAY_MS（两段之间的等待，默认 500）、PROBE_PROGRESS_FILE。
 * 范围：只读写本装置自建的探针表 t_idem_disconnect_probe，不触碰业务表；仅供隔离环境验证使用。
 */
import express from "express";
import fs from "node:fs";
import type { NextFunction, Request, Response } from "express";
import { idempotentCreate } from "../src/middleware/request-idempotency";
import { asyncHandler } from "../src/middleware/async-handler";
import { REQUEST_IDEMPOTENCY_ACTIONS } from "../src/services/idempotency/request-idempotency.service";
import { query, queryWithTenant, pool } from "../src/shared/db";

const PORT = Number(process.env.PORT || 18261);
const DELAY_MS = Number(process.env.PROBE_DELAY_MS || 500);
const PROGRESS_FILE = process.env.PROBE_PROGRESS_FILE || "";

const PROBE_DDL = `CREATE TABLE IF NOT EXISTS t_idem_disconnect_probe (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  tenant_id VARCHAR(36) NOT NULL,
  tag VARCHAR(80) NOT NULL,
  step VARCHAR(16) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_idem_probe_tag (tenant_id, tag)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4`;

function progress(line: string): void {
  if (PROGRESS_FILE) fs.appendFileSync(PROGRESS_FILE, `${line}\n`);
}
function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}
function errText(err: unknown): string {
  return err instanceof Error ? err.message : String(err);
}

async function main(): Promise<void> {
  await query(PROBE_DDL);

  const app = express();
  app.use(express.json());
  // 模拟认证挂载层：为中间件与控制器提供受信任的 tenantId（真实环境由认证中间件注入）
  app.use((req: Request, _res: Response, next: NextFunction) => {
    (req as unknown as { tenantId?: string }).tenantId = String(
      req.headers["x-test-tenant"] ?? "tenant-probe"
    );
    (req as unknown as { user?: unknown }).user = { id: 1, username: "probe" };
    next();
  });
  app.get("/health", (_req: Request, res: Response) => {
    res.json({ ok: true });
  });

  app.post(
    "/probe",
    idempotentCreate(REQUEST_IDEMPOTENCY_ACTIONS.SALE_BILL_CREATE),
    asyncHandler(async (req: Request, res: Response) => {
      const tenantId = String((req as unknown as { tenantId?: string }).tenantId ?? "");
      const body = (req.body ?? {}) as { tag?: unknown; scenario?: unknown };
      const tag = String(body.tag ?? "");
      const scenario = String(body.scenario ?? "ok");

      // 第一段写入（走 shared/db → 环境事务连接）
      await queryWithTenant(
        `INSERT INTO t_idem_disconnect_probe (tenant_id, tag, step) VALUES (?, ?, ?)`,
        [tenantId, tag, "first"],
        tenantId
      );
      progress(`first:${tag}`);
      // 处理窗口：客户端会在看到 first 进度后主动断开/超时；控制器继续执行
      await sleep(DELAY_MS);

      if (scenario === "fail-second") {
        // 第二段写入故意违反 NOT NULL，模拟真实数据库层面的第二段失败（业务异常 → 整体回滚）
        await queryWithTenant(
          `INSERT INTO t_idem_disconnect_probe (tenant_id, tag, step) VALUES (?, ?, ?)`,
          [tenantId, tag, null],
          tenantId
        );
        res.json({ code: "0", msg: "不应到达", data: { tag } });
        return;
      }

      // 第二段写入（同一环境事务连接）
      await queryWithTenant(
        `INSERT INTO t_idem_disconnect_probe (tenant_id, tag, step) VALUES (?, ?, ?)`,
        [tenantId, tag, "second"],
        tenantId
      );
      progress(`second:${tag}`);
      res.json({ code: "0", msg: "成功", data: { tag, scenario }, traceId: `probe-${tag}` });
    })
  );

  // 本装置的全局错误处理：业务异常返回失败响应（会经 res.json 被幂等中间件捕获 → 回滚）
  app.use((err: unknown, _req: Request, res: Response, _next: NextFunction) => {
    if (res.headersSent) return;
    res.status(500).json({ code: "500", msg: `probe domain error: ${errText(err)}`, traceId: "probe-error" });
  });

  const server = app.listen(PORT, "127.0.0.1", () => {
    progress("listening");
    console.log(`[idem-disconnect-harness] listening on 127.0.0.1:${PORT} delayMs=${DELAY_MS}`);
  });

  const shutdown = () => {
    server.close();
    void pool
      .end()
      .catch(() => undefined)
      .finally(() => process.exit(0));
  };
  process.on("SIGTERM", shutdown);
  process.on("SIGINT", shutdown);
}

main().catch((err: unknown) => {
  console.error(`[idem-disconnect-harness] fatal: ${err instanceof Error ? err.stack ?? err.message : String(err)}`);
  process.exit(1);
});
