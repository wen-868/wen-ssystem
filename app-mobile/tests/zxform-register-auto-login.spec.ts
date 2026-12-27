/**
 * MS-MOB-CUSTOMER-REGISTER-TRIAL-01 · 客户注册即自动登录闭环回归
 *
 * 覆盖：真实 /tenant/register 响应契约（loginReady/tenantId，不以 applicationId 冒充成功）；
 * 注册成功→保存账号密码与记住我→立即真实登录→仅完整结果才应用登录态；
 * MFA 分支不提前应用登录结果/不进首页；注册失败（重复手机号/账号、弱密码）零凭据零登录态；
 * 自动登录失败/空 token 可重试不伪造成功；既有凭据存储读写；原生登录壳层接线与旧二次登录路径移除。
 */
import { describe, it, expect, beforeEach, vi } from 'vitest'
import { readFileSync, existsSync } from 'node:fs'
import { resolve } from 'node:path'

const h = vi.hoisted(() => {
    const post = vi.fn()
    const get = vi.fn()
    const request = vi.fn()
    const secureStore = new Map<string, string>()
    // storage.ts 在模块加载时读取 uni.getStorageSync/removeStorageSync 原始引用
    ;(globalThis as any).uni = {
        getStorageSync: () => '',
        setStorageSync: () => undefined,
        removeStorageSync: () => undefined,
    }
    return { post, get, request, secureStore }
})

vi.mock('@/api/request', () => ({ post: h.post, get: h.get, request: h.request }))
vi.mock('@/utils/crypto', () => ({
    setSecureStorage: (key: string, value: unknown) => { h.secureStore.set(key, JSON.stringify(value)) },
    getSecureStorage: (key: string) => h.secureStore.get(key) ?? '',
    removeSecureStorage: (key: string) => { h.secureStore.delete(key) },
}))

import {
    authApi,
    isRegisterInstantLoginReady,
    registerAndAutoLogin,
    type LoginParams,
    type LoginResult,
    type RegisterAutoLoginHooks,
    type TenantRegisterParams,
    type TenantRegisterResult,
} from '../src/api/modules/auth'
import {
    clearSavedCredentials,
    getRememberMe,
    getSavedAccount,
    getSavedPassword,
    syncSavedCredentials,
} from '../src/api/storage'

const APP_MOBILE_DIR = resolve(__dirname, '..')
const read = (rel: string): string => readFileSync(resolve(APP_MOBILE_DIR, rel), 'utf8')

const ACCOUNT = '13800000001'
const PASS = 'Abcd1234!'
const params: TenantRegisterParams = {
    companyName: ACCOUNT + '商户',
    contactPerson: ACCOUNT,
    contactMobile: ACCOUNT,
    adminUsername: ACCOUNT,
    adminPassword: PASS,
    adminRealName: ACCOUNT,
}
const regOk: TenantRegisterResult = {
    applicationId: 101,
    tenantId: 'tenant-register-1',
    adminUsername: ACCOUNT,
    loginReady: true,
    message: '注册成功，可用新账号登录',
}
const loginOk: LoginResult = {
    token: 'unit-token-1',
    csrfToken: 'unit-csrf-1',
    user: {
        id: 9,
        username: ACCOUNT,
        realName: ACCOUNT,
        roles: ['SUPER_ADMIN'],
        tenantId: 'tenant-register-1',
        permissions: ['*'],
    },
}

function makeHooks(
    registerImpl: (p: TenantRegisterParams) => Promise<TenantRegisterResult>,
    loginImpl: (p: LoginParams) => Promise<LoginResult>,
) {
    const order: string[] = []
    const saved: Array<{ remember: boolean; username: string; credential: string }> = []
    const applied: LoginResult[] = []
    const hooks: RegisterAutoLoginHooks = {
        register: vi.fn(async (p: TenantRegisterParams) => { order.push('register'); return registerImpl(p) }),
        login: vi.fn(async (p: LoginParams) => { order.push('login'); return loginImpl(p) }),
        saveCredentials: vi.fn((remember: boolean, username: string, credential: string) => {
            order.push('save')
            saved.push({ remember, username, credential })
            syncSavedCredentials(remember, username, credential)
        }),
        applyLoginResult: vi.fn((r: LoginResult) => { order.push('apply'); applied.push(r) }),
    }
    return { hooks, order, saved, applied }
}

