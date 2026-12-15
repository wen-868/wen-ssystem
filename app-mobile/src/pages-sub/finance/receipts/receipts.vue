<template>
  <view class="rc-page">
    <page-header title="财务往来" @back="goBack" />

    <!-- 收款概览 -->
    <view class="rc-summary">
      <view class="rc-summary-main">
        <view class="rc-summary-copy">
          <text class="rc-summary-title">收款概览</text>
          <text class="rc-summary-sub">共 {{ totalCount }} 条记录</text>
        </view>
        <view class="rc-summary-icon">
          <image src="/static/icons/fn-settle.svg" mode="aspectFit" />
        </view>
      </view>
      <view class="rc-summary-grid">
        <view class="rc-metric rc-metric--amount">
          <text class="rc-metric-value">¥{{ formatMoney(totalAmount) }}</text>
          <text class="rc-metric-label">累计收款</text>
        </view>
        <view class="rc-metric rc-metric--count">
          <text class="rc-metric-value">{{ totalCount }}</text>
          <text class="rc-metric-label">收款单数</text>
        </view>
        <view class="rc-metric rc-metric--online">
          <text class="rc-metric-value">{{ onlineCount }}</text>
          <text class="rc-metric-label">线上收款</text>
        </view>
      </view>
    </view>

    <!-- 搜索 -->
    <view class="rc-search">
      <image class="rc-search-icon" src="/static/icons/ic/search.svg" mode="aspectFit" />
      <input
        class="rc-search-input"
        v-model="searchForm.keyword"
        type="text"
        placeholder="搜索收款单号 / 客户名称"
        placeholder-class="rc-placeholder"
        confirm-type="search"
        @confirm="onSearch"
      />
      <image
        class="rc-search-clear"
        v-if="searchForm.keyword"
        @tap="clearSearch"
        src="/static/icons/ic/clear.svg"
        mode="aspectFit"
      />
    </view>

    <!-- 状态筛选 -->
    <scroll-view class="rc-filters" scroll-x :show-scrollbar="false">
      <view
        v-for="filter in statusFilters"
        :key="filter.value"
        class="rc-filter"
        :class="{ 'rc-filter--active': activeFilter === filter.value }"
        @tap="switchFilter(filter.value)"
      >
        <text>{{ filter.label }}</text>
        <text class="rc-filter-count">{{ filterCount(filter.value) }}</text>
      </view>
    </scroll-view>

    <view class="rc-list-head">
      <text class="rc-list-title">收款记录</text>
      <text class="rc-list-count">{{ displayList.length }} 条</text>
    </view>

    <view class="rc-loading" v-if="loading && list.length === 0">加载中...</view>

    <view class="rc-list" v-else-if="displayList.length > 0">
      <view class="rc-card" v-for="item in displayList" :key="item.receiptNo" @tap="goDetail(item)">
        <view class="rc-card-top">
          <view class="rc-no-wrap">
            <text class="rc-no">{{ item.receiptNo }}</text>
            <text class="rc-date">{{ formatTime(item.receiptDate) }}</text>
          </view>
          <text class="rc-type" :class="'rc-type--' + item.type">{{ typeLabel(item.receiptType) }}</text>
        </view>

        <view class="rc-body">
          <view class="rc-row">
            <text class="rc-label">客户</text>
            <text class="rc-value">{{ item.customerName || '—' }}</text>
          </view>
          <view class="rc-row">
            <text class="rc-label">收款金额</text>
            <text class="rc-value rc-value--amount">{{ item.amount >= 0 ? '+' : '-' }}¥{{ formatMoney(Math.abs(item.amount)) }}</text>
          </view>
          <view class="rc-row">
            <text class="rc-label">收款方式</text>
            <text class="rc-value">{{ item.paymentMethod || '—' }}</text>
          </view>
          <view class="rc-row" v-if="item.relatedOrderNo">
            <text class="rc-label">关联订单</text>
            <text class="rc-value">{{ item.relatedOrderNo }}</text>
          </view>
          <view class="rc-row" v-if="item.remark">
            <text class="rc-label">备注</text>
            <text class="rc-value">{{ item.remark }}</text>
          </view>
        </view>

        <view class="rc-status-row">
          <text class="rc-status" :class="'rc-status--' + item.status">{{ statusLabel(item.status) }}</text>
          <text class="rc-more" v-if="item.status === 'active'" @tap.stop="gateReceiptVoid.enabled && voidReceipt(item)">作废 ›</text>
        </view>
      </view>
    </view>

    <view class="rc-empty" v-else-if="!loading">
      <image class="rc-empty-icon" src="/static/icons/ic/empty.svg" mode="aspectFit" />
      <text class="rc-empty-title">{{ searchForm.keyword ? '没有匹配的收款记录' : '暂无收款记录' }}</text>
      <text class="rc-empty-sub">收款单产生后会显示在这里</text>
    </view>

    <view class="rc-bottom-space"></view>
  </view>
