/**
 * 统一记录列表格式化出口：金额/数量一律走全局小数位设置（business-settings），
 * 领域适配器不得绕过它直出原始数值（mutation 会注入直出并判红）。
 */
import { businessSettingsState, formatMoneyNumber, formatQuantityNumber } from '@/utils/business-settings'

export function zxMoney(value: number | string | null | undefined): string {
    if (value === null || value === undefined || value === '') return '暂无数据'
    const n = Number(value)
    if (!Number.isFinite(n)) return '暂无数据'
    return formatMoneyNumber(n, businessSettingsState)
}

/** 带 ¥ 符号的金额展示；缺失值保持「暂无数据」而不是 ¥0 */
export function zxMoneySymbol(value: number | string | null | undefined): string {
    if (value === null || value === undefined || value === '') return '暂无数据'
    const n = Number(value)
    if (!Number.isFinite(n)) return '暂无数据'
    return '¥' + formatMoneyNumber(n, businessSettingsState)
}

export function zxQty(value: number | string | null | undefined): string {
    if (value === null || value === undefined || value === '') return '0'
    const n = Number(value)
    if (!Number.isFinite(n)) return '0'
    return formatQuantityNumber(n, businessSettingsState)
}
