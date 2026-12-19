/**
 * MS-MOB-ZXFORM-FORM-SET-02 · 其余核心表单族通用字段桥接器
 *
 * 8 个模板族共用同一套 ZxFormSection / ZxFormField / ZxFormLineItems：
 * 业务差异只在模板定义与这里的目标单据类型/载荷映射，页面不含逐字段模板。
 * 金额与单位换算统一走 @zhixiang/calc；同商品多行不合并、0 元赠送保留、手填价不覆盖。
 */
import type { Ref } from 'vue'
import { FormModel } from '@/zxform/core/model'
import type { FormLineItem, FormUnitInput } from '@/zxform/core/types'
import type { ZxFieldBridge, ZxFieldBridgeOption } from '@/zxform/renderer/field-bridge'
import { calcLineAmount, normalizeUnitChain, resolveMainUnit, toBaseQuantity, unitFactorOf } from '@zhixiang/calc'
import { businessSettingsState, formatMoneyNumber, formatPriceNumber, formatQuantityNumber } from '@/utils/business-settings'
import type { LocalDocumentItemInput } from '@/offline/repositories/local-documents'
import type { FormSetDocKey } from '@/offline/repositories/form-documents'

export interface FormSetProductOption {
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
    availableQty?: number | null
    [key: string]: unknown
}

function toNumber(value: unknown, fallback = 0): number {
    if (value === null || value === undefined || value === '') return fallback
    const n = Number(value)
    return Number.isFinite(n) ? n : fallback
}

