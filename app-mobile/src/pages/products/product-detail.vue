<template>
    <view class="pd-page">
        <!-- 页头（原稿 pg-hd：返回 + 商品信息 + 三态徽标） -->
        <view class="pg-hd">
            <back-button @click="goBack" />
            <text class="hd-title">商品信息</text>
            <view class="hd-status" :class="dirty ? 'hd-status--draft' : editable ? 'hd-status--editing' : 'hd-status--saved'">
                <text class="hd-status-text">{{ editable ? (dirty ? '未保存' : '编辑中') : '已保存' }}</text>
            </view>
        </view>

        <!-- 真实同步状态：增量同步 / outbox 待同步 / 失败 / 冲突 -->
        <view class="sync-banner" v-if="syncMessage">
            <ZxFormStateBanner
                :state="syncState"
                :offline="syncOffline"
                :pending-count="pendingSyncCount"
                :conflict="syncConflict"
                :message="syncMessage"
                @retry="retrySync"
            />
        </view>

        <!-- 加载骨架（原稿 skl） -->
        <view v-if="loading" class="pd-skeleton">
            <view class="skl skl-thumb"></view>
            <view class="skl skl-line" style="width: 56%;"></view>
            <view class="skl skl-line" style="width: 86%;"></view>
            <view class="skl skl-line" style="width: 72%;"></view>
            <view class="skl skl-block"></view>
            <view class="skl skl-block"></view>
        </view>

        <!-- 主渲染路径：product.archive 模板 + ZXForm 原生渲染组件 -->
        <ZxProductArchiveDetail
            v-else-if="archiveModel"
            :model="archiveModel"
            :editable="editable"
            :image-upload-gate="gateGoodsCreate"
            :upload-image="uploadProductImage"
            @change="onModelChanged"
            @need-edit="onNeedEdit"
        />

        <!-- 底栏（原稿 pp-bar：N 项改动未保存 + 取消/修改或保存） -->
        <view class="pp-bar">
            <view class="pp-bar-inner">
                <view class="pp-sum">
                    <view class="pp-sum-l"><template v-if="dirty">有 <text class="pp-sum-n">{{ dirtyCount }}</text> 项改动未保存</template><template v-else>内容未变更</template></view>
                    <view class="pp-sum-amt" :class="{ 'pp-sum-amt--zero': stock <= 0 }">{{ stockAmountText }}</view>
                </view>
                <view class="pp-acts">
                    <view class="pp-btn pp-btn--ghost" v-if="editable" @tap="cancelEdit">取消</view>
                    <!--
            S3-230 入口权限门：「保存」一次会打商品主数据 / 价格 / 单位 / 标签四族端点
            （`PUT /admin/products/:id`、`PUT /products/:skuId/price`、单位增删改、`marketing-tags`），
            故门 = 四码全持（注册表 goods-detail-edit）。
          -->
                    <view
                        class="pp-btn"
                        v-if="canEntry('goods-detail-edit')"
                        :class="{ 'pp-btn--dis': editable && !dirty }"
                        @tap="onMainAction"
                    >{{ editable ? '保存' : '修改' }}</view>
                </view>
            </view>
        </view>

        <view class="safe-bottom"></view>
    </view>
</template>

