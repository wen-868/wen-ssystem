<template>
    <view class="zxf-banner" :class="toneClass" v-if="visible">
        <view class="zxf-banner__body">
            <text class="zxf-banner__state">{{ stateLabel }}</text>
            <text class="zxf-banner__msg" v-if="message">{{ message }}</text>
            <text class="zxf-banner__meta" v-if="pendingCount > 0">待同步 {{ pendingCount }} 条</text>
            <text class="zxf-banner__meta" v-if="offline">离线中，数据保存在本地</text>
        </view>
        <view class="zxf-banner__retry" v-if="retryable" @tap="emit('retry')">
            <text>重试</text>
        </view>
    </view>
</template>

<script setup lang="ts">
import { computed } from 'vue'

const props = defineProps<{
    state: string
    offline?: boolean
    pendingCount?: number
    conflict?: boolean
    loading?: boolean
    message?: string
}>()

const emit = defineEmits<{ (e: 'retry'): void }>()

const STATE_LABELS: Record<string, string> = {
    draft: '草稿',
    preview: '在线预览',
    editing: '编辑中',
    validating: '校验中',
    ready: '待提交',
    submitting: '提交中',
    synced: '已同步',
    failed: '提交失败',
    conflict: '存在冲突',
}

const stateLabel = computed(() => (props.loading ? '加载中' : props.conflict ? '存在冲突' : STATE_LABELS[props.state] || props.state))
const visible = computed(
    () => Boolean(props.loading) || Boolean(props.state) || Boolean(props.offline) || Boolean(props.message) || Boolean(props.conflict),
)
const toneClass = computed(() => {
    if (props.loading) return 'zxf-banner--muted'
    if (props.conflict || props.state === 'conflict') return 'zxf-banner--conflict'
    if (props.state === 'failed') return 'zxf-banner--failed'
    if (props.offline || props.state === 'synced') return 'zxf-banner--muted'
    return 'zxf-banner--info'
})
const retryable = computed(() => props.state === 'failed' || Boolean(props.conflict) || Boolean(props.offline))
const pendingCount = computed(() => Number(props.pendingCount ?? 0))
</script>

<style scoped lang="scss">
.zxf-banner {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 16rpx;
    padding: 16rpx 24rpx;
    border-radius: $uni-border-radius-base;
    background: $uni-bg-color;
    border: 1rpx solid $uni-border-color;
}

.zxf-banner--info {
    border-color: $uni-color-primary;
    background: $uni-color-primary-soft;
}

.zxf-banner--muted {
    border-color: $uni-border-color;
}

.zxf-banner--failed,
.zxf-banner--conflict {
    border-color: $zx-color-error;
    background: $uni-color-error-soft;
}

.zxf-banner__body {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 4rpx;
}

.zxf-banner__state {
    font-size: $zx-font-caption;
    font-weight: 600;
    color: $uni-text-color;
}

.zxf-banner__msg,
.zxf-banner__meta {
    font-size: $zx-font-caption;
    color: $uni-text-color-grey;
}

.zxf-banner__retry {
    flex-shrink: 0;
    padding: 8rpx 24rpx;
    border-radius: $uni-border-radius-pill;
    background: $uni-color-primary;
}

.zxf-banner__retry text {
    font-size: $zx-font-caption;
    color: $uni-text-color-inverse;
}
</style>
