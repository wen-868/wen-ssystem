<template>
  <view class="bh-page">
    <page-header title="营业时间" @back="goBack" />

    <view class="bh-card">
      <view class="bh-row">
        <view class="bh-info">
          <text class="bh-label">开始营业</text>
          <text class="bh-desc">每天开始接待顾客的时间</text>
        </view>
        <picker mode="time" :value="startTime" @change="onStartChange">
          <view class="bh-value">{{ startTime }} <text class="bh-arrow">›</text></view>
        </picker>
      </view>

      <view class="bh-row">
        <view class="bh-info">
          <text class="bh-label">结束营业</text>
          <text class="bh-desc">{{ overnight ? '次日凌晨结束' : '每天结束营业的时间' }}</text>
        </view>
        <picker mode="time" :value="endTime" @change="onEndChange">
          <view class="bh-value">{{ endTime }} <text class="bh-arrow">›</text></view>
        </picker>
      </view>
    </view>

    <view class="bh-preview">
      <text class="bh-preview-label">营业时间预览</text>
      <text class="bh-preview-value">{{ previewText }}</text>
    </view>

    <view class="bh-tip">保存后「我的」页营业状态会按该时间实时显示“营业中 / 休息中”。</view>

    <view class="bh-footer">
      <view class="bh-btn" :class="{ 'bh-btn--disabled': saving || loading }" @tap="save">
        {{ saving ? '保存中...' : '保存' }}
      </view>
    </view>
  </view>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue'
import { onLoad } from '@dcloudio/uni-app'
import pageHeader from '@/components/page-header/page-header.vue'
import { retailShopApi } from '@/api/modules/retail-shop'

const startTime = ref('09:00')
const endTime = ref('22:00')
const shopName = ref('门店')
const loading = ref(false)
const saving = ref(false)

const overnight = computed(() => {
  const [sh, sm] = startTime.value.split(':').map(Number)
  const [eh, em] = endTime.value.split(':').map(Number)
  return eh * 60 + em <= sh * 60 + sm
})
const previewText = computed(() => `${startTime.value} - ${endTime.value}${overnight.value ? '（次日）' : ''}`)

function parseHours(text: string): [string, string] | null {
  if (!text) return null
  const m = text.match(/(\d{1,2})\s*[:：]\s*(\d{2})\s*[-~—至到]\s*(\d{1,2})\s*[:：]\s*(\d{2})/)
  if (!m) return null
  const pad = (v: string | number) => String(v).padStart(2, '0')
  return [`${pad(m[1])}:${m[2]}`, `${pad(m[3])}:${m[4]}`]
}

async function load() {
  loading.value = true
  try {
    const config = await retailShopApi.get()
    shopName.value = config.shopName || '门店'
    const range = parseHours(config.businessHours)
    if (range) {
      startTime.value = range[0]
      endTime.value = range[1]
    }
  } catch (err: any) {
    uni.showToast({ title: err?.message || '加载营业时间失败', icon: 'none' })
  } finally {
    loading.value = false
  }
}

function onStartChange(e: any) {
  startTime.value = e.detail.value
}
function onEndChange(e: any) {
  endTime.value = e.detail.value
}

async function save() {
  if (loading.value || saving.value) return
  if (startTime.value === endTime.value) {
    uni.showToast({ title: '开始时间和结束时间不能相同', icon: 'none' })
    return
  }
  saving.value = true
  try {
    await retailShopApi.save({
      shopName: shopName.value,
      businessHours: previewText.value.replace('（次日）', ''),
    })
    uni.showToast({ title: '营业时间已保存', icon: 'success' })
    setTimeout(() => uni.navigateBack(), 700)
  } catch (err: any) {
    uni.showToast({ title: err?.message || '保存失败', icon: 'none' })
  } finally {
    saving.value = false
  }
}

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/profile/profile' })
}

onLoad(() => {
  load()
})
</script>

<style lang="scss" scoped>
.bh-page {
  min-height: 100vh;
  background: transparent;padding-bottom: calc(40rpx + env(safe-area-inset-bottom));
}

.bh-card {
  margin: $uni-spacing-base;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.bh-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 20rpx;
  padding: 28rpx $uni-spacing-lg;
  border-bottom: 1rpx solid $uni-gray-50;
}
.bh-row:last-child {
  border-bottom: none;
}

.bh-info {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.bh-label {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
}

.bh-desc {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.bh-value {
  font-size: $zx-font-subtitle;
  font-weight: 600;
  color: $uni-color-primary;
  font-variant-numeric: tabular-nums;
}

.bh-arrow {
  font-size: $zx-font-subtitle;
  color: $uni-gray-300;
  margin-left: 4rpx;
}

.bh-preview {
  margin: $uni-spacing-base;
  padding: 24rpx $uni-spacing-lg;
  border-radius: $uni-border-radius-base;
  background: $uni-color-primary-soft;
  display: flex;
  align-items: center;
  justify-content: space-between;
}

.bh-preview-label {
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.bh-preview-value {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-color-primary;
}

.bh-tip {
  margin: 0 $uni-spacing-base;
  font-size: $zx-font-caption;
  line-height: 1.5;
  color: $uni-gray-400;
}

.bh-footer {
  margin: $uni-spacing-lg $uni-spacing-base 0;
}

.bh-btn {
  height: 88rpx;
  line-height: 88rpx;
  text-align: center;
  border-radius: $uni-border-radius-pill;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-size: $zx-font-subtitle;
  font-weight: 600;
}

.bh-btn--disabled {
  opacity: 0.55;
}
</style>