<script setup lang="ts">
import { computed, ref, shallowRef } from 'vue'
import { onLoad } from '@dcloudio/uni-app'
// S3-230 入口权限门：底栏「修改/保存」按码显隐（注册表 goods-detail-edit）
import { usePermissionGate } from '@/composables/usePermissionGate'
import BackButton from '@/components/back-button.vue'
import { useUserStore } from '@/stores/user'
import { FormModel } from '@/zxform/core/model'
import { PRODUCT_ARCHIVE_DEFINITION } from '@/zxform/templates/product-archive'
import ZxFormStateBanner from '@/zxform/renderer/ZxFormStateBanner.vue'
import ZxProductArchiveDetail from './components/ZxProductArchiveDetail.vue'
import { openOfflineDatabase, closeOfflineDatabase } from '@/offline/db/database'
import {
  cacheProductArchiveValues,
  getProductArchiveRecord,
  listProductArchiveRecords,
  productLocalId,
  saveProductArchiveLocalEdit,
  type ProductArchiveRecord,
} from '@/offline/repositories/product-archive'
import {
  buildProductArchiveUpdatePayload,
  enqueueProductArchiveUpdate,
  flushProductOutbox,
  getProductOutboxStatus,
  submitProductArchiveUpdate,
  syncProductsFromServer,
  type ProductSubmitDeps,
  type ProductUpdateSubmitter,
} from '@/offline/sync'
import {
  addSkuUnit,
  createProduct,
  deleteSkuUnit,
  getProductDetail,
  setMarketingTags,
  updateProduct,
  updateSku,
  updateSkuBarcode,
  updateSkuPrice,
  updateSkuUnit,
  uploadImage,
  type ProductDetail,
} from '@/api/modules/products'
import { businessSettingsState, formatPriceNumber, loadBusinessSettings } from '@/utils/business-settings'
import {
  archiveValuesFromDetail,
  cleanArchiveValues,
  createEmptyArchiveValues,
  diffArchiveValues,
} from './product-archive-mapping'

const { canEntry, buttonGate } = usePermissionGate()
// MOBILE-32F2：逐按钮/逐分支门控，码一律取后端路由实证（backend/src/routes/admin-product.routes.ts）
//   POST /products               → goods:create  (:54 PERM_GOODS_CREATE)
//   POST /products/upload-image  → goods:create  (:45)
//   PUT  /products/:id           → goods:edit    (:60)
//   PUT  /products/:skuId/price  → goods:price   (:63)
//   PUT  /products/skus/:skuId   → goods:edit    (:69)
//   POST /products/skus/:skuId/units           → goods:create (:70)
//   PUT  /products/skus/:skuId/units/:unitId   → goods:edit   (:71)
//   DELETE /products/skus/:skuId/units/:unitId → goods:delete (:72)
//   PUT  /products/:spuId/marketing-tags       → goods:edit   (:74)
const gateGoodsCreate = buttonGate(['goods:create'])
const gateGoodsEdit = buttonGate(['goods:edit'])
const gateGoodsPrice = buttonGate(['goods:price'])
const gateGoodsDelete = buttonGate(['goods:delete'])
/** 分支级预检：无权限/权限未取到 ⇒ toast + false（调用方据此中断，写请求为 0） */
function gateOrHint(g: { value: { enabled: boolean; hint: string } }): boolean {
  if (g.value.enabled) return true
  uni.showToast({ title: g.value.hint, icon: 'none' })
  return false
}

/**
 * 页面真实写调用注入：商品离线编辑 outbox 提交器经这些调用落真实接口；
 * 既保留按钮权限门审计可见，也避免把写调用藏到页面之外绕过 guard-button-gates。
 */
const productSubmitDeps: ProductSubmitDeps = {
  getProductDetail: (...args: Parameters<typeof getProductDetail>) => getProductDetail(...args),
  updateProduct: (...args: Parameters<typeof updateProduct>) => updateProduct(...args),
  updateSkuPrice: (...args: Parameters<typeof updateSkuPrice>) => updateSkuPrice(...args),
  updateSku: (...args: Parameters<typeof updateSku>) => updateSku(...args),
  updateSkuBarcode: (...args: Parameters<typeof updateSkuBarcode>) => updateSkuBarcode(...args),
  addSkuUnit: (...args: Parameters<typeof addSkuUnit>) => addSkuUnit(...args),
  updateSkuUnit: (...args: Parameters<typeof updateSkuUnit>) => updateSkuUnit(...args),
  deleteSkuUnit: (...args: Parameters<typeof deleteSkuUnit>) => deleteSkuUnit(...args),
  setMarketingTags: (...args: Parameters<typeof setMarketingTags>) => setMarketingTags(...args),
}
const productSubmitter: ProductUpdateSubmitter = (payload) => submitProductArchiveUpdate(payload, productSubmitDeps)
async function uploadProductImage(filePath: string): Promise<string> {
  return uploadImage(filePath)
}

