<template>
    <view class="zxf-units">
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

const props = defineProps<{
    units: FormUnitInput[]
    mainUnit?: string
    disabled?: boolean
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
