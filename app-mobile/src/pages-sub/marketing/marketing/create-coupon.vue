<template>
    <view class="create-coupon-page">
        <page-header title="新建优惠券" @back="goBack" />

        <form :model="form" class="coupon-form">
            <view class="form-section">
                <view class="section-title">基本信息</view>

                <view class="form-item">
                    <text class="form-label">优惠券名称</text>
                    <view class="form-control">
                        <input
                            class="form-input"
                            v-model="form.name"
                            type="text"
                            placeholder="请输入优惠券名称"
                            placeholder-class="input-placeholder"
                            @input="clearError('name')"
                        />
                    </view>
                    <view class="field-error" v-if="errors.name">
                        <text class="error-text">{{ errors.name }}</text>
                    </view>
                </view>

                <view class="form-item">
                    <text class="form-label">优惠券类型</text>
                    <view class="type-options">
                        <view
                            v-for="item in couponTypes"
                            :key="item.value"
                            class="type-option"
                            :class="{ 'type-option--active': form.type === item.value }"
                            @tap="selectType(item.value)"
                        >
                            <image class="option-icon-img" :src="item.icon" mode="aspectFit" />
                            <text class="option-label">{{ item.label }}</text>
                        </view>
                    </view>
                </view>

                <view class="form-row" v-if="form.type === 'full'">
                    <view class="form-item form-item--half">
                        <text class="form-label">面额 (元)</text>
                        <view class="form-control">
                            <input
                                class="form-input"
                                v-model="form.amount"
                                type="digit"
                                placeholder="0.00"
                                placeholder-class="input-placeholder"
                                @input="clearError('amount')"
                            />
                        </view>
                        <view class="field-error" v-if="errors.amount">
                            <text class="error-text">{{ errors.amount }}</text>
                        </view>
                    </view>
                    <view class="form-item form-item--half">
                        <text class="form-label">满减门槛 (元)</text>
                        <view class="form-control">
                            <input
                                class="form-input"
                                v-model="form.minAmount"
                                type="digit"
                                placeholder="0.00"
                                placeholder-class="input-placeholder"
                                @input="clearError('minAmount')"
                            />
                        </view>
                        <view class="field-error" v-if="errors.minAmount">
                            <text class="error-text">{{ errors.minAmount }}</text>
                        </view>
                    </view>
                </view>

                <template v-else-if="form.type === 'discount'">
                    <view class="form-row">
                        <view class="form-item form-item--half">
                            <text class="form-label">折扣 (折)</text>
                            <view class="form-control">
                                <input
                                    class="form-input"
                                    v-model="form.discount"
                                    type="digit"
                                    placeholder="如 9"
                                    placeholder-class="input-placeholder"
                                    @input="clearError('discount')"
                                />
                            </view>
                            <text class="field-hint">9 表示 9 折，8.5 表示 8.5 折</text>
                            <view class="field-error" v-if="errors.discount">
                                <text class="error-text">{{ errors.discount }}</text>
                            </view>
                        </view>
                        <view class="form-item form-item--half">
                            <text class="form-label">最高优惠 (元)</text>
                            <view class="form-control">
                                <input
                                    class="form-input"
                                    v-model="form.maxDiscount"
                                    type="digit"
                                    placeholder="选填"
                                    placeholder-class="input-placeholder"
                                    @input="clearError('maxDiscount')"
                                />
                            </view>
                            <view class="field-error" v-if="errors.maxDiscount">
                                <text class="error-text">{{ errors.maxDiscount }}</text>
                            </view>
                        </view>
                    </view>
                    <view class="form-item">
                        <text class="form-label">使用门槛 (元)</text>
                        <view class="form-control">
                            <input
                                class="form-input"
                                v-model="form.minAmount"
                                type="digit"
                                placeholder="0 表示无门槛"
                                placeholder-class="input-placeholder"
                                @input="clearError('minAmount')"
                            />
                        </view>
                        <view class="field-error" v-if="errors.minAmount">
                            <text class="error-text">{{ errors.minAmount }}</text>
                        </view>
                    </view>
                </template>

                <view class="form-item" v-else>
                    <text class="form-label">包邮门槛 (元)</text>
                    <view class="form-control">
                        <input
                            class="form-input"
                            v-model="form.minAmount"
                            type="digit"
                            placeholder="0 表示无门槛"
                            placeholder-class="input-placeholder"
                            @input="clearError('minAmount')"
                        />
                    </view>
                    <view class="field-error" v-if="errors.minAmount">
                        <text class="error-text">{{ errors.minAmount }}</text>
                    </view>
                </view>
            </view>

            <view class="form-section">
                <view class="section-title">发放设置</view>

                <view class="form-row">
                    <view class="form-item form-item--half">
                        <text class="form-label">发放总量</text>
                        <view class="form-control">
                            <input
                                class="form-input"
                                v-model="form.totalCount"
                                type="number"
                                placeholder="不限"
                                placeholder-class="input-placeholder"
                            />
                        </view>
                    </view>
                    <view class="form-item form-item--half">
                        <text class="form-label">每人限领</text>
                        <view class="form-control">
                            <input
                                class="form-input"
                                v-model="form.perPersonLimit"
                                type="number"
                                placeholder="1"
                                placeholder-class="input-placeholder"
                            />
                        </view>
                    </view>
                </view>

                <view class="form-item">
                    <text class="form-label">有效时间</text>
                    <view class="time-row">
                        <picker mode="date" :value="form.startDate" @change="onStartDateChange">
                            <view class="time-item">
                                <text class="time-value">{{ form.startDate || '选择开始时间' }}</text>
                            </view>
                        </picker>
                        <text class="time-separator">~</text>
                        <picker mode="date" :value="form.endDate" @change="onEndDateChange">
                            <view class="time-item">
                                <text class="time-value">{{ form.endDate || '选择结束时间' }}</text>
                            </view>
                        </picker>
                    </view>
                    <view class="field-error" v-if="errors.startDate || errors.endDate">
                        <text class="error-text">{{ errors.startDate || errors.endDate }}</text>
                    </view>
                </view>
            </view>

            <view class="form-section">
                <view class="section-title">使用范围</view>

                <view class="form-item">
                    <text class="form-label">适用商品</text>
                    <view class="scope-row">
                        <view
                            class="scope-option"
                            :class="{ 'scope-option--active': form.scopeType === 'all' }"
                            @tap="form.scopeType = 'all'"
                        >
                            <text>全部商品</text>
                        </view>
                        <view
                            class="scope-option"
                            :class="{ 'scope-option--active': form.scopeType === 'category' }"
                            @tap="form.scopeType = 'category'"
                        >
                            <text>指定分类</text>
                        </view>
                        <view
                            class="scope-option"
                            :class="{ 'scope-option--active': form.scopeType === 'product' }"
                            @tap="form.scopeType = 'product'"
                        >
                            <text>指定商品</text>
                        </view>
                    </view>
                </view>

                <view class="form-item" v-if="form.scopeType !== 'all'">
                    <text class="form-label">{{ form.scopeType === 'category' ? '分类编号' : '商品编号' }}（逗号分隔）</text>
                    <view class="form-control">
                        <input
                            class="form-input"
                            v-model="form.scopeIdsText"
                            type="text"
                            placeholder="多个编号用逗号分隔"
                            placeholder-class="input-placeholder"
                            @input="clearError('scopeIdsText')"
                        />
                    </view>
                    <view class="field-error" v-if="errors.scopeIdsText">
                        <text class="error-text">{{ errors.scopeIdsText }}</text>
                    </view>
                </view>

                <view class="form-item">
                    <text class="form-label">使用门槛</text>
                    <view class="form-control">
                        <input
                            class="form-input"
                            v-model="form.useCondition"
                            type="text"
                            placeholder="下单即可使用"
                            placeholder-class="input-placeholder"
                        />
                    </view>
                </view>
            </view>

            <button class="submit-btn" @tap="onSubmit">发布优惠券</button>
        </form>

        <view class="safe-bottom"></view>
    </view>
