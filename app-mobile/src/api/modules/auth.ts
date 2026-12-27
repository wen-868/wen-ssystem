import { get, post, request } from '../request'

/**
 * 演示凭据（**唯一出处**）
 *
 * 口径同工作台单 C6-9：一键「演示登录」会把这两个值明文填入表单并自动提交，
 * 用户零输入、零二次点击。值来自构建期环境变量 VITE_DEMO_ACCOUNT / VITE_DEMO_PASSWORD
 * （见 app-mobile/.env.example，注明"演示账号，可替换"）；未配置时回退到默认值。
 *
 * ⚠️ 禁止在页面/组件里再写字面量——凭据只能从这里出。
 */
export const DEMO_ACCOUNT: string =
  (import.meta.env?.VITE_DEMO_ACCOUNT as string | undefined) || 'admin'
export const DEMO_PASSWORD: string =
  (import.meta.env?.VITE_DEMO_PASSWORD as string | undefined) || 'admin@2026'

export interface LoginParams {
  username: string
  password: string
  /**
   * 「记住我」（S3-161，消费后端单 S3-160）
   * - true  ⇒ 后端下发长效 token（目标 30 天），本端同时记住账号口令
   * - false / 不传 ⇒ 维持现状（商家端 JWT 4h）
   * ⚠️ 后端未落地该参数前，多带一个字段不影响既有逻辑（未知字段被忽略）。
   */
  rememberMe?: boolean
}

export interface LoginResult {
  token: string
  /** CSRF 防护令牌（后端 R52-01 登录接口下发，写操作需注入 x-csrf-token header） */
  csrfToken: string
  user: {
    id: number
    username: string
    realName: string
    avatar?: string
    roles: string[]
    storeId?: number
    tenantId: string
    permissions?: string[]
  }
  /** 双因素认证：账号启用 MFA 时，第一步登录仅返回挑战令牌 */
  mfaRequired?: boolean
  mfaToken?: string
}

export interface ProfileResult {
  id: number
  username?: string
  realName?: string
  avatar?: string
  email?: string
  phone?: string
  roles: string[]
  storeId?: number
  storeName?: string
  name?: string
  tenantId?: string
  /**
   * 权限码集合（S3-203 起后端 `/admin/auth/me` 与登录接口**同源下发** `t_sys_role.permissions`）
   * 用途：手机端入口权限门判定（S3-230）——判定实现见 `config/permission-gates.ts`。
   * 缺省（老版本本地缓存）表示"未取到"，入口门按"放行"处理，不把整端入口藏空。
   */
  permissions?: string[]
  /** CSRF 防护令牌（getMe 接口同步返回，供前端刷新页面后恢复） */
  csrfToken?: string
}

export interface TenantRegisterParams {
  companyName: string
  contactPerson: string
  contactMobile: string
  adminUsername: string
  adminPassword: string
  adminRealName: string
  contactEmail?: string
  address?: string
}

/** 真实 /api/tenant/register 注册即开通响应契约（REGISTER-LOGIN-FIX-01） */
export interface TenantRegisterResult {
  applicationId: number
  tenantId: string
  adminUsername: string
  loginReady: boolean
  message: string
}

/**
 * 注册即开通契约判定：只有后端明确 loginReady===true 且返回有效 tenantId 时才允许自动登录。
 * 不得以 applicationId 是否存在冒充注册成功（旧申请制/失败响应也可能带 applicationId）。
 */
export function isRegisterInstantLoginReady(result: Partial<TenantRegisterResult> | null | undefined): boolean {
  if (!result) return false
  return result.loginReady === true && typeof result.tenantId === 'string' && result.tenantId.trim().length > 0
}

export interface RegisterAutoLoginHooks {
  register: (params: TenantRegisterParams) => Promise<TenantRegisterResult>
  login: (params: LoginParams) => Promise<LoginResult>
  /** 既有凭据存储：保存账号 / 密码 /「记住我」勾选态 */
  saveCredentials: (rememberMe: boolean, username: string, password: string) => void
  /** 只在拿到完整登录结果（非 MFA、token 非空）后调用 */
  applyLoginResult: (result: LoginResult) => void
}

export type RegisterAutoLoginOutcome =
  | { status: 'home'; result: LoginResult; register: TenantRegisterResult }
  | { status: 'mfa'; mfaToken: string; register: TenantRegisterResult }
  | { status: 'retry'; stage: 'register' | 'login'; message: string; register?: TenantRegisterResult }

/**
 * 注册 → 保存账号密码与「记住我」→ 立即真实登录 → 应用登录结果。
 *  - 注册异常 / 契约不满足：不写凭据、不调登录、不写登录态；
 *  - 注册成功：先经既有凭据存储保存账号密码与记住我，再立即调用真实登录；
 *  - MFA：凭据已保存，但不提前应用登录结果 / 不进首页，交由 MFA 视图继续验证；
 *  - 自动登录失败 / 空 token：不应用登录结果，返回 retry 并展示真实错误（可重试）。
 */
