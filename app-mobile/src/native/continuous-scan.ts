/**
 * 原生底座 · 连续扫码底座（MS-MOB-NATIVE-FOUNDATION-01）
 *
 * 在 `src/native/scan.ts` 的 `startContinuousScan` 之上，强化为可复用原生能力：
 *  - 常驻取景：扫中一个码后立即继续扫描，取景框不清屏、不关闭；
 *  - 防重复时间窗：同一条码在设定时间窗内重复出现不重复入账（默认 2000ms）；
 *  - 反馈：识别成功短震动 + 提示音 + 扫描框闪绿（由页面层按平台能力实现，此处只提供回调）；
 *  - 离线入队：扫码结果先入离线队列，联网后幂等提交（与 src/native/offline-queue.ts 联动）；
 *  - 退出保护：明确"完成/退出"按钮，避免误触返回丢失已录数据（由页面层控制，此处提供 isActive/stop）；
 *  - 失败不中断：单次识别失败不打断连续扫码。
 *
 * 本文件不直接操作 DOM/相机，只管理扫码状态、防重复窗口与入队；页面层负责渲染取景框与反馈。
 */
import { startContinuousScan as baseStartContinuousScan, stopScan as baseStopScan, type ScanResult } from './scan'
import { enqueue, type OfflineQueueItem } from './offline-queue'

/** 连续扫码会话状态 */
export interface ContinuousScanSession {
    /** 会话是否正在扫描中 */
    active: boolean
    /** 已录清单（去重后，按扫码时间倒序） */
    records: ScanRecord[]
    /** 防重复窗口（毫秒），默认 2000 */
    dedupeWindowMs: number
}

/** 已录单条扫码记录 */
export interface ScanRecord {
    /** 扫码内容 */
    code: string
    /** 扫码类型 */
    type: 'barcode' | 'qrcode' | 'trace_code'
    /** 条码格式 */
    format?: string
    /** 扫码时间戳 */
    timestamp: number
    /** 本条是否已入离线队列（用于联网后幂等提交） */
    enqueued: boolean
    /** 幂等键（与扫码结果绑定，同一条码+同一会话稳定） */
    idempotencyKey: string
}

/** 连续扫码选项 */
export interface ContinuousScanOptions {
    /** 防重复时间窗（毫秒），默认 2000 */
    dedupeWindowMs?: number
    /** 单次扫码间隔（毫秒），透传给底层，默认 1000 */
    intervalMs?: number
    /** 扫码框标题 */
    title?: string
    /** 扫码类型过滤 */
    types?: Array<'barcode' | 'qrcode' | 'all'>
    /** 每次扫码成功的回调（页面层用于渲染结果区与反馈） */
    onResult?: (record: ScanRecord) => void
    /** 识别失败的回调（不中断连续扫码） */
    onError?: (err: unknown) => void
}

/** 当前会话（单例：同一时间只允许一个连续扫码会话） */
let session: ContinuousScanSession | null = null
let stopFn: (() => void) | null = null

const DEFAULT_DEDUPE_WINDOW_MS = 2000

/** 为扫码结果生成稳定幂等键（会话内同一条码+时间戳，跨会话会变，由业务页在持久化前自行稳定化） */
function makeIdempotencyKey(code: string, timestamp: number): string {
    const raw = `scan:${code}:${timestamp}`
    let hash = 0
    for (let i = 0; i < raw.length; i++) {
        hash = ((hash << 5) - hash) + raw.charCodeAt(i)
        hash |= 0
    }
    return `scan-${Math.abs(hash)}-${timestamp}`
}

/** 防重复判定：同一 code 在 dedupeWindowMs 内已录 ⇒ 重复（导出供测试与 mutation 反测驱动） */
export function isDuplicate(code: string, records: ScanRecord[], windowMs: number): boolean {
    const now = Date.now()
    return records.some(
        (r) => r.code === code && now - r.timestamp <= windowMs
    )
}

/** 启动连续扫码会话。已有会话时直接返回当前会话（幂等）。 */
export function startContinuousScanSession(options: ContinuousScanOptions = {}): ContinuousScanSession {
    const dedupeWindowMs = options.dedupeWindowMs ?? DEFAULT_DEDUPE_WINDOW_MS

    if (session && session.active) {
        session.dedupeWindowMs = dedupeWindowMs
        return session
    }

    session = { active: true, records: [], dedupeWindowMs }

    const onResult = (result: ScanResult) => {
        if (!session) return
        const now = Date.now()
        if (isDuplicate(result.code, session.records, session.dedupeWindowMs)) {
            // 防重复：同一时间窗内重复码不重复入账，不回调页面
            return
        }
        const idempotencyKey = makeIdempotencyKey(result.code, now)
        const record: ScanRecord = {
            code: result.code,
            type: result.type,
            format: result.format,
            timestamp: now,
            enqueued: false,
            idempotencyKey
        }
        session.records.unshift(record)

        // 离线入队：写入动作先入本地队列，联网后由业务页调用 offline-queue.flush() 幂等提交
        const enqueueResult = enqueue({
            idempotencyKey: record.idempotencyKey,
            url: '/api/admin/library/lookup', // 扫码查询端点（只读查询，幂等安全）；业务页按实际端点替换
            method: 'POST',
            payload: { code: record.code, type: record.type, format: record.format },
            enqueuedAt: now,
            maxAttempts: 5
        })
        record.enqueued = enqueueResult.ok

        options.onResult?.(record)
    }

    const onError = (err: unknown) => {
        options.onError?.(err)
        // 单次失败不中断：底层 startContinuousScan 自身已在失败后继续下一次
    }

    stopFn = baseStartContinuousScan(onResult, {
        continuous: true,
        interval: options.intervalMs ?? 1000,
        types: options.types,
        title: options.title
    }) as () => void

    return session
}

/** 停止当前连续扫码会话（退出保护：调用方应先确认用户已点击"完成/退出"再调用） */
export function stopContinuousScanSession(): ContinuousScanSession | null {
    if (stopFn) {
        try { stopFn() } catch { /* 忽略 */ }
        stopFn = null
    }
    baseStopScan()
    if (session) session.active = false
    return session
}

/** 获取当前会话快照（无会话时返回空） */
export function getContinuousScanSession(): ContinuousScanSession | null {
    return session ? { ...session, records: [...session.records] } : null
}

/** 从已录清单中删除单条记录（页面层“删除单条”调用） */
export function removeScanRecord(code: string, timestamp: number): boolean {
    if (!session) return false
    const before = session.records.length
    session.records = session.records.filter((r) => !(r.code === code && r.timestamp === timestamp))
    return session.records.length !== before
}

/** 修正单条记录数量/备注（页面层“纠正数量”调用；幂等键不变，保证联网后不重复提交） */
export function amendScanRecord(code: string, timestamp: number, patch: Partial<Pick<ScanRecord, 'format'>>): boolean {
    if (!session) return false
    const record = session.records.find((r) => r.code === code && r.timestamp === timestamp)
    if (!record) return false
    Object.assign(record, patch)
    return true
}

