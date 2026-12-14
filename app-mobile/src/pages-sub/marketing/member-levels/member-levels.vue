<template>
  <view class="level-page">
    <page-header title="会员等级管理" @back="goBack" />

    <!-- 等级概览 -->
    <view class="level-summary">
      <view class="level-summary-main">
        <view class="level-summary-copy">
          <text class="level-summary-title">等级体系</text>
          <text class="level-summary-sub">共 {{ levels.length }} 个等级，{{ activeCount }} 个启用中</text>
        </view>
        <view class="level-summary-icon">
          <image src="/static/icons/fn-level.svg" mode="aspectFit" />
        </view>
      </view>
      <view class="level-summary-stats">
        <view class="level-summary-stat">
          <text class="level-summary-stat-value">{{ levels.length }}</text>
          <text class="level-summary-stat-label">全部等级</text>
        </view>
        <view class="level-summary-stat">
          <text class="level-summary-stat-value level-summary-stat-value--green">{{ activeCount }}</text>
          <text class="level-summary-stat-label">启用中</text>
        </view>
        <view class="level-summary-stat">
          <text class="level-summary-stat-value level-summary-stat-value--muted">{{ disabledCount }}</text>
          <text class="level-summary-stat-label">已停用</text>
        </view>
      </view>
    </view>

    <!-- 搜索 -->
    <view class="level-search">
      <image class="level-search-icon" src="/static/icons/ic/search.svg" mode="aspectFit" />
      <input
        class="level-search-input"
        v-model="searchForm.keyword"
        type="text"
        placeholder="搜索等级名称"
        placeholder-class="level-placeholder"
        confirm-type="search"
        @confirm="onSearch"
      />
      <image
        class="level-search-clear"
        v-if="searchForm.keyword"
        @tap="clearSearch"
        src="/static/icons/ic/clear.svg"
        mode="aspectFit"
      />
    </view>

    <view class="level-list-head">
      <text class="level-list-title">等级列表</text>
      <text class="level-list-hint">按积分从低到高排列</text>
    </view>

    <view class="level-loading" v-if="loading && levels.length === 0">加载中...</view>

    <view class="level-list" v-else-if="displayLevels.length > 0">
      <view class="level-card" v-for="(item, index) in displayLevels" :key="item.id">
        <view class="level-card-head">
          <view class="level-rank" :class="'level-rank--' + Math.min(index + 1, 4)">
            <image v-if="index === 0" class="level-rank-icon" src="/static/icons/crown.svg" mode="aspectFit" />
            <text v-else>{{ String(index + 1).padStart(2, '0') }}</text>
          </view>

          <view class="level-title-wrap">
            <view class="level-title-row">
              <text class="level-name">{{ item.levelName || item.name || '未命名等级' }}</text>
              <text class="level-status" :class="'level-status--' + item.status">
                {{ item.status === 'active' ? '启用中' : '已停用' }}
              </text>
            </view>
            <text class="level-range">{{ levelRange(item) }}</text>
          </view>

          <view class="level-more" @tap="goEdit(item.id)">编辑 ›</view>
        </view>

        <view class="level-metrics">
          <view class="level-metric">
            <text class="level-metric-label">积分门槛</text>
            <text class="level-metric-value">{{ item.minPoints }}</text>
          </view>
          <view class="level-metric">
            <text class="level-metric-label">折扣率</text>
            <text class="level-metric-value level-metric-value--primary">{{ discountText(item.discountRate) }}</text>
          </view>
          <view class="level-metric">
            <text class="level-metric-label">排序</text>
            <text class="level-metric-value level-metric-value--muted">{{ index + 1 }}</text>
          </view>
        </view>

        <view class="level-benefit" v-if="benefitText(item)">
          <image class="level-benefit-icon" src="/static/icons/fn-points.svg" mode="aspectFit" />
          <text class="level-benefit-text">{{ benefitText(item) }}</text>
        </view>

        <view class="level-actions">
          <view class="level-action" @tap="toggleStatus(item)">
            <text>{{ item.status === 'active' ? '停用' : '启用' }}</text>
          </view>
          <view class="level-action level-action--danger" @tap="deleteLevel(item)">
            <text>删除</text>
          </view>
        </view>
      </view>
    </view>

    <view class="level-empty" v-else-if="!loading">
      <image class="level-empty-icon" src="/static/icons/ic/empty.svg" mode="aspectFit" />
      <text class="level-empty-title">{{ searchForm.keyword ? '没有匹配的等级' : '暂无会员等级' }}</text>
      <text class="level-empty-sub">点击下方按钮创建第一个等级</text>
      <view class="level-empty-action" @tap="goAdd">+ 新增等级</view>
    </view>

    <view class="level-fixed-add" @tap="goAdd">
      <text class="level-fixed-add-icon">+</text>
      <text class="level-fixed-add-label">新增等级</text>
    </view>

    <view class="level-bottom-space"></view>
  </view>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { memberLevelApi, type MemberLevel } from '@/api/modules/member-levels'

