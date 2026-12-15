<template>
  <view class="ar-page">
    <page-header title="应收应付" @back="goBack" />

    <!-- 顶部模式切换 -->
    <view class="ar-mode-switch">
      <view
        class="ar-mode"
        :class="{ 'ar-mode--active': mode === 'receivable' }"
        @tap="switchMode('receivable')"
      >
        <text class="ar-mode-title">应收账款</text>
        <text class="ar-mode-sub">客户欠款</text>
      </view>
      <view
        class="ar-mode ar-mode--payable"
        :class="{ 'ar-mode--payable-active': mode === 'payable' }"
        @tap="switchMode('payable')"
      >
        <text class="ar-mode-title">应付账款</text>
        <text class="ar-mode-sub">供应商欠款</text>
      </view>
    </view>

    <!-- 概览 -->
    <view class="ar-summary" :class="{ 'ar-summary--payable': mode === 'payable' }">
      <view class="ar-summary-main">
        <view class="ar-summary-copy">
          <text class="ar-summary-title">{{ mode === 'receivable' ? '应收概览' : '应付概览' }}</text>
          <text class="ar-summary-sub">共 {{ totalCount }} 笔未结记录</text>
        </view>
        <view class="ar-summary-icon">
          <image :src="mode === 'receivable' ? '/static/icons/fn-receivable.svg' : '/static/icons/fn-settle.svg'" mode="aspectFit" />
        </view>
      </view>
      <view class="ar-summary-grid">
        <view class="ar-metric ar-metric--balance">
          <text class="ar-metric-value">¥{{ formatMoney(totalBalance) }}</text>
          <text class="ar-metric-label">{{ mode === 'receivable' ? '未收总额' : '未付总额' }}</text>
        </view>
        <view class="ar-metric ar-metric--total">
          <text class="ar-metric-value">¥{{ formatMoney(totalAmount) }}</text>
          <text class="ar-metric-label">{{ mode === 'receivable' ? '应收总额' : '应付总额' }}</text>
        </view>
        <view class="ar-metric ar-metric--settled">
          <text class="ar-metric-value">¥{{ formatMoney(totalSettled) }}</text>
          <text class="ar-metric-label">{{ mode === 'receivable' ? '已收总额' : '已付总额' }}</text>
        </view>
      </view>
    </view>

    <!-- 搜索与筛选 -->
    <view class="ar-search">
      <image class="ar-search-icon" src="/static/icons/ic/search.svg" mode="aspectFit" />
      <input
        class="ar-search-input"
        v-model="keyword"
        type="text"
        :placeholder="mode === 'receivable' ? '搜索客户 / 单号' : '搜索供应商 / 单号'"
        placeholder-class="ar-placeholder"
        confirm-type="search"
        @confirm="loadList(true)"
      />
      <image class="ar-search-clear" v-if="keyword" @tap="clearSearch" src="/static/icons/ic/clear.svg" mode="aspectFit" />
    </view>

    <view class="ar-filters">
      <view
        v-for="f in statusFilters"
        :key="f.value"
        class="ar-filter"
        :class="{ 'ar-filter--active': activeStatus === f.value }"
        @tap="switchStatus(f.value)"
      >{{ f.label }}</view>
    </view>

    <view class="ar-list-head">
      <text class="ar-list-title">{{ mode === 'receivable' ? '应收记录' : '应付记录' }}</text>
      <text class="ar-list-count">{{ displayList.length }} 条</text>
    </view>

    <view class="ar-loading" v-if="loading && list.length === 0">加载中...</view>

    <view class="ar-list" v-else-if="displayList.length > 0">
      <view class="ar-card" v-for="item in displayList" :key="item.id">
        <view class="ar-card-top">
          <view class="ar-party-wrap">
            <view class="ar-avatar">{{ partyName(item).charAt(0) }}</view>
            <view class="ar-party-info">
              <text class="ar-party-name">{{ partyName(item) }}</text>
              <text class="ar-source">{{ sourceTypeLabel(item.sourceType) }} · {{ item.sourceNo || '无关联单号' }}</text>
            </view>
          </view>
          <text class="ar-status" :class="'ar-status--' + item.status">{{ statusLabel(item.status) }}</text>
        </view>

        <view class="ar-amount-grid">
          <view class="ar-amount-cell">
            <text class="ar-amount-label">{{ mode === 'receivable' ? '应收金额' : '应付金额' }}</text>
            <text class="ar-amount-value">¥{{ formatMoney(item.totalAmount) }}</text>
          </view>
          <view class="ar-amount-cell">
            <text class="ar-amount-label">{{ mode === 'receivable' ? '已收' : '已付' }}</text>
            <text class="ar-amount-value ar-amount-value--success">¥{{ formatMoney(item.paidAmount) }}</text>
          </view>
          <view class="ar-amount-cell">
            <text class="ar-amount-label">{{ mode === 'receivable' ? '未收' : '未付' }}</text>
            <text class="ar-amount-value ar-amount-value--danger">¥{{ formatMoney(item.balance) }}</text>
          </view>
        </view>

        <view class="ar-card-foot">
          <text class="ar-due" :class="{ 'ar-due--overdue': isOverdue(item) }">
            到期日 {{ item.dueDate || '暂无' }}<text v-if="isOverdue(item)"> · 已逾期</text>
          </text>
          <text class="ar-detail" @tap="goDetail(item)">查看详情 ›</text>
        </view>
      </view>
    </view>

    <view class="ar-empty" v-else-if="!loading">
      <image class="ar-empty-icon" src="/static/icons/ic/empty.svg" mode="aspectFit" />
      <text class="ar-empty-title">{{ keyword ? '没有匹配的往来记录' : `暂无${mode === 'receivable' ? '应收' : '应付'}记录` }}</text>
      <text class="ar-empty-sub">业务单据产生欠款后会显示在这里</text>
    </view>

    <!-- 账龄分析 -->
    <view class="ar-aging">
      <view class="ar-aging-head">
        <text class="ar-aging-title">账龄分析</text>
        <text class="ar-aging-sub">{{ mode === 'receivable' ? '应收账款' : '应付账款' }}</text>
      </view>
      <view class="ar-aging-card">
        <view class="ar-aging-empty" v-if="agingList.length === 0">
          <text>暂无{{ mode === 'receivable' ? '应收' : '应付' }}账龄数据</text>
        </view>
        <view class="ar-aging-item" v-for="(item, index) in agingList" :key="item.range">
          <view class="ar-aging-row">
            <text class="ar-aging-range">{{ item.range }}</text>
            <text class="ar-aging-amount">¥{{ formatMoney(item.amount) }}</text>
          </view>
          <view class="ar-aging-track">
            <view
              class="ar-aging-fill"
              :class="'ar-aging-fill--' + Math.min(index + 1, 4)"
              :style="{ width: agingPercent(item) + '%' }"
            ></view>
          </view>
          <text class="ar-aging-count">{{ item.count || 0 }} 笔 · {{ agingPercent(item) }}%</text>
        </view>
      </view>
    </view>

    <view class="ar-dialog-mask" v-if="detailVisible" @tap="closeDetail">
      <view class="ar-dialog-sheet" @tap.stop>
        <view class="ar-dialog-head">
          <view class="ar-dialog-head-copy">
            <text class="ar-dialog-title">{{ detailMode === 'receivable' ? '应收详情' : '应付详情' }}</text>
            <text class="ar-dialog-sub" v-if="detailData">
              {{ detailData.partyName || '暂无' }} · {{ detailData.sourceNo || '无关联单号' }}
            </text>
          </view>
          <text class="ar-dialog-close" @tap="closeDetail">×</text>
        </view>
        <scroll-view class="ar-dialog-scroll" scroll-y>
          <view class="ar-dialog-state" v-if="detailLoading">正在加载详情...</view>
          <view class="ar-dialog-state" v-else-if="!detailData">暂无详情</view>
          <block v-else>
            <view class="ar-dialog-info">
              <view class="ar-dialog-row">
                <text class="ar-dialog-label">{{ detailMode === 'receivable' ? '客户' : '供应商' }}</text>
                <text class="ar-dialog-value">{{ detailData.partyName || '暂无' }}</text>
              </view>
              <view class="ar-dialog-row">
                <text class="ar-dialog-label">来源单号</text>
                <text class="ar-dialog-value">{{ detailData.sourceNo || '暂无' }}</text>
              </view>
              <view class="ar-dialog-row">
                <text class="ar-dialog-label">{{ detailMode === 'receivable' ? '应收金额' : '应付金额' }}</text>
                <text class="ar-dialog-value">¥{{ formatMoney(detailData.totalAmount) }}</text>
              </view>
              <view class="ar-dialog-row">
                <text class="ar-dialog-label">{{ detailMode === 'receivable' ? '已收金额' : '已付金额' }}</text>
                <text class="ar-dialog-value ar-dialog-value--success">¥{{ formatMoney(detailData.paidAmount) }}</text>
              </view>
              <view class="ar-dialog-row">
                <text class="ar-dialog-label">未结余额</text>
                <text class="ar-dialog-value ar-dialog-value--danger">¥{{ formatMoney(detailData.balance) }}</text>
              </view>
              <view class="ar-dialog-row">
                <text class="ar-dialog-label">到期日</text>
                <text class="ar-dialog-value">{{ detailData.dueDate || '暂无' }}</text>
              </view>
              <view class="ar-dialog-row">
                <text class="ar-dialog-label">状态</text>
                <text class="ar-dialog-value">{{ statusLabel(detailData.status) }}</text>
              </view>
              <view class="ar-dialog-row">
                <text class="ar-dialog-label">创建时间</text>
                <text class="ar-dialog-value">{{ detailData.createdAt || '暂无' }}</text>
              </view>
            </view>
            <view class="ar-writeoff-section">
              <text class="ar-writeoff-title">核销记录</text>
              <view class="ar-writeoff-item" v-for="(record, index) in detailData.writeoffs" :key="index">
                <view class="ar-writeoff-main">
                  <text class="ar-writeoff-no">{{ record.billNo || '未关联单据' }}</text>
                  <text class="ar-writeoff-amount">¥{{ formatMoney(record.writeoffAmount) }}</text>
                </view>
                <text class="ar-writeoff-date">{{ record.createdAt || '暂无' }}</text>
              </view>
              <view class="ar-dialog-state ar-dialog-state--small" v-if="detailData.writeoffs.length === 0">暂无核销记录</view>
            </view>
          </block>
        </scroll-view>
        <view class="ar-dialog-foot" v-if="canSettle">
          <button class="ar-dialog-btn" @tap="goSettle">{{ detailMode === 'receivable' ? '去收款' : '去付款' }}</button>
        </view>
      </view>
    </view>

    <view class="ar-bottom-space"></view>
  </view>
