/**
 * 系统五档价格类型（唯一出处）
 * 与后端 t_product_price 列、核价/批量调价接口 priceType 一一对应；
 * 商品详情、建议核价、批量调价统一引用，不在页面各自写一套价格名称。
 */
export const SYSTEM_PRICE_TYPES = [
  { key: 'costPrice', priceType: 'COST', label: '成本价' },
  { key: 'wholesalePrice', priceType: 'WHOLESALE', label: '批发价' },
  { key: 'retailPrice', priceType: 'RETAIL', label: '零售价' },
  { key: 'storePrice', priceType: 'STORE', label: '门店价' },
  { key: 'miniappPrice', priceType: 'MINIAPP', label: '小程序价' },
] as const

export type SystemPriceKey = (typeof SYSTEM_PRICE_TYPES)[number]['key']
export type SystemPriceType = (typeof SYSTEM_PRICE_TYPES)[number]['priceType']
