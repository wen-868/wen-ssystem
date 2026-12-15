<template>
  <view class="inventory-page">
    <!-- 页头 -->
    <page-header title="库存管理" @back="goBack" />

    <!-- 统计 -->
    <view class="inv-stats">
      <view class="inv-stat">
        <text class="is-val">{{ totalSku }}</text>
        <text class="is-label">商品规格</text>
      </view>
      <view class="inv-stat">
        <text class="is-val">{{ normalCount }}</text>
        <text class="is-label">库存正常</text>
      </view>
      <view class="inv-stat inv-stat--warn">
        <text class="is-val">{{ warnCount }}</text>
        <text class="is-label">预警商品</text>
      </view>
    </view>

    <!-- 快捷操作（原稿线框 SVG 图标） -->
    <view class="inv-actions">
      <view class="inv-act" @tap="goto('/pages-sub/finance/purchase/in-stock')">
        <view class="inv-act-ico"><image class="inv-act-icon ic" src="/static/icons/fn-stockin.svg" mode="aspectFit" /></view>
        <text class="inv-act-label">入库</text>
      </view>
      <view class="inv-act" @tap="onOutboundTap">
        <view class="inv-act-ico"><image class="inv-act-icon ic" src="/static/icons/ic/truck.svg" mode="aspectFit" /></view>
        <text class="inv-act-label">出库</text>
      </view>
      <view class="inv-act" @tap="goto('/pages-sub/product/stock-check/stock-checks')">
        <view class="inv-act-ico"><image class="inv-act-icon ic" src="/static/icons/fn-check.svg" mode="aspectFit" /></view>
        <text class="inv-act-label">盘点</text>
      </view>
      <view class="inv-act" @tap="goto('/pages-sub/product/stock-warning/stock-warning')">
        <view class="inv-act-ico"><image class="inv-act-icon ic" src="/static/icons/fn-alert.svg" mode="aspectFit" /></view>
        <text class="inv-act-label">库存预警</text>
        <text class="inv-act-badge" v-if="warnCount > 0">{{ warnCount }}</text>
      </view>
    </view>

    <view class="inv-outbound-menu" v-if="outboundMenuOpen">
      <view class="inv-outbound-item" @tap="goto('/pages-sub/finance/transfer/create')">调拨出库</view>
      <view class="inv-outbound-item" @tap="goto('/pages-sub/finance/loss-gain/create-loss')">报损出库</view>
      <view class="inv-outbound-item inv-outbound-item--ghost" @tap="outboundMenuOpen = false">取消</view>
    </view>

    <!-- 库存预警用快捷操作入口，不再重复放可点击分区标题 -->

    <!-- 搜索表单：ref + :model + :rules -->
    <form ref="formRef" :model="searchForm" class="search-form">
      <view class="search-bar">
        <view class="search-input-wrap">
          <image class="search-icon ic" src="/static/icons/ic/search.svg" mode="aspectFit"/>
          <input
            class="search-input"
            v-model="searchForm.keyword"
            type="text"
            placeholder="搜索商品名称 / 编码"
            placeholder-class="search-placeholder"
            @confirm="onSearch"
          />
          <image class="search-clear ic" v-if="searchForm.keyword" @tap="clearSearch" src="/static/icons/ic/clear.svg" mode="aspectFit"/>
        </view>
      </view>
    </form>

    <!-- 库存列表分区标题 -->
    <view class="section-title">
      <text class="st-text">库存列表</text>
      <text class="st-sub">共 {{ totalSku }} 个规格</text>
    </view>

    <scroll-view class="inventory-list" scroll-y v-if="list.length > 0">
      <view class="inventory-card" v-for="item in list" :key="item.id">
        <view class="card-left">
          <view class="product-image-wrap">
            <image v-if="item.productImage" class="product-image" :src="item.productImage" lazy-load mode="aspectFill" />
            <view v-else class="product-image-placeholder">
              <image class="placeholder-icon ic" src="/static/icons/ic/image.svg" mode="aspectFit"/>
            </view>
          </view>
        </view>
        <view class="card-right">
          <view class="product-header">
            <view class="product-title-wrap">
              <text class="product-name">{{ item.productName }}</text>
              <text class="product-meta" v-if="item.categoryName || item.unit">{{ [item.categoryName, item.unit].filter(Boolean).join(' · ') }}</text>
            </view>
            <view class="stock-status" :class="'status-' + item.status">
              <text class="status-text">{{ getStatusText(item) }}</text>
            </view>
          </view>
          <view class="stock-info">
            <view class="stock-cell">
              <text class="stock-label">当前库存</text>
              <view class="stock-value-wrap">
                <text class="stock-value" :class="getStockClass(item)">{{ fmtQty(item.stock) }}</text>
                <text class="stock-unit" v-if="item.unit">{{ item.unit }}</text>
              </view>
            </view>
            <view class="stock-cell">
              <text class="stock-label">安全库存</text>
              <view class="stock-value-wrap">
                <text class="stock-value stock-value--safe">{{ fmtQty(item.safetyStock) }}</text>
                <text class="stock-unit" v-if="item.unit">{{ item.unit }}</text>
              </view>
            </view>
          </view>
          <view class="stock-bar">
            <view class="stock-bar-bg">
              <view
                class="stock-bar-fill"
                :class="getBarClass(item)"
                :style="{ width: getBarWidth(item) }"
              ></view>
            </view>
          </view>
        </view>
      </view>
    </scroll-view>

    <!-- 空状态 -->
    <view class="empty-state" v-else>
      <image class="empty-icon ic" src="/static/icons/ic/empty.svg" mode="aspectFit"/>
      <text class="empty-text">暂无库存数据</text>
    </view>

    <view class="safe-bottom"></view>
  </view>
