<template>
  <view class="pc-page">
    <view class="pc-topbar">
      <view class="pc-logo">智</view>
      <view class="pc-title-wrap">
        <text class="pc-title">智享全链 · 采购入库</text>
        <text class="pc-sub">电脑端 · 扫码枪导入预览</text>
      </view>
      <text class="pc-badge">预览</text>
    </view>

    <scroll-view class="pc-body" scroll-y>
      <view class="pc-card">
        <view class="pc-scanbox" :class="{ 'pc-scanbox--active': normalized.length > 0 }">
          <view class="pc-scan-icon">
            <image class="pc-scan-img" src="/static/icons/ic/scan.svg" mode="aspectFit" />
          </view>
          <text class="pc-scan-title">请用扫码枪扫描单据上的验真二维码</text>
          <text class="pc-scan-desc">扫码枪相当于键盘，扫描后 16 位验真码会自动填入下方输入框；也可手动输入后按 Enter。</text>
          <input
            class="pc-scan-input"
            v-model="code"
            maxlength="19"
            placeholder="扫码或输入 16 位验真码"
            placeholder-class="pc-placeholder"
            @input="onInput"
            @confirm="identify"
          />
          <text class="pc-hintline">验真码识别功能正在完善中，敬请期待。</text>
        </view>

        <view class="pc-status" :class="statusClass" v-if="statusText">
          <text class="pc-status-text">{{ statusText }}</text>
        </view>
      </view>

      <view class="pc-card pc-doc" v-if="doc">
        <view class="pc-doc-head">
          <text class="pc-doc-title">识别到单据 · {{ doc.title }}</text>
          <text class="pc-doc-badge">预览</text>
        </view>
        <view class="pc-kv">
          <view class="pc-kv-item">
            <text class="pc-kv-key">单据编号</text>
            <text class="pc-kv-value">{{ doc.docNo || '保存后生成' }}</text>
          </view>
          <view class="pc-kv-item">
            <text class="pc-kv-key">单据日期</text>
            <text class="pc-kv-value">{{ doc.date }}</text>
          </view>
          <view class="pc-kv-item">
            <text class="pc-kv-key">{{ doc.isPurchase ? '供应商' : '销方' }}</text>
            <text class="pc-kv-value">{{ doc.storeName || '默认门店' }}</text>
          </view>
          <view class="pc-kv-item">
            <text class="pc-kv-key">商品</text>
            <text class="pc-kv-value">{{ doc.items.length }} 种 / {{ fmtQty(doc.pieces) }} 件</text>
          </view>
        </view>
        <view class="pc-amount">
          <text class="pc-amount-label">应收合计</text>
          <text class="pc-amount-value">{{ money(doc.payable) }}</text>
        </view>
      </view>

      <view class="pc-note">
        验真码识别与入库功能正在完善中，暂不支持导入入库单。
      </view>
      <view class="safe-bottom"></view>
    </scroll-view>

    <view class="pc-foot">
      <view class="pc-btn pc-btn--ghost" @tap="goBack">取消</view>
      <view class="pc-btn pc-btn--main" :class="{ 'pc-btn--disabled': !normalized.length }" @tap="confirmImport">
        确认导入入库单
      </view>
    </view>
  </view>
</template>

<script setup lang="ts">
import { businessSettingsState, formatMoneyNumber, formatQuantityNumber } from '@/utils/business-settings'
import { computed, ref } from 'vue'
import { loadSharePreview, type SharePreviewPayload } from '@/utils/share-preview'

const doc = ref<SharePreviewPayload | null>(loadSharePreview())
const code = ref('')
const normalized = computed(() => code.value.replace(/[-\s]/g, '').toUpperCase())
const statusText = ref('')
const statusClass = computed(() => (statusText.value ? 'pc-status--warn' : ''))

function money(value: number): string {
  return '¥' + formatMoneyNumber(value, businessSettingsState)
}
function fmtQty(value: any): string {
  return formatQuantityNumber(value, businessSettingsState)
}

function onInput(e: any) {
  const raw = String(e?.detail?.value ?? '')
  const digits = raw.replace(/[^0-9A-Za-z]/g, '').toUpperCase().slice(0, 16)
  code.value = digits
  statusText.value = digits.length === 16 ? '已输入 16 位，请点击确认导入' : ''
}

function identify() {
  if (normalized.value.length !== 16) {
    statusText.value = '请输入完整的 16 位验真码'
    return
  }
  statusText.value = '验真码识别功能暂未开放，敬请期待'
}

function confirmImport() {
  if (!normalized.value.length) {
    statusText.value = '请先扫码或输入验真码'
    return
  }
  statusText.value = '验真码导入功能暂未开放，敬请期待'
  uni.showToast({ title: '该功能暂未开放，敬请期待', icon: 'none' })
}

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.switchTab({ url: '/pages/home/home' })
}
</script>