</template>

<script setup lang="ts">
function goBack(){
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/functions/functions' })
}

import { ref, reactive } from 'vue'
import { useFormValidation, type Rules } from '@/composables/useFormValidation'
import { couponsApi } from '@/api/modules/coupons'

const submitting = ref(false)
const form = reactive({
  name: '',
  type: 'full' as 'full' | 'discount' | 'shipping',
  amount: '',
  discount: '',
  maxDiscount: '',
  minAmount: '',
  totalCount: '',
  perPersonLimit: '1',
  startDate: '',
  endDate: '',
  scopeType: 'all' as 'all' | 'category' | 'product',
  scopeIdsText: '',
  useCondition: '',
})

const couponTypes: { value: 'full' | 'discount' | 'shipping'; label: string; icon: string }[] = [
  { value: 'full', label: '满减券', icon: '/static/icons/ic/yen.svg' },
  { value: 'discount', label: '折扣券', icon: '/static/icons/ic/percent.svg' },
  { value: 'shipping', label: '包邮券', icon: '/static/icons/ic/truck.svg' },
]

const rules: Rules = {
  name: [
    { required: true, message: '请输入优惠券名称' },
    { minLength: 2, message: '名称至少2个字' },
    { maxLength: 20, message: '名称最多20个字' },
  ],
  startDate: [{ required: true, message: '请选择开始时间' }],
  endDate: [
    { required: true, message: '请选择结束时间' },
    {
      validator: (value: string) => value > form.startDate,
      message: '结束时间需晚于开始时间',
    },
  ],
}

