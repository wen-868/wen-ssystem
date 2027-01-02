<template>
  <view
    v-if="visible"
    class="zx-form-alert"
    :class="[`zx-form-alert--${type}`, { 'zx-form-alert--compact': compact }]"
    role="alert"
  >
    <view class="zx-form-alert__icon" aria-hidden="true">
      <text>{{ type === 'success' ? '✓' : type === 'info' ? 'i' : '!' }}</text>
    </view>
    <view class="zx-form-alert__main">
      <text v-if="title" class="zx-form-alert__title">{{ title }}</text>
      <text v-if="message" class="zx-form-alert__message">{{ message }}</text>
      <view v-if="items && items.length" class="zx-form-alert__items">
        <view
          v-for="(item, index) in items"
          :key="item.key || index"
          class="zx-form-alert__item"
          :class="{ 'zx-form-alert__item--actionable': !!item.key }"
          @tap="onSelect(item.key)"
        >
          <text class="zx-form-alert__item-dot">·</text>
          <text class="zx-form-alert__item-text">{{ item.message }}</text>
          <text v-if="item.key" class="zx-form-alert__item-go">定位 ›</text>
        </view>
      </view>
    </view>
  </view>
</template>

<script setup lang="ts">
import { computed } from 'vue'

interface ZxFormAlertItem {
  key?: string
  label?: string
  message: string
}

const props = withDefaults(
  defineProps<{
    type?: 'error' | 'success' | 'info'
    title?: string
    message?: string
    items?: ZxFormAlertItem[]
    compact?: boolean
  }>(),
  {
    type: 'error',
    title: '',
    message: '',
    items: () => [],
    compact: false,
  },
)

const emit = defineEmits<{
  (e: 'select', key: string): void
}>()

const visible = computed(
  () => !!props.title || !!props.message || props.items.length > 0,
)

function onSelect(key?: string) {
  if (key) emit('select', key)
}
</script>

<style lang="scss" scoped>
.zx-form-alert {
  display: flex;
  align-items: flex-start;
  gap: 16rpx;
  padding: 20rpx 22rpx;
  margin-bottom: 20rpx;
  border-radius: 16rpx;
  border: 1rpx solid transparent;
  box-sizing: border-box;
}

.zx-form-alert--compact {
  padding: 14rpx 18rpx;
  margin-bottom: 14rpx;
}

.zx-form-alert--error {
  color: $uni-color-error;
  background: $uni-color-error-soft;
  border-color: rgba(196, 80, 80, 0.28);
}

.zx-form-alert--success {
  color: $uni-color-success;
  background: $uni-color-success-soft;
  border-color: rgba(58, 157, 92, 0.28);
}

.zx-form-alert--info {
  color: $uni-color-info;
  background: $uni-color-info-soft;
  border-color: rgba(37, 99, 235, 0.24);
}

.zx-form-alert__icon {
  width: 34rpx;
  height: 34rpx;
  margin-top: 2rpx;
  flex-shrink: 0;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: 22rpx;
  font-weight: 700;
  line-height: 1;
  color: $uni-text-color-inverse;
  background: currentColor;
}

.zx-form-alert__icon text {
  color: $uni-text-color-inverse;
}

.zx-form-alert__main {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.zx-form-alert__title {
  font-size: $zx-font-caption;
  font-weight: 700;
  line-height: 1.4;
  color: inherit;
}

.zx-form-alert__message {
  font-size: $zx-font-caption;
  line-height: 1.55;
  color: inherit;
  word-break: break-word;
}

.zx-form-alert__items {
  display: flex;
  flex-direction: column;
  gap: 8rpx;
  margin-top: 2rpx;
}

.zx-form-alert__item {
  display: flex;
  align-items: flex-start;
  gap: 8rpx;
  font-size: $zx-font-caption;
  line-height: 1.45;
  color: inherit;
}

.zx-form-alert__item--actionable {
  padding: 4rpx 8rpx;
  margin: -4rpx -8rpx;
  border-radius: 8rpx;
}

.zx-form-alert__item--actionable:active {
  background: rgba(255, 255, 255, 0.38);
}

.zx-form-alert__item-dot {
  width: 14rpx;
  flex-shrink: 0;
  text-align: center;
  font-weight: 700;
}

.zx-form-alert__item-text {
  flex: 1;
  min-width: 0;
  word-break: break-word;
}

.zx-form-alert__item-go {
  flex-shrink: 0;
  font-size: 22rpx;
  font-weight: 600;
  white-space: nowrap;
  opacity: 0.9;
}
</style>
