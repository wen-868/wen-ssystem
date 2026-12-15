<template>
  <view class="ex-page">
    <page-header title="费用管理" @back="goBack" />

    <!-- 费用概览 -->
    <view class="ex-summary">
      <view class="ex-summary-head">
        <view class="ex-summary-copy">
          <text class="ex-summary-title">费用概览</text>
          <text class="ex-summary-sub">按真实费用单统计</text>
        </view>
        <view class="ex-summary-icon">
          <image src="/static/icons/fn-expense.svg" mode="aspectFit" />
        </view>
      </view>
      <view class="ex-summary-grid">
        <view class="ex-metric ex-metric--amount">
          <text class="ex-metric-value">¥{{ formatMoney(summary.totalAmount) }}</text>
          <text class="ex-metric-label">费用总额</text>
        </view>
        <view class="ex-metric ex-metric--count">
          <text class="ex-metric-value">{{ total }}</text>
          <text class="ex-metric-label">费用单数</text>
        </view>
        <view class="ex-metric ex-metric--pending">
          <text class="ex-metric-value">{{ pendingCount }}</text>
          <text class="ex-metric-label">待审核</text>
        </view>
      </view>
    </view>

    <!-- 类别分布 -->
    <view class="ex-category-card" v-if="summary.byCategory.length > 0">
      <view class="ex-category-head">
        <text class="ex-category-title">费用类别</text>
        <text class="ex-category-sub">按金额排序</text>
      </view>
      <view class="ex-category-list">
        <view class="ex-category-item" v-for="(item, index) in summary.byCategory" :key="item.expenseType">
          <text class="ex-category-rank">{{ String(index + 1).padStart(2, '0') }}</text>
          <text class="ex-category-name">{{ expenseTypeName(item.expenseType) }}</text>
          <view class="ex-category-bar">
            <view class="ex-category-bar-fill" :style="{ width: categoryPercent(item.totalAmount) + '%' }"></view>
          </view>
          <text class="ex-category-amount">¥{{ formatMoney(item.totalAmount) }}</text>
        </view>
      </view>
    </view>

    <!-- 搜索 -->
    <view class="ex-search">
      <image class="ex-search-icon" src="/static/icons/ic/search.svg" mode="aspectFit" />
      <input
        class="ex-search-input"
        v-model="keyword"
        type="text"
        placeholder="搜索单号 / 备注"
        placeholder-class="ex-placeholder"
        confirm-type="search"
        @confirm="onSearch"
      />
      <image class="ex-search-clear" v-if="keyword" @tap="clearSearch" src="/static/icons/ic/clear.svg" mode="aspectFit" />
      <view class="ex-search-btn" @tap="onSearch">搜索</view>
    </view>

    <!-- 状态筛选 -->
    <view class="ex-filters">
      <view
        v-for="f in statusFilters"
        :key="f.value"
        class="ex-filter"
        :class="{ 'ex-filter--active': statusFilter === f.value }"
        @tap="switchStatus(f.value)"
      >{{ f.label }}</view>
    </view>

    <view class="ex-list-head">
      <text class="ex-list-title">费用记录</text>
      <text class="ex-list-count">{{ expenseList.length }} / {{ total }}</text>
    </view>

    <view class="ex-loading" v-if="loading && expenseList.length === 0">加载中...</view>

    <view class="ex-list" v-else-if="expenseList.length > 0">
      <view class="ex-card" v-for="item in expenseList" :key="item.expenseNo" @tap="goDetail(item.expenseNo)">
        <view class="ex-card-top">
          <view class="ex-no-wrap">
            <text class="ex-no">{{ item.expenseNo }}</text>
            <text class="ex-date">{{ formatDate(item.date) }}</text>
          </view>
          <text class="ex-status" :class="'ex-status--' + item.status.toLowerCase()">{{ item.statusName }}</text>
        </view>

        <view class="ex-card-main">
          <view class="ex-type-icon">
            <image src="/static/icons/fn-expense.svg" mode="aspectFit" />
          </view>
          <view class="ex-type-wrap">
            <text class="ex-type">{{ item.typeName }}</text>
            <text class="ex-meta">{{ [item.payee, item.paymentMethod, item.invoiceNo].filter(Boolean).join(' · ') || '未填写付款信息' }}</text>
          </view>
          <text class="ex-amount">¥{{ formatMoney(item.amount) }}</text>
        </view>

        <view class="ex-remark" v-if="item.remark">{{ item.remark }}</view>

        <view class="ex-card-foot">
          <text class="ex-submitter">{{ item.submitterName ? '提交人 ' + item.submitterName : '—' }}</text>
          <view class="ex-actions" v-if="item.status === 'PENDING'" @tap.stop>
            <view class="ex-action ex-action--reject" :disabled="!gateExpenseReject.enabled" @tap.stop="gateExpenseReject.enabled ? onReject(item) : showGateDenied(gateExpenseReject)">作废</view>
            <view class="ex-action ex-action--approve" :disabled="!gateExpenseApprove.enabled" @tap.stop="gateExpenseApprove.enabled ? onApprove(item) : showGateDenied(gateExpenseApprove)">通过</view>
          </view>
          <text class="ex-detail" v-else>查看详情 ›</text>
        </view>
      </view>

      <view class="ex-load-more" v-if="total > expenseList.length">
        <text v-if="loading">加载中...</text>
        <text v-else @tap="loadMore">点击加载更多</text>
      </view>
    </view>

    <view class="ex-empty" v-else-if="!loading">
      <image class="ex-empty-icon" src="/static/icons/ic/empty.svg" mode="aspectFit" />
      <text class="ex-empty-title">{{ keyword || statusFilter ? '没有匹配的费用单' : '暂无费用记录' }}</text>
      <text class="ex-empty-sub">点击底部按钮新增费用单</text>
    </view>

    <!-- 作废原因弹窗 -->
    <view class="ex-modal-mask" v-if="showRejectModal" @tap="showRejectModal = false">
      <view class="ex-modal" @tap.stop>
        <text class="ex-modal-title">作废费用单</text>
        <text class="ex-modal-desc">作废后不可恢复，请填写原因</text>
        <textarea class="ex-modal-textarea" v-model="rejectReason" placeholder="请输入作废原因" placeholder-class="ex-placeholder" />
        <view class="ex-modal-actions">
          <view class="ex-modal-btn" @tap="showRejectModal = false">取消</view>
          <view class="ex-modal-btn ex-modal-btn--danger" @tap="gateExpenseReject.enabled && confirmReject()">确定作废</view>
        </view>
      </view>
    </view>

    <!-- 底部新增 -->
    <view class="ex-fixed-add" @tap="goCreate">
      <text class="ex-fixed-add-icon">+</text>
      <text class="ex-fixed-add-label">新增费用</text>
    </view>

    <view class="ex-bottom-space"></view>
  </view>