const businessSettings = businessSettingsState
function fmtPrice(value: number | string | null | undefined): string {
  return formatPriceNumber(value as any, businessSettings)
}

const spuId = ref(0)
const editable = ref(false)
const loading = ref(false)
const formTick = ref(0)
const original = ref<ProductDetail | null>(null)
const archiveModel = shallowRef<FormModel | null>(null)
const archiveLocalId = ref('')
const archiveBaseUpdatedAt = ref('')
const archiveOffline = ref(false)
const archiveInitialValues = ref<Record<string, unknown>>({})

// ── 真实同步状态 ──
const syncState = ref('')
const syncMessage = ref('')
const syncOffline = ref(false)
const syncConflict = ref(false)
const pendingSyncCount = ref(0)

function archiveTenantId(): string {
  const userStore = useUserStore()
  const u = userStore.user as unknown as { tenantId?: string } | null
  return String(u?.tenantId || 'default')
}

function cloneValues(values: Record<string, unknown>): Record<string, unknown> {
  return JSON.parse(JSON.stringify(values ?? {}))
}

const dirty = computed(() => {
  formTick.value
  return Boolean(editable.value && archiveModel.value && archiveModel.value.isDirty())
})

function changedKeys(): string[] {
  formTick.value
  const model = archiveModel.value
  if (!model) return []
  const base = archiveInitialValues.value || {}
  const cur = cleanArchiveValues(model.values)
  const keys = new Set([...Object.keys(base), ...Object.keys(cur)])
  const changed: string[] = []
  for (const key of keys) {
    if (key === '_sync') continue
    if (JSON.stringify(base[key] ?? null) !== JSON.stringify(cur[key] ?? null)) changed.push(key)
  }
  return changed
}
const dirtyCount = computed(() => changedKeys().length)

const stock = computed(() => {
  formTick.value
  return Number(archiveModel.value?.getValue('availableQty') ?? 0)
})
const stockAmountText = computed(() => {
  formTick.value
  const cost = Number(archiveModel.value?.getValue('costPrice') ?? 0)
  if (!(cost > 0)) return '¥—'
  return '¥' + fmtPrice(stock.value * cost)
})

function setArchiveModelFromValues(values: Record<string, unknown>, offline: boolean, serverUpdatedAt?: string): void {
  const clean = cleanArchiveValues(values)
  const skuId = Number(clean.skuId || 0)
  archiveLocalId.value = skuId > 0 ? productLocalId(skuId) : `product-new-${Date.now()}`
  archiveBaseUpdatedAt.value = String(serverUpdatedAt ?? (values._sync as any)?.serverUpdatedAt ?? clean.updatedAt ?? '')
  archiveModel.value = new FormModel({
    definition: PRODUCT_ARCHIVE_DEFINITION,
    tenantId: archiveTenantId(),
    localId: archiveLocalId.value,
    values: clean,
  })
  archiveInitialValues.value = cloneValues(clean)
  archiveOffline.value = offline
  formTick.value += 1
}

async function cacheArchivesOffline(values: Record<string, unknown>): Promise<void> {
  let db: any = null
  try {
    db = await openOfflineDatabase()
    if (!db || db.previewOnly) return
    await cacheProductArchiveValues(db, archiveTenantId(), values)
  } catch {
    // 本地记录缓存失败由页面状态与后续同步重试暴露，不影响在线详情
  } finally {
    await closeOfflineDatabase(db)
  }
}

async function loadLocalArchiveBySpu(spuIdValue: number): Promise<ProductArchiveRecord | null> {
  let db: any = null
  try {
    db = await openOfflineDatabase()
    if (!db || db.previewOnly) return null
    const records = await listProductArchiveRecords(db, archiveTenantId(), { limit: 10000 })
    return records.find((record) => Number(record.values.spuId || 0) === Number(spuIdValue)) || null
  } catch {
    return null
  } finally {
    await closeOfflineDatabase(db)
  }
}

function onModelChanged(): void {
  formTick.value += 1
}
function onNeedEdit(): void {
  // 组件内固定文案提示，这里只保持事件链（便于后续扩展）
}

