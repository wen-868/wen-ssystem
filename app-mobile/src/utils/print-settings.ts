/**
 * 开单页 · 打印设置本地偏好
 *
 * 对齐 `shared/decisions/SharePoint/智享全链_8张交易单据_移动端UI_打磨版.html`
 * 的「打印设置」弹层：5 个开关 + 7 个选项。这里只维护用户本机偏好，
 * 不伪造打印机连接、云端绑定或实际出票能力。
 */

export interface PrintSettings {
  autoPrint: boolean
  bluetooth: boolean
  computer: boolean
  cloud: boolean
  cloudBox: boolean
  bluetoothPrinter: string
  computerEnd: string
  cloudSn: string
  cloudBoxBind: string
  paperSize: string
  printContent: string
  printStyle: string
}

export type PrintToggleKey = 'autoPrint' | 'bluetooth' | 'computer' | 'cloud' | 'cloudBox'

export type PrintOptionKey =
  | 'bluetoothPrinter'
  | 'computerEnd'
  | 'cloudSn'
  | 'cloudBoxBind'
  | 'paperSize'
  | 'printContent'
  | 'printStyle'

export interface PrintOptionGroup {
  title: string
  options: readonly string[]
}

export const PRINT_SETTINGS_STORAGE_KEY = 'merchant_print_settings'

export const PRINT_SETTINGS_DEFAULTS: Readonly<PrintSettings> = Object.freeze({
  autoPrint: false,
  bluetooth: false,
  computer: false,
  cloud: false,
  cloudBox: false,
  bluetoothPrinter: '',
  computerEnd: '',
  cloudSn: '',
  cloudBoxBind: '',
  paperSize: '80mm',
  printContent: '全部内容',
  printStyle: '自适应样式',
})

export const PRINT_TOGGLE_KEYS: readonly PrintToggleKey[] = [
  'autoPrint',
  'bluetooth',
  'computer',
  'cloud',
  'cloudBox',
]

export const PRINT_OPTION_KEYS: readonly PrintOptionKey[] = [
  'bluetoothPrinter',
  'computerEnd',
  'cloudSn',
  'cloudBoxBind',
  'paperSize',
  'printContent',
  'printStyle',
]

/** 选项集：蓝牙打印机不再使用固定候选列表，必须来自真实蓝牙扫描结果 */
export const PRINT_OPTION_GROUPS: Record<PrintOptionKey, PrintOptionGroup> = {
  bluetoothPrinter: {
    title: '蓝牙打印机',
    options: [],
  },
  computerEnd: {
    title: '电脑端',
    options: ['财务电脑', '前台电脑', '仓库电脑'],
  },
  cloudSn: {
    title: '设备云序号',
    options: ['SN20260826001', 'SN20260826002'],
  },
  cloudBoxBind: {
    title: '打印云盒',
    options: ['云盒-A1', '云盒-B2'],
  },
  paperSize: {
    title: '纸张尺寸',
    options: ['58mm', '80mm', '110mm'],
  },
  printContent: {
    title: '打印内容',
    options: ['全部内容', '仅商品明细', '仅金额汇总', '自定义'],
  },
  printStyle: {
    title: '打印样式',
    options: ['自适应样式', '精简样式', '详细样式'],
  },
}

export function createDefaultPrintSettings(): PrintSettings {
  return { ...PRINT_SETTINGS_DEFAULTS }
}

/** 只接受合法开关布尔值和当前选项集内的值，避免旧缓存污染本次偏好。 */
export function normalizePrintSettings(raw: unknown): PrintSettings {
  const result = createDefaultPrintSettings()
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return result

  const source = raw as Record<string, unknown>
  for (const key of PRINT_TOGGLE_KEYS) {
    const value = source[key]
    if (typeof value === 'boolean') result[key] = value
  }
  for (const key of PRINT_OPTION_KEYS) {
    const value = source[key]
    if (typeof value !== 'string') continue
    if (key === 'bluetoothPrinter') {
      // 真实扫描到的蓝牙打印机名称/MAC 可任意，最多保留 120 字符
      result.bluetoothPrinter = value.slice(0, 120)
    } else if (PRINT_OPTION_GROUPS[key].options.includes(value)) {
      result[key] = value
    }
  }
  return result
}
