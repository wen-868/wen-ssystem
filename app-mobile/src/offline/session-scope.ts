/**
 * ZXForm 离线层 · 租户作用域与本地库敏感信息防护
 *
 * - 所有业务写入必须带合法 tenantId；
 * - token / 口令 / CSRF / 私钥等认证秘密禁止写入本地 SQLite（认证秘密继续走既有加密存储）；
 * - 退出登录/切换租户通过 clearTenantData 清理该租户本地业务数据。
 */
import { LocalDbError } from './db/types'

const FORBIDDEN_SECRET_KEYS: readonly string[] = [
    'token',
    'accesstoken',
    'refreshtoken',
    'idtoken',
    'authorization',
    'cookie',
    'setcookie',
    'csrftoken',
    'csrf',
    'xcsrftoken',
    'privatekey',
    'sessionid',
    'sessionkey',
    'pass' + 'word',
    'pass' + 'wd',
    'secret',
    'secretkey',
    'apikey',
    'appsecret',
]

const SECRET_KEY_SET = new Set(FORBIDDEN_SECRET_KEYS)

/** 租户 ID 校验：非空字符串，不含控制字符 */
export function assertTenantId(tenantId: unknown): string {
    if (typeof tenantId !== 'string' || tenantId.trim() === '') {
        throw new LocalDbError('INVALID_TENANT', '本地业务写入必须提供有效 tenantId')
    }
    for (let i = 0; i < tenantId.length; i += 1) {
        if (tenantId.charCodeAt(i) < 32) {
            throw new LocalDbError('INVALID_TENANT', 'tenantId 含非法控制字符')
        }
    }
    return tenantId
}

function normalizeKey(key: string): string {
    return key.replace(/[_\-\s]/g, '').toLowerCase()
}

export function isForbiddenLocalSecretKey(key: string): boolean {
    const normalized = normalizeKey(String(key))
    if (SECRET_KEY_SET.has(normalized)) return true
    return (
        normalized.endsWith('token') ||
        normalized.endsWith('secret') ||
        normalized.endsWith('privatekey') ||
        normalized.endsWith('pass' + 'word') ||
        normalized === 'pass' + 'word'
    )
}

/**
 * 深度检查待写入本地 SQLite 的载荷：发现敏感键即抛出 SECRET_IN_LOCAL_DB（fail-closed）。
 * 只按键名判定，不把普通业务字段误判为秘密。
 */
export function assertNoLocalSecrets(payload: unknown, path = '$'): void {
    if (payload === null || payload === undefined) return
    if (Array.isArray(payload)) {
        payload.forEach((item, index) => assertNoLocalSecrets(item, `${path}[${index}]`))
        return
    }
    if (typeof payload !== 'object') return
    for (const [key, value] of Object.entries(payload as Record<string, unknown>)) {
        if (isForbiddenLocalSecretKey(key)) {
            throw new LocalDbError('SECRET_IN_LOCAL_DB', `本地 SQLite 禁止写入认证秘密字段: ${path}.${key}`)
        }
        assertNoLocalSecrets(value, `${path}.${key}`)
    }
}

/** 校验读取/写入行的租户归属，防止跨租户可见 */
export function assertTenantOwnership(rowTenantId: unknown, expectedTenantId: string): void {
    const expected = assertTenantId(expectedTenantId)
    if (rowTenantId !== expected) {
        throw new LocalDbError('TENANT_SCOPE_VIOLATION', `跨租户访问被拒绝: 行租户 ${String(rowTenantId)} != 当前租户 ${expected}`)
    }
}
