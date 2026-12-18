<template>
    <view class="zx-sale-create zxf-fields" data-zxform-component="ZxSaleCreate" :data-zxform-template="templateTag">
        <view class="sale-hd">
            <back-button @click="goBack" />
            <text class="hd-title">销售开单</text>
            <view class="sale-local-btn" @tap="openLocalDocs"><text>本地单据{{ localDocs.length ? '(' + localDocs.length + ')' : '' }}</text></view>
            <view class="hd-status" :class="statusClass"><text class="hd-status-text">{{ statusText }}</text></view>
        </view>

        <scroll-view class="sale-body" scroll-y>
            <view class="sale-store" v-if="storeName"><text class="sale-store-label">当前门店</text><text class="sale-store-name">{{ storeName }}</text></view>
            <ZxFormStateBanner
                v-if="syncMessage"
                :state="syncState"
                :offline="syncOffline"
                :pending-count="pendingSyncCount"
                :conflict="syncConflict"
                :message="syncMessage"
                @retry="retrySync"
            />
            <view class="sale-conflict-snapshot" v-if="conflictSnapshotText">
                <text>服务端快照：{{ conflictSnapshotText }}</text>
            </view>

            <!-- 主渲染路径：sale.create 模板字段 → 通用 ZxFormSection → ZxFormField / ZxFormLineItems -->
            <ZxFormSection
                v-for="section in view.sections"
                :key="section.key"
                :section="section"
                :units="view.units"
                :main-unit="view.mainUnit"
                :rows-by-field="view.rowsByField"
                :disabled="!editable || submitting"
                :bridge="bridge"
                @field-change="onFieldChange"
                @row-add="onRowAdd"
                @row-remove="onRowRemove"
                @row-update="onRowUpdate"
                @units-update="onUnitsUpdate"
            />

            <view class="sale-result" v-if="lastBillNo">
                <text class="sale-result-title">已生成销售单 {{ lastBillNo }}</text>
                <view class="sale-result-actions">
                    <view class="sale-result-btn" @tap="goDetail">查看销售单</view>
                    <view class="sale-result-btn" @tap="printBill">打印</view>
                </view>
            </view>
        </scroll-view>

        <view class="sale-bar">
            <view class="sale-bar-btn sale-bar-btn--ghost" @tap="saveDraft">暂存草稿</view>
            <view
                class="sale-bar-btn sale-bar-btn--primary"
                :class="{ 'sale-bar-btn--dis': submitting || !gateCreate.enabled }"
                @tap="submitSale"
            >{{ submitting ? '提交中...' : '提交销售单' }}</view>
        </view>

        <!-- 本地草稿/待同步单列表：重启后从 SQLite 恢复并继续提交 -->
        <view class="sale-mask" v-if="draftsOpen" @tap="draftsOpen = false">
            <view class="sale-popup" @tap.stop>
                <view class="sale-popup-head">
                    <text class="sale-popup-title">本地单据</text>
                    <text class="sale-popup-close" @tap="draftsOpen = false">×</text>
                </view>
                <view class="sale-empty" v-if="!localDocs.length">暂无本地单据</view>
                <view class="sale-option" v-for="d in localDocs" :key="d.clientId" @tap="resumeDocument(d.clientId)">
                    <view class="sale-option-main">
                        <text class="sale-option-name">{{ d.customerName }} · {{ d.amount }}</text>
                        <text class="sale-option-spec">{{ docStatusText(d.status) }} {{ d.errorCode }} {{ d.billNo }}</text>
                    </view>
                    <text class="sale-option-meta">恢复</text>
                </view>
            </view>
        </view>

        <!-- 商品选择弹层（本地商品仓库 / H5 预览内存列表） -->
        <view class="sale-mask" v-if="productPicker" @tap="productPicker = false">
            <view class="sale-popup" @tap.stop>
                <view class="sale-popup-head">
                    <text class="sale-popup-title">选择商品</text>
                    <text class="sale-popup-close" @tap="productPicker = false">×</text>
                </view>
                <input class="sale-search" v-model="productKeyword" placeholder="搜索商品名/条码/规格" confirm-type="search" />
                <view class="sale-option" v-for="p in filteredProducts" :key="p.skuId" @tap="pickProduct(p)">
                    <view class="sale-option-main">
                        <text class="sale-option-name">{{ p.spuName || p.skuName || p.skuId }}</text>
                        <text class="sale-option-spec">{{ p.spec }} {{ p.mainUnit ? ('主单位 ' + p.mainUnit) : '' }}</text>
                    </view>
                    <text class="sale-option-meta">¥{{ fmtPrice(p.retailPrice) }} · 库{{ fmtQty(p.availableQty) }}</text>
                </view>
                <view class="sale-empty" v-if="!filteredProducts.length">{{ productsLoading ? '加载商品中...' : '没有匹配的本地商品' }}</view>
            </view>
        </view>

        <!-- 客户选择弹层 -->
        <view class="sale-mask" v-if="customerPicker" @tap="customerPicker = false">
            <view class="sale-popup" @tap.stop>
                <view class="sale-popup-head">
                    <text class="sale-popup-title">选择客户</text>
                    <text class="sale-popup-close" @tap="customerPicker = false">×</text>
                </view>
                <view class="sale-option" v-for="c in customers" :key="String(c.id)" @tap="pickCustomer(c)">
                    <view class="sale-option-main">
                        <text class="sale-option-name">{{ c.name }}</text>
                        <text class="sale-option-spec">{{ c.mobile || '' }} {{ c.customerType || '' }}</text>
                    </view>
                </view>
                <view class="sale-empty" v-if="!customers.length">暂无客户（可留空按散客开单）</view>
            </view>
        </view>
    </view>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref, shallowRef } from 'vue'
