/**
 * 移动端主题中心 · 唯一令牌真相源（MS-MOB-NATIVE-THEME-CENTER-01）
 *
 * 本文件是颜色、间距、圆角、阴影、字号、组件尺寸、动效、按钮按压、
 * 骨架屏与键盘顶起参数的唯一出处：
 *  - TS 消费者：直接 import 本文件（App / 微信小程序 / H5 通用）；
 *  - SCSS 消费者：uni.scss / motion/styles.scss 使用同值回退（由
 *    tests/theme-center.spec.ts 做一致性校验，禁止任一方私自改值）；
 *  - H5 DOM 消费者：theme/index.ts:applyUITheme 把令牌同步为 --zx-* CSS 变量。
 *
 * 语义分层（冲突显式命名，不混用）：
 *  - brand：设计方案 §4.1 的品牌/启动/logo 语义（#22289a 系），用于启动登录页与品牌标识；
 *  - business：Atlas Blue 业务主色（#2563EB 系），冻结业务交互视觉，不得被 brand 覆盖；
 *  - gray：设计方案 §4.1 灰阶；businessGray 为冻结业务灰阶（与原 UI 等值，不批量换色）；
 *  - semantic：设计方案 §4.1 语义色；businessSemantic 为冻结业务语义色（兼容映射）。
 */

/** 品牌/启动/logo 语义（设计方案 §4.1） */
export const THEME_BRAND = {
  900: '#22289a',
  700: '#4338ca',
  600: '#4f46e5',
  500: '#6366f1',
  100: '#eef2ff',
  50: '#f0efff',
} as const

/** 业务主色：Atlas Blue（冻结业务交互视觉，显式命名，与 brand 区分） */
export const THEME_BUSINESS = {
  primary: '#2563EB',
  primaryHover: '#3B76F0',
  primaryActive: '#1D4ED8',
  primarySoft: 'rgba(37, 99, 235, 0.12)',
  gradient: 'linear-gradient(135deg, #2563EB 0%, #1D4ED8 100%)',
} as const

/** 设计方案 §4.1 灰阶（语义灰） */
export const THEME_GRAY = {
  900: '#17171f',
  800: '#262626',
  700: '#404040',
  400: '#a3a3a3',
  300: '#d4d4d4',
  200: '#e5e5e5',
} as const

/** 冻结业务灰阶（与现有 uni.scss $uni-gray-* 等值，兼容保留） */
export const THEME_BUSINESS_GRAY = {
  0: '#FFFFFF',
  50: '#F8F8F8',
  100: '#F0F0F0',
  200: '#E5E5E5',
  300: '#D4D4D4',
  400: '#A3A3A3',
  500: '#737373',
  600: '#525252',
  700: '#404040',
  800: '#262626',
  900: '#171717',
} as const

/** 设计方案 §4.1 语义色 */
export const THEME_SEMANTIC = {
  success: '#16a34a',
  warning: '#f59e0b',
  error: '#ef4444',
  info: '#3b82f6',
} as const

/** 冻结业务语义色（4 个现有页面状态色等值映射，未批量换色） */
export const THEME_BUSINESS_SEMANTIC = {
  success: '#3A9D5C',
  successSoft: 'rgba(58, 157, 92, 0.12)',
  warning: '#C8803A',
  warningSoft: 'rgba(200, 128, 58, 0.12)',
  error: '#C45050',
  errorSoft: 'rgba(196, 80, 80, 0.12)',
  info: '#2563EB',
  infoSoft: 'rgba(37, 99, 235, 0.12)',
} as const

/** 表面色 */
export const THEME_SURFACE = {
  page: '#F5F5F7',
  card: '#FFFFFF',
  cardBorder: 'rgba(15, 23, 42, 0.035)',
  cardShadow: '0 6rpx 20rpx rgba(15, 23, 42, 0.05), 0 1rpx 4rpx rgba(15, 23, 42, 0.025)',
  text: '#171717',
  textSecondary: '#525252',
  textGrey: '#737373',
  textPlaceholder: '#A3A3A3',
  border: '#E5E5E5',
  borderLight: '#F0F0F0',
  inverse: '#FFFFFF',
  backdrop: 'rgba(255,255,255,.76)',
  backdropSolid: '#ffffff',
} as const

