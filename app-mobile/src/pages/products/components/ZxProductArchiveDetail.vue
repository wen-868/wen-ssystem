<template>
    <view
        class="zx-product-archive-detail zxf-fields"
        data-zxform-component="ZxProductArchiveDetail"
        :data-zxform-template="templateTag"
    >
        <scroll-view class="content-area" scroll-y>
            <view class="content-inner" :class="{ locked: !editable }">
                <!-- 主渲染路径：product.archive 模板字段 → 通用 ZxFormSection / ZxFormField / ZxFormUnitChain -->
                <ZxFormSection
                    v-for="section in view.sections"
                    :key="section.key"
                    :section="section"
                    :units="view.units"
                    :main-unit="view.mainUnit"
                    :rows-by-field="view.rowsByField"
                    :bridge="bridge"
                    @field-change="onFieldChange"
                    @units-update="onUnitsUpdate"
                />
            </view>
        </scroll-view>

        <!-- 添加辅单位弹层（页面级平台弹层；字段样式来自通用 .zxf-fields） -->
        <view class="qa-mask" v-if="unitPicker" @tap="unitPicker = false">
            <view class="qa-popup" @tap.stop>
                <view class="qa-header">
                    <text class="qa-title">添加辅单位</text>
                    <text class="qa-close" @tap="unitPicker = false">×</text>
                </view>
                <view class="qa-body">
                    <view class="qa-tip">从单位库中选择，或直接输入自定义单位。新辅单位接在当前最后一个单位之后，价格按换算率自动填充。</view>
                    <view class="ul-search">
                        <input class="ul-input" v-model="unitKw" placeholder="搜索单位库" confirm-type="search" />
                    </view>
                    <view class="md-chips">
                        <view
                            class="ul-chip"
                            v-for="u in unitLibFiltered"
                            :key="u"
                            @tap="addUnitByName(u)"
                        >{{ u }}</view>
                        <view v-if="!unitLibFiltered.length" class="ul-empty">单位库中没有「{{ unitKw }}」<br>可在下方自定义输入后添加</view>
                    </view>
                    <view class="md-sep"></view>
                    <view class="md-subt">自定义单位</view>
                    <view class="md-row">
                        <input class="ul-input ul-input--row" v-model="unitCustomName" placeholder="如「听」「提」「扎」" confirm-type="done" @confirm="addUnitCustom" />
                        <view class="md-add-btn" @tap="addUnitCustom">添加</view>
                    </view>
                </view>
                <view class="qa-actions">
                    <view class="qa-btn qa-btn--ghost" @tap="unitPicker = false">取消</view>
                </view>
            </view>
        </view>

        <!-- 扫码面板（平台相关，保留在页面） -->
        <view class="qa-mask" v-if="scanner.open" @tap="closeScanner">
            <view class="qa-popup" @tap.stop>
                <view class="qa-header">
                    <text class="qa-title">扫描条码</text>
                    <text class="qa-close" @tap="closeScanner">×</text>
                </view>
                <view class="sc-cam">
                    <video id="scVideo" class="sc-video" autoplay playsinline muted :controls="false"></video>
                    <view class="sc-frame">
                        <view class="sc-c sc-c--tl"></view>
                        <view class="sc-c sc-c--tr"></view>
                        <view class="sc-c sc-c--bl"></view>
                        <view class="sc-c sc-c--br"></view>
                        <view class="sc-line"></view>
                    </view>
                </view>
                <view class="sc-tip">将条码对准取景框，识别成功后自动填入<br>正在录入：<text class="sc-tip-b">{{ scannerLabel }}</text></view>
                <view class="qa-actions">
                    <view class="qa-btn qa-btn--ghost" @tap="closeScanner">取消</view>
                </view>
            </view>
        </view>

        <!-- 分类选择弹窗 -->
        <view class="qa-mask" v-if="catModal" @tap="catModal = false">
            <view class="qa-popup" @tap.stop>
                <view class="qa-header">
                    <text class="qa-title">选择分类</text>
                    <text class="qa-close" @tap="catModal = false">×</text>
                </view>
                <view class="qa-list">
                    <view class="qa-opt" :class="{ 'qa-opt--sel': formCategoryId === c.id }" v-for="c in categoryOptions" :key="c.id" @tap="pickCategory(c)">
                        <text>{{ c.name }}</text>
                        <check-icon v-if="formCategoryId === c.id" class="qa-opt-ck" />
                    </view>
                    <view v-if="!categoryOptions.length" class="qa-empty">暂无分类数据，请先在分类管理中创建</view>
                </view>
            </view>
        </view>
    </view>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, reactive, ref, watch } from 'vue'
import { FormModel } from '@/zxform/core/model'
import { buildFormView } from '@/zxform/renderer/view'
import { PRODUCT_ARCHIVE_DEFINITION } from '@/zxform/templates/product-archive'
import ZxFormSection from '@/zxform/renderer/ZxFormSection.vue'
import { createProductArchiveBridge } from '../product-archive-bridge'

const props = defineProps<{
    model: FormModel
    editable: boolean
    imageUploadGate?: { enabled: boolean; hint: string }
    uploadImage?: (filePath: string) => Promise<string>
}>()

const emit = defineEmits<{
    (e: 'change', key?: string): void
    (e: 'need-edit'): void
}>()

const tick = ref(0)
const templateTag = computed(() => `${PRODUCT_ARCHIVE_DEFINITION.formKey}@${PRODUCT_ARCHIVE_DEFINITION.version}`)

