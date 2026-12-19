/**
 * ZXForm 离线层 · 裸驱动解析内部实现（仅 offline/db 内部与测试专用入口使用）
 *
 * 生产代码不得直接导入本模块或调用 resolveOfflineDriver —— 生产读取/写入必须经
 * openOfflineDatabase 获得受句柄生命周期守卫的代理（guard:offline-driver 静态门禁）。
 */
import { AppSqliteDriver, probeAppSqliteRuntime } from './app-sqlite-driver'
import { H5PreviewDriver } from './h5-preview-driver'
import type { LocalDatabase } from './types'

/**
 * 选择离线驱动：
 *  - 探测到 APP-PLUS SQLite 运行时 → AppSqliteDriver（真实驱动）；
 *  - 否则 → H5PreviewDriver（previewOnly=true，仅开发预览，不得当作离线通过）。
 */
export function resolveOfflineDriver(runtime: unknown = globalThis): LocalDatabase {
    const probe = probeAppSqliteRuntime(runtime)
    if (probe.available) return new AppSqliteDriver({ runtime })
    return new H5PreviewDriver()
}
