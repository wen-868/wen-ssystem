<template>
  <view class="config-page">
    <page-header :title="isEdit ? '编辑会员等级' : '新增会员等级'" @back="goBack" />

    <scroll-view class="form-content" scroll-y>
      <view class="config-tip">
        <image class="config-tip-icon" src="/static/icons/fn-level.svg" mode="aspectFit" />
        <view class="config-tip-copy">
          <text class="config-tip-title">等级规则</text>
          <text class="config-tip-text">按积分门槛自动升级，折扣率用于会员价计算。</text>
        </view>
      </view>

      <view class="form-card">
        <view class="form-section-title">基础信息</view>

        <view class="form-item">
          <text class="form-label">等级名称 <text class="required">*</text></text>
          <input
            class="form-input"
            v-model="form.levelName"
            type="text"
            placeholder="请输入等级名称，如 VIP1"
            placeholder-class="input-placeholder"
          />
        </view>

        <view class="form-item">
          <text class="form-label">积分范围 <text class="required">*</text></text>
          <view class="range-row">
            <view class="range-input-wrap">
              <text class="range-label">最低积分</text>
              <input
                class="form-input"
                v-model="form.minPoints"
                type="number"
                placeholder="0"
                placeholder-class="input-placeholder"
              />
            </view>
            <text class="range-sep">—</text>
            <view class="range-input-wrap">
              <text class="range-label">最高积分</text>
              <input
                class="form-input"
                v-model="form.maxPoints"
                type="number"
                placeholder="不限"
                placeholder-class="input-placeholder"
              />
            </view>
          </view>
          <text class="form-help">最高积分留空或填 0 表示无上限</text>
        </view>

        <view class="form-item">
          <text class="form-label">折扣率 <text class="required">*</text></text>
          <view class="input-wrap">
            <input
              class="form-input"
              v-model="form.discountRate"
              type="digit"
              placeholder="请输入折扣率，如 95 表示 95%"
              placeholder-class="input-placeholder"
            />
            <text class="input-unit">%</text>
          </view>
          <text class="form-help">按百分比填写：100 为原价，95 为 9.5 折</text>
        </view>
      </view>

      <view class="form-card">
        <view class="form-section-title">会员权益</view>
        <view class="form-item">
          <text class="form-label">权益说明</text>
          <textarea
            class="form-textarea"
            v-model="form.benefitText"
            placeholder="请输入该等级权益说明，如：生日双倍积分、专属客服"
            placeholder-class="input-placeholder"
            :maxlength="500"
          />
          <text class="form-help">保存后将在会员等级权益中展示</text>
        </view>

        <view class="form-item" v-if="isEdit">
          <text class="form-label">等级状态</text>
          <view class="status-row">
            <view class="status-option" :class="{ 'status-option--active': form.status === 'active' }" @tap="form.status = 'active'">
              <text>启用</text>
            </view>
            <view class="status-option" :class="{ 'status-option--active': form.status === 'disabled' }" @tap="form.status = 'disabled'">
              <text>停用</text>
            </view>
          </view>
        </view>
      </view>
    </scroll-view>

    <view class="bottom-bar">
      <view class="save-btn" :class="{ 'save-btn--disabled': saving }" @tap="saveLevel">
        <text>{{ saving ? '保存中...' : (isEdit ? '保存修改' : '创建等级') }}</text>
      </view>
    </view>

    <view class="safe-bottom"></view>
  </view>
</template>

<script setup lang="ts">
import { reactive, ref } from 'vue'
import { onLoad } from '@dcloudio/uni-app'
import { memberLevelApi, type MemberLevelPayload } from '@/api/modules/member-levels'

const isEdit = ref(false)
const saving = ref(false)
const editId = ref(0)

const form = reactive({
  levelName: '',
  minPoints: '0',
  maxPoints: '',
  discountRate: '100',
  benefitText: '',
  status: 'active' as 'active' | 'disabled',
})

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages-sub/marketing/member-levels/member-levels' })
}

function benefitToText(value: any): string {
  if (!value) return ''
  if (typeof value === 'string') {
    try {
      const parsed = JSON.parse(value)
      return String(parsed?.description || parsed?.remark || value)
    } catch {
      return value
    }
  }
  return String(value?.description || value?.remark || '')
}

function buildBenefits(text: string): Record<string, unknown> {
  const value = text.trim()
  return value ? { description: value } : {}
}

function validate(): boolean {
  if (!form.levelName.trim()) {
    uni.showToast({ title: '请输入等级名称', icon: 'none' })
    return false
  }
  const minPoints = Number(form.minPoints)
  const maxPoints = Number(form.maxPoints || 0)
  const discountRate = Number(form.discountRate)
  if (!Number.isFinite(minPoints) || minPoints < 0) {
    uni.showToast({ title: '最低积分填写不正确', icon: 'none' })
    return false
  }
  if (!Number.isFinite(maxPoints) || maxPoints < 0) {
    uni.showToast({ title: '最高积分填写不正确', icon: 'none' })
    return false
  }
  if (maxPoints > 0 && maxPoints <= minPoints) {
    uni.showToast({ title: '最高积分需大于最低积分', icon: 'none' })
    return false
  }
  if (!Number.isFinite(discountRate) || discountRate <= 0 || discountRate > 100) {
    uni.showToast({ title: '折扣率需在 1-100 之间', icon: 'none' })
    return false
  }
  return true
}