</template>

<script setup lang="ts">
import { businessSettingsState, formatMoneyNumber } from '@/utils/business-settings'
import { computed, onMounted, reactive, ref } from 'vue'
import { receiptApi } from '@/api/modules/receipts'
import { usePermissionGate } from '@/composables/usePermissionGate'

const { buttonGate } = usePermissionGate()
const gateReceiptVoid = buttonGate(['finance:receipt:create'])

type ReceiptStatus = 'active' | 'voided' | 'disabled'

interface ReceiptRow {
  id: number
  receiptNo: string
  customerId?: number
  customerName?: string
  receiptType?: string
  type?: string
  amount: number
  paymentMethod?: string
  receiptDate?: string
  receivedDate?: string
  status?: ReceiptStatus | string
  relatedOrderNo?: string
  relatedOrder?: string
  remark?: string
  createdAt?: string
  updatedAt?: string
}

const searchForm = reactive({ keyword: '' })
const list = ref<ReceiptRow[]>([])
const loading = ref(false)
const activeFilter = ref<ReceiptStatus | 'all'>('all')

const statusFilters = [
  { value: 'all', label: '全部' },
  { value: 'active', label: '正常' },
  { value: 'voided', label: '已作废' },
] as const

const displayList = computed(() => {
  if (activeFilter.value === 'all') return list.value
  return list.value.filter((item) => item.status === activeFilter.value)
})

const totalAmount = computed(() => list.value.reduce((sum, item) => sum + Number(item.amount || 0), 0))
const totalCount = computed(() => list.value.length)
const onlineCount = computed(() => list.value.filter((item) => item.receiptType === 'online').length)

const typeLabel = (value?: string) => {
  const labels: Record<string, string> = {
    online: '线上收款',
    offline: '线下收款',
    voided: '已作废',
  }
  return labels[value || ''] || (value || '未知')
}

const statusLabel = (value?: string) => {
  const labels: Record<string, string> = {
    active: '正常',
    voided: '已作废',
    disabled: '停用',
  }
  return labels[value || ''] || (value || '未知')
}

const filterCount = (value: ReceiptStatus | 'all') => {
  if (value === 'all') return list.value.length
  return list.value.filter((item) => item.status === value).length
}

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/functions/functions' })
}

function goDetail(item: ReceiptRow) {
  if (!item.receiptNo) return
  uni.navigateTo({
    url: `/pages-sub/order/document-detail?type=sale_receipt&billNo=${encodeURIComponent(item.receiptNo)}`,
  })
}

function formatMoney(value: number): string {
  return formatMoneyNumber(Math.abs(Number(value || 0)), businessSettingsState)
}

function formatTime(value?: string): string {
  if (!value) return '暂无'
  const text = String(value).replace('T', ' ')
  return text.slice(0, 16)
}

async function loadReceipts() {
  loading.value = true
  try {
    const res: any = await receiptApi.getList({
      page: 1,
      pageSize: 100,
      keyword: searchForm.keyword.trim() || undefined,
      status: activeFilter.value === 'all' ? undefined : activeFilter.value,
    })
    const raw = res?.result ?? res
    const rows: any[] = raw?.records ?? raw?.list ?? (Array.isArray(raw) ? raw : [])
    list.value = rows.map((r: any) => ({
      ...r,
      amount: Number(r.amount ?? 0),
      type: String(r.receiptType ?? r.type ?? ''),
      status: String(r.status ?? r.receiptStatus ?? ''),
      relatedOrderNo: r.relatedOrderNo ?? r.relatedOrder ?? '',
    }))
  } catch (err) {
    console.error('加载收款单失败:', err)
    uni.showToast({ title: '加载失败', icon: 'error' })
  } finally {
    loading.value = false
  }
}

function onSearch() {
  loadReceipts()
}

function clearSearch() {
  searchForm.keyword = ''
  loadReceipts()
}

function switchFilter(value: ReceiptStatus | 'all') {
  activeFilter.value = value
}

async function voidReceipt(item: ReceiptRow) {
  try {
    await receiptApi.cancel(item.receiptNo, '用户作废')
    uni.showToast({ title: '已作废', icon: 'success' })
    await loadReceipts()
  } catch (err) {
    console.error('作废收款单失败:', err)
    uni.showToast({ title: '作废失败', icon: 'none' })
  }
}

onMounted(() => {
  loadReceipts()
})
</script>

<style lang="scss" scoped>
.rc-page {
  min-height: 100vh;
  background: transparent;padding-bottom: calc(40rpx + env(safe-area-inset-bottom));
}

