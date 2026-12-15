<template>
  <!-- #ifdef APP-PLUS -->
  <web-view v-if="appStartupUrl" :src="appStartupUrl" @message="onStartupMessage"></web-view>
  <!-- #endif -->
  <!-- #ifndef APP-PLUS -->
  <view class="login-page zxql-frozen-login">
    <!-- 无外框画布；保留 authApi.login / verifyMfa / demo 状态机 -->
    <view class="form-section">
      <view class="form-card">
        <view class="login-brand">
        <image class="login-logo" src="/static/logo.png" mode="aspectFit" />
          <text class="login-brand-name">智享全链</text>
          <view class="login-brand-line"></view>
        </view>
        <view class="card-head">
        <text class="card-title">欢迎回来</text>
        </view>

        <view class="form-item">
          <view class="input-icon"><image class="input-icon-img" src="/static/icons/ld-user.svg" mode="aspectFit" /></view>
          <input
            class="form-input"
            v-model="loginForm.username"
            type="text"
            placeholder="请输入账号"
            placeholder-class="input-placeholder"
            @input="clearError('username')"
          />
        </view>
        <view class="field-error" v-if="errors.username">
          <text class="error-text">{{ errors.username }}</text>
        </view>

        <view class="form-item">
          <view class="input-icon"><image class="input-icon-img" src="/static/icons/ld-lock.svg" mode="aspectFit" /></view>
          <input
            class="form-input"
            v-model="loginForm.password"
            :type="showPassword ? 'text' : 'password'"
            placeholder="请输入密码"
            placeholder-class="input-placeholder"
            @input="clearError('password')"
          />
          <view class="password-toggle" @tap="showPassword = !showPassword">
            <image class="toggle-img" :src="showPassword ? '/static/icons/ld-eyeoff.svg' : '/static/icons/ld-eye.svg'" mode="aspectFit" />
          </view>
        </view>
        <view class="field-error" v-if="errors.password">
          <text class="error-text">{{ errors.password }}</text>
        </view>

        <!-- 记住我（S3-161/S3-162）：默认勾选 ⇒ 仅表示"账号口令记在本机、下次自动带出"，
             不代表会话时长（会话长度由后端签发策略决定，正式账号一律 4h） -->
        <view class="remember-row" @tap="rememberMe = !rememberMe">
          <view class="remember-box" :class="{ 'remember-box--checked': rememberMe }">
            <text class="remember-box-icon" v-if="rememberMe">✓</text>
          </view>
          <text class="remember-text">记住我</text>
          <text class="remember-hint">记住账号密码，下次自动带出</text>
        </view>

        <view class="login-error" v-if="errorMsg">
          <text class="error-text">{{ errorMsg }}</text>
        </view>

        <!-- 双因素认证：账号启用 MFA 时的动态码输入 -->
        <view class="mfa-section" v-if="mfaRequired">
          <view class="mfa-tip">
            <text class="mfa-tip-text">该账号已开启双因素认证，请输入动态验证码</text>
          </view>
          <view class="form-item">
            <view class="input-icon"><image class="input-icon-img" src="/static/icons/ld-shield.svg" mode="aspectFit" /></view>
            <input
              class="form-input"
              v-model="mfaCode"
              type="number"
              maxlength="6"
              placeholder="6 位动态验证码"
              placeholder-class="input-placeholder"
            />
          </view>
          <button
            class="login-btn"
            :class="{ 'login-btn--loading': mfaVerifying }"
            :disabled="mfaVerifying"
            @tap="handleMfaVerify"
          >
            <text v-if="mfaVerifying" class="btn-text">验证中...</text>
            <text v-else class="btn-text">验证并登录</text>
          </button>
        </view>

        <template v-if="!mfaRequired">
        <button
          class="login-btn"
          :class="{ 'login-btn--loading': loading }"
          :disabled="loading"
          @tap="handleLogin"
        >
          <text v-if="loading" class="btn-text">登录中...</text>
          <text v-else class="btn-text">登 录</text>
        </button>
        </template>

        <view class="demo-divider">
          <view class="divider-line"></view>
          <text class="divider-text">或</text>
          <view class="divider-line"></view>
        </view>

        <!-- 注册 / 演示登录 双入口 -->
        <view class="action-row">
          <button class="ghost-btn" @tap="goRegister">
            <text class="ghost-btn-text">注 册</text>
          </button>
          <button
            class="demo-btn"
            :class="{ 'login-btn--loading': demoLoading }"
            :disabled="demoLoading"
            @tap="handleDemoLogin"
          >
            <text v-if="demoLoading" class="demo-btn-text">进入中...</text>
            <text v-else class="demo-btn-text">一键登录</text>
          </button>
        </view>
        <text class="demo-tip">无需输入，自动填入账号并登录</text>
      </view>
    </view>

  </view>
  <!-- #endif -->
