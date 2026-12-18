<template>
    <view class="products-page" :class="{ 'products-page--select': selectionMode }">
        <!-- 顶部标题栏（子页面复用：选择商品模式带返回） -->
        <page-header :title="selectionMode ? '选择商品' : '商品'" :show-back="selectionMode" @back="onBack">
            <template #right>
                <header-add-button @click="goCreate" />
            </template>
        </page-header>
        <!-- 搜索栏（UI1.2：铃铛并入搜索栏） -->
        <view class="search-bar">
            <view class="search-input-wrap">
                <image class="search-icon" src="/static/icons/sc-search.svg" mode="aspectFit" />
                <input
                    class="search-input"
                    v-model="keyword"
                    type="text"
                    placeholder="搜索商品名/条码/品牌"
                    placeholder-class="search-placeholder"
                    @confirm="onSearch"
                />
                <image class="search-clear" v-if="keyword" src="/static/icons/sc-clear.svg" mode="aspectFit" @tap="clearSearch" />
                <view class="icon-btn" @tap.stop="onScan">
                    <view class="icon-btn-svg"></view>
                </view>
            </view>
        </view>

        <!-- 商品主体：左侧分类 + 右侧列表 -->
        <view class="prod-body">
            <scroll-view class="prod-side" scroll-y :show-scrollbar="false">
                <view
                    class="prod-side-item"
                    :class="{ 'prod-side-item--active': activeCategory === 0 }"
                    @tap="switchCategory(0)"
                >
                    <text class="prod-side-text">全部</text>
                </view>
                <view
                    class="prod-side-block"
                    v-for="cat in categoryTree"
                    :key="cat.id"
                >
                    <view
                        class="prod-side-item"
                        :class="{ 'prod-side-item--active': activeCategory === cat.id }"
                        @tap="switchCategory(cat.id)"
                    >
                        <text class="prod-side-text">{{ cat.name }}</text>
                        <image
                            v-if="cat.children.length > 0"
                            class="cat-arrow"
                            :class="{ 'cat-arrow--open': isCategoryExpanded(cat.id) }"
                            src="/static/icons/ic/chevron-right.svg"
                            mode="aspectFit"
                            @tap.stop="toggleCategory(cat.id)"
                        />
                        <view class="category-offline-dot" v-if="cat.allowOnlineSale === 0"></view>
                    </view>
                    <view class="cat-children" v-if="cat.children.length > 0 && isCategoryExpanded(cat.id)">
                        <view
                            class="prod-side-child"
                            v-for="child in cat.children"
                            :key="child.id"
                            :class="{ 'prod-side-child--active': activeCategory === child.id }"
                            @tap.stop="switchCategory(child.id)"
                        >
                            <text class="prod-side-child-text">{{ child.name }}</text>
                            <view class="category-offline-dot" v-if="child.allowOnlineSale === 0"></view>
                        </view>
                    </view>
                </view>
            </scroll-view>

            <view class="prod-main">
                <!-- 操作行：建议核价 / 批量调价 / 价格异常（保留原入口） -->
                <view class="action-row" v-if="!selectionMode">
                    <view class="action-card" @tap="onAction('suggest')">
                        <text class="action-card-title">建议核价</text>
                    </view>
                    <view class="action-card" @tap="onAction('batch')">
                        <text class="action-card-title">批量调价</text>
                    </view>
                    <view class="action-card action-card--danger" @tap="onAction('anomaly')">
                        <text class="action-card-title action-card-title--danger">价格异常</text>
                    </view>
                </view>

                <!-- 商品列表：分页渲染（弃用 virtual-list——其按 itemSize 强制锁高，卡片实际更高时
             溢出部分被后续 item 透明容器覆盖，导致点击命中错乱"点卡无反应"） -->
                <scroll-view
                    class="product-scroll"
                    :data-archive-template="archiveTemplateVersion"
                    scroll-y
                    :show-scrollbar="false"
                    :refresher-enabled="true"
                    :refresher-triggered="refresherTriggered"
                    @scrolltolower="onLoadMore"
                    @scroll="onListScroll"
                    @refresherrefresh="onPullDownRefresh"
                >
                    <view v-if="virtualPadTop > 0" :style="{ height: virtualPadTop + 'px' }"></view>
                    <view
                        class="product-card"
                        v-for="item in renderedProducts"
                        :key="item.id"
                        :class="{ 'product-card--success': selectionMode && successId === item.id }"
                        @tap="onProductTap(item)"
                    >
                        <view
                            class="select-success-sweep"
                            v-if="selectionMode && successId === item.id"
                            :key="'sweep-' + item.id + '-' + successCount"
                        ></view>
                        <view
                            class="select-success-tip"
                            v-if="selectionMode && successId === item.id"
                            :key="'tip-' + item.id + '-' + successCount"
                        >
                            {{ successTipText }}
                        </view>
                        <view class="product-image-wrap">
                            <image
                                v-if="item.image"
                                class="product-image"
                                :src="item.image"
                                mode="aspectFill"
                                lazy-load
                            />
                            <view v-else class="product-image-placeholder">
                                <text class="placeholder-letter">{{ (item.name || '')[0] }}</text>
                            </view>
                            <view class="offline-tag" v-if="isOfflineProduct(item)">
                                <text class="offline-tag-text">仅线下</text>
                            </view>
                        </view>
                        <view class="product-info">
                            <text class="product-name">{{ item.name }}</text>
                            <text class="product-spec">{{ item.specs || '标准规格' }}</text>
                            <view class="product-meta">
                                <template v-if="selectionMode">
                                    <text class="price-tag" :class="isWholesaleCustomer ? 'price-tag--ws' : 'price-tag--rt'">{{ customerPriceLabel }} ¥{{ fmtPrice(priceForCustomer(item)) }}</text>
                                </template>
                                <template v-else>
                                    <text class="price-tag price-tag--ws">批 ¥{{ fmtPrice(item.wholesalePrice ?? item.price ?? 0) }}</text>
                                    <text class="price-tag price-tag--rt">零 ¥{{ fmtPrice(item.retailPrice ?? item.price ?? 0) }}</text>
                                </template>
                                <text class="product-stock" :class="stockClass(item.stock)">
                                    库 {{ fmtQty(item.stock) }}
                                </text>
                            </view>
                        </view>
                    </view>

                    <view class="load-more" v-if="loadingMore">
                        <text class="load-more-text">加载中...</text>
                    </view>
                    <view v-if="virtualPadBottom > 0" :style="{ height: virtualPadBottom + 'px' }"></view>
                    <view class="select-bottom-space" v-if="selectionMode"></view>
                </scroll-view>

                <view class="state-loading" v-if="loadingVisible && productList.length === 0">
                    <text class="state-loading-text">加载中...</text>
                </view>
                <view class="empty-state" v-else-if="loadError">
                    <text class="empty-text">{{ productErrorText }}</text>
                    <text class="state-retry" @tap="retryProducts">重试</text>
                </view>
                <view class="empty-state" v-else-if="!loading && visibleProducts.length === 0">
                    <image class="empty-icon ic" src="/static/icons/ic/empty.svg" mode="aspectFit" />
                    <text class="empty-text">暂无商品数据</text>
                </view>
            </view>
        </view>

        <view class="select-footer" v-if="selectionMode">
            <view class="select-picked-panel" v-if="pickedPanelVisible && pickedKinds > 0">
                <view class="select-picked-head">
                    <text class="select-picked-title">已选商品</text>
                    <text class="select-picked-close" @tap="pickedPanelVisible = false">×</text>
                </view>
                <scroll-view class="select-picked-list" scroll-y>
                    <view class="select-picked-row" v-for="item in pickedItems" :key="item.product.id">
                        <view class="select-picked-info">
                            <text class="select-picked-name">{{ item.product.name }}</text>
                            <text class="select-picked-price">¥{{ fmtPrice(priceForCustomer(item.product)) }}</text>
                        </view>
                        <view class="select-picked-qty">
                            <text class="select-picked-step" @tap.stop="changePick(item.product, -1)">−</text>
                            <text class="select-picked-num">{{ fmtQty(item.qty) }}</text>
                            <text class="select-picked-step" @tap.stop="changePick(item.product, 1)">+</text>
                        </view>
                    </view>
                </scroll-view>
            </view>
            <view class="select-footer-row">
                <view class="select-summary" @tap="togglePickedPanel">
                    <view class="select-summary-text">
                        <text class="select-summary-main">{{ pickedKinds }} 种 · {{ fmtQty(pickedQty) }} 件</text>
                        <text class="select-summary-sub">共 ¥{{ fmtPrice(pickedAmount) }}</text>
                    </view>
                    <image
                        class="select-summary-caret"
                        :class="{ 'select-summary-caret--open': pickedPanelVisible }"
                        src="/static/icons/ic/chevron-down.svg"
                        mode="aspectFit"
                    />
                </view>
                <view class="select-confirm" :class="{ 'select-confirm--disabled': pickedKinds === 0 }" @tap="confirmSelect">选好了</view>
            </view>
        </view>

        <app-tab-bar v-if="!selectionMode" :current="'products'" />
    </view>
