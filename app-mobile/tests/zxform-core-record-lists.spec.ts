/**
 * MS-MOB-ZXFORM-CORE-LISTS-01 · 三张核心列表统一原生列表能力回归
 *
 * 覆盖：三页薄壳复用唯一 ZxRecordList（负样本自证守卫有分辨力）；三领域适配器真实 API 参数、
 * 搜索/筛选/汇总/真实分页；统一状态机（加载/空/错/超时/无权限/重试/加载更多/刷新）；
 * 全局小数位格式化；无 mock/静态演示数据；详情/新增路由。
 */
import { describe, it, expect, beforeEach, vi } from 'vitest'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'

const h = vi.hoisted(() => {
    const get = vi.fn()
    const nav: any[] = []
    const memberLevelList = vi.fn(async (..._args: any[]) => ({ list: [] }))
    const supplierGetList = vi.fn()
    const orderList = vi.fn()
    const orderStats = vi.fn()
    ;(globalThis as any).uni = {
        navigateTo: (o: any) => nav.push(o),
        navigateBack: vi.fn(),
        showToast: vi.fn(),
    }
    return { get, nav, memberLevelList, supplierGetList, orderList, orderStats }
})

vi.mock('@/api/request', () => ({ get: h.get, post: vi.fn(), request: vi.fn() }))
vi.mock('@/api/modules/member-levels', () => ({ memberLevelApi: { list: h.memberLevelList } }))
vi.mock('@/api/modules/suppliers', () => ({ supplierApi: { getList: h.supplierGetList } }))
vi.mock('@/api/modules/orders', () => ({ ordersApi: { list: h.orderList, stats: h.orderStats } }))
vi.mock('@/api/modules/sys-config', () => ({ sysConfigApi: {} }))

import { useZxRecordList } from '../src/components/zx-record-list/useZxRecordList'
import { zxMoney, zxMoneySymbol, zxQty } from '../src/components/zx-record-list/format'
import type { ZxRecordListAdapter } from '../src/components/zx-record-list/types'
import { businessSettingsState } from '../src/utils/business-settings'
import {
    buildMemberCard,
    mapMemberRow,
    memberListAdapter,
    memberListTabs,
    memberSummary,
    type MemberRow,
} from '../src/zxform/lists/member-list'
import {
    buildSupplierCard,
    supplierListAdapter,
    supplierListTabs,
    supplierSummary,
} from '../src/zxform/lists/supplier-list'
import {
    buildOrderCard,
    orderCenterAdapter,
    orderCenterTabs,
    orderSummary,
} from '../src/zxform/lists/order-center-list'

const APP_MOBILE_DIR = resolve(__dirname, '..')
const read = (rel: string): string => readFileSync(resolve(APP_MOBILE_DIR, rel), 'utf8')

const MEMBER_PAGE = 'src/pages-sub/marketing/member/member-list.vue'
const SUPPLIER_PAGE = 'src/pages-sub/product/suppliers/suppliers.vue'
const ORDER_PAGE = 'src/pages-sub/order/order-center/order-center.vue'
const SHELL = 'src/components/zx-record-list/ZxRecordList.vue'

/** 检测页面是否仍自建列表模板（复制 v-for 卡片/大段样式）——负样本自证用 */
function detectCopiedPageList(text: string): { cardVFor: number; styleLines: number } {
    const template = text.slice(text.indexOf('<template>'), text.lastIndexOf('</template>'))
    const cardVFor = (template.match(/v-for="[^"]*(filtered|records|list)[^"]*"/g) || []).length
    const style = text.match(/<style[^>]*>([\s\S]*?)<\/style>/)
    const styleLines = style ? style[1].split(/\r?\n/).filter((l) => l.trim()).length : 0
    return { cardVFor, styleLines }
}

beforeEach(() => {
    h.get.mockReset()
    h.memberLevelList.mockClear()
    h.supplierGetList.mockReset()
    h.orderList.mockReset()
    h.orderStats.mockReset()
    h.nav.length = 0
    for (const k of Object.keys(businessSettingsState)) delete (businessSettingsState as any)[k]
})