const searchForm = reactive({ keyword: '' })
const levels = ref<MemberLevel[]>([])
const loading = ref(false)

const activeCount = computed(() => levels.value.filter(item => item.status === 'active').length)
const disabledCount = computed(() => levels.value.length - activeCount.value)

const displayLevels = computed(() => {
  const keyword = searchForm.keyword.trim().toLowerCase()
  return levels.value
    .filter(item => !keyword || String(item.levelName || item.name).toLowerCase().includes(keyword))
    .slice()
    .sort((a, b) => a.minPoints - b.minPoints)
})

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/functions/functions' })
}

function goAdd() {
  uni.navigateTo({ url: '/pages-sub/marketing/member-levels/level-config' })
}

function goEdit(id: number) {
  uni.navigateTo({ url: `/pages-sub/marketing/member-levels/level-config?id=${id}` })
}

function levelRange(item: MemberLevel): string {
  const min = Number(item.minPoints ?? 0)
  const max = Number(item.maxPoints ?? 0)
  if (max > 0) return `${min} - ${max} 积分`
  return `${min} 积分以上`
}

function discountText(value: number): string {
  const rate = Number(value || 0)
  if (!rate) return '—'
  if (rate > 10) return `${rate}%`
  return `${(rate * 10).toFixed(1)} 折`
}

function benefitText(item: MemberLevel): string {
  if (item.description) return String(item.description)
  const benefits = item.benefits
  if (!benefits) return ''
  if (typeof benefits === 'string') {
    try {
      const parsed = JSON.parse(benefits)
      return Object.values(parsed || {}).filter(Boolean).join(' · ')
    } catch {
      return benefits
    }
  }
  return Object.values(benefits).filter(Boolean).join(' · ')
}

async function toggleStatus(item: MemberLevel) {
  const nextStatus = item.status === 'active' ? 'disabled' : 'active'
  const action = nextStatus === 'active' ? '启用' : '停用'
  try {
    await memberLevelApi.toggleStatus(item.id, nextStatus)
    uni.showToast({ title: `${action}成功`, icon: 'success' })
    await loadLevels()
  } catch (err) {
    console.error(`${action}会员等级失败:`, err)
    uni.showToast({ title: `${action}失败`, icon: 'none' })
  }
}

async function deleteLevel(item: MemberLevel) {
  try {
    await memberLevelApi.delete(item.id)
    uni.showToast({ title: '删除成功', icon: 'success' })
    await loadLevels()
  } catch (err) {
    console.error('删除会员等级失败:', err)
    uni.showToast({ title: '删除失败', icon: 'none' })
  }
}

function onSearch() {
  // 搜索在前端按已加载列表过滤；后端列表本身不提供 keyword 参数
}

function clearSearch() {
  searchForm.keyword = ''
}

async function loadLevels() {
  loading.value = true
  try {
    const result = await memberLevelApi.list({ page: 1, pageSize: 100 })
    levels.value = result.list
  } catch (err) {
    console.error('加载会员等级失败:', err)
  } finally {
    loading.value = false
  }
}

onMounted(() => {
  loadLevels()
})
</script>

<style lang="scss" scoped>
.level-page {
  min-height: 100vh;
  background: transparent;padding-bottom: calc(40rpx + env(safe-area-inset-bottom));
}