</template>

<script setup lang="ts">
import { businessSettingsState, formatMoneyNumber } from '@/utils/business-settings'
import { computed, ref } from 'vue'
import { onLoad, onShow } from '@dcloudio/uni-app'
import { receivableApi } from '@/api/modules/receivable'

type Mode = 'receivable' | 'payable'

interface ArItem {
  id: number
  partyName: string
  sourceType?: string
  sourceNo?: string
  totalAmount: number
  paidAmount: number
  balance: number
  dueDate?: string
  status: string
}

interface AgingItem {
  range: string
  amount: number
  count?: number
  proportion?: number
}

interface ArWriteoff {
  writeoffAmount: number
  billNo: string
  createdAt: string
}

interface ArDetail {
  id: number
  partyName: string
  sourceType: string
  sourceNo: string
  totalAmount: number
  paidAmount: number
  balance: number
  dueDate: string
  status: string
  createdAt: string
  writeoffs: ArWriteoff[]
}

const mode = ref<Mode>('receivable')
const keyword = ref('')
const activeStatus = ref('all')
const list = ref<ArItem[]>([])
const agingList = ref<AgingItem[]>([])
const loading = ref(false)
const detailVisible = ref(false)
const detailLoading = ref(false)
const detailMode = ref<Mode>('receivable')
const detailData = ref<ArDetail | null>(null)