</template>

<script setup lang="ts">
import { scanCode } from '@/native/scan'
import { normalizeBarcode, findProductByBarcode } from '@/utils/barcode-lookup'
import { ref, onMounted, onUnmounted, computed, reactive } from 'vue'
import { useUserStore } from '@/stores/user'
import { openOfflineDatabase, closeOfflineDatabase } from '@/offline/db/database'
import {
    cacheProductArchiveValues,
    listProductArchiveRecords,
    findProductArchiveByBarcode,
} from '@/offline/repositories/product-archive'
import { computeVirtualWindow } from '@/zxform/renderer/virtual-list'
import { PRODUCT_ARCHIVE_DEFINITION } from '@/zxform/templates/product-archive'
import { onShow } from '@dcloudio/uni-app'
import { productsApi, type ProductInfo, type CategoryInfo } from '@/api/modules/products'
import AppTabBar from '@/components/app-tab-bar.vue'
import HeaderAddButton from '@/components/header-add-button/header-add-button.vue'
// S3-230 入口权限门：批量改价入口按码显隐（注册表 goods-batch-price-submit）
import { usePermissionGate } from '@/composables/usePermissionGate'
import {
  businessSettingsState,
  formatPriceNumber,
  formatQuantityNumber,
  loadBusinessSettings,
} from '@/utils/business-settings'

const props = withDefaults(defineProps<{ selectionMode?: boolean; customerType?: string }>(), { selectionMode: false, customerType: 'RETAIL' })
const emit = defineEmits<{
  select: [items: Array<{ product: ProductInfo; qty: number }>]
  back: []
}>()

const { canEntry } = usePermissionGate()

const keyword = ref('')
const activeCategory = ref(0)
const categories = ref<CategoryInfo[]>([])
const expandedCategories = reactive<Record<number, boolean>>({})

interface CategoryNode extends CategoryInfo {
  children: CategoryInfo[]
}

