import { MOTION_DURATION, MOTION_EASE, MOTION_THEME } from './tokens'
import { applyMotionTheme } from './theme'
import { buildAppViewRuntimeScript, installViewDomRuntime } from '../utils/view-dom-runtime'

const RIPPLE_SELECTOR = '.btn-primary, button, uni-button, [class$="-save-btn"], [class$="-action--primary"], [class$="-add"], [class$="-btn"]'

let lastPointer = { x: 0, y: 0 }
/** 每个页面被打开时的触点坐标：返回时按原路径收回到同一点 */
const pageOpenOrigins = new Map<string, { x: number; y: number }>()
let navigationPatched = false
let navigationBusy = false
let nativeNavigateTo: (options: any) => any = (options) => (uni as any).navigateTo(options)
let nativeNavigateBack: (options?: any) => any = (options) => (uni as any).navigateBack(options)

/**
 * H5 才启用 DOM/View Transitions 导航转场。
 * App 端每个页面是独立原生 WebView，location.hash 不会变化；
 * 若在 App 上套用同一套转场，会卡到 900ms 超时或对旧页面做 clip-path，导致卡顿/黑屏。
 */
const H5_NAV_TRANSITION = (() => {
  // #ifdef H5
  return true
  // #endif
  // #ifndef H5
  return false
  // #endif
})()

/** App 端页面在独立原生 WebView 中渲染，统一走系统原生页面转场参数，避免 DOM clip-path 卡死 */
const APP_NATIVE_ANIMATION = (() => {
  let enabled = false
  // #ifdef APP-PLUS
  enabled = true
  // #endif
  return enabled
})()

/** App 端统一页面转场：所有 uni 导航入口自动注入同一套时长/动画类型 */
function withAppPageMotion(options: any, mode: 'forward' | 'fade' | 'back' = 'forward') {
  const opts = options || {}
  if (!APP_NATIVE_ANIMATION || opts.noTransition || opts.animationType) return opts
  const animationType = mode === 'back' ? 'slide-out-right' : mode === 'fade' ? 'fade-in' : 'slide-in-right'
  return { ...opts, animationType, animationDuration: MOTION_DURATION.enter }
}

function reducedMotion(): boolean {
  // 真机全局动效由主题中心统一开启；系统「减弱动态效果」不再关闭全站动效
  return false
}

/** 记录最后一次点击坐标：全站导航转场统一从这里取扩散中心 */
function initPointerTracking() {
  if (typeof window !== 'undefined') {
    lastPointer = { x: window.innerWidth / 2, y: window.innerHeight / 2 }
  }
  const track = (x: number, y: number) => {
    if (Number.isFinite(x) && Number.isFinite(y)) lastPointer = { x, y }
  }
  document.addEventListener('pointerdown', (event: PointerEvent) => {
    track(event.clientX, event.clientY)
  }, { passive: true, capture: true })
  document.addEventListener('touchstart', (event: TouchEvent) => {
    const touch = event.touches?.[0]
    if (touch) track(touch.clientX, touch.clientY)
  }, { passive: true, capture: true })
}

/**
 * 统一导航转场：功能页同款圆形扩散。
 * 所有 uni.navigateTo / redirectTo / switchTab / reLaunch 都从这里走。
 */
