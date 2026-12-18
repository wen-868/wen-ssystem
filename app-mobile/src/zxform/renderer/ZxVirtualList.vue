<template>
    <scroll-view
        class="zxv"
        scroll-y
        :style="{ height: height + 'px' }"
        @scroll="onScroll"
    >
        <view class="zxv__spacer" :style="{ height: win.totalHeight + 'px' }">
            <view class="zxv__window" :style="{ transform: 'translateY(' + win.offsetTop + 'px)' }">
                <view class="zxv__item" v-for="(item, i) in visibleItems" :key="win.startIndex + i">
                    <slot :item="item" :index="win.startIndex + i" />
                </view>
            </view>
        </view>
        <view class="zxv__empty" v-if="items.length === 0">
            <text>{{ emptyText }}</text>
        </view>
    </scroll-view>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue'
import { computeVirtualWindow } from './virtual-list'

const props = withDefaults(
    defineProps<{
        items: unknown[]
        itemHeight?: number
        height?: number
        overscan?: number
        emptyText?: string
    }>(),
    { itemHeight: 72, height: 480, overscan: 4, emptyText: '暂无数据' },
)

const scrollTop = ref(0)
const win = computed(() =>
    computeVirtualWindow({
        total: props.items.length,
        itemHeight: props.itemHeight,
        viewportHeight: props.height,
        scrollTop: scrollTop.value,
        overscan: props.overscan,
    }),
)
const visibleItems = computed(() => props.items.slice(win.value.startIndex, win.value.endIndex))

function onScroll(event: any): void {
    scrollTop.value = Number(event?.detail?.scrollTop ?? 0)
}
</script>

<style scoped lang="scss">
.zxv {
    position: relative;
    width: 100%;
}

.zxv__spacer {
    position: relative;
    width: 100%;
}

.zxv__window {
    position: absolute;
    left: 0;
    right: 0;
    top: 0;
}

.zxv__item {
    width: 100%;
}

.zxv__empty {
    padding: 48rpx 0;
    text-align: center;
}

.zxv__empty text {
    font-size: $zx-font-caption;
    color: $uni-gray-400;
}
</style>