</template>

<script setup lang="ts">
import { ref, reactive, nextTick } from 'vue'
import { onLoad, onReady, onShow, onUnload } from '@dcloudio/uni-app'
import { useUserStore } from '@/stores/user'
import { useFormValidation, type Rules } from '@/composables/useFormValidation'
import { authApi, DEMO_ACCOUNT, DEMO_PASSWORD } from '@/api/modules/auth'
import { getSavedAccount, getSavedPassword, syncSavedCredentials, getRememberMe } from '@/api/storage'
import manifest from '@/manifest.json'
import { API_BASE_NATIVE } from '@/config/env'

const userStore = useUserStore()

// App 端启动登录页：直接内嵌生产启动登录 HTML，登录结果经 uni.webview 桥接回原生存储
const appStartupUrl = ref('')

function onStartupMessage(event: any) {
  // #ifdef APP-PLUS
  let data = event?.detail?.data
  if (Array.isArray(data)) data = data[data.length - 1]
  if (typeof data === 'string') {
    try { data = JSON.parse(data) } catch { return }
  }
  if (!data || data.type !== 'ZXQL_AUTH' || !data.session?.token) return
  const session = data.session
  userStore.applyLoginResult({
    token: session.token,
    csrfToken: session.csrfToken || '',
    user: session.user || {},
  } as any)
  uni.reLaunch({ url: '/pages/home/home' })
  // #endif
}

let startupHomeTimer: ReturnType<typeof setTimeout> | null = null

function clearStartupHomeTimer() {
  if (startupHomeTimer) {
    clearTimeout(startupHomeTimer)
    startupHomeTimer = null
  }
}

// 已登录（如跳转失败后刷新/重新显示本页）时自动进入系统
onLoad((options?: any) => {
  // #ifdef APP-PLUS
  const logout = String(options?.logout || '') === '1'
  // 启动动画统一走自定义启动页（已有登录态也先播放启动页，再进入首页）
  appStartupUrl.value = `/static/zxql-startup-login.html?app=1&api=${encodeURIComponent(API_BASE_NATIVE)}${logout ? '&logout=1' : ''}`
  if (userStore.isLoggedIn && !logout) {
    clearStartupHomeTimer()
    startupHomeTimer = setTimeout(() => {
      startupHomeTimer = null
      if (userStore.isLoggedIn) goHome()
    }, 5600)
  }
  if (appStartupUrl.value) return
  // #endif
  // #ifdef H5
  // H5 端统一使用原型启动登录页（静态成品稿，含启动动画/自动登录/注册）
  // 未登录时直接跳转原型页，旧 uni 登录页不再展示
  if (!userStore.isLoggedIn) {
    window.location.replace('/static/zxql-startup-login.html')
    return
  }
  // #endif
  restoreSavedCredentials()
  if (userStore.isLoggedIn) goHome()
  else if (rememberMe.value && loginForm.username && loginForm.password) autoLogin()
})


onReady(() => {
  // #ifdef APP-PLUS
  // 关闭原生启动界面，直接展示自定义启动页（先让页面背景铺底，避免白屏闪一下）
  setTimeout(() => {
    try {
      plus.navigator.closeSplashscreen()
    } catch { /* 启动界面已关闭或非 App 环境忽略 */ }
  }, 30)
  // #endif
})

onUnload(() => {
  clearStartupHomeTimer()
})