const categoryTree = computed<CategoryNode[]>(() => {
  const nodes = new Map<number, CategoryNode>()
  categories.value.forEach((category) => {
    nodes.set(category.id, { ...category, children: [] })
  })
  const roots: CategoryNode[] = []
  categories.value.forEach((category) => {
    const node = nodes.get(category.id)!
    const parent = category.parentId != null ? nodes.get(Number(category.parentId)) : undefined
    if (parent) parent.children.push(node)
    else roots.push(node)
  })
  return roots
})

function toggleCategory(categoryId: number) {
  expandedCategories[categoryId] = !expandedCategories[categoryId]
}

function isCategoryExpanded(categoryId: number): boolean {
  return !!expandedCategories[categoryId]
}
const productList = ref<ProductInfo[]>([])
// 开单选品只展示已启用且上架销售的商品；商品管理页仍保留全部商品便于维护
const visibleProducts = computed(() => {
  if (!props.selectionMode) return productList.value
  return productList.value.filter((item) => Number(item.enabled ?? 1) !== 0 && item.status !== 'OFF')
})
// ── ZXForm 商品档案离线 + 等价虚拟窗口（一份 product.archive 模板，承载 N 条 SQLite 记录）──
const userStore = useUserStore()
const archiveTemplateVersion = computed(() => `${PRODUCT_ARCHIVE_DEFINITION.formKey}@${PRODUCT_ARCHIVE_DEFINITION.version}`)
const listScrollTop = ref(0)
const LIST_ITEM_HEIGHT_PX = 96
const LIST_VIEWPORT_PX = 560
const VIRTUAL_THRESHOLD = 40
function currentTenantId(): string {
  const u = userStore.user as unknown as { tenantId?: string } | null
  return String(u?.tenantId || 'default')
}
const listWindow = computed(() =>
  computeVirtualWindow({
    total: visibleProducts.value.length,
    itemHeight: LIST_ITEM_HEIGHT_PX,
    viewportHeight: LIST_VIEWPORT_PX,
    scrollTop: listScrollTop.value,
    overscan: 4,
  }),
)
const renderedProducts = computed(() => {
  const list = visibleProducts.value
  if (list.length <= VIRTUAL_THRESHOLD) return list
  const w = listWindow.value
  return list.slice(w.startIndex, w.endIndex)
})
const virtualPadTop = computed(() => (visibleProducts.value.length > VIRTUAL_THRESHOLD ? listWindow.value.offsetTop : 0))
const virtualPadBottom = computed(() => {
  const list = visibleProducts.value
  if (list.length <= VIRTUAL_THRESHOLD) return 0
  const w = listWindow.value
  return Math.max(0, w.totalHeight - w.offsetTop - w.visibleCount * LIST_ITEM_HEIGHT_PX)
})
function onListScroll(event: any): void {
  listScrollTop.value = Number(event?.detail?.scrollTop ?? 0)
}
function archiveUnitsOf(product: ProductInfo): Array<Record<string, unknown>> {
  const base = String(product.baseUnit || product.unit || '')
  const box = String(product.boxUnit || '')
  const ratio = Number(product.boxRatio || 1)
  const units: Array<Record<string, unknown>> = []
  if (base) units.push({ name: base, baseFactor: 1, isBase: true, isMain: !box })
  if (box && ratio > 1) units.push({ name: box, baseFactor: ratio, isMain: true })
  return units
}
function productInfoToArchiveValues(product: ProductInfo): Record<string, unknown> {
  return {
    spuId: Number(product.spuId || 0),
    skuId: Number(product.skuId || product.id || 0),
    spuName: String(product.name || ''),
    skuName: String(product.name || ''),
    skuCode: String((product as any).skuCode || ''),
    categoryId: Number(product.categoryId || 0),
    categoryName: String(product.categoryName || ''),
    brandName: String(product.brandName || ''),
    origin: String(product.origin || ''),
    specs: String(product.specs || ''),
    mainImage: String(product.image || ''),
    status: product.status === 'OFF' ? 0 : 1,
    traceEnabled: Boolean((product as any).traceEnabled),
    updatedAt: String((product as any).updatedAt || ''),
    barcode: String(product.barcode || ''),
    boxBarcode: String((product as any).boxBarcode || ''),
    baseUnit: String(product.baseUnit || product.unit || ''),
    boxUnit: String(product.boxUnit || ''),
    boxRatio: Number(product.boxRatio || 1),
    volume: '',
    packaging: '',
    temperature: 'NORMAL',
    retailPrice: Number(product.retailPrice ?? product.price ?? 0),
    wholesalePrice: Number(product.wholesalePrice ?? 0),
    costPrice: Number(product.costPrice ?? 0),
    miniappPrice: Number(product.miniappPrice ?? 0),
    storePrice: Number(product.storePrice ?? 0),
    availableQty: Number(product.stock ?? 0),
    warningThreshold: Number(product.safetyStock ?? 0),
    units: archiveUnitsOf(product),
  }
}
function archiveValuesToProductInfo(values: Record<string, unknown>): ProductInfo {
  const skuId = Number(values.skuId || 0)
  return {
    id: skuId,
    spuId: Number(values.spuId || 0),
    skuId,
    name: String(values.spuName || values.skuName || ''),
    categoryId: Number(values.categoryId || 0),
    categoryName: String(values.categoryName || ''),
    brandName: String(values.brandName || ''),
    barcode: String(values.barcode || ''),
    price: Number(values.retailPrice ?? 0),
    wholesalePrice: Number(values.wholesalePrice ?? 0),
    retailPrice: Number(values.retailPrice ?? 0),
    storePrice: Number(values.storePrice ?? 0),
    miniappPrice: Number(values.miniappPrice ?? 0),
    costPrice: Number(values.costPrice ?? 0),
    stock: Number(values.availableQty ?? 0),
    unit: String(values.baseUnit || ''),
    baseUnit: String(values.baseUnit || ''),
    boxUnit: String(values.boxUnit || ''),
    boxRatio: Number(values.boxRatio || 1),
    image: String(values.mainImage || ''),
    specs: String(values.specs || ''),
    origin: String(values.origin || ''),
    safetyStock: Number(values.warningThreshold ?? 0),
    status: Number(values.status ?? 1) === 0 ? 'OFF' : 'ON',
    enabled: Number(values.status ?? 1) === 0 ? 0 : 1,
  } as ProductInfo
}
async function cacheProductsOffline(list: ProductInfo[]): Promise<void> {
  if (!list || list.length === 0) return
  let db: any = null
  try {
    db = await openOfflineDatabase()
    if (!db || db.previewOnly) return
    const tenantId = currentTenantId()
    for (const product of list) await cacheProductArchiveValues(db, tenantId, productInfoToArchiveValues(product))
  } catch {
    // 离线缓存不可用不影响在线列表
  } finally {
    await closeOfflineDatabase(db)
  }
}
async function loadOfflineProducts(): Promise<ProductInfo[] | null> {
  let db: any = null
  try {
    db = await openOfflineDatabase()
    if (!db || db.previewOnly) return null
    const records = await listProductArchiveRecords(db, currentTenantId(), {
      keyword: keyword.value || '',
      categoryId: activeCategory.value || undefined,
      limit: 200,
    })
    if (!records.length) return null
    return records.map((record) => archiveValuesToProductInfo(record.values as Record<string, unknown>))
  } catch {
    return null
  } finally {
    await closeOfflineDatabase(db)
  }
}
async function findOfflineProductByBarcode(code: string): Promise<ProductInfo | null> {
  let db: any = null
  try {
    db = await openOfflineDatabase()
    if (!db || db.previewOnly) return null
    const record = await findProductArchiveByBarcode(db, currentTenantId(), normalizeBarcode(code))
    return record ? archiveValuesToProductInfo(record.values as Record<string, unknown>) : null
  } catch {
    return null
  } finally {
    await closeOfflineDatabase(db)
  }
}
const loading = ref(false)
/** 延迟出现的加载态：避免切换 Tab 时数据很快返回却闪一下“加载中”提示条 */
const loadingVisible = ref(false)
let loadingDelayTimer: ReturnType<typeof setTimeout> | null = null
let loadSeq = 0
const loadError = ref('')
const loadingMore = ref(false)
const productErrorText = computed(() => {
  const msg = String(loadError.value || '')
  if (/403|无权限|权限不足/i.test(msg)) return '无权限查看商品数据，请联系管理员授权'
  if (/超时|timeout/i.test(msg)) return '加载超时，请检查网络后重试'
  return msg || '商品加载失败，请重试'
})
function retryProducts() {
  page.value = 1
  noMore.value = false
  void loadProducts()
}
const refresherTriggered = ref(false)
const page = ref(1)
const pageSize = 20
const noMore = ref(false)
const totalCount = ref(0)
const businessSettings = businessSettingsState

