<template>
  <view class="batch-page">
    <page-header title="批次管理" @back="goBack" />

    <!-- 批次总览 -->
    <view class="batch-summary">
      <view class="batch-summary-head">
        <view class="batch-summary-copy">
          <text class="batch-summary-title">批次总览</text>
          <text class="batch-summary-sub">共 {{ total }} 个批次</text>
        </view>
        <view class="batch-summary-urgent" v-if="urgentCount > 0">
          <text class="batch-summary-urgent-value">{{ urgentCount }}</text>
          <text class="batch-summary-urgent-label">需处理</text>
        </view>
      </view>

      <view class="batch-summary-grid">
        <view class="batch-metric batch-metric--valid">
          <text class="batch-metric-value">{{ statusCount('valid') }}</text>
          <text class="batch-metric-label">正常</text>
        </view>
        <view class="batch-metric batch-metric--expiring">
          <text class="batch-metric-value">{{ statusCount('expiring') }}</text>
          <text class="batch-metric-label">临期</text>
        </view>
        <view class="batch-metric batch-metric--expired">
          <text class="batch-metric-value">{{ statusCount('expired') }}</text>
          <text class="batch-metric-label">已过期</text>
        </view>
      </view>

      <view class="batch-summary-note" v-if="urgentCount > 0">
        <view class="batch-summary-dot"></view>
        <text>{{ urgentCount }} 个批次临期或已过期，建议优先处理</text>
      </view>
    </view>

    <!-- 搜索 -->
    <view class="batch-search">
      <image class="batch-search-icon" src="/static/icons/ic/search.svg" mode="aspectFit" />
      <input
        class="batch-search-input"
        v-model="searchForm.keyword"
        type="text"
        placeholder="搜索批次号 / 商品名称"
        placeholder-class="batch-placeholder"
        @confirm="onSearch"
      />
      <image
        class="batch-search-clear"
        v-if="searchForm.keyword"
        @tap="clearSearch"
        src="/static/icons/ic/clear.svg"
        mode="aspectFit"
      />
    </view>

    <!-- 状态筛选 -->
    <scroll-view class="batch-filters" scroll-x :show-scrollbar="false">
      <view
        v-for="filter in statusFilters"
        :key="filter.key"
        class="batch-filter"
        :class="{ 'batch-filter--active': activeFilter === filter.key }"
        @tap="activeFilter = filter.key"
      >
        <text>{{ filter.label }}</text>
        <text class="batch-filter-count">{{ statusCount(filter.key) }}</text>
      </view>
    </scroll-view>

    <view class="batch-list-head">
      <text class="batch-list-title">{{ activeFilterLabel }}</text>
      <text class="batch-list-count">{{ displayList.length }} 条</text>
    </view>

    <view class="batch-loading" v-if="loading && list.length === 0">加载中...</view>

    <view class="batch-list" v-else-if="displayList.length > 0">
      <view class="batch-card" v-for="item in displayList" :key="item.id" @tap="goDetail(item.id)">
        <view class="batch-card-head">
          <view class="batch-title-wrap">
            <text class="batch-name">{{ item.productName || '未知商品' }}</text>
            <text class="batch-no">
              {{ item.batchNo || '未生成批次号' }}
            </text>
          </view>
          <text class="batch-status" :class="'batch-status--' + item.statusKey">{{ statusLabel[item.statusKey] }}</text>
        </view>

        <view class="batch-card-main">
          <view class="batch-thumb">
            <image v-if="item.productImage" class="batch-thumb-img" :src="item.productImage" lazy-load mode="aspectFill" />
            <view v-else class="batch-thumb-placeholder">
              <image class="batch-thumb-icon" src="/static/icons/ic/image.svg" mode="aspectFit" />
            </view>
          </view>

          <view class="batch-stock">
            <text class="batch-stock-label">可用数量</text>
            <view class="batch-stock-value-wrap">
              <text class="batch-stock-value">{{ fmtQty(item.quantity) }}</text>
              <text class="batch-stock-unit" v-if="item.unit">{{ item.unit }}</text>
            </view>
          </view>

          <view class="batch-expiry">
            <text class="batch-expiry-label">有效期至</text>
            <text class="batch-expiry-date" :class="{ 'batch-expiry-date--urgent': item.statusKey !== 'valid' }">
              {{ item.expiryDate || '暂无' }}
            </text>
            <text class="batch-expiry-hint" :class="'batch-expiry-hint--' + item.statusKey">
              {{ item.expiryHint }}
            </text>
          </view>
        </view>

        <view class="batch-shelf" v-if="item.shelfPercent !== null">
          <view class="batch-shelf-track">
            <view
              class="batch-shelf-fill"
              :class="'batch-shelf-fill--' + item.statusKey"
              :style="{ width: item.shelfPercent + '%' }"
            ></view>
          </view>
          <text class="batch-shelf-text">剩余有效期 {{ item.shelfPercent }}%</text>
        </view>

        <view class="batch-card-foot">
          <text class="batch-production">生产日期 {{ item.productionDate || '暂无' }}</text>
          <text class="batch-detail-link">查看详情 ›</text>
        </view>
      </view>
    </view>

    <view class="batch-empty" v-else-if="!loading">
      <image class="batch-empty-icon" src="/static/icons/ic/empty.svg" mode="aspectFit" />
      <text class="batch-empty-title">{{ searchForm.keyword || activeFilter !== 'all' ? '没有匹配的批次' : '暂无批次数据' }}</text>
      <text class="batch-empty-sub">采购入库后会自动生成批次记录</text>
    </view>

    <view class="batch-bottom-space"></view>
  </view>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import pageHeader from '@/components/page-header/page-header.vue'
