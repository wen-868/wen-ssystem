<template>
  <view class="zrl-page">
    <page-header :title="title" @back="goBack">
      <template #right>
        <slot name="actions" />
      </template>
    </page-header>

    <!-- 搜索区（共享一份搜索壳） -->
    <view class="zrl-search-bar">
      <view class="zrl-search-input-wrap">
        <image class="zrl-search-icon" src="/static/icons/ic/search.svg" mode="aspectFit" />
        <input
          class="zrl-search-input"
          v-model="keyword"
          type="text"
          :placeholder="searchPlaceholder"
          confirm-type="search"
          @confirm="onSearch"
        />
        <image
          v-if="keyword"
          class="zrl-search-clear"
          src="/static/icons/ic/clear.svg"
          mode="aspectFit"
          @tap="onClear"
        />
      </view>
    </view>

    <!-- 筛选胶囊（真实支持范围由 adapter 的 tabs 给出） -->
    <view class="zrl-tabs" v-if="tabs && tabs.length">
      <view
        class="zrl-tab"
        v-for="t in tabs"
        :key="t.key"
        :class="{ 'zrl-tab--on': activeFilter === t.key }"
        @tap="onSetFilter(t.key)"
      >
        <text class="zrl-tab-text">{{ t.label }}</text>
      </view>
    </view>

    <!-- 数据边界标识仅在普通 H5 浏览器展示；App 混合容器内静默同步，不暴露在线/本地/云端字样。 -->
    <view class="zrl-boundary" v-if="showDataBoundary">
      <text class="zrl-boundary-text">数据来源：{{ dataBoundary }}</text>
    </view>

    <!-- 汇总卡（仅真实接口返回的汇总；无则隐藏，不伪造 0） -->
    <view class="zrl-summary" v-if="summaryItems.length">
      <view class="zrl-sum-card" v-for="(s, i) in summaryItems" :key="i">
        <text class="zrl-sum-label">{{ s.label }}</text>
        <text class="zrl-sum-value" :class="'zrl-tone--' + (s.tone || 'plain')">{{ s.value }}</text>
      </view>
    </view>

    <view class="zrl-section-title" v-if="sectionTitle">
      <text>{{ sectionTitle }}</text>
      <text class="zrl-total">{{ total !== null ? `共 ${total} 条` : '' }}</text>
    </view>

    <!-- 首次加载骨架 -->
    <view class="zrl-skeleton" v-if="loading && rows.length === 0">
      <view class="zrl-skeleton-card" v-for="n in 3" :key="n">
        <zx-skeleton width="100%" height="148rpx" radius="16rpx" />
      </view>
    </view>

    <!-- 列表 -->
    <scroll-view class="zrl-scroll" scroll-y v-else-if="rows.length > 0" :show-scrollbar="false" @scrolltolower="onLoadMore">
      <view class="zrl-card" v-for="c in cards" :key="c.key" @tap="onCardTap(c)">
        <view class="zrl-card-head">
          <view v-if="c.avatarText" class="zrl-avatar" :class="'zrl-avatar--' + (c.avatarTone || 'primary')">{{ c.avatarText }}</view>
          <view class="zrl-head-main">
            <view class="zrl-title-row">
              <text class="zrl-title">{{ c.title }}</text>
              <text v-if="c.badge" class="zrl-badge" :class="'zrl-badge--' + (c.badge.tone || 'primary')">{{ c.badge.text }}</text>
            </view>
            <text v-if="c.subtitle" class="zrl-subtitle">{{ c.subtitle }}</text>
            <text v-for="(m, mi) in (c.metaLines || [])" :key="mi" class="zrl-meta" :class="'zrl-tone--' + (m.tone || 'muted')">{{ m.text }}</text>
            <view class="zrl-tags" v-if="c.tags && c.tags.length">
              <text v-for="(t, ti) in c.tags" :key="ti" class="zrl-tag" :class="'zrl-tag--' + (t.tone || 'plain')">{{ t.text }}</text>
            </view>
          </view>
        </view>

        <view class="zrl-fields" v-if="c.fields && c.fields.length">
          <view class="zrl-field" v-for="(f, fi) in c.fields" :key="fi">
            <text class="zrl-field-label">{{ f.label }}</text>
            <text class="zrl-field-value" :class="'zrl-tone--' + (f.tone || 'plain')">{{ f.value }}</text>
          </view>
        </view>

        <view class="zrl-metrics" v-if="c.metrics && c.metrics.length">
          <view class="zrl-metric" v-for="(mm, mmi) in c.metrics" :key="mmi">
            <text class="zrl-metric-label">{{ mm.label }}</text>
            <text class="zrl-metric-value" :class="'zrl-tone--' + (mm.tone || 'plain')">{{ mm.value }}</text>
          </view>
        </view>

        <view class="zrl-actions" v-if="c.actions && c.actions.length">
          <view
            class="zrl-action"
            v-for="a in c.actions"
            :key="a.key"
            :class="{ 'zrl-action--primary': a.tone === 'primary' }"
            @tap.stop="onCardAction(c, a.key)"
          >
            <text class="zrl-action-text">{{ a.label }}</text>
          </view>
        </view>
      </view>

      <!-- 客户端筛选只作用于已加载记录：已加载页无匹配但仍有下一页时，不停留在“完整空结果”，保留可操作的继续加载入口 -->
      <view class="zrl-filter-empty" v-if="filtered.length === 0">
        <text class="zrl-filter-empty-text">{{ noMore ? '没有符合筛选条件的记录' : ('已加载 ' + rows.length + ' 条中暂无符合筛选条件的记录，可继续加载更多') }}</text>
      </view>

      <view class="zrl-more-error" v-if="listLoadError">
        <text class="zrl-more-error-text">加载更多失败：{{ listLoadError.message }}</text>
        <view class="zrl-retry zrl-retry--small" @tap="retryLoadMore"><text>重试</text></view>
      </view>
      <view
        class="zrl-load-more"
        :class="{ 'zrl-load-more--action': !loadingMore && !noMore }"
        v-else
        @tap="onLoadMore"
      >
        <text class="zrl-load-more-text" v-if="loadingMore">加载中...</text>
        <text class="zrl-load-more-text" v-else-if="noMore">没有更多了</text>
        <text class="zrl-load-more-text" v-else>{{ filtered.length === 0 ? '继续加载更多' : '上拉或点击加载更多' }}</text>
      </view>
      <view class="safe-bottom"></view>
    </scroll-view>

    <!-- 错误态（与空态互斥，带真实错误信息与页内重试；无权限走 forbidden 文案） -->
    <view class="zrl-list-error list-error" v-if="!loading && listLoadError && rows.length === 0">
      <text class="list-error-text zrl-error-text">{{ errorTitle }}</text>
      <text class="list-error-sub">{{ listLoadError.message }}</text>
      <view class="retry-btn zrl-retry" :class="{ 'zrl-retry--loading': loading }" @tap="retryLoadList">
        <text>{{ loading ? '重试中…' : '重试' }}</text>
      </view>
    </view>

    <!-- 空态（仅真实无记录；已加载记录的筛选无匹配在列表内提示，不冒充完整空结果） -->
    <view class="zrl-empty empty-state" v-if="!loading && !listLoadError && rows.length === 0">
      <image class="zrl-empty-icon" src="/static/icons/ic/empty.svg" mode="aspectFit" />
      <text class="zrl-empty-text">{{ adapter.emptyText || '暂无数据' }}</text>
    </view>

    <view class="safe-bottom"></view>
  </view>
