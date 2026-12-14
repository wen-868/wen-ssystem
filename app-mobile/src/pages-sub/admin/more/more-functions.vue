<template>
  <view class="more-page">
    <!-- 页头 -->
    <page-header title="全部功能" @back="goBack" />

    <!-- 权限信息加载失败明示（S3-136-F1：不再静默回退全量） -->
    <view
      class="mf-banner"
      :style="{ background: AI_WARNING_SOFT, borderColor: AI_WARNING }"
      v-if="menuStore.bannerText"
    >
      <text class="mf-banner-text">{{ menuStore.bannerText }}</text>
      <text class="mf-banner-retry" :style="{ color: AI_WARNING }" v-if="menuStore.showRetry" @tap="retryMenus">重试</text>
            <text class="mf-banner-close" @tap="menuStore.dismissBanner()">×</text>
    </view>

    <!-- 高频功能 -->
    <view class="mf-section">
      <text class="mf-section-title">高频功能</text>
      <view class="mf-grid">
        <view class="mf-grid-item" v-for="(item, idx) in roleHotActions" :key="item.code" @tap="goto(item.path)">
          <view class="mf-ico" :style="{ background: itemBg(item, idx), color: itemColor(item, idx) }">
            <image v-if="item.icon.startsWith('/static')" class="mf-ico-img" :src="item.icon" mode="aspectFit" />
            <text v-else class="mf-ico-text">{{ item.icon }}</text>
          </view>
          <text class="mf-label">{{ item.label }}</text>
        </view>
      </view>
    </view>

    <!-- 数据与工具 -->
    <view class="mf-section">
      <text class="mf-section-title">数据 · 工具</text>
      <view class="mf-list">
        <view class="mf-list-item" v-for="(item, idx) in roleDataTools" :key="item.code" @tap="goto(item.path)">
          <view class="mf-li-ico" :style="{ background: itemBg(item, idx), color: itemColor(item, idx) }">
            <image v-if="item.icon.startsWith('/static')" class="mf-li-ico-img" :src="item.icon" mode="aspectFit" />
            <text v-else class="mf-li-ico-text">{{ item.icon }}</text>
          </view>
          <view class="mf-li-body">
            <text class="mf-li-title">{{ item.label }}</text>
            <text class="mf-li-desc">{{ item.sub }}</text>
          </view>
          <text class="mf-li-arrow">›</text>
        </view>
      </view>
    </view>

    <!-- 全部功能（数据驱动，按模块分组） -->
    <view class="mf-section" v-for="g in filteredGroups" :key="g.id">
      <text class="mf-section-title">{{ g.title }}</text>
      <view class="mf-list">
        <view class="mf-list-item" v-for="(item, idx) in g.items" :key="item.code" @tap="goto(item.path)">
          <view class="mf-li-ico" :style="{ background: itemBg(item, idx), color: itemColor(item, idx) }">
            <image v-if="item.icon.startsWith('/static')" class="mf-li-ico-img" :src="item.icon" mode="aspectFit" />
            <text v-else class="mf-li-ico-text">{{ item.icon }}</text>
          </view>
          <view class="mf-li-body">
            <text class="mf-li-title">{{ item.label }}</text>
            <text class="mf-li-desc" v-if="item.sub">{{ item.sub }}</text>
          </view>
          <text class="mf-li-arrow">›</text>
        </view>
      </view>
    </view>

    <view class="safe-bottom"></view>
  </view>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { onShow } from '@dcloudio/uni-app'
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
import {
  AI_BG_SOFT,
  AI_TAB_ACTIVE,
  AI_SUCCESS,
  AI_SUCCESS_SOFT,
  AI_WARNING,
  AI_WARNING_SOFT,
  AI_DANGER,
  AI_DANGER_SOFT,
} from '@/constants/colors'

/**
 * 岗位可见性：共用 stores/menu.ts（functions.vue 与 more-functions.vue 同一份，不再各拉一次）；
 * 判定口径见 config/function-menu.ts 的 isPageVisible（兼容态：code 精确命中 + 前缀回落）
 */
const menuStore = useMenuStore()
const allowedVisibility = computed(() => menuStore.visibility)
/**
 * 入口权限门（S3-230）：菜单 code 之外的第二道闸（该页写端点用的码，我持有吗）。
 * 口径与 functions.vue 一致（同一份注册表 config/permission-gates.ts）。
 */
const { permissions: userPermissions } = usePermissionGate()
const roleHotActions = computed(() =>
  filterItemsByPermissionGate(filterItemsByCodes(hotActions, allowedVisibility.value), userPermissions.value)
)
const roleDataTools = computed(() =>
  filterItemsByPermissionGate(filterItemsByCodes(dataTools, allowedVisibility.value), userPermissions.value)
)
const filteredGroups = computed(() =>
  filterGroupsByPermissionGate(filterGroupsByCodes(allowedVisibility.value), userPermissions.value)
)

