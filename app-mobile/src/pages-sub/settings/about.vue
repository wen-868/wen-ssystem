<template>
  <view class="about-page">
    <page-header title="关于" @back="goBack" />

    <view class="about-hero">
      <view class="about-logo">
        <image class="about-logo-img" src="/static/logo.png" mode="aspectFit" />
      </view>
      <text class="about-name">智享全链</text>
      <text class="about-version">版本 v{{ version }}</text>
      <text class="about-slogan">面向酒水批发与零售的一体化经营管理平台</text>
    </view>

    <view class="about-card">
      <view class="about-card-title">系统信息</view>
      <view class="about-row">
        <text class="about-label">当前版本</text>
        <text class="about-value">v{{ version }}</text>
      </view>
    </view>

    <view class="about-card">
      <view class="about-card-title">系统更新</view>
      <view class="about-row about-row--tap" @tap="checkUpdate">
        <view class="about-row-main">
          <text class="about-label about-label--strong">检查新版本</text>
          <text class="about-desc">{{ updateStatus || `当前版本 v${version}，点击检查是否有更新` }}</text>
        </view>
        <text class="about-arrow">{{ checking ? '…' : '›' }}</text>
      </view>
    </view>

    <view class="about-card">
      <view class="about-card-title">隐私与权限</view>
      <view
        class="about-row about-row--tap"
        v-for="item in legalLinks"
        :key="item.type"
        @tap="openLegal(item.type)"
      >
        <text class="about-label">{{ item.label }}</text>
        <text class="about-arrow">›</text>
      </view>
    </view>

    <view class="about-card">
      <view class="about-card-title">企业信息</view>
      <view class="about-row">
        <text class="about-label">运营主体</text>
        <text class="about-value">智享全链</text>
      </view>
      <view class="about-row">
        <text class="about-label">ICP备案号</text>
        <text class="about-value">粤ICP备2026103101号-2A</text>
      </view>
      <view class="about-row">
        <text class="about-label">公安备案号</text>
        <text class="about-value">粤公网安备44030002015715号</text>
      </view>
    </view>

    <view class="about-footer">
      <text class="about-copyright">Copyright © {{ year }} 智享全链</text>
      <text class="about-copyright">All Rights Reserved</text>
    </view>
  </view>
</template>

<script setup lang="ts">
import { ref } from 'vue'
import pageHeader from '@/components/page-header/page-header.vue'
import { checkAppUpdate, getCurrentVersion, type UpdateCheckResult } from '@/utils/update'

const version = getCurrentVersion()
const year = new Date().getFullYear()

const legalLinks = [
  { type: 'terms', label: '用户服务协议' },
  { type: 'privacy', label: '隐私政策' },
  { type: 'permissions', label: '权限说明' },
  { type: 'personal-info', label: '个人信息收集清单' },
  { type: 'sdk', label: '第三方SDK清单' },
] as const

const checking = ref(false)
const updateStatus = ref('')

async function checkUpdate() {
  if (checking.value) return
  checking.value = true
  updateStatus.value = '正在检查更新...'
  try {
    const result: UpdateCheckResult = await checkAppUpdate({ manual: true })
    if (result.state === 'latest') updateStatus.value = '已是最新版本'
    else if (result.state === 'update') updateStatus.value = `发现新版本 v${result.versionName}`
    else updateStatus.value = result.message || '检查更新失败，请稍后重试'
  } finally {
    checking.value = false
  }
}

function openLegal(type: string) {
  uni.navigateTo({ url: `/pages-sub/settings/legal?type=${type}` })
}

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/profile/profile' })
}
</script>

<style lang="scss" scoped>
.about-page {
  min-height: 100vh;
  background: transparent;padding-bottom: calc(40rpx + env(safe-area-inset-bottom));
}

.about-hero {
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 48rpx 32rpx 40rpx;
}

.about-logo {
  width: 152rpx;
  height: 152rpx;
  border-radius: 34rpx;
  background: $uni-bg-color;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card;
  display: flex;
  align-items: center;
  justify-content: center;
  overflow: hidden;
}

.about-logo-img {
  width: 124rpx;
  height: 124rpx;
}

.about-name {
  margin-top: 24rpx;
  font-size: $zx-font-headline;
  font-weight: 800;
  color: $uni-text-color;
}

.about-version {
  margin-top: 10rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.about-slogan {
  margin-top: 16rpx;
  padding: 0 40rpx;
  font-size: $zx-font-caption;
  line-height: 1.5;
  text-align: center;
  color: $uni-gray-500;
}

.about-card {
  margin: 0 $uni-spacing-base 24rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
  overflow: hidden;
}

.about-card-title {
  padding: 24rpx $uni-spacing-lg 12rpx;
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-gray-400;
  letter-spacing: 1rpx;
}

.about-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 20rpx;
  min-height: 88rpx;
  padding: 0 $uni-spacing-lg;
  border-top: 1rpx solid $uni-gray-50;
}

.about-row--tap:active {
  background: $uni-bg-color-page;
}

.about-row-main {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
  padding: 18rpx 0;
}

.about-label {
  font-size: $zx-font-body;
  color: $uni-text-color-secondary;
}

.about-label--strong {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
}

.about-desc {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.about-value {
  max-width: 62%;
  text-align: right;
  font-size: $zx-font-body;
  color: $uni-text-color;
  word-break: break-all;
}

.about-arrow {
  font-size: $zx-font-title;
  color: $uni-gray-300;
}

.about-footer {
  padding: 28rpx 32rpx 0;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6rpx;
}

.about-copyright {
  font-size: $zx-font-caption;
  color: $uni-gray-300;
}
</style>
