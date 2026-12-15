<template>
  <view class="st-page">
    <page-header title="客户对账" @back="goBack" />

    <!-- 对账概览 -->
    <view class="st-summary">
      <view class="st-summary-main">
        <view class="st-summary-copy">
          <text class="st-summary-title">对账概览</text>
          <text class="st-summary-sub">共 {{ total }} 张对账单</text>
        </view>
        <view class="st-summary-icon">
          <image src="/static/icons/fn-statement.svg" mode="aspectFit" />
        </view>
      </view>
      <view class="st-summary-grid">
        <view class="st-metric st-metric--balance">
          <text class="st-metric-value">¥{{ formatMoney(totalClosing) }}</text>
          <text class="st-metric-label">期末余额</text>
        </view>
        <view class="st-metric st-metric--sales">
          <text class="st-metric-value">¥{{ formatMoney(totalSales) }}</text>
          <text class="st-metric-label">本期销售</text>
        </view>
        <view class="st-metric st-metric--payment">
          <text class="st-metric-value">¥{{ formatMoney(totalPayments) }}</text>
          <text class="st-metric-label">本期收款</text>
        </view>
      </view>
    </view>

    <!-- 搜索 -->
    <view class="st-search">
      <image class="st-search-icon" src="/static/icons/ic/search.svg" mode="aspectFit" />
      <input
        class="st-search-input"
        v-model="keyword"
        type="text"
        placeholder="搜索单号 / 客户名称"
        placeholder-class="st-placeholder"
        confirm-type="search"
        @confirm="onSearch"
      />
      <image class="st-search-clear" v-if="keyword" @tap="clearSearch" src="/static/icons/ic/clear.svg" mode="aspectFit" />
      <view class="st-search-btn" @tap="onSearch">搜索</view>
    </view>

    <!-- 状态筛选 -->
    <view class="st-filters">
      <view
        v-for="f in statusFilters"
        :key="f.value"
        class="st-filter"
        :class="{ 'st-filter--active': statusFilter === f.value }"
        @tap="switchStatus(f.value)"
      >{{ f.label }}</view>
    </view>

    <view class="st-list-head">
      <text class="st-list-title">对账单列表</text>
      <text class="st-list-count">{{ displayList.length }} / {{ total }}</text>
    </view>

    <view class="st-loading" v-if="loading && list.length === 0">加载中...</view>

    <view class="st-list" v-else-if="displayList.length > 0">
      <view class="st-card" v-for="item in displayList" :key="item.statementNo">
        <view class="st-card-top">
          <view class="st-no-wrap">
            <text class="st-no">{{ item.statementNo || '待生成单号' }}</text>
            <text class="st-date">{{ formatDate(item.createdAt) }}</text>
          </view>
          <text class="st-status" :class="'st-status--' + item.status.toLowerCase()">{{ item.statusLabel }}</text>
        </view>

        <view class="st-customer-row">
          <view class="st-avatar">{{ (item.customerName || '客').charAt(0) }}</view>
          <view class="st-customer-info">
            <text class="st-customer-name">{{ item.customerName || '未命名客户' }}</text>
            <text class="st-period">{{ item.periodStart }} ~ {{ item.periodEnd }}</text>
          </view>
          <text class="st-detail" @tap="goDetail(item)">{{ detailNo === item.statementNo ? '收起' : '明细' }} ›</text>
        </view>

        <view class="st-inline-detail" v-if="detailNo === item.statementNo">
          <text class="st-inline-line">单号：{{ item.statementNo }}</text>
          <text class="st-inline-line">客户：{{ item.customerName || '暂无' }}</text>
          <text class="st-inline-line">期间：{{ item.periodStart || '暂无' }} ~ {{ item.periodEnd || '暂无' }}</text>
          <text class="st-inline-line">期末应收：¥{{ formatMoney(item.closingBalance) }}</text>
        </view>

        <view class="st-amount-grid">
          <view class="st-amount-cell">
            <text class="st-amount-label">期初余额</text>
            <text class="st-amount-value">¥{{ formatMoney(item.openingBalance) }}</text>
          </view>
          <view class="st-amount-cell">
            <text class="st-amount-label">销售 / 退货</text>
            <text class="st-amount-value st-amount-value--sales">
              {{ formatMoney(item.totalSales) }} / {{ formatMoney(item.totalReturns) }}
            </text>
          </view>
          <view class="st-amount-cell">
            <text class="st-amount-label">本期收款</text>
            <text class="st-amount-value st-amount-value--success">¥{{ formatMoney(item.totalPayments) }}</text>
          </view>
        </view>

        <view class="st-closing">
          <text class="st-closing-label">期末应收</text>
          <text class="st-closing-value">¥{{ formatMoney(item.closingBalance) }}</text>
        </view>

        <view class="st-card-foot">
          <text class="st-remark">{{ item.remark || (item.confirmedAt ? '确认于 ' + formatDate(item.confirmedAt) : '暂无备注') }}</text>
          <view class="st-actions" v-if="item.status === 'DRAFT'" @tap.stop>
            <view class="st-action st-action--primary" @tap.stop="gateStatementConfirm.enabled && onConfirm(item)">确认</view>
          </view>
          <view class="st-actions" v-else-if="item.status === 'CONFIRMED'" @tap.stop>
            <view class="st-action st-action--paid" @tap.stop="gateStatementConfirm.enabled && onMarkPaid(item)">标记结清</view>
          </view>
          <text class="st-done" v-else>已完成</text>
        </view>
      </view>
    </view>

    <view class="st-empty" v-else-if="!loading">
      <image class="st-empty-icon" src="/static/icons/ic/empty.svg" mode="aspectFit" />
      <text class="st-empty-title">{{ keyword || statusFilter ? '没有匹配的对账单' : '暂无对账单' }}</text>
      <text class="st-empty-sub">对账单生成后会显示在这里</text>
    </view>

    <view class="st-bottom-space"></view>
  </view>
