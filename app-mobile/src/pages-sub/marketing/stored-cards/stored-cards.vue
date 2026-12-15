<template>
  <view class="sc-page">
    <page-header title="储值卡管理" @back="goBack" />

    <!-- 会员选择 -->
    <view class="sc-member-card">
      <view class="sc-section-head">
        <text class="sc-section-title">选择会员</text>
        <text class="sc-section-sub">先选择会员，再查询其储值卡</text>
      </view>

      <view class="sc-search">
        <image class="sc-search-icon" src="/static/icons/ic/search.svg" mode="aspectFit" />
        <input
          class="sc-search-input"
          v-model="memberKeyword"
          type="text"
          placeholder="搜索会员姓名 / 手机号"
          placeholder-class="sc-placeholder"
          confirm-type="search"
          @confirm="searchMembers"
        />
        <view class="sc-search-btn" @tap="searchMembers">搜索</view>
      </view>

      <view class="sc-member-list" v-if="memberOptions.length > 0">
        <view
          class="sc-member-item"
          v-for="item in memberOptions"
          :key="item.id"
          :class="{ 'sc-member-item--active': selectedMember?.id === item.id }"
          @tap="selectMember(item)"
        >
          <view class="sc-avatar">{{ (item.name || '会').charAt(0) }}</view>
          <view class="sc-member-info">
            <text class="sc-member-name">{{ item.name }}</text>
            <text class="sc-member-mobile">{{ item.mobile || '未登记手机号' }}</text>
          </view>
          <check-icon class="sc-member-check" v-if="selectedMember?.id === item.id" />
          <text class="sc-member-points" v-else>{{ formatNumber(item.totalPoints) }} 积分</text>
        </view>
      </view>

      <view class="sc-member-empty" v-else-if="memberSearched && !memberLoading">
        <text>未找到匹配会员</text>
      </view>

      <view class="sc-member-selected" v-if="selectedMember">
        <text class="sc-selected-label">当前会员</text>
        <text class="sc-selected-value">{{ selectedMember.name }} · {{ selectedMember.mobile || '未登记手机号' }}</text>
      </view>
    </view>

    <!-- 卡概览 -->
    <view class="sc-summary" v-if="selectedMember">
      <view class="sc-summary-main">
        <view class="sc-summary-copy">
          <text class="sc-summary-title">储值卡概览</text>
          <text class="sc-summary-sub">{{ selectedMember.name }} 的储值卡</text>
        </view>
        <view class="sc-summary-icon">
          <image src="/static/icons/fn-stored-card.svg" mode="aspectFit" />
        </view>
      </view>
      <view class="sc-summary-grid">
        <view class="sc-summary-metric">
          <text class="sc-summary-value">¥{{ formatMoney(totalBalance) }}</text>
          <text class="sc-summary-label">当前余额</text>
        </view>
        <view class="sc-summary-metric">
          <text class="sc-summary-value sc-summary-value--green">¥{{ formatMoney(totalRecharge) }}</text>
          <text class="sc-summary-label">累计充值</text>
        </view>
        <view class="sc-summary-metric">
          <text class="sc-summary-value sc-summary-value--muted">¥{{ formatMoney(totalConsume) }}</text>
          <text class="sc-summary-label">累计消费</text>
        </view>
      </view>
    </view>

    <!-- 金额输入：页面内联，不使用系统弹窗 -->
    <view class="sc-amount-inline" v-if="amountFormVisible">
      <text class="sc-amount-title">{{ amountTitle }}</text>
      <view class="sc-amount-row">
        <input
          class="sc-amount-input"
          v-model="amountValue"
          type="digit"
          :placeholder="amountPlaceholder"
          placeholder-class="sc-placeholder"
        />
        <view class="sc-amount-action" @tap="submitAmount">确认</view>
        <view class="sc-amount-action ghost" @tap="closeAmount">取消</view>
      </view>
    </view>

    <!-- 状态筛选 -->
    <view class="sc-toolbar" v-if="selectedMember">
      <view class="sc-tabs">
        <view
          class="sc-tab"
          v-for="tab in statusTabs"
          :key="tab.value"
          :class="{ 'sc-tab--active': activeStatus === tab.value }"
          @tap="activeStatus = tab.value"
        >{{ tab.label }}</view>
      </view>
    </view>

    <view class="sc-list-head" v-if="selectedMember">
      <text class="sc-list-title">储值卡列表</text>
      <text class="sc-list-count">{{ displayCards.length }} 张</text>
    </view>

    <view class="sc-loading" v-if="selectedMember && loading">加载中...</view>

    <view class="sc-list" v-else-if="selectedMember && displayCards.length > 0">
      <view class="sc-card" v-for="item in displayCards" :key="item.cardNo">
        <view class="sc-card-top">
          <view class="sc-card-no-wrap">
            <text class="sc-card-no">{{ item.cardNo }}</text>
            <text class="sc-card-date">{{ formatTime(item.createdAt) }}</text>
          </view>
          <text class="sc-status" :class="'sc-status--' + item.status">{{ item.statusText || statusLabel(item.status) }}</text>
        </view>

        <view class="sc-balance-row">
          <view class="sc-balance-main">
            <text class="sc-balance-label">卡内余额</text>
            <text class="sc-balance-value">¥{{ formatMoney(item.balance) }}</text>
          </view>
          <view class="sc-balance-side">
            <text class="sc-balance-side-label">累计充值</text>
            <text class="sc-balance-side-value">¥{{ formatMoney(item.totalRecharge || 0) }}</text>
          </view>
          <view class="sc-balance-side">
            <text class="sc-balance-side-label">累计消费</text>
            <text class="sc-balance-side-value">¥{{ formatMoney(item.totalConsume || 0) }}</text>
          </view>
        </view>

        <view class="sc-actions">
          <view class="sc-action sc-action--primary" @tap="goRecharge(item)">充值</view>
          <view class="sc-action" @tap="goRecords(item.cardNo)">记录</view>
          <view class="sc-action" v-if="item.status === 'active'" @tap="toggleLock(item)">冻结</view>
          <view class="sc-action" v-else-if="item.status === 'locked'" @tap="toggleLock(item)">解冻</view>
        </view>
      </view>
    </view>

    <view class="sc-empty" v-else-if="selectedMember && !loading">
      <image class="sc-empty-icon" src="/static/icons/ic/empty.svg" mode="aspectFit" />
      <text class="sc-empty-title">该会员暂无储值卡</text>
      <text class="sc-empty-sub">可在客户详情里为会员开卡并充值</text>
      <view class="sc-empty-btn" @tap="createCard">+ 为会员开卡</view>
    </view>

    <view class="sc-guide" v-else>
      <view class="sc-guide-icon">
        <image src="/static/icons/fn-stored-card.svg" mode="aspectFit" />
      </view>
      <text class="sc-guide-title">先选择会员</text>
      <text class="sc-guide-sub">输入会员姓名或手机号，查询其储值卡、余额和交易记录</text>
    </view>

    <view class="sc-bottom-space"></view>
  </view>
