/**
 * MS-MOB-NATIVE-STARTUP-LOGIN-01 · 原生启动登录壳层回归（源码级，真实浏览器证据见中央 evidence）
 * 覆盖：3.8s 启动/logout=1 跳过、眼标、错误态、真实认证/MFA/注册接线、MFA 态、
 * 旧静态页清理、三端退出回跳、公开分享入口不被启动登录拦截。
 */
import { describe, it, expect } from 'vitest'
import { readFileSync, existsSync } from 'node:fs'
import { resolve } from 'node:path'
import { base64ToUtf8, utf8Decode, utf8Encode, utf8ToBase64 } from '../src/utils/text-codec'

const read = (p: string): string => readFileSync(resolve(__dirname, p), 'utf8')
const login = read('../src/pages/login/login.vue')
const app = read('../src/App.vue')
const userStore = read('../src/stores/user.ts')
const indexHtml = read('../index.html')
const register = read('../src/pages/register/register.vue')
const docPage = read('../src/components/DocPage.vue')
const sharePreview = read('../src/pages/sales/share-preview.vue')

/** 返回模板中 id 元素的祖先链（含自身），用于断言 MFA 视图仍位于登录卡片容器内 */
function ancestorsOfId(html: string, id: string): Array<{ tag: string; id: string; cls: string }> {
  const template = html.slice(html.indexOf('<template>'), html.indexOf('</template>'))
  const stack: Array<{ tag: string; id: string; cls: string }> = []
  const tagRe = /<\/?([a-zA-Z][\w-]*)([^>]*)>/g
  let m: RegExpExecArray | null
  while ((m = tagRe.exec(template))) {
    const raw = m[0]
    const tag = m[1].toLowerCase()
    if (raw.startsWith('</')) { if (stack.length) stack.pop(); continue }
    const attrs = m[2]
    const node = {
      tag,
      id: (attrs.match(/\bid="([^"]+)"/) || [])[1] || '',
      cls: (attrs.match(/\bclass="([^"]+)"/) || [])[1] || '',
    }
    if (node.id === id) return [...stack, node]
    const selfClosing = /\/>$/.test(raw) || ['input', 'img', 'br', 'hr'].includes(tag)
    if (!selfClosing) stack.push(node)
  }
  return []
}

