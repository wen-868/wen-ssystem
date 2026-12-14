/**
 * 微信分享卡片 · 本机展示设置
 *
 * 仅影响商家端预览与系统分享文案；微信会话卡片最终由微信抓取 H5 的 OG 信息渲染，
 * 真实封面图 / 标题 / 描述需分享服务与分享落地页接入后生效。
 */

export type ShareCardTemplate = 'product' | 'voucher'

export interface ShareCardSettings {
  /** 商户名称（卡片标题①） */
  company: string
  /** 门店名称（封面副标题） */
  store: string
  /** 封面是否显示 Logo */
  logo: boolean
  /** 封面模板：商品拼贴 / 单据凭证 */
  tpl: ShareCardTemplate
  /** 分享标语 */
  slogan: string
  /** 来源名称（微信来源行） */
  source: string
  /** 展示字段 */
  showDocNo: boolean
  showAmount: boolean
  showExpiry: boolean
}

export const SHARE_CARD_STORAGE_KEY = 'merchant_share_card'

export function createDefaultShareCard(): ShareCardSettings {
  return {
    company: '智享全链商贸有限公司',
    store: '',
    logo: true,
    tpl: 'product',
    slogan: '单据在线查收，就用智享全链',
    source: '智享全链APP',
    showDocNo: true,
    showAmount: true,
    showExpiry: false,
  }
}

export function loadShareCard(): ShareCardSettings {
  const defaults = createDefaultShareCard()
  try {
    const raw = uni.getStorageSync(SHARE_CARD_STORAGE_KEY)
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return defaults
    const source = raw as Partial<ShareCardSettings>
    return {
      ...defaults,
      ...source,
      tpl: source.tpl === 'voucher' ? 'voucher' : 'product',
      logo: typeof source.logo === 'boolean' ? source.logo : defaults.logo,
      showDocNo: typeof source.showDocNo === 'boolean' ? source.showDocNo : defaults.showDocNo,
      showAmount: typeof source.showAmount === 'boolean' ? source.showAmount : defaults.showAmount,
      showExpiry: typeof source.showExpiry === 'boolean' ? source.showExpiry : defaults.showExpiry,
    }
  } catch {
    return defaults
  }
}

export function saveShareCard(settings: ShareCardSettings): void {
  try {
    uni.setStorageSync(SHARE_CARD_STORAGE_KEY, settings)
  } catch {
    // 本机设置保存失败不阻断编辑
  }
}
