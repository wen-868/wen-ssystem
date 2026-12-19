/**
 * 测试专用裸驱动入口（MS-MOB-ZXFORM-DB-DRIVER-BYPASS-02）
 *
 * 仅供 app-mobile/tests/** 的驱动探测、迁移与自动化层测试使用；
 * 生产代码（src 除 offline/db 内部实现外）禁止导入本模块，由 guard:offline-driver 静态门禁拦截。
 * 生产读取/写入统一经 offline/index.ts 或 offline/db/database.ts 的 openOfflineDatabase 获得受守护代理。
 */
import type { LocalDatabase } from './types'
import { runMigrations, type MigrationResult } from './migrations'
import { cleanupLegacySaleOutboxKeys } from '../sync/legacy-outbox'

export * from './app-sqlite-driver'
export { resolveOfflineDriver } from './driver-factory'

/** 打开由测试/适配器提供的 LocalDatabase 并迁移（APP 驱动语义） */
export async function openLocalDatabaseWithMigrations(
    db: LocalDatabase,
    options: { targetVersion?: number } = {},
): Promise<{ db: LocalDatabase; migration: MigrationResult }> {
    await db.open()
    const migration = await runMigrations(db, { targetVersion: options.targetVersion })
    if (options.targetVersion === undefined) {
        await cleanupLegacySaleOutboxKeys(db)
    }
    return { db, migration }
}
