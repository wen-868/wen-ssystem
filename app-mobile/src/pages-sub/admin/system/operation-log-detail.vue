<template>
  <view class="log-detail-page">
    <!-- 顶部 -->
    <page-header title="操作日志详情" @back="goBack" />

    <view class="detail-content" v-if="logDetail">
      <!-- 操作类型 -->
      <view class="type-header">
        <view class="type-badge">
          <text class="badge-text">{{ logDetail.operationTypeName || '操作记录' }}</text>
        </view>
        <text class="log-id">记录编号 {{ logDetail.id }}</text>
      </view>

      <!-- 基础信息 -->
      <view class="info-card">
        <view class="info-row">
          <text class="info-label">操作人</text>
          <text class="info-value">{{ logDetail.operator }}</text>
        </view>
        <view class="info-row">
          <text class="info-label">操作时间</text>
          <text class="info-value">{{ formatFullTime(logDetail.createdAt) }}</text>
        </view>
        <view class="info-row">
          <text class="info-label">操作模块</text>
          <text class="info-value">{{ logDetail.moduleName || '系统' }}</text>
        </view>
        <view class="info-row" v-if="logDetail.bizNo">
          <text class="info-label">业务单号</text>
          <text class="info-value">{{ logDetail.bizNo }}</text>
        </view>
        <view class="info-row">
          <text class="info-label">IP地址</text>
          <text class="info-value">{{ logDetail.ip }}</text>
        </view>
      </view>

      <!-- 操作内容 -->
      <view class="content-card">
        <view class="card-title">
          <text class="title-text">操作内容</text>
        </view>
        <view class="content-body">
          <text class="content-text">{{ logDetail.content }}</text>
        </view>
      </view>

      <!-- 变更前数据 -->
      <view class="content-card" v-if="logDetail.beforeData">
        <view class="card-title">
          <text class="title-text">变更前数据</text>
        </view>
        <view class="detail-list">
          <view class="detail-row" v-for="(f, idx) in beforeFields" :key="idx">
            <text class="detail-key">{{ f.label }}</text>
            <text class="detail-val">{{ f.value }}</text>
          </view>
        </view>
      </view>

      <!-- 变更后数据 -->
      <view class="content-card" v-if="logDetail.afterData">
        <view class="card-title">
          <text class="title-text">变更后数据</text>
        </view>
        <view class="detail-list">
          <view class="detail-row" v-for="(f, idx) in afterFields" :key="idx">
            <text class="detail-key">{{ f.label }}</text>
            <text class="detail-val">{{ f.value }}</text>
          </view>
        </view>
      </view>
    </view>

    <view class="loading-state" v-if="loading">
      <text class="loading-text">加载中...</text>
    </view>

    <view class="empty-state" v-if="!loading && !logDetail">
      <text class="empty-text">加载失败</text>
      <text class="retry-btn" @tap="loadDetail">点击重试</text>
    </view>

    <view class="safe-bottom"></view>
  </view>
</template>

<script setup lang="ts">
import { computed, ref, onMounted } from 'vue'
import { operationLogApi, type OperationLog } from '@/api/modules/operation-logs'

const logDetail = ref<OperationLog | null>(null)
const loading = ref(true)
const DETAIL_KEY_LABELS: Record<string, string> = {
  orderNo: '单据编号', billNo: '单据编号', customerName: '客户', supplierName: '供应商',
  amount: '金额', totalAmount: '合计金额', status: '状态', remark: '备注', name: '名称',
  skuName: '商品', quantity: '数量', unitPrice: '单价', price: '价格', storeName: '门店',
  roleName: '岗位', username: '账号', mobile: '手机号', phone: '电话',
}
function keyLabel(key: string): string { return DETAIL_KEY_LABELS[key] || '信息' }
function fieldValue(value: unknown): string {
  if (value === null || value === undefined || value === '') return '暂无'
  if (typeof value === 'boolean') return value ? '是' : '否'
  if (Array.isArray(value)) return `${value.length} 项`
  if (typeof value === 'object') return Object.entries(value as Record<string, unknown>).map(([k, v]) => `${keyLabel(k)}：${fieldValue(v)}`).join('；')
  return String(value)
}
function parseFields(raw?: string): Array<{ label: string; value: string }> {
  if (!raw) return []
  try {
    const data = JSON.parse(raw)
    if (data && typeof data === 'object' && !Array.isArray(data)) return Object.entries(data as Record<string, unknown>).map(([k, v]) => ({ label: keyLabel(k), value: fieldValue(v) }))
    if (Array.isArray(data)) return [{ label: '明细', value: `${data.length} 项` }]
    return [{ label: '内容', value: fieldValue(data) }]
  } catch { return [{ label: '内容', value: String(raw) }] }
}
const beforeFields = computed(() => parseFields(logDetail.value?.beforeData))
const afterFields = computed(() => parseFields(logDetail.value?.afterData))