import { batchApi, type BatchItem } from '@/api/modules/batches'
import { businessSettingsState, formatQuantityNumber } from '@/utils/business-settings'
function fmtQty(v: any): string { return formatQuantityNumber(v, businessSettingsState) }

type BatchStatus = 'valid' | 'expiring' | 'expired'
type BatchFilter = 'all' | BatchStatus

interface BatchViewItem extends BatchItem {
  statusKey: BatchStatus
  expiryHint: string
  shelfPercent: number | null
}

const statusLabel: Record<BatchStatus, string> = {
  valid: '正常',
  expiring: '临期',
  expired: '已过期',
}

const statusFilters: Array<{ key: BatchFilter; label: string }> = [
  { key: 'all', label: '全部' },
  { key: 'valid', label: '正常' },
  { key: 'expiring', label: '临期' },
  { key: 'expired', label: '已过期' },
]

const searchForm = reactive({ keyword: '' })
const list = ref<BatchItem[]>([])
const total = ref(0)
const loading = ref(false)
const activeFilter = ref<BatchFilter>('all')

const activeFilterLabel = computed(() => {
  const found = statusFilters.find(item => item.key === activeFilter.value)
  return found ? `${found.label}批次` : '全部批次'
})

const urgentCount = computed(() => list.value.filter(item => statusOf(item) !== 'valid').length)

const displayList = computed<BatchViewItem[]>(() => {
  const rank: Record<BatchStatus, number> = { expired: 0, expiring: 1, valid: 2 }
  return list.value
    .filter(item => activeFilter.value === 'all' || statusOf(item) === activeFilter.value)
    .slice()
    .sort((a, b) => {
      const rankDiff = rank[statusOf(a)] - rank[statusOf(b)]
      if (rankDiff !== 0) return rankDiff
      return (a.expiryDate || '9999-12-31').localeCompare(b.expiryDate || '9999-12-31')
    })
    .map(item => {
      const days = daysUntil(item.expiryDate)
      return {
        ...item,
        statusKey: statusOf(item),
        expiryHint: expiryHint(days),
        shelfPercent: shelfLifePercent(item),
      }
    })
})

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/functions/functions' })
}

function statusOf(item: BatchItem): BatchStatus {
  const value = String(item.status || '').toLowerCase()
  if (value === 'expired') return 'expired'
  if (value === 'expiring') return 'expiring'
  return 'valid'
}

function statusCount(key: BatchFilter): number {
  if (key === 'all') return list.value.length
  return list.value.filter(item => statusOf(item) === key).length
}

function parseDate(value?: string): Date | null {
  if (!value) return null
  const date = new Date(value.replace(/-/g, '/').slice(0, 10))
  return Number.isNaN(date.getTime()) ? null : date
}

function daysUntil(value?: string): number | null {
  const date = parseDate(value)
  if (!date) return null
  const today = new Date()
  today.setHours(0, 0, 0, 0)
  date.setHours(0, 0, 0, 0)
  return Math.ceil((date.getTime() - today.getTime()) / 86400000)
}

function expiryHint(days: number | null): string {
  if (days === null) return '有效期未录入'
  if (days < 0) return `已过期 ${Math.abs(days)} 天`
  if (days === 0) return '今天到期'
  return `剩余 ${days} 天`
}

