<template>
  <view class="lg-page">
    <page-header title="报损报益" @back="goBack" />

    <!-- 损益概览 -->
    <view class="lg-summary">
      <view class="lg-summary-top">
        <view class="lg-summary-copy">
          <text class="lg-summary-title">库存损益概览</text>
          <text class="lg-summary-sub">报损与报溢累计数据</text>
        </view>
        <view class="lg-net" :class="netAmount >= 0 ? 'lg-net--gain' : 'lg-net--loss'">
          <text class="lg-net-label">净损益</text>
          <text class="lg-net-value">{{ netAmount >= 0 ? '+' : '-' }}¥{{ fmtPriceMoney(Math.abs(netAmount)) }}</text>
        </view>
      </view>

      <view class="lg-summary-grid">
        <view class="lg-metric lg-metric--loss">
          <text class="lg-metric-label">报损金额</text>
          <text class="lg-metric-value">¥{{ fmtPriceMoney(stats.totalLossAmount) }}</text>
          <text class="lg-metric-sub">{{ stats.totalLossCount }} 单</text>
        </view>
        <view class="lg-metric lg-metric--gain">
          <text class="lg-metric-label">报溢金额</text>
          <text class="lg-metric-value">¥{{ fmtPriceMoney(stats.totalGainAmount) }}</text>
          <text class="lg-metric-sub">{{ stats.totalGainCount }} 单</text>
        </view>
        <view class="lg-metric lg-metric--pending" @tap="showPending">
          <text class="lg-metric-label">待审核</text>
          <text class="lg-metric-value">{{ stats.pendingCount }}</text>
          <text class="lg-metric-sub">去处理 ›</text>
        </view>
      </view>
    </view>

    <!-- 新建入口 -->
    <view class="lg-actions">
      <view class="lg-action lg-action--loss" @tap="goCreate('LOSS')">
        <view class="lg-action-icon">+</view>
        <view class="lg-action-copy">
          <text class="lg-action-title">新建报损单</text>
          <text class="lg-action-sub">破损 / 过期 / 丢失</text>
        </view>
      </view>
      <view class="lg-action lg-action--gain" @tap="goCreate('GAIN')">
        <view class="lg-action-icon">+</view>
        <view class="lg-action-copy">
          <text class="lg-action-title">新建报溢单</text>
          <text class="lg-action-sub">盘盈 / 录入差异</text>
        </view>
      </view>
    </view>

    <!-- 类型切换与导出 -->
    <view class="lg-toolbar">
      <view class="lg-type-switch">
        <view class="lg-type" :class="{ 'lg-type--active': activeType === 'LOSS' }" @tap="switchType('LOSS')">
          <text>报损</text>
          <text class="lg-type-count">{{ stats.totalLossCount }}</text>
        </view>
        <view class="lg-type" :class="{ 'lg-type--active lg-type--gain': activeType === 'GAIN' }" @tap="switchType('GAIN')">
          <text>报溢</text>
          <text class="lg-type-count">{{ stats.totalGainCount }}</text>
        </view>
      </view>
      <text class="lg-export" @tap="onExport">导出</text>
    </view>

    <!-- 搜索与状态筛选 -->
    <view class="lg-search">
      <image class="lg-search-icon" src="/static/icons/ic/search.svg" mode="aspectFit" />
      <input
        class="lg-search-input"
        v-model="keyword"
        type="text"
        placeholder="搜索单号 / 原因"
        placeholder-class="lg-placeholder"
        @confirm="loadList(true)"
      />
      <text class="lg-search-clear" v-if="keyword" @tap="clearSearch">×</text>
    </view>

    <scroll-view class="lg-filters" scroll-x :show-scrollbar="false">
      <view
        v-for="f in statusFilters"
        :key="f.label"
        class="lg-filter"
        :class="{ 'lg-filter--active': activeStatus === f.value }"
        @tap="switchStatus(f.value)"
      >{{ f.label }}</view>
    </scroll-view>

    <view class="lg-list-head">
      <text class="lg-list-title">{{ activeType === 'LOSS' ? '报损记录' : '报溢记录' }}</text>
      <text class="lg-list-count">{{ total }} 单</text>
    </view>

    <view class="lg-loading" v-if="loading && list.length === 0">加载中...</view>

    <view class="lg-list" v-else-if="list.length > 0">
      <view class="lg-card" v-for="item in list" :key="item.type + '-' + item.id" @tap="goDetail(item)">
        <view class="lg-card-top">
          <text class="lg-card-no">{{ item.orderNo || '待生成单号' }}</text>
          <text class="lg-status" :class="'lg-status--' + item.status.toLowerCase()">{{ statusText(item.status) }}</text>
        </view>

        <view class="lg-card-body">
          <text class="lg-card-goods">{{ firstGoods(item) }}</text>
          <text class="lg-card-amount" :class="item.type === 'LOSS' ? 'lg-amount--loss' : 'lg-amount--gain'">
            {{ item.type === 'LOSS' ? '-' : '+' }}¥{{ fmtPriceMoney(item.totalAmount) }}
          </text>
        </view>

        <view class="lg-card-meta">
          <text>{{ fmtQty(item.totalQty) }} 件</text>
          <text>{{ item.reasonText || '未填写原因' }}</text>
          <text>{{ formatTime(item.createdAt) }}</text>
        </view>

        <view class="lg-card-foot">
          <text class="lg-card-store">{{ item.storeName || item.operatorName || '本店' }}</text>
          <text class="lg-card-action">{{ item.status === 'PENDING' ? '去审核 ›' : '查看详情 ›' }}</text>
        </view>
      </view>

      <view class="lg-load-more">
        <text v-if="loadingMore">加载中...</text>
        <text v-else-if="noMore">没有更多了</text>
      </view>
    </view>

    <view class="lg-empty" v-else-if="!loading">
      <image class="lg-empty-icon" src="/static/icons/ic/empty.svg" mode="aspectFit" />
      <text class="lg-empty-title">暂无{{ activeType === 'LOSS' ? '报损' : '报溢' }}记录</text>
      <text class="lg-empty-sub">新建一张单据后会显示在这里</text>
      <view class="lg-empty-btn" @tap="goCreate(activeType)">+ 新建{{ activeType === 'LOSS' ? '报损' : '报溢' }}单</view>
    </view>

    <view class="lg-bottom-space"></view>
  </view>