const statusFilters = [
  { value: 'all', label: '全部' },
  { value: 'PENDING', label: '待结' },
  { value: 'PARTIAL', label: '部分结清' },
  { value: 'SETTLED', label: '已结清' },
] as const

const displayList = computed(() => {
  const k = keyword.value.trim().toLowerCase()
  if (!k) return list.value
  return list.value.filter((item) =>
    [item.partyName, item.sourceNo, item.sourceType].some((v) => String(v || '').toLowerCase().includes(k))
  )
})

const totalAmount = computed(() => list.value.reduce((sum, item) => sum + item.totalAmount, 0))
const totalSettled = computed(() => list.value.reduce((sum, item) => sum + item.paidAmount, 0))
const totalBalance = computed(() => list.value.reduce((sum, item) => sum + item.balance, 0))
const totalCount = computed(() => list.value.length)
const maxAgingAmount = computed(() => Math.max(1, ...agingList.value.map((item) => item.amount)))
const canSettle = computed(() => {
  const detail = detailData.value
  if (!detail || detail.balance <= 0 || !detail.sourceNo) return false
  const sourceType = detail.sourceType.toUpperCase()
  if (detailMode.value === 'receivable') {
    return !sourceType || sourceType.includes('SALE')
  }
  return !sourceType || sourceType.includes('PURCHASE')
})

