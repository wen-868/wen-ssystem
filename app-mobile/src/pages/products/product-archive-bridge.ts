/**
 * MS-MOB-ZXFORM-PRODUCT-OFFLINE-01 · 商品档案字段桥接器
 *
 * 把原 ZxProductArchiveDetail.vue 中的商品业务逻辑（本地编辑态、单位换算、
 * 五档价联动、候选库、图片/扫码动作分派）从页面模板里抽出，作为 `ZxFieldBridge`
 * 提供给通用 ZXForm 渲染层（ZxFormSection / ZxFormField / ZxFormUnitChain）。
 * 页面组件因此不含逐字段模板与 1447 行表单 SCSS。
 */
import { computed, reactive, ref, watch, type Ref } from 'vue'
import { FormModel } from '@/zxform/core/model'
import type { ZxFieldBridge, ZxFieldBridgeOption } from '@/zxform/renderer/field-bridge'
import {
    listBrands,
    listUnits,
    productsApi,
    type BrandItem,
    type UnitItem,
} from '@/api/modules/products'
import { categoriesApi, type CategoryInfo } from '@/api/modules/categories'
import { formatBaseQuantity, normalizeBaseFactor } from '@zhixiang/calc'
import { businessSettingsState, formatPriceInput, formatPriceNumber } from '@/utils/business-settings'
import { PRODUCT_DETAIL_THUMB_COLORS } from '@/constants/colors'
import { SYSTEM_PRICE_TYPES, type SystemPriceKey } from '@/constants/price-types'

export interface ProductArchiveBridgeDeps {
    model: Ref<FormModel | null>
    editable: () => boolean
    bump: () => void
    onNeedEdit: () => void
    getImageUploadGate: () => { enabled: boolean; hint: string } | undefined
    uploadImage: (filePath: string) => Promise<string>
    openScanner: (type: 'base' | 'unit', index: number) => void
}

