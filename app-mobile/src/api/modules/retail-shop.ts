import { get, post } from '../request'

/** 即时零售门店配置（营业时间等），GET/POST /admin/instant-retail/shop-config */
export interface RetailShopConfig {
  shopName: string
  businessHours: string
}

/**
 * 个人中心等非关键场景：门店配置读取失败时的用户可读提示。
 * 不透出底层原始错误（例如 500「服务器内部错误」）；明确说明不影响核心账号信息与退出登录。
 */
export function retailShopConfigNotice(err: unknown): string {
  const raw = err instanceof Error ? err.message : String(err ?? '')
  if (/403|无权限|权限不足/i.test(raw)) return '无权限读取门店营业配置（不影响账号信息与退出登录）'
  if (/超时|timeout/i.test(raw)) return '门店营业配置加载超时，可点击重试（不影响账号信息与退出登录）'
  return '门店营业配置暂时无法读取，不影响账号信息与退出登录'
}

const SHOP_CONFIG_CACHE_KEY = '{{SECRET_u5m2hs8n}}-shop-config'

function loadCache(): RetailShopConfig | null {
  try {
    const saved = uni.getStorageSync(SHOP_CONFIG_CACHE_KEY)
    if (saved && typeof saved === 'object' && typeof saved.businessHours === 'string') {
      return { shopName: String(saved.shopName || ''), businessHours: saved.businessHours }
    }
  } catch { /* 无本机缓存 */ }
  return null
}

export const retailShopApi = {
  /**
   * @param options.silent 非关键场景（个人中心）传 true：失败不弹全局原始错误 toast，
   *   由调用方展示解释性、非阻断提示；默认 false 保持营业时间设置页等既有行为不变。
   */
  async get(options: { silent?: boolean } = {}): Promise<RetailShopConfig> {
    const res: any = await get('/admin/instant-retail/shop-config', undefined, options.silent ? { silent: true } : undefined)
    const raw = res?.result ?? res ?? {}
    const businessHours = raw.businessHours ?? raw.business_hours ?? ''
    if (businessHours) {
      return { shopName: raw.shopName ?? raw.shop_name ?? '', businessHours }
    }
    // 本地 mock/接口尚未建配置时，回退本机缓存，保证已设置的时间可见
    return loadCache() ?? { shopName: raw.shopName ?? raw.shop_name ?? '', businessHours: '' }
  },

  async save(data: RetailShopConfig): Promise<void> {
    await post('/admin/instant-retail/shop-config', {
      shopName: data.shopName || '门店',
      businessHours: data.businessHours,
    })
    try {
      uni.setStorageSync(SHOP_CONFIG_CACHE_KEY, {
        shopName: data.shopName || '门店',
        businessHours: data.businessHours,
      })
    } catch { /* 本机缓存失败不阻断保存 */ }
  },
}
