<template>
  <view class="func-page" :class="{ 'func-page--sorting': isSorting }" @touchmove="onPageTouchMove">
    <!-- 顶部标题栏（与子页面统一：page-header 组件，主 tab 页无返回键） -->
    <page-header title="功能" :show-back="hybridRequested" @back="goBack" />
    <!-- 搜索栏（UI1.2 打磨：头部区块删除，safe-area 移至顶部） -->
    <view class="func-search">
      <view class="search-bar">
        <image class="search-icon" src="/static/icons/sc-search.svg" mode="aspectFit" />
        <input class="search-input" v-model="keyword" placeholder="搜索功能、订单、客户" placeholder-class="search-placeholder" @confirm="doSearch" />
      </view>
    </view>

    <!-- 权限信息加载失败明示（S3-136-F1：不再静默回退全量） -->
    <view
      class="func-banner"
      :style="{ background: AI_WARNING_SOFT, borderColor: AI_WARNING }"
      v-if="menuStore.bannerText"
    >
      <text class="func-banner-text">{{ menuStore.bannerText }}</text>
      <text class="func-banner-retry" :style="{ color: AI_WARNING }" v-if="menuStore.showRetry" @tap="retryMenus">重试</text>
      <text class="func-banner-close" @tap="menuStore.dismissBanner()">×</text>
    </view>

    <view class="func-sections">
    <!-- 快捷入口（从经营页移入，置顶；长按卡片可拖动排序） -->
    <view
      class="func-quick"
      :class="{ 'func-card--dragging': isDragging('quick') }"
      :style="{ order: cardOrder('quick') }"
      data-card-key="quick"
      @touchstart="onCardTouchStart('quick', $event)"
      @touchmove="onCardTouchMove($event)"
      @touchend="onCardTouchEnd"
      @touchcancel="onCardTouchEnd"
    >
      <view class="func-quick-head">
        <view class="func-quick-bar"></view>
        <text class="func-quick-title">开单入口</text>
      </view>
      <view class="hq-row">
        <view
          class="hq-item"
          v-for="entry in visibleQuickEntries"
          :key="entry.label"
          @tap="goto(entry.path, $event)"
        >
          <view class="hq-ico">
            <image class="hq-ico-img" :src="entry.icon" mode="aspectFit" />
          </view>
          <text class="hq-label">{{ entry.label }}</text>
        </view>
      </view>
      </view>

    <!-- 高频宫格（真实搜索过滤） -->
    <view
      class="func-grid"
      :class="{ 'func-card--dragging': isDragging('hot') }"
      v-if="filteredHotActions.length > 0"
      :style="{ order: cardOrder('hot') }"
      data-card-key="hot"
      @touchstart="onCardTouchStart('hot', $event)"
      @touchmove="onCardTouchMove($event)"
      @touchend="onCardTouchEnd"
      @touchcancel="onCardTouchEnd"
    >
      <view class="func-grid-head">
        <view class="func-quick-bar"></view>
        <text class="func-quick-title">高频功能</text>
      </view>
      <view class="func-grid-item" v-for="item in filteredHotActions" :key="item.label" @tap="goto(item.path, $event)">
        <view class="fg-ico" :style="{ background: itemBg(item) }">
          <image v-if="item.icon.startsWith('/static')" class="fg-ico-img" :src="item.icon" mode="aspectFit" />
          <text v-else class="fg-ico-text">{{ item.icon }}</text>
        </view>
        <text class="fg-label">{{ item.label }}</text>
      </view>
    </view>

    <!-- 搜索无结果空态 -->
    <view class="func-empty" v-if="keyword && !hasResults">
      <text class="func-empty-text">未找到「{{ keyword }}」相关功能</text>
    </view>

    <!-- 数据工具 -->
    <view
      class="func-section"
      :class="{ 'func-card--dragging': isDragging('tools') }"
      v-if="filteredDataTools.length > 0"
      :style="{ order: cardOrder('tools') }"
      data-card-key="tools"
      @touchstart="onCardTouchStart('tools', $event)"
      @touchmove="onCardTouchMove($event)"
      @touchend="onCardTouchEnd"
      @touchcancel="onCardTouchEnd"
    >
      <text class="func-section-title">数据 · 工具</text>
      <view class="func-tile-grid">
        <view class="func-tile" v-for="(item, idx) in filteredDataTools" :key="item.code" @tap="goto(item.path, $event)">
          <view class="ft-ico" :style="{ background: itemBg(item, idx), color: itemColor(item, idx) }">
            <image class="ft-ico-img" :src="item.icon" mode="aspectFit" />
          </view>
          <text class="ft-label">{{ item.label }}</text>
        </view>
      </view>
    </view>

    <!-- 全部功能（数据驱动，自动排列系统全部功能） -->
    <view
      class="func-section"
      :class="{ 'func-card--dragging': isDragging('groups') }"
      v-if="filteredGroups.length > 0"
      :style="{ order: cardOrder('groups') }"
      data-card-key="groups"
      @touchstart="onCardTouchStart('groups', $event)"
      @touchmove="onCardTouchMove($event)"
      @touchend="onCardTouchEnd"
      @touchcancel="onCardTouchEnd"
    >
      <view class="func-group" v-for="g in filteredGroups" :key="g.id">
        <text class="func-group-title">{{ g.title }}</text>
        <view class="func-tile-grid">
          <view class="func-tile" v-for="item in g.items" :key="item.code" @tap="goto(item.path, $event)">
            <view class="ft-ico" :style="{ background: itemBg(item), color: itemColor(item) }">
              <image class="ft-ico-img" :src="item.icon" mode="aspectFit" />
            </view>
            <text class="ft-label">{{ item.label }}</text>
          </view>
        </view>
      </view>
    </view>

    </view>

    <view class="safe-bottom"></view>
    <app-tab-bar v-if="!hybridRequested" :current="'functions'" />
  </view>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue'
