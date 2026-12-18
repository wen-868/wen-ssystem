<template>
    <view class="zxf-field" v-if="field.visible">
        <view class="zxf-field__head">
            <text class="zxf-field__label">{{ field.label }}</text>
            <text class="zxf-field__required" v-if="field.required && !field.readonly">*</text>
        </view>
        <view class="zxf-field__control">
            <input
                v-if="isTextInput"
                class="zxf-field__input"
                :value="textValue"
                :disabled="isDisabled"
                :placeholder="field.placeholder"
                @input="onInput"
            />
            <textarea
                v-else-if="field.type === 'textarea'"
                class="zxf-field__textarea"
                :value="textValue"
                :disabled="isDisabled"
                :placeholder="field.placeholder"
                @input="onInput"
            />
            <picker
                v-else-if="field.type === 'select'"
                class="zxf-field__picker"
                :range="optionLabels"
                :value="selectedIndex"
                :disabled="isDisabled"
                @change="onSelect"
            >
                <view class="zxf-field__picker-value">
                    <text>{{ selectedLabel || field.placeholder || '请选择' }}</text>
                </view>
            </picker>
            <switch
                v-else-if="field.type === 'switch'"
                :checked="Boolean(field.value)"
                :disabled="isDisabled"
                @change="onSwitch"
            />
            <text v-else class="zxf-field__readonly">{{ displayText }}</text>
        </view>
        <text class="zxf-field__hint" v-if="field.hint">{{ field.hint }}</text>
        <text class="zxf-field__error" v-for="msg in field.errors" :key="msg">{{ msg }}</text>
    </view>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import type { FormViewField } from './view'

const props = defineProps<{ field: FormViewField }>()
const emit = defineEmits<{ (e: 'change', value: unknown): void }>()

const isDisabled = computed(() => props.field.disabled || props.field.readonly)
const isTextInput = computed(() => ['text', 'number', 'amount', 'date'].includes(props.field.type))
const textValue = computed(() =>
    props.field.value === null || props.field.value === undefined ? '' : String(props.field.value),
)
const optionLabels = computed(() => props.field.options.map((opt) => opt.label))
const selectedIndex = computed(() => {
    const idx = props.field.options.findIndex((opt) => String(opt.value) === String(props.field.value))
    return idx < 0 ? 0 : idx
})
const selectedLabel = computed(() => props.field.options[selectedIndex.value]?.label || '')
const displayText = computed(() =>
    props.field.value === null || props.field.value === undefined || props.field.value === ''
        ? '-'
        : String(props.field.value),
)

function onInput(event: any): void {
    if (isDisabled.value) return
    const raw = event?.detail?.value ?? ''
    if (props.field.type === 'number' || props.field.type === 'amount') {
        emit('change', raw === '' ? '' : Number(raw))
    } else {
        emit('change', raw)
    }
}

function onSelect(event: any): void {
    if (isDisabled.value) return
    const idx = Number(event?.detail?.value ?? 0)
    const option = props.field.options[idx]
    if (option) emit('change', option.value)
}

function onSwitch(event: any): void {
    if (isDisabled.value) return
    emit('change', Boolean(event?.detail?.value))
}
</script>

<style scoped lang="scss">
.zxf-field {
    display: flex;
    flex-direction: column;
    gap: 8rpx;
    padding: 16rpx 0;
    border-bottom: 1rpx solid $uni-gray-50;
}

.zxf-field__head {
    display: flex;
    align-items: center;
    gap: 8rpx;
}

.zxf-field__label {
    font-size: $zx-font-body;
    color: $uni-gray-700;
}

.zxf-field__required {
    font-size: $zx-font-caption;
    color: $zx-color-error;
}

.zxf-field__control {
    display: flex;
    align-items: center;
}

.zxf-field__input,
.zxf-field__textarea,
.zxf-field__picker-value {
    width: 100%;
    min-height: 68rpx;
    padding: 12rpx 20rpx;
    box-sizing: border-box;
    border: 1rpx solid $uni-border-color;
    border-radius: $uni-border-radius-base;
    background: $uni-bg-color;
    font-size: $zx-font-body;
    color: $uni-text-color;
}

.zxf-field__textarea {
    min-height: 120rpx;
}

.zxf-field__readonly {
    font-size: $zx-font-body;
    color: $uni-text-color-grey;
}

.zxf-field__hint {
    font-size: $zx-font-caption;
    color: $uni-gray-400;
}

.zxf-field__error {
    font-size: $zx-font-caption;
    color: $zx-color-error;
}
</style>
