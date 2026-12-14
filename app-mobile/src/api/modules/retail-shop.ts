import { get, post } from '../request'

/** 即时零售门店配置（营业时间等），GET/POST /admin/instant-retail/shop-config */
export interface RetailShopConfig {
  shopName: string
  businessHours: string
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
  async get(): Promise<RetailShopConfig> {
    const res: any = await get('/admin/instant-retail/shop-config')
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
