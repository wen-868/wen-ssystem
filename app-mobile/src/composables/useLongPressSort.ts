import { computed, onMounted, onUnmounted, ref } from 'vue'
import {
  cardOrder as readCardOrder,
  loadCardLayout,
  saveCardLayout,
  type CardLayoutPage,
  type CardLayoutState,
} from '@/utils/card-layout'

const LONG_PRESS_MS = 420
const DEFAULT_ROW_HEIGHT = 76

/**
 * 主页面卡片长按拖动排序。
 *
 * 不增加任何设置入口：长按卡片约 420ms 后直接拖动，松手自动保存到本机。
 * 触屏与 H5 鼠标均可用；拖动期间的 click 会被吞掉，避免误触卡片跳转。
 */
export function useLongPressSort(page: CardLayoutPage) {
  const layout = ref<CardLayoutState>(loadCardLayout())
  const draggingKey = ref('')
  const isSorting = computed(() => !!draggingKey.value)

  let pressTimer: ReturnType<typeof setTimeout> | null = null
  let pressKey = ''
  let pressStartY = 0
  let snapshot: CardLayoutState[CardLayoutPage] = []
  let active = false
  let suppressClick = false

  function clearPressTimer() {
    if (pressTimer) {
      clearTimeout(pressTimer)
      pressTimer = null
    }
  }

  function cardOrder(key: string): number {
    return readCardOrder(layout.value, page, key)
  }

  function isDragging(key: string): boolean {
    return draggingKey.value === key
  }

  function targetIndexFor(clientY: number): number {
    // H5 用实际卡片中线判断落点，避免卡片高度差异大时排序跳得太远
    if (typeof document !== 'undefined') {
      const keys = new Set(layout.value[page].map((item) => item.key))
      const cards = Array.from(document.querySelectorAll('[data-card-key]'))
        .filter((el) => keys.has((el as HTMLElement).dataset.cardKey || ''))
        .map((el) => ({ el: el as HTMLElement, rect: el.getBoundingClientRect() }))
        .filter(({ rect }) => rect.height > 0)
        .sort((a, b) => a.rect.top - b.rect.top)
      if (cards.length > 0) {
        const index = cards.findIndex(({ rect }) => clientY < rect.top + rect.height / 2)
        return index < 0 ? cards.length - 1 : index
      }
    }
    const startIndex = snapshot.findIndex((item) => item.key === pressKey)
    if (startIndex < 0) return -1
    const step = Math.round((clientY - pressStartY) / DEFAULT_ROW_HEIGHT)
    return Math.max(0, Math.min(snapshot.length - 1, startIndex + step))
  }

  function applyDrag(clientY: number) {
    if (!active || !pressKey) return
    const target = targetIndexFor(clientY)
    if (target < 0) return
    const current = layout.value[page].findIndex((item) => item.key === pressKey)
    if (target === current) return
    const next = layout.value[page].map((item) => ({ ...item }))
    const from = next.findIndex((item) => item.key === pressKey)
    if (from < 0) return
    const [item] = next.splice(from, 1)
    next.splice(target, 0, item)
    layout.value = { ...layout.value, [page]: next }
  }

  function onDocumentTouchMove(e: TouchEvent) {
    if (!active) return
    if (e.cancelable) e.preventDefault()
    const y = Number(e.touches?.[0]?.clientY ?? 0)
    if (y) applyDrag(y)
  }

  function onDocumentTouchEnd() {
    finishDrag()
  }

  function onDocumentMouseMove(e: MouseEvent) {
    if (!active) {
      if (Math.abs(e.clientY - pressStartY) > 10) cancelPress()
      return
    }
    e.preventDefault()
    applyDrag(Number(e.clientY))
  }

  function onDocumentMouseUp() {
    finishDrag()
  }

  function suppressClickOnce(e: Event) {
    if (!suppressClick) return
    e.preventDefault()
    e.stopPropagation()
  }

  function addDocumentDragListeners() {
    if (typeof document === 'undefined') return
    document.addEventListener('touchmove', onDocumentTouchMove, { passive: false })
    document.addEventListener('touchend', onDocumentTouchEnd, { passive: false })
    document.addEventListener('touchcancel', onDocumentTouchEnd, { passive: false })
    document.addEventListener('click', suppressClickOnce, true)
  }

  function removeDocumentDragListeners() {
    if (typeof document === 'undefined') return
    document.removeEventListener('touchmove', onDocumentTouchMove)
    document.removeEventListener('touchend', onDocumentTouchEnd)
    document.removeEventListener('touchcancel', onDocumentTouchEnd)
    document.removeEventListener('click', suppressClickOnce, true)
  }

  function activate() {
    if (!pressKey) return
    active = true
    draggingKey.value = pressKey
    suppressClick = true
    snapshot = layout.value[page].map((item) => ({ ...item }))
    addDocumentDragListeners()
    try {
      uni.vibrateShort?.({ type: 'light' })
    } catch {
      // 不支持振动时忽略
    }
  }

  function cancelPress() {
    clearPressTimer()
    pressKey = ''
    pressStartY = 0
  }

  function finishDrag() {
    clearPressTimer()
    if (typeof document !== 'undefined') {
      document.removeEventListener('mousemove', onDocumentMouseMove)
      document.removeEventListener('mouseup', onDocumentMouseUp)
    }
    if (active) {
      saveCardLayout(layout.value)
      draggingKey.value = ''
      active = false
      removeDocumentDragListeners()
      // touchend 后浏览器可能补发 click，短暂吞掉避免误触卡片跳转
      setTimeout(() => { suppressClick = false }, 320)
    }
    pressKey = ''
    pressStartY = 0
    snapshot = []
  }

  function onCardTouchStart(key: string, e: any) {
    if (draggingKey.value) return
    pressKey = key
    pressStartY = Number(e?.touches?.[0]?.clientY ?? 0)
    clearPressTimer()
    pressTimer = setTimeout(activate, LONG_PRESS_MS)
  }

  function onCardTouchMove(e: any) {
    if (!active) {
      const y = Number(e?.touches?.[0]?.clientY ?? 0)
      if (Math.abs(y - pressStartY) > 10) cancelPress()
      return
    }
    const y = Number(e?.touches?.[0]?.clientY ?? 0)
    if (y) applyDrag(y)
  }

  function onCardTouchEnd() {
    finishDrag()
  }

  function onCardMouseDown(key: string, e: MouseEvent) {
    if (draggingKey.value || e.button !== 0) return
    pressKey = key
    pressStartY = Number(e.clientY)
    clearPressTimer()
    pressTimer = setTimeout(activate, LONG_PRESS_MS)
    if (typeof document !== 'undefined') {
      document.addEventListener('mousemove', onDocumentMouseMove)
      document.addEventListener('mouseup', onDocumentMouseUp)
    }
  }

  function onPageTouchMove(e: any) {
    // 非 H5 端没有 document 级监听，由页面容器兜底阻止拖动时滚动
    if (!active) {
      // 手指一旦开始上下滑动，立即取消长按计时，避免误触发拖拽排序锁死滚动
      const y = Number(e?.touches?.[0]?.clientY ?? 0)
      if (pressKey && y && Math.abs(y - pressStartY) > 10) cancelPress()
      return
    }
    if (e?.cancelable) e.preventDefault?.()
    const y = Number(e?.touches?.[0]?.clientY ?? 0)
    if (y) applyDrag(y)
  }

  function onGlobalMouseDown(e: MouseEvent) {
    if (draggingKey.value || e.button !== 0) return
    const target = e.target as HTMLElement | null
    const card = target?.closest?.('[data-card-key]') as HTMLElement | null
    const key = card?.getAttribute('data-card-key') || ''
    if (!key || !layout.value[page].some((item) => item.key === key)) return
    onCardMouseDown(key, e)
  }

  onMounted(() => {
    // uni-app H5 的 view 不保证绑定 mousedown，直接监听 document 兜底桌面拖拽
    if (typeof document !== 'undefined') document.addEventListener('mousedown', onGlobalMouseDown)
  })

  onUnmounted(() => {
    clearPressTimer()
    removeDocumentDragListeners()
    if (typeof document !== 'undefined') {
      document.removeEventListener('mousedown', onGlobalMouseDown)
      document.removeEventListener('mousemove', onDocumentMouseMove)
      document.removeEventListener('mouseup', onDocumentMouseUp)
    }
  })

  return {
    layout,
    draggingKey,
    isSorting,
    cardOrder,
    isDragging,
    onCardTouchStart,
    onCardTouchMove,
    onCardTouchEnd,
    onCardMouseDown,
    onPageTouchMove,
  }
}
