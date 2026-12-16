/**
 * MS-MOB-NATIVE-STARTUP-LOGIN-01 · 原生启动登录壳层回归（源码级，真实浏览器证据见中央 evidence）
 * 覆盖：3.8s 启动/logout=1 跳过、眼标、错误态、真实认证/MFA/注册接线、MFA 态、
 * 旧静态页清理、三端退出回跳、公开分享入口不被启动登录拦截。
 */
import { describe, it, expect } from 'vitest'
import { readFileSync, existsSync } from 'node:fs'
import { resolve } from 'node:path'

const read = (p: string): string => readFileSync(resolve(__dirname, p), 'utf8')
const login = read('../src/pages/login/login.vue')
const app = read('../src/App.vue')
const userStore = read('../src/stores/user.ts')
const indexHtml = read('../index.html')
const register = read('../src/pages/register/register.vue')
const docPage = read('../src/components/DocPage.vue')
const sharePreview = read('../src/pages/sales/share-preview.vue')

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
    expect(login).toContain('注册成功，请使用新账号登录')
    expect(login).toContain('adminRealName: acc')
    expect(login).toContain("url: '/pages/home/home'")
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