import { onShow } from '@dcloudio/uni-app'
import AppTabBar from '@/components/app-tab-bar.vue'
import {
  hotActions,
  dataTools,
  filterGroupsByPermissionGate,
  filterGroupsByCodes,
  filterItemsByPermissionGate,
  filterItemsByCodes,
  type FunctionItem,
} from '@/config/function-menu'
import { useMenuStore } from '@/stores/menu'
import { usePermissionGate } from '@/composables/usePermissionGate'
import { useLongPressSort } from '@/composables/useLongPressSort'
import { revealFromElement } from '@/motion'
import { hybridCall, isHybridActive, isHybridRequested } from '@/utils/hybrid-runtime'
import { AI_BG_SOFT, AI_TAB_ACTIVE, AI_WARNING, AI_WARNING_SOFT } from '@/constants/colors'

const keyword = ref('')
const hybridRequested = isHybridRequested()

/** 混合容器内「功能」是原生壳上推入的长尾页：保留返回，不再渲染第二套 H5 底部 Tab。 */
async function goBack() {
  if (isHybridActive()) {
    try {
      await hybridCall('navigation', 'back', {})
    } catch {
      /* 原生未响应时不误跳 H5 页面 */
    }
    return
  }
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.switchTab({ url: '/pages/home/home' })
}
/**
 * 岗位可见性：共用 stores/menu.ts（functions.vue 与 more-functions.vue 同一份，不再各拉一次）；
 * 判定口径见 config/function-menu.ts 的 isPageVisible（兼容态：code 精确命中 + 前缀回落）
 */
const menuStore = useMenuStore()
const allowedVisibility = computed(() => menuStore.visibility)
/**
 * 入口权限门（S3-230）：菜单 code 之外的第二道闸（该页写端点用的码，我持有吗）。
 * 两道都过才显示 —— 只过菜单闸时，岗位进得去、点写按钮 403（B 类根因）。
 */
const { permissions: userPermissions, canEntry, canAnyEntry } = usePermissionGate()

interface QuickEntry {
  label: string
  icon: string
  path: string
  visible: () => boolean
}

