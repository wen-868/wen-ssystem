/**
 * MS-MOB-NATIVE-PRINT-01 · 原生打印能力回归
 *
 * 覆盖：
 *  - 原生插件 PrintManagerModule.java 是真实 Android 实现（蓝牙 SPP + ESC/POS），无占位/空回调/固定候选
 *  - 打印设置页使用真实蓝牙扫描/连接结果，不再有固定候选打印机列表
 *  - 开单自动打印（autoPrint）、打印记录「重打」真实调用打印驱动并回写 SUCCESS/FAILED 记录
 *  - 失败态不伪成功；权限拒绝/蓝牙关闭/断开/离线/缺纸错误映射
 *  - 打印模板金额小数位跟随全局业务设置
 */
import { describe, it, expect, vi, beforeEach } from 'vitest'
import { existsSync, readFileSync, statSync } from 'node:fs'
import { resolve } from 'node:path'

const h = vi.hoisted(() => {
    const state: { manager: any; postCalls: Array<{ url: string; body: any }> } = {
        manager: null,
        postCalls: [],
    }
    ;(globalThis as any).uni = {
        getStorageSync: () => '',
        setStorageSync: () => undefined,
        removeStorageSync: () => undefined,
        showToast: () => undefined,
        requireNativePlugin: () => state.manager,
    }
    return state
})

vi.mock('@/api/request', () => ({
    post: vi.fn(async (url: string, body: any) => {
        h.postCalls.push({ url, body })
        return { id: 1 }
    }),
    get: vi.fn(async () => ({})),
}))
vi.mock('@/api/modules/sys-config', () => ({
    sysConfigApi: { getAll: vi.fn().mockResolvedValue({ all: [] }) },
}))
vi.mock('@/api/storage', () => ({
    getUser: () => ({ id: 7, storeId: 3 }),
}))

import {
    PrintError,
    buildSaleBillLines,
    parseStoredPrintLines,
    reprintPrintRecord,
    checkConnected,
    search,
    connect,
    printSaleBill,
} from '@/native/print'
import { mergeBusinessSettingsCache } from '@/utils/business-settings'
import { normalizePrintSettings, PRINT_OPTION_GROUPS } from '@/utils/print-settings'

const ROOT = resolve(__dirname, '..')
const read = (p: string) => readFileSync(resolve(ROOT, p), 'utf8')
const pluginJava = read('nativeplugins/PrintManager/android/io/zhixiang/print/PrintManagerModule.java')
const printSettingsVue = read('src/pages-sub/admin/print/print-settings.vue')
const printRecordsVue = read('src/pages-sub/admin/print/print-records.vue')
const createSaleVue = read('src/pages/sales/create-sale.vue')
const printTs = read('src/native/print.ts')

function resetState() {
    h.manager = null
    h.postCalls.length = 0
}

beforeEach(() => resetState())

