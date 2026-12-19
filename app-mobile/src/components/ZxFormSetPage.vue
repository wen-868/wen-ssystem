<template>
    <view class="zx-formset zxf-fields" data-zxform-component="ZxFormSetPage" :data-zxform-template="templateTag" :data-zxform-form="formKey">
        <view class="fs-hd">
            <back-button @click="goBack" />
            <text class="fs-hd-title">{{ pageTitle }}</text>
            <view class="fs-local-btn" v-if="hasLocalDocs" @tap="openLocalDocs"><text>本地单据{{ localDocs.length ? '(' + localDocs.length + ')' : '' }}</text></view>
            <view class="fs-status" :class="statusClass"><text class="fs-status-text">{{ statusText }}</text></view>
        </view>

        <scroll-view class="fs-body" scroll-y>
            <ZxFormStateBanner
                v-if="syncMessage"
                :state="syncState"
                :offline="syncOffline"
                :pending-count="pendingSyncCount"
                :conflict="syncConflict"
                :message="syncMessage"
                @retry="retrySync"
            />
            <view class="fs-conflict-snapshot" v-if="conflictSnapshotText">
                <text>服务端快照：{{ conflictSnapshotText }}</text>
            </view>

            <!-- 主渲染路径：模板字段 → 通用 ZxFormSection → ZxFormField / ZxFormLineItems（无页面私有字段模板） -->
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
            />

            <view class="fs-result" v-if="lastBillNo">
                <text class="fs-result-title">已提交 {{ pageTitle }} {{ lastBillNo }}</text>
            </view>
        </scroll-view>

        <view class="fs-bar">
            <view class="fs-bar-btn fs-bar-btn--ghost" @tap="saveDraft">暂存草稿</view>
            <view
                class="fs-bar-btn fs-bar-btn--primary"
                :class="{ 'fs-bar-btn--dis': submitting || (gate && !gate.enabled) }"
                @tap="submitDoc"
            >{{ submitting ? '提交中...' : '提交' + pageTitle }}</view>
        </view>
        <view class="fs-gate-hint" v-if="gate && gate.showHint && !gate.enabled"><text>{{ gate.hint }}</text></view>

        <!-- 本地单据恢复入口 -->
        <view class="fs-mask" v-if="draftsOpen" @tap="draftsOpen = false">
            <view class="fs-popup" @tap.stop>
                <view class="fs-popup-head">
                    <text class="fs-popup-title">本地单据</text>
                    <text class="fs-popup-close" @tap="draftsOpen = false">×</text>
                </view>
                <view class="fs-empty" v-if="!localDocs.length">暂无本地单据</view>
                <view class="fs-option" v-for="d in localDocs" :key="d.clientId" @tap="resumeDocument(d.clientId)">
                    <view class="fs-option-main">
                        <text class="fs-option-name">{{ d.title || d.clientId }}</text>
                        <text class="fs-option-spec">{{ d.statusText }} {{ d.errorCode }} {{ d.billNo }}</text>
                    </view>
                    <text class="fs-option-meta">恢复</text>
                </view>
            </view>
        </view>

        <!-- 商品选择弹层（仅含明细的表单族） -->
        <view class="fs-mask" v-if="productPicker" @tap="productPicker = false">
            <view class="fs-popup" @tap.stop>
                <view class="fs-popup-head">
                    <text class="fs-popup-title">选择商品</text>
                    <text class="fs-popup-close" @tap="productPicker = false">×</text>
                </view>
                <input class="fs-search" v-model="productKeyword" placeholder="搜索商品名/条码/规格" confirm-type="search" />
                <view class="fs-option" v-for="p in filteredProducts" :key="p.skuId" @tap="pickProduct(p)">
                    <view class="fs-option-main">
                        <text class="fs-option-name">{{ p.spuName || p.skuName || p.skuId }}</text>
                        <text class="fs-option-spec">{{ p.spec }} {{ p.mainUnit ? ('主单位 ' + p.mainUnit) : '' }}</text>
                    </view>
                    <text class="fs-option-meta">¥{{ fmtPrice(p.retailPrice) }} · 库{{ fmtQty(p.availableQty) }}</text>
                </view>
                <view class="fs-empty" v-if="!filteredProducts.length">{{ productsLoading ? '加载商品中...' : '没有匹配的本地商品' }}</view>
            </view>
        </view>

        <!-- 门店 / 供应商 / 客户选择弹层（通用选择器，选项来自真实接口） -->
        <view class="fs-mask" v-if="pickerKind" @tap="closePicker">
            <view class="fs-popup" @tap.stop>
                <view class="fs-popup-head">
                    <text class="fs-popup-title">{{ pickerTitle }}</text>
                    <text class="fs-popup-close" @tap="closePicker">×</text>
                </view>
                <input class="fs-search" v-model="pickerKeyword" :placeholder="'搜索' + pickerTitle + '名称/手机号'" confirm-type="search" />
                <view class="fs-option" v-for="opt in filteredPickerOptions" :key="opt.id" @tap="pickOption(opt)">
                    <view class="fs-option-main">
                        <text class="fs-option-name">{{ opt.name || ('#' + opt.id) }}</text>
                        <text class="fs-option-spec">{{ opt.mobile || opt.type || ('ID ' + opt.id) }}</text>
                    </view>
                    <text class="fs-option-meta">选择</text>
                </view>
                <view class="fs-empty" v-if="!filteredPickerOptions.length">
                    <text>{{ pickerLoading ? '加载中...' : ('未加载到' + pickerTitle) }}</text>
                    <text class="fs-option-meta" @tap="reloadPicker">重新加载</text>
                </view>
            </view>
        </view>
    </view>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref, shallowRef, watch } from 'vue'
