<template>
    <view
        class="product-card"
        :class="{ 'product-card--success': selectionMode && success }"
        data-zxform-component="ZxProductArchiveCard"
        :data-zxform-template="templateTag"
        :data-sku-id="String(fields.skuId ?? '')"
        @tap="emit('tap')"
    >
        <view
            class="select-success-sweep"
            v-if="selectionMode && success"
            :key="'sweep-' + fields.skuId + '-' + successCount"
        ></view>
        <view
            class="select-success-tip"
            v-if="selectionMode && success"
            :key="'tip-' + fields.skuId + '-' + successCount"
        >
            {{ successTip }}
        </view>
        <view class="product-image-wrap">
            <image
                v-if="fields.mainImage"
                class="product-image"
                :src="String(fields.mainImage)"
                mode="aspectFill"
                lazy-load
            />
            <view v-else class="product-image-placeholder">
                <text class="placeholder-letter">{{ (String(fields.spuName || fields.skuName || '') || '商')[0] }}</text>
            </view>
            <view class="offline-tag" v-if="offline">
                <text class="offline-tag-text">仅线下</text>
            </view>
        </view>
        <view class="product-info">
            <text class="product-name">{{ fields.spuName || fields.skuName }}</text>
            <text class="product-spec">{{ fields.specs || '标准规格' }}</text>
            <view class="product-meta">
                <template v-if="selectionMode">
                    <text class="price-tag" :class="isWholesale ? 'price-tag--ws' : 'price-tag--rt'">{{ priceLabel }} ¥{{ fmtPrice(customerPrice) }}</text>
                </template>
                <template v-else>
                    <text class="price-tag price-tag--ws">批 ¥{{ fmtPrice(fields.wholesalePrice) }}</text>
                    <text class="price-tag price-tag--rt">零 ¥{{ fmtPrice(fields.retailPrice) }}</text>
                </template>
                <text class="product-stock" :class="stockClass" :data-zx-field="'availableQty'">
                    库 {{ fmtQty(fields.availableQty) }}
                </text>
            </view>
        </view>
    </view>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { FormModel } from '@/zxform/core/model'
import { buildFormView } from '@/zxform/renderer/view'
import { PRODUCT_ARCHIVE_DEFINITION, PRODUCT_ARCHIVE_FORM_KEY } from '@/zxform/templates/product-archive'
import { businessSettingsState, formatPriceNumber, formatQuantityNumber } from '@/utils/business-settings'
import type { ProductArchiveRecord } from '@/offline/repositories/product-archive'

const props = withDefaults(
    defineProps<{
        record: ProductArchiveRecord
        selectionMode?: boolean
        success?: boolean
        successCount?: number
        successTip?: string
        offline?: boolean
        customerType?: string
    }>(),
    { selectionMode: false, success: false, successCount: 1, successTip: '', offline: false, customerType: 'RETAIL' },
)

const emit = defineEmits<{ (e: 'tap'): void }>()

const templateTag = computed(() => `${PRODUCT_ARCHIVE_DEFINITION.formKey}@${PRODUCT_ARCHIVE_DEFINITION.version}`)

/** 每个可见卡片只从 product.archive 模板构建一次视图；数据全部来自 N 条记录中的一条 */
const view = computed(() => {
    const model = new FormModel({
        definition: PRODUCT_ARCHIVE_DEFINITION,
        tenantId: props.record.tenantId,
        localId: props.record.localId,
        values: props.record.values,
    })
    return buildFormView(model)
})

const fields = computed<Record<string, any>>(() => {
    const out: Record<string, any> = {}
    for (const section of view.value.sections) {
        for (const field of section.fields) out[field.key] = field.value
    }
    return out
})

const isWholesale = computed(() => String(props.customerType || '').toUpperCase().includes('WHOLESALE'))
const priceLabel = computed(() => (isWholesale.value ? '批' : '零'))

const customerPrice = computed(() => {
    const fallback = Number(fields.value.retailPrice ?? 0)
    if (isWholesale.value) {
        const wp = fields.value.wholesalePrice
        if (wp !== null && wp !== undefined && Number.isFinite(Number(wp))) return Number(wp)
        return fallback
    }
    const rp = fields.value.retailPrice
    if (rp !== null && rp !== undefined && Number.isFinite(Number(rp))) return Number(rp)
    return fallback
})

const stockClass = computed(() => {
    const stock = Number(fields.value.availableQty ?? 0)
    if (stock <= 0) return 'stock-out'
    if (stock <= 10) return 'stock-low'
    return 'stock-ok'
})

