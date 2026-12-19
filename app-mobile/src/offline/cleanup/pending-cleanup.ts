/**
 * 切换租户清理的待完成登记（无依赖模块，避免 database ↔ cleanup 循环依赖）。
 *
 * 登录切换租户时同步触发旧租户清理（无法在 sync 的 applyLoginResult 中 await），
 * openOfflineDatabase 在正常打开前等待本登记完成，保证新租户页面读取前旧租户清理已结束。
 */

let pendingCleanup: Promise<unknown> | null = null

export function setPendingTenantCleanup(promise: Promise<unknown> | null): void {
    pendingCleanup = promise
}

export function getPendingTenantCleanup(): Promise<unknown> | null {
    return pendingCleanup
}

export async function waitForPendingTenantCleanup(): Promise<void> {
    const pending = pendingCleanup
    if (!pending) return
    try {
        await pending
    } catch {
        /* 清理入口本身不抛错；此处兜底等待，失败结果由清理审计记录承担 */
    }
}

