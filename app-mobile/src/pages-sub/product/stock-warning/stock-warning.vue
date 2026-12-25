<template>
  <view class="stock-warning-page">
    <page-header title="库存预警" @back="goBack" />

    <view class="sw-tabs">
      <view class="sw-tab" :class="{ 'sw-tab--active': activeTab === 'warning' }" @tap="switchTab('warning')">预警列表</view>
      <view class="sw-tab" :class="{ 'sw-tab--active': activeTab === 'config' }" @tap="switchTab('config')">阈值设置</view>
    </view>

    <scroll-view class="sw-scroll" scroll-y v-if="activeTab === 'warning'" @scrolltolower="onLoadMore">
      <view class="sw-summary">
        <view class="sw-sum-item">
          <text class="sw-sum-label">预警商品</text>
          <text class="sw-sum-value">{{ warningList.length }}</text>
        </view>
        <view class="sw-sum-item">
          <text class="sw-sum-label">紧急缺货</text>
          <text class="sw-sum-value sw-sum-value--danger">{{ outOfStockCount }}</text>
        </view>
        <view class="sw-sum-item">
          <text class="sw-sum-label">建议补货</text>
          <text class="sw-sum-value sw-sum-value--primary">{{ suggestTotal }}</text>
        </view>
      </view>

      <view class="sw-toolbar">
        <view class="sw-search">
          <image class="sw-search-ico" src="/static/icons/ic/search.svg" mode="aspectFit" />
          <input class="sw-search-input" v-model="keyword" placeholder="搜索商品名称" placeholder-class="sw-placeholder" />
          <text class="sw-search-clear" v-if="keyword" @tap="keyword = ''">×</text>
        </view>
        <view class="sw-filters">
          <text
            class="sw-filter"
            v-for="f in warningFilters"
            :key="f.key"
            :class="{ 'sw-filter--active': activeFilter === f.key }"
            @tap="activeFilter = f.key"
          >{{ f.label }}</text>
        </view>
      </view>

      <view class="sw-swipe" v-for="item in visibleWarnings" :key="cardKey(item)">
        <view class="sw-swipe-ignore" @tap.stop="ignoreWarning(item)">忽略</view>
        <view
          class="sw-card"
          :class="{ 'sw-card--swiped': swipeKey === cardKey(item) }"
          @touchstart="onTouchStart(cardKey(item), $event)"
          @touchmove="onTouchMove(cardKey(item), $event)"
          @touchend="onTouchEnd"
          @tap="onCardTap(item)"
        >
        <view class="sw-card-head">
          <view class="sw-title-wrap">
            <text class="sw-name">{{ item.productName }}</text>
            <text class="sw-category" v-if="item.categoryName">{{ item.categoryName }}</text>
          </view>
          <text class="sw-badge" :class="item.stock <= 0 ? 'sw-badge--danger' : 'sw-badge--warn'">
            {{ item.stock <= 0 ? '已缺货' : (item.shortage > 0 ? `缺 ${fmtQty(item.shortage)}${item.unit || ''}` : '低库存') }}
          </text>
        </view>

        <view class="sw-progress-head">
          <text class="sw-progress-label">库存水位</text>
          <text class="sw-progress-value">{{ fmtQty(item.stock) }}{{ item.unit || '' }} / {{ fmtQty(item.safetyStock) }}{{ item.unit || '' }}</text>
        </view>
        <view class="sw-progress-track">
          <view
            class="sw-progress-fill"
            :class="{ 'sw-progress-fill--danger': item.stock <= 0 }"
            :style="{ width: stockRatio(item) + '%' }"
          ></view>
        </view>

        <view class="sw-stats">
          <view class="sw-stat">
            <text class="sw-stat-label">当前库存</text>
            <text class="sw-stat-value" :class="{ 'sw-stat-value--danger': item.stock <= item.safetyStock }">{{ fmtQty(item.stock) }}{{ item.unit || '' }}</text>
          </view>
          <view class="sw-stat">
            <text class="sw-stat-label">安全库存</text>
            <text class="sw-stat-value">{{ fmtQty(item.safetyStock) }}{{ item.unit || '' }}</text>
          </view>
          <view class="sw-stat">
            <text class="sw-stat-label">建议补货</text>
            <text class="sw-stat-value sw-stat-value--primary">{{ fmtQty(item.suggestQty || item.shortage || Math.max(item.safetyStock - item.stock, 0)) }}{{ item.unit || '' }}</text>
          </view>
        </view>
        </view>
      </view>

      <view class="sw-empty sw-empty--error" v-if="!loading && warningError">
        <text class="sw-empty-text">{{ warningError }}</text>
        <view class="sw-retry-btn" @tap="retryWarningList">重试</view>
      </view>
      <view class="sw-empty" v-if="!loading && !warningError && filteredWarnings.length === 0">
        <text class="sw-empty-text">{{ keyword || activeFilter !== 'all' ? '没有匹配的预警商品' : '暂无预警商品' }}</text>
      </view>
      <view class="sw-load-more" v-if="warningList.length > 0 && !hasMoreWarnings">
        <text>没有更多了</text>
      </view>
      <view class="sw-bottom-space"></view>
    </scroll-view>

    <scroll-view class="sw-scroll" scroll-y v-if="activeTab === 'config'">
      <view class="sw-config-summary">
        <view class="sw-config-sum-item">
          <text class="sw-config-sum-label">已配置商品</text>
          <text class="sw-config-sum-value">{{ configList.length }}</text>
        </view>
        <view class="sw-config-sum-item">
          <text class="sw-config-sum-label">已启用</text>
          <text class="sw-config-sum-value sw-config-sum-value--green">{{ enabledConfigCount }}</text>
        </view>
      </view>
      <view class="sw-tip-card">
        <view class="sw-tip-badge">i</view>
        <text class="sw-tip-text">设置商品的安全库存阈值，库存低于阈值时自动进入预警列表。没有单独配置的商品，将按预警列表中的商品生成默认配置。</text>
      </view>
      <view class="sw-config-card" v-for="cfg in configList" :key="cfg.productId">
        <view class="sw-config-head">
          <text class="sw-config-name">{{ cfg.productName || '商品' + cfg.productId }}</text>
          <text class="sw-config-status" :class="cfg.enabled === 1 ? 'sw-config-status--on' : 'sw-config-status--off'">
            {{ cfg.enabled === 1 ? '已启用' : '已禁用' }}
          </text>
        </view>
        <view class="sw-config-row">
          <text class="sw-config-label">安全库存阈值</text>
          <view class="sw-threshold">
            <text class="sw-threshold-minus" @tap="stepConfig(cfg, -1)">−</text>
            <input class="sw-threshold-input" type="number" v-model="cfg.safetyStock" />
            <text class="sw-threshold-plus" @tap="stepConfig(cfg, 1)">＋</text>
          </view>
        </view>
      </view>

      <view class="sw-empty sw-empty--config" v-if="!loadingConfig && configError">
        <text class="sw-empty-title">加载失败</text>
        <text class="sw-empty-sub">{{ configError }}</text>
        <view class="sw-retry-btn" @tap="retryConfigList">重试</view>
      </view>
      <view class="sw-empty sw-empty--config" v-if="!loadingConfig && !configError && configList.length === 0">
        <view class="sw-empty-ico">!</view>
        <text class="sw-empty-title">暂无阈值配置</text>
        <text class="sw-empty-sub">可先在预警列表查看商品，再回来设置安全库存</text>
      </view>
      <view class="sw-bottom-space"></view>
    </scroll-view>

    <view class="sw-bottom-bar" v-if="activeTab === 'config' && configList.length > 0 && !configError">
      <view class="sw-save-btn" @tap="onSaveConfig">保存 {{ configList.length }} 项配置</view>
    </view>
  </view>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { stockWarningApi, type StockWarningItem, type WarningConfig } from '@/api/modules/stock-warning'
import { businessSettingsState, formatQuantityNumber } from '@/utils/business-settings'
import { ensureHybridRuntime, hybridCall, isHybridActive, isHybridRequested } from '@/utils/hybrid-runtime'
function fmtQty(v: any): string { return formatQuantityNumber(v, businessSettingsState) }

// H5 页头返回：混合容器内与原生返回同语义（WebView 历史优先，无历史由原生关闭容器回「我的」）；
// 普通浏览器 H5 保持既有行为不变。绝不把用户送回 H5 首页。
async function goBack() {
  if (isHybridActive()) {
    try {
      await hybridCall('navigation', 'back', {})
    } catch {
      /* 原生未响应时不误跳 H5 页面，等待用户再次操作 */
    }
    return
  }
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/home/home' })
}

const activeTab = ref('warning')
const warningList = ref<StockWarningItem[]>([])
const loading = ref(false)
const warningError = ref('')
const page = ref(1)
const pageSize = 20
const keyword = ref('')
const activeFilter = ref<'all' | 'out' | 'low'>('all')

/** 只展示业务/通用错误文案，不泄漏 token、内部堆栈或本机路径。 */
function safeErrorMessage(err: any, fallback: string): string {
  const raw = String(err?.message ?? '').trim()
  if (!raw || raw.length > 48) return fallback
  if (/token|csrf|bearer|exception|stack|\bat\s|\/api\/|https?:\/\/|[\\/]/i.test(raw)) return fallback
  return raw
}

const IGNORED_STORAGE_KEY = 'stock_warning_ignored'
function loadIgnored(): string[] {
  try {
    const raw = uni.getStorageSync(IGNORED_STORAGE_KEY)
    return Array.isArray(raw) ? raw.map(String) : []
  } catch {
    return []
  }
}
const ignoredKeys = ref<string[]>(loadIgnored())
const swipeKey = ref('')
let touchStartX = 0
let touchStartY = 0
let touchMoved = false

function cardKey(item: StockWarningItem): string {
  return String(item.skuId || item.productId || item.productName || '')
}

function activeWarnings(list: StockWarningItem[]): StockWarningItem[] {
  return list.filter((item) => !ignoredKeys.value.includes(cardKey(item)))
}

function onTouchStart(key: string, e: any) {
  const t = e.touches?.[0]
  touchStartX = Number(t?.clientX || 0)
  touchStartY = Number(t?.clientY || 0)
  touchMoved = false
}

function onTouchMove(key: string, e: any) {
  const t = e.touches?.[0]
  if (!t) return
  const dx = Number(t.clientX || 0) - touchStartX
  const dy = Number(t.clientY || 0) - touchStartY
  if (Math.abs(dx) > Math.abs(dy) && Math.abs(dx) > 12) touchMoved = true
  if (dx < -40 && Math.abs(dx) > Math.abs(dy)) {
    swipeKey.value = key
  } else if (dx > 20) {
    swipeKey.value = ''
  }
}

function onTouchEnd() {
  setTimeout(() => { touchMoved = false }, 60)
}

function ignoreWarning(item: StockWarningItem) {
  const key = cardKey(item)
  if (!ignoredKeys.value.includes(key)) {
    ignoredKeys.value = [...ignoredKeys.value, key]
    try { uni.setStorageSync(IGNORED_STORAGE_KEY, ignoredKeys.value) } catch { /* 本机保存失败不阻断 */ }
  }
  swipeKey.value = ''
  uni.showToast({ title: '已忽略该预警', icon: 'none' })
}

function onCardTap(item: StockWarningItem) {
  if (swipeKey.value === cardKey(item)) {
    swipeKey.value = ''
    return
  }
  if (touchMoved) return
  const id = Number(item.productId || item.skuId || 0)
  if (!id) {
    uni.showToast({ title: '商品信息缺失', icon: 'none' })
    return
  }
  uni.navigateTo({ url: `/pages/products/product-detail?id=${id}` })
}

const warningFilters = [
  { key: 'all' as const, label: '全部' },
  { key: 'out' as const, label: '已缺货' },
  { key: 'low' as const, label: '低库存' },
]

const configList = ref<WarningConfig[]>([])
const loadingConfig = ref(false)
const configError = ref('')
const saving = ref(false)

const enabledConfigCount = computed(() => configList.value.filter((c) => c.enabled === 1).length)
const outOfStockCount = computed(() => activeWarnings(warningList.value).filter((item) => item.stock <= 0).length)
const suggestTotal = computed(() =>
  activeWarnings(warningList.value).reduce((sum, item) => sum + Number(item.suggestQty || item.shortage || Math.max(item.safetyStock - item.stock, 0)), 0)
)

const filteredWarnings = computed(() => {
  const k = keyword.value.trim().toLowerCase()
  return activeWarnings(warningList.value).filter((item) => {
    if (k && !String(item.productName || '').toLowerCase().includes(k)) return false
    if (activeFilter.value === 'out') return item.stock <= 0
    if (activeFilter.value === 'low') return item.stock > 0
    return true
  })
})

// 后端 /admin/stock-warnings 返回当前租户（门店）全部预警行；搜索/筛选/分页在本地完成，
// 避免把同一批全量数据按 page 重复追加，也保证搜索覆盖全部已加载的真实数据。
const visibleWarnings = computed(() => filteredWarnings.value.slice(0, page.value * pageSize))
const hasMoreWarnings = computed(() => visibleWarnings.value.length < filteredWarnings.value.length)

watch([keyword, activeFilter], () => {
  page.value = 1
})

function stockRatio(item: StockWarningItem): number {
  const base = Number(item.safetyStock || 0)
  if (base <= 0) return item.stock > 0 ? 100 : 0
  return Math.max(0, Math.min(100, Math.round((Number(item.stock || 0) / base) * 100)))
}

function switchTab(tab: string) {
  activeTab.value = tab
  if (tab === 'warning' && warningList.value.length === 0 && !warningError.value) loadWarningList()
  if (tab === 'config' && configList.value.length === 0 && !configError.value) loadConfigList()
}

async function loadWarningList() {
  if (loading.value) return
  loading.value = true
  warningError.value = ''
  try {
    const result = await stockWarningApi.list({ page: 1, pageSize })
    warningList.value = result.list
    page.value = 1
  } catch (err) {
    // 失败不渲染假数据/样例数据，显示真实错误并可重试。
    warningList.value = []
    warningError.value = safeErrorMessage(err, '加载失败，请稍后重试')
  } finally {
    loading.value = false
  }
}

async function retryWarningList() {
  if (loading.value) return
  await loadWarningList()
}

// 全量预警已在本地，滚动到底只是放大可见窗口（无重复请求、无重复追加）。
async function onLoadMore() {
  if (!hasMoreWarnings.value) return
  page.value += 1
}

async function loadConfigList() {
  if (loadingConfig.value) return
  loadingConfig.value = true
  configError.value = ''
  try {
    const result = await stockWarningApi.configs({ page: 1, pageSize })
    if (result.list.length > 0) {
      configList.value = result.list
    } else {
      // 后端尚未建配置时，用预警商品生成默认配置，避免阈值页空着（数据来自真实预警列表）
      if (warningList.value.length === 0) await loadWarningList()
      configList.value = warningList.value.map((item) => ({
        productId: item.productId,
        skuId: Number(item.skuId ?? item.productId),
        productName: item.productName,
        safetyStock: Number(item.safetyStock) || 10,
        maxQty: 0,
        enabled: 1,
      }))
    }
  } catch (err) {
    configList.value = []
    configError.value = safeErrorMessage(err, '加载失败，请稍后重试')
  } finally {
    loadingConfig.value = false
  }
}

async function retryConfigList() {
  if (loadingConfig.value) return
  await loadConfigList()
}

function stepConfig(cfg: WarningConfig, delta: number) {
  const next = Math.max(0, Number(cfg.safetyStock || 0) + delta)
  cfg.safetyStock = next
}

async function onSaveConfig() {
  if (saving.value) return
  const items = configList.value.map((c) => ({
    skuId: Number(c.skuId ?? c.productId),
    minQty: Math.max(0, Number(c.safetyStock || 0)),
    maxQty: Math.max(0, Number(c.maxQty ?? 0)),
  }))
  saving.value = true
  try {
    await stockWarningApi.batchConfig(items)
    // 保存成功后强制回读服务端配置，以回读结果为准再提示成功（不伪造成功）。
    const readback = await stockWarningApi.configs({ page: 1, pageSize })
    configList.value = readback.list
    uni.showToast({ title: '保存成功', icon: 'success' })
  } catch (err: any) {
    // 403/404/409/5xx/超时：保留业务错误语义（服务端网关给出的安全文案），不覆盖本地合法状态。
    uni.showToast({ title: safeErrorMessage(err, '保存失败'), icon: 'none' })
  } finally {
    saving.value = false
  }
}

async function bootstrap() {
  if (isHybridRequested()) {
    // App 混合容器内：先完成版本握手 + 白名单上下文（含原生会话校验），再拉取真实数据；
    // 握手未完成/失败/超时/原生未登录 → fail-closed，不回落普通请求、不展示业务数据。
    const ok = await ensureHybridRuntime()
    if (!ok || !isHybridActive()) {
      warningError.value = '当前环境暂时无法打开页面，请稍后重试'
      return
    }
  }
  await loadWarningList()
}

void bootstrap()
</script>

<style lang="scss" scoped>
.stock-warning-page {
  min-height: 100vh;
  background: transparent;display: flex;
  flex-direction: column;
}

.sw-tabs {
  display: flex;
  gap: 8rpx;
  margin: $uni-spacing-base $uni-spacing-base 0;
  padding: 8rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-pill;
  border: 1rpx solid $zx-black-30;
}

.sw-tab {
  flex: 1;
  height: 64rpx;
  line-height: 64rpx;
  text-align: center;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-body;
  color: $uni-gray-500;
}

.sw-tab--active {
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-weight: 600;
}

.sw-scroll {
  flex: 1;
  min-height: 0;
  padding: 0 $uni-spacing-base;
}

.sw-summary {
  display: flex;
  gap: 12rpx;
  margin-top: $uni-spacing-base;
}

.sw-sum-item {
  flex: 1;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6rpx;
  padding: 18rpx 8rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-base;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.sw-sum-label { font-size: $zx-font-micro; color: $uni-gray-400; }
.sw-sum-value {
  font-size: $zx-font-title;
  font-weight: 800;
  color: $uni-text-color;
  font-family: 'SF Mono', 'Fira Code', monospace;
}
.sw-sum-value--danger { color: $uni-color-error; }
.sw-sum-value--primary { color: $uni-color-primary; }

.sw-toolbar { margin-top: 18rpx; }

.sw-search {
  display: flex;
  align-items: center;
  gap: 12rpx;
  height: 72rpx;
  padding: 0 24rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-pill;
  border: 1rpx solid $zx-black-30;
}

.sw-search-ico { width: 28rpx; height: 28rpx; flex-shrink: 0; }
.sw-search-input { flex: 1; min-width: 0; font-size: $zx-font-body; }
.sw-placeholder { color: $uni-gray-300; }
.sw-search-clear { color: $uni-gray-400; font-size: $zx-font-subtitle; }

.sw-filters {
  display: flex;
  gap: 12rpx;
  margin-top: 14rpx;
}

.sw-filter {
  padding: 8rpx 24rpx;
  border-radius: $uni-border-radius-pill;
  background: $uni-bg-color;
  border: 1rpx solid $zx-black-30;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.sw-filter--active {
  background: $uni-color-primary-soft;
  border-color: $uni-color-primary;
  color: $uni-color-primary;
  font-weight: 600;
}

.sw-swipe {
  position: relative;
  margin-top: 14rpx;
  overflow: hidden;
  border-radius: $uni-border-radius-lg;
}

.sw-swipe-ignore {
  position: absolute;
  top: 0;
  right: 0;
  bottom: 0;
  width: 140rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-color-error;
  color: $uni-text-color-inverse;
  font-size: $zx-font-caption;
  font-weight: 600;
}

.sw-card {
  position: relative;
  z-index: 1;
  margin-top: 0;
  padding: 20rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
  transition: transform 0.2s ease;
}

.sw-card--swiped {
  transform: translateX(-140rpx);
}

.sw-card-head {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 16rpx;
}

.sw-title-wrap {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.sw-name {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
  line-height: 1.35;
  word-break: break-all;
}

.sw-category { font-size: $zx-font-micro; color: $uni-gray-400; }

.sw-badge {
  flex-shrink: 0;
  padding: 4rpx 12rpx;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-micro;
  font-weight: 600;
}
.sw-badge--warn { background: $uni-color-warning-soft; color: $zx-amber-700; }
.sw-badge--danger { background: $uni-color-error-soft; color: $zx-red-700; }

.sw-progress-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-top: 18rpx;
}

.sw-progress-label { font-size: $zx-font-micro; color: $uni-gray-400; }
.sw-progress-value { font-size: $zx-font-caption; font-weight: 600; color: $uni-gray-500; }

.sw-progress-track {
  height: 10rpx;
  margin-top: 8rpx;
  border-radius: 5rpx;
  background: $uni-gray-100;
  overflow: hidden;
}

.sw-progress-fill {
  height: 100%;
  border-radius: 5rpx;
  background: $uni-color-warning;
}
.sw-progress-fill--danger { background: $uni-color-error; }

.sw-stats {
  display: flex;
  margin-top: 18rpx;
  padding-top: 14rpx;
  border-top: 1rpx solid $uni-gray-50;
}

.sw-stat {
  flex: 1;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 4rpx;
}

.sw-stat-label { font-size: $zx-font-micro; color: $uni-gray-400; }
.sw-stat-value {
  font-size: $zx-font-caption;
  font-weight: 700;
  color: $uni-text-color;
}
.sw-stat-value--danger { color: $uni-color-error; }
.sw-stat-value--primary { color: $uni-color-primary; }

.sw-config-summary {
  display: flex;
  gap: 12rpx;
  margin-top: $uni-spacing-base;
}

.sw-config-sum-item {
  flex: 1;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6rpx;
  padding: 18rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-base;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.sw-config-sum-label { font-size: $zx-font-micro; color: $uni-gray-400; }
.sw-config-sum-value {
  font-size: $zx-font-title;
  font-weight: 800;
  color: $uni-text-color;
  font-family: 'SF Mono', 'Fira Code', monospace;
}
.sw-config-sum-value--green { color: $uni-color-success; }

.sw-tip-card {
  display: flex;
  align-items: flex-start;
  gap: 14rpx;
  margin-top: 16rpx;
  padding: 18rpx 20rpx;
  background: $uni-color-primary-soft;
  border-radius: $uni-border-radius-base;
  border: 1rpx solid $uni-color-primary-soft;
}

.sw-tip-badge {
  width: 30rpx;
  height: 30rpx;
  line-height: 30rpx;
  text-align: center;
  border-radius: 50%;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-size: $zx-font-micro;
  font-weight: 700;
  flex-shrink: 0;
}

.sw-tip-text {
  flex: 1;
  font-size: $zx-font-caption;
  line-height: 1.55;
  color: $uni-gray-500;
}

.sw-config-card {
  margin-top: 14rpx;
  padding: 20rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.sw-config-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
}

.sw-config-name {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.sw-config-status {
  flex-shrink: 0;
  padding: 3rpx 12rpx;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-micro;
}
.sw-config-status--on { background: $uni-color-success-soft; color: $zx-success-text; }
.sw-config-status--off { background: $uni-gray-100; color: $uni-gray-400; }

.sw-config-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-top: 16rpx;
  padding-top: 14rpx;
  border-top: 1rpx solid $uni-gray-50;
}

.sw-config-label { font-size: $zx-font-caption; color: $uni-gray-500; }

.sw-threshold {
  display: flex;
  align-items: center;
  height: 60rpx;
  border-radius: $uni-border-radius-pill;
  border: 1rpx solid $uni-gray-200;
  overflow: hidden;
}

.sw-threshold-minus,
.sw-threshold-plus {
  width: 56rpx;
  height: 60rpx;
  line-height: 60rpx;
  text-align: center;
  background: $uni-bg-color-page;
  color: $uni-gray-500;
  font-size: $zx-font-subtitle;
}

.sw-threshold-input {
  width: 96rpx;
  height: 60rpx;
  text-align: center;
  font-size: $zx-font-body;
  color: $uni-text-color;
}

.sw-empty {
  padding: 160rpx 0;
  text-align: center;
}
.sw-empty-text { font-size: $zx-font-body; color: $uni-gray-300; }
.sw-empty--config {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 10rpx;
  margin-top: 24rpx;
  padding: 100rpx 30rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
}
.sw-empty-ico {
  width: 64rpx;
  height: 64rpx;
  line-height: 64rpx;
  text-align: center;
  border-radius: 50%;
  background: $uni-color-primary-soft;
  color: $uni-color-primary;
  font-size: $zx-font-subtitle;
  font-weight: 700;
}
.sw-empty-title { font-size: $zx-font-body; font-weight: 600; color: $uni-text-color; }
.sw-empty-sub { font-size: $zx-font-caption; color: $uni-gray-400; text-align: center; }
.sw-load-more { padding: 20rpx 0; text-align: center; font-size: $zx-font-caption; color: $uni-gray-300; }
.sw-empty--error { display: flex; flex-direction: column; align-items: center; }
.sw-retry-btn {
  margin-top: 24rpx;
  padding: 12rpx 44rpx;
  border-radius: $uni-border-radius-pill;
  border: 1rpx solid $uni-color-primary;
  color: $uni-color-primary;
  font-size: $zx-font-caption;
}
.sw-bottom-space { height: 190rpx; }

.sw-bottom-bar {
  position: fixed;
  left: 24rpx;
  right: 24rpx;
  bottom: calc(20rpx + env(safe-area-inset-bottom));
  padding: 10rpx;
  background: $uni-bg-color;
  border-radius: 48rpx;
  border: 1rpx solid $zx-black-50;
  box-shadow: 0 8rpx 24rpx $zx-black-140;
}

.sw-save-btn {
  height: 88rpx;
  line-height: 88rpx;
  text-align: center;
  border-radius: 44rpx;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-size: $zx-font-body;
  font-weight: 600;
}
</style>