function formatMoney(value: number): string {
  return formatMoneyNumber(Math.abs(Number(value || 0)), businessSettingsState)
}

function partyName(item: ArItem): string {
  return item.partyName || '暂无'
}

function sourceTypeLabel(type?: string): string {
  const code = String(type || '').toUpperCase()
  if (!code) return '业务单据'
  if (code.includes('SALE') || code.includes('ORDER')) return '销售单'
  if (code.includes('PURCHASE')) return '采购单'
  if (code.includes('RETURN')) return '退货单'
  return '业务单据'
}

function statusLabel(value: string): string {
  const map: Record<string, string> = {
    PENDING: '待结',
    PARTIAL: '部分结清',
    SETTLED: '已结清',
    CLEARED: '已结清',
    VOIDED: '已作废',
  }
  return map[value] || value || '待结'
}

function isOverdue(item: ArItem): boolean {
  if (!item.dueDate || item.balance <= 0) return false
  const due = new Date(String(item.dueDate).replace(/-/g, '/')).getTime()
  return Number.isFinite(due) && due < Date.now()
}

function agingPercent(item: AgingItem): number {
  return Math.max(0, Math.min(100, Math.round((item.amount / maxAgingAmount.value) * 100)))
}

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/functions/functions' })
}

function switchMode(next: Mode) {
  if (mode.value === next) return
  closeDetail()
  mode.value = next
  activeStatus.value = 'all'
  keyword.value = ''
  list.value = []
  loadList(true)
  loadAging()
}

function switchStatus(value: string) {
  activeStatus.value = value
  loadList(true)
}

function clearSearch() {
  keyword.value = ''
  loadList(true)
}

function mapArItem(r: any): ArItem {
  const total = Number(r.receivableAmount ?? r.payableAmount ?? r.totalAmount ?? 0)
  const paid = Number(r.receivedAmount ?? r.paidAmount ?? 0)
  const balance = Number(r.balance ?? Math.max(total - paid, 0))
  return {
    id: Number(r.id ?? 0),
    partyName: r.customerName ?? r.supplierName ?? '暂无',
    sourceType: r.sourceType ?? '',
    sourceNo: r.sourceNo ?? '',
    totalAmount: total,
    paidAmount: paid,
    balance,
    dueDate: r.dueDate ?? '',
    status: r.status ?? 'PENDING',
  }
}

