/**
 * 开单页 · 打印设置（原型对齐）
 *
 * 守护两件事：
 * 1. 原型中的 5 个开关、7 个选项、默认值完整在场，旧缓存中的非法值不得污染设置；
 * 2. 开单页三点入口确实打开打印设置弹层，而不是继续跳到打印记录页。
 *
 * 这里不执行真实打印；打印机、电脑端、云序号、云盒均只作为本机偏好保存。
 */
import { describe, it, expect } from 'vitest'
import { readFileSync } from 'node:fs'
import { join, dirname } from 'node:path'
import { fileURLToPath } from 'node:url'
import {
  PRINT_OPTION_GROUPS,
  PRINT_OPTION_KEYS,
  PRINT_SETTINGS_DEFAULTS,
  PRINT_TOGGLE_KEYS,
  createDefaultPrintSettings,
  normalizePrintSettings,
} from '@/utils/print-settings'

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..')
const read = (p: string) => readFileSync(join(ROOT, p), 'utf8')

describe('打印设置 · 原型字段完整性', () => {
  it('5 个开关和 7 个选项均在场，且默认值与原型一致', () => {
    expect(PRINT_TOGGLE_KEYS).toEqual(['autoPrint', 'bluetooth', 'computer', 'cloud', 'cloudBox'])
    expect(PRINT_OPTION_KEYS).toEqual([
      'bluetoothPrinter',
      'computerEnd',
      'cloudSn',
      'cloudBoxBind',
      'paperSize',
      'printContent',
      'printStyle',
    ])
    expect(PRINT_SETTINGS_DEFAULTS).toMatchObject({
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
  })

  it('每个选项标题和选项值与原型逐项一致', () => {
    expect(PRINT_OPTION_GROUPS.bluetoothPrinter.options).toEqual([
      'Xprinter-58',
      '佳博GP-80',
      '启锐QR-365',
      '得力DL-581',
    ])
    expect(PRINT_OPTION_GROUPS.computerEnd.options).toEqual(['财务电脑', '前台电脑', '仓库电脑'])
    expect(PRINT_OPTION_GROUPS.cloudSn.options).toEqual(['SN20260826001', 'SN20260826002'])
    expect(PRINT_OPTION_GROUPS.cloudBoxBind.options).toEqual(['云盒-A1', '云盒-B2'])
    expect(PRINT_OPTION_GROUPS.paperSize.options).toEqual(['58mm', '80mm', '110mm'])
    expect(PRINT_OPTION_GROUPS.printContent.options).toEqual([
      '全部内容',
      '仅商品明细',
      '仅金额汇总',
      '自定义',
    ])
    expect(PRINT_OPTION_GROUPS.printStyle.options).toEqual(['自适应样式', '精简样式', '详细样式'])
  })
})

describe('打印设置 · 本地缓存归一化', () => {
  it('合法旧值可恢复，未知键和非法值回退默认', () => {
    const settings = normalizePrintSettings({
      autoPrint: true,
      bluetooth: 'yes',
      paperSize: '58mm',
      printStyle: '不存在',
      unknown: 1,
    })
    expect(settings.autoPrint).toBe(true)
    expect(settings.bluetooth).toBe(false)
    expect(settings.paperSize).toBe('58mm')
    expect(settings.printStyle).toBe('自适应样式')
    expect((settings as unknown as Record<string, unknown>).unknown).toBeUndefined()
  })

  it('空值、数组和字符串缓存都安全回退默认值', () => {
    const defaults = createDefaultPrintSettings()
    expect(normalizePrintSettings(null)).toEqual(defaults)
    expect(normalizePrintSettings([])).toEqual(defaults)
    expect(normalizePrintSettings('{"autoPrint":true}')).toEqual(defaults)
  })

  it('默认设置返回独立对象，修改副本不污染共享默认值', () => {
    const a = createDefaultPrintSettings()
    a.autoPrint = true
    expect(createDefaultPrintSettings().autoPrint).toBe(false)
  })
})

describe('打印设置 · 开单页入口接线', () => {
  it('单据页只保留打印动作，不再内嵌打印设置入口', () => {
    const src = read('src/pages/sales/create-sale.vue')
    expect(src).toMatch(/function onMoreMenu\(\) \{\s*quickPrintVisible\.value = true/)
    expect(src).not.toMatch(/key: 'settings', label: '打印设置'/)
    expect(src).not.toContain("uni.navigateTo({ url: '/pages-sub/admin/print/print-settings' })")
    expect(src).not.toContain('v-if="printSettingsVisible"')
    expect(src).not.toContain('.print-settings-body')
    expect(src).toContain('quick-print-item')
    expect(src).toContain('zxQuickPrintDrop')
    const page = read('src/pages-sub/admin/print/print-settings.vue')
    expect(page).toContain('>单据保存后立即打印<')
    expect(page).toContain('>选择打印设备<')
    expect(page).toContain('>蓝牙打印设置<')
    expect(page).toContain('v-for="item in toggleItems"')
    expect(page).toContain('v-for="item in deviceItems"')
    expect(page).toContain('v-for="item in bluetoothItems"')
    expect(page).toContain('v-for="option in activeOptions"')
  })
})