describe('三张核心列表·统一原生渲染复用守卫', () => {
    it('三页均为薄壳：只引用 ZxRecordList + 领域适配器；唯一列表模板/样式在共享壳层', () => {
        for (const rel of [MEMBER_PAGE, SUPPLIER_PAGE, ORDER_PAGE]) {
            const page = read(rel)
            expect(page, `${rel} 必须使用统一壳层`).toContain('<zx-record-list')
            expect(page).toContain("@/components/zx-record-list/ZxRecordList.vue")
            expect(page).toContain("from '@/zxform/lists/")
            const found = detectCopiedPageList(page)
            expect(found.cardVFor, `${rel} 不得再复制列表卡片 v-for`).toBe(0)
            expect(found.styleLines, `${rel} 不得再有页面专属大段样式`).toBeLessThanOrEqual(5)
            expect(page, `${rel} 不得含自建卡片样式类`).not.toMatch(/\.(mem-card|sup-card|order-card)\b/)
            // 三个页面不再各自实现取数/分页/筛选状态机
            expect(page).not.toContain('fetchPage')
            expect(page).not.toContain('pageSize')
            expect(page).not.toContain('onLoadMore')
            expect(page).not.toContain('listLoadError')
        }
        const shell = read(SHELL)
        expect(shell).toContain('v-for="c in cards"')
        expect(shell).toContain('class="zrl-card"')
        expect(shell).toContain('class="zrl-list-error list-error"')
        expect(shell).toContain('class="zrl-empty empty-state"')
        expect(shell).toContain('<zx-skeleton')
        expect(shell).toContain('数据来源：{{ dataBoundary }}')
        expect(shell).toContain('v-if="showDataBoundary"')
        expect(shell).toContain("isHybridRequested")
        expect(shell).toContain('const showDataBoundary')
        expect(shell).toContain('@scrolltolower="onLoadMore"')
        expect(shell).toContain('@tap="retryLoadList"')
        // 共享壳层只有一份状态机实现，三页不各带一份
        expect(shell).toContain("from './useZxRecordList'")
    })

    it('复用守卫有分辨力：旧式复制页面（自建 v-for 卡片 + 大段页面 SCSS）会被检测命中', () => {
        const copied = `<template><view class="member-list-page"><scroll-view><view class="mem-card" v-for="m in filtered" :key="m.id">…</view></scroll-view></view></template>
<style lang="scss" scoped>${Array.from({ length: 80 }, (_, i) => `.mem-card-${i} { color: red; }`).join('\n')}</style>`
        const found = detectCopiedPageList(copied)
        expect(found.cardVFor).toBeGreaterThan(0)
        expect(found.styleLines).toBeGreaterThan(5)
        for (const rel of [MEMBER_PAGE, SUPPLIER_PAGE, ORDER_PAGE]) {
            const real = detectCopiedPageList(read(rel))
            expect(real.cardVFor).toBe(0)
            expect(real.styleLines).toBeLessThanOrEqual(5)
        }
    })

    it('三张页面不含 mock/静态演示数据回落；共享壳层与适配器无 mock 数据源', () => {
        for (const rel of [MEMBER_PAGE, SUPPLIER_PAGE, ORDER_PAGE, 'src/zxform/lists/member-list.ts', 'src/zxform/lists/supplier-list.ts', 'src/zxform/lists/order-center-list.ts', SHELL]) {
            const src = read(rel)
            expect(src, `${rel} 不得出现 mock 数据回落`).not.toMatch(/mockOrders|mockMembers|mockSuppliers|演示订单|静态演示|fakeData/i)
        }
        // 页面无硬编码记录数组
        for (const rel of [MEMBER_PAGE, SUPPLIER_PAGE, ORDER_PAGE]) {
            expect(read(rel)).not.toMatch(/\[\s*\{\s*id:\s*\d+\s*,[^\]]*name:/)
        }
    })
})

describe('三张核心列表·领域适配器与真实 API 参数', () => {
    it('会员：GET /store/members/manage page/pageSize/keyword + 真实 total/stats；客户类型客户端过滤；汇总只取真实 stats', async () => {
        h.get.mockResolvedValue({
            records: [
                { id: 1, name: '', nickname: '张老板', mobile: '13800000000', customerType: 'wholesale', points: '120', totalConsume: '200.5', status: 1, contact: '张', balance: 50, province: '广东', city: '深圳', address: '南山' },
                { id: 2, name: '李四', mobile: '13900000000', customerType: 'RETAIL', points: 8, totalConsume: 0, status: 0 },
            ],
            total: 25,
            stats: { totalMembers: 25, activeRate: 40, wholesaleCount: 2, retailCount: 23, balanceSum: 100 },
        })
        const res = await memberListAdapter.fetchPage({ page: 2, pageSize: 20, keyword: '张', filter: 'all' })
        expect(h.get).toHaveBeenCalledWith('/store/members/manage', { page: 2, pageSize: 20, keyword: '张' })
        expect(res.total).toBe(25)
        expect(res.records).toHaveLength(2)
        const first = res.records[0]
        expect(first.name).toBe('张老板')
        expect(first.totalConsume).toBe(200.5)
        expect(first.addressText).toBe('广东深圳南山')
        expect(memberListAdapter.filterRecord!(first, 'WHOLESALE')).toBe(true)
        expect(memberListAdapter.filterRecord!(first, 'RETAIL')).toBe(false)
        expect(memberListAdapter.filterRecord!(first, 'all')).toBe(true)
        const summary = memberSummary(res.stats)
        expect(summary.map((s) => s.value)).toEqual(expect.arrayContaining(['25 人', '40%', '2 家', '23 人', '¥100.00']))
        // stats 缺失不伪造 0
        expect(memberSummary(null)).toEqual([])
        expect(memberSummary({})).not.toContainEqual(expect.objectContaining({ value: '0 家' }))
        // 等级名称真实依赖会员等级数据
        const levels = [
            { id: 0, name: '普通会员', status: 'active', minPoints: 0 },
            { id: 1, name: '银卡', status: 'active', minPoints: 100 },
        ] as any
        const card = buildMemberCard(first, levels)
        expect(card.badge?.text).toBe('批发客户')
        expect(card.tags?.some((t) => t.text === '批发客户' || t.text === '零售客户')).toBe(false)
        expect(card.tags?.some((t) => t.text === '余额 ¥50.00' && t.tone === 'warning')).toBe(true)
        expect(card.metrics?.map((m) => `${m.label}:${m.value}`)).toEqual(['积分:120', '储值余额:¥50.00', '累计消费:¥200.50'])
        const retail = res.records[1]
        expect(retail.status).toBe(0)
        const retailCard = buildMemberCard(retail, levels)
        expect(retailCard.badge?.text).toBe('普通会员')
        expect(retailCard.tags?.some((t) => t.text === '批发客户' || t.text === '零售客户')).toBe(false)
        expect(retailCard.tags?.some((t) => t.text === '已冻结' && t.tone === 'danger')).toBe(true)
        memberListAdapter.onCardTap?.(first)
        expect(h.nav[h.nav.length - 1]?.url).toBe('/pages-sub/marketing/member/member-detail?id=1')
        expect(memberListTabs.map((t) => t.key)).toEqual(['all', 'WHOLESALE', 'RETAIL'])
    })

    it('供应商：supplierApi.getList 按页/关键词/合作状态真实请求（不再 pageSize=500 全量），total/noMore 用真实 total；汇总含真实合作中总数', async () => {
        h.supplierGetList.mockImplementation(async (q: any) => {
            if (q.status === '1' && q.pageSize === 1) return { records: [], total: 8 }
            if (q.status === '1') return { records: [{ id: 1, name: '酒商A', status: 1 }], total: 8 }
            return { records: [{ id: 1, name: '酒商A', status: 1 }, { id: 2, name: '酒商B', status: 0 }], total: 30 }
        })
        const filtered = await supplierListAdapter.fetchPage({ page: 2, pageSize: 20, keyword: '酒', filter: '1' })
        expect(h.supplierGetList).toHaveBeenCalledTimes(1)
        expect(h.supplierGetList).toHaveBeenCalledWith({ page: 2, pageSize: 20, keyword: '酒', status: '1' })
        expect(filtered.total).toBe(8)
        expect(filtered.stats?.onTotal).toBe(8)
        expect(h.supplierGetList.mock.calls.every((c: any[]) => c[0].pageSize !== 500)).toBe(true)

        h.supplierGetList.mockClear()
        const all = await supplierListAdapter.fetchPage({ page: 1, pageSize: 20, keyword: '', filter: 'all' })
        expect(h.supplierGetList).toHaveBeenNthCalledWith(1, { page: 1, pageSize: 20, keyword: undefined, status: undefined })
        expect(h.supplierGetList).toHaveBeenNthCalledWith(2, { page: 1, pageSize: 1, status: '1' })
        expect(all.total).toBe(30)
        expect(all.stats?.onTotal).toBe(8)

        const rows = all.records as any[]
        const sum = supplierSummary(rows, all.total, all.stats)
        expect(sum.find((s) => s.label === '合作中供应商')?.value).toBe('8 家')
        expect(sum.find((s) => s.label === '当前筛选总数')?.value).toBe('30 条')
        // 无真实 stats 不伪造汇总
        expect(supplierSummary([], null, null)).toEqual([])

        const card = buildSupplierCard({
            id: 7, name: '陈氏酒业', supplierCode: 'S007', supplyType: '酒水', contactPerson: '陈志明', contactMobile: '13802345678',
            status: 1, settlementType: 'MONTHLY', settlementDay: 30, creditLevel: 'A', unpaidTotal: 1000, totalPurchase: 5000,
            lastPurchase: '2026-12-01T00:00:00.000Z',
        } as any)
        expect(card.badge).toEqual({ text: '合作中', tone: 'success' })
        expect(card.tags?.some((t) => t.text === '账期30天')).toBe(true)
        expect(card.tags?.some((t) => t.text === '应付 ¥1,000.00')).toBe(true)
        expect(card.metrics?.map((m) => m.value)).toEqual(['5,000.00', '月结30天', '2026-12-01'])
        expect(supplierListTabs.map((t) => t.key)).toEqual(['all', '1', '0'])
    })

    it('订单中心：ordersApi.list 真实 page/pageSize/keyword/status + ordersApi.stats 真实状态计数；状态值对齐后端枚举', async () => {
        h.orderList.mockResolvedValue({
            list: [
                { orderNo: 'SO-1', customerName: '张三', status: 'PENDING', statusLabel: '待处理', totalAmount: 12.3, itemCount: 2, channel: '门店', createdAt: '2026-12-20 10:00:00', items: [] },
                { orderNo: 'SO-2', customerName: '李四', status: 'COMPLETED', statusLabel: '已完成', totalAmount: 99, itemCount: 1, channel: '小程序', createdAt: '2026-12-19 10:00:00', items: [] },
            ],
            total: 5,
        })
        h.orderStats.mockResolvedValue([
            { status: 'PENDING_PAYMENT', count: 2 },
            { status: 'COMPLETED', count: 3 },
        ])
        const res = await orderCenterAdapter.fetchPage({ page: 2, pageSize: 20, keyword: 'SO', filter: 'PENDING_PAYMENT' })
        expect(h.orderList).toHaveBeenCalledWith({ page: 2, pageSize: 20, keyword: 'SO', status: 'PENDING_PAYMENT' })
        expect(h.orderStats).toHaveBeenCalledTimes(1)
        expect(res.total).toBe(5)
        expect(res.stats?.statusCounts).toHaveLength(2)
        const summary = orderSummary(res.stats)
        expect(summary).toEqual(expect.arrayContaining([
            expect.objectContaining({ label: '订单总数', value: '5 单' }),
            expect.objectContaining({ label: '待付款', value: '2 单' }),
            expect.objectContaining({ label: '已完成', value: '3 单' }),
        ]))
        // 未返回的状态不补假 0
        expect(summary.some((s) => s.label === '待处理')).toBe(false)
        expect(orderSummary(null)).toEqual([])
        // 后端真实状态枚举（旧 pending_pay 等值不再使用）
        const keys = orderCenterTabs.map((t) => t.key)
        expect(keys).toEqual(['all', 'PENDING_PAYMENT', 'PENDING', 'ACCEPTED', 'DELIVERING', 'COMPLETED', 'CANCELLED', 'REFUNDED'])
        expect(keys).not.toContain('pending_pay')
        expect(keys).not.toContain('aftersale')

        const pendingCard = buildOrderCard({
            orderNo: 'SO-1', customerName: '张三', status: 'PENDING', statusLabel: '待处理', totalAmount: 12.3,
            itemCount: 2, channel: '门店', createdAt: '2026-12-20 10:00:00', items: [],
        } as any)
        expect(pendingCard.badge).toEqual({ text: '待处理', tone: 'primary' })
        expect(pendingCard.fields?.find((f) => f.label === '订单金额')?.value).toBe('¥12.30')
        expect(pendingCard.fields?.find((f) => f.label === '商品数')?.value).toBe('2 种')
        expect(pendingCard.actions?.map((a) => a.key)).toEqual(['detail', 'process'])
        const doneCard = buildOrderCard({
            orderNo: 'SO-2', customerName: '李四', status: 'COMPLETED', statusLabel: '已完成', totalAmount: 99,
            itemCount: 1, channel: '小程序', createdAt: '2026-12-19 10:00:00', items: [],
        } as any)
        expect(doneCard.actions?.map((a) => a.key)).toEqual(['detail'])
        orderCenterAdapter.onAction?.({ orderNo: 'SO-1' } as any, 'process')
        expect(h.nav[h.nav.length - 1]?.url).toContain('/pages/orders/order-detail?orderNo=SO-1&action=process')
    })
})

describe('门2返工 R1 · 会员等级按次解析（无跨租户可复用缓存）', () => {
    const level = (id: number, name: string, minPoints: number) => ({ id, name, levelName: name, minPoints, maxPoints: 100000, discountRate: 1, status: 'active' })
    const memberPage = (id: number, name: string, points: number) => ({
        records: [{ id, name, mobile: '13800000000', customerType: 'RETAIL', points, totalConsume: 0, status: 1 }],
        total: 1,
    })

    it('R1 切换到租户 B 必须重新请求等级，并只使用 B 的等级名称（不沿用 A 的等级）', async () => {
        h.memberLevelList.mockResolvedValueOnce({ list: [level(1, '甲租户·银卡', 100), level(2, '甲租户·普通', 0)] })
        h.get.mockResolvedValueOnce(memberPage(1, '甲会员', 250))
        const listA = useZxRecordList(memberListAdapter, { pageSize: 20 })
        await listA.load(true)
        expect(h.memberLevelList).toHaveBeenCalledTimes(1)
        expect(h.memberLevelList).toHaveBeenCalledWith({ page: 1, pageSize: 100 })
        expect(listA.cards.value[0].badge?.text).toBe('甲租户·银卡')

        // 同一 JS 进程 / 同一模块实例内切换到租户 B（新页面实例）：必须按 B 的会话重新请求等级
        h.memberLevelList.mockResolvedValueOnce({ list: [level(3, '乙租户·钻石', 100), level(4, '乙租户·普通', 0)] })
        h.get.mockResolvedValueOnce(memberPage(2, '乙会员', 250))
        const listB = useZxRecordList(memberListAdapter, { pageSize: 20 })
        await listB.load(true)
        expect(h.memberLevelList).toHaveBeenCalledTimes(2)
        expect(listB.cards.value[0].badge?.text).toBe('乙租户·钻石')
        expect(listB.cards.value.map((c) => c.badge?.text)).not.toContain('甲租户·银卡')
    })

    it('R1 同租户刷新重新请求等级：等级名称变更后列表刷新即更新，不永久缓存', async () => {
        h.memberLevelList.mockResolvedValueOnce({ list: [level(1, '旧等级名称', 0)] })
        h.get.mockResolvedValueOnce(memberPage(1, '会员', 120))
        const list = useZxRecordList(memberListAdapter, { pageSize: 20 })
        await list.load(true)
        expect(list.cards.value[0].badge?.text).toBe('旧等级名称')

        h.memberLevelList.mockResolvedValueOnce({ list: [level(1, '新等级名称', 0)] })
        h.get.mockResolvedValueOnce(memberPage(1, '会员', 120))
        await list.refreshOnShow()
        expect(h.memberLevelList).toHaveBeenCalledTimes(2)
        expect(list.cards.value[0].badge?.text).toBe('新等级名称')
    })

    it('R1 等级接口失败回退通用等级，不沿用上一次/上一租户等级；列表仍正常展示，恢复后重新取到等级', async () => {
        h.memberLevelList.mockResolvedValueOnce({ list: [level(1, '甲租户·专属等级', 0)] })
        h.get.mockResolvedValueOnce(memberPage(1, '会员', 120))
        const list = useZxRecordList(memberListAdapter, { pageSize: 20 })
        await list.load(true)
        expect(list.cards.value[0].badge?.text).toBe('甲租户·专属等级')

        h.memberLevelList.mockRejectedValueOnce(Object.assign(new Error('等级接口失败，注入 500'), { statusCode: 500 }))
        h.get.mockResolvedValueOnce(memberPage(2, '乙会员', 120))
        await list.reload()
        expect(h.memberLevelList).toHaveBeenCalledTimes(2)
        expect(list.snapshot().listLoadError).toBeNull()
        expect(list.snapshot().rows).toHaveLength(1)
        expect(list.cards.value[0].badge?.text).toBe('零售普通')
        expect(list.cards.value.map((c) => c.badge?.text)).not.toContain('甲租户·专属等级')

        h.memberLevelList.mockResolvedValueOnce({ list: [level(2, '乙租户·新等级', 0)] })
        h.get.mockResolvedValueOnce(memberPage(2, '乙会员', 120))
        await list.reload()
        expect(list.cards.value[0].badge?.text).toBe('乙租户·新等级')
    })

    it('R1 等级解析只挂在本次响应记录上：旧记录对象不带可复用的等级全局状态', async () => {
        h.memberLevelList.mockResolvedValueOnce({ list: [level(1, '仅 A 可见的等级', 0)] })
        h.get.mockResolvedValueOnce(memberPage(1, '甲会员', 120))
        const resA = await memberListAdapter.fetchPage({ page: 1, pageSize: 20, keyword: '', filter: 'all' })
        expect(memberListAdapter.toCard(resA.records[0]).badge?.text).toBe('仅 A 可见的等级')
        // B 请求失败（空等级集）时：B 自己的记录没有等级 → 通用等级；不会读取 A 记录或模块级残留
        h.memberLevelList.mockRejectedValueOnce(new Error('等级接口不可用'))
        h.get.mockResolvedValueOnce(memberPage(2, '乙会员', 120))
        const resB = await memberListAdapter.fetchPage({ page: 1, pageSize: 20, keyword: '', filter: 'all' })
        expect(memberListAdapter.toCard(resB.records[0]).badge?.text).toBe('零售普通')
        expect(memberListAdapter.toCard(resB.records[0]).badge?.text).not.toBe('仅 A 可见的等级')
    })
})

describe('统一记录列表状态机（加载/空/错/超时/无权限/重试/分页/筛选/刷新）', () => {
    function recordAdapter(overrides: Partial<ZxRecordListAdapter<{ id: number }>> = {}): ZxRecordListAdapter<{ id: number }> {
        return {
            fetchPage: async () => ({ records: [], total: 0 }),
            toCard: (r) => ({ key: r.id, title: `记录${r.id}` }),
            ...overrides,
        }
    }

    it('真实分页/加载更多：按真实 total 判 noMore，加载更多带同一关键词/筛选并追加；结束后不再请求', async () => {
        const calls: any[] = []
        const adapter = recordAdapter({
            async fetchPage(q) {
                calls.push(q)
                if (q.page === 1) return { records: [{ id: 1 }, { id: 2 }], total: 3 }
                return { records: [{ id: 3 }], total: 3 }
            },
        })
        const list = useZxRecordList(adapter, { pageSize: 2 })
        await list.load(true)
        let s = list.snapshot()
        expect(s.rows).toHaveLength(2)
        expect(s.total).toBe(3)
        expect(s.noMore).toBe(false)
        expect(s.page).toBe(2)
        expect(list.cards.value.map((c) => c.title)).toEqual(['记录1', '记录2'])
        await list.onLoadMore()
        s = list.snapshot()
        expect(s.rows).toHaveLength(3)
        expect(s.noMore).toBe(true)
        expect(s.page).toBe(3)
        expect(calls[1]).toMatchObject({ page: 2, pageSize: 2 })
        await list.onLoadMore()
        expect(calls).toHaveLength(2)
    })

    it('接口失败不被吞成空列表：进入错误态并保留真实错误，重试成功后恢复；403 为无权限态，timeout 为超时态', async () => {
        let fail = true
        const adapter = recordAdapter({
            async fetchPage() {
                if (fail) throw Object.assign(new Error('后端错误：列表查询失败'), { statusCode: 500 })
                return { records: [{ id: 9 }], total: 1 }
            },
            errorText: '列表加载失败，请重试',
            forbiddenText: '当前账号无权限查看该列表',
        })
        const list = useZxRecordList(adapter)
        await list.load(true)
        let s = list.snapshot()
        expect(s.listLoadError).toEqual({ kind: 'server', message: '后端错误：列表查询失败' })
        expect(s.rows).toHaveLength(0)
        expect(list.errorTitle.value).toBe('列表加载失败，请重试')
        fail = false
        await list.retryLoadList()
        s = list.snapshot()
        expect(s.listLoadError).toBeNull()
        expect(s.rows).toHaveLength(1)

        const forbidden = useZxRecordList(recordAdapter({ async fetchPage() { throw Object.assign(new Error('无权限'), { statusCode: 403 }) }, forbiddenText: '当前账号无权限查看该列表' }))
        await forbidden.load(true)
        expect(forbidden.snapshot().listLoadError?.kind).toBe('forbidden')
        expect(forbidden.errorTitle.value).toBe('当前账号无权限查看该列表')

        const timeout = useZxRecordList(recordAdapter({ async fetchPage() { throw Object.assign(new Error('请求超时'), { kind: 'timeout' }) }, timeoutText: '请求超时，请点击重试' }))
        await timeout.load(true)
        expect(timeout.snapshot().listLoadError?.kind).toBe('timeout')
        expect(timeout.snapshot().listLoadError?.message).toBe('请求超时')
    })

    it('关键词走真实请求；客户端筛选（会员类型）不重新请求，服务端筛选重新请求；清空搜索重置 keyword', async () => {
        const calls: any[] = []
        const clientAdapter = recordAdapter({
            async fetchPage(q) { calls.push(q); return { records: [{ id: 1 }, { id: 2 }], total: 2 } },
            filterRecord: (r, f) => f === 'all' || (f === 'one' && r.id === 1),
        })
        const list = useZxRecordList(clientAdapter)
        await list.load(true)
        list.keyword.value = '张'
        await list.reload()
        expect(calls[calls.length - 1].keyword).toBe('张')
        await list.setFilter('one')
        expect(calls).toHaveLength(2)
        expect(list.snapshot().filteredCount).toBe(1)
        await list.clearSearch()
        expect(list.keyword.value).toBe('')
        expect(calls[calls.length - 1].keyword).toBe('')

        const serverCalls: any[] = []
        const serverAdapter = recordAdapter({
            async fetchPage(q) { serverCalls.push(q); return { records: [{ id: 1 }], total: 1 } },
        })
        const serverList = useZxRecordList(serverAdapter)
        await serverList.load(true)
        await serverList.setFilter('WHOLESALE')
        expect(serverCalls).toHaveLength(2)
        expect(serverCalls[1].filter).toBe('WHOLESALE')
    })

    it('空结果：无错误且无记录 → 空态（不伪造错误）；刷新 onShow 重新取数', async () => {
        let n = 0
        const adapter = recordAdapter({
            async fetchPage() { n += 1; return { records: [], total: 0 } },
        })
        const list = useZxRecordList(adapter)
        await list.load(true)
        let s = list.snapshot()
        expect(s.listLoadError).toBeNull()
        expect(s.rows).toHaveLength(0)
        expect(s.noMore).toBe(true)
        await list.refreshOnShow()
        expect(n).toBe(2)
    })

    it('R2 首屏客户端筛选 0 匹配、total>rows.length、noMore=false：仍可加载下一页并在后续页出现匹配', async () => {
        const page1 = Array.from({ length: 20 }, (_, i) => ({ id: i + 1, type: 'RETAIL' }))
        const page2 = Array.from({ length: 5 }, (_, i) => ({ id: 21 + i, type: 'WHOLESALE' }))
        const calls: any[] = []
        const adapter = recordAdapter({
            async fetchPage(q) {
                calls.push(q)
                return { records: q.page === 1 ? page1 : page2, total: 25 }
            },
            toCard: (r: any) => ({ key: r.id, title: `记录${r.id}` }),
            filterRecord: (r: any, f: string) => f === 'all' || r.type === f,
        })
        const list = useZxRecordList(adapter, { pageSize: 20 })
        await list.load(true)
        await list.setFilter('WHOLESALE')
        let s = list.snapshot()
        expect(calls).toHaveLength(1)
        expect(s.activeFilter).toBe('WHOLESALE')
        expect(s.filteredCount).toBe(0)
        expect(list.cards.value).toHaveLength(0)
        expect(s.rows).toHaveLength(20)
        expect(s.total).toBe(25)
        expect(s.noMore).toBe(false)
        expect(s.page).toBe(2)
        expect(s.listLoadError).toBeNull()

        await list.onLoadMore()
        s = list.snapshot()
        expect(calls).toHaveLength(2)
        expect(calls[1]).toMatchObject({ page: 2, pageSize: 20, filter: 'WHOLESALE' })
        expect(s.rows).toHaveLength(25)
        expect(s.filteredCount).toBe(5)
        expect(list.cards.value.map((c) => c.title)).toEqual(['记录21', '记录22', '记录23', '记录24', '记录25'])
        expect(s.noMore).toBe(true)
        expect(s.total).toBe(25)
    })

    it('R2 加载更多失败保留已加载记录与筛选；重试只重试下一页，不清空列表不重置筛选', async () => {
        const page1 = Array.from({ length: 20 }, (_, i) => ({ id: i + 1, type: 'RETAIL' }))
        const page2 = Array.from({ length: 5 }, (_, i) => ({ id: 21 + i, type: 'WHOLESALE' }))
        let page2Attempts = 0
        const calls: any[] = []
        const adapter = recordAdapter({
            async fetchPage(q) {
                calls.push(q)
                if (q.page === 1) return { records: page1, total: 25 }
                page2Attempts += 1
                if (page2Attempts === 1) throw Object.assign(new Error('下一页暂时失败：注入 500'), { statusCode: 500 })
                return { records: page2, total: 25 }
            },
            toCard: (r: any) => ({ key: r.id, title: `记录${r.id}` }),
            filterRecord: (r: any, f: string) => f === 'all' || r.type === f,
            errorText: '列表加载失败，请重试',
        })
        const list = useZxRecordList(adapter, { pageSize: 20 })
        await list.load(true)
        await list.setFilter('WHOLESALE')
        await list.onLoadMore()
        let s = list.snapshot()
        expect(s.listLoadError?.message).toBe('下一页暂时失败：注入 500')
        expect(s.rows).toHaveLength(20)
        expect(s.filteredCount).toBe(0)
        expect(s.noMore).toBe(false)
        expect(s.page).toBe(2)
        expect(s.activeFilter).toBe('WHOLESALE')

        await list.retryLoadMore()
        s = list.snapshot()
        expect(calls.map((c) => c.page)).toEqual([1, 2, 2])
        expect(s.listLoadError).toBeNull()
        expect(s.rows).toHaveLength(25)
        expect(s.filteredCount).toBe(5)
        expect(s.noMore).toBe(true)
        expect(list.cards.value).toHaveLength(5)
    })

    it('发布前修复 R1：refreshOnShow 在途保留已加载记录（scroll-view 保持挂载），成功后替换；失败才清空进入整页错误', async () => {
        let release: (value: any) => void = () => {}
        let mode: 'initial' | 'pending' | 'fail' = 'initial'
        const adapter = recordAdapter({
            async fetchPage() {
                if (mode === 'initial') return { records: [{ id: 1 }, { id: 2 }], total: 2 }
                if (mode === 'fail') throw Object.assign(new Error('刷新失败：注入 500'), { statusCode: 500 })
                return await new Promise((resolve) => { release = resolve })
            },
            errorText: '列表加载失败，请重试',
        })
        const list = useZxRecordList(adapter)
        await list.load(true)
        expect(list.snapshot().rows).toHaveLength(2)

        mode = 'pending'
        const pending = list.refreshOnShow() as Promise<void>
        // 关键断言：返回刷新请求在途时 rows 仍 > 0（模板 v-else-if="rows.length > 0" 不会卸载 scroll-view）
        expect(list.snapshot().loading).toBe(true)
        expect(list.snapshot().rows.map((r: any) => r.id)).toEqual([1, 2])
        release({ records: [{ id: 3 }, { id: 4 }, { id: 5 }], total: 3 })
        await pending
        expect(list.snapshot().loading).toBe(false)
        expect(list.snapshot().rows.map((r: any) => r.id)).toEqual([3, 4, 5])
        expect(list.snapshot().total).toBe(3)

        mode = 'fail'
        await list.refreshOnShow()
        expect(list.snapshot().rows).toHaveLength(0)
        expect(list.snapshot().listLoadError?.message).toBe('刷新失败：注入 500')
        expect(list.snapshot().page).toBe(1)
    })
})

describe('门2返工 R2 · 已加载页筛选 0 匹配时的共享壳层渲染契约', () => {
    it('R2 筛选 0 匹配但仍有下一页时：保留 scroll-view 与可点击继续加载入口，不显示完整空态', () => {
        const shell = read(SHELL)
        const template = shell.slice(shell.indexOf('<template>'), shell.lastIndexOf('</template>'))
        // 列表主体按「已加载记录数」渲染，不能按 filtered.length 隐藏（否则 @scrolltolower/加载更多入口一起消失）
        expect(template).toContain('v-else-if="rows.length > 0"')
        expect(template).not.toContain('v-else-if="filtered.length > 0"')
        expect(template).toContain('@scrolltolower="onLoadMore"')
        // 列表内明确的已加载口径提示 + 可点击的继续加载入口（不把已加载页无匹配说成完整结果）
        expect(template).toContain('zrl-filter-empty')
        expect(template).toContain("'已加载 ' + rows.length + ' 条中暂无符合筛选条件的记录，可继续加载更多'")
        expect(template).toContain('@tap="onLoadMore"')
        expect(template).toContain("filtered.length === 0 ? '继续加载更多' : '上拉或点击加载更多'")
        // 整页空态/错误态只在未加载到任何记录时出现；已加载后筛选无匹配仍在列表内处理
        expect(template).toContain('v-if="!loading && !listLoadError && rows.length === 0"')
        expect(template).not.toContain('v-if="!loading && !listLoadError && filtered.length === 0"')
        expect(template).toContain('v-if="!loading && listLoadError && rows.length === 0"')
        expect(template.indexOf('list-error')).toBeLessThan(template.indexOf('empty-state'))
        // 加载更多失败只重试下一页，不触发整表重置
        expect(template).toContain('@tap="retryLoadMore"')
    })
})

describe('发布前修复 R1 · 返回刷新不卸载共享列表 shell（uni-h5 scroll-view 激活恢复）', () => {
    it('refreshOnShow 走 preserveRows 在途保留行路径；模板仍在 rows.length>0 时渲染 scroll-view 且失败不被吞', () => {
        const src = read('src/components/zx-record-list/useZxRecordList.ts')
        expect(src).toMatch(/refreshOnShow[\s\S]*load\(true,\s*\{\s*preserveRows:\s*true\s*\}\)/)
        expect(src).toMatch(/if \(reset && !options\.preserveRows\)/)
        // 失败路径仍清空记录并进入错误态（不是吞错/屏蔽）
        const catchBlock = src.slice(src.indexOf('} catch (err: any) {'))
        expect(catchBlock).toMatch(/if \(reset\) \{\s*\/\/[^\n]*\n\s*rows\.value = \[\]/)
        const shell = read(SHELL)
        expect(shell).toContain('v-else-if="rows.length > 0"')
        expect(shell).toContain('@scrolltolower="onLoadMore"')
    })
})

describe('统一格式化与无 mock 边界', () => {
    it('金额/数量统一走全局小数位（price_decimal_places / quantity_decimal_places），缺失值不显示 ¥0', () => {
        businessSettingsState.price_decimal_places = '2'
        businessSettingsState.quantity_decimal_places = '2'
        expect(zxMoneySymbol(12.3)).toBe('¥12.30')
        expect(zxMoney(12.3)).toBe('12.30')
        expect(zxQty(2)).toBe('2.00')
        businessSettingsState.price_decimal_places = '0'
        expect(zxMoneySymbol(12.3)).toBe('¥12')
        businessSettingsState.price_decimal_places = 'auto'
        expect(zxMoneySymbol(12.3)).toBe('¥12.3')
        expect(zxMoneySymbol(null)).toBe('暂无数据')
        expect(zxMoney(undefined)).toBe('暂无数据')
        expect(zxQty(undefined)).toBe('0')
    })

    it('三页与共享壳层明确标注数据边界为真实在线数据（不宣称离线可用）', () => {
        for (const rel of [MEMBER_PAGE, SUPPLIER_PAGE, ORDER_PAGE]) {
            expect(read(rel)).toContain('data-boundary="真实在线数据"')
        }
        expect(read(SHELL)).toContain('数据来源：{{ dataBoundary }}')
    })

    it('会员详情批发客户不重复渲染同名等级徽标与客户类型徽标', () => {
        const detail = read('src/pages-sub/marketing/member/member-detail.vue')
        expect(detail).toContain('v-if="currentLevelName !== typeLabel"')
        expect(detail).toContain('class="ty-badge"')
    })
})
