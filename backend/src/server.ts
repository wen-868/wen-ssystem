import cors from "cors";
import express from "express";
import helmet from "helmet";
import rateLimit from "express-rate-limit";
import { RedisStore, type RedisReply } from "rate-limit-redis";
import { Redis } from "ioredis";
import logger from "./shared/logger";
import { env } from "./shared/env";
import { initDatabase } from "./shared/db";
import { ok } from "./shared/response";
import { errorHandler } from "./middleware/error-handler";
import { errorResponseInterceptor } from "./shared/error-response-interceptor";
import { responseTimeTracker } from "./middleware/response-tracker";
import { runMigrations } from "./shared/migration";
import { ensureAppMobileMenus } from "./shared/app-mobile-menu-catalog";
import { setupRoutes } from "./shared/auto-routes";
import * as authController from "./controllers/admin/auth.controller";
import * as orderController from "./controllers/admin/order.controller";
import { requireAuthWithTenant } from "./middleware/auth";
import { startAlertScheduler } from "./services/alert.service";
import { startStoreControlScheduler } from "./shared/store-control-scheduler";
import { startOrderTimeoutScanner } from "./services/admin/order-timeout.service";
import { startOverdueScanner } from "./services/overdue-scanner.service";
import { startSubscriptionExpiryScanner } from "./services/subscription-expiry.service";
import expressStatic from "express";
import { avatarDir } from "./controllers/admin/avatar.controller";
import { productImageDir } from "./controllers/admin/product-image.controller";
import { brandAuthLetterDir } from "./controllers/platform/library.controller";
import { platformLogoDir } from "./controllers/platform/platform-logo.controller";
import "./jobs/report-aggregation.job.js";
import "./jobs/auto-backup.job.js";
import { startLibraryArchiveSyncJob } from "./jobs/library-archive-sync.job";
import { insertErrorLog, cleanupOldLogs } from "./services/admin/error-log.service";
import { reportToLingZhou } from "./shared/feishu-report";
import cron from "node-cron";
// 路由已通过 auto-routes 自动注册，此处不再手动导入

const app = express();

// 生产环境 Nginx 反向代理需要信任 X-Forwarded-For 头，否则 express-rate-limit 会抛出 ValidationError
app.set("trust proxy", 1);

// 全局未捕获异常
process.on("uncaughtException", (err: Error) => {
  logger.error("💥 [uncaughtException] 未捕获的异常:", err);
  insertErrorLog({
    error_type: "uncaughtException",
    severity: "FATAL",
    message: err.message || "未捕获的异常",
    stack: err.stack || undefined,
  }).catch(() => { });
  reportToLingZhou({
    phase: "系统错误告警",
    status: "BLOCKED",
    summary: `[FATAL] uncaughtException: ${err.message || "未捕获的异常"}`,
    details: [
      { label: "错误类型", value: "uncaughtException" },
      { label: "错误消息", value: err.message || "未知" },
      { label: "堆栈", value: (err.stack || "").split("\n").slice(0, 5).join("\n") },
    ],
    reporter: "系统自动告警",
    webhookUrl: env.FEISHU_ALERT_WEBHOOK_URL || undefined,
  }).catch(() => { });
});

process.on("unhandledRejection", (reason: any, _promise: Promise<any>) => {
  logger.error("💥 [unhandledRejection] 未处理的 Promise 拒绝:", reason);
  const message = reason?.message || String(reason) || "未处理的 Promise 拒绝";
  const stack = reason?.stack || undefined;
  insertErrorLog({
    error_type: "unhandledRejection",
    severity: "ERROR",
    message,
    stack,
  }).catch(() => { });
  reportToLingZhou({
    phase: "系统错误告警",
    status: "BLOCKED",
    summary: `[ERROR] unhandledRejection: ${message}`,
    details: [
      { label: "错误类型", value: "unhandledRejection" },
      { label: "错误消息", value: message },
      { label: "堆栈", value: (stack || "").split("\n").slice(0, 5).join("\n") || "N/A" },
    ],
    reporter: "系统自动告警",
    webhookUrl: env.FEISHU_ALERT_WEBHOOK_URL || undefined,
  }).catch(() => { });
});