import { onLoad, onShow } from '@dcloudio/uni-app'
import BackButton from '@/components/back-button.vue'
import { usePermissionGate } from '@/composables/usePermissionGate'
import { useUserStore } from '@/stores/user'
import { FormModel } from '@/zxform/core/model'
import { buildFormView } from '@/zxform/renderer/view'
import { SALE_CREATE_DEFINITION } from '@/zxform/templates/sale-create'
import ZxFormSection from '@/zxform/renderer/ZxFormSection.vue'
import ZxFormStateBanner from '@/zxform/renderer/ZxFormStateBanner.vue'
import { createSaleCreateBridge, calculateSaleRow, type SaleCustomerOption, type SaleProductOption } from '../sale-create-bridge'
import { businessSettingsState, formatPriceNumber, formatQuantityNumber, loadBusinessSettings } from '@/utils/business-settings'
import { customersApi } from '@/api/modules/customers'
import {
    openOfflineDatabase,
    closeOfflineDatabase,
} from '@/offline/db/database'
import {
    listProductArchiveRecords,
    findProductArchiveByBarcode,
    fetchProductArchivePreview,
} from '@/offline'
import {
    saveSaleLocalDocument,
    newSaleClientId,
    type SaleDocumentInput,
} from '@/offline/repositories/sale-documents'
import {
    listSaleLocalDocuments,
    getSaleLocalDocument,
    enqueueSaleOutbox,
    enqueueAndFlushSale,
    syncSaleOutboxFromServer,
    retrySaleSync,
    getSaleOutboxStatus,
    submitSaleOrderPreview,
    buildSaleOrderPayload,
    makeSaleIdempotencyKey,
} from '@/offline'
import { scanCode } from '@/native/scan'

defineProps<{ doc?: string; groupDocs?: string[] }>()

const { buttonGate } = usePermissionGate()
const gateCreate = buttonGate(['sale:create'])
const userStore = useUserStore()

const settings = businessSettingsState
const fmtPrice = (v: unknown): string => formatPriceNumber(v as any, settings)
const fmtQty = (v: unknown): string => formatQuantityNumber(v as any, settings)

const templateTag = computed(() => `${SALE_CREATE_DEFINITION.formKey}@${SALE_CREATE_DEFINITION.version}`)
const tenantId = computed(() => String((userStore.user as any)?.tenantId || 'default'))
const storeId = ref<number | null>(null)
const storeName = computed(() => String((userStore.user as any)?.storeName || (storeId.value ? `门店 ${storeId.value}` : '默认门店')))

const editable = ref(true)
const tick = ref(0)
const submitting = ref(false)
const clientId = ref(newSaleClientId())
const model = shallowRef<FormModel>(
    new FormModel({
        definition: SALE_CREATE_DEFINITION,
        tenantId: tenantId.value,
        localId: clientId.value,
        values: {
            clientId: clientId.value,
            customerId: '',
            customerName: '',
            saleType: 'CASH',
            inventoryCheck: true,
            traceRequired: false,
            remark: '',
            storeId: null,
            storeName: '',
            items: [],
        },
    }),
)

const view = computed(() => {
    tick.value
    return buildFormView(model.value)
})

