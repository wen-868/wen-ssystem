<template>
    <view class="zxf-lines">
        <view class="zxf-lines__head">
            <text class="zxf-lines__title">明细行（同商品可多行，不自动合并）</text>
        </view>
        <view class="zxf-lines__row" v-for="(row, index) in rows" :key="row.id">
            <view class="zxf-lines__row-top">
                <text class="zxf-lines__sku">{{ row.skuName || row.skuId || '未选择商品' }}</text>
                <text class="zxf-lines__gift" v-if="isGiftRow(row)">0 元赠送</text>
                <text class="zxf-lines__index">#{{ index + 1 }}</text>
            </view>
            <view class="zxf-lines__row-fields">
                <picker
                    class="zxf-lines__picker"
                    :range="unitNames(row)"
                    :value="unitIndex(row)"
                    :disabled="disabled"
                    @change="onUnitChange(row, $event)"
                >
                    <view class="zxf-lines__picker-value">
                        <text>{{ row.inputUnit || '单位' }}</text>
                    </view>
                </picker>
                <input
                    class="zxf-lines__input"
                    :value="String(row.inputQty)"
                    :disabled="disabled"
                    placeholder="数量"
                    @input="onQtyChange(row, $event)"
                />
                <input
                    class="zxf-lines__input"
                    :value="String(row.unitPrice)"
                    :disabled="disabled"
                    placeholder="主单位价"
                    @input="onPriceChange(row, $event)"
                />
                <view class="zxf-lines__remove" @tap="removeRow(row.id)">
                    <text>删除</text>
                </view>
            </view>
        </view>
        <view class="zxf-lines__add" @tap="addRow">
            <text>添加明细行</text>
        </view>
    </view>
</template>

<script setup lang="ts">
import type { FormLineItem } from '../core'

const props = defineProps<{
    rows: FormLineItem[]
    disabled?: boolean
}>()

const emit = defineEmits<{
    (e: 'add'): void
    (e: 'remove', id: string): void
    (e: 'update', payload: { id: string; patch: Partial<FormLineItem> }): void
}>()

function isGiftRow(row: FormLineItem): boolean {
    return Boolean(row.isGift) || Number(row.unitPrice) === 0
}

function unitNames(row: FormLineItem): string[] {
    return (row.units || []).map((unit) => unit.name)
}

function unitIndex(row: FormLineItem): number {
    const idx = (row.units || []).findIndex((unit) => unit.name === row.inputUnit)
    return idx < 0 ? 0 : idx
}

function addRow(): void {
    if (props.disabled) return
    emit('add')
}

function removeRow(id: string): void {
    if (props.disabled) return
    emit('remove', id)
}

function onUnitChange(row: FormLineItem, event: any): void {
    if (props.disabled) return
    const idx = Number(event?.detail?.value ?? 0)
    const unit = (row.units || [])[idx]
    if (unit) emit('update', { id: row.id, patch: { inputUnit: unit.name } })
}

function onQtyChange(row: FormLineItem, event: any): void {
    if (props.disabled) return
    const raw = event?.detail?.value ?? ''
    emit('update', { id: row.id, patch: { inputQty: raw === '' ? 0 : Number(raw) } })
}

function onPriceChange(row: FormLineItem, event: any): void {
    if (props.disabled) return
    const raw = event?.detail?.value ?? ''
    const price = raw === '' ? 0 : Number(raw)
    emit('update', { id: row.id, patch: { unitPrice: price, isGift: price === 0 } })
}
</script>

<style scoped lang="scss">
.zxf-lines {
    display: flex;
    flex-direction: column;
    gap: 12rpx;
    padding: 16rpx 0;
    border-bottom: 1rpx solid $uni-gray-50;
}

.zxf-lines__title {
    font-size: $zx-font-body;
    font-weight: 600;
    color: $uni-text-color;
}

.zxf-lines__row {
    padding: 12rpx 16rpx;
    border: 1rpx solid $uni-border-color;
    border-radius: $uni-border-radius-base;
    background: $uni-bg-color;
}

.zxf-lines__row-top {
    display: flex;
    align-items: center;
    gap: 12rpx;
    margin-bottom: 8rpx;
}

.zxf-lines__sku {
    flex: 1;
    min-width: 0;
    font-size: $zx-font-caption;
    color: $uni-text-color;
}

.zxf-lines__gift {
    padding: 2rpx 12rpx;
    border-radius: $uni-border-radius-pill;
    background: $uni-color-primary-soft;
    font-size: $zx-font-caption;
    color: $uni-color-primary;
}

.zxf-lines__index {
    font-size: $zx-font-caption;
    color: $uni-gray-400;
}

.zxf-lines__row-fields {
    display: flex;
    align-items: center;
    gap: 8rpx;
}

.zxf-lines__picker,
.zxf-lines__picker-value,
.zxf-lines__input {
    min-height: 56rpx;
    padding: 8rpx 16rpx;
    box-sizing: border-box;
    border: 1rpx solid $uni-border-color;
    border-radius: $uni-border-radius-base;
    font-size: $zx-font-caption;
    color: $uni-text-color;
    background: $uni-bg-color;
}

.zxf-lines__picker {
    width: 150rpx;
}

.zxf-lines__input {
    flex: 1;
    min-width: 0;
}

.zxf-lines__remove text {
    font-size: $zx-font-caption;
    color: $zx-color-error;
}

.zxf-lines__add text {
    font-size: $zx-font-caption;
    color: $uni-color-primary;
}
</style>
