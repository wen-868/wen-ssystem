import cron, { type ScheduledTask } from "node-cron";
import logger from "../shared/logger";
import {
  getProductArchiveSyncCron,
  getProductArchiveSyncTimezone,
  runLibraryArchiveSync,
} from "../services/platform/library-archive-sync.service";

let scheduledTask: ScheduledTask | null = null;

/**
 * 注册商品档案每日同步任务。
 * 默认每天 03:15（Asia/Shanghai）执行，可通过环境变量覆盖 cron 与时区。
 */
export function startLibraryArchiveSyncJob(): ScheduledTask | null {
  if (scheduledTask) return scheduledTask;

  const expression = getProductArchiveSyncCron();
  const timezone = getProductArchiveSyncTimezone();
  if (!cron.validate(expression)) {
    logger.error(`[商品档案同步] 无效 cron 表达式：${expression}，定时同步未启动`);
    return null;
  }

  scheduledTask = cron.schedule(
    expression,
    async () => {
      try {
        await runLibraryArchiveSync({ triggerType: "CRON" });
      } catch (error) {
        logger.error("[商品档案同步] 定时执行失败：", error);
      }
    },
    {
      name: "library-archive-sync",
      timezone,
      noOverlap: true,
      unref: true,
    },
  );

  logger.info(`[商品档案同步] 定时任务已启动：cron="${expression}" timezone="${timezone}"`);
  return scheduledTask;
}

export function stopLibraryArchiveSyncJob(): void {
  if (!scheduledTask) return;
  void scheduledTask.stop();
  scheduledTask.destroy();
  scheduledTask = null;
}
