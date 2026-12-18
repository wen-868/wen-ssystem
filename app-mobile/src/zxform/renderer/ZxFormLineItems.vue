<template>
    <view class="zxf-lines">
        <!-- 销售开单变体（widget.variant='sale'）：同商品可多行，不自动合并；手填价与 0 元赠送保留 -->
        <template v-if="isSale">
            <view class="zxf-lines__head">
                <text class="zxf-lines__title">商品明细</text>
                <text class="zxf-lines__count">{{ rows.length }} 种</text>
            </view>
            <view class="zxf-lines__empty" v-if="rows.length === 0">
                <text>暂无商品，点击下方「添加商品」或「扫码」快速录入</text>
            </view>
            <view class="zxf-lines__sale-row" v-for="row in rows" :key="row.id">
                <view class="zxf-lines__row-top">
                    <text class="zxf-lines__sku">{{ row.productName || row.skuName || row.skuId || '未选择商品' }}</text>
                    <text class="zxf-lines__gift" v-if="isGiftRow(row)">0 元赠送</text>
                    <text class="zxf-lines__spec" v-if="row.spec">{{ row.spec }}</text>
                    <text class="zxf-lines__amount">{{ lineAmount(row) }}</text>
                </view>
                <view class="zxf-lines__row-fields">
                    <text class="zxf-lines__qty-label">单价</text>
                    <input
                        class="zxf-lines__input"
                        :value="String(row.unitPrice ?? 0)"
                        :disabled="disabled"
                        type="digit"
                        placeholder="单价"
                        @input="onPriceChange(row, $event)"
                    />
                    <text class="zxf-lines__unit-label">/{{ row.mainUnit || row.inputUnit }}</text>
                    <view class="zxf-lines__qty-group">
                        <view class="zxf-lines__qty-btn" @tap="stepQty(row, -1)">−</view>
                        <input
                            class="zxf-lines__qty-input"
                            :value="String(row.inputQty ?? 1)"
                            :disabled="disabled"
                            type="digit"
                            placeholder="数量"
                            @input="onQtyChange(row, $event)"
                        />
                        <view class="zxf-lines__qty-btn" @tap="stepQty(row, 1)">+</view>
                    </view>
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
                    <view class="zxf-lines__remove" @tap="removeRow(row.id)">
                        <text>删除</text>
                    </view>
                </view>
                <view class="zxf-lines__trace" v-if="row.traceEnabled">
                    <text class="zxf-lines__trace-label">追溯码</text>
                    <view class="zxf-lines__trace-codes" v-if="(row.traceCodes || []).length">
                        <text class="zxf-lines__trace-chip" v-for="(tc, ti) in row.traceCodes" :key="ti">{{ tc }}</text>
                    </view>
                    <input
                        class="zxf-lines__input zxf-lines__trace-input"
                        :value="String((row as any).draftTrace || '')"
                        :disabled="disabled"
                        placeholder="录入 / 扫描追溯码，回车确认"
                        @confirm="commitTrace(row, $event)"
                    />
                    <view class="zxf-lines__trace-scan" @tap="traceScan(row)"><text>扫码</text></view>
                </view>
            </view>
            <view class="zxf-lines__add-row">
                <view class="zxf-lines__add zxf-lines__add--primary" @tap="addRow">
                    <text>{{ widget?.addLabel || '添加商品' }}</text>
                </view>
                <view class="zxf-lines__add" @tap="scanAdd">
                    <text>{{ widget?.scanLabel || '扫码' }}</text>
                </view>
            </view>
        </template>

        <!-- 通用默认形态：明细行（同商品可多行，不自动合并） -->
        <template v-else>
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
        </template>
    </view>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import type { FormLineItem } from '../core'
import type { ZxFieldBridge } from './field-bridge'

const props = defineProps<{
    rows: FormLineItem[]
    disabled?: boolean
    bridge?: ZxFieldBridge
    widget?: Record<string, unknown>
}>()

const emit = defineEmits<{
    (e: 'add'): void
    (e: 'remove', id: string): void
    (e: 'update', payload: { id: string; patch: Partial<FormLineItem> }): void
}>()

const isSale = computed(() => props.widget?.variant === 'sale')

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

function lineAmount(row: FormLineItem): string {
    if (props.bridge) return String(props.bridge.call('line-amount', row) ?? '')
    return String(Number(row.unitPrice ?? 0) * Number(row.inputQty ?? 0))
}

function addRow(): void {
    if (props.disabled) return
    if (props.bridge) { props.bridge.call('line-add'); return }
    emit('add')
}

function scanAdd(): void {
    if (props.disabled) return
    if (props.bridge) { props.bridge.call('scan'); return }
    emit('add')
}

function removeRow(id: string): void {
    if (props.disabled) return
    if (props.bridge) { props.bridge.call('line-remove', id); return }
    emit('remove', id)
}