</template>

<script setup lang="ts">
import { businessSettingsState, formatMoneyNumber } from '@/utils/business-settings'
import { computed, onMounted, reactive, ref } from 'vue'
import { expenseApi, expenseTypeName, type Expense, type ExpenseSummary } from '@/api/modules/expenses'
import { usePermissionGate } from '@/composables/usePermissionGate'

const { buttonGate } = usePermissionGate()
const gateExpenseApprove = buttonGate(['finance:create'])
const gateExpenseReject = buttonGate(['finance:create'])

function showGateDenied(gate: { hint: string }) {
  uni.showToast({ title: gate.hint || '当前账号没有该操作权限', icon: 'none' })
}

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/functions/functions' })
}

const statusFilters = [
  { value: '', label: '全部' },
  { value: 'PENDING', label: '待审核' },
  { value: 'APPROVED', label: '已通过' },
  { value: 'VOIDED', label: '已作废' },
] as const

const expenseList = ref<Expense[]>([])
const keyword = ref('')
const statusFilter = ref('')
const page = ref(1)
const pageSize = 10
const total = ref(0)
const loading = ref(false)
const summary = reactive<ExpenseSummary>({ totalAmount: 0, byCategory: [] })

const pendingCount = computed(() => expenseList.value.filter(item => item.status === 'PENDING').length)
const maxCategoryAmount = computed(() => Math.max(1, ...summary.byCategory.map(item => item.totalAmount)))

const showRejectModal = ref(false)
const rejectReason = ref('')
const currentExpenseNo = ref('')

