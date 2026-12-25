import { get, post } from '../request'
import { getUser } from '../storage'
import { chunkStockWarningConfigs, isHybridActive } from '../../utils/hybrid-runtime'

/** 库存预警项（字段对齐后端 /api/admin/stock-warnings 真实返回） */
export interface StockWarningItem {
  id?: number
  productId: number
  productName: string
  skuId?: string
  categoryName?: string
  stock: number
  safetyStock: number
  shortage: number
  unit?: string
  suggestQty?: number
  warningLevel?: string
}

/** 预警阈值配置（字段对齐后端 /api/admin/stock-warnings/configs） */
export interface WarningConfig {
  id?: number
  productId: number
  skuId?: number
  productName?: string
  /** 后端 minQty（低于该值触发预警）；页面上展示/编辑为「安全库存阈值」 */
  safetyStock: number
  /** 后端 maxQty（超储阈值）；保存时原样回传，避免覆盖 */
  maxQty?: number
  enabled?: number
}

function num(v: any, fallback = 0): number {
  const n = Number(v)
  return Number.isFinite(n) ? n : fallback
}

export function mapWarning(r: any): StockWarningItem {
  const skuId = r.skuId ?? r.sku_id
  const stock = num(r.currentStock ?? r.current_stock ?? r.stock ?? r.availableQty ?? r.available_qty, 0)
  const safetyStock = num(r.minQty ?? r.min_qty ?? r.safetyStock ?? r.safety_stock ?? r.warningThreshold ?? r.warning_threshold, 0)
  return {
    id: r.id,
    productId: num(r.productId ?? r.product_id ?? r.spuId ?? r.spu_id ?? skuId, 0),
    productName: r.productName ?? r.product_name ?? r.skuName ?? r.sku_name ?? '',
    skuId: skuId != null ? String(skuId) : undefined,
    categoryName: r.categoryName ?? r.category_name,
    stock,
    safetyStock,
    shortage: num(r.shortage ?? Math.max(safetyStock - stock, 0), 0),
    unit: r.unit,
    suggestQty: r.suggestQty != null ? num(r.suggestQty) : undefined,
    warningLevel: r.warningLevel ?? r.warning_level,
  }
}

export function mapConfig(r: any): WarningConfig {
  const skuId = r.skuId ?? r.sku_id
  return {
    id: r.id,
    productId: num(r.productId ?? r.product_id ?? skuId, 0),
    skuId: skuId != null ? num(skuId) : undefined,
    productName: r.productName ?? r.product_name ?? r.skuName ?? r.sku_name,
    safetyStock: num(r.minQty ?? r.min_qty ?? r.safetyStock ?? r.safety_stock, 0),
    maxQty: num(r.maxQty ?? r.max_qty, 0),
    enabled: r.enabled != null ? num(r.enabled, 1) : 1,
  }
}

function rowsOf(res: any): any[] {
  const raw = res?.result ?? res
  return raw?.list ?? raw?.items ?? raw?.records ?? (Array.isArray(raw) ? raw : [])
}

function totalOf(res: any, fallback: number): number {
  const raw = res?.result ?? res
  return num(raw?.total ?? fallback, fallback)
}

function currentStoreId(): number {
  const user: any = getUser()
  return num(user?.storeId, 0)
}

const stockWarningApi = {
  /** 低库存预警列表（真实字段映射：currentStock→stock、minQty→safetyStock） */
  async list(params?: { page?: number; pageSize?: number; keyword?: string }): Promise<{ list: StockWarningItem[]; total: number }> {
    const res: any = await get('/admin/stock-warnings', params)
    const rows = rowsOf(res)
    const list = rows.map(mapWarning)
    return { list, total: totalOf(res, list.length) }
  },

  /** 预警阈值配置列表（真实字段映射：skuId/minQty/maxQty/enabled） */
  async configs(params?: { page?: number; pageSize?: number }): Promise<{ list: WarningConfig[]; total: number }> {
    const res: any = await get('/admin/stock-warnings/configs', params)
    const rows = rowsOf(res)
    const list = rows.map(mapConfig)
    return { list, total: totalOf(res, list.length) }
  },

  /**
   * 批量设置预警阈值：后端契约 { storeId, configs:[{skuId,minQty,maxQty}] }。
   * 混合模式下 storeId 由原生网关从真实会话注入（H5 不持有也不传租户/门店凭据）。
   */
  async batchConfig(items: Array<{ skuId: number; minQty: number; maxQty: number }>): Promise<any> {
    const configs = items.map((i) => ({
      skuId: num(i.skuId, 0),
      minQty: Math.max(0, Math.trunc(num(i.minQty, 0))),
      maxQty: Math.max(0, Math.trunc(num(i.maxQty, 0))),
    }))
    if (isHybridActive()) {
      // 混合容器：H5 Bridge 单参数硬上限 4096 字符，批量配置按安全分片逐片提交
      // （每片 ≤50 条且序列化 ≤3500 字符）。任一片失败立即抛出 → 页面提示失败、不做
      // 成功回读；分片 upsert 幂等，重试会重新提交全部片。
      const chunks = chunkStockWarningConfigs(configs)
      let configured = 0
      for (const chunk of chunks) {
        const result: any = await post('/admin/stock-warnings/config', { configs: chunk })
        configured += Number(result?.configured ?? chunk.length)
      }
      return { configured }
    }
    const storeId = currentStoreId()
    if (!storeId) throw new Error('当前登录未绑定门店，无法保存阈值')
    return post('/admin/stock-warnings/config', { storeId, configs })
  },
}

export { stockWarningApi }
