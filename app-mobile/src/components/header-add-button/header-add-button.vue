<template>
  <view class="zx-header-add" @tap="$emit('click')">
    <image class="zx-header-add-icon" src="/static/icons/ic/plus.svg" mode="aspectFit" />
  </view>
</template>

<script setup lang="ts">
defineEmits<{ (e: 'click'): void }>()
</script>

<style lang="scss" scoped>
.zx-header-add {
  width: 64rpx;
  height: 64rpx;
  border-radius: 50%;
  background: transparent;
  display: flex;
  align-items: center;
  justify-content: center;
  box-shadow: none;
}
.zx-header-add:active {
  transform: scale(0.9);
}
.zx-header-add-icon {
  width: 36rpx;
  height: 36rpx;
}
</style>
