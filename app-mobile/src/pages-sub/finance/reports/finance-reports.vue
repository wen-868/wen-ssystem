<template>
  <view class="finance-reports-page">
    <page-header title="财务报表" @back="goBack" />

    <form ref="formRef" :model="filterForm" class="filter-form">
      <view class="filter-row">
        <picker mode="date" :value="filterForm.startDate" @change="onStartDateChange">
          <view class="filter-item">
            <text class="filter-label">开始日期</text>
            <text class="filter-value">{{ filterForm.startDate || '请选择' }}</text>
          </view>
        </picker>
        <picker mode="date" :value="filterForm.endDate" @change="onEndDateChange">
          <view class="filter-item">
            <text class="filter-label">结束日期</text>
            <text class="filter-value">{{ filterForm.endDate || '请选择' }}</text>
          </view>
        </picker>
      </view>
      <button class="query-btn" @tap="onQuery">查询</button>
    </form>

    <view class="summary-section">
      <view class="summary-card">
        <view class="summary-row">
          <view class="summary-item summary-item--income">
            <text class="summary-value">¥{{ formatMoney(summary.totalIncome) }}</text>
            <text class="summary-label">总收入</text>
          </view>
          <view class="summary-divider"></view>
          <view class="summary-item summary-item--expense">
            <text class="summary-value">¥{{ formatMoney(summary.totalExpense) }}</text>
            <text class="summary-label">总支出</text>
          </view>
        </view>
        <view class="summary-row summary-row--second">
          <view class="summary-item summary-item--profit">
            <text class="summary-value">¥{{ formatMoney(summary.profit) }}</text>
            <text class="summary-label">净利润</text>
            <text class="summary-trend" :class="summary.profit >= 0 ? 'trend-up' : 'trend-down'">
              {{ summary.profit >= 0 ? '+' : '' }}{{ summary.profitMargin }}%
            </text>
          </view>
          <view class="summary-divider"></view>
          <view class="summary-item">
            <text class="summary-value">¥{{ formatMoney(summary.cashFlow) }}</text>
            <text class="summary-label">现金流</text>
          </view>
        </view>
      </view>
    </view>

    <view class="section">
      <view class="section-title">收支趋势</view>
      <view class="chart-placeholder">
        <image class="chart-icon ic" src="/static/icons/ic/chart.svg" mode="aspectFit"/>
        <text class="chart-text">图表加载中...</text>
      </view>
    </view>

    <view class="section">
      <view class="section-title">收入来源</view>
      <view class="category-list">
        <view class="category-item" v-for="item in incomeCategory" :key="item.name">
          <view class="category-info">
            <text class="category-name">{{ item.name }}</text>
            <view class="category-bar-wrap category-bar-wrap--income">
              <view class="category-bar category-bar--income" :style="{ width: item.percent + '%' }"></view>
            </view>
          </view>
          <view class="category-data">
            <text class="category-amount category-amount--income">¥{{ formatMoney(item.amount) }}</text>
            <text class="category-percent">{{ item.percent }}%</text>
          </view>
        </view>
        <view class="empty-row" v-if="incomeCategory.length === 0">暂无收入分类数据</view>
      </view>
    </view>

    <view class="section">
      <view class="section-title">支出分类</view>
      <view class="category-list">
        <view class="category-item" v-for="item in expenseCategory" :key="item.name">
          <view class="category-info">
            <text class="category-name">{{ item.name }}</text>
            <view class="category-bar-wrap category-bar-wrap--expense">
              <view class="category-bar category-bar--expense" :style="{ width: item.percent + '%' }"></view>
            </view>
          </view>
          <view class="category-data">
            <text class="category-amount category-amount--expense">¥{{ formatMoney(item.amount) }}</text>
            <text class="category-percent">{{ item.percent }}%</text>
          </view>
        </view>
        <view class="empty-row" v-if="expenseCategory.length === 0">暂无支出分类数据</view>
      </view>
    </view>

    <view class="section">
      <view class="section-title">
        <text>资金流水</text>
        <text class="title-more" @tap="goDetail">查看全部</text>
      </view>
      <view class="cash-flow-list">
        <view class="cash-flow-item" v-for="item in cashFlowList" :key="item.id">
          <view class="cash-flow-left">
            <text class="cash-flow-type" :class="item.type === 'income' ? 'type-income' : 'type-expense'">
              {{ item.type === 'income' ? '收入' : '支出' }}
            </text>
            <text class="cash-flow-desc">{{ item.description }}</text>
          </view>
          <view class="cash-flow-right">
            <text class="cash-flow-amount" :class="item.type === 'income' ? 'amount-income' : 'amount-expense'">
              {{ item.type === 'income' ? '+' : '-' }}¥{{ formatMoney(item.amount) }}
            </text>
            <text class="cash-flow-date">{{ item.date }}</text>
          </view>
        </view>
        <view class="empty-row" v-if="cashFlowList.length === 0">暂无资金流水数据</view>
      </view>
    </view>

    <view class="safe-bottom"></view>

    <view class="detail-mask" v-if="cashFlowDetailVisible" @tap="closeCashFlowDetail">
      <view class="detail-sheet" @tap.stop>
        <view class="detail-head">
          <view class="detail-head-copy">
            <text class="detail-title">资金流水明细</text>
            <text class="detail-sub" v-if="filterForm.startDate || filterForm.endDate">
              {{ filterForm.startDate || '不限' }} 至 {{ filterForm.endDate || '不限' }}
            </text>
          </view>
          <text class="detail-close" @tap="closeCashFlowDetail">×</text>
        </view>
        <scroll-view class="detail-body" scroll-y>
          <view class="empty-row" v-if="cashFlowDetailLoading">正在加载流水...</view>
          <view class="empty-row" v-else-if="cashFlowDetailList.length === 0">暂无资金流水明细</view>
          <view class="flow-detail-item" v-for="item in cashFlowDetailList" :key="item.id">
            <view class="flow-detail-top">
              <text class="flow-detail-type" :class="isIncomeType(item.transactionType) ? 'type-income' : 'type-expense'">
                {{ transactionTypeLabel(item.transactionType) }}
              </text>
              <text class="flow-detail-date">{{ item.transactionDate || item.createdAt || '暂无' }}</text>
            </view>
            <view class="flow-detail-main">
              <text class="flow-detail-desc">{{ item.remark || item.relatedNo || '资金流水' }}</text>
              <text class="flow-detail-amount">¥{{ formatMoney(item.amount) }}</text>
            </view>
            <text class="flow-detail-meta" v-if="item.relatedNo">关联单号：{{ item.relatedNo }}</text>
            <text class="flow-detail-meta" v-if="item.balanceBefore || item.balanceAfter">
              变动前 ¥{{ formatMoney(item.balanceBefore) }} · 变动后 ¥{{ formatMoney(item.balanceAfter) }}
            </text>
          </view>
        </scroll-view>
      </view>
    </view>
  </view>
