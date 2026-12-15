<template>
  <view class="seckill-detail-page">
    <page-header title="秒杀详情" @back="goBack" />
    <scroll-view class="detail-scroll" scroll-y v-if="activity">
      <!-- 商品信息 -->
      <view class="product-section">
        <view class="product-image-wrap">
          <view class="product-image">
            <image class="image-icon-img" src="/static/icons/ic/wine.svg" mode="aspectFit" />
          </view>
          <view class="seckill-badge">秒杀</view>
          <!-- 倒计时标签 -->
          <view class="countdown-badge" v-if="activity.status === 'ACTIVE'">
            <text class="countdown-label">距结束</text>
            <view class="countdown-time">
              <text class="time-block">{{ countdown.hours }}</text>
              <text class="time-colon">:</text>
              <text class="time-block">{{ countdown.minutes }}</text>
              <text class="time-colon">:</text>
              <text class="time-block">{{ countdown.seconds }}</text>
            </view>
          </view>
        </view>
        <view class="product-info">
          <text class="product-name">{{ activity.productName }}</text>
          <view class="price-row">
            <text class="seckill-price-symbol">¥</text>
            <text class="seckill-price">{{ money(activity.seckillPrice) }}</text>
            <text class="original-price">¥{{ money(activity.originalPrice) }}</text>
            <view class="discount-tag">
              <text>{{ discountPercent }}折</text>
            </view>
          </view>
          <view class="stock-row">
            <view class="stock-item">
              <text class="stock-label">秒杀库存</text>
              <text class="stock-value">{{ fmtQty(activity.seckillStock) }}件</text>
            </view>
            <view class="stock-item">
              <text class="stock-label">剩余库存</text>
              <text class="stock-value highlight">{{ fmtQty(activity.availableStock) }}件</text>
            </view>
            <view class="stock-item">
              <text class="stock-label">每人限购</text>
              <text class="stock-value">{{ fmtQty(activity.limitPerUser) }}件</text>
            </view>
          </view>
        </view>
      </view>

      <!-- 库存进度 -->
      <view class="stock-progress-section">
        <view class="progress-header">
          <text class="progress-label">已抢</text>
          <text class="progress-percent">{{ soldPercent }}%</text>
        </view>
        <view class="progress-bar">
          <view class="progress-fill" :style="{ width: soldPercent + '%' }"></view>
        </view>
        <text class="progress-text">已售{{ fmtQty(activity.seckillStock - activity.availableStock) }}件，剩余{{ fmtQty(activity.availableStock) }}件</text>
      </view>

      <!-- 活动时间 -->
      <view class="section">
        <view class="section-header">
          <view class="section-title-bar"></view>
          <text class="section-title">活动时间</text>
        </view>
        <view class="time-info">
          <view class="time-row">
            <text class="time-label">开始时间</text>
            <text class="time-value">{{ formatDateTime(activity.startTime) }}</text>
          </view>
          <view class="time-row">
            <text class="time-label">结束时间</text>
            <text class="time-value">{{ formatDateTime(activity.endTime) }}</text>
          </view>
        </view>
      </view>

      <!-- 活动说明 -->
      <view class="section">
        <view class="section-header">
          <view class="section-title-bar"></view>
          <text class="section-title">活动说明</text>
        </view>
        <view class="rule-list">
          <view class="rule-item">
            <text class="rule-dot">·</text>
            <text class="rule-text">秒杀商品数量有限，先到先得，售完即止</text>
          </view>
          <view class="rule-item">
            <text class="rule-dot">·</text>
            <text class="rule-text">每人限购{{ fmtQty(activity.limitPerUser) }}件，超出部分按原价购买</text>
          </view>
          <view class="rule-item">
            <text class="rule-dot">·</text>
            <text class="rule-text">秒杀商品不支持退换货，敬请谅解</text>
          </view>
          <view class="rule-item">
            <text class="rule-dot">·</text>
            <text class="rule-text">秒杀订单需在15分钟内完成支付，逾期自动取消</text>
          </view>
        </view>
      </view>

      <!-- 商品详情 -->
      <view class="section">
        <view class="section-header">
          <view class="section-title-bar"></view>
          <text class="section-title">商品详情</text>
        </view>
        <view class="product-detail">
          <view class="detail-row">
            <text class="detail-label">商品名称</text>
            <text class="detail-value">{{ activity.productName }}</text>
          </view>
          <view class="detail-row">
            <text class="detail-label">商品编号</text>
            <text class="detail-value">SP{{ activity.productId }}</text>
          </view>
          <view class="detail-row">
            <text class="detail-label">原价</text>
            <text class="detail-value">¥{{ money(activity.originalPrice) }}</text>
          </view>
          <view class="detail-row">
            <text class="detail-label">秒杀价</text>
            <text class="detail-value highlight">¥{{ money(activity.seckillPrice) }}</text>
          </view>
        </view>
      </view>

      <view class="seckill-order-inline" v-if="seckillOrder">
        <text class="seckill-order-title">下单成功，待支付</text>
        <text class="seckill-order-line">订单号：{{ seckillOrder.orderNo }}</text>
        <text class="seckill-order-line">金额：¥{{ money(seckillOrder.totalAmount) }}</text>
        <view class="seckill-order-actions">
          <button class="seckill-order-btn primary" @tap="paySeckillOrder">已支付</button>
          <button class="seckill-order-btn" @tap="cancelSeckillOrder">取消订单</button>
        </view>
      </view>

      <view class="bottom-placeholder"></view>
    </scroll-view>

    <!-- 底部操作栏 -->
    <view class="bottom-bar" v-if="activity && !seckillOrder">
      <view class="status-tag" :class="'tag-' + activity.status">
        <text>{{ getStatusLabel(activity.status) }}</text>
      </view>
      <view class="quantity-wrap" v-if="activity.status === 'ACTIVE'">
        <view class="quantity-btn" @tap="decreaseQty">
          <text>-</text>
        </view>
        <text class="quantity-value">{{ fmtQty(quantity) }}</text>
        <view class="quantity-btn" @tap="increaseQty">
          <text>+</text>
        </view>
      </view>
      <button
        class="action-btn seckill-btn"
        :class="{ disabled: activity.status !== 'ACTIVE' || activity.availableStock <= 0 }"
        :disabled="activity.status !== 'ACTIVE' || activity.availableStock <= 0"
        @tap="handleSeckill"
      >
        {{ getButtonText() }}
      </button>
    </view>

    <view class="loading-state" v-if="loading">
      <text>加载中...</text>
    </view>
  </view>
