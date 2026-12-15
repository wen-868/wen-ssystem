import { installViewDomRuntime, normalizeNumberText } from './view-dom-runtime'

export { normalizeNumberText }

/**
 * 全局数字输入统一交互（H5 / App webview DOM）：
 * - 点击/聚焦：当前值归零为 0，直接输入即可覆盖，不再手动删除旧值
 * - 输入过程中：去掉多余前导零（如焦点后输入 20 产生 020 → 20）
 * - 排除手机号、条码、编号、验证码等标识类数字字段，避免误归零
 * App 端逻辑层无页面 DOM 时由 motion runtime 通过视图层脚本注入同一套逻辑。
 */
export function initGlobalNumberInput(): void {
  if (typeof document === 'undefined') return
  installViewDomRuntime(document)
}
