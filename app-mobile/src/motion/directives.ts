import type { Directive } from 'vue'
import { MOTION_DURATION, MOTION_EASE } from './tokens'

type Cleanup = () => void
const cleanups = new WeakMap<HTMLElement, Cleanup>()

function domReady(): boolean {
  return typeof document !== 'undefined'
}

function keep(el: HTMLElement, cleanup: Cleanup) {
  cleanups.get(el)?.()
  cleanups.set(el, cleanup)
}

function release(el: HTMLElement) {
  cleanups.get(el)?.()
  cleanups.delete(el)
}

function capture(el: HTMLElement, pointerId: number) {
  try {
    el.setPointerCapture?.(pointerId)
  } catch {
    /* 合成事件/部分 webview 不支持 pointer capture，忽略 */
  }
}

export interface ParallaxOptions {
  strength?: number
}

/** v-parallax：容器内 [data-parallax-depth] 图层按指针位置分层位移 */
export const vParallax: Directive<HTMLElement, ParallaxOptions> = {
  mounted(el, binding) {
    if (!domReady()) return
    const strength = Number(binding.value?.strength ?? 18)
    const layers = Array.from(el.querySelectorAll<HTMLElement>('[data-parallax-depth]'))
    if (!layers.length) return
    let raf = 0
    let px = 0
    let py = 0
    const apply = () => {
      raf = 0
      layers.forEach((layer) => {
        const depth = Number(layer.dataset.parallaxDepth || 1)
        layer.style.transform = `translate3d(${px * depth * strength}px, ${py * depth * strength}px, 0)`
      })
    }
    const onMove = (event: PointerEvent) => {
      if (event.pointerType === 'touch') return
      const rect = el.getBoundingClientRect()
      px = (event.clientX - rect.left - rect.width / 2) / Math.max(1, rect.width)
      py = (event.clientY - rect.top - rect.height / 2) / Math.max(1, rect.height)
      if (!raf) raf = requestAnimationFrame(apply)
    }
    const reset = () => {
      layers.forEach((layer) => {
        layer.style.transition = `transform ${MOTION_DURATION.base}ms ${MOTION_EASE.out}`
        layer.style.transform = ''
      })
      window.setTimeout(() => layers.forEach((layer) => { layer.style.transition = '' }), MOTION_DURATION.base)
    }
    el.addEventListener('pointermove', onMove)
    el.addEventListener('pointerleave', reset)
    keep(el, () => {
      if (raf) cancelAnimationFrame(raf)
      el.removeEventListener('pointermove', onMove)
      el.removeEventListener('pointerleave', reset)
    })
  },
  unmounted: release,
}

export interface MagnetOptions {
  selector?: string
  range?: number
}

/** v-magnet：拖动元素靠近目标时磁吸贴合，远离时回位 */
export const vMagnet: Directive<HTMLElement, MagnetOptions> = {
  mounted(el, binding) {
    if (!domReady()) return
    const container = el.parentElement
    if (!container) return
    const selector = binding.value?.selector || '[data-magnet-slot]'
    const range = Number(binding.value?.range ?? 80)
    let dragging = false
    let startX = 0
    let startY = 0
    let target: HTMLElement | null = null
    const targets = () => Array.from(container.querySelectorAll<HTMLElement>(selector))
    const centerDelta = (item: HTMLElement) => {
      const itemRect = item.getBoundingClientRect()
      const startRect = el.getBoundingClientRect()
      return {
        x: itemRect.left + itemRect.width / 2 - (startRect.left + startRect.width / 2),
        y: itemRect.top + itemRect.height / 2 - (startRect.top + startRect.height / 2),
      }
    }
    const onDown = (event: PointerEvent) => {
      if (event.pointerType === 'mouse' && event.button !== 0) return
      dragging = true
      target = null
      startX = event.clientX
      startY = event.clientY
      el.style.transition = 'none'
      el.style.zIndex = '10'
      capture(el, event.pointerId)
    }
    const onMove = (event: PointerEvent) => {
      if (!dragging) return
      const dx = event.clientX - startX
      const dy = event.clientY - startY
      el.style.transform = `translate3d(${dx}px, ${dy}px, 0)`
      target = null
      let best = range
      targets().forEach((item) => {
        const delta = centerDelta(item)
        const distance = Math.hypot(delta.x - dx, delta.y - dy)
        if (distance < best) {
          best = distance
          target = item
        }
      })
      targets().forEach((item) => item.classList.toggle('zx-magnet-hot', item === target))
    }
    const onUp = () => {
      if (!dragging) return
      dragging = false
      targets().forEach((item) => item.classList.remove('zx-magnet-hot'))
      el.style.transition = `transform ${MOTION_DURATION.base}ms ${MOTION_EASE.spring}`
      if (target) {
        const delta = centerDelta(target)
        el.style.transform = `translate3d(${delta.x}px, ${delta.y}px, 0)`
      } else {
        el.style.transform = 'translate3d(0,0,0)'
      }
      window.setTimeout(() => {
        el.style.transition = ''
        el.style.zIndex = ''
      }, MOTION_DURATION.base)
    }
    el.addEventListener('pointerdown', onDown)
    el.addEventListener('pointermove', onMove)
    el.addEventListener('pointerup', onUp)
    el.addEventListener('pointercancel', onUp)
    keep(el, () => {
      el.removeEventListener('pointerdown', onDown)
      el.removeEventListener('pointermove', onMove)
      el.removeEventListener('pointerup', onUp)
      el.removeEventListener('pointercancel', onUp)
    })
  },
  unmounted: release,
}

