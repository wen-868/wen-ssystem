<template>
  <view class="reconciliation-page">
    <page-header title="财务对账" @back="goBack" />

    <view class="tab-bar">
      <view class="tab-item" :class="{ 'tab-item--active': activeTab === 'customer' }" @tap="switchTab('customer')">
        <text>客户对账</text>
      </view>
      <view class="tab-item" :class="{ 'tab-item--active': activeTab === 'supplier' }" @tap="switchTab('supplier')">
        <text>供应商对账</text>
      </view>
    </view>

    <view class="search-bar">
      <input class="search-input" type="text" v-model="keyword" placeholder="搜索名称" @input="onSearch" @confirm="onSearch" />
    </view>

    <scroll-view class="content-scroll" scroll-y @scrolltolower="onLoadMore">
      <view class="error-state" v-if="!loading && listError">
        <text class="error-text">{{ listError }}</text>
        <view class="retry-btn" @tap="retryCurrent">重试</view>
      </view>
      <template v-else>
        <view class="recon-card" v-for="item in currentList" :key="getKey(item)" @tap="goDetail(item)">
          <view class="card-top">
            <text class="party-name">{{ getPartyName(item) }}</text>
          <view class="status-tag" :class="reconciliationStatusClass(item.status)">
            <text class="status-tag-text">{{ reconciliationStatusText(item.status) }}</text>
            </view>
          </view>
          <view class="card-body">
            <view class="amount-row">
              <view class="amount-block">
                <text class="amount-label">对账总额</text>
                <text class="amount-value">{{ formatMoney(getTotalAmount(item)) }}</text>
              </view>
              <view class="amount-block">
                <text class="amount-label">已确认</text>
                <text class="amount-value text-success">{{ formatMoney(getConfirmed(item)) }}</text>
              </view>
              <view class="amount-block">
                <text class="amount-label">未确认</text>
                <text class="amount-value text-danger">{{ formatMoney(getUnconfirmed(item)) }}</text>
              </view>
            </view>
          </view>
          <view class="card-arrow">
            <text class="arrow-icon">></text>
          </view>
        </view>

        <view class="load-more" v-if="currentList.length > 0">
          <text class="load-more-text" v-if="loadingMore">加载中...</text>
          <text class="load-more-text" v-else-if="noMore">没有更多了</text>
        </view>
        <view class="empty-state" v-else-if="!loading">
          <text class="empty-text">暂无对账数据</text>
        </view>
      </template>
      <view class="safe-bottom"></view>
    </scroll-view>

    <view class="detail-modal" v-if="detailVisible" @tap="closeDetail">
      <view class="detail-content" @tap.stop>
        <view class="detail-header">
          <text class="detail-title">{{ detailData?.partyName || detailPartyName }} 对账详情</text>
          <text class="close-btn" @tap="closeDetail">X</text>
        </view>
        <scroll-view class="detail-scroll" scroll-y>
          <view class="error-state" v-if="!detailLoading && detailError">
            <text class="error-text">{{ detailError }}</text>
            <view class="retry-btn" @tap="fetchDetail">重试</view>
          </view>
          <view class="empty-state" v-else-if="detailLoading">
            <text class="empty-text">加载中...</text>
          </view>
          <template v-else>
            <view class="detail-info">
              <view class="detail-row">
                <text class="detail-label">对账总额</text>
                <text class="detail-value">{{ formatMoney(detailData?.totalAmount ?? 0) }}</text>
              </view>
              <view class="detail-row">
                <text class="detail-label">已收/付</text>
                <text class="detail-value">{{ formatMoney(detailData?.receivedAmount ?? 0) }}</text>
              </view>
              <view class="detail-row">
                <text class="detail-label">余额</text>
                <text class="detail-value text-danger">{{ formatMoney(detailData?.balance ?? 0) }}</text>
              </view>
              <view class="detail-row" v-if="detailData?.startDate">
                <text class="detail-label">起始日期</text>
                <text class="detail-value">{{ detailData.startDate }}</text>
              </view>
              <view class="detail-row" v-if="detailData?.endDate">
                <text class="detail-label">截止日期</text>
                <text class="detail-value">{{ detailData.endDate }}</text>
              </view>
            </view>
            <view class="records-section">
              <text class="records-title">对账记录</text>
              <view class="record-item" v-for="record in detailData?.records" :key="record.id">
                <view class="record-top">
                  <text class="record-no">{{ record.billNo }}</text>
                  <text class="record-type">{{ record.billType }}</text>
                </view>
                <view class="record-info">
                  <text class="record-amount" :class="{ 'text-success': record.amount > 0 }">{{ formatMoney(record.amount) }}</text>
                  <text class="record-date">{{ record.date }}</text>
                </view>
                <text class="record-remark" v-if="record.remark">{{ record.remark }}</text>
              </view>
              <view class="empty-state" v-if="!detailData?.records || detailData.records.length === 0">
                <text class="empty-text">暂无记录</text>
              </view>
            </view>
          </template>
        </scroll-view>
        <view class="detail-bottom">
          <!-- S3-230 入口权限门：确认对账 → POST /api/admin/reconciliation/{customer,supplier}/:id/confirm（report:finance）；本入口 id 为 fin-recon-confirm（注册表同源）；MOBILE-32F3 起点击前再过 buttonGate(['report:finance']) -->
          <button class="btn btn--primary btn--block" v-if="canEntry('fin-recon-confirm')" :disabled="!gateReconConfirm.enabled || confirming" @tap="gateReconConfirm.enabled && onConfirm()">确认对账</button>
        </view>
      </view>
    </view>
  </view>