function mapAging(r: any): AgingItem {
  return {
    range: r.agingGroup ?? r.range ?? r.rangeLabel ?? '',
    amount: Number(r.totalAmount ?? r.amount ?? 0),
    count: Number(r.cnt ?? r.count ?? 0),
    proportion: r.proportion != null ? Number(r.proportion) : undefined,
  }
}

async function loadList(reset = false) {
  if (loading.value) return
  loading.value = true
  try {
    const params: any = {
      page: 1,
      pageSize: 100,
      status: activeStatus.value === 'all' ? undefined : activeStatus.value,
    }
    const result = mode.value === 'receivable'
      ? await receivableApi.listReceivables(params)
      : await receivableApi.listPayables(params)
    list.value = result.list.map(mapArItem)
  } catch (err) {
    console.error('加载应收应付失败:', err)
    uni.showToast({ title: '加载失败', icon: 'none' })
  } finally {
    loading.value = false
  }
}

async function loadAging() {
  try {
    const rows = mode.value === 'receivable'
      ? await receivableApi.receivableAging()
      : await receivableApi.payableAging()
    agingList.value = rows.map(mapAging)
  } catch (err) {
    console.error('加载账龄失败:', err)
    agingList.value = []
  }
}

function mapWriteoff(r: any): ArWriteoff {
  return {
    writeoffAmount: Number(r.writeoffAmount ?? r.writeoff_amount ?? 0),
    billNo: String(r.receiptNo ?? r.paymentNo ?? r.receipt_no ?? r.payment_no ?? ''),
    createdAt: String(r.createdAt ?? r.created_at ?? ''),
  }
}

function mapArDetail(r: any): ArDetail {
  const total = Number(r.receivableAmount ?? r.receivable_amount ?? r.payableAmount ?? r.payable_amount ?? r.totalAmount ?? 0)
  const paid = Number(r.receivedAmount ?? r.received_amount ?? r.paidAmount ?? r.paid_amount ?? 0)
  return {
    id: Number(r.id ?? 0),
    partyName: String(r.customerName ?? r.customer_name ?? r.supplierName ?? r.supplier_name ?? '暂无'),
    sourceType: String(r.sourceType ?? r.source_type ?? ''),
    sourceNo: String(r.sourceNo ?? r.source_no ?? ''),
    totalAmount: total,
    paidAmount: paid,
    balance: Number(r.balance ?? Math.max(total - paid, 0)),
    dueDate: String(r.dueDate ?? r.due_date ?? ''),
    status: String(r.status ?? 'PENDING'),
    createdAt: String(r.createdAt ?? r.created_at ?? ''),
    writeoffs: Array.isArray(r.writeoffs) ? r.writeoffs.map(mapWriteoff) : [],
  }
}

async function goDetail(item: ArItem) {
  if (!item.id) {
    uni.showToast({ title: '记录缺少编号', icon: 'none' })
    return
  }
  detailMode.value = mode.value
  detailVisible.value = true
  detailLoading.value = true
  detailData.value = null
  try {
    const res = detailMode.value === 'receivable'
      ? await receivableApi.receivableDetail(item.id)
      : await receivableApi.payableDetail(item.id)
    detailData.value = mapArDetail(res || {})
  } catch (err) {
    console.error('加载往来详情失败:', err)
    uni.showToast({ title: '详情加载失败', icon: 'none' })
  } finally {
    detailLoading.value = false
  }
}

function closeDetail() {
  detailVisible.value = false
  detailLoading.value = false
  detailData.value = null
}

