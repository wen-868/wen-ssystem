/**
 * 订单中心列表领域适配器（MS-MOB-ZXFORM-CORE-LISTS-01）
 *
 * 真实接口：ordersApi.list({page,pageSize,keyword,status}) → {list,total,page,pageSize}；
 * 真实汇总：GET /admin/orders/stats → [{status,count}]（后端真实 GROUP BY order_status）。
 * 状态筛选值对齐后端真实 order_status 枚举（PENDING_PAYMENT / PENDING / ACCEPTED / DELIVERING /
 * COMPLETED / CANCELLED / REFUNDED）；后端不支持按「订单类型」筛选，故不提供假类型筛选。
 */
import { ordersApi, type OrderInfo } from '@/api/modules/orders'
import type { ZxRecordCard, ZxRecordListAdapter, ZxRecordListSummaryItem } from '@/components/zx-record-list/types'
import { zxMoney, zxMoneySymbol, zxQty } from '@/components/zx-record-list/format'

export const ORDER_CENTER_PAGE_SIZE = 20

export const orderCenterTabs = [
    { key: 'all', label: '全部' },
    { key: 'PENDING_PAYMENT', label: '待付款' },
    { key: 'PENDING', label: '待处理' },
    { key: 'ACCEPTED', label: '待配送' },
    { key: 'DELIVERING', label: '配送中' },
    { key: 'COMPLETED', label: '已完成' },
    { key: 'CANCELLED', label: '已取消' },
    { key: 'REFUNDED', label: '已退款' },
]

export function orderStatusTone(status: string): 'primary' | 'warning' | 'success' | 'danger' | 'muted' {
    if (status === 'PENDING_PAYMENT') return 'warning'
    if (status === 'PENDING' || status === 'ACCEPTED' || status === 'DELIVERING') return 'primary'
    if (status === 'COMPLETED') return 'success'
    if (status === 'CANCELLED' || status === 'REFUNDED') return 'muted'
    return 'muted'
}

export function buildOrderCard(item: OrderInfo): ZxRecordCard {
    const itemCount = Number(item.itemCount ?? (Array.isArray(item.items) ? item.items.length : 0))
    const fields: NonNullable<ZxRecordCard['fields']> = [
        { label: '客户', value: item.customerName || '—' },
        { label: '商品数', value: `${zxQty(itemCount)} 种` },
        { label: '订单金额', value: zxMoneySymbol(item.totalAmount), tone: 'primary' },
    ]
    if (item.channel) fields.push({ label: '渠道', value: item.channel })
    fields.push({ label: '下单时间', value: item.createTime || item.createdAt || '—' })
    const actions: NonNullable<ZxRecordCard['actions']> = [{ key: 'detail', label: '详情' }]
    if (item.status === 'PENDING') actions.push({ key: 'process', label: '处理', tone: 'primary' })
    return {
        key: item.orderNo,
        title: item.orderNo || '订单',
        badge: { text: item.statusLabel || item.status || '未知状态', tone: orderStatusTone(item.status) },
        fields,
        actions,
    }
}

const SUMMARY_STATUSES: Array<{ key: string; label: string; tone: 'warning' | 'primary' | 'success' }> = [
    { key: 'PENDING_PAYMENT', label: '待付款', tone: 'warning' },
    { key: 'PENDING', label: '待处理', tone: 'primary' },
    { key: 'ACCEPTED', label: '待配送', tone: 'primary' },
    { key: 'DELIVERING', label: '配送中', tone: 'primary' },
    { key: 'COMPLETED', label: '已完成', tone: 'success' },
]

/** 汇总只取真实 stats 数组 [{status,count}]；无 stats 返回空（不伪造计数） */
export function orderSummary(stats: Record<string, any> | null | undefined): ZxRecordListSummaryItem[] {
    const rows = stats && Array.isArray(stats.statusCounts) ? stats.statusCounts : null
    if (!rows) return []
    const countOf = (status: string): number => Number(rows.find((r: any) => r.status === status)?.count ?? 0)
    const items: ZxRecordListSummaryItem[] = []
    const total = rows.reduce((acc: number, r: any) => acc + Number(r.count ?? 0), 0)
    items.push({ label: '订单总数', value: `${total} 单`, tone: 'primary' })
    for (const s of SUMMARY_STATUSES) {
        const c = countOf(s.key)
        // 只展示真实存在的状态计数（0 也是真实值，因为 stats 返回了该状态行；缺失的状态不补 0）
        if (rows.some((r: any) => r.status === s.key)) items.push({ label: s.label, value: `${c} 单`, tone: s.tone })
    }
    return items
}

export const orderCenterAdapter: ZxRecordListAdapter<OrderInfo> = {
    async fetchPage(query) {
        const params: any = { page: query.page, pageSize: query.pageSize }
        if (query.keyword) params.keyword = query.keyword
        if (query.filter && query.filter !== 'all') params.status = query.filter
        const [result, statsRows] = await Promise.all([
            ordersApi.list(params),
            ordersApi.stats().catch(() => null),
        ])
        const list = Array.isArray(result?.list) ? result.list : []
        const totalNum = Number(result?.total)
        return {
            records: list,
            total: Number.isFinite(totalNum) ? totalNum : null,
            stats: statsRows ? { statusCounts: statsRows } : null,
        }
    },
    toCard: buildOrderCard,
    summary: ({ stats }) => orderSummary(stats),
    onCardTap: (item) => { uni.navigateTo({ url: `/pages/orders/order-detail?orderNo=${item.orderNo}` }) },
    onAction: (item, actionKey) => {
        const action = actionKey === 'process' ? '&action=process' : ''
        uni.navigateTo({ url: `/pages/orders/order-detail?orderNo=${item.orderNo}${action}` })
    },
    emptyText: '暂无订单数据',
    errorText: '订单列表加载失败，请重试',
    forbiddenText: '当前账号无权限查看订单列表',
    timeoutText: '订单列表加载超时，请重试',
}

export { zxMoney }