export async function registerAndAutoLogin(
  params: TenantRegisterParams,
  hooks: RegisterAutoLoginHooks,
  options: { rememberMe?: boolean } = {},
): Promise<RegisterAutoLoginOutcome> {
  const rememberMe = options.rememberMe !== false
  let reg: TenantRegisterResult
  try {
    reg = await hooks.register(params)
  } catch (err: any) {
    return { status: 'retry', stage: 'register', message: String(err?.message || '注册失败，请稍后重试') }
  }
  if (!isRegisterInstantLoginReady(reg)) {
    return {
      status: 'retry',
      stage: 'register',
      message: String(reg?.message || '注册未完成，请稍后重试'),
      register: reg,
    }
  }
  const username = String(reg.adminUsername || params.adminUsername || '').trim()
  const password = params.adminPassword
  hooks.saveCredentials(rememberMe, username, password)
  let result: LoginResult
  try {
    result = await hooks.login({ username, password, rememberMe })
  } catch (err: any) {
    return { status: 'retry', stage: 'login', message: String(err?.message || '自动登录失败，请重试'), register: reg }
  }
  if (result?.mfaRequired) {
    return { status: 'mfa', mfaToken: result.mfaToken || '', register: reg }
  }
  if (!result || !result.token) {
    return { status: 'retry', stage: 'login', message: '自动登录失败，请重试', register: reg }
  }
  hooks.applyLoginResult(result)
  return { status: 'home', result, register: reg }
}

export interface SendSmsCodeParams {
  mobile: string
  tenantId?: string
}

const authApi = {
  /** 登录（商户端store端点） */
  login(params: LoginParams): Promise<LoginResult> {
    return post('/store/auth/login', params)
  },

  /**
   * 演示登录用的密码登录（silent：出错不弹后端 toast）
   *
   * 与 login() 同一后端 controller（server.ts 中 /api/store/auth/login 与 /api/admin/auth/login
   * 均指向 authController.login）。演示场景要自行判断"锁定"并降级免密通道，
   * 若沿用非 silent 通道，用户会先收到一条"账号已锁定"toast、再收到"演示通道已接管"，
   * 两条提示互相打架，故这里静默，由页面统一提示。
   */
  loginSilent(params: LoginParams): Promise<LoginResult> {
    return request<LoginResult>({ url: '/store/auth/login', method: 'POST', data: params, silent: true })
  },

  /** 免密演示通道（降级兜底）：自动建号、幂等绑超管、被锁定/禁用自动恢复 */
  demoLogin(): Promise<LoginResult> {
    return post('/admin/auth/demo-login')
  },

  /** 获取当前用户信息（统一 JWT，复用 /admin/auth/me；原 /store/me 后端无此路由，登录态拉取会 404 踢回登录页） */
  getProfile(): Promise<ProfileResult> {
    return get('/admin/auth/me')
  },

  /** 修改密码（暂用admin端点，若后端补齐store端点后替换） */
  changePassword(oldPassword: string, newPassword: string): Promise<void> {
    return post('/admin/auth/change-password', { oldPassword, newPassword })
  },

  /** 发送注册短信验证码 */
  sendSmsCode(params: SendSmsCodeParams): Promise<any> {
    return post('/store/members/sms-code', params)
  },

  /** 双因素认证：登录二次验证（MFA 挑战令牌 + 动态码 → 完整登录结果） */
  verifyMfa(mfaToken: string, code: string): Promise<LoginResult> {
    return post('/admin/auth/mfa/verify', { mfaToken, code })
  },

  /** 获取当前用户 MFA 状态 */
  getMfaStatus(): Promise<{ enabled: boolean; hasSecret: boolean }> {
    return get('/admin/auth/mfa/status')
  },

  /** 发起 MFA 绑定（返回 secret 与 otpauth 地址） */
  setupMfa(): Promise<{ secret: string; otpauthUrl: string; enabled: boolean }> {
    return post('/admin/auth/mfa/setup', {})
  },

  /** 确认 MFA 绑定 */
  confirmMfa(code: string): Promise<{ enabled: boolean }> {
    return post('/admin/auth/mfa/confirm', { code })
  },

  /** 关闭 MFA */
  disableMfa(code: string): Promise<{ enabled: boolean }> {
    return post('/admin/auth/mfa/disable', { code })
  },

  /** 租户注册即开通（真实 /api/tenant/register）；响应含 loginReady 等契约字段 */
  register(params: TenantRegisterParams): Promise<TenantRegisterResult> {
    return post<TenantRegisterResult>('/tenant/register', params)
  }
}

export { authApi }
