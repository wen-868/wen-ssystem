<template>
    <view class="zxf-host">
        <view class="zxf-host__header">
            <text class="zxf-host__title">{{ view.title || view.formKey }}</text>
            <text class="zxf-host__version">v{{ view.templateVersion }}</text>
        </view>
        <ZxFormStateBanner
            :state="view.state"
            :offline="offline"
            :pending-count="pendingCount"
            :loading="loading"
            :message="message"
            @retry="emit('retry')"
        />
        <scroll-view class="zxf-host__body" scroll-y>
            <view class="zxf-host__sections">
                <ZxFormSection
                    v-for="section in view.sections"
                    :key="section.key"
                    :section="section"
                    :units="view.units"
                    :main-unit="view.mainUnit"
                    :rows-by-field="view.rowsByField"
                    :disabled="disabled"
                    @field-change="onFieldChange"
                    @units-update="onUnitsUpdate"
                    @row-add="onRowAdd"
                    @row-remove="onRowRemove"
                    @row-update="onRowUpdate"
                />
                <ZxFormSummary :summary="view.summary" :units="view.units" :main-unit="view.mainUnit" />
            </view>
        </scroll-view>
        <view class="zxf-host__footer">
            <view class="zxf-host__btn zxf-host__btn--ghost" @tap="onValidate">
                <text>校验</text>
            </view>
            <view class="zxf-host__btn zxf-host__btn--primary" @tap="onSubmit">
                <text>提交</text>
            </view>
        </view>
    </view>
</template>

<script setup lang="ts">
import { ref, watch } from 'vue'
import type { FormLineItem, FormModel, FormUnitInput } from '../core'
import { buildFormView, type FormView } from './view'
import ZxFormSection from './ZxFormSection.vue'
import ZxFormSummary from './ZxFormSummary.vue'
import ZxFormStateBanner from './ZxFormStateBanner.vue'

const props = defineProps<{
    model: FormModel
    title?: string
    offline?: boolean
    pendingCount?: number
    loading?: boolean
    message?: string
    disabled?: boolean
}>()

const emit = defineEmits<{
    (e: 'submit'): void
    (e: 'validate', result: { valid: boolean }): void
    (e: 'retry'): void
}>()

const view = ref<FormView>(buildFormView(props.model, { title: props.title }))

function refresh(): void {
    view.value = buildFormView(props.model, { title: props.title })
}

watch(
    () => props.model,
    () => refresh(),
)

function onFieldChange(key: string, value: unknown): void {
    props.model.setValue(key, value)
    refresh()
}

function onUnitsUpdate(payload: { units: FormUnitInput[]; mainUnit?: string }): void {
    props.model.setValue('units', payload.units)
    if (payload.mainUnit !== undefined) props.model.setValue('mainUnit', payload.mainUnit)
    refresh()
}

function onRowAdd(fieldKey: string): void {
    props.model.addRow(fieldKey, { inputUnit: props.model.units[0]?.name || '' })
    refresh()
}

function onRowRemove(fieldKey: string, rowId: string): void {
    props.model.removeRow(fieldKey, rowId)
    refresh()
}

function onRowUpdate(fieldKey: string, payload: { id: string; patch: Partial<FormLineItem> }): void {
    props.model.updateRow(fieldKey, payload.id, payload.patch)
    refresh()
}

function onValidate(): void {
    const result = props.model.validate()
    refresh()
    emit('validate', { valid: result.valid })
}

function onSubmit(): void {
    if (props.disabled) return
    const result = props.model.validate()
    refresh()
    if (result.valid) emit('submit')
}
</script>

<style scoped lang="scss">
.zxf-host {
    display: flex;
    flex-direction: column;
    gap: 16rpx;
    padding: 24rpx;
    background: $uni-bg-color-page;
}

.zxf-host__header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 16rpx;
}

.zxf-host__title {
    font-size: $zx-font-title;
    font-weight: 700;
    color: $uni-text-color;
}

.zxf-host__version {
    font-size: $zx-font-caption;
    color: $uni-gray-400;
}

.zxf-host__body {
    max-height: 70vh;
}

.zxf-host__sections {
    display: flex;
    flex-direction: column;
    gap: 16rpx;
}

.zxf-host__footer {
    display: flex;
    gap: 16rpx;
}

.zxf-host__btn {
    flex: 1;
    min-height: 76rpx;
    display: flex;
    align-items: center;
    justify-content: center;
    border-radius: $uni-border-radius-base;
    font-size: $zx-font-body;
}

.zxf-host__btn--ghost {
    border: 1rpx solid $uni-border-color;
    background: $uni-bg-color;
}

.zxf-host__btn--primary {
    background: $uni-color-primary;
}

.zxf-host__btn--primary text {
    color: $uni-text-color-inverse;
}
</style>