/** v-liquid：拖动时按速度拉伸/倾斜，松手弹簧回位 */
export const vLiquid: Directive<HTMLElement> = {
  mounted(el) {
    if (!domReady()) return
    let pressed = false
    let startX = 0
    let lastX = 0
    let lastAt = 0
    let velocity = 0
    const onDown = (event: PointerEvent) => {
      if (event.pointerType === 'mouse' && event.button !== 0) return
      pressed = true
      startX = event.clientX
      lastX = event.clientX
      lastAt = performance.now()
      velocity = 0
      el.style.transition = 'none'
      capture(el, event.pointerId)
    }
    const onMove = (event: PointerEvent) => {
      if (!pressed) return
      const now = performance.now()
      velocity = (event.clientX - lastX) / Math.max(1, now - lastAt)
      lastX = event.clientX
      lastAt = now
      const dx = event.clientX - startX
      const stretch = Math.max(-0.35, Math.min(0.35, velocity * 0.5))
      el.style.transform = `translate3d(${dx}px,0,0) scaleX(${1 + Math.abs(stretch)}) scaleY(${1 - Math.abs(stretch) * 0.35}) skewX(${-stretch * 22}deg)`
    }
    const onUp = () => {
      if (!pressed) return
      pressed = false
      el.style.transition = `transform ${MOTION_DURATION.enter}ms ${MOTION_EASE.spring}`
      el.style.transform = ''
      window.setTimeout(() => { el.style.transition = '' }, MOTION_DURATION.enter)
    }
    el.addEventListener('pointerdown', onDown)
    el.addEventListener('pointermove', onMove)
    el.addEventListener('pointerup', onUp)
    el.addEventListener('pointercancel', onUp)
    keep(el, () => {
      el.removeEventListener('pointerdown', onDown)
      el.removeEventListener('pointermove', onMove)
      el.removeEventListener('pointerup', onUp)
      el.removeEventListener('pointercancel', onUp)
    })
  },
  unmounted: release,
}

export interface ScrollFocusOptions {
  item?: string
}

/** v-scroll-focus：横向滚动/拖动时，离中心越近的子项越大 */
export const vScrollFocus: Directive<HTMLElement, ScrollFocusOptions> = {
  mounted(el, binding) {
    if (!domReady()) return
    const selector = binding.value?.item || ':scope > *'
    let raf = 0
    const update = () => {
      raf = 0
      const items = Array.from(el.querySelectorAll<HTMLElement>(selector))
      if (items.length < 2) return
      const host = el.getBoundingClientRect()
      const center = host.left + host.width / 2
      items.forEach((item) => {
        const rect = item.getBoundingClientRect()
        const distance = Math.abs(rect.left + rect.width / 2 - center)
        const weight = Math.max(0, 1 - distance / Math.max(1, host.width * 0.5))
        item.style.transform = `scale(${(0.82 + weight * 0.26).toFixed(3)})`
        item.style.opacity = String((0.6 + weight * 0.4).toFixed(3))
      })
    }
    const onScroll = () => {
      if (!raf) raf = requestAnimationFrame(update)
    }
    el.addEventListener('scroll', onScroll, true)
    const inner = el.querySelector('.uni-scroll-view')
    inner?.addEventListener('scroll', onScroll, { passive: true })
    update()
    keep(el, () => {
      if (raf) cancelAnimationFrame(raf)
      el.removeEventListener('scroll', onScroll, true)
      inner?.removeEventListener('scroll', onScroll)
    })
  },
  unmounted: release,
}

export interface ImageExpandOptions {
  src?: string
}

