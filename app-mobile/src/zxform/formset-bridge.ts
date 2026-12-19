/**
 * MS-MOB-ZXFORM-FORM-SET-02 · 其余核心表单族通用字段桥接器
 *
 * 8 个模板族共用同一套 ZxFormSection / ZxFormField / ZxFormLineItems：
 * 业务差异只在模板定义与这里的目标单据类型/载荷映射，页面不含逐字段模板。
 * 金额与单位换算统一走 @zhixiang/calc；同商品多行不合并、0 元赠送保留、手填价不覆盖。
 *
 * 门店/往来主档：模板选择器通过 bridge.call('pick-store'|'pick-supplier'|'pick-customer')
 * 交给通用薄壳弹出真实接口加载的选项；载荷不再把 storeId 静默默认成 1。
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

/** 门店/往来主档选择项（页面从真实接口加载后传入桥接器） */
export interface FormSetPartyOption {
    id: number
    name: string
    mobile?: string
    /** 供应商分类 / 客户类型等展示辅助 */
    type?: string
}

function toNumber(value: unknown, fallback = 0): number {
    if (value === null || value === undefined || value === '') return fallback
    const n = Number(value)
    return Number.isFinite(n) ? n : fallback
}

/**
 * 初始门店解析（R1）：
 * 1) 当前用户门店（userStore.user.storeId）有效则优先；
 * 2) 否则取门店列表首项；
 * 3) 二者皆无 → { storeId: 0 }（由模板规则/提交器阻断，绝不静默默认 1）。
 */
