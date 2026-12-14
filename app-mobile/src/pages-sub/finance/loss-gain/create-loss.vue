<template>
  <view class="create-loss-page">
    <page-header title="创建报损单" @back="goBack" />
    <!-- 报损原因 -->
    <view class="form-section">
      <view class="section-title">报损原因 <text class="required">*</text></view>
      <view class="reason-grid">
        <view
          class="reason-item"
          v-for="item in lossReasons"
          :key="item.value"
          :class="{ active: formData.reason === item.value }"
          @tap="formData.reason = item.value"
        >
          <text class="reason-text">{{ item.label }}</text>
        </view>
      </view>
    </view>

    <!-- 商品明细 -->
    <view class="form-section">
      <view class="section-header">
        <text class="section-title">商品明细 <text class="required">*</text></text>
        <text class="add-btn" @tap="showProductPicker = true">+ 添加商品</text>
      </view>

      <view class="goods-list" v-if="selectedProducts.length > 0">
        <view class="goods-item" v-for="(item, index) in selectedProducts" :key="item.skuId">
          <view class="goods-info">
            <text class="goods-name">{{ item.skuName }}</text>
            <text class="goods-remove" @tap="removeProduct(index)">删除</text>
          </view>
          <view class="goods-qty-row">
            <text class="qty-label">报损数量</text>
            <view class="qty-stepper">
              <view class="qty-btn" @tap="decreaseQty(index)">
                <text>-</text>
              </view>
              <input class="qty-input" type="number" v-model="item.quantity" />
              <view class="qty-btn qty-btn--plus" @tap="increaseQty(index)">
                <text>+</text>
              </view>
            </view>
          </view>
        </view>
      </view>

      <view class="empty-goods" v-else @tap="showProductPicker = true">
        <text class="empty-icon">+</text>
        <text class="empty-text">点击添加商品</text>
      </view>
    </view>

    <!-- 照片凭证 -->
    <view class="form-section">
      <view class="section-title">照片凭证（可选）</view>
      <view class="upload-list">
        <view class="upload-item" v-for="(photo, index) in formData.photos" :key="index">
          <image class="upload-img" :src="photo" mode="aspectFill" />
          <view class="upload-remove" @tap="removePhoto(index)">
            <text>×</text>
          </view>
        </view>
        <view class="upload-add" v-if="formData.photos.length < 6" @tap="chooseImage">
          <text class="upload-icon">+</text>
          <text class="upload-text">上传照片</text>
        </view>
      </view>
    </view>

    <!-- 备注说明 -->
    <view class="form-section">
      <view class="section-title">备注说明</view>
      <textarea
        class="remark-input"
        v-model="formData.remark"
        placeholder="请输入备注说明"
        maxlength="500"
      />
      <text class="remark-count">{{ formData.remark.length }}/500</text>
    </view>

    <!-- 提交按钮 -->
    <view class="bottom-bar">
      <view class="submit-btn" :class="{ disabled: !canSubmit }" @tap="onSubmit">
        <text class="submit-text">提交报损单</text>
      </view>
    </view>

    <!-- 商品选择弹窗 -->
    <view class="picker-mask" v-if="showProductPicker" @tap="showProductPicker = false">
      <view class="picker-panel" @tap.stop>
        <view class="picker-header">
          <text class="picker-title">选择商品</text>
          <text class="picker-close" @tap="showProductPicker = false">×</text>
        </view>
        <view class="picker-search">
          <input class="picker-search-input" v-model="searchKeyword" placeholder="搜索商品名称" />
        </view>
        <scroll-view class="picker-list" scroll-y>
          <view
            class="picker-item"
            v-for="item in filteredProducts"
            :key="item.id"
            @tap="toggleProduct(item)"
          >
            <view class="picker-check" :class="{ checked: isSelected(item.id) }">
              <check-icon v-if="isSelected(item.id)" />
            </view>
            <view class="picker-info">
              <text class="picker-name">{{ item.name }}</text>
              <text class="picker-spec">{{ item.spec }}</text>
            </view>
          </view>
        </scroll-view>
        <view class="picker-footer">
          <text class="picker-count">已选 {{ tempSelected.length }} 件</text>
          <view class="picker-confirm" @tap="confirmProductSelection">确定</view>
        </view>
      </view>
    </view>
  </view>