function fmtPrice(value: number | string | null | undefined): string {
  return formatPriceNumber(value, businessSettings)
}
function fmtQty(value: number | string | null | undefined): string {
  return formatQuantityNumber(value, businessSettings)
}
const isWholesaleCustomer = computed(() => String(props.customerType || '').toUpperCase().includes('WHOLESALE'))
const customerPriceLabel = computed(() => (isWholesaleCustomer.value ? '批' : '零'))
function priceForCustomer(product: ProductInfo): number {
  const fallback = Number(product.price || 0)
  if (isWholesaleCustomer.value) {
    const wp = product.wholesalePrice
    if (wp != null && Number.isFinite(Number(wp))) return Number(wp)
    const rp = product.retailPrice
    if (rp != null && Number.isFinite(Number(rp))) return Number(rp)
    return fallback
  }
  const rp = product.retailPrice
  if (rp != null && Number.isFinite(Number(rp))) return Number(rp)
  return fallback
}

const picks = reactive<Record<number, number>>({})
const pickedPanelVisible = ref(false)
const successId = ref<number | null>(null)
const successCount = ref(1)
let successTimer: ReturnType<typeof setTimeout> | null = null

const successTipText = computed(() => `+${successCount.value}`)

function togglePickedPanel() {
  if (pickedKinds.value === 0) return
  pickedPanelVisible.value = !pickedPanelVisible.value
}

function markSelectSuccess(productId: number, count: number) {
  successId.value = productId
  successCount.value = Math.max(1, count)
  if (successTimer) clearTimeout(successTimer)
  successTimer = setTimeout(() => {
    successId.value = null
    successTimer = null
  }, 2000)
}

onUnmounted(() => {
  if (successTimer) clearTimeout(successTimer)
})
const pickedItems = computed(() => productList.value
  .filter((product) => (picks[product.id] || 0) > 0)
  .map((product) => ({ product, qty: picks[product.id] })))
const pickedKinds = computed(() => pickedItems.value.length)
const pickedQty = computed(() => pickedItems.value.reduce((sum, item) => sum + item.qty, 0))
const pickedAmount = computed(() => pickedItems.value.reduce(
  (sum, item) => sum + priceForCustomer(item.product) * item.qty,
  0,
))

function onBack() {
  emit('back')
}

function onProductTap(product: ProductInfo) {
  if (props.selectionMode) {
    changePick(product, 1)
    return
  }
  goDetail(product.spuId)
}

function changePick(product: ProductInfo, delta: number) {
  const current = picks[product.id] || 0
  const next = current + delta
  if (next <= 0) {
    delete picks[product.id]
    return
  }
  picks[product.id] = next
  if (props.selectionMode && delta > 0) markSelectSuccess(product.id, next)
}