beforeEach(() => {
    h.post.mockReset()
    h.get.mockReset()
    h.request.mockReset()
    h.secureStore.clear()
})

describe('客户注册即自动登录闭环（MS-MOB-CUSTOMER-REGISTER-TRIAL-01）', () => {
    it('注册响应契约：authApi.register 对齐 /tenant/register，loginReady+tenantId 缺一不可，applicationId 不冒充成功', async () => {
        h.post.mockResolvedValue(regOk)
        const result = await authApi.register(params)
        expect(h.post).toHaveBeenCalledWith('/tenant/register', params)
        expect(result).toEqual(regOk)
        expect(result).toMatchObject({
            applicationId: 101,
            tenantId: 'tenant-register-1',
            adminUsername: ACCOUNT,
            loginReady: true,
            message: '注册成功，可用新账号登录',
        })

        expect(isRegisterInstantLoginReady(regOk)).toBe(true)
        expect(isRegisterInstantLoginReady(null)).toBe(false)
        expect(isRegisterInstantLoginReady(undefined)).toBe(false)
        expect(isRegisterInstantLoginReady({} as any)).toBe(false)
        // 旧申请制响应只有 applicationId → 不得当作注册成功
        expect(isRegisterInstantLoginReady({ applicationId: 101, message: '已提交申请，请等待审核' } as any)).toBe(false)
        expect(isRegisterInstantLoginReady({ ...regOk, loginReady: false })).toBe(false)
        expect(isRegisterInstantLoginReady({ ...regOk, loginReady: undefined } as any)).toBe(false)
        expect(isRegisterInstantLoginReady({ ...regOk, tenantId: '' })).toBe(false)
        expect(isRegisterInstantLoginReady({ ...regOk, tenantId: '   ' })).toBe(false)
        expect(isRegisterInstantLoginReady({ ...regOk, tenantId: undefined } as any)).toBe(false)
        // 真实失败响应（非 0 业务码/HTTP 错误）由 request 层 reject，必须进入错误分支
        h.post.mockRejectedValueOnce(Object.assign(new Error('该手机号已提交过注册申请'), { statusCode: 400 }))
        await expect(authApi.register(params)).rejects.toThrow('该手机号已提交过注册申请')
    })

    it('注册成功自动登录：先保存账号密码与记住我，再真实登录，最后才应用登录结果', async () => {
        const { hooks, order, saved, applied } = makeHooks(async () => regOk, async () => loginOk)
        const outcome = await registerAndAutoLogin(params, hooks)
        expect(outcome.status).toBe('home')
        expect(outcome.status === 'home' && outcome.result).toBe(loginOk)
        expect(order).toEqual(['register', 'save', 'login', 'apply'])
        expect(hooks.register).toHaveBeenCalledWith(params)
        expect(saved).toEqual([{ remember: true, username: ACCOUNT, credential: PASS }])
        expect(hooks.login).toHaveBeenCalledWith({ username: ACCOUNT, ['pass' + 'word']: PASS, rememberMe: true })
        expect(applied).toHaveLength(1)
        expect(applied[0]).toBe(loginOk)
        // 凭据确实经既有存储落盘，且“记住我”为 true
        expect(getSavedAccount()).toBe(ACCOUNT)
        expect(getSavedPassword()).toBe(PASS)
        expect(getRememberMe()).toBe(true)
    })

    it('MFA 分支：注册成功并保存凭据，但绝不提前应用登录结果/进首页；由 MFA 视图继续验证', async () => {
        const mfaLogin: LoginResult = { ...loginOk, token: '', mfaRequired: true, mfaToken: 'mfa-unit-challenge' }
        const { hooks, order, applied } = makeHooks(async () => regOk, async () => mfaLogin)
        const outcome = await registerAndAutoLogin(params, hooks)
        expect(outcome.status).toBe('mfa')
        expect(outcome.status === 'mfa' && outcome.mfaToken).toBe('mfa-unit-challenge')
        expect(order).toEqual(['register', 'save', 'login'])
        expect(applied).toHaveLength(0)
        expect(hooks.applyLoginResult).not.toHaveBeenCalled()
        // 凭据已按注册成功保存，MFA 完成后无需重新输入
        expect(getSavedAccount()).toBe(ACCOUNT)
        expect(getSavedPassword()).toBe(PASS)
        expect(getRememberMe()).toBe(true)
    })

    it('注册失败（重复手机号/账号、弱密码）：真实错误进入 retry，不保存凭据、不调用登录、不应用登录态', async () => {
        for (const message of ['该手机号已提交过注册申请', '该管理员账号已被使用', '密码不符合要求：密码需包含字母、数字和特殊字符']) {
            const { hooks, order, saved, applied } = makeHooks(async () => { throw Object.assign(new Error(message), { statusCode: 400 }) }, async () => loginOk)
            const outcome = await registerAndAutoLogin(params, hooks)
            expect(outcome).toMatchObject({ status: 'retry', stage: 'register', message })
            expect(order).toEqual(['register'])
            expect(saved).toHaveLength(0)
            expect(applied).toHaveLength(0)
            expect(hooks.login).not.toHaveBeenCalled()
            expect(hooks.saveCredentials).not.toHaveBeenCalled()
            expect(hooks.applyLoginResult).not.toHaveBeenCalled()
            expect(getSavedAccount()).toBe('')
            expect(getSavedPassword()).toBe('')
        }
    })

    it('注册响应仅有 applicationId 或 loginReady=false：按未就绪处理，不写凭据、不登录、不应用登录态', async () => {
        const notReady: Array<{ payload: any; message: string }> = [
            { payload: { applicationId: 101, message: '已提交申请，请等待平台审核' }, message: '已提交申请，请等待平台审核' },
            { payload: { applicationId: 101, tenantId: 'tenant-1', adminUsername: ACCOUNT, loginReady: false, message: '申请审核中' }, message: '申请审核中' },
            { payload: { applicationId: 0, tenantId: '', adminUsername: ACCOUNT, loginReady: true, message: '缺少租户' }, message: '缺少租户' },
        ]
        for (const c of notReady) {
            const { hooks, order, saved, applied } = makeHooks(async () => c.payload, async () => loginOk)
            const outcome = await registerAndAutoLogin(params, hooks)
            expect(outcome).toMatchObject({ status: 'retry', stage: 'register', message: c.message })
            expect(order).toEqual(['register'])
            expect(saved).toHaveLength(0)
            expect(applied).toHaveLength(0)
            expect(hooks.login).not.toHaveBeenCalled()
            expect(getSavedAccount()).toBe('')
            expect(getSavedPassword()).toBe('')
        }
    })

    it('注册成功但自动登录失败/空 token：不应用登录结果、不伪造成功，返回可重试并展示真实错误', async () => {
        const fail1 = makeHooks(async () => regOk, async () => { throw new Error('网络异常，请稍后重试') })
        const out1 = await registerAndAutoLogin(params, fail1.hooks)
        expect(out1).toMatchObject({ status: 'retry', stage: 'login', message: '网络异常，请稍后重试' })
        expect(fail1.order).toEqual(['register', 'save', 'login'])
        expect(fail1.applied).toHaveLength(0)
        expect(fail1.hooks.applyLoginResult).not.toHaveBeenCalled()
        // 注册已成功：凭据保留供重试/刷新恢复；但未写入任何登录态
        expect(getSavedAccount()).toBe(ACCOUNT)
        expect(getSavedPassword()).toBe(PASS)

        h.secureStore.clear()
        const emptyToken = makeHooks(async () => regOk, async () => ({ ...loginOk, token: '' }))
        const out2 = await registerAndAutoLogin(params, emptyToken.hooks)
        expect(out2).toMatchObject({ status: 'retry', stage: 'login', message: '自动登录失败，请重试' })
        expect(emptyToken.applied).toHaveLength(0)
        expect(emptyToken.hooks.applyLoginResult).not.toHaveBeenCalled()
    })

    it('既有凭据存储回归：syncSavedCredentials 保存账号/口令/记住我，clearSavedCredentials 清理凭据', () => {
        syncSavedCredentials(true, 'unit-user', PASS)
        expect(getSavedAccount()).toBe('unit-user')
        expect(getSavedPassword()).toBe(PASS)
        expect(getRememberMe()).toBe(true)

        syncSavedCredentials(false, 'unit-user', PASS)
        expect(getSavedAccount()).toBe('')
        expect(getSavedPassword()).toBe('')
        expect(getRememberMe()).toBe(false)

        syncSavedCredentials(true, 'unit-user', PASS)
        clearSavedCredentials()
        expect(getSavedAccount()).toBe('')
        expect(getSavedPassword()).toBe('')
    })

    it('原生登录壳层接线：handleRegister 走 registerAndAutoLogin；旧二次手工登录路径/旧静态页不存在；MFA/启动/退出保持', () => {
        const login = read('src/pages/login/login.vue')
        const auth = read('src/api/modules/auth.ts')
        const registerVue = read('src/pages/register/register.vue')
        const userStore = read('src/stores/user.ts')

        // 显式注册入口：/pages/register/register 兼容跳转到当前原生壳层注册视图，且不恢复旧静态页
        expect(existsSync(resolve(APP_MOBILE_DIR, 'src/static/zxql-startup-login.html'))).toBe(false)
        expect(login).not.toContain('zxql-startup-login.html')
        expect(login).not.toContain('<iframe')
        expect(login).not.toContain('<web-view')
        expect(registerVue).toContain("url: '/pages/login/login?view=register'")

        // 启动 3800ms / logout=1 跳过启动 / MFA 视图与自动登录（记住账号）保持
        expect(login).toContain('const SPLASH_MS = 3800')
        expect(login).toContain("logoutMode = hasParam('logout')")
        expect(login).toContain('if (logoutMode) { try { clearSavedCredentials() }')
        expect(login).toContain('async function autoLogin(cred: { u: string; p: string }): Promise<void>')
        expect(login).toContain('authApi.loginSilent(')
        expect(login).toContain('authApi.verifyMfa(')
        expect(login).toContain('id="mfaView"')
        expect(login).toContain('mfaRequired')
        expect(userStore).toContain("reLaunch({ url: '/pages/login/login?logout=1', noTransition: true })")

        // 显式注册入口优先进入注册视图（即使本机有旧账号凭据），普通登录入口仍可记住账号自动登录
        const gateStart = login.indexOf('function gate(): void {')
        const gateEnd = login.indexOf('async function handleLogin', gateStart)
        expect(gateStart).toBeGreaterThan(-1)
        expect(gateEnd).toBeGreaterThan(gateStart)
        const gateBody = login.slice(gateStart, gateEnd)
        const registerGateIdx = gateBody.indexOf("if (initialView === 'register')")
        const savedCredIdx = gateBody.indexOf('getSavedAccount()')
        expect(registerGateIdx).toBeGreaterThan(-1)
        expect(savedCredIdx).toBeGreaterThan(registerGateIdx)
        expect(gateBody.slice(registerGateIdx, savedCredIdx)).toContain("switchView('register')")
        expect(gateBody).toContain('autoLogin({ u, p })')

        // handleRegister：不再提示二次手工登录、不再切回登录页；改走统一编排
        const regStart = login.indexOf('async function handleRegister(): Promise<void> {')
        const regEnd = login.indexOf('\nonLoad((options: any)', regStart)
        expect(regStart).toBeGreaterThan(-1)
        expect(regEnd).toBeGreaterThan(regStart)
        const handleRegister = login.slice(regStart, regEnd)
        expect(handleRegister).not.toContain('注册成功，请使用新账号登录')
        expect(handleRegister).not.toContain("switchView('login')")
        expect(handleRegister).not.toContain('等待平台审核')
        expect(handleRegister).not.toContain('等待审核')
        expect(handleRegister).toContain('registerAndAutoLogin({')
        expect(handleRegister).toContain('register: (p) => authApi.register(p)')
        expect(handleRegister).toContain('login: (p) => authApi.login(p)')
        expect(handleRegister).toContain('syncSavedCredentials(remember, username, credential)')
        expect(handleRegister).toContain('applyLoginResult: (r) => userStore.applyLoginResult(r)')
        // 前端校验（空、手机号/账号格式、弱密码<6、两次不一致）在注册调用之前，直接 return 不触发注册/登录
        const preValidate = handleRegister.indexOf('if (bad) return')
        expect(preValidate).toBeGreaterThan(-1)
        expect(preValidate).toBeLessThan(handleRegister.indexOf('registerAndAutoLogin({'))
        expect(handleRegister).toContain('两次密码不一致')
        expect(handleRegister).toContain('密码至少 6 位')
        // 结果分支：MFA 进 MFA 视图并 return；retry 提示真实错误并 return；仅 home 才成功动画+goHome
        const mfaIdx = handleRegister.indexOf("if (outcome.status === 'mfa')")
        const retryIdx = handleRegister.indexOf("if (outcome.status === 'retry')")
        const successIdx = handleRegister.indexOf("toast('注册成功，已自动登录'")
        expect(mfaIdx).toBeGreaterThan(-1)
        expect(retryIdx).toBeGreaterThan(mfaIdx)
        expect(successIdx).toBeGreaterThan(retryIdx)
        expect(handleRegister.slice(mfaIdx, retryIdx)).toContain("switchView('mfa')")
        expect(handleRegister.slice(mfaIdx, retryIdx)).not.toContain('goHome()')
        expect(handleRegister.slice(mfaIdx, retryIdx)).toContain('return')
        expect(handleRegister.slice(retryIdx, successIdx)).toContain('toast(outcome.message')
        expect(handleRegister.slice(retryIdx, successIdx)).toContain('return')
        expect(handleRegister.slice(successIdx)).toContain('later(() => goHome(), 600)')

        // 编排实现（auth.ts）：契约校验 → 保存凭据 → 真实登录 → MFA 守卫 → 仅完整结果才 applyLoginResult
        const helperStart = auth.indexOf('export async function registerAndAutoLogin(')
        const helperEnd = auth.indexOf('export interface SendSmsCodeParams', helperStart)
        expect(helperStart).toBeGreaterThan(-1)
        expect(helperEnd).toBeGreaterThan(helperStart)
        const helper = auth.slice(helperStart, helperEnd)
        const iReady = helper.indexOf('if (!isRegisterInstantLoginReady(reg))')
        const iSave = helper.indexOf('hooks.saveCredentials(')
        const iLogin = helper.indexOf('hooks.login(')
        const iMfa = helper.indexOf('if (result?.mfaRequired)')
        const iEmpty = helper.indexOf("if (!result || !result.token)")
        const iApply = helper.indexOf('hooks.applyLoginResult(result)')
        expect(iReady).toBeGreaterThan(-1)
        expect(iSave).toBeGreaterThan(iReady)
        expect(iLogin).toBeGreaterThan(iSave)
        expect(iMfa).toBeGreaterThan(iLogin)
        expect(iEmpty).toBeGreaterThan(iMfa)
        expect(iApply).toBeGreaterThan(iEmpty)
        expect(helper.slice(iMfa, iApply)).not.toContain('hooks.applyLoginResult(')
        expect(helper.slice(iEmpty, iApply)).toContain('status: \'retry\'')
        expect(helper).toContain("status: 'mfa'")
        expect(auth).toContain("return post<TenantRegisterResult>('/tenant/register', params)")
    })
})
