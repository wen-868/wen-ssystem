<template>
  <view class="zx-back-btn" @tap="emit('click')">
    <image class="zx-back-icon" src="/static/icons/ic/chevron-left.svg" mode="aspectFit" />
  </view>
</template>

<script setup lang="ts">
const emit = defineEmits<{ click: [] }>()
</script>

<style lang="scss" scoped>
/* 全站唯一返回箭头：尺寸、热区、按压反馈统一 */
.zx-back-btn {
  width: $zx-back-size;
  height: $zx-back-size;
  margin-left: -28rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  transition: transform var(--zx-motion-micro) var(--zx-ease-out);
}

.zx-back-btn:active {
  transform: scale(0.88);
}

.zx-back-icon {
  width: $zx-back-icon;
  height: $zx-back-icon;
}
</style>