const { errors, validate, clearError } = useFormValidation(form, rules)

function selectType(type: 'full' | 'discount' | 'shipping') {
  form.type = type
  clearError('amount')
  clearError('discount')
  clearError('maxDiscount')
  clearError('minAmount')
}

function parseScopeIds(): number[] {
  return form.scopeIdsText.split(/[,，]/).map(s => Number(s.trim())).filter(v => Number.isInteger(v) && v > 0)
}

function validateCoupon(): boolean {
  if (!validate()) return false
  if (form.type === 'full') {
    const amount = Number(form.amount)
    if (!Number.isFinite(amount) || amount <= 0) {
      errors.amount = '请输入大于 0 的面额'
      return false
    }
    if (form.minAmount) {
      const min = Number(form.minAmount)
      if (!Number.isFinite(min) || min < amount) {
        errors.minAmount = '满减门槛需大于等于面额'
        return false
      }
    }
  }
  if (form.type === 'discount') {
    const discount = Number(form.discount)
    if (!Number.isFinite(discount) || discount <= 0 || discount >= 10) {
      errors.discount = '折扣需在 0 到 10 折之间'
      return false
    }
    if (form.maxDiscount) {
      const max = Number(form.maxDiscount)
      if (!Number.isFinite(max) || max <= 0) {
        errors.maxDiscount = '最高优惠需大于 0'
        return false
      }
    }
  }
  if (form.minAmount) {
    const min = Number(form.minAmount)
    if (!Number.isFinite(min) || min < 0) {
      errors.minAmount = '使用门槛不能小于 0'
      return false
    }
  }
  if (form.scopeType !== 'all' && parseScopeIds().length === 0) {
    errors.scopeIdsText = '请填写适用范围编号'
    return false
  }
  return true
}

function onStartDateChange(e: any) {
  form.startDate = e.detail.value
  clearError('startDate')
}

function onEndDateChange(e: any) {
  form.endDate = e.detail.value
  clearError('endDate')
}

async function onSubmit() {
  if (!validateCoupon()) return
  if (submitting.value) return

  submitting.value = true
  uni.showLoading({ title: '发布中...' })
  try {
    const isDiscount = form.type === 'discount'
    await couponsApi.create({
      name: form.name,
      type: form.type,
      amount: form.type === 'full' ? Number(form.amount) : 0,
      discount: isDiscount ? Number(form.discount) / 10 : undefined,
      maxDiscount: isDiscount && form.maxDiscount ? Number(form.maxDiscount) : undefined,
      minAmount: form.minAmount ? Number(form.minAmount) : 0,
      totalCount: form.totalCount ? parseInt(form.totalCount) : undefined,
      perPersonLimit: form.perPersonLimit ? parseInt(form.perPersonLimit) : 1,
      startTime: `${form.startDate} 00:00:00`,
      endTime: `${form.endDate} 23:59:59`,
      scopeType: form.scopeType,
      scopeIds: form.scopeType === 'all' ? undefined : parseScopeIds(),
      useCondition: form.useCondition || undefined,
    })
    uni.hideLoading()
    uni.showToast({ title: '发布成功', icon: 'success' })
    setTimeout(() => {
      uni.navigateBack()
    }, 1500)
  } catch (err) {
    uni.hideLoading()
    // R102-02：原先仅记录错误，用户点"发布"后转圈消失、无任何提示（误以为成功）；
    // 契约字段错配（缺 validType 等必填项）会 400，必须让用户看到失败原因
    const msg = (err as any)?.message || '发布失败，请检查填写内容'
    uni.showToast({ title: msg, icon: 'none' })
  } finally {
    submitting.value = false
  }
}
</script>

