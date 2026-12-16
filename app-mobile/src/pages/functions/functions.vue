<template>
    <view class="func-page">
        <!-- 顶部标题栏（与子页面统一：page-header 组件，主 tab 页无返回键） -->
        <page-header title="功能" :show-back="false" />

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

        <!-- 状态摘要：只反映权限加载与可用开单入口数，不展示任何业务假数据 -->
        <view class="func-summary">
            <text class="func-summary-title">开单入口</text>
            <text class="func-summary-text">{{ summaryText }}</text>
        </view>

        <!-- 按方案收敛为「销售开单 / 采购开单」两入口，按岗位权限过滤 -->
        <view class="func-entries" v-if="!permissionLoading">
            <view
                class="func-entry"
                v-for="entry in visibleEntries"
                :key="entry.code"
                @tap="goto(entry.path, $event)"
            >
                <view class="func-entry-ico">
                    <image class="func-entry-img" :src="entry.icon" mode="aspectFit" />
                </view>
                <view class="func-entry-main">
                    <text class="func-entry-label">{{ entry.label }}</text>
                    <text class="func-entry-sub">{{ entry.sub }}</text>
                </view>
                <text class="func-entry-arrow">›</text>
            </view>
            <view class="func-empty" v-if="visibleEntries.length === 0">
                <text class="func-empty-text">{{ emptyText }}</text>
                <text class="func-empty-retry" v-if="menuStore.showRetry" @tap="retryMenus">重试</text>
            </view>
        </view>
        <view class="func-loading" v-else>
            <text class="func-loading-text">权限加载中…</text>
        </view>

        <view class="safe-bottom"></view>
        <app-tab-bar :current="'functions'" />
    </view>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { onShow } from '@dcloudio/uni-app'
import AppTabBar from '@/components/app-tab-bar.vue'
import { useMenuStore } from '@/stores/menu'
import { usePermissionGate } from '@/composables/usePermissionGate'
import { revealFromElement } from '@/motion'
import { AI_WARNING, AI_WARNING_SOFT } from '@/constants/colors'

interface NativeFunctionEntry {
  code: string
  label: string
  sub: string
  icon: string
  path: string
  visible: () => boolean
}

const menuStore = useMenuStore()
const { canAnyEntry } = usePermissionGate()

/**
 * 五大主页面原生化（MS-MOB-NATIVE-FIVE-PAGES-01）：
 * 功能页只保留「销售开单 / 采购开单」两个主要业务入口；其余能力归入各自业务页/二级入口，
 * 不再在本页暴露搜索、排序、数据工具或后台分组。
 * 权限过滤沿用既有入口码门（canAnyEntry / canEntry），无权限时不展示入口并给出无权限态。
 */
const entries: NativeFunctionEntry[] = [
  {
    code: 'sale:bill',
    label: '销售开单',
    sub: '现场销售开单与收款',
    icon: '/static/icons/fn-open.svg',
    path: '/pages/sales/sales-create',
    visible: () => canAnyEntry(['sale-create-hold', 'sale-receipt-sub']),
  },
  {
    code: 'purchase:order',
    label: '采购开单',
    sub: '向供应商采购开单',
    icon: '/static/icons/fn-purchase-order.svg',
    path: '/pages/sales/purchase-create',
    visible: () => canAnyEntry(['purchase-sub-order', 'purchase-sub-inbound']),
  },
]

const visibleEntries = computed(() => entries.filter((entry) => entry.visible()))
const permissionLoading = computed(() => menuStore.status === 'idle')
const summaryText = computed(() =>
  permissionLoading.value
    ? '权限加载中…'
    : `当前可用开单入口 ${visibleEntries.value.length} / ${entries.length}`
)
const emptyText = computed(() =>
  menuStore.status === 'firstfail' || menuStore.status === 'stale'
    ? '权限信息未取到，暂时无法确认开单权限，请点击重试'
    : '当前岗位暂无开单入口权限，请联系管理员授权'
)
const goto = (path: string, event?: Event) => revealFromElement(path, event, '.func-entry')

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
/* 已删除冗余的 @import '@/uni.scss' —— uni-app 会自动把 uni.scss 全文注入每个 scss 文件 */

.func-page {
  min-height: 100vh;
  background: transparent;
  padding-bottom: calc(136rpx + env(safe-area-inset-bottom));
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

.func-summary {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: $uni-spacing-sm;
  margin: 24rpx $uni-spacing-base 0;
  padding: 20rpx $uni-spacing-lg;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  box-shadow: $uni-shadow-card;
  border: 1rpx solid $zx-black-30;
}

.func-summary-title {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
}

.func-summary-text {
  font-size: $zx-font-caption;
  color: $uni-text-color-grey;
}

.func-entries {
  display: flex;
  flex-direction: column;
  gap: 24rpx;
  padding: 24rpx $uni-spacing-base 0;
}

.func-entry {
  display: flex;
  align-items: center;
  gap: $uni-spacing-base;
  padding: 36rpx $uni-spacing-lg;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  box-shadow: $uni-shadow-card;
  border: 1rpx solid $zx-black-30;
}

.func-entry:active {
  background: $zx-black-30;
}

.func-entry-ico {
  width: 88rpx;
  height: 88rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.func-entry-img {
  width: 76rpx;
  height: 76rpx;
}

.func-entry-main {
  flex: 1;
  display: flex;
  flex-direction: column;
  gap: 8rpx;
  min-width: 0;
}

.func-entry-label {
  font-size: $zx-font-subtitle;
  font-weight: 600;
  color: $uni-text-color;
}

.func-entry-sub {
  font-size: $zx-font-caption;
  color: $uni-text-color-grey;
}

.func-entry-arrow {
  flex-shrink: 0;
  font-size: $zx-font-subtitle;
  color: $uni-text-color-grey;
}

.func-empty,
.func-loading {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: $uni-spacing-sm;
  padding: 96rpx $uni-spacing-base;
}

.func-empty-text,
.func-loading-text {
  font-size: $zx-font-body;
  color: $uni-text-color-grey;
  text-align: center;
  line-height: 1.5;
}

.func-empty-retry {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-color-primary;
}
</style>