</template>

<script setup lang="ts">
import pageHeader from '@/components/page-header/page-header.vue'
import { businessSettingsState, formatMoneyNumber, formatQuantityNumber } from '@/utils/business-settings'
function money(v: any): string { return formatMoneyNumber(v, businessSettingsState) }
function fmtQty(v: any): string { return formatQuantityNumber(v, businessSettingsState) }

function goBack() {
  uni.navigateBack()
}
import { ref, computed, onMounted, onUnmounted } from 'vue'
import { communityMarketingApi, type SeckillActivity } from '@/api/modules/community-marketing'

const activity = ref<SeckillActivity | null>(null)
const seckillOrder = ref<any | null>(null)
const loading = ref(false)
const quantity = ref(1)
const now = ref(Date.now())
let timer: ReturnType<typeof setInterval> | null = null

const discountPercent = computed(() => {
  if (!activity.value) return 0
  return Math.round((activity.value.seckillPrice / activity.value.originalPrice) * 100) / 10
})

const soldPercent = computed(() => {
  if (!activity.value || activity.value.seckillStock === 0) return 0
  const sold = activity.value.seckillStock - activity.value.availableStock
  return Math.round((sold / activity.value.seckillStock) * 100)
})

const countdown = computed(() => {
  if (!activity.value) return { hours: '00', minutes: '00', seconds: '00' }
  const endTime = new Date(activity.value.endTime).getTime()
  const diff = Math.max(0, endTime - now.value)
  const hours = Math.floor(diff / (1000 * 60 * 60))
  const minutes = Math.floor((diff % (1000 * 60 * 60)) / (1000 * 60))
  const seconds = Math.floor((diff % (1000 * 60)) / 1000)
  return {
    hours: padZero(hours),
    minutes: padZero(minutes),
    seconds: padZero(seconds),
  }
})

