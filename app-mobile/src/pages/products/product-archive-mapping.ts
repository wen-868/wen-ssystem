/**
 * 商品详情/列表 <-> product.archive 记录值 映射（页面真实链路复用，供页面与测试共用）
 *
 * 规则：
 *  - 全部使用服务端真实 units[]/inventory[]/价格档/单位条码，不用 baseUnit/boxUnit/boxRatio 猜单位链；
 *  - 主单位只认商品主单位字段（详情 d.unit / 增量 spuUnit），不按单位数组位置推断；
 *  - 只有服务端明确缺 units[] 时才降级构造单位行，并在 mainUnitSource/unitSource 标记降级来源。
 */
import type { ProductDetail, ProductInfo } from '@/api/modules/products'
import type { ProductArchiveRecord } from '@/offline/repositories/product-archive'
import { normalizeBaseFactor } from '@zhixiang/calc'

function nullableNumber(value: unknown): number | null {
  if (value === null || value === undefined || value === '') return null
  const n = Number(value)
  return Number.isFinite(n) ? n : null
}

function text(value: unknown): string {
  if (value === null || value === undefined) return ''
  return String(value)
}

export function archiveValuesFromDetail(d: ProductDetail): Record<string, unknown> {
  const skuItem = d.skus?.[0] as any
  const mainUnit = text(d.unit || skuItem?.baseUnit)
  const sourceUnits: any[] = Array.isArray(skuItem?.units) ? (skuItem.units as any[]) : []
  let unitSource: 'spu-units' | 'legacy-unit-fallback' = 'spu-units'
  let units = sourceUnits.map((u) => {
    const factor = normalizeBaseFactor(u.ratio)
    return {
      id: u.id,
      name: text(u.unitName),
      baseFactor: Number(factor) || 1,
      isBase: Number(u.isBase) === 1,
      isMain: text(u.unitName) === mainUnit,
      barcode: text(u.barcode),
      priceTiers: {
        retail: nullableNumber(u.retailPrice),
        wholesale: nullableNumber(u.wholesalePrice),
        miniapp: nullableNumber(u.miniappPrice),
        store: nullableNumber(u.storePrice),
      },
      sortNo: u.sortNo ?? u.sort_no,
      status: u.status ?? 1,
    }
  })
  if (units.length === 0) {
    unitSource = 'legacy-unit-fallback'
    const base = text(skuItem?.baseUnit || d.unit)
    if (base) {
      units = [{
        id: 0,
        name: base,
        baseFactor: 1,
        isBase: true,
        isMain: base === (mainUnit || base),
        barcode: text(skuItem?.barcode),
        priceTiers: {
          retail: nullableNumber(skuItem?.retailPrice),
          wholesale: nullableNumber(skuItem?.wholesalePrice),
          miniapp: nullableNumber(skuItem?.miniappPrice),
          store: nullableNumber(skuItem?.storePrice),
        },
        sortNo: 1,
        status: 1,
      }]
    }
  }
  const boxUnitRow = units.find((u) => u.name === text(skuItem?.boxUnit))
  const channels = Array.isArray(d.saleChannels) ? d.saleChannels.map((c) => String(c)) : []
  const enabled = d.enabled === undefined ? true : Boolean(d.enabled)
  const shelfLifeOn = d.shelfLifeOn === undefined ? true : Boolean(d.shelfLifeOn)
  return {
    spuId: Number(d.id || 0),
    skuId: Number(skuItem?.id || 0),
    spuCode: text((d as any).spuCode),
    spuName: text(d.name),
    skuName: text(skuItem?.skuName || d.name),
    skuCode: text(skuItem?.skuCode),
    categoryId: Number(d.categoryId || 0),
    categoryName: text(d.categoryName),
    brandId: Number((d as any).brandId || 0) || null,
    brandName: text(d.brandName),
    origin: text(d.origin),
    specs: text(d.specs),
    alcoholContent: text(d.alcoholContent),
    mainImage: text(d.mainImage),
    status: d.status === 'OFF_SALE' ? 'OFF_SALE' : 'ON_SALE',
    spuStatus: text(d.status || 'ON_SALE'),
    skuStatus: d.status === 'OFF_SALE' ? 0 : 1,
    enabled,
    shelfLifeOn,
    batchOn: Boolean(d.batchOn),
    isNew: Boolean(d.isNew),
    isRecommend: Boolean(d.isRecommend),
    traceEnabled: Boolean(skuItem?.traceEnabled),
    createdAt: text(d.createdAt),
    updatedAt: text(d.updatedAt),
    barcode: text(skuItem?.barcode),
    boxBarcode: text(skuItem?.boxBarcode || boxUnitRow?.barcode),
    baseUnit: text(skuItem?.baseUnit || d.unit),
    boxUnit: text(skuItem?.boxUnit),
    boxRatio: Number(skuItem?.boxRatio || 1),
    volume: text(skuItem?.volume),
    packaging: text(skuItem?.packaging),
    temperature: text(skuItem?.temperature || 'NORMAL'),
    retailPrice: nullableNumber(skuItem?.retailPrice) ?? 0,
    wholesalePrice: nullableNumber(skuItem?.wholesalePrice) ?? 0,
    costPrice: nullableNumber(skuItem?.costPrice),
    miniappPrice: nullableNumber(skuItem?.miniappPrice),
    storePrice: nullableNumber(skuItem?.storePrice),
    availableQty: Number(skuItem?.availableQty ?? 0),
    warningThreshold: Number(skuItem?.warningThreshold ?? 0),
    mainUnit,
    mainUnitSource: 'spuUnit',
    unitSource,
    units,
    // 详情接口不返回库存分店快照时保持空数组（不伪造库存行）
    inventory: Array.isArray((skuItem as any)?.inventory) ? (skuItem as any).inventory : [],
    saleChannels: channels,
    marketingTags: Array.isArray(d.marketingTags) ? d.marketingTags.map((t) => String(t)) : [],
  }
}

