<template>
  <view class="records-page">
    <page-header title="消费记录" @back="goBack" />

    <scroll-view class="records-list" scroll-y v-if="consumeList.length > 0">
      <view class="record-item" v-for="item in consumeList" :key="item.id">
        <view class="record-icon icon-consume">
          <text>-</text>
        </view>
        <view class="record-info">
          <view class="record-header">
            <text class="record-card-no">{{ item.cardNo }}</text>
            <text class="record-time">{{ item.createTime }}</text>
          </view>
          <view class="record-body">
            <text class="record-member">{{ item.memberName }}</text>
            <text class="record-order" v-if="item.orderNo">订单号: {{ item.orderNo }}</text>
          </view>
        </view>
        <view class="record-amount">
          <text class="amount-value">-¥{{ fmtPriceMoney(item.amount) }}</text>
        </view>
      </view>
    </scroll-view>

    <view class="empty-state" v-else>
      <image class="empty-icon ic" src="/static/icons/ic/empty.svg" mode="aspectFit"/>
      <text class="empty-text">暂无消费记录</text>
    </view>

    <view class="safe-bottom"></view>
  </view>
</template>

<script setup lang="ts">
import { businessSettingsState, formatMoneyNumber } from '@/utils/business-settings'
function fmtPriceMoney(v: any): string { return formatMoneyNumber(v, businessSettingsState) }
import { ref, onMounted } from 'vue'
import { storedCardApi, type ConsumeRecord } from '@/api/modules/stored-cards'

const consumeList = ref<ConsumeRecord[]>([])

function goBack() {
  uni.navigateBack()
}

async function loadRecords() {
  const pages = getCurrentPages()
  const currentPage = pages[pages.length - 1] as any
  const cardNo = String(currentPage.options?.cardNo ?? '')

  try {
    const result = await storedCardApi.consumeRecords({
      cardNo: cardNo || undefined,
      page: 1,
      pageSize: 100
    })
    consumeList.value = result.list
  } catch (err) {
    console.error('加载消费记录失败:', err)
  }
}

onMounted(() => {
  loadRecords()
})
</script>

<style lang="scss" scoped>
.records-page {
  min-height: 100vh;
  background: transparent;}

.page-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 20rpx 24rpx;
  background: $uni-bg-color;
  padding-top: calc(20rpx + var(--safe-top));
}

.back-btn {
  width: 64rpx;
  height: 64rpx;
  display: flex;
  align-items: center;
  justify-content: center;
}

.back-icon {
  font-size: $zx-font-title;
  color: $uni-gray-700;
}

.page-title {
  font-size: $zx-font-title;
  font-weight: 600;
  color: $uni-gray-700;
}

.header-right {
  width: 64rpx;
}

.records-list {
  padding: $uni-spacing-sm $uni-spacing-lg;
}

.record-item {
  display: flex;
  align-items: center;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  padding: $uni-spacing-md;
  margin-bottom: $uni-spacing-sm;
}

.record-icon {
  width: 56rpx;
  height: 56rpx;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  margin-right: $uni-spacing-sm;
}

.icon-consume {
  background: $uni-color-error-soft;
}

.icon-consume text {
  color: $uni-color-error;
  font-size: $zx-font-subtitle;
  font-weight: 700;
}

.record-info {
  flex: 1;
}

.record-header {
  display: flex;
  justify-content: space-between;
  align-items: center;
  margin-bottom: 8rpx;
}

.record-card-no {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-gray-700;
}

.record-time {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.record-body {
  display: flex;
  flex-direction: column;
}

.record-member {
  font-size: $zx-font-body;
  color: $uni-gray-500;
}

.record-order {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
  margin-top: 4rpx;
}

.record-amount {
  text-align: right;
}

.amount-value {
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-color-error;
}

.empty-state {
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 200rpx 0;
}

.empty-icon {
  font-size: $zx-icon-lg;
  color: $uni-gray-300;
  margin-bottom: $uni-spacing-md;
}

.empty-text {
  font-size: $zx-font-body;
  color: $uni-gray-300;
}

.safe-bottom {
  height: env(safe-area-inset-bottom);
}
</style>