describe('原生插件实现（真实 Android 蓝牙 SPP + ESC/POS，非占位）', () => {
    it('删除占位/固定候选实现，包含真实蓝牙扫描、连接、RFCOMM/SPP 与 ESC/POS 指令', () => {
        // 真实实现：不得保留占位文案
        expect(pluginJava).not.toMatch(/占位实现|占位源码|placeholder/i)
        // 真实 USB 不适用；明确使用 Android BluetoothAdapter + BluetoothSocket
        expect(pluginJava).toContain('BluetoothAdapter')
        expect(pluginJava).toContain('BluetoothSocket')
        expect(pluginJava).toContain('createRfcommSocketToServiceRecord')
        expect(pluginJava).toContain('00001101-0000-1000-8000-00805F9B34FB')
        expect(pluginJava).toContain('startDiscovery()')
        expect(pluginJava).toContain('BluetoothDevice.ACTION_FOUND')
        expect(pluginJava).toContain('getOutputStream()')
        expect(pluginJava).toContain('BluetoothManager')
        // ESC/POS：初始化 ESC @、对齐 ESC a、加粗 ESC E、字号 GS !、走纸 ESC d
        expect(pluginJava).toContain('0x1B')
        expect(pluginJava).toContain('0x40')
        expect(pluginJava).toContain('0x61')
        expect(pluginJava).toContain('0x64')
        expect(pluginJava).toContain('GS')
        // 运行时权限：Android 12+ 蓝牙权限与定位权限
        expect(pluginJava).toContain('BLUETOOTH_SCAN')
        expect(pluginJava).toContain('BLUETOOTH_CONNECT')
        expect(pluginJava).toContain('ACCESS_FINE_LOCATION')
        expect(pluginJava).toContain('requestPermissions')
        // 不得搬用桌面方案
        expect(pluginJava).not.toMatch(/PowerShell|powershell|Electron|COM\d|java\.awt\.print|javax\.print/)
        // 真实回调：所有 UniJSMethod 入口都有 invoke(...) 回调路径（无空回调）
        const methods = pluginJava.match(/@UniJSMethod\s+public void \w+/g) || []
        expect(methods.length).toBeGreaterThanOrEqual(8)
        const invokes = pluginJava.match(/\binvoke\(/g) || []
        expect(invokes.length).toBeGreaterThanOrEqual(methods.length)
        // 每个公开方法体必须引用 invoke/callback（无空回调方法）
        expect(pluginJava).not.toMatch(/@UniJSMethod\s+public void \w+\([^)]*\)\s*\{\s*(Log\.i[^}]*)?\}/)
        // 搜索必须有 10s 发现窗口 + 权限/蓝牙/连接失败错误回调
        expect(pluginJava).toContain('DISCOVERY_TIMEOUT_MS')
        expect(pluginJava).toContain('bluetoothEnabled')
        expect(pluginJava).toContain('permissionDenied')
        expect(pluginJava).toContain('outOfPaper')
    })

    it('manifest 注册 PrintManager 插件并声明蓝牙/定位权限', () => {
        const manifest = JSON.parse(read('manifest.json'))
        const srcManifest = JSON.parse(read('src/manifest.json'))
        expect(manifest['app-plus'].nativePlugins.PrintManager.__plugin_info__.name).toBe('PrintManager')
        expect(srcManifest['app-plus'].nativePlugins.PrintManager.__plugin_info__.name).toBe('PrintManager')
        expect(manifest['app-plus'].distribute.plugins).toBeUndefined()
        expect(manifest['app-plus'].nativePlugins['ZXing-Scanner']).toBeUndefined()
        const packageJson = JSON.parse(read('nativeplugins/PrintManager/package.json'))
        expect(packageJson._dp_type).toBe('nativeplugin')
        expect(packageJson._dp_nativeplugin.android.integrateType).toBe('aar')
        expect(packageJson._dp_nativeplugin.android.plugins[0]).toEqual({
            type: 'module',
            name: 'PrintManager',
            class: 'io.zhixiang.print.PrintManagerModule',
        })
        const permissionText = JSON.stringify(manifest)
        expect(permissionText).toContain('BLUETOOTH_SCAN')
        expect(permissionText).toContain('BLUETOOTH_CONNECT')
        expect(permissionText).toContain('ACCESS_FINE_LOCATION')
    })

    it('原生编译产物 AAR 已提交（PrintManagerModule 已用真实 DCloud SDK 编译打包）', () => {
        const aar = resolve(ROOT, 'nativeplugins/PrintManager/android/PrintManager-release.aar')
        expect(existsSync(aar)).toBe(true)
        expect(statSync(aar).size).toBeGreaterThan(5000)
    })
})

describe('打印设置页：真实设备扫描与连接，不使用固定候选', () => {
    it('打印设置不使用固定候选打印机列表', () => {
        expect(PRINT_OPTION_GROUPS.bluetoothPrinter.options).toEqual([])
        for (const fake of ['Xprinter-58', '佳博GP-80', '启锐QR-365', '得力DL-581']) {
            expect(printSettingsVue).not.toContain(fake)
        }
    })

    it('页面接线真实扫描/连接/断开/状态查询与空态、错误态、重试', () => {
        expect(printSettingsVue).toContain("from '@/native/print'")
        expect(printSettingsVue).toContain('searchPrinters')
        expect(printSettingsVue).toContain('connectPrinter')
        expect(printSettingsVue).toContain('disconnectPrinter')
        expect(printSettingsVue).toContain('checkPrinterConnected')
        expect(printSettingsVue).toContain('搜索蓝牙打印机')
        expect(printSettingsVue).toContain('未发现蓝牙打印机')
        expect(printSettingsVue).toContain('重试')
        expect(printSettingsVue).toContain('discoveredPrinters')
        expect(printSettingsVue).toContain('connectBluetoothPrinter')
        // 不得使用写死的候选值填充设备列表
        expect(printSettingsVue).not.toContain('PRINT_OPTION_GROUPS[key].options')
    })

    it('扫描到的真实蓝牙打印机名称可写入并回读设置（不被固定候选拒绝）', () => {
        const s = normalizePrintSettings({ bluetoothPrinter: 'Xprinter XP-58II (AA:BB:CC:DD:EE:FF)', autoPrint: true })
        expect(s.bluetoothPrinter).toBe('Xprinter XP-58II (AA:BB:CC:DD:EE:FF)')
        expect(s.autoPrint).toBe(true)
        // 非蓝牙的其他选项仍按选项集归一化
        expect(normalizePrintSettings({ paperSize: '不存在的尺寸' }).paperSize).toBe('80mm')
    })
})