// ── 同步状态 ──
const syncState = ref('')
const syncMessage = ref('')
const syncOffline = ref(false)
const syncConflict = ref(false)
const pendingSyncCount = ref(0)
const lastBillNo = ref('')
const conflictSnapshotText = ref('')
const localDocs = ref<Array<{ clientId: string; status: string; customerName: string; billNo: string; errorCode: string; amount: string }>>([])
const draftsOpen = ref(false)
const resumeClientId = ref('')
let networkHandler: ((res: { isConnected?: boolean }) => void) | null = null

function docStatusText(status: string): string {
    if (status === 'synced') return '已同步'
    if (status === 'conflict') return '冲突'
    if (status === 'failed') return '失败'
    if (status === 'queued' || status === 'pending') return '待同步'
    return '草稿'
}

// ── 数据：本地商品 / 客户 ──
const products = ref<SaleProductOption[]>([])
const productsLoading = ref(false)
const customers = ref<SaleCustomerOption[]>([])
const productPicker = ref(false)
const customerPicker = ref(false)
const productKeyword = ref('')
const filteredProducts = computed(() => {
    const kw = productKeyword.value.trim().toLowerCase()
    if (!kw) return products.value.slice(0, 200)
    return products.value.filter((p) => {
        const hay = [p.spuName, p.skuName, p.barcode, p.spec, p.skuCode].filter(Boolean).join(' ').toLowerCase()
        return hay.includes(kw)
    }).slice(0, 200)
})

const editor = createSaleCreateBridge({
    model,
    editable: () => editable.value,
    bump: () => { tick.value += 1 },
    onNeedEdit: () => { editable.value = true },
    getCustomers: () => customers.value,
    openCustomerPicker: () => { customerPicker.value = true },
    openProductPicker: () => { productPicker.value = true },
    openScanAdd: () => { void scanAdd() },
    openTraceScan: () => { void scanAdd() },
})
const { bridge } = editor

function onFieldChange(key: string, value: unknown): void {
    bridge.set(key, value)
}
function onRowAdd(): void {
    bridge.call('line-add')
}
function onRowRemove(_fieldKey: string, rowId: string): void {
    bridge.call('line-remove', rowId)
}
function onRowUpdate(_fieldKey: string, payload: { id: string; patch: Record<string, unknown> }): void {
    bridge.call('line-update', payload)
}
function onUnitsUpdate(payload: { units: unknown[]; mainUnit?: string }): void {
    if (payload.mainUnit !== undefined) bridge.set('mainUnit', payload.mainUnit)
    bridge.set('units', payload.units)
}

function archiveValuesToProduct(values: Record<string, any>): SaleProductOption {
    return {
        skuId: Number(values.skuId),
        spuId: values.spuId,
        skuName: values.skuName,
        spuName: values.spuName,
        spec: values.specs || values.spec || '',
        barcode: values.barcode,
        skuCode: values.skuCode,
        mainUnit: values.mainUnit,
        baseUnit: values.baseUnit,
        units: Array.isArray(values.units) ? values.units : [],
        retailPrice: values.retailPrice,
        wholesalePrice: values.wholesalePrice,
        costPrice: values.costPrice,
        miniappPrice: values.miniappPrice,
        storePrice: values.storePrice,
        availableQty: values.availableQty,
        traceEnabled: Boolean(values.traceEnabled),
        status: values.skuStatus,
        spuStatus: values.spuStatus,
    }
}

async function loadLocalProducts(): Promise<void> {
    productsLoading.value = true
    let db: any = null
    try {
        db = await openOfflineDatabase()
        if (db && !db.previewOnly) {
            const records = await listProductArchiveRecords(db, tenantId.value, { limit: 10000 })
            products.value = records.map((r) => archiveValuesToProduct(r.values as Record<string, any>))
        } else {
            // H5 预览：只拉一次真实 A2 增量做内存预览（明确 preview，不冒充离线）
            const records = await fetchProductArchivePreview({})
            products.value = records.map((r) => archiveValuesToProduct(r.values as Record<string, any>))
        }
    } catch {
        products.value = []
    } finally {
        await closeOfflineDatabase(db).catch(() => undefined)
        productsLoading.value = false
    }
}

async function loadCustomers(): Promise<void> {
    try {
        const res: any = await customersApi.list({ page: 1, pageSize: 200 })
        const list = res?.list || res?.records || []
        customers.value = list.map((c: any) => ({
            id: c.id,
            name: String(c.name || ''),
            mobile: c.mobile || c.phone || '',
            customerType: c.customerType || c.type || '',
            priceTier: c.priceTier || '',
        }))
    } catch {
        customers.value = []
    }
}

