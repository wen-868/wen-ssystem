<template>
    <view class="ai-confirm zxf-fields" data-zxform-component="AiFormConfirmCard" :data-zxform-template="controller.templateTag" :data-zxform-form="intent.formKey">
        <view class="ai-hd">
            <text class="ai-hd-title">{{ title }}</text>
            <text class="ai-status" :class="statusClass">{{ statusText }}</text>
        </view>
        <view class="ai-meta">
            <text class="ai-meta-item">AI 动作：{{ intent.actionId }}</text>
            <text class="ai-meta-item">幂等键：{{ controller.idempotencyKey }}</text>
            <text class="ai-meta-item" v-if="intent.confirmationId">审核记录：{{ intent.confirmationId }}</text>
            <text class="ai-meta-item" v-if="intent.reason">依据：{{ intent.reason }}</text>
        </view>
        <view class="ai-msg" v-if="state.message || guardHint">
            <text class="ai-msg-text">{{ state.message || guardHint }}</text>
        </view>

        <!-- 只读确认视图：复用通用 ZxFormSection → ZxFormField / ZxFormLineItems，不另造 AI 表单 -->
        <ZxFormSection
            v-for="section in view.sections"
            :key="section.key"
            :section="section"
            :units="view.units"
            :main-unit="view.mainUnit"
            :rows-by-field="view.rowsByField"
            :disabled="true"
            :bridge="bridge"
        />

        <view class="ai-bar">
            <view class="ai-btn ai-btn--ghost" v-if="canCancel" @tap="onCancel"><text>{{ cancelling ? '取消中...' : '取消' }}</text></view>
            <view class="ai-btn ai-btn--ghost" v-if="canUndo" @tap="onUndo"><text>撤销</text></view>
            <view
                class="ai-btn ai-btn--primary"
                :class="{ 'ai-btn--dis': !canConfirm || submitting || (gate && !gate.enabled) || !ready }"
                v-if="canConfirm"
                @tap="onConfirm"
            ><text>{{ confirmLabel }}</text></view>
        </view>
    </view>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref, shallowRef, watch } from 'vue'
import { useUserStore } from '@/stores/user'
import { usePermissionGate } from '@/composables/usePermissionGate'
import ZxFormSection from '@/zxform/renderer/ZxFormSection.vue'
import {
    aiFormGateCodes,
    buildAiConfirmView,
    canAiFormUndo,
    clickAiFormConfirm,
    createAiFormController,
    createAiReadonlyBridge,
    guardAiFormSubmit,
    resolveAiFormOnline,
    resolveAiFormDefinition,
    type AiActionIntent,
    type AiActor,
    type AiFormAuditEvent,
    type AiReviewChain,
} from '@/zxform/ai-form-bridge'
import { confirmAiOperation, cancelAiOperation } from '@/api/modules/ai'
import { openOfflineDatabase, closeOfflineDatabase } from '@/offline/db/database'

const props = defineProps<{ intent: AiActionIntent; reviewChain?: AiReviewChain }>()

const emit = defineEmits<{
    (e: 'audit', event: AiFormAuditEvent): void
    (e: 'submitted', payload: { serverNo: string; replayed?: boolean }): void
    (e: 'cancelled'): void
    (e: 'undone'): void
    (e: 'done', status: string): void
}>()

const userStore = useUserStore()
const { buttonGate } = usePermissionGate()
const tick = ref(0)
const ready = ref(false)
const cancelling = ref(false)
const auditLog = ref<AiFormAuditEvent[]>([])
const gateCodes = computed(() => aiFormGateCodes(props.intent.formKey, props.intent.variant))
const gate = computed(() => {
    const codes = gateCodes.value
    return codes && codes.length ? buttonGate(codes).value : null
})

function currentActor(): AiActor {
    const user = (userStore.user || null) as any
    return {
        hasSession: Boolean(user),
        tenantId: user ? String(user.tenantId || '') : '',
        permissions: (userStore.permissions as string[] | null | undefined) ?? null,
    }
}

function aiBaseReviewChain(): AiReviewChain | undefined {
    if (props.reviewChain) return props.reviewChain
    if (props.intent.reviewMode !== 'ai_base' || !props.intent.confirmationId) return undefined
    return {
        confirm: (id: string) => confirmAiOperation(id),
        cancel: (id: string) => cancelAiOperation(id),
    }
}

// 复用同一份模板定义 + 同一 FormModel（不另造 AI 表单）
const deps: any = {
    actor: currentActor(),
    db: null,
    previewOnly: true,
    online: resolveAiFormOnline(),
    reviewChain: aiBaseReviewChain(),
    auditSink: (event: AiFormAuditEvent) => {
        auditLog.value.push(event)
        emit('audit', event)
    },
}
const controller = shallowRef(createAiFormController(props.intent, deps))
controller.value.noteShown()