function shelfLifePercent(item: BatchItem): number | null {
  const production = parseDate(item.productionDate)
  const expiry = parseDate(item.expiryDate)
  if (!production || !expiry || expiry.getTime() <= production.getTime()) return null
  const totalMs = expiry.getTime() - production.getTime()
  const leftMs = expiry.getTime() - Date.now()
  return Math.max(0, Math.min(100, Math.round((leftMs / totalMs) * 100)))
}

async function loadBatches() {
  loading.value = true
  try {
    const result = await batchApi.list({
      keyword: searchForm.keyword.trim() || undefined,
      page: 1,
      pageSize: 100,
    })
    list.value = result.list
    total.value = result.total
  } catch (err) {
    console.error('加载批次数据失败:', err)
  } finally {
    loading.value = false
  }
}

function onSearch() {
  loadBatches()
}

function clearSearch() {
  searchForm.keyword = ''
  loadBatches()
}

function goDetail(id: number) {
  uni.navigateTo({ url: `/pages-sub/product/batches/batch-detail?id=${id}` })
}

onMounted(() => {
  loadBatches()
})
</script>

<style lang="scss" scoped>
.batch-page {
  min-height: 100vh;
  background: transparent;padding-bottom: calc(40rpx + env(safe-area-inset-bottom));
}

