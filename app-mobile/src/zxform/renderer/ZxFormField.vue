<template>
    <view class="zxf-field" v-if="field.visible && !isRich">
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

    <!-- 业务字段变体：全部由 product.archive 模板字段 type/widget 驱动，样式来自通用 .zxf-fields 层 -->
    <view v-else-if="field.visible && isRich" class="zxf-field zxf-field--rich" :data-zx-field="field.key" :data-zx-type="field.type">
        <!-- image：主图选择 -->
        <template v-if="field.type === 'image'">
            <view class="pd-thumb" :style="imageUrl ? '' : { background: thumbTint, color: thumbColor }" @tap="onImageThumb" :data-zx-field="field.key">
                <image v-if="imageUrl" class="pd-thumb-img" :src="imageUrl" mode="aspectFill" />
                <text v-else class="ph">{{ (nameValue || String(widget.initial || '商')).charAt(0) }}</text>
                <view class="pd-add">+</view>
            </view>
            <view class="pd-image-actions" v-if="editable && imagePanelOpen">
                <view class="pd-image-action" @tap="imageAction('camera')">拍照</view>
                <view class="pd-image-action" @tap="imageAction('album')">从相册选择</view>
                <view class="pd-image-action" @tap="imageAction('link')">输入图片链接</view>
                <view class="pd-image-action pd-image-action--danger" v-if="imageUrl" @tap="imageAction('clear')">删除主图</view>
            </view>
            <view class="pd-image-link" v-if="editable && imageLinkOpen">
                <input class="f-input pd-image-link-input" v-model="imageLinkInput" placeholder="请输入图片链接" placeholder-class="f-ph" confirm-type="done" @confirm="applyImageLink" />
                <view class="pd-image-link-btn" @tap="applyImageLink">确定</view>
                <view class="pd-image-link-btn pd-image-link-btn--ghost" @tap="imageLinkOpen = false">取消</view>
            </view>
        </template>

        <!-- selectCustom：带基础库候选 + 自定义输入的下拉 -->
        <template v-else-if="field.type === 'selectCustom'">
            <view class="f-row static" :class="{ 'f-row--active': dropOpen }" @tap="toggleDrop" :data-zx-field="field.key">
                <text class="f-label">{{ field.label }}</text>
                <text class="f-value" :class="{ 'f-value--ph': !field.value }">{{ field.value || field.placeholder || '请选择' }}</text>
                <view class="f-arrow" :class="{ 'f-arrow--up': dropOpen }"></view>
            </view>
            <view v-if="editable && dropOpen" class="f-drop">
                <view class="f-drop-list">
                    <view class="f-drop-item" :class="{ 'f-drop-item--sel': String(field.value) === String(opt.value) }" v-for="opt in optionList" :key="String(opt.value)" @tap="pickCustom(opt.value)">
                        <text>{{ opt.label }}</text>
                    </view>
                    <view v-if="!optionList.length" class="f-drop-empty">暂无库数据，可直接输入自定义{{ field.label }}</view>
                </view>
                <view class="f-drop-custom">
                    <input class="f-input" v-model="customInput" :placeholder="'自定义' + field.label" placeholder-class="f-ph" confirm-type="done" @confirm="pickCustom(customInput)" />
                    <view class="f-drop-custom-btn" @tap="pickCustom(customInput)">确定</view>
                </view>
            </view>
        </template>

        <!-- scanInput：条码输入 + 扫码入口 -->
        <template v-else-if="field.type === 'scanInput'">
            <view class="f-row static">
                <text class="f-label">{{ field.label }}</text>
                <input class="f-input f-input--mono" :value="String(field.value || '')" :disabled="!editable" :placeholder="field.placeholder || '录入或扫描条码'" placeholder-class="f-ph" @input="onInput" :data-zx-field="field.key" />
                <view class="f-scan" @tap="onScanTap">
                    <view class="scan-ic">
                        <view class="scan-ic-c scan-ic-c--tl"></view>
                        <view class="scan-ic-c scan-ic-c--tr"></view>
                        <view class="scan-ic-c scan-ic-c--bl"></view>
                        <view class="scan-ic-c scan-ic-c--br"></view>
                        <view class="scan-ic-line"></view>
                    </view>
                </view>
            </view>
        </template>

        <!-- chips：多选/单选标签片 -->
        <template v-else-if="field.type === 'chips'">
            <view class="chips-row" :class="{ 'chips-row--last': true }">
                <text class="chips-label" v-if="widget.labelText">{{ widget.labelText }}</text>
                <view
                    class="chip"
                    v-for="opt in optionList"
                    :key="String(opt.value)"
                    :class="{ 'chip--on': isChipOn(opt.value) }"
                    @tap="toggleChip(opt.value)"
                >{{ opt.label }}</view>
            </view>
        </template>

        <!-- tags：标签增删 -->
        <template v-else-if="field.type === 'tags'">
            <view class="f-row static">
                <text class="f-label">{{ field.label }}</text>
            </view>
            <view class="tag-box">
                <view class="tag-list" v-if="tagList.length">
                    <view class="tag-item" v-for="(t, i) in tagList" :key="i" @tap="removeTag(i)">{{ t }}<text class="rm">×</text></view>
                </view>
                <input class="tag-input" v-model="tagInput" placeholder="输入标签，回车添加" placeholder-class="f-ph" confirm-type="done" @confirm="addTag" :disabled="!editable" />
            </view>
        </template>

        <!-- priceMatrix：五档价 × 单位换算矩阵 -->
        <template v-else-if="field.type === 'priceMatrix'">
            <view class="pt-wrap">
                <view class="ptable">
                    <view class="pt-tr pt-head">
                        <view class="pt-th pt-rh"></view>
                        <view class="pt-th" v-for="(u, i) in priceUnits" :key="i">
                            <text class="pt-utag" :class="{ 'pt-utag--base': u.isBase }">{{ u.isBase ? '基础单位' : '辅单位' }}</text>
                            <text class="pt-ubadge">{{ u.unitName }}</text>
                        </view>
                    </view>
                    <view class="pt-tr" v-for="row in priceRows" :key="row.key">
                        <view class="pt-th">{{ row.label }}</view>
                        <view class="pt-td">
                            <input
                                v-if="editable"
                                class="pt-input"
                                :value="priceValue(row.key)"
                                type="digit"
                                placeholder="0.00"
                                placeholder-class="f-ph"
                                @focus="priceFocus(row.key)"
                                @input="priceInput(row.key, $event)"
                            />
                            <text v-else>{{ priceValue(row.key) || '—' }}</text>
                        </view>
                        <view class="pt-td" v-for="(u, si) in subUnits" :key="'u' + si">
                            <input
                                v-if="editable"
                                class="pt-input"
                                :value="unitCellValue(si, row.key)"
                                type="digit"
                                @focus="unitCellFocus(si, row.key)"
                                @input="unitCellInput(si, row.key, $event)"
                            />
                            <text v-else>{{ unitCellValue(si, row.key) || '—' }}</text>
                        </view>
                    </view>
                </view>
            </view>
            <view class="pt-note">主辅单位价格双向自动换算填充：修改任一单位价格，其余单位价格按换算率联动重算</view>
        </template>

        <!-- derived：派生只读展示 -->
        <template v-else-if="field.type === 'derived'">
            <view class="f-row static" v-if="widget.badge">
                <text class="f-label">{{ field.label }}</text>
                <text class="f-value f-value--mono">{{ derivedText }}</text>
            </view>
            <view class="f-derived" v-else>
                <text class="fd-label">{{ field.label }}</text>
                <text class="fd-value" :class="{ 'fd-value--muted': !derivedText || derivedText === '¥—' }">{{ derivedText }}</text>
            </view>
        </template>

        <!-- switch：开关字段（通用） -->
        <template v-else-if="field.type === 'switch'">
            <view class="f-row static">
                <text class="f-label">{{ field.label }}</text>
                <text class="f-hint" v-if="field.hint">{{ field.hint }}</text>
                <view class="sw" :class="{ on: Boolean(field.value) }" @tap="toggleSwitch"><view class="sw-knob"></view></view>
            </view>
        </template>

        <template v-else>
            <view class="f-row static">
                <text class="f-label">{{ field.label }}</text>
                <text class="f-value">{{ displayText }}</text>
            </view>
        </template>
    </view>
