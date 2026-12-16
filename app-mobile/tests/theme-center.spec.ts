/**
 * MS-MOB-NATIVE-THEME-CENTER-01 · 主题中心令牌真相源与消费者契约
 *
 * 守护：
 *  - 设计方案 §4.1/§4.2/§4.3 的令牌值落地（品牌色阶、语义色、间距、圆角、阴影、7 档字号、
 *    动效时长/曲线、按钮 0.97/120ms、骨架屏 1200ms/180ms、键盘顶起 0–92px/2px/0.22/40–20px）；
 *  - 品牌（#22289a 系）与业务主色（Atlas Blue #2563EB 系）显式分层、不混用；
 *  - TS 令牌 ↔ SCSS 静态回退 ↔ H5 CSS 变量 三处同值；
 *  - 非 DOM（App/MP/SSR）主题应用不抛错、返回静态回退；
 *  - 页面/全局消费者真实引用令牌（非空壳）。
 */
import { describe, it, expect } from 'vitest'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import {
  THEME_BRAND,
  THEME_BUSINESS,
  THEME_BUSINESS_GRAY,
  THEME_BUSINESS_SEMANTIC,
  THEME_BUTTON_PRESS,
  THEME_GRAY,
  THEME_KEYBOARD_LIFT,
  THEME_MOTION,
  THEME_RADIUS,
  THEME_SEMANTIC,
  THEME_SHADOW,
  THEME_SKELETON,
  THEME_SPACING,
  THEME_TYPOGRAPHY,
} from '../src/theme/tokens'
import {
  UI_THEME,
  applyTheme,
  applyUITheme,
  getStaticThemeCss,
  getThemeCssVars,
} from '../src/theme'
import { MOTION_DURATION, MOTION_EASE } from '../src/motion/tokens'
import { applyMotionTheme } from '../src/motion/theme'
import {
  COLOR_BRAND_900,
  COLOR_BUSINESS_PRIMARY,
  COLOR_PRIMARY,
  COLOR_SEMANTIC_SUCCESS,
  COLOR_SUCCESS,
} from '../src/constants/colors'

const SRC = resolve(__dirname, '../src')
const readSrc = (rel: string) => readFileSync(resolve(SRC, rel), 'utf8')

describe('主题中心 · 色彩语义分层（§4.1）', () => {
  it('品牌色阶 = 设计方案 §4.1（logo/启动语义）', () => {
    expect(THEME_BRAND[900]).toBe('#22289a')
    expect(THEME_BRAND[700]).toBe('#4338ca')
    expect(THEME_BRAND[600]).toBe('#4f46e5')
    expect(THEME_BRAND[500]).toBe('#6366f1')
    expect(THEME_BRAND[100]).toBe('#eef2ff')
    expect(THEME_BRAND[50]).toBe('#f0efff')
  })

  it('业务主色 = Atlas Blue 显式命名，与品牌主色不冲突、不混用', () => {
    expect(THEME_BUSINESS.primary).toBe('#2563EB')
    expect(THEME_BUSINESS.primaryActive).toBe('#1D4ED8')
    expect(THEME_BUSINESS.primary).not.toBe(THEME_BRAND[900])
  })

  it('灰阶/语义色统一为设计基准 token，冻结业务视觉以 business 前缀兼容映射', () => {
    expect(THEME_GRAY[900]).toBe('#17171f')
    expect(THEME_GRAY[400]).toBe('#a3a3a3')
    expect(THEME_SEMANTIC).toEqual({
      success: '#16a34a', warning: '#f59e0b', error: '#ef4444', info: '#3b82f6',
    })
    expect(THEME_BUSINESS_SEMANTIC.success).toBe('#3A9D5C')
    expect(THEME_BUSINESS_SEMANTIC.warning).toBe('#C8803A')
    expect(THEME_BUSINESS_SEMANTIC.error).toBe('#C45050')
    expect(THEME_BUSINESS_GRAY[900]).toBe('#171717')
  })

  it('constants/colors.ts 从主题中心派生：业务主色与品牌色各自命名', () => {
    expect(COLOR_PRIMARY).toBe('#2563EB')
    expect(COLOR_BUSINESS_PRIMARY).toBe('#2563EB')
    expect(COLOR_BRAND_900).toBe('#22289a')
    expect(COLOR_SUCCESS).toBe('#3A9D5C')
    expect(COLOR_SEMANTIC_SUCCESS).toBe('#16a34a')
  })
})

