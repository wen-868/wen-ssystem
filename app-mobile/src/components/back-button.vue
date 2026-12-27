<template>
  <view class="zx-back-btn" @tap="onTap">
    <image class="zx-back-icon" src="/static/icons/ic/chevron-left.svg" mode="aspectFit" />
  </view>
</template>

<script setup lang="ts">
import { hybridCall, isHybridActive } from '@/utils/hybrid-runtime'

const emit = defineEmits<{ click: [] }>()

async function onTap() {
  // 混合容器内统一走原生返回：有 WebView 历史则回退，无历史则关闭容器回到原生页。
  // 普通浏览器仍保持原有页面栈返回行为，不由本组件接管。
  if (isHybridActive()) {
    try {
      await hybridCall('navigation', 'back', {})
    } catch {
      /* 原生未响应时不误跳 H5 页面，等待用户再次操作 */
    }
    return
  }
  emit('click')
}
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
