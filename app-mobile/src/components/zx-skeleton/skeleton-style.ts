/**
 * zx-skeleton 组件阶段样式（MS-MOB-NATIVE-THEME-CENTER-01 R1 返工）
 *
 * 消费契约：
 *  - settle=false：占位阶段，1200ms 循环微光（zxShimmerBg / infinite）；
 *  - settle=true：真实内容到达后的淡入替换阶段，180ms 淡入（zxSkeletonSettle / 1 次）。
 *
 * 两阶段互斥由本函数产出完整 animation-* 内联样式，避免内联 duration 覆盖类规则：
 * 之前组件无条件写 animationDuration=1200ms，导致 settle 态的 180ms 被覆盖（R1 缺陷已修复）。
 */
import { THEME_MOTION, THEME_SKELETON } from '@/theme/tokens'

export interface SkeletonAnimationStyle {
  animationName: string
  animationDuration: string
  animationTimingFunction: string
  animationIterationCount: string
  animationFillMode?: string
}

export function skeletonAnimationStyle(settle: boolean): SkeletonAnimationStyle {
  if (settle) {
    return {
      animationName: 'zxSkeletonSettle',
      animationDuration: `${THEME_SKELETON.settleFade}ms`,
      animationTimingFunction: THEME_MOTION.easing.easeOut,
      animationIterationCount: '1',
      animationFillMode: 'both',
    }
  }
  return {
    animationName: 'zxShimmerBg',
    animationDuration: `${THEME_SKELETON.shimmerDuration}ms`,
    animationTimingFunction: 'linear',
    animationIterationCount: 'infinite',
  }
}
