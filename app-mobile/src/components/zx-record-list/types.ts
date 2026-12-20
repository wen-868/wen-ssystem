/**
 * 统一原生记录列表壳层契约（MS-MOB-ZXFORM-CORE-LISTS-01）
 *
 * 会员列表 / 供应商列表 / 订单中心三张页面只提供领域适配器（取数、字段映射、真实汇总），
 * 模板、搜索/筛选/分页/状态机/空错重试/权限失败态/样式全部由 ZxRecordList 一份承载。
 */

export type ZxRecordTone = 'primary' | 'warning' | 'success' | 'danger' | 'muted' | 'plain'

export interface ZxRecordBadge {
    text: string
    tone?: ZxRecordTone
}

export interface ZxRecordMetaLine {
    text: string
    tone?: ZxRecordTone
}

export interface ZxRecordTag {
    text: string
    tone?: ZxRecordTone
}

export interface ZxRecordField {
    label: string
    value: string
    tone?: ZxRecordTone
}

export interface ZxRecordMetric {
    label: string
    value: string
    tone?: ZxRecordTone
}

export interface ZxRecordAction {
    key: string
    label: string
    tone?: 'primary' | 'default'
}

export interface ZxRecordCard {
    key: string | number
    avatarText?: string
    avatarTone?: ZxRecordTone
    title: string
    badge?: ZxRecordBadge
    subtitle?: string
    metaLines?: ZxRecordMetaLine[]
    tags?: ZxRecordTag[]
    fields?: ZxRecordField[]
    metrics?: ZxRecordMetric[]
    actions?: ZxRecordAction[]
}

export interface ZxRecordListSummaryItem {
    label: string
    value: string
    tone?: ZxRecordTone
}

export interface ZxRecordListQuery {
    page: number
    pageSize: number
    keyword: string
    /** 当前筛选胶囊 key（空串/全量为 adapter 定义的 'all' 或 ''） */
    filter: string
}

export interface ZxRecordListPage<T = any> {
    records: T[]
    /** 后端真实 total；接口不返回时为 null，不以当前页条数冒充总数 */
    total: number | null
    /** 后端真实汇总（如会员 stats / 订单状态计数），没有则 undefined */
    stats?: Record<string, any> | null
}

export interface ZxRecordListSummaryArgs<T = any> {
    records: T[]
    total: number | null
    stats?: Record<string, any> | null
}

export interface ZxRecordListAdapter<T = any> {
    /** 真实取数（每页）；失败必须抛出，由壳层进入错误态，不得吞成空列表 */
    fetchPage(query: ZxRecordListQuery): Promise<ZxRecordListPage<T>>
    /** 领域记录 → 通用记录卡 */
    toCard(record: T): ZxRecordCard
    /**
     * 客户端过滤：仅当接口不支持该筛选时提供（如会员客户类型发生在已加载数据上）；
     * 提供时切换筛选不重新请求；不提供则切换筛选按服务端筛选重新请求。
     */
    filterRecord?(record: T, filter: string): boolean
    /** 由真实数据生成汇总项；没有真实数据时返回空数组（不伪造 0 / 假合计） */
    summary?(args: ZxRecordListSummaryArgs<T>): ZxRecordListSummaryItem[]
    /** 整卡点击（详情） */
    onCardTap?(record: T): void
    /** 卡片底部动作（如订单详情/处理） */
    onAction?(record: T, actionKey: string): void
    emptyText?: string
    errorText?: string
    forbiddenText?: string
    timeoutText?: string
}

export interface ZxRecordListTab {
    key: string
    label: string
}

export interface ZxRecordListError {
    kind: 'forbidden' | 'server' | 'timeout' | 'network'
    message: string
}

export function classifyListError(err: any, adapter: Pick<ZxRecordListAdapter, 'errorText' | 'timeoutText'>): ZxRecordListError {
    const sc = Number(err?.statusCode ?? 0)
    const rawKind = String(err?.kind ?? '')
    const kind: ZxRecordListError['kind'] = sc === 403
        ? 'forbidden'
        : rawKind === 'timeout'
            ? 'timeout'
            : rawKind === 'network'
                ? 'network'
                : 'server'
    const fallback = kind === 'timeout'
        ? (adapter.timeoutText || '请求超时，请点击重试')
        : (adapter.errorText || '数据加载失败，请重试')
    return { kind, message: String(err?.message || fallback) }
}