function confirmSelect() {
  if (pickedItems.value.length === 0) return
  emit('select', pickedItems.value)
}

function switchCategory(categoryId: number) {
  activeCategory.value = categoryId
  page.value = 1
  productList.value = []
  noMore.value = false
  loadProducts()
}

function onSearch() {
  page.value = 1
  productList.value = []
  noMore.value = false
  loadProducts()
}

function clearSearch() {
  keyword.value = ''
  onSearch()
}

/** 库存状态：0=缺货红 / ≤10=偏低橙 / 其余=充足绿 */
function stockClass(stock: number): string {
  if (stock <= 0) return 'stock-out'
  if (stock <= 10) return 'stock-low'
  return 'stock-ok'
}

function clearLoadingIndicator() {
  if (loadingDelayTimer) {
    clearTimeout(loadingDelayTimer)
    loadingDelayTimer = null
  }
  loadingVisible.value = false
}

function scheduleLoadingIndicator() {
  clearLoadingIndicator()
  loadingDelayTimer = setTimeout(() => {
    if (loading.value && productList.value.length === 0) loadingVisible.value = true
  }, 220)
}

async function loadProducts(options: { silent?: boolean } = {}) {
  const seq = ++loadSeq
  const silent = options.silent === true && productList.value.length > 0
  if (!silent) {
    loading.value = true
    loadError.value = ''
    if (productList.value.length === 0) scheduleLoadingIndicator()
  }
  try {
    const result = await productsApi.list({
      keyword: keyword.value || undefined,
      categoryId: activeCategory.value || undefined,
      page: page.value,
      pageSize
    })
    if (seq !== loadSeq) return
    productList.value = result.list
    totalCount.value = result.total ?? productList.value.length
    noMore.value = result.list.length < pageSize
    listScrollTop.value = 0
    void cacheProductsOffline(result.list)
  } catch (err) {
    if (seq !== loadSeq) return
    console.error('加载商品失败:', err)
    const cached = await loadOfflineProducts()
    if (seq !== loadSeq) return
    if (cached && cached.length > 0) {
      productList.value = cached
      totalCount.value = cached.length
      noMore.value = true
      loadError.value = ''
      listScrollTop.value = 0
    } else if (!silent) {
      loadError.value = (err as Error)?.message || '商品加载失败，请重试'
    }
  } finally {
    if (seq === loadSeq) {
      loading.value = false
      clearLoadingIndicator()
    }
  }
}

async function loadCategories() {
  try {
    const list = await productsApi.categories()
    categories.value = list
    // 构建分类ID -> 是否允许线上销售（1=允许 0=禁止）的映射，
    // 用于给商品打"仅线下"标识（后端商品列表当前未返回 allowOnlineSale 字段时兜底）
    offlineCategoryMap.value = new Map(
      list.map((c) => [c.id, c.allowOnlineSale ?? 1])
    )
  } catch (err) {
    console.error('加载分类失败:', err)
  }
}

// 分类ID -> allowOnlineSale 的映射
const offlineCategoryMap = ref<Map<number, number>>(new Map())

// 判断商品是否禁止线上销售：优先取商品自带字段，兜底用其所属分类的配置
function isOfflineProduct(product: ProductInfo): boolean {
  if (product.allowOnlineSale === 0) return true
  if (product.categoryId != null) {
    return offlineCategoryMap.value.get(product.categoryId) === 0
  }
  return false
}

async function onLoadMore() {
  if (loadingMore.value || noMore.value) return
  loadingMore.value = true
  try {
    page.value++
    const result = await productsApi.list({
      keyword: keyword.value || undefined,
      categoryId: activeCategory.value || undefined,
      page: page.value,
      pageSize
    })
    if (result.list.length === 0) {
      noMore.value = true
      page.value--
    } else {
      productList.value = [...productList.value, ...result.list]
      void cacheProductsOffline(result.list)
    }
  } catch (err) {
    page.value--
    console.error('加载更多失败:', err)
  } finally {
    loadingMore.value = false
  }
}

async function onPullDownRefresh() {
  refresherTriggered.value = true
  page.value = 1
  noMore.value = false
  try {
    const result = await productsApi.list({
      keyword: keyword.value || undefined,
      categoryId: activeCategory.value || undefined,
      page: 1,
      pageSize
    })
    productList.value = result.list
    noMore.value = result.list.length < pageSize
  } catch (err) {
    console.error('刷新失败:', err)
  } finally {
    refresherTriggered.value = false
  }
}

/**
 * 点商品卡进详情——**SPU 维度**（QODER-26）
 * 后端详情注册为 `GET /admin/products/:spuId(\d+)`（`admin-product.routes.ts:46`），
 * 列表已是 SKU 粒度（一行一规格），卡片跳转必须喂 `item.spuId` 而不是 `item.id`（SKU 行主键）；
 * 喂错会 404 或打开不相干的商品。id 只用于 :key、加购、改价等 SKU 维度场景。
 */
function goDetail(spuId: number) {
  if (!(spuId > 0)) {
    // 后端列表行没带 spuId 时不猜、不兜底用 SKU 主键（维度混用正是本卡根因）
    uni.showToast({ title: '该商品信息不完整，暂时无法打开详情', icon: 'none' })
    return
  }
  // 兜底诊断：页面不存在/编译缺失时给出可见提示，避免"点了没反应"无法定位
  uni.navigateTo({
    url: `/pages/products/product-detail?id=${spuId}`,
    fail: (e: any) => {
      uni.showToast({
        title: `打开商品详情失败：${e?.errMsg || e?.message || '页面不存在'}`,
        icon: 'none',
        duration: 3000,
      })
    },
  })
}