</template>

<script setup lang="ts">
/**
 * 统一原生记录列表壳层（MS-MOB-ZXFORM-CORE-LISTS-01）
 *
 * 会员列表 / 供应商列表 / 订单中心共用这一份模板、搜索/筛选/分页/状态机与样式；
 * 页面只做薄壳：传入 adapter（真实 API 取数、记录→卡片字段映射、真实汇总）与可选的右上角动作。
 * 不允许任何页面再复制一套列表模板或大段页面专属 SCSS。
 */
import { computed, onMounted } from 'vue'
import { onShow } from '@dcloudio/uni-app'
import PageHeader from '@/components/page-header/page-header.vue'
import ZxSkeleton from '@/components/zx-skeleton/zx-skeleton.vue'
import { loadBusinessSettings } from '@/utils/business-settings'
import { isHybridRequested } from '@/utils/hybrid-runtime'
import { useZxRecordList } from './useZxRecordList'
import type { ZxRecordListAdapter, ZxRecordListTab } from './types'

const props = withDefaults(defineProps<{
  title: string
  tabs: ZxRecordListTab[]
  searchPlaceholder: string
  adapter: ZxRecordListAdapter<any>
  dataBoundary?: string
  sectionTitle?: string
  pageSize?: number
}>(), {
  dataBoundary: '真实在线数据',
  sectionTitle: '',
  pageSize: 20,
})

const {
  rows,
  total,
  keyword,
  activeFilter,
  loading,
  loadingMore,
  noMore,
  listLoadError,
  filtered,
  cards,
  summaryItems,
  errorTitle,
  reload,
  retryLoadList,
  retryLoadMore,
  clearSearch,
  setFilter,
  onLoadMore,
  refreshOnShow,
} = useZxRecordList(props.adapter, { pageSize: props.pageSize })

const showDataBoundary = computed(() => !!props.dataBoundary && !isHybridRequested())

