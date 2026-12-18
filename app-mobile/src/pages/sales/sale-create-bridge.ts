/**
 * MS-MOB-ZXFORM-SALE-OFFLINE-01 · 销售开单字段桥接器
 *
 * 把销售开单的业务逻辑（明细行、动态单位链、五档价/客户价、手填价保护、同 SKU 多行、
 * 0 元赠送、库存校验、金额计算）从页面模板抽出，作为 ZxFieldBridge 提供给通用
 * ZxFormSection / ZxFormField / ZxFormLineItems。页面组件因此不含逐字段模板与专属大段 SCSS。
 */
import type { Ref } from 'vue'
import { FormModel } from '@/zxform/core/model'
import type { FormLineItem, FormUnitInput } from '@/zxform/core/types'
import type { ZxFieldBridge, ZxFieldBridgeOption } from '@/zxform/renderer/field-bridge'
import {
    calcLineAmount,
    isQuantityWithinStock,
    normalizeUnitChain,
    toBaseQuantity,
    unitFactorOf,
    resolveMainUnit,
} from '@zhixiang/calc'
import { businessSettingsState, formatMoneyNumber, formatPriceNumber, formatQuantityNumber } from '@/utils/business-settings'

export interface SaleCustomerOption {
    id: number | string
    name: string
    mobile?: string
    customerType?: string
    priceTier?: string
}

export interface SaleProductOption {
    skuId: number
    spuId?: number
    skuName?: string
    spuName?: string
    spec?: string
    barcode?: string
    mainUnit?: string
    baseUnit?: string
    units: FormUnitInput[]
    retailPrice?: number | string | null
    wholesalePrice?: number | string | null
    costPrice?: number | string | null
    miniappPrice?: number | string | null
    storePrice?: number | string | null
    availableQty?: number | null
    traceEnabled?: boolean
    spuStatus?: string
    status?: number | string | null
    [key: string]: unknown
}

export interface SaleCreateBridgeDeps {
    model: Ref<FormModel>
    editable: () => boolean
    bump: () => void
    onNeedEdit: () => void
    getCustomers: () => SaleCustomerOption[]
    openCustomerPicker: () => void
    openProductPicker: () => void
    openScanAdd: () => void
    openTraceScan?: (rowId: string) => void
}

function toNumber(value: unknown, fallback = 0): number {
    if (value === null || value === undefined || value === '') return fallback
    const n = Number(value)
    return Number.isFinite(n) ? n : fallback
}

/** 计算单行：全部走 @zhixiang/calc（输入因子/基准数量/行金额） */
export function calculateSaleRow(row: FormLineItem): {
    inputFactor: number
    baseQty: number
    mainUnit: string
    mainFactor: number
    amount: number
} {
    const units = normalizeUnitChain(row.units || [])
    const inputFactor = unitFactorOf(units, row.inputUnit) || 1
    const baseQty = toBaseQuantity(toNumber(row.inputQty, 0), inputFactor)
    const mainUnit = row.mainUnit || resolveMainUnit(units, row.mainUnit)?.name || units[0]?.name || row.inputUnit
    const mainFactor = unitFactorOf(units, mainUnit) || 1
    const amount = calcLineAmount(toNumber(row.unitPrice, 0), baseQty, mainFactor)
    return { inputFactor, baseQty, mainUnit, mainFactor, amount }
}