function closeImagePreview(overlay: HTMLElement, done?: () => void) {
  overlay.style.transition = `opacity ${MOTION_DURATION.fast}ms ${MOTION_EASE.out}`
  overlay.style.opacity = '0'
  window.setTimeout(() => {
    overlay.remove()
    done?.()
  }, MOTION_DURATION.fast)
}

/** v-image-expand：点击图片从原位铺满全屏，再点收回 */
export const vImageExpand: Directive<HTMLElement, ImageExpandOptions> = {
  mounted(el, binding) {
    if (!domReady()) return
    const onClick = (event: Event) => {
      event.stopPropagation()
      const image = el.querySelector('img') as HTMLImageElement | null
      const src = binding.value?.src || image?.getAttribute('src') || ''
      if (!src) return
      const rect = el.getBoundingClientRect()
      const x = rect.left + rect.width / 2
      const y = rect.top + rect.height / 2
      const radius = Math.hypot(Math.max(x, window.innerWidth - x), Math.max(y, window.innerHeight - y)) + 8
      const overlay = document.createElement('div')
      overlay.className = 'zx-image-expand'
      const preview = document.createElement('img')
      preview.src = src
      overlay.appendChild(preview)
      overlay.style.clipPath = `circle(0px at ${x}px ${y}px)`
      overlay.addEventListener('click', () => closeImagePreview(overlay))
      document.body.appendChild(overlay)
      if (typeof overlay.animate === 'function') {
        overlay.animate(
          [
            { clipPath: `circle(0px at ${x}px ${y}px)` },
            { clipPath: `circle(${radius}px at ${x}px ${y}px)` },
          ],
          { duration: MOTION_DURATION.enter, easing: MOTION_EASE.enter, fill: 'both' },
        )
      } else {
        overlay.style.clipPath = `circle(${radius}px at ${x}px ${y}px)`
      }
    }
    el.addEventListener('click', onClick)
    keep(el, () => el.removeEventListener('click', onClick))
  },
  unmounted: release,
}

export interface SheetDragOptions {
  handle?: string
}

/** v-sheet-drag：下弹窗按住头部下拉，超过阈值触发原遮罩关闭 */
export const vSheetDrag: Directive<HTMLElement, SheetDragOptions> = {
  mounted(el, binding) {
    if (!domReady()) return
    const mask = el.closest('[class$="-modal-mask"]') as HTMLElement | null
    const handle = (binding.value?.handle
      ? el.querySelector(binding.value.handle)
      : el.querySelector('[class$="-modal-head"]')) as HTMLElement | null
    const grip = handle || el
    let dragging = false
    let startY = 0
    let dy = 0
    const onDown = (event: PointerEvent) => {
      const target = event.target as Element | null
      if (target?.closest('input, textarea, button, [class$="-modal-close"]')) return
      dragging = true
      startY = event.clientY
      dy = 0
      grip.style.touchAction = 'none'
      el.style.transition = 'none'
      capture(grip, event.pointerId)
    }
    const onMove = (event: PointerEvent) => {
      if (!dragging) return
      dy = Math.max(0, event.clientY - startY)
      el.style.transform = `translateY(${dy}px)`
      if (dy > 0) event.preventDefault()
    }
    const onUp = () => {
      if (!dragging) return
      dragging = false
      el.style.transition = `transform ${MOTION_DURATION.enter}ms ${MOTION_EASE.enter}`
      if (dy > 100) {
        el.style.transform = 'translateY(110%)'
        window.setTimeout(() => {
          mask?.click()
          el.style.transform = ''
          el.style.transition = ''
        }, MOTION_DURATION.leave)
      } else {
        el.style.transform = 'translateY(0)'
        window.setTimeout(() => {
          el.style.transform = ''
          el.style.transition = ''
        }, MOTION_DURATION.enter)
      }
    }
    grip.addEventListener('pointerdown', onDown)
    grip.addEventListener('pointermove', onMove, { passive: false })
    grip.addEventListener('pointerup', onUp)
    grip.addEventListener('pointercancel', onUp)
    keep(el, () => {
      grip.removeEventListener('pointerdown', onDown)
      grip.removeEventListener('pointermove', onMove)
      grip.removeEventListener('pointerup', onUp)
      grip.removeEventListener('pointercancel', onUp)
    })
  },
  unmounted: release,
}

export const motionDirectives = {
  parallax: vParallax,
  magnet: vMagnet,
  liquid: vLiquid,
  'scroll-focus': vScrollFocus,
  'image-expand': vImageExpand,
  'sheet-drag': vSheetDrag,
}