/** 已记住账号口令时直接自动登录，用户无需再次输入 */
async function autoLogin() {
  if (loading.value) return
  await nextTick()
  handleLogin()
}

/**
 * S3-161：把「记住我」保存的账号/口令自动带出（用户零输入）
 * - 仅当 rememberMe 为 true 时才有值；未勾选时存储已被清空，读回空串。
 * - 口令只在内存与加密存储之间流转，**不打印、不回显**（取证只留哈希）。
 */
function restoreSavedCredentials() {
  if (!rememberMe.value) return
  const savedAccount = getSavedAccount()
  const savedPassword = getSavedPassword()
  if (savedAccount) loginForm.username = savedAccount
  if (savedPassword) loginForm.password = savedPassword
  if (savedAccount || savedPassword) {
    // 打点只证明「带出了」，不含任何凭据内容
    console.log('[login] 已自动带出记住的账号 accountLen=%d passwordLen=%d', savedAccount.length, savedPassword.length)
  }
}
onShow(() => {
  if (userStore.isLoggedIn && userStore.initialized) goHome()
})

const showPassword = ref(false)
const loading = ref(false)
const demoLoading = ref(false)
const mfaRequired = ref(false)
const mfaToken = ref('')
const mfaCode = ref('')
const mfaVerifying = ref(false)
/** 「记住我」：默认勾选（派单口径）；有历史选择时以历史为准 */
const rememberMe = ref<boolean>(getRememberMe())
const errorMsg = ref('')

const loginForm = reactive({
  username: '',
  password: '',
})

const loginRules: Rules = {
  username: [
    { required: true, message: '请输入账号' },
    { minLength: 5, message: '账号长度不能少于5位' },
  ],
  password: [
    { required: true, message: '请输入密码' },
    { minLength: 6, message: '密码长度不能少于6位' },
  ],
}

const { errors, validate, clearError } = useFormValidation(loginForm, loginRules)

async function handleLogin() {
  errorMsg.value = ''
  if (!validate()) return

  loading.value = true
  try {
    const result = await authApi.login({
      username: loginForm.username.trim(),
      password: loginForm.password,
      rememberMe: rememberMe.value,
    })
    if (result.mfaRequired) {
      mfaRequired.value = true
      mfaToken.value = result.mfaToken || ''
      errorMsg.value = ''
    } else {
      userStore.applyLoginResult(result)
      // 勾选 ⇒ 账号口令落加密存储；未勾选 ⇒ 清掉残留（派单④）
      syncSavedCredentials(rememberMe.value, loginForm.username.trim(), loginForm.password)
      uni.showToast({ title: '登录成功', icon: 'success' })
      goHome()
    }
  } catch (err: any) {
    errorMsg.value = err?.message || '登录失败，请重试'
  } finally {
    loading.value = false
  }
}

/** MFA 二次验证 */
async function handleMfaVerify() {
  if (!/^\d{6}$/.test(mfaCode.value)) {
    errorMsg.value = '请输入 6 位动态验证码'
    return
  }
  mfaVerifying.value = true
  errorMsg.value = ''
  try {
    const result = await authApi.verifyMfa(mfaToken.value, mfaCode.value)
    userStore.applyLoginResult(result)
    syncSavedCredentials(rememberMe.value, loginForm.username.trim(), loginForm.password)
    uni.showToast({ title: '登录成功', icon: 'success' })
    goHome()
  } catch (err: any) {
    errorMsg.value = err?.message || '验证码错误，请重试'
  } finally {
    mfaVerifying.value = false
  }
}

/**
 * 演示登录（**一键**）：自动填入演示账号+口令 → 自动提交正常登录。
 *
 * 口径与工作台单 C6-9 完全一致（凌舟裁定 R11）：
 *   ① 先把账号框/口令框**明文填成演示凭据**（口令框仍由组件自身以掩码显示），随后**自动提交**，
 *      用户全程零输入、零二次点击；
 *   ② 凭据唯一出处 = `DEMO_ACCOUNT` / `DEMO_PASSWORD`（VITE_DEMO_*，见 .env.example），
 *      此处不再出现任何字面量；
 *   ③ S3-173 ④：**已删除「锁定 ⇒ 降级免密 demoLogin()」分支**。依据：S3-172 已让演示账号在后端
 *      永不被账号锁定 / 限流阻断（定向豁免）；而免密通道自 S3-165 起在生产一律 403 ⇒ 降级分支是
 *      死代码 ＋ 对用户的错误承诺。失败一律原样报错，不降级、不假装；
 *   ④ 本端现状无演示数据初始化逻辑，登录成功后按现状直达首页。
 */