function pickProduct(p: SaleProductOption): void {
    editor.addProduct(p)
    productPicker.value = false
}

function pickCustomer(c: SaleCustomerOption): void {
    bridge.set('customerName', c.name)
    customerPicker.value = false
}

async function scanAdd(): Promise<void> {
    if (!editable.value || submitting.value) return
    let code = ''
    try {
        const scanRes = await scanCode({})
        code = String((scanRes as any)?.code || '')
    } catch {
        uni.showToast({ title: '扫码失败或取消', icon: 'none' })
        return
    }
    const barcode = String(code || '').trim()
    if (!barcode) return
    // 本地精确条码查找（SQLite）；H5 预览退化为本地内存列表精确匹配
    let product: SaleProductOption | undefined
    let db: any = null
    try {
        db = await openOfflineDatabase()
        if (db && !db.previewOnly) {
            const record = await findProductArchiveByBarcode(db, tenantId.value, barcode)
            if (record) product = archiveValuesToProduct(record.values as Record<string, any>)
        }
    } catch { /* ignore */ } finally {
        await closeOfflineDatabase(db).catch(() => undefined)
    }
    if (!product) {
        product = products.value.find((p) => String(p.barcode || '') === barcode)
    }
    if (!product) {
        uni.showToast({ title: `本地商品库未找到条码 ${barcode}`, icon: 'none' })
        return
    }
    editor.addProduct(product)
}

function buildSaleInputFromModel(trigger: 'draft' | 'submit'): SaleDocumentInput {
    const rows = model.value.getRows('items')
    const items = rows.map((row, index) => {
        const calc = calculateSaleRow(row)
        return {
            lineNo: index + 1,
            skuId: Number(row.skuId),
            skuName: row.skuName,
            inputUnit: row.inputUnit,
            inputQty: Number(row.inputQty),
            inputFactor: calc.inputFactor,
            mainUnit: calc.mainUnit,
            mainFactor: calc.mainFactor,
            baseQty: calc.baseQty,
            unitPrice: Number(row.unitPrice),
            amount: calc.amount,
            isGift: Boolean(row.isGift || Number(row.unitPrice) === 0),
            unitsSnapshot: row.units,
            remark: row.remark,
            traceCodes: row.traceCodes || [],
            priceType: row.priceType || 'RETAIL',
            spec: row.spec,
            barcode: row.barcode,
            boxQty: 0,
            bottleQty: Number(row.inputQty),
        }
    })
    return {
        clientId: clientId.value,
        customerId: model.value.getValue('customerId') ? Number(model.value.getValue('customerId')) : null,
        customerName: String(model.value.getValue('customerName') || '散客'),
        customerMobile: String(
            customers.value.find((c) => c.name === model.value.getValue('customerName'))?.mobile || '',
        ),
        storeId: storeId.value,
        storeName: storeName.value,
        saleType: String(model.value.getValue('saleType') || 'CASH'),
        remark: String(model.value.getValue('remark') || ''),
        inventoryCheck: model.value.getValue('inventoryCheck') !== false,
        items,
        status: trigger === 'draft' ? 'draft' : 'queued',
    }
}

function setSyncFromDoc(status: string | undefined, billNo?: string, errorCode?: string): void {
    if (status === 'synced') {
        syncState.value = 'synced'
        syncMessage.value = `已提交成功${billNo ? '，正式单号 ' + billNo : ''}`
        lastBillNo.value = billNo || lastBillNo.value
        syncConflict.value = false
    } else if (status === 'conflict') {
        syncState.value = 'conflict'
        syncConflict.value = true
        syncMessage.value = `提交冲突（${errorCode || 'CONFLICT'}），已保留本地单据与服务端快照，可人工处理后重试`
    } else if (status === 'failed') {
        syncState.value = 'failed'
        syncMessage.value = `同步失败（${errorCode || 'FAILED'}），本地单据已保留，可重试`
    } else if (status === 'queued' || status === 'draft') {
        syncState.value = 'pending'
        syncMessage.value = '已保存到本地 SQLite，待同步'
    } else {
        syncState.value = 'pending'
        syncMessage.value = '已保存到本地 SQLite，待同步'
    }
}

async function saveDraft(): Promise<void> {
    if (!gateCreate.value.enabled) { uni.showToast({ title: gateCreate.value.hint, icon: 'none' }); return }
    if (model.value.getRows('items').length === 0) { uni.showToast({ title: '请先添加商品', icon: 'none' }); return }
    await persist('draft')
}