export function createEmptyArchiveValues(): Record<string, unknown> {
  return {
    spuId: 0,
    skuId: 0,
    spuCode: '',
    spuName: '',
    skuName: '',
    skuCode: '',
    categoryId: 0,
    categoryName: '',
    brandName: '',
    origin: '',
    specs: '',
    alcoholContent: '',
    mainImage: '',
    status: 'ON_SALE',
    spuStatus: 'ON_SALE',
    skuStatus: 1,
    enabled: true,
    shelfLifeOn: true,
    batchOn: false,
    isNew: false,
    isRecommend: false,
    traceEnabled: false,
    createdAt: '',
    updatedAt: '',
    barcode: '',
    boxBarcode: '',
    baseUnit: '',
    boxUnit: '',
    boxRatio: 1,
    volume: '',
    packaging: '',
    temperature: 'NORMAL',
    retailPrice: 0,
    wholesalePrice: 0,
    costPrice: 0,
    miniappPrice: null,
    storePrice: null,
    availableQty: 0,
    warningThreshold: 0,
    mainUnit: '',
    units: [],
    saleChannels: [],
    marketingTags: [],
  }
}

/** product.archive 记录值 → 列表/选择模式 ProductInfo（保留完整单位链/价格档/库存字段） */
export function archiveValuesToProductInfo(values: Record<string, unknown>): ProductInfo {
  const skuId = Number(values.skuId || 0)
  const spuStatus = text(values.spuStatus).trim()
  const statusRaw = values.status
  const onSale = spuStatus
    ? spuStatus === 'ON_SALE'
    : statusRaw === 'ON_SALE' || Number(statusRaw) === 1 || statusRaw === true
  const enabledValue = values.enabled === undefined ? (onSale ? 1 : 0) : (values.enabled ? 1 : 0)
  return {
    id: skuId,
    spuId: Number(values.spuId || 0),
    skuId,
    name: text(values.spuName || values.skuName),
    categoryId: Number(values.categoryId || 0),
    categoryName: text(values.categoryName),
    brandName: text(values.brandName),
    barcode: text(values.barcode),
    skuCode: text(values.skuCode),
    boxBarcode: text(values.boxBarcode),
    price: Number(values.retailPrice ?? 0),
    wholesalePrice: Number(values.wholesalePrice ?? 0),
    retailPrice: Number(values.retailPrice ?? 0),
    storePrice: Number(values.storePrice ?? 0),
    miniappPrice: Number(values.miniappPrice ?? 0),
    costPrice: nullableNumber(values.costPrice),
    stock: Number(values.availableQty ?? 0),
    unit: text(values.baseUnit || values.mainUnit),
    baseUnit: text(values.baseUnit),
    boxUnit: text(values.boxUnit),
    boxRatio: Number(values.boxRatio || 1),
    image: text(values.mainImage),
    specs: text(values.specs),
    origin: text(values.origin),
    safetyStock: Number(values.warningThreshold ?? 0),
    status: onSale ? 'ON' : 'OFF',
    enabled: enabledValue,
    shelfLifeOn: values.shelfLifeOn === false ? 0 : 1,
    batchOn: values.batchOn ? 1 : 0,
    traceEnabled: values.traceEnabled ? 1 : 0,
    volume: text(values.volume),
    packaging: text(values.packaging),
    temperature: text(values.temperature),
    updatedAt: text(values.updatedAt),
    mainUnit: text(values.mainUnit || values.baseUnit),
    units: Array.isArray(values.units) ? (values.units as Array<Record<string, unknown>>) : [],
    inventory: Array.isArray(values.inventory) ? (values.inventory as Array<Record<string, unknown>>) : [],
    isNew: Boolean(values.isNew),
    isRecommend: Boolean(values.isRecommend),
    saleChannels: Array.isArray(values.saleChannels) ? (values.saleChannels as string[]).map(String) : [],
    marketingTags: Array.isArray(values.marketingTags) ? (values.marketingTags as string[]).map(String) : [],
  } as ProductInfo
}

