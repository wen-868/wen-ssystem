import { reactive } from 'vue'
import { sysConfigApi } from '@/api/modules/sys-config'
import { hybridCall, isHybridActive } from './hybrid-runtime'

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
const NATIVE_DECIMAL_CACHE_KEY = 'zx.native.business.settings.v1'

/** 混合容器内把生效的小数位设置同步给原生页面（app-private KV，不含凭据）。 */
function syncDecimalSettingsToNative(values: Record<string, string>) {
  if (!isHybridActive()) return
  const payload: Record<string, string> = {}
  if (values.price_decimal_places != null) payload.price_decimal_places = String(values.price_decimal_places)
  if (values.quantity_decimal_places != null) payload.quantity_decimal_places = String(values.quantity_decimal_places)
  if (Object.keys(payload).length === 0) return
  void hybridCall('cache', 'put', {
    key: NATIVE_DECIMAL_CACHE_KEY,
    value: JSON.stringify(payload),
  }).catch(() => { /* 原生桥不可用时保留 H5 自身缓存 */ })
}

/** 全站共享的响应式业务配置（设置页修改后各页面立即按新规则重算） */
export const businessSettingsState = reactive<Record<string, string>>({})

function syncBusinessSettingsState(values: Record<string, string> | null | undefined) {
  const next = values || {}
  for (const key of Object.keys(businessSettingsState)) {
    if (!(key in next)) delete businessSettingsState[key]
  }
  Object.assign(businessSettingsState, next)
}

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
      // 后端未配置某些键时保留本机已保存值，避免接口缺项/离线时全局设置回退失效
      const local = readLocalCache()
      const merged = { ...local, ...map }
      cache = merged
      syncBusinessSettingsState(merged)
      writeLocalCache(merged)
      syncDecimalSettingsToNative(merged)
      return merged
    })
    .catch(() => {
      // 网络失败保留本机上次保存值，不把已生效的小数位等业务规则清空
      cache = { ...readLocalCache(), ...(cache || {}) }
      syncBusinessSettingsState(cache)
      return cache
    })
    .finally(() => {
      loading = null
    })
  return loading
}

export function clearBusinessSettingsCache() {
  cache = null
  syncBusinessSettingsState({})
  try { uni.removeStorageSync(STORAGE_KEY) } catch { /* ignore */ }
}

/** 设置页保存成功后同步内存缓存，后续页面立即按新规则执行 */
export function mergeBusinessSettingsCache(values: Record<string, string>) {
  cache = { ...(cache || readLocalCache()), ...readLocalCache(), ...businessSettingsState, ...values }
  syncBusinessSettingsState(cache)
  writeLocalCache(cache)
  syncDecimalSettingsToNative(cache)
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

/** 自适应小数位：按数值本身显示，自动去掉末尾 0 */
export const ADAPTIVE_DECIMAL_PLACES = 'auto'
export type DecimalMode = 'auto' | number

function clampPlaces(n: number, fallback: number): number {
  if (!Number.isFinite(n)) return fallback
  return Math.max(0, Math.min(6, Math.round(n)))
}

/** 读取小数位模式：'auto' 自适应，或 0-6 固定小数位 */
export function decimalModeSetting(
  settings: Record<string, string>,
  key: string,
  fallback: number | 'auto' = 2,
): DecimalMode {
  const raw = String(settings?.[key] ?? '').trim().toLowerCase()
  if (raw === ADAPTIVE_DECIMAL_PLACES || raw === '自适应') return 'auto'
  if (!raw) return fallback
  const value = Number(raw)
  if (!Number.isFinite(value)) return fallback
  return clampPlaces(value, typeof fallback === 'number' ? fallback : 2)
}

export function decimalPlacesSetting(
  settings: Record<string, string>,
  key: string,
  fallback = 0,
): number {
  const mode = decimalModeSetting(settings, key, fallback)
  return mode === 'auto' ? fallback : mode
}

export function formatByDecimalPlaces(value: number | string | null | undefined, places: number): string {
  const n = Number(value ?? 0)
  return (Number.isFinite(n) ? n : 0).toFixed(Math.max(0, Math.min(6, places)))
}

function toFiniteNumber(value: number | string | null | undefined): number {
  const n = Number(value ?? 0)
  return Number.isFinite(n) ? n : 0
}

function formatNumberWithMode(value: number | string | null | undefined, mode: DecimalMode, grouping: boolean): string {
  const raw = toFiniteNumber(value)
  if (mode === 'auto') {
    const rounded = Number(raw.toFixed(6))
    return (Object.is(rounded, -0) ? 0 : rounded).toLocaleString('zh-CN', {
      useGrouping: grouping,
      minimumFractionDigits: 0,
      maximumFractionDigits: 6,
    })
  }
  const places = clampPlaces(mode, 2)
  const safe = Object.is(raw, -0) ? 0 : raw
  return safe.toLocaleString('zh-CN', {
    useGrouping: grouping,
    minimumFractionDigits: places,
    maximumFractionDigits: places,
  })
}

/** 价格数值格式化：固定小数位按设置显示；自适应自动去尾零（千分位） */
export function formatPriceNumber(
  value: number | string | null | undefined,
  settings: Record<string, string> = businessSettingsState,
  fallback = 2,
): string {
  const mode = decimalModeSetting(settings, BUSINESS_SETTING_KEYS.priceDecimalPlaces, fallback)
  return formatNumberWithMode(value, mode, true)
}

/** 金额数值格式化（与 formatPriceNumber 同义，供业务页统一调用） */
export function formatMoneyNumber(
  value: number | string | null | undefined,
  settings: Record<string, string> = businessSettingsState,
  fallback = 2,
): string {
  return formatPriceNumber(value, settings, fallback)
}

/** 价格展示带 ¥ 符号 */
export function formatPriceWithSymbol(
  value: number | string | null | undefined,
  settings: Record<string, string> = businessSettingsState,
  fallback = 2,
): string {
  return '¥' + formatPriceNumber(value, settings, fallback)
}

/** 价格输入框文本（不带千分位） */
export function formatPriceInput(
  value: number | string | null | undefined,
  settings: Record<string, string> = businessSettingsState,
  fallback = 2,
): string {
  const mode = decimalModeSetting(settings, BUSINESS_SETTING_KEYS.priceDecimalPlaces, fallback)
  return formatNumberWithMode(value, mode, false)
}

/** 数量数值格式化：固定小数位或自适应 */
export function formatQuantityNumber(
  value: number | string | null | undefined,
  settings: Record<string, string> = businessSettingsState,
  fallback = 0,
): string {
  const mode = decimalModeSetting(settings, BUSINESS_SETTING_KEYS.quantityDecimalPlaces, fallback)
  return formatNumberWithMode(value, mode, false)
}

/** 金额展示：设置值作为最大小数位，自动去掉末尾 0（兼容旧调用） */
export function formatPriceAuto(value: number | string | null | undefined, places: number): string {
  const n = Number(value ?? 0)
  return (Number.isFinite(n) ? n : 0).toLocaleString('zh-CN', {
    minimumFractionDigits: 0,
    maximumFractionDigits: Math.max(0, Math.min(6, places)),
  })
}