</template>

<script setup lang="ts">
import { ref, reactive, computed, onMounted } from 'vue'
import { inventoryApi, type InventoryItem } from '@/api/modules/inventory'
import { businessSettingsState, formatQuantityNumber } from '@/utils/business-settings'
function fmtQty(v: any): string { return formatQuantityNumber(v, businessSettingsState) }
import { useFormValidation, type Rules } from '@/composables/useFormValidation'

// 搜索表单三件套：ref + :model + :rules
const formRef = ref<any>(null)
const searchForm = reactive({
  keyword: '',
})

const searchRules: Rules = {
  keyword: [
    { minLength: 1, message: '输入至少1个字符', required: false },
  ],
}

const { errors, validate, clearError } = useFormValidation(searchForm, searchRules)

const list = ref<InventoryItem[]>([])
const loading = ref(false)

const totalSku = computed(() => list.value.length)
const warnCount = computed(() => list.value.filter((item) => item.status === 'warning' || item.status === 'shortage' || item.status === 'danger').length)
const normalCount = computed(() => list.value.filter((item) => item.status === 'normal').length)

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) {
    uni.navigateBack()
  } else {
    uni.reLaunch({ url: '/pages/functions/functions' })
  }
}

function goto(path: string) {
  uni.navigateTo({ url: path })
}

const outboundMenuOpen = ref(false)

function onOutboundTap() {
  outboundMenuOpen.value = !outboundMenuOpen.value
}

function onSearch() {
  loadInventory()
}

function clearSearch() {
  searchForm.keyword = ''
  loadInventory()
}

function getStockClass(item: InventoryItem): string {
  if (item.status === 'danger') return 'stock-value--danger'
  if (item.status === 'warning') return 'stock-value--warning'
  return 'stock-value--normal'
}

function getBarClass(item: InventoryItem): string {
  if (item.status === 'danger' || item.status === 'shortage') return 'bar-fill--danger'
  if (item.status === 'warning') return 'bar-fill--warning'
  return 'bar-fill--normal'
}

function getStatusText(item: InventoryItem): string {
  if (item.status === 'danger' || item.status === 'shortage') return '已缺货'
  if (item.status === 'warning') return '低库存'
  return item.statusText || '正常'
}

function getBarWidth(item: InventoryItem): string {
  const maxStock = Math.max(item.safetyStock * 2, item.stock, 1)
  const ratio = Math.min(item.stock / maxStock, 1)
  return (ratio * 100).toFixed(0) + '%'
}