async function loadDetail(id: number) {
  try {
    const detail = await memberLevelApi.detail(id)
    form.levelName = detail.levelName || detail.name || ''
    form.minPoints = String(detail.minPoints ?? 0)
    form.maxPoints = detail.maxPoints ? String(detail.maxPoints) : ''
    form.discountRate = String(detail.discountRate ?? 100)
    form.benefitText = benefitToText(detail.benefits)
    form.status = detail.status === 'disabled' ? 'disabled' : 'active'
  } catch (err) {
    console.error('加载等级详情失败:', err)
    uni.showToast({ title: '加载失败', icon: 'none' })
  }
}

async function saveLevel() {
  if (!validate() || saving.value) return
  const payload: MemberLevelPayload = {
    levelName: form.levelName.trim(),
    minPoints: Number(form.minPoints),
    maxPoints: Number(form.maxPoints || 0),
    discountRate: Number(form.discountRate),
    benefits: buildBenefits(form.benefitText),
    status: form.status,
  }

  saving.value = true
  try {
    if (isEdit.value && editId.value) {
      await memberLevelApi.update(editId.value, payload)
      uni.showToast({ title: '修改成功', icon: 'success' })
    } else {
      await memberLevelApi.create(payload)
      uni.showToast({ title: '创建成功', icon: 'success' })
    }
    setTimeout(() => {
      uni.navigateBack()
    }, 900)
  } catch (err) {
    console.error('保存会员等级失败:', err)
    uni.showToast({ title: '保存失败，请重试', icon: 'none' })
  } finally {
    saving.value = false
  }
}

onLoad((options: any) => {
  const id = Number(options?.id || 0)
  if (id) {
    isEdit.value = true
    editId.value = id
    loadDetail(id)
  }
})
</script>

<style lang="scss" scoped>
.config-page {
  min-height: 100vh;
  background: transparent;padding-bottom: calc(160rpx + env(safe-area-inset-bottom));
}

.form-content {
  padding: 20rpx $uni-spacing-base 0;
}

.config-tip {
  display: flex;
  align-items: center;
  gap: 16rpx;
  padding: 18rpx 20rpx;
  margin-bottom: 16rpx;
  background: $uni-color-primary-soft;
  border-radius: $uni-border-radius-lg;
}

.config-tip-icon {
  width: 44rpx;
  height: 44rpx;
  flex-shrink: 0;
}

.config-tip-copy {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 5rpx;
}

.config-tip-title {
  font-size: $zx-font-caption;
  font-weight: 700;
  color: $uni-color-primary;
}

.config-tip-text {
  font-size: $zx-font-micro;
  line-height: 1.45;
  color: $uni-color-primary;
  opacity: 0.82;
}

.form-card {
  margin-bottom: 16rpx;
  padding: 24rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.form-section-title {
  margin-bottom: 20rpx;
  padding-bottom: 14rpx;
  border-bottom: 1rpx solid $uni-gray-50;
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
}

.form-item {
  margin-bottom: 24rpx;
}

.form-item:last-child {
  margin-bottom: 0;
}

.form-label {
  display: block;
  margin-bottom: 12rpx;
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-text-color;
}

.required {
  color: $uni-color-error;
}

.form-input {
  width: 100%;
  height: 82rpx;
  padding: 0 20rpx;
  border-radius: $uni-border-radius-base;
  background: $uni-bg-color-page;
  border: 1rpx solid $zx-black-30;
  font-size: $zx-font-body;
  color: $uni-text-color;
  box-sizing: border-box;
}

.input-placeholder {
  color: $uni-gray-300;
}

.input-wrap {
  display: flex;
  align-items: center;
  gap: 12rpx;
}

.input-wrap .form-input {
  flex: 1;
  min-width: 0;
}

.input-unit {
  font-size: $zx-font-caption;
  color: $uni-gray-500;
  flex-shrink: 0;
}

.form-help {
  display: block;
  margin-top: 10rpx;
  font-size: $zx-font-micro;
  line-height: 1.4;
  color: $uni-gray-400;
}

.range-row {
  display: flex;
  align-items: center;
  gap: 10rpx;
}

.range-input-wrap {
  flex: 1;
  min-width: 0;
}

.range-label {
  display: block;
  margin-bottom: 8rpx;
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.range-sep {
  margin-top: 28rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-300;
  flex-shrink: 0;
}

.form-textarea {
  width: 100%;
  height: 180rpx;
  padding: 18rpx 20rpx;
  border-radius: $uni-border-radius-base;
  background: $uni-bg-color-page;
  border: 1rpx solid $zx-black-30;
  font-size: $zx-font-body;
  line-height: 1.5;
  color: $uni-text-color;
  box-sizing: border-box;
}

.status-row {
  display: flex;
  gap: 12rpx;
}

.status-option {
  flex: 1;
  height: 70rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: $uni-border-radius-base;
  border: 1rpx solid $zx-black-30;
  background: $uni-bg-color-page;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.status-option--active {
  background: $uni-color-primary;
  border-color: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-weight: 600;
}

.bottom-bar {
  position: fixed;
  left: 0;
  right: 0;
  bottom: 0;
  padding: 16rpx $uni-spacing-base calc(16rpx + env(safe-area-inset-bottom));
  background: $uni-bg-color;
  border-top: 1rpx solid $zx-black-30;
}

.save-btn {
  height: 86rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: $uni-border-radius-pill;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-size: $zx-font-body;
  font-weight: 600;
  box-shadow: 0 10rpx 24rpx $zx-primary-250;
}

.save-btn--disabled {
  opacity: 0.6;
}

.safe-bottom {
  height: env(safe-area-inset-bottom);
}
</style>