</template>

<script setup lang="ts">
import { businessSettingsState, formatMoneyNumber, formatQuantityNumber } from '@/utils/business-settings'
function fmtPriceMoney(v: any): string { return formatMoneyNumber(v, businessSettingsState) }
function fmtQty(v: any): string { return formatQuantityNumber(v, businessSettingsState) }
import { computed, ref } from 'vue'
import { onReachBottom, onShow } from '@dcloudio/uni-app'
import {
  inventoryLossGainApi,
  type LossGainOrder,
  type LossGainStatistics,
  type LossGainStatus,
  type LossGainType,
} from '@/api/modules/inventory-loss-gain'
import { reportsApi } from '@/api/modules/reports'

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/functions/functions' })
}

function emptyStats(): LossGainStatistics {
  return {
    totalLossCount: 0,
    totalGainCount: 0,
    pendingCount: 0,
    approvedCount: 0,
    rejectedCount: 0,
    totalLossAmount: 0,
    totalGainAmount: 0,
    monthlyTrend: [],
    reasonStats: [],
    productTop: [],
  }
}

const stats = ref<LossGainStatistics>(emptyStats())
const activeType = ref<LossGainType>('LOSS')
const activeStatus = ref<'' | LossGainStatus>('')
const keyword = ref('')
const list = ref<LossGainOrder[]>([])
const total = ref(0)
const loading = ref(false)
const loadingMore = ref(false)
const page = ref(1)
const pageSize = 20
const noMore = ref(false)

const statusFilters: Array<{ value: '' | LossGainStatus; label: string }> = [
  { value: '', label: '全部' },
  { value: 'PENDING', label: '待审核' },
  { value: 'APPROVED', label: '已通过' },
  { value: 'REJECTED', label: '已驳回' },
]

const netAmount = computed(() => stats.value.totalGainAmount - stats.value.totalLossAmount)

function statusText(status: LossGainStatus): string {
  const labels: Record<LossGainStatus, string> = {
    PENDING: '待审核',
    APPROVED: '已通过',
    REJECTED: '已驳回',
  }
  return labels[status] || status
}

function firstGoods(item: LossGainOrder): string {
  const first = item.items?.[0]
  if (first?.skuName) {
    const more = item.items && item.items.length > 1 ? ` 等${item.items.length}种商品` : ''
    return `${first.skuName}${more}`
  }
  return item.reasonText || '商品明细'
}

