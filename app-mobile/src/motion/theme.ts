import { MOTION_DURATION, MOTION_EASE, MOTION_THEME } from './tokens'
import { THEME_BUTTON_PRESS, THEME_SKELETON, THEME_SURFACE } from '@/theme/tokens'

/**
 * 主题中心：全站动画 / 过渡 / 交互效果登记表（唯一出处）。
 *
 * 页面与组件只引用 zx* 关键帧和 --zx-* 变量；
 * 更换主题时优先改这里和 motion/styles.scss，不再逐页改动画。
 */
export const MOTION_EFFECTS = {
  pageBody: {
    keyframe: 'zxPageIn',
    duration: MOTION_DURATION.enter,
    easing: MOTION_EASE.enter,
  },
  pageEnter: {
    keyframe: 'zxCardIn',
    duration: MOTION_DURATION.enter,
    easing: MOTION_EASE.enter,
    stagger: 30,
    distance: '8px',
  },
  navigationReveal: {
    keyframe: 'zxViewReveal',
    duration: MOTION_THEME.navigationDuration,
    easing: MOTION_EASE.enter,
    backdrop: MOTION_THEME.navigationBackdrop,
  },
  navigationBack: {
    keyframe: 'zxViewCollapse',
    duration: MOTION_THEME.navigationDuration,
    easing: MOTION_EASE.enter,
  },
  modalOverlay: {
    keyframe: 'zxOverlayIn',
    duration: MOTION_DURATION.base,
    easing: MOTION_EASE.out,
  },
  modalSheet: {
    keyframe: 'zxSheetIn',
    duration: MOTION_DURATION.enter,
    easing: MOTION_EASE.enter,
  },
  modalDialog: {
    keyframe: 'zxDialogIn',
    duration: MOTION_DURATION.enter,
    easing: MOTION_EASE.enter,
  },
  modalItem: {
    keyframe: 'zxModalItemIn',
    duration: MOTION_DURATION.enter,
    easing: MOTION_EASE.enter,
  },
  tabActive: {
    keyframe: 'zxTabOn',
    duration: MOTION_DURATION.enter,
    easing: MOTION_EASE.enter,
  },
  badgePop: {
    keyframe: 'zxBadgePop',
    duration: MOTION_DURATION.base,
    easing: MOTION_EASE.spring,
  },
  selectionSweep: {
    keyframe: 'zxSelectSweep',
    duration: 700,
    easing: MOTION_EASE.out,
  },
  ripple: {
    keyframe: 'zxRipple',
    duration: 560,
    easing: MOTION_EASE.out,
  },
  spin: {
    keyframe: 'zxSpin',
    duration: 800,
    easing: 'linear',
  },
  shimmerSweep: {
    keyframe: 'zxShimmerSweep',
    duration: 1500,
    easing: 'linear',
  },
  shimmerBg: {
    keyframe: 'zxShimmerBg',
    duration: 1400,
    easing: 'linear',
  },
  typingBounce: {
    keyframe: 'zxTypingBounce',
    duration: 1200,
    easing: 'ease-in-out',
  },
  recordingPulse: {
    keyframe: 'zxRecordingPulse',
    duration: 1200,
    easing: 'ease-in-out',
  },
  recordingBlink: {
    keyframe: 'zxRecordingBlink',
    duration: 1000,
    easing: 'linear',
  },
  conversationIn: {
    keyframe: 'zxConversationIn',
    duration: 260,
    easing: MOTION_EASE.enter,
  },
  chartPulse: {
    keyframe: 'zxChartPulse',
    duration: 2500,
    easing: 'ease-in-out',
  },
  pulseDot: {
    keyframe: 'zxPulseDot',
    duration: 2000,
    easing: 'linear',
  },
  progressBreathe: {
    keyframe: 'zxProgressBreathe',
    duration: 1600,
    easing: 'ease-in-out',
  },
  fadeUp: {
    keyframe: 'zxFadeUp',
    duration: MOTION_DURATION.slow,
    easing: MOTION_EASE.out,
  },
  quickPrintDrop: {
    keyframe: 'zxQuickPrintDrop',
    duration: 220,
    easing: MOTION_EASE.enter,
  },
  quickPrintItemIn: {
    keyframe: 'zxQuickPrintItemIn',
    duration: 180,
    easing: MOTION_EASE.out,
  },
  aiBreathe: {
    keyframe: 'zxAiBreathe',
    duration: 2600,
    easing: 'ease-in-out',
  },
  aiRing: {
    keyframe: 'zxAiRing',
    duration: 2600,
    easing: 'ease-out',
  },
} as const

export const MOTION_SURFACE = {
  /** 全站页面底布：客户可自定义，页面只引用 CSS 变量 */
  pageBackdrop: THEME_SURFACE.backdrop,
  /** 全屏子页面/覆盖层的实底，避免半透明叠半透明 */
  pageBackdropSolid: THEME_SURFACE.backdropSolid,
} as const

/** 把主题中心的值同步到 CSS 变量，styles.scss 与页面直接复用 */
export function applyMotionTheme(root?: HTMLElement | null) {
  if (typeof document === 'undefined') return
  const el = root ?? document.documentElement
  if (!el?.style) return
  const set = (name: string, value: string) => el.style.setProperty(name, value)
  set('--zx-motion-micro', `${MOTION_DURATION.micro}ms`)
  set('--zx-motion-fast', `${MOTION_DURATION.fast}ms`)
  set('--zx-motion-base', `${MOTION_DURATION.base}ms`)
  set('--zx-motion-enter', `${MOTION_DURATION.enter}ms`)
  set('--zx-motion-fade', `${MOTION_DURATION.fade}ms`)
  set('--zx-motion-switch', `${MOTION_DURATION.switch}ms`)
  set('--zx-motion-leave', `${MOTION_DURATION.leave}ms`)
  set('--zx-motion-slow', `${MOTION_DURATION.slow}ms`)
  set('--zx-motion-stagger', `${MOTION_EFFECTS.pageEnter.stagger}ms`)
  set('--zx-motion-progress-breathe', `${MOTION_EFFECTS.progressBreathe.duration}ms`)
  set('--zx-ease-out', MOTION_EASE.out)
  set('--zx-ease-enter', MOTION_EASE.enter)
  set('--zx-ease-inout', MOTION_EASE.inout)
  set('--zx-ease-page', MOTION_EASE.page)
  set('--zx-ease-spring', MOTION_EASE.spring)
  set('--zx-ease-spring-soft', MOTION_EASE.springSoft)
  set('--zx-press-scale', String(THEME_BUTTON_PRESS.scale))
  set('--zx-press-duration', `${THEME_BUTTON_PRESS.duration}ms`)
  set('--zx-press-ease', THEME_BUTTON_PRESS.easing)
  set('--zx-skeleton-shimmer-duration', `${THEME_SKELETON.shimmerDuration}ms`)
  set('--zx-skeleton-fade-duration', `${THEME_SKELETON.settleFade}ms`)
  set('--zx-nav-reveal-backdrop', MOTION_THEME.navigationBackdrop)
  set('--zx-page-backdrop', MOTION_SURFACE.pageBackdrop)
  set('--zx-page-backdrop-solid', MOTION_SURFACE.pageBackdropSolid)
  // 默认开启子元素错峰入场；只有显式关闭时才加禁用类
  el.classList.toggle('zx-page-child-disabled', !MOTION_THEME.pageChildEntrance)
}
