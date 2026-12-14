<template>
  <view class="price-manage-page">
    <page-header title="价格管理" @back="goBack" />

    <!-- 概览卡片 -->
    <view class="overview-card">
      <view class="overview-item">
        <text class="overview-value">{{ levelList.length }}</text>
        <text class="overview-label">价格体系</text>
      </view>
      <view class="overview-divider"></view>
      <view class="overview-item">
        <text class="overview-value">{{ enabledCount }}</text>
        <text class="overview-label">启用中</text>
      </view>
      <view class="overview-divider"></view>
      <view class="overview-item" @tap="goBatchLogs">
        <text class="overview-value">{{ batchCount }}</text>
        <text class="overview-label">调价记录</text>
      </view>
    </view>

    <!-- 价格体系列表 -->
    <!-- 批量调价入口已去重：唯一入口在商品页操作卡（batch-price） -->
    <view class="section-header">
      <text class="section-title">价格体系</text>
    </view>

    <view class="level-inline-form" v-if="levelFormVisible">
      <input
        class="level-inline-input"
        v-model="levelFormName"
        type="text"
        :placeholder="editingLevelId ? '请输入名称' : '请输入名称（如：批发价）'"
        @confirm="submitLevel"
      />
      <view class="level-inline-actions">
        <button class="action-btn" @tap="submitLevel">保存</button>
        <button class="action-btn action-btn--ghost" @tap="closeLevelForm">取消</button>
      </view>
    </view>

    <view class="level-list" v-if="levelList.length > 0">
      <view class="level-card" v-for="level in levelList" :key="level.id">
        <view class="level-header">
          <view class="level-name-wrap">
            <text class="level-name">{{ level.name }}</text>
            <view class="level-badge" v-if="level.status === 1">
              <text class="level-badge-text">启用</text>
            </view>
            <view class="level-badge level-badge--disabled" v-else>
              <text class="level-badge-text">已禁用</text>
            </view>
          </view>
        </view>
        <view class="level-body">
          <view class="info-row" v-if="level.discount != null">
            <text class="info-label">折扣</text>
            <!-- discountRate 为折扣系数（0.9=九折、1.0=无折扣），×10 换算为「折」展示 -->
            <text class="info-value">{{ (level.discount * 10).toFixed(1) }} 折</text>
          </view>
          <view class="info-row" v-if="level.levelType">
            <text class="info-label">类型</text>
            <text class="info-value">{{ levelTypeLabel(level.levelType) }}</text>
          </view>
          <view class="info-row" v-if="level.remark">
            <text class="info-label">备注</text>
            <text class="info-value">{{ level.remark }}</text>
          </view>
        </view>
        <view class="level-actions">
          <button class="action-btn" @tap="onEditLevel(level)">编辑</button>
          <button class="action-btn action-btn--ghost" @tap="onToggleLevel(level)">
            {{ level.status === 1 ? '禁用' : '启用' }}
          </button>
        </view>
      </view>
    </view>

    <view class="empty-state" v-else-if="!loading">
      <image class="empty-icon ic" src="/static/icons/ic/empty.svg" mode="aspectFit"/>
      <text class="empty-text">暂无价格体系</text>
    </view>

    <view class="fab-btn" @tap="onAddLevel">
      <text class="fab-icon">+</text>
    </view>
    <view class="safe-bottom"></view>
  </view>
</template>

<script setup lang="ts">
function goBack(){ uni.navigateBack() }

import { ref, computed, onMounted } from 'vue'
import { priceApi, type PriceLevel } from '@/api/modules/price'

const loading = ref(false)
const levelList = ref<PriceLevel[]>([])
const batchCount = ref(0)

function levelTypeLabel(type?: string): string {
  const code = String(type || '').toUpperCase()
  if (!code) return '标准价格'
  if (code === 'SYSTEM') return '系统预设'
  if (code === 'CUSTOM') return '自定义'
  return /^[A-Z_]+$/.test(code) ? '价格体系' : String(type)
}

