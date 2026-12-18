<template>
    <!-- 富单位链变体（product.archive 模板 widget.rich）：逐级换算 + 单位条码 + 增删 -->
    <view v-if="rich" class="zxf-units zxf-units--rich">
        <view class="rt-sub" v-if="units.length > 1">辅单位换算（逐级折算，主单位在前）</view>
        <view class="rt-empty" v-if="units.length < 2">当前只有基础单位，无需换算。添加辅单位后可逐级设置换算。</view>
        <view class="rt-row" v-for="(unit, index) in units" :key="index" v-show="index > 0">
            <text class="rt-name">{{ unit.name }}</text>
            <view class="rt-eq">
                <input class="rt-in" type="digit" :disabled="disabled" :value="abValue(index, 'a')" placeholder="1" @focus="onAbFocus(index, 'a')" @input="onAbInput(index, 'a', $event)" @blur="onAbBlur(index, 'a', $event)" />
                <text class="rt-bu">{{ units[index - 1]?.name }}</text>
                <text class="rt-eqsign">=</text>
                <input class="rt-in" type="digit" :disabled="disabled" :value="abValue(index, 'b')" placeholder="1" @focus="onAbFocus(index, 'b')" @input="onAbInput(index, 'b', $event)" @blur="onAbBlur(index, 'b', $event)" />
                <text class="rt-bu">{{ unit.name }}</text>
            </view>
            <view class="rt-bcw">
                <view class="rt-scan" v-if="!disabled" @tap="onUnitScan(index)">
                    <view class="scan-ic scan-ic--sm">
                        <view class="scan-ic-c scan-ic-c--tl"></view>
                        <view class="scan-ic-c scan-ic-c--tr"></view>
                        <view class="scan-ic-c scan-ic-c--bl"></view>
                        <view class="scan-ic-c scan-ic-c--br"></view>
                        <view class="scan-ic-line"></view>
                    </view>
                </view>
                <input class="rt-bc" :disabled="disabled" :value="unit.barcode || ''" placeholder="条码" @input="onUnitBarcode(index, $event)" />
            </view>
            <view class="rt-del" v-if="!disabled" @tap.stop="onRemove(index)">×</view>
        </view>
        <view class="rt-chain" v-if="units.length > 1">{{ chainText }}</view>
        <view class="add-unit" v-if="!disabled" @tap="onAdd">
            <text class="add-unit-icon">＋</text>
            <text>添加辅单位</text>
        </view>
    </view>

    <!-- 基础单位链（通用默认形态） -->
    <view v-else class="zxf-units">
        <view class="zxf-units__head">
            <text class="zxf-units__title">单位链（来自当前记录动态数据）</text>
            <text class="zxf-units__main" v-if="mainUnit">主单位：{{ mainUnit }}</text>
        </view>
        <view class="zxf-units__row" v-for="(unit, index) in units" :key="unit.name + '-' + index">
            <input
                class="zxf-units__name"
                :value="unit.name"
                :disabled="disabled"
                placeholder="单位名"
                @input="onName(index, $event)"
            />
            <input
                class="zxf-units__factor"
                :value="String(unit.baseFactor)"
                :disabled="disabled"
                placeholder="因子"
                @input="onFactor(index, $event)"
            />
            <view class="zxf-units__tag" @tap="setMain(unit.name)">
                <text>{{ isMain(unit) ? '主单位' : '设为主单位' }}</text>
            </view>
            <view class="zxf-units__remove" @tap="removeUnit(index)">
                <text>删除</text>
            </view>
        </view>
        <text class="zxf-units__error" v-if="factorError">{{ factorError }}</text>
        <view class="zxf-units__add" @tap="addUnit">
            <text>添加单位</text>
        </view>
    </view>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import type { FormUnitInput } from '../core'
import type { ZxFieldBridge } from './field-bridge'

const props = defineProps<{
    units: FormUnitInput[]
    mainUnit?: string
    disabled?: boolean
    rich?: boolean
    bridge?: ZxFieldBridge
}>()

const emit = defineEmits<{ (e: 'update', payload: { units: FormUnitInput[]; mainUnit?: string }): void }>()

const factorError = computed(() => {
    for (const unit of props.units) {
        const factor = Number(unit.baseFactor)
        if (!Number.isFinite(factor) || factor <= 0) return '单位因子必须为正数'
    }
    if (props.units.length > 0 && props.mainUnit) {
        const hit = props.units.find((unit) => unit.name === props.mainUnit)
        if (!hit) return '主单位必须在当前单位链内'
    }
    return ''
})