export function createProductArchiveBridge(deps: ProductArchiveBridgeDeps) {
    const businessSettings = businessSettingsState
    const fmtPrice = (value: number | string | null | undefined): string => formatPriceNumber(value as any, businessSettings)
    const fmtPriceInput = (value: number | string | null | undefined): string => formatPriceInput(value as any, businessSettings)

    const editable = computed(() => deps.editable())

    // ── 本地编辑态（与 FormModel 双向同步；模板字段为唯一记录结构） ──
    const hydrating = ref(false)
    const form = reactive({
        name: '',
        brandName: '',
        categoryId: 0,
        categoryName: '',
        unit: '',
        specs: '',
        origin: '',
        alcoholContent: '',
        barcode: '',
        saleChannels: [] as string[],
        status: 'ON_SALE',
        isNew: false,
        isRecommend: false,
        enabled: true,
        shelfLifeOn: true,
        batchOn: false,
        mainImage: '',
    })
    const skuName = ref('')
    const spuCode = ref('')
    const skuCode = ref('')
    const boxBarcode = ref('')
    const boxUnit = ref('')
    const boxRatioText = ref('1')
    const volume = ref('')
    const packaging = ref('')
    const temperature = ref('NORMAL')
    const priceForm = reactive<Record<SystemPriceKey, string>>({
        costPrice: '',
        retailPrice: '',
        wholesalePrice: '',
        storePrice: '',
        miniappPrice: '',
    })
    const units = ref<any[]>([])
    const stock = ref(0)
    const warningThreshold = ref(0)
    const traceEnabled = ref(false)
    const tags = ref<string[]>([])
    const createdAt = ref('')
    const updatedAt = ref('')

    function numericOrZero(value: unknown): number {
        if (value === null || value === undefined || value === '') return 0
        const n = Number(value)
        return Number.isFinite(n) ? n : 0
    }
    function nullableNumber(value: unknown): number | null {
        if (value === null || value === undefined || value === '') return null
        const n = Number(value)
        return Number.isFinite(n) ? n : null
    }
    function toPriceFormValue(v: unknown): string {
        if (v === null || v === undefined || v === '') return ''
        const n = Number(v)
        return Number.isFinite(n) ? fmtPriceInput(n) : ''
    }
    function needEdit(): void {
        deps.onNeedEdit()
        uni.showToast({ title: '已保存状态不可修改，请点底部「修改」', icon: 'none' })
    }

    // 兼容旧状态名（页面/控制器沿用）
    const unitEdits = reactive<Record<number, { ratio?: number; barcode?: string }>>({})
    const unitPriceEdits = reactive<Record<number, Record<string, string>>>({})
    const unitPriceForm = ref<Record<number, Record<string, string>>>({})
    const removedUnitIds = ref<number[]>([])
    const unitCostManual = ref<Record<number, string>>({})

    function hydrateFromModel(): void {
        const model = deps.model.value
        if (!model) return
        hydrating.value = true
        const v = model.values as Record<string, any>
        form.name = String(v.spuName ?? '')
        skuName.value = String(v.skuName ?? v.spuName ?? '')
        spuCode.value = String(v.spuCode ?? '')
        skuCode.value = String(v.skuCode ?? '')
        form.brandName = String(v.brandName ?? '')
        form.categoryId = Number(v.categoryId ?? 0) || 0
        form.categoryName = String(v.categoryName ?? '')
        form.unit = String(v.mainUnit ?? '')
        form.specs = String(v.specs ?? '')
        form.origin = String(v.origin ?? '')
        form.alcoholContent = String(v.alcoholContent ?? '')
        form.barcode = String(v.barcode ?? '')
        boxBarcode.value = String(v.boxBarcode ?? '')
        boxUnit.value = String(v.boxUnit ?? '')
        boxRatioText.value = String(v.boxRatio ?? 1)
        volume.value = String(v.volume ?? '')
        packaging.value = String(v.packaging ?? '')
        temperature.value = String(v.temperature ?? 'NORMAL')
        const statusRaw = v.spuStatus ?? v.status
        form.status = statusRaw === 'OFF_SALE' || statusRaw === 0 || statusRaw === 'OFF' ? 'OFF_SALE' : 'ON_SALE'
        form.isNew = Boolean(v.isNew)
        form.isRecommend = Boolean(v.isRecommend)
        form.enabled = v.enabled === undefined ? true : Boolean(v.enabled)
        form.shelfLifeOn = v.shelfLifeOn === undefined ? true : Boolean(v.shelfLifeOn)
        form.batchOn = Boolean(v.batchOn)
        form.mainImage = String(v.mainImage ?? '')
        form.saleChannels = Array.isArray(v.saleChannels) ? v.saleChannels.map((c: unknown) => String(c)) : []
        priceForm.costPrice = toPriceFormValue(v.costPrice)
        priceForm.retailPrice = toPriceFormValue(v.retailPrice)
        priceForm.wholesalePrice = toPriceFormValue(v.wholesalePrice)
        priceForm.miniappPrice = toPriceFormValue(v.miniappPrice)
        priceForm.storePrice = toPriceFormValue(v.storePrice)
        stock.value = numericOrZero(v.availableQty)
        warningThreshold.value = numericOrZero(v.warningThreshold)
        traceEnabled.value = Boolean(v.traceEnabled)
        tags.value = Array.isArray(v.marketingTags) ? v.marketingTags.map((t: unknown) => String(t)) : []
        createdAt.value = String(v.createdAt ?? '')
        updatedAt.value = String(v.updatedAt ?? '')

        const rawUnits: any[] = (Array.isArray(v.units) ? v.units : []).map((u: any) => {
            const factor = normalizeBaseFactor(u.baseFactor ?? u.ratio ?? 1)
            const tiers = (u.priceTiers || {}) as Record<string, unknown>
            return {
                ...u,
                id: u.id,
                unitName: String(u.unitName ?? u.name ?? ''),
                ratio: factor,
                barcode: u.barcode ?? '',
                retailPrice: u.retailPrice ?? tiers.retail ?? '',
                wholesalePrice: u.wholesalePrice ?? tiers.wholesale ?? '',
                storePrice: u.storePrice ?? tiers.store ?? '',
                miniappPrice: u.miniappPrice ?? tiers.miniapp ?? '',
                isBase: u.isBase === true || Number(u.isBase) === 1 ? 1 : 0,
                a: 1,
                b: 1,
            }
        })
        const baseIdx = rawUnits.findIndex((u) => Number(u.isBase) === 1)
        if (baseIdx > 0) rawUnits.unshift(rawUnits.splice(baseIdx, 1)[0])
        if (!rawUnits.some((u) => Number(u.isBase) === 1)) {
            rawUnits.unshift({
                id: 0,
                unitName: String(v.baseUnit ?? form.unit ?? ''),
                ratio: 1,
                barcode: v.barcode ?? '',
                retailPrice: priceForm.retailPrice,
                wholesalePrice: priceForm.wholesalePrice,
                storePrice: priceForm.storePrice,
                miniappPrice: priceForm.miniappPrice,
                isBase: 1,
                a: 1,
                b: 1,
            })
        }
        for (let i = 1; i < rawUnits.length; i++) {
            const prevFactor = normalizeBaseFactor(rawUnits[i - 1]?.ratio)
            const curFactor = normalizeBaseFactor(rawUnits[i]?.ratio)
            const prevInt = Math.round(prevFactor)
            const curInt = Math.round(curFactor)
            const isIntPair = Math.abs(prevFactor - prevInt) < 1e-6 && Math.abs(curFactor - curInt) < 1e-6 && prevInt > 0 && curInt > 0
            if (isIntPair) {
                let x = prevInt, y = curInt
                while (y) { const t = x % y; x = y; y = t }
                rawUnits[i].a = curInt / x
                rawUnits[i].b = prevInt / x
            } else {
                rawUnits[i].a = 1
                rawUnits[i].b = Math.round((prevFactor / curFactor) * 10000) / 10000
            }
        }
        units.value = rawUnits
        for (const u of units.value) u.isMain = u.unitName === form.unit
        const upf: Record<number, Record<string, string>> = {}
        units.value.forEach((u, i) => {
            if (i > 0) {
                upf[i] = {
                    retailPrice: u.retailPrice != null && u.retailPrice !== '' ? fmtPriceInput(u.retailPrice) : '',
                    wholesalePrice: u.wholesalePrice != null && u.wholesalePrice !== '' ? fmtPriceInput(u.wholesalePrice) : '',
                    miniappPrice: u.miniappPrice != null && u.miniappPrice !== '' ? fmtPriceInput(u.miniappPrice) : '',
                    storePrice: u.storePrice != null && u.storePrice !== '' ? fmtPriceInput(u.storePrice) : '',
                }
            }
        })
        unitPriceForm.value = upf
        Object.keys(unitCostManual.value).forEach((k) => delete unitCostManual.value[Number(k)])
        removedUnitIds.value = []
        Object.keys(unitEdits).forEach((k) => delete unitEdits[Number(k)])
        Object.keys(unitPriceEdits).forEach((k) => delete unitPriceEdits[Number(k)])
        hydrating.value = false
        deps.bump()
    }

    function commitAll(): void {
        const model = deps.model.value
        if (hydrating.value || !model) return
        const baseRow = units.value.find((u) => Number(u.isBase) === 1) || units.value[0]
        const patch: Record<string, unknown> = {
            spuName: form.name,
            skuName: skuName.value || form.name,
            spuCode: spuCode.value,
            skuCode: skuCode.value,
            categoryId: Number(form.categoryId) || 0,
            categoryName: form.categoryName,
            brandName: form.brandName,
            origin: form.origin,
            specs: form.specs,
            alcoholContent: form.alcoholContent,
            mainImage: form.mainImage,
            mainUnit: form.unit,
            baseUnit: baseRow?.unitName || '',
            boxBarcode: boxBarcode.value,
            boxUnit: boxUnit.value,
            boxRatio: Number(boxRatioText.value) || 1,
            volume: volume.value,
            packaging: packaging.value,
            temperature: temperature.value,
            barcode: form.barcode,
            status: form.status,
            spuStatus: form.status,
            skuStatus: form.status === 'OFF_SALE' ? 0 : 1,
            enabled: Boolean(form.enabled),
            shelfLifeOn: Boolean(form.shelfLifeOn),
            batchOn: Boolean(form.batchOn),
            isNew: Boolean(form.isNew),
            isRecommend: Boolean(form.isRecommend),
            traceEnabled: Boolean(traceEnabled.value),
            saleChannels: [...form.saleChannels],
            marketingTags: [...tags.value],
            retailPrice: nullableNumber(priceForm.retailPrice),
            wholesalePrice: nullableNumber(priceForm.wholesalePrice),
            costPrice: nullableNumber(priceForm.costPrice),
            miniappPrice: nullableNumber(priceForm.miniappPrice),
            storePrice: nullableNumber(priceForm.storePrice),
            availableQty: numericOrZero(stock.value),
            warningThreshold: numericOrZero(warningThreshold.value),
            createdAt: createdAt.value,
            updatedAt: updatedAt.value,
            units: units.value.map((u) => ({
                id: u.id,
                name: u.unitName,
                baseFactor: Number(u.ratio) || 1,
                isBase: Number(u.isBase) === 1,
                isMain: u.unitName === form.unit,
                barcode: u.barcode || '',
                priceTiers: {
                    retail: nullableNumber(u.retailPrice),
                    wholesale: nullableNumber(u.wholesalePrice),
                    miniapp: nullableNumber(u.miniappPrice),
                    store: nullableNumber(u.storePrice),
                },
                sortNo: u.sortNo,
                status: u.status,
            })),
        }
        for (const [key, value] of Object.entries(patch)) model.setValue(key, value)
        deps.bump()
    }

    // ── 基础库/选择器 ──
    const dropOpen = ref('')
    const brandOptions = ref<BrandItem[]>([])
    const unitOptions = ref<UnitItem[]>([])
    const categoryOptions = ref<CategoryInfo[]>([])
    const specOptions = ref<string[]>([])
    const originOptions = ref<string[]>([])
    const catModal = ref(false)
    let brandsLoaded = false
    let unitsLoaded = false
    let catsLoaded = false
    let libsLoaded = false

    async function ensureBrands() {
        if (brandsLoaded) return
        brandsLoaded = true
        try { brandOptions.value = await listBrands() } catch { /* 可自定义输入 */ }
    }
    async function ensureUnits() {
        if (unitsLoaded) return
        unitsLoaded = true
        try { unitOptions.value = await listUnits() } catch { /* 可自定义输入 */ }
    }
    async function ensureCategories() {
        if (catsLoaded) return
        catsLoaded = true
        try { categoryOptions.value = await categoriesApi.list() } catch { /* 可自定义输入 */ }
    }
    async function ensureSpecOriginLibs() {
        if (libsLoaded) return
        libsLoaded = true
        try {
            const r = await productsApi.list({ page: 1, pageSize: 200 })
            const specs = new Set<string>()
            const origins = new Set<string>()
            for (const p of r.list) {
                if (p.specs && p.specs.trim()) specs.add(p.specs.trim())
                if (p.origin && p.origin.trim()) origins.add(p.origin.trim())
            }
            specOptions.value = [...specs]
            originOptions.value = [...origins]
        } catch { /* 可自定义输入 */ }
    }

    // ── 价格 / 单位换算 ──
    function unitAb(i: number): { a: number; b: number } {
        const u = units.value[i]
        if (!u) return { a: 1, b: 1 }
        const a = Number((u as any).a) > 0 ? Number((u as any).a) : 1
        const b = Number((u as any).b) > 0 ? Number((u as any).b) : 1
        return { a, b }
    }
    function abValue(i: number, side: 'a' | 'b'): string {
        const u = units.value[i] as any
        if (!u) return '1'
        const v = u[side]
        if (v !== undefined && v !== null && v !== '') return String(v)
        return side === 'a' ? '1' : String(Number(u.ratio) || 1)
    }
    function unitFactor(i: number): number {
        let f = 1
        for (let j = 1; j <= i; j++) {
            const { a, b } = unitAb(j)
            if (a > 0 && b > 0) f *= b / a
        }
        return f
    }
    function unitAbsoluteFactor(i: number): number {
        const rels = units.value.map((_, idx) => { const f = unitFactor(idx); return f > 0 ? f : 1 })
        const maxRel = rels.reduce((m, f) => Math.max(m, f), 1)
        const rel = rels[i] || 1
        const abs = maxRel / rel
        return Math.abs(abs - Math.round(abs)) < 1e-4 ? Math.round(abs) : Math.round(abs * 10000) / 10000
    }
    function recalcUnitRatios() {
        for (let j = 0; j < units.value.length; j++) {
            const u = units.value[j] as any
            const ratio = unitAbsoluteFactor(j)
            u.ratio = ratio
            if (u.id) unitEdits[j] = { ...(unitEdits[j] || {}), ratio }
        }
    }
    function onSubRatioFocus(i: number, side: 'a' | 'b') {
        if (!editable.value) return
        const u = units.value[i] as any
        if (!u) return
        if (String(u[side] ?? '') !== '0') u[side] = '0'
    }
    function onSubRatio(i: number, side: 'a' | 'b', raw: string) {
        if (!editable.value) return
        const u = units.value[i] as any
        if (!u) return
        const n = Number(raw)
        u[side] = raw === '' || !isFinite(n) ? '' : String(n)
        recalcUnitRatios()
        deps.bump()
        Object.keys(unitCostManual.value).forEach((k) => delete unitCostManual.value[Number(k)])
        for (let j = 1; j < units.value.length; j++) {
            const f = unitFactor(j)
            if (!f) continue
            UNIT_PRICE_KEYS.forEach((k) => {
                const base = Number(priceForm[k as keyof typeof priceForm])
                if (priceForm[k as keyof typeof priceForm] === '' || !isFinite(base)) return
                const nv = fmtPriceInput(base / f)
                if (!unitPriceForm.value[j]) unitPriceForm.value[j] = {}
                unitPriceForm.value[j][k] = nv
                if (!unitPriceEdits[j]) unitPriceEdits[j] = {}
                unitPriceEdits[j][k] = nv
            })
        }
    }
    function onSubRatioBlur(i: number, side: 'a' | 'b', raw: string) {
        if (raw == null) return
        if (String(raw) !== abValue(i, side)) onSubRatio(i, side, String(raw))
    }
    function onUnitBarcode(i: number, raw: string) {
        if (!editable.value) return
        const u = units.value[i]
        if (!u) return
        u.barcode = raw || ''
        unitEdits[i] = { ...(unitEdits[i] || {}), barcode: u.barcode }
        deps.bump()
    }
    function unitCellDisplay(si: number, key: string): string {
        if (key === 'costPrice') {
            const m = unitCostManual.value[si + 1]
            if (m !== undefined && m !== '') {
                const mv = parseFloat(m)
                if (isFinite(mv)) return String(mv)
            }
            const base = parseFloat(priceForm.costPrice)
            const f = unitFactor(si + 1)
            if (!isFinite(base) || !f) return ''
            return fmtPriceInput(base / f)
        }
        return unitPriceForm.value[si + 1]?.[key] ?? ''
    }
    function onUnitCellFocus(si: number, key: string) {
        if (!editable.value) return
        if (key === 'costPrice') {
            unitCostManual.value[si + 1] = '0'
            return
        }
        const i = si + 1
        if (!unitPriceForm.value[i]) unitPriceForm.value[i] = {}
        if (String(unitPriceForm.value[i][key] ?? '') !== '0') unitPriceForm.value[i][key] = '0'
    }
    function onUnitCellInput(si: number, key: string, raw: string) {
        if (key === 'costPrice') onUnitCostInput(si, raw)
        else onUnitPrice(si + 1, key, raw)
    }
    function onUnitCostInput(si: number, raw: string) {
        if (!editable.value) return
        const i = si + 1
        unitCostManual.value[i] = raw
        const val = parseFloat(raw)
        if (!isFinite(val)) return
        const f = unitFactor(i) || 1
        ;(priceForm as any).costPrice = fmtPriceInput(val * f)
        deps.bump()
        Object.keys(unitCostManual.value).forEach((k) => {
            if (Number(k) !== i) delete unitCostManual.value[Number(k)]
        })
    }
    function onUnitPrice(i: number, key: string, raw: string) {
        if (!editable.value) return
        if (!unitPriceForm.value[i]) unitPriceForm.value[i] = {}
        unitPriceForm.value[i][key] = raw
        if (!unitPriceEdits[i]) unitPriceEdits[i] = {}
        unitPriceEdits[i][key] = raw
        deps.bump()
        const val = parseFloat(raw)
        if (!isFinite(val)) return
        const fEdit = unitFactor(i) || 1
        const base = Math.round((val * fEdit) * 100) / 100
        priceForm[key as keyof typeof priceForm] = fmtPriceInput(base)
        deps.bump()
        if (key === 'costPrice') return
        for (let j = 1; j < units.value.length; j++) {
            if (j === i) continue
            const f = unitFactor(j)
            if (!f) continue
            const nv = fmtPriceInput(base / f)
            if (!unitPriceForm.value[j]) unitPriceForm.value[j] = {}
            unitPriceForm.value[j][key] = nv
            if (!unitPriceEdits[j]) unitPriceEdits[j] = {}
            unitPriceEdits[j][key] = nv
        }
    }
    const UNIT_PRICE_KEYS = ['retailPrice', 'wholesalePrice', 'storePrice', 'miniappPrice']
    function onPriceFocus(key: string) {
        if (!editable.value) return
        if (String((priceForm as any)[key] ?? '') !== '0') (priceForm as any)[key] = '0'
    }
    function onPriceInput(key: string, raw: string) {
        if (!editable.value) return
        ;(priceForm as any)[key] = raw || ''
        deps.bump()
        if (key === 'costPrice') {
            Object.keys(unitCostManual.value).forEach((k) => delete unitCostManual.value[Number(k)])
            return
        }
        syncUnitPricesFrom(key, raw || '')
    }
    function syncUnitPricesFrom(key: string, v: string) {
        if (!UNIT_PRICE_KEYS.includes(key)) return
        const base = parseFloat(v)
        if (!isFinite(base)) return
        for (let i = 1; i < units.value.length; i++) {
            const f = unitFactor(i)
            if (!f) continue
            const nv = fmtPriceInput(base / f)
            if (!unitPriceForm.value[i]) unitPriceForm.value[i] = {}
            unitPriceForm.value[i][key] = nv
            if (!unitPriceEdits[i]) unitPriceEdits[i] = {}
            unitPriceEdits[i][key] = nv
        }
    }
    const priceRows = computed<Array<{ key: SystemPriceKey; label: string }>>(() =>
        SYSTEM_PRICE_TYPES.map(({ key, label }) => ({ key, label })),
    )
    const subUnits = computed(() => units.value.slice(1))
    const baseUnitName = computed(() => {
        const base = units.value.find((u) => Number(u.isBase) === 1)
        return String(base?.unitName || (deps.model.value?.getValue('baseUnit') ?? '') || '')
    })
    const priceUnits = computed(() => (
        units.value.length > 0
            ? units.value
            : [{ unitName: baseUnitName.value, isBase: 1 }]
    ))
    const stockBadgeCls = computed(() => {
        if (stock.value <= 0) return 'pd-badge--out'
        if (warningThreshold.value > 0 && stock.value <= warningThreshold.value) return 'pd-badge--warn'
        return 'pd-badge--ok'
    })
    const stockBadgeTxt = computed(() => {
        if (stock.value <= 0) return '已缺货'
        if (warningThreshold.value > 0 && stock.value <= warningThreshold.value) return '库存预警'
        return '库存充足'
    })
    const stockBreakdown = computed(() => {
        const fallbackUnit = String(form.unit || baseUnitName.value || '')
        if (!units.value.length) return `${stock.value}${fallbackUnit}`
        const mainName = String(form.unit || units.value[0]?.unitName || fallbackUnit)
        if (!mainName) return String(stock.value)
        const text = formatBaseQuantity(stock.value, units.value as any, mainName)
        return text || `${stock.value}${fallbackUnit}`
    })
    const marginText = computed(() => {
        if (priceForm.costPrice === '' || priceForm.retailPrice === '') return '—'
        const cost = Number(priceForm.costPrice)
        const retail = Number(priceForm.retailPrice)
        if (!isFinite(cost) || !(retail > 0)) return '—'
        return `¥${fmtPrice(retail - cost)} · ${((retail - cost) / retail * 100).toFixed(1)}%`
    })
    const stockAmount = computed(() => {
        const cp = Number(priceForm.costPrice)
        if (!(cp > 0)) return '¥—'
        return '¥' + fmtPrice(stock.value * cp)
    })
    const chainText = computed(() => {
        if (units.value.length < 2) return ''
        const segs: string[] = []
        for (let i = 1; i < units.value.length; i++) {
            const { a, b } = unitAb(i)
            segs.push(`${a} ${units.value[i - 1]?.unitName || ''} = ${b} ${units.value[i]?.unitName || ''}`)
        }
        return segs.join('，')
    })

    // ── 单位链编辑 ──
    const usedUnitNames = computed(() => {
        const names: string[] = []
        for (let i = 1; i < units.value.length; i++) {
            const n = (units.value[i]?.unitName || '').trim()
            if (n) names.push(n)
        }
        return names
    })
    const unitPicker = ref(false)
    const unitKw = ref('')
    const unitCustomName = ref('')
    const unitLibFiltered = computed(() => {
        const kw = unitKw.value.trim().toLowerCase()
        const lib = unitOptions.value.map((u) => u.name)
        if (!kw) return lib
        return lib.filter((n) => n.toLowerCase().includes(kw))
    })
    function openUnitPicker() {
        if (!editable.value) { needEdit(); return }
        ensureUnits()
        if (units.value.length === 0) {
            units.value.push({ id: 0, unitName: baseUnitName.value, ratio: 1, barcode: '', isBase: 1, a: 1, b: 1 } as any)
        }
        unitKw.value = ''
        unitCustomName.value = ''
        unitPicker.value = true
    }
    function addUnitByName(name: string) {
        const nm = (name || '').trim()
        if (!nm) return
        if (units.value.some((u) => (u.unitName || '').trim() === nm)) {
            uni.showToast({ title: `单位「${nm}」已存在`, icon: 'none' })
            return
        }
        if (!editable.value) { needEdit(); return }
        const idx = units.value.length
        const prevFactor = unitFactor(idx - 1)
        const pf: Record<string, string> = {}
        UNIT_PRICE_KEYS.forEach((k) => {
            const base = Number(priceForm[k as keyof typeof priceForm])
            pf[k] = isFinite(base) && prevFactor ? fmtPriceInput(base / prevFactor) : ''
        })
        units.value.push({ id: 0, unitName: nm, ratio: 1, barcode: '', isBase: 0, a: 1, b: 1 } as any)
        recalcUnitRatios()
        unitPriceForm.value[idx] = pf
        unitPicker.value = false
        uni.showToast({ title: `已添加辅单位「${nm}」，价格已按换算率自动填充`, icon: 'none' })
    }
    function addUnitCustom() {
        const v = unitCustomName.value.trim()
        if (!v) { uni.showToast({ title: '请输入单位名称', icon: 'none' }); return }
        addUnitByName(v)
    }
    function reindexAfterRemove(removedIdx: number) {
        const move = (src: Record<number, any>): Record<number, any> => {
            const out: Record<number, any> = {}
            Object.keys(src).forEach((k) => {
                const ki = Number(k)
                if (ki === removedIdx) return
                out[ki > removedIdx ? ki - 1 : ki] = src[ki]
            })
            return out
        }
        const ne = move({ ...unitEdits })
        Object.keys(unitEdits).forEach((k) => delete unitEdits[Number(k)])
        Object.assign(unitEdits, ne)
        const pe = move({ ...unitPriceEdits })
        Object.keys(unitPriceEdits).forEach((k) => delete unitPriceEdits[Number(k)])
        Object.assign(unitPriceEdits, pe)
        unitPriceForm.value = move(unitPriceForm.value)
        unitCostManual.value = move(unitCostManual.value)
    }
    function removeUnit(i: number) {
        if (!editable.value) { needEdit(); return }
        const u = units.value[i] as any
        if (!u || i === 0) return
        if (units.value.length <= 1) { uni.showToast({ title: '至少保留一个单位', icon: 'none' }); return }
        if (u.id) removedUnitIds.value.push(Number(u.id))
        const removedAb = unitAb(i)
        const nextOrig = units.value[i + 1] as any
        const nab = nextOrig ? unitAb(i + 1) : null
        units.value.splice(i, 1)
        const next = units.value[i] as any
        if (next && nab) {
            const ra = removedAb.a * nab.a
            const rb = removedAb.b * nab.b
            const ria = Math.round(ra), rib = Math.round(rb)
            if (Math.abs(ra - ria) < 1e-6 && Math.abs(rb - rib) < 1e-6 && ria > 0 && rib > 0) {
                let x = ria, y = rib
                while (y) { const t = x % y; x = y; y = t }
                next.a = ria / x
                next.b = rib / x
            } else {
                next.a = ra
                next.b = rb
            }
            recalcUnitRatios()
        }
        reindexAfterRemove(i)
        deps.bump()
        uni.showToast({ title: `已删除辅单位「${u.unitName}」，保存后生效`, icon: 'none' })
    }

    // ── 渠道 / 标记 / 开关 / 标签 ──
    function toggleChannel(v: string) {
        if (!editable.value) { needEdit(); return }
        const idx = form.saleChannels.indexOf(v)
        if (idx >= 0) form.saleChannels.splice(idx, 1)
        else form.saleChannels.push(v)
    }
    function toggleOnSale() {
        if (!editable.value) { needEdit(); return }
        form.status = form.status === 'ON_SALE' ? 'OFF_SALE' : 'ON_SALE'
    }

    // ── 图片 ──
    const imageLinkInput = ref('')
    function gateOrHint(g: { enabled: boolean; hint: string }): boolean {
        if (g.enabled) return true
        deps.onNeedEdit()
        uni.showToast({ title: g.hint, icon: 'none' })
        return false
    }
    async function pickImage(source: 'camera' | 'album') {
        if (!editable.value) { needEdit(); return }
        const gate = deps.getImageUploadGate()
        if (gate && !gateOrHint(gate)) return
        uni.chooseImage({
            count: 1,
            sourceType: [source],
            success: async (res) => {
                const file = res.tempFilePaths?.[0]
                if (!file) return
                uni.showLoading({ title: '上传中...' })
                try {
                    const url = await deps.uploadImage(file)
                    if (!url) throw new Error('图片上传通道不可用')
                    form.mainImage = url
                    deps.bump()
                    uni.hideLoading()
                    uni.showToast({ title: source === 'camera' ? '拍照完成，主图已更新' : '已设为主图', icon: 'none' })
                } catch (err: any) {
                    uni.hideLoading()
                    uni.showToast({ title: err?.message || '图片上传失败', icon: 'none' })
                }
            },
        })
    }
    function imageAction(source: string, value?: string) {
        if (source === 'link') {
            const url = String(value ?? '').trim()
            if (!url) { uni.showToast({ title: '请输入图片链接', icon: 'none' }); return }
            form.mainImage = url
            deps.bump()
            return
        }
        if (source === 'clear') {
            form.mainImage = ''
            deps.bump()
            return
        }
        if (source === 'camera' || source === 'album') void pickImage(source)
    }
    function thumbStyle(name: string): { background: string; color: string } {
        let h = 0
        const s = name || '商'
        for (let i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) >>> 0
        const color = PRODUCT_DETAIL_THUMB_COLORS[h % PRODUCT_DETAIL_THUMB_COLORS.length]
        return { background: color + '1A', color }
    }

    // ── 扫码结果回填（扫码 UI 在页面，结果经此写回） ──
    function applyScan(type: 'base' | 'unit', index: number, code: string) {
        const scanned = String(code || '').trim()
        if (!scanned) return
        if (type === 'unit') {
            const u = units.value[index]
            if (!u) return
            u.barcode = scanned
            unitEdits[index] = { ...(unitEdits[index] || {}), barcode: scanned }
            deps.bump()
            uni.showToast({ title: `已录入「${u.unitName || '辅单位'}」条码 ${scanned}`, icon: 'none' })
        } else {
            form.barcode = scanned
            deps.bump()
            uni.showToast({ title: `已录入商品条码 ${scanned}`, icon: 'none' })
        }
    }

    // ── 分类选择 ──
    function openCategoryPicker() {
        if (!editable.value) { needEdit(); return }
        ensureCategories()
        catModal.value = true
    }
    function pickCategory(cat: CategoryInfo) {
        if (!cat?.name) return
        form.categoryName = cat.name
        form.categoryId = Number(cat.id) || 0
        catModal.value = false
        deps.bump()
    }

    // ── 读取模板字段当前值（供通用渲染层） ──
    function valueOf(key: string): unknown {
        switch (key) {
            case 'spuName': return form.name
            case 'skuName': return skuName.value
            case 'spuCode': return spuCode.value
            case 'skuCode': return skuCode.value
            case 'brandName': return form.brandName
            case 'categoryId': return form.categoryId
            case 'categoryName': return form.categoryName
            case 'specs': return form.specs
            case 'mainUnit': return form.unit
            case 'barcode': return form.barcode
            case 'origin': return form.origin
            case 'alcoholContent': return form.alcoholContent
            case 'status': return form.status
            case 'mainImage': return form.mainImage
            case 'saleChannels': return form.saleChannels
            case 'enabled': return form.enabled
            case 'shelfLifeOn': return form.shelfLifeOn
            case 'batchOn': return form.batchOn
            case 'traceEnabled': return traceEnabled.value
            case 'isNew': return form.isNew
            case 'isRecommend': return form.isRecommend
            case 'marketingTags': return tags.value
            case 'boxBarcode': return boxBarcode.value
            case 'boxUnit': return boxUnit.value
            case 'boxRatio': return boxRatioText.value
            case 'volume': return volume.value
            case 'packaging': return packaging.value
            case 'temperature': return temperature.value
            case 'availableQty': return stock.value
            case 'warningThreshold': return warningThreshold.value
            case 'createdAt': return createdAt.value
            case 'updatedAt': return updatedAt.value
            case 'retailPrice': return priceForm.retailPrice
            case 'wholesalePrice': return priceForm.wholesalePrice
            case 'costPrice': return priceForm.costPrice
            case 'miniappPrice': return priceForm.miniappPrice
            case 'storePrice': return priceForm.storePrice
            case 'units': return units.value
            case 'onSale': return form.status === 'ON_SALE'
            default: return undefined
        }
    }
    function setValue(key: string, value: unknown): void {
        if (!editable.value) { needEdit(); return }
        switch (key) {
            case 'spuName': form.name = String(value ?? ''); break
            case 'skuName': skuName.value = String(value ?? ''); break
            case 'skuCode': skuCode.value = String(value ?? ''); break
            case 'brandName': form.brandName = String(value ?? ''); break
            case 'categoryName': form.categoryName = String(value ?? ''); break
            case 'specs': form.specs = String(value ?? ''); break
            case 'mainUnit': {
                const v = String(value ?? '').trim()
                if (!v) return
                if (usedUnitNames.value.includes(v)) {
                    uni.showToast({ title: `单位「${v}」已被辅单位使用`, icon: 'none' })
                    return
                }
                form.unit = v
                if (units.value.length === 1 && Number(units.value[0].isBase) === 1 && !units.value[0].id) {
                    units.value[0].unitName = v
                }
                for (const u of units.value) u.isMain = u.unitName === v
                break
            }
            case 'barcode': form.barcode = String(value ?? ''); break
            case 'origin': form.origin = String(value ?? ''); break
            case 'alcoholContent': form.alcoholContent = String(value ?? ''); break
            case 'status': form.status = String(value || 'ON_SALE') === 'OFF_SALE' ? 'OFF_SALE' : 'ON_SALE'; break
            case 'saleChannels': form.saleChannels = Array.isArray(value) ? value.map(String) : []; break
            case 'enabled': form.enabled = Boolean(value); break
            case 'shelfLifeOn': form.shelfLifeOn = Boolean(value); break
            case 'batchOn': form.batchOn = Boolean(value); break
            case 'traceEnabled': traceEnabled.value = Boolean(value); break
            case 'isNew': form.isNew = Boolean(value); break
            case 'isRecommend': form.isRecommend = Boolean(value); break
            case 'marketingTags': tags.value = Array.isArray(value) ? value.map(String) : []; break
            case 'boxBarcode': boxBarcode.value = String(value ?? ''); break
            case 'boxUnit': boxUnit.value = String(value ?? ''); break
            case 'boxRatio': boxRatioText.value = String(value ?? '1'); break
            case 'volume': volume.value = String(value ?? ''); break
            case 'packaging': packaging.value = String(value ?? ''); break
            case 'temperature': temperature.value = String(value ?? 'NORMAL'); break
            case 'warningThreshold': warningThreshold.value = numericOrZero(value); break
            default: break
        }
        deps.bump()
    }
    function optionsOf(key: string): ZxFieldBridgeOption[] {
        switch (key) {
            case 'brandName':
                void ensureBrands()
                return brandOptions.value.map((b) => ({ label: b.name, value: b.name }))
            case 'categoryName':
                void ensureCategories()
                return categoryOptions.value.map((c) => ({ label: c.name, value: c.name }))
            case 'specs':
                void ensureSpecOriginLibs()
                return specOptions.value.map((s) => ({ label: s, value: s }))
            case 'origin':
                void ensureSpecOriginLibs()
                return originOptions.value.map((s) => ({ label: s, value: s }))
            case 'mainUnit':
                void ensureUnits()
                return unitOptions.value.map((u) => ({ label: u.name, value: u.name }))
            default:
                return []
        }
    }

    function callOp(op: string, ...args: unknown[]): unknown {
        switch (op) {
            case 'need-edit': needEdit(); return undefined
            case 'toast': uni.showToast({ title: String(args[0] ?? ''), icon: 'none' }); return undefined
            case 'field-changed': deps.bump(); return undefined
            case 'image-action': imageAction(String(args[0]), args[1] === undefined ? undefined : String(args[1])); return undefined
            case 'thumb-style': return thumbStyle(String(args[0] ?? ''))
            case 'scan': deps.openScanner('base', -1); return undefined
            case 'unit-scan': deps.openScanner('unit', Number(args[0] ?? -1)); return undefined
            case 'category-picker': openCategoryPicker(); return undefined
            case 'price-rows': return priceRows.value
            case 'price-units': return priceUnits.value
            case 'sub-units': return subUnits.value
            case 'price-value': return (priceForm as any)[String(args[0])]
            case 'price-focus': onPriceFocus(String(args[0])); return undefined
            case 'price-input': onPriceInput(String(args[0]), String(args[1] ?? '')); return undefined
            case 'unit-price-value': return unitCellDisplay(Number(args[0]), String(args[1]))
            case 'unit-price-focus': onUnitCellFocus(Number(args[0]), String(args[1])); return undefined
            case 'unit-price-input': onUnitCellInput(Number(args[0]), String(args[1]), String(args[2] ?? '')); return undefined
            case 'unit-ab-value': return abValue(Number(args[0]), args[1] as 'a' | 'b')
            case 'unit-ab-focus': onSubRatioFocus(Number(args[0]), args[1] as 'a' | 'b'); return undefined
            case 'unit-ab-input': onSubRatio(Number(args[0]), args[1] as 'a' | 'b', String(args[2] ?? '')); return undefined
            case 'unit-ab-blur': onSubRatioBlur(Number(args[0]), args[1] as 'a' | 'b', String(args[2] ?? '')); return undefined
            case 'unit-barcode': onUnitBarcode(Number(args[0]), String(args[1] ?? '')); return undefined
            case 'unit-remove': removeUnit(Number(args[0])); return undefined
            case 'unit-add': openUnitPicker(); return undefined
            case 'unit-chain-text': return chainText.value
            case 'derived': {
                const d = String(args[0])
                if (d === 'margin') return marginText.value
                if (d === 'stockAmount') return stockAmount.value
                if (d === 'stockBreakdown') return stockBreakdown.value
                if (d === 'createdAt') return createdAt.value
                if (d === 'updatedAt') return updatedAt.value
                return ''
            }
            case 'derived-badge': {
                const part = String(args[1])
                if (part === 'class') return stockBadgeCls.value
                return stockBadgeTxt.value
            }
            case 'toggle-on-sale': toggleOnSale(); return undefined
            default: return undefined
        }
    }

    const bridge: ZxFieldBridge = {
        get editable() { return editable.value },
        value: valueOf,
        set: setValue,
        options: optionsOf,
        call: callOp,
    }

    watch(deps.model, hydrateFromModel, { immediate: true })
    watch(
        [form, units, priceForm, tags, stock, warningThreshold, traceEnabled, skuName, spuCode, skuCode, boxBarcode, boxUnit, boxRatioText, volume, packaging, temperature, createdAt, updatedAt],
        () => commitAll(),
        { deep: true, flush: 'sync' },
    )

    return {
        bridge,
        hydrateFromModel,
        applyScan,
        imageAction,
        unitPicker,
        unitKw,
        unitCustomName,
        unitLibFiltered,
        openUnitPicker,
        addUnitByName,
        addUnitCustom,
        catModal,
        categoryOptions,
        pickCategory,
    }
}