function padZero(n: number): string {
  return n < 10 ? '0' + n : '' + n
}

function getStatusLabel(status: string): string {
  const map: Record<string, string> = {
    DRAFT: '即将开始',
    ACTIVE: '进行中',
    ENDED: '已结束',
  }
  return map[status] || status
}

function formatDateTime(dateStr: string): string {
  if (!dateStr) return ''
  return dateStr.replace('T', ' ').substring(0, 16)
}

function getButtonText(): string {
  if (!activity.value) return '立即秒杀'
  if (activity.value.status === 'DRAFT') return '即将开始'
  if (activity.value.status === 'ENDED') return '已结束'
  if (activity.value.availableStock <= 0) return '已抢光'
  return '立即秒杀'
}

function decreaseQty() {
  if (quantity.value > 1) {
    quantity.value--
  }
}

function increaseQty() {
  if (activity.value && quantity.value < activity.value.limitPerUser) {
    quantity.value++
  } else if (activity.value) {
    uni.showToast({ title: `每人限购${activity.value.limitPerUser}件`, icon: 'none' })
  }
}

async function loadDetail() {
  const pages = getCurrentPages()
  const currentPage = pages[pages.length - 1] as any
  const id = Number(currentPage?.options?.id || 0)
  if (!id) return

  loading.value = true
  try {
    const result = await communityMarketingApi.getSeckill(id)
    activity.value = result
  } catch (err) {
    console.error('加载秒杀详情失败:', err)
    uni.showToast({ title: '加载失败', icon: 'none' })
  } finally {
    loading.value = false
  }
}

async function handleSeckill() {
  if (!activity.value) return
  try {
    const order = await communityMarketingApi.buySeckill(activity.value.id, quantity.value)
    seckillOrder.value = order
    uni.showToast({ title: '下单成功，待支付', icon: 'success' })
  } catch (err) {
    console.error('秒杀失败:', err)
    uni.showToast({ title: '秒杀失败', icon: 'none' })
  }
}

async function paySeckillOrder() {
  if (!seckillOrder.value) return
  try {
    await communityMarketingApi.paySeckillOrder(seckillOrder.value.orderNo)
    uni.showToast({ title: '支付成功', icon: 'success' })
    seckillOrder.value = null
    loadDetail()
  } catch (err) {
    console.error('秒杀订单支付失败:', err)
    uni.showToast({ title: '订单状态更新失败', icon: 'none' })
  }
}

async function cancelSeckillOrder() {
  if (!seckillOrder.value) return
  try {
    await communityMarketingApi.cancelSeckillOrder(seckillOrder.value.orderNo, '用户取消')
    uni.showToast({ title: '订单已取消，库存已退回', icon: 'none' })
    seckillOrder.value = null
    loadDetail()
  } catch (err) {
    console.error('秒杀订单取消失败:', err)
    uni.showToast({ title: '订单状态更新失败', icon: 'none' })
  }
}

function startTimer() {
  timer = setInterval(() => {
    now.value = Date.now()
  }, 1000)
}

function stopTimer() {
  if (timer) {
    clearInterval(timer)
    timer = null
  }
}

onMounted(() => {
  loadDetail()
  startTimer()
})

onUnmounted(() => {
  stopTimer()
})
</script>

<style lang="scss" scoped>
.seckill-detail-page {
  min-height: 100vh;
  background: transparent;position: relative;
}

.detail-scroll {
  height: calc(100vh - 120rpx);
}

.product-section {
  background: $uni-bg-color;
  padding: $uni-spacing-base;
  margin-bottom: $uni-spacing-sm;
}

.product-image-wrap {
  width: 100%;
  height: 400rpx;
  position: relative;
  border-radius: $uni-border-radius-xs;
  overflow: hidden;
  margin-bottom: $uni-spacing-md;
}

.product-image {
  width: 100%;
  height: 100%;
  background: linear-gradient(135deg, $uni-color-warning-soft, $uni-color-warning-soft);
  display: flex;
  align-items: center;
  justify-content: center;
}

.image-icon {
  font-size: $zx-icon-xl;
}

.seckill-badge {
  position: absolute;
  top: 20rpx;
  left: 20rpx;
  background: $uni-color-warning;
  color: $uni-text-color-inverse;
  font-size: $zx-font-caption;
  font-weight: 600;
  padding: 8rpx 20rpx;
  border-radius: 20rpx;
}