function navigateWithReveal(
  options: any,
  native: (options: any) => any,
  origin?: { x: number; y: number },
) {
  if (options?.noTransition) {
    const { noTransition: _skip, ...rest } = options
    void _skip
    const result = native(rest)
    if (APP_NATIVE_ANIMATION) scheduleViewRuntime()
    return result
  }
  if (
    !H5_NAV_TRANSITION ||
    !MOTION_THEME.navigationReveal ||
    reducedMotion() ||
    typeof document === 'undefined' ||
    navigationBusy
  ) {
    const result = native(options)
    if (APP_NATIVE_ANIMATION) scheduleViewRuntime()
    return result
  }
  const x = origin?.x ?? lastPointer.x ?? window.innerWidth / 2
  const y = origin?.y ?? lastPointer.y ?? window.innerHeight / 2
  const width = window.innerWidth
  const height = window.innerHeight
  const radius = Math.hypot(Math.max(x, width - x), Math.max(y, height - y)) + 16
  navigationBusy = true

  // 优先使用 View Transitions：让新页面内容本身做圆形展开，而不是白屏遮罩
  const doc = document as Document & { startViewTransition?: (cb: () => Promise<void>) => any }
  if (typeof doc.startViewTransition === 'function') {
    document.documentElement.style.setProperty('--zx-nav-x', `${x}px`)
    document.documentElement.style.setProperty('--zx-nav-y', `${y}px`)
    document.documentElement.style.setProperty('--zx-nav-radius', `${radius}px`)
    document.documentElement.style.setProperty('--zx-nav-old-anim', MOTION_THEME.navigationEnterOldAnim)
    document.documentElement.style.setProperty('--zx-nav-new-anim', MOTION_THEME.navigationEnterNewAnim)
    document.documentElement.classList.add('zx-nav-transitioning')
    try {
      const transition = doc.startViewTransition(() => new Promise<void>((resolve) => {
        let settled = false
        const startHash = location.hash
        const done = () => {
          if (settled) return
          settled = true
          resolve()
        }
        const waitForNewPage = () => {
          if (settled) return
          if (location.hash !== startHash) {
            pageOpenOrigins.set(location.hash, { x, y })
            window.setTimeout(done, 32)
            return
          }
          window.setTimeout(waitForNewPage, 16)
        }
        try {
          native({
            ...options,
            success: (...args: any[]) => options?.success?.(...args),
            fail: (...args: any[]) => {
              options?.fail?.(...args)
              done()
            },
            complete: (...args: any[]) => options?.complete?.(...args),
          })
        } catch (err) {
          done()
          throw err
        }
        waitForNewPage()
        window.setTimeout(done, 900)
      }))
      let vtSettled = false
      const finishVt = () => {
        if (vtSettled) return
        vtSettled = true
        document.documentElement.classList.remove('zx-nav-transitioning')
        finishPageEntranceAnimations()
        navigationBusy = false
      }
      Promise.resolve(transition?.finished).catch(() => {}).finally(finishVt)
      // 安全兜底：任何 WebView 不支持/挂起 View Transition 时，也必须恢复页面与可点击状态
      window.setTimeout(finishVt, MOTION_THEME.navigationDuration + 600)
      return
    } catch {
      document.documentElement.classList.remove('zx-nav-transitioning')
      navigationBusy = false
    }
  }

  // 兼容不支持 View Transitions 的端：先导航，再让新页面内容从触点扩散出现
  const previousBody = activePageBody()
  document.documentElement.classList.add('zx-nav-transitioning')
  native(options)
  const revealPage = (attempt = 0) => {
    window.requestAnimationFrame(() => {
      const body = activePageBody()
      if ((!body || body === previousBody) && attempt < 12) {
        revealPage(attempt + 1)
        return
      }
      pageOpenOrigins.set(location.hash, { x, y })
      if (!body || body === previousBody || typeof body.animate !== 'function') {
        if (body) body.style.clipPath = ''
        document.documentElement.classList.remove('zx-nav-transitioning')
        finishPageEntranceAnimations()
        navigationBusy = false
        return
      }
      body.style.clipPath = `circle(0px at ${x}px ${y}px)`
      let settled = false
      const cleanupReveal = () => {
        if (settled) return
        settled = true
        body.style.clipPath = ''
        document.documentElement.classList.remove('zx-nav-transitioning')
        finishPageEntranceAnimations()
        navigationBusy = false
      }
      try {
        const animation = body.animate(
          [
            { clipPath: `circle(0px at ${x}px ${y}px)` },
            { clipPath: `circle(${radius}px at ${x}px ${y}px)` },
          ],
          { duration: MOTION_THEME.navigationDuration, easing: MOTION_EASE.enter, fill: 'both' },
        )
        animation.onfinish = cleanupReveal
        animation.oncancel = cleanupReveal
        Promise.resolve(animation.finished).then(cleanupReveal).catch(cleanupReveal)
        window.setTimeout(cleanupReveal, MOTION_THEME.navigationDuration + 180)
      } catch {
        // 某些 WebView animate/clip-path 异常时立即恢复，绝不能把页面留在 circle(0) 白屏
        cleanupReveal()
      }
    })
  }
  revealPage()
}