</template>

<script setup lang="ts">
import { computed, reactive, ref, watch } from 'vue'
import type { FormViewField } from './view'
import type { ZxFieldBridge, ZxFieldBridgeOption } from './field-bridge'

const props = defineProps<{ field: FormViewField; bridge?: ZxFieldBridge }>()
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

// ── 业务变体状态（由模板字段 type 驱动） ──
const RICH_TYPES = ['image', 'selectCustom', 'scanInput', 'chips', 'tags', 'priceMatrix', 'derived']
const isRich = computed(() => RICH_TYPES.includes(props.field.type))
const widget = computed<Record<string, any>>(() => props.field.widget || {})
const editable = computed(() => Boolean(props.bridge?.editable))
const fieldKey = computed(() => props.field.key)

/** 读取字段当前值（始终经 bridge/模型，保持模板字段为唯一记录结构） */
function currentValue(): unknown {
    return props.bridge ? props.bridge.value(fieldKey.value) : props.field.value
}
function setValue(v: unknown): void {
    if (props.bridge) props.bridge.set(fieldKey.value, v)
    else emit('change', v)
}
function call(op: string, ...args: unknown[]): unknown {
    return props.bridge ? props.bridge.call(op, ...args) : undefined
}

// 候选库
const optionList = computed<ZxFieldBridgeOption[]>(() => {
    const w = widget.value.options
    if (Array.isArray(w)) return w.map((o: any) => ({ label: String(o.label), value: o.value }))
    if (props.bridge) return props.bridge.options(fieldKey.value)
    return [{ label: '—', value: '' }]
})
const customInput = ref('')
const dropOpen = ref(false)
function toggleDrop(): void {
    if (!editable.value) { call('need-edit'); return }
    if (widget.value.picker) { call(String(widget.value.pickerAction || 'category-picker')); return }
    dropOpen.value = !dropOpen.value
}
function pickCustom(v: unknown): void {
    const s = String(v ?? '').trim()
    if (!s) return
    setValue(s)
    customInput.value = ''
    dropOpen.value = false
    call('field-changed', fieldKey.value)
}