describe('主题中心 · 间距/圆角/阴影/字号/组件尺寸（§4.2）', () => {
  it('间距基数 4/8/12/16/24/32/48（px 与 rpx 双单位）', () => {
    expect(Object.values(THEME_SPACING.px)).toEqual(['4px', '8px', '12px', '16px', '24px', '32px', '48px'])
    expect(Object.values(THEME_SPACING.rpx)).toEqual(['8rpx', '16rpx', '24rpx', '32rpx', '48rpx', '64rpx', '96rpx'])
  })

  it('圆角 8/14/20/999px 与阴影轻/中（设计基准）', () => {
    expect(THEME_RADIUS).toEqual({ small: '16rpx', medium: '28rpx', large: '40rpx', pill: '999rpx' })
    expect(THEME_SHADOW.light).toContain('rgba(34, 40, 154, 0.06)')
    expect(THEME_SHADOW.medium).toContain('rgba(34, 40, 154, 0.10)')
  })

  it('7 档字号阶梯冻结不变', () => {
    expect(Object.keys(THEME_TYPOGRAPHY)).toEqual(['micro', 'caption', 'body', 'subtitle', 'title', 'headline', 'display'])
    expect(THEME_TYPOGRAPHY).toEqual({
      micro: '22rpx', caption: '26rpx', body: '30rpx', subtitle: '34rpx',
      title: '38rpx', headline: '44rpx', display: '52rpx',
    })
    expect(UI_THEME.typography).toEqual(THEME_TYPOGRAPHY)
  })

  it('组件尺寸保持既有 UI_THEME 形状与值（迁移不改冻结视觉）', () => {
    expect(UI_THEME.card.radius).toBe('30rpx')
    expect(UI_THEME.button.height).toBe('88rpx')
    expect(UI_THEME.input.height).toBe('80rpx')
    expect(UI_THEME.chip.height).toBe('64rpx')
    expect(UI_THEME.header.height).toBe('88rpx')
    expect(UI_THEME.tabbar.height).toBe('112rpx')
  })
})

describe('主题中心 · 动效/按钮/骨架/键盘（§4.3）', () => {
  it('动效时长：入场 280 / 淡入淡出 180 / 切换 280 / 微交互 120 / 快速 80 / 缓慢 450', () => {
    expect(MOTION_DURATION.enter).toBe(280)
    expect(MOTION_DURATION.fade).toBe(180)
    expect(MOTION_DURATION.switch).toBe(280)
    expect(MOTION_DURATION.micro).toBe(120)
    expect(MOTION_DURATION.fast).toBe(80)
    expect(MOTION_DURATION.slow).toBe(450)
    expect(THEME_MOTION.duration).toMatchObject({
      enter: 280, fade: 180, switch: 280, micro: 120, fast: 80, slow: 450,
    })
  })

  it('缓动曲线：spring / ease-out / ease-in-out 按设计基准统一', () => {
    expect(THEME_MOTION.easing.spring).toBe('cubic-bezier(.22,1,.36,1)')
    expect(THEME_MOTION.easing.easeOut).toBe('cubic-bezier(.16,1,.3,1)')
    expect(THEME_MOTION.easing.easeInOut).toBe('cubic-bezier(.65,0,.35,1)')
    expect(MOTION_EASE.spring).toBe(THEME_MOTION.easing.spring)
    expect(MOTION_EASE.out).toBe(THEME_MOTION.easing.easeOut)
    expect(MOTION_EASE.inout).toBe(THEME_MOTION.easing.easeInOut)
  })

  it('按钮按压 0.97/120ms/spring 与骨架屏 1200ms/180ms 令牌', () => {
    expect(THEME_BUTTON_PRESS.scale).toBe(0.97)
    expect(THEME_BUTTON_PRESS.duration).toBe(120)
    expect(THEME_BUTTON_PRESS.easing).toBe(THEME_MOTION.easing.spring)
    expect(THEME_SKELETON.shimmerDuration).toBe(1200)
    expect(THEME_SKELETON.settleFade).toBe(180)
  })

  it('键盘顶起参数：0–92px / 2px 量化 / lerp 0.22 / 40–20px 迟滞', () => {
    expect(THEME_KEYBOARD_LIFT).toEqual({
      clampMin: 0,
      clampMax: 92,
      quantize: 2,
      lerp: 0.22,
      enterThreshold: 40,
      exitThreshold: 20,
    })
  })
})

