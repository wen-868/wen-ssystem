<template>
  <view class="share-preview-page">
    <view class="sp-top">
      <back-button @click="goBack" />
      <text class="sp-top-title">智享全链</text>
      <text class="sp-top-badge">安全链接</text>
    </view>

    <scroll-view class="sp-scroll" scroll-y v-if="doc">
      <view class="sp-hero">
        <view class="sp-hero-brand" data-parallax-depth="0.6">
          <view class="sp-hero-logo">
            <image class="sp-hero-logo-img" :src="merchantLogo" mode="aspectFit" />
          </view>
          <view class="sp-hero-brand-text">
            <text class="sp-hero-name">智享全链 · {{ doc.storeName || '默认门店' }}</text>
            <text class="sp-hero-contact" v-if="companyContactText">{{ companyContactText }}</text>
          </view>
        </view>
        <view class="sp-hero-amount" data-parallax-depth="1.2">
          <view class="sp-hero-amount-main">
            <text class="sp-hero-amount-label">本单应收合计</text>
            <text class="sp-hero-amount-value">{{ money(doc.payable) }}</text>
          </view>
          <view class="sp-hero-amount-side">
            <text class="sp-hero-amount-side-item">单号 {{ doc.docNo || '保存后生成' }}</text>
            <text class="sp-hero-amount-side-item">日期 {{ doc.date }}</text>
          </view>
        </view>
        <text class="sp-hero-cn">人民币：¥{{ chinesePayable }}</text>
        <view class="sp-hero-stats">
          <view class="sp-hero-stat">
            <text class="sp-hero-stat-label">已付款</text>
            <text class="sp-hero-stat-value">¥0.00</text>
          </view>
          <view class="sp-hero-stat">
            <text class="sp-hero-stat-label">待付款</text>
            <text class="sp-hero-stat-value">{{ money(doc.payable) }}</text>
          </view>
          <view class="sp-hero-stat">
            <text class="sp-hero-stat-label">单据状态</text>
            <text class="sp-hero-stat-value">待确认</text>
          </view>
        </view>
      </view>

      <view class="sp-card">
        <view class="sp-card-head">
          <text class="sp-card-title">{{ doc.title }}</text>
          <text class="sp-status">待确认</text>
        </view>
        <view class="sp-doc-grid">
          <view class="sp-doc-item">
            <text class="sp-doc-key">{{ doc.isPurchase ? '供应商' : '客户' }}</text>
            <text class="sp-doc-value">{{ doc.partner }}</text>
          </view>
          <view class="sp-doc-item">
            <text class="sp-doc-key">联系人</text>
            <text class="sp-doc-value">{{ doc.contact || '—' }}{{ doc.partnerPhone ? ` · ${doc.partnerPhone}` : '' }}</text>
          </view>
          <view class="sp-doc-item">
            <text class="sp-doc-key">地址</text>
            <text class="sp-doc-value">{{ doc.partnerAddr || '—' }}</text>
          </view>
          <view class="sp-doc-item">
            <text class="sp-doc-key">业务员</text>
            <text class="sp-doc-value">暂无</text>
          </view>
        </view>
      </view>

      <view class="sp-card">
        <view class="sp-card-head">
          <text class="sp-card-title">商品明细</text>
          <text class="sp-card-sub">共 {{ doc.items.length }} 种 / {{ fmtQty(doc.pieces) }} 件</text>
        </view>
        <view class="sp-table-head">
          <text class="sp-table-name">商品名称</text>
          <text class="sp-table-qty">单价×数量</text>
          <text class="sp-table-amount">金额</text>
        </view>
        <view class="sp-item-block" v-for="(item, idx) in doc.items" :key="idx">
          <view class="sp-item" :class="{ 'sp-item--wrap': wrappedNames[idx] }">
            <view class="sp-item-name-wrap">
              <text class="sp-item-name">{{ item.name }}</text>
              <text v-if="item.spec && !item.name.includes(item.spec)" class="sp-item-spec">{{ item.spec }}</text>
            </view>
            <text class="sp-item-qty">{{ money(item.price) }} × {{ fmtQty(item.quantity) }} {{ item.unit || '件' }}</text>
            <text class="sp-item-amount">{{ money(item.amount) }}</text>
          </view>
          <view
            v-if="item.traceCodes && item.traceCodes.length"
            class="sp-item-trace"
            :class="{ 'sp-item-trace--open': isTraceExpanded(idx) }"
            @tap="toggleTrace(idx, item.traceCodes.length)"
          >
            <image class="sp-trace-icon" src="/static/icons/trace-gray.svg" mode="aspectFit" />
            <text class="sp-trace-label">追溯码</text>
            <view class="sp-trace-codes" :class="{ 'sp-trace-codes--open': isTraceExpanded(idx) }">
              <text class="sp-trace-code" v-for="tc in item.traceCodes" :key="tc">{{ tc }}</text>
            </view>
            <text v-if="item.traceCodes.length > 1" class="sp-trace-arrow" :class="{ 'sp-trace-arrow--open': isTraceExpanded(idx) }">⌄</text>
          </view>
        </view>
        <view class="sp-sum-divider"></view>
        <view class="sp-sum-row">
          <text>商品总额</text>
          <text>{{ money(doc.total) }}</text>
        </view>
        <view class="sp-sum-row" v-if="(doc.taxAmount || 0) > 0">
          <text>税额</text>
          <text>{{ money(doc.taxAmount || 0) }}</text>
        </view>
        <view class="sp-sum-row" v-if="(doc.shipping || 0) > 0">
          <text>{{ doc.shippingLabel || '运费 / 配送费' }}</text>
          <text>{{ money(doc.shipping || 0) }}</text>
        </view>
        <view class="sp-sum-row" v-if="doc.isLogistics && doc.logisticsNo">
          <text>物流单号</text>
          <text class="sp-sum-logistics">{{ doc.logisticsNo }}</text>
        </view>
        <view class="sp-sum-row" v-if="doc.discount > 0">
          <text>优惠金额</text>
          <text class="sp-sum-discount">-{{ money(doc.discount) }}</text>
        </view>
        <view class="sp-sum-divider sp-sum-divider--light"></view>
        <view class="sp-sum-total">
          <text>应收合计</text>
          <text class="sp-sum-total-value">{{ money(doc.payable) }}</text>
        </view>
      </view>

      <view class="sp-card">
        <text class="sp-card-title">备注</text>
        <text class="sp-remark">1. 请核对以上商品与金额；</text>
        <text class="sp-remark">2. 如需修改请联系业务员；</text>
        <text class="sp-remark">3. 本单据由智享全链生成并留痕。</text>
      </view>

      <view class="sp-tips">
        请核对以上商品与金额。确认后视为对单据内容无异议；如需修改请联系业务员，我们会重新发送更新后的单据。
      </view>
      <view class="sp-foot">由 智享全链 分享 · 全链路数字化经营平台</view>
      <view class="safe-bottom"></view>
    </scroll-view>

    <view class="sp-empty" v-else>
      <image class="sp-empty-icon" src="/static/icons/ic/empty.svg" mode="aspectFit" />
      <text class="sp-empty-text">{{ shareError || '预览数据已失效，请从单据分享面板重新打开' }}</text>
    </view>

    <view class="sp-actions" v-if="doc">
      <view class="sp-action sp-action--ghost" @tap="pending('PDF 导出功能暂未开放，敬请期待')">下载 PDF</view>
      <view class="sp-action sp-action--ghost" @tap="pending('分享页打印功能暂未开放，敬请期待')">打印</view>
      <view class="sp-action sp-action--primary" @tap="pending('客户确认功能暂未开放，敬请期待')">确认无误</view>
    </view>
  </view>
