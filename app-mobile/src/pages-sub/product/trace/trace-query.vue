<template>
    <view class="trace-page">
        <page-header title="溯源查询" @back="goBack" />

        <!-- 查询入口 -->
        <view class="trace-search-card">
            <view class="trace-search-head">
                <view class="trace-search-copy">
                    <text class="trace-search-title">追溯码查询</text>
                    <text class="trace-search-sub">扫描商品码或手动输入</text>
                </view>
                <view class="trace-scan-btn" :class="{ 'trace-scan-btn--busy': querying }" @tap="onScan">
                    <image class="trace-scan-icon" src="/static/icons/ic/scan.svg" mode="aspectFit" />
                    <text class="trace-scan-label">扫码</text>
                </view>
            </view>

            <view class="trace-input-row">
                <image class="trace-input-icon" src="/static/icons/ic/search.svg" mode="aspectFit" />
                <input
                    class="trace-input"
                    v-model="traceCode"
                    :focus="manualFocus"
                    type="text"
                    placeholder="输入或扫描追溯码"
                    placeholder-class="trace-placeholder"
                    confirm-type="search"
                    @confirm="onQuery"
                />
                <image
                    class="trace-clear"
                    v-if="traceCode"
                    @tap="clearCode"
                    src="/static/icons/ic/clear.svg"
                    mode="aspectFit"
                />
            </view>

            <view class="trace-query-btn" :class="{ 'trace-query-btn--disabled': querying }" @tap="onQuery">
                <text>{{ querying ? '查询中...' : '查询完整链路' }}</text>
            </view>
        </view>

        <!-- 初始引导 -->
        <view class="trace-guide" v-if="!chain && !notFound && !querying">
            <view class="trace-guide-icon">
                <image class="trace-guide-img" src="/static/icons/ic/scan.svg" mode="aspectFit" />
            </view>
            <text class="trace-guide-title">扫码或输入追溯码</text>
            <text class="trace-guide-sub">查询商品批次、流转节点与防伪信息</text>
            <view class="trace-guide-steps">
                <view class="trace-guide-step">
                    <text class="trace-guide-no">01</text>
                    <text>扫描追溯码</text>
                </view>
                <view class="trace-guide-line"></view>
                <view class="trace-guide-step">
                    <text class="trace-guide-no">02</text>
                    <text>查看完整链路</text>
                </view>
                <view class="trace-guide-line"></view>
                <view class="trace-guide-step">
                    <text class="trace-guide-no">03</text>
                    <text>核对防伪信息</text>
                </view>
            </view>
        </view>

        <!-- 未找到 -->
        <view class="trace-empty" v-else-if="notFound && !querying">
            <image class="trace-empty-icon" src="/static/icons/ic/search.svg" mode="aspectFit" />
            <text class="trace-empty-title">未查询到该追溯码</text>
            <text class="trace-empty-sub">请核实追溯码后重试</text>
            <view class="trace-empty-action" @tap="clearCode">重新输入</view>
        </view>

        <!-- 查询结果 -->
        <view class="trace-result" v-if="chain && !querying" id="trace-result">
            <view class="trace-verify-banner" v-if="verifyResult" :class="'trace-verify--' + verifyResult.result.toLowerCase()">
                <text class="trace-verify-title">{{ verifyResult.message }}</text>
                <text class="trace-verify-sub">扫码次数 {{ formatNumber(verifyResult.scanCount ?? chain.scanCount) }}</text>
            </view>

            <!-- 商品信息 -->
            <view class="trace-card">
                <view class="trace-card-head">
                    <view class="trace-product-title-wrap">
                        <text class="trace-product-name">{{ chain.skuName || '未知商品' }}</text>
                        <text class="trace-batch">{{ chain.batchNo ? '批次 ' + chain.batchNo : '批次未录入' }}</text>
                    </view>
                    <text class="trace-status" :class="'trace-status--' + statusTone(chain.currentStatus)">
                        {{ statusLabel(chain.currentStatus) }}
                    </text>
                </view>

                <view class="trace-code-row">
                    <text class="trace-code-label">追溯码</text>
                    <text class="trace-code">{{ chain.traceCode || '暂无' }}</text>
                    <text class="trace-copy" @tap="copyCode">复制</text>
                </view>

                <view class="trace-info-grid">
                    <view class="trace-info-item">
                        <text class="trace-info-label">生产日期</text>
                        <text class="trace-info-value">{{ chain.productionDate || '暂无' }}</text>
                    </view>
                    <view class="trace-info-item">
                        <text class="trace-info-label">有效期至</text>
                        <text class="trace-info-value" :class="{ 'trace-info-value--danger': isExpired(chain) }">
                            {{ chain.expiryDate || '暂无' }}
                        </text>
                    </view>
                    <view class="trace-info-item">
                        <text class="trace-info-label">保质期</text>
                        <text class="trace-info-value">{{ chain.shelfLifeDays ? chain.shelfLifeDays + ' 天' : '暂无' }}</text>
                    </view>
                    <view class="trace-info-item">
                        <text class="trace-info-label">当前位置</text>
                        <text class="trace-info-value">{{ chain.currentLocation || '暂无' }}</text>
                    </view>
                    <view class="trace-info-item">
                        <text class="trace-info-label">质检结果</text>
                        <text class="trace-info-value" :class="qualityTone(chain.qualityCheckResult)">
                            {{ qualityLabel(chain.qualityCheckResult) || '暂无' }}
                        </text>
                    </view>
                    <view class="trace-info-item">
                        <text class="trace-info-label">扫码次数</text>
                        <text class="trace-info-value">{{ formatNumber(chain.scanCount) }} 次</text>
                    </view>
                </view>

                <view class="trace-risk" v-if="Number(chain.fraudAlert) > 0">
                    <text class="trace-risk-title">防伪预警</text>
                    <text class="trace-risk-sub">该追溯码存在异常扫码记录，请谨慎核对</text>
                </view>

                <view class="trace-verify-btn" :class="{ 'trace-verify-btn--disabled': verifying }" @tap="onVerify">
                    <text>{{ verifying ? '验证中...' : '防伪验证' }}</text>
                </view>
            </view>

            <!-- 完整链路 -->
            <view class="trace-chain-card">
                <view class="trace-chain-head">
                    <view class="trace-chain-title-wrap">
                        <text class="trace-chain-title">完整追溯链路</text>
                        <text class="trace-chain-sub">共 {{ traceEvents.length }} 个流转节点</text>
                    </view>
                    <text class="trace-chain-badge" v-if="traceEvents.length > 0">全链路</text>
                </view>

                <view class="trace-timeline" v-if="traceEvents.length > 0">
                    <view class="trace-tl-item" v-for="(evt, idx) in traceEvents" :key="evt.id || idx">
                        <view class="trace-tl-left">
                            <text class="trace-tl-index">{{ String(idx + 1).padStart(2, '0') }}</text>
                            <view class="trace-tl-dot" :class="'trace-tl-dot--' + eventTone(evt)"></view>
                            <view class="trace-tl-line" v-if="idx < traceEvents.length - 1"></view>
                        </view>
                        <view class="trace-tl-body">
                            <view class="trace-tl-head">
                                <text class="trace-tl-type">{{ eventLabel(evt.eventType) }}</text>
                                <text class="trace-tl-time">{{ formatTime(evt.createdAt) }}</text>
                            </view>
                            <text class="trace-tl-status" v-if="eventTransition(evt)">{{ eventTransition(evt) }}</text>
                            <text class="trace-tl-remark" v-if="evt.remark">{{ evt.remark }}</text>
                            <view class="trace-tl-meta" v-if="evt.operatorName || evt.location">
                                <text class="trace-tl-meta-item" v-if="evt.operatorName">操作人 {{ evt.operatorName }}</text>
                                <text class="trace-tl-meta-item" v-if="evt.location">地点 {{ evt.location }}</text>
                            </view>
                        </view>
                    </view>
                </view>

                <view class="trace-chain-empty" v-else>
                    <text class="trace-chain-empty-title">暂无流转事件</text>
                    <text class="trace-chain-empty-sub">追溯码已登记，暂无流转记录</text>
                </view>
            </view>
        </view>

        <view class="trace-bottom-space"></view>
    </view>
