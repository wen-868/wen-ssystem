<template>
  <view class="zx-page-header-root">
    <view class="zx-page-header-spacer"></view>
    <view class="zx-page-header">
      <view class="zx-page-header__bar">
        <back-button v-if="showBack" @click="onBack" />
        <view class="zx-page-header__title-wrap">
          <text class="zx-page-header__title">{{ title }}</text>
          <text v-if="subtitle" class="zx-page-header__subtitle">{{ subtitle }}</text>
        </view>
        <view class="zx-page-header__right">
          <slot name="right"></slot>
        </view>
      </view>
    </view>
  </view>
</template>

<script setup>
import BackButton from '@/components/back-button.vue'

defineProps({
  title: { type: String, default: '' },
  subtitle: { type: String, default: '' },
  showBack: { type: Boolean, default: true },
})

const emit = defineEmits(['back'])

function onBack() {
  emit('back')
}
</script>

<style lang="scss" scoped>
.zx-page-header-root {
  width: 100%;
  flex-shrink: 0;
}

.zx-page-header-spacer {
  width: 100%;
  height: calc(#{$zx-header-height} + var(--safe-top, 0px));
  flex-shrink: 0;
}

.zx-page-header {
  position: fixed;
  top: 0;
  left: 0;
  right: 0;
  z-index: 900;
  width: 100%;
  box-sizing: border-box;
  padding-top: var(--safe-top, 0px);
  background: $ai-bg-page;
  border-bottom: 1rpx solid $zx-black-60;
}

.zx-page-header__bar {
  position: relative;
  display: flex;
  flex-direction: row;
  align-items: center;
  /* 标题已绝对定位居中，bar 内左侧=返回键、右侧=按钮区，两端对齐 */
  justify-content: space-between;
  height: $zx-header-height;
  padding: 0 32rpx;
}

/* 返回按钮由全局 BackButton 统一渲染 */

/* 标题：宽度恒占整栏一半并居中于整栏（不受左侧返回键/右侧按钮挤压偏移），
   四个主 tab 页与所有子页面标题位置完全统一 */
.zx-page-header__title-wrap {
  position: absolute;
  left: 50%;
  top: 50%;
  transform: translate(-50%, -50%);
  width: 50%;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
}

.zx-page-header__title {
  max-width: 100%;
  font-size: $zx-font-subtitle;
  font-weight: 600;
  color: $zx-gray-1a;
  line-height: 1.25;
  text-align: center;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.zx-page-header__subtitle {
  margin-top: 2rpx;
  font-size: $zx-font-caption;
  color: $zx-gray-969;
  line-height: 1.2;
  text-align: center;
}

.zx-page-header__right {
  flex-shrink: 0;
  min-width: 64rpx;
  /* bar 仅剩右侧元素时（无返回键页面）也保证靠右 */
  margin-left: auto;
  display: flex;
  align-items: center;
  justify-content: flex-end;
}
</style>