/**
 * 构造限流器 options（R55-03 / S3-112）
 *
 * 存储策略：
 *  - 测试环境（NODE_ENV === "test"）或未配置 REDIS_URL：使用默认 MemoryStore（单进程内存）
 *  - 生产环境且配置了 REDIS_URL：使用 RedisStore（多进程共享计数，防暴力破解不因重启/多进程清零）
 *
 * 容错：RedisStore 初始化抛错时降级为 MemoryStore；Redis 运行时连接错误通过 error 事件记录日志。
 * 关联任务：R55-03 rate-limit 使用 MemoryStore
 *
 * ⚠️ S3-112：本函数**只返回 options，不返回中间件**，调用方必须在**注册点内联** `rateLimit(...)`。
 *  原因：CodeQL 的 `js/missing-rate-limiting` 只把"注册点上直接出现的限流中间件调用"识别为限流证据；
 *  若写成 `app.use(createRateLimiter(...))`（由 helper 内部才 `rateLimit(...)`），CodeQL 识别不到限流，
 *  于是全仓**每新增一条路由**都被误报一条 high 告警（PR #116 / #119 实测新增告警全是这条规则）。
 *  ⇒ 严禁把 `rateLimit(...)` 再包回 helper；形状由 `src/__tests__/config/rate-limit-options.test.ts` 断言兜住。
 */
function buildRateLimitOptions(options: NonNullable<Parameters<typeof rateLimit>[0]>) {
  // express-rate-limit v8 默认验证 X-Forwarded-For 头，Nginx 反代下需禁用验证
  // 信任 nginx 反代（app.set("trust proxy", 1) 已启用），限流按真实客户端 IP 计数；
  // 不能禁用 trustProxy，否则所有请求都算到 127.0.0.1，全站共享配额被限流(429)。
  const baseOptions = { standardHeaders: true, legacyHeaders: false, ...options };
  // 测试环境使用 MemoryStore，避免依赖真实 Redis 影响测试
  if (process.env.NODE_ENV === "test") {
    return baseOptions;
  }
  // 未配置 REDIS_URL：开发/单进程环境使用 MemoryStore
  if (!env.REDIS_URL) {
    logger.info("[rate-limit] 未配置 REDIS_URL，限流器使用 MemoryStore（单进程内存）");
    return baseOptions;
  }
  // 生产环境 + REDIS_URL：使用 RedisStore
  try {
    const client = new Redis(env.REDIS_URL, {
      maxRetriesPerRequest: 3,
      // Redis 未连接时命令立即失败而非排队，避免请求挂起
      enableOfflineQueue: false,
    });
    client.on("error", (err: Error) => {
      logger.error("[rate-limit] Redis 连接错误:", err.message);
    });
    const store = new RedisStore({
      // ioredis 的 call 签名为 call(command, ...args)，第一个参数是命令名
      // 参考 rate-limit-redis readme 的 ioredis 用法
      sendCommand: (command: string, ...args: string[]) =>
        client.call(command, ...args) as Promise<RedisReply>,
    });
    logger.info("[rate-limit] 限流器启用 RedisStore（REDIS_URL 已配置）");
    return { ...baseOptions, store };
  } catch (err) {
    logger.error(
      "[rate-limit] RedisStore 初始化失败，降级 MemoryStore:",
      err instanceof Error ? err.message : err
    );
    return baseOptions;
  }
}

// ─────────────────────────────────────────────────────────────
// S3-59.1 密闭性取证（凌舟 2026-09-19 派单 A-1）
//   🔴 只在 USE_MOCK_DB=true（CI / 本地 mock 联调）下挂载 —— 生产永不执行。
//   用途：派单 A-1 验收①要求「mock 后端请求日志出现 /api/admin/auth/login」，
//   而后端此前**没有任何请求日志**（无 morgan / accessLog），该证据根本无从取得。
//   挂载在最前面，连被限流/被拒的请求也留得下痕迹。
//   用 process.stdout.write 而非 console.log：backend/.eslintrc.cjs 的
//   no-console 只放行 warn/error，console.log 会新增告警。
// ─────────────────────────────────────────────────────────────
if (env.USE_MOCK_DB) {
  app.use((req, _res, next) => {
    process.stdout.write("[mock-request] " + req.method + " " + req.originalUrl + "\n");
    next();
  });
}