watch(
    () => props.intent,
    (next) => {
        controller.value = createAiFormController(next, deps)
        controller.value.noteShown()
        tick.value += 1
    },
)

const definition = computed(() => resolveAiFormDefinition(props.intent.formKey, props.intent.variant))
const title = computed(() => `AI 写入确认 · ${definition.value.title || props.intent.formKey}`)
const view = computed(() => {
    tick.value
    return buildAiConfirmView(controller.value.model)
})
const bridge = computed(() => {
    return createAiReadonlyBridge(props.intent.formKey, controller.value.model).bridge
})
const state = computed(() => {
    tick.value
    // 返回浅拷贝快照：状态对象本身原地变更，拷贝引用变化才能驱动 statusText / 按钮态重算
    return { ...controller.value.state }
})
const submitting = computed(() => state.value.status === 'submitting')
const canConfirm = computed(() => ['pending', 'confirmed', 'failed'].includes(state.value.status))
const canCancel = computed(() => ['pending', 'confirmed'].includes(state.value.status))
const canUndo = computed(() => canAiFormUndo(state.value))
const validationFailed = computed(() => state.value.status === 'confirmed' && state.value.errorCode === 'VALIDATION_FAILED')
const confirmLabel = computed(() => {
    if (submitting.value) return '提交中...'
    if (state.value.status === 'failed') return '重试提交'
    if (validationFailed.value) return '重新校验'
    return '确认并提交'
})
const statusText = computed(() => {
    switch (state.value.status) {
        case 'pending': return '待确认'
        case 'confirmed': return validationFailed.value ? '校验未通过' : '已确认，待提交'
        case 'submitting': return '提交中'
        case 'queued': return '待同步（离线队列）'
        case 'submitted': return '已提交'
        case 'cancelled': return '已取消'
        case 'undone': return '已撤销'
        case 'failed': return '提交失败'
        default: return state.value.status
    }
})
const statusClass = computed(() => ({
    'ai-status--ok': state.value.status === 'submitted',
    'ai-status--warn': state.value.status === 'failed' || validationFailed.value,
    'ai-status--muted': state.value.status === 'cancelled' || state.value.status === 'undone',
}))
const guardHint = computed(() => {
    if (state.value.status === 'submitted' || state.value.status === 'cancelled' || state.value.status === 'undone') return ''
    const guard = guardAiFormSubmit(props.intent, currentActor())
    if (!guard.ok) return guard.message || '当前无权执行 AI 写入'
    if (gate.value && !gate.value.enabled) return gate.value.hint
    return ''
})

function syncActor(): void {
    deps.actor = currentActor()
    deps.reviewChain = aiBaseReviewChain()
}

// 真实网络状态：uni 网络事件（APP/小程序）+ 浏览器 online/offline 事件（H5），离线且 SQLite 可用时走离线队列
const networkOnline = ref(true)
let uniNetworkHandler: ((res: { isConnected?: boolean }) => void) | null = null
let browserOnlineHandler: (() => void) | null = null
let browserOfflineHandler: (() => void) | null = null

function effectiveOnline(): boolean {
    return networkOnline.value && resolveAiFormOnline()
}

function refreshOnline(): void {
    deps.online = effectiveOnline()
    tick.value += 1
}

async function onConfirm(): Promise<void> {
    if (!ready.value || submitting.value) return
    syncActor()
    deps.online = effectiveOnline()
    const out = await clickAiFormConfirm({
        controller: controller.value,
        ready: ready.value,
        submitting: submitting.value,
        gate: gate.value ? { enabled: gate.value.enabled, hint: gate.value.hint } : null,
        before: () => {
            syncActor()
            deps.online = effectiveOnline()
        },
    })
    tick.value += 1
    if (out.toast) {
        uni.showToast({ title: out.toast, icon: 'none' })
        return
    }
    if (!out.clicked) return
    if (out.ok) {
        emit('submitted', { serverNo: out.result?.serverNo || '', replayed: out.result?.replayed })
        emit('done', controller.value.state.status)
    } else {
        emit('done', 'failed')
    }
    if (typeof uni !== 'undefined' && controller.value.state.status === 'queued') {
        uni.showToast({ title: '已进入离线队列，联网后自动同步', icon: 'none' })
    }
}

async function onCancel(): Promise<void> {
    if (cancelling.value) return
    cancelling.value = true
    syncActor()
    try {
        const res = await controller.value.cancel()
        tick.value += 1
        if (res.ok) {
            emit('cancelled')
            emit('done', 'cancelled')
        } else {
            uni.showToast({ title: res.message || '取消失败', icon: 'none' })
        }
    } finally {
        cancelling.value = false
    }
}

