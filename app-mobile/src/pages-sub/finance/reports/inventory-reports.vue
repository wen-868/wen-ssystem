<template>
  <view class="inventory-reports-page">
    <page-header title="库存报表" @back="goBack" />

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
          <view class="summary-item">
            <text class="summary-value">{{ fmtQty(summary.totalQty) }}</text>
            <text class="summary-label">库存总量</text>
          </view>
          <view class="summary-divider"></view>
          <view class="summary-item">
            <text class="summary-value">¥{{ fmtMoney(summary.totalValue) }}</text>
            <text class="summary-label">库存总值</text>
          </view>
          <view class="summary-divider"></view>
          <view class="summary-item">
            <text class="summary-value">{{ summary.warningCount }}</text>
            <text class="summary-label">预警商品</text>
          </view>
        </view>
      </view>
    </view>

    <view class="section">
      <view class="section-title">库存周转率</view>
      <view class="chart-placeholder">
        <image class="chart-icon ic" src="/static/icons/ic/chart.svg" mode="aspectFit"/>
        <text class="chart-text">图表加载中...</text>
      </view>
    </view>

    <view class="section">
      <view class="section-title">商品库存排行</view>
      <view class="rank-list">
        <view class="rank-item" v-for="(item, idx) in rankList" :key="item.id">
          <view class="rank-num" :class="'rank-' + (idx + 1)">{{ idx + 1 }}</view>
          <view class="rank-info">
            <text class="rank-name">{{ item.name }}</text>
            <text class="rank-spec">{{ item.spec }}</text>
          </view>
          <view class="rank-data">
            <text class="rank-qty">{{ fmtQty(item.qty) }}件</text>
            <text class="rank-value">¥{{ fmtMoney(item.value) }}</text>
          </view>
        </view>
      </view>
    </view>

    <view class="section">
      <view class="section-title">
        <text>出入库明细</text>
        <text class="title-more" @tap="goDetail">{{ showAllDetail ? '收起' : '查看全部' }}</text>
      </view>
      <view class="detail-list">
        <view class="detail-item" v-for="item in detailList" :key="item.id">
          <view class="detail-left">
            <text class="detail-type" :class="item.type === 'in' ? 'type-in' : 'type-out'">
              {{ item.type === 'in' ? '入库' : '出库' }}
            </text>
            <text class="detail-name">{{ item.productName }}</text>
          </view>
          <view class="detail-right">
            <text class="detail-qty" :class="item.type === 'in' ? 'qty-in' : 'qty-out'">
              {{ item.type === 'in' ? '+' : '-' }}{{ fmtQty(item.qty) }}
            </text>
            <text class="detail-date">{{ item.date }}</text>
          </view>
        </view>
      </view>
    </view>

    <view class="safe-bottom"></view>
  </view>
</template>

<script setup lang="ts">
import { businessSettingsState, formatMoneyNumber, formatQuantityNumber } from '@/utils/business-settings'
function fmtMoney(value: any): string { return formatMoneyNumber(value, businessSettingsState) }
function fmtQty(value: any): string { return formatQuantityNumber(value, businessSettingsState) }
function goBack(){ uni.navigateBack() }

import { ref, reactive, onMounted } from 'vue'
import { useFormValidation, type Rules } from '@/composables/useFormValidation'
import { reportsApi } from '@/api/modules/reports'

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

const summary = ref<any>({
  totalQty: 0,
  totalValue: 0,
  warningCount: 0,
})

const rankList = ref<any[]>([])
const detailList = ref<any[]>([])
const trendList = ref<any[]>([])
const showAllDetail = ref(false)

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
async function goDetail() {
  showAllDetail.value = !showAllDetail.value
  await loadInventoryDetails(showAllDetail.value ? 100 : 20)
}

async function loadInventoryDetails(pageSize: number) {
  detailList.value = await reportsApi.getInventoryDetail({
    startDate: filterForm.startDate || undefined,
    endDate: filterForm.endDate || undefined,
    type: 'all',
    page: 1,
    pageSize,
  })
}

