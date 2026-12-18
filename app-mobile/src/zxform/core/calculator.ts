/**
 * ZXForm 计算插件：统一调用 @zhixiang/calc 的动态单位链 / 主单位价 / 基准数量 / 金额算法。
 * 引擎内不另造单位枚举、不重复金额公式（同口径复用共享包）。
 */
import {
    calcLineFromInput,
    calcSalesTotals,
    decomposeBaseQuantity,
    formatBaseQuantity,
    getBaseUnit,
    isQuantityWithinStock,
    calcMaxSellableQuantity,
    normalizeUnitChain,
    resolveMainUnit,
    type RawUnitDefinition,
    type UnitQuantityPart,
} from '@zhixiang/calc'
import type { FormLineCalculation, FormLineItem, FormSummary } from './types'

/** 明细行计算入参（行自带完整动态单位链，允许任意自定义单位名） */
export interface LineCalculationInput {
    id?: string
    skuId?: number | string
    units: RawUnitDefinition[]
    mainUnit?: string
    inputUnit: string
    inputQty: number
    unitPrice: number
    isGift?: boolean
}

/** 按 @zhixiang/calc 计算单行：基准数量、主单位数量、录入单位因子、主单位因子、行金额 */
export function calculateLine(input: LineCalculationInput): FormLineCalculation {
    const units = normalizeUnitChain(input.units || [])
    const main = resolveMainUnit(units, input.mainUnit)
    const mainUnit = main?.name || ''
    const isGift = Boolean(input.isGift) || Number(input.unitPrice) === 0
    const price = isGift ? 0 : Number(input.unitPrice)
    const calc = calcLineFromInput({
        units,
        mainUnit: input.mainUnit,
        unit: input.inputUnit,
        quantity: Number(input.inputQty),
        price,
    })
    return {
        id: String(input.id ?? ''),
        skuId: input.skuId ?? '',
        inputUnit: input.inputUnit,
        inputQty: Number(input.inputQty),
        inputFactor: calc.inputFactor,
        mainUnit,
        mainFactor: calc.mainFactor,
        baseQty: calc.baseQty,
        mainQty: calc.mainQty,
        unitPrice: price,
        amount: calc.amount,
        isGift,
        ok: calc.ok,
        error: calc.error,
    }
}

/** 明细行数组计算（逐行独立；同 SKU 多行不合并，0 元行按 0 金额） */
export function calculateLineItems(rows: FormLineItem[]): FormLineCalculation[] {
    return (Array.isArray(rows) ? rows : []).map((row) =>
        calculateLine({
            id: row.id,
            skuId: row.skuId,
            units: row.units as RawUnitDefinition[],
            mainUnit: row.mainUnit,
            inputUnit: row.inputUnit,
            inputQty: row.inputQty,
            unitPrice: row.unitPrice,
            isGift: row.isGift,
        }),
    )
}

/** 汇总计算（金额由 @zhixiang/calc 汇总口径产出） */
export function calculateSummary(
    rows: FormLineItem[],
    options: { taxEnabled?: boolean; taxRatePercent?: number; shipping?: number } = {},
): FormSummary {
    const calculations = calculateLineItems(rows)
    const goodsAmount = calculations.reduce((sum, line) => sum + (Number.isFinite(line.amount) ? line.amount : 0), 0)
    const totalQtyBase = calculations.reduce((sum, line) => sum + (Number.isFinite(line.baseQty) ? line.baseQty : 0), 0)
    const totals = calcSalesTotals({
        goodsAmount,
        taxEnabled: Boolean(options.taxEnabled),
        taxRatePercent: Number(options.taxRatePercent ?? 0),
        shipping: Number(options.shipping ?? 0),
        kind: 'other',
    })
    return {
        goodsAmount: totals.goodsAmount,
        taxAmount: totals.taxAmount,
        totalAmount: totals.totalAmount,
        totalQtyBase,
        lineCount: rows?.length || 0,
        giftLineCount: calculations.filter((line) => line.isGift).length,
        rows: calculations,
    }
}

/** 基准数量按主单位拆解展示（供汇总/单位链组件使用） */
export function describeBaseQuantity(baseQty: number, units: RawUnitDefinition[], mainUnit?: string): UnitQuantityPart[] {
    return decomposeBaseQuantity(Number(baseQty) || 0, units || [], mainUnit)
}

/** 基准数量格式化展示 */
export function formatQuantity(baseQty: number, units: RawUnitDefinition[], mainUnit?: string): string {
    return formatBaseQuantity(Number(baseQty) || 0, units || [], mainUnit)
}

/** 主单位 / 基准单位查询（只转发共享算法） */
export function resolveRecordMainUnit(units: RawUnitDefinition[], requested?: string) {
    return resolveMainUnit(units || [], requested)
}

export function resolveRecordBaseUnit(units: RawUnitDefinition[]) {
    return getBaseUnit(units || [])
}

/** 当前录入单位是否在库存范围内（库存按基准单位） */
export function withinStock(inputQty: number, stockBase: number | null | undefined, inputFactor: number): boolean {
    return isQuantityWithinStock(inputQty, stockBase, inputFactor)
}

/** 当前录入单位最大可售数量 */
export function maxSellable(stockBase: number | null | undefined, inputFactor: number): number {
    return calcMaxSellableQuantity(stockBase, inputFactor)
}