</template>

<script setup lang="ts">
import { businessSettingsState, formatMoneyNumber } from '@/utils/business-settings'
import { computed, reactive, ref } from 'vue'
import {
  storedCardApi,
  type MemberOption,
  type StoredCard,
} from '@/api/modules/stored-cards'

const memberKeyword = ref('')
const memberOptions = ref<MemberOption[]>([])
const selectedMember = ref<MemberOption | null>(null)
const memberSearched = ref(false)
const memberLoading = ref(false)
const loading = ref(false)
const cards = ref<StoredCard[]>([])

const activeStatus = ref<'all' | 'active' | 'locked' | 'disabled'>('all')
const statusTabs = [
  { value: 'all', label: '全部' },
  { value: 'active', label: '正常' },
  { value: 'locked', label: '冻结' },
  { value: 'disabled', label: '停用' },
] as const

const displayCards = computed(() => {
  if (activeStatus.value === 'all') return cards.value
  return cards.value.filter(item => item.status === activeStatus.value)
})

const totalBalance = computed(() => cards.value.reduce((sum, item) => sum + Number(item.balance || 0), 0))
const totalRecharge = computed(() => cards.value.reduce((sum, item) => sum + Number(item.totalRecharge || 0), 0))
const totalConsume = computed(() => cards.value.reduce((sum, item) => sum + Number(item.totalConsume || 0), 0))

