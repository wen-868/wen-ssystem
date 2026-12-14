<template>
  <view class="anomaly-page">
    <page-header title="价格异常" @back="goBack" />

    <view class="search-bar">
      <view class="search-input-wrap">
        <image class="search-icon ic" src="/static/icons/ic/search.svg" mode="aspectFit"/>
        <input
          class="search-input"
          v-model="keyword"
          type="text"
          placeholder="搜索商品名称 / 条码"
          placeholder-class="search-placeholder"
          confirm-type="search"
          @confirm="onSearch"
        />
        <image class="search-clear ic" v-if="keyword" @tap="clearSearch" src="/static/icons/ic/clear.svg" mode="aspectFit"/>
      </view>
    </view>

    <view class="type-tabs">
      <view
        v-for="tab in typeTabs"
        :key="tab.value"
        class="type-tab"
        :class="{ 'type-tab--active': activeType === tab.value }"
        @tap="switchType(tab.value)"
      >
        <text class="type-tab-text">{{ tab.label }}</text>
      </view>
    </view>

    <scroll-view class="anomaly-list" scroll-y @scrolltolower="onLoadMore">
      <view class="anomaly-card" v-for="item in list" :key="item.skuId">
        <view class="card-header">
          <view class="header-left">
            <text class="product-name">{{ item.productName }}</text>
            <text class="anomaly-type" :class="item.anomalyType === 'BELOW_COST' ? 'type-below' : 'type-zero'">
              {{ item.anomalyTypeLabel }}
            </text>
          </view>
        </view>
        <view class="card-body">
          <view class="info-row" v-if="item.skuName && item.skuName !== item.productName">
            <text class="info-label">规格名称</text>
            <text class="info-value">{{ item.skuName }}</text>
          </view>
          <view class="info-row">
            <text class="info-label">规格</text>
            <text class="info-value">{{ item.spec || '—' }}</text>
          </view>
          <view class="info-row">
            <text class="info-label">条码</text>
            <text class="info-value">{{ item.barcode || '—' }}</text>
          </view>
          <view class="price-row">
            <view class="price-cell">
              <text class="price-label">成本价</text>
              <text class="price-value">¥{{ fmtAmount(item.costPrice) }}</text>
            </view>
            <view class="price-cell">
              <text class="price-label">零售价</text>
              <text class="price-value" :class="{ 'price-danger': isBelowCost(item.retailPrice, item.costPrice) }">
                ¥{{ fmtAmount(item.retailPrice) }}
              </text>
            </view>
            <view class="price-cell">
              <text class="price-label">门店价</text>
              <text class="price-value">¥{{ fmtAmount(item.storePrice) }}</text>
            </view>
            <view class="price-cell">
              <text class="price-label">小程序价</text>
              <text class="price-value">¥{{ fmtAmount(item.miniappPrice) }}</text>
            </view>
          </view>
        </view>
      </view>

      <view class="load-more" v-if="list.length > 0 && loadingMore">
        <text class="load-more-text">加载中...</text>
      </view>
      <view class="load-more" v-else-if="list.length > 0 && noMore">
        <text class="load-more-text">已加载全部</text>
      </view>
    </scroll-view>

    <view class="empty-state" v-if="!loading && list.length === 0">
      <image class="empty-icon ic" src="/static/icons/ic/empty.svg" mode="aspectFit"/>
      <text class="empty-text">暂无价格异常商品</text>
    </view>

    <view class="safe-bottom"></view>
  </view>
</template>

<script setup lang="ts">
function goBack(){ uni.navigateBack() }

import { ref, onMounted } from 'vue'
import { priceApi } from '@/api/modules/price'
import { fmtAmount } from '@/utils/format'
// 低价标红判定必须走同一归一化口径（QODER-15F1）：原始 API 值直接 `<` 会按字符串字典序误判
import { isBelowCost } from '@/utils/format'

const typeTabs = [
  { label: '全部', value: '' },
  { label: '低于成本', value: 'BELOW_COST' },
  { label: '售价为0', value: 'ZERO_PRICE' },
]

const keyword = ref('')
const activeType = ref('')
const list = ref<any[]>([])
const loading = ref(false)
const loadingMore = ref(false)
const noMore = ref(false)
const page = ref(1)
const pageSize = 20

function onSearch() {
  page.value = 1
  list.value = []
  loadAnomalies()
}

function clearSearch() {
  keyword.value = ''
  onSearch()
}

function switchType(val: string) {
  activeType.value = val
  onSearch()
}

