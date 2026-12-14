/**
 * H5 原生 selector 选择器交互统一：
 * - 去掉顶部“取消 / 完成”
 * - 点击选项直接确认上屏
 * - 点击空白遮罩关闭
 *
 * 只处理 selector（列表选择），日期/时间滚轮保持原生交互。
 * App / 小程序端不会加载本文件。
 */
const STYLE_ID = 'zx-picker-interaction-style'
const PATCH_FLAG = '__zxPickerInteractionBound'

function injectStyle() {
  if (document.getElementById(STYLE_ID)) return
  const style = document.createElement('style')
  style.id = STYLE_ID
  style.textContent = `
.uni-picker-container.uni-selector-select .uni-picker-header {
  display: none !important;
}
.uni-picker-container.uni-selector-select .uni-picker-content {
  display: none !important;
}
.uni-picker-container.uni-selector-select .uni-picker-custom {
  background: #ffffff;
  border-radius: 24px 24px 0 0;
  overflow: hidden;
  padding-bottom: env(safe-area-inset-bottom);
}
.uni-picker-container.uni-selector-select .uni-picker-select {
  display: block !important;
  max-height: 60vh;
  overflow-y: auto;
  -webkit-overflow-scrolling: touch;
}
.uni-picker-container.uni-selector-select .uni-picker-item {
  min-height: 52px;
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 0 24px;
  font-size: 16px;
  color: #404040;
  border-bottom: 1px solid #f2f2f2;
}
.uni-picker-container.uni-selector-select .uni-picker-item:last-child {
  border-bottom: none;
}
.uni-picker-container.uni-selector-select .uni-picker-item.selected {
  color: #2563eb;
  font-weight: 600;
  background: #eff6ff;
}
`
  document.head.appendChild(style)
}

function closeByCancel(picker: Element) {
  const cancel = picker.querySelector('.uni-picker-action-cancel') as HTMLElement | null
  cancel?.click()
}

export function initH5PickerInteraction() {
  if (typeof document === 'undefined' || typeof window === 'undefined') return
  injectStyle()
  if ((window as any)[PATCH_FLAG]) return
  ;(window as any)[PATCH_FLAG] = true

  document.addEventListener('click', (event) => {
    const target = event.target as HTMLElement | null
    if (!target?.closest) return

    // 点击遮罩空白处 = 取消
    const mask = target.closest('.uni-picker-container.uni-selector-select .uni-picker-mask')
    if (mask) {
      const picker = mask.closest('.uni-picker-container')
      if (picker) closeByCancel(picker)
      return
    }

    // 点击选项 = 直接确认上屏
    const item = target.closest('.uni-picker-container.uni-selector-select .uni-picker-item')
    if (!item) return
    const picker = item.closest('.uni-picker-container')
    const confirm = picker?.querySelector('.uni-picker-action-confirm') as HTMLElement | null
    if (confirm) setTimeout(() => confirm.click(), 0)
  }, true)
}