async function handleDemoLogin() {
  errorMsg.value = ''
  demoLoading.value = true
  try {
    // ① 自动填入（明文赋值 → 响应式驱动输入框；口令框 type=password 由组件自身掩码）
    loginForm.username = DEMO_ACCOUNT
    loginForm.password = DEMO_PASSWORD
    clearError('username')
    clearError('password')
    // 可核对打点：只证明「两个字段都有值」，**不落任何凭据明文**（口径同 restoreSavedCredentials，
    // 仅打长度；★ QODER-29 MO-26 收口：旧实现 console.log('...password=%s', loginForm.password) 泄漏明文口令）
    console.log('[demo-login] 自动填入 accountLen=%d passwordLen=%d', loginForm.username.length, loginForm.password.length)
    // 等一帧，确保 DOM 上两个输入框确实带上值（运行期取证要能看见"填入"这一步）
    await nextTick()

    // ② 自动提交正常登录（用户不需要再点第二次）
    const result = await authApi.loginSilent({
      username: loginForm.username.trim(),
      password: loginForm.password,
    })
    console.log('[demo-login] 密码登录成功 username=%s', result?.user?.username)

    if (result.mfaRequired) {
      mfaRequired.value = true
      mfaToken.value = result.mfaToken || ''
      return
    }
    userStore.applyLoginResult(result)
    uni.showToast({ title: '登录成功', icon: 'success' })
    goHome()
  } catch (err: any) {
    // 一律原样报错：不降级、不假装
    const msg = String(err?.message || '')
    errorMsg.value = msg || '登录失败，请稍后重试'
  } finally {
    demoLoading.value = false
  }
}

function goHome() {
  // H5 下 uni.switchTab 偶发 switchTab:fail（tabBar 路由兼容问题），统一用 reLaunch 更可靠
  uni.reLaunch({
    url: '/pages/home/home',
    fail(err) {
      console.error('[login] reLaunch fail:', err)
      uni.showToast({ title: '跳转失败，请手动进入首页', icon: 'none', duration: 3000 })
    },
  })
}

function goRegister() {
  uni.navigateTo({ url: '/pages/register/register' })
}
</script>