async function onUndo(): Promise<void> {
    syncActor()
    const res = await controller.value.undo()
    tick.value += 1
    if (res.ok) {
        emit('undone')
        emit('done', 'undone')
    } else {
        uni.showToast({ title: res.message || '不可撤销', icon: 'none' })
    }
}

onMounted(async () => {
    networkOnline.value = resolveAiFormOnline()
    refreshOnline()
    if (typeof uni !== 'undefined') {
        const uniNs = uni as any
        if (typeof uniNs.onNetworkStatusChange === 'function') {
            uniNetworkHandler = (res: { isConnected?: boolean }) => {
                networkOnline.value = !(res && res.isConnected === false)
                refreshOnline()
            }
            uniNs.onNetworkStatusChange(uniNetworkHandler)
        }
        if (typeof uniNs.getNetworkType === 'function') {
            try {
                uniNs.getNetworkType({
                    success: (res: { networkType?: string }) => {
                        if (res && res.networkType === 'none') {
                            networkOnline.value = false
                            refreshOnline()
                        }
                    },
                })
            } catch { /* 网络探测失败按在线处理 */ }
        }
    }
    if (typeof window !== 'undefined' && typeof window.addEventListener === 'function') {
        browserOnlineHandler = () => {
            networkOnline.value = true
            refreshOnline()
        }
        browserOfflineHandler = () => {
            networkOnline.value = false
            refreshOnline()
        }
        window.addEventListener('online', browserOnlineHandler)
        window.addEventListener('offline', browserOfflineHandler)
    }
    let db: any = null
    try {
        db = await openOfflineDatabase()
        if (db && !db.previewOnly) {
            deps.db = db
            deps.previewOnly = false
        } else {
            deps.db = null
            deps.previewOnly = true
        }
    } catch {
        deps.db = null
        deps.previewOnly = true
    } finally {
        refreshOnline()
        ready.value = true
    }
})

onBeforeUnmount(() => {
    const uniNs = typeof uni !== 'undefined' ? (uni as any) : null
    if (uniNetworkHandler && uniNs && typeof uniNs.offNetworkStatusChange === 'function') {
        uniNs.offNetworkStatusChange(uniNetworkHandler)
    }
    uniNetworkHandler = null
    if (typeof window !== 'undefined' && typeof window.removeEventListener === 'function') {
        if (browserOnlineHandler) window.removeEventListener('online', browserOnlineHandler)
        if (browserOfflineHandler) window.removeEventListener('offline', browserOfflineHandler)
    }
    const db = deps.db
    deps.db = null
    if (db) void closeOfflineDatabase(db).catch(() => undefined)
})
</script>

<style scoped lang="scss">
.ai-confirm { display: flex; flex-direction: column; gap: 16rpx; padding: 20rpx 24rpx; background: $uni-bg-color-grey; min-height: 100vh; box-sizing: border-box; }
.ai-hd { display: flex; align-items: center; justify-content: space-between; gap: 12rpx; padding: 16rpx 20rpx; border-radius: $uni-border-radius-base; background: $uni-bg-color; border: 1rpx solid $uni-border-color; }
.ai-hd-title { font-size: $zx-font-title; font-weight: 700; color: $uni-text-color; }
.ai-status { padding: 6rpx 16rpx; border-radius: $uni-border-radius-pill; font-size: $zx-font-caption; color: $uni-text-color-grey; background: $uni-bg-color-grey; }
.ai-status--ok { background: $uni-color-primary-soft; color: $uni-color-primary; }
.ai-status--warn { background: $uni-color-warning-soft; color: $uni-color-warning; }
.ai-status--muted { color: $uni-gray-400; }
.ai-meta { display: flex; flex-direction: column; gap: 4rpx; padding: 16rpx 20rpx; border-radius: $uni-border-radius-base; background: $uni-bg-color; border: 1rpx solid $uni-border-color; }
.ai-meta-item { font-size: $zx-font-caption; color: $uni-text-color-grey; word-break: break-all; }
.ai-msg { padding: 12rpx 16rpx; border-radius: $uni-border-radius-base; background: $uni-color-warning-soft; }
.ai-msg-text { font-size: $zx-font-caption; color: $uni-color-warning; }
.ai-bar { display: flex; gap: 16rpx; padding: 16rpx 0; }
.ai-btn { flex: 1; min-height: 80rpx; display: flex; align-items: center; justify-content: center; border-radius: $uni-border-radius-pill; font-size: $zx-font-body; }
.ai-btn--ghost { border: 1rpx solid $uni-border-color; color: $uni-text-color; background: $uni-bg-color; }
.ai-btn--primary { background: $uni-color-primary; color: $uni-text-color-inverse; font-weight: 600; }
.ai-btn--dis { opacity: 0.5; }
</style>
