/**
 * 原生底座 · 安全存储统一入口（MS-MOB-NATIVE-FOUNDATION-01）
 *
 * 现状：`src/api/storage.ts` 已对 5 个敏感 key 做 AES-256-GCM 加密并安装 uni 拦截器。
 * 本文件不改加密实现，只收口"访问边界"：
 *  - 固定 5 个敏感 key 与其 enc_ 镜像键清单（供诊断/证据/单测核对）；
 *  - 登录态摘要只暴露"是否存在"，不返回原始 token/口令；
 *  - 写入/清空登录态走既有 storage API，保证仍写入加密镜像、不新增明文落盘路径。
 */
import {
    migrateFromPlainStorage,
    getToken,
    setToken,
    removeToken,
    getUser,
    setUser,
    removeUser,
    getTenant,
    setTenant,
    removeTenant,
    getCsrfToken,
    setCsrfToken,
    removeCsrfToken,
    getRememberMe,
    setRememberMe,
    clearSavedCredentials,
    type UserInfo,
    type TenantInfo
} from '@/api/storage'

/** 5 个敏感 key（与 src/api/storage.ts SENSITIVE_KEYS 同值；本清单仅做对外只读契约） */
export const SENSITIVE_STORAGE_KEYS = {
    TOKEN: 'merchant_token',
    USER: 'merchant_user',
    TENANT: 'merchant_tenant',
    TENANT_ID: 'merchant_tenant_id',
    CSRF_TOKEN: 'merchant_csrf_token'
} as const

export type SensitiveStorageKey = (typeof SENSITIVE_STORAGE_KEYS)[keyof typeof SENSITIVE_STORAGE_KEYS]

/** 加密镜像键前缀（storage.ts 内 setSecureStorage 写入 `enc_<key>`） */
export const SENSITIVE_STORAGE_MIRROR_PREFIX = 'enc_'

export function isSensitiveStorageKey(key: string): key is SensitiveStorageKey {
    return (Object.values(SENSITIVE_STORAGE_KEYS) as string[]).includes(key)
}

export function sensitiveStorageMirrorKey(key: SensitiveStorageKey): string {
    return `${SENSITIVE_STORAGE_MIRROR_PREFIX}${key}`
}

export function listSecureSensitiveKeyInventory(): Array<{ key: SensitiveStorageKey; mirrorKey: string }> {
    return (Object.values(SENSITIVE_STORAGE_KEYS) as SensitiveStorageKey[]).map((key) => ({
        key,
        mirrorKey: sensitiveStorageMirrorKey(key)
    }))
}

/** 登录态摘要：只回答存在性/勾选态，不泄漏 token、口令或用户明细 */
export interface SecureSessionSummary {
    tokenPresent: boolean
    userPresent: boolean
    tenantPresent: boolean
    tenantIdPresent: boolean
    csrfPresent: boolean
    rememberMe: boolean
}

export function readSecureSessionSummary(): SecureSessionSummary {
    return {
        tokenPresent: Boolean(getToken()),
        userPresent: Boolean(getUser()),
        tenantPresent: Boolean(getTenant()),
        tenantIdPresent: Boolean(uni.getStorageSync(SENSITIVE_STORAGE_KEYS.TENANT_ID)),
        csrfPresent: Boolean(getCsrfToken()),
        rememberMe: getRememberMe()
    }
}

export interface SecureSessionInput {
    token: string
    user: UserInfo
    tenant: TenantInfo
    csrfToken?: string
    rememberMe?: boolean
}

/** 写入完整登录态（全部走 storage.ts 加密 API，不直接 setStorageSync 敏感 key） */
export function writeSecureSession(input: SecureSessionInput): void {
    setToken(input.token)
    setUser(input.user)
    setTenant(input.tenant)
    if (input.csrfToken) setCsrfToken(input.csrfToken)
    else removeCsrfToken()
    if (typeof input.rememberMe === 'boolean') setRememberMe(input.rememberMe)
}

/** 清理完整登录态（token/user/tenant/tenant_id/csrf + 已记住账号口令） */
export function clearSecureSession(): void {
    removeToken()
    removeUser()
    removeTenant()
    removeCsrfToken()
    clearSavedCredentials()
}

/** 旧明文 → 加密镜像迁移（幂等，可安全重复调用） */
export function migrateLegacySensitiveStorage(): void {
    migrateFromPlainStorage()
}

/**
 * 判定一次存储写入是否踩到敏感 key 明文边界。
 * 原生业务代码不得直接 `uni.setStorageSync` 敏感 key；命中即返回该 key 供调用方失败关闭。
 */
export function findPlaintextSensitiveWrite(key: string): SensitiveStorageKey | null {
    return isSensitiveStorageKey(key) ? key : null
}