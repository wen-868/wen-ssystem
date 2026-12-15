<template>
  <view class="card-page">
    <view class="cp-top">
      <back-button @click="goBack" />
      <text class="cp-top-title">微信分享卡片</text>
      <text class="cp-top-sub">客户在微信里看到的样式</text>
    </view>

    <scroll-view class="cp-scroll" scroll-y>
      <view class="cp-tip">卡片在微信会话中的排版由微信统一渲染；此处预览标题、描述、缩略图与来源名。</view>

      <view class="cp-section-title">会话预览</view>
      <view class="cp-chat">
        <view class="cp-chat-time">昨天 15:49</view>
        <view class="cp-chat-row">
          <view class="cp-avatar">智</view>
          <view class="cp-bubble">
            <view class="cp-card">
              <view class="cp-card-main">
                <view class="cp-card-text">
                  <text class="cp-card-title">{{ cardTitle1 }}</text>
                  <text class="cp-card-title">{{ cardTitle2 }}</text>
                  <text class="cp-card-desc">共 {{ fmtQty(pieces) }} 件商品</text>
                  <text class="cp-card-desc cp-card-desc--amount">合计金额 {{ money(payable) }}</text>
                </view>
                <view class="cp-thumb">
                  <view v-if="settings.tpl === 'product'" class="cp-thumb-grid">
                    <view
                      v-for="(letter, idx) in productLetters"
                      :key="idx"
                      class="cp-thumb-cell"
                      :class="{ 'cp-thumb-cell--plus': !letter }"
                      :style="{ background: letter ? thumbColors[idx] : undefined }"
                    >
                      {{ letter || '+' }}
                    </view>
                  </view>
                  <view v-else class="cp-thumb-voucher">凭</view>
                </view>
              </view>
              <view class="cp-card-foot">
                <view class="cp-foot-logo">智</view>
                <text class="cp-foot-source">{{ settings.source }}</text>
              </view>
            </view>
          </view>
        </view>
      </view>

      <view class="cp-section-title">封面预览</view>
      <view class="cp-cover">
        <view class="cp-cover-head">
          <view class="cp-cover-brand">
            <view v-if="settings.logo" class="cp-cover-logo">智</view>
            <view class="cp-cover-brand-text">
              <text class="cp-cover-company">{{ settings.company }}</text>
              <text v-if="settings.store" class="cp-cover-store">{{ settings.store }}</text>
            </view>
          </view>
          <text class="cp-cover-type">{{ doc?.title || '单据' }}</text>
        </view>
        <view class="cp-cover-grid">
          <view
            v-for="(letter, idx) in productLetters"
            :key="idx"
            class="cp-cover-cell"
            :class="{ 'cp-cover-cell--plus': !letter }"
            :style="{ background: letter ? thumbColors[idx] : undefined }"
          >
            {{ letter || '+' }}
          </view>
        </view>
        <text class="cp-cover-slogan">{{ settings.slogan }}</text>
        <view class="cp-cover-foot">
          <text>{{ doc?.items.length || 0 }} 种商品 共 {{ fmtQty(pieces) }} 件</text>
          <text class="cp-cover-amount">{{ money(payable) }}</text>
        </view>
      </view>

      <view class="cp-section-title">卡片模板</view>
      <view class="cp-tpl-row">
        <view
          class="cp-tpl"
          :class="{ 'cp-tpl--active': settings.tpl === 'product' }"
          @tap="setTemplate('product')"
        >
          <text class="cp-tpl-name">商品拼贴</text>
          <text class="cp-tpl-desc">商户 + 商品图 + 金额</text>
        </view>
        <view
          class="cp-tpl"
          :class="{ 'cp-tpl--active': settings.tpl === 'voucher' }"
          @tap="setTemplate('voucher')"
        >
          <text class="cp-tpl-name">单据凭证</text>
          <text class="cp-tpl-desc">单号 + 明细 + 验真码</text>
        </view>
      </view>

      <view class="cp-section-title">卡片内容</view>
      <view class="cp-field">
        <text class="cp-field-label">商户名称</text>
        <input class="cp-field-input" :value="settings.company" maxlength="20" @input="onInput('company', $event)" />
      </view>
      <view class="cp-field">
        <text class="cp-field-label">门店名称</text>
        <input class="cp-field-input" :value="settings.store" maxlength="16" placeholder="选填" placeholder-class="cp-placeholder" @input="onInput('store', $event)" />
      </view>
      <view class="cp-field">
        <text class="cp-field-label">分享标语</text>
        <input class="cp-field-input" :value="settings.slogan" maxlength="24" @input="onInput('slogan', $event)" />
      </view>
      <view class="cp-field">
        <text class="cp-field-label">来源名称</text>
        <input class="cp-field-input" :value="settings.source" maxlength="16" @input="onInput('source', $event)" />
      </view>

      <view class="cp-section-title">展示字段</view>
      <view class="cp-toggle-row" @tap="toggle('logo')">
        <text class="cp-toggle-label">封面显示 Logo</text>
        <view class="cp-switch" :class="{ 'cp-switch--on': settings.logo }"><view class="cp-switch-knob"></view></view>
      </view>
      <view class="cp-toggle-row" @tap="toggle('showDocNo')">
        <text class="cp-toggle-label">单据编号</text>
        <view class="cp-switch" :class="{ 'cp-switch--on': settings.showDocNo }"><view class="cp-switch-knob"></view></view>
      </view>
      <view class="cp-toggle-row" @tap="toggle('showAmount')">
        <text class="cp-toggle-label">合计金额</text>
        <view class="cp-switch" :class="{ 'cp-switch--on': settings.showAmount }"><view class="cp-switch-knob"></view></view>
      </view>
      <view class="cp-toggle-row" @tap="toggle('showExpiry')">
        <text class="cp-toggle-label">链接有效期</text>
        <view class="cp-switch" :class="{ 'cp-switch--on': settings.showExpiry }"><view class="cp-switch-knob"></view></view>
      </view>

      <view class="cp-note">分享链接会携带当前单据内容，客户打开即可查看；微信会话中的卡片样式以微信实际渲染为准。</view>
      <view class="safe-bottom"></view>
    </scroll-view>

    <view class="cp-actions">
      <view class="cp-btn cp-btn--ghost" @tap="goBack">返回</view>
      <view class="cp-btn cp-btn--primary" @tap="shareNow">用此卡片分享</view>
    </view>
  </view>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { shareText } from '@/utils/share-action'