.rc-summary {
  margin: $uni-spacing-base $uni-spacing-base 0;
  padding: 24rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.rc-summary-main {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 20rpx;
}

.rc-summary-copy {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.rc-summary-title {
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color;
}

.rc-summary-sub {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.rc-summary-icon {
  width: 64rpx;
  height: 64rpx;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-color-primary-soft;
  flex-shrink: 0;
}

.rc-summary-icon image {
  width: 36rpx;
  height: 36rpx;
}

.rc-summary-grid {
  display: flex;
  gap: 10rpx;
  margin-top: 18rpx;
}

.rc-metric {
  flex: 1;
  min-width: 0;
  padding: 16rpx 8rpx;
  border-radius: $uni-border-radius-base;
  background: $uni-bg-color-page;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 5rpx;
}

.rc-metric--amount { background: $uni-color-success-soft; }
.rc-metric--count { background: $uni-color-primary-soft; }
.rc-metric--online { background: $uni-color-warning-soft; }

.rc-metric-value {
  font-size: $zx-font-subtitle;
  font-weight: 800;
  line-height: 1.1;
}

.rc-metric--amount .rc-metric-value { color: $uni-color-success; font-family: 'SF Mono', 'Fira Code', monospace; }
.rc-metric--count .rc-metric-value { color: $uni-color-primary; font-family: 'SF Mono', 'Fira Code', monospace; }
.rc-metric--online .rc-metric-value { color: $uni-color-warning; font-family: 'SF Mono', 'Fira Code', monospace; }

.rc-metric-label {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.rc-search {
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

.rc-search-icon {
  width: 28rpx;
  height: 28rpx;
  flex-shrink: 0;
}

.rc-search-input {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-body;
  color: $uni-text-color;
}

.rc-placeholder { color: $uni-gray-300; }

.rc-search-clear {
  width: 26rpx;
  height: 26rpx;
  flex-shrink: 0;
  opacity: 0.6;
}

.rc-filters {
  white-space: nowrap;
  padding: 18rpx $uni-spacing-base 0;
}

.rc-filter {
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

.rc-filter-count {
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

.rc-filter--active {
  background: $uni-text-color;
  border-color: $uni-text-color;
  color: $uni-text-color-inverse;
  font-weight: 600;
}

.rc-filter--active .rc-filter-count {
  background: rgba(255, 255, 255, 0.2);
  color: $uni-text-color-inverse;
}

.rc-list-head {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  margin: 22rpx $uni-spacing-base 12rpx;
}

.rc-list-title {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.rc-list-count {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.rc-loading {
  padding: 90rpx 0;
  text-align: center;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.rc-list {
  padding: 0 $uni-spacing-base;
}

.rc-card {
  margin-bottom: 16rpx;
  padding: 22rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.rc-card-top {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
  padding-bottom: 14rpx;
  border-bottom: 1rpx dashed $uni-gray-200;
}

.rc-no-wrap {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.rc-no {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
  font-family: 'SF Mono', 'Fira Code', monospace;
  word-break: break-all;
}

.rc-date {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.rc-type {
  flex-shrink: 0;
  padding: 5rpx 14rpx;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-micro;
  font-weight: 600;
}

.rc-type--online { background: $uni-color-primary-soft; color: $uni-color-primary; }
.rc-type--offline { background: $uni-color-success-soft; color: $uni-color-success; }
.rc-type--voided { background: $uni-color-error-soft; color: $uni-color-error; }

.rc-body {
  margin-top: 18rpx;
}

.rc-row {
  display: flex;
  justify-content: space-between;
  align-items: baseline;
  gap: 12rpx;
  margin-bottom: 10rpx;
}

.rc-row:last-child { margin-bottom: 0; }

.rc-label {
  flex-shrink: 0;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
  white-space: nowrap;
}

.rc-value {
  flex: 1;
  min-width: 0;
  text-align: right;
  font-size: $zx-font-caption;
  color: $uni-text-color;
  word-break: break-all;
}

.rc-value--amount {
  font-weight: 700;
  color: $uni-color-primary;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.rc-status-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
  margin-top: 20rpx;
  padding-top: 14rpx;
  border-top: 1rpx solid $uni-gray-50;
}

.rc-status {
  padding: 5rpx 14rpx;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-micro;
  font-weight: 600;
}

.rc-status--active { background: $uni-color-success-soft; color: $uni-color-success; }
.rc-status--voided { background: $uni-color-error-soft; color: $uni-color-error; }
.rc-status--disabled { background: $uni-bg-color-soft; color: $uni-gray-400; }

.rc-more {
  font-size: $zx-font-caption;
  color: $uni-color-error;
  font-weight: 600;
}

.rc-empty {
  display: flex;
  flex-direction: column;
  align-items: center;
  margin: 24rpx $uni-spacing-base 0;
  padding: 60rpx 30rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  text-align: center;
}

.rc-empty-icon {
  width: 84rpx;
  height: 84rpx;
  opacity: 0.55;
}

.rc-empty-title {
  margin-top: 16rpx;
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.rc-empty-sub {
  margin-top: 8rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.rc-bottom-space {
  height: calc(30rpx + env(safe-area-inset-bottom));
}
</style>