const enabledCount = computed(() => levelList.value.filter((l) => l.status === 1).length)

async function loadLevels() {
  loading.value = true
  try {
    levelList.value = await priceApi.listLevels()
  } catch (err: any) {
    // R96-07：不再静默吞错，列表加载失败给出可见提示
    uni.showToast({ title: err?.message || '加载价格体系失败', icon: 'none' })
  } finally {
    loading.value = false
  }
}

async function loadBatchCount() {
  try {
    const res: any = await priceApi.listBatchLogs({ page: 1, pageSize: 1 })
    batchCount.value = res?.total ?? 0
  } catch (err) {
    // R94-03：调价记录入口受 price-guard 权限控制（仅管理员/店长/财务），店员无权限时静默置 0
    batchCount.value = 0
  }
}

const levelFormVisible = ref(false)
const levelFormName = ref('')
const editingLevelId = ref<number | null>(null)

function onAddLevel() {
  editingLevelId.value = null
  levelFormName.value = ''
  levelFormVisible.value = true
}

function onEditLevel(level: PriceLevel) {
  editingLevelId.value = level.id
  levelFormName.value = level.name
  levelFormVisible.value = true
}

function closeLevelForm() {
  levelFormVisible.value = false
  levelFormName.value = ''
  editingLevelId.value = null
}

async function submitLevel() {
  const name = levelFormName.value.trim()
  if (!name) {
    uni.showToast({ title: '请输入名称', icon: 'none' })
    return
  }
  try {
    if (editingLevelId.value) {
      await priceApi.updateLevel(editingLevelId.value, { levelName: name })
      uni.showToast({ title: '修改成功', icon: 'success' })
    } else {
      // R96-07 修复：后端 Zod 要求 levelCode/levelName（此前发 name/code 被 400 静默拒绝，
      // 用户看到无反应，库里无记录）。code 自动生成保证唯一，名称用用户输入
      await priceApi.createLevel({
        levelCode: `LV${Date.now()}`,
        levelName: name,
        discountRate: 1.0,
        minOrderAmount: 0,
        description: '',
        sortOrder: 0,
      })
      uni.showToast({ title: '创建成功', icon: 'success' })
    }
    closeLevelForm()
    loadLevels()
  } catch (err: any) {
    uni.showToast({ title: err?.message || '保存失败', icon: 'none' })
  }
}

async function onToggleLevel(level: PriceLevel) {
  const newStatus = level.status === 1 ? 0 : 1
  try {
    await priceApi.updateLevel(level.id, { status: newStatus })
    uni.showToast({ title: newStatus === 1 ? '已启用' : '已禁用', icon: 'success' })
    loadLevels()
  } catch (err) {
    console.error('操作失败:', err)
  }
}

/** 调价记录（R94-01：接入真实记录页 batch-logs；R94-03：进入前先探测权限，403 时提示） */
function goBatchLogs() {
  priceApi
    .listBatchLogs({ page: 1, pageSize: 1 })
    .then(() => {
      uni.navigateTo({ url: '/pages-sub/product/price/batch-logs' })
    })
    .catch(() => {
      uni.showToast({ title: '仅管理员、店长、财务可用', icon: 'none' })
    })
}

onMounted(() => {
  loadLevels()
  loadBatchCount()
})
</script>