/** 统一返回转场：当前页面从触点收缩消失，露出上一页内容 */
function navigateBackWithTransition(options: any, native: (options?: any) => any) {
  if (
    !H5_NAV_TRANSITION ||
    !MOTION_THEME.navigationReveal ||
    reducedMotion() ||
    typeof document === 'undefined' ||
    navigationBusy
  ) {
    return native(options)
  }
  const closingHash = location.hash
  const openOrigin = pageOpenOrigins.get(closingHash)
  pageOpenOrigins.delete(closingHash)
  const x = openOrigin?.x ?? lastPointer.x ?? window.innerWidth / 2
  const y = openOrigin?.y ?? lastPointer.y ?? window.innerHeight / 2
  const width = window.innerWidth
  const height = window.innerHeight
  const radius = Math.hypot(Math.max(x, width - x), Math.max(y, height - y)) + 16
  navigationBusy = true
  document.documentElement.style.setProperty('--zx-nav-x', `${x}px`)
  document.documentElement.style.setProperty('--zx-nav-y', `${y}px`)
  document.documentElement.style.setProperty('--zx-nav-radius', `${radius}px`)
  document.documentElement.style.setProperty('--zx-nav-old-anim', MOTION_THEME.navigationBackOldAnim)
  document.documentElement.style.setProperty('--zx-nav-new-anim', MOTION_THEME.navigationBackNewAnim)
  document.documentElement.classList.add('zx-nav-transitioning')

  const doc = document as Document & { startViewTransition?: (cb: () => Promise<void>) => any }
  const cleanup = () => {
    document.documentElement.classList.remove('zx-nav-transitioning')
    finishPageEntranceAnimations()
    navigationBusy = false
  }

  if (typeof doc.startViewTransition === 'function') {
    try {
      const transition = doc.startViewTransition(() => new Promise<void>((resolve) => {
        let settled = false
        const startHash = location.hash
        const done = () => {
          if (settled) return
          settled = true
          resolve()
        }
        const waitForPrevPage = () => {
          if (settled) return
          if (location.hash !== startHash) {
            window.setTimeout(done, 32)
            return
          }
          window.setTimeout(waitForPrevPage, 16)
        }
        try {
          native({
            ...options,
            success: (...args: any[]) => options?.success?.(...args),
            fail: (...args: any[]) => {
              options?.fail?.(...args)
              done()
            },
            complete: (...args: any[]) => options?.complete?.(...args),
          })
        } catch (err) {
          done()
          throw err
        }
        waitForPrevPage()
        window.setTimeout(done, 900)
      }))
      let backSettled = false
      const finishBack = () => {
        if (backSettled) return
        backSettled = true
        cleanup()
      }
      Promise.resolve(transition?.finished).catch(() => {}).finally(finishBack)
      window.setTimeout(finishBack, MOTION_THEME.navigationDuration + 600)
      return
    } catch {
      cleanup()
    }
  }

  const body = activePageBody()
  if (!body || typeof body.animate !== 'function') {
    native(options)
    cleanup()
    return
  }
  body.style.clipPath = `circle(${radius}px at ${x}px ${y}px)`
  const animation = body.animate(
    [
      { clipPath: `circle(${radius}px at ${x}px ${y}px)` },
      { clipPath: `circle(0px at ${x}px ${y}px)` },
    ],
    { duration: MOTION_THEME.navigationDuration, easing: MOTION_EASE.enter, fill: 'both' },
  )
  animation.onfinish = () => {
    body.style.clipPath = ''
    native(options)
    cleanup()
  }
}
function scheduleViewRuntime(delay = MOTION_DURATION.enter + 80) {
  if (typeof setTimeout !== 'function') return
  setTimeout(() => installPageViewRuntime(), delay)
}

/** 为当前页面 WebView 安装视图层交互运行时（不重放入场动画，避免页面转场后跳闪） */
export function installPageViewRuntime() {
  // #ifdef APP-PLUS
  try {
    const plus = (globalThis as any).plus || (typeof window !== 'undefined' ? (window as any).plus : null)
    if (plus?.webview) {
      let wv: any = null
      try {
        const pages = getCurrentPages()
        const current = pages[pages.length - 1] as any
        wv = current && typeof current.$getAppWebview === 'function' ? current.$getAppWebview() : null
      } catch { /* ignore */ }
      if (!wv && typeof plus.webview.getTopWebview === 'function') wv = plus.webview.getTopWebview()
      if (!wv && typeof plus.webview.currentWebview === 'function') wv = plus.webview.currentWebview()
      if (wv && typeof wv.evalJS === 'function') wv.evalJS(buildAppViewRuntimeScript())
    }
  } catch {
    /* App 视图层注入失败时由全局样式兜底 */
  }
  // #endif
  if (typeof document !== 'undefined') installViewDomRuntime(document)
}