function formatMoney(value: number | string): string {
  return formatMoneyNumber(value, businessSettingsState)
}

function formatDate(value?: string): string {
  if (!value) return '暂无'
  return String(value).replace('T', ' ').slice(0, 16)
}

function categoryPercent(value: number): number {
  return Math.max(4, Math.min(100, Math.round((value / maxCategoryAmount.value) * 100)))
}

async function loadExpenses(reset = false) {
  if (loading.value) return
  if (reset) {
    page.value = 1
    expenseList.value = []
  }
  loading.value = true
  try {
    const res = await expenseApi.list({
      page: page.value,
      pageSize,
      status: statusFilter.value || undefined,
    })
    expenseList.value = reset ? res.list : [...expenseList.value, ...res.list]
    total.value = res.total
  } catch (err) {
    console.error('加载费用列表失败:', err)
    if (reset) {
      expenseList.value = []
      total.value = 0
    }
  } finally {
    loading.value = false
  }
}

async function loadSummary() {
  try {
    const res = await expenseApi.summary()
    summary.totalAmount = res.totalAmount
    summary.byCategory = res.byCategory
  } catch (err) {
    console.error('加载费用汇总失败:', err)
  }
}

async function onSearch() {
  const k = keyword.value.trim().toLowerCase()
  if (!k) {
    loadExpenses(true)
    return
  }
  // 后端列表不支持 keyword/remark 查询，按已加载记录做真实本地筛选，不伪造数据。
  page.value = 1
  loading.value = true
  try {
    const res = await expenseApi.list({ page: 1, pageSize: 100, status: statusFilter.value || undefined })
    const rows = res.list.filter(item =>
      [item.expenseNo, item.remark, item.typeName, item.payee]
        .some(value => String(value || '').toLowerCase().includes(k))
    )
    expenseList.value = rows
    total.value = rows.length
  } catch (err) {
    console.error('搜索费用失败:', err)
  } finally {
    loading.value = false
  }
}

function clearSearch() {
  keyword.value = ''
  loadExpenses(true)
}

function switchStatus(value: string) {
  statusFilter.value = value
  loadExpenses(true)
}

function loadMore() {
  if (loading.value || expenseList.value.length >= total.value) return
  page.value++
  loadExpenses(false)
}

function goDetail(expenseNo: string) {
  uni.navigateTo({ url: `/pages-sub/finance/finance/expense-detail?id=${expenseNo}` })
}

function goCreate() {
  uni.navigateTo({ url: '/pages-sub/finance/finance/expense-create' })
}

async function onApprove(item: Expense) {
  try {
    await expenseApi.approve(item.expenseNo)
    uni.showToast({ title: '审核通过', icon: 'success' })
    await Promise.all([loadExpenses(true), loadSummary()])
  } catch (err) {
    console.error('审核费用失败:', err)
    uni.showToast({ title: '操作失败', icon: 'none' })
  }
}

function onReject(item: Expense) {
  currentExpenseNo.value = item.expenseNo
  rejectReason.value = ''
  showRejectModal.value = true
}

async function confirmReject() {
  if (!rejectReason.value.trim()) {
    uni.showToast({ title: '请输入作废原因', icon: 'none' })
    return
  }
  if (!currentExpenseNo.value) return
  try {
    await expenseApi.reject(currentExpenseNo.value, rejectReason.value.trim())
    showRejectModal.value = false
    uni.showToast({ title: '已作废', icon: 'success' })
    await Promise.all([loadExpenses(true), loadSummary()])
  } catch (err) {
    console.error('作废费用失败:', err)
    uni.showToast({ title: '操作失败', icon: 'none' })
  }
}

onMounted(() => {
  loadExpenses(true)
  loadSummary()
})
</script>

<style lang="scss" scoped>
.ex-page {
  min-height: 100vh;
  background: transparent;padding-bottom: calc(160rpx + env(safe-area-inset-bottom));
}

.ex-summary,
.ex-category-card {
  margin: $uni-spacing-base $uni-spacing-base 0;
  padding: 24rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.ex-summary-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 20rpx;
}