// 全局限流：生产环境 100 次/分钟/IP；非生产（开发/本地）放宽到 1000，避免脚本测试频繁触发 429
if (process.env.NODE_ENV !== "test") {
  // 全局 Rate Limiting：每IP每分钟600请求（商用标准，避免正常浏览多页面触发429）
  // ⚠️ S3-112：`rateLimit(...)` 必须**内联在本注册点**（options 由 buildRateLimitOptions() 构造）。
  //   CodeQL 只认注册点上的限流中间件调用，包成 helper 会让全仓每新增一条路由都被误报；
  //   限流行为（store 选择、windowMs/max 取值、Redis 降级）与重构前一字未改。
  app.use(
    rateLimit(
      buildRateLimitOptions({
        windowMs: 60_000,
        max: process.env.NODE_ENV === "production" ? 600 : 2000,
      })
    )
  );
}
// 登录接口 Rate Limiting：每IP每15分钟20次（防暴力破解，兼顾测试）
// admin 和 store 登录使用独立实例，避免互相影响计数
// 放宽到 100 次/15分钟：移动端演示登录+多设备共享IP场景频繁登录，20次过严导致误伤429
const loginLimitMax = process.env.NODE_ENV === "production" ? 100 : 1000;
const adminLoginLimiter = rateLimit(buildRateLimitOptions({ windowMs: 15 * 60_000, max: loginLimitMax, message: "登录请求过于频繁，请15分钟后再试" }));
const storeLoginLimiter = rateLimit(buildRateLimitOptions({ windowMs: 15 * 60_000, max: loginLimitMax, message: "登录请求过于频繁，请15分钟后再试" }));

app.use(helmet());
// CORS 允许域名：从 env.ts 集中管理（R63 修复 — 原先直接读取 process.env）
// S3-179 ①（E2 默认安全）：未配置 CORS_ORIGINS 时**生产必须 fail-fast**。
//   原实现回退 `origin: true` + `credentials: true` ⇒ 任意站点可携带凭据跨域调用本服务
//   （浏览器会放行任意 Origin 的带 Cookie/Authorization 请求，等同放弃同源保护）。
//   非生产（开发/CI/测试）保留宽松默认，但必须打醒目 warn，避免"本地能跑就以为生产也安全"。
const corsWhitelist = env.CORS_ORIGINS.split(",")
  .map((s: string) => s.trim())
  .filter(Boolean);
if (corsWhitelist.length === 0) {
  if (env.NODE_ENV === "production") {
    logger.error(
      "[cors] 生产环境（NODE_ENV=production）未配置 CORS_ORIGINS ⇒ 拒绝启动。" +
        " 缺省 origin:true + credentials:true 会让任意站点携带凭据跨域调用本服务。" +
        " 处置：配置 CORS_ORIGINS（逗号分隔白名单，如 https://admin.onepan.cn,https://saas.onepan.cn），" +
        " 或显式设置 NODE_ENV=development（仅限本地/联调）。"
    );
    process.exit(1);
  }
  logger.warn(
    `[cors] 当前为开发态（NODE_ENV=${env.NODE_ENV}）且未配置 CORS_ORIGINS ⇒ 全放行（origin: true, credentials: true），` +
      " 仅供本地/CI 使用，**禁止用于生产**。"
  );
}
const allowedOrigins = corsWhitelist.length > 0 ? corsWhitelist : true;
app.use(cors({ origin: allowedOrigins, credentials: true }));
app.use(express.json({ limit: "2mb" }));
// 头像等静态文件（/uploads/avatar/xxx，nginx /uploads 反代到本服务）
app.use("/uploads", expressStatic.static(avatarDir()));
// 商品主图静态文件（/uploads/product-image/xxx）
app.use("/uploads/product-image", expressStatic.static(productImageDir()));
// C6-1A #27 品牌授权书静态文件（/uploads/brand-auth-letter/xxx）
app.use("/uploads/brand-auth-letter", expressStatic.static(brandAuthLetterDir()));
// C6-1A #80 平台 Logo 静态文件（/uploads/platform-logo/xxx）
app.use("/uploads/platform-logo", expressStatic.static(platformLogoDir()));
app.use(responseTimeTracker);
app.use(errorResponseInterceptor);