/** 图标配色：按序循环蓝/绿/橙/红软底（沿用原稿观感） */
const PALETTE = [
  { bg: AI_BG_SOFT, color: AI_TAB_ACTIVE },
  { bg: AI_SUCCESS_SOFT, color: AI_SUCCESS },
  { bg: AI_WARNING_SOFT, color: AI_WARNING },
  { bg: AI_DANGER_SOFT, color: AI_DANGER },
]
function itemBg(_item: FunctionItem, idx: number) {
  return PALETTE[idx % PALETTE.length].bg
}
function itemColor(_item: FunctionItem, idx: number) {
  return PALETTE[idx % PALETTE.length].color
}

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) {
    uni.navigateBack()
  } else {
    uni.reLaunch({ url: '/pages/functions/functions' })
  }
}

function goto(path: string) {
  if (path) {
    uni.navigateTo({ url: path })
  }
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
.more-page {
  min-height: 100vh;
  background: transparent;padding-bottom: calc(40rpx + env(safe-area-inset-bottom));
}

/* 页头 */
.mf-hd {
  display: flex;
  align-items: center;
  gap: $uni-spacing-sm;
  padding: $uni-spacing-base $uni-spacing-lg $uni-spacing-xs;
  padding-top: calc($uni-spacing-base + var(--safe-top));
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

/* 区块 */
.mf-section {
  margin: $uni-spacing-lg $uni-spacing-base 0;
}

/* 权限信息加载失败明示条（S3-136-F1：失败不再静默回退全量） */
.mf-banner {
  display: flex;
  align-items: center;
  gap: 16rpx;
  margin: $uni-spacing-base $uni-spacing-base 0;
  padding: 16rpx 24rpx;
  border: 1rpx solid $zx-black-30;
  border-radius: $uni-border-radius-base;
}

.mf-banner-text {
  flex: 1;
  font-size: $zx-font-caption;
  line-height: 1.4;
}

.mf-banner-retry {
  flex-shrink: 0;
  font-size: $zx-font-caption;
  font-weight: 600;
}

/* × 关闭：dismissBanner() 只置会话内存态 noticeDismissed，不写持久存储（下次 ③ 态重现） */
.mf-banner-close {
  flex-shrink: 0;
  padding: 0 4rpx;
  font-size: $zx-font-subtitle;
  line-height: 1;
  color: $uni-text-color-grey;
}

.mf-section-title {
  display: block;
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-gray-400;
  padding: 0 $uni-spacing-xs $uni-spacing-sm;
  letter-spacing: 1rpx;
}

/* 高频宫格 */
.mf-grid {
  display: grid;
  grid-template-columns: repeat(4, 1fr);
  background: $uni-bg-color;
  border-radius: $uni-border-radius-base;
  padding: $uni-spacing-base $uni-spacing-sm;
  box-shadow: $uni-shadow-card;
  border: 1rpx solid $zx-black-30;
}

.mf-grid-item {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: $uni-spacing-sm;
  padding: $uni-spacing-md 0;
}

.mf-grid-item:active {
  transform: scale(0.94);
}

.mf-ico {
  width: 80rpx;
  height: 80rpx;
  border-radius: $uni-border-radius-sm;
  display: flex;
  align-items: center;
  justify-content: center;
}

.mf-ico-text {
  font-size: $zx-font-subtitle;
  font-weight: 700;
}

.mf-ico-img {
  width: 48rpx;
  height: 48rpx;
}

.mf-label {
  font-size: $zx-font-caption;
  color: $uni-gray-600;
  font-weight: 500;
}

/* 数据工具列表 */
.mf-list {
  background: $uni-bg-color;
  border-radius: $uni-border-radius-base;
  overflow: hidden;
  box-shadow: $uni-shadow-card;
  border: 1rpx solid $zx-black-30;
}

.mf-list-item {
  display: flex;
  align-items: center;
  padding: $uni-spacing-base $uni-spacing-base;
  gap: $uni-spacing-base;
  border-bottom: 1rpx solid $zx-black-40;
}

.mf-list-item:last-child {
  border-bottom: none;
}

.mf-list-item:active {
  background: $uni-bg-color-grey;
}

.mf-li-ico {
  width: 72rpx;
  height: 72rpx;
  border-radius: $uni-border-radius-sm;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.mf-li-ico-text {
  font-size: $zx-font-body;
  font-weight: 700;
}

.mf-li-ico-img {
  width: 40rpx;
  height: 40rpx;
}

.mf-li-body {
  flex: 1;
  min-width: 0;
}

.mf-li-title {
  display: block;
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
}

.mf-li-desc {
  display: block;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
  margin-top: 6rpx;
}

.mf-li-arrow {
  font-size: $zx-font-subtitle;
  color: $uni-gray-300;
}

.safe-bottom {
  height: env(safe-area-inset-bottom);
}
</style>