import { businessSettingsState, formatMoneyNumber, formatQuantityNumber, loadBusinessSettings } from '@/utils/business-settings'
import { buildSharePreviewLink, loadSharePreview, type SharePreviewPayload } from '@/utils/share-preview'
import BackButton from '@/components/back-button.vue'
import {
  loadShareCard,
  saveShareCard,
  type ShareCardSettings,
  type ShareCardTemplate,
} from '@/utils/share-card'

const doc = ref<SharePreviewPayload | null>(loadSharePreview())
const settings = reactive<ShareCardSettings>(loadShareCard())
onMounted(() => { void loadBusinessSettings() })

const pieces = computed(() => doc.value?.pieces || 0)
const payable = computed(() => Number(doc.value?.payable || 0))
const cardTitle1 = computed(() => `${settings.company || '智享全链'}，请您核对`)
const cardTitle2 = computed(() => {
  const title = doc.value?.title || '单据'
  const no = doc.value?.docNo || '保存后生成'
  return `${title} ${no}`
})
const thumbColors = ['#ef4444', '#10b981', '#2563eb', '#f59e0b']
const productLetters = computed(() => {
  const items = doc.value?.items || []
  return [0, 1, 2, 3].map((idx) => {
    const name = items[idx]?.name
    return name ? name.slice(0, 1) : ''
  })
})

function money(value: number): string {
  return '¥' + formatMoneyNumber(value, businessSettingsState)
}
function fmtQty(value: any): string {
  return formatQuantityNumber(value, businessSettingsState)
}

function setTemplate(tpl: ShareCardTemplate) {
  settings.tpl = tpl
}

function onInput(key: 'company' | 'store' | 'slogan' | 'source', e: any) {
  settings[key] = String(e?.detail?.value ?? '')
}

function toggle(key: 'logo' | 'showDocNo' | 'showAmount' | 'showExpiry') {
  settings[key] = !settings[key]
}

function shareNow() {
  if (!doc.value) {
    uni.showToast({ title: '单据预览已失效，请返回单据重新分享', icon: 'none' })
    return
  }
  saveShareCard({ ...settings })
  const text = [
    cardTitle1.value,
    cardTitle2.value,
    `共 ${fmtQty(pieces.value)} 件商品`,
    `合计金额 ${money(payable.value)}`,
  ].join('\n')
  shareText({ title: `${cardTitle1.value} ${cardTitle2.value}`, text, url: buildSharePreviewLink(doc.value) })
}

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.switchTab({ url: '/pages/home/home' })
}
</script>

<style scoped lang="scss">
.card-page {
  display: flex;
  flex-direction: column;
  height: 100vh;
  background: $uni-bg-color-page;
}