describe('autoPrint / 重打：真实驱动打印并回写记录状态', () => {
    it('开单自动打印接线：autoPrint + 蓝牙开启时调用 printSaleBill 使用真实单据号', () => {
        expect(createSaleVue).toContain('maybeAutoPrintSale(billNo)')
        expect(createSaleVue).toContain('autoPrint')
        expect(createSaleVue).toContain('normalizePrintSettings(uni.getStorageSync(PRINT_SETTINGS_STORAGE_KEY))')
        expect(createSaleVue).toContain('await printSaleBill(data)')
        expect(createSaleVue).toMatch(/data\.billNo = billNo \|\| data\.billNo/)
        // 自动打印失败时给出可见错误提示（不伪报成功）
        expect(createSaleVue).toContain("flowError.value = err?.message || '自动打印失败'")
    })

    it('打印记录页「重打」调用真实打印驱动而非仅调用记录复制接口', () => {
        expect(printRecordsVue).toContain('reprintPrintRecord')
        expect(printRecordsVue).not.toContain('printApi.reprint(')
        expect(printTs).toContain('export async function reprintPrintRecord')
        expect(printTs).toContain('manager.printRawLines({ lines }')
        // 重打记录回写：REPRINT + originalId + SUCCESS/FAILED
        expect(printTs).toContain("billType: 'REPRINT'")
        expect(printTs).toContain('originalId: record.id')
    })

    it('重打成功 → 回写 REPRINT SUCCESS 记录；失败 → 抛 PrintError 并回写 FAILED + 错误原因', async () => {
        const record = {
            id: 42,
            bill_type: 'SALE_BILL' as const,
            bill_no: 'XS202612180001',
            printer_mac: 'AA:BB:CC:DD:EE:FF',
            print_content: JSON.stringify([{ type: 'text', content: '测试小票', align: 'left' }]),
            copies: 1,
        }
        // 成功
        h.manager = {
            printRawLines: (_opt: any, cb: (res: any) => void) => cb({ success: true }),
        }
        const ok = await reprintPrintRecord(record)
        expect(ok.success).toBe(true)
        const okCall = h.postCalls.find((c) => c.body.status === 'SUCCESS')
        expect(okCall).toBeTruthy()
        expect(okCall?.url).toBe('/admin/print/records')
        expect(okCall?.body.billType).toBe('REPRINT')
        expect(okCall?.body.originalId).toBe(42)
        expect(okCall?.body.copies).toBe(1)

        // 失败（缺纸）：不得伪成功，写 FAILED + errorMsg
        h.postCalls.length = 0
        h.manager = {
            printRawLines: (_opt: any, cb: (res: any) => void) => cb({ success: false, error: '打印机缺纸，请装入打印纸后重试', outOfPaper: true }),
        }
        let err: any = null
        try {
            await reprintPrintRecord(record)
        } catch (e) {
            err = e
        }
        expect(err).toBeInstanceOf(PrintError)
        expect(err.errorType).toBe('out_of_paper')
        const failCall = h.postCalls.find((c) => c.body.status === 'FAILED')
        expect(failCall?.body.errorMsg).toContain('缺纸')
        expect(failCall?.body.originalId).toBe(42)

        // 非 App（原生插件不可用）：失败记录同样回写 FAILED，并抛 device_not_supported
        h.postCalls.length = 0
        h.manager = null
        let err2: any = null
        try {
            await reprintPrintRecord(record)
        } catch (e) {
            err2 = e
        }
        expect(err2).toBeInstanceOf(PrintError)
        expect(err2.errorType).toBe('device_not_supported')
        expect(h.postCalls.some((c) => c.body.status === 'FAILED')).toBe(true)
    })
})

