/**
 * 供应商列表领域适配器（MS-MOB-ZXFORM-CORE-LISTS-01）
 *
 * 真实接口：supplierApi.getList({page,pageSize,keyword,status}) → {records,total}。
 * 分页/关键词/合作状态均为服务端真实筛选与真实 total（不再一次拉 500 条客户端过滤）。
 * 汇总：合作中供应商家数取真实 status=1 的 total；待付款合计只对已加载记录求和并明确标注「已加载」。
 */
import { supplierApi, type Supplier } from '@/api/modules/suppliers'
import type { ZxRecordCard, ZxRecordListAdapter, ZxRecordListSummaryItem } from '@/components/zx-record-list/types'
import { zxMoney } from '@/components/zx-record-list/format'

export const SUPPLIER_LIST_PAGE_SIZE = 20
const SETTLE_MAP: Record<string, string> = { CASH: '现结', MONTHLY: '月结', QUARTERLY: '季结' }

export const supplierListTabs = [
    { key: 'all', label: '全部' },
    { key: '1', label: '合作中' },
    { key: '0', label: '已停用' },
]

export function supplierAvatarText(item: Supplier): string {
    return (item.name || '供').trim().charAt(0) || '供'
}

export function supplierContactLine(item: Supplier): string {
    const parts = [item.contactPerson, item.contactMobile].filter(Boolean)
    return parts.length ? parts.join(' · ') : '—'
}

export function supplierSettleLabel(item: Supplier): string {
    const base = item.settlementType ? SETTLE_MAP[item.settlementType] || item.settlementType : '—'
    return item.settlementDay ? `${base}${item.settlementDay}天` : base
}

export function supplierPurchaseText(item: Supplier): string {
    return item.totalPurchase !== undefined ? zxMoney(item.totalPurchase ?? 0) : '暂无数据'
}

export function supplierLastPurchaseText(item: Supplier): string {
    if (item.lastPurchase === undefined) return '暂无数据'
    return item.lastPurchase ? String(item.lastPurchase).slice(0, 10) : '—'
}

/** 标签行：账期（结算方式派生，非现结才显示）+ 信用等级 + 应付（未付合计>0 时橙色显示，均真实字段） */
export function supplierTagList(item: Supplier): NonNullable<ZxRecordCard['tags']> {
    const tags: NonNullable<ZxRecordCard['tags']> = []
    if (item.settlementType && item.settlementType !== 'CASH') {
        tags.push({ text: item.settlementDay ? `账期${item.settlementDay}天` : SETTLE_MAP[item.settlementType] || item.settlementType, tone: 'warning' })
    }
    if (item.creditLevel) tags.push({ text: `信用 ${item.creditLevel}` })
    if (Number(item.unpaidTotal || 0) > 0) tags.push({ text: `应付 ¥${zxMoney(item.unpaidTotal)}`, tone: 'warning' })
    return tags
}

export function buildSupplierCard(item: Supplier): ZxRecordCard {
    return {
        key: item.id,
        avatarText: supplierAvatarText(item),
        avatarTone: item.status === 1 ? 'primary' : 'muted',
        title: item.name || '未命名供应商',
        badge: item.status === 1
            ? { text: '合作中', tone: 'success' }
            : { text: '已停用', tone: 'muted' },
        subtitle: supplierContactLine(item),
        metaLines: [{ text: `${item.supplierCode || '—'} · ${item.supplyType || '未分类'}`, tone: 'muted' }],
        tags: supplierTagList(item),
        metrics: [
            { label: '累计采购', value: supplierPurchaseText(item), tone: 'plain' },
            { label: '结算方式', value: supplierSettleLabel(item), tone: 'plain' },
            { label: '最近采购', value: supplierLastPurchaseText(item), tone: 'plain' },
        ],
    }
}

export function supplierSummary(records: Supplier[], total: number | null, stats: Record<string, any> | null | undefined): ZxRecordListSummaryItem[] {
    if (!stats) return []
    const items: ZxRecordListSummaryItem[] = []
    const onTotal = Number(stats.onTotal)
    if (Number.isFinite(onTotal)) items.push({ label: '合作中供应商', value: `${onTotal} 家`, tone: 'primary' })
    if (total !== null) items.push({ label: '当前筛选总数', value: `${total} 条`, tone: 'plain' })
    const hasAgg = records.some((s) => s.unpaidTotal !== undefined)
    if (hasAgg) {
        const sum = records.reduce((acc, s) => acc + Number(s.unpaidTotal || 0), 0)
        items.push({ label: '已加载待付款合计', value: `¥${zxMoney(sum)}`, tone: 'warning' })
    }
    return items
}

export const supplierListAdapter: ZxRecordListAdapter<Supplier> = {
    async fetchPage(query) {
        const status = query.filter === 'all' || !query.filter ? undefined : query.filter
        const res = await supplierApi.getList({
            page: query.page,
            pageSize: query.pageSize,
            keyword: query.keyword || undefined,
            status,
        })
        const records = res?.records ?? []
        const totalNum = Number(res?.total)
        const total = Number.isFinite(totalNum) ? totalNum : null
        let onTotal: number | null = null
        try {
            if (status === '1') {
                onTotal = total
            } else {
                const onRes = await supplierApi.getList({ page: 1, pageSize: 1, status: '1' })
                const n = Number(onRes?.total)
                onTotal = Number.isFinite(n) ? n : null
            }
        } catch {
            onTotal = null
        }
        return { records, total, stats: onTotal === null ? null : { onTotal } }
    },
    toCard: buildSupplierCard,
    summary: ({ records, total, stats }) => supplierSummary(records, total, stats),
    onCardTap: (item) => { uni.navigateTo({ url: `/pages-sub/product/suppliers/detail?id=${item.id}` }) },
    emptyText: '暂无供应商数据',
    errorText: '供应商列表加载失败，请重试',
    forbiddenText: '当前账号无权限查看供应商列表',
    timeoutText: '供应商列表加载超时，请重试',
}