</template>

<script setup lang="ts">
import { businessSettingsState, formatMoneyNumber } from '@/utils/business-settings'
// H5 页头返回：混合容器内与原生返回同语义（经 navigation/back Bridge，由原生按 WebView 历史
// 优先返回、无历史关闭容器回「我的」）；普通浏览器按既有页面栈处理；Bridge 失败不误跳 H5 页面。
async function goBack() {
  if (isHybridActive()) {
    try {
      await hybridCall('navigation', 'back', {})
    } catch {
      /* 原生未响应时不误跳 H5 页面，等待用户再次操作 */
    }
    return
  }
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/home/home' })
}

import { ref, computed, watch } from 'vue'
// S3-230 入口权限门 + MOBILE-32F3 按钮级预判：「确认对账」先按入口码显隐，再按自己的写码判定
// 码来源（后端实证）：reconciliation.routes.ts:14/:17 的 confirm 挂 report:finance
import { usePermissionGate } from '@/composables/usePermissionGate'

const { canEntry, buttonGate } = usePermissionGate()
const gateReconConfirm = buttonGate(['report:finance'])
import { ensureHybridRuntime, hybridCall, isHybridActive, isHybridRequested } from '@/utils/hybrid-runtime'
import {
  reconciliationApi,
  reconciliationStatusClass,
  reconciliationStatusText,
  type CustomerReconciliationItem,
  type SupplierReconciliationItem,
  type ReconciliationDetail,
} from '@/api/modules/reconciliation'

const activeTab = ref('customer')
const keyword = ref('')
const loading = ref(false)
const loadingMore = ref(false)
const page = ref(1)
const pageSize = 20
const listError = ref('')

const customerList = ref<CustomerReconciliationItem[]>([])
const supplierList = ref<SupplierReconciliationItem[]>([])
const loaded = ref<{ customer: boolean; supplier: boolean }>({ customer: false, supplier: false })

const activeRows = computed<any[]>(() => activeTab.value === 'customer' ? customerList.value : supplierList.value)
// 后端对账列表不支持服务端搜索/分页：搜索、分页都在已获取的真实全量行上本地完成。
const filteredList = computed<any[]>(() => {
  const kw = keyword.value.trim().toLowerCase()
  if (!kw) return activeRows.value
  return activeRows.value.filter((item) => getPartyName(item).toLowerCase().includes(kw))
})
// 分页只扩大当前窗口（slice），不重复追加同一批数据。
const currentList = computed<any[]>(() => filteredList.value.slice(0, page.value * pageSize))
const noMore = computed(() => currentList.value.length >= filteredList.value.length)

watch(keyword, () => { page.value = 1 })