async function applyRecordToModel(record: ProductArchiveRecord): Promise<void> {
  setArchiveModelFromValues(
    record.values as Record<string, unknown>,
    false,
    (record.values as any)?._sync?.serverUpdatedAt,
  )
  archiveOffline.value = false
}

function applyDetail(d: ProductDetail): void {
  const archiveValues = archiveValuesFromDetail(d)
  spuId.value = d.id
  setArchiveModelFromValues(archiveValues, false, d.updatedAt)
  void cacheArchivesOffline(archiveValues)
  editable.value = false
}

async function loadDetail(id: number, silent = false) {
  if (loading.value) return
  loading.value = true
  try {
    await loadBusinessSettings()
    const d = await getProductDetail(id)
    original.value = d
    applyDetail(d)
  } catch (err: any) {
    console.error('加载商品详情失败:', err)
    const offline = await loadLocalArchiveBySpu(id)
    if (offline) {
      await applyRecordToModel(offline)
      archiveOffline.value = true
      editable.value = false
      syncState.value = 'failed'
      syncMessage.value = `离线读取本地商品档案（SQLite）：${err?.message || '网络不可用'}`
      return
    }
    if (!silent) uni.showToast({ title: err?.message || '加载失败', icon: 'none' })
  } finally {
    loading.value = false
  }
}

/** 详情进入/刷新：真实调用 A2 增量同步并落 SQLite，同时消费本地 outbox */
async function syncDetailData(): Promise<void> {
  let db: any = null
  try {
    db = await openOfflineDatabase()
    if (!db || db.previewOnly) {
      syncOffline.value = false
      syncState.value = 'preview'
      syncMessage.value = 'H5 预览：不提供 SQLite 离线持久化，保存走真实在线接口'
      return
    }
    const tenantId = archiveTenantId()
    syncState.value = 'syncing'
    syncMessage.value = '正在同步商品增量（A2 契约）...'
    syncOffline.value = false
    try {
      const result = await syncProductsFromServer(db, tenantId)
      await flushProductOutbox(db, tenantId, { submit: productSubmitter })
      const status = await getProductOutboxStatus(db, tenantId)
      pendingSyncCount.value = status.pending + status.sending
      syncConflict.value = status.conflict > 0
      if (status.conflict > 0) {
        syncState.value = 'conflict'
        syncMessage.value = `有 ${status.conflict} 条本地编辑与服务端冲突，请人工处理后重试`
      } else if (status.failed > 0) {
        syncState.value = 'failed'
        const firstError = status.items.find((item) => item.status === 'failed')?.lastError || '未知错误'
        syncMessage.value = `有 ${status.failed} 条本地编辑同步失败：${firstError}`
      } else if (pendingSyncCount.value > 0) {
        syncState.value = 'draft'
        syncMessage.value = `增量已应用（${result.applied} 条），还有 ${pendingSyncCount.value} 条本地编辑待同步`
      } else {
        syncState.value = 'synced'
        syncMessage.value = `商品增量已同步：应用 ${result.applied} 条 / 删除 ${result.deleted} 条`
      }
    } catch (syncErr) {
      syncState.value = 'failed'
      syncMessage.value = `商品增量同步失败：${(syncErr as Error)?.message || '未知错误'}`
    }
  } catch (err) {
    syncState.value = 'failed'
    syncMessage.value = `离线数据库不可用：${(err as Error)?.message || '未知错误'}`
  } finally {
    await closeOfflineDatabase(db)
  }
}

function retrySync(): void {
  void syncDetailData()
  if (spuId.value > 0 && !original.value) void loadDetail(spuId.value, true)
}