describe('原生启动登录壳层（MOB-NATIVE-STARTUP-LOGIN-01）', () => {
  it('① 启动 3.8 秒常量与 logout=1 跳过启动动画', () => {
    expect(login).toContain('const SPLASH_MS = 3800')
    expect(login).toContain("logoutMode = hasParam('logout')")
    expect(login).toContain('if (logoutMode)')
    expect(login).toMatch(/showLoginCard\(\)[\s\S]{0,80}switchView\('login'\)/)
    expect(login).toContain('if (logoutMode) { try { clearSavedCredentials() }')
  })

  it('② 登录壳层为原生 Vue 页面，无旧静态页/iframe/web-view，注册路由兼容收口', () => {
    expect(existsSync(resolve(__dirname, '../src/static/zxql-startup-login.html'))).toBe(false)
    expect(login).not.toContain('zxql-startup-login.html')
    expect(login).not.toContain('<iframe')
    expect(login).not.toContain('<web-view')
    expect(app).not.toContain('zxql-startup-login.html')
    expect(indexHtml).not.toContain('zxql-startup-login.html')
    // App WebView 模板 ref 可能是包装实例，必须支持 $el / document 兜底，避免 onMounted 在启动计时器前中断
    expect(login).toContain('raw?.$el')
    expect(login).toContain("document.querySelector('.zx-startup-shell')")
    // App Weex/JS 运行时无浏览器 TextEncoder/TextDecoder/btoa/atob：二维码、分享与手势密码改用纯 JS 编解码
    expect(read('../src/utils/qr-code.ts')).not.toContain('new TextEncoder')
    expect(read('../src/utils/share-preview.ts')).not.toContain('new TextEncoder')
    expect(read('../src/utils/share-preview.ts')).not.toContain('btoa(')
    expect(read('../src/pages/profile/gesture-password.vue')).toContain('utf8Encode(pattern)')
    expect(utf8Decode(utf8Encode('智享全链 A😀'))).toBe('智享全链 A😀')
    expect(base64ToUtf8(utf8ToBase64('智享全链'))).toBe('智享全链')
    expect(register).toContain('uni.redirectTo({')
    expect(register).toContain('/pages/login/login?view=register')
  })

  it('③ 真实认证接线：login/verifyMfa/loginSilent/register + 自动登录不绕过接口', () => {
    expect(login).toContain('authApi.login(')
    expect(login).toContain('authApi.verifyMfa(')
    expect(login).toContain('authApi.loginSilent(')
    expect(login).toContain('authApi.register(')
    expect(login).toContain('syncSavedCredentials(true, acc, pwd)')
    expect(login).toContain('get(\'/tenant/register/config\')')
    expect(login).not.toMatch(/fake[_-]?token|mockToken/i)
    expect(login).not.toContain('等待平台审核')
    expect(login).not.toContain('等待平台管理员审核')
  })

  it('④ 单一眼标（空隐藏/有值显示/互斥切换）+ 忘记密码 + 字段与 toast 错误态', () => {
    expect(login).toContain('function bindEye')
    expect(login).toContain("shell?.classList.toggle('has-value', has)")
    expect(login).toContain("btn.classList.toggle('show', show)")
    expect(login).toContain('id="eyeToggle"')
    expect(login).toContain('.eye-toggle .eye-open{display:none')
    expect(login).toContain('id="forgotBtn"')
    expect(login).toContain('忘记密码请联系平台管理员重置')
    expect(login).toContain('id="accountError"')
    expect(login).toContain('toast(err?.message')
  })

  it('⑤ MFA 状态机与注册成功即时开通口径（不出现等待审核）', () => {
    expect(login).toContain('id="mfaView"')
    expect(login).toContain('id="mfaCodeInput"')
    expect(login).toContain('mfaRequired')
    expect(login).toContain('mfaToken')
    // 客户注册测试（MS-MOB-CUSTOMER-REGISTER-TRIAL-01）：注册即开通后自动登录，不再提示二次手工登录
    expect(login).not.toContain('注册成功，请使用新账号登录')
    expect(login).toContain('registerAndAutoLogin')
    expect(login).toContain('注册成功，已自动登录')
    expect(login).toContain('注册成功，请完成动态验证码验证')
    expect(login).toContain('adminRealName: acc')
    expect(login).toContain("url: '/pages/home/home'")
    // R2-B1：MFA 视图必须位于登录卡片容器（login-card-wrap > login-card）内，与登录/注册同一 400px 居中约束
    const mfaChain = ancestorsOfId(login, 'mfaView')
    expect(mfaChain.some((n) => n.id === 'loginCardWrap' && n.cls.includes('login-card-wrap'))).toBe(true)
    expect(mfaChain.some((n) => n.id === 'loginCard' && n.cls.includes('login-card'))).toBe(true)
    const mfaParent = mfaChain[mfaChain.length - 2]
    expect(mfaParent?.id).toBe('loginCard')
  })

  it('⑥ 三端退出统一回原生登录页 logout=1', () => {
    expect(userStore).toContain("reLaunch({ url: '/pages/login/login?logout=1', noTransition: true })")
    expect(userStore).not.toContain('zxql-startup-login')
    expect(app).toContain("uni.reLaunch({ url: '/pages/login/login' })")
  })

  it('⑦ 公开分享入口不被启动登录拦截（初始 hash 保留 + App/DocPage 匿名放行）', () => {
    expect(app).toContain('isPublicShareRoute')
    expect(app).toContain('if (publicShare) return')
    expect(app).toContain('__ZX_INITIAL_HASH__')
    expect(indexHtml).toContain('__ZX_INITIAL_HASH__')
    expect(docPage).toContain('isPublicShare')
    expect(docPage).toContain('share-(?:preview|card|pc)')
    // B1 返工：share-preview.vue 匿名态不得触发需登录的 sys-config 请求
    expect(sharePreview).toContain('function hasAuthToken')
    expect(sharePreview).toContain('if (!hasAuthToken()) return')
    expect(sharePreview).toContain('if (hasAuthToken()) void loadBusinessSettings()')
  })
})
