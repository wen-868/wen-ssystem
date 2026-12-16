/**
 * 可复用键盘顶起 composable（MS-MOB-NATIVE-THEME-CENTER-01）
 *
 * - H5：start() 启动 visualViewport 监听，rAF 以 lerp 0.22 缓动并 2px 量化；
 * - App/MP/非 DOM：start() 返回 false（失败关闭），不注册监听、不抛错；
 * - 调用方把「标题/副标题/输入框/按钮」包在同一个位移组元素上，
 *   通过 groupRef / attach(el) 交给本能力统一 shift，保证组内整体移动。
 * 参数唯一来源 @/theme/tokens:THEME_KEYBOARD_LIFT。
 */
import { onBeforeUnmount, onMounted, ref, type Ref } from 'vue'
import {
  createKeyboardLift,
  type KeyboardLiftController,
  type KeyboardLiftParams,
} from '@/theme/keyboard-lift'

export interface UseKeyboardLiftOptions {
  /** 同一位移组元素（组内标题/副标题/输入框/按钮整体移动） */
  groupRef?: Ref<HTMLElement | null>
  params?: Partial<KeyboardLiftParams>
  autoStart?: boolean
}

export function useKeyboardLift(options: UseKeyboardLiftOptions = {}) {
  const controller: KeyboardLiftController = createKeyboardLift({ params: options.params })
  const shift = ref(0)
  const target = ref(0)
  const active = ref(false)
  const supported = ref(false)

  const sync = () => {
    shift.value = controller.getShift()
    target.value = controller.getTarget()
    active.value = controller.isOpen()
  }

  const attach = (el: HTMLElement | null) => controller.attach(el)
  /** 视口高度差（px）变化时调用；返回迟滞后的目标位移 */
  const update = (delta: number) => {
    const decision = controller.update(delta)
    sync()
    shift.value = controller.stepFrame()
    sync()
    return decision
  }
  const start = () => {
    const el = options.groupRef?.value ?? null
    if (el) controller.attach(el)
    const ok = controller.start()
    supported.value = ok
    return ok
  }
  const stop = () => {
    controller.stop()
    sync()
  }

  onMounted(() => {
    supported.value = controller.isSupported()
    if (options.autoStart !== false) start()
  })
  onBeforeUnmount(stop)

  return {
    controller,
    params: controller.params,
    shift,
    target,
    active,
    supported,
    attach,
    start,
    stop,
    update,
  }
}
