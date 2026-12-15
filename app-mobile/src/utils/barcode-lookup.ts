import { productsApi, type ProductInfo } from '@/api/modules/products'

/** 扫码内容归一：去掉扫码枪/输入法带入的空白 */
export function normalizeBarcode(value?: string | null): string {
  return String(value || '').replace(/\s+/g, '').trim()
}

/** UPC-A(12位) 与 EAN-13(前置0) 互为等价候选 */
export function barcodeCandidates(code: string): string[] {
  const base = normalizeBarcode(code)
  if (!base) return []
  const list = [base]
  if (/^\d{12}$/.test(base)) list.push(`0${base}`)
  if (/^0\d{12}$/.test(base)) list.push(base.slice(1))
  return [...new Set(list)]
}

/**
 * 按真实条码查当前租户商品（SKU 粒度）：
 * 仅接受后端按主条码/箱条码/单位条码字段精确匹配的结果，
 * 支持空白剥离与 UPC-A/EAN-13 互认（候选由后端统一展开并 fail-closed 处理冲突）。
 * 名称或 SKU 编码包含扫码数字时不得命中。
 */
export async function findProductByBarcode(rawCode: string): Promise<ProductInfo | null> {
  const candidates = barcodeCandidates(rawCode)
  if (candidates.length === 0) return null
  const product = await productsApi.findByBarcode(candidates[0])
  return product ?? null
}