/** 快捷入口：4 个分组页，每组页内用两个标签承载两张单据 */
const quickEntries: QuickEntry[] = [
  {
    label: '销售开单',
    icon: '/static/icons/fn-open.svg',
    path: '/pages/sales/sales-create',
    visible: () => canAnyEntry(['sale-create-hold', 'sale-receipt-sub']),
  },
  {
    label: '采购开单',
    icon: '/static/icons/fn-purchase-order.svg',
    path: '/pages/sales/purchase-create',
    visible: () => canAnyEntry(['purchase-sub-order', 'purchase-sub-inbound']),
  },
  {
    label: '收付款',
    icon: '/static/icons/hp-payment.svg',
    path: '/pages/sales/settlement',
    visible: () => canAnyEntry(['sale-receipt-sub', 'purchase-sub-payment']),
  },
  {
    label: '退货单',
    icon: '/static/icons/fn-order.svg',
    path: '/pages/sales/returns',
    visible: () => canAnyEntry(['purchase-sub-return']) || canEntry('sale-create-hold'),
  },
]
const visibleQuickEntries = computed(() => quickEntries.filter((entry) => entry.visible()))

// 长按卡片直接拖动排序，松手自动保存；不增加独立设置入口
const {
  isSorting,
  cardOrder,
  isDragging,
  onCardTouchStart,
  onCardTouchMove,
  onCardTouchEnd,
  onCardMouseDown,
  onPageTouchMove,
} = useLongPressSort('functions')
/** 按岗位（菜单 code）+ 权限门过滤后的高频 / 数据工具 */
const roleHotActions = computed(() =>
  filterItemsByPermissionGate(filterItemsByCodes(hotActions, allowedVisibility.value), userPermissions.value)
)
const roleDataTools = computed(() =>
  filterItemsByPermissionGate(filterItemsByCodes(dataTools, allowedVisibility.value), userPermissions.value)
)

const goto = (path: string, event?: Event) => revealFromElement(path, event, '.func-tile, .func-grid-item, .hq-item')

/** 真实搜索：按关键词过滤宫格与工具列表，无匹配显示空态 */
const filteredHotActions = computed(() => {
  const k = keyword.value.trim().toLowerCase()
  if (!k) return roleHotActions.value
  return roleHotActions.value.filter((a) => a.label.toLowerCase().includes(k))
})

const filteredDataTools = computed(() => {
  const k = keyword.value.trim().toLowerCase()
  if (!k) return roleDataTools.value
  return roleDataTools.value.filter(
    (a) => a.label.toLowerCase().includes(k) || a.sub!.toLowerCase().includes(k)
  )
})

const filteredGroups = computed(() => {
  // 排除 tool 项：「数据 · 工具」区块已单独展示（R96-07 去重复排列），避免同一功能两处出现
  const hotCodes = new Set(roleHotActions.value.map((item) => item.code))
  const quickPaths = new Set(visibleQuickEntries.value.map((entry) => entry.path))
  // 快捷入口「采购开单」已覆盖：采购订单、采购入库
  const quickCoveredCodes = new Set(['purchase:order', 'purchase:inbound'])
  const base = filterGroupsByPermissionGate(
    filterGroupsByCodes(allowedVisibility.value, false),
    userPermissions.value
  )
    .map((g) => ({
      ...g,
      // 高频宫格、快捷入口已展示的入口不再在「更多功能」重复出现
      items: g.items.filter((it) => !it.tool && !hotCodes.has(it.code) && !quickPaths.has(it.path) && !quickCoveredCodes.has(it.code)),
    }))
    .filter((g) => g.items.length > 0)
  const k = keyword.value.trim().toLowerCase()
  if (!k) return base
  return base
    .map((g) => ({
      ...g,
      items: g.items.filter(
        (it) => it.label.toLowerCase().includes(k) || (it.sub || '').toLowerCase().includes(k)
      ),
    }))
    .filter((g) => g.items.length > 0)
})

const hasResults = computed(
  () =>
    filteredHotActions.value.length > 0 ||
    filteredDataTools.value.length > 0 ||
    filteredGroups.value.length > 0
)

/** 宫格/列表图标配色（沿用原稿：蓝底浅蓝） */
function itemBg(_item: FunctionItem, _idx?: number) {
  return AI_BG_SOFT
}
function itemColor(_item: FunctionItem, _idx?: number) {
  return AI_TAB_ACTIVE
}

function doSearch() {
  // 确认搜索：结果由 computed 实时渲染，无需额外处理
}

/** 权限信息加载失败时的重试 */
function retryMenus() {
  menuStore.refresh()
}

