import { sysConfigApi } from '@/api/modules/sys-config'

/** 业务规则配置 key（与系统设置页一一对应） */
export const BUSINESS_SETTING_KEYS = {
  priceBelowCostWarning: 'price_below_cost_warning',
  allowNegativeStockSale: 'allow_negative_stock_sale',
  priceDecimalPlaces: 'price_decimal_places',
  quantityDecimalPlaces: 'quantity_decimal_places',
} as const

let cache: Record<string, string> | null = null
let loading: Promise<Record<string, string>> | null = null
const STORAGE_KEY = ['zx', 'business', 'settings', 'v1'].join('_')

function readLocalCache(): Record<string, string> {
  try {
    const raw = uni.getStorageSync(STORAGE_KEY)
    return raw && typeof raw === 'object' ? raw as Record<string, string> : {}
  } catch {
    return {}
  }
}

function writeLocalCache(values: Record<string, string>) {
  try {
    uni.setStorageSync(STORAGE_KEY, values)
  } catch {
    // 本地缓存失败不阻断业务
  }
}

/** 读取全部业务配置；同一页面生命周期内复用，保存设置后调用 clear 让下次重新拉取 */
export async function loadBusinessSettings(force = false): Promise<Record<string, string>> {
  if (!force && cache) return cache
  if (!force && loading) return loading
  loading = sysConfigApi.getAll()
    .then((result) => {
      const map: Record<string, string> = {}
      const rows = result?.all ?? []
      rows.forEach((row) => {
        if (row?.configKey) map[row.configKey] = row.configValue ?? ''
      })
      // 接口无配置时使用本机上次保存值，避免开发/离线环境丢失设置
      const merged = Object.keys(map).length > 0 ? map : readLocalCache()
      cache = merged
      writeLocalCache(merged)
      return merged
    })
    .catch(() => {
      cache = {}
      return cache
    })
    .finally(() => {
      loading = null
    })
  return loading
}

export function clearBusinessSettingsCache() {
  cache = null
  try { uni.removeStorageSync(STORAGE_KEY) } catch { /* ignore */ }
}

/** 设置页保存成功后同步内存缓存，后续页面立即按新规则执行 */
export function mergeBusinessSettingsCache(values: Record<string, string>) {
  cache = { ...(cache || readLocalCache()), ...values }
  writeLocalCache(cache)
}

export function isSettingOn(
  settings: Record<string, string>,
  key: string,
  fallback = false,
): boolean {
  const value = settings[key]
  if (value == null || value === '') return fallback
  return value === '1' || value === 'true'
}

export function decimalPlacesSetting(
  settings: Record<string, string>,
  key: string,
  fallback = 0,
): number {
  const value = Number(settings[key])
  if (!Number.isFinite(value)) return fallback
  return Math.max(0, Math.min(4, Math.round(value)))
}

export function formatByDecimalPlaces(value: number | string | null | undefined, places: number): string {
  const n = Number(value ?? 0)
  return (Number.isFinite(n) ? n : 0).toFixed(Math.max(0, Math.min(4, places)))
}

/** 金额展示：设置值作为最大小数位，自动去掉末尾 0 */
export function formatPriceAuto(value: number | string | null | undefined, places: number): string {
  const n = Number(value ?? 0)
  return (Number.isFinite(n) ? n : 0).toLocaleString('zh-CN', {
    minimumFractionDigits: 0,
    maximumFractionDigits: Math.max(0, Math.min(4, places)),
  })
}
