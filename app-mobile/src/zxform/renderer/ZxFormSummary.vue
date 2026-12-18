<template>
    <view class="zxf-summary">
        <view class="zxf-summary__row">
            <text class="zxf-summary__label">商品金额</text>
            <text class="zxf-summary__value">{{ money(summary.goodsAmount) }}</text>
        </view>
        <view class="zxf-summary__row">
            <text class="zxf-summary__label">税额</text>
            <text class="zxf-summary__value">{{ money(summary.taxAmount) }}</text>
        </view>
        <view class="zxf-summary__row zxf-summary__row--total">
            <text class="zxf-summary__label">合计</text>
            <text class="zxf-summary__value">{{ money(summary.totalAmount) }}</text>
        </view>
        <view class="zxf-summary__row">
            <text class="zxf-summary__label">基准数量</text>
            <text class="zxf-summary__value">{{ summary.totalQtyBase }}</text>
        </view>
        <view class="zxf-summary__row">
            <text class="zxf-summary__label">明细行</text>
            <text class="zxf-summary__value">{{ summary.lineCount }} 行（赠送 {{ summary.giftLineCount }} 行）</text>
        </view>
        <view class="zxf-summary__parts" v-if="parts.length > 0">
            <text class="zxf-summary__label">数量拆解</text>
            <view class="zxf-summary__parts-list">
                <text class="zxf-summary__part" v-for="(part, index) in parts" :key="part.unit + '-' + index">
                    {{ part.quantity }}{{ part.unit }}
                </text>
            </view>
        </view>
    </view>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import type { FormSummary, FormUnitInput } from '../core'
import { describeBaseQuantity } from '../core'

const props = defineProps<{
    summary: FormSummary
    units: FormUnitInput[]
    mainUnit?: string
}>()

const parts = computed(() => describeBaseQuantity(props.summary.totalQtyBase, props.units, props.mainUnit))

function money(value: number): string {
    const n = Number(value)
    return (Number.isFinite(n) ? n : 0).toFixed(2)
}
</script>

<style scoped lang="scss">
.zxf-summary {
    display: flex;
    flex-direction: column;
    gap: 8rpx;
    padding: 24rpx 20rpx;
    border: 1rpx solid $uni-border-color;
    border-radius: $uni-border-radius-base;
    background: $uni-bg-color;
}

.zxf-summary__row {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 16rpx;
}

.zxf-summary__row--total .zxf-summary__value {
    font-size: $zx-font-title;
    font-weight: 700;
    color: $uni-color-primary;
}

.zxf-summary__label {
    font-size: $zx-font-caption;
    color: $uni-text-color-grey;
}

.zxf-summary__value {
    font-size: $zx-font-body;
    color: $uni-text-color;
}

.zxf-summary__parts {
    display: flex;
    flex-direction: column;
    gap: 8rpx;
}

.zxf-summary__parts-list {
    display: flex;
    flex-wrap: wrap;
    gap: 8rpx;
}

.zxf-summary__part {
    padding: 4rpx 16rpx;
    border-radius: $uni-border-radius-pill;
    background: $uni-color-primary-soft;
    font-size: $zx-font-caption;
    color: $uni-color-primary;
}
</style>