</template>

<script setup lang="ts">
import pageHeader from '@/components/page-header/page-header.vue'

function goBack() {
  uni.navigateBack()
}
import { ref, reactive, computed, onMounted } from 'vue'
import { inventoryLossGainApi, LOSS_REASONS } from '@/api/modules/inventory-loss-gain'
import { productsApi } from '@/api/modules/products'

const lossReasons = LOSS_REASONS

interface SelectedProduct {
  skuId: number
  skuName: string
  quantity: string
}

const formData = reactive({
  reason: '',
  remark: '',
  photos: [] as string[],
})

const selectedProducts = ref<SelectedProduct[]>([])
const showProductPicker = ref(false)
const searchKeyword = ref('')
const tempSelected = ref<number[]>([])

// 商品列表从API加载
const productList = ref<Array<{ id: number; name: string; spec: string }>>([])

async function loadProducts() {
  try {
    const res = await productsApi.list({ page: 1, pageSize: 100 })
    productList.value = (res.list || []).map((p: any) => ({
      id: p.id,
      name: p.name,
      spec: p.specs || p.unit || '',
    }))
  } catch (err) {
    console.error('加载商品列表失败:', err)
    productList.value = []
  }
}

onMounted(() => {
  loadProducts()
})

const filteredProducts = computed(() => {
  if (!searchKeyword.value) return productList.value
  const kw = searchKeyword.value.toLowerCase()
  return productList.value.filter(p => p.name.toLowerCase().includes(kw))
})

const canSubmit = computed(() => {
  return formData.reason &&
    selectedProducts.value.length > 0 &&
    selectedProducts.value.every(p => Number(p.quantity) > 0)
})

function isSelected(id: number): boolean {
  return tempSelected.value.includes(id)
}

function toggleProduct(product: { id: number; name: string }) {
  const idx = tempSelected.value.indexOf(product.id)
  if (idx > -1) {
    tempSelected.value.splice(idx, 1)
  } else {
    tempSelected.value.push(product.id)
  }
}

function confirmProductSelection() {
  // 添加新选中的商品
  for (const id of tempSelected.value) {
    const exists = selectedProducts.value.find(p => p.skuId === id)
    if (!exists) {
      const product = productList.value.find(p => p.id === id)
      if (product) {
        selectedProducts.value.push({
          skuId: product.id,
          skuName: product.name,
          quantity: '1',
        })
      }
    }
  }
  // 移除取消选中的商品
  selectedProducts.value = selectedProducts.value.filter(p => tempSelected.value.includes(p.skuId))
  showProductPicker.value = false
}

function showPicker() {
  tempSelected.value = selectedProducts.value.map(p => p.skuId)
  showProductPicker.value = true
}

function removeProduct(index: number) {
  selectedProducts.value.splice(index, 1)
}

function increaseQty(index: number) {
  const qty = Number(selectedProducts.value[index].quantity) || 0
  selectedProducts.value[index].quantity = String(qty + 1)
}

function decreaseQty(index: number) {
  const qty = Number(selectedProducts.value[index].quantity) || 0
  if (qty > 1) {
    selectedProducts.value[index].quantity = String(qty - 1)
  }
}

function chooseImage() {
  uni.chooseImage({
    count: 6 - formData.photos.length,
    success: (res) => {
      formData.photos.push(...res.tempFilePaths)
    },
  })
}

function removePhoto(index: number) {
  formData.photos.splice(index, 1)
}

async function onSubmit() {
  if (!canSubmit.value) {
    uni.showToast({ title: '请填写完整信息', icon: 'none' })
    return
  }

  try {
    await inventoryLossGainApi.createLoss({
      reason: formData.reason,
      remark: formData.remark,
      photos: formData.photos,
      items: selectedProducts.value.map(p => ({
        skuId: p.skuId,
        quantity: Number(p.quantity),
      })),
    })
    uni.showToast({ title: '提交成功', icon: 'success' })
    setTimeout(() => {
      uni.navigateBack()
    }, 1500)
  } catch (err) {
    console.error('提交失败:', err)
    uni.showToast({ title: '提交失败，请重试', icon: 'none' })
  }
}
</script>

