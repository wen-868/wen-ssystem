<template>
  <view class="verify-page">
    <view class="vp-top">
      <back-button @click="goBack" />
      <text class="vp-top-title">验真码导入</text>
      <text class="vp-top-badge">暂未开放</text>
    </view>

    <scroll-view class="vp-scroll" scroll-y>
      <view class="vp-hero">
        <view class="vp-hero-icon">
          <image class="vp-hero-img" src="/static/icons/ic/scan.svg" mode="aspectFit" />
        </view>
        <text class="vp-hero-title">粘贴验真码</text>
        <text class="vp-hero-desc">在智享全链 App 中粘贴 16 位验真码，核销成功后可带入单据生成采购入库单。</text>
      </view>

      <view class="vp-card">
        <input
          class="vp-input"
          v-model="code"
          maxlength="19"
          placeholder="16 位验真码"
          placeholder-class="vp-placeholder"
          @input="onInput"
        />
        <view class="vp-hint">
          <text>验真码为一次性凭证，核销成功后立即失效。</text>
          <text v-if="normalized.length">已输入 {{ normalized.length }}/16 位</text>
        </view>
        <view class="vp-status" :class="statusClass" v-if="statusText">
          <text class="vp-status-text">{{ statusText }}</text>
        </view>
      </view>

      <view class="vp-tips">
        验真码导入功能正在完善中，暂不支持核销与生成入库单。
      </view>
      <view class="safe-bottom"></view>
    </scroll-view>

    <view class="vp-actions">
      <view class="vp-btn vp-btn--ghost" @tap="goBack">返回</view>
      <view class="vp-btn vp-btn--primary" @tap="submit">核销并生成入库单</view>
    </view>
  </view>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue'
import BackButton from '@/components/back-button.vue'

const code = ref('')
const normalized = computed(() => code.value.replace(/[-\s]/g, '').toUpperCase())
const statusText = ref('')
const statusClass = computed(() => (statusText.value ? 'vp-status--warn' : ''))

function onInput(e: any) {
  const raw = String(e?.detail?.value ?? '')
  const digits = raw.replace(/[^0-9A-Za-z]/g, '').toUpperCase().slice(0, 16)
  code.value = digits
  if (digits.length === 16) {
    statusText.value = '已输入 16 位，请点击核销并生成入库单'
  } else {
    statusText.value = ''
  }
}

function submit() {
  if (normalized.value.length !== 16) {
    statusText.value = '请输入完整的 16 位验真码'
    return
  }
  statusText.value = '验真码核销功能暂未开放，敬请期待'
  uni.showToast({ title: '该功能暂未开放，敬请期待', icon: 'none' })
}

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.switchTab({ url: '/pages/home/home' })
}
</script>

<style scoped lang="scss">
.verify-page {
  display: flex;
  flex-direction: column;
  height: 100vh;
  background: $uni-bg-color-page;
}

.vp-top {
  display: flex;
  align-items: center;
  gap: 16rpx;
  padding: 20rpx 28rpx;
  padding-top: calc(20rpx + var(--safe-top));
  background: $uni-bg-color;
  border-bottom: 1rpx solid $zx-black-40;
  flex-shrink: 0;
}

.vp-top-title {
  flex: 1;
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-gray-900;
}

.vp-top-badge {
  padding: 4rpx 14rpx;
  border-radius: 999rpx;
  font-size: $zx-font-micro;
  color: $uni-color-warning;
  background: $uni-color-warning-soft;
}

.vp-scroll {
  flex: 1;
  min-height: 0;
}

.vp-hero {
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 56rpx 40rpx 24rpx;
  text-align: center;
}

.vp-hero-icon {
  width: 112rpx;
  height: 112rpx;
  border-radius: 28rpx;
  background: linear-gradient(135deg, $uni-color-primary 0%, $uni-color-primary-active 100%);
  display: flex;
  align-items: center;
  justify-content: center;
  box-shadow: 0 12rpx 30rpx $zx-primary-200;
}

.vp-hero-img {
  width: 56rpx;
  height: 56rpx;
}

.vp-hero-title {
  margin-top: 22rpx;
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-gray-900;
}

.vp-hero-desc {
  margin-top: 10rpx;
  font-size: $zx-font-caption;
  line-height: 1.6;
  color: $uni-gray-400;
}

.vp-card {
  margin: 0 24rpx;
  padding: 24rpx;
  border-radius: 20rpx;
  background: $uni-bg-color;
  border: 1rpx solid $zx-black-40;
  box-shadow: 0 2rpx 10rpx $zx-black-30;
}

.vp-input {
  width: 100%;
  height: 96rpx;
  border: 2rpx solid $uni-gray-200;
  border-radius: 16rpx;
  text-align: center;
  font-size: $zx-font-subtitle;
  font-weight: 700;
  letter-spacing: 2rpx;
  color: $uni-gray-900;
  background: $uni-bg-color-page;
}

.vp-placeholder {
  font-size: $zx-font-body;
  font-weight: 400;
  letter-spacing: 0;
  color: $uni-gray-400;
}

.vp-hint {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
  margin-top: 12rpx;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.vp-status {
  margin-top: 16rpx;
  padding: 14rpx 18rpx;
  border-radius: 12rpx;
  background: $uni-color-warning-soft;
}

.vp-status-text {
  font-size: $zx-font-caption;
  line-height: 1.5;
  color: $uni-color-warning;
}

.vp-tips {
  margin: 20rpx 24rpx 0;
  padding: 18rpx 20rpx;
  border-radius: 12rpx;
  background: $uni-color-warning-soft;
  font-size: $zx-font-caption;
  line-height: 1.6;
  color: $uni-color-warning;
}

.vp-actions {
  display: flex;
  gap: 16rpx;
  padding: 14rpx 20rpx calc(14rpx + env(safe-area-inset-bottom));
  background: $uni-bg-color;
  border-top: 1rpx solid $zx-black-40;
  flex-shrink: 0;
}

.vp-btn {
  flex: 1;
  height: 80rpx;
  border-radius: 14rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-body;
  font-weight: 600;
}

.vp-btn--ghost {
  background: $uni-bg-color-page;
  color: $uni-gray-600;
}

.vp-btn--primary {
  flex: 1.5;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
}
</style>