const detailVisible = ref(false)
const detailLoading = ref(false)
const detailError = ref('')
const detailData = ref<ReconciliationDetail | null>(null)
const currentPartyId = ref(0)
const detailPartyName = ref('')
const confirming = ref(false)

function safeErrorMessage(err: any, fallback: string): string {
  const raw = String(err?.message ?? '').trim()
  if (!raw || raw.length > 48) return fallback
  if (/token|csrf|bearer|exception|stack|\bat\s|\/api\/|https?:\/\/|[\\/]/i.test(raw)) return fallback
  return raw
}

function formatMoney(val: number | string): string {
  return '¥' + formatMoneyNumber(val, businessSettingsState)
}

function getKey(item: any): number {
  return item.customerId ?? item.supplierId ?? 0
}
function getPartyName(item: any): string {
  return item.customerName ?? item.supplierName ?? '暂无'
}
function getTotalAmount(item: any): number {
  return item.totalAmount ?? 0
}
function getConfirmed(item: any): number {
  return item.confirmedAmount ?? 0
}
function getUnconfirmed(item: any): number {
  return item.unconfirmedAmount ?? 0
}
function switchTab(tab: string) {
  activeTab.value = tab
  page.value = 1
  listError.value = ''
  if (tab === 'customer' && !loaded.value.customer && !loading.value) void loadCustomer()
  if (tab === 'supplier' && !loaded.value.supplier && !loading.value) void loadSupplier()
}

function onSearch() {
  // 搜索在已获取的真实全量行上本地过滤，不发请求、不重复追加。
  page.value = 1
}

async function loadCustomer(): Promise<boolean> {
  loading.value = true
  listError.value = ''
  try {
    const result = await reconciliationApi.listCustomerReconciliation()
    customerList.value = result.list
    loaded.value.customer = true
    return true
  } catch (err) {
    // 失败不渲染样例数据：清空列表并按真实错误展示错误态 + 重试。
    customerList.value = []
    loaded.value.customer = false
    listError.value = safeErrorMessage(err, '加载失败，请稍后重试')
    return false
  } finally {
    loading.value = false
  }
}

async function loadSupplier(): Promise<boolean> {
  loading.value = true
  listError.value = ''
  try {
    const result = await reconciliationApi.listSupplierReconciliation()
    supplierList.value = result.list
    loaded.value.supplier = true
    return true
  } catch (err) {
    supplierList.value = []
    loaded.value.supplier = false
    listError.value = safeErrorMessage(err, '加载失败，请稍后重试')
    return false
  } finally {
    loading.value = false
  }
}

function retryCurrent() {
  if (loading.value) return
  void bootstrap()
}

function onLoadMore() {
  if (loadingMore.value || noMore.value) return
  // 本地扩大当前窗口（已获取真实行的 slice），不再请求服务端、不追加重复数据。
  page.value += 1
}

async function goDetail(item: any) {
  const partyId = getKey(item)
  if (!Number.isSafeInteger(partyId) || partyId <= 0) {
    uni.showToast({ title: '对账对象信息无效', icon: 'none' })
    return
  }
  currentPartyId.value = partyId
  detailPartyName.value = getPartyName(item)
  detailData.value = null
  detailError.value = ''
  detailVisible.value = true
  await fetchDetail()
}

async function fetchDetail() {
  if (detailLoading.value) return
  detailLoading.value = true
  detailError.value = ''
  try {
    const detail = activeTab.value === 'customer'
      ? await reconciliationApi.customerDetail(currentPartyId.value)
      : await reconciliationApi.supplierDetail(currentPartyId.value)
    detailData.value = detail
  } catch (err) {
    // 详情失败保持弹层并展示真实错误 + 重试；不回退样例数据。
    detailData.value = null
    detailError.value = safeErrorMessage(err, '加载失败，请稍后重试')
  } finally {
    detailLoading.value = false
  }
}

function closeDetail() {
  detailVisible.value = false
  detailLoading.value = false
  detailError.value = ''
  detailData.value = null
}