.ex-summary-copy {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.ex-summary-title {
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color;
}

.ex-summary-sub {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.ex-summary-icon {
  width: 64rpx;
  height: 64rpx;
  flex-shrink: 0;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-color-error-soft;
}

.ex-summary-icon image {
  width: 36rpx;
  height: 36rpx;
}

.ex-summary-grid {
  display: flex;
  gap: 10rpx;
  margin-top: 18rpx;
}

.ex-metric {
  flex: 1;
  min-width: 0;
  padding: 16rpx 8rpx;
  border-radius: $uni-border-radius-base;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 5rpx;
}

.ex-metric--amount { background: $uni-color-error-soft; }
.ex-metric--count { background: $uni-color-primary-soft; }
.ex-metric--pending { background: $uni-color-warning-soft; }

.ex-metric-value {
  font-size: $zx-font-subtitle;
  font-weight: 800;
  line-height: 1.1;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.ex-metric--amount .ex-metric-value { color: $uni-color-error; }
.ex-metric--count .ex-metric-value { color: $uni-color-primary; }
.ex-metric--pending .ex-metric-value { color: $uni-color-warning; }

.ex-metric-label {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.ex-category-head {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  margin-bottom: 12rpx;
}

.ex-category-title {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.ex-category-sub {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.ex-category-list {
  display: flex;
  flex-direction: column;
  gap: 12rpx;
}

.ex-category-item {
  display: flex;
  align-items: center;
  gap: 10rpx;
}

.ex-category-rank {
  width: 28rpx;
  flex-shrink: 0;
  font-size: $zx-font-micro;
  color: $uni-gray-300;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.ex-category-name {
  width: 120rpx;
  flex-shrink: 0;
  font-size: $zx-font-caption;
  color: $uni-text-color;
}

.ex-category-bar {
  flex: 1;
  height: 8rpx;
  border-radius: 4rpx;
  background: $uni-gray-100;
  overflow: hidden;
}

.ex-category-bar-fill {
  height: 100%;
  border-radius: 4rpx;
  background: $uni-color-primary;
}

.ex-category-amount {
  width: 130rpx;
  flex-shrink: 0;
  text-align: right;
  font-size: $zx-font-micro;
  font-weight: 600;
  color: $uni-text-color;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.ex-search {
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

.ex-search-icon {
  width: 28rpx;
  height: 28rpx;
  flex-shrink: 0;
}

.ex-search-input {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-body;
  color: $uni-text-color;
}

.ex-placeholder { color: $uni-gray-300; }

.ex-search-clear {
  width: 26rpx;
  height: 26rpx;
  flex-shrink: 0;
  opacity: 0.6;
}

.ex-search-btn {
  height: 54rpx;
  padding: 0 22rpx;
  flex-shrink: 0;
  border-radius: 27rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-size: $zx-font-caption;
  font-weight: 600;
}

.ex-filters {
  display: flex;
  gap: 10rpx;
  padding: 18rpx $uni-spacing-base 0;
}

.ex-filter {
  flex: 1;
  height: 56rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: $uni-border-radius-pill;
  border: 1rpx solid $zx-black-30;
  background: $uni-bg-color;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.ex-filter--active {
  background: $uni-text-color;
  border-color: $uni-text-color;
  color: $uni-text-color-inverse;
  font-weight: 600;
}

.ex-list-head {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  margin: 22rpx $uni-spacing-base 12rpx;
}

.ex-list-title {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.ex-list-count {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.ex-loading {
  padding: 80rpx 0;
  text-align: center;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.ex-list {
  padding: 0 $uni-spacing-base;
}

.ex-card {
  margin-bottom: 16rpx;
  padding: 22rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.ex-card-top {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
  padding-bottom: 14rpx;
  border-bottom: 1rpx dashed $uni-gray-200;
}

.ex-no-wrap {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 5rpx;
}

.ex-no {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
  font-family: 'SF Mono', 'Fira Code', monospace;
  word-break: break-all;
}

.ex-date {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.ex-status {
  flex-shrink: 0;
  padding: 5rpx 14rpx;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-micro;
  font-weight: 600;
}

.ex-status--pending { background: $uni-color-warning-soft; color: $uni-color-warning; }
.ex-status--approved { background: $uni-color-success-soft; color: $uni-color-success; }
.ex-status--voided,
.ex-status--rejected { background: $uni-color-error-soft; color: $uni-color-error; }

.ex-card-main {
  display: flex;
  align-items: center;
  gap: 14rpx;
  margin-top: 18rpx;
}

.ex-type-icon {
  width: 56rpx;
  height: 56rpx;
  flex-shrink: 0;
  border-radius: 18rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-color-error-soft;
}

.ex-type-icon image {
  width: 32rpx;
  height: 32rpx;
}

.ex-type-wrap {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 5rpx;
}

.ex-type {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
  word-break: break-all;
}

.ex-meta {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
  word-break: break-all;
}

.ex-amount {
  flex-shrink: 0;
  font-size: $zx-font-subtitle;
  font-weight: 800;
  color: $uni-color-error;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.ex-remark {
  margin-top: 12rpx;
  padding: 12rpx 14rpx;
  border-radius: $uni-border-radius-base;
  background: $uni-bg-color-page;
  font-size: $zx-font-micro;
  line-height: 1.5;
  color: $uni-gray-500;
}

.ex-card-foot {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
  margin-top: 18rpx;
  padding-top: 14rpx;
  border-top: 1rpx solid $uni-gray-50;
}

.ex-submitter {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
  overflow: hidden;
  white-space: nowrap;
  text-overflow: ellipsis;
}

.ex-actions {
  display: flex;
  gap: 10rpx;
  flex-shrink: 0;
}

.ex-action {
  height: 54rpx;
  padding: 0 22rpx;
  border-radius: $uni-border-radius-pill;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-micro;
  font-weight: 600;
}

.ex-action--reject {
  background: $uni-color-error-soft;
  color: $uni-color-error;
}

.ex-action--approve {
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
}

.ex-detail {
  flex-shrink: 0;
  font-size: $zx-font-micro;
  color: $uni-color-primary;
  font-weight: 600;
}

.ex-load-more {
  padding: 18rpx 0;
  text-align: center;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.ex-empty {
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

.ex-empty-icon {
  width: 84rpx;
  height: 84rpx;
  opacity: 0.55;
}

.ex-empty-title {
  margin-top: 16rpx;
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.ex-empty-sub {
  margin-top: 8rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.ex-modal-mask {
  position: fixed;
  inset: 0;
  z-index: 100;
  background: $zx-black-500;
  display: flex;
  align-items: center;
  justify-content: center;
}

.ex-modal {
  width: 600rpx;
  padding: 36rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
}

.ex-modal-title {
  display: block;
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color;
  text-align: center;
}

.ex-modal-desc {
  display: block;
  margin-top: 10rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
  text-align: center;
}

.ex-modal-textarea {
  width: 100%;
  height: 180rpx;
  margin-top: 24rpx;
  padding: 18rpx;
  box-sizing: border-box;
  border-radius: $uni-border-radius-base;
  background: $uni-bg-color-page;
  border: 1rpx solid $zx-black-30;
  font-size: $zx-font-caption;
  color: $uni-text-color;
}

.ex-modal-actions {
  display: flex;
  gap: 12rpx;
  margin-top: 24rpx;
}

.ex-modal-btn {
  flex: 1;
  height: 76rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: $uni-border-radius-pill;
  background: $uni-bg-color-page;
  color: $uni-gray-500;
  font-size: $zx-font-caption;
  font-weight: 600;
}

.ex-modal-btn--danger {
  background: $uni-color-error;
  color: $uni-text-color-inverse;
}

.ex-fixed-add {
  position: fixed;
  left: 24rpx;
  right: 24rpx;
  bottom: calc(20rpx + env(safe-area-inset-bottom));
  height: 88rpx;
  z-index: 20;
  border-radius: $uni-border-radius-pill;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 10rpx;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  box-shadow: 0 10rpx 28rpx $zx-primary-250;
}

.ex-fixed-add:active { transform: scale(0.98); }

.ex-fixed-add-icon {
  font-size: $zx-font-headline;
  line-height: 1;
  font-weight: 300;
  margin-top: -4rpx;
}

.ex-fixed-add-label {
  font-size: $zx-font-body;
  font-weight: 600;
}

.ex-bottom-space {
  height: calc(30rpx + env(safe-area-inset-bottom));
}
</style>
