/**
 * 移动端原生底座 · 统一能力契约（MS-MOB-NATIVE-FOUNDATION-01）
 *
 * 本文件只放跨模块共用的结果/失败模型与能力清单，不引入任何运行期依赖，
 * 供离线队列、实时连接、设备诊断、连续扫码、打印/推送统一失败态复用。
 *
 * 失败关闭口径：
 *  - 任何原生能力失败都返回 `NativeResult`（或抛出可分类错误），调用方不得把失败当成功；
 *  - `retryable=false` 的失败不得自动重试（权限/不支持/缺纸等需用户处理后再发起）；
 *  - `permission` 类失败文案不泄漏内部权限码、账号或堆栈。
 */

export type NativeFailureKind =
    | 'unsupported'
    | 'permission'
    | 'network'
    | 'timeout'
    | 'conflict'
    | 'unavailable'
    | 'validation'
    | 'unknown'

export interface NativeFailure {
    kind: NativeFailureKind
    message: string
    retryable: boolean
    code?: string
}

export type NativeResult<T> =
    | { ok: true; data: T }
    | { ok: false; failure: NativeFailure }

export function nativeOk<T>(data: T): NativeResult<T> {
    return { ok: true, data }
}

export function nativeFail<T = never>(failure: NativeFailure): NativeResult<T> {
    return { ok: false, failure }
}

export function describeUnknownError(err: unknown, fallback = '操作失败，请稍后重试'): string {
    if (err instanceof Error && err.message) return err.message
    if (err && typeof err === 'object') {
        const record = err as Record<string, unknown>
        const msg = record.errMsg ?? record.message ?? record.msg
        if (typeof msg === 'string' && msg.trim()) return msg.trim()
    }
    if (typeof err === 'string' && err.trim()) return err.trim()
    return fallback
}

export function asErrorCode(err: unknown): string | undefined {
    if (!err || typeof err !== 'object') return undefined
    const record = err as Record<string, unknown>
    const code = record.code ?? record.statusCode ?? record.errCode
    if (typeof code === 'string' && code.trim()) return code.trim()
    if (typeof code === 'number' && Number.isFinite(code)) return String(code)
    return undefined
}

/** 原生底座能力契约条目（交付物①：逐项标明现有/新增/适配、位置、失败态与消费者） */
export interface NativeCapabilityContract {
    id: string
    title: string
    status: 'existing' | 'new' | 'adapted'
    entry: string
    files: string[]
    failureStates: string[]
    consumers: string[]
}

export const NATIVE_CAPABILITY_CONTRACTS: readonly NativeCapabilityContract[] = [
    {
        id: 'secure-storage',
        title: '安全存储与登录态边界',
        status: 'adapted',
        entry: '@/native/secure-storage',
        files: ['src/native/secure-storage.ts', 'src/api/storage.ts', 'src/utils/crypto.ts'],
        failureStates: ['missing-session', 'decrypt-failed-empty', 'legacy-plain-migrated', 'sensitive-key-rejected'],
        consumers: ['启动登录页', 'App 启动恢复会话', 'request.ts 鉴权头', 'stores/user.ts 登录/退出']
    },
    {
        id: 'permission-gate',
        title: '权限与按钮门（fail-closed）',
        status: 'adapted',
        entry: '@/native/permission-bridge',
        files: ['src/native/permission-bridge.ts', 'src/config/button-gates.ts', 'src/config/permission-gates.ts'],
        failureStates: ['blocked-no-code', 'denied', 'loading', 'unavailable', 'stale-allowed', 'stale-denied'],
        consumers: ['五大主页面按钮', '开单页写动作', 'AI 确认卡', '后续原生页面']
    },
    {
        id: 'request-layer',
        title: '统一请求层（三头/CSRF/401）',
        status: 'existing',
        entry: '@/native/request-bridge',
        files: ['src/native/request-bridge.ts', 'src/api/request.ts'],
        failureStates: ['401-login-credentials', '401-GET-retry-once', '403-forbidden', 'timeout', 'network', 'server', 'business'],
        consumers: ['全部 API 模块', '离线队列 flush', '设备诊断/推送注册']
    },
    {
        id: 'offline-queue',
        title: '离线队列（幂等入队/恢复提交/冲突）',
        status: 'new',
        entry: '@/native/offline-queue',
        files: ['src/native/offline-queue.ts'],
        failureStates: ['dedupe-existing', 'inflight-crash-recovered', 'retry-backoff', 'max-attempts-failed', 'conflict-manual', 'credential-field-rejected'],
        consumers: ['开单页写动作', '连续扫码录码', '库存/盘点写入']
    },
    {
        id: 'realtime',
        title: '实时连接（AI SSE/变化刷新/断线恢复）',
        status: 'new',
        entry: '@/native/realtime',
        files: ['src/native/realtime.ts', 'src/api/modules/ai.ts'],
        failureStates: ['connecting', 'reconnecting', 'failed-bounded', 'refresh-error-isolated', 'user-cancelled'],
        consumers: ['AI 对话页', '首页/待办刷新', '开单页后端变化刷新']
    },
    {
        id: 'device-diagnostics',
        title: '设备诊断（Root/越狱/调试/推送/打印/扫码）',
        status: 'adapted',
        entry: '@/native/device-diagnostics',
        files: ['src/native/device-diagnostics.ts', 'src/utils/security.ts'],
        failureStates: ['safe', 'warning', 'danger', 'probe-unavailable'],
        consumers: ['安全提示卡', '我的/设置', '登录前安全检查']
    },
    {
        id: 'continuous-scan',
        title: '连续扫码底座（防重复/反馈/离线入队/退出保护）',
        status: 'adapted',
        entry: '@/native/continuous-scan',
        files: ['src/native/continuous-scan.ts', 'src/native/scan.ts'],
        failureStates: ['unsupported', 'duplicate-window', 'empty-code', 'max-records', 'enqueue-failed', 'exit-requires-confirmation'],
        consumers: ['开单页拣货录码', '盘点连续扫码', '扫码结果浮层']
    },
    {
        id: 'print-push',
        title: '打印与推送（失败态/权限态/重试试探）',
        status: 'adapted',
        entry: '@/native/device-services',
        files: ['src/native/device-services.ts', 'src/native/print.ts', 'src/native/push.ts'],
        failureStates: ['unsupported', 'permission', 'not-found', 'timeout', 'out-of-paper', 'registered', 'failed-bounded'],
        consumers: ['销售单打印', '设置/打印管理', '推送注册与点击跳转']
    }
]