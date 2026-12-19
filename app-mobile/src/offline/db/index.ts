/** ZXForm 离线层 DB 导出入口（生产公共入口） */
export * from './types'
export * from './schema'
export * from './migrations'
export * from './sql-literal'
export * from './h5-preview-driver'
// 生产公共入口只暴露受句柄生命周期守卫的打开/关闭/租户清理能力；
// 裸驱动类、驱动工厂、驱动解析与测试专用打开函数不得经此导出（guard:offline-driver）。
export {
    openOfflineDatabase,
    closeOfflineDatabase,
    clearTenantData,
    countTenantRows,
    verifyRowTenant,
} from './database'
export type { OpenOfflineDatabaseOptions } from './database'
