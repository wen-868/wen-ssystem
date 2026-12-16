/**
 * 全站 UI 主题中心（唯一出处）— MS-MOB-NATIVE-THEME-CENTER-01
 *
 * 令牌定义全部来自 `./tokens`；本文件负责：
 *  1. 保持既有 UI_THEME 形状（字号 7 档、卡片/按钮/输入框/导航栏/图标尺寸）不变；
 *  2. 把颜色、间距、圆角、阴影、动效、按钮按压、骨架屏、键盘顶起参数
 *     同步为 --zx-* CSS 变量（H5 DOM 消费）；
 *  3. 三端安全：非 DOM（App 逻辑层/小程序构建期/SSR）不抛错，返回静态令牌回退，
 *     App/MP 通过 SCSS 静态回退与 TS 令牌直接消费。
 */
import {
  THEME_BUTTON_PRESS,
  THEME_BRAND,
  THEME_BUSINESS,
  THEME_BUSINESS_GRAY,
  THEME_BUSINESS_SEMANTIC,
  THEME_COMPONENTS,
  THEME_FONT_FAMILY,
  THEME_GRAY,
  THEME_KEYBOARD_LIFT,
  THEME_MOTION,
  THEME_RADIUS,
  THEME_SEMANTIC,
  THEME_SHADOW,
  THEME_SKELETON,
  THEME_SPACING,
  THEME_SURFACE,
  THEME_TYPOGRAPHY,
} from './tokens'

export {
  THEME_ALIASES,
  THEME_BUTTON_PRESS,
  THEME_BRAND,
  THEME_BUSINESS,
  THEME_BUSINESS_GRAY,
  THEME_BUSINESS_SEMANTIC,
  THEME_COMPONENTS,
  THEME_GRAY,
  THEME_KEYBOARD_LIFT,
  THEME_MOTION,
  THEME_RADIUS,
  THEME_SEMANTIC,
  THEME_SHADOW,
  THEME_SKELETON,
  THEME_SPACING,
  THEME_SURFACE,
  THEME_TOKENS,
  THEME_TYPOGRAPHY,
} from './tokens'

/** 既有 UI_THEME 形状（从令牌派生；值保持冻结不变） */
export const UI_THEME = {
  fontFamily: THEME_FONT_FAMILY,
  typography: THEME_TYPOGRAPHY,
  icon: THEME_COMPONENTS.icon,
  card: THEME_COMPONENTS.card,
  button: THEME_COMPONENTS.button,
  input: THEME_COMPONENTS.input,
  chip: THEME_COMPONENTS.chip,
  header: THEME_COMPONENTS.header,
  tabbar: THEME_COMPONENTS.tabbar,
} as const

export type UITheme = typeof UI_THEME

/**
 * 主题令牌 → CSS 变量表（唯一映射）。
 * 值中的 rpx 在 H5 DOM 写入时转换为 px；非 DOM 场景由 uni.scss 的静态 rpx 回退消费。
 */