import { onLoad, onShow } from '@dcloudio/uni-app'
import BackButton from '@/components/back-button.vue'
import { usePermissionGate } from '@/composables/usePermissionGate'
import { useUserStore } from '@/stores/user'
import { storesApi } from '@/api/modules/stores'
import { supplierApi } from '@/api/modules/suppliers'
import { customersApi } from '@/api/modules/customers'
import { FormModel } from '@/zxform/core/model'
import { buildFormView } from '@/zxform/renderer/view'
import { resolveFormSetDefinition, type FormSetKey } from '@/zxform/templates/form-set'
import ZxFormSection from '@/zxform/renderer/ZxFormSection.vue'
import ZxFormStateBanner from '@/zxform/renderer/ZxFormStateBanner.vue'
import {
    createFormSetBridge,
    buildFormSetPayload,
    formSetValuesFromPayload,
    resolveInitialStore,
    type FormSetPartyOption,
    type FormSetProductOption,
} from '@/zxform/formset-bridge'
import { businessSettingsState, formatPriceNumber, formatQuantityNumber } from '@/utils/business-settings'
import { openOfflineDatabase, closeOfflineDatabase } from '@/offline/db/database'
import { listProductArchiveRecords, fetchProductArchivePreview, findProductArchiveByBarcode } from '@/offline'
import {
    saveFormSetLocalDocument,
    getFormSetLocalDocument,
    listFormSetLocalDocuments,
    newFormSetClientId,
    makeFormSetIdempotencyKey,
    type FormSetDocKey,
} from '@/offline/repositories/form-documents'
import type { LocalDocumentItemInput, LocalDocument } from '@/offline/repositories/local-documents'
import { syncFormOutboxFromServer, enqueueAndFlushForm, retryFormSync, submitFormPreview } from '@/offline/sync/form-runtime'
import { getFormOutboxStatus } from '@/offline/sync/form-outbox'
import { scanCode } from '@/native/scan'
import type { FormLineItem } from '@/zxform/core/types'

const props = defineProps<{
    formKey: FormSetKey
    variant?: string
    title?: string
    gateCodes?: string[] | null
}>()

const { buttonGate } = usePermissionGate()
const gate = props.gateCodes && props.gateCodes.length ? buttonGate(props.gateCodes) : null
const userStore = useUserStore()
const settings = businessSettingsState
const fmtPrice = (v: unknown): string => formatPriceNumber(v as any, settings)
const fmtQty = (v: unknown): string => formatQuantityNumber(v as any, settings)