</template>

<script setup lang="ts">
import { scanCode } from '@/native/scan'
import { computed, ref } from 'vue'
import {
  traceApi,
  type TraceChainEvent,
  type TraceChainResult,
  type TraceStatus,
  type TraceVerifyResult,
} from '@/api/modules/trace'

const traceCode = ref('')
const manualFocus = ref(false)
const querying = ref(false)
const verifying = ref(false)
const chain = ref<TraceChainResult | null>(null)
const notFound = ref(false)
const verifyResult = ref<TraceVerifyResult | null>(null)

const STATUS_MAP: Record<string, string> = {
  PRODUCED: '已生产',
  PURCHASED: '已采购',
  IN_STOCK: '已入库',
  OUT_STOCK: '已出库',
  TRANSFERRED: '已调拨',
  ALLOCATED: '已分配',
  ON_SHELF: '已上架',
  SOLD: '已销售',
  WHOLESALE_SOLD: '批发已售',
  DELIVERING: '配送中',
  SHIPPED: '已发货',
  RECEIVED: '已收货',
  DELIVERED: '已送达',
  RETURNED: '已退货',
  DESTROYED: '已销毁',
  EXPIRED: '已过期',
  RECALLED: '已召回',
}

const EVENT_MAP: Record<string, string> = {
  GENERATE: '生成追溯码',
  STATUS_CHANGE: '状态变更',
  PURCHASE_IN: '采购入库',
  SALE_OUT: '销售出库',
  TRANSFER_OUT: '调拨出库',
  TRANSFER_IN: '调拨入库',
  RETURN: '退货入库',
  RECALL: '召回',
  VERIFY: '防伪验证',
}