</template>

<script setup lang="ts">
import { computed, nextTick, onMounted, ref, watch } from 'vue'
import { onLoad } from '@dcloudio/uni-app'
import { decodeSharePreviewToken, loadSharePreview, toChineseAmount, type SharePreviewPayload } from '@/utils/share-preview'
import { sysConfigApi } from '@/api/modules/sys-config'
import BackButton from '@/components/back-button.vue'
import { businessSettingsState, formatMoneyNumber, formatQuantityNumber, loadBusinessSettings } from '@/utils/business-settings'

const doc = ref<SharePreviewPayload | null>(null)
const expandedTraces = ref<Record<number, boolean>>({})
const companyPhone = ref('')
const companyAddr = ref('')
const merchantLogo = ref('/static/logo.png')
const publicShare = ref(false)
const shareError = ref('')
const companyContactText = computed(() => {
  if (!companyPhone.value && !companyAddr.value) return ''
  return companyPhone.value + (companyAddr.value ? ` · ${companyAddr.value}` : '')
})

function readShareTokenFromLocation(): string {
  let token = ''
  // #ifdef H5
  try {
    const hash = window.location.hash || ''
    const qIndex = hash.indexOf('?')
    if (qIndex >= 0) {
      const hashToken = new URLSearchParams(hash.slice(qIndex + 1)).get('share')
      if (hashToken) token = hashToken
    }
    if (!token) {
      token = new URLSearchParams(window.location.search || '').get('share') || ''
    }
  } catch {
    token = ''
  }
  // #endif
  return token
}