<style scoped lang="scss">
.pc-page {
  display: flex;
  flex-direction: column;
  height: 100vh;
  background: $uni-bg-color-page;
}

.pc-topbar {
  display: flex;
  align-items: center;
  gap: 14rpx;
  padding: 18rpx 24rpx;
  padding-top: calc(18rpx + var(--safe-top));
  background: $uni-bg-color;
  border-bottom: 1rpx solid $zx-black-40;
  flex-shrink: 0;
}

.pc-logo {
  width: 56rpx;
  height: 56rpx;
  border-radius: 14rpx;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-body;
  font-weight: 800;
}

.pc-title-wrap {
  flex: 1;
  min-width: 0;
}

.pc-title {
  display: block;
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-gray-900;
}

.pc-sub {
  display: block;
  margin-top: 2rpx;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.pc-badge {
  padding: 4rpx 12rpx;
  border-radius: 999rpx;
  font-size: $zx-font-micro;
  color: $uni-color-warning;
  background: $uni-color-warning-soft;
}

.pc-body {
  flex: 1;
  height: 0;
  min-height: 0;
  padding: 20rpx 24rpx;
  box-sizing: border-box;
}

.pc-card {
  padding: 24rpx;
  border-radius: 16rpx;
  background: $uni-bg-color;
  border: 1rpx solid $zx-black-40;
  margin-bottom: 20rpx;
}

.pc-scanbox {
  padding: 28rpx 20rpx;
  border: 2rpx dashed $uni-color-primary;
  border-radius: 16rpx;
  background: $uni-color-primary-soft;
  text-align: center;
}

.pc-scanbox--active {
  border-style: solid;
}

.pc-scan-icon {
  width: 84rpx;
  height: 84rpx;
  margin: 0 auto 14rpx;
  border-radius: 50%;
  background: $uni-color-primary;
  display: flex;
  align-items: center;
  justify-content: center;
}

.pc-scan-img {
  width: 44rpx;
  height: 44rpx;
}

.pc-scan-title {
  display: block;
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-gray-900;
}

.pc-scan-desc {
  display: block;
  margin-top: 8rpx;
  font-size: $zx-font-caption;
  line-height: 1.6;
  color: $uni-gray-500;
}

.pc-scan-input {
  width: 100%;
  height: 88rpx;
  margin-top: 20rpx;
  border: 2rpx solid $uni-gray-200;
  border-radius: 12rpx;
  background: $uni-bg-color;
  text-align: center;
  font-size: $zx-font-subtitle;
  font-weight: 700;
  letter-spacing: 2rpx;
  color: $uni-gray-900;
}

.pc-placeholder {
  font-size: $zx-font-caption;
  font-weight: 400;
  letter-spacing: 0;
  color: $uni-gray-400;
}

.pc-hintline {
  display: block;
  margin-top: 12rpx;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.pc-status {
  margin-top: 16rpx;
  padding: 14rpx 18rpx;
  border-radius: 12rpx;
  background: $uni-color-warning-soft;
}

.pc-status-text {
  font-size: $zx-font-caption;
  line-height: 1.5;
  color: $uni-color-warning;
}

.pc-doc-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
}

.pc-doc-title {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-gray-900;
}

.pc-doc-badge {
  padding: 3rpx 12rpx;
  border-radius: 8rpx;
  font-size: $zx-font-micro;
  color: $uni-color-warning;
  background: $uni-color-warning-soft;
}

.pc-kv {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 18rpx;
  margin-top: 18rpx;
}

.pc-kv-item {
  min-width: 0;
  display: flex;
  flex-direction: row;
  align-items: baseline;
  gap: 10rpx;
}

.pc-kv-key {
  display: block;
  flex-shrink: 0;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.pc-kv-value {
  display: block;
  min-width: 0;
  margin-top: 0;
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-gray-900;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.pc-amount {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-top: 18rpx;
  padding: 16rpx 18rpx;
  border-radius: 12rpx;
  background: $uni-bg-color-page;
}

.pc-amount-label {
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.pc-amount-value {
  font-size: $zx-font-title;
  font-weight: 800;
  color: $uni-color-primary;
}

.pc-note {
  padding: 18rpx 20rpx;
  border-radius: 12rpx;
  background: $uni-color-warning-soft;
  font-size: $zx-font-caption;
  line-height: 1.6;
  color: $uni-color-warning;
}

.pc-foot {
  display: flex;
  gap: 16rpx;
  padding: 14rpx 20rpx calc(14rpx + env(safe-area-inset-bottom));
  background: $uni-bg-color;
  border-top: 1rpx solid $zx-black-40;
  flex-shrink: 0;
}

.pc-btn {
  flex: 1;
  height: 80rpx;
  border-radius: 14rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-body;
  font-weight: 600;
}

.pc-btn--ghost {
  background: $uni-bg-color-page;
  color: $uni-gray-600;
}

.pc-btn--main {
  flex: 1.4;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
}

.pc-btn--disabled {
  opacity: 0.5;
}
</style>