</template>

<script setup lang="ts">
import { businessSettingsState, formatMoneyNumber } from '@/utils/business-settings'
import { computed, onMounted, ref } from 'vue'
import { statementApi, type Statement } from '@/api/modules/statements'
import { usePermissionGate } from '@/composables/usePermissionGate'

const { buttonGate } = usePermissionGate()
const gateStatementConfirm = buttonGate(['customer:statement'])

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/functions/functions' })
}

const statusFilters = [
  { value: '', label: '全部' },
  { value: 'DRAFT', label: '草稿' },
  { value: 'CONFIRMED', label: '已确认' },
  { value: 'PAID', label: '已结清' },
] as const

const list = ref<Statement[]>([])
const keyword = ref('')
const statusFilter = ref('')
const total = ref(0)
const loading = ref(false)

const displayList = computed(() => {
  const k = keyword.value.trim().toLowerCase()
  if (!k) return list.value
  return list.value.filter(item =>
    [item.statementNo, item.customerName, item.customerMobile]
      .some(value => String(value || '').toLowerCase().includes(k))
  )
})

const totalClosing = computed(() => list.value.reduce((sum, item) => sum + item.closingBalance, 0))
const totalSales = computed(() => list.value.reduce((sum, item) => sum + item.totalSales, 0))
const totalPayments = computed(() => list.value.reduce((sum, item) => sum + item.totalPayments, 0))

function formatMoney(value: number | string): string {
  return formatMoneyNumber(value, businessSettingsState)
}

function formatDate(value?: string): string {
  if (!value) return '暂无'
  return String(value).replace('T', ' ').slice(0, 16)
}

async function loadStatements() {
  loading.value = true
  try {
    const res = await statementApi.getList({
      page: 1,
      pageSize: 100,
      status: statusFilter.value || undefined,
    })
    list.value = res.list
    total.value = res.total
  } catch (err) {
    console.error('加载对账单失败:', err)
    uni.showToast({ title: '加载失败', icon: 'none' })
  } finally {
    loading.value = false
  }
}

async function onSearch() {
  const k = keyword.value.trim().toLowerCase()
  if (!k) {
    await loadStatements()
    return
  }
  loading.value = true
  try {
    const res = await statementApi.getList({ page: 1, pageSize: 100, status: statusFilter.value || undefined })
    list.value = res.list.filter(item =>
      [item.statementNo, item.customerName, item.customerMobile]
        .some(value => String(value || '').toLowerCase().includes(k))
    )
    total.value = list.value.length
  } catch (err) {
    console.error('搜索对账单失败:', err)
  } finally {
    loading.value = false
  }
}

