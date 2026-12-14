<template>
  <!-- 纯展示待办列表页，操作全部通过点击行进入对应业务页面 -->
  <view class="todos-page">
    <page-header title="待办事项" @back="goBack" />

    <scroll-view class="todo-scroll" scroll-y v-if="rows.length > 0">
      <view class="todo-panel">
        <view
          class="todo-row"
          v-for="row in rows"
          :key="row.key"
          @tap="openRow(row)"
        >
          <view class="todo-dot" :style="{ background: row.color }"></view>
          <view class="todo-row-info">
            <text class="todo-row-title">{{ row.title }}</text>
            <text class="todo-row-desc">{{ row.desc }}</text>
          </view>
          <text class="todo-card-badge" :style="{ color: row.color, background: row.soft }">{{ row.badge }}</text>
        </view>
      </view>
      <view class="safe-bottom"></view>
    </scroll-view>

    <view class="empty-state" v-else-if="!loading">
      <image class="empty-icon ic" src="/static/icons/ic/empty.svg" mode="aspectFit"/>
      <text class="empty-text">暂无待办事项</text>
    </view>

    <view class="safe-bottom"></view>
  </view>
</template>

<script setup lang="ts">
import { onMounted, ref } from 'vue'
import { ordersApi, storeSaleBillsApi, type OrderInfo } from '@/api/modules/orders'
import { notificationsApi } from '@/api/modules/notifications'
import { inventoryApi } from '@/api/modules/inventory'
import { buildTodoRows, type TodoOrder, type TodoRow } from '@/utils/todo-events'

const rows = ref<TodoRow[]>([])
const loading = ref(false)

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/home/home' })
}

function openRow(row: TodoRow) {
  uni.navigateTo({ url: row.path })
}

function goodsText(order: OrderInfo): string {
  const qty = Array.isArray(order.items)
    ? order.items.reduce((sum: number, item: any) => sum + Number(item.quantity ?? 0), 0)
    : 0
  const count = qty || Number(order.itemCount ?? 0)
  return count > 0 ? `${count} 件` : '—'
}

function retailTodoOrder(order: OrderInfo): TodoOrder {
  const status = String(order.status || '').toUpperCase()
  const paymentLabel = status === 'COMPLETED' || status === 'PAID' ? '已收款' : '待收款'
  let currentStep = '完成'
  if (status === 'PENDING_PAYMENT' || status === 'UNPAID') currentStep = '付款'
  else if (status === 'PENDING' || status === 'ACCEPTED' || status === 'WAIT_DELIVERY') currentStep = '接单'
  else if (status === 'DELIVERING') currentStep = '配送'
  return {
    orderNo: order.orderNo || '',
    customerName: order.customerName || '客户',
    amount: Number(order.totalAmount ?? order.receivableAmount ?? 0),
    goodsText: goodsText(order),
    paymentLabel,
    currentStep,
    actionPath: `/pages/orders/order-detail?orderNo=${encodeURIComponent(order.orderNo || '')}`,
  }
}

async function loadTodos() {
  loading.value = true
  try {
    const [alertResult, orderResult, billResult, noticeResult] = await Promise.all([
      inventoryApi.alerts().catch(() => []),
      ordersApi.list({ page: 1, pageSize: 50 }).catch(() => null),
      storeSaleBillsApi.list({ page: 1, pageSize: 100 }).catch(() => null),
      notificationsApi.list({ page: 1, pageSize: 50 }).catch(() => null),
    ])

    const billClosed = new Set(['DRAFT', 'VOIDED', 'CANCELLED', 'REFUNDED'])
    const orders: TodoOrder[] = [
      ...((orderResult?.list ?? []) as OrderInfo[]).map(retailTodoOrder),
      ...(billResult?.list ?? [])
        .filter((bill) => !billClosed.has(String(bill.businessStatus || bill.status || '').toUpperCase()))
        .filter((bill) => String(bill.collectionStatus || '').toUpperCase() !== 'PAID')
        .map((bill) => ({
          orderNo: bill.billNo || '',
          customerName: bill.partyName || '客户',
          amount: Number(bill.amount ?? 0),
          goodsText: Number(bill.itemCount ?? 0) > 0 ? `${bill.itemCount} 种` : '—',
          paymentLabel: '待收款',
          currentStep: '收款',
          actionPath: `/pages-sub/order/sales/sale-detail?billNo=${encodeURIComponent(bill.billNo || '')}&action=collect`,
        })),
    ]

    rows.value = buildTodoRows({
      alerts: alertResult,
      orders,
      notifications: (noticeResult?.list ?? []).filter((item) => item.type !== 'system'),
    })
  } catch (err) {
    console.error('加载待办失败:', err)
  } finally {
    loading.value = false
  }
}

onMounted(() => {
  loadTodos()
})
</script>

<style lang="scss" scoped>
.todos-page {
  min-height: 100vh;
  background: transparent;
}

.todo-scroll {
  height: calc(100vh - 180rpx);
}

.todo-panel {
  margin: 24rpx 32rpx;
  padding: 8rpx 24rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card;
}

.todo-row {
  display: flex;
  align-items: center;
  gap: 12rpx;
  padding: 22rpx 0;
  border-bottom: 1rpx dashed $uni-gray-100;
}

.todo-row:last-child {
  border-bottom: none;
}

.todo-dot {
  width: 12rpx;
  height: 12rpx;
  border-radius: 50%;
  flex-shrink: 0;
  box-shadow: 0 0 0 6rpx rgba(15, 23, 42, .03);
}

.todo-row-info {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 4rpx;
}

.todo-row-title {
  font-size: $zx-list-title-font;
  font-weight: $zx-info-weight;
  line-height: 1.35;
  color: $uni-text-color;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.todo-row-desc {
  font-size: $zx-list-desc-font;
  font-weight: $zx-info-weight;
  line-height: 1.35;
  color: $uni-gray-400;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.todo-card-badge {
  flex-shrink: 0;
  font-size: $zx-list-badge-font;
  font-weight: $zx-info-weight;
  padding: 4rpx 12rpx;
  border-radius: 999rpx;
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
