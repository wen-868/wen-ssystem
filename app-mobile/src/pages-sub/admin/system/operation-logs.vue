<template>
  <view class="logs-page">
    <page-header title="操作日志" @back="goBack" />

    <scroll-view class="logs-scroll" scroll-y @scrolltolower="loadMore">
      <!-- 概览 -->
      <view class="ol-summary">
        <view class="ol-summary-head">
          <view class="ol-summary-copy">
            <text class="ol-summary-title">操作记录</text>
            <text class="ol-summary-sub">{{ activeFilterText }}</text>
          </view>
          <view class="ol-summary-icon">
            <image class="ol-summary-img" src="/static/icons/ic/shield.svg" mode="aspectFit" />
          </view>
        </view>
        <view class="ol-metrics">
          <view class="ol-metric">
            <text class="ol-metric-value">{{ stats.todayCount }}</text>
            <text class="ol-metric-label">今日操作</text>
          </view>
          <view class="ol-metric">
            <text class="ol-metric-value">{{ stats.weekCount }}</text>
            <text class="ol-metric-label">近 7 天</text>
          </view>
          <view class="ol-metric">
            <text class="ol-metric-value ol-metric-value--primary">{{ total }}</text>
            <text class="ol-metric-label">筛选结果</text>
          </view>
        </view>
      </view>

      <!-- 搜索 -->
      <view class="ol-toolbar">
        <view class="ol-search">
          <image class="ol-search-ico" src="/static/icons/ic/search.svg" mode="aspectFit" />
          <input
            class="ol-search-input"
            v-model="keyword"
            type="text"
            placeholder="搜索操作人"
            placeholder-class="ol-placeholder"
            confirm-type="search"
            @confirm="onSearch"
          />
          <view class="ol-search-clear" v-if="keyword" @tap="clearKeyword">
            <image class="ol-clear-img" src="/static/icons/ic/clear.svg" mode="aspectFit" />
          </view>
        </view>
        <view class="ol-search-btn" @tap="onSearch">搜索</view>
      </view>

      <!-- 筛选 -->
      <view class="ol-filter-card">
        <view class="ol-filter-head">
          <text class="ol-filter-title">筛选条件</text>
          <text class="ol-reset" v-if="hasActiveFilter" @tap="onReset">重置</text>
        </view>

        <view class="ol-date-row">
          <picker class="ol-date-picker" mode="date" :value="startDate" @change="onStartDateChange">
            <view class="ol-date-box" :class="{ 'ol-date-box--active': startDate }">
              <image class="ol-date-ico" src="/static/icons/ic/calendar-blue.svg" mode="aspectFit" />
              <text class="ol-date-text">{{ startDate || '开始日期' }}</text>
              <text class="ol-date-arrow">›</text>
            </view>
          </picker>
          <text class="ol-date-sep">至</text>
          <picker class="ol-date-picker" mode="date" :value="endDate" @change="onEndDateChange">
            <view class="ol-date-box" :class="{ 'ol-date-box--active': endDate }">
              <image class="ol-date-ico" src="/static/icons/ic/calendar-blue.svg" mode="aspectFit" />
              <text class="ol-date-text">{{ endDate || '结束日期' }}</text>
              <text class="ol-date-arrow">›</text>
            </view>
          </picker>
        </view>

        <scroll-view class="ol-type-scroll" scroll-x :show-scrollbar="false">
          <view class="ol-type-list">
            <view class="ol-type-chip" :class="{ 'ol-type-chip--active': typeFilter === '' }" @tap="onTypeTap('')">
              <text>全部</text>
            </view>
            <view
              class="ol-type-chip"
              v-for="item in operationTypes"
              :key="item.value"
              :class="{ 'ol-type-chip--active': typeFilter === item.value }"
              @tap="onTypeTap(item.value)"
            >
              <text>{{ item.label }}</text>
            </view>
          </view>
        </scroll-view>
      </view>

      <view class="ol-list-head">
        <text class="ol-list-title">日志列表</text>
        <text class="ol-list-count">{{ logList.length }} / {{ total }}</text>
      </view>

      <view class="ol-loading" v-if="loading && logList.length === 0">
        <view class="ol-loading-spinner"></view>
        <text class="ol-loading-text">正在加载...</text>
      </view>

      <view class="ol-state" v-else-if="loadError && logList.length === 0">
        <image class="ol-state-icon" src="/static/icons/ic/empty.svg" mode="aspectFit" />
        <text class="ol-state-title">日志加载失败</text>
        <text class="ol-state-sub">请检查网络后重试</text>
        <view class="ol-state-btn" @tap="refresh">重新加载</view>
      </view>

      <view class="ol-list" v-else-if="logList.length > 0">
        <view class="ol-card" v-for="item in logList" :key="item.id" @tap="goDetail(item.id)">
          <view class="ol-card-head">
            <view class="ol-avatar" :class="'ol-avatar--' + actionTone(item.operationType)">
              {{ operatorInitial(item.operator) }}
            </view>
            <view class="ol-meta">
              <view class="ol-meta-row">
                <text class="ol-operator">{{ item.operator || '系统' }}</text>
                <text class="ol-action" :class="'ol-action--' + actionTone(item.operationType)">{{ displayAction(item) }}</text>
              </view>
              <text class="ol-time">{{ formatShortTime(item.createdAt) }}</text>
            </view>
            <text class="ol-card-arrow">›</text>
          </view>

          <view class="ol-card-body">
            <text class="ol-content">{{ displayContent(item) }}</text>
            <view class="ol-tags" v-if="displayModule(item) || item.bizNo">
              <text class="ol-tag ol-tag--module" v-if="displayModule(item)">{{ displayModule(item) }}</text>
              <text class="ol-tag ol-tag--biz" v-if="item.bizNo">单号 {{ item.bizNo }}</text>
            </view>
          </view>

          <view class="ol-card-foot" v-if="item.ip">
            <text class="ol-ip">IP {{ item.ip }}</text>
          </view>
        </view>

        <view class="ol-load-more" v-if="total > logList.length">
          <text v-if="loadingMore">加载中...</text>
          <text v-else @tap="loadMore">点击加载更多</text>
        </view>
        <view class="ol-load-more ol-load-more--end" v-else>
          <text>没有更多日志了</text>
        </view>
      </view>

      <view class="ol-state" v-else>
        <image class="ol-state-icon" src="/static/icons/ic/empty.svg" mode="aspectFit" />
        <text class="ol-state-title">{{ hasActiveFilter ? '没有符合条件的日志' : '暂无操作日志' }}</text>
        <text class="ol-state-sub">{{ hasActiveFilter ? '试试调整关键词或筛选条件' : '系统操作记录会显示在这里' }}</text>
        <view class="ol-state-btn" v-if="hasActiveFilter" @tap="onReset">清除筛选</view>
      </view>

      <view class="ol-bottom-space"></view>
    </scroll-view>
  </view>