async function loadInventory() {
  loading.value = true
  try {
    const result = await inventoryApi.list({
      keyword: searchForm.keyword || undefined,
      page: 1,
      pageSize: 100
    })
    list.value = result.list
  } catch (err) {
    console.error('加载库存失败:', err)
  } finally {
    loading.value = false
  }
}

onMounted(() => {
  loadInventory()
})
</script>

<style lang="scss" scoped>
.inventory-page {
  min-height: 100vh;
  background: transparent;}

/* 页头 */
.inv-hd {
  display: flex;
  align-items: center;
  gap: $uni-spacing-sm;
  padding: $uni-spacing-base $uni-spacing-lg $uni-spacing-xs;
  padding-top: calc(24rpx + var(--safe-top));
  background: $uni-bg-color;
}

.header-back {
  width: 64rpx;
  height: 64rpx;
  border-radius: 50%;
  background: $uni-bg-color-page;
  display: flex;
  align-items: center;
  justify-content: center;
}

.header-back-icon {
  font-size: $zx-font-headline;
  color: $uni-gray-600;
  line-height: 1;
  margin-top: -4rpx;
}

.header-title {
  font-size: $zx-font-title;
  font-weight: 700;
  color: $uni-text-color;
}

/* 统计 */
.inv-stats {
  display: flex;
  gap: $uni-spacing-md;
  margin: $uni-spacing-base $uni-spacing-base 0;
}

.inv-stat {
  flex: 1;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-base;
  padding: $uni-spacing-base $uni-spacing-sm;
  text-align: center;
  box-shadow: $uni-shadow-card;
  border: 1rpx solid $zx-black-30;
}

.is-val {
  display: block;
  font-size: $zx-font-title;
  font-weight: 800;
  color: $uni-text-color;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.inv-stat--warn .is-val {
  color: $uni-color-error;
}

.is-label {
  display: block;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
  margin-top: $uni-spacing-xs;
}

/* 快捷操作 */
.inv-actions {
  display: flex;
  gap: $uni-spacing-md;
  margin: $uni-spacing-base $uni-spacing-base 0;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-base;
  padding: $uni-spacing-base $uni-spacing-sm;
  box-shadow: $uni-shadow-card;
  border: 1rpx solid $zx-black-30;
}

.inv-act {
  position: relative;
  flex: 1;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: $uni-spacing-sm;
}

.inv-act:active {
  transform: scale(0.94);
}

.inv-outbound-menu {
  display: flex;
  gap: $uni-spacing-sm;
  margin: $uni-spacing-sm $uni-spacing-base 0;
  padding: $uni-spacing-sm;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-base;
  box-shadow: $uni-shadow-card-sm;
}
.inv-outbound-item {
  flex: 1;
  height: 64rpx;
  border-radius: 32rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-caption;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
}
.inv-outbound-item--ghost {
  background: $uni-bg-color-page;
  color: $uni-gray-500;
}

.inv-act-ico {
  width: 80rpx;
  height: 80rpx;
  border-radius: $uni-border-radius-sm;
  background: $uni-color-primary-soft;
  display: flex;
  align-items: center;
  justify-content: center;
}

.inv-act-icon {
  width: 40rpx;
  height: 40rpx;
}

.inv-act-label {
  font-size: $zx-font-caption;
  color: $uni-gray-600;
  font-weight: 600;
}

.inv-act-badge {
  position: absolute;
  top: -4rpx;
  right: 30rpx;
  min-width: 30rpx;
  height: 30rpx;
  padding: 0 8rpx;
  border-radius: 15rpx;
  background: $uni-color-error;
  color: $uni-text-color-inverse;
  font-size: $zx-font-micro;
  line-height: 30rpx;
  text-align: center;
  font-weight: 600;
}

/* 分区标题（原稿 section-title 风格） */
.section-title {
  display: flex;
  align-items: center;
  gap: $uni-spacing-sm;
  margin: $uni-spacing-lg $uni-spacing-lg $uni-spacing-xs;
}

.st-text {
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color;
}

.st-count {
  min-width: 32rpx;
  height: 32rpx;
  padding: 0 $uni-spacing-xs;
  border-radius: $uni-border-radius-xs;
  background: $uni-color-error;
  color: $uni-text-color-inverse;
  font-size: $zx-font-micro;
  line-height: 32rpx;
  text-align: center;
  font-weight: 600;
}

.st-sub {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
  font-weight: 400;
}


.search-bar {
  padding: 16rpx 24rpx;
  background: $uni-bg-color;
  margin-top: 12rpx;
}

.search-input-wrap {
  display: flex;
  align-items: center;
  height: 72rpx;
  background: $uni-bg-color-page;
  border-radius: 36rpx;
  padding: 0 24rpx;
}

.search-icon {
  font-size: $zx-font-subtitle;
  color: $uni-gray-400;
  margin-right: 12rpx;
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
  font-size: $zx-font-subtitle;
  color: $uni-gray-300;
  padding: 4rpx;
}

/* 库存列表 */
.inventory-list {
  padding: $uni-spacing-sm $uni-spacing-lg;
}

.inventory-card {
  display: flex;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  padding: $uni-spacing-md;
  margin-bottom: $uni-spacing-md;
  box-shadow: 0 2rpx 12rpx $zx-black-40;
}

.card-left {
  margin-right: $uni-spacing-md;
  flex-shrink: 0;
}

.product-image-wrap {
  width: 120rpx;
  height: 120rpx;
  border-radius: $uni-border-radius-xs;
  overflow: hidden;
  background: $uni-bg-color-page;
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
  background: linear-gradient(135deg, $uni-color-primary-soft, $uni-color-primary-soft);
}

.placeholder-icon {
  font-size: $zx-font-display;
  color: $uni-gray-300;
}

.card-right {
  flex: 1;
}

.product-header {
  display: flex;
  justify-content: space-between;
  align-items: flex-start;
  gap: 16rpx;
  margin-bottom: 16rpx;
}

.product-title-wrap {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.product-name {
  font-size: $zx-font-subtitle;
  font-weight: 600;
  color: $uni-text-color;
  line-height: 1.35;
  word-break: break-all;
}

.product-meta {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
  line-height: 1.3;
}

.stock-status {
  padding: 4rpx 14rpx;
  border-radius: 8rpx;
  font-size: $zx-font-caption;
  flex-shrink: 0;
}

.status-normal { background: $uni-color-success-soft; }
.status-normal .status-text { color: $uni-color-success; }

.status-warning,
.status-shortage { background: $uni-color-warning-soft; }
.status-warning .status-text,
.status-shortage .status-text { color: $uni-color-warning; }

.status-danger { background: $uni-color-error-soft; }
.status-danger .status-text { color: $uni-color-error; }

.stock-info {
  display: flex;
  gap: 16rpx;
  margin-bottom: $uni-spacing-sm;
}

.stock-cell {
  flex: 1;
  min-width: 0;
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  gap: 8rpx;
  padding: 12rpx 14rpx;
  background: $uni-bg-color-page;
  border-radius: $uni-border-radius-xs;
}

.stock-label {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
  white-space: nowrap;
}

.stock-value-wrap {
  display: flex;
  align-items: baseline;
  gap: 4rpx;
  min-width: 0;
}

.stock-value {
  font-size: $zx-font-subtitle;
  font-weight: 700;
  line-height: 1;
}

.stock-value--normal { color: $uni-color-success; }
.stock-value--warning { color: $uni-color-warning; }
.stock-value--danger { color: $uni-color-error; }
.stock-value--safe { color: $uni-color-primary; }

.stock-unit {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

/* 库存进度条 */
.stock-bar {
  margin-top: 4rpx;
}

.stock-bar-bg {
  height: 10rpx;
  background: $uni-gray-100;
  border-radius: 5rpx;
  overflow: hidden;
}

.stock-bar-fill {
  height: 100%;
  border-radius: 5rpx;
  transition: width 0.3s;
}

.bar-fill--normal { background: linear-gradient(90deg, $uni-color-success, $uni-color-success); }
.bar-fill--warning { background: linear-gradient(90deg, $uni-color-warning, $uni-color-warning); }
.bar-fill--danger { background: linear-gradient(90deg, $uni-color-error, $uni-color-error); }

/* 空状态 */
.empty-state {
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 200rpx 0;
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

.safe-bottom {
  height: env(safe-area-inset-bottom);
}
</style>
