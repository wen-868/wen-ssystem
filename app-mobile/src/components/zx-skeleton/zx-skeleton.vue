<template>
    <view class="zx-skeleton" :class="{ 'zx-skeleton-fade': settle }" :style="skeletonStyle" />
</template>

<script setup lang="ts">
/**
 * 可复用骨架屏占位块（MS-MOB-NATIVE-THEME-CENTER-01）
 * 尺寸与真实模块一致（由使用方传入同尺寸 width/height），
 * 1200ms 循环微光；数据到位后由使用方切到真实内容并以
 * .zx-skeleton-fade（180ms 淡入）替换，避免白闪与布局跳动。
 * 令牌来自主题中心，App/MP 无 CSS 变量时通过内联 style 静态值回退。
 */
import { computed } from 'vue'
import { THEME_RADIUS } from '@/theme/tokens'
import { skeletonAnimationStyle } from './skeleton-style'

const props = withDefaults(defineProps<{
  width?: string
  height?: string
  radius?: string
  /** 数据到达后的淡入替换阶段 */
  settle?: boolean
}>(), {
  width: '100%',
  height: '32rpx',
  radius: THEME_RADIUS.small,
  settle: false,
})

const skeletonStyle = computed(() => ({
  width: props.width,
  height: props.height,
  borderRadius: props.radius,
  ...skeletonAnimationStyle(props.settle),
}))
</script>

<style scoped>
.zx-skeleton {
  background: linear-gradient(90deg, #F0F0F0 25%, #F8F8F8 50%, #F0F0F0 75%);
  background-size: 400% 100%;
  animation: zxShimmerBg var(--zx-skeleton-shimmer-duration, 1200ms) linear infinite;
}
.zx-skeleton-fade {
  animation: zxSkeletonSettle var(--zx-skeleton-fade-duration, 180ms) var(--zx-ease-out) both;
}
</style>