function installNavigationTransition() {
  if (navigationPatched || typeof uni === 'undefined') return
  navigationPatched = true
  ;['navigateTo', 'redirectTo', 'switchTab', 'reLaunch'].forEach((name) => {
    const original = (uni as any)?.[name]
    if (typeof original !== 'function') return
    const bound = original.bind(uni)
    if (name === 'navigateTo') nativeNavigateTo = bound
    ;(uni as any)[name] = (options: any) =>
      navigateWithReveal(withAppPageMotion(options, name === 'switchTab' || name === 'reLaunch' ? 'fade' : 'forward'), bound)
  })

  const originalBack = (uni as any)?.navigateBack
  if (typeof originalBack === 'function') {
    nativeNavigateBack = originalBack.bind(uni)
    ;(uni as any).navigateBack = (options?: any) => {
      // 全局返回兜底：扫码/分享/直达链接打开时页面栈可能只有 1 层，
      // 此时 navigateBack 不会报错也不会跳转，用户表现为“无法返回”。
      const pages = getCurrentPages()
      const fallback = () => uni.reLaunch({ url: '/pages/home/home' })
      if (pages.length <= 1) {
        fallback()
        return
      }
      const callerFail = options?.fail
      return navigateBackWithTransition(withAppPageMotion({
        ...(options || {}),
        fail: (error: any) => {
          if (callerFail) {
            callerFail(error)
            return
          }
          // 栈信息与实际返回能力不一致时，仍然给用户一个明确出口
          fallback()
        },
      }, 'back'), nativeNavigateBack)
    }
  }
}

let globalMotionInitialized = false

/**
 * 全局交互初始化（App.vue onLaunch / 页面 mounted 兜底调用，可重复调用）
 * - 全站点击坐标跟踪
 * - 全站导航圆形扩散转场
 * - 按钮触点涟漪
 * - 后续全局手势都收在这里，页面不再各写一套
 */
export function initGlobalMotion() {
  if (globalMotionInitialized) return
  globalMotionInitialized = true
  applyMotionTheme()
  // 导航转场不依赖 DOM，App 逻辑层同样必须挂载
  installNavigationTransition()
  if (typeof document === 'undefined') return
  initPointerTracking()
  // 部分 Android WebView / iOS WKWebView 仅在存在 touch 监听时才触发 :active 按压态
  document.addEventListener('touchstart', () => {}, { passive: true })
  initRipple()
  initSheetDrag()
  installViewDomRuntime(document)
  // 侧滑返回手势仅在 H5 启用；App 端交给系统返回手势，避免非被动 touchmove 拦截导致滚动卡死
  // #ifdef H5
  initEdgeSwipeBack()
  // #endif
}

/**
 * 下弹窗下拉关闭：通过 data-sheet-drag 事件委托实现，避免 Vue 自定义指令阻断小程序模板编译。
 * H5/App 的 WebView 均可用；小程序端不进入本运行时，页面仍保留遮罩点击关闭。
 */
function initSheetDrag() {
  let active: {
    el: HTMLElement
    mask: HTMLElement | null
    grip: HTMLElement
    startY: number
    dy: number
  } | null = null

  const onDown = (event: PointerEvent) => {
    if (reducedMotion()) return
    const target = event.target as Element | null
    if (!target?.closest) return
    if (target.closest('input, textarea, button, [class$="-modal-close"]')) return
    const el = target.closest('[data-sheet-drag]') as HTMLElement | null
    if (!el) return
    const grip = (el.querySelector('[class$="-modal-head"]') || el) as HTMLElement
    if (grip !== el && !grip.contains(target)) return
    active = {
      el,
      mask: el.closest('[class$="-modal-mask"]') as HTMLElement | null,
      grip,
      startY: event.clientY,
      dy: 0,
    }
    grip.style.touchAction = 'none'
    el.style.transition = 'none'
    try {
      grip.setPointerCapture?.(event.pointerId)
    } catch {
      /* 合成事件或部分 WebView 不支持 pointer capture，忽略 */
    }
  }

  const onMove = (event: PointerEvent) => {
    if (!active) return
    active.dy = Math.max(0, event.clientY - active.startY)
    active.el.style.transform = `translateY(${active.dy}px)`
    if (active.dy > 0) event.preventDefault()
  }

  const onUp = () => {
    if (!active) return
    const current = active
    active = null
    current.el.style.transition = `transform ${MOTION_DURATION.enter}ms ${MOTION_EASE.enter}`
    if (current.dy > 100) {
      current.el.style.transform = 'translateY(110%)'
      window.setTimeout(() => {
        current.mask?.click()
        current.el.style.transform = ''
        current.el.style.transition = ''
      }, MOTION_DURATION.leave)
      return
    }
    current.el.style.transform = 'translateY(0)'
    window.setTimeout(() => {
      current.el.style.transform = ''
      current.el.style.transition = ''
    }, MOTION_DURATION.enter)
  }

  document.addEventListener('pointerdown', onDown, { passive: true, capture: true })
  document.addEventListener('pointermove', onMove, { passive: false, capture: true })
  document.addEventListener('pointerup', onUp, { passive: true, capture: true })
  document.addEventListener('pointercancel', onUp, { passive: true, capture: true })
}