// 公开健康检查（无需认证，供外部监控使用）
// 🔴 S3-59.1 密闭性标记（派单 A-1 验收①）：**仅 mock 模式**附带 mode 字段。
//    生产响应结构一字不动（空对象展开 ⇒ 无新增键），所以生产永远不会吐出
//    "mode":"mock-db"。CI 只要看到这个串，就证明该请求落在 USE_MOCK_DB=true 的后端上，
//    没有回落生产 —— 这是「可区分的 mock 响应」，比只回 healthy 有判别力。
const mockSealMarker: Record<string, string> = env.USE_MOCK_DB ? { mode: "mock-db" } : {};

app.get("/api/platform/health", (_req, res) => {
  res.json(ok({ status: "healthy", timestamp: new Date().toISOString(), ...mockSealMarker }));
});

app.get("/health", (_req: any, res: any) => {
  res.json(ok({ service: "zhixiang-backend", ...mockSealMarker }));
});

// 登录接口（无需认证；应用户要求不限流——演示登录/多设备共享IP场景不再触发429）
// admin/store 登录由 server.ts 手动注册，其他 /api/admin/auth/* 路由（me/settings/change-password）由 admin-auth.routes.ts 自动注册
app.post("/api/admin/auth/login", authController.login);
app.post("/api/admin/auth/demo-login", authController.demoLogin);
app.post("/api/store/auth/login", authController.login);
// MFA 登录二次验证（无鉴权，凭短时效挑战令牌 + 动态码，独立限流防爆破）
app.post("/api/admin/auth/mfa/verify", storeLoginLimiter, authController.verifyMfa);
// 服务账号换发 JWT（运营系统适配层调用，服务端专用；无需 CSRF，由凭证 + 限流保护）
app.post("/api/admin/auth/service-token", adminLoginLimiter, authController.serviceToken);
// 运营系统挂车转化推单受理（服务账号 JWT 鉴权；真实建单待订单业务模块接入）
app.post("/api/admin/orders", requireAuthWithTenant, orderController.acceptExternalOrder);

// CSRF 防护：不再全局注册，避免与 auto-routes 中的按路由注册形成双重注册。
// - 自动注册的路由：auto-routes.ts 的 getAuthMiddlewares 已对 requireAuth/requireAuthWithTenant/requirePlatformAuth 三种模式附加 csrfMiddleware
// - 登录接口：auth:none 路由，req.user 不存在，csrfMiddleware 会自动放行

// 自动发现并注册 routes/ 目录下所有路由
await setupRoutes(app);

app.use(errorHandler);

async function start() {
  if (!env.USE_MOCK_DB) {
    await initDatabase();
    await runMigrations();
    // S3-143：app-mobile 25 个页面菜单码的启动幂等自愈（存在则跳过、缺失则补；不写迁移、不开写闸门）。
    // 内部已吞掉异常（失败只记日志），不会阻断启动。
    await ensureAppMobileMenus();
  }

  /* S3-35：显式传 HOST，默认 127.0.0.1 仅回环；不传 host 会监听全网卡（公网直达暴露面） */
  app.listen(env.PORT, env.HOST, () => {
    logger.info(`zhixiang-backend listening on http://${env.HOST}:${env.PORT}`);
    // 启动预警定时检查
    startAlertScheduler();
    // 启动门店管控定时检查器
    startStoreControlScheduler();
    // 启动订单超时扫描器
    startOrderTimeoutScanner();
    // 启动赊销超期检测
    startOverdueScanner();
    // 启动订阅到期检测
    startSubscriptionExpiryScanner();
    // 启动商品档案中心 → 总台商品中心每日同步
    startLibraryArchiveSyncJob();
    // 启动 error_logs 定时清理任务（每天凌晨3点执行）
    cron.schedule("0 3 * * *", async () => {
      logger.info("[cron] 开始清理过期错误日志");
      try {
        const deletedCount = await cleanupOldLogs(30);
        logger.info(`[cron] 清理完成，删除了 ${deletedCount} 条过期日志`);
      } catch (error) {
        logger.error("[cron] 清理过期错误日志失败:", error);
      }
    });
  });
}

// 仅在非测试环境启动 server（测试环境由 supertest 自行管理连接）
if (process.env.NODE_ENV !== "test") {
  start().catch((error: any) => {
    logger.error("❌ 后端启动失败:", error);
    (globalThis as typeof globalThis & { process: NodeJS.Process }).process?.exit(1);
  });
}

export { app, buildRateLimitOptions };