function applyShareToken(token: string): boolean {
  const text = String(token || '').trim()
  if (!text) return false
  const payload = decodeSharePreviewToken(text)
  if (!payload) {
    doc.value = null
    shareError.value = '分享链接已失效或已过期，请联系商家重新分享'
    publicShare.value = true
    return false
  }
  doc.value = payload
  shareError.value = ''
  publicShare.value = true
  return true
}

onLoad((options: any) => {
  const optionToken = String(options?.share || '').trim()
  if (optionToken) {
    applyShareToken(optionToken)
    return
  }
  const locationToken = readShareTokenFromLocation()
  if (locationToken) {
    applyShareToken(locationToken)
    return
  }
  doc.value = loadSharePreview()
})

function hasAuthToken(): boolean {
  try {
    return Boolean(uni.getStorageSync('merchant_token'))
  } catch {
    return false
  }
}

onMounted(async () => {
  // 客户通过分享链接打开时无需登录，不请求需要鉴权的公司配置接口；
  // 只有已登录商户继续加载公司信息（匿名态绝不触发 sys-config，避免 401 被全局重定向到登录页）
  if (!hasAuthToken()) return
  try {
    const info = await sysConfigApi.getTenantInfo()
    if (info) {
      // 后端补 logo 字段后优先使用商户 LOGO；当前回退品牌 LOGO
      const logo = (info as unknown as { logo?: string }).logo
      if (logo) merchantLogo.value = logo
      companyPhone.value = info.contactMobile || ''
      companyAddr.value = info.address || ''
    }
  } catch {
    // 公司信息读取失败时保留空展示，不阻断单据预览
  }
})

function isTraceExpanded(index: number): boolean {
  return !!expandedTraces.value[index]
}

function toggleTrace(index: number, count: number) {
  if (count <= 3) return
  expandedTraces.value = { ...expandedTraces.value, [index]: !expandedTraces.value[index] }
}

const wrappedNames = ref<Record<number, boolean>>({})

/** 商品名过长时按原型折行：名称独占一行，单价×数量/金额换到下一行右对齐 */
async function measureProductNames() {
  if (typeof document === 'undefined') return
  await nextTick()
  const rows = Array.from(document.querySelectorAll('.sp-item'))
  const next: Record<number, boolean> = {}
  rows.forEach((row, idx) => {
    const name = row.querySelector('.sp-item-name') as HTMLElement | null
    const qty = row.querySelector('.sp-item-qty') as HTMLElement | null
    const amount = row.querySelector('.sp-item-amount') as HTMLElement | null
    if (!name) return
    const prevWhiteSpace = name.style.whiteSpace
    name.style.whiteSpace = 'nowrap'
    const nameWidth = name.scrollWidth
    name.style.whiteSpace = prevWhiteSpace
    const available = row.clientWidth - (qty?.offsetWidth || 0) - (amount?.offsetWidth || 0) - 32
    next[idx] = nameWidth > available
  })
  wrappedNames.value = next
}

onMounted(() => {
  // 匿名分享页不加载需登录的业务配置；已登录商户保持原有加载行为
  if (hasAuthToken()) void loadBusinessSettings()
  measureProductNames()
})
watch(doc, () => { measureProductNames() }, { deep: true })

const chinesePayable = computed(() => toChineseAmount(doc.value?.payable || 0))


function money(value: number): string {
  return '¥' + formatMoneyNumber(value, businessSettingsState)
}
function fmtQty(value: any): string {
  return formatQuantityNumber(value, businessSettingsState)
}

function pending(message: string) {
  uni.showToast({ title: message, icon: 'none' })
}

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.switchTab({ url: '/pages/home/home' })
}
</script>

<style scoped lang="scss">
.share-preview-page {
  display: flex;
  flex-direction: column;
  height: 100vh;
  background: $uni-bg-color-page;
}

.sp-top {
  display: flex;
  align-items: center;
  gap: 16rpx;
  padding: 20rpx 28rpx;
  padding-top: calc(20rpx + var(--safe-top));
  background: $uni-bg-color;
  border-bottom: 1rpx solid $zx-black-40;
  flex-shrink: 0;
}

.sp-top-title {
  flex: 1;
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-gray-900;
}

.sp-top-badge {
  padding: 4rpx 14rpx;
  border-radius: 999rpx;
  font-size: $zx-font-micro;
  color: $uni-color-warning;
  background: $uni-color-warning-soft;
}