function initRipple() {
  document.addEventListener('pointerdown', (event: PointerEvent) => {
    if (reducedMotion()) return
    const target = (event.target as Element | null)?.closest?.(RIPPLE_SELECTOR) as HTMLElement | null
    if (!target) return
    if (target.matches(':disabled') || target.hasAttribute('disabled')) return
    if (target.classList.contains('is-disabled') || target.classList.contains('disabled')) return
    const rect = target.getBoundingClientRect()
    if (!rect.width || !rect.height) return
    const style = getComputedStyle(target)
    if (style.position === 'static') target.style.position = 'relative'
    if (style.overflow !== 'hidden') target.style.overflow = 'hidden'
    const size = Math.max(rect.width, rect.height) * 1.15
    const ripple = document.createElement('span')
    ripple.className = style.backgroundImage === 'none' ? 'zx-ripple zx-ripple--dark' : 'zx-ripple'
    ripple.style.width = `${size}px`
    ripple.style.height = `${size}px`
    ripple.style.left = `${event.clientX - rect.left - size / 2}px`
    ripple.style.top = `${event.clientY - rect.top - size / 2}px`
    target.appendChild(ripple)
    window.setTimeout(() => ripple.remove(), MOTION_DURATION.number)
  }, { passive: true })
}

const TAB_ROUTES = new Set([
  'pages/home/home',
  'pages/products/products',
  'pages/ai-chat/ai-chat',
  'pages/functions/functions',
  'pages/profile/profile',
])

function activePageBody(): HTMLElement | null {
  const pages = Array.from(document.querySelectorAll('uni-page')) as HTMLElement[]
  const active = pages.find(page => getComputedStyle(page).display !== 'none')
  return (active?.querySelector('uni-page-body') as HTMLElement | null) || (document.querySelector('uni-page-body') as HTMLElement | null)
}

const ENTRANCE_KEYFRAMES = new Set(['zxPageIn', 'zxCardIn', 'zxFadeUp'])

/** 转场结束后立即把当前页面的入场动画推进到终态，避免转场完再播放一遍造成跳闪 */
function finishPageEntranceAnimations() {
  const body = activePageBody()
  if (!body) return
  // 强制一次样式计算，确保刚解除 animation:none 后的动画已创建
  void body.offsetHeight
  const nodes: HTMLElement[] = [body]
  body.querySelectorAll<HTMLElement>(
    '[class*="-card"]:not([class*="uni-"]), ' +
    '[class*="-item"]:not([class*="uni-"]):not([data-zx-own-motion]), ' +
    '[class*="-section"]:not([class*="uni-"]), ' +
    '[class*="-summary"]:not([class*="uni-"]), ' +
    '[class*="-empty"]:not([class*="uni-"]), ' +
    '[class*="-tile"]:not([class*="uni-"]), ' +
    '[class*="-filter"]:not([class*="uni-"])',
  ).forEach(node => nodes.push(node))
  nodes.forEach(node => {
    node.getAnimations().forEach(animation => {
      const name = (animation as Animation & { animationName?: string }).animationName
      if (name && ENTRANCE_KEYFRAMES.has(name)) {
        try { animation.finish() } catch { /* 已完成或已取消 */ }
      }
    })
  })
}