const QUALITY_MAP: Record<string, string> = {
  PASS: '合格',
  FAIL: '不合格',
  PENDING: '待检',
}

const traceEvents = computed<TraceChainEvent[]>(() => {
  const events = chain.value?.events || []
  return events.slice().sort((a, b) => {
    const at = new Date(String(a.createdAt)).getTime()
    const bt = new Date(String(b.createdAt)).getTime()
    return (Number.isNaN(at) ? 0 : at) - (Number.isNaN(bt) ? 0 : bt)
  })
})

function statusLabel(status: TraceStatus | string | null | undefined): string {
  if (!status) return '状态未知'
  return STATUS_MAP[status] || status
}

function eventLabel(type: string): string {
  return EVENT_MAP[type] || type || '流转节点'
}

function qualityLabel(result: string | null): string {
  return result ? QUALITY_MAP[result] || result : ''
}

function statusTone(status: TraceStatus | string): string {
  if (['EXPIRED', 'RECALLED', 'DESTROYED'].includes(status)) return 'danger'
  if (['SOLD', 'WHOLESALE_SOLD', 'DELIVERED', 'RETURNED'].includes(status)) return 'muted'
  return 'active'
}

function eventTone(evt: TraceChainEvent): string {
  if (evt.eventType === 'RECALL' || evt.toStatus === 'RECALLED') return 'danger'
  if (evt.eventType === 'GENERATE') return 'primary'
  const status = evt.toStatus || chain.value?.currentStatus || ''
  if (['EXPIRED', 'DESTROYED'].includes(status)) return 'danger'
  if (['SOLD', 'WHOLESALE_SOLD', 'DELIVERED', 'RETURNED'].includes(status)) return 'muted'
  return 'active'
}

function qualityTone(result: string | null): string {
  if (result === 'FAIL') return 'trace-info-value--danger'
  if (result === 'PENDING') return 'trace-info-value--warning'
  return ''
}

function isExpired(item: TraceChainResult): boolean {
  if (!item.expiryDate) return false
  return new Date(item.expiryDate).getTime() < Date.now()
}

function eventTransition(evt: TraceChainEvent): string {
  const from = evt.fromStatus ? statusLabel(evt.fromStatus) : ''
  const to = evt.toStatus ? statusLabel(evt.toStatus) : ''
  if (from && to) return `${from} → ${to}`
  return to || from
}

function formatNumber(value: number | string | null | undefined): string {
  return String(value ?? 0)
}