function formatMoney(value: number): string {
  return formatMoneyNumber(value, businessSettingsState)
}

function formatNumber(value: number | string | undefined): string {
  return String(value ?? 0)
}

function formatTime(value?: string): string {
  if (!value) return '暂无'
  const text = String(value).replace('T', ' ')
  return text.slice(0, 16)
}

function statusLabel(status: StoredCard['status']): string {
  if (status === 'locked') return '冻结'
  if (status === 'disabled') return '停用'
  return '正常'
}

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/functions/functions' })
}

async function searchMembers() {
  const keyword = memberKeyword.value.trim()
  if (!keyword) {
    uni.showToast({ title: '请输入会员姓名或手机号', icon: 'none' })
    return
  }
  memberLoading.value = true
  memberSearched.value = true
  try {
    memberOptions.value = await storedCardApi.searchMembers(keyword)
  } catch (err) {
    console.error('搜索会员失败:', err)
    uni.showToast({ title: '搜索会员失败', icon: 'none' })
  } finally {
    memberLoading.value = false
  }
}

async function selectMember(item: MemberOption) {
  selectedMember.value = item
  activeStatus.value = 'all'
  memberOptions.value = []
  await loadCards()
}

async function loadCards() {
  if (!selectedMember.value) return
  loading.value = true
  try {
    const result = await storedCardApi.list({
      customerId: selectedMember.value.id,
      page: 1,
      pageSize: 100,
    })
    cards.value = result.list
  } catch (err) {
    console.error('加载储值卡失败:', err)
    cards.value = []
  } finally {
    loading.value = false
  }
}

const amountFormVisible = ref(false)
const amountTitle = ref('')
const amountPlaceholder = ref('')
const amountValue = ref('')
const amountAllowZero = ref(false)
let amountCallback: ((amount: number) => Promise<void>) | null = null

function openAmountForm(title: string, placeholder: string, callback: (amount: number) => Promise<void>, allowZero = false) {
  amountTitle.value = title
  amountPlaceholder.value = placeholder
  amountValue.value = ''
  amountAllowZero.value = allowZero
  amountCallback = callback
  amountFormVisible.value = true
}

function closeAmount() {
  amountFormVisible.value = false
  amountValue.value = ''
  amountCallback = null
}

async function submitAmount() {
  const amount = Number(amountValue.value)
  if (!Number.isFinite(amount) || amount < 0 || (!amountAllowZero.value && amount <= 0)) {
    uni.showToast({ title: '请输入正确金额', icon: 'none' })
    return
  }
  if (!amountCallback) return
  const callback = amountCallback
  try {
    await callback(amount)
    uni.showToast({ title: '操作成功', icon: 'success' })
    closeAmount()
    await loadCards()
  } catch (err) {
    console.error(`${amountTitle.value}失败:`, err)
    uni.showToast({ title: `${amountTitle.value}失败`, icon: 'none' })
  }
}

function goRecharge(item: StoredCard) {
  openAmountForm('储值卡充值', '请输入充值金额', amount => storedCardApi.recharge(item.cardNo, amount))
}

function createCard() {
  if (!selectedMember.value) return
  openAmountForm('为会员开卡', '请输入首次充值金额，可为 0', amount =>
    storedCardApi.createCard({
      customerId: selectedMember.value!.id,
      customerName: selectedMember.value!.name,
      initialAmount: amount,
    }), true
  )
}

function goRecords(cardNo: string) {
  uni.navigateTo({ url: `/pages-sub/marketing/stored-cards/recharge-records?cardNo=${encodeURIComponent(cardNo)}` })
}

async function toggleLock(item: StoredCard) {
  const isActive = item.status === 'active'
  const action = isActive ? '冻结' : '解冻'
  try {
    if (isActive) await storedCardApi.lock(item.cardNo)
    else await storedCardApi.unlock(item.cardNo)
    uni.showToast({ title: `${action}成功`, icon: 'success' })
    await loadCards()
  } catch (err) {
    console.error(`${action}储值卡失败:`, err)
    uni.showToast({ title: `${action}失败`, icon: 'none' })
  }
}
</script>