.countdown-badge {
  position: absolute;
  top: 20rpx;
  right: 20rpx;
  background: $zx-black-600;
  color: $uni-text-color-inverse;
  padding: 8rpx 16rpx;
  border-radius: 8rpx;
  display: flex;
  align-items: center;
  gap: 8rpx;
}

.countdown-label {
  font-size: $zx-font-caption;
}

.countdown-time {
  display: flex;
  align-items: center;
  gap: 2rpx;
}

.time-block {
  background: $uni-bg-color;
  color: $uni-color-warning;
  font-size: $zx-font-caption;
  font-weight: 600;
  padding: 2rpx 6rpx;
  border-radius: 4rpx;
  min-width: 32rpx;
  text-align: center;
}

.time-colon {
  color: $uni-text-color-inverse;
  font-size: $zx-font-micro;
  font-weight: 600;
}

.product-info {
  padding: 0 $uni-spacing-xs;
}

.product-name {
  font-size: $zx-font-subtitle;
  font-weight: 600;
  color: $uni-gray-700;
  line-height: 1.4;
  margin-bottom: $uni-spacing-sm;
}

.price-row {
  display: flex;
  align-items: baseline;
  gap: $uni-spacing-xs;
  margin-bottom: $uni-spacing-md;
}

.seckill-price-symbol {
  font-size: $zx-font-body;
  color: $uni-color-warning;
  font-weight: 600;
}

.seckill-price {
  font-size: $zx-font-display;
  font-weight: 700;
  color: $uni-color-warning;
}

.original-price {
  font-size: $zx-font-body;
  color: $uni-gray-300;
  text-decoration: line-through;
  margin-left: $uni-spacing-sm;
}

.discount-tag {
  background: $uni-color-warning-soft;
  padding: 4rpx 12rpx;
  border-radius: 6rpx;
  margin-left: 12rpx;
}

.discount-tag text {
  font-size: $zx-font-caption;
  color: $uni-color-warning;
  font-weight: 500;
}

.stock-row {
  display: flex;
  background: $uni-gray-50;
  border-radius: 8rpx;
  padding: $uni-spacing-sm 0;
}

.stock-item {
  flex: 1;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6rpx;
  border-right: 1rpx solid $uni-gray-200;
}

.stock-item:last-child {
  border-right: none;
}