async function createNewProduct(values: Record<string, unknown>): Promise<void> {
  const units = Array.isArray(values.units) ? (values.units as Array<Record<string, any>>) : []
  const baseUnit = String(values.baseUnit || units.find((u) => u.isBase)?.name || values.mainUnit || '')
  const created: any = await createProduct({
    name: String(values.spuName || '').trim(),
    categoryId: Number(values.categoryId) || 0,
    brand: String(values.brandName || '').trim() || undefined,
    unit: String(values.mainUnit || baseUnit).trim() || undefined,
    specs: String(values.specs || '').trim() || undefined,
    mainImage: String(values.mainImage || '') || undefined,
    saleChannels: Array.isArray(values.saleChannels) && values.saleChannels.length ? values.saleChannels : ['STORE'],
    alcoholContent: values.alcoholContent ? Number(values.alcoholContent) : undefined,
    origin: String(values.origin || '').trim() || undefined,
    isNew: Boolean(values.isNew),
    isRecommend: Boolean(values.isRecommend),
    skus: [{
      skuName: String(values.skuName || values.spuName || '').trim(),
      barcode: String(values.barcode || '').trim() || undefined,
      baseUnit: baseUnit.trim() || undefined,
      boxRatio: 1,
      traceEnabled: Boolean(values.traceEnabled),
      warningThreshold: Number(values.warningThreshold) || 0,
      costPrice: Number(values.costPrice) || 0,
      retailPrice: Number(values.retailPrice) || 0,
      wholesalePrice: values.wholesalePrice === null || values.wholesalePrice === '' ? null : Number(values.wholesalePrice),
      miniappPrice: values.miniappPrice === null || values.miniappPrice === '' ? null : Number(values.miniappPrice),
      storePrice: values.storePrice === null || values.storePrice === '' ? null : Number(values.storePrice),
    }],
  })
  const newId = Number(created?.id ?? created?.spuId ?? 0)
  if (newId > 0) {
    spuId.value = newId
    editable.value = false
    uni.showToast({ title: '已创建', icon: 'success' })
    await loadDetail(newId, true)
  } else {
    editable.value = false
    uni.showToast({ title: '已提交，请返回列表刷新查看', icon: 'none' })
    setTimeout(() => uni.navigateBack(), 800)
  }
}