<style lang="scss" scoped>
/* 冻结原型无外框画布；原业务表单与真实认证链不变 */
.zxql-frozen-login {
  min-height: 100vh;
  background: #fafafa;
  padding-top: var(--safe-top);
  padding-bottom: env(safe-area-inset-bottom);
}
.zxql-frozen-login .form-section { flex: 1; justify-content: center; margin-top: 0; }
.zxql-frozen-login .form-card { border-radius: 0; background: transparent; box-shadow: none; padding: 44rpx 48rpx 34rpx; }
.zxql-frozen-login .login-brand { display: flex; flex-direction: column; align-items: center; margin-bottom: 34rpx; }
.zxql-frozen-login .login-logo { width: 216rpx; height: 152rpx; margin-bottom: 24rpx; }
.zxql-frozen-login .login-brand-name { font-size: 46rpx; font-weight: 800; letter-spacing: 8rpx; color: #171717; }
.zxql-frozen-login .login-brand-line { width: 144rpx; height: 4rpx; margin-top: 24rpx; border-radius: 4rpx; background: linear-gradient(90deg,transparent,#818cf8 30%,#4f46e5 50%,#818cf8 70%,transparent); }

/* ── 登录页（UI1.2 设计语言：蓝渐变品牌区 + 悬浮白卡） ── */
.login-page {
  min-height: 100vh;
  background: $zx-blue-50;
  display: flex;
  flex-direction: column;
  padding-top: var(--safe-top);
  padding-bottom: env(safe-area-inset-bottom);
  box-sizing: border-box;
}

/* ── 品牌区 ── */
.brand-section {
  position: relative;
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 100rpx 0 130rpx;
  background: linear-gradient(160deg, $uni-color-primary-active 0%, $uni-color-primary 55%, $zx-blue-500 100%);
  border-radius: 0 0 44rpx 44rpx;
  overflow: hidden;
}

/* 装饰光斑 */
.brand-glow {
  position: absolute;
  border-radius: 50%;
  background: $zx-white-70;
}

.brand-glow--a {
  width: 340rpx;
  height: 340rpx;
  top: -120rpx;
  right: -100rpx;
}

.brand-glow--b {
  width: 240rpx;
  height: 240rpx;
  bottom: -80rpx;
  left: -70rpx;
}

.brand-logo-wrap {
  position: relative;
  width: 136rpx;
  height: 136rpx;
  border-radius: $uni-border-radius-lg;
  background: $uni-bg-color;
  display: flex;
  align-items: center;
  justify-content: center;
  margin-bottom: $uni-spacing-lg;
  box-shadow: 0 16rpx 44rpx $zx-slate-280;
}

.brand-logo {
  width: 96rpx;
  height: 96rpx;
}

.brand-title {
  position: relative;
  font-size: 46rpx;
  font-weight: $uni-font-bold;
  color: $uni-text-color-inverse;
  letter-spacing: 6rpx;
  margin-bottom: $uni-spacing-sm;
}

.brand-subtitle {
  position: relative;
  font-size: 26rpx;
  color: $zx-white-850;
  letter-spacing: 2rpx;
}

/* ── 表单区（悬浮卡） ── */
.form-section {
  position: relative;
  z-index: 2;
  width: 100%;
  padding: 0 $uni-spacing-xl;
  margin-top: -72rpx;
  box-sizing: border-box;
}

.form-card {
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  padding: 44rpx 40rpx 34rpx;
  box-shadow: 0 20rpx 60rpx $zx-primaryact-160, 0 4rpx 16rpx $zx-primaryact-60;
}

.card-head {
  margin-bottom: 34rpx;
}

.card-title {
  display: block;
  font-size: 38rpx;
  font-weight: $uni-font-bold;
  color: $uni-text-color;
  letter-spacing: 2rpx;
}

.card-sub {
  display: block;
  font-size: 25rpx;
  color: $uni-text-color-placeholder;
  margin-top: 10rpx;
}

/* 输入框（spec08：默认灰底，聚焦蓝边+外发光） */
.form-item {
  position: relative;
  display: flex;
  align-items: center;
  height: 96rpx;
  background: $uni-bg-color-page;
  border: 2rpx solid transparent;
  border-radius: $uni-border-radius-xs;
  padding: 0 $uni-spacing-base;
  margin-bottom: $uni-spacing-xs;
  transition: border-color 0.2s ease, background-color 0.2s ease, box-shadow 0.2s ease;
}

.form-item:focus-within {
  background: $uni-bg-color;
  border-color: $zx-primary-350;
  box-shadow: 0 0 0 6rpx $zx-primary-80;
}

.input-icon {
  width: 40rpx;
  height: 40rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  margin-right: 18rpx;
  flex-shrink: 0;
}

.input-icon-img {
  width: 36rpx;
  height: 36rpx;
}

.form-input {
  flex: 1;
  height: 92rpx;
  font-size: 30rpx;
  color: $uni-text-color;
}

.input-placeholder {
  color: $uni-text-color-placeholder;
  font-size: 28rpx;
}

.password-toggle {
  padding: $uni-spacing-sm;
}

.toggle-img {
  width: 38rpx;
  height: 38rpx;
  display: block;
}

.field-error {
  padding: $uni-spacing-xs $uni-spacing-xs 0;
}
.mfa-section {
  margin-top: $uni-spacing-xs;
}
.mfa-tip {
  padding: 0 $uni-spacing-xs $uni-spacing-sm;
}
.mfa-tip-text {
  font-size: 24rpx;
  color: $uni-color-primary;
}

.login-error {
  margin-top: $uni-spacing-sm;
  padding: $uni-spacing-sm $uni-spacing-md;
  background: $uni-color-error-soft;
  border-radius: $uni-border-radius-xs;
}

.error-text {
  font-size: 26rpx;
  color: $uni-color-error;
}

/* 登录主按钮 */
.login-btn {
  width: 100%;
  height: 96rpx;
  background: $uni-gradient-blue;
  border-radius: $uni-border-radius-pill;
  display: flex;
  align-items: center;
  justify-content: center;
  border: none;
  margin-top: 32rpx;
  box-shadow: 0 10rpx 28rpx $zx-primary-350;
}

.login-btn::after {
  border: none;
}

.login-btn--loading {
  opacity: 0.7;
}

.btn-text {
  font-size: 34rpx;
  font-weight: $uni-font-semibold;
  color: $uni-text-color-inverse;
  letter-spacing: 10rpx;
}

/* ── 分隔线 ── */
.demo-divider {
  display: flex;
  align-items: center;
  margin: $uni-spacing-lg 0 $uni-spacing-base;
}

.divider-line {
  flex: 1;
  height: 1rpx;
  background: $uni-border-color;
}

.divider-text {
  font-size: 24rpx;
  color: $uni-text-color-placeholder;
  padding: 0 $uni-spacing-md;
}

/* ── 注册 / 演示登录 双入口 ── */
.action-row {
  display: flex;
  gap: $uni-spacing-base;
}

.ghost-btn {
  flex: 1;
  height: 88rpx;
  background: $uni-bg-color;
  border: 2rpx solid $zx-primary-350;
  border-radius: $uni-border-radius-pill;
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 0;
  margin: 0;
}

.ghost-btn::after {
  border: none;
}

.ghost-btn:active {
  background: $uni-color-primary-soft;
}

.ghost-btn-text {
  font-size: 30rpx;
  font-weight: $uni-font-medium;
  color: $uni-color-primary;
  letter-spacing: 4rpx;
  line-height: 1;
}

.demo-btn {
  flex: 1;
  height: 88rpx;
  background: $uni-color-primary-soft;
  border-radius: $uni-border-radius-pill;
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 0;
  margin: 0;
  border: none;
}

.demo-btn::after {
  border: none;
}

.demo-btn:active {
  opacity: 0.85;
}

.demo-btn-text {
  font-size: 30rpx;
  font-weight: $uni-font-medium;
  color: $uni-color-primary;
  letter-spacing: 4rpx;
  line-height: 1;
}

.demo-tip {
  display: block;
  text-align: center;
  font-size: 22rpx;
  color: $uni-text-color-placeholder;
  margin-top: $uni-spacing-sm;
}

/* ── 记住我（S3-161） ── */
.remember-row {
  display: flex;
  align-items: center;
  margin-top: $uni-spacing-sm;
  padding: 4rpx 0;
}

.remember-box {
  width: 32rpx;
  height: 32rpx;
  border: 2rpx solid $uni-border-color;
  border-radius: 6rpx;
  display: flex;
  align-items: center;
  justify-content: center;
}

.remember-box--checked {
  background: $uni-color-primary;
  border-color: $uni-color-primary;
}

.remember-box-icon {
  font-size: 20rpx;
  line-height: 1;
  color: $uni-text-color-inverse;
}

.remember-text {
  margin-left: $uni-spacing-sm;
  font-size: 26rpx;
  color: $uni-text-color;
}

.remember-hint {
  margin-left: auto;
  font-size: 22rpx;
  color: $uni-text-color-placeholder;
}

/* ── 底部 ── */
.footer-section {
  flex: 1;
  display: flex;
  align-items: flex-end;
  justify-content: center;
  padding: 40rpx 0 $uni-spacing-base;
}

.footer-text {
  font-size: 22rpx;
  color: $uni-gray-500;
}
.footer-beian {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: $uni-spacing-xs;
  margin-top: 10rpx;
}
.beian-icon {
  width: 28rpx;
  height: 28rpx;
}
.beian-text {
  font-size: 22rpx;
  color: $uni-gray-500;
}
</style>