export function createSaleCreateBridge(deps: SaleCreateBridgeDeps) {
    const settings = businessSettingsState
    const model = () => deps.model.value

    const fmtMoney = (v: unknown): string => formatMoneyNumber(v as any, settings)
    const fmtPrice = (v: unknown): string => formatPriceNumber(v as any, settings)
    const fmtQty = (v: unknown): string => formatQuantityNumber(v as any, settings)

    function rows(): FormLineItem[] {
        return model().getRows('items')
    }

    /** 重算某行金额并把结果写回行（保持手填价与 0 元行不被覆盖） */
    function refreshRow(row: FormLineItem): FormLineItem {
        const calc = calculateSaleRow(row)
        const patch: Partial<FormLineItem> = {
            mainUnit: calc.mainUnit,
            ...(calc as unknown as Record<string, unknown>),
        }
        model().updateRow('items', row.id, patch as Partial<FormLineItem>)
        const fresh = model().getRows('items').find((r) => r.id === row.id)
        return fresh || row
    }

    function recalcAll(): void {
        for (const row of [...rows()]) refreshRow(row)
    }

    function currentCustomer(): SaleCustomerOption | undefined {
        const name = String(model().getValue('customerName') ?? '')
        return deps.getCustomers().find((c) => c.name === name)
    }

    /** 产品 → 明细行（同 SKU 允许多行，不合并；手填价字段保持默认 false） */
    function addProduct(product: SaleProductOption): FormLineItem {
        const units = normalizeUnitChain((product.units || []) as any) as unknown as FormUnitInput[]
        const mainUnit = String(product.mainUnit || resolveMainUnit(units as any, product.mainUnit)?.name || product.baseUnit || units[0]?.name || '')
        const customer = currentCustomer()
        const isWholesale = String(customer?.customerType || '').toUpperCase().includes('WHOLESALE')
        const price = isWholesale ? toNumber(product.wholesalePrice, toNumber(product.retailPrice, 0)) : toNumber(product.retailPrice, 0)
        const row = model().addRow('items', {
            skuId: product.skuId,
            spuId: product.spuId,
            skuName: product.skuName || product.spuName || '',
            productName: product.spuName || product.skuName || '',
            spec: String(product.spec || ''),
            barcode: String(product.barcode || ''),
            inputUnit: mainUnit,
            inputQty: 1,
            unitPrice: price,
            mainUnit,
            units,
            priceType: isWholesale ? 'WHOLESALE' : 'RETAIL',
            priceManual: false,
            priceTiers: {
                retail: product.retailPrice === null || product.retailPrice === undefined || product.retailPrice === '' ? null : toNumber(product.retailPrice),
                wholesale: product.wholesalePrice === null || product.wholesalePrice === undefined || product.wholesalePrice === '' ? null : toNumber(product.wholesalePrice),
            },
            traceEnabled: Boolean(product.traceEnabled),
            traceCodes: [],
            availableQty: product.availableQty === null || product.availableQty === undefined ? null : toNumber(product.availableQty),
            baseUnit: product.baseUnit,
            isGift: price === 0,
        } as Partial<FormLineItem>)
        refreshRow(row)
        deps.bump()
        return row
    }

    /** 客户性质变化：只重定价未手填的行（手填价不被覆盖） */
    function repriceUnlockedRows(): void {
        const customer = currentCustomer()
        const isWholesale = String(customer?.customerType || '').toUpperCase().includes('WHOLESALE')
        for (const row of [...rows()]) {
            if (row.priceManual) continue
            // 使用行价格档快照：若缺失则保留原价
            const tiers = row.priceTiers
            if (tiers) {
                const next = toNumber(isWholesale ? tiers.wholesale : tiers.retail, toNumber(row.unitPrice, 0))
                model().updateRow('items', row.id, {
                    unitPrice: next,
                    priceType: isWholesale ? 'WHOLESALE' : 'RETAIL',
                    isGift: next === 0,
                })
            }
            refreshRow(row)
        }
        deps.bump()
    }

    function itemCount(): number {
        return rows().length
    }
    function goodsAmount(): number {
        return rows().reduce((sum, row) => sum + calcLineAmount(toNumber(row.unitPrice, 0), calculateSaleRow(row).baseQty, calculateSaleRow(row).mainFactor), 0)
    }
    function receivableAmount(): number {
        const discount = toNumber(model().getValue('discountAmount'), 0)
        const rounding = toNumber(model().getValue('roundingAmount'), 0)
        return Math.max(0, goodsAmount() - discount - rounding)
    }

    /** 同 SKU 多行汇总后按库存校验；返回不满足的行描述（空数组=通过） */
    function stockErrors(): string[] {
        if (model().getValue('inventoryCheck') === false) return []
        const need = new Map<string, { name: string; baseQty: number; available: number | null }>()
        for (const row of rows()) {
            const key = String(row.skuId)
            const calc = calculateSaleRow(row)
            const prev = need.get(key)
            const available = row.availableQty === null || row.availableQty === undefined ? null : toNumber(row.availableQty)
            if (prev) {
                prev.baseQty += calc.baseQty
            } else {
                need.set(key, { name: row.productName || row.skuName || String(row.skuId), baseQty: calc.baseQty, available })
            }
        }
        const errors: string[] = []
        for (const entry of need.values()) {
            if (entry.available === null) continue
            if (!isQuantityWithinStock(entry.baseQty, entry.available, 1)) {
                errors.push(`「${entry.name}」库存不足（需 ${fmtQty(entry.baseQty)}，可用 ${fmtQty(entry.available)}）`)
            }
        }
        return errors
    }

    function valueOf(key: string): unknown {
        if (key === 'customerName' || key === 'saleType' || key === 'remark' || key === 'inventoryCheck' || key === 'traceRequired'
            || key === 'customerId' || key === 'storeId' || key === 'storeName' || key === 'clientId' || key === 'idempotencyKey') {
            return model().getValue(key)
        }
        if (key === 'items') return rows()
        if (key === 'itemCount') return itemCount()
        if (key === 'goodsAmount') return fmtMoney(goodsAmount())
        if (key === 'discountAmount') return fmtMoney(model().getValue('discountAmount'))
        if (key === 'receivableAmount') return fmtMoney(receivableAmount())
        return model().getValue(key)
    }

    function setValue(key: string, value: unknown): void {
        if (!deps.editable()) { deps.onNeedEdit(); return }
        if (key === 'items') {
            model().setRows('items', value as FormLineItem[])
            recalcAll()
            deps.bump()
            return
        }
        if (key === 'customerName') {
            const customer = deps.getCustomers().find((c) => c.name === value)
            model().setValue('customerId', customer?.id ?? '')
            model().setValue('customerName', String(value ?? ''))
            // 切换客户性质后：仅未手填行重定价，手填价保持
            repriceUnlockedRows()
            deps.bump()
            return
        }
        model().setValue(key, value)
        deps.bump()
    }

    function optionsOf(key: string): ZxFieldBridgeOption[] {
        if (key === 'customerName') {
            return deps.getCustomers().map((c) => ({ label: c.name, value: c.name }))
        }
        return []
    }

    function callOp(op: string, ...args: unknown[]): unknown {
        switch (op) {
            case 'need-edit': deps.onNeedEdit(); return undefined
            case 'toast': uni.showToast({ title: String(args[0] ?? ''), icon: 'none' }); return undefined
            case 'field-changed': deps.bump(); return undefined
            case 'category-picker':
            case 'customer-picker': deps.openCustomerPicker(); return undefined
            case 'open-product-picker': deps.openProductPicker(); return undefined
            case 'scan': deps.openScanAdd(); return undefined
            case 'line-add': deps.openProductPicker(); return undefined
            case 'trace-scan': deps.openTraceScan?.(String(args[0] ?? '')); return undefined
            case 'line-remove': {
                model().removeRow('items', String(args[0] ?? ''))
                deps.bump()
                return undefined
            }
            case 'line-update': {
                const payload = (args[0] || {}) as { id?: string; patch?: Partial<FormLineItem> }
                if (!payload.id || !payload.patch) return undefined
                const patch = { ...payload.patch }
                if (patch.unitPrice !== undefined && patch.priceManual === undefined) patch.priceManual = true
                model().updateRow('items', payload.id, patch)
                const row = model().getRows('items').find((r) => r.id === payload.id)
                if (row) refreshRow(row)
                deps.bump()
                return undefined
            }
            case 'line-reprice-rows': repriceUnlockedRows(); return undefined
            case 'line-amount': {
                const row = args[0] as FormLineItem
                return row ? fmtMoney(calculateSaleRow(row).amount) : fmtMoney(0)
            }
            case 'line-gift': {
                const row = args[0] as FormLineItem
                return Boolean(row && (row.isGift || toNumber(row.unitPrice, 0) === 0))
            }
            case 'derived': {
                const d = String(args[0] ?? '')
                if (d === 'itemCount') return String(itemCount())
                if (d === 'goodsAmount') return fmtMoney(goodsAmount())
                if (d === 'discountAmount') return fmtMoney(model().getValue('discountAmount'))
                if (d === 'receivableAmount') return fmtMoney(receivableAmount())
                return ''
            }
            case 'stock-errors': return stockErrors()
            case 'goods-amount': return goodsAmount()
            case 'receivable-amount': return receivableAmount()
            case 'fmt-price': return fmtPrice(args[0])
            case 'fmt-qty': return fmtQty(args[0])
            case 'rows': return rows()
            case 'recalc-all': recalcAll(); return undefined
            default: return undefined
        }
    }

    const bridge: ZxFieldBridge = {
        get editable() { return deps.editable() },
        value: valueOf,
        set: setValue,
        options: optionsOf,
        call: callOp,
    }

    return {
        bridge,
        addProduct,
        repriceUnlockedRows,
        recalcAll,
        stockErrors,
        itemCount,
        goodsAmount,
        receivableAmount,
        fmtMoney,
        fmtPrice,
        fmtQty,
    }
}