function clearSearch() {
  keyword.value = ''
  loadStatements()
}

function switchStatus(value: string) {
  statusFilter.value = value
  loadStatements()
}

const detailNo = ref('')

function goDetail(item: Statement) {
  if (!item.statementNo) {
    uni.showToast({ title: '对账单号缺失', icon: 'none' })
    return
  }
  detailNo.value = detailNo.value === item.statementNo ? '' : item.statementNo
}

async function onConfirm(item: Statement) {
  try {
    await statementApi.confirm(item.statementNo)
    uni.showToast({ title: '已确认', icon: 'success' })
    await loadStatements()
  } catch (err) {
    console.error('确认对账单失败:', err)
    uni.showToast({ title: '确认失败', icon: 'none' })
  }
}

async function onMarkPaid(item: Statement) {
  try {
    await statementApi.markPaid(item.statementNo)
    uni.showToast({ title: '已结清', icon: 'success' })
    await loadStatements()
  } catch (err) {
    console.error('标记结清失败:', err)
    uni.showToast({ title: '操作失败', icon: 'none' })
  }
}

onMounted(() => {
  loadStatements()
})
</script>

<style lang="scss" scoped>
.st-page {
  min-height: 100vh;
  background: transparent;padding-bottom: calc(40rpx + env(safe-area-inset-bottom));
}