// 图片
const imageUrl = computed(() => String(currentValue() ?? ''))
const imagePanelOpen = ref(false)
const imageLinkOpen = ref(false)
const imageLinkInput = ref('')
const nameValue = computed(() => String(props.bridge?.value('spuName') ?? ''))
const thumbStyle = computed<{ background?: string; color?: string }>(() => {
    return (call('thumb-style', nameValue.value || '商') as { background?: string; color?: string }) || {}
})
const thumbTint = computed(() => thumbStyle.value.background || 'transparent')
const thumbColor = computed(() => thumbStyle.value.color || '')
function onImageThumb(): void {
    if (!editable.value) { call('need-edit'); return }
    imagePanelOpen.value = !imagePanelOpen.value
}
function imageAction(source: string): void {
    if (!editable.value) { call('need-edit'); return }
    if (source === 'link') {
        imageLinkInput.value = imageUrl.value || ''
        imageLinkOpen.value = true
        return
    }
    call('image-action', source)
}
function applyImageLink(): void {
    const url = imageLinkInput.value.trim()
    if (!url) { call('toast', '请输入图片链接'); return }
    call('image-action', 'link', url)
    imageLinkOpen.value = false
    imagePanelOpen.value = false
}
watch(() => props.field.key, () => { dropOpen.value = false; imagePanelOpen.value = false; imageLinkOpen.value = false })