<style lang="scss" scoped>
.create-coupon-page { min-height: 100vh; background: transparent;}
.page-header {
  padding: 24rpx 32rpx;
  padding-top: calc(24rpx + var(--safe-top));
  background: $uni-bg-color;
}
.header-title { font-size: $zx-font-title; font-weight: 700; color: $uni-gray-700; }
.coupon-form { padding: $uni-spacing-sm $uni-spacing-base; }
.form-section {
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  padding: $uni-spacing-base;
  margin-bottom: $uni-spacing-sm;
  box-shadow: $uni-shadow-card-sm;
}
.section-title {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-gray-700;
  margin-bottom: $uni-spacing-md;
}
.form-item {
  margin-bottom: $uni-spacing-md;
}
.form-item--half { flex: 1; }
.form-row {
  display: flex;
  gap: $uni-spacing-base;
}
.form-label {
  font-size: $zx-font-body;
  color: $uni-gray-500;
  margin-bottom: $uni-spacing-xs;
  display: block;
}
.form-control { position: relative; }
.form-input {
  width: 100%;
  height: 80rpx;
  background: $uni-bg-color-page;
  border-radius: $uni-border-radius-xs;
  padding: 0 $uni-spacing-base;
  font-size: $zx-font-body;
  color: $uni-gray-700;
  box-sizing: border-box;
}
.input-placeholder { color: $uni-gray-300; font-size: $zx-font-body; }
.field-error { margin-top: $uni-spacing-xs; }
.field-hint { display: block; margin-top: 6rpx; font-size: $zx-font-caption; color: $uni-gray-400; }
.error-text { font-size: $zx-font-caption; color: $uni-color-error; }
.type-options {
  display: flex;
  gap: $uni-spacing-sm;
}
.type-option {
  flex: 1;
  height: 80rpx;
  background: $uni-bg-color-page;
  border-radius: $uni-border-radius-xs;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: $uni-spacing-xs;
  border: 2rpx solid transparent;
}
.type-option--active {
  background: $uni-color-error-soft;
  border-color: $uni-color-error;
}
.option-icon-img {
  width: 36rpx;
  height: 36rpx;
}
.option-label {
  font-size: $zx-font-body;
  color: $uni-gray-700;
}
.time-row {
  display: flex;
  align-items: center;
  gap: $uni-spacing-sm;
}
.time-item {
  flex: 1;
  height: 80rpx;
  background: $uni-bg-color-page;
  border-radius: $uni-border-radius-xs;
  display: flex;
  align-items: center;
  justify-content: center;
}
.time-value {
  font-size: $zx-font-body;
  color: $uni-gray-700;
}
.time-separator {
  font-size: $zx-font-body;
  color: $uni-gray-400;
}
.scope-row {
  display: flex;
  gap: $uni-spacing-sm;
}
.scope-option {
  flex: 1;
  height: 64rpx;
  background: $uni-bg-color-page;
  border-radius: $uni-border-radius-base;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}
.scope-option--active {
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
}
.submit-btn {
  width: 100%;
  height: 88rpx;
  background: linear-gradient(135deg, $uni-color-error, $uni-color-warning);
  border-radius: 44rpx;
  font-size: $zx-font-subtitle;
  font-weight: 600;
  color: $uni-text-color-inverse;
  border: none;
  margin-top: 16rpx;
}
.submit-btn::after { border: none; }
.safe-bottom { height: 40rpx; }
</style>