function updateRow(row: FormLineItem, patch: Partial<FormLineItem>): void {
    if (props.bridge) {
        props.bridge.call('line-update', { id: row.id, patch })
        return
    }
    emit('update', { id: row.id, patch })
}

function onUnitChange(row: FormLineItem, event: any): void {
    if (props.disabled) return
    const idx = Number(event?.detail?.value ?? 0)
    const unit = (row.units || [])[idx]
    if (unit) updateRow(row, { inputUnit: unit.name })
}

function onQtyChange(row: FormLineItem, event: any): void {
    if (props.disabled) return
    const raw = event?.detail?.value ?? ''
    updateRow(row, { inputQty: raw === '' ? 0 : Number(raw) })
}

function stepQty(row: FormLineItem, delta: number): void {
    if (props.disabled) return
    const next = Math.max(0, Number(row.inputQty ?? 0) + delta)
    updateRow(row, { inputQty: next })
}

function onPriceChange(row: FormLineItem, event: any): void {
    if (props.disabled) return
    const raw = event?.detail?.value ?? ''
    const price = raw === '' ? 0 : Number(raw)
    updateRow(row, { unitPrice: price, isGift: price === 0, priceManual: true })
}

function commitTrace(row: FormLineItem, event: any): void {
    if (props.disabled) return
    const raw = String(event?.detail?.value ?? '').trim()
    if (!raw) return
    const codes = Array.isArray(row.traceCodes) ? [...row.traceCodes] : []
    if (!codes.includes(raw)) codes.push(raw)
    updateRow(row, { traceCodes: codes })
}

function traceScan(row: FormLineItem): void {
    if (props.disabled) return
    if (props.bridge) { props.bridge.call('trace-scan', row.id); return }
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

.zxf-lines__head {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12rpx;
}

.zxf-lines__title {
    font-size: $zx-font-body;
    font-weight: 600;
    color: $uni-text-color;
}

.zxf-lines__count {
    font-size: $zx-font-caption;
    color: $uni-gray-400;
}

.zxf-lines__empty {
    padding: 24rpx 0;
    text-align: center;
    font-size: $zx-font-caption;
    color: $uni-gray-400;
}

.zxf-lines__row {
    padding: 12rpx 16rpx;
    border: 1rpx solid $uni-border-color;
    border-radius: $uni-border-radius-base;
    background: $uni-bg-color;
}

.zxf-lines__sale-row {
    display: flex;
    flex-direction: column;
    gap: 8rpx;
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
    font-weight: 600;
}

.zxf-lines__spec {
    font-size: $zx-font-micro;
    color: $uni-gray-500;
}

.zxf-lines__amount {
    font-size: $zx-font-caption;
    font-weight: 700;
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

.zxf-lines__qty-label,
.zxf-lines__unit-label {
    font-size: $zx-font-caption;
    color: $uni-gray-500;
}

.zxf-lines__qty-group {
    display: flex;
    align-items: center;
    gap: 4rpx;
}

.zxf-lines__qty-btn {
    min-width: 48rpx;
    min-height: 48rpx;
    display: flex;
    align-items: center;
    justify-content: center;
    border: 1rpx solid $uni-border-color;
    border-radius: $uni-border-radius-base;
    background: $uni-bg-color;
    font-size: $zx-font-body;
    color: $uni-text-color;
}

.zxf-lines__qty-input {
    width: 96rpx;
    min-height: 48rpx;
    padding: 6rpx 12rpx;
    box-sizing: border-box;
    border: 1rpx solid $uni-border-color;
    border-radius: $uni-border-radius-base;
    font-size: $zx-font-caption;
    text-align: center;
    color: $uni-text-color;
    background: $uni-bg-color;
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

.zxf-lines__add-row {
    display: flex;
    gap: 12rpx;
}

.zxf-lines__add {
    flex: 1;
    min-height: 72rpx;
    display: flex;
    align-items: center;
    justify-content: center;
    border: 1rpx solid $uni-border-color;
    border-radius: $uni-border-radius-base;
    background: $uni-bg-color;
}

.zxf-lines__add--primary {
    border-color: $uni-color-primary;
}

.zxf-lines__add text {
    font-size: $zx-font-caption;
    color: $uni-color-primary;
}

.zxf-lines__trace {
    display: flex;
    align-items: center;
    gap: 8rpx;
    margin-top: 6rpx;
}

.zxf-lines__trace-label {
    font-size: $zx-font-caption;
    color: $uni-gray-500;
}

.zxf-lines__trace-codes {
    display: flex;
    flex-wrap: wrap;
    gap: 6rpx;
}

.zxf-lines__trace-chip {
    padding: 2rpx 10rpx;
    border-radius: $uni-border-radius-pill;
    background: $uni-bg-color-grey;
    font-size: $zx-font-micro;
    color: $uni-text-color-grey;
}

.zxf-lines__trace-input {
    flex: 1;
    min-width: 0;
}

.zxf-lines__trace-scan text {
    font-size: $zx-font-caption;
    color: $uni-color-primary;
}
</style>