<style lang="scss" scoped>
.sc-page {
  min-height: 100vh;
  background: transparent;padding-bottom: calc(40rpx + env(safe-area-inset-bottom));
}

.sc-member-card,
.sc-summary {
  margin: $uni-spacing-base $uni-spacing-base 0;
  padding: 24rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.sc-section-head {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  gap: 16rpx;
}

.sc-section-title {
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color;
}

.sc-section-sub {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.sc-search {
  display: flex;
  align-items: center;
  gap: 12rpx;
  height: 72rpx;
  margin-top: 18rpx;
  padding: 0 10rpx 0 20rpx;
  background: $uni-bg-color-page;
  border-radius: 36rpx;
  border: 1rpx solid $zx-black-30;
}

.sc-search-icon {
  width: 28rpx;
  height: 28rpx;
  flex-shrink: 0;
}

.sc-search-input {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-body;
  color: $uni-text-color;
}

.sc-placeholder { color: $uni-gray-300; }

.sc-search-btn {
  height: 54rpx;
  padding: 0 22rpx;
  flex-shrink: 0;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: 27rpx;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-size: $zx-font-caption;
  font-weight: 600;
}

.sc-member-list {
  margin-top: 14rpx;
  max-height: 340rpx;
  overflow: hidden;
}

.sc-member-item {
  display: flex;
  align-items: center;
  gap: 14rpx;
  padding: 14rpx 12rpx;
  border-radius: $uni-border-radius-base;
  border-bottom: 1rpx solid $uni-gray-50;
}

.sc-member-item--active {
  background: $uni-color-primary-soft;
}

.sc-avatar {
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

.sc-member-info {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 4rpx;
}

.sc-member-name {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
}

.sc-member-mobile {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.sc-member-check {
  flex-shrink: 0;
  color: $uni-color-primary;
  font-size: $zx-font-body;
  font-weight: 700;
}

.sc-member-points {
  flex-shrink: 0;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.sc-member-empty {
  padding: 28rpx 0;
  text-align: center;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.sc-member-selected {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
  margin-top: 14rpx;
  padding: 14rpx 16rpx;
  border-radius: $uni-border-radius-base;
  background: $uni-color-success-soft;
}

.sc-selected-label {
  font-size: $zx-font-micro;
  color: $uni-color-success;
}

.sc-selected-value {
  flex: 1;
  min-width: 0;
  text-align: right;
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-color-success;
  word-break: break-all;
}

.sc-summary-main {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 20rpx;
}

.sc-summary-copy {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.sc-summary-title {
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color;
}

.sc-summary-sub {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.sc-summary-icon {
  width: 64rpx;
  height: 64rpx;
  flex-shrink: 0;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-color-primary-soft;
}

.sc-summary-icon image {
  width: 36rpx;
  height: 36rpx;
}

.sc-summary-grid {
  display: flex;
  gap: 10rpx;
  margin-top: 18rpx;
}

.sc-summary-metric {
  flex: 1;
  min-width: 0;
  padding: 16rpx 8rpx;
  border-radius: $uni-border-radius-base;
  background: $uni-bg-color-page;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 5rpx;
}

.sc-summary-value {
  font-size: $zx-font-subtitle;
  font-weight: 800;
  line-height: 1.1;
  color: $uni-text-color;
}

.sc-summary-value--green { color: $uni-color-success; }
.sc-summary-value--muted { color: $uni-gray-400; }

.sc-summary-label {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.sc-toolbar {
  margin: 20rpx $uni-spacing-base 0;
}

.sc-tabs {
  display: flex;
  gap: 8rpx;
  padding: 8rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-pill;
  border: 1rpx solid $zx-black-30;
}

.sc-tab {
  flex: 1;
  height: 58rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.sc-tab--active {
  background: $uni-text-color;
  color: $uni-text-color-inverse;
  font-weight: 600;
}

.sc-list-head {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  margin: 22rpx $uni-spacing-base 12rpx;
}

.sc-list-title {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.sc-list-count {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.sc-loading {
  padding: 90rpx 0;
  text-align: center;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.sc-list {
  padding: 0 $uni-spacing-base;
}

.sc-card {
  margin-bottom: 16rpx;
  padding: 22rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.sc-card-top {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 16rpx;
  padding-bottom: 14rpx;
  border-bottom: 1rpx dashed $uni-gray-200;
}

.sc-card-no-wrap {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 5rpx;
}

.sc-card-no {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
  font-family: 'SF Mono', 'Fira Code', monospace;
  word-break: break-all;
}

.sc-card-date {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.sc-status {
  flex-shrink: 0;
  padding: 5rpx 14rpx;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-micro;
  font-weight: 600;
}

.sc-status--active { background: $uni-color-success-soft; color: $uni-color-success; }
.sc-status--locked { background: $uni-color-warning-soft; color: $uni-color-warning; }
.sc-status--disabled { background: $uni-bg-color-soft; color: $uni-gray-400; }

.sc-balance-row {
  display: flex;
  align-items: flex-end;
  justify-content: space-between;
  gap: 12rpx;
  margin-top: 18rpx;
}

.sc-balance-main {
  flex: 1.2;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.sc-balance-side {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  align-items: flex-end;
  gap: 6rpx;
}

.sc-balance-label,
.sc-balance-side-label {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.sc-balance-value {
  font-size: $zx-font-title;
  font-weight: 800;
  line-height: 1;
  color: $uni-color-primary;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.sc-balance-side-value {
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-text-color;
}

.sc-actions {
  display: flex;
  gap: 10rpx;
  margin-top: 20rpx;
  padding-top: 14rpx;
  border-top: 1rpx solid $uni-gray-50;
}

.sc-action {
  flex: 1;
  height: 58rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: $uni-border-radius-pill;
  border: 1rpx solid $zx-black-30;
  background: $uni-bg-color-page;
  color: $uni-gray-600;
  font-size: $zx-font-caption;
}

.sc-action--primary {
  background: $uni-color-primary;
  border-color: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-weight: 600;
}

.sc-action:active { opacity: 0.72; }

.sc-empty,
.sc-guide {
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

.sc-empty-icon {
  width: 84rpx;
  height: 84rpx;
  opacity: 0.55;
}

.sc-empty-title,
.sc-guide-title {
  margin-top: 16rpx;
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.sc-empty-sub,
.sc-guide-sub {
  margin-top: 8rpx;
  font-size: $zx-font-caption;
  line-height: 1.55;
  color: $uni-gray-400;
}

.sc-empty-btn {
  margin-top: 22rpx;
  height: 64rpx;
  padding: 0 26rpx;
  border-radius: $uni-border-radius-pill;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-size: $zx-font-caption;
  font-weight: 600;
  line-height: 64rpx;
}

.sc-guide-icon {
  width: 94rpx;
  height: 94rpx;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-color-primary-soft;
}

.sc-guide-icon image {
  width: 48rpx;
  height: 48rpx;
}

.sc-amount-inline {
  margin: 0 $uni-spacing-base $uni-spacing-sm;
  padding: $uni-spacing-base;
  border-radius: $uni-border-radius-lg;
  background: $uni-bg-color;
  box-shadow: $uni-shadow-card-sm;
}
.sc-amount-title {
  display: block;
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
  margin-bottom: 12rpx;
}
.sc-amount-row {
  display: flex;
  align-items: center;
  gap: 12rpx;
}
.sc-amount-input {
  flex: 1;
  height: 68rpx;
  padding: 0 20rpx;
  border-radius: 34rpx;
  background: $uni-bg-color-page;
  font-size: $zx-font-body;
}
.sc-amount-action {
  height: 68rpx;
  padding: 0 26rpx;
  border-radius: 34rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-caption;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
}
.sc-amount-action.ghost {
  background: $uni-bg-color-page;
  color: $uni-gray-500;
}

.sc-bottom-space {
  height: calc(30rpx + env(safe-area-inset-bottom));
}
</style>