describe('错误映射与真实连接状态', () => {
    it('checkConnected 只认真实 connected 字段（success 不等于已连接）', async () => {
        h.manager = { isConnected: (cb: (res: any) => void) => cb({ success: true, connected: false }) }
        expect(await checkConnected()).toBe(false)
        h.manager = { isConnected: (cb: (res: any) => void) => cb({ success: true, connected: true }) }
        expect(await checkConnected()).toBe(true)
    })

    it('搜索/连接错误映射：权限拒绝、蓝牙关闭、断开、离线', async () => {
        const expectType = async (fn: () => Promise<unknown>, type: string) => {
            let error: any = null
            try {
                await fn()
            } catch (e) {
                error = e
            }
            expect(error).toBeInstanceOf(PrintError)
            expect(error.errorType).toBe(type)
        }
        h.manager = {
            searchPrinters: (cb: (res: any) => void) => cb({ success: false, error: '未授予蓝牙权限（BLUETOOTH_SCAN/BLUETOOTH_CONNECT），请授权后重试', permissionDenied: true }),
        }
        await expectType(() => search(), 'permission_denied')
        h.manager = {
            searchPrinters: (cb: (res: any) => void) => cb({ success: false, error: '蓝牙未开启，请先开启蓝牙后重试', bluetoothEnabled: false }),
        }
        await expectType(() => search(), 'bluetooth_disabled')
        h.manager = {
            connectPrinter: (_o: any, cb: (res: any) => void) => cb({ success: false, error: '打印失败（连接已断开）: Socket closed' }),
        }
        await expectType(() => connect('AA:BB:CC:DD:EE:FF'), 'disconnected')
        h.manager = {
            connectPrinter: (_o: any, cb: (res: any) => void) => cb({ success: false, error: '打印机离线 unreachable' }),
        }
        await expectType(() => connect('AA:BB:CC:DD:EE:FF'), 'device_offline')
    })

    it('打印失败不伪成功：原生失败回调 → reject 且写 FAILED 记录', async () => {
        h.manager = {
            printSaleBill: (_o: any, cb: (res: any) => void) => cb({ success: false, error: '打印机缺纸' }),
        }
        const data = {
            storeName: '测试门店',
            billNo: 'XS-FAIL-1',
            createdAt: '2026-12-18 01:00:00',
            cashierName: '甲',
            items: [{ name: '商品A', quantity: 1, unitPrice: 10, subtotal: 10 }],
            totalAmount: 10,
            discount: 0,
            payableAmount: 10,
            paymentMethod: '现金',
            paidAmount: 10,
        }
        let error: any = null
        try {
            await printSaleBill(data as any)
        } catch (e) {
            error = e
        }
        expect(error).toBeInstanceOf(PrintError)
        expect(error.errorType).toBe('out_of_paper')
        const failed = h.postCalls.find((c) => c.body.status === 'FAILED')
        expect(failed).toBeTruthy()
        expect(failed?.body.billType).toBe('SALE_BILL')
        expect(failed?.body.errorMsg).toContain('缺纸')
        expect(h.postCalls.some((c) => c.body.status === 'SUCCESS')).toBe(false)
    })
})

describe('打印模板金额/单位排版与全局小数位设置', () => {
    it('buildSaleBillLines 遵循全局价格小数位设置（2 位 / 3 位切换生效）', () => {
        const data = {
            storeName: '测试门店',
            billNo: 'XS-TPL-1',
            createdAt: '2026-12-18 01:00:00',
            cashierName: '甲',
            items: [{ name: '商品A', quantity: 2, unitPrice: 12.5, subtotal: 25 }],
            totalAmount: 25,
            discount: 0,
            payableAmount: 25,
            paymentMethod: '现金',
            paidAmount: 25,
        }
        mergeBusinessSettingsCache({ price_decimal_places: '2' })
        const lines2 = buildSaleBillLines(data as any)
        expect(lines2.some((l) => l.type === 'table' && l.columns.some((c) => c.text === '12.50'))).toBe(true)

        mergeBusinessSettingsCache({ price_decimal_places: '3' })
        const lines3 = buildSaleBillLines(data as any)
        expect(lines3.some((l) => l.type === 'table' && l.columns.some((c) => c.text === '12.500'))).toBe(true)

        // 复位为默认两位，避免污染其他用例
        mergeBusinessSettingsCache({ price_decimal_places: '2' })
    })

    it('parseStoredPrintLines 兼容 PrintLine[] / SaleBillPrintData / 纯文本', () => {
        const lines = parseStoredPrintLines(JSON.stringify([{ type: 'text', content: 'A', align: 'left' }]))
        expect(lines).toEqual([{ type: 'text', content: 'A', align: 'left' }])
        const rebuilt = parseStoredPrintLines(JSON.stringify({
            storeName: '店',
            billNo: 'B1',
            createdAt: '2026-12-18 01:00:00',
            cashierName: '甲',
            items: [{ name: '商品A', quantity: 1, unitPrice: 1, subtotal: 1 }],
            totalAmount: 1,
            discount: 0,
            payableAmount: 1,
            paymentMethod: '现金',
            paidAmount: 1,
        }))
        expect(rebuilt.some((l) => l.type === 'table')).toBe(true)
        const text = parseStoredPrintLines('第一行\n第二行')
        expect(text).toHaveLength(2)
        expect(text[0]).toMatchObject({ type: 'text', content: '第一行' })
    })
})
