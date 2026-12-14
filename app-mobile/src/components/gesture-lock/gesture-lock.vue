<template>
  <view class="gesture-lock">
    <view
      class="gesture-grid"
      @touchstart.stop.prevent="onStart"
      @touchmove.stop.prevent="onMove"
      @touchend.stop.prevent="onEnd"
      @touchcancel.stop.prevent="onEnd"
      @mousedown.stop.prevent="onStart"
      @mousemove.stop.prevent="onMove"
      @mouseup.stop.prevent="onEnd"
      @mouseleave="onEnd"
    >
      <view class="gesture-lines">
        <view
          v-for="(segment, index) in segments"
          :key="index"
          class="gesture-line"
          :style="segment.style"
        ></view>
      </view>
      <view
        v-for="index in 9"
        :key="index"
        class="gesture-dot"
        :class="{ 'gesture-dot--active': selected.includes(index - 1) }"
      ></view>
    </view>
  </view>
</template>

<script setup lang="ts">
import { computed, getCurrentInstance, nextTick, onMounted, ref } from 'vue'

const emit = defineEmits<{
  (event: 'complete', pattern: string): void
  (event: 'invalid'): void
}>()

const instance = getCurrentInstance()
const selected = ref<number[]>([])
const pressed = ref(false)
let gridRect: { left: number; top: number; width: number; height: number } | null = null

function readRect() {
  uni.createSelectorQuery()
    .in(instance?.proxy)
    .select('.gesture-grid')
    .boundingClientRect((rect: any) => {
      if (rect) gridRect = rect
    })
    .exec()
}

onMounted(() => {
  nextTick(readRect)
})

function centers() {
  const width = gridRect?.width || uni.upx2px(520)
  const height = gridRect?.height || uni.upx2px(520)
  const list: Array<{ x: number; y: number }> = []
  for (let row = 0; row < 3; row++) {
    for (let col = 0; col < 3; col++) {
      list.push({
        x: width * (col / 3 + 1 / 6),
        y: height * (row / 3 + 1 / 6),
      })
    }
  }
  return list
}

function pointOf(event: any) {
  const touch = event?.touches?.[0] || event?.changedTouches?.[0]
  if (touch) return { x: touch.clientX, y: touch.clientY }
  return { x: Number(event?.clientX || 0), y: Number(event?.clientY || 0) }
}

function pickDot(event: any) {
  if (!gridRect) return -1
  const point = pointOf(event)
  if (!point.x && !point.y) return -1
  const x = point.x - gridRect.left
  const y = point.y - gridRect.top
  const list = centers()
  const threshold = Math.min(gridRect.width, gridRect.height) / 3 * 0.44
  let hit = -1
  let minDistance = Number.POSITIVE_INFINITY
  list.forEach((center, index) => {
    const distance = Math.hypot(x - center.x, y - center.y)
    if (distance < minDistance) {
      minDistance = distance
      hit = index
    }
  })
  return minDistance <= threshold ? hit : -1
}

function addDot(index: number) {
  if (index < 0 || selected.value.includes(index)) return
  selected.value.push(index)
}

function onStart(event: any) {
  pressed.value = true
  selected.value = []
  if (!gridRect) readRect()
  addDot(pickDot(event))
}

function onMove(event: any) {
  if (!pressed.value) return
  addDot(pickDot(event))
}

function onEnd() {
  if (!pressed.value) return
  pressed.value = false
  const pattern = selected.value.join('')
  if (selected.value.length < 4) {
    emit('invalid')
  } else {
    emit('complete', pattern)
  }
  selected.value = []
}

const segments = computed(() => {
  if (selected.value.length < 2) return []
  const list = centers()
  const result: Array<{ style: Record<string, string> }> = []
  for (let index = 1; index < selected.value.length; index++) {
    const from = list[selected.value[index - 1]]
    const to = list[selected.value[index]]
    if (!from || !to) continue
    const dx = to.x - from.x
    const dy = to.y - from.y
    const length = Math.hypot(dx, dy)
    const angle = Math.atan2(dy, dx) * 180 / Math.PI
    result.push({
      style: {
        left: `${from.x}px`,
        top: `${from.y}px`,
        width: `${length}px`,
        transform: `rotate(${angle}deg)`,
      },
    })
  }
  return result
})
</script>

<style lang="scss" scoped>
.gesture-lock {
  display: flex;
  justify-content: center;
  padding: 40rpx 0 24rpx;
}
.gesture-grid {
  position: relative;
  width: 520rpx;
  height: 520rpx;
  display: grid;
  grid-template-columns: repeat(3, 1fr);
  grid-template-rows: repeat(3, 1fr);
  place-items: center;
  border-radius: 50%;
  background: $uni-bg-color;
  box-shadow: $uni-shadow-card;
  touch-action: none;
  user-select: none;
}
.gesture-lines {
  position: absolute;
  inset: 0;
  pointer-events: none;
}
.gesture-line {
  position: absolute;
  height: 8rpx;
  border-radius: 4rpx;
  background: $uni-color-primary;
  transform-origin: 0 50%;
  opacity: .75;
}
.gesture-dot {
  width: 104rpx;
  height: 104rpx;
  border-radius: 50%;
  border: 4rpx solid $uni-gray-200;
  background: $uni-bg-color;
  position: relative;
  z-index: 1;
  transition: transform var(--zx-motion-fast) var(--zx-ease-spring),
    border-color var(--zx-motion-fast) var(--zx-ease-out),
    background-color var(--zx-motion-fast) var(--zx-ease-out);
}
.gesture-dot::after {
  content: '';
  position: absolute;
  inset: 30rpx;
  border-radius: 50%;
  background: $uni-gray-200;
  transition: background-color var(--zx-motion-fast) var(--zx-ease-out);
}
.gesture-dot--active {
  border-color: $uni-color-primary;
  background: $uni-color-primary-soft;
  transform: scale(1.08);
}
.gesture-dot--active::after {
  background: $uni-color-primary;
}
</style>
