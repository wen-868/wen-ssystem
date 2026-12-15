<template>
    <view class="verify-page">
        <page-header title="优惠券核销" @back="goBack" />
        <!-- 模式切换：扫码核销 / 手动核销 -->
        <view class="mode-tabs">
            <view
                class="mode-tab"
                :class="{ 'mode-tab--active': mode === 'scan' }"
                @tap="mode = 'scan'"
            >
                <text class="mode-text">扫码核销</text>
            </view>
            <view
                class="mode-tab"
                :class="{ 'mode-tab--active': mode === 'manual' }"
                @tap="mode = 'manual'"
            >
                <text class="mode-text">手动核销</text>
            </view>
        </view>

        <view class="form-card">
            <!-- 扫码核销：顾客出示券码（扫码枪输入后自动确认） -->
            <template v-if="mode === 'scan'">
                <view class="form-row">
                    <text class="form-label">券码</text>
                    <view class="code-input-wrap">
                        <input
                            class="form-input code-input"
                            v-model="couponCode"
                            type="text"
                            placeholder="扫描或输入优惠券码"
                            placeholder-class="form-placeholder"
                            focus
                            confirm-type="done"
                            @confirm="doVerify"
                        />
                        <text class="scan-btn" @tap="onScan">{{ scanning ? '扫码中...' : '扫码' }}</text>
                    </view>
                </view>
                <view class="form-row">
                    <text class="form-label">关联订单号</text>
                    <input
                        class="form-input"
                        v-model="orderNo"
                        type="text"
                        placeholder="选填：销售单/订单号"
                        placeholder-class="form-placeholder"
                    />
                </view>
                <view class="form-row">
                    <text class="form-label">订单金额</text>
                    <input
                        class="form-input"
                        v-model="orderAmount"
                        type="digit"
                        placeholder="选填：折扣券按此金额核算"
                        placeholder-class="form-placeholder"
                    />
                </view>
                <button class="verify-btn" :loading="verifying" :disabled="verifying" @tap="doVerify">
                    确认核销
                </button>
            </template>

            <!-- 手动核销：顾客报手机号 + 券码 -->
            <template v-else>
                <view class="form-row">
                    <text class="form-label">顾客手机号</text>
                    <input
                        class="form-input"
                        v-model="mobile"
                        type="number"
                        maxlength="11"
                        placeholder="输入顾客手机号"
                        placeholder-class="form-placeholder"
                    />
                </view>
                <view class="form-row">
                    <text class="form-label">优惠券码</text>
                    <input
                        class="form-input"
                        v-model="couponCode"
                        type="text"
                        placeholder="输入优惠券码"
                        placeholder-class="form-placeholder"
                    />
                </view>
                <view class="form-row">
                    <text class="form-label">关联订单号</text>
                    <input
                        class="form-input"
                        v-model="orderNo"
                        type="text"
                        placeholder="选填：销售单/订单号"
                        placeholder-class="form-placeholder"
                    />
                </view>
                <view class="form-row">
                    <text class="form-label">订单金额</text>
                    <input
                        class="form-input"
                        v-model="orderAmount"
                        type="digit"
                        placeholder="选填：折扣券按此金额核算"
                        placeholder-class="form-placeholder"
                    />
                </view>
                <button class="verify-btn" :loading="verifying" :disabled="verifying" @tap="doVerify">
                    确认核销
                </button>
            </template>
        </view>

        <!-- 核销结果 -->
        <view class="result-card" v-if="result">
            <view class="result-header" :class="result.success ? 'result--success' : 'result--fail'">
                <text class="result-title">{{ result.success ? '核销成功' : '核销失败' }}</text>
            </view>
            <template v-if="result.success">
                <view class="result-row">
                    <text class="result-label">优惠券</text>
                    <text class="result-value">{{ result.data.couponName }}</text>
                </view>
                <view class="result-row">
                    <text class="result-label">优惠金额</text>
                    <text class="result-value result-amount">¥{{ money(result.data.discountAmount) }}</text>
                </view>
                <view class="result-row" v-if="result.data.userName">
                    <text class="result-label">顾客</text>
                    <text class="result-value">{{ result.data.userName }}<text v-if="result.data.userMobile">（{{ maskMobile(result.data.userMobile) }}）</text></text>
                </view>
                <view class="result-row">
                    <text class="result-label">券码</text>
                    <text class="result-value">{{ result.data.couponNo }}</text>
                </view>
            </template>
            <text class="result-msg" v-else>{{ result.msg }}</text>
        </view>

        <view class="safe-bottom"></view>
    </view>
</template>

<script setup lang="ts">
import { scanCode } from '@/native/scan'
import pageHeader from '@/components/page-header/page-header.vue'
import { businessSettingsState, formatMoneyNumber } from '@/utils/business-settings'
function money(v: any): string { return formatMoneyNumber(v, businessSettingsState) }

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/functions/functions' })
}
import { ref } from 'vue'
import { storeApi } from '@/api/modules/store'

const mode = ref<'scan' | 'manual'>('scan')
const couponCode = ref('')
const mobile = ref('')
const orderNo = ref('')
const orderAmount = ref('')
const verifying = ref(false)
const scanning = ref(false)
const result = ref<{
  success: boolean
  msg?: string
  data?: any
} | null>(null)