<style lang="scss" scoped>
.create-loss-page {
  min-height: 100vh;
  background: transparent;padding-bottom: calc(140rpx + env(safe-area-inset-bottom));
}

.form-section {
  background: $uni-bg-color;
  margin: $uni-spacing-md $uni-spacing-base;
  border-radius: $uni-border-radius-xs;
  padding: $uni-spacing-base;
}

.section-header {
  display: flex;
  justify-content: space-between;
  align-items: center;
  margin-bottom: 20rpx;
}

.section-title {
  font-size: $zx-font-subtitle;
  font-weight: 600;
  color: $uni-gray-700;
  margin-bottom: $uni-spacing-md;
}

.section-header .section-title {
  margin-bottom: 0;
}

.required {
  color: $uni-color-error;
}

.add-btn {
  font-size: $zx-font-body;
  color: $uni-color-primary;
}

/* 原因选择 */
.reason-grid {
  display: flex;
  flex-wrap: wrap;
  gap: $uni-spacing-sm;
}

.reason-item {
  padding: $uni-spacing-sm $uni-spacing-lg;
  background: $uni-bg-color-page;
  border-radius: $uni-border-radius-base;
  border: 2rpx solid transparent;
}

.reason-item.active {
  background: $uni-color-primary-soft;
  border-color: $uni-color-primary;
}

.reason-text {
  font-size: $zx-font-body;
  color: $uni-gray-500;
}

.reason-item.active .reason-text {
  color: $uni-color-primary;
  font-weight: 500;
}

/* 商品列表 */
.goods-list {
  display: flex;
  flex-direction: column;
  gap: $uni-spacing-sm;
}

.goods-item {
  background: $uni-gray-50;
  border-radius: $uni-border-radius-xs;
  padding: $uni-spacing-md;
}

.goods-info {
  display: flex;
  justify-content: space-between;
  align-items: center;
  margin-bottom: $uni-spacing-sm;
}

.goods-name {
  font-size: $zx-font-body;
  font-weight: 500;
  color: $uni-gray-700;
  flex: 1;
}

.goods-remove {
  font-size: $zx-font-caption;
  color: $uni-color-error;
  padding: 0 $uni-spacing-xs;
}

.goods-qty-row {
  display: flex;
  justify-content: space-between;
  align-items: center;
}

.qty-label {
  font-size: $zx-font-body;
  color: $uni-gray-500;
}

.qty-stepper {
  display: flex;
  align-items: center;
  background: $uni-bg-color;
  border-radius: 8rpx;
  border: 1rpx solid $uni-gray-200;
}

.qty-btn {
  width: 60rpx;
  height: 60rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-subtitle;
  color: $uni-gray-500;
}

.qty-btn--plus {
  color: $uni-color-primary;
}

.qty-input {
  width: 100rpx;
  height: 60rpx;
  text-align: center;
  font-size: $zx-font-body;
  border-left: 1rpx solid $uni-gray-200;
  border-right: 1rpx solid $uni-gray-200;
}

.empty-goods {
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 60rpx 0;
  background: $uni-gray-50;
  border-radius: $uni-border-radius-xs;
  border: 2rpx dashed $uni-gray-300;
}

.empty-icon {
  font-size: $zx-font-display;
  color: $uni-gray-300;
  margin-bottom: $uni-spacing-sm;
}

.empty-text {
  font-size: $zx-font-body;
  color: $uni-gray-400;
}

/* 上传照片 */
.upload-list {
  display: flex;
  flex-wrap: wrap;
  gap: $uni-spacing-sm;
}

.upload-item {
  position: relative;
  width: 160rpx;
  height: 160rpx;
  border-radius: $uni-border-radius-xs;
  overflow: hidden;
}

.upload-img {
  width: 100%;
  height: 100%;
}

.upload-remove {
  position: absolute;
  top: 0;
  right: 0;
  width: 40rpx;
  height: 40rpx;
  background: $zx-black-500;
  color: $uni-text-color-inverse;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-body;
  border-bottom-left-radius: $uni-border-radius-xs;
}

