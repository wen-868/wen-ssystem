<template>
  <view class="gesture-page">
    <page-header title="手势密码" @back="goBack" />

    <view class="gesture-status">
      <text class="gesture-title">{{ hasSaved ? '已开启手势密码' : '设置手势密码' }}</text>
      <text class="gesture-desc">{{ stageText }}</text>
    </view>

    <gesture-lock @complete="onComplete" @invalid="onInvalid" />

    <text class="gesture-error" v-if="message">{{ message }}</text>
    <text class="gesture-tip">请至少连接 4 个点；第二次绘制需与第一次一致。</text>

    <view class="gesture-actions" v-if="hasSaved">
      <button class="gesture-disable" @tap="requestDisable">关闭手势密码</button>
    </view>
  </view>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue'
import { onShow } from '@dcloudio/uni-app'
import pageHeader from '@/components/page-header/page-header.vue'
import GestureLock from '@/components/gesture-lock/gesture-lock.vue'
import { sha256, getSecureStorage, removeSecureStorage, setSecureStorage } from '@/utils/crypto'
import { utf8Encode } from '@/utils/text-codec'

const GESTURE_KEY = 'gesture_pattern_hash'

const hasSaved = ref(false)
const stage = ref<'verify' | 'set' | 'confirm'>('set')
const tempPattern = ref('')
const message = ref('')
const pendingDisable = ref(false)

const stageText = computed(() => {
  if (stage.value === 'verify') {
    return pendingDisable.value ? '请绘制当前手势密码以关闭' : '请先绘制当前手势密码'
  }
  if (stage.value === 'confirm') return '请再次绘制确认新手势'
  return hasSaved.value ? '请绘制新手势' : '请绘制手势密码'
})

function goBack() {
  uni.navigateBack()
}

function patternHash(pattern: string): string {
  const bytes = utf8Encode(pattern)
  const hash = sha256(bytes)
  return Array.from(hash).map(byte => byte.toString(16).padStart(2, '0')).join('')
}

function refreshSaved() {
  hasSaved.value = !!getSecureStorage(GESTURE_KEY)
  stage.value = hasSaved.value ? 'verify' : 'set'
  pendingDisable.value = false
}

function onInvalid() {
  message.value = '至少连接 4 个点'
}

function onComplete(pattern: string) {
  message.value = ''
  if (stage.value === 'verify') {
    const saved = getSecureStorage(GESTURE_KEY)
    if (!saved || saved !== patternHash(pattern)) {
      message.value = '手势密码不正确'
      return
    }
    if (pendingDisable.value) {
      removeSecureStorage(GESTURE_KEY)
        hasSaved.value = false
        pendingDisable.value = false
        uni.showToast({ title: '已关闭手势密码', icon: 'success' })
        setTimeout(() => uni.navigateBack(), 600)
        return
      }
      stage.value = 'set'
    message.value = '验证通过，请绘制新手势'
    return
  }
  if (stage.value === 'set') {
    tempPattern.value = pattern
    stage.value = 'confirm'
    return
  }
  if (pattern !== tempPattern.value) {
    stage.value = 'set'
    tempPattern.value = ''
    message.value = '两次绘制不一致，请重新设置'
    return
  }
  setSecureStorage(GESTURE_KEY, patternHash(pattern))
  hasSaved.value = true
  uni.showToast({ title: '手势密码已开启', icon: 'success' })
  setTimeout(() => uni.navigateBack(), 600)
}

function requestDisable() {
  if (!hasSaved.value) return
  pendingDisable.value = true
  stage.value = 'verify'
  message.value = '请先绘制当前手势密码'
}

onShow(() => {
  refreshSaved()
})
</script>

<style lang="scss" scoped>
.gesture-page {
  min-height: 100vh;
  background: transparent;padding-bottom: calc(40rpx + env(safe-area-inset-bottom));
}
.gesture-status {
  margin: $uni-spacing-base;
  padding: 28rpx 32rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  box-shadow: $uni-shadow-card-sm;
  border: 1rpx solid $zx-black-30;
}
.gesture-title {
  display: block;
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color;
}
.gesture-desc {
  display: block;
  margin-top: 8rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}
.gesture-error {
  display: block;
  padding: 0 40rpx;
  font-size: $zx-font-caption;
  color: $uni-color-error;
  text-align: center;
}
.gesture-tip {
  display: block;
  padding: 24rpx 60rpx 0;
  font-size: $zx-font-caption;
  line-height: 1.5;
  color: $uni-gray-400;
  text-align: center;
}
.gesture-actions {
  padding: 40rpx;
}
.gesture-disable {
  width: 100%;
  height: 84rpx;
  border-radius: 42rpx;
  border: 1rpx solid $uni-color-error-soft;
  background: $uni-bg-color;
  color: $uni-color-error;
  font-size: $zx-font-body;
}
.gesture-disable::after {
  border: none;
}
</style>
