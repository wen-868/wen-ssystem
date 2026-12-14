/**
 * 全局动效常量（唯一出处）
 *
 * 页面不要自己写动画时长/缓动；统一从这里或 motion.scss 的 CSS token 取。
 * 更换主题时只改这一处 + motion/styles.scss。
 */
export const MOTION_DURATION = {
  micro: 120,
  fast: 150,
  base: 200,
  enter: 280,
  leave: 180,
  slow: 320,
  drawer: 400,
  number: 600,
} as const

export const MOTION_EASE = {
  out: 'cubic-bezier(.215,.61,.355,1)',
  enter: 'cubic-bezier(.22,.61,.36,1)',
  inout: 'cubic-bezier(.645,.045,.355,1)',
  page: 'cubic-bezier(.32,.72,0,1)',
  // 兼容旧版 Android WebView：不使用较新的 CSS linear() 缓动，改用等效回弹贝塞尔
  spring: 'cubic-bezier(.34, 1.56, .64, 1)',
  springSoft: 'cubic-bezier(.22, 1, .36, 1)',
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
  /** 扩散转场时长 */
  navigationDuration: MOTION_DURATION.enter,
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
