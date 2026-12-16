/**
 * 原生底座 · 键盘顶起（MS-MOB-NATIVE-THEME-CENTER-01）
 *
 * 参数唯一来源：`@/theme/tokens` 的 THEME_KEYBOARD_LIFT
 *  - 位移随视口高度差连续映射，clamp 0~92px，按 2px 量化；
 *  - lerp 系数 0.22；
 *  - 进入阈值 40px / 退出阈值 20px 迟滞；
 *  - 缓动期间禁用 CSS transition；标题、副标题、输入框、按钮作为同一位移组整体移动；
 *  - 仅 H5（有 visualViewport）启用；App/MP/无 DOM 失败关闭，不注册监听、不抛错；
 *  - 不调用 preventDefault，不抢占页面滚动、不阻断输入。
 */
import { THEME_KEYBOARD_LIFT } from './tokens'

export interface KeyboardLiftParams {
  clampMin: number
  clampMax: number
  quantize: number
  lerp: number
  enterThreshold: number
  exitThreshold: number
}

export const DEFAULT_KEYBOARD_LIFT_PARAMS: KeyboardLiftParams = {
  clampMin: THEME_KEYBOARD_LIFT.clampMin,
  clampMax: THEME_KEYBOARD_LIFT.clampMax,
  quantize: THEME_KEYBOARD_LIFT.quantize,
  lerp: THEME_KEYBOARD_LIFT.lerp,
  enterThreshold: THEME_KEYBOARD_LIFT.enterThreshold,
  exitThreshold: THEME_KEYBOARD_LIFT.exitThreshold,
}

/** clamp 到 0~92px */
export function clampKeyboardShift(value: number, params: KeyboardLiftParams = DEFAULT_KEYBOARD_LIFT_PARAMS): number {
  if (!Number.isFinite(value)) return params.clampMin
  return Math.min(params.clampMax, Math.max(params.clampMin, value))
}

/** clamp 后按 2px 量化（向下/取整到最近的 quantization 网格） */
export function quantizeKeyboardShift(value: number, params: KeyboardLiftParams = DEFAULT_KEYBOARD_LIFT_PARAMS): number {
  const clamped = clampKeyboardShift(value, params)
  const step = params.quantize > 0 ? params.quantize : 1
  const quantized = Math.round(clamped / step) * step
  return clampKeyboardShift(quantized, params)
}

export interface KeyboardLiftDecision {
  open: boolean
  target: number
}

/**
 * 迟滞判定（进入 40px / 退出 20px），并返回量化后的目标位移。
 * 未打开时 delta >= enterThreshold 才进入；已打开时 delta > exitThreshold 保持打开。
 */
export function resolveKeyboardLift(
  delta: number,
  wasOpen: boolean,
  params: KeyboardLiftParams = DEFAULT_KEYBOARD_LIFT_PARAMS,
): KeyboardLiftDecision {
  const safeDelta = Number.isFinite(delta) ? Math.max(0, delta) : 0
  const open = wasOpen ? safeDelta > params.exitThreshold : safeDelta >= params.enterThreshold
  return { open, target: open ? quantizeKeyboardShift(safeDelta, params) : 0 }
}

/**
 * rAF 单步：内部位移以 lerp 0.22 逼近目标（保留浮点以便连续收敛），
 * 输出按 2px 量化的渲染位移。
 */
export function stepKeyboardLift(
  current: number,
  target: number,
  params: KeyboardLiftParams = DEFAULT_KEYBOARD_LIFT_PARAMS,
): { current: number; shift: number } {
  const clampedTarget = clampKeyboardShift(target, params)
  const next = current + (clampedTarget - current) * params.lerp
  // 接近目标时直接吸附，避免 2px 量化导致永远差一档
  const snapped = Math.abs(clampedTarget - next) < params.quantize
    ? quantizeKeyboardShift(clampedTarget, params)
    : next
  return { current: snapped, shift: quantizeKeyboardShift(snapped, params) }
}

/** 把位移应用到同一位移组：组内标题/副标题/输入框/按钮随之整体移动 */
export function applyKeyboardShift(el: HTMLElement | null | undefined, shift: number): void {
  if (!el || !el.style) return
  // 缓动期间禁用 CSS transition，消除追赶移动目标造成的抖动
  el.style.transition = 'none'
  el.style.willChange = 'transform'
  el.style.transform = shift > 0 ? `translateY(-${shift}px)` : ''
}