function formatTime(value?: string): string {
  if (!value) return '暂无'
  return value.replace('T', ' ').slice(0, 16)
}

async function loadStats() {
  try {
    const result = await inventoryLossGainApi.statistics()
    Object.assign(stats.value, result)
  } catch (err) {
    console.error('加载损益统计失败:', err)
  }
}

async function loadList(reset = false) {
  if (loading.value) return
  if (reset) {
    page.value = 1
    noMore.value = false
  }
  loading.value = true
  try {
    const result = await inventoryLossGainApi.list({
      page: page.value,
      pageSize,
      type: activeType.value,
      status: activeStatus.value || undefined,
      keyword: keyword.value.trim() || undefined,
    })
    list.value = result.list
    total.value = result.total
    noMore.value = result.list.length < pageSize
  } catch (err) {
    console.error('加载损益单失败:', err)
  } finally {
    loading.value = false
  }
}

async function onLoadMore() {
  if (loading.value || loadingMore.value || noMore.value) return
  loadingMore.value = true
  const nextPage = page.value + 1
  try {
    const result = await inventoryLossGainApi.list({
      page: nextPage,
      pageSize,
      type: activeType.value,
      status: activeStatus.value || undefined,
      keyword: keyword.value.trim() || undefined,
    })
    if (result.list.length === 0) {
      noMore.value = true
    } else {
      page.value = nextPage
      list.value = [...list.value, ...result.list]
    }
    total.value = result.total
  } catch (err) {
    console.error('加载更多损益单失败:', err)
  } finally {
    loadingMore.value = false
  }
}

function switchType(type: LossGainType) {
  if (activeType.value === type) return
  activeType.value = type
  activeStatus.value = ''
  keyword.value = ''
  loadList(true)
}

function switchStatus(status: '' | LossGainStatus) {
  activeStatus.value = status
  loadList(true)
}

function showPending() {
  activeStatus.value = 'PENDING'
  loadList(true)
}

function clearSearch() {
  keyword.value = ''
  loadList(true)
}

function goCreate(type: LossGainType) {
  uni.navigateTo({
    url: type === 'LOSS'
      ? '/pages-sub/finance/loss-gain/create-loss'
      : '/pages-sub/finance/loss-gain/create-gain',
  })
}

function goDetail(item: LossGainOrder) {
  uni.navigateTo({ url: `/pages-sub/finance/loss-gain/loss-gain-detail?id=${item.id}&type=${item.type}` })
}

async function onExport() {
  uni.showLoading({ title: '导出中...' })
  try {
    const result = await reportsApi.exportLossGainReport()
    if (result.format === 'csv' && typeof result.data === 'string' && result.data) {
      saveCsv(result.data, `报损报溢报表_${formatDate(new Date())}.csv`)
    } else {
      uni.showToast({ title: '暂无可导出的数据', icon: 'none' })
    }
  } catch (err) {
    console.error('导出报损报溢报表失败:', err)
    uni.showToast({ title: '导出失败，请稍后重试', icon: 'none' })
  } finally {
    uni.hideLoading()
  }
}

function formatDate(date: Date): string {
  const y = date.getFullYear()
  const m = `${date.getMonth() + 1}`.padStart(2, '0')
  const d = `${date.getDate()}`.padStart(2, '0')
  return `${y}${m}${d}`
}

function saveCsv(csv: string, fileName: string) {
  // #ifdef H5
  const blob = new Blob([csv], { type: 'text/csv;charset=utf-8' })
  const url = window.URL.createObjectURL(blob)
  const link = document.createElement('a')
  link.href = url
  link.download = fileName
  document.body.appendChild(link)
  link.click()
  document.body.removeChild(link)
  window.URL.revokeObjectURL(url)
  uni.showToast({ title: '导出成功', icon: 'none' })
  // #endif
  // #ifdef APP-PLUS
  const plusObj: any = (globalThis as any).plus
  if (plusObj?.io) {
    plusObj.io.requestFileSystem(plusObj.io.PRIVATE_DOC, (fs: any) => {
      fs.root.getFile(fileName, { create: true }, (entry: any) => {
        entry.createWriter(
          (writer: any) => {
            writer.onwrite = () => {
              uni.showToast({ title: '导出成功，已保存至应用文档目录', icon: 'none' })
            }
            writer.onerror = () => {
              uni.showToast({ title: '导出文件保存失败', icon: 'none' })
            }
            writer.write(csv)
          },
          () => uni.showToast({ title: '导出文件保存失败', icon: 'none' })
        )
      }, () => uni.showToast({ title: '导出文件保存失败', icon: 'none' }))
    }, () => uni.showToast({ title: '导出文件保存失败', icon: 'none' }))
  } else {
    uni.showToast({ title: '请在手机 App 中导出', icon: 'none' })
  }
  // #endif
}