.upload-add {
  width: 160rpx;
  height: 160rpx;
  border: 2rpx dashed $uni-gray-300;
  border-radius: $uni-border-radius-xs;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  background: $uni-gray-50;
}

.upload-icon {
  font-size: $zx-font-display;
  color: $uni-gray-300;
  margin-bottom: $uni-spacing-xs;
}

.upload-text {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

/* 备注 */
.remark-input {
  width: 100%;
  height: 200rpx;
  background: $uni-bg-color-page;
  border-radius: $uni-border-radius-xs;
  padding: $uni-spacing-md;
  font-size: $zx-font-body;
  box-sizing: border-box;
}

.remark-count {
  display: block;
  text-align: right;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
  margin-top: $uni-spacing-xs;
}

/* 底部按钮 */
.bottom-bar {
  position: fixed;
  left: 0;
  right: 0;
  bottom: 0;
  padding: 20rpx 24rpx;
  padding-bottom: calc(20rpx + env(safe-area-inset-bottom));
  background: $uni-bg-color;
  box-shadow: 0 -2rpx 12rpx $zx-black-60;
}

.submit-btn {
  height: 88rpx;
  background: $uni-color-error;
  border-radius: 44rpx;
  display: flex;
  align-items: center;
  justify-content: center;
}

.submit-btn.disabled {
  background: $uni-gray-300;
}

.submit-text {
  font-size: $zx-font-subtitle;
  font-weight: 600;
  color: $uni-text-color-inverse;
}

/* 商品选择弹窗 */
.picker-mask {
  position: fixed;
  top: 0;
  left: 0;
  right: 0;
  bottom: 0;
  background: $zx-black-500;
  z-index: 1000;
  display: flex;
  align-items: flex-end;
}

.picker-panel {
  width: 100%;
  max-height: 80vh;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-sm $uni-border-radius-sm 0 0;
  display: flex;
  flex-direction: column;
}

.picker-header {
  display: flex;
  justify-content: space-between;
  align-items: center;
  padding: 24rpx 32rpx;
  border-bottom: 1rpx solid $uni-gray-100;
}

.picker-title {
  font-size: $zx-font-subtitle;
  font-weight: 600;
  color: $uni-gray-700;
}

.picker-close {
  font-size: $zx-font-headline;
  color: $uni-gray-400;
  padding: 0 $uni-spacing-sm;
}

.picker-search {
  padding: 16rpx 24rpx;
}

.picker-search-input {
  height: 72rpx;
  background: $uni-bg-color-page;
  border-radius: $uni-border-radius-lg;
  padding: 0 $uni-spacing-base;
  font-size: $zx-font-body;
}

.picker-list {
  flex: 1;
  max-height: 50vh;
  padding: 0 $uni-spacing-lg;
}

.picker-item {
  display: flex;
  align-items: center;
  padding: $uni-spacing-md 0;
  border-bottom: 1rpx solid $uni-bg-color-grey;
}

.picker-check {
  width: 44rpx;
  height: 44rpx;
  border: 2rpx solid $uni-gray-300;
  border-radius: 50%;
  margin-right: $uni-spacing-md;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-caption;
  color: $uni-text-color-inverse;
  flex-shrink: 0;
}

.picker-check.checked {
  background: $uni-color-primary;
  border-color: $uni-color-primary;
}

.picker-info {
  flex: 1;
}

.picker-name {
  font-size: $zx-font-body;
  color: $uni-gray-700;
  display: block;
  margin-bottom: 4rpx;
}

.picker-spec {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.picker-footer {
  display: flex;
  justify-content: space-between;
  align-items: center;
  padding: $uni-spacing-md $uni-spacing-base;
  padding-bottom: calc($uni-spacing-md + env(safe-area-inset-bottom));
  border-top: 1rpx solid $uni-gray-100;
}

.picker-count {
  font-size: $zx-font-body;
  color: $uni-gray-500;
}

.picker-confirm {
  padding: $uni-spacing-sm $uni-spacing-xl;
  background: $uni-color-primary;
  border-radius: $uni-border-radius-base;
  color: $uni-text-color-inverse;
  font-size: $zx-font-body;
  font-weight: 500;
}
</style>