export function resolveInitialStore(
    userStoreId: unknown,
    stores: Array<{ id: number | string; name?: string }>,
): { storeId: number; storeName: string } {
    const list = (Array.isArray(stores) ? stores : [])
        .map((s) => ({ id: toNumber(s?.id, 0), name: String(s?.name || '') }))
        .filter((s) => s.id > 0)
    const uid = toNumber(userStoreId, 0)
    if (uid > 0) {
        const hit = list.find((s) => s.id === uid)
        return { storeId: uid, storeName: hit ? hit.name : `门店 ${uid}` }
    }
    if (list.length > 0) return { storeId: list[0].id, storeName: list[0].name }
    return { storeId: 0, storeName: '' }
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
    /** 打开门店/供应商/客户选择弹层（通用选择器，不写逐字段模板） */
    openPicker?: (kind: 'store' | 'supplier' | 'customer') => void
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
        syncDerivedCount()
        return model().getRows('items').find((r) => r.id === row.id) || row
    }

    /** 同步模板可见/规则依赖的派生计数（itemCount 是模板字段，规则表达式只能读记录值） */
    function syncDerivedCount(): void {
        const def = model().definition
        const hasCountField = (def.sections || []).some((s) => s.fields.some((f) => f.key === 'itemCount' && f.type === 'derived'))
        if (hasCountField) model().setValue('itemCount', model().getRows('items').length)
    }

    function recalcAll(): void {
        for (const row of [...rows()]) refreshRow(row)
        syncDerivedCount()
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
            case 'pick-store': deps.openPicker?.('store'); return undefined
            case 'pick-supplier': deps.openPicker?.('supplier'); return undefined
            case 'pick-customer': deps.openPicker?.('customer'); return undefined
            case 'line-remove': {
                model().removeRow('items', String(args[0] ?? ''))
                syncDerivedCount()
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

function withText(out: Record<string, unknown>, key: string, value: unknown): void {
    const s = String(value ?? '').trim()
    if (s) out[key] = s
}

/**
 * 模板值 + 明细行 → 本地单据载荷 + 明细快照（各单据族按既有 API 契约映射）。
 * 业务差异只在模板与这里，页面薄壳不复制字段结构。
 * 约定：storeName 等本地展示辅助字段由提交器剔除，不进入后端 API 载荷。
 */
export function buildFormSetPayload(
    formKey: FormSetDocKey,
    values: Record<string, unknown>,
    rows: FormLineItem[],
    options: { partyKind?: string } = {},
): FormSetBuiltPayload {
    const v = values
    const isCheckMode = formKey === 'inventory.adjust' && String(v.adjustMode || 'CHECK') !== 'ADJUST'
    // CHECK 盘点创建接口不支持明细：不把隐藏行写入载荷/快照（避免静默丢弃与误导恢复）
    const payloadRows = isCheckMode ? [] : rows
    const items = buildFormSetItems(payloadRows)

    if (formKey === 'purchase.create') {
        const taxIncluded = Boolean(v.taxIncluded)
        const taxRate = taxIncluded ? toNumber(v.taxRate, 0) / 100 : 0
        return {
            items,
            payload: {
                supplierId: toNumber(v.supplierId, 0),
                supplierName: String(v.supplierName || ''),
                storeId: toNumber(v.storeId, 0),
                storeName: String(v.storeName || ''),
                expectedDate: String(v.orderDate || ''),
                discountAmount: 0,
                remark: String(v.remark || ''),
                items: rows.map((row) => ({
                    skuId: Number(row.skuId),
                    skuName: row.skuName || row.productName || '',
                    barcode: String(row.barcode || ''),
                    boxQty: 0,
                    bottleQty: toNumber(row.inputQty, 0),
                    inputUnit: row.inputUnit,
                    inputQty: toNumber(row.inputQty, 0),
                    mainUnit: String(row.mainUnit || ''),
                    unitPrice: toNumber(row.unitPrice, 0),
                    taxRate,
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
                store_id: toNumber(v.storeId, 0),
                storeName: String(v.storeName || ''),
                order_no: String(v.orderNo || ''),
                remark: String(v.remark || ''),
                items: rows.map((row) => ({
                    sku_id: Number(row.skuId),
                    sku_name: row.skuName || row.productName || '',
                    box_qty: 0,
                    bottle_qty: toNumber(row.inputQty, 0),
                    input_unit: row.inputUnit,
                    input_qty: toNumber(row.inputQty, 0),
                    main_unit: String(row.mainUnit || ''),
                    unit_price: toNumber(row.unitPrice, 0),
                })),
            },
        }
    }
    if (formKey === 'sale.return') {
        const customerId = toNumber(v.customerId, 0)
        return {
            items,
            payload: {
                sourceBillNo: String(v.sourceBillNo || '') || undefined,
                storeId: toNumber(v.storeId, 0),
                storeName: String(v.storeName || ''),
                customerId: customerId > 0 ? customerId : undefined,
                customerName: String(v.customerName || '') || '散客',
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
                store_id: toNumber(v.storeId, 0),
                storeName: String(v.storeName || ''),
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
        const adjustMode = String(v.adjustMode || 'CHECK')
        return {
            items,
            payload: {
                adjustMode,
                title: String(v.title || ''),
                storeId: toNumber(v.storeId, 0),
                storeName: String(v.storeName || ''),
                reason: adjustMode === 'ADJUST' ? String(v.reason || '') : '',
                remark: String(v.remark || ''),
                items: payloadRows.map((row) => ({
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

    // party.master：partyKind 仅用于提交器路由（提交器会剥离，不发送给后端）
    const partyKind = String(options.partyKind || 'customer')
    if (partyKind === 'supplier') {
        const out: Record<string, unknown> = {
            partyKind,
            name: String(v.name || '').trim(),
        }
        for (const key of ['shortName', 'supplyType', 'contactPerson', 'contactMobile', 'province', 'city', 'district', 'address', 'bankName', 'bankAccount', 'bankAccountName', 'remark']) {
            withText(out, key, v[key])
        }
        const st = String(v.settlementType || 'CASH')
        if (st === 'CASH' || st === 'MONTHLY' || st === 'QUARTERLY') out.settlementType = st
        const day = toNumber(v.settlementDay, 0)
        if (day > 0) out.settlementDay = day
        const taxRate = toNumber(v.taxRate, 0)
        if (taxRate > 0) out.taxRate = taxRate
        if (toNumber(v.serverId, 0) > 0) out.id = toNumber(v.serverId, 0)
        return { items: [], payload: out }
    }
    // 客户：/store/members/manage 真实契约
    const customerType = String(v.customerType || 'RETAIL').toUpperCase() === 'WHOLESALE' ? 'WHOLESALE' : 'RETAIL'
    const out: Record<string, unknown> = {
        partyKind: 'customer',
        name: String(v.name || '').trim(),
        mobile: String(v.mobile || '').trim(),
        customerType,
    }
    for (const key of ['contact', 'address', 'cardNo', 'gender', 'birthday', 'province', 'city', 'district', 'tags', 'remark']) {
        withText(out, key, v[key])
    }
    if (toNumber(v.serverId, 0) > 0) out.id = toNumber(v.serverId, 0)
    return { items: [], payload: out }
}

/** 本地单据载荷 → 模板表单值（恢复草稿/回溯编辑用） */
export function formSetValuesFromPayload(formKey: FormSetDocKey, payload: Record<string, unknown>): Record<string, unknown> {
    const p = payload || {}
    if (formKey === 'purchase.create') {
        return {
            supplierId: p.supplierId ?? 0,
            supplierName: p.supplierName ?? '',
            storeId: p.storeId ?? 0,
            storeName: p.storeName ?? '',
            orderDate: p.expectedDate ?? p.orderDate ?? '',
            taxIncluded: Boolean(p.taxIncluded),
            taxRate: p.taxRate ?? 0,
            remark: p.remark ?? '',
        }
    }
    if (formKey === 'purchase.inbound') {
        return {
            supplierId: p.supplier_id ?? 0,
            supplierName: p.supplier_name ?? '',
            storeId: p.store_id ?? 0,
            storeName: p.storeName ?? '',
            orderNo: p.order_no ?? p.orderNo ?? '',
            remark: p.remark ?? '',
        }
    }
    if (formKey === 'sale.return') {
        return {
            sourceBillNo: p.sourceBillNo ?? '',
            storeId: p.storeId ?? 0,
            storeName: p.storeName ?? '',
            customerId: p.customerId ?? 0,
            customerName: p.customerName ?? '',
            remark: p.remark ?? '',
        }
    }
    if (formKey === 'purchase.return') {
        return {
            orderNo: p.order_no ?? p.orderNo ?? '',
            supplierId: p.supplier_id ?? 0,
            supplierName: p.supplier_name ?? '',
            storeId: p.store_id ?? 0,
            storeName: p.storeName ?? '',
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
            storeId: p.storeId ?? 0,
            storeName: p.storeName ?? '',
            reason: p.reason ?? '',
            remark: p.remark ?? '',
        }
    }
    return {
        serverId: p.id ?? 0,
        name: p.name ?? '',
        mobile: p.mobile ?? '',
        customerType: p.customerType ?? 'RETAIL',
        contact: p.contact ?? '',
        cardNo: p.cardNo ?? '',
        gender: p.gender ?? '',
        birthday: p.birthday ?? '',
        tags: p.tags ?? '',
        shortName: p.shortName ?? '',
        supplyType: p.supplyType ?? '',
        contactPerson: p.contactPerson ?? '',
        contactMobile: p.contactMobile ?? '',
        settlementType: p.settlementType ?? 'CASH',
        settlementDay: p.settlementDay ?? '',
        taxRate: p.taxRate ?? 0,
        bankName: p.bankName ?? '',
        bankAccount: p.bankAccount ?? '',
        bankAccountName: p.bankAccountName ?? '',
        province: p.province ?? '',
        city: p.city ?? '',
        district: p.district ?? '',
        address: p.address ?? '',
        remark: p.remark ?? '',
    }
}
