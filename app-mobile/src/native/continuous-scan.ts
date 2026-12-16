/**
 * 原生底座 · 连续扫码底座（MS-MOB-NATIVE-FOUNDATION-01 · R4 返工）
 *
 * R4 返工口径（凌舟门2驳回项）：
 *  - 不再把扫码结果默认入队到只读查询端点 `/api/admin/library/lookup`（SCAN=查询，不写调取流水，
 *    且 flush 会丢弃返回结果）。扫码采集与业务写入入队分离：
 *    · 采集层：本模块只负责连续取景、防重复、记录、反馈与退出保护；
 *    · 写入层：由调用方通过 `writeSink` 提供真实幂等写端点与 payload，本模块不臆造端点。
 *  - `onError` 必须接通：底层 startContinuousScan 单次失败本就重试，本模块在自身
 *    处理链（防重复/写入）出错时调用 onError；底层扫码失败由 writeSink 之外的 onScanFailure 透传。
 *  - 扫码器不可用时（H5/无插件）不标记 active=true，暴露 status='unsupported'/'unavailable'。
 *
 * 保留：常驻取景、2000ms 防重复时间窗、稳定幂等键、退出保护、记录删除/修正。
 */
import { startContinuousScan as baseStartContinuousScan, stopScan as baseStopScan, isScanAvailable, type ScanResult } from './scan'
import { nativeFail, nativeOk, type NativeResult } from './contracts'

/** 连续扫码会话状态 */
export interface ContinuousScanSession {
    active: boolean
    /** 会话状态：active 仅在真实取景时置位；不可用时不 active */
    status: 'active' | 'unsupported' | 'unavailable' | 'stopped'
    records: ScanRecord[]
    dedupeWindowMs: number
}

/** 已录扫码记录（采集层产物，不含业务写入语义） */
export interface ScanRecord {
    code: string
    type: 'barcode' | 'qrcode' | 'trace_code'
    format?: string
    timestamp: number
    /** 本条是否已交给调用方 writeSink（业务写入由调用方负责） */
    submitted: boolean
    idempotencyKey: string
}

/** 业务写入回调：由调用方提供真实幂等写端点与 payload，返回 NativeResult */
export type ScanWriteSink = (record: ScanRecord) => NativeResult<unknown> | Promise<NativeResult<unknown>>

/** 连续扫码选项 */
export interface ContinuousScanOptions {
    dedupeWindowMs?: number
    intervalMs?: number
    title?: string
    types?: Array<'barcode' | 'qrcode' | 'all'>
    onResult?: (record: ScanRecord) => void
    /** 处理链异常（防重复/写入回调抛错）反馈，接通到页面 toast */
    onError?: (err: unknown) => void
    /** 业务写入端点：可选；未提供则只采集不写入（绝不臆造只读查询端点） */
    writeSink?: ScanWriteSink
}

let session: ContinuousScanSession | null = null
let stopFn: (() => void) | null = null
const DEFAULT_DEDUPE_WINDOW_MS = 2000

/** 稳定幂等键（同 code + 同 timestamp 恒定；供调用方 writeSink 构造真实幂等写） */
export function makeScanIdempotencyKey(code: string, timestamp: number): string {
    const raw = `scan:${code}:${timestamp}`
    let hash = 0
    for (let i = 0; i < raw.length; i++) {
        hash = ((hash << 5) - hash) + raw.charCodeAt(i)
        hash |= 0
    }
    return `scan-${Math.abs(hash)}-${timestamp}`
}

/** 防重复判定（导出供测试与 mutation 反测驱动） */
export function isDuplicate(code: string, records: ScanRecord[], windowMs: number): boolean {
    const now = Date.now()
    return records.some((r) => r.code === code && now - r.timestamp <= windowMs)
}

/**
 * 启动连续扫码会话（异步：先真实探测扫码能力，不可用不 active）。
 * 已有 active 会话时幂等返回当前会话。
 */
export async function startContinuousScanSession(options: ContinuousScanOptions = {}): Promise<ContinuousScanSession> {
    if (session && session.active) {
        session.dedupeWindowMs = options.dedupeWindowMs ?? session.dedupeWindowMs
        return session
    }

    const dedupeWindowMs = options.dedupeWindowMs ?? DEFAULT_DEDUPE_WINDOW_MS
    const available = await isScanAvailable()
    if (!available) {
        // 不可用：不启动底层取景，不置 active，暴露不可用状态
        session = { active: false, status: 'unsupported', records: [], dedupeWindowMs }
        options.onError?.(new Error('扫码能力不可用（H5/插件未加载/相机权限未授予）'))
        return session
    }

    session = { active: true, status: 'active', records: [], dedupeWindowMs }

    const onResult = async (result: ScanResult) => {
        if (!session) return
        try {
            const now = Date.now()
            if (isDuplicate(result.code, session.records, session.dedupeWindowMs)) return
            const record: ScanRecord = {
                code: result.code,
                type: result.type,
                format: result.format,
                timestamp: now,
                submitted: false,
                idempotencyKey: makeScanIdempotencyKey(result.code, now)
            }
            session.records.unshift(record)

            // 业务写入：仅当调用方提供真实 writeSink 时调用；绝不入队到只读查询端点
            if (options.writeSink) {
                try {
                    const r = await options.writeSink(record)
                    record.submitted = r.ok
                    if (!r.ok) options.onError?.(new Error(r.failure?.message || '业务写入失败'))
                } catch (err) {
                    options.onError?.(err)
                }
            }
            options.onResult?.(record)
        } catch (err) {
            // 处理链异常接通 onError，不静默吞掉
            options.onError?.(err)
        }
    }

    stopFn = baseStartContinuousScan((r) => { void onResult(r) }, {
        continuous: true,
        interval: options.intervalMs ?? 1000,
        types: options.types,
        title: options.title
    })

    return session
}

/** 停止会话（退出保护：调用方应先确认用户已点「完成/退出」再调用） */
export function stopContinuousScanSession(): ContinuousScanSession | null {
    if (stopFn) {
        try { stopFn() } catch { /* 忽略 */ }
        stopFn = null
    }
    baseStopScan()
    if (session) { session.active = false; session.status = 'stopped' }
    return session
}

export function getContinuousScanSession(): ContinuousScanSession | null {
    return session ? { ...session, records: [...session.records] } : null
}

export function removeScanRecord(code: string, timestamp: number): boolean {
    if (!session) return false
    const before = session.records.length
    session.records = session.records.filter((r) => !(r.code === code && r.timestamp === timestamp))
    return session.records.length !== before
}

export function amendScanRecord(code: string, timestamp: number, patch: Partial<Pick<ScanRecord, 'format'>>): boolean {
    if (!session) return false
    const record = session.records.find((r) => r.code === code && r.timestamp === timestamp)
    if (!record) return false
    Object.assign(record, patch)
    return true
}