function goSettle() {
  const detail = detailData.value
  if (!detail || !canSettle.value) return
  const doc = detailMode.value === 'receivable' ? 'sale_receipt' : 'pur_payment'
  const source = encodeURIComponent(detail.sourceNo)
  closeDetail()
  uni.navigateTo({ url: `/pages/sales/settlement?doc=${doc}&source=${source}` })
}

onLoad((options) => {
  const keywordParam = String(options?.keyword || options?.customerName || '').trim()
  if (keywordParam) keyword.value = keywordParam
})

onShow(() => {
  loadList(true)
  loadAging()
})
</script>

<style lang="scss" scoped>
.ar-page {
  min-height: 100vh;
  background: transparent;padding-bottom: calc(40rpx + env(safe-area-inset-bottom));
}

.ar-mode-switch {
  display: flex;
  gap: 12rpx;
  margin: $uni-spacing-base $uni-spacing-base 0;
}

.ar-mode {
  flex: 1;
  min-width: 0;
  padding: 20rpx;
  border-radius: $uni-border-radius-lg;
  background: $uni-color-primary-soft;
  border: 1rpx solid $zx-primary-250;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.ar-mode--active {
  background: $uni-color-primary;
  border-color: $uni-color-primary;
}

.ar-mode--payable {
  background: $uni-color-warning-soft;
  border-color: $zx-amber-300;
}

.ar-mode--payable-active {
  background: $uni-color-warning;
  border-color: $uni-color-warning;
}

.ar-mode-title {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-color-primary;
}

.ar-mode--active .ar-mode-title,
.ar-mode--payable-active .ar-mode-title {
  color: $uni-text-color-inverse;
}

.ar-mode--payable .ar-mode-title { color: $uni-color-warning; }
.ar-mode--payable-active .ar-mode-title { color: $uni-text-color-inverse; }

.ar-mode-sub {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.ar-mode--active .ar-mode-sub,
.ar-mode--payable-active .ar-mode-sub {
  color: rgba(255, 255, 255, 0.82);
}

.ar-summary {
  margin: 16rpx $uni-spacing-base 0;
  padding: 24rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.ar-summary--payable {
  border-color: $zx-amber-300;
}

.ar-summary-main {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 20rpx;
}

.ar-summary-copy {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.ar-summary-title {
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color;
}

.ar-summary-sub {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.ar-summary-icon {
  width: 64rpx;
  height: 64rpx;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-color-primary-soft;
  flex-shrink: 0;
}

.ar-summary--payable .ar-summary-icon { background: $uni-color-warning-soft; }

.ar-summary-icon image {
  width: 36rpx;
  height: 36rpx;
}

.ar-summary-grid {
  display: flex;
  gap: 10rpx;
  margin-top: 18rpx;
}

.ar-metric {
  flex: 1;
  min-width: 0;
  padding: 16rpx 6rpx;
  border-radius: $uni-border-radius-base;
  background: $uni-bg-color-page;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 5rpx;
}

.ar-metric--balance { background: $uni-color-error-soft; }
.ar-metric--total { background: $uni-color-primary-soft; }
.ar-metric--settled { background: $uni-color-success-soft; }

.ar-metric-value {
  font-size: $zx-font-body;
  font-weight: 800;
  line-height: 1.1;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.ar-metric--balance .ar-metric-value { color: $uni-color-error; }
.ar-metric--total .ar-metric-value { color: $uni-color-primary; }
.ar-metric--settled .ar-metric-value { color: $uni-color-success; }

.ar-metric-label {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.ar-search {
  display: flex;
  align-items: center;
  gap: 12rpx;
  height: 72rpx;
  margin: 20rpx $uni-spacing-base 0;
  padding: 0 22rpx;
  background: $uni-bg-color;
  border-radius: 36rpx;
  border: 1rpx solid $zx-black-30;
}

.ar-search-icon {
  width: 28rpx;
  height: 28rpx;
  flex-shrink: 0;
}

.ar-search-input {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-body;
  color: $uni-text-color;
}

.ar-placeholder { color: $uni-gray-300; }

.ar-search-clear {
  width: 26rpx;
  height: 26rpx;
  flex-shrink: 0;
  opacity: 0.6;
}

.ar-filters {
  display: flex;
  gap: 10rpx;
  padding: 18rpx $uni-spacing-base 0;
}

.ar-filter {
  flex: 1;
  height: 56rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: $uni-border-radius-pill;
  background: $uni-bg-color;
  border: 1rpx solid $zx-black-30;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.ar-filter--active {
  background: $uni-text-color;
  border-color: $uni-text-color;
  color: $uni-text-color-inverse;
  font-weight: 600;
}

.ar-list-head {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  margin: 22rpx $uni-spacing-base 12rpx;
}

.ar-list-title {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.ar-list-count {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.ar-loading {
  padding: 80rpx 0;
  text-align: center;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.ar-list {
  padding: 0 $uni-spacing-base;
}

.ar-card {
  margin-bottom: 16rpx;
  padding: 22rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.ar-card-top {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
}

.ar-party-wrap {
  flex: 1;
  min-width: 0;
  display: flex;
  align-items: center;
  gap: 14rpx;
}

.ar-avatar {
  width: 56rpx;
  height: 56rpx;
  flex-shrink: 0;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-color-primary-soft;
  color: $uni-color-primary;
  font-size: $zx-font-caption;
  font-weight: 700;
}

.ar-party-info {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 5rpx;
}

.ar-party-name {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
  word-break: break-all;
}

.ar-source {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
  word-break: break-all;
}

.ar-status {
  flex-shrink: 0;
  padding: 5rpx 14rpx;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-micro;
  font-weight: 600;
}

.ar-status--PENDING { background: $uni-color-warning-soft; color: $uni-color-warning; }
.ar-status--PARTIAL { background: $uni-color-primary-soft; color: $uni-color-primary; }
.ar-status--SETTLED,
.ar-status--CLEARED { background: $uni-color-success-soft; color: $uni-color-success; }

.ar-amount-grid {
  display: flex;
  gap: 10rpx;
  margin-top: 18rpx;
}

.ar-amount-cell {
  flex: 1;
  min-width: 0;
  padding: 14rpx 6rpx;
  border-radius: $uni-border-radius-base;
  background: $uni-bg-color-page;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 5rpx;
}

.ar-amount-label {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.ar-amount-value {
  font-size: $zx-font-caption;
  font-weight: 700;
  color: $uni-text-color;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.ar-amount-value--success { color: $uni-color-success; }
.ar-amount-value--danger { color: $uni-color-error; }

.ar-card-foot {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
  margin-top: 18rpx;
  padding-top: 14rpx;
  border-top: 1rpx solid $uni-gray-50;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.ar-due--overdue { color: $uni-color-error; }

.ar-detail {
  color: $uni-color-primary;
  font-weight: 600;
}

.ar-empty {
  display: flex;
  flex-direction: column;
  align-items: center;
  margin: 24rpx $uni-spacing-base 0;
  padding: 60rpx 30rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  text-align: center;
}

.ar-empty-icon {
  width: 84rpx;
  height: 84rpx;
  opacity: 0.55;
}

.ar-empty-title {
  margin-top: 16rpx;
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.ar-empty-sub {
  margin-top: 8rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.ar-aging {
  margin: 24rpx $uni-spacing-base 0;
}

.ar-aging-head {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  margin-bottom: 12rpx;
}

.ar-aging-title {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.ar-aging-sub {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.ar-aging-card {
  padding: 22rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.ar-aging-empty {
  padding: 40rpx 0;
  text-align: center;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.ar-aging-item {
  padding: 16rpx 0;
  border-bottom: 1rpx solid $uni-gray-50;
}

.ar-aging-item:last-child {
  border-bottom: none;
  padding-bottom: 0;
}

.ar-aging-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
}

.ar-aging-range {
  font-size: $zx-font-caption;
  color: $uni-text-color;
}

.ar-aging-amount {
  font-size: $zx-font-caption;
  font-weight: 700;
  color: $uni-color-primary;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.ar-aging-track {
  height: 8rpx;
  margin-top: 10rpx;
  border-radius: 4rpx;
  background: $uni-gray-100;
  overflow: hidden;
}

.ar-aging-fill {
  height: 100%;
  border-radius: 4rpx;
  background: $uni-color-primary;
}

.ar-aging-fill--2 { background: $uni-color-warning; }
.ar-aging-fill--3 { background: $uni-color-warning; }
.ar-aging-fill--4 { background: $uni-color-error; }

.ar-aging-count {
  display: block;
  margin-top: 6rpx;
  font-size: $zx-font-micro;
  color: $uni-gray-300;
  text-align: right;
}

.ar-dialog-mask {
  position: fixed;
  top: 0;
  right: 0;
  bottom: 0;
  left: 0;
  z-index: 999;
  display: flex;
  align-items: flex-end;
  background: $zx-black-500;
}

.ar-dialog-sheet {
  width: 100%;
  max-height: 82vh;
  display: flex;
  flex-direction: column;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-sm $uni-border-radius-sm 0 0;
}

.ar-dialog-head {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 20rpx;
  padding: 24rpx 32rpx;
  border-bottom: 1rpx solid $uni-gray-100;
}

.ar-dialog-head-copy {
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.ar-dialog-title {
  font-size: $zx-font-subtitle;
  font-weight: 600;
  color: $uni-gray-700;
}

.ar-dialog-sub {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.ar-dialog-close {
  padding: 4rpx 12rpx;
  font-size: $zx-font-subtitle;
  color: $uni-gray-400;
}

.ar-dialog-scroll {
  flex: 1;
  max-height: 60vh;
  padding: 8rpx 32rpx 20rpx;
}

.ar-dialog-state {
  padding: 80rpx 0;
  text-align: center;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.ar-dialog-state--small {
  padding: 24rpx 0;
}

.ar-dialog-info {
  padding: 10rpx 0;
  border-bottom: 1rpx solid $uni-bg-color-grey;
}

.ar-dialog-row {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 24rpx;
  padding: 16rpx 0;
}

.ar-dialog-label {
  flex-shrink: 0;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.ar-dialog-value {
  flex: 1;
  text-align: right;
  font-size: $zx-font-body;
  color: $uni-gray-700;
  word-break: break-all;
}

.ar-dialog-value--success { color: $uni-color-success; }
.ar-dialog-value--danger { color: $uni-color-error; }

.ar-writeoff-section {
  padding-top: 20rpx;
}

.ar-writeoff-title {
  display: block;
  margin-bottom: 8rpx;
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-gray-700;
}

.ar-writeoff-item {
  padding: 18rpx 0;
  border-bottom: 1rpx solid $uni-bg-color-grey;
}

.ar-writeoff-item:last-child {
  border-bottom: none;
}

.ar-writeoff-main {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
}

.ar-writeoff-no {
  font-size: $zx-font-body;
  color: $uni-gray-700;
}

.ar-writeoff-amount {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-color-success;
}

.ar-writeoff-date {
  display: block;
  margin-top: 6rpx;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.ar-dialog-foot {
  padding: 18rpx 32rpx;
  padding-bottom: calc(18rpx + env(safe-area-inset-bottom));
  border-top: 1rpx solid $uni-gray-100;
}

.ar-dialog-btn {
  height: 78rpx;
  line-height: 78rpx;
  border: none;
  border-radius: $uni-border-radius-base;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-size: $zx-font-body;
  font-weight: 600;
}

.ar-dialog-btn::after {
  border: none;
}

.ar-bottom-space {
  height: calc(30rpx + env(safe-area-inset-bottom));
}
</style>