.batch-summary {
  margin: $uni-spacing-base $uni-spacing-base 0;
  padding: 26rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.batch-summary-head {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 20rpx;
}

.batch-summary-copy {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.batch-summary-title {
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color;
}

.batch-summary-sub {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.batch-summary-urgent {
  flex-shrink: 0;
  display: flex;
  flex-direction: column;
  align-items: flex-end;
  gap: 2rpx;
}

.batch-summary-urgent-value {
  font-size: $zx-font-headline;
  font-weight: 800;
  line-height: 1.05;
  color: $uni-color-warning;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.batch-summary-urgent-label {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.batch-summary-grid {
  display: flex;
  gap: 12rpx;
  margin-top: 22rpx;
}

.batch-metric {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6rpx;
  padding: 18rpx 10rpx;
  border-radius: $uni-border-radius-base;
}

.batch-metric--valid { background: $uni-color-success-soft; }
.batch-metric--expiring { background: $uni-color-warning-soft; }
.batch-metric--expired { background: $uni-color-error-soft; }

.batch-metric-value {
  font-size: $zx-font-title;
  font-weight: 700;
  line-height: 1.1;
}

.batch-metric--valid .batch-metric-value { color: $uni-color-success; }
.batch-metric--expiring .batch-metric-value { color: $uni-color-warning; }
.batch-metric--expired .batch-metric-value { color: $uni-color-error; }

.batch-metric-label {
  font-size: $zx-font-micro;
  color: $uni-gray-500;
}

.batch-summary-note {
  display: flex;
  align-items: center;
  gap: 10rpx;
  margin-top: 18rpx;
  padding-top: 16rpx;
  border-top: 1rpx solid $uni-gray-50;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.batch-summary-dot {
  width: 10rpx;
  height: 10rpx;
  border-radius: 50%;
  background: $uni-color-warning;
  flex-shrink: 0;
}

.batch-search {
  display: flex;
  align-items: center;
  gap: 12rpx;
  height: 72rpx;
  margin: 20rpx $uni-spacing-base 0;
  padding: 0 22rpx;
  background: $uni-bg-color;
  border-radius: 36rpx;
  border: 1rpx solid $zx-black-30;
}

.batch-search-icon {
  width: 28rpx;
  height: 28rpx;
  flex-shrink: 0;
}

.batch-search-input {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-body;
  color: $uni-text-color;
}

.batch-placeholder {
  color: $uni-gray-300;
}

.batch-search-clear {
  width: 26rpx;
  height: 26rpx;
  flex-shrink: 0;
  opacity: 0.6;
}

.batch-filters {
  white-space: nowrap;
  padding: 18rpx $uni-spacing-base 0;
}

.batch-filter {
  display: inline-flex;
  align-items: center;
  gap: 8rpx;
  height: 54rpx;
  padding: 0 20rpx;
  margin-right: 10rpx;
  border-radius: $uni-border-radius-pill;
  background: $uni-bg-color;
  border: 1rpx solid $zx-black-30;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.batch-filter-count {
  min-width: 26rpx;
  height: 26rpx;
  padding: 0 7rpx;
  border-radius: 13rpx;
  background: $uni-bg-color-page;
  font-size: $zx-font-micro;
  line-height: 26rpx;
  text-align: center;
  color: $uni-gray-400;
}

.batch-filter--active {
  background: $uni-text-color;
  border-color: $uni-text-color;
  color: $uni-text-color-inverse;
  font-weight: 600;
}

.batch-filter--active .batch-filter-count {
  background: rgba(255, 255, 255, 0.2);
  color: $uni-text-color-inverse;
}

.batch-list-head {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  margin: 22rpx $uni-spacing-base 12rpx;
}

.batch-list-title {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.batch-list-count {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.batch-loading {
  padding: 90rpx 0;
  text-align: center;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.batch-list {
  padding: 0 $uni-spacing-base;
}

.batch-card {
  padding: 22rpx;
  margin-bottom: 16rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.batch-card:active { opacity: 0.8; }

.batch-card-head {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 16rpx;
}

.batch-title-wrap {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.batch-name {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
  line-height: 1.4;
  word-break: break-all;
}

.batch-no {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
  line-height: 1.35;
  word-break: break-all;
}

.batch-sku {
  color: $uni-gray-300;
}

.batch-status {
  flex-shrink: 0;
  padding: 5rpx 14rpx;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-micro;
  font-weight: 600;
}

.batch-status--valid { background: $uni-color-success-soft; color: $uni-color-success; }
.batch-status--expiring { background: $uni-color-warning-soft; color: $uni-color-warning; }
.batch-status--expired { background: $uni-color-error-soft; color: $uni-color-error; }

.batch-card-main {
  display: flex;
  align-items: center;
  gap: 18rpx;
  margin-top: 18rpx;
}

.batch-thumb {
  width: 84rpx;
  height: 84rpx;
  flex-shrink: 0;
  border-radius: $uni-border-radius-base;
  overflow: hidden;
  background: $uni-bg-color-page;
}

.batch-thumb-img {
  width: 100%;
  height: 100%;
}

.batch-thumb-placeholder {
  width: 100%;
  height: 100%;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-color-primary-soft;
}

.batch-thumb-icon {
  width: 38rpx;
  height: 38rpx;
  opacity: 0.55;
}

.batch-stock {
  flex: 0 0 128rpx;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 4rpx;
}

.batch-stock-label,
.batch-expiry-label {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.batch-stock-value-wrap {
  display: flex;
  align-items: baseline;
  gap: 4rpx;
}

.batch-stock-value {
  font-size: $zx-font-title;
  font-weight: 800;
  line-height: 1.05;
  color: $uni-text-color;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.batch-stock-unit {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.batch-expiry {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 4rpx;
}

.batch-expiry-date {
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-text-color;
  line-height: 1.25;
}

.batch-expiry-date--urgent { color: $uni-color-warning; }

.batch-expiry-hint {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.batch-expiry-hint--expiring { color: $uni-color-warning; }
.batch-expiry-hint--expired { color: $uni-color-error; }

.batch-shelf {
  margin-top: 18rpx;
}

.batch-shelf-track {
  height: 8rpx;
  border-radius: 4rpx;
  background: $uni-gray-100;
  overflow: hidden;
}

.batch-shelf-fill {
  height: 100%;
  border-radius: 4rpx;
}

.batch-shelf-fill--valid { background: $uni-color-success; }
.batch-shelf-fill--expiring { background: $uni-color-warning; }
.batch-shelf-fill--expired { background: $uni-color-error; }

.batch-shelf-text {
  display: block;
  margin-top: 6rpx;
  font-size: $zx-font-micro;
  color: $uni-gray-300;
  text-align: right;
}

.batch-card-foot {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
  margin-top: 16rpx;
  padding-top: 14rpx;
  border-top: 1rpx solid $uni-gray-50;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.batch-production {
  flex: 1;
  min-width: 0;
  overflow: hidden;
  white-space: nowrap;
  text-overflow: ellipsis;
}

.batch-detail-link {
  flex-shrink: 0;
  color: $uni-color-primary;
  font-weight: 600;
}

.batch-empty {
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 90rpx 40rpx 40rpx;
}

.batch-empty-icon {
  width: 88rpx;
  height: 88rpx;
  opacity: 0.55;
}

.batch-empty-title {
  margin-top: 18rpx;
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
}

.batch-empty-sub {
  margin-top: 8rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.batch-bottom-space {
  height: calc(30rpx + env(safe-area-inset-bottom));
}
</style>