describe('主题中心 · 三处一致性（TS ↔ SCSS ↔ H5 CSS 变量）', () => {
  it('motion/styles.scss 的根变量与 THEME_MOTION 同值', () => {
    const scss = readSrc('motion/styles.scss')
    expect(scss).toContain('--zx-motion-micro: 120ms;')
    expect(scss).toContain('--zx-motion-fast: 80ms;')
    expect(scss).toContain('--zx-motion-enter: 280ms;')
    expect(scss).toContain('--zx-motion-fade: 180ms;')
    expect(scss).toContain('--zx-motion-switch: 280ms;')
    expect(scss).toContain('--zx-motion-slow: 450ms;')
    expect(scss).toContain('--zx-ease-out: cubic-bezier(.16, 1, .3, 1);')
    expect(scss).toContain('--zx-ease-inout: cubic-bezier(.65, 0, .35, 1);')
    expect(scss).toContain('--zx-ease-spring: cubic-bezier(.22, 1, .36, 1);')
  })

  it('uni.scss 静态回退令牌与主题中心同值（App/MP 无 CSS 变量可用）', () => {
    const scss = readSrc('uni.scss')
    expect(scss).toContain('$zx-brand-900: #22289a;')
    expect(scss).toContain('$zx-brand-600: #4f46e5;')
    expect(scss).toContain('$zx-business-primary: #2563EB;')
    expect(scss).toContain('$zx-color-success: #16a34a;')
    expect(scss).toContain('$zx-business-color-success: #3A9D5C;')
    expect(scss).toContain('$zx-radius-small: 16rpx;')
    expect(scss).toContain('$zx-radius-medium: 28rpx;')
    expect(scss).toContain('$zx-radius-large: 40rpx;')
    expect(scss).toContain('$zx-radius-pill: 999rpx;')
    expect(scss).toContain('$zx-press-scale: 0.97;')
    expect(scss).toContain('$zx-press-duration: 120ms;')
    expect(scss).toContain('$zx-skeleton-shimmer-duration: 1200ms;')
    expect(scss).toContain('$zx-skeleton-fade-duration: 180ms;')
    expect(scss).toContain('$zx-kb-clamp-max: 92px;')
    expect(scss).toContain('$zx-kb-lerp: 0.22;')
  })

  it('H5 CSS 变量映射覆盖色彩/间距/圆角/阴影/按压/骨架/键盘', () => {
    const vars = getThemeCssVars()
    expect(vars['--zx-brand-900']).toBe('#22289a')
    expect(vars['--zx-business-primary']).toBe('#2563EB')
    expect(vars['--zx-color-success']).toBe('#16a34a')
    expect(vars['--zx-radius-medium']).toBe('28rpx')
    expect(vars['--zx-space-16']).toBe('16px')
    expect(vars['--zx-shadow-light']).toContain('rgba(34, 40, 154, 0.06)')
    expect(vars['--zx-press-scale']).toBe('0.97')
    expect(vars['--zx-press-duration']).toBe('120ms')
    expect(vars['--zx-skeleton-shimmer-duration']).toBe('1200ms')
    expect(vars['--zx-skeleton-fade-duration']).toBe('180ms')
    expect(vars['--zx-kb-clamp-max']).toBe('92px')
    expect(vars['--zx-kb-quantize']).toBe('2px')
    expect(vars['--zx-kb-lerp']).toBe('0.22')
    expect(vars['--zx-kb-enter-threshold']).toBe('40px')
    expect(vars['--zx-kb-exit-threshold']).toBe('20px')
  })

  it('非 DOM（App/MP/SSR）主题应用不抛错、返回静态回退', () => {
    expect(typeof document).toBe('undefined')
    expect(() => applyUITheme()).not.toThrow()
    expect(applyUITheme()).toBe(false)
    const result = applyTheme()
    expect(result.mode).toBe('static')
    expect(result.applied).toBe(false)
    expect(result.variables['--zx-brand-900']).toBe('#22289a')
    expect(getStaticThemeCss()).toContain(':root')
    expect(getStaticThemeCss()).toContain('--zx-business-primary: #2563EB;')
    // 动效主题应用同样非 DOM 安全（不抛错）
    expect(() => applyMotionTheme()).not.toThrow()
  })
})