.st-summary {
  margin: $uni-spacing-base $uni-spacing-base 0;
  padding: 24rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.st-summary-main {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 20rpx;
}

.st-summary-copy {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.st-summary-title {
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color;
}

.st-summary-sub {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.st-summary-icon {
  width: 64rpx;
  height: 64rpx;
  flex-shrink: 0;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-color-primary-soft;
}

.st-summary-icon image {
  width: 36rpx;
  height: 36rpx;
}

.st-summary-grid {
  display: flex;
  gap: 10rpx;
  margin-top: 18rpx;
}

.st-metric {
  flex: 1;
  min-width: 0;
  padding: 16rpx 8rpx;
  border-radius: $uni-border-radius-base;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 5rpx;
}

.st-metric--balance { background: $uni-color-error-soft; }
.st-metric--sales { background: $uni-color-primary-soft; }
.st-metric--payment { background: $uni-color-success-soft; }

.st-metric-value {
  font-size: $zx-font-subtitle;
  font-weight: 800;
  line-height: 1.1;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.st-metric--balance .st-metric-value { color: $uni-color-error; }
.st-metric--sales .st-metric-value { color: $uni-color-primary; }
.st-metric--payment .st-metric-value { color: $uni-color-success; }

.st-metric-label {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.st-search {
  display: flex;
  align-items: center;
  gap: 10rpx;
  height: 72rpx;
  margin: 20rpx $uni-spacing-base 0;
  padding: 0 8rpx 0 22rpx;
  background: $uni-bg-color;
  border-radius: 36rpx;
  border: 1rpx solid $zx-black-30;
}

.st-search-icon {
  width: 28rpx;
  height: 28rpx;
  flex-shrink: 0;
}

.st-search-input {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-body;
  color: $uni-text-color;
}

.st-placeholder { color: $uni-gray-300; }

.st-search-clear {
  width: 26rpx;
  height: 26rpx;
  flex-shrink: 0;
  opacity: 0.6;
}

.st-search-btn {
  height: 54rpx;
  padding: 0 22rpx;
  flex-shrink: 0;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: 27rpx;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-size: $zx-font-caption;
  font-weight: 600;
}

.st-filters {
  display: flex;
  gap: 10rpx;
  padding: 18rpx $uni-spacing-base 0;
}

.st-filter {
  flex: 1;
  height: 56rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: $uni-border-radius-pill;
  background: $uni-bg-color;
  border: 1rpx solid $zx-black-30;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.st-filter--active {
  background: $uni-text-color;
  border-color: $uni-text-color;
  color: $uni-text-color-inverse;
  font-weight: 600;
}

.st-list-head {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  margin: 22rpx $uni-spacing-base 12rpx;
}

.st-list-title {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.st-list-count {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.st-loading {
  padding: 80rpx 0;
  text-align: center;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.st-list {
  padding: 0 $uni-spacing-base;
}

.st-card {
  margin-bottom: 16rpx;
  padding: 22rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.st-card-top {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
  padding-bottom: 14rpx;
  border-bottom: 1rpx dashed $uni-gray-200;
}

.st-no-wrap {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 5rpx;
}

.st-no {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
  font-family: 'SF Mono', 'Fira Code', monospace;
  word-break: break-all;
}

.st-date {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.st-status {
  flex-shrink: 0;
  padding: 5rpx 14rpx;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-micro;
  font-weight: 600;
}

.st-status--draft { background: $uni-color-warning-soft; color: $uni-color-warning; }
.st-status--confirmed { background: $uni-color-primary-soft; color: $uni-color-primary; }
.st-status--paid { background: $uni-color-success-soft; color: $uni-color-success; }

.st-customer-row {
  display: flex;
  align-items: center;
  gap: 14rpx;
  margin-top: 18rpx;
}

.st-avatar {
  width: 56rpx;
  height: 56rpx;
  flex-shrink: 0;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-color-primary-soft;
  color: $uni-color-primary;
  font-size: $zx-font-caption;
  font-weight: 700;
}

.st-customer-info {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 5rpx;
}

.st-customer-name {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
  word-break: break-all;
}

.st-period {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.st-detail {
  flex-shrink: 0;
  font-size: $zx-font-micro;
  color: $uni-color-primary;
  font-weight: 600;
}

.st-amount-grid {
  display: flex;
  gap: 10rpx;
  margin-top: 18rpx;
}

.st-amount-cell {
  flex: 1;
  min-width: 0;
  padding: 14rpx 6rpx;
  border-radius: $uni-border-radius-base;
  background: $uni-bg-color-page;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 5rpx;
}

.st-amount-label {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.st-amount-value {
  font-size: $zx-font-caption;
  font-weight: 700;
  color: $uni-text-color;
  font-family: 'SF Mono', 'Fira Code', monospace;
  word-break: break-all;
}

.st-amount-value--sales { color: $uni-color-primary; }
.st-amount-value--success { color: $uni-color-success; }

.st-closing {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-top: 14rpx;
  padding: 14rpx 16rpx;
  border-radius: $uni-border-radius-base;
  background: $uni-color-error-soft;
}

.st-closing-label {
  font-size: $zx-font-caption;
  color: $uni-color-error;
}

.st-closing-value {
  font-size: $zx-font-subtitle;
  font-weight: 800;
  color: $uni-color-error;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.st-card-foot {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
  margin-top: 16rpx;
  padding-top: 14rpx;
  border-top: 1rpx solid $uni-gray-50;
}

.st-remark {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
  overflow: hidden;
  white-space: nowrap;
  text-overflow: ellipsis;
}

.st-actions {
  flex-shrink: 0;
  display: flex;
  gap: 10rpx;
}

.st-action {
  height: 54rpx;
  padding: 0 22rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-micro;
  font-weight: 600;
}

.st-action--primary {
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
}

.st-action--paid {
  background: $uni-color-success;
  color: $uni-text-color-inverse;
}

.st-done {
  flex-shrink: 0;
  font-size: $zx-font-micro;
  color: $uni-color-success;
  font-weight: 600;
}

.st-empty {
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

.st-empty-icon {
  width: 84rpx;
  height: 84rpx;
  opacity: 0.55;
}

.st-empty-title {
  margin-top: 16rpx;
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.st-empty-sub {
  margin-top: 8rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.st-inline-detail {
  display: flex;
  flex-direction: column;
  gap: 6rpx;
  margin-top: 12rpx;
  padding: 16rpx 20rpx;
  border-radius: 12rpx;
  background: $uni-bg-color-page;
}

.st-inline-line {
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.st-bottom-space {
  height: calc(30rpx + env(safe-area-inset-bottom));
}
</style>