/** 左缘侧滑返回：仅在 H5 且存在上一页、当前不是 Tab 页时启用；touchmove 只在手势期间挂载，避免阻塞滚动 */
function initEdgeSwipeBack() {
  let startX = 0
  let startY = 0
  let dx = 0
  let dragging = false
  let tracking = false
  let body: HTMLElement | null = null

  function removeGestureListeners() {
    document.removeEventListener('touchmove', onTouchMove)
    document.removeEventListener('touchend', finish)
    document.removeEventListener('touchcancel', finish)
  }

  function finish() {
    removeGestureListeners()
    if (!tracking) return
    tracking = false
    if (!body) return
    const pageBody = body
    const shouldBack = dragging && dx > 80
    dragging = false
    if (!shouldBack) {
      pageBody.style.transition = `transform ${MOTION_DURATION.base}ms ${MOTION_EASE.out}`
      pageBody.style.transform = 'translateX(0)'
      window.setTimeout(() => {
        pageBody.style.transition = ''
        pageBody.style.transform = ''
      }, MOTION_DURATION.base)
      return
    }
    pageBody.style.transition = `transform ${MOTION_DURATION.enter}ms ${MOTION_EASE.page}`
    pageBody.style.transform = 'translateX(100%)'
    window.setTimeout(() => {
      nativeNavigateBack()
      window.setTimeout(() => {
        pageBody.style.transition = ''
        pageBody.style.transform = ''
      }, MOTION_DURATION.leave)
    }, MOTION_DURATION.fast)
  }

  function onTouchMove(event: TouchEvent) {
    if (!tracking || !body) return
    const touch = event.touches?.[0]
    if (!touch) return
    dx = Math.max(0, touch.clientX - startX)
    const dy = Math.abs(touch.clientY - startY)
    if (!dragging) {
      // 严格判定横向手势，纵向滚动优先交给页面
      if (dx < 14 || dx < dy * 1.8) return
      dragging = true
      body.style.transition = 'none'
    }
    event.preventDefault()
    body.style.transform = `translateX(${dx}px)`
  }

  document.addEventListener('touchstart', (event: TouchEvent) => {
    if (reducedMotion()) return
    const touch = event.touches?.[0]
    if (!touch || touch.clientX > 24) return
    const pages = getCurrentPages()
    if (pages.length <= 1) return
    const route = String((pages[pages.length - 1] as any)?.route || '')
    if (TAB_ROUTES.has(route)) return
    startX = touch.clientX
    startY = touch.clientY
    dx = 0
    dragging = false
    tracking = true
    body = activePageBody()
    document.addEventListener('touchmove', onTouchMove, { passive: false })
    document.addEventListener('touchend', finish, { passive: true })
    document.addEventListener('touchcancel', finish, { passive: true })
  }, { passive: true })
}

/**
 * 功能图标/卡片触点扩散转场（兼容函数页旧调用）
 * 实际实现已收口到 navigateWithReveal；页面直接 uni.navigateTo 也会自动走同一转场。
 */
export function revealFromElement(path: string, event?: Event, originSelector?: string) {
  if (!path) return
  if (!H5_NAV_TRANSITION || typeof document === 'undefined') {
    nativeNavigateTo(withAppPageMotion({ url: path }, 'forward'))
    if (APP_NATIVE_ANIMATION) scheduleViewRuntime()
    return
  }
  const anyEvent = event as Event & { detail?: { x?: number; y?: number }; touches?: Array<{ clientX?: number; clientY?: number }> }
  let raw = (anyEvent?.currentTarget ?? anyEvent?.target) as Element | null
  if (!raw || typeof raw.getBoundingClientRect !== 'function') {
    const touch = anyEvent?.touches?.[0]
    const x = Number(anyEvent?.detail?.x ?? touch?.clientX)
    const y = Number(anyEvent?.detail?.y ?? touch?.clientY)
    if (Number.isFinite(x) && Number.isFinite(y)) raw = document.elementFromPoint(x, y)
  }
  const card = originSelector && raw?.closest ? raw.closest(originSelector) : raw
  const target = card as HTMLElement | null
  let origin: { x: number; y: number } | undefined
  if (target && typeof target.getBoundingClientRect === 'function') {
    const rect = target.getBoundingClientRect()
    origin = { x: rect.left + rect.width / 2, y: rect.top + rect.height / 2 }
  }
  navigateWithReveal({ url: path }, nativeNavigateTo, origin)
}