onShow(() => {
  // 共用 store：会话内只拉一次；失败回退由 store 负责（缓存集 / 失败关闭 + 明示）
  menuStore.ensureLoaded()
})
</script>

<style lang="scss" scoped>
/* R96-01: 已删除冗余的 @import '@/uni.scss' —— uni-app 会自动把 uni.scss 全文注入每个 scss 文件 */

.func-page {
  min-height: 100vh;
  background: transparent;
  padding-bottom: calc(136rpx + env(safe-area-inset-bottom));
}

/* 搜索栏（顶部承接状态栏 safe-area） */
.func-search {
  padding: 24rpx 28rpx 20rpx;
}

.search-bar {
  display: flex;
  align-items: center;
  height: 80rpx;
  background: $uni-bg-color;
  border: 1rpx solid $zx-black-60;
  border-radius: $uni-border-radius-pill;
  padding: 0 28rpx;
  gap: 16rpx;
  box-shadow: 0 2rpx 8rpx $zx-black-30;
}

.search-icon {
  width: 32rpx;
  height: 32rpx;
  flex-shrink: 0;
}

.search-input {
  flex: 1;
  font-size: $zx-font-body;
  color: $uni-text-color;
}

.search-placeholder {
  color: $uni-gray-400;
}

/* 权限信息加载失败明示条（S3-136-F1：失败不再静默回退全量） */
.func-banner {
  display: flex;
  align-items: center;
  gap: 16rpx;
  margin: 0 $uni-spacing-base 8rpx;
  padding: 16rpx 24rpx;
  border: 1rpx solid $zx-black-30;
  border-radius: $uni-border-radius-base;
}

.func-banner-text {
  flex: 1;
  font-size: $zx-font-caption;
  line-height: 1.4;
}

.func-banner-retry {
  flex-shrink: 0;
  font-size: $zx-font-caption;
  font-weight: 600;
}

/* × 关闭：dismissBanner() 只置会话内存态 noticeDismissed，不写持久存储（下次 ③ 态重现） */
.func-banner-close {
  flex-shrink: 0;
  padding: 0 4rpx;
  font-size: $zx-font-subtitle;
  line-height: 1;
  color: $uni-text-color-grey;
}

/* 高频宫格 */
/* 卡片排序容器：顺序由全局卡片排列设置驱动 */
.func-sections {
  display: flex;
  flex-direction: column;
  gap: 24rpx;
  padding-top: 24rpx;
}

.func-page--sorting {
  overflow: hidden;
}

/* 长按进入拖动时的卡片反馈 */
.func-card--dragging {
  position: relative;
  z-index: 2;
  outline: 2rpx solid $uni-color-primary;
  outline-offset: -2rpx;
  transform: scale(0.99);
  opacity: 0.94;
}

/* 快捷入口（从经营页移入，功能页置顶卡片） */
.func-quick {
  margin: 0 $uni-spacing-base;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  padding: 36rpx $uni-spacing-lg $uni-spacing-sm;
  box-shadow: $uni-shadow-card;
  border: 1rpx solid $zx-black-30;
}

.func-quick-head {
  display: flex;
  align-items: center;
  gap: 14rpx;
  margin-bottom: $uni-spacing-base;
}

.func-quick-bar {
  width: 8rpx;
  height: 28rpx;
  border-radius: 4rpx;
  background: $uni-color-primary;
}

.func-quick-title {
  font-size: $zx-font-body;
  font-weight: 600;
  line-height: 1.35;
  color: $uni-text-color;
  letter-spacing: 0;
}

.hq-row {
  display: grid;
  grid-template-columns: repeat(4, 1fr);
  gap: $uni-spacing-xs;
}

.hq-item {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: $uni-spacing-sm;
  padding: $uni-spacing-sm $uni-spacing-xs $uni-spacing-md;
  border-radius: $uni-border-radius-sm;
}

.hq-item:active {
  background: $zx-black-30;
}

.hq-ico {
  width: 76rpx;
  height: 76rpx;
  display: flex;
  align-items: center;
  justify-content: center;
}

.hq-ico-img {
  width: 44rpx;
  height: 44rpx;
}

.hq-label {
  font-size: $zx-font-caption;
  color: $uni-text-color;
  font-weight: $zx-info-weight;
  line-height: 1.35;
}