/** 设计方案 §4.2 间距基数（4px 基准：4/8/12/16/24/32/48），px 与 rpx 双单位 */
export const THEME_SPACING = {
  px: { 4: '4px', 8: '8px', 12: '12px', 16: '16px', 24: '24px', 32: '32px', 48: '48px' },
  rpx: { 4: '8rpx', 8: '16rpx', 12: '24rpx', 16: '32rpx', 24: '48rpx', 32: '64rpx', 48: '96rpx' },
} as const

/** 设计方案 §4.2 圆角：小 8px / 中 14px / 大 20px / 胶囊 999px（rpx 值供 uni 样式消费） */
export const THEME_RADIUS = {
  small: '16rpx',
  medium: '28rpx',
  large: '40rpx',
  pill: '999rpx',
} as const

/** 设计方案 §4.2 阴影 */
export const THEME_SHADOW = {
  light: '0 2rpx 4rpx rgba(34, 40, 154, 0.06)',
  medium: '0 12rpx 40rpx rgba(34, 40, 154, 0.10)',
} as const

/** 7 档字号体系（现有冻结阶梯，唯一出处） */
export const THEME_TYPOGRAPHY = {
  /** 角标、时间、极小辅助信息：11px */
  micro: '22rpx',
  /** 次要说明、标签：13px */
  caption: '26rpx',
  /** 正文：15px */
  body: '30rpx',
  /** 强调正文、卡片标题：17px */
  subtitle: '34rpx',
  /** 页面/模块标题：19px */
  title: '38rpx',
  /** 大标题、重点数字：22px */
  headline: '44rpx',
  /** 金额/核心经营数字：26px */
  display: '52rpx',
} as const

/** 组件尺寸（现有 UI_THEME 冻结值，迁移为令牌） */
export const THEME_COMPONENTS = {
  icon: {
    lg: '76rpx',
    xl: '114rpx',
  },
  card: {
    background: '#ffffff',
    border: 'rgba(15, 23, 42, 0.035)',
    radius: '30rpx',
    padding: '32rpx',
    minHeight: '280rpx',
    listHeight: '184rpx',
    sectionGap: '24rpx',
    titleFont: '34rpx',
    labelFont: '26rpx',
    descFont: '26rpx',
    valueFont: '38rpx',
    iconGap: '12rpx',
    iconBox: '64rpx',
    iconInner: '32rpx',
    iconRadius: '16rpx',
    rowGap: '24rpx',
    infoWeight: '400',
    infoNameFont: '30rpx',
    infoLabelFont: '26rpx',
    infoDescFont: '26rpx',
    iconAlign: 'middle',
    iconLineHeight: '1',
    listTitleFont: '26rpx',
    listDescFont: '22rpx',
    listBadgeFont: '22rpx',
    shadow: '0 6rpx 20rpx rgba(15, 23, 42, 0.05), 0 1rpx 4rpx rgba(15, 23, 42, 0.025)',
  },
  button: {
    height: '88rpx',
    radius: '44rpx',
  },
  input: {
    height: '80rpx',
    radius: '40rpx',
  },
  chip: {
    height: '64rpx',
    radius: '32rpx',
  },
  header: {
    height: '88rpx',
    backSize: '88rpx',
    backIcon: '36rpx',
  },
  tabbar: {
    height: '112rpx',
  },
} as const

export const THEME_FONT_FAMILY = '-apple-system, BlinkMacSystemFont, "PingFang SC", "HarmonyOS Sans SC", "Noto Sans SC", "Microsoft YaHei", "Helvetica Neue", Arial, sans-serif'

/**
 * 设计方案 §4.3 动画系统（唯一时长/缓动来源）。
 * 保留 base/leave/drawer/number 兼容别名，值映射到设计基准；
 * H5 导航扩散转场的 page 曲线由 MOTION_EASE.page 保留（不恢复全局 View Transition）。
 */