async function save() {
  if (!gateOrHint(spuId.value ? gateGoodsEdit : gateGoodsCreate)) return
  const model = archiveModel.value
  if (!model) return
  const validation = model.validate()
  if (!validation.valid) {
    const first = Object.values(validation.errors)[0]?.[0] || '商品档案校验未通过'
    uni.showToast({ title: first, icon: 'none' })
    return
  }
  const values = cleanArchiveValues(model.values)
  if (!spuId.value) {
    if (!Number(values.categoryId)) { uni.showToast({ title: '请选择商品分类', icon: 'none' }); return }
    uni.showLoading({ title: '保存中...' })
    try {
      await createNewProduct(values)
      uni.hideLoading()
    } catch (err: any) {
      uni.hideLoading()
      uni.showToast({ title: err?.message || '保存失败', icon: 'none' })
    }
    return
  }
  const diff = diffArchiveValues(archiveInitialValues.value, model.values)
  if (!diff.any) {
    editable.value = false
    uni.showToast({ title: '内容未变更', icon: 'none' })
    return
  }
  // 逐动作权限门：主数据/单位/标签 goods:edit；基础五档价 goods:price；新增单位 goods:create；删除单位 goods:delete
  if (diff.basePriceChanged && !gateOrHint(gateGoodsPrice)) return
  if (diff.dataChanged && !gateOrHint(gateGoodsEdit)) return
  if (diff.addedUnits && !gateOrHint(gateGoodsCreate)) return
  if (diff.removedUnits && !gateOrHint(gateGoodsDelete)) return

  uni.showLoading({ title: '保存中...' })
  let db: any = null
  try {
    db = await openOfflineDatabase()
    const tenantId = archiveTenantId()
    if (!db || db.previewOnly) {
      // H5 预览无 SQLite：直接提交真实商品接口（不算离线保存）
      const outcome = await productSubmitter(buildProductArchiveUpdatePayload({
        localId: archiveLocalId.value,
        tenantId,
        formKey: PRODUCT_ARCHIVE_DEFINITION.formKey,
        templateVersion: PRODUCT_ARCHIVE_DEFINITION.version,
        values,
        status: 'draft',
      } as ProductArchiveRecord))
      uni.hideLoading()
      if (outcome.ok) {
        syncState.value = 'synced'
        syncOffline.value = false
        syncMessage.value = '已保存并同步（在线接口，H5 预览无离线库）'
        await loadDetail(spuId.value, true)
      } else {
        syncState.value = outcome.kind === 'conflict' ? 'conflict' : 'failed'
        syncMessage.value = outcome.message || '保存失败'
        uni.showToast({ title: outcome.message || '保存失败', icon: 'none' })
      }
      return
    }
    const saveResult = await saveProductArchiveLocalEdit(db, tenantId, archiveLocalId.value, {
      values,
      expectedServerUpdatedAt: archiveBaseUpdatedAt.value,
    })
    if (!saveResult.ok || !saveResult.record) {
      uni.hideLoading()
      if (saveResult.code === 'PRODUCT_CHANGED') {
        syncState.value = 'conflict'
        syncConflict.value = true
        syncMessage.value = saveResult.message || '本地编辑与服务端更新冲突，请先同步'
      } else {
        syncState.value = 'failed'
        syncMessage.value = saveResult.message || '本地保存失败'
      }
      uni.showToast({ title: saveResult.message || '保存失败', icon: 'none' })
      return
    }
    const enq = await enqueueProductArchiveUpdate(db, tenantId, saveResult.record)
    await flushProductOutbox(db, tenantId, { submit: productSubmitter })
    const record = (await getProductArchiveRecord(db, tenantId, archiveLocalId.value)) || saveResult.record
    const outbox = await getProductOutboxStatus(db, tenantId)
    const row = outbox.items.find((item) => item.idempotencyKey === enq.idempotencyKey) || outbox.items.find((item) => item.entityId === archiveLocalId.value)
    pendingSyncCount.value = outbox.pending + outbox.sending
    syncConflict.value = outbox.conflict > 0
    if (row?.status === 'done') {
      syncState.value = 'synced'
      syncOffline.value = false
      syncMessage.value = '已保存并经服务端确认同步'
      uni.hideLoading()
      uni.showToast({ title: '已保存', icon: 'success' })
      await loadDetail(spuId.value, true)
      return
    }
    await applyRecordToModel(record)
    editable.value = false
    if (row?.status === 'conflict') {
      syncState.value = 'conflict'
      syncMessage.value = row.lastError || '保存与服务端更新冲突，请先同步后重试'
    } else if (row?.status === 'failed' || outbox.failed > 0) {
      syncState.value = 'failed'
      syncMessage.value = `已保存到本地，同步失败：${row?.lastError || outbox.items.find((i) => i.status === 'failed')?.lastError || '未知错误'}`
    } else {
      syncState.value = 'draft'
      syncMessage.value = `已保存到本地 SQLite，待同步${pendingSyncCount.value ? `（${pendingSyncCount.value} 条）` : ''}`
    }
    uni.hideLoading()
    uni.showToast({ title: '已保存到本地（待同步）', icon: 'none' })
  } catch (err: any) {
    uni.hideLoading()
    syncState.value = 'failed'
    syncMessage.value = err?.message || '保存失败'
    uni.showToast({ title: err?.message || '保存失败', icon: 'none' })
  } finally {
    await closeOfflineDatabase(db)
  }
}

async function onMainAction() {
  // MOBILE-32F2：底栏主按钮按「新建 / 修改」分流到各自真实码（不用一个门覆盖两种动作）
  if (!gateOrHint(spuId.value ? gateGoodsEdit : gateGoodsCreate)) return
  if (!editable.value) {
    editable.value = true
    uni.showToast({ title: '已进入编辑模式', icon: 'none' })
    return
  }
  if (!dirty.value) {
    editable.value = false
    uni.showToast({ title: '内容未变更', icon: 'none' })
    return
  }
  await save()
}

function cancelEdit() {
  if (!editable.value) return
  if (original.value) applyDetail(original.value)
  editable.value = false
  uni.showToast({ title: '已还原改动', icon: 'none' })
}

function goBack() {
  if (dirty.value) {
    uni.showToast({ title: '已放弃改动', icon: 'none' })
  }
  uni.navigateBack()
}

