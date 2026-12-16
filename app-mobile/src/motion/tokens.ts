/**
 * 全局动效常量（唯一出处）— MS-MOB-NATIVE-THEME-CENTER-01
 *
 * 值全部来自主题中心 `@/theme/tokens` 的 THEME_MOTION，不另立第二套时长/缓动。
 * 页面不要自己写动画时长/缓动；统一从这里或 motion.scss 的 CSS token 取。
 * 更换主题时只改 tokens.ts（主题中心）+ motion/styles.scss 的同值回退。
 */
import { THEME_MOTION } from '@/theme/tokens'

export const MOTION_DURATION = {
  /** 微交互（按钮按下、勾选）：120ms */
  micro: THEME_MOTION.duration.micro,
  /** 快速反馈：80ms */
  fast: THEME_MOTION.duration.fast,
  /** 兼容别名：页面/弹窗悬浮等既有基础时长 */
  base: THEME_MOTION.duration.base,
  /** 入场：280ms */
  enter: THEME_MOTION.duration.enter,
  /** 淡入淡出：180ms */
  fade: THEME_MOTION.duration.fade,
  /** 视图切换：280ms */
  switch: THEME_MOTION.duration.switch,
  /** 兼容别名：等于 fade（180ms） */
  leave: THEME_MOTION.duration.leave,
  /** 缓慢转场：450ms */
  slow: THEME_MOTION.duration.slow,
  drawer: THEME_MOTION.duration.drawer,
  number: THEME_MOTION.duration.number,
} as const

export const MOTION_EASE = {
  /** 元素位移缓出：cubic-bezier(.16,1,.3,1) */
  out: THEME_MOTION.easing.easeOut,
  /** 兼容别名：入场/主推曲线（同 spring） */
  enter: THEME_MOTION.easing.spring,
  /** 对称转场缓入缓出：cubic-bezier(.65,0,.35,1) */
  inout: THEME_MOTION.easing.easeInOut,
  /** H5 导航扩散转场专用曲线（保留，不破坏现有 H5 导航转场） */
  page: THEME_MOTION.easing.page,
  /** 主推弹簧曲线：cubic-bezier(.22,1,.36,1)（快起慢收） */
  spring: THEME_MOTION.easing.spring,
  /** 兼容别名：同 spring */
  springSoft: THEME_MOTION.easing.spring,
} as const

/**
 * 全局导航转场主题（唯一开关）。
 *
 * 所有页面点击跳转统一走「功能页」同款圆形扩散转场；
 * 页面不再各写 navigateTo + 动画。改这里一处即可全站应用/关闭。
 */
export const MOTION_THEME = {
  /** 总开关：false 时恢复系统默认瞬时跳转 */
  navigationReveal: true,
  /** 扩散转场时长（视图切换 280ms） */
  navigationDuration: THEME_MOTION.duration.switch,
  /** 覆盖层底色（新页面出现前的过渡底色） */
  navigationBackdrop: '#f5f5f7',
  /** 没有点击坐标时的兜底扩散中心 */
  fallbackOrigin: { x: '50%', y: '50%' },
  /** 进入：从点击位置展开新页面 */
  navigationEnterOldAnim: 'none',
  navigationEnterNewAnim: 'zxViewReveal',
  /** 返回/关闭：当前页面按原点击位置收起 */
  navigationBackOldAnim: 'zxViewCollapse',
  navigationBackNewAnim: 'none',
  /**
   * 页面子元素是否参与错峰入场。
   * 开启后各页面统一按顺序逐个错层出现。
   */
  pageChildEntrance: true,
} as const