export function archiveRecordToProductInfo(record: ProductArchiveRecord): ProductInfo & { archiveRecord: ProductArchiveRecord } {
  return {
    ...archiveValuesToProductInfo(record.values as Record<string, unknown>),
    archiveRecord: record,
  }
}

export function cleanArchiveValues(values: Record<string, unknown>): Record<string, unknown> {
  const out = { ...(values || {}) }
  delete out._sync
  return out
}

export interface ArchiveValueDiff {
  basePriceChanged: boolean
  dataChanged: boolean
  addedUnits: boolean
  removedUnits: boolean
  any: boolean
  changedKeys: string[]
}

/** 比较编辑前后档案值，用于逐动作权限门（基础五档价 vs 主数据/单位/标签） */
export function diffArchiveValues(base: Record<string, unknown>, cur: Record<string, unknown>): ArchiveValueDiff {
  const baseClean = cleanArchiveValues(base)
  const curClean = cleanArchiveValues(cur)
  const keys = new Set([...Object.keys(baseClean), ...Object.keys(curClean)])
  const changedKeys: string[] = []
  for (const key of keys) {
    if (JSON.stringify(baseClean[key] ?? null) !== JSON.stringify(curClean[key] ?? null)) changedKeys.push(key)
  }
  const priceKeys = ['retailPrice', 'wholesalePrice', 'costPrice', 'miniappPrice', 'storePrice']
  const basePriceChanged = priceKeys.some(
    (key) => JSON.stringify(baseClean[key] ?? null) !== JSON.stringify(curClean[key] ?? null),
  )
  const baseUnits = Array.isArray(baseClean.units) ? (baseClean.units as Array<Record<string, any>>) : []
  const curUnits = Array.isArray(curClean.units) ? (curClean.units as Array<Record<string, any>>) : []
  const addedUnits = curUnits.some((unit) => !baseUnits.some((old) => String(old.name) === String(unit.name)))
  const removedUnits = baseUnits.some((old) => !curUnits.some((unit) => String(unit.name) === String(old.name)))
  const dataChanged = changedKeys.some((key) => !priceKeys.includes(key))
  return {
    basePriceChanged,
    dataChanged,
    addedUnits,
    removedUnits,
    any: changedKeys.length > 0,
    changedKeys,
  }
}
