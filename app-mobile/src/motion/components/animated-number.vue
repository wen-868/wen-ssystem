<template>
  <text>{{ prefix }}{{ display }}</text>
</template>

<script setup lang="ts">
import { onMounted, onUnmounted, ref, watch } from 'vue'
import { MOTION_DURATION } from '../tokens'
import { businessSettingsState, formatPriceNumber } from '@/utils/business-settings'

const props = withDefaults(defineProps<{
  value?: number | string
  prefix?: string
  compact?: boolean
  duration?: number
}>(), {
  value: 0,
  prefix: '',
  compact: false,
  duration: MOTION_DURATION.number,
})

const display = ref(format(0))
let current = 0
let timer: ReturnType<typeof setInterval> | null = null

function format(value: number): string {
  const v = Number.isFinite(value) ? value : 0
  const isMoney = props.prefix === '¥'
  if (props.compact && Math.abs(v) >= 10000) {
    return (isMoney ? formatPriceNumber(v / 10000, businessSettingsState) : String(Math.round(v / 10000))) + '万'
  }
  if (isMoney) return formatPriceNumber(v, businessSettingsState)
  return String(Math.round(v)).replace(/\B(?=(\d{3})+(?!\d))/g, ',')
}

function clearTimer() {
  if (timer) {
    clearInterval(timer)
    timer = null
  }
}

function animate(to: number, from: number) {
  clearTimer()
  const target = Number.isFinite(to) ? Number(to) : 0
  const start = Number.isFinite(from) ? Number(from) : 0
  if (target === start) {
    current = target
    display.value = format(target)
    return
  }
  const startedAt = Date.now()
  const delta = target - start
  timer = setInterval(() => {
    const progress = Math.min(1, (Date.now() - startedAt) / Math.max(1, props.duration))
    const eased = 1 - Math.pow(1 - progress, 3)
    current = start + delta * eased
    display.value = format(current)
    if (progress >= 1) {
      clearTimer()
      current = target
      display.value = format(target)
    }
  }, 16)
}

watch(() => Number(props.value) || 0, (value) => animate(value, current))
watch(
  () => [businessSettingsState.price_decimal_places, businessSettingsState.quantity_decimal_places, props.prefix, props.compact],
  () => { display.value = format(current) },
)
onMounted(() => {
  current = 0
  display.value = format(0)
  animate(Number(props.value) || 0, 0)
})
onUnmounted(clearTimer)
</script>
