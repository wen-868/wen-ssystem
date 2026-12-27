/**
 * MS-MOB-CUSTOMER-REGISTER-TRIAL-PRELAUNCH-FIX-01 · R2 个人中心非关键门店配置失败降级回归
 *
 * 背景：隔离后端 GET /api/admin/instant-retail/shop-config 因 t_retail_shop_config 缺少 store_id
 * 返回 500「服务器内部错误」，个人中心此前把该原始报错直接渲染成整页错误条，误导用户以为账号不可用。
 * 本 spec 锁定：
 *  - 失败文案不透出底层 500 原文，明确不影响账号信息与退出登录，并保留重试；
 *  - 账号卡（userStore.user）与退出登录不被错误态包裹/条件化，核心功能独立可用；
 *  - 营业时间读取成功才展示真实状态，失败时显示「状态未知」而不是伪造「休息中」；
 *  - 仍调用真实接口读取，不使用静态假配置。
 */
import { describe, it, expect, vi } from 'vitest'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'

vi.mock('@/api/request', () => ({ get: vi.fn(), post: vi.fn(), put: vi.fn() }))

import { retailShopConfigNotice } from '../src/api/modules/retail-shop'

const APP_MOBILE_DIR = resolve(__dirname, '..')
const read = (rel: string): string => readFileSync(resolve(APP_MOBILE_DIR, rel), 'utf8')
const PROFILE = 'src/pages/profile/profile.vue'

describe('发布前修复 R2 · 个人中心非关键门店配置失败时的安全降级', () => {
    it('失败提示不透出底层 500「服务器内部错误」，明确账号信息与退出登录不受影响', () => {
        const cases: unknown[] = [
            new Error('服务器内部错误'),
            new Error('Request failed: 500 服务器内部错误'),
            new Error('403 无权限'),
            new Error('请求超时 timeout'),
            '服务器内部错误',
        ]
        for (const raw of cases) {
            const notice = retailShopConfigNotice(raw)
            expect(notice).not.toContain('服务器内部错误')
            expect(notice).toContain('不影响账号信息与退出登录')
        }
        expect(retailShopConfigNotice(new Error('服务器内部错误'))).toBe('门店营业配置暂时无法读取，不影响账号信息与退出登录')
    })

    it('账号卡与退出登录不被错误态包裹或条件化：非阻断提示只占自己的提示条', () => {
        const src = read(PROFILE)
        const template = src.slice(src.indexOf('<template>'), src.lastIndexOf('</template>'))
        expect(template).toContain('{{ profileErrorText }}')
        expect(template).not.toContain('{{ profileLoadError')
        expect(src).toContain('@tap="retryProfile"')
        expect(template).toContain('profileLoading')

        const errIdx = template.indexOf('v-else-if="profileLoadError"')
        const cardIdx = template.indexOf('prof-card prof-card--account')
        const logoutIdx = template.indexOf('class="logout-btn"')
        expect(errIdx).toBeGreaterThan(-1)
        expect(cardIdx).toBeGreaterThan(errIdx)
        expect(logoutIdx).toBeGreaterThan(cardIdx)
        // 错误态只控制自己的 .prof-state 提示条；账号卡与退出区块不依赖 profileLoadError
        const afterError = template.slice(template.indexOf('v-else-if="profileLoadError"'), cardIdx)
        expect(afterError).toContain('</view>')
        const accountBlock = template.slice(cardIdx, logoutIdx)
        expect(accountBlock).not.toContain('profileLoadError')
        const logoutBlock = template.slice(logoutIdx)
        expect(logoutBlock).not.toContain('profileLoadError')

        // 账号信息来自本地登录态（核心信息独立于门店扩展配置）
        expect(src).toContain('userStore.user?.realName || userStore.user?.name')
        // 退出登录仍走 userStore.logout()，未被任何配置失败条件拦截
        const logoutFn = src.slice(src.indexOf('function handleLogout()'))
        expect(logoutFn.slice(0, logoutFn.indexOf('\n}'))).toContain('userStore.logout()')
        expect(logoutFn.slice(0, logoutFn.indexOf('\n}'))).not.toContain('profileLoadError')
    })

    it('营业时间读取成功才展示真实状态；失败显示「状态未知」而非伪造「休息中」；仍走真实接口', () => {
        const src = read(PROFILE)
        expect(src).toContain('const businessHoursKnown = ref(false)')
        expect(src).toContain("if (!businessHoursKnown.value) return profileLoading.value ? '加载中' : '状态未知'")
        expect(src).toMatch(/if \(config\) \{\s*businessHours\.value = config\.businessHours \|\| ''\s*businessHoursKnown\.value = true/)
        expect(src).toMatch(/else \{\s*businessHours\.value = ''\s*businessHoursKnown\.value = false/)
        // 真实接口读取，不是静态假配置；非关键配置走 silent 读取，失败不弹全局原始「服务器内部错误」toast
        expect(src).toContain('retailShopApi.get({ silent: true })')
        expect(src).toContain('sysConfigApi.getTenantInfo({ silent: true })')
        expect(src).toContain('retailShopConfigNotice(profileLoadError.value)')
        const retail = read('src/api/modules/retail-shop.ts')
        const sys = read('src/api/modules/sys-config.ts')
        expect(retail).toContain("get('/admin/instant-retail/shop-config', undefined, options.silent ? { silent: true } : undefined)")
        expect(sys).toContain("get('/admin/sys-config/tenant-info', undefined, options.silent ? { silent: true } : undefined)")
    })
})