</template>

<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import pageHeader from '@/components/page-header/page-header.vue'
import { operationLogApi, type OperationLog, type OperationLogStatistics, type OperationType } from '@/api/modules/operation-logs'

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/functions/functions' })
}

const logList = ref<OperationLog[]>([])
const operationTypes = ref<OperationType[]>([])
const stats = ref<OperationLogStatistics>({
  todayCount: 0,
  weekCount: 0,
  moduleDistribution: [],
  actionDistribution: [],
})
const keyword = ref('')
const appliedKeyword = ref('')
const startDate = ref('')
const endDate = ref('')
const typeFilter = ref('')
const page = ref(1)
const pageSize = 15
const total = ref(0)
const loading = ref(false)
const loadingMore = ref(false)
const loadError = ref(false)
let requestSeq = 0

const activeTypeLabel = computed(() => {
  return operationTypes.value.find((t) => t.value === typeFilter.value)?.label || typeFilter.value
})

const hasActiveFilter = computed(() => {
  return !!(appliedKeyword.value || startDate.value || endDate.value || typeFilter.value)
})

const activeFilterText = computed(() => {
  const parts: string[] = []
  if (startDate.value || endDate.value) {
    parts.push(`${startDate.value || '最早'} 至 ${endDate.value || '最新'}`)
  }
  if (typeFilter.value) parts.push(activeTypeLabel.value)
  if (appliedKeyword.value) parts.push(`操作人：${appliedKeyword.value}`)
  return parts.length ? parts.join(' · ') : '查看系统全部操作记录'
})

function pad(n: number): string {
  return String(n).padStart(2, '0')
}

