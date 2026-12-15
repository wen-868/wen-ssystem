import type { App, Directive } from 'vue'
import AnimatedNumber from './components/animated-number.vue'
import { motionDirectives } from './directives'
import { initGlobalMotion, installPageViewRuntime, revealFromElement } from './runtime'

export { AnimatedNumber, initGlobalMotion, installPageViewRuntime, revealFromElement }
export { MOTION_DURATION, MOTION_EASE, MOTION_THEME } from './tokens'
export { MOTION_EFFECTS, MOTION_SURFACE, applyMotionTheme } from './theme'
export {
  vParallax,
  vMagnet,
  vLiquid,
  vScrollFocus,
  vImageExpand,
  vSheetDrag,
  motionDirectives,
} from './directives'

/**
 * 全局安装：main.js 只调用一次。
 * - 注册 6 个交互指令
 * - 注册 AnimatedNumber 组件
 * 页面只使用 v-* / <animated-number>，不再各自实现动效。
 */
export function installMotion(app: App) {
  app.component('AnimatedNumber', AnimatedNumber)
  Object.entries(motionDirectives).forEach(([name, directive]) => {
    app.directive(name, directive as Directive)
  })
}