const definition = computed(() => resolveFormSetDefinition(props.formKey, props.variant))
const templateTag = computed(() => `${definition.value.formKey}@${definition.value.version}`)
const pageTitle = computed(() => props.title || definition.value.title || props.formKey)
const tenantId = computed(() => String((userStore.user as any)?.tenantId || 'default'))
const hasItemsField = computed(() => definition.value.sections.some((s) => s.fields.some((f) => f.type === 'lineItems')))
const hasLocalDocs = computed(() => hasItemsField.value || ['party.master', 'inventory.adjust'].includes(props.formKey))
const needsStore = computed(() => ['purchase.create', 'purchase.inbound', 'sale.return', 'purchase.return', 'inventory.adjust'].includes(props.formKey))
const needsSupplier = computed(() => ['purchase.create', 'purchase.inbound', 'purchase.return', 'finance.payment'].includes(props.formKey))
const needsCustomer = computed(() => ['sale.return', 'finance.receipt'].includes(props.formKey))

const editable = ref(true)
const tick = ref(0)
const submitting = ref(false)
const clientId = ref(newFormSetClientId(props.formKey))

function makeModel(id: string, values: Record<string, unknown> = {}): FormModel {
    const m = new FormModel({
        definition: definition.value,
        tenantId: tenantId.value,
        localId: id,
        values: { clientId: id, idempotencyKey: '', ...values },
    })
    const hasCountField = definition.value.sections.some((s) => s.fields.some((f) => f.key === 'itemCount' && f.type === 'derived'))
    if (hasCountField) {
        const rows = Array.isArray(values.items) ? values.items.length : 0
        m.setValue('itemCount', rows)
    }
    return m
}
const model = shallowRef<FormModel>(makeModel(clientId.value))

watch(
    () => [props.formKey, props.variant],
    () => {
        clientId.value = newFormSetClientId(props.formKey)
        model.value = makeModel(clientId.value)
        tick.value += 1
        storeOptions.value = []
        supplierOptions.value = []
        customerOptions.value = []
        pickerKind.value = ''
        void loadPartyOptions()
    },
)

const view = computed(() => {
    tick.value
    return buildFormView(model.value)
})

const editor = createFormSetBridge({
    model,
    editable: () => editable.value,
    bump: () => { tick.value += 1 },
    onNeedEdit: () => { editable.value = true },
    openProductPicker: () => { productPicker.value = true },
    openScanAdd: () => { void scanAdd() },
    openPicker: (kind) => { openPicker(kind) },
})
const bridge = editor.bridge

function onFieldChange(key: string, value: unknown): void { bridge.set(key, value) }
function onRowAdd(): void { bridge.call('line-add') }
function onRowRemove(_fieldKey: string, rowId: string): void { bridge.call('line-remove', rowId) }
function onRowUpdate(_fieldKey: string, payload: { id: string; patch: Record<string, unknown> }): void { bridge.call('line-update', payload) }

// ── 同步状态 ──
const syncState = ref('')
const syncMessage = ref('')
const syncOffline = ref(false)
const syncConflict = ref(false)
const pendingSyncCount = ref(0)
const lastBillNo = ref('')
const conflictSnapshotText = ref('')
const draftsOpen = ref(false)
const localDocs = ref<Array<{ clientId: string; status: string; statusText: string; title: string; billNo: string; errorCode: string }>>([])
let networkHandler: ((res: { isConnected?: boolean }) => void) | null = null

function docStatusText(status: string): string {
    if (status === 'synced') return '已同步'
    if (status === 'conflict') return '冲突'
    if (status === 'failed') return '失败'
    if (status === 'queued' || status === 'pending') return '待同步'
    return '草稿'
}
function docTitleOf(doc: LocalDocument): string {
    const p = doc.payload || {}
    return String(p.name || p.customerName || p.supplierName || p.title || doc.clientId)
}

// ── 商品选择（仅明细表单族） ──
const products = ref<FormSetProductOption[]>([])
const productsLoading = ref(false)
const productPicker = ref(false)
const productKeyword = ref('')
const filteredProducts = computed(() => {
    const kw = productKeyword.value.trim().toLowerCase()
    if (!kw) return products.value.slice(0, 200)
    return products.value
        .filter((p) => [p.spuName, p.skuName, p.barcode, p.spec].filter(Boolean).join(' ').toLowerCase().includes(kw))
        .slice(0, 200)
})