.func-grid {
  margin: 0 $uni-spacing-base;
  display: grid;
  grid-template-columns: repeat(4, 1fr);
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  padding: 40rpx $uni-spacing-md;
  box-shadow: $uni-shadow-card;
  border: 1rpx solid $zx-black-30;
}

.func-grid-head {
  grid-column: 1 / -1;
  display: flex;
  align-items: center;
  gap: 14rpx;
  margin-bottom: 8rpx;
}

.func-grid-item {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: $uni-spacing-md;
  padding: $uni-spacing-base 0;
}

.func-grid-item:active {
  transform: scale(0.94);
}

.fg-ico {
  width: 88rpx;
  height: 88rpx;
  border-radius: $uni-border-radius-sm;
  display: flex;
  align-items: center;
  justify-content: center;
}

.fg-ico-img {
  width: 40rpx;
  height: 40rpx;
}

.fg-label {
  font-size: $zx-font-caption;
  color: $uni-text-color;
  font-weight: $zx-info-weight;
  line-height: 1.35;
  text-align: center;
}

/* 搜索无结果空态 */
.func-empty {
  margin: 40rpx $uni-spacing-base 0;
  padding: 80rpx $uni-spacing-base;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-base;
  box-shadow: $uni-shadow-card;
  border: 1rpx solid $zx-black-30;
  text-align: center;
}

.func-empty-text {
  font-size: $zx-font-body;
  color: $uni-gray-500;
}

/* 数据工具 */
.func-section {
  margin: 0 $uni-spacing-base;
}

.func-section-title {
  display: block;
  font-size: $zx-font-body;
  font-weight: 600;
  line-height: 1.35;
  color: $uni-text-color;
  padding: 0 $uni-spacing-xs $uni-spacing-md;
  letter-spacing: 0;
}

.func-tile-grid {
  display: grid;
  grid-template-columns: repeat(4, 1fr);
  gap: 28rpx 8rpx;
  padding: 28rpx $uni-spacing-md;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  box-shadow: $uni-shadow-card;
  border: 1rpx solid $zx-black-30;
}

.func-tile {
  min-width: 0;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 12rpx;
  padding: 6rpx 0;
}

.func-tile:active {
  opacity: 0.7;
}

.ft-ico {
  width: 76rpx;
  height: 76rpx;
  border-radius: $uni-border-radius-base;
  display: flex;
  align-items: center;
  justify-content: center;
}

.ft-ico-img {
  width: 42rpx;
  height: 42rpx;
}

.ft-label {
  width: 100%;
  text-align: center;
  font-size: $zx-font-caption;
  font-weight: $zx-info-weight;
  line-height: 1.35;
  color: $uni-text-color;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.func-group {
  margin-top: 0;
}

.func-group + .func-group {
  margin-top: 24rpx;
}

.func-group-title {
  display: block;
  font-size: $zx-font-body;
  font-weight: 600;
  line-height: 1.35;
  color: $uni-text-color;
  padding: $uni-spacing-sm $uni-spacing-xs $uni-spacing-xs;
}

.func-list {
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  overflow: hidden;
  box-shadow: $uni-shadow-card;
  border: 1rpx solid $zx-black-30;
}

.list-item {
  display: flex;
  align-items: center;
  padding: $uni-spacing-lg 36rpx;
  gap: $uni-spacing-base;
  border-bottom: 1rpx solid $zx-black-30;
}

.list-item:last-child {
  border-bottom: none;
}

.list-item:active {
  background: $uni-bg-color-grey;
}

.li-ico {
  width: 76rpx;
  height: 76rpx;
  border-radius: $uni-border-radius-sm;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.li-ico-img {
  width: 36rpx;
  height: 36rpx;
}

.li-body {
  flex: 1;
  min-width: 0;
}

.li-title {
  display: block;
  font-size: $zx-font-caption;
  font-weight: $zx-info-weight;
  line-height: 1.35;
  color: $uni-text-color;
}

.li-desc {
  display: block;
  font-size: $zx-font-micro;
  line-height: 1.35;
  color: $uni-gray-400;
  margin-top: 6rpx;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.li-arrow {
  font-size: $zx-font-subtitle;
  color: $uni-gray-300;
}

.safe-bottom {
  height: 40rpx;
}
</style>