function goBack() { uni.navigateBack({ delta: 1 }) }
function onSearch() { void reload() }
function onClear() { void clearSearch() }
function onSetFilter(key: string) { void setFilter(key) }
function onCardTap(card: any) { props.adapter.onCardTap?.(card.__raw) }
function onCardAction(card: any, actionKey: string) { props.adapter.onAction?.(card.__raw, actionKey) }

onMounted(() => {
  void loadBusinessSettings().catch(() => undefined)
  void reload()
})
// 详情/新增返回后刷新当前列表（保持当前关键词与筛选）
onShow(() => { void refreshOnShow() })
</script>

<style lang="scss" scoped>
.zrl-page {
  height: 100vh;
  min-height: 100vh;
  background: transparent;
  display: flex;
  flex-direction: column;
  box-sizing: border-box;
}
.zrl-search-bar { padding: 16rpx 24rpx 12rpx; background: $uni-bg-color; }
.zrl-search-input-wrap {
  display: flex;
  align-items: center;
  height: 72rpx;
  padding: 0 24rpx;
  border-radius: 36rpx;
  background: $uni-bg-color-page;
}
.zrl-search-icon { width: 32rpx; height: 32rpx; margin-right: 12rpx; color: $uni-gray-400; }
.zrl-search-input { flex: 1; font-size: $zx-font-body; color: $uni-gray-700; }
.zrl-search-clear { width: 32rpx; height: 32rpx; margin-left: 8rpx; color: $uni-gray-300; }

.zrl-tabs {
  display: flex;
  flex-wrap: nowrap;
  gap: 12rpx;
  padding: 4rpx 24rpx 14rpx;
  background: $uni-bg-color;
}
.zrl-tab {
  flex: 1;
  min-width: 0;
  height: 64rpx;
  box-sizing: border-box;
  padding: 0 12rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: 32rpx;
  background: $uni-gray-100;
  color: $uni-gray-500;
  font-size: $zx-font-caption;
  font-weight: 500;
  transition: transform var(--zx-motion-micro), background-color var(--zx-motion-micro), color var(--zx-motion-micro);
}
.zrl-tab:active {
  transform: scale(0.96);
}
.zrl-tab--on {
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-weight: 600;
}
.zrl-tab-text { white-space: nowrap; }

.zrl-boundary { padding: 6rpx 24rpx 8rpx; }
.zrl-boundary-text { font-size: $zx-font-micro; color: $uni-gray-400; }

.zrl-summary {
  display: flex;
  flex-wrap: wrap;
  gap: 16rpx;
  padding: 6rpx 24rpx 14rpx;
}
.zrl-sum-card {
  flex: 1 1 28%;
  min-width: 150rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  padding: 18rpx 16rpx;
  display: flex;
  flex-direction: column;
  gap: 8rpx;
  box-shadow: 0 2rpx 12rpx $zx-black-40;
}
.zrl-sum-label { font-size: $zx-font-micro; color: $uni-gray-400; }
.zrl-sum-value { font-size: $zx-font-body; font-weight: 700; color: $uni-text-color; }

.zrl-section-title {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 10rpx 24rpx 8rpx;
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-gray-500;
}
.zrl-total { font-size: $zx-font-micro; font-weight: 400; color: $uni-gray-400; }

.zrl-skeleton { flex: 1; padding: 12rpx 24rpx; display: flex; flex-direction: column; gap: 20rpx; }
.zrl-skeleton-card { width: 100%; }

.zrl-scroll { flex: 1; min-height: 0; padding: 0 24rpx; box-sizing: border-box; }

.zrl-card {
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  padding: 22rpx 24rpx;
  margin-bottom: 20rpx;
  box-shadow: 0 2rpx 10rpx $zx-black-30;
}
.zrl-card-head { display: flex; align-items: flex-start; }
.zrl-avatar {
  width: 80rpx;
  height: 80rpx;
  border-radius: 50%;
  flex-shrink: 0;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color-inverse;
  background: $zx-lv-basic;
}
.zrl-avatar--primary { background: $zx-lv-wholesale; }
.zrl-avatar--warning { background: $zx-badge-warning-strong; }
.zrl-avatar--success { background: $uni-color-success; }
.zrl-avatar--danger { background: $uni-color-error; }
.zrl-avatar--muted { background: $uni-gray-400; }
.zrl-head-main { flex: 1; min-width: 0; margin-left: 18rpx; display: flex; flex-direction: column; gap: 6rpx; }
.zrl-title-row { display: flex; align-items: center; flex-wrap: wrap; gap: 10rpx; }
.zrl-title { font-size: $zx-font-body; font-weight: 600; color: $uni-text-color; }
.zrl-badge {
  font-size: $zx-font-micro;
  font-weight: 600;
  border-radius: $uni-border-radius-pill;
  padding: 2rpx 14rpx;
  color: $uni-text-color-inverse;
  background: $uni-color-primary;
}
.zrl-badge--success { background: $uni-color-success; }
.zrl-badge--warning { background: $uni-color-warning; }
.zrl-badge--danger { background: $uni-color-error; }
.zrl-badge--muted { background: $uni-gray-400; }
.zrl-subtitle { font-size: $zx-font-caption; color: $uni-gray-600; }
.zrl-meta { font-size: $zx-font-caption; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }

.zrl-tags { display: flex; flex-wrap: wrap; gap: 10rpx; margin-top: 4rpx; }
.zrl-tag {
  font-size: $zx-font-micro;
  color: $uni-gray-500;
  background: $uni-bg-color-soft;
  border-radius: $uni-border-radius-pill;
  padding: 2rpx 14rpx;
}
.zrl-tag--warning { color: $uni-color-warning; background: $uni-color-warning-soft; font-weight: 600; }
.zrl-tag--danger { color: $uni-color-error; background: $uni-color-error-soft; }
.zrl-tag--primary { color: $uni-color-primary; background: $uni-color-primary-soft; }
.zrl-tag--success { color: $uni-color-success; background: $uni-color-success-soft; }
.zrl-tag--muted { color: $uni-gray-400; background: $uni-bg-color-page; }

.zrl-fields { margin-top: 14rpx; display: flex; flex-direction: column; gap: 10rpx; }
.zrl-field { display: flex; align-items: center; justify-content: space-between; gap: 16rpx; }
.zrl-field-label { font-size: $zx-font-caption; color: $uni-gray-400; flex-shrink: 0; }
.zrl-field-value {
  flex: 1;
  min-width: 0;
  text-align: right;
  font-size: $zx-font-body;
  color: $uni-gray-700;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.zrl-metrics {
  display: flex;
  margin-top: 16rpx;
  padding-top: 16rpx;
  border-top: 1rpx solid $uni-gray-100;
}
.zrl-metric { flex: 1; display: flex; flex-direction: column; align-items: center; gap: 4rpx; }
.zrl-metric-label { font-size: $zx-font-micro; color: $uni-gray-400; }
.zrl-metric-value { font-size: $zx-font-body; font-weight: 700; color: $uni-text-color; }

.zrl-actions { display: flex; gap: 16rpx; margin-top: 16rpx; }
.zrl-action {
  flex: 1;
  height: 64rpx;
  border-radius: 32rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-bg-color-grey;
}
.zrl-action--primary { background: $uni-color-primary; }
.zrl-action-text { font-size: $zx-font-body; color: $uni-gray-700; }
.zrl-action--primary .zrl-action-text { color: $uni-text-color-inverse; }

.zrl-load-more { text-align: center; padding: 16rpx 0; }
.zrl-load-more-text { color: $uni-gray-400; font-size: $zx-font-caption; }
.zrl-load-more--action .zrl-load-more-text { color: $uni-color-primary; font-weight: 600; }
.zrl-filter-empty { padding: 72rpx 24rpx 8rpx; text-align: center; }
.zrl-filter-empty-text { font-size: $zx-font-caption; color: $uni-gray-400; }
.zrl-more-error { display: flex; flex-direction: column; align-items: center; gap: 10rpx; padding: 16rpx 0; }
.zrl-more-error-text { font-size: $zx-font-caption; color: $uni-color-error; }

.zrl-list-error { padding: 100rpx 32rpx; text-align: center; display: flex; flex-direction: column; gap: 12rpx; align-items: center; }
.zrl-error-text { font-size: $zx-font-body; color: $uni-color-error; font-weight: 600; }
.zrl-retry { margin-top: 16rpx; padding: 14rpx 56rpx; border-radius: $uni-border-radius-sm; background: $uni-color-primary; }
.zrl-retry--small { margin-top: 0; padding: 8rpx 40rpx; }
.zrl-retry--loading { opacity: 0.45; }
.zrl-retry text { font-size: $zx-font-body; color: $uni-text-color-inverse; }
.zrl-empty { padding: 120rpx 0; display: flex; flex-direction: column; align-items: center; gap: 16rpx; }
.zrl-empty-icon { width: 96rpx; height: 96rpx; color: $uni-gray-300; }
.zrl-empty-text { color: $uni-gray-300; font-size: $zx-font-body; }
.safe-bottom { height: 40rpx; }

.zrl-tone--primary { color: $uni-color-primary; }
.zrl-tone--warning { color: $zx-badge-warning-strong; }
.zrl-tone--success { color: $uni-color-success; }
.zrl-tone--danger { color: $uni-color-error; }
.zrl-tone--muted { color: $uni-gray-400; }
.zrl-tone--plain { color: $uni-text-color; }
</style>