async function submitSale(): Promise<void> {
    if (!gateCreate.value.enabled) { uni.showToast({ title: gateCreate.value.hint, icon: 'none' }); return }
    if (submitting.value) return
    if (model.value.getRows('items').length === 0) { uni.showToast({ title: '请至少添加一个商品', icon: 'none' }); return }
    const errs = editor.stockErrors()
    if (errs.length) { uni.showToast({ title: errs[0], icon: 'none' }); return }
    submitting.value = true
    try {
        await persist('submit')
    } finally {
        submitting.value = false
    }
}

async function withDb<T>(fn: (db: any) => Promise<T>): Promise<T | null> {
    let db: any = null
    try {
        db = await openOfflineDatabase()
        return await fn(db)
    } finally {
        await closeOfflineDatabase(db).catch(() => undefined)
    }
}

/** 从当前本地单据刷新状态条、正式单号与冲突服务端快照 */
async function refreshCurrentDoc(db: any): Promise<void> {
    const doc = await getSaleLocalDocument(db, tenantId.value, clientId.value)
    if (!doc) return
    setSyncFromDoc(doc.status, doc.billNo, doc.errorCode)
    if (doc.status === 'synced' && doc.billNo) lastBillNo.value = doc.billNo
    if (doc.status === 'conflict' || doc.status === 'failed') {
        const snap = doc.serverSnapshot as any
        const parts: string[] = []
        if (doc.errorCode) parts.push(String(doc.errorCode))
        if (snap?.errorMsg) parts.push(String(snap.errorMsg))
        if (snap?.receivableAmount !== undefined && snap?.receivableAmount !== null) parts.push(`服务端应收 ${snap.receivableAmount}`)
        conflictSnapshotText.value = parts.join(' · ')
    } else {
        conflictSnapshotText.value = ''
    }
}

async function refreshLocalDocs(db: any): Promise<void> {
    const docs = await listSaleLocalDocuments(db, tenantId.value, { limit: 50 })
    localDocs.value = docs.map((d) => {
        const items = Array.isArray(d.items) ? d.items : []
        const localSum = items.reduce((s: number, it: any) => s + Number(it.amount || 0), 0)
        const snap = d.serverSnapshot as any
        return {
            clientId: d.clientId,
            status: d.status,
            customerName: String((d.payload as any)?.customerName || '散客'),
            billNo: String(d.billNo || ''),
            errorCode: String(d.errorCode || ''),
            amount: String(snap?.receivableAmount ?? localSum.toFixed(2)),
        }
    })
}

/** 前台恢复/联网自动 flush 本租户 sale.create outbox，并回读本地单据状态 */
async function autoFlush(): Promise<void> {
    await withDb(async (db) => {
        if (!db || db.previewOnly) return
        await syncSaleOutboxFromServer(db, tenantId.value)
        const status = await getSaleOutboxStatus(db, tenantId.value)
        pendingSyncCount.value = status.pending + status.sending
        syncConflict.value = status.conflict > 0
        syncOffline.value = false
        await refreshLocalDocs(db)
        await refreshCurrentDoc(db)
    })
}

async function loadLocalDocsOnly(): Promise<void> {
    await withDb(async (db) => {
        if (!db || db.previewOnly) return
        await refreshLocalDocs(db)
    })
}

function openLocalDocs(): void {
    void loadLocalDocsOnly()
    draftsOpen.value = true
}