function formatFullTime(time: string): string {
  if (!time) return ''
  const date = new Date(time)
  const year = date.getFullYear()
  const month = String(date.getMonth() + 1).padStart(2, '0')
  const day = String(date.getDate()).padStart(2, '0')
  const hours = String(date.getHours()).padStart(2, '0')
  const minutes = String(date.getMinutes()).padStart(2, '0')
  const seconds = String(date.getSeconds()).padStart(2, '0')
  return `${year}-${month}-${day} ${hours}:${minutes}:${seconds}`
}

function goBack() {
  uni.navigateBack()
}

async function loadDetail() {
  const pages = getCurrentPages()
  const currentPage = pages[pages.length - 1]
  const options = (currentPage as any)?.options || {}
  const id = Number(options.id)

  if (!id) {
    uni.showToast({ title: '缺少必要信息，请返回重试', icon: 'none' })
    loading.value = false
    return
  }

  loading.value = true
  try {
    logDetail.value = await operationLogApi.getDetail(id)
  } catch (err) {
    console.error('加载操作日志详情失败:', err)
    logDetail.value = null
  } finally {
    loading.value = false
  }
}

onMounted(() => {
  loadDetail()
})
</script>

<style lang="scss" scoped>
.log-detail-page {
  min-height: 100vh;
  background: transparent;}

.top-bar {
  display: flex;
  justify-content: space-between;
  align-items: center;
  padding: 16rpx 24rpx;
  padding-top: calc(16rpx + var(--safe-top));
  background: $uni-bg-color;
  border-bottom: 1rpx solid $uni-gray-100;
}

.bar-left {
  display: flex;
  align-items: center;
  gap: $uni-spacing-sm;
}

.back-icon {
  font-size: $zx-font-subtitle;
  color: $uni-gray-700;
}

.bar-title {
  font-size: $zx-font-subtitle;
  font-weight: 600;
  color: $uni-gray-700;
}

.detail-content {
  padding: $uni-spacing-base;
}

.type-header {
  display: flex;
  justify-content: space-between;
  align-items: center;
  margin-bottom: 24rpx;
}

.type-badge {
  padding: 12rpx 32rpx;
  border-radius: 32rpx;
  background: $zx-antblue-100;
}

.badge-text {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-color-primary;
}

.log-id {
  font-size: $zx-font-body;
  color: $uni-gray-400;
}

.info-card,
.content-card {
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  margin-bottom: $uni-spacing-md;
  overflow: hidden;
  box-shadow: 0 2rpx 12rpx $zx-black-40;
}

.info-row {
  display: flex;
  justify-content: space-between;
  align-items: center;
  padding: $uni-spacing-md $uni-spacing-base;
  border-bottom: 1rpx solid $uni-bg-color-grey;
}

.info-row:last-child {
  border-bottom: none;
}

.info-label {
  font-size: $zx-font-body;
  color: $uni-gray-400;
  flex-shrink: 0;
}

.info-value {
  font-size: $zx-font-body;
  color: $uni-gray-700;
  font-weight: 500;
  text-align: right;
  flex: 1;
  margin-left: $uni-spacing-base;
  word-break: break-all;
}

.card-title {
  padding: $uni-spacing-md $uni-spacing-base;
  border-bottom: 1rpx solid $uni-bg-color-grey;
}

.title-text {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-gray-700;
}

.content-body {
  padding: $uni-spacing-base;
}

.content-text {
  font-size: $zx-font-body;
  color: $uni-gray-700;
  line-height: 1.8;
}

.detail-list { padding: 4rpx 32rpx 24rpx; }
.detail-row { display: flex; justify-content: space-between; align-items: flex-start; gap: 24rpx; padding: 14rpx 0; border-bottom: 1rpx solid rgba(0, 0, 0, 0.05); }
.detail-row:last-child { border-bottom: none; }
.detail-key { flex-shrink: 0; font-size: $zx-font-caption; color: $uni-gray-400; }
.detail-val { flex: 1; text-align: right; font-size: $zx-font-caption; color: $uni-gray-700; word-break: break-all; }
.detail-text {
  font-size: $zx-font-body;
  color: $uni-gray-500;
  line-height: 1.8;
  white-space: pre-wrap;
  word-break: break-all;
  font-family: monospace;
}

.loading-state {
  padding: 100rpx 0;
  text-align: center;
}

.loading-text {
  font-size: $zx-font-body;
  color: $uni-gray-400;
}

.empty-state {
  padding: 100rpx 0;
  text-align: center;
}

.empty-text {
  font-size: $zx-font-body;
  color: $uni-gray-400;
  display: block;
  margin-bottom: $uni-spacing-base;
}

.retry-btn {
  font-size: $zx-font-body;
  color: $uni-color-primary;
  padding: 12rpx 32rpx;
  border: 1rpx solid $uni-color-primary;
  border-radius: 32rpx;
}

.safe-bottom {
  height: 40rpx;
}
</style>