async function loadReportData() {
  try {
    const [summaryData, trendData, rankData, detailData] = await Promise.all([
      reportsApi.getInventorySummary({
        startDate: filterForm.startDate || undefined,
        endDate: filterForm.endDate || undefined
      }),
      reportsApi.getInventoryTrend({
        startDate: filterForm.startDate || undefined,
        endDate: filterForm.endDate || undefined,
        period: 'day'
      }),
      reportsApi.getInventoryRank({ limit: 10 }),
      reportsApi.getInventoryDetail({
        startDate: filterForm.startDate || undefined,
        endDate: filterForm.endDate || undefined,
        type: 'all',
        page: 1,
        pageSize: showAllDetail.value ? 100 : 20
      })
    ])
    summary.value = {
      totalQty: summaryData.totalQty,
      totalValue: summaryData.totalValue,
      warningCount: summaryData.warningCount,
    }
    trendList.value = trendData
    rankList.value = rankData
    detailList.value = detailData
  } catch (err) {
    console.error('加载库存报表失败:', err)
  }
}

onMounted(() => { loadReportData() })
</script>

<style lang="scss" scoped>
.inventory-reports-page { min-height: 100vh; background: transparent;}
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
  display: flex;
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
  background: linear-gradient(135deg, $uni-color-primary, $uni-color-primary);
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
}
.summary-item {
  flex: 1;
  display: flex; flex-direction: column;
  align-items: center;
  gap: $uni-spacing-xs;
}
.summary-value { font-size: $zx-font-subtitle; font-weight: 700; color: $uni-gray-700; }
.summary-label { font-size: $zx-font-caption; color: $uni-gray-400; }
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
.title-more { font-size: $zx-font-caption; color: $uni-color-primary; font-weight: 400; }
.chart-placeholder {
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  height: 360rpx;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: $uni-spacing-sm;
  box-shadow: $uni-shadow-card-sm;
}
.chart-icon { font-size: $zx-icon-lg; color: $uni-gray-300; }
.chart-text { font-size: $zx-font-body; color: $uni-gray-300; }
.rank-list {
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  padding: 0 $uni-spacing-lg;
  box-shadow: $uni-shadow-card-sm;
}
.rank-item {
  display: flex;
  align-items: center;
  gap: $uni-spacing-sm;
  padding: $uni-spacing-md 0;
  border-bottom: 1rpx solid $uni-bg-color-grey;
}
.rank-item:last-child { border-bottom: none; }
.rank-num {
  width: 40rpx; height: 40rpx;
  border-radius: $uni-border-radius-xs;
  display: flex; align-items: center; justify-content: center;
  font-size: $zx-font-caption;
  font-weight: 600;
  background: $uni-bg-color-grey;
  color: $uni-gray-400;
  flex-shrink: 0;
}
.rank-1 { background: $uni-color-error; color: $uni-text-color-inverse; }
.rank-2 { background: $uni-color-warning; color: $uni-text-color-inverse; }
.rank-3 { background: $uni-color-warning; color: $uni-text-color-inverse; }
.rank-info {
  flex: 1;
  display: flex; flex-direction: column;
  gap: 4rpx;
  min-width: 0;
}
.rank-name {
  font-size: $zx-font-body;
  color: $uni-gray-700;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}
.rank-spec { font-size: $zx-font-caption; color: $uni-gray-400; }
.rank-data {
  display: flex; flex-direction: column;
  align-items: flex-end;
  gap: 4rpx;
  flex-shrink: 0;
}
.rank-qty { font-size: $zx-font-caption; color: $uni-gray-500; }
.rank-value { font-size: $zx-font-body; color: $uni-color-primary; font-weight: 600; }
.detail-list {
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  padding: 0 $uni-spacing-lg;
  box-shadow: $uni-shadow-card-sm;
}
.detail-item {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: $uni-spacing-md 0;
  border-bottom: 1rpx solid $uni-bg-color-grey;
}
.detail-item:last-child { border-bottom: none; }
.detail-left {
  display: flex;
  align-items: center;
  gap: $uni-spacing-sm;
  flex: 1;
  min-width: 0;
}
.detail-type {
  padding: 4rpx $uni-spacing-sm;
  border-radius: $uni-border-radius-xs;
  font-size: $zx-font-micro;
  flex-shrink: 0;
}
.type-in { background: $uni-color-success-soft; color: $uni-color-success; }
.type-out { background: $uni-color-error-soft; color: $uni-color-error; }
.detail-name {
  font-size: $zx-font-body;
  color: $uni-gray-700;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}
.detail-right {
  display: flex;
  flex-direction: column;
  align-items: flex-end;
  gap: 4rpx;
  flex-shrink: 0;
}
.detail-qty {
  font-size: $zx-font-body;
  font-weight: 600;
}
.qty-in { color: $uni-color-success; }
.qty-out { color: $uni-color-error; }
.detail-date { font-size: $zx-font-caption; color: $uni-gray-400; }
.safe-bottom { height: 40rpx; }
</style>