function formatTime(value?: string | Date | null): string {
  if (!value) return '暂无'
  const d = new Date(value)
  if (Number.isNaN(d.getTime())) return String(value)
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`
}

function normalizeCode(raw: string): string {
  const text = String(raw || '').trim()
  if (!text) return ''
  try {
    const url = new URL(text)
    const queryCode = url.searchParams.get('traceCode') || url.searchParams.get('trace_code') || url.searchParams.get('code')
    if (queryCode) return queryCode.trim()
    const lastSegment = url.pathname.split('/').filter(Boolean).pop()
    if (lastSegment) return decodeURIComponent(lastSegment)
  } catch {
    // 不是 URL，按纯追溯码处理
  }
  const matched = text.match(/[A-Za-z0-9][A-Za-z0-9_-]{5,}/)
  return matched ? matched[0] : text
}

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/functions/functions' })
}

function clearCode() {
  traceCode.value = ''
  chain.value = null
  notFound.value = false
  verifyResult.value = null
}

function showManualScanInput() {
  manualFocus.value = true
  uni.showToast({ title: '请在页面输入追溯码后查询', icon: 'none' })
  setTimeout(() => {
    manualFocus.value = false
  }, 300)
}

async function onScan() {
  if (querying.value) return
  // #ifdef H5
  // H5 预览无相机扫码能力，提供扫码枪/粘贴码兜底，避免按钮无响应。
  showManualScanInput()
  // #endif
  // #ifndef H5
  try {
    const result = await scanCode({ title: '扫描商品追溯码' })
    const code = normalizeCode(result?.code)
    if (!code) return
    traceCode.value = code
    await onQuery()
  } catch (err) {
    const message = (err as Error)?.message || '扫码失败'
    if (!/取消|cancel/i.test(message)) {
      uni.showToast({ title: message, icon: 'none' })
    }
  }
  // #endif
}

async function onQuery() {
  const code = normalizeCode(traceCode.value)
  if (!code) {
    uni.showToast({ title: '请输入追溯码', icon: 'none' })
    return
  }
  if (querying.value) return
  traceCode.value = code
  querying.value = true
  chain.value = null
  notFound.value = false
  verifyResult.value = null
  try {
    const result = await traceApi.queryChain(code)
    if (!result || !result.traceCode) {
      notFound.value = true
      return
    }
    chain.value = result
    setTimeout(() => {
      uni.pageScrollTo({ selector: '#trace-result', duration: 260 })
    }, 60)
  } catch (err: any) {
    if (err?.statusCode === 404) {
      notFound.value = true
    } else {
      uni.showToast({ title: err?.message || '查询失败，请稍后重试', icon: 'none' })
    }
  } finally {
    querying.value = false
  }
}

async function onVerify() {
  const code = traceCode.value.trim() || chain.value?.traceCode || ''
  if (!code) {
    uni.showToast({ title: '请输入追溯码', icon: 'none' })
    return
  }
  if (verifying.value) return
  verifying.value = true
  try {
    verifyResult.value = await traceApi.verify({ traceCode: code, scanType: 'ADMIN' })
  } catch (err) {
    uni.showToast({ title: '防伪验证失败，请稍后重试', icon: 'none' })
  } finally {
    verifying.value = false
  }
}

function copyCode() {
  const code = chain.value?.traceCode || traceCode.value
  if (!code) return
  uni.setClipboardData({
    data: code,
    success: () => uni.showToast({ title: '追溯码已复制', icon: 'none' }),
  })
}
</script>

<style lang="scss" scoped>
.trace-page {
  min-height: 100vh;
  background: transparent;padding-bottom: calc(40rpx + env(safe-area-inset-bottom));
}

.trace-search-card {
  margin: $uni-spacing-base $uni-spacing-base 0;
  padding: 24rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.trace-search-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 20rpx;
}

.trace-search-copy {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.trace-search-title {
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color;
}

.trace-search-sub {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.trace-scan-btn {
  width: 104rpx;
  height: 92rpx;
  flex-shrink: 0;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 4rpx;
  border-radius: $uni-border-radius-lg;
  background: $uni-color-primary-soft;
  border: 1rpx solid $zx-primary-250;
}

.trace-scan-btn:active { opacity: 0.75; }
.trace-scan-btn--busy { opacity: 0.5; }

.trace-scan-icon {
  width: 38rpx;
  height: 38rpx;
}

.trace-scan-label {
  font-size: $zx-font-micro;
  font-weight: 600;
  color: $uni-color-primary;
}

.trace-input-row {
  display: flex;
  align-items: center;
  gap: 12rpx;
  height: 76rpx;
  margin-top: 22rpx;
  padding: 0 22rpx;
  background: $uni-bg-color-page;
  border-radius: 38rpx;
  border: 1rpx solid $zx-black-30;
}

.trace-input-icon {
  width: 28rpx;
  height: 28rpx;
  flex-shrink: 0;
}

.trace-input {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-body;
  color: $uni-text-color;
}

.trace-placeholder { color: $uni-gray-300; }

.trace-clear {
  width: 26rpx;
  height: 26rpx;
  flex-shrink: 0;
  opacity: 0.6;
}

.trace-query-btn {
  height: 78rpx;
  margin-top: 18rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: $uni-border-radius-pill;
  background: $uni-text-color;
  color: $uni-text-color-inverse;
  font-size: $zx-font-body;
  font-weight: 600;
}

.trace-query-btn:active { opacity: 0.82; }
.trace-query-btn--disabled { opacity: 0.55; }

.trace-guide {
  display: flex;
  flex-direction: column;
  align-items: center;
  margin: 24rpx $uni-spacing-base 0;
  padding: 40rpx 28rpx 30rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
}

.trace-guide-icon {
  width: 96rpx;
  height: 96rpx;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-color-primary-soft;
}

.trace-guide-img {
  width: 46rpx;
  height: 46rpx;
}

.trace-guide-title {
  margin-top: 18rpx;
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.trace-guide-sub {
  margin-top: 8rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.trace-guide-steps {
  width: 100%;
  display: flex;
  align-items: center;
  justify-content: center;
  margin-top: 28rpx;
}

.trace-guide-step {
  flex: 1;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6rpx;
  font-size: $zx-font-micro;
  color: $uni-gray-500;
  text-align: center;
}

.trace-guide-no {
  font-size: $zx-font-micro;
  font-weight: 700;
  color: $uni-color-primary;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.trace-guide-line {
  width: 24rpx;
  height: 1rpx;
  background: $uni-gray-100;
  flex-shrink: 0;
  margin-bottom: 20rpx;
}

.trace-empty {
  display: flex;
  flex-direction: column;
  align-items: center;
  margin: 24rpx $uni-spacing-base 0;
  padding: 70rpx 32rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
}

.trace-empty-icon {
  width: 80rpx;
  height: 80rpx;
  opacity: 0.5;
}

.trace-empty-title {
  margin-top: 18rpx;
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
}

.trace-empty-sub {
  margin-top: 8rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.trace-empty-action {
  margin-top: 22rpx;
  height: 60rpx;
  padding: 0 26rpx;
  border-radius: $uni-border-radius-pill;
  border: 1rpx solid $uni-color-primary;
  color: $uni-color-primary;
  font-size: $zx-font-caption;
  line-height: 60rpx;
}

.trace-result {
  padding-top: 20rpx;
}

.trace-verify-banner {
  margin: 0 $uni-spacing-base 16rpx;
  padding: 20rpx 22rpx;
  border-radius: $uni-border-radius-base;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.trace-verify--success { background: $uni-color-success-soft; }
.trace-verify--invalid,
.trace-verify--not_found { background: $uni-bg-color-soft; }
.trace-verify--fraud_alert { background: $uni-color-error-soft; }
.trace-verify--expired { background: $uni-color-warning-soft; }

.trace-verify-title {
  font-size: $zx-font-body;
  font-weight: 700;
}

.trace-verify--success .trace-verify-title { color: $uni-color-success; }
.trace-verify--invalid .trace-verify-title,
.trace-verify--not_found .trace-verify-title { color: $uni-gray-600; }
.trace-verify--fraud_alert .trace-verify-title { color: $uni-color-error; }
.trace-verify--expired .trace-verify-title { color: $uni-color-warning; }

.trace-verify-sub {
  font-size: $zx-font-micro;
  color: $uni-gray-500;
}

.trace-card,
.trace-chain-card {
  margin: 0 $uni-spacing-base 16rpx;
  padding: 24rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.trace-card-head,
.trace-chain-head {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 18rpx;
}

.trace-product-title-wrap {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.trace-product-name {
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color;
  line-height: 1.35;
  word-break: break-all;
}

.trace-batch {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.trace-status {
  flex-shrink: 0;
  padding: 5rpx 14rpx;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-micro;
  font-weight: 600;
}

.trace-status--active { background: $uni-color-primary-soft; color: $uni-color-primary; }
.trace-status--muted { background: $uni-bg-color-soft; color: $uni-gray-500; }
.trace-status--danger { background: $uni-color-error-soft; color: $uni-color-error; }

.trace-code-row {
  display: flex;
  align-items: center;
  gap: 12rpx;
  margin-top: 20rpx;
  padding: 14rpx 16rpx;
  background: $uni-bg-color-page;
  border-radius: $uni-border-radius-base;
}

.trace-code-label {
  flex-shrink: 0;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.trace-code {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-text-color;
  font-family: 'SF Mono', 'Fira Code', monospace;
  word-break: break-all;
}

.trace-copy {
  flex-shrink: 0;
  font-size: $zx-font-micro;
  color: $uni-color-primary;
  font-weight: 600;
}

.trace-info-grid {
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  gap: 12rpx;
  margin-top: 18rpx;
}

.trace-info-item {
  min-width: 0;
  padding: 14rpx;
  border-radius: $uni-border-radius-base;
  background: $uni-bg-color-page;
  display: flex;
  flex-direction: row;
  align-items: center;
  justify-content: space-between;
  gap: 10rpx;
}

.trace-info-label {
  flex-shrink: 0;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.trace-info-value {
  min-width: 0;
  text-align: right;
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-text-color;
  line-height: 1.3;
  word-break: break-all;
}

.trace-info-value--danger { color: $uni-color-error; }
.trace-info-value--warning { color: $uni-color-warning; }

.trace-risk {
  margin-top: 16rpx;
  padding: 16rpx;
  border-radius: $uni-border-radius-base;
  background: $uni-color-error-soft;
  display: flex;
  flex-direction: column;
  gap: 4rpx;
}

.trace-risk-title {
  font-size: $zx-font-caption;
  font-weight: 700;
  color: $uni-color-error;
}

.trace-risk-sub {
  font-size: $zx-font-micro;
  color: $uni-color-error;
  opacity: 0.82;
}

.trace-verify-btn {
  height: 74rpx;
  margin-top: 18rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: $uni-border-radius-pill;
  border: 1rpx solid $uni-color-primary;
  color: $uni-color-primary;
  font-size: $zx-font-body;
  font-weight: 600;
}

.trace-verify-btn:active { opacity: 0.75; }
.trace-verify-btn--disabled { opacity: 0.5; }

.trace-chain-title-wrap {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.trace-chain-title {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.trace-chain-sub {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.trace-chain-badge {
  flex-shrink: 0;
  padding: 5rpx 12rpx;
  border-radius: $uni-border-radius-pill;
  background: $uni-color-success-soft;
  color: $uni-color-success;
  font-size: $zx-font-micro;
  font-weight: 600;
}

.trace-timeline {
  margin-top: 24rpx;
}

.trace-tl-item {
  display: flex;
  gap: 16rpx;
}

.trace-tl-left {
  width: 34rpx;
  flex-shrink: 0;
  display: flex;
  flex-direction: column;
  align-items: center;
}

.trace-tl-index {
  font-size: $zx-font-micro;
  color: $uni-gray-300;
  font-family: 'SF Mono', 'Fira Code', monospace;
  line-height: 1.2;
}

.trace-tl-dot {
  width: 14rpx;
  height: 14rpx;
  margin-top: 8rpx;
  border-radius: 50%;
  flex-shrink: 0;
}

.trace-tl-dot--primary { background: $uni-color-primary; box-shadow: 0 0 0 5rpx $uni-color-primary-soft; }
.trace-tl-dot--active { background: $uni-color-primary; }
.trace-tl-dot--muted { background: $uni-gray-300; }
.trace-tl-dot--danger { background: $uni-color-error; box-shadow: 0 0 0 5rpx $uni-color-error-soft; }

.trace-tl-line {
  width: 2rpx;
  flex: 1;
  min-height: 28rpx;
  margin: 6rpx 0;
  background: $uni-gray-100;
}

.trace-tl-body {
  flex: 1;
  min-width: 0;
  padding-bottom: 24rpx;
}

.trace-tl-head {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  gap: 12rpx;
}

.trace-tl-type {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
}

.trace-tl-time {
  flex-shrink: 0;
  font-size: $zx-font-micro;
  color: $uni-gray-300;
}

.trace-tl-status {
  display: block;
  margin-top: 7rpx;
  font-size: $zx-font-caption;
  font-weight: 500;
  color: $uni-color-primary;
}

.trace-tl-remark {
  display: block;
  margin-top: 7rpx;
  font-size: $zx-font-caption;
  line-height: 1.55;
  color: $uni-gray-500;
  word-break: break-all;
}

.trace-tl-meta {
  display: flex;
  flex-wrap: wrap;
  gap: 6rpx 18rpx;
  margin-top: 8rpx;
}

.trace-tl-meta-item {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.trace-chain-empty {
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 40rpx 20rpx 20rpx;
}

.trace-chain-empty-title {
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-gray-500;
}

.trace-chain-empty-sub {
  margin-top: 8rpx;
  font-size: $zx-font-micro;
  color: $uni-gray-300;
  text-align: center;
}

.trace-bottom-space {
  height: calc(30rpx + env(safe-area-inset-bottom));
}
</style>
