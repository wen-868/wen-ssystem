<template>
    <view class="zxf-section" v-if="section.fields.length > 0">
        <view class="zxf-section__head" v-if="section.title || section.description">
            <text class="zxf-section__title" v-if="section.title">{{ section.title }}</text>
            <text class="zxf-section__desc" v-if="section.description">{{ section.description }}</text>
        </view>
        <view class="zxf-section__body">
            <template v-for="field in section.fields" :key="field.key">
                <ZxFormUnitChain
                    v-if="field.type === 'unitChain'"
                    :units="units || []"
                    :main-unit="mainUnit"
                    :disabled="disabled"
                    @update="onUnitsUpdate"
                />
                <ZxFormLineItems
                    v-else-if="field.type === 'lineItems'"
                    :rows="rowsByField?.[field.key] || []"
                    :disabled="disabled"
                    @add="emit('row-add', field.key)"
                    @remove="emit('row-remove', field.key, $event)"
                    @update="emit('row-update', field.key, $event)"
                />
                <ZxFormField
                    v-else
                    :field="field"
                    @change="emit('field-change', field.key, $event)"
                />
            </template>
        </view>
    </view>
</template>

<script setup lang="ts">
import type { FormLineItem, FormUnitInput } from '../core'
import type { FormViewSection } from './view'
import ZxFormField from './ZxFormField.vue'
import ZxFormUnitChain from './ZxFormUnitChain.vue'
import ZxFormLineItems from './ZxFormLineItems.vue'

defineProps<{
    section: FormViewSection
    units?: FormUnitInput[]
    mainUnit?: string
    rowsByField?: Record<string, FormLineItem[]>
    disabled?: boolean
}>()

const emit = defineEmits<{
    (e: 'field-change', key: string, value: unknown): void
    (e: 'units-update', payload: { units: FormUnitInput[]; mainUnit?: string }): void
    (e: 'row-add', fieldKey: string): void
    (e: 'row-remove', fieldKey: string, rowId: string): void
    (e: 'row-update', fieldKey: string, payload: { id: string; patch: Partial<FormLineItem> }): void
}>()

function onUnitsUpdate(payload: { units: FormUnitInput[]; mainUnit?: string }): void {
    emit('units-update', payload)
}
</script>

<style scoped lang="scss">
.zxf-section {
    display: flex;
    flex-direction: column;
    gap: 8rpx;
    padding: 20rpx 24rpx;
    border: 1rpx solid $uni-border-color;
    border-radius: $uni-border-radius-base;
    background: $uni-bg-color;
}

.zxf-section__head {
    display: flex;
    flex-direction: column;
    gap: 4rpx;
    margin-bottom: 8rpx;
}

.zxf-section__title {
    font-size: $zx-font-subtitle;
    font-weight: 700;
    color: $uni-text-color;
}

.zxf-section__desc {
    font-size: $zx-font-caption;
    color: $uni-text-color-grey;
}

.zxf-section__body {
    display: flex;
    flex-direction: column;
}
</style>