/** 按 clientId 从 SQLite 恢复本地单据到开单页（重启/离页恢复入口） */
async function resumeDocument(clientIdToResume: string): Promise<void> {
    await withDb(async (db) => {
        if (!db || db.previewOnly) return
        const doc = await getSaleLocalDocument(db, tenantId.value, clientIdToResume)
        if (!doc) return
        clientId.value = doc.clientId
        const payload = (doc.payload || {}) as Record<string, any>
        model.value.setValue('clientId', doc.clientId)
        model.value.setValue('idempotencyKey', doc.idempotencyKey)
        model.value.setValue('customerId', payload.customerId ?? '')
        model.value.setValue('customerName', payload.customerName || '')
        model.value.setValue('saleType', payload.saleType || 'CASH')
        model.value.setValue('remark', payload.remark || '')
        model.value.setValue('inventoryCheck', payload.inventoryCheck !== false)
        model.value.setValue('storeId', payload.storeId ?? null)
        model.value.setValue('storeName', payload.storeName || '')
        const restoredRows = (doc.items || []).map((item, index) => {
            const product = products.value.find((p) => Number(p.skuId) === Number(item.skuId))
            const units = Array.isArray(item.unitsSnapshot) ? item.unitsSnapshot : (product?.units || [])
            return {
                id: `row-${Date.now()}-${index + 1}`,
                skuId: item.skuId,
                spuId: product?.spuId,
                skuName: product?.skuName || String(item.skuId),
                productName: product?.spuName || product?.skuName || String(item.skuId),
                spec: item.spec || product?.spec || '',
                barcode: item.barcode || product?.barcode || '',
                inputUnit: item.inputUnit || '',
                inputQty: Number(item.inputQty ?? 0),
                unitPrice: Number(item.unitPrice ?? 0),
                mainUnit: item.mainUnit || '',
                inputFactor: item.inputFactor,
                mainFactor: item.mainFactor,
                baseQty: item.baseQty,
                amount: item.amount,
                units,
                isGift: Boolean(item.isGift),
                traceCodes: Array.isArray(item.traceCodes) ? item.traceCodes : [],
                priceType: item.priceType || 'RETAIL',
                remark: item.remark,
                availableQty: product?.availableQty ?? null,
                // 恢复的历史行视为手填价，避免恢复后切换客户性质覆盖原价
                priceManual: true,
            }
        })
        model.value.setValue('items', restoredRows)
        tick.value += 1
        draftsOpen.value = false
        await refreshCurrentDoc(db)
        // 恢复后若联网立即尝试同步（同一幂等键）
        if (typeof navigator === 'undefined' || navigator.onLine !== false) {
            await syncSaleOutboxFromServer(db, tenantId.value)
            await refreshCurrentDoc(db)
            const status = await getSaleOutboxStatus(db, tenantId.value)
            pendingSyncCount.value = status.pending + status.sending
            syncConflict.value = status.conflict > 0
        }
        await refreshLocalDocs(db)
    })
}

async function persist(trigger: 'draft' | 'submit'): Promise<void> {
    const input = buildSaleInputFromModel(trigger)
    let db: any = null
    try {
        db = await openOfflineDatabase()
        if (!db || db.previewOnly) {
            if (trigger === 'draft') {
                uni.showToast({ title: 'H5 预览无 SQLite，无法本地暂存（不冒充离线）', icon: 'none' })
                return
            }
            // H5 预览：只走一次真实在线接口（preview，不冒充离线）
            const orderPayload = buildSaleOrderPayload(input, input.clientId || clientId.value)
            const idem = makeSaleIdempotencyKey(tenantId.value, input.clientId || clientId.value, orderPayload)
            const outcome = await submitSaleOrderPreview({ ...orderPayload, idempotencyKey: idem })
            if (outcome.ok) {
                syncState.value = 'synced'
                syncMessage.value = `已提交成功，正式单号 ${outcome.serverNo || ''}（H5 在线预览，无离线库）`
                lastBillNo.value = outcome.serverNo || ''
                uni.showToast({ title: '已提交', icon: 'success' })
            } else {
                syncState.value = outcome.kind === 'conflict' ? 'conflict' : 'failed'
                syncMessage.value = outcome.message || '提交失败'
                uni.showToast({ title: outcome.message || '提交失败', icon: 'none' })
            }
            return
        }
        const saved = await saveSaleLocalDocument(db, tenantId.value, input)
        clientId.value = saved.clientId
        model.value.setValue('clientId', saved.clientId)
        model.value.setValue('idempotencyKey', saved.idempotencyKey)
        if (trigger === 'draft') {
            setSyncFromDoc(saved.document.status)
            await refreshLocalDocs(db)
            uni.showToast({ title: '已保存到本地草稿', icon: 'success' })
            return
        }
        const online = typeof navigator === 'undefined' || navigator.onLine !== false
        if (!online) {
            await enqueueSaleOutbox(db, tenantId.value, saved.document)
            syncOffline.value = true
            syncState.value = 'pending'
            syncMessage.value = '当前离线：已保存到本地并进入 outbox，联网后自动重试'
            await refreshLocalDocs(db)
            return
        }
        await enqueueAndFlushSale(db, tenantId.value, saved.document)
        const status = await getSaleOutboxStatus(db, tenantId.value)
        pendingSyncCount.value = status.pending + status.sending
        syncConflict.value = status.conflict > 0
        await refreshCurrentDoc(db)
        const row = status.items.find((it) => it.idempotencyKey === saved.idempotencyKey)
        setSyncFromDoc(row?.status, row?.serverNo || undefined, row?.errorCode || undefined)
        await refreshLocalDocs(db)
        if (row?.status === 'done') uni.showToast({ title: '已提交销售单', icon: 'success' })
        else if (row?.status === 'conflict') uni.showToast({ title: '提交冲突，可查看服务端快照后重试', icon: 'none' })
        else if (row?.status === 'failed') uni.showToast({ title: '提交失败，本地已保留可重试', icon: 'none' })
    } catch (err: any) {
        syncState.value = 'failed'
        syncMessage.value = err?.message || '保存/提交失败'
        uni.showToast({ title: syncMessage.value, icon: 'none' })
    } finally {
        await closeOfflineDatabase(db).catch(() => undefined)
    }
}