onShow(() => {
  loadStats()
  loadList(true)
})

onReachBottom(() => {
  onLoadMore()
})
</script>

<style lang="scss" scoped>
.lg-page {
  min-height: 100vh;
  background: transparent;padding-bottom: calc(40rpx + env(safe-area-inset-bottom));
}

.lg-summary {
  margin: $uni-spacing-base $uni-spacing-base 0;
  padding: 26rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.lg-summary-top {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 20rpx;
}

.lg-summary-copy {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.lg-summary-title {
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color;
}

.lg-summary-sub {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.lg-net {
  flex-shrink: 0;
  display: flex;
  flex-direction: column;
  align-items: flex-end;
  gap: 4rpx;
}

.lg-net-label {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.lg-net-value {
  font-size: $zx-font-title;
  font-weight: 800;
  line-height: 1.1;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.lg-net--gain .lg-net-value { color: $uni-color-success; }
.lg-net--loss .lg-net-value { color: $uni-color-error; }

.lg-summary-grid {
  display: flex;
  gap: 12rpx;
  margin-top: 22rpx;
}

.lg-metric {
  flex: 1;
  min-width: 0;
  padding: 18rpx 14rpx;
  border-radius: $uni-border-radius-base;
  display: flex;
  flex-direction: column;
  gap: 5rpx;
}

.lg-metric--loss { background: $uni-color-error-soft; }
.lg-metric--gain { background: $uni-color-success-soft; }
.lg-metric--pending { background: $uni-color-warning-soft; }

.lg-metric-label {
  font-size: $zx-font-micro;
  color: $uni-gray-500;
}

.lg-metric-value {
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color;
  line-height: 1.15;
  word-break: break-all;
}

.lg-metric--loss .lg-metric-value { color: $uni-color-error; }
.lg-metric--gain .lg-metric-value { color: $uni-color-success; }
.lg-metric--pending .lg-metric-value { color: $uni-color-warning; }

.lg-metric-sub {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.lg-actions {
  display: flex;
  gap: 16rpx;
  margin: 20rpx $uni-spacing-base 0;
}

.lg-action {
  flex: 1;
  min-width: 0;
  display: flex;
  align-items: center;
  gap: 14rpx;
  padding: 20rpx 18rpx;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
}

.lg-action--loss { background: $uni-color-error-soft; }
.lg-action--gain { background: $uni-color-success-soft; }

.lg-action-icon {
  width: 48rpx;
  height: 48rpx;
  flex-shrink: 0;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-title;
  font-weight: 300;
  line-height: 1;
}

.lg-action--loss .lg-action-icon {
  background: $uni-color-error;
  color: $uni-text-color-inverse;
}

.lg-action--gain .lg-action-icon {
  background: $uni-color-success;
  color: $uni-text-color-inverse;
}

.lg-action-copy {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.lg-action-title {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
}

.lg-action-sub {
  font-size: $zx-font-micro;
  color: $uni-gray-500;
}

.lg-toolbar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
  margin: 24rpx $uni-spacing-base 0;
}

.lg-type-switch {
  display: flex;
  gap: 6rpx;
  padding: 6rpx;
  background: $uni-bg-color;
  border: 1rpx solid $zx-black-30;
  border-radius: $uni-border-radius-pill;
}

.lg-type {
  display: flex;
  align-items: center;
  gap: 8rpx;
  padding: 12rpx 24rpx;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.lg-type--active {
  background: $uni-color-error;
  color: $uni-text-color-inverse;
  font-weight: 600;
}

.lg-type--gain.lg-type--active {
  background: $uni-color-success;
}

.lg-type-count {
  min-width: 28rpx;
  height: 28rpx;
  padding: 0 8rpx;
  border-radius: 14rpx;
  background: $zx-black-60;
  font-size: $zx-font-micro;
  line-height: 28rpx;
  text-align: center;
}

.lg-type--active .lg-type-count {
  background: rgba(255, 255, 255, 0.22);
  color: $uni-text-color-inverse;
}

.lg-export {
  font-size: $zx-font-caption;
  color: $uni-color-primary;
  font-weight: 600;
}

.lg-search {
  display: flex;
  align-items: center;
  gap: 12rpx;
  height: 70rpx;
  margin: 16rpx $uni-spacing-base 0;
  padding: 0 22rpx;
  background: $uni-bg-color;
  border-radius: 35rpx;
  border: 1rpx solid $zx-black-30;
}

.lg-search-icon {
  width: 28rpx;
  height: 28rpx;
  flex-shrink: 0;
}

.lg-search-input {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-body;
  color: $uni-text-color;
}

.lg-placeholder { color: $uni-gray-300; }

.lg-search-clear {
  font-size: $zx-font-subtitle;
  color: $uni-gray-300;
  line-height: 1;
}

.lg-filters {
  white-space: nowrap;
  padding: 16rpx $uni-spacing-base 2rpx;
}

.lg-filter {
  display: inline-flex;
  align-items: center;
  height: 52rpx;
  padding: 0 22rpx;
  margin-right: 10rpx;
  border-radius: $uni-border-radius-pill;
  background: $uni-bg-color;
  border: 1rpx solid $zx-black-30;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.lg-filter--active {
  background: $uni-text-color;
  border-color: $uni-text-color;
  color: $uni-text-color-inverse;
  font-weight: 600;
}

.lg-list-head {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  margin: 20rpx $uni-spacing-base 12rpx;
}

.lg-list-title {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.lg-list-count {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.lg-loading {
  padding: 80rpx 0;
  text-align: center;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.lg-list {
  padding: 0 $uni-spacing-base;
}

.lg-card {
  padding: 22rpx;
  margin-bottom: 16rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.lg-card:active { opacity: 0.78; }

.lg-card-top {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
}

.lg-card-no {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
  line-height: 1.35;
  word-break: break-all;
}

.lg-status {
  flex-shrink: 0;
  padding: 4rpx 14rpx;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-micro;
  font-weight: 600;
}

.lg-status--pending { background: $uni-color-warning-soft; color: $uni-color-warning; }
.lg-status--approved { background: $uni-color-success-soft; color: $uni-color-success; }
.lg-status--rejected { background: $uni-color-error-soft; color: $uni-color-error; }

.lg-card-body {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  gap: 16rpx;
  margin-top: 14rpx;
}

.lg-card-goods {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
  line-height: 1.4;
  word-break: break-all;
}

.lg-card-amount {
  flex-shrink: 0;
  font-size: $zx-font-subtitle;
  font-weight: 700;
  white-space: nowrap;
}

.lg-amount--loss { color: $uni-color-error; }
.lg-amount--gain { color: $uni-color-success; }

.lg-card-meta {
  display: flex;
  flex-wrap: wrap;
  gap: 8rpx 18rpx;
  margin-top: 12rpx;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.lg-card-foot {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
  margin-top: 16rpx;
  padding-top: 14rpx;
  border-top: 1rpx solid $uni-gray-50;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.lg-card-store {
  flex: 1;
  min-width: 0;
  overflow: hidden;
  white-space: nowrap;
  text-overflow: ellipsis;
}

.lg-card-action {
  flex-shrink: 0;
  color: $uni-color-primary;
  font-weight: 600;
}

.lg-load-more {
  padding: 16rpx 0 8rpx;
  text-align: center;
  font-size: $zx-font-caption;
  color: $uni-gray-300;
}

.lg-empty {
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 70rpx 40rpx 40rpx;
}

.lg-empty-icon {
  width: 88rpx;
  height: 88rpx;
  opacity: 0.55;
}

.lg-empty-title {
  margin-top: 18rpx;
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
}

.lg-empty-sub {
  margin-top: 8rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.lg-empty-btn {
  margin-top: 24rpx;
  height: 64rpx;
  padding: 0 28rpx;
  border-radius: $uni-border-radius-pill;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-size: $zx-font-caption;
  font-weight: 600;
  line-height: 64rpx;
}

.lg-bottom-space {
  height: calc(40rpx + env(safe-area-inset-bottom));
}
</style>
