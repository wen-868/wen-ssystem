/**
 * 统一记录列表状态机（MS-MOB-ZXFORM-CORE-LISTS-01）
 *
 * 首载骨架 / 真实分页加载更多 / 空态 / 错误态 / 超时重试 / 无权限态 / 刷新：
 * 三张列表共用同一份状态机；adapter 只负责真实取数与领域字段映射。
 * 关键红线：
 *  - fetchPage 抛错 → 进入错误态并保留真实错误信息，不吞成空列表、不回落静态 mock；
 *  - 分页：真实 total 判定 noMore；total 为 null 时按「本页数量 < pageSize」判定；
 *  - 不伪造 total/汇总：stats 只来自真实接口返回，缺失即不展示假 0。
 */
import { computed, ref, type ComputedRef, type Ref } from 'vue'
import {
    classifyListError,
    type ZxRecordCard,
    type ZxRecordListAdapter,
    type ZxRecordListError,
} from './types'

export interface ZxRecordCardView extends ZxRecordCard {
    __raw: any
}

export interface UseZxRecordListOptions {
    pageSize?: number
    initialFilter?: string
}

export function useZxRecordList<T = any>(adapter: ZxRecordListAdapter<T>, options: UseZxRecordListOptions = {}) {
    const pageSize = options.pageSize ?? 20
    const rows = ref<T[]>([]) as Ref<T[]>
    const total = ref<number | null>(null)
    const stats = ref<Record<string, any> | null>(null)
    const keyword = ref('')
    const activeFilter = ref(options.initialFilter ?? 'all')
    const loading = ref(false)
    const loadingMore = ref(false)
    const noMore = ref(false)
    const listLoadError = ref<ZxRecordListError | null>(null)
    const page = ref(1)
    const loadedOnce = ref(false)

    const filtered = computed<T[]>(() => {
        if (adapter.filterRecord) return rows.value.filter((r) => adapter.filterRecord!(r, activeFilter.value))
        return rows.value
    })
    const cards = computed<ZxRecordCardView[]>(() =>
        filtered.value.map((r) => ({ ...adapter.toCard(r), __raw: r })),
    )
    const summaryItems = computed(() =>
        adapter.summary ? adapter.summary({ records: rows.value, total: total.value, stats: stats.value }) : [],
    )
    const errorTitle = computed(() =>
        listLoadError.value?.kind === 'forbidden'
            ? adapter.forbiddenText || '当前账号无权限查看'
            : adapter.errorText || '数据加载失败，请重试',
    )

    async function load(reset = false): Promise<void> {
        if (loading.value) return
        const targetPage = reset ? 1 : page.value
        if (reset) {
            rows.value = []
            total.value = null
            stats.value = null
            noMore.value = false
            listLoadError.value = null
            page.value = 1
        }
        loading.value = true
        if (!reset) loadingMore.value = true
        try {
            const res = await adapter.fetchPage({
                page: targetPage,
                pageSize,
                keyword: keyword.value.trim(),
                filter: activeFilter.value,
            })
            const pageRows = Array.isArray(res?.records) ? res.records : []
            const nextRows = reset ? pageRows : rows.value.concat(pageRows)
            rows.value = nextRows
            total.value = typeof res?.total === 'number' && Number.isFinite(res.total) ? res.total : null
            stats.value = res?.stats ?? null
            noMore.value = pageRows.length < pageSize || (total.value !== null && nextRows.length >= total.value)
            page.value = targetPage + 1
            listLoadError.value = null
            loadedOnce.value = true
        } catch (err: any) {
            listLoadError.value = classifyListError(err, adapter)
            if (reset) {
                rows.value = []
                total.value = null
                stats.value = null
                noMore.value = false
            }
            if (typeof uni !== 'undefined') {
                try { uni.showToast({ title: listLoadError.value.message, icon: 'none' }) } catch { /* 测试环境无 uni */ }
            }
        } finally {
            loading.value = false
            loadingMore.value = false
        }
    }

    function reload(): Promise<void> {
        return load(true)
    }

    function retryLoadList(): Promise<void> {
        if (loading.value) return Promise.resolve()
        listLoadError.value = null
        return load(true)
    }

    /** 加载更多失败后只重试下一页，不清空已加载记录、不重置关键词/筛选 */
    function retryLoadMore(): Promise<void> | void {
        if (loading.value || loadingMore.value || noMore.value) return
        listLoadError.value = null
        return load(false)
    }

    function clearSearch(): Promise<void> {
        keyword.value = ''
        return load(true)
    }

    function setFilter(key: string): Promise<void> | void {
        if (activeFilter.value === key) return
        activeFilter.value = key
        // 接口不支持该筛选时（adapter 未提供客户端 filterRecord），按服务端筛选重新取数
        if (!adapter.filterRecord) return load(true)
    }

    function onLoadMore(): Promise<void> | void {
        if (loading.value || loadingMore.value || noMore.value || listLoadError.value) return
        return load(false)
    }

    function refreshOnShow(): Promise<void> | void {
        if (!loadedOnce.value || loading.value) return
        return load(true)
    }

    /** 仅测试/外部刷新使用：读取当前真实状态快照 */
    function snapshot() {
        return {
            rows: rows.value,
            total: total.value,
            stats: stats.value,
            keyword: keyword.value,
            activeFilter: activeFilter.value,
            loading: loading.value,
            loadingMore: loadingMore.value,
            noMore: noMore.value,
            listLoadError: listLoadError.value,
            page: page.value,
            filteredCount: filtered.value.length,
        }
    }

    return {
        rows,
        total,
        stats,
        keyword,
        activeFilter,
        loading,
        loadingMore,
        noMore,
        listLoadError,
        page,
        loadedOnce,
        filtered,
        cards,
        summaryItems,
        errorTitle,
        load,
        reload,
        retryLoadList,
        retryLoadMore,
        clearSearch,
        setFilter,
        onLoadMore,
        refreshOnShow,
        snapshot,
    } as {
        rows: Ref<T[]>
        total: Ref<number | null>
        stats: Ref<Record<string, any> | null>
        keyword: Ref<string>
        activeFilter: Ref<string>
        loading: Ref<boolean>
        loadingMore: Ref<boolean>
        noMore: Ref<boolean>
        listLoadError: Ref<ZxRecordListError | null>
        page: Ref<number>
        loadedOnce: Ref<boolean>
        filtered: ComputedRef<T[]>
        cards: ComputedRef<ZxRecordCardView[]>
        summaryItems: ComputedRef<Array<{ label: string; value: string; tone?: string }>>
        errorTitle: ComputedRef<string>
        load: (reset?: boolean) => Promise<void>
        reload: () => Promise<void>
        retryLoadList: () => Promise<void>
        retryLoadMore: () => Promise<void> | void
        clearSearch: () => Promise<void>
        setFilter: (key: string) => Promise<void> | void
        onLoadMore: () => Promise<void> | void
        refreshOnShow: () => Promise<void> | void
        snapshot: () => Record<string, any>
    }
}
