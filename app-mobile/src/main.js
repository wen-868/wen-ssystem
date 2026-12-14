import { createSSRApp } from 'vue'
import { createPinia } from 'pinia'
import App from './App.vue'
import { initGlobalMotion, installMotion } from './motion'
import { applyUITheme } from './theme'
import { initGlobalNumberInput } from './utils/number-input'

let domRuntimeReady = false

/** App 端 onLaunch 可能早于 WebView DOM 就绪：页面首次 mounted 时再兜底初始化一次 */
function ensureDomRuntime() {
  if (domRuntimeReady) return
  if (typeof document === 'undefined') return
  domRuntimeReady = true
  applyUITheme()
  initGlobalMotion()
  initGlobalNumberInput()
}

export function createApp() {
  const app = createSSRApp(App)
  const pinia = createPinia()
  app.use(pinia)
  installMotion(app)
  app.mixin({
    mounted() {
      ensureDomRuntime()
    },
  })
  return { app, pinia }
}
