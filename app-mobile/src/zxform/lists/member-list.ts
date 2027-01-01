/**
 * 会员列表领域适配器（MS-MOB-ZXFORM-CORE-LISTS-01）
 *
 * 真实接口：GET /store/members/manage（page/pageSize/keyword，返回 records/total/stats）。
 * 客户类型筛选后端未提供 → 用 filterRecord 在已加载记录上过滤；关键词与分页仍走真实接口。
 * 汇总只取后端 stats 真实字段；缺失时不伪造 0。
 *
 * R1（门2 返工）：会员等级不设模块级永久缓存。每次 fetchPage 都按当前会话重新请求
 * memberLevelApi.list，并在本次响应记录上解析等级名；接口失败时只用空等级集与通用等级，
 * 不会沿用上一租户或上一次加载的等级。
 */
import { get } from '@/api/request'
import { memberLevelApi, type MemberLevel } from '@/api/modules/member-levels'
import type { ZxRecordCard, ZxRecordListAdapter, ZxRecordListSummaryItem, ZxRecordBadge } from '@/components/zx-record-list/types'
import { zxMoney } from '@/components/zx-record-list/format'

export interface MemberRow {
    id: number
    name: string
    nickname?: string | null
    mobile: string
    customerType?: string | null
    levelCode?: string | null
    levelName?: string | null
    points: number
    status?: number
    contact?: string | null
    balance?: number | null
    lastOrderAt: string | null
    createdAt: string
    totalConsume: number
    addressText?: string
    /** 本次 fetchPage 用当前会话等级配置解析出的展示等级；不跨请求复用 */
    resolvedLevelName?: string
}

export const MEMBER_LIST_PAGE_SIZE = 20

/**
 * 每次进入/刷新列表都重新读取当前会话的会员等级配置。
 * 接口失败时返回安全空集（调用方回退通用等级），不保留任何旧值。
 */
export async function loadMemberLevels(): Promise<MemberLevel[]> {
    try {
        const res = await memberLevelApi.list({ page: 1, pageSize: 100 })
        return Array.isArray(res?.list) ? res.list : []
    } catch {
        // 等级缺失不影响列表渲染，只影响等级标签回退到通用等级
        return []
    }
}

export function mapMemberRow(r: any): MemberRow {
    return {
        ...r,
        name: r.name || r.nickname || '会员',
        totalConsume: Number(r.totalConsume ?? 0),
        points: Number(r.points ?? 0),
        addressText: [r.province, r.city, r.district, r.address].filter(Boolean).join('') || '',
    }
}

export function memberIsWholesale(m: MemberRow): boolean {
    return (m.customerType || '').toUpperCase() === 'WHOLESALE'
}

export function sortedActiveLevels(levels: MemberLevel[]): MemberLevel[] {
    return [...levels].filter((l) => l.status === 'active').sort((a, b) => a.minPoints - b.minPoints)
}

function levelIndexOf(points: number, levels: MemberLevel[]): number {
    let idx = 0
    sortedActiveLevels(levels).forEach((l, i) => { if (points >= l.minPoints) idx = i })
    return idx
}

export function memberLevelName(m: MemberRow, levels: MemberLevel[]): string {
    if (memberIsWholesale(m)) return '批发客户'
    return m.levelName
        || sortedActiveLevels(levels)[levelIndexOf(m.points, levels)]?.name
        || m.resolvedLevelName
        || '零售普通'
}

export function buildMemberCard(m: MemberRow, levels: MemberLevel[] = []): ZxRecordCard {
    const wholesale = memberIsWholesale(m)
    // 客户类型已由标题右侧等级/类型徽标（badge）展示，卡片底部不再重复同一标签。
    const tags: ZxRecordCard['tags'] = []
    if ((m.balance || 0) > 0) tags.push({ text: `余额 ¥${zxMoney(m.balance)}`, tone: 'warning' })
    if (m.status === 0) tags.push({ text: '已冻结', tone: 'danger' })
    const badge: ZxRecordBadge = { text: memberLevelName(m, levels), tone: wholesale ? 'primary' : 'success' }
    return {
        key: m.id,
        avatarText: (m.name || '会').charAt(0),
        avatarTone: wholesale ? 'primary' : 'warning',
        title: m.name || '会员',
        badge,
        subtitle: [m.contact, m.mobile || '—'].filter(Boolean).join(' · '),
        metaLines: [{ text: m.addressText || '未填写地址', tone: 'muted' }],
        tags,
        metrics: [
            { label: '积分', value: String(m.points || 0), tone: 'warning' },
            { label: '储值余额', value: m.balance != null ? `¥${zxMoney(m.balance)}` : '暂无数据', tone: 'plain' },
            { label: '累计消费', value: `¥${zxMoney(m.totalConsume ?? 0)}`, tone: 'plain' },
        ],
    }
}

export function memberSummary(stats: Record<string, any> | null | undefined): ZxRecordListSummaryItem[] {
    if (!stats) return []
    const items: ZxRecordListSummaryItem[] = []
    const num = (v: any): number | null => {
        const n = Number(v)
        return Number.isFinite(n) ? n : null
    }
    const totalMembers = num(stats.totalMembers)
    if (totalMembers !== null) items.push({ label: '会员总数', value: `${totalMembers} 人`, tone: 'primary' })
    const activeRate = num(stats.activeRate)
    if (activeRate !== null) items.push({ label: '30日活跃率', value: `${activeRate}%`, tone: 'success' })
    const wholesale = num(stats.wholesaleCount)
    if (wholesale !== null) items.push({ label: '批发客户', value: `${wholesale} 家`, tone: 'primary' })
    const retail = num(stats.retailCount)
    if (retail !== null) items.push({ label: '零售客户', value: `${retail} 人`, tone: 'warning' })
    const balanceSum = stats.balanceSum
    const balanceNum = balanceSum === null || balanceSum === undefined ? null : num(balanceSum)
    if (balanceNum !== null || balanceSum === null || balanceSum === undefined) {
        items.push({
            label: '储值余额合计',
            value: balanceNum !== null ? `¥${zxMoney(balanceNum)}` : '暂无数据',
            tone: 'plain',
        })
    }
    return items
}

export const memberListAdapter: ZxRecordListAdapter<MemberRow> = {
    async fetchPage(query) {
        const levels = await loadMemberLevels()
        const res: any = await get('/store/members/manage', {
            page: query.page,
            pageSize: query.pageSize,
            keyword: query.keyword,
        })
        const data = res?.data ?? res ?? {}
        const records: MemberRow[] = (data.records ?? [])
            .map(mapMemberRow)
            .map((r: MemberRow) => ({ ...r, resolvedLevelName: memberLevelName(r, levels) }))
        const totalNum = Number(data.total)
        return {
            records,
            total: Number.isFinite(totalNum) ? totalNum : null,
            stats: data.stats ?? null,
        }
    },
    toCard: (m) => buildMemberCard(m),
    filterRecord: (m, filter) => filter === 'all' || !filter || (m.customerType || '').toUpperCase() === filter,
    summary: ({ stats }) => memberSummary(stats),
    onCardTap: (m) => { uni.navigateTo({ url: `/pages-sub/marketing/member/member-detail?id=${m.id}` }) },
    emptyText: '暂无会员数据',
    errorText: '会员列表加载失败',
    forbiddenText: '当前账号无权限查看会员列表',
    timeoutText: '会员列表加载超时，请重试',
}

export const memberListTabs = [
    { key: 'all', label: '全部' },
    { key: 'WHOLESALE', label: '批发客户' },
    { key: 'RETAIL', label: '零售客户' },
]