async function onConfirm() {
  // MOBILE-32F3：写请求发出前必须过按钮门（卡§三.2 不得"点了才 403"；denied/unavailable 均失败关闭）
  if (!gateReconConfirm.value.enabled) {
    uni.showToast({ title: gateReconConfirm.value.hint, icon: 'none' })
    return
  }
  if (confirming.value) return
  confirming.value = true
  try {
    if (activeTab.value === 'customer') {
      await reconciliationApi.confirmCustomer(currentPartyId.value)
    } else {
      await reconciliationApi.confirmSupplier(currentPartyId.value)
    }
  } catch (err) {
    // 失败保持详情与真实错误提示；服务端 403 不清合法会话、不伪造成功。
    uni.showToast({ title: safeErrorMessage(err, '确认失败，请稍后重试'), icon: 'none' })
    confirming.value = false
    return
  }
  // 成功后关闭详情，并从服务端重新读取当前 tab 的真实列表（不直接本地改状态伪造成功）。
  closeDetail()
  const refreshed = activeTab.value === 'customer' ? await loadCustomer() : await loadSupplier()
  confirming.value = false
  if (refreshed) uni.showToast({ title: '确认成功', icon: 'success' })
  else uni.showToast({ title: '对账已提交，列表刷新失败，请重试', icon: 'none' })
}

async function bootstrap() {
  if (isHybridRequested()) {
    // App 混合容器：先完成真实握手 + 白名单上下文（含原生会话校验），再拉取真实数据；
    // 握手未完成/失败/超时/原生未登录 → fail-closed，不显示业务数据（容器级安全错误态负责兜底）。
    const ok = await ensureHybridRuntime()
    if (!ok || !isHybridActive()) {
      listError.value = '当前环境暂时无法打开页面，请稍后重试'
      return
    }
  }
  if (activeTab.value === 'customer') await loadCustomer()
  else await loadSupplier()
}

void bootstrap()
</script>