/** 计算单行（全部走 @zhixiang/calc）：输入因子/基准数量/主单位/主单位因子/行金额 */
export function calculateFormSetRow(row: FormLineItem): {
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

export interface FormSetBridgeDeps {
    model: Ref<FormModel>
    editable: () => boolean
    bump: () => void
    onNeedEdit: () => void
    openProductPicker: () => void
    openScanAdd: () => void
}

export function createFormSetBridge(deps: FormSetBridgeDeps) {
    const settings = businessSettingsState
    const model = () => deps.model.value
    const fmtMoney = (v: unknown): string => formatMoneyNumber(v as any, settings)
    const fmtPrice = (v: unknown): string => formatPriceNumber(v as any, settings)
    const fmtQty = (v: unknown): string => formatQuantityNumber(v as any, settings)

    function rows(): FormLineItem[] {
        const value = model().getValue('items')
        return Array.isArray(value) ? (value as FormLineItem[]) : []
    }

    function refreshRow(row: FormLineItem): FormLineItem {
        const calc = calculateFormSetRow(row)
        model().updateRow('items', row.id, {
            mainUnit: calc.mainUnit,
            inputFactor: calc.inputFactor,
            baseQty: calc.baseQty,
            mainFactor: calc.mainFactor,
            amount: calc.amount,
            isGift: Boolean(row.isGift || toNumber(row.unitPrice, 0) === 0),
        } as Partial<FormLineItem>)
        return model().getRows('items').find((r) => r.id === row.id) || row
    }

    function recalcAll(): void {
        for (const row of [...rows()]) refreshRow(row)
    }

    function addProduct(product: FormSetProductOption): FormLineItem {
        const units = normalizeUnitChain((product.units || []) as any) as unknown as FormUnitInput[]
        const mainUnit = String(product.mainUnit || resolveMainUnit(units as any, product.mainUnit)?.name || product.baseUnit || units[0]?.name || '')
        const price = toNumber(product.retailPrice ?? product.wholesalePrice ?? 0, 0)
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
            priceType: 'RETAIL',
            priceManual: false,
            availableQty: product.availableQty === null || product.availableQty === undefined ? null : toNumber(product.availableQty),
            baseUnit: product.baseUnit,
            isGift: price === 0,
        } as Partial<FormLineItem>)
        refreshRow(row)
        deps.bump()
        return row
    }

    function itemCount(): number {
        return rows().length
    }
    function goodsAmount(): number {
        if (rows().length === 0) return toNumber(model().getValue('amount'), 0)
        return rows().reduce((sum, row) => {
            const calc = calculateFormSetRow(row)
            return sum + calcLineAmount(toNumber(row.unitPrice, 0), calc.baseQty, calc.mainFactor)
        }, 0)
    }
    function totalQty(): number {
        return rows().reduce((sum, row) => sum + toNumber(row.inputQty, 0), 0)
    }

    function valueOf(key: string): unknown {
        if (key === 'items') return rows()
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
        model().setValue(key, value)
        deps.bump()
    }

    function optionsOf(_key: string): ZxFieldBridgeOption[] {
        return []
    }

    function callOp(op: string, ...args: unknown[]): unknown {
        switch (op) {
            case 'need-edit': deps.onNeedEdit(); return undefined
            case 'toast': {
                if (typeof uni !== 'undefined') uni.showToast({ title: String(args[0] ?? ''), icon: 'none' })
                return undefined
            }
            case 'field-changed': deps.bump(); return undefined
            case 'open-product-picker':
            case 'line-add': deps.openProductPicker(); return undefined
            case 'scan': deps.openScanAdd(); return undefined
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
            case 'line-amount': {
                const row = args[0] as FormLineItem
                return row ? fmtMoney(calculateFormSetRow(row).amount) : fmtMoney(0)
            }
            case 'line-gift': {
                const row = args[0] as FormLineItem
                return Boolean(row && (row.isGift || toNumber(row.unitPrice, 0) === 0))
            }
            case 'derived': {
                const d = String(args[0] ?? '')
                if (d === 'itemCount') return String(itemCount())
                if (d === 'totalQty') return fmtQty(totalQty())
                if (d === 'goodsAmount' || d === 'amount') return fmtMoney(goodsAmount())
                if (d === 'totalAmount') return fmtMoney(goodsAmount())
                return ''
            }
            case 'recalc-all': recalcAll(); return undefined
            case 'rows': return rows()
            case 'fmt-price': return fmtPrice(args[0])
            case 'fmt-qty': return fmtQty(args[0])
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

    return { bridge, addProduct, recalcAll, rows, itemCount, goodsAmount, totalQty, fmtMoney, fmtPrice, fmtQty }
}

/** 行 → 本地单据明细快照（保留单位链/因子/基准数量/追溯码等既有口径） */
export function buildFormSetItems(rows: FormLineItem[]): LocalDocumentItemInput[] {
    return rows.map((row, index) => {
        const calc = calculateFormSetRow(row)
        return {
            lineNo: index + 1,
            skuId: Number(row.skuId),
            inputUnit: row.inputUnit,
            inputQty: Number(row.inputQty ?? 0),
            inputFactor: calc.inputFactor,
            mainUnit: calc.mainUnit,
            mainFactor: calc.mainFactor,
            baseQty: calc.baseQty,
            unitPrice: Number(row.unitPrice ?? 0),
            amount: calc.amount,
            isGift: Boolean((row as any).isGift || Number(row.unitPrice ?? 0) === 0),
            unitsSnapshot: row.units,
            remark: row.remark,
            traceCodes: row.traceCodes,
            priceType: row.priceType,
            spec: row.spec,
            barcode: row.barcode,
        } as LocalDocumentItemInput
    })
}

export interface FormSetBuiltPayload {
    payload: Record<string, unknown>
    items: LocalDocumentItemInput[]
}

/**
 * 模板值 + 明细行 → 本地单据载荷 + 明细快照（各单据族按既有 API 契约映射）。
 * 业务差异只在模板与这里，页面薄壳不复制字段结构。
 */
export function buildFormSetPayload(
    formKey: FormSetDocKey,
    values: Record<string, unknown>,
    rows: FormLineItem[],
    options: { partyKind?: string } = {},
): FormSetBuiltPayload {
    const items = buildFormSetItems(rows)
    const v = values
    if (formKey === 'purchase.create') {
        return {
            items,
            payload: {
                supplierId: toNumber(v.supplierId, 0),
                supplierName: String(v.supplierName || ''),
                storeId: toNumber(v.storeId, 1),
                orderDate: String(v.orderDate || ''),
                remark: String(v.remark || ''),
                items: rows.map((row) => ({
                    skuId: Number(row.skuId),
                    skuName: row.skuName || row.productName || '',
                    boxQty: 0,
                    bottleQty: toNumber(row.inputQty, 0),
                    inputUnit: row.inputUnit,
                    inputQty: toNumber(row.inputQty, 0),
                    unitPrice: toNumber(row.unitPrice, 0),
                    taxRate: 0,
                })),
            },
        }
    }
    if (formKey === 'purchase.inbound') {
        return {
            items,
            payload: {
                supplier_id: toNumber(v.supplierId, 0),
                supplier_name: String(v.supplierName || ''),
                store_id: toNumber(v.storeId, 1),
                orderNo: String(v.orderNo || ''),
                remark: String(v.remark || ''),
                items: rows.map((row) => ({
                    sku_id: Number(row.skuId),
                    sku_name: row.skuName || row.productName || '',
                    box_qty: 0,
                    bottle_qty: toNumber(row.inputQty, 0),
                    input_unit: row.inputUnit,
                    input_qty: toNumber(row.inputQty, 0),
                    unit_price: toNumber(row.unitPrice, 0),
                })),
            },
        }
    }
    if (formKey === 'sale.return') {
        return {
            items,
            payload: {
                sourceBillNo: String(v.sourceBillNo || '') || undefined,
                storeId: toNumber(v.storeId, 1),
                customerId: toNumber(v.customerId, 0) || undefined,
                customerName: String(v.customerName || '散客'),
                remark: String(v.remark || ''),
                items: rows.map((row) => ({
                    skuId: Number(row.skuId),
                    skuName: row.skuName || row.productName || '',
                    boxQty: 0,
                    bottleQty: toNumber(row.inputQty, 0),
                    inputUnit: row.inputUnit,
                    inputQty: toNumber(row.inputQty, 0),
                    unitPrice: toNumber(row.unitPrice, 0),
                })),
            },
        }
    }
    if (formKey === 'purchase.return') {
        return {
            items,
            payload: {
                order_no: String(v.orderNo || ''),
                supplier_id: toNumber(v.supplierId, 0),
                supplier_name: String(v.supplierName || ''),
                store_id: toNumber(v.storeId, 1),
                remark: String(v.remark || ''),
                items: rows.map((row) => ({
                    sku_id: Number(row.skuId),
                    sku_name: row.skuName || row.productName || '',
                    box_qty: 0,
                    bottle_qty: toNumber(row.inputQty, 0),
                    input_unit: row.inputUnit,
                    input_qty: toNumber(row.inputQty, 0),
                    unit_price: toNumber(row.unitPrice, 0),
                })),
            },
        }
    }
    if (formKey === 'finance.receipt') {
        return {
            items: [],
            payload: {
                customerId: toNumber(v.customerId, 0),
                customerName: String(v.customerName || '散客'),
                receiptType: String(v.receiptType || 'SALE'),
                amount: toNumber(v.amount, 0),
                paymentMethod: String(v.paymentMethod || 'CASH'),
                receivedDate: String(v.receivedDate || ''),
                remark: String(v.remark || ''),
            },
        }
    }
    if (formKey === 'finance.payment') {
        return {
            items: [],
            payload: {
                supplierId: toNumber(v.supplierId, 0),
                supplierName: String(v.supplierName || ''),
                paymentType: String(v.paymentType || 'PURCHASE'),
                amount: toNumber(v.amount, 0),
                paymentMethod: String(v.paymentMethod || 'CASH'),
                paidDate: String(v.paidDate || ''),
                remark: String(v.remark || ''),
            },
        }
    }
    if (formKey === 'inventory.adjust') {
        return {
            items,
            payload: {
                adjustMode: String(v.adjustMode || 'CHECK'),
                title: String(v.title || ''),
                storeId: toNumber(v.storeId, 1),
                reason: String(v.reason || ''),
                remark: String(v.remark || ''),
                items: rows.map((row) => ({
                    skuId: Number(row.skuId),
                    skuName: row.skuName || row.productName || '',
                    change: toNumber(row.inputQty, 0),
                    inputQty: toNumber(row.inputQty, 0),
                    inputUnit: row.inputUnit,
                    unitPrice: toNumber(row.unitPrice, 0),
                })),
            },
        }
    }
    // party.master：客户/会员与供应商按模板变体承载
    const partyKind = String(options.partyKind || 'customer')
    const base: Record<string, unknown> = {
        partyKind,
        name: String(v.name || ''),
        mobile: String(v.mobile || ''),
        category: String(v.category || ''),
        contactPerson: String(v.contactPerson || ''),
        address: String(v.address || ''),
        remark: String(v.remark || ''),
    }
    if (partyKind === 'customer') base.priceTier = String(v.priceTier || 'RETAIL')
    if (toNumber(v.serverId, 0) > 0) base.id = toNumber(v.serverId, 0)
    return { items: [], payload: base }
}

/** 本地单据载荷 → 模板表单值（恢复草稿/回溯编辑用） */
export function formSetValuesFromPayload(formKey: FormSetDocKey, payload: Record<string, unknown>): Record<string, unknown> {
    const p = payload || {}
    if (formKey === 'purchase.create') {
        return {
            supplierId: p.supplierId ?? 0,
            supplierName: p.supplierName ?? '',
            storeId: p.storeId ?? 1,
            orderDate: p.orderDate ?? '',
            remark: p.remark ?? '',
        }
    }
    if (formKey === 'purchase.inbound') {
        return {
            supplierId: p.supplier_id ?? 0,
            supplierName: p.supplier_name ?? '',
            storeId: p.store_id ?? 1,
            orderNo: p.orderNo ?? '',
            remark: p.remark ?? '',
        }
    }
    if (formKey === 'sale.return') {
        return {
            sourceBillNo: p.sourceBillNo ?? '',
            storeId: p.storeId ?? 1,
            customerId: p.customerId ?? 0,
            customerName: p.customerName ?? '',
            remark: p.remark ?? '',
        }
    }
    if (formKey === 'purchase.return') {
        return {
            orderNo: p.order_no ?? '',
            supplierId: p.supplier_id ?? 0,
            supplierName: p.supplier_name ?? '',
            storeId: p.store_id ?? 1,
            remark: p.remark ?? '',
        }
    }
    if (formKey === 'finance.receipt') {
        return {
            customerId: p.customerId ?? 0,
            customerName: p.customerName ?? '',
            receiptType: p.receiptType ?? 'SALE',
            amount: p.amount ?? 0,
            paymentMethod: p.paymentMethod ?? 'CASH',
            receivedDate: p.receivedDate ?? '',
            remark: p.remark ?? '',
        }
    }
    if (formKey === 'finance.payment') {
        return {
            supplierId: p.supplierId ?? 0,
            supplierName: p.supplierName ?? '',
            paymentType: p.paymentType ?? 'PURCHASE',
            amount: p.amount ?? 0,
            paymentMethod: p.paymentMethod ?? 'CASH',
            paidDate: p.paidDate ?? '',
            remark: p.remark ?? '',
        }
    }
    if (formKey === 'inventory.adjust') {
        return {
            adjustMode: p.adjustMode ?? 'CHECK',
            title: p.title ?? '',
            storeId: p.storeId ?? 1,
            reason: p.reason ?? '',
            remark: p.remark ?? '',
        }
    }
    return {
        serverId: p.id ?? 0,
        name: p.name ?? '',
        mobile: p.mobile ?? '',
        category: p.category ?? '',
        priceTier: p.priceTier ?? 'RETAIL',
        contactPerson: p.contactPerson ?? '',
        address: p.address ?? '',
        remark: p.remark ?? '',
    }
}