export interface KeyboardLiftController {
  readonly params: KeyboardLiftParams
  /** 当前环境是否支持（仅 H5 + visualViewport） */
  isSupported(): boolean
  getShift(): number
  getTarget(): number
  isOpen(): boolean
  start(): boolean
  stop(): void
  attach(el: HTMLElement | null): void
  /** 以视口高度差（px）驱动一次目标更新（供视口监听与测试/验证装置调用） */
  update(delta: number): KeyboardLiftDecision
  /** 手动跑一帧缓动并应用（正常由 rAF 循环驱动） */
  stepFrame(): number
}

/**
 * 创建键盘顶起控制器。
 * start() 仅在 H5 + visualViewport 可用时返回 true；其他环境返回 false（失败关闭）。
 */
export function createKeyboardLift(options: {
  params?: Partial<KeyboardLiftParams>
  element?: HTMLElement | null
} = {}): KeyboardLiftController {
  const params: KeyboardLiftParams = { ...DEFAULT_KEYBOARD_LIFT_PARAMS, ...(options.params || {}) }
  let el: HTMLElement | null = options.element ?? null
  let open = false
  let target = 0
  let current = 0
  let shift = 0
  let rafId: number | null = null
  let baselineHeight = 0
  let started = false
  let resizeHandler: (() => void) | null = null
  let viewport: VisualViewport | null = null

  const supported = (): boolean =>
    typeof window !== 'undefined' &&
    typeof document !== 'undefined' &&
    typeof requestAnimationFrame === 'function' &&
    !!window.visualViewport

  const paint = () => {
    applyKeyboardShift(el, shift)
  }

  const applyDelta = (delta: number): KeyboardLiftDecision => {
    const decision = resolveKeyboardLift(delta, open, params)
    open = decision.open
    target = decision.target
    return decision
  }

  const loop = () => {
    if (!started) return
    const r = stepKeyboardLift(current, target, params)
    current = r.current
    shift = r.shift
    paint()
    if (target === 0 && shift === 0) {
      // 完全收起后停止空转，但保持视口监听
      rafId = null
      return
    }
    rafId = requestAnimationFrame(loop)
  }

  const ensureLoop = () => {
    if (rafId === null && started && typeof requestAnimationFrame === 'function') {
      rafId = requestAnimationFrame(loop)
    }
  }

  const onResize = () => {
    if (!viewport) return
    const currentHeight = viewport.height + (viewport.offsetTop || 0)
    const delta = Math.max(0, baselineHeight - currentHeight)
    const prevTarget = target
    applyDelta(delta)
    if (target !== prevTarget || shift !== 0) ensureLoop()
  }

  return {
    params,
    isSupported: supported,
    getShift: () => shift,
    getTarget: () => target,
    isOpen: () => open,
    attach(nextEl) {
      if (el && el !== nextEl && typeof el.style !== 'undefined') {
        el.style.transition = ''
        el.style.transform = ''
      }
      el = nextEl
      paint()
    },
    start() {
      if (!supported()) return false
      if (started) return true
      viewport = window.visualViewport
      if (!viewport) return false
      started = true
      baselineHeight = viewport.height + (viewport.offsetTop || 0)
      open = false
      target = 0
      current = 0
      shift = 0
      resizeHandler = onResize
      viewport.addEventListener('resize', resizeHandler)
      return true
    },
    stop() {
      started = false
      if (rafId !== null && typeof cancelAnimationFrame === 'function') {
        cancelAnimationFrame(rafId)
      }
      rafId = null
      if (viewport && resizeHandler) {
        try { viewport.removeEventListener('resize', resizeHandler) } catch { /* 忽略 */ }
      }
      resizeHandler = null
      viewport = null
      shift = 0
      target = 0
      open = false
      current = 0
      if (el && el.style) {
        el.style.transform = ''
        el.style.transition = ''
      }
    },
    update(delta: number) {
      const decision = applyDelta(delta)
      ensureLoop()
      return decision
    },
    stepFrame() {
      const r = stepKeyboardLift(current, target, params)
      current = r.current
      shift = r.shift
      paint()
      return shift
    },
  }
}
