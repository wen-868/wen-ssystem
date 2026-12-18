import { describe, it, expect } from 'vitest'
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

const read = (rel: string) =>
  readFileSync(fileURLToPath(new URL(rel, import.meta.url)), 'utf8')

describe('真机 UI 修复回归门', () => {
  it('全局动效在 App 逻辑层无 document 时仍挂载导航转场，并注入视图层运行时', () => {
    const runtime = read('../src/motion/runtime.ts')
    expect(runtime).toMatch(/applyMotionTheme\(\)[\s\S]*installNavigationTransition\(\)[\s\S]*if \(typeof document === 'undefined'\) return/)
    expect(runtime).toContain('buildAppViewRuntimeScript')
    expect(runtime).toContain('evalJS(buildAppViewRuntimeScript())')
    expect(runtime).toContain('installPageViewRuntime')
    expect(runtime).toContain('finishPageEntranceAnimations')
    expect(runtime).not.toContain('replayPageMotion')
    const viewRuntime = read('../src/utils/view-dom-runtime.ts')
    expect(viewRuntime).toContain('export function installViewDomRuntime')
    expect(viewRuntime).toContain('export function buildAppViewRuntimeScript')
    expect(viewRuntime).not.toContain('replayViewPageMotion')
  })

  it('AI 对话底部留白移到滚动内容，scroll-view 不被底部内边距压成半屏', () => {
    const page = read('../src/pages/ai-chat/ai-chat.vue')
    expect(page).toContain(':style="chatListStyle"')
    expect(page).toContain('const chatListStyle = computed')
    expect(page).toMatch(/\.chat-body\s*\{[\s\S]*?padding-bottom:\s*0;/)
    expect(page).toMatch(/\.chat-list\s*\{[\s\S]*?calc\(530rpx \+ env\(safe-area-inset-bottom\)\)/)
    expect(page).not.toContain('chatBodyStyle')
  })

  it('系统分享在 App 端调用官方 shareWithSystem，分享页 flex 滚动区有显式高度', () => {
    const shareAction = read('../src/utils/share-action.ts')
    expect(shareAction).toContain('shareWithSystem')
    expect(shareAction).toContain("summary: shareBody")
    const sharePreview = read('../src/utils/share-preview.ts')
    expect(sharePreview).toContain('JSON.stringify(payload)')
    expect(sharePreview).toContain("if (typeof raw === 'string')")
    for (const rel of [
      '../src/pages/sales/share-preview.vue',
      '../src/pages/sales/share-card.vue',
      '../src/pages/sales/share-pc.vue',
    ]) {
      expect(read(rel)).toMatch(/\.(sp-scroll|cp-scroll|pc-body)\s*\{[\s\S]*?height:\s*0;/)
    }
  })

  it('商品单位换算输入框使用全局中性输入风格，并在聚焦时归零', () => {
    // R5 返工：渲染在通用 ZxFormUnitChain/ZxFormField，逻辑/样式在通用层
    const page =
      read('../src/pages/products/product-detail.vue') +
      read('../src/pages/products/components/ZxProductArchiveDetail.vue') +
      read('../src/zxform/renderer/ZxFormUnitChain.vue') +
      read('../src/zxform/renderer/ZxFormField.vue') +
      read('../src/zxform/renderer/zxform-archive-fields.scss') +
      read('../src/pages/products/product-archive-bridge.ts')
    expect(page).toContain('@focus="onAbFocus(index, \'a\')"')
    expect(page).toContain('@focus="onAbFocus(index, \'b\')"')
    expect(page).toContain('function onSubRatioFocus')
    expect(page).toContain('@focus="priceFocus(row.key)"')
    expect(page).toContain('@focus="unitCellFocus(si, row.key)"')
    expect(page).toMatch(/\.rt-in\s*\{[\s\S]*?background:\s*\$uni-bg-color-page;/)
  })

  it('原生启动登录页为 uni-app 壳层（3800ms 启动/logout=1 跳过/原生启动界面手动关闭），更新包复制为 .wgt 后安装', () => {
    const login = read('../src/pages/login/login.vue')
    expect(login).toContain('SPLASH_MS = 3800')
    expect(login).toContain('closeSplashscreen')
    expect(login).toContain('onReady(')
    expect(login).toContain("logoutMode = hasParam('logout')")
    expect(login).not.toContain('zxql-startup-login.html')
    const update = read('../src/utils/update.ts')
    expect(update).toContain('function prepareWgtInstallPath')
    expect(update).toContain('zhixiang-update-${Date.now()}.wgt')
    expect(update).toContain('copyTo(')
    expect(update).toContain('convertLocalFileSystemURL')
    for (const rel of ['../src/manifest.json', '../manifest.json']) {
      const manifest = JSON.parse(read(rel))
      expect(manifest['app-plus'].splashscreen).toMatchObject({
        alwaysShowBeforeRender: false,
        waiting: false,
        autoclose: false,
      })
    }
  })

  it('视图层运行时脚本不依赖模块外部导入，可安全注入 App 视图 WebView', () => {
    const viewRuntime = read('../src/utils/view-dom-runtime.ts')
    const installBody = viewRuntime.slice(
      viewRuntime.indexOf('export function installViewDomRuntime'),
      viewRuntime.indexOf('/** 页面显示后重新触发'),
    )
    expect(installBody).toContain('__zxViewDomRuntimeInstalled')
    expect(installBody).toContain("doc.addEventListener('focusin'")
    expect(installBody).not.toMatch(/\bimport\b/)
    expect(installBody).not.toContain('normalizeNumberText(')
  })
})