</template>

<script setup lang="ts">
function goBack(){ uni.navigateBack() }

import { ref, reactive, onMounted } from 'vue'
import { useFormValidation, type Rules } from '@/composables/useFormValidation'
import { reportsApi, type FinanceSummary, type IncomeCategory, type ExpenseCategory, type CashFlowItem, type CashFlowDetailItem } from '@/api/modules/reports'

const formRef = ref<any>(null)
const filterForm = reactive({
  startDate: '',
  endDate: '',
})
const filterRules: Rules = {
  startDate: [{ required: false }],
  endDate: [{ required: false }],
}
const { errors, validate, clearError } = useFormValidation(filterForm, filterRules)

const summary = ref<FinanceSummary>({
  totalIncome: 0,
  totalExpense: 0,
  profit: 0,
  profitMargin: 0,
  cashFlow: 0,
})

const incomeCategory = ref<IncomeCategory[]>([])
const expenseCategory = ref<ExpenseCategory[]>([])
const cashFlowList = ref<CashFlowItem[]>([])
const cashFlowDetailList = ref<CashFlowDetailItem[]>([])
const cashFlowDetailVisible = ref(false)
const cashFlowDetailLoading = ref(false)

function formatMoney(value: number | string): string {
  const num = Number(value ?? 0)
  return (Number.isFinite(num) ? num : 0).toLocaleString('zh-CN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })
}

function onStartDateChange(e: any) {
  filterForm.startDate = e?.detail?.value || ''
}

function onEndDateChange(e: any) {
  filterForm.endDate = e?.detail?.value || ''
}

async function onQuery() {
  await validate()
  loadReportData()
}

function isIncomeType(type: string): boolean {
  const value = String(type || '').toUpperCase()
  return value.includes('INCOME') || value.includes('RECEIPT')
}

function transactionTypeLabel(type: string): string {
  const value = String(type || '').toUpperCase()
  if (value.includes('PAYMENT')) return '付款'
  if (value.includes('EXPENSE')) return '支出'
  if (value.includes('INCOME') || value.includes('RECEIPT')) return '收入'
  return type || '流水'
}

async function goDetail() {
  cashFlowDetailVisible.value = true
  cashFlowDetailLoading.value = true
  try {
    const res = await reportsApi.getCashFlowDetail({
      startDate: filterForm.startDate || undefined,
      endDate: filterForm.endDate || undefined,
      page: 1,
      pageSize: 100,
    })
    cashFlowDetailList.value = res.list
  } catch (err) {
    console.error('加载资金流水明细失败:', err)
    cashFlowDetailList.value = []
    uni.showToast({ title: '加载资金流水失败', icon: 'none' })
  } finally {
    cashFlowDetailLoading.value = false
  }
}

function closeCashFlowDetail() {
  cashFlowDetailVisible.value = false
}

async function loadReportData() {
  try {
    const params = {
      startDate: filterForm.startDate || undefined,
      endDate: filterForm.endDate || undefined,
    }

    const [summaryRes, incomeCat, expenseCat, cashFlowRes] = await Promise.all([
      reportsApi.getFinanceSummary(params),
      reportsApi.getIncomeCategory(params),
      reportsApi.getExpenseCategory(params),
      reportsApi.getCashFlowDetail({ ...params, page: 1, pageSize: 10 }),
    ])

    summary.value = summaryRes
    incomeCategory.value = incomeCat
    expenseCategory.value = expenseCat
    cashFlowList.value = cashFlowRes.list.map((item) => ({
      id: item.id,
      date: item.transactionDate || item.createdAt || '',
      type: isIncomeType(item.transactionType) ? 'income' : 'expense',
      amount: Math.abs(Number(item.amount ?? 0)),
      description: item.remark || item.relatedNo || transactionTypeLabel(item.transactionType),
    }))
  } catch (err) {
    console.error('加载财务报表失败:', err)
  }
}

onMounted(() => { loadReportData() })
</script>

<style lang="scss" scoped>
.finance-reports-page { min-height: 100vh; background: transparent;}
.page-header {
  padding: 24rpx 32rpx;
  padding-top: calc(24rpx + var(--safe-top));
  background: $uni-bg-color;
}
.header-title { font-size: $zx-font-title; font-weight: 700; color: $uni-gray-700; }
.filter-form {
  margin: $uni-spacing-sm $uni-spacing-base;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  padding: $uni-spacing-md $uni-spacing-base;
  box-shadow: $uni-shadow-card-sm;
}
.filter-row {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: $uni-spacing-base;
  padding: $uni-spacing-sm 0;
}
.filter-item {
  flex: 1;
  display: flex; flex-direction: column;
  gap: $uni-spacing-xs;
}
.filter-label { font-size: $zx-font-caption; color: $uni-gray-400; }
.filter-value { font-size: $zx-font-body; color: $uni-gray-700; font-weight: 500; }
.query-btn {
  width: 100%;
  height: 72rpx;
  background: linear-gradient(135deg, $uni-color-purple, $uni-color-purple-light);
  border-radius: 36rpx;
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color-inverse;
  margin-top: 16rpx;
  border: none;
}
.query-btn::after { border: none; }
.summary-section { padding: 0 $uni-spacing-lg $uni-spacing-base; }
.summary-card {
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  padding: $uni-spacing-base;
  box-shadow: $uni-shadow-card-sm;
}
.summary-row {
  display: flex;
  align-items: center;
  padding: $uni-spacing-xs 0;
}
.summary-row--second {
  border-top: 1rpx dashed $uni-gray-100;
  margin-top: $uni-spacing-sm;
  padding-top: $uni-spacing-base;
}
.summary-item {
  flex: 1;
  display: flex; flex-direction: column;
  align-items: center;
  gap: $uni-spacing-xs;
}
.summary-item--income .summary-value { color: $uni-color-success; }
.summary-item--expense .summary-value { color: $uni-color-error; }
.summary-item--profit .summary-value { color: $uni-color-primary; }
.summary-value { font-size: $zx-font-subtitle; font-weight: 700; color: $uni-gray-700; }
.summary-label { font-size: $zx-font-caption; color: $uni-gray-400; }
.summary-trend { font-size: $zx-font-micro; margin-top: 4rpx; }
.trend-up { color: $uni-color-success; }
.trend-down { color: $uni-color-error; }
.summary-divider {
  width: 1rpx; height: 48rpx;
  background: $uni-gray-100;
}
.section { padding: 0 $uni-spacing-lg $uni-spacing-base; }
.section-title {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-gray-700;
  margin-bottom: $uni-spacing-sm;
  display: flex;
  justify-content: space-between;
  align-items: center;
}
.title-more { font-size: $zx-font-caption; color: $uni-color-purple; font-weight: 400; }
.chart-placeholder {
  background: $uni-bg-color;
  border-radius: 16rpx;
  height: 360rpx;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 16rpx;
  box-shadow: 0 2rpx 12rpx $zx-black-40;
}
.chart-icon { font-size: $zx-icon-lg; color: $uni-gray-300; }
.chart-text { font-size: $zx-font-body; color: $uni-gray-300; }
.category-list {
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  padding: 0 $uni-spacing-lg;
  box-shadow: $uni-shadow-card-sm;
}
.category-item {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: $uni-spacing-md 0;
  border-bottom: 1rpx solid $uni-bg-color-grey;
}
.category-item:last-child { border-bottom: none; }
.category-info {
  flex: 1;
  display: flex; flex-direction: column;
  gap: 10rpx;
  margin-right: $uni-spacing-base;
}
.category-name { font-size: $zx-font-body; color: $uni-gray-700; font-weight: 500; }
.category-bar-wrap {
  height: 12rpx;
  border-radius: 6rpx;
  overflow: hidden;
}
.category-bar-wrap--income { background: $uni-color-success-soft; }
.category-bar-wrap--expense { background: $uni-color-error-soft; }
.category-bar {
  height: 100%;
  border-radius: 6rpx;
  min-width: 20rpx;
}
.category-bar--income { background: linear-gradient(90deg, $uni-color-success, $uni-color-success); }
.category-bar--expense { background: linear-gradient(90deg, $uni-color-error, $uni-color-error); }
.category-data {
  display: flex; flex-direction: column;
  align-items: flex-end;
  gap: 4rpx;
  flex-shrink: 0;
}
.category-amount { font-size: $zx-font-body; font-weight: 600; }
.category-amount--income { color: $uni-color-success; }
.category-amount--expense { color: $uni-color-error; }
.category-percent { font-size: $zx-font-caption; color: $uni-gray-400; }
.cash-flow-list {
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  padding: 0 $uni-spacing-lg;
  box-shadow: $uni-shadow-card-sm;
}
.cash-flow-item {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: $uni-spacing-md 0;
  border-bottom: 1rpx solid $uni-bg-color-grey;
}
.cash-flow-item:last-child { border-bottom: none; }
.cash-flow-left {
  flex: 1;
  display: flex; flex-direction: column;
  gap: 6rpx;
  min-width: 0;
}
.cash-flow-type {
  font-size: $zx-font-micro;
  padding: 4rpx $uni-spacing-sm;
  border-radius: $uni-border-radius-xs;
  align-self: flex-start;
}
.type-income { background: $uni-color-success-soft; color: $uni-color-success; }
.type-expense { background: $uni-color-error-soft; color: $uni-color-error; }
.cash-flow-desc {
  font-size: $zx-font-body;
  color: $uni-gray-700;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}
.cash-flow-right {
  display: flex; flex-direction: column;
  align-items: flex-end;
  gap: 4rpx;
  flex-shrink: 0;
}
.cash-flow-amount {
  font-size: $zx-font-body;
  font-weight: 600;
}
.amount-income { color: $uni-color-success; }
.amount-expense { color: $uni-color-error; }
.cash-flow-date { font-size: $zx-font-caption; color: $uni-gray-400; }
.empty-row {
  padding: 40rpx 0;
  text-align: center;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}
.detail-mask {
  position: fixed;
  top: 0;
  right: 0;
  bottom: 0;
  left: 0;
  z-index: 999;
  display: flex;
  align-items: flex-end;
  background: $zx-black-500;
}
.detail-sheet {
  width: 100%;
  max-height: 82vh;
  display: flex;
  flex-direction: column;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-sm $uni-border-radius-sm 0 0;
}
.detail-head {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 20rpx;
  padding: 24rpx 32rpx;
  border-bottom: 1rpx solid $uni-gray-100;
}
.detail-head-copy { display: flex; flex-direction: column; gap: 6rpx; }
.detail-title { font-size: $zx-font-subtitle; font-weight: 600; color: $uni-gray-700; }
.detail-sub { font-size: $zx-font-caption; color: $uni-gray-400; }
.detail-close { padding: 4rpx 12rpx; font-size: $zx-font-subtitle; color: $uni-gray-400; }
.detail-body { flex: 1; max-height: 60vh; padding: 8rpx 32rpx 30rpx; }
.flow-detail-item {
  padding: 24rpx 0;
  border-bottom: 1rpx solid $uni-bg-color-grey;
  display: flex;
  flex-direction: column;
  gap: 10rpx;
}
.flow-detail-item:last-child { border-bottom: none; }
.flow-detail-top,
.flow-detail-main {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
}
.flow-detail-type {
  padding: 4rpx $uni-spacing-sm;
  border-radius: $uni-border-radius-xs;
  font-size: $zx-font-micro;
}
.flow-detail-date,
.flow-detail-meta { font-size: $zx-font-caption; color: $uni-gray-400; }
.flow-detail-desc { flex: 1; font-size: $zx-font-body; color: $uni-gray-700; }
.flow-detail-amount { font-size: $zx-font-body; font-weight: 700; color: $uni-color-primary; }
.safe-bottom { height: 40rpx; }
</style>