function maskMobile(m: string): string {
  if (!m || m.length < 7) return m
  return `${m.slice(0, 3)}****${m.slice(-4)}`
}

function showManualScanInput() {
  mode.value = 'manual'
  uni.showToast({ title: '请在页面输入券码后核销', icon: 'none' })
}

async function onScan() {
  if (scanning.value || verifying.value) return
  // #ifdef H5
  // H5 预览无相机扫码能力，提供扫码枪/粘贴码兜底，避免按钮无响应。
  showManualScanInput()
  // #endif
  // #ifndef H5
  scanning.value = true
  try {
    const result = await scanCode({ title: '扫描优惠券码' })
    const code = String(result?.code || '').trim()
    if (!code) return
    couponCode.value = code
    await doVerify()
  } catch (err) {
    const message = (err as Error)?.message || '扫码失败'
    if (!/取消|cancel/i.test(message)) {
      uni.showToast({ title: message, icon: 'none' })
    }
  } finally {
    scanning.value = false
  }
  // #endif
}

async function doVerify() {
  if (!couponCode.value.trim()) {
    uni.showToast({ title: '请输入优惠券码', icon: 'none' })
    return
  }
  if (mode.value === 'manual' && !mobile.value.trim()) {
    uni.showToast({ title: '请输入顾客手机号', icon: 'none' })
    return
  }
  verifying.value = true
  result.value = null
  try {
    const amount = orderAmount.value ? Number(orderAmount.value) : undefined
    if (mode.value === 'scan') {
      const data = await storeApi.verifyCoupon(couponCode.value.trim(), {
        orderNo: orderNo.value.trim() || undefined,
        orderAmount: amount,
      })
      result.value = { success: true, data }
    } else {
      const data = await storeApi.manualVerifyCoupon({
        couponCode: couponCode.value.trim(),
        mobile: mobile.value.trim(),
        saleBillNo: orderNo.value.trim() || undefined,
        orderAmount: amount,
      })
      result.value = { success: true, data }
    }
    couponCode.value = ''
    mobile.value = ''
    orderNo.value = ''
    orderAmount.value = ''
  } catch (err: any) {
    result.value = { success: false, msg: err?.message || err?.msg || '核销失败，请检查券码与手机号' }
  } finally {
    verifying.value = false
  }
}
</script>

<style lang="scss" scoped>
.verify-page {
  min-height: 100vh;
  background: transparent;padding: $uni-spacing-base;
}
.mode-tabs {
  display: flex;
  gap: 8rpx;
  background: $uni-bg-color;
  border-radius: 16rpx;
  padding: 8rpx;
  margin-top: 24rpx;
  margin-bottom: 24rpx;
}
.mode-tab {
  flex: 1;
  height: 72rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: 12rpx;
}
.mode-tab--active {
  background: $uni-color-warning;
}
.mode-tab--active .mode-text {
  color: $uni-text-color-inverse;
}
.mode-text {
  font-size: $zx-font-body;
  color: $uni-gray-500;
}
.form-card {
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  padding: $uni-spacing-sm $uni-spacing-base;
}
.form-row {
  display: flex;
  align-items: center;
  padding: 22rpx 0;
  border-bottom: 1rpx solid $uni-bg-color-page;
}
.form-label {
  width: 180rpx;
  font-size: $zx-font-body;
  color: $uni-gray-700;
}
.form-input {
  flex: 1;
  height: 68rpx;
  font-size: $zx-font-body;
  color: $uni-gray-700;
  background: $uni-bg-color-page;
  border-radius: $uni-border-radius-xs;
  padding: 0 $uni-spacing-md;
}
.code-input-wrap{flex:1;display:flex;align-items:center;gap:10rpx;min-width:0}
.code-input{min-width:0}
.scan-btn{flex-shrink:0;height:60rpx;line-height:60rpx;padding:0 18rpx;border-radius:30rpx;background:$uni-color-primary;color:$uni-text-color-inverse;font-size:$zx-font-caption}
.form-placeholder {
  color: $uni-gray-300;
  font-size: $zx-font-caption;
}
.verify-btn {
  margin: 32rpx 0;
  height: 80rpx;
  line-height: 80rpx;
  font-size: $zx-font-body;
  color: $uni-text-color-inverse;
  background: $uni-color-warning;
  border-radius: 40rpx;
}
.result-card {
  margin-top: $uni-spacing-base;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  padding: $uni-spacing-base;
}
.result-header {
  padding: 16rpx 0 24rpx;
  border-bottom: 1rpx solid $uni-bg-color-page;
}
.result-title {
  font-size: $zx-font-subtitle;
  font-weight: 700;
}
.result--success .result-title {
  color: $uni-color-success;
}
.result--fail .result-title {
  color: $uni-color-error;
}
.result-row {
  display: flex;
  justify-content: space-between;
  padding: 18rpx 0;
}
.result-label {
  font-size: $zx-font-body;
  color: $uni-gray-500;
}
.result-value {
  font-size: $zx-font-body;
  color: $uni-gray-700;
}
.result-amount {
  color: $uni-color-error;
  font-weight: 700;
}
.result-msg {
  display: block;
  padding: $uni-spacing-base 0 $uni-spacing-xs;
  font-size: $zx-font-body;
  color: $uni-color-error;
}
.safe-bottom {
  height: calc(env(safe-area-inset-bottom) + 24rpx);
}
</style>