export function getThemeCssVars(): Record<string, string> {
  const vars: Record<string, string> = {}
  vars['--zx-font-family'] = THEME_FONT_FAMILY
  Object.entries(THEME_TYPOGRAPHY).forEach(([key, value]) => { vars[`--zx-font-${key}`] = value })
  Object.entries(THEME_COMPONENTS.icon).forEach(([key, value]) => { vars[`--zx-icon-${key}`] = value })

  // 卡片/组件尺寸（沿用既有 --zx-* 变量名，页面与 uni.scss 已消费）
  const c = THEME_COMPONENTS.card
  vars['--zx-card-bg'] = c.background
  vars['--zx-card-border'] = c.border
  vars['--zx-card-radius'] = c.radius
  vars['--zx-card-padding'] = c.padding
  vars['--zx-card-min-height'] = c.minHeight
  vars['--zx-list-card-height'] = c.listHeight
  vars['--zx-card-shadow'] = c.shadow
  vars['--zx-card-section-gap'] = c.sectionGap
  vars['--zx-card-title-font'] = c.titleFont
  vars['--zx-card-label-font'] = c.labelFont
  vars['--zx-card-desc-font'] = c.descFont
  vars['--zx-card-value-font'] = c.valueFont
  vars['--zx-card-icon-gap'] = c.iconGap
  vars['--zx-icon-box'] = c.iconBox
  vars['--zx-icon-inner'] = c.iconInner
  vars['--zx-icon-radius'] = c.iconRadius
  vars['--zx-row-gap'] = c.rowGap
  vars['--zx-info-weight'] = c.infoWeight
  vars['--zx-info-name-font'] = c.infoNameFont
  vars['--zx-info-label-font'] = c.infoLabelFont
  vars['--zx-info-desc-font'] = c.infoDescFont
  vars['--zx-icon-align'] = c.iconAlign
  vars['--zx-icon-line-height'] = c.iconLineHeight
  vars['--zx-list-title-font'] = c.listTitleFont
  vars['--zx-list-desc-font'] = c.listDescFont
  vars['--zx-list-badge-font'] = c.listBadgeFont
  vars['--zx-button-height'] = THEME_COMPONENTS.button.height
  vars['--zx-button-radius'] = THEME_COMPONENTS.button.radius
  vars['--zx-input-height'] = THEME_COMPONENTS.input.height
  vars['--zx-input-radius'] = THEME_COMPONENTS.input.radius
  vars['--zx-chip-height'] = THEME_COMPONENTS.chip.height
  vars['--zx-chip-radius'] = THEME_COMPONENTS.chip.radius
  vars['--zx-header-height'] = THEME_COMPONENTS.header.height
  vars['--zx-back-size'] = THEME_COMPONENTS.header.backSize
  vars['--zx-back-icon'] = THEME_COMPONENTS.header.backIcon
  vars['--zx-tabbar-height'] = THEME_COMPONENTS.tabbar.height

  // 颜色语义分层
  Object.entries(THEME_BRAND).forEach(([key, value]) => { vars[`--zx-brand-${key}`] = value })
  vars['--zx-business-primary'] = THEME_BUSINESS.primary
  vars['--zx-business-primary-hover'] = THEME_BUSINESS.primaryHover
  vars['--zx-business-primary-active'] = THEME_BUSINESS.primaryActive
  vars['--zx-business-primary-soft'] = THEME_BUSINESS.primarySoft
  vars['--zx-business-gradient'] = THEME_BUSINESS.gradient
  Object.entries(THEME_GRAY).forEach(([key, value]) => { vars[`--zx-color-gray-${key}`] = value })
  Object.entries(THEME_BUSINESS_GRAY).forEach(([key, value]) => { vars[`--zx-gray-${key}`] = value })
  Object.entries(THEME_SEMANTIC).forEach(([key, value]) => { vars[`--zx-color-${key}`] = value })
  Object.entries(THEME_BUSINESS_SEMANTIC).forEach(([key, value]) => { vars[`--zx-color-business-${key}`] = value })
  vars['--zx-surface-page'] = THEME_SURFACE.page
  vars['--zx-surface-card'] = THEME_SURFACE.card
  vars['--zx-surface-card-border'] = THEME_SURFACE.cardBorder
  vars['--zx-surface-card-shadow'] = THEME_SURFACE.cardShadow
  vars['--zx-surface-text'] = THEME_SURFACE.text
  vars['--zx-surface-text-secondary'] = THEME_SURFACE.textSecondary
  vars['--zx-surface-text-grey'] = THEME_SURFACE.textGrey
  vars['--zx-surface-text-placeholder'] = THEME_SURFACE.textPlaceholder
  vars['--zx-surface-border'] = THEME_SURFACE.border
  vars['--zx-surface-border-light'] = THEME_SURFACE.borderLight
  vars['--zx-surface-inverse'] = THEME_SURFACE.inverse
  vars['--zx-page-backdrop'] = THEME_SURFACE.backdrop
  vars['--zx-page-backdrop-solid'] = THEME_SURFACE.backdropSolid

  // 间距 / 圆角 / 阴影
  Object.entries(THEME_SPACING.px).forEach(([key, value]) => { vars[`--zx-space-${key}`] = value })
  Object.entries(THEME_SPACING.rpx).forEach(([key, value]) => { vars[`--zx-space-${key}-rpx`] = value })
  vars['--zx-radius-small'] = THEME_RADIUS.small
  vars['--zx-radius-medium'] = THEME_RADIUS.medium
  vars['--zx-radius-large'] = THEME_RADIUS.large
  vars['--zx-radius-pill'] = THEME_RADIUS.pill
  vars['--zx-shadow-light'] = THEME_SHADOW.light
  vars['--zx-shadow-medium'] = THEME_SHADOW.medium

  // 动效（与 motion/tokens.ts 同源）
  const d = THEME_MOTION.duration
  vars['--zx-motion-micro'] = `${d.micro}ms`
  vars['--zx-motion-fast'] = `${d.fast}ms`
  vars['--zx-motion-base'] = `${d.base}ms`
  vars['--zx-motion-enter'] = `${d.enter}ms`
  vars['--zx-motion-fade'] = `${d.fade}ms`
  vars['--zx-motion-switch'] = `${d.switch}ms`
  vars['--zx-motion-leave'] = `${d.leave}ms`
  vars['--zx-motion-slow'] = `${d.slow}ms`
  vars['--zx-ease-spring'] = THEME_MOTION.easing.spring
  vars['--zx-ease-out'] = THEME_MOTION.easing.easeOut
  vars['--zx-ease-inout'] = THEME_MOTION.easing.easeInOut
  vars['--zx-ease-enter'] = THEME_MOTION.easing.spring
  vars['--zx-ease-spring-soft'] = THEME_MOTION.easing.spring
  vars['--zx-ease-page'] = THEME_MOTION.easing.page

  // 按钮按压 / 骨架屏 / 键盘顶起
  vars['--zx-press-scale'] = String(THEME_BUTTON_PRESS.scale)
  vars['--zx-press-duration'] = `${THEME_BUTTON_PRESS.duration}ms`
  vars['--zx-press-ease'] = THEME_BUTTON_PRESS.easing
  vars['--zx-skeleton-shimmer-duration'] = `${THEME_SKELETON.shimmerDuration}ms`
  vars['--zx-skeleton-fade-duration'] = `${THEME_SKELETON.settleFade}ms`
  vars['--zx-kb-clamp-min'] = `${THEME_KEYBOARD_LIFT.clampMin}px`
  vars['--zx-kb-clamp-max'] = `${THEME_KEYBOARD_LIFT.clampMax}px`
  vars['--zx-kb-quantize'] = `${THEME_KEYBOARD_LIFT.quantize}px`
  vars['--zx-kb-lerp'] = String(THEME_KEYBOARD_LIFT.lerp)
  vars['--zx-kb-enter-threshold'] = `${THEME_KEYBOARD_LIFT.enterThreshold}px`
  vars['--zx-kb-exit-threshold'] = `${THEME_KEYBOARD_LIFT.exitThreshold}px`
  return vars
}