describe('主题中心 · 真实消费者（防空壳交付）', () => {
  it('全局入口应用主题（App.vue / main.js）', () => {
    expect(readSrc('App.vue')).toMatch(/applyUITheme\(\)/)
    expect(readSrc('main.js')).toMatch(/applyUITheme\(\)/)
    expect(readSrc('main.js')).toMatch(/installMotion/)
  })

  it('全局样式消费按压与骨架令牌（不再私写 0.97/1200ms 字面量）', () => {
    const motion = readSrc('motion/styles.scss')
    expect(motion).toContain('scale(var(--zx-press-scale, .97))')
    expect(motion).toContain('var(--zx-press-duration, var(--zx-motion-micro))')
    expect(motion).toContain('var(--zx-skeleton-shimmer-duration, 1200ms)')
    expect(motion).toContain('var(--zx-skeleton-fade-duration, 180ms)')

    const uni = readSrc('uni.scss')
    expect(uni).toContain('scale(var(--zx-press-scale, 0.97))')
  })

  it('商品详情骨架屏与淡入替换消费主题中心令牌', () => {
    const page = readSrc('pages/products/product-detail.vue')
    expect(page).toContain('var(--zx-skeleton-shimmer-duration, 1200ms)')
    expect(page).toContain('var(--zx-skeleton-fade-duration, 180ms)')
    expect(page).not.toContain('zxShimmerBg 1.4s')
  })

  it('可复用骨架屏组件与键盘顶起 composable 存在且消费令牌', () => {
    const skel = readSrc('components/zx-skeleton/zx-skeleton.vue')
    expect(skel).toContain('THEME_SKELETON')
    expect(skel).toContain('THEME_RADIUS')
    const kb = readSrc('theme/keyboard-lift.ts')
    expect(kb).toContain('THEME_KEYBOARD_LIFT')
    expect(readSrc('composables/useKeyboardLift.ts')).toContain('createKeyboardLift')
  })

  it('H5 导航转场保持 H5 条件编译（App 不误启用全局 View Transition）', () => {
    const runtime = readSrc('motion/runtime.ts')
    expect(runtime).toMatch(/\/\/ #ifdef H5\r?\n\s*return true\r?\n\s*\/\/ #endif/)
    expect(runtime).toMatch(/\/\/ #ifndef H5\r?\n\s*return false\r?\n\s*\/\/ #endif/)
  })
})