onLoad((options: any) => {
  void loadBusinessSettings()
  void syncDetailData()
  const raw = options?.id
  const id = raw ? Number(raw) : 0
  // R96-06 诊断：明确带了 id 却解析不出有效数字时，不静默进入空白新增态
  if (raw && !(id > 0)) {
    uni.showToast({ title: '商品信息无效，请返回重试', icon: 'none', duration: 3000 })
    setTimeout(() => uni.navigateBack(), 1500)
    return
  }
  if (id > 0) {
    loadDetail(id)
  } else {
    // 新增商品（商品列表标题栏 + 号）：无 id → 空白详情页，直接进入可编辑态
    setArchiveModelFromValues(createEmptyArchiveValues(), false, '')
    spuId.value = 0
    editable.value = true
  }
})
</script>

<style lang="scss" scoped>
.pd-page {
  min-height: 100vh;
  background: transparent;
  display: flex;
  flex-direction: column;
}

/* 页头（原稿 pg-hd：88rpx 行高，已保存/草稿徽标） */
.pg-hd {
  display: flex;
  align-items: center;
  gap: 24rpx;
  height: calc(88rpx + var(--safe-top));
  padding: var(--safe-top) 32rpx 0;
  background: $uni-bg-color;
  box-shadow: 0 2rpx 8rpx $zx-black-40;
  position: sticky;
  top: 0;
  z-index: 5;
  flex-shrink: 0;
}

.hd-title {
  flex: 1;
  font-size: $zx-font-title;
  font-weight: 700;
  color: $uni-text-color;
}

.hd-status {
  display: flex;
  align-items: center;
  gap: 8rpx;
  padding: 6rpx 18rpx;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-caption;
}

.hd-status-text {
  font-size: $zx-font-caption;
  color: inherit;
}

.hd-status--saved {
  background: $uni-color-primary-soft;
  color: $uni-color-primary;
}

.hd-status--draft {
  background: $ai-danger-bg;
  color: $ai-danger;
}

.hd-status--editing {
  background: $uni-bg-color-grey;
  color: $uni-text-color-grey;
}

.sync-banner {
  padding: 12rpx 24rpx 0;
}

/* 加载骨架（原稿 skl 灰块） */
.pd-skeleton {
  flex: 1;
  padding: 24rpx;
  display: flex;
  flex-direction: column;
  gap: 24rpx;
}

.skl {
  background: $uni-bg-color-grey;
  border-radius: $uni-border-radius-base;
  animation: zxShimmerBg var(--zx-skeleton-shimmer-duration, 1200ms) linear infinite;
}

.skl-thumb {
  width: 160rpx;
  height: 160rpx;
}

.skl-line {
  height: 32rpx;
}

.skl-block {
  height: 200rpx;
  animation: zxFadeUp var(--zx-skeleton-fade-duration, 180ms) var(--zx-ease-out) both;
}

/* 底栏（原稿 pp-bar：N 项改动未保存 + 取消/修改或保存） */
.pp-bar {
  flex-shrink: 0;
  background: $uni-bg-color;
  border-top: 1rpx solid $uni-gray-100;
  box-shadow: 0 -2rpx 12rpx $zx-black-30;
}

.pp-bar-inner {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
  padding: 16rpx 24rpx;
}

.pp-sum {
  display: flex;
  flex-direction: column;
  gap: 4rpx;
  min-width: 0;
}

.pp-sum-l {
  font-size: $zx-font-caption;
  color: $uni-text-color-grey;
}

.pp-sum-n {
  color: $uni-color-primary;
  font-weight: 700;
}

.pp-sum-amt {
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-color-primary;
}

.pp-sum-amt--zero {
  color: $uni-gray-400;
}

.pp-acts {
  display: flex;
  align-items: center;
  gap: 16rpx;
}

.pp-btn {
  min-width: 160rpx;
  height: 72rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: $uni-border-radius-base;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-size: $zx-font-body;
  font-weight: 600;
}

.pp-btn--ghost {
  background: $uni-bg-color;
  color: $uni-text-color;
  border: 1rpx solid $uni-border-color;
}

.pp-btn--dis {
  opacity: 0.5;
}

.safe-bottom {
  height: var(--safe-bottom, 0);
}
</style>