.level-summary {
  margin: $uni-spacing-base $uni-spacing-base 0;
  padding: 24rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.level-summary-main {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 20rpx;
}

.level-summary-copy {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.level-summary-title {
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color;
}

.level-summary-sub {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.level-summary-icon {
  width: 64rpx;
  height: 64rpx;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-color-primary-soft;
  flex-shrink: 0;
}

.level-summary-icon image {
  width: 36rpx;
  height: 36rpx;
}

.level-summary-stats {
  display: flex;
  gap: 12rpx;
  margin-top: 20rpx;
}

.level-summary-stat {
  flex: 1;
  min-width: 0;
  padding: 16rpx 10rpx;
  border-radius: $uni-border-radius-base;
  background: $uni-bg-color-page;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 4rpx;
}

.level-summary-stat-value {
  font-size: $zx-font-subtitle;
  font-weight: 800;
  color: $uni-text-color;
  line-height: 1.1;
}

.level-summary-stat-value--green { color: $uni-color-success; }
.level-summary-stat-value--muted { color: $uni-gray-400; }

.level-summary-stat-label {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.level-search {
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

.level-search-icon {
  width: 28rpx;
  height: 28rpx;
  flex-shrink: 0;
}

.level-search-input {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-body;
  color: $uni-text-color;
}

.level-placeholder { color: $uni-gray-300; }

.level-search-clear {
  width: 26rpx;
  height: 26rpx;
  flex-shrink: 0;
  opacity: 0.6;
}

.level-list-head {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  margin: 24rpx $uni-spacing-base 12rpx;
}

.level-list-title {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.level-list-hint {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.level-loading {
  padding: 100rpx 0;
  text-align: center;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.level-list {
  padding: 0 $uni-spacing-base;
}

.level-card {
  margin-bottom: 16rpx;
  padding: 22rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.level-card-head {
  display: flex;
  align-items: center;
  gap: 14rpx;
}

.level-rank {
  width: 56rpx;
  height: 56rpx;
  flex-shrink: 0;
  border-radius: 18rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-bg-color-page;
  font-size: $zx-font-caption;
  font-weight: 700;
  color: $uni-gray-400;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.level-rank--1 { background: $uni-color-primary; color: $uni-text-color-inverse; }
.level-rank--2 { background: $uni-color-primary-soft; color: $uni-color-primary; }
.level-rank--3 { background: $uni-color-warning-soft; color: $uni-color-warning; }

.level-rank-icon {
  width: 34rpx;
  height: 34rpx;
}

.level-title-wrap {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.level-title-row {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: 10rpx;
}

.level-name {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
  line-height: 1.3;
  word-break: break-all;
}

.level-status {
  flex-shrink: 0;
  padding: 4rpx 12rpx;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-micro;
  font-weight: 600;
}

.level-status--active { background: $uni-color-success-soft; color: $uni-color-success; }
.level-status--disabled { background: $uni-bg-color-soft; color: $uni-gray-400; }

.level-range {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.level-more {
  flex-shrink: 0;
  font-size: $zx-font-caption;
  color: $uni-color-primary;
  font-weight: 600;
}

.level-metrics {
  display: flex;
  gap: 10rpx;
  margin-top: 18rpx;
}

.level-metric {
  flex: 1;
  min-width: 0;
  padding: 14rpx 10rpx;
  border-radius: $uni-border-radius-base;
  background: $uni-bg-color-page;
  display: flex;
  flex-direction: column;
  gap: 5rpx;
}

.level-metric-label {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.level-metric-value {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
  line-height: 1.2;
  word-break: break-all;
}

.level-metric-value--primary { color: $uni-color-primary; }
.level-metric-value--muted { color: $uni-gray-400; }

.level-benefit {
  display: flex;
  align-items: center;
  gap: 10rpx;
  margin-top: 14rpx;
  padding: 12rpx 14rpx;
  border-radius: $uni-border-radius-base;
  background: $uni-color-primary-soft;
}

.level-benefit-icon {
  width: 26rpx;
  height: 26rpx;
  flex-shrink: 0;
}

.level-benefit-text {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-micro;
  line-height: 1.45;
  color: $uni-color-primary;
  word-break: break-all;
}

.level-actions {
  display: flex;
  gap: 10rpx;
  margin-top: 16rpx;
  padding-top: 14rpx;
  border-top: 1rpx solid $uni-gray-50;
}

.level-action {
  flex: 1;
  height: 58rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: $uni-border-radius-pill;
  border: 1rpx solid $zx-black-30;
  font-size: $zx-font-caption;
  color: $uni-gray-600;
}

.level-action--danger {
  color: $uni-color-error;
}

.level-action:active { opacity: 0.7; }

.level-empty {
  display: flex;
  flex-direction: column;
  align-items: center;
  margin: 24rpx $uni-spacing-base 0;
  padding: 70rpx 30rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
}

.level-empty-icon {
  width: 88rpx;
  height: 88rpx;
  opacity: 0.55;
}

.level-empty-title {
  margin-top: 18rpx;
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
}

.level-empty-sub {
  margin-top: 8rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.level-empty-action {
  margin-top: 22rpx;
  height: 60rpx;
  padding: 0 26rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: $uni-border-radius-pill;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-size: $zx-font-caption;
  font-weight: 600;
}

.level-bottom-space {
  height: calc(160rpx + env(safe-area-inset-bottom));
}

.level-fixed-add {
  position: fixed;
  left: 24rpx;
  right: 24rpx;
  bottom: calc(20rpx + env(safe-area-inset-bottom));
  height: 88rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 12rpx;
  border-radius: $uni-border-radius-pill;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  box-shadow: 0 10rpx 28rpx $zx-primary-250;
  z-index: 20;
}

.level-fixed-add:active { transform: scale(0.98); }

.level-fixed-add-icon {
  font-size: $zx-font-headline;
  line-height: 1;
  font-weight: 300;
  margin-top: -4rpx;
}

.level-fixed-add-label {
  font-size: $zx-font-body;
  font-weight: 600;
}
</style>