function archiveValuesToProduct(values: Record<string, any>): FormSetProductOption {
    return {
        skuId: Number(values.skuId),
        spuId: values.spuId,
        skuName: values.skuName,
        spuName: values.spuName,
        spec: values.specs || values.spec || '',
        barcode: values.barcode,
        mainUnit: values.mainUnit,
        baseUnit: values.baseUnit,
        units: Array.isArray(values.units) ? values.units : [],
        retailPrice: values.retailPrice,
        wholesalePrice: values.wholesalePrice,
        costPrice: values.costPrice,
        availableQty: values.availableQty,
    }
}

async function loadLocalProducts(): Promise<void> {
    if (!hasItemsField.value) return
    productsLoading.value = true
    let db: any = null
    try {
        db = await openOfflineDatabase()
        if (db && !db.previewOnly) {
            const records = await listProductArchiveRecords(db, tenantId.value, { limit: 10000 })
            products.value = records.map((r) => archiveValuesToProduct(r.values as Record<string, any>))
        } else {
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

function pickProduct(p: FormSetProductOption): void {
    editor.addProduct(p)
    productPicker.value = false
}

async function scanAdd(): Promise<void> {
    if (!editable.value || submitting.value) return
    let code = ''
    try {
        const res = await scanCode({})
        code = String((res as any)?.code || '')
    } catch {
        uni.showToast({ title: '扫码失败或取消', icon: 'none' })
        return
    }
    const barcode = String(code || '').trim()
    if (!barcode) return
    let product: FormSetProductOption | undefined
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
    if (!product) product = products.value.find((p) => String(p.barcode || '') === barcode)
    if (!product) { uni.showToast({ title: `本地商品库未找到条码 ${barcode}`, icon: 'none' }); return }
    editor.addProduct(product)
}

// ── 门店 / 供应商 / 客户选择（选项来自真实接口；门店不写死 1） ──
const storeOptions = ref<FormSetPartyOption[]>([])
const supplierOptions = ref<FormSetPartyOption[]>([])
const customerOptions = ref<FormSetPartyOption[]>([])
const pickerKind = ref<'' | 'store' | 'supplier' | 'customer'>('')
const pickerKeyword = ref('')
const pickerLoading = ref(false)
const pickerTitle = computed(() => {
    if (pickerKind.value === 'store') return '门店'
    if (pickerKind.value === 'supplier') return '供应商'
    if (pickerKind.value === 'customer') return '客户'
    return ''
})
const pickerSource = computed<FormSetPartyOption[]>(() => {
    if (pickerKind.value === 'store') return storeOptions.value
    if (pickerKind.value === 'supplier') return supplierOptions.value
    if (pickerKind.value === 'customer') return customerOptions.value
    return []
})
const filteredPickerOptions = computed(() => {
    const kw = pickerKeyword.value.trim().toLowerCase()
    const list = pickerSource.value
    if (!kw) return list.slice(0, 200)
    return list
        .filter((o) => [o.name, o.mobile, o.type].filter(Boolean).join(' ').toLowerCase().includes(kw))
        .slice(0, 200)
})

function openPicker(kind: 'store' | 'supplier' | 'customer'): void {
    if (!editable.value || submitting.value) return
    pickerKind.value = kind
    pickerKeyword.value = ''
    const source = kind === 'store' ? storeOptions.value : kind === 'supplier' ? supplierOptions.value : customerOptions.value
    if (source.length === 0) void loadPartyOptions()
}
function closePicker(): void { pickerKind.value = '' }
function reloadPicker(): void { void loadPartyOptions() }

function pickOption(opt: FormSetPartyOption): void {
    if (pickerKind.value === 'store') {
        bridge.set('storeId', opt.id)
        bridge.set('storeName', opt.name)
    } else if (pickerKind.value === 'supplier') {
        bridge.set('supplierId', opt.id)
        bridge.set('supplierName', opt.name)
    } else if (pickerKind.value === 'customer') {
        bridge.set('customerId', opt.id)
        bridge.set('customerName', opt.name)
    }
    pickerKind.value = ''
}

/** 初始化门店归属：当前用户门店优先，其次门店列表首项；双缺失保持 0 由校验阻断（绝不默认 1） */
function initializeStore(): void {
    if (!needsStore.value) return
    const curId = Number(model.value.getValue('storeId') || 0)
    const curName = String(model.value.getValue('storeName') || '')
    if (curId > 0 && curName) return
    const initial = resolveInitialStore((userStore.user as any)?.storeId, storeOptions.value)
    if (initial.storeId > 0) {
        if (curId <= 0) model.value.setValue('storeId', initial.storeId)
        if (!curName) model.value.setValue('storeName', initial.storeName)
    }
    tick.value += 1
}

async function loadPartyOptions(): Promise<void> {
    pickerLoading.value = true
    try {
        if (needsStore.value) {
            try {
                const res: any = await storesApi.list({ page: 1, pageSize: 100 })
                const rows = res?.list || res?.result?.list || res?.records || res?.result?.records || []
                storeOptions.value = rows
                    .map((s: any) => ({ id: Number(s.id), name: String(s.name || '') }))
                    .filter((s: { id: number }) => s.id > 0)
            } catch { storeOptions.value = [] }
            initializeStore()
        }
        if (needsSupplier.value) {
            try {
                const res: any = await supplierApi.getList({ page: 1, pageSize: 100 })
                const rows = res?.records || res?.result?.records || res?.list || []
                supplierOptions.value = rows
                    .map((s: any) => ({ id: Number(s.id), name: String(s.name || ''), mobile: String(s.contactMobile || ''), type: String(s.supplyType || '') }))
                    .filter((s: { id: number }) => s.id > 0)
            } catch { supplierOptions.value = [] }
        }
        if (needsCustomer.value) {
            try {
                const res: any = await customersApi.list({ page: 1, pageSize: 100 })
                const rows = res?.list || res?.result?.records || res?.records || []
                customerOptions.value = rows
                    .map((c: any) => ({ id: Number(c.id), name: String(c.name || ''), mobile: String(c.phone || c.mobile || ''), type: String(c.type || '') }))
                    .filter((c: { id: number }) => c.id > 0)
            } catch { customerOptions.value = [] }
        }
    } finally {
        pickerLoading.value = false
    }
}

function buildItemsForLocal(rows: FormLineItem[]): LocalDocumentItemInput[] {
    return buildFormSetPayload(props.formKey as FormSetDocKey, model.value.values, rows, { partyKind: props.variant || 'customer' }).items
}

function setSyncFromDoc(status?: string, serverNo?: string, errorCode?: string, snapshot?: unknown): void {
    if (!status) return
    syncState.value = status === 'synced' ? 'synced' : status === 'conflict' ? 'conflict' : status === 'failed' ? 'failed' : ''
    if (status === 'synced') {
        lastBillNo.value = serverNo || lastBillNo.value
        conflictSnapshotText.value = ''
        syncMessage.value = serverNo ? `已同步，正式单号 ${serverNo}` : '已同步'
    } else if (status === 'conflict') {
        const snap = snapshot as any
        conflictSnapshotText.value = [errorCode, snap?.errorMsg, snap?.receivableAmount != null ? `服务端应收 ${snap.receivableAmount}` : ''].filter(Boolean).join(' · ') || '冲突'
        syncMessage.value = '提交冲突，可查看服务端快照后重试'
    } else if (status === 'failed') {
        syncMessage.value = errorCode ? `提交失败（${errorCode}），本地已保留可重试` : '提交失败，本地已保留可重试'
    } else if (status === 'pending' || status === 'queued' || status === 'sending') {
        syncMessage.value = '已保存到本地并进入 outbox，联网后自动重试'
    }
}

async function refreshLocalDocs(db: any): Promise<void> {
    if (!db || db.previewOnly) { localDocs.value = []; return }
    const docs = await listFormSetLocalDocuments(db, tenantId.value, props.formKey as FormSetDocKey, { limit: 100 })
    localDocs.value = docs.map((d) => ({
        clientId: d.clientId,
        status: d.status,
        statusText: docStatusText(d.status),
        title: docTitleOf(d),
        billNo: d.billNo || '',
        errorCode: d.errorCode || '',
    }))
}

function openLocalDocs(): void { draftsOpen.value = true }

async function restoreFromDocument(db: any, doc: LocalDocument): Promise<void> {
    const vals = formSetValuesFromPayload(props.formKey as FormSetDocKey, doc.payload || {})
    clientId.value = doc.clientId
    const rows: Partial<FormLineItem>[] = (doc.items || []).map((it, index) => ({
        id: `restore-${index + 1}`,
        skuId: it.skuId,
        skuName: String((it as any).skuName || ''),
        inputUnit: it.inputUnit || '',
        inputQty: Number(it.inputQty ?? 0),
        unitPrice: Number(it.unitPrice ?? 0),
        mainUnit: it.mainUnit,
        units: (it.unitsSnapshot as any[]) || [],
        isGift: Boolean(it.isGift),
        traceCodes: it.traceCodes,
        priceType: it.priceType,
        spec: it.spec,
        barcode: it.barcode,
        remark: it.remark,
        priceManual: true,
    }))
    model.value = makeModel(doc.clientId, { ...vals, clientId: doc.clientId, idempotencyKey: doc.idempotencyKey, items: rows })
    tick.value += 1
    setSyncFromDoc(doc.status, doc.billNo, doc.errorCode, doc.serverSnapshot)
}

async function resumeDocument(id: string): Promise<void> {
    let db: any = null
    try {
        db = await openOfflineDatabase()
        if (!db || db.previewOnly) return
        const doc = await getFormSetLocalDocument(db, tenantId.value, props.formKey as FormSetDocKey, id)
        if (!doc) { uni.showToast({ title: '本地单据不存在', icon: 'none' }); return }
        await restoreFromDocument(db, doc)
        draftsOpen.value = false
        if (typeof navigator === 'undefined' || navigator.onLine !== false) {
            await syncFormOutboxFromServer(db, tenantId.value, props.formKey as FormSetDocKey)
            const fresh = await getFormSetLocalDocument(db, tenantId.value, props.formKey as FormSetDocKey, id)
            if (fresh) setSyncFromDoc(fresh.status, fresh.billNo, fresh.errorCode, fresh.serverSnapshot)
            const status = await getFormOutboxStatus(db, tenantId.value, props.formKey as FormSetDocKey)
            pendingSyncCount.value = status.pending + status.sending
            syncConflict.value = status.conflict > 0
        }
        await refreshLocalDocs(db)
    } catch (err: any) {
        uni.showToast({ title: err?.message || '恢复失败', icon: 'none' })
    } finally {
        await closeOfflineDatabase(db).catch(() => undefined)
    }
}

async function persist(trigger: 'draft' | 'submit'): Promise<void> {
    const rows = model.value.getRows('items')
    const built = buildFormSetPayload(props.formKey as FormSetDocKey, model.value.values, rows, { partyKind: props.variant || 'customer' })
    let db: any = null
    try {
        db = await openOfflineDatabase()
        if (!db || db.previewOnly) {
            if (trigger === 'draft') {
                uni.showToast({ title: 'H5 预览无 SQLite，无法本地暂存（不冒充离线）', icon: 'none' })
                return
            }
            const idem = makeFormSetIdempotencyKey(tenantId.value, props.formKey as FormSetDocKey, clientId.value)
            const outcome = await submitFormPreview(props.formKey as FormSetDocKey, { ...built.payload, idempotencyKey: idem })
            if (outcome.ok) {
                syncState.value = 'synced'
                lastBillNo.value = outcome.serverNo || ''
                syncMessage.value = `已提交成功，正式单号 ${outcome.serverNo || ''}（H5 在线预览，无离线库）`
                uni.showToast({ title: '已提交', icon: 'success' })
            } else {
                syncState.value = outcome.kind === 'conflict' ? 'conflict' : 'failed'
                syncMessage.value = outcome.message || '提交失败'
                uni.showToast({ title: outcome.message || '提交失败', icon: 'none' })
            }
            return
        }
        const saved = await saveFormSetLocalDocument(db, tenantId.value, {
            formKey: props.formKey as FormSetDocKey,
            clientId: clientId.value,
            payload: built.payload,
            items: built.items,
        })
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
            await enqueueAndFlushForm(db, tenantId.value, props.formKey as FormSetDocKey, saved.document)
            // 离线时 flush 会跳过；状态条提示本地待同步
            syncOffline.value = true
            setSyncFromDoc('pending')
            await refreshLocalDocs(db)
            return
        }
        await enqueueAndFlushForm(db, tenantId.value, props.formKey as FormSetDocKey, saved.document)
        const fresh = await getFormSetLocalDocument(db, tenantId.value, props.formKey as FormSetDocKey, saved.clientId)
        if (fresh) setSyncFromDoc(fresh.status, fresh.billNo, fresh.errorCode, fresh.serverSnapshot)
        const status = await getFormOutboxStatus(db, tenantId.value, props.formKey as FormSetDocKey)
        pendingSyncCount.value = status.pending + status.sending
        syncConflict.value = status.conflict > 0
        await refreshLocalDocs(db)
        if (syncState.value === 'synced') uni.showToast({ title: '已提交', icon: 'success' })
        else if (syncState.value === 'conflict') uni.showToast({ title: '提交冲突，可查看服务端快照后重试', icon: 'none' })
        else if (syncState.value === 'failed') uni.showToast({ title: '提交失败，本地已保留可重试', icon: 'none' })
    } catch (err: any) {
        syncState.value = 'failed'
        syncMessage.value = err?.message || '保存/提交失败'
        uni.showToast({ title: syncMessage.value, icon: 'none' })
    } finally {
        await closeOfflineDatabase(db).catch(() => undefined)
    }
}

function saveDraft(): void {
    if (submitting.value) return
    void persist('draft')
}

async function submitDoc(): Promise<void> {
    if (submitting.value) return
    if (gate && !gate.value.enabled) {
        uni.showToast({ title: gate.value.hint, icon: 'none' })
        return
    }
    const validation = model.value.validate()
    if (!validation.valid) {
        tick.value += 1
        const first = Object.values(validation.errors || {}).flat()[0]
        uni.showToast({ title: String(first || '请检查表单填写'), icon: 'none' })
        return
    }
    submitting.value = true
    try {
        await persist('submit')
    } finally {
        submitting.value = false
    }
}

async function retrySync(): Promise<void> {
    let db: any = null
    try {
        db = await openOfflineDatabase()
        if (!db || db.previewOnly) return
        const { reset } = await retryFormSync(db, tenantId.value, props.formKey as FormSetDocKey)
        const status = await getFormOutboxStatus(db, tenantId.value, props.formKey as FormSetDocKey)
        pendingSyncCount.value = status.pending + status.sending
        syncConflict.value = status.conflict > 0
        await refreshLocalDocs(db)
        const fresh = await getFormSetLocalDocument(db, tenantId.value, props.formKey as FormSetDocKey, clientId.value)
        if (fresh) setSyncFromDoc(fresh.status, fresh.billNo, fresh.errorCode, fresh.serverSnapshot)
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
    if (model.value.getRows('items').length > 0 || String(model.value.getValue('name') || '')) return '未保存'
    return '草稿'
})
const statusClass = computed(() => ({
    'fs-status--saved': syncState.value === 'synced',
    'fs-status--warn': syncState.value === 'failed' || syncState.value === 'conflict',
}))

function goBack(): void { uni.navigateBack() }

onLoad(() => { /* 参数已由入口页解析 */ })
onShow(async () => {
    let db: any = null
    try {
        db = await openOfflineDatabase()
        if (!db || db.previewOnly) return
        await syncFormOutboxFromServer(db, tenantId.value, props.formKey as FormSetDocKey)
        const status = await getFormOutboxStatus(db, tenantId.value, props.formKey as FormSetDocKey)
        pendingSyncCount.value = status.pending + status.sending
        syncConflict.value = status.conflict > 0
        await refreshLocalDocs(db)
        const fresh = await getFormSetLocalDocument(db, tenantId.value, props.formKey as FormSetDocKey, clientId.value)
        if (fresh && fresh.status !== 'draft') setSyncFromDoc(fresh.status, fresh.billNo, fresh.errorCode, fresh.serverSnapshot)
    } catch { /* 自动同步失败不阻塞页面 */ } finally {
        await closeOfflineDatabase(db).catch(() => undefined)
    }
})

onMounted(() => {
    void loadLocalProducts()
    void loadPartyOptions()
    if (typeof uni !== 'undefined' && typeof (uni as any).onNetworkStatusChange === 'function') {
        networkHandler = (res: { isConnected?: boolean }) => {
            if (res && res.isConnected === false) return
            void (async () => {
                let db: any = null
                try {
                    db = await openOfflineDatabase()
                    if (!db || db.previewOnly) return
                    await syncFormOutboxFromServer(db, tenantId.value, props.formKey as FormSetDocKey)
                    await refreshLocalDocs(db)
                } catch { /* ignore */ } finally {
                    await closeOfflineDatabase(db).catch(() => undefined)
                }
            })()
        }
        const uniNs = uni as any
        uniNs.onNetworkStatusChange(networkHandler)
    }
})

onBeforeUnmount(() => {
    if (networkHandler && typeof uni !== 'undefined' && typeof (uni as any).offNetworkStatusChange === 'function') {
        const uniNs = uni as any
        uniNs.offNetworkStatusChange(networkHandler)
    }
})
</script>

<style scoped lang="scss">
.zx-formset { display: flex; flex-direction: column; min-height: 100vh; background: $uni-bg-color-grey; }
.fs-hd { display: flex; align-items: center; gap: 12rpx; padding: 20rpx 24rpx; background: $uni-bg-color; border-bottom: 1rpx solid $uni-border-color; }
.fs-hd-title { flex: 1; font-size: $zx-font-title; font-weight: 700; color: $uni-text-color; }
.fs-local-btn, .fs-status { padding: 6rpx 16rpx; border-radius: $uni-border-radius-pill; background: $uni-bg-color-grey; }
.fs-local-btn text, .fs-status-text { font-size: $zx-font-caption; color: $uni-text-color-grey; }
.fs-status--saved { background: $uni-color-primary-soft; }
.fs-status--warn { background: $uni-color-warning-soft; }
.fs-body { flex: 1; padding: 20rpx 24rpx; box-sizing: border-box; }
.fs-conflict-snapshot { padding: 12rpx 16rpx; margin: 12rpx 0; border-radius: $uni-border-radius-base; background: $uni-color-warning-soft; font-size: $zx-font-caption; color: $uni-color-warning; }
.fs-result { padding: 20rpx 24rpx; margin-top: 16rpx; border-radius: $uni-border-radius-base; background: $uni-bg-color; }
.fs-result-title { font-size: $zx-font-body; font-weight: 600; color: $uni-text-color; }
.fs-bar { display: flex; gap: 16rpx; padding: 16rpx 24rpx; background: $uni-bg-color; border-top: 1rpx solid $uni-border-color; }
.fs-bar-btn { flex: 1; min-height: 80rpx; display: flex; align-items: center; justify-content: center; border-radius: $uni-border-radius-pill; font-size: $zx-font-body; }
.fs-bar-btn--ghost { border: 1rpx solid $uni-border-color; color: $uni-text-color; }
.fs-bar-btn--primary { background: $uni-color-primary; color: $uni-text-color-inverse; font-weight: 600; }
.fs-bar-btn--dis { opacity: 0.5; }
.fs-gate-hint { padding: 8rpx 24rpx; font-size: $zx-font-caption; color: $uni-color-warning; background: $uni-bg-color; }
.fs-mask { position: fixed; inset: 0; z-index: 50; background: rgba(0, 0, 0, 0.45); display: flex; align-items: flex-end; }
.fs-popup { width: 100%; max-height: 70vh; padding: 24rpx; background: $uni-bg-color; border-radius: $uni-border-radius-base $uni-border-radius-base 0 0; overflow-y: auto; box-sizing: border-box; }
.fs-popup-head { display: flex; align-items: center; justify-content: space-between; padding-bottom: 12rpx; }
.fs-popup-title { font-size: $zx-font-subtitle; font-weight: 700; }
.fs-popup-close { font-size: $zx-font-title; color: $uni-gray-400; }
.fs-search { min-height: 64rpx; padding: 8rpx 16rpx; margin-bottom: 12rpx; border: 1rpx solid $uni-border-color; border-radius: $uni-border-radius-base; }
.fs-option { display: flex; align-items: center; justify-content: space-between; gap: 12rpx; padding: 16rpx 0; border-bottom: 1rpx solid $uni-gray-50; }
.fs-option-main { display: flex; flex-direction: column; gap: 4rpx; min-width: 0; }
.fs-option-name { font-size: $zx-font-body; color: $uni-text-color; }
.fs-option-spec { font-size: $zx-font-caption; color: $uni-gray-400; }
.fs-option-meta { font-size: $zx-font-caption; color: $uni-color-primary; }
.fs-empty { padding: 24rpx 0; text-align: center; font-size: $zx-font-caption; color: $uni-gray-400; }
</style>