// 扫码
function onScanTap(): void {
    if (!editable.value) { call('need-edit'); return }
    call('scan', String(widget.value.scanType || 'base'))
}

// chips
const isMarkChips = computed(() => widget.value.marks === true)
function isChipOn(v: unknown): boolean {
    if (isMarkChips.value) return Boolean(props.bridge?.value(String(v)))
    const cur = currentValue()
    if (Array.isArray(cur)) return cur.map(String).includes(String(v))
    return String(cur) === String(v)
}
function toggleChip(v: unknown): void {
    if (!editable.value) { call('need-edit'); return }
    if (isMarkChips.value) {
        const key = String(v)
        if (props.bridge) props.bridge.set(key, !props.bridge.value(key))
        else emit('change', !currentValue())
        call('field-changed', key)
        return
    }
    const cur = currentValue()
    if (Array.isArray(cur)) {
        const list = cur.map(String)
        const idx = list.indexOf(String(v))
        if (idx >= 0) list.splice(idx, 1)
        else list.push(String(v))
        setValue(list)
    } else {
        setValue(v)
    }
    call('field-changed', fieldKey.value)
}

// tags
const tagList = computed<string[]>(() => {
    const v = currentValue()
    return Array.isArray(v) ? v.map(String) : []
})
const tagInput = ref('')
function addTag(): void {
    if (!editable.value) { call('need-edit'); return }
    const v = tagInput.value.trim()
    if (!v) return
    const next = [...tagList.value]
    if (!next.includes(v)) next.push(v)
    setValue(next)
    tagInput.value = ''
    call('field-changed', fieldKey.value)
}
function removeTag(i: number): void {
    if (!editable.value) { call('need-edit'); return }
    const next = [...tagList.value]
    next.splice(i, 1)
    setValue(next)
    call('field-changed', fieldKey.value)
}

// priceMatrix
const priceRows = computed<Array<{ key: string; label: string }>>(() => call('price-rows') as any || [])
const priceUnits = computed<any[]>(() => call('price-units') as any[] || [])
const subUnits = computed<any[]>(() => call('sub-units') as any[] || [])
function priceValue(key: string): string { return String(call('price-value', key) ?? '') }
function priceFocus(key: string): void { call('price-focus', key) }
function priceInput(key: string, e: any): void { call('price-input', key, e?.detail?.value ?? '') }
function unitCellValue(si: number, key: string): string { return String(call('unit-price-value', si, key) ?? '') }
function unitCellFocus(si: number, key: string): void { call('unit-price-focus', si, key) }
function unitCellInput(si: number, key: string, e: any): void { call('unit-price-input', si, key, e?.detail?.value ?? '') }

// derived
const derivedText = computed(() => String(call('derived', String(widget.value.display || fieldKey.value)) ?? ''))

// switch
function toggleSwitch(): void {
    if (!editable.value) { call('need-edit'); return }
    if (fieldKey.value === 'onSale') {
        call('toggle-on-sale')
        return
    }
    setValue(!currentValue())
    call('field-changed', fieldKey.value)
}

// 简单控件
function emitOrSet(value: unknown): void {
    if (props.bridge) props.bridge.set(props.field.key, value)
    else emit('change', value)
}
function onInput(event: any): void {
    if (isDisabled.value) return
    const raw = event?.detail?.value ?? ''
    if (props.field.type === 'number' || props.field.type === 'amount') {
        emitOrSet(raw === '' ? '' : Number(raw))
    } else {
        emitOrSet(raw)
    }
}
function onSelect(event: any): void {
    if (isDisabled.value) return
    const idx = Number(event?.detail?.value ?? 0)
    const option = props.field.options[idx]
    if (option) emitOrSet(option.value)
}
function onSwitch(event: any): void {
    if (isDisabled.value) return
    emitOrSet(Boolean(event?.detail?.value))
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

.zxf-field--rich {
    padding: 0;
    border-bottom: 0;
}
</style>