const modelRef = computed(() => props.model)
const editor = createProductArchiveBridge({
    model: modelRef,
    editable: () => props.editable,
    bump: () => { tick.value += 1; emit('change') },
    onNeedEdit: () => emit('need-edit'),
    getImageUploadGate: () => props.imageUploadGate,
    uploadImage: async (filePath: string) => (props.uploadImage ? props.uploadImage(filePath) : ''),
    openScanner: (type, index) => openScanner(type, index),
})
const bridge = editor.bridge
const {
    unitPicker, unitKw, unitCustomName, unitLibFiltered, addUnitByName, addUnitCustom,
    catModal, categoryOptions, pickCategory,
} = editor

const view = computed(() => {
    tick.value
    return buildFormView(props.model)
})
const formCategoryId = computed(() => Number(props.model?.getValue('categoryId') ?? 0) || 0)

function onFieldChange(key: string, value: unknown): void {
    if (!props.editable) { emit('need-edit'); return }
    bridge.set(key, value)
}
function onUnitsUpdate(payload: { units: any[]; mainUnit?: string }): void {
    if (!props.editable) { emit('need-edit'); return }
    if (payload.mainUnit !== undefined) bridge.set('mainUnit', payload.mainUnit)
    bridge.set('units', payload.units)
}

// ── 扫码（平台相关能力保留在页面；结果回填到字段桥接器） ──
const scanner = reactive({ open: false, type: 'base' as 'base' | 'unit', index: -1 })
let scanStream: MediaStream | null = null
let scanRaf = 0
const scannerLabel = computed(() =>
    scanner.type === 'unit' ? `辅单位「${unitsForLabel(scanner.index)}」条码` : '商品条码',
)
function unitsForLabel(index: number): string {
    const arr = props.model.getValue('units')
    const hit = Array.isArray(arr) ? (arr[index] as any) : null
    return String(hit?.unitName ?? hit?.name ?? '')
}
function openScanner(type: 'base' | 'unit', index = -1) {
    if (!props.editable) { emit('need-edit'); return }
    let scanned = false
    // #ifdef APP-PLUS
    if (!scanned) {
        uni.scanCode({
            success: (res) => applyScanned(type, index, (res as any).result || ''),
            fail: () => {},
        })
        scanned = true
    }
    // #endif
    // #ifdef MP-WEIXIN
    if (!scanned) {
        uni.scanCode({
            success: (res) => applyScanned(type, index, (res as any).result || ''),
            fail: () => {},
        })
        scanned = true
    }
    // #endif
    // #ifdef H5
    if (scanned) return
    const supported = !!(navigator.mediaDevices && (navigator.mediaDevices as any).getUserMedia && 'BarcodeDetector' in window)
    if (!supported) {
        uni.showToast({ title: '当前设备暂不支持扫码，请手动输入', icon: 'none' })
        return
    }
    scanner.type = type
    scanner.index = index
    scanner.open = true
    setTimeout(startScan, 320)
    // #endif
}
// #ifdef H5
function scanVideoEl(): HTMLVideoElement | null {
    return (document.querySelector('#scVideo video') || document.getElementById('scVideo')) as HTMLVideoElement | null
}
async function startScan() {
    if (!scanner.open) return
    try {
        const stream = await navigator.mediaDevices.getUserMedia({
            video: { facingMode: { ideal: 'environment' }, width: { ideal: 1280 }, height: { ideal: 720 } },
        })
        if (!scanner.open) { stream.getTracks().forEach((t) => t.stop()); return }
        scanStream = stream
        const v = scanVideoEl()
        if (v) {
            (v as any).srcObject = stream
            const p = v.play()
            if (p && p.catch) p.catch(() => {})
        }
        let det: any
        try {
            det = new (window as any).BarcodeDetector({ formats: ['ean_13', 'ean_8', 'upc_a', 'upc_e', 'code_128', 'code_39', 'itf', 'codabar', 'qr_code'] })
        } catch {
            det = new (window as any).BarcodeDetector()
        }
        const loop = async () => {
            if (!scanner.open) return
            const el = scanVideoEl()
            if (!el || el.readyState < 2) { scanRaf = requestAnimationFrame(loop); return }
            try {
                const codes = await det.detect(el)
                if (codes && codes.length && codes[0].rawValue) {
                    applyScanned(scanner.type, scanner.index, String(codes[0].rawValue))
                    return
                }
            } catch { /* 单帧识别失败继续下一帧 */ }
            if (scanner.open) scanRaf = requestAnimationFrame(loop)
        }
        loop()
    } catch {
        uni.showToast({ title: '无法访问摄像头，请检查权限', icon: 'none' })
        closeScanner()
    }
}
// #endif
function stopScan() {
    // #ifdef H5
    if (scanRaf) { cancelAnimationFrame(scanRaf); scanRaf = 0 }
    if (scanStream) { scanStream.getTracks().forEach((t) => t.stop()); scanStream = null }
    const v = scanVideoEl()
    if (v && (v as any).srcObject) (v as any).srcObject = null
    // #endif
}
function closeScanner() {
    scanner.open = false
    stopScan()
}
function applyScanned(type: 'base' | 'unit', index: number, code: string) {
    closeScanner()
    editor.applyScan(type, index, code)
}

onBeforeUnmount(() => closeScanner())
</script>

<style lang="scss" scoped>
/* 页面级最小布局覆盖：长动画时长由宿主自定义属性注入（通用字段样式在 .zxf-fields 共享层） */
.zx-product-archive-detail {
  --zx-archive-breath: 1500ms;
  --zx-archive-scanline: 1800ms;
  display: flex;
  flex-direction: column;
}
</style>
