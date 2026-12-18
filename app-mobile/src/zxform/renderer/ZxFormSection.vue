<template>
    <view class="zxf-section" v-if="section.fields.length > 0">
        <!-- 分组布局变体（product.archive 等表单使用通用 .zxf-fields 样式层） -->
        <template v-if="isGrouped">
            <view class="pd-group" :data-zx-section="section.key">
                <view class="pd-gtitle" v-if="section.title">
                    <text class="gt-bar"></text>
                    <text>{{ section.title }}</text>
                    <text class="pd-badge" :class="sectionBadgeCls" v-if="section.widget?.badge">{{ sectionBadgeTxt }}</text>
                </view>
                <template v-if="isBasicLayout">
                    <view class="pd-basic">
                        <ZxFormField v-if="imageField" :field="imageField" :bridge="bridge" @change="emit('field-change', imageField.key, $event)" />
                        <view class="pd-basic-fields">
                            <template v-for="field in stackFields" :key="field.key">
                                <ZxFormField :field="field" :bridge="bridge" @change="emit('field-change', field.key, $event)" />
                            </template>
                        </view>
                    </view>
                    <template v-for="field in restFields" :key="field.key">
                        <ZxFormUnitChain
                            v-if="field.type === 'unitChain'"
                            :units="units || []"
                            :main-unit="mainUnit"
                            :disabled="disabled"
                            :rich="Boolean(field.widget?.rich)"
                            :bridge="bridge"
                            @update="onUnitsUpdate"
                        />
                        <ZxFormLineItems
                            v-else-if="field.type === 'lineItems'"
                            :rows="rowsByField?.[field.key] || []"
                                :bridge="bridge"
                                :widget="field.widget"
                            :disabled="disabled"
                            @add="emit('row-add', field.key)"
                            @remove="emit('row-remove', field.key, $event)"
                            @update="emit('row-update', field.key, $event)"
                        />
                        <ZxFormField v-else :field="field" :bridge="bridge" @change="onFieldChange(field.key, $event)" />
                    </template>
                </template>
                <template v-else>
                    <template v-for="field in section.fields" :key="field.key">
                        <ZxFormUnitChain
                            v-if="field.type === 'unitChain'"
                            :units="units || []"
                            :main-unit="mainUnit"
                            :disabled="disabled"
                            :rich="Boolean(field.widget?.rich)"
                            :bridge="bridge"
                            @update="onUnitsUpdate"
                        />
                        <ZxFormLineItems
                            v-else-if="field.type === 'lineItems'"
                            :rows="rowsByField?.[field.key] || []"
                                :bridge="bridge"
                                :widget="field.widget"
                            :disabled="disabled"
                            @add="emit('row-add', field.key)"
                            @remove="emit('row-remove', field.key, $event)"
                            @update="emit('row-update', field.key, $event)"
                        />
                        <ZxFormField v-else :field="field" :bridge="bridge" @change="onFieldChange(field.key, $event)" />
                    </template>
                </template>
            </view>
        </template>
        <template v-else>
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
                        :rich="Boolean(field.widget?.rich)"
                        :bridge="bridge"
                        @update="onUnitsUpdate"
                    />
                    <ZxFormLineItems
                        v-else-if="field.type === 'lineItems'"
                        :rows="rowsByField?.[field.key] || []"
                                :bridge="bridge"
                                :widget="field.widget"
                        :disabled="disabled"
                        @add="emit('row-add', field.key)"
                        @remove="emit('row-remove', field.key, $event)"
                        @update="emit('row-update', field.key, $event)"
                    />
                    <ZxFormField v-else :field="field" :bridge="bridge" @change="onFieldChange(field.key, $event)" />
                </template>
            </view>
        </template>
    </view>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import type { FormLineItem, FormUnitInput } from '../core'
import type { FormViewSection } from './view'
import type { ZxFieldBridge } from './field-bridge'
import ZxFormField from './ZxFormField.vue'
import ZxFormUnitChain from './ZxFormUnitChain.vue'
import ZxFormLineItems from './ZxFormLineItems.vue'

const props = defineProps<{
    section: FormViewSection
    units?: FormUnitInput[]
    mainUnit?: string
    rowsByField?: Record<string, FormLineItem[]>
    disabled?: boolean
    bridge?: ZxFieldBridge
}>()

const emit = defineEmits<{
    (e: 'field-change', key: string, value: unknown): void
    (e: 'units-update', payload: { units: FormUnitInput[]; mainUnit?: string }): void
    (e: 'row-add', fieldKey: string): void
    (e: 'row-remove', fieldKey: string, rowId: string): void
    (e: 'row-update', fieldKey: string, payload: { id: string; patch: Partial<FormLineItem> }): void
}>()

const isGrouped = computed(() => Boolean(props.section.widget?.grouped) || props.section.widget?.layout === 'basic')
const isBasicLayout = computed(() => props.section.widget?.layout === 'basic')
const sectionBadgeCls = computed(() => String(props.bridge?.call('derived-badge', String(props.section.widget?.badge || ''), 'class') ?? ''))
const sectionBadgeTxt = computed(() => String(props.bridge?.call('derived-badge', String(props.section.widget?.badge || ''), 'text') ?? ''))
const stackKeyList = computed<string[]>(() => (props.section.widget?.stackKeys as string[]) || [])
const imageField = computed(() => props.section.fields.find((f) => f.type === 'image'))
const stackFields = computed(() => props.section.fields.filter((f) => stackKeyList.value.includes(f.key)))
const restFields = computed(() => {
    const handled = new Set<string>()
    if (imageField.value) handled.add(imageField.value.key)
    for (const f of stackFields.value) handled.add(f.key)
    return props.section.fields.filter((f) => !handled.has(f.key))
})

function onFieldChange(key: string, value: unknown): void {
    emit('field-change', key, value)
}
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

<style lang="scss">
@import './zxform-archive-fields.scss';
</style>