/** 人工重试：failed/conflict 行先经 resetOutboxOperation 重置，再按同一幂等键重提 */
async function retrySync(): Promise<void> {
    let db: any = null
    try {
        db = await openOfflineDatabase()
        if (!db || db.previewOnly) return
        const { reset } = await retrySaleSync(db, tenantId.value)
        const status = await getSaleOutboxStatus(db, tenantId.value)
        pendingSyncCount.value = status.pending + status.sending
        syncConflict.value = status.conflict > 0
        await refreshLocalDocs(db)
        await refreshCurrentDoc(db)
        if (reset > 0) uni.showToast({ title: `已重置 ${reset} 条失败/冲突记录并重新提交`, icon: 'none' })
    } catch (err: any) {
        syncState.value = 'failed'
        syncMessage.value = err?.message || '重试失败'
    } finally {
        await closeOfflineDatabase(db).catch(() => undefined)
    }
}

const statusText = computed(() => {
    if (syncState.value === 'synced') return '已同步'
    if (syncState.value === 'failed') return '同步失败'
    if (syncState.value === 'conflict') return '有冲突'
    if (model.value.getRows('items').length > 0) return '未保存'
    return '草稿'
})
const statusClass = computed(() => ({
    'hd-status--saved': syncState.value === 'synced',
    'hd-status--draft': syncState.value === 'failed' || syncState.value === 'conflict' || model.value.getRows('items').length > 0,
}))

function goBack(): void {
    uni.navigateBack()
}
function goDetail(): void {
    if (!lastBillNo.value) return
    uni.navigateTo({ url: `/pages-sub/order/sales/sale-detail?billNo=${encodeURIComponent(lastBillNo.value)}` })
}
async function printBill(): Promise<void> {
    if (!lastBillNo.value) return
    try {
        const mod = await import('@/native/print')
        await (mod as any).printSaleBill(lastBillNo.value)
    } catch (err: any) {
        uni.showToast({ title: err?.message || '打印不可用', icon: 'none' })
    }
}

async function handlePageShow(): Promise<void> {
    await autoFlush()
    if (resumeClientId.value) {
        const id = resumeClientId.value
        resumeClientId.value = ''
        await resumeDocument(id)
    }
}

onLoad((options: any) => {
    if (options?.clientId) resumeClientId.value = String(options.clientId)
    void loadBusinessSettings()
    void loadLocalProducts()
    void loadCustomers()
    void loadLocalDocsOnly()
})
onShow(() => {
    void handlePageShow()
})
onMounted(() => {
    storeId.value = Number((userStore.user as any)?.storeId || 0) || null
    model.value.setValue('storeId', storeId.value)
    model.value.setValue('storeName', storeName.value)
    const u = uni as any
    if (typeof u.onNetworkStatusChange === 'function') {
        networkHandler = (res: { isConnected?: boolean }) => {
            if (res && res.isConnected) void autoFlush()
        }
        u.onNetworkStatusChange(networkHandler)
    }
})
onBeforeUnmount(() => {
    const u = uni as any
    if (networkHandler && typeof u.offNetworkStatusChange === 'function') {
        u.offNetworkStatusChange(networkHandler)
        networkHandler = null
    }
})
</script>

<style lang="scss" scoped>
.zx-sale-create {
    display: flex;
    flex-direction: column;
    min-height: 100vh;
    background: $uni-bg-color-page;
}

.sale-hd {
    display: flex;
    align-items: center;
    gap: 16rpx;
    padding: 16rpx 24rpx;
    background: $uni-bg-color;
}

.hd-title {
    flex: 1;
    font-size: $zx-font-title;
    font-weight: 700;
    color: $uni-text-color;
}

.hd-status {
    padding: 4rpx 16rpx;
    border-radius: $uni-border-radius-pill;
    font-size: $zx-font-caption;
}