export const THEME_MOTION = {
  duration: {
    enter: 280,
    fade: 180,
    switch: 280,
    micro: 120,
    fast: 80,
    slow: 450,
    /** 兼容别名：原 base（页面/弹窗悬浮） */
    base: 200,
    /** 兼容别名：等于 fade */
    leave: 180,
    drawer: 400,
    number: 600,
  },
  easing: {
    spring: 'cubic-bezier(.22,1,.36,1)',
    easeOut: 'cubic-bezier(.16,1,.3,1)',
    easeInOut: 'cubic-bezier(.65,0,.35,1)',
    /** H5 导航扩散转场专用曲线（保留，不破坏现有 H5 导航转场） */
    page: 'cubic-bezier(.32,.72,0,1)',
  },
} as const

/** 按钮按压规范：缩放 0.97 / 120ms / spring 回弹 */
export const THEME_BUTTON_PRESS = {
  scale: 0.97,
  duration: 120,
  easing: THEME_MOTION.easing.spring,
} as const

/** 骨架屏规范：1200ms 循环微光；数据到位后 180ms 淡入替换 */
export const THEME_SKELETON = {
  shimmerDuration: 1200,
  settleFade: 180,
} as const

/** 键盘顶起规范（H5 验证参数与 App 原生适配分离） */
export const THEME_KEYBOARD_LIFT = {
  clampMin: 0,
  clampMax: 92,
  quantize: 2,
  lerp: 0.22,
  enterThreshold: 40,
  exitThreshold: 20,
} as const

/**
 * 旧名 → 新令牌 兼容映射说明（供报告与迁移清单引用）。
 * 只登记语义映射，不改变页面既有命名。
 */
export const THEME_ALIASES = {
  color: {
    '$uni-color-primary / COLOR_PRIMARY': 'business.primary（业务主色，保持 #2563EB）',
    '$uni-color-success': 'businessSemantic.success',
    '$uni-color-warning': 'businessSemantic.warning',
    '$uni-color-error': 'businessSemantic.error',
    '$uni-color-info': 'businessSemantic.info',
    'brand /* 启动/logo */': 'brand.900 (#22289a) / brand.500 (#6366f1)',
  },
  typography: {
    '$zx-font-*': 'THEME_TYPOGRAPHY（7 档不变）',
  },
  motion: {
    'MOTION_DURATION.base': 'THEME_MOTION.duration.base（200ms 兼容保留）',
    'MOTION_DURATION.leave': 'THEME_MOTION.duration.fade（180ms）',
    'MOTION_DURATION.fast': 'THEME_MOTION.duration.fast（80ms）',
    'MOTION_DURATION.slow': 'THEME_MOTION.duration.slow（450ms）',
    'MOTION_EASE.out': 'THEME_MOTION.easing.easeOut',
    'MOTION_EASE.enter / spring': 'THEME_MOTION.easing.spring',
    'MOTION_EASE.inout': 'THEME_MOTION.easing.easeInOut',
  },
} as const

/** 主题中心聚合对象（供报告/诊断/测试核对，不直接作为样式消费入口） */
export const THEME_TOKENS = {
  brand: THEME_BRAND,
  business: THEME_BUSINESS,
  gray: THEME_GRAY,
  businessGray: THEME_BUSINESS_GRAY,
  semantic: THEME_SEMANTIC,
  businessSemantic: THEME_BUSINESS_SEMANTIC,
  surface: THEME_SURFACE,
  spacing: THEME_SPACING,
  radius: THEME_RADIUS,
  shadow: THEME_SHADOW,
  typography: THEME_TYPOGRAPHY,
  components: THEME_COMPONENTS,
  motion: THEME_MOTION,
  buttonPress: THEME_BUTTON_PRESS,
  skeleton: THEME_SKELETON,
  keyboardLift: THEME_KEYBOARD_LIFT,
} as const