function isMain(unit: FormUnitInput): boolean {
    if (props.mainUnit) return unit.name === props.mainUnit
    return Boolean(unit.isMain)
}

function emitUnits(next: FormUnitInput[], mainUnit: string | undefined): void {
    emit('update', { units: next, mainUnit })
}

function onName(index: number, event: any): void {
    if (props.disabled) return
    const next = props.units.map((unit) => ({ ...unit }))
    const value = String(event?.detail?.value ?? '')
    const oldName = next[index]?.name
    next[index].name = value
    let mainUnit = props.mainUnit
    if (mainUnit && mainUnit === oldName) mainUnit = value
    emitUnits(next, mainUnit)
}

function onFactor(index: number, event: any): void {
    if (props.disabled) return
    const next = props.units.map((unit) => ({ ...unit }))
    next[index].baseFactor = Number(event?.detail?.value ?? 0)
    emitUnits(next, props.mainUnit)
}

function setMain(name: string): void {
    if (props.disabled) return
    const next = props.units.map((unit) => ({
        ...unit,
        isMain: unit.name === name,
        isBase: unit.isBase,
    }))
    emitUnits(next, name)
}

function addUnit(): void {
    if (props.disabled) return
    const name = `单位${props.units.length + 1}`
    const next = [...props.units, { name, baseFactor: 1, isBase: false, isMain: false }]
    emitUnits(next, props.mainUnit)
}

function removeUnit(index: number): void {
    if (props.disabled) return
    const next = props.units.filter((_, i) => i !== index)
    const mainUnit = props.mainUnit && next.some((unit) => unit.name === props.mainUnit) ? props.mainUnit : next[0]?.name
    emitUnits(next, mainUnit)
}

// ── 富单位链（业务差异经 bridge 分派，通用层不内嵌商品逻辑） ──
function call(op: string, ...args: unknown[]): unknown {
    return props.bridge ? props.bridge.call(op, ...args) : undefined
}
function abValue(index: number, side: 'a' | 'b'): string {
    return String(call('unit-ab-value', index, side) ?? (side === 'a' ? '1' : String(props.units[index]?.baseFactor || 1)))
}
function onAbFocus(index: number, side: 'a' | 'b'): void { call('unit-ab-focus', index, side) }
function onAbInput(index: number, side: 'a' | 'b', e: any): void { call('unit-ab-input', index, side, e?.detail?.value ?? '') }
function onAbBlur(index: number, side: 'a' | 'b', e: any): void { call('unit-ab-blur', index, side, e?.detail?.value ?? '') }
function onUnitBarcode(index: number, e: any): void { call('unit-barcode', index, e?.detail?.value ?? '') }
function onUnitScan(index: number): void { call('unit-scan', index) }
function onRemove(index: number): void { call('unit-remove', index) }
function onAdd(): void { call('unit-add') }
const chainText = computed(() => String(call('unit-chain-text') ?? ''))
</script>

<style scoped lang="scss">
.zxf-units {
    display: flex;
    flex-direction: column;
    gap: 12rpx;
    padding: 16rpx 0;
    border-bottom: 1rpx solid $uni-gray-50;
}

.zxf-units__head {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 16rpx;
}

.zxf-units__title {
    font-size: $zx-font-body;
    font-weight: 600;
    color: $uni-text-color;
}

.zxf-units__main {
    font-size: $zx-font-caption;
    color: $uni-color-primary;
}

.zxf-units__row {
    display: flex;
    align-items: center;
    gap: 8rpx;
}

.zxf-units__name,
.zxf-units__factor {
    flex: 1;
    min-width: 0;
    min-height: 60rpx;
    padding: 8rpx 16rpx;
    box-sizing: border-box;
    border: 1rpx solid $uni-border-color;
    border-radius: $uni-border-radius-base;
    font-size: $zx-font-caption;
    color: $uni-text-color;
    background: $uni-bg-color;
}

.zxf-units__factor {
    max-width: 140rpx;
}

.zxf-units__tag {
    padding: 8rpx 16rpx;
    border-radius: $uni-border-radius-pill;
    border: 1rpx solid $uni-color-primary;
    font-size: $zx-font-caption;
    color: $uni-color-primary;
}

.zxf-units__remove text {
    font-size: $zx-font-caption;
    color: $zx-color-error;
}

.zxf-units__error {
    font-size: $zx-font-caption;
    color: $zx-color-error;
}

.zxf-units__add text {
    font-size: $zx-font-caption;
    color: $uni-color-primary;
}
</style>
