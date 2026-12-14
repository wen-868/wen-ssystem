/**
 * 全站 UI 主题中心（唯一出处）
 *
 * 字号只允许以下 7 档，页面不再自行新增字号；
 * 标准卡片、按钮、输入框、导航栏等尺寸和阴影统一从这里下发 CSS 变量。
 */
export const UI_THEME = {
  fontFamily: '-apple-system, BlinkMacSystemFont, "PingFang SC", "HarmonyOS Sans SC", "Noto Sans SC", "Microsoft YaHei", "Helvetica Neue", Arial, sans-serif',
  typography: {
    /** 角标、时间、极小辅助信息：11px */
    micro: '22rpx',
    /** 次要说明、标签：13px */
    caption: '26rpx',
    /** 正文：15px */
    body: '30rpx',
    /** 强调正文、卡片标题：17px */
    subtitle: '34rpx',
    /** 页面/模块标题：19px */
    title: '38rpx',
    /** 大标题、重点数字：22px */
    headline: '44rpx',
    /** 金额/核心经营数字：26px */
    display: '52rpx',
  },
  icon: {
    lg: '76rpx',
    xl: '114rpx',
  },
  card: {
    background: '#ffffff',
    border: 'rgba(15, 23, 42, 0.035)',
    radius: '30rpx',
    padding: '32rpx',
    minHeight: '280rpx',
    listHeight: '184rpx',
    sectionGap: '24rpx',
    titleFont: '34rpx',
    labelFont: '26rpx',
    descFont: '26rpx',
    valueFont: '38rpx',
    iconGap: '12rpx',
    /** 图标列与文字列的统一对齐网格：图标框、内部图标、行间距全局一致 */
    iconBox: '64rpx',
    iconInner: '32rpx',
    iconRadius: '16rpx',
    rowGap: '24rpx',
    /** 信息行统一字重：名称与说明都不加粗，金额与状态才强调 */
    infoWeight: '400',
    /** 卡片信息名称用正文档，说明统一用标签档 */
    infoNameFont: '30rpx',
    infoLabelFont: '26rpx',
    infoDescFont: '26rpx',
    /** 图标与文字垂直对齐基准 */
    iconAlign: 'middle',
    iconLineHeight: '1',
    /** 待办/紧凑列表行：标题比卡片主标题低一档，说明与徽标用 micro */
    listTitleFont: '26rpx',
    listDescFont: '22rpx',
    listBadgeFont: '22rpx',
    shadow: '0 6rpx 20rpx rgba(15, 23, 42, 0.05), 0 1rpx 4rpx rgba(15, 23, 42, 0.025)',
  },
  button: {
    height: '88rpx',
    radius: '44rpx',
  },
  input: {
    height: '80rpx',
    radius: '40rpx',
  },
  chip: {
    height: '64rpx',
    radius: '32rpx',
  },
  header: {
    height: '88rpx',
    backSize: '88rpx',
    backIcon: '36rpx',
  },
  tabbar: {
    height: '112rpx',
  },
} as const

export type UITheme = typeof UI_THEME

export function applyUITheme(root?: HTMLElement | null) {
  if (typeof document === 'undefined') return
  const el = root ?? document.documentElement
  if (!el?.style) return
  const set = (name: string, value: string) => el.style.setProperty(name, toCssUnit(value))
  const rpxToPx = (n: number): string => {
    const width = typeof window !== 'undefined' ? window.innerWidth || 375 : 375
    const px = typeof uni !== 'undefined' && typeof uni.upx2px === 'function'
      ? uni.upx2px(n)
      : (n * width) / 750
    return `${px}px`
  }
  const toCssUnit = (value: string): string => {
    if (!value.includes('rpx')) return value
    // rpx 只有经过 uni 编译器才会转换；JS 写入 CSS 变量必须转成 px（含阴影等复合值）
    return value.replace(/(-?\d+(?:\.\d+)?)rpx/g, (_match, num) => rpxToPx(Number(num)))
  }

  set('--zx-font-family', UI_THEME.fontFamily)
  Object.entries(UI_THEME.typography).forEach(([key, value]) => set(`--zx-font-${key}`, value))
  Object.entries(UI_THEME.icon).forEach(([key, value]) => set(`--zx-icon-${key}`, value))

  set('--zx-card-bg', UI_THEME.card.background)
  set('--zx-card-border', UI_THEME.card.border)
  set('--zx-card-radius', UI_THEME.card.radius)
  set('--zx-card-padding', UI_THEME.card.padding)
  set('--zx-card-min-height', UI_THEME.card.minHeight)
  set('--zx-list-card-height', UI_THEME.card.listHeight)
  set('--zx-card-shadow', UI_THEME.card.shadow)
  set('--zx-card-section-gap', UI_THEME.card.sectionGap)
  set('--zx-card-title-font', UI_THEME.card.titleFont)
  set('--zx-card-label-font', UI_THEME.card.labelFont)
  set('--zx-card-desc-font', UI_THEME.card.descFont)
  set('--zx-card-value-font', UI_THEME.card.valueFont)
  set('--zx-card-icon-gap', UI_THEME.card.iconGap)
  set('--zx-icon-box', UI_THEME.card.iconBox)
  set('--zx-icon-inner', UI_THEME.card.iconInner)
  set('--zx-icon-radius', UI_THEME.card.iconRadius)
  set('--zx-row-gap', UI_THEME.card.rowGap)
  set('--zx-info-weight', UI_THEME.card.infoWeight)
  set('--zx-info-name-font', UI_THEME.card.infoNameFont)
  set('--zx-info-label-font', UI_THEME.card.infoLabelFont)
  set('--zx-info-desc-font', UI_THEME.card.infoDescFont)
  set('--zx-icon-align', UI_THEME.card.iconAlign)
  set('--zx-icon-line-height', UI_THEME.card.iconLineHeight)
  set('--zx-list-title-font', UI_THEME.card.listTitleFont)
  set('--zx-list-desc-font', UI_THEME.card.listDescFont)
  set('--zx-list-badge-font', UI_THEME.card.listBadgeFont)

  set('--zx-button-height', UI_THEME.button.height)
  set('--zx-button-radius', UI_THEME.button.radius)
  set('--zx-input-height', UI_THEME.input.height)
  set('--zx-input-radius', UI_THEME.input.radius)
  set('--zx-chip-height', UI_THEME.chip.height)
  set('--zx-chip-radius', UI_THEME.chip.radius)

  set('--zx-header-height', UI_THEME.header.height)
  set('--zx-back-size', UI_THEME.header.backSize)
  set('--zx-back-icon', UI_THEME.header.backIcon)
  set('--zx-tabbar-height', UI_THEME.tabbar.height)
}
