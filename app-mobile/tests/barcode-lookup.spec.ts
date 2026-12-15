import { describe, it, expect, vi, beforeEach } from 'vitest'
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

const reqMock = vi.hoisted(() => ({
  get: vi.fn(),
  post: vi.fn(),
  put: vi.fn(),
  del: vi.fn(),
}))
vi.mock('../src/api/request', () => ({
  get: reqMock.get,
  post: reqMock.post,
  put: reqMock.put,
  del: reqMock.del,
  buildSecureHeaders: vi.fn(() => ({})),
}))

import { productsApi } from '../src/api/modules/products'
import {
  normalizeBarcode,
  barcodeCandidates,
  findProductByBarcode,
} from '../src/utils/barcode-lookup'

const LOOKUP_PATH = fileURLToPath(
  new URL('../src/utils/barcode-lookup.ts', import.meta.url),
)

const SKU_ROW = {
  spuId: 7,
  skuId: 41,
  skuCode: 'SKU-123456789012',
  skuName: '验收酒 500ml',
  name: '验收酒',
  barcode: '6901000000041',
  boxBarcode: '16901000000048',
  retailPrice: '100.00',
  availableQty: 12,
  status: 'ON_SALE',
}

describe('扫码精确条码查询', () => {
  beforeEach(() => {
    vi.clearAllMocks()
  })

  it('归一化去空白，UPC-A(12) 与 EAN-13(前置0) 互认', () => {
    expect(normalizeBarcode(' 1234 5678 9012 \n')).toBe('123456789012')
    expect(barcodeCandidates(' 1234 5678 9012 ')).toEqual([
      '123456789012',
      '0123456789012',
    ])
    expect(barcodeCandidates('0123456789012')).toEqual([
      '0123456789012',
      '123456789012',
    ])
    expect(barcodeCandidates('   ')).toEqual([])
  })

  it('走专用精确查询接口，只按归一后的条码查询并返回映射后的 SKU', async () => {
    reqMock.get.mockResolvedValueOnce(SKU_ROW)
    const product = await findProductByBarcode(' 6901 0000 0004 1 ')
    expect(reqMock.get).toHaveBeenCalledTimes(1)
    expect(reqMock.get.mock.calls[0]).toEqual([
      '/admin/products/by-barcode',
      { barcode: '6901000000041' },
    ])
    expect(product).toMatchObject({
      id: 41,
      skuId: 41,
      spuId: 7,
      name: '验收酒',
      barcode: '6901000000041',
    })
  })

  it('精确查询未命中 ⇒ 返回 null，不退回模糊列表搜索', async () => {
    reqMock.get.mockResolvedValueOnce(null)
    const product = await findProductByBarcode('123456789012')
    expect(product).toBeNull()
    expect(reqMock.get).toHaveBeenCalledTimes(1)
    expect(reqMock.get.mock.calls[0][0]).toBe('/admin/products/by-barcode')
  })

  it('精确冲突/失败关闭（接口返回 null）⇒ 返回 null', async () => {
    reqMock.get.mockResolvedValueOnce(null)
    await expect(findProductByBarcode('6901000000041')).resolves.toBeNull()
  })

  it('空扫码内容直接返回 null，不发请求', async () => {
    await expect(findProductByBarcode('  ')).resolves.toBeNull()
    expect(reqMock.get).not.toHaveBeenCalled()
  })

  it('productsApi.findByBarcode 透传 barcode 参数并映射 SKU 主键', async () => {
    reqMock.get.mockResolvedValueOnce(SKU_ROW)
    const product = await productsApi.findByBarcode('6901000000041')
    expect(reqMock.get.mock.calls[0]).toEqual([
      '/admin/products/by-barcode',
      { barcode: '6901000000041' },
    ])
    expect(product?.id).toBe(41)
    expect(product?.skuId).toBe(41)
  })

  it('前端不得保留名称包含/单行兜底等模糊误命中逻辑', () => {
    const source = readFileSync(LOOKUP_PATH, 'utf8')
    expect(source).not.toContain('.includes(code)')
    expect(source).not.toContain('rows.length === 1')
    expect(source).not.toContain('productsApi.list')
    expect(source).toContain("productsApi.findByBarcode(candidates[0])")
  })
})