<style lang="scss" scoped>
.price-manage-page { min-height: 100vh; background: transparent;padding-bottom: 40rpx; }
.page-header {
  padding: 24rpx 32rpx; padding-top: calc(24rpx + var(--safe-top));
  background: $uni-bg-color;
}
.header-title { font-size: $zx-font-title; font-weight: 700; color: $uni-gray-700; }
.overview-card {
  display: flex; align-items: center; margin: $uni-spacing-md $uni-spacing-base;
  background: $uni-bg-color; border-radius: $uni-border-radius-xs; padding: $uni-spacing-base 0;
  box-shadow: 0 4rpx 20rpx $zx-black-40;
}
.overview-item { flex: 1; display: flex; flex-direction: column; align-items: center; }
.overview-value { font-size: $zx-font-headline; font-weight: 700; color: $uni-color-primary; }
.overview-label { font-size: $zx-font-caption; color: $uni-gray-400; margin-top: $uni-spacing-xs; }
.overview-divider { width: 1rpx; height: 60rpx; background: $uni-gray-100; }
.section-header { padding: 24rpx 32rpx 12rpx; }
.section-title { font-size: $zx-font-subtitle; font-weight: 600; color: $uni-gray-700; }
.level-list { padding: 0 $uni-spacing-lg; }
.level-inline-form {
  margin: 0 $uni-spacing-lg $uni-spacing-md;
  padding: $uni-spacing-base;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  box-shadow: $uni-shadow-card-sm;
}
.level-inline-input {
  height: 72rpx;
  padding: 0 24rpx;
  border-radius: 36rpx;
  background: $uni-bg-color-page;
  font-size: $zx-font-body;
  color: $uni-gray-700;
}
.level-inline-actions {
  display: flex;
  gap: $uni-spacing-sm;
  margin-top: $uni-spacing-sm;
}
.level-card {
  background: $uni-bg-color; border-radius: $uni-border-radius-xs; padding: $uni-spacing-base;
  margin-bottom: $uni-spacing-md; box-shadow: $uni-shadow-card-sm;
}
.level-header { display: flex; justify-content: space-between; align-items: center; margin-bottom: 16rpx; }
.level-name-wrap { display: flex; align-items: center; gap: $uni-spacing-sm; }
.level-name { font-size: $zx-font-subtitle; font-weight: 600; color: $uni-gray-700; }
.level-badge { padding: 2rpx 12rpx; background: $zx-antblue-100; border-radius: 6rpx; }
.level-badge--disabled { background: $zx-black-50; }
.level-badge-text { font-size: $zx-font-micro; color: $uni-color-primary; }
.level-badge--disabled .level-badge-text { color: $uni-gray-400; }
.level-code { font-size: $zx-font-caption; color: $uni-gray-400; }
.level-body { display: flex; flex-direction: column; gap: 10rpx; margin-bottom: $uni-spacing-sm; }
.info-row { display: flex; justify-content: space-between; }
.info-label { font-size: $zx-font-caption; color: $uni-gray-400; }
.info-value { font-size: $zx-font-body; color: $uni-gray-700; }
.level-actions { display: flex; gap: $uni-spacing-sm; }
.action-btn {
  flex: 1; height: 64rpx; border-radius: 32rpx; font-size: $zx-font-body;
  display: flex; align-items: center; justify-content: center; border: none;
  background: $uni-color-primary; color: $uni-text-color-inverse;
}
.action-btn--ghost { background: $uni-bg-color-grey; color: $uni-gray-700; }
.action-btn::after { border: none; }
.empty-state { display: flex; flex-direction: column; align-items: center; padding: 180rpx 0; }
.empty-icon { font-size: $zx-icon-lg; color: $uni-gray-300; margin-bottom: $uni-spacing-md; }
.empty-text { font-size: $zx-font-body; color: $uni-gray-300; }
.fab-btn {
  position: fixed; right: 40rpx; bottom: calc(60rpx + env(safe-area-inset-bottom));
  width: 100rpx; height: 100rpx; border-radius: 50%;
  background: linear-gradient(135deg, $uni-color-primary, $uni-color-primary);
  display: flex; align-items: center; justify-content: center;
  box-shadow: 0 8rpx 24rpx $zx-antblue-400;
}
.fab-icon { font-size: $zx-font-display; color: $uni-text-color-inverse; font-weight: 300; }
.safe-bottom { height: 40rpx; }
</style>