/** 标题栏右上角 + 号新增商品：进入空白的商品详情页（无 id = 新增可编辑态），不再跳独立表单页 */
function goCreate() {
  uni.navigateTo({
    url: '/pages/products/product-detail',
    fail: (e: any) => {
      uni.showToast({
        title: `打开新增商品失败：${e?.errMsg || e?.message || '页面不存在'}`,
        icon: 'none',
        duration: 3000,
      })
    },
  })
}

function goNotifications() {
  uni.navigateTo({ url: '/pages/notifications/notifications' })
}

/** 扫码查商品：扫条码 → 按条码搜索 → 进入商品详情 */
async function onScan() {
  try {
    const result = await scanCode()
    const code = result?.code
    if (!code) return
    uni.showLoading({ title: '查询商品...' })
    let matched = await findProductByBarcode(code).catch(() => null)
    if (!matched) matched = await findOfflineProductByBarcode(code)
    uni.hideLoading()
    if (matched) {
      // 扫码进详情同样是 SPU 维度（详情接口只认 spuId）
      goDetail(matched.spuId)
    } else {
      uni.showToast({ title: '未找到该条码商品', icon: 'none' })
    }
  } catch (err) {
    uni.hideLoading()
    uni.showToast({ title: (err as Error)?.message || '扫码失败', icon: 'none' })
  }
}

/** 操作卡入口：建议核价/批量调价/价格异常均接入真实页面 */
function onAction(type: 'suggest' | 'batch' | 'anomaly') {
  if (type === 'batch') {
    // R94-01：批量调价已接入真实页面
    // S3-230 入口权限门：批量改价页「确认调价」打 PUT /admin/products/:skuId/price（码 goods:price）
    // ⇒ 入口层挡一次、页面内按钮再挡一次，避免落到"看得到但点不了"的页
    if (!canEntry('goods-batch-price-submit')) {
      uni.showToast({ title: '无权限执行批量改价', icon: 'none' })
      return
    }
    uni.navigateTo({ url: '/pages-sub/product/batch-price/batch-price' })
    return
  }
  if (type === 'suggest') {
    // R100：建议核价已接入真实页面（搜索商品 → 填写建议价 → 提交核价单）
    uni.navigateTo({ url: '/pages-sub/product/price-review/price-review' })
    return
  }
  // R100：价格异常已接入真实页面（售价低于成本 / 售价为 0 商品列表）
  uni.navigateTo({ url: '/pages-sub/product/price-anomaly/price-anomaly' })
}

function refreshProducts() {
  if (loading.value) return
  page.value = 1
  noMore.value = false
  void loadProducts({ silent: true })
}

defineExpose({ refreshProducts })

let pageMounted = false

onMounted(() => {
  pageMounted = true
  void loadBusinessSettings()
  loadCategories()
  loadProducts()
})

onShow(() => {
  // 从新增/编辑商品页返回时刷新列表，避免新建商品不在列表中显示
  if (!pageMounted) return
  refreshProducts()
})
</script>

<style lang="scss" scoped>
.products-page {
  min-height: 100vh;
  background: transparent;display: flex;
  flex-direction: column;
  height: 100vh;
}

/* 搜索栏：透明容器 + 上下等距，白条悬浮居中 */
.search-bar {
  padding: 20rpx 28rpx;
  background: transparent;
}

.search-input-wrap {
  display: flex;
  align-items: center;
  height: 84rpx;
  background: $uni-bg-color;
  border: 1rpx solid $zx-black-60;
  border-radius: 999rpx;
  padding: 0 32rpx;
  box-shadow: 0 2rpx 8rpx $zx-black-30;
  gap: 16rpx;
}

/* 搜索栏扫码入口：热区 80rpx（原稿 icon-btn 40px） */
.icon-btn {
  width: 72rpx;
  height: 72rpx;
  margin-right: -24rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: 50%;
  transition: transform 0.15s ease;
}

.icon-btn:active {
  transform: scale(0.88);
}

.icon-btn-img {
  width: 36rpx;
  height: 36rpx;
}

/* 扫码图标：CSS 背景方式加载 SVG（避免 H5 端 image 组件对 SVG 渲染为空） */
.icon-btn-svg {
  width: 36rpx;
  height: 36rpx;
  background-image: url('/static/icons/hd-scan.svg');
  background-size: contain;
  background-repeat: no-repeat;
  background-position: center;
}

.search-icon {
  width: 32rpx;
  height: 32rpx;
  margin-right: 12rpx;
  flex-shrink: 0;
}

.search-input {
  flex: 1;
  font-size: $zx-font-body;
  color: $uni-gray-700;
}

.search-placeholder {
  color: $uni-gray-300;
  font-size: $zx-font-body;
}

.search-clear {
  width: 34rpx;
  height: 34rpx;
  padding: 4rpx;
  flex-shrink: 0;
}

/* ─── 商品主体：左分类 + 右列表 ─── */
.prod-body {
  flex: 1;
  display: flex;
  min-height: 0;
}

.prod-side {
  width: 152rpx;
  background: transparent;
  flex-shrink: 0;
  height: 100%;
  padding-top: 0;
}

.prod-side-item {
  padding: $uni-spacing-lg $uni-spacing-sm;
  text-align: center;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
  position: relative;
  transition: all 0.25s ease;
  font-weight: 500;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: $uni-spacing-xs;
}

.prod-side-item--active {
  background: $uni-bg-color;
  color: $uni-color-primary;
  font-weight: 700;
}

.prod-side-item--active::before {
  content: '';
  position: absolute;
  left: 0;
  top: 50%;
  transform: translateY(-50%);
  width: 6rpx;
  height: 40rpx;
  background: $uni-color-primary;
  border-radius: 0 6rpx 6rpx 0;
}

