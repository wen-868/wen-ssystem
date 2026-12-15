/**
 * 全局数字输入统一交互（H5 / App webview DOM）：
 * - 点击/聚焦：当前值归零为 0，直接输入即可覆盖，不再手动删除旧值
 * - 输入过程中：去掉多余前导零（如焦点后输入 20 产生 020 → 20）
 * - 排除手机号、条码、编号、验证码等标识类数字字段，避免误归零
 */

let initialized = false

const IDENTIFIER_PATTERN = /手机|电话|条码|编码|编号|单号|货号|卡号|账号|工号|序号|会员号|验证码|密码|\bid\b/i

/** 去掉数字串前导零，保留 0、0.x、小数与空值 */
export function normalizeNumberText(raw: string): string {
  let value = String(raw ?? '').replace(/[^\d.]/g, '')
  if (!value) return ''
  const parts = value.split('.')
  if (parts.length > 2) value = `${parts[0]}.${parts.slice(1).join('')}`
  value = value.replace(/^0+(?=\d)/, '')
  if (value.startsWith('.')) value = `0${value}`
  return value
}

function isEligibleNumberInput(el: EventTarget | null): el is HTMLInputElement {
  if (!(el instanceof HTMLInputElement)) return false
  if (el.type !== 'number') return false
  if (el.disabled || el.readOnly) return false
  const root = el.closest('uni-input')
  const placeholder = (root?.querySelector('.uni-input-placeholder')?.textContent || el.placeholder || '').trim()
  const context = `${placeholder} ${root?.className || ''}`
  if (IDENTIFIER_PATTERN.test(context)) return false
  return true
}

function syncInputValue(el: HTMLInputElement, next: string) {
  if (el.value === next) return
  el.value = next
  // 通知 uni-input / Vue 双向绑定与 @input 处理器同步拿到新值
  el.dispatchEvent(new Event('input', { bubbles: true }))
}

function selectAllSafely(el: HTMLInputElement) {
  try {
    el.select()
  } catch {
    try { el.setSelectionRange(0, el.value.length) } catch { /* number 输入不支持选区时忽略 */ }
  }
}

function onNumberFocus(event: FocusEvent) {
  const el = event.target
  if (!isEligibleNumberInput(el)) return
  if (el.value !== '0') syncInputValue(el, '0')
  // 归零后立即全选，用户直接输入即替换 0；不能用 setTimeout，否则快速输入会被延迟选中覆盖
  selectAllSafely(el)
}

function onNumberClick(event: Event) {
  const el = event.target
  if (!isEligibleNumberInput(el)) return
  // 鼠标点击会在 focus 之后重新定位光标，点击完成时若仍是归零态则再次全选
  if (el.value === '0') selectAllSafely(el)
}

function onNumberInput(event: Event) {
  const el = event.target
  if (!isEligibleNumberInput(el)) return
  const raw = el.value
  const normalized = normalizeNumberText(raw)
  if (normalized !== raw) {
    // capture 阶段先修正 DOM 值，随后目标组件读取到的就是归一化后的值
    el.value = normalized
  }
}

export function initGlobalNumberInput(): void {
  if (initialized || typeof document === 'undefined') return
  initialized = true
  document.addEventListener('focusin', onNumberFocus, true)
  document.addEventListener('click', onNumberClick, true)
  document.addEventListener('input', onNumberInput, true)
}