<style lang="scss" scoped>
.reconciliation-page { min-height: 100vh; background: transparent;display: flex; flex-direction: column; }
.page-header { padding: 24rpx 32rpx; padding-top: calc(24rpx + var(--safe-top)); background: $uni-bg-color; }
.header-title { font-size: $zx-font-title; font-weight: 700; color: $uni-gray-700; }
.tab-bar { display: flex; background: $uni-bg-color; border-bottom: 1rpx solid $uni-gray-100; }
.tab-item { flex: 1; text-align: center; padding: 24rpx 0; font-size: $zx-font-body; color: $uni-gray-500; position: relative; }
.tab-item--active { color: $uni-color-primary; font-weight: 600; }
.tab-item--active::after { content: ''; position: absolute; bottom: 0; left: 30%; right: 30%; height: 4rpx; background: $uni-color-primary; border-radius: 2rpx; }
.search-bar { padding: 16rpx 24rpx; background: $uni-bg-color; }
.search-input { width: 100%; height: 64rpx; background: $uni-bg-color-page; border-radius: 32rpx; padding: 0 32rpx; font-size: $zx-font-body; }
.content-scroll { flex: 1; padding: 0 $uni-spacing-lg; }
.recon-card { position: relative; background: $uni-bg-color; border-radius: $uni-border-radius-xs; padding: $uni-spacing-base; margin-bottom: $uni-spacing-md; margin-top: $uni-spacing-sm; box-shadow: $uni-shadow-card-sm; }
.card-top { display: flex; justify-content: space-between; align-items: center; margin-bottom: $uni-spacing-sm; padding-bottom: $uni-spacing-sm; border-bottom: 1rpx solid $uni-gray-100; }
.party-name { font-size: $zx-font-subtitle; font-weight: 600; color: $uni-gray-700; }
.status-tag { padding: 4rpx 16rpx; border-radius: 8rpx; }
.status-tag--pending { background: $zx-orange2-100; }
.status-tag--confirmed { background: $zx-antgreen-100; }
.status-tag--disputed { background: $zx-antred-100; }
.status-tag--unknown { background: $uni-bg-color-page; }
.status-tag-text { font-size: $zx-font-caption; }
.status-tag--pending .status-tag-text { color: $uni-color-warning; }
.status-tag--confirmed .status-tag-text { color: $uni-color-success; }
.status-tag--disputed .status-tag-text { color: $uni-color-error; }
.status-tag--unknown .status-tag-text { color: $uni-gray-500; }
.card-body { }
.amount-row { display: flex; gap: $uni-spacing-sm; }
.amount-block { flex: 1; display: flex; flex-direction: column; align-items: center; }
.amount-label { font-size: $zx-font-caption; color: $uni-gray-400; margin-bottom: 6rpx; }
.amount-value { font-size: $zx-font-body; font-weight: 600; color: $uni-gray-700; }
.text-danger { color: $uni-color-error; }
.text-success { color: $uni-color-success; }
.card-arrow { position: absolute; right: 24rpx; top: 50%; transform: translateY(-50%); }
.arrow-icon { font-size: $zx-font-body; color: $uni-gray-300; }
.load-more { text-align: center; padding: $uni-spacing-base 0; }
.load-more-text { font-size: $zx-font-caption; color: $uni-gray-300; }
.empty-state { display: flex; justify-content: center; padding: 100rpx 0; }
.empty-text { font-size: $zx-font-body; color: $uni-gray-300; }
.error-state { display: flex; flex-direction: column; align-items: center; justify-content: center; padding: 80rpx 32rpx; }
.error-text { font-size: $zx-font-body; color: $uni-gray-500; text-align: center; margin-bottom: 24rpx; }
.retry-btn { padding: 12rpx 48rpx; border-radius: 32rpx; border: 1rpx solid $uni-color-primary; color: $uni-color-primary; font-size: $zx-font-body; }
.safe-bottom { height: 40rpx; }
.detail-modal { position: fixed; top: 0; left: 0; right: 0; bottom: 0; background: $zx-black-500; z-index: 999; display: flex; align-items: flex-end; }
.detail-content { width: 100%; max-height: 80vh; background: $uni-bg-color; border-radius: $uni-border-radius-sm $uni-border-radius-sm 0 0; display: flex; flex-direction: column; }
.detail-header { display: flex; justify-content: space-between; align-items: center; padding: 24rpx 32rpx; border-bottom: 1rpx solid $uni-gray-100; }
.detail-title { font-size: $zx-font-subtitle; font-weight: 600; color: $uni-gray-700; }
.close-btn { font-size: $zx-font-subtitle; color: $uni-gray-400; padding: 8rpx 16rpx; }
.detail-scroll { flex: 1; max-height: 50vh; padding: $uni-spacing-sm $uni-spacing-lg; }
.detail-info { padding: $uni-spacing-sm 0; border-bottom: 1rpx solid $uni-gray-100; }
.detail-row { display: flex; justify-content: space-between; padding: $uni-spacing-xs 0; }
.detail-label { font-size: $zx-font-body; color: $uni-gray-400; }
.detail-value { font-size: $zx-font-body; color: $uni-gray-700; font-weight: 500; }
.records-section { padding: $uni-spacing-sm 0; }
.records-title { font-size: $zx-font-body; font-weight: 600; color: $uni-gray-700; display: block; margin-bottom: $uni-spacing-sm; }
.record-item { padding: $uni-spacing-sm 0; border-bottom: 1rpx solid $uni-bg-color-grey; }
.record-top { display: flex; justify-content: space-between; align-items: center; margin-bottom: $uni-spacing-xs; }
.record-no { font-size: $zx-font-body; color: $uni-gray-700; }
.record-type { font-size: $zx-font-caption; color: $uni-color-primary; background: $zx-antblue-80; padding: 2rpx $uni-spacing-sm; border-radius: 6rpx; }
.record-info { display: flex; justify-content: space-between; }
.record-amount { font-size: $zx-font-body; font-weight: 600; color: $uni-gray-700; }
.record-date { font-size: $zx-font-caption; color: $uni-gray-400; }
.record-remark { font-size: $zx-font-caption; color: $uni-gray-400; margin-top: 4rpx; }
.detail-bottom { padding: $uni-spacing-sm $uni-spacing-lg; padding-bottom: calc(16rpx + env(safe-area-inset-bottom)); border-top: 1rpx solid $uni-gray-100; }
.btn { height: 80rpx; line-height: 80rpx; border-radius: 12rpx; font-size: $zx-font-body; text-align: center; border: none; }
.btn--primary { background: $uni-color-primary; color: $uni-text-color-inverse; }
.btn--block { width: 100%; }
</style>
