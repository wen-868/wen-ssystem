/**
 * 单据分享 · 客户页面预览数据
 *
 * 当前仅承载「商家端分享面板 → 客户页面预览」的 UI 数据传递：
 * 开单页把当前单据快照写入本机 storage，预览页读取展示。
 * 分享短链 / 验真码 / 核销等能力需后端接口接入，本模块不生成、不伪造。
 *
 * 后端待接线（接口契约见《智享全链_验真码核销_后端开发文档》）：
 *  - POST /api/v1/shares                    创建分享记录，返回随机 token / 验真码 / 有效期
 *  - GET  /api/v1/shares/:token             客户 H5 读取分享单据
 *  - POST /api/v1/global-search/identify    验真码识别
 *  - POST /api/v1/verify-codes/redeem       核销并生成采购入库单
 * 前端当前只完成分享面板与客户预览 UI；上述接口就绪后再接真实数据与写操作。
 */

export interface SharePreviewItem {
  name: string
  /** 规格（与名称分开时展示在名称下方） */
  spec?: string
  quantity: number
  /** 单位：箱 / 瓶 / 袋 等 */
  unit?: string
  price: number
  amount: number
  /** 追溯码（与系统商品明细一致，逐条展示） */
  traceCodes?: string[]
}

export interface SharePreviewPayload {
  /** 单据类型名称，如「销售订单」 */
  title: string
  /** 单据编号；未保存时为空串（页面显示“保存后生成”） */
  docNo: string
  /** 客户 / 供应商名称 */
  partner: string
  /** 客户 / 供应商电话 */
  partnerPhone?: string
  /** 客户 / 供应商地址 */
  partnerAddr?: string
  /** 联系人 */
  contact?: string
  /** 门店名称 */
  storeName?: string
  /** 单据日期 */
  date: string
  /** 商品总额 */
  total: number
  /** 优惠金额 */
  discount: number
  /** 应付金额 */
  payable: number
  /** 税额（含税时展示） */
  taxAmount?: number
  /** 运费 / 配送费 */
  shipping?: number
  /** 运费行文案：配送费 / 运费分摊 / 运费 */
  shippingLabel?: string
  /** 物流单号 */
  logisticsNo?: string
  /** 分享有效期天数：182/365/0=永久 */
  shareDays?: number
  /** 是否物流配送（销售订单/销售单 + 配送方式=物流配送） */
  isLogistics?: boolean
  /** 商品件数合计 */
  pieces: number
  /** 商品行 */
  items: SharePreviewItem[]
  /** 是否采购类单据 */
  isPurchase: boolean
  /** 生成时间戳，用于判断快照是否过期 */
  createdAt: number
}

export const SHARE_PREVIEW_STORAGE_KEY = 'merchant_share_preview'

/** 快照有效期：2 小时，避免打开旧单据的过期预览 */
const SHARE_PREVIEW_TTL_MS = 2 * 60 * 60 * 1000

export function saveSharePreview(payload: SharePreviewPayload): void {
  try {
    // 统一存 JSON 字符串，兼容 App / 小程序 / H5 各端 storage 对对象的序列化差异
    uni.setStorageSync(SHARE_PREVIEW_STORAGE_KEY, JSON.stringify(payload))
  } catch {
    // 本机存储失败不阻断打开预览；预览页会读取失败并提示重新打开
  }
}

export function loadSharePreview(): SharePreviewPayload | null {
  try {
    const raw = uni.getStorageSync(SHARE_PREVIEW_STORAGE_KEY)
    let data: any = raw
    if (typeof raw === 'string') {
      data = JSON.parse(raw)
    }
    if (!data || typeof data !== 'object') return null
    if (!Array.isArray(data.items) || !data.title) return null
    if (typeof data.createdAt === 'number' && Date.now() - data.createdAt > SHARE_PREVIEW_TTL_MS) return null
    return data as SharePreviewPayload
  } catch {
    return null
  }
}

/** 金额转人民币大写（与原型 toCN 同口径） */
export function toChineseAmount(input: number): string {
  const n = Number(input) || 0
  if (n <= 0) return '零元整'
  const digit = '零壹贰叁肆伍陆柒捌玖'
  const unit = ['', '拾', '佰', '仟']
  const section = ['', '万', '亿']
  const integer = Math.floor(n)
  const decimal = Math.round((n - integer) * 100)

  const sectionCN = (value: number): string => {
    let out = ''
    let zero = false
    for (let pos = 0; value > 0; pos += 1) {
      const d = value % 10
      if (d === 0) {
        if (out) zero = true
      } else {
        out = digit[d] + unit[pos] + (zero ? '零' : '') + out
        zero = false
      }
      value = Math.floor(value / 10)
    }
    return out
  }

  const groups: string[] = []
  let rest = integer
  let gi = 0
  while (rest > 0) {
    groups.push(sectionCN(rest % 10000) + section[gi])
    rest = Math.floor(rest / 10000)
    gi += 1
  }
  let result = groups.reverse().join('')
  result = result.replace(/零+/g, '零').replace(/零$/, '') + '元'
  if (decimal === 0) {
    result += '整'
  } else {
    const jiao = Math.floor(decimal / 10)
    const fen = decimal % 10
    if (jiao > 0) result += digit[jiao] + '角'
    else if (fen > 0 && integer > 0) result += '零'
    if (fen > 0) result += digit[fen] + '分'
  }
  return result
}

/** 分享落地页地址：生产 H5 域名；本地开发使用当前 origin，便于直接验证 */
export function getShareOrigin(): string {
  const envOrigin = (import.meta.env?.VITE_SHARE_ORIGIN as string | undefined) || ''
  if (envOrigin) return envOrigin.replace(/\/+$/, '')
  // #ifdef H5
  if (typeof window !== 'undefined' && window.location?.origin && window.location.origin !== 'null') {
    return window.location.origin
  }
  // #endif
  return 'https://m.onepan.cn'
}

function utf8ToBase64(text: string): string {
  const bytes = new TextEncoder().encode(text)
  let bin = ''
  for (let i = 0; i < bytes.length; i += 1) bin += String.fromCharCode(bytes[i])
  return btoa(bin)
}

function base64ToUtf8(value: string): string {
  const bin = atob(value)
  const bytes = new Uint8Array(bin.length)
  for (let i = 0; i < bin.length; i += 1) bytes[i] = bin.charCodeAt(i)
  return new TextDecoder().decode(bytes)
}

export function encodeSharePreviewToken(payload: SharePreviewPayload): string {
  return utf8ToBase64(JSON.stringify(payload)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
}

export function decodeSharePreviewToken(token: string): SharePreviewPayload | null {
  try {
    const raw = decodeURIComponent(String(token || '').trim())
    if (!raw) return null
    const b64 = raw.replace(/-/g, '+').replace(/_/g, '/')
    const padded = b64 + '='.repeat((4 - (b64.length % 4)) % 4)
    const data = JSON.parse(base64ToUtf8(padded)) as SharePreviewPayload
    if (!data || typeof data !== 'object' || !data.title || !Array.isArray(data.items)) return null
    const days = Number(data.shareDays ?? 0)
    const createdAt = Number(data.createdAt || 0)
    if (days > 0 && createdAt > 0 && Date.now() > createdAt + days * 86400000) return null
    return data
  } catch {
    return null
  }
}

/** 生成可被客户直接打开的真实分享链接（单据快照编码在路由参数中，无需客户登录） */
export function buildSharePreviewLink(payload: SharePreviewPayload): string {
  const token = encodeSharePreviewToken(payload)
  return `${getShareOrigin()}/#/pages/sales/share-preview?share=${token}`
}