.sp-scroll {
  flex: 1;
  height: 0;
  min-height: 0;
}

.sp-hero {
  margin: 20rpx 24rpx 0;
  padding: 28rpx;
  border-radius: 24rpx;
  background: linear-gradient(135deg, $uni-color-primary 0%, $uni-color-primary-active 100%);
  color: $uni-text-color-inverse;
  box-shadow: 0 10rpx 28rpx $zx-primary-200;
}

.sp-hero-brand {
  display: flex;
  align-items: center;
  gap: 16rpx;
}

.sp-hero-logo {
  width: 64rpx;
  height: 64rpx;
  border-radius: 18rpx;
  background: $uni-bg-color;
  padding: 8rpx;
  box-sizing: border-box;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.sp-hero-logo-img {
  width: 100%;
  height: 100%;
}

.sp-hero-brand-text {
  flex: 1;
  min-width: 0;
}

.sp-hero-name {
  display: block;
  font-size: $zx-font-body;
  font-weight: 700;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.sp-hero-contact {
  display: block;
  margin-top: 2rpx;
  font-size: $zx-font-micro;
  opacity: 0.66;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.sp-hero-amount {
  display: flex;
  align-items: flex-end;
  justify-content: space-between;
  gap: 24rpx;
  margin-top: 24rpx;
}

.sp-hero-amount-main {
  min-width: 0;
}

.sp-hero-amount-label {
  display: block;
  font-size: $zx-font-caption;
  opacity: 0.72;
}

.sp-hero-amount-value {
  display: block;
  margin-top: 4rpx;
  font-size: $zx-font-display;
  font-weight: 800;
  letter-spacing: -1rpx;
}

.sp-hero-amount-side {
  display: flex;
  flex-direction: column;
  align-items: flex-end;
  gap: 4rpx;
  padding-bottom: 6rpx;
  flex-shrink: 0;
}

.sp-hero-amount-side-item {
  font-size: $zx-font-micro;
  opacity: 0.78;
  white-space: nowrap;
}

.sp-hero-cn {
  display: block;
  margin-top: 4rpx;
  font-size: $zx-font-micro;
  opacity: 0.68;
}

.sp-hero-stats {
  display: flex;
  gap: 12rpx;
  margin-top: 24rpx;
  padding-top: 20rpx;
  border-top: 1rpx solid rgba(255, 255, 255, 0.18);
}

.sp-hero-stat {
  flex: 1;
  min-width: 0;
  padding: 12rpx 14rpx;
  border-radius: 12rpx;
  background: rgba(255, 255, 255, 0.12);
}

.sp-hero-stat-label {
  display: block;
  font-size: $zx-font-micro;
  opacity: 0.68;
}

.sp-hero-stat-value {
  display: block;
  margin-top: 4rpx;
  font-size: $zx-font-caption;
  font-weight: 700;
}

.sp-card {
  margin: 20rpx 24rpx 0;
  padding: 24rpx;
  border-radius: 20rpx;
  background: $uni-bg-color;
  border: 1rpx solid $zx-black-40;
  box-shadow: 0 2rpx 10rpx $zx-black-30;
}

.sp-card-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
  margin-bottom: 8rpx;
}

.sp-card-title {
  display: block;
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-gray-900;
}

.sp-card-sub {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.sp-status {
  padding: 3rpx 12rpx;
  border-radius: 999rpx;
  font-size: $zx-font-micro;
  color: $uni-color-warning;
  background: $uni-color-warning-soft;
}

.sp-doc-grid {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 18rpx 24rpx;
  margin-top: 12rpx;
}

.sp-doc-item {
  min-width: 0;
  display: flex;
  flex-direction: row;
  align-items: baseline;
  gap: 10rpx;
}

.sp-doc-key {
  display: block;
  flex-shrink: 0;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.sp-doc-value {
  display: block;
  min-width: 0;
  margin-top: 0;
  font-size: $zx-font-caption;
  font-weight: 500;
  color: $uni-gray-900;
  line-height: 1.45;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.sp-table-head {
  display: flex;
  align-items: center;
  gap: 16rpx;
  padding: 12rpx 0;
  border-top: 1rpx solid $uni-gray-100;
  border-bottom: 1rpx solid $uni-gray-100;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.sp-table-name {
  flex: 1;
  min-width: 0;
}

.sp-table-qty {
  width: 170rpx;
  text-align: right;
  flex-shrink: 0;
}

.sp-table-amount {
  width: 120rpx;
  text-align: right;
  flex-shrink: 0;
}

.sp-item-block {
  padding: 16rpx 0;
  border-bottom: 1rpx solid $uni-gray-50;
}

.sp-item-block:last-child {
  border-bottom: none;
}

.sp-item {
  display: flex;
  flex-wrap: wrap;
  align-items: flex-start;
  gap: 16rpx;
}

.sp-item--wrap {
  justify-content: flex-end;
}

.sp-item--wrap .sp-item-name-wrap {
  flex: 1 1 100%;
}


.sp-item-name-wrap {
  flex: 1;
  min-width: 0;
}

.sp-item-name {
  display: block;
  font-size: $zx-font-body;
  font-weight: 600;
  line-height: 1.45;
  color: $uni-gray-900;
  white-space: normal;
  word-break: break-all;
}

.sp-item-spec {
  display: block;
  margin-top: 4rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.sp-item-qty {
  width: 170rpx;
  flex-shrink: 0;
  text-align: right;
  font-size: $zx-font-caption;
  line-height: 1.5;
  color: $uni-gray-600;
}

.sp-item-amount {
  width: 120rpx;
  flex-shrink: 0;
  text-align: right;
  font-size: $zx-font-body;
  font-weight: 700;
  line-height: 1.5;
  color: $uni-gray-900;
}

.sp-item-trace {
  display: flex;
  align-items: center;
  gap: 8rpx;
  margin-top: 10rpx;
  padding: 8rpx 12rpx;
  border-radius: 10rpx;
  background: $uni-bg-color-page;
}

.sp-trace-icon {
  width: 24rpx;
  height: 24rpx;
  flex-shrink: 0;
}

.sp-trace-label {
  flex-shrink: 0;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.sp-trace-codes {
  display: flex;
  flex-wrap: nowrap;
  gap: 6rpx;
  min-width: 0;
  overflow: hidden;
}

.sp-trace-codes--open {
  flex-wrap: wrap;
  overflow: visible;
}

.sp-trace-code {
  flex-shrink: 0;
  padding: 2rpx 10rpx;
  border-radius: 6rpx;
  background: $uni-color-primary-soft;
  font-size: $zx-font-micro;
  color: $uni-color-primary;
}

.sp-trace-arrow {
  flex-shrink: 0;
  margin-left: auto;
  font-size: $zx-font-caption;
  line-height: 1;
  color: $uni-color-primary;
  transition: transform 0.2s;
}

.sp-trace-arrow--open {
  transform: rotate(180deg);
}

.sp-sum-divider {
  margin: 26rpx 0 18rpx;
  border-top: 4rpx double $uni-gray-200;
}

.sp-sum-divider--light {
  margin: 12rpx 0 4rpx;
  border-top: 1rpx dashed $uni-gray-200;
}

.sp-sum-logistics {
  font-family: monospace;
}

.sp-sum-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 8rpx 0;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.sp-sum-discount {
  color: $uni-color-error;
}

.sp-sum-total {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  margin-top: 8rpx;
  padding-top: 16rpx;
  border-top: 1rpx dashed $uni-gray-200;
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-gray-900;
}

.sp-sum-total-value {
  font-size: $zx-font-title;
  font-weight: 800;
  color: $uni-color-primary;
}

.sp-remark {
  display: block;
  margin-top: 6rpx;
  font-size: $zx-font-caption;
  line-height: 1.65;
  color: $uni-gray-500;
}

.sp-tips {
  margin: 20rpx 24rpx 0;
  padding: 18rpx 20rpx;
  border-radius: 12rpx;
  background: $uni-color-warning-soft;
  font-size: $zx-font-caption;
  line-height: 1.6;
  color: $uni-color-warning;
}

.sp-foot {
  padding: 24rpx 24rpx 0;
  font-size: $zx-font-micro;
  line-height: 1.6;
  color: $uni-gray-400;
  text-align: center;
}

.sp-empty {
  flex: 1;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 16rpx;
  padding: 80rpx 40rpx;
}

.sp-empty-icon {
  width: 96rpx;
  height: 96rpx;
  opacity: 0.5;
}

.sp-empty-text {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
  text-align: center;
  line-height: 1.6;
}

.sp-actions {
  display: flex;
  gap: 12rpx;
  padding: 14rpx 24rpx calc(14rpx + env(safe-area-inset-bottom));
  background: transparent;
  border-top: none;
  flex-shrink: 0;
}

.sp-action {
  flex: 1;
  height: 76rpx;
  border-radius: 14rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-caption;
  font-weight: 600;
}

.sp-action--ghost {
  background: $uni-bg-color;
  color: $uni-gray-700;
  border: 1rpx solid $zx-black-60;
}

.sp-action--primary {
  flex: 1.4;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
}
</style>