/** rpx → px（H5 CSS 变量写入；非 DOM 环境按 375 宽度回退） */
export function rpxToPxValue(value: string): string {
  if (!value.includes('rpx')) return value
  const width = typeof window !== 'undefined' ? window.innerWidth || 375 : 375
  const upx2px = typeof uni !== 'undefined' && typeof (uni as any).upx2px === 'function'
    ? (uni as any).upx2px as (n: number) => number
    : null
  return value.replace(/(-?\d+(?:\.\d+)?)rpx/g, (_match, num) => {
    const n = Number(num)
    const computed = upx2px ? upx2px(n) : (n * width) / 750
    return `${computed}px`
  })
}

/**
 * 应用主题到 H5 DOM；非 DOM 环境安全返回 false（不抛错）。
 * 返回值仅作诊断/证据用，调用方无需依赖。
 */
export function applyUITheme(root?: HTMLElement | null): boolean {
  if (typeof document === 'undefined' || typeof window === 'undefined') return false
  const el = root ?? document.documentElement
  if (!el || !el.style) return false
  try {
    const vars = getThemeCssVars()
    for (const [name, value] of Object.entries(vars)) {
      el.style.setProperty(name, rpxToPxValue(value))
    }
    return true
  } catch {
    // 主题应用失败不阻断页面/输入
    return false
  }
}

export interface ThemeApplyResult {
  applied: boolean
  mode: 'dom' | 'static'
  variables: Record<string, string>
}

/**
 * 三端统一主题应用入口：
 *  - H5 DOM：写入 CSS 变量，返回 applied=true/mode='dom'；
 *  - App/MP/SSR 等非 DOM：不抛错，返回静态令牌回退（mode='static'），
 *    由 uni.scss 静态回退与 TS 令牌直接消费。
 */
export function applyTheme(root?: HTMLElement | null): ThemeApplyResult {
  const variables = getThemeCssVars()
  const applied = applyUITheme(root)
  return { applied, mode: applied ? 'dom' : 'static', variables }
}

/** 静态回退样式表（App/MP 可将等价变量写入样式或直接引用 TS 令牌） */
export function getStaticThemeCss(): string {
  const vars = Object.entries(getThemeCssVars())
    .map(([name, value]) => `  ${name}: ${value};`)
    .join('\n')
  return `:root {\n${vars}\n}`
}