.stock-label {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.stock-value {
  font-size: $zx-font-body;
  color: $uni-gray-700;
  font-weight: 500;
}

.stock-value.highlight {
  color: $uni-color-warning;
}

.stock-progress-section {
  background: $uni-bg-color;
  padding: $uni-spacing-base;
  margin-bottom: $uni-spacing-sm;
}

.progress-header {
  display: flex;
  justify-content: space-between;
  align-items: center;
  margin-bottom: 12rpx;
}

.progress-label {
  font-size: $zx-font-body;
  color: $uni-gray-500;
}

.progress-percent {
  font-size: $zx-font-body;
  color: $uni-color-warning;
  font-weight: 600;
}

.progress-bar {
  height: 16rpx;
  background: $uni-gray-100;
  border-radius: 8rpx;
  overflow: hidden;
  margin-bottom: 12rpx;
}

.progress-fill {
  height: 100%;
  background: linear-gradient(90deg, $uni-color-warning, $uni-color-warning);
  border-radius: 8rpx;
  transition: width 0.3s;
}

.progress-text {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
  text-align: center;
}

.section {
  background: $uni-bg-color;
  margin-bottom: $uni-spacing-sm;
  padding: $uni-spacing-base;
}

.section-header {
  display: flex;
  align-items: center;
  margin-bottom: 20rpx;
}

.section-title-bar {
  width: 6rpx;
  height: 28rpx;
  background: $uni-color-warning;
  border-radius: 3rpx;
  margin-right: 12rpx;
}

.section-title {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-gray-700;
}

.time-info {
  display: flex;
  flex-direction: column;
  gap: $uni-spacing-sm;
}

.time-row {
  display: flex;
  justify-content: space-between;
  align-items: center;
}

.time-label {
  font-size: $zx-font-body;
  color: $uni-gray-400;
}

.time-value {
  font-size: $zx-font-body;
  color: $uni-gray-700;
}

.rule-list {
  display: flex;
  flex-direction: column;
  gap: $uni-spacing-sm;
}

.rule-item {
  display: flex;
  align-items: flex-start;
  gap: $uni-spacing-xs;
}

.rule-dot {
  color: $uni-color-warning;
  font-size: $zx-font-caption;
  line-height: 1.6;
}

.rule-text {
  font-size: $zx-font-caption;
  color: $uni-gray-500;
  line-height: 1.6;
  flex: 1;
}

.product-detail {
  display: flex;
  flex-direction: column;
  gap: $uni-spacing-sm;
}

.detail-row {
  display: flex;
  justify-content: space-between;
  align-items: center;
  padding-bottom: $uni-spacing-sm;
  border-bottom: 1rpx solid $uni-bg-color-grey;
}

.detail-row:last-child {
  border-bottom: none;
  padding-bottom: 0;
}

.detail-label {
  font-size: $zx-font-body;
  color: $uni-gray-400;
}

.detail-value {
  font-size: $zx-font-body;
  color: $uni-gray-700;
}

.detail-value.highlight {
  color: $uni-color-warning;
  font-weight: 600;
}

.bottom-placeholder {
  height: 140rpx;
}

.bottom-bar {
  position: fixed;
  bottom: 0;
  left: 0;
  right: 0;
  height: 120rpx;
  background: $uni-bg-color;
  display: flex;
  align-items: center;
  padding: 0 24rpx;
  padding-bottom: env(safe-area-inset-bottom);
  box-shadow: 0 -2rpx 12rpx $zx-black-60;
  gap: 16rpx;
}

.status-tag {
  flex-shrink: 0;
  padding: 8rpx 20rpx;
  border-radius: 20rpx;
  font-size: $zx-font-caption;
}

.tag-DRAFT { background: $uni-color-primary-soft; color: $uni-color-primary; }
.tag-ACTIVE { background: $uni-color-success-soft; color: $uni-color-success; }
.tag-ENDED { background: $uni-bg-color-grey; color: $uni-gray-400; }

.quantity-wrap {
  display: flex;
  align-items: center;
  gap: 4rpx;
  flex-shrink: 0;
}

.quantity-btn {
  width: 56rpx;
  height: 56rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-bg-color-grey;
  border-radius: 8rpx;
  font-size: $zx-font-subtitle;
  color: $uni-gray-500;
}

.quantity-value {
  width: 64rpx;
  text-align: center;
  font-size: $zx-font-body;
  color: $uni-gray-700;
  font-weight: 500;
}

.action-btn {
  flex: 1;
  height: 80rpx;
  border-radius: 40rpx;
  font-size: $zx-font-subtitle;
  font-weight: 600;
  display: flex;
  align-items: center;
  justify-content: center;
  border: none;
}

.action-btn::after {
  border: none;
}

.seckill-btn {
  background: linear-gradient(135deg, $uni-color-warning, $uni-color-warning);
  color: $uni-text-color-inverse;
}

.seckill-btn.disabled {
  background: $uni-gray-300;
  color: $uni-text-color-inverse;
}

.loading-state {
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 200rpx 0;
  color: $uni-gray-400;
  font-size: $zx-font-body;
}

.image-icon-img{width:120rpx;height:120rpx}
.empty-icon-img{width:96rpx;height:96rpx}

.seckill-order-inline {
  margin: $uni-spacing-base;
  padding: $uni-spacing-base;
  border-radius: $uni-border-radius-lg;
  background: $uni-bg-color;
  display: flex;
  flex-direction: column;
  gap: 8rpx;
  box-shadow: $uni-shadow-card-sm;
}
.seckill-order-title {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}
.seckill-order-line {
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}
.seckill-order-actions {
  display: flex;
  gap: $uni-spacing-sm;
  margin-top: 8rpx;
}
.seckill-order-btn {
  flex: 1;
  height: 64rpx;
  border-radius: 32rpx;
  font-size: $zx-font-caption;
  background: $uni-bg-color-grey;
  color: $uni-gray-500;
  border: none;
}
.seckill-order-btn.primary {
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
}
</style>