async function loadAnomalies() {
  if (loading.value || loadingMore.value) return
  loading.value = true
  try {
    const result = await priceApi.listAnomalies({
      keyword: keyword.value || undefined,
      anomalyType: activeType.value || undefined,
      page: page.value,
      pageSize,
    })
    const rows = result?.records ?? []
    if (page.value === 1) {
      list.value = rows
    } else {
      list.value = [...list.value, ...rows]
    }
    noMore.value = rows.length < pageSize
  } catch (err) {
    console.error('加载价格异常失败:', err)
    if (page.value === 1) list.value = []
  } finally {
    loading.value = false
    loadingMore.value = false
  }
}

function onLoadMore() {
  if (loading.value || loadingMore.value || noMore.value) return
  loadingMore.value = true
  page.value += 1
  loadAnomalies()
}

onMounted(() => {
  loadAnomalies()
})
</script>

<style lang="scss" scoped>
.anomaly-page {
  min-height: 100vh;
  background: transparent;}
.page-header {
  padding: 24rpx 32rpx;
  padding-top: calc(24rpx + var(--safe-top));
  background: $uni-bg-color;
}
.header-title {
  font-size: $zx-font-title;
  font-weight: 700;
  color: $uni-gray-700;
}
.search-bar {
  padding: 16rpx 24rpx;
  background: $uni-bg-color;
}
.search-input-wrap {
  display: flex;
  align-items: center;
  height: 72rpx;
  background: $uni-bg-color-page;
  border-radius: 36rpx;
  padding: 0 24rpx;
}
.search-icon { font-size: $zx-font-subtitle; color: $uni-gray-400; margin-right: 12rpx; }
.search-input { flex: 1; font-size: $zx-font-body; color: $uni-gray-700; }
.search-placeholder { color: $uni-gray-300; font-size: $zx-font-body; }
.search-clear { font-size: $zx-font-subtitle; color: $uni-gray-300; padding: 4rpx; }
.type-tabs {
  display: flex;
  background: $uni-bg-color;
  padding: 0 24rpx 16rpx;
  gap: 12rpx;
}
.type-tab {
  padding: 10rpx 28rpx;
  border-radius: 28rpx;
  background: $uni-bg-color-page;
}
.type-tab--active { background: $uni-color-primary; }
.type-tab--active .type-tab-text { color: $uni-text-color-inverse; }
.type-tab-text { font-size: $zx-font-caption; color: $uni-gray-500; }
.anomaly-list { padding: $uni-spacing-sm $uni-spacing-lg; height: calc(100vh - 340rpx); }
.anomaly-card {
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  padding: $uni-spacing-base;
  margin-bottom: $uni-spacing-md;
  box-shadow: $uni-shadow-card-sm;
}
.card-header {
  display: flex;
  justify-content: space-between;
  align-items: center;
  margin-bottom: 16rpx;
}
.header-left { display: flex; align-items: center; gap: 12rpx; flex: 1; }
.product-name { font-size: $zx-info-name-font; font-weight: $zx-info-weight; color: $uni-gray-700; flex: 1; }
.anomaly-type { padding: 4rpx $uni-spacing-sm; border-radius: 8rpx; font-size: $zx-info-label-font; font-weight: $zx-info-weight; flex-shrink: 0; }
.type-below { background: $uni-color-error-soft; color: $uni-color-error; }
.type-zero { background: $uni-color-warning-soft; color: $uni-color-warning; }
.card-body { display: flex; flex-direction: column; gap: 10rpx; }
.info-row { display: flex; justify-content: space-between; }
.info-label { font-size: $zx-info-label-font; font-weight: $zx-info-weight; color: $uni-gray-400; }
.info-value { font-size: $zx-info-label-font; font-weight: $zx-info-weight; color: $uni-gray-600; }
.price-row {
  display: flex;
  margin-top: $uni-spacing-sm;
  padding-top: $uni-spacing-sm;
  border-top: 1rpx solid $uni-bg-color-grey;
}
.price-cell { flex: 1; display: flex; flex-direction: column; gap: 6rpx; align-items: center; }
.price-label { font-size: $zx-font-caption; color: $uni-gray-400; }
.price-value { font-size: $zx-font-body; font-weight: 600; color: $uni-gray-700; }
.price-danger { color: $uni-color-error; }
.load-more { padding: $uni-spacing-md 0; text-align: center; }
.load-more-text { font-size: $zx-font-caption; color: $uni-gray-300; }
.empty-state {
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 200rpx 0;
}
.empty-icon { font-size: $zx-icon-lg; color: $uni-gray-200; margin-bottom: $uni-spacing-sm; }
.empty-text { font-size: $zx-font-body; color: $uni-gray-400; }
</style>
