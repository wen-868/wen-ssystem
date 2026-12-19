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
            ><text>{{ submitting ? '提交中...' : (state.status === 'failed' ? '重试提交' : '确认并提交') }}</text></view>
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
    createAiFormController,
    createAiReadonlyBridge,
    guardAiFormSubmit,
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
    online: true,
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
const canUndo = computed(() => state.value.status === 'queued')
const statusText = computed(() => {
    switch (state.value.status) {
        case 'pending': return '待确认'
        case 'confirmed': return '已确认，待提交'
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
    'ai-status--warn': state.value.status === 'failed',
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

async function onConfirm(): Promise<void> {
    if (!ready.value || submitting.value) return
    syncActor()
    if (gate.value && !gate.value.enabled) {
        uni.showToast({ title: gate.value.hint, icon: 'none' })
        return
    }
    const c = controller.value
    const confirmed = await c.confirm()
    if (!confirmed.ok) {
        tick.value += 1
        return
    }
    const result = await c.submit()
    tick.value += 1
    if (result.ok) {
        emit('submitted', { serverNo: result.serverNo || '', replayed: result.replayed })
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
        ready.value = true
    }
})

onBeforeUnmount(() => {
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