.hd-status--saved {
    background: $uni-color-primary-soft;
    color: $uni-color-primary;
}

.hd-status--draft {
    background: $uni-bg-color-grey;
    color: $uni-text-color-grey;
}

.sale-local-btn {
    padding: 4rpx 14rpx;
    border: 1rpx solid $uni-border-color;
    border-radius: $uni-border-radius-pill;
    font-size: $zx-font-caption;
    color: $uni-color-primary;
}

.sale-conflict-snapshot {
    padding: 8rpx 24rpx;
    font-size: $zx-font-caption;
    color: $zx-color-error;
}

.sale-body {
    flex: 1;
    padding: 16rpx 24rpx;
}

.sale-store {
    display: flex;
    align-items: center;
    gap: 12rpx;
    padding: 16rpx 24rpx;
    margin-bottom: 12rpx;
    border-radius: $uni-border-radius-base;
    background: $uni-bg-color;
}

.sale-store-label {
    font-size: $zx-font-caption;
    color: $uni-gray-500;
}

.sale-store-name {
    font-size: $zx-font-body;
    color: $uni-text-color;
    font-weight: 600;
}

.sale-result {
    margin-top: 16rpx;
    padding: 16rpx 24rpx;
    border-radius: $uni-border-radius-base;
    background: $uni-color-primary-soft;
}

.sale-result-title {
    display: block;
    font-size: $zx-font-body;
    color: $uni-color-primary;
    margin-bottom: 12rpx;
}

.sale-result-actions {
    display: flex;
    gap: 16rpx;
}

.sale-result-btn {
    padding: 8rpx 20rpx;
    border-radius: $uni-border-radius-base;
    border: 1rpx solid $uni-color-primary;
    font-size: $zx-font-caption;
    color: $uni-color-primary;
}

.sale-bar {
    display: flex;
    gap: 16rpx;
    padding: 16rpx 24rpx;
    background: $uni-bg-color;
    border-top: 1rpx solid $uni-border-color;
}

.sale-bar-btn {
    flex: 1;
    min-height: 76rpx;
    display: flex;
    align-items: center;
    justify-content: center;
    border-radius: $uni-border-radius-base;
    font-size: $zx-font-body;
}

.sale-bar-btn--ghost {
    border: 1rpx solid $uni-border-color;
    background: $uni-bg-color;
    color: $uni-text-color;
}

.sale-bar-btn--primary {
    background: $uni-color-primary;
    color: $uni-text-color-inverse;
}

.sale-bar-btn--dis {
    opacity: 0.5;
}

.sale-mask {
    position: fixed;
    inset: 0;
    z-index: 30;
    display: flex;
    align-items: flex-end;
    background: rgba(0, 0, 0, 0.45);
}

.sale-popup {
    width: 100%;
    max-height: 78vh;
    overflow-y: auto;
    padding: 24rpx;
    border-radius: $uni-border-radius-base $uni-border-radius-base 0 0;
    background: $uni-bg-color;
    box-sizing: border-box;
}

.sale-popup-head {
    display: flex;
    align-items: center;
    justify-content: space-between;
    margin-bottom: 16rpx;
}

.sale-popup-title {
    font-size: $zx-font-subtitle;
    font-weight: 700;
    color: $uni-text-color;
}

.sale-popup-close {
    font-size: $zx-font-title;
    color: $uni-gray-500;
}

.sale-search {
    width: 100%;
    min-height: 68rpx;
    padding: 12rpx 20rpx;
    box-sizing: border-box;
    border: 1rpx solid $uni-border-color;
    border-radius: $uni-border-radius-base;
    background: $uni-bg-color;
    font-size: $zx-font-body;
    color: $uni-text-color;
    margin-bottom: 12rpx;
}

.sale-option {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12rpx;
    padding: 16rpx 0;
    border-bottom: 1rpx solid $uni-gray-50;
}

.sale-option-main {
    display: flex;
    flex-direction: column;
    gap: 4rpx;
    min-width: 0;
}

.sale-option-name {
    font-size: $zx-font-body;
    color: $uni-text-color;
}

.sale-option-spec {
    font-size: $zx-font-caption;
    color: $uni-gray-500;
}

.sale-option-meta {
    font-size: $zx-font-caption;
    color: $uni-color-primary;
    white-space: nowrap;
}

.sale-empty {
    padding: 32rpx 0;
    text-align: center;
    font-size: $zx-font-caption;
    color: $uni-gray-400;
}
</style>