.cp-top {
  display: flex;
  align-items: center;
  gap: 16rpx;
  padding: 20rpx 28rpx;
  padding-top: calc(20rpx + var(--safe-top));
  background: $uni-bg-color;
  border-bottom: 1rpx solid $zx-black-40;
  flex-shrink: 0;
}

.cp-top-title {
  flex: 1;
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-gray-900;
}

.cp-top-sub {
  flex-shrink: 0;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.cp-scroll {
  flex: 1;
  height: 0;
  min-height: 0;
  padding: 20rpx 24rpx;
  box-sizing: border-box;
}

.cp-tip {
  padding: 14rpx 18rpx;
  border-radius: 12rpx;
  background: $uni-color-primary-soft;
  font-size: $zx-font-caption;
  line-height: 1.5;
  color: $uni-color-primary;
}

.cp-section-title {
  margin: 26rpx 4rpx 14rpx;
  font-size: $zx-font-caption;
  font-weight: 700;
  color: $uni-gray-500;
}

.cp-chat {
  padding: 20rpx;
  border-radius: 16rpx;
  background: $uni-bg-color;
}

.cp-chat-time {
  text-align: center;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.cp-chat-row {
  display: flex;
  gap: 12rpx;
  margin-top: 16rpx;
}

.cp-avatar {
  width: 64rpx;
  height: 64rpx;
  border-radius: 12rpx;
  background: linear-gradient(135deg, $uni-color-primary, $uni-color-primary-active);
  color: $uni-text-color-inverse;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-body;
  font-weight: 800;
  flex-shrink: 0;
}

.cp-bubble {
  flex: 1;
  min-width: 0;
}

.cp-card {
  padding: 16rpx;
  border-radius: 12rpx;
  background: $uni-bg-color-page;
  border: 1rpx solid $zx-black-40;
}

.cp-card-main {
  display: flex;
  gap: 14rpx;
}

.cp-card-text {
  flex: 1;
  min-width: 0;
}

.cp-card-title {
  display: block;
  font-size: $zx-font-caption;
  line-height: 1.45;
  color: $uni-gray-900;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.cp-card-desc {
  display: block;
  margin-top: 6rpx;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.cp-card-desc--amount {
  color: $uni-gray-600;
}

.cp-thumb {
  width: 112rpx;
  height: 112rpx;
  border-radius: 8rpx;
  overflow: hidden;
  background: $uni-bg-color;
  flex-shrink: 0;
}

.cp-thumb-grid {
  display: grid;
  grid-template-columns: 1fr 1fr;
  grid-template-rows: 1fr 1fr;
  gap: 2rpx;
  width: 100%;
  height: 100%;
}

.cp-thumb-cell {
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-size: $zx-font-caption;
  font-weight: 700;
}

.cp-thumb-cell--plus {
  background: $uni-color-primary-soft;
  color: $uni-color-primary;
}

.cp-thumb-voucher {
  width: 100%;
  height: 100%;
  display: flex;
  align-items: center;
  justify-content: center;
  background: linear-gradient(135deg, $uni-color-primary, $uni-color-primary-active);
  color: $uni-text-color-inverse;
  font-size: $zx-font-title;
  font-weight: 800;
}

.cp-card-foot {
  display: flex;
  align-items: center;
  gap: 8rpx;
  margin-top: 12rpx;
  padding-top: 10rpx;
  border-top: 1rpx solid $zx-black-40;
}

.cp-foot-logo {
  width: 28rpx;
  height: 28rpx;
  border-radius: 6rpx;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-micro;
  font-weight: 800;
}

.cp-foot-source {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.cp-cover {
  padding: 22rpx;
  border-radius: 20rpx;
  background: linear-gradient(135deg, #4e93f7 0%, #2f74ee 52%, #1e63e0 100%);
  color: $uni-text-color-inverse;
}

.cp-cover-head {
  display: flex;
  align-items: center;
  gap: 14rpx;
}

.cp-cover-brand {
  flex: 1;
  min-width: 0;
  display: flex;
  align-items: center;
  gap: 12rpx;
}

.cp-cover-logo {
  width: 56rpx;
  height: 56rpx;
  border-radius: 14rpx;
  background: rgba(255, 255, 255, 0.2);
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-body;
  font-weight: 800;
  flex-shrink: 0;
}

.cp-cover-brand-text {
  min-width: 0;
}

.cp-cover-company {
  display: block;
  font-size: $zx-font-body;
  font-weight: 700;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.cp-cover-store {
  display: block;
  margin-top: 2rpx;
  font-size: $zx-font-micro;
  opacity: 0.7;
}

.cp-cover-type {
  padding: 4rpx 12rpx;
  border-radius: 999rpx;
  background: rgba(255, 255, 255, 0.16);
  font-size: $zx-font-micro;
  flex-shrink: 0;
}

.cp-cover-grid {
  display: grid;
  grid-template-columns: 1fr 1fr;
  grid-template-rows: 1fr 1fr;
  gap: 4rpx;
  margin-top: 18rpx;
  height: 180rpx;
  border-radius: 12rpx;
  overflow: hidden;
}

.cp-cover-cell {
  display: flex;
  align-items: center;
  justify-content: center;
  background: rgba(255, 255, 255, 0.22);
  color: $uni-text-color-inverse;
  font-size: $zx-font-title;
  font-weight: 800;
}

.cp-cover-cell--plus {
  background: rgba(255, 255, 255, 0.12);
  opacity: 0.7;
}

.cp-cover-slogan {
  display: block;
  margin-top: 16rpx;
  font-size: $zx-font-caption;
  opacity: 0.85;
}

.cp-cover-foot {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-top: 10rpx;
  font-size: $zx-font-micro;
  opacity: 0.8;
}

.cp-cover-amount {
  font-size: $zx-font-body;
  font-weight: 800;
  opacity: 1;
}

.cp-tpl-row {
  display: flex;
  gap: 14rpx;
}

.cp-tpl {
  flex: 1;
  padding: 18rpx;
  border-radius: 14rpx;
  background: $uni-bg-color;
  border: 2rpx solid transparent;
}

.cp-tpl--active {
  border-color: $uni-color-primary;
  background: $uni-color-primary-soft;
}

.cp-tpl-name {
  display: block;
  font-size: $zx-font-caption;
  font-weight: 700;
  color: $uni-gray-900;
}

.cp-tpl-desc {
  display: block;
  margin-top: 4rpx;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.cp-field {
  display: flex;
  align-items: center;
  gap: 16rpx;
  padding: 16rpx 20rpx;
  background: $uni-bg-color;
  border-bottom: 1rpx solid $uni-gray-50;
}

.cp-field:first-of-type {
  border-radius: 14rpx 14rpx 0 0;
}

.cp-field:last-of-type {
  border-radius: 0 0 14rpx 14rpx;
  border-bottom: none;
}

.cp-field-label {
  width: 140rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
  flex-shrink: 0;
}

.cp-field-input {
  flex: 1;
  min-width: 0;
  text-align: right;
  font-size: $zx-font-caption;
  color: $uni-gray-900;
}

.cp-placeholder {
  color: $uni-gray-300;
}

.cp-toggle-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 20rpx;
  padding: 18rpx 20rpx;
  background: $uni-bg-color;
  border-bottom: 1rpx solid $uni-gray-50;
}

.cp-toggle-row:last-of-type {
  border-radius: 0 0 14rpx 14rpx;
}

.cp-toggle-label {
  font-size: $zx-font-caption;
  color: $uni-gray-700;
}

.cp-switch {
  position: relative;
  width: 80rpx;
  height: 44rpx;
  border-radius: 999rpx;
  background: $uni-gray-200;
  flex-shrink: 0;
}

.cp-switch--on {
  background: $uni-color-primary;
}

.cp-switch-knob {
  position: absolute;
  top: 4rpx;
  left: 4rpx;
  width: 36rpx;
  height: 36rpx;
  border-radius: 50%;
  background: $uni-bg-color;
  box-shadow: 0 2rpx 6rpx rgba(0, 0, 0, 0.15);
  transition: transform 0.2s;
}

.cp-switch--on .cp-switch-knob {
  transform: translateX(36rpx);
}

.cp-note {
  margin: 20rpx 0 8rpx;
  padding: 16rpx 18rpx;
  border-radius: 12rpx;
  background: $uni-color-warning-soft;
  font-size: $zx-font-caption;
  line-height: 1.6;
  color: $uni-color-warning;
}

.cp-actions {
  display: flex;
  gap: 16rpx;
  padding: 14rpx 20rpx calc(14rpx + env(safe-area-inset-bottom));
  background: $uni-bg-color;
  border-top: 1rpx solid $zx-black-40;
  flex-shrink: 0;
}

.cp-btn {
  flex: 1;
  height: 80rpx;
  border-radius: 14rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-body;
  font-weight: 600;
}

.cp-btn--ghost {
  background: $uni-bg-color-page;
  color: $uni-gray-600;
}

.cp-btn--primary {
  flex: 1.4;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
}
</style>