function formatShortTime(time: string): string {
  if (!time) return '—'
  const normalized = String(time).replace(' ', 'T')
  const date = new Date(normalized)
  if (Number.isNaN(date.getTime())) return String(time).slice(0, 16)
  const now = new Date()
  const diff = now.getTime() - date.getTime()
  const minutes = Math.floor(diff / 60000)
  if (minutes < 1) return '刚刚'
  if (minutes < 60) return `${minutes} 分钟前`
  const hours = Math.floor(minutes / 60)
  if (hours < 24) return `${hours} 小时前`
  const days = Math.floor(hours / 24)
  if (days < 7) return `${days} 天前`
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())} ${pad(date.getHours())}:${pad(date.getMinutes())}`
}

function operatorInitial(name: string): string {
  const text = String(name || '系统').trim()
  return text ? text.charAt(0) : '系'
}

function displayAction(item: OperationLog): string {
  const fromList = operationTypes.value.find((t) => t.value === item.operationType)?.label
  if (fromList) return fromList
  const label = String(item.operationTypeName || '').trim()
  if (label && !/^[A-Z_]+$/.test(label)) return label
  return '操作'
}

function displayModule(item: OperationLog): string {
  return item.moduleName || item.module || ''
}

function displayContent(item: OperationLog): string {
  const content = String(item.content || '').trim()
  if (content) return content
  return item.bizNo ? `${displayAction(item)} ${item.bizNo}` : displayAction(item)
}

function actionTone(action: string): 'success' | 'danger' | 'primary' | 'info' | 'neutral' {
  const code = String(action || '').toUpperCase()
  if (['CREATE', 'APPROVE', 'RECEIVE', 'PAY', 'SETTLE', 'IMPORT'].includes(code)) return 'success'
  if (['DELETE', 'REJECT', 'CANCEL'].includes(code)) return 'danger'
  if (['UPDATE', 'STATUS_CHANGE', 'TRANSFER', 'PRINT', 'EXPORT', 'REMARK'].includes(code)) return 'primary'
  if (['LOGIN', 'LOGOUT'].includes(code)) return 'info'
  return 'neutral'
}

async function loadLogs(reset = true) {
  if (!reset && (loading.value || loadingMore.value)) return
  const seq = ++requestSeq
  const reqPage = reset ? 1 : page.value + 1
  if (reset) {
    page.value = 1
    loading.value = true
    loadError.value = false
  } else {
    loadingMore.value = true
  }
  try {
    const res = await operationLogApi.list({
      page: reqPage,
      pageSize,
      operatorName: appliedKeyword.value || undefined,
      startTime: startDate.value || undefined,
      endTime: endDate.value || undefined,
      operationType: typeFilter.value || undefined,
    })
    if (seq !== requestSeq) return
    if (reset) {
      logList.value = res.list
      total.value = res.total
    } else {
      page.value = reqPage
      logList.value = [...logList.value, ...res.list]
    }
  } catch (err) {
    if (seq !== requestSeq) return
    console.error('加载操作日志失败:', err)
    if (reset) {
      logList.value = []
      total.value = 0
      loadError.value = true
    } else {
      uni.showToast({ title: '加载失败，请重试', icon: 'none' })
    }
  } finally {
    if (seq === requestSeq) {
      loading.value = false
      loadingMore.value = false
    }
  }
}

async function loadStats() {
  try {
    stats.value = await operationLogApi.statistics()
  } catch (err) {
    console.error('加载操作统计失败:', err)
  }
}

async function loadTypes() {
  try {
    operationTypes.value = await operationLogApi.getTypes()
  } catch (err) {
    console.error('加载操作类型失败:', err)
    operationTypes.value = []
  }
}

function onSearch() {
  appliedKeyword.value = keyword.value.trim()
  loadLogs(true)
}

function clearKeyword() {
  keyword.value = ''
  onSearch()
}

function onStartDateChange(e: any) {
  startDate.value = e.detail.value
  if (endDate.value && startDate.value > endDate.value) endDate.value = ''
  loadLogs(true)
}

function onEndDateChange(e: any) {
  const value = e.detail.value
  if (startDate.value && value < startDate.value) {
    uni.showToast({ title: '结束日期不能早于开始日期', icon: 'none' })
    return
  }
  endDate.value = value
  loadLogs(true)
}

function onTypeTap(value: string) {
  if (typeFilter.value === value) return
  typeFilter.value = value
  loadLogs(true)
}

function onReset() {
  keyword.value = ''
  appliedKeyword.value = ''
  startDate.value = ''
  endDate.value = ''
  typeFilter.value = ''
  loadLogs(true)
}

function loadMore() {
  if (loading.value || loadingMore.value || logList.value.length >= total.value) return
  loadLogs(false)
}

function refresh() {
  loadStats()
  loadLogs(true)
}

function goDetail(id: number) {
  uni.navigateTo({ url: `/pages-sub/admin/system/operation-log-detail?id=${id}` })
}

onMounted(() => {
  loadStats()
  loadTypes()
  loadLogs(true)
})
</script>

<style lang="scss" scoped>
.logs-page {
  height: 100vh;
  display: flex;
  flex-direction: column;
  background: transparent;
}

.logs-scroll {
  flex: 1;
  min-height: 0;
  padding: 0 $uni-spacing-base;
  box-sizing: border-box;
}

/* 概览卡片 */
.ol-summary {
  margin-top: $uni-spacing-base;
  padding: 24rpx;
  border-radius: $uni-border-radius-lg;
  background: linear-gradient(135deg, rgba(37, 99, 235, 0.10), rgba(37, 99, 235, 0.02));
  border: 1rpx solid rgba(37, 99, 235, 0.16);
  box-shadow: $uni-shadow-card-sm;
}

.ol-summary-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
}

.ol-summary-copy {
  flex: 1;
  min-width: 0;
}

.ol-summary-title {
  display: block;
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color;
  line-height: 1.3;
}

.ol-summary-sub {
  display: block;
  margin-top: 6rpx;
  font-size: $zx-font-micro;
  color: $uni-gray-500;
  line-height: 1.4;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.ol-summary-icon {
  width: 68rpx;
  height: 68rpx;
  border-radius: 22rpx;
  background: $uni-bg-color;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  box-shadow: $uni-shadow-card-sm;
}

.ol-summary-img {
  width: 38rpx;
  height: 38rpx;
}

.ol-metrics {
  display: flex;
  gap: 12rpx;
  margin-top: 20rpx;
}

.ol-metric {
  flex: 1;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 4rpx;
  padding: 14rpx 6rpx;
  border-radius: $uni-border-radius-base;
  background: rgba(255, 255, 255, 0.72);
}

.ol-metric-value {
  font-size: $zx-font-title;
  font-weight: 800;
  color: $uni-text-color;
  line-height: 1.2;
}

.ol-metric-value--primary {
  color: $uni-color-primary;
}

.ol-metric-label {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

/* 搜索栏 */
.ol-toolbar {
  display: flex;
  align-items: center;
  gap: 12rpx;
  margin-top: 18rpx;
}

.ol-search {
  flex: 1;
  min-width: 0;
  height: 72rpx;
  display: flex;
  align-items: center;
  gap: 12rpx;
  padding: 0 24rpx;
  background: $uni-bg-color;
  border: 1rpx solid $zx-black-30;
  border-radius: $uni-border-radius-pill;
  box-sizing: border-box;
}

.ol-search-ico {
  width: 28rpx;
  height: 28rpx;
  flex-shrink: 0;
}

.ol-search-input {
  flex: 1;
  min-width: 0;
  height: 72rpx;
  font-size: $zx-font-body;
  color: $uni-text-color;
}

.ol-placeholder {
  color: $uni-gray-300;
}

.ol-search-clear {
  width: 36rpx;
  height: 36rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.ol-clear-img {
  width: 24rpx;
  height: 24rpx;
  opacity: 0.65;
}

.ol-search-btn {
  height: 72rpx;
  padding: 0 28rpx;
  border-radius: $uni-border-radius-pill;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-size: $zx-font-caption;
  font-weight: 600;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

/* 筛选卡片 */
.ol-filter-card {
  margin-top: 16rpx;
  padding: 20rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.ol-filter-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-bottom: 16rpx;
}

.ol-filter-title {
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-text-color;
}

.ol-reset {
  font-size: $zx-font-micro;
  font-weight: 600;
  color: $uni-color-primary;
}

.ol-date-row {
  display: flex;
  align-items: center;
  gap: 10rpx;
}

.ol-date-picker {
  flex: 1;
  min-width: 0;
}

.ol-date-box {
  display: flex;
  align-items: center;
  gap: 8rpx;
  height: 68rpx;
  padding: 0 16rpx;
  border-radius: $uni-border-radius-base;
  background: $uni-bg-color-page;
  border: 1rpx solid $zx-black-30;
  box-sizing: border-box;
}

.ol-date-box--active {
  background: $uni-color-primary-soft;
  border-color: rgba(37, 99, 235, 0.35);
}

.ol-date-ico {
  width: 26rpx;
  height: 26rpx;
  flex-shrink: 0;
}

.ol-date-text {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.ol-date-box--active .ol-date-text {
  color: $uni-color-primary;
  font-weight: 600;
}

.ol-date-arrow {
  font-size: $zx-font-body;
  color: $uni-gray-300;
  line-height: 1;
}

.ol-date-sep {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
  flex-shrink: 0;
}

.ol-type-scroll {
  margin-top: 16rpx;
  white-space: nowrap;
}

.ol-type-list {
  display: inline-flex;
  gap: 10rpx;
  padding-bottom: 4rpx;
}

.ol-type-chip {
  flex-shrink: 0;
  padding: 10rpx 22rpx;
  border-radius: $uni-border-radius-pill;
  background: $uni-bg-color-page;
  border: 1rpx solid $zx-black-30;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.ol-type-chip--active {
  background: $uni-color-primary-soft;
  border-color: $uni-color-primary;
  color: $uni-color-primary;
  font-weight: 600;
}

/* 列表 */
.ol-list-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin: 22rpx 4rpx 12rpx;
}

.ol-list-title {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.ol-list-count {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.ol-list {
  display: flex;
  flex-direction: column;
  gap: 14rpx;
}

.ol-card {
  padding: 20rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.ol-card-head {
  display: flex;
  align-items: center;
  gap: 14rpx;
}

.ol-avatar {
  width: 72rpx;
  height: 72rpx;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-body;
  font-weight: 700;
  flex-shrink: 0;
}

.ol-avatar--success {
  background: $uni-color-success-soft;
  color: $uni-color-success;
}

.ol-avatar--danger {
  background: $uni-color-error-soft;
  color: $uni-color-error;
}

.ol-avatar--primary {
  background: $uni-color-primary-soft;
  color: $uni-color-primary;
}

.ol-avatar--info {
  background: $uni-color-warning-soft;
  color: $uni-color-warning;
}

.ol-avatar--neutral {
  background: $uni-bg-color-soft;
  color: $uni-gray-500;
}

.ol-meta {
  flex: 1;
  min-width: 0;
}

.ol-meta-row {
  display: flex;
  align-items: center;
  gap: 10rpx;
  min-width: 0;
}

.ol-operator {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.ol-action {
  flex-shrink: 0;
  padding: 3rpx 12rpx;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-micro;
  font-weight: 600;
}

.ol-action--success {
  background: $uni-color-success-soft;
  color: $uni-color-success;
}

.ol-action--danger {
  background: $uni-color-error-soft;
  color: $uni-color-error;
}

.ol-action--primary {
  background: $uni-color-primary-soft;
  color: $uni-color-primary;
}

.ol-action--info {
  background: $uni-color-warning-soft;
  color: $uni-color-warning;
}

.ol-action--neutral {
  background: $uni-bg-color-soft;
  color: $uni-gray-500;
}

.ol-time {
  display: block;
  margin-top: 5rpx;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.ol-card-arrow {
  font-size: $zx-font-title;
  color: $uni-gray-300;
  line-height: 1;
  flex-shrink: 0;
}

.ol-card-body {
  margin-top: 16rpx;
  padding-top: 16rpx;
  border-top: 1rpx solid $uni-gray-50;
}

.ol-content {
  display: block;
  font-size: $zx-font-caption;
  color: $uni-gray-700;
  line-height: 1.55;
  word-break: break-all;
}

.ol-tags {
  display: flex;
  flex-wrap: wrap;
  gap: 10rpx;
  margin-top: 14rpx;
}

.ol-tag {
  padding: 4rpx 12rpx;
  border-radius: $uni-border-radius-base;
  font-size: $zx-font-micro;
  line-height: 1.5;
}

.ol-tag--module {
  background: $uni-bg-color-page;
  color: $uni-gray-500;
}

.ol-tag--biz {
  background: $uni-color-primary-soft;
  color: $uni-color-primary;
}

.ol-card-foot {
  margin-top: 14rpx;
  padding-top: 12rpx;
  border-top: 1rpx solid $uni-gray-50;
}

.ol-ip {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

/* 加载 / 空态 */
.ol-loading {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 16rpx;
  padding: 90rpx 0;
}

.ol-loading-spinner {
  width: 40rpx;
  height: 40rpx;
  border-radius: 50%;
  border: 4rpx solid rgba(37, 99, 235, 0.18);
  border-top-color: $uni-color-primary;
  animation: olSpin 0.8s linear infinite;
}

.ol-loading-text {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

@keyframes olSpin {
  to { transform: rotate(360deg); }
}

.ol-state {
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 80rpx 32rpx;
  text-align: center;
}

.ol-state-icon {
  width: 104rpx;
  height: 104rpx;
  opacity: 0.55;
}

.ol-state-title {
  margin-top: 18rpx;
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
}

.ol-state-sub {
  margin-top: 8rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.ol-state-btn {
  margin-top: 24rpx;
  padding: 0 32rpx;
  height: 64rpx;
  border-radius: $uni-border-radius-pill;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-size: $zx-font-caption;
  font-weight: 600;
  display: flex;
  align-items: center;
  justify-content: center;
}

.ol-load-more {
  padding: 22rpx 0;
  text-align: center;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.ol-load-more--end {
  color: $uni-gray-300;
}

.ol-bottom-space {
  height: calc(40rpx + env(safe-area-inset-bottom));
}
</style>