function fmtPrice(value: unknown): string {
    return formatPriceNumber(value as any, businessSettingsState)
}

function fmtQty(value: unknown): string {
    return formatQuantityNumber(value as any, businessSettingsState)
}

defineExpose({ templateKey: PRODUCT_ARCHIVE_FORM_KEY })
</script>

<style lang="scss" scoped>
.product-card {
  position: relative;
  overflow: hidden;
  display: flex;
  align-items: center;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-base;
  padding: $uni-spacing-sm;
  margin-bottom: $uni-spacing-md;
  box-shadow: $uni-shadow-card;
  border: 1rpx solid $zx-black-30;
  box-sizing: border-box;
  height: $zx-list-card-height;
  transition:
    background-color var(--zx-motion-base) var(--zx-ease-out),
    border-color var(--zx-motion-base) var(--zx-ease-out),
    box-shadow var(--zx-motion-base) var(--zx-ease-out);
}

.product-image-wrap {
  width: 112rpx;
  height: 112rpx;
  background: $uni-bg-color-grey;
  border-radius: $uni-border-radius-sm;
  overflow: hidden;
  position: relative;
  flex-shrink: 0;
  margin-right: $uni-spacing-sm;
}

.offline-tag {
  position: absolute;
  top: 8rpx;
  left: 8rpx;
  padding: 4rpx 12rpx;
  background: $zx-antred-900;
  border-radius: 6rpx;
}

.offline-tag-text {
  font-size: $zx-font-micro;
  color: $uni-text-color-inverse;
  font-weight: 500;
}

.product-image {
  width: 100%;
  height: 100%;
}

.product-image-placeholder {
  width: 100%;
  height: 100%;
  display: flex;
  align-items: center;
  justify-content: center;
  background: $uni-bg-color-grey;
}

.placeholder-letter {
  font-size: $zx-font-subtitle;
  font-weight: 800;
  color: $uni-gray-400;
}

.product-info {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  justify-content: center;
  gap: 0;
}

.product-spec {
  font-size: $zx-font-micro;
  color: $uni-gray-500;
  margin-top: 4rpx;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.product-meta {
  display: grid;
  grid-template-columns: 1fr 1fr auto;
  align-items: center;
  gap: 8rpx;
  margin-top: 10rpx;
}

.product-name {
  font-size: $zx-font-caption;
  color: $uni-text-color;
  font-weight: 600;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  line-height: 1.4;
  letter-spacing: -0.2rpx;
}

.price-tag {
  min-width: 0;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  font-size: $zx-font-micro;
  font-weight: 700;
  font-family: 'SF Mono', 'Fira Code', monospace;
  line-height: 1.2;
}

.price-tag--ws {
  color: $uni-color-primary;
}

.price-tag--rt {
  color: $uni-gray-400;
  text-decoration: line-through;
}

.product-stock {
  min-width: 0;
  justify-self: end;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  font-size: $zx-font-micro;
  color: $uni-gray-500;
  font-family: 'SF Mono', 'Fira Code', monospace;
  display: flex;
  align-items: center;
  gap: 6rpx;
}

.product-stock::before {
  content: '';
  width: 8rpx;
  height: 8rpx;
  border-radius: 50%;
  background: $uni-gray-400;
  flex-shrink: 0;
}

.stock-low {
  color: $ai-warning;
  font-weight: 700;
}

.stock-low::before {
  background: $uni-color-error;
}

.stock-out {
  color: $ai-danger;
  font-weight: 700;
}

.stock-out::before {
  background: $uni-color-error;
}

.stock-ok {
  color: $uni-gray-500;
}

.product-card--success {
  background: $ai-success-bg;
}

.select-success-sweep {
  position: absolute;
  z-index: 3;
  top: -20%;
  bottom: -20%;
  left: 0;
  width: 38%;
  pointer-events: none;
  background: linear-gradient(90deg, transparent, rgba(255, 255, 255, 0.85), transparent);
  animation: zxSelectSweep var(--zx-motion-enter) var(--zx-ease-out) both;
}

.select-success-tip {
  position: absolute;
  z-index: 4;
  right: 12rpx;
  top: 10rpx;
  padding: 4rpx 14rpx;
  border-radius: 999rpx;
  background: $uni-color-success;
  color: $uni-text-color-inverse;
  font-size: $zx-font-micro;
  font-weight: 600;
  animation: zxBadgePop var(--zx-motion-base) var(--zx-ease-spring) both;
}
</style>