.prod-side-text {
  font-size: $zx-font-caption;
}

.cat-arrow {
  position: absolute;
  right: 6rpx;
  top: 50%;
  width: 28rpx;
  height: 28rpx;
  margin-top: -14rpx;
  opacity: 0.55;
  transition: transform var(--zx-motion-base) var(--zx-ease-out);
}

.cat-arrow--open {
  transform: rotate(90deg);
}

.cat-children {
  padding: 0;
}

.prod-side-child {
  min-height: 0;
  padding: $uni-spacing-lg $uni-spacing-sm;
  position: relative;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 6rpx;
  font-size: $zx-font-caption;
  font-weight: 500;
  color: $uni-gray-500;
  line-height: 1.35;
  transition:
    color var(--zx-motion-fast) var(--zx-ease-out),
    background-color var(--zx-motion-fast) var(--zx-ease-out);
}

.prod-side-child--active {
  color: $uni-color-primary;
  font-weight: 700;
  background: $uni-bg-color;
}

.prod-side-child--active::before {
  content: '';
  position: absolute;
  left: 0;
  top: 50%;
  transform: translateY(-50%);
  width: 6rpx;
  height: 40rpx;
  background: $uni-color-primary;
  border-radius: 0 6rpx 6rpx 0;
}

.prod-side-child-text {
  min-width: 0;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.prod-main {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  height: 100%;
  /* 底部留白=悬浮胶囊高度+下缘偏移（124rpx+20rpx+2×safe-area），列表滚到胶囊顶即止，其下不留灰底条 */
  padding: 0 $uni-spacing-base calc(148rpx + 2 * env(safe-area-inset-bottom));
}

/* ─── 操作卡：建议核价 / 批量调价 / 价格异常 ─── */
.action-row {
  display: flex;
  gap: $uni-spacing-sm;
  margin-bottom: $uni-spacing-base;
}

.action-card {
  flex: 1;
  min-height: 88rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-sm;
  padding: 0 $uni-spacing-sm;
  display: flex;
  align-items: center;
  justify-content: center;
  text-align: center;
  box-shadow: 0 2rpx 8rpx $zx-black-40;
  border: 1rpx solid $zx-black-30;
}

.action-card-title {
  display: block;
  font-size: $zx-info-label-font;
  font-weight: $zx-info-weight;
  color: $ai-text-body;
}

.action-card--danger {
  background: $ai-danger-bg;
}

.action-card-title--danger {
  color: $ai-danger;
}

.product-scroll {
  flex: 1;
  height: 0;
}

/* 单行商品卡片（横向布局） */
.product-card {
  position: relative;
  overflow: hidden;
  display: flex;
  align-items: center;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-base;
  padding: $uni-spacing-sm;
  margin-bottom: $uni-spacing-md;
  box-shadow: $uni-shadow-card;
  border: 1rpx solid $zx-black-30;
  box-sizing: border-box;
  height: $zx-list-card-height;
  transition:
    background-color var(--zx-motion-base) var(--zx-ease-out),
    border-color var(--zx-motion-base) var(--zx-ease-out),
    box-shadow var(--zx-motion-base) var(--zx-ease-out);
}

.product-image-wrap {
  width: 112rpx;
  height: 112rpx;
  background: $uni-bg-color-grey;
  border-radius: $uni-border-radius-sm;
  overflow: hidden;
  position: relative;
  flex-shrink: 0;
  margin-right: $uni-spacing-sm;
}

.offline-tag {
  position: absolute;
  top: 8rpx;
  left: 8rpx;
  padding: 4rpx 12rpx;
  background: $zx-antred-900;
  border-radius: 6rpx;
}

.offline-tag-text {
  font-size: $zx-font-micro;
  color: $uni-text-color-inverse;
  font-weight: 500;
}

.category-offline-dot {
  display: inline-block;
  width: 12rpx;
  height: 12rpx;
  background: $uni-color-error;
  border-radius: 50%;
  margin-left: $uni-spacing-xs;
  vertical-align: middle;
}

.product-image {
  width: 100%;
  height: 100%;
}

.product-image-placeholder {
  width: 100%;
  height: 100%;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-bg-color-grey;
}

/* 原稿 t-letter：无图时商品名首字占位 */
.placeholder-letter {
  font-size: $zx-font-subtitle;
  font-weight: 800;
  color: $uni-gray-400;
}

.product-info {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  justify-content: center;
  gap: 0;
}

.product-spec {
  font-size: $zx-font-micro;
  color: $uni-gray-500;
  margin-top: 4rpx;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.product-meta {
  display: grid;
  grid-template-columns: 1fr 1fr auto;
  align-items: center;
  gap: 8rpx;
  margin-top: 10rpx;
}

.product-name {
  font-size: $zx-font-caption;
  color: $uni-text-color;
  font-weight: 600;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  line-height: 1.4;
  letter-spacing: -0.2rpx;
}

.product-price {
  font-size: $zx-font-subtitle;
  font-weight: 800;
  color: $uni-color-primary;
  letter-spacing: -0.6rpx;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.price-tag {
  min-width: 0;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  font-size: $zx-font-micro;
  font-weight: 700;
  font-family: 'SF Mono', 'Fira Code', monospace;
  line-height: 1.2;
}

.price-tag--ws {
  color: $uni-color-primary;
}

.price-tag--rt {
  color: $uni-gray-400;
  text-decoration: line-through;
}

.product-stock {
  min-width: 0;
  justify-self: end;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  font-size: $zx-font-micro;
  color: $uni-gray-500;
  font-family: 'SF Mono', 'Fira Code', monospace;
  display: flex;
  align-items: center;
  gap: 6rpx;
}

/* 原稿：库存前置小圆点，低库存红色 */
.product-stock::before {
  content: '';
  width: 8rpx;
  height: 8rpx;
  border-radius: 50%;
  background: $uni-gray-400;
  flex-shrink: 0;
}

.stock-low {
  color: $ai-warning;
  font-weight: 700;
}

.stock-low::before {
  background: $uni-color-error;
}

.stock-out {
  color: $ai-danger;
  font-weight: 700;
}

.stock-out::before {
  background: $uni-color-error;
}

.stock-ok {
  color: $uni-gray-500;
}

/* 门店状态条 */
.state-loading {
  flex: 1;
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 0;
}

.state-loading-text {
  font-size: $zx-font-caption;
  color: $uni-text-color-grey;
}

.state-retry {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-color-primary;
}

.empty-state {
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 180rpx 0;
}

.empty-icon {
  font-size: $zx-icon-lg;
  color: $uni-gray-300;
  margin-bottom: $uni-spacing-md;
}

.empty-text {
  font-size: $zx-font-body;
  color: $uni-gray-300;
}

.load-more {
  text-align: center;
  padding: $uni-spacing-base 0;
}

.load-more-text {
  font-size: $zx-font-caption;
  color: $uni-gray-300;
}

/* 选择商品模式：复用商品列表，仅增加选择操作 */
.products-page--select .prod-main {
  /* 选择模式没有操作行，保留顶部间距；底部是悬浮操作层，不再保留商品页底部空白条 */
  padding-top: $uni-spacing-base;
  padding-bottom: 0;
}

.product-card--success {
  background: $ai-success-bg;
}

.select-success-sweep {
  position: absolute;
  z-index: 3;
  top: -20%;
  bottom: -20%;
  left: 0;
  width: 38%;
  pointer-events: none;
  background: linear-gradient(90deg, transparent, rgba(255, 255, 255, 0.85), transparent);
  animation: zxSelectSweep 700ms var(--zx-ease-out) both;
}

.select-success-tip {
  position: absolute;
  z-index: 4;
  right: 12rpx;
  top: 10rpx;
  padding: 4rpx 14rpx;
  border-radius: 999rpx;
  background: $uni-color-success;
  color: $uni-text-color-inverse;
  font-size: $zx-font-micro;
  font-weight: 600;
  animation: zxBadgePop var(--zx-motion-base) var(--zx-ease-spring) both;
}

.select-picked-panel {
  max-height: 45vh;
  overflow: hidden;
  border-radius: $uni-border-radius-lg;
  background: $uni-bg-color;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card;
  animation: zxSheetIn var(--zx-motion-enter) var(--zx-ease-spring-soft) both;
}

.select-picked-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 18rpx 24rpx;
  border-bottom: 1rpx solid $uni-gray-100;
}

.select-picked-title {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.select-picked-close {
  width: 44rpx;
  text-align: center;
  font-size: $zx-font-title;
  color: $uni-gray-400;
}

.select-picked-list {
  max-height: 34vh;
}

.select-picked-row {
  display: flex;
  align-items: center;
  gap: 20rpx;
  min-height: 112rpx;
  padding: 20rpx 24rpx;
  border-bottom: 1rpx dashed $uni-gray-100;
}

.select-picked-row:last-child {
  border-bottom: none;
}

.select-picked-info {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 8rpx;
}

.select-picked-name {
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
}

.select-picked-price {
  font-size: $zx-font-caption;
  color: $uni-color-primary;
}

.select-picked-qty {
  flex-shrink: 0;
  display: flex;
  align-items: center;
  height: 56rpx;
  border: 1rpx solid $uni-gray-100;
  border-radius: 999rpx;
  background: $uni-bg-color;
  overflow: hidden;
}

.select-picked-step {
  width: 56rpx;
  height: 56rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-title;
  font-weight: 500;
  color: $uni-color-primary;
}

.select-picked-step:active {
  background: $uni-color-primary-soft;
}

.select-picked-num {
  min-width: 56rpx;
  height: 100%;
  padding: 0 8rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border-left: 1rpx solid $uni-gray-100;
  border-right: 1rpx solid $uni-gray-100;
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.select-bottom-space {
  height: 190rpx;
}

.select-footer {
  position: fixed;
  left: 24rpx;
  right: 24rpx;
  bottom: calc(20rpx + env(safe-area-inset-bottom));
  z-index: 50;
  display: flex;
  flex-direction: column;
  gap: 12rpx;
}

.select-footer-row {
  display: flex;
  align-items: center;
  gap: 24rpx;
}

.select-summary {
  flex: 1;
  min-width: 0;
  height: 88rpx;
  box-sizing: border-box;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12rpx;
  padding: 0 24rpx;
  border-radius: $uni-border-radius-lg;
  background: $uni-bg-color;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card;
}

.select-summary-text {
  display: flex;
  flex-direction: row;
  align-items: baseline;
  gap: 14rpx;
  min-width: 0;
}

.select-summary-caret {
  width: 28rpx;
  height: 28rpx;
  flex-shrink: 0;
  transform: rotate(180deg);
  transition: transform var(--zx-motion-base) var(--zx-ease-out);
}

.select-summary-caret--open {
  transform: rotate(0deg);
}

.select-summary-main {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.select-summary-sub {
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-color-primary;
}

.select-confirm {
  flex-shrink: 0;
  height: 88rpx;
  padding: 0 44rpx;
  border-radius: 44rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-size: $zx-font-body;
  font-weight: 700;
}

.select-confirm--disabled {
  opacity: 0.45;
}
</style>
