/**
 * 视图层 DOM 运行时（H5 直接调用；App 端通过 plus.webview.evalJS 注入视图 WebView）。
 * 函数体保持自包含（不引用模块外部变量），以便安全 stringify 后注入真机视图层。
 */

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

/** 安装全局数字输入交互（聚焦归零 + 前导零归一）与点击反馈 */
export function installViewDomRuntime(doc: Document): void {
  if (!doc || (doc as any).__zxViewDomRuntimeInstalled) return
  ;(doc as any).__zxViewDomRuntimeInstalled = true

  const IDENTIFIER_PATTERN = /手机|电话|条码|编码|编号|单号|货号|卡号|账号|工号|序号|会员号|验证码|密码|\bid\b/i
  const normalize = (raw: any): string => {
    let value = String(raw == null ? '' : raw).replace(/[^\d.]/g, '')
    if (!value) return ''
    const parts = value.split('.')
    if (parts.length > 2) value = parts[0] + '.' + parts.slice(1).join('')
    value = value.replace(/^0+(?=\d)/, '')
    if (value.indexOf('.') === 0) value = '0' + value
    return value
  }
  const isEligible = (el: any): boolean => {
    if (!el || el.tagName !== 'INPUT') return false
    if (el.type !== 'number') return false
    if (el.disabled || el.readOnly) return false
    const root = el.closest ? el.closest('uni-input') : null
    let placeholder = ''
    if (root) {
      const ph = root.querySelector('.uni-input-placeholder')
      placeholder = ph && ph.textContent ? ph.textContent : ''
    }
    if (!placeholder) placeholder = el.placeholder || ''
    const context = placeholder + ' ' + (root && root.className ? root.className : '')
    return !IDENTIFIER_PATTERN.test(context)
  }
  const selectAll = (el: any): void => {
    try {
      el.select()
    } catch (e) {
      try { el.setSelectionRange(0, el.value.length) } catch (e2) { /* ignore */ }
    }
  }
  const syncValue = (el: any, next: string): void => {
    if (el.value === next) return
    el.value = next
    try {
      el.dispatchEvent(new Event('input', { bubbles: true }))
    } catch (e) { /* ignore */ }
  }

  doc.addEventListener('focusin', (event: any) => {
    const el = event.target
    if (!isEligible(el)) return
    if (el.value !== '0') syncValue(el, '0')
    selectAll(el)
  }, true)

  doc.addEventListener('click', (event: any) => {
    const el = event.target
    if (!isEligible(el)) return
    if (el.value === '0') selectAll(el)
  }, true)

  doc.addEventListener('input', (event: any) => {
    const el = event.target
    if (!isEligible(el)) return
    const raw = el.value
    const normalized = normalize(raw)
    if (normalized !== raw) el.value = normalized
  }, true)

  // 部分 Android WebView / iOS WKWebView 仅在存在 touch 监听时才触发 :active 按压态
  doc.addEventListener('touchstart', () => {}, { passive: true })

  const RIPPLE_SELECTOR = '.btn-primary, button, uni-button, [class$="-save-btn"], [class$="-action--primary"], [class$="-add"], [class$="-btn"]'
  doc.addEventListener('pointerdown', (event: any) => {
    const target = event.target && event.target.closest ? event.target.closest(RIPPLE_SELECTOR) : null
    if (!target) return
    if (target.matches(':disabled') || target.hasAttribute('disabled')) return
    if (target.classList.contains('is-disabled') || target.classList.contains('disabled')) return
    const rect = target.getBoundingClientRect()
    if (!rect.width || !rect.height) return
    const style = getComputedStyle(target)
    if (style.position === 'static') target.style.position = 'relative'
    if (style.overflow !== 'hidden') target.style.overflow = 'hidden'
    const size = Math.max(rect.width, rect.height) * 1.15
    const ripple = doc.createElement('span')
    ripple.className = style.backgroundImage === 'none' ? 'zx-ripple zx-ripple--dark' : 'zx-ripple'
    ripple.style.width = size + 'px'
    ripple.style.height = size + 'px'
    ripple.style.left = (event.clientX - rect.left - size / 2) + 'px'
    ripple.style.top = (event.clientY - rect.top - size / 2) + 'px'
    target.appendChild(ripple)
    setTimeout(() => { if (ripple.parentNode) ripple.parentNode.removeChild(ripple) }, 600)
  }, { passive: true })
}

/** 生成可通过 plus.webview.evalJS 注入 App 视图层的自包含脚本 */
export function buildAppViewRuntimeScript(): string {
  return `(${installViewDomRuntime.toString()})(document);`
}
