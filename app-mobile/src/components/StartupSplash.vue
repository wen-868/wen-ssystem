<template>
  <transition name="ss-fade" @after-leave="emit('done')">
    <view v-if="show" class="ss-overlay" data-testid="startup-splash">
      <view class="ss-bg"></view>
      <view class="ss-core">
        <image class="ss-logo" src="/static/logo.png" mode="aspectFit" data-testid="startup-logo" />
        <text class="ss-title">智享全链</text>
        <text class="ss-sub">AI 数字员工 · 正在为你开工</text>
        <view class="ss-dots-wrap visible" data-testid="startup-dots">
          <view class="ss-dots" :class="{ 'dots-float': leaving }">
            <view v-for="n in 14" :key="n" class="ss-dot lit" :class="{ violet: n % 2 === 0 }"></view>
          </view>
          <text class="ss-label">{{ leaving ? '数字员工准备到位' : '数字员工唤醒中' }}</text>
        </view>
        <text class="ss-status">{{ status }}</text>
      </view>
    </view>
  </transition>
</template>

<script setup lang="ts">
import { onBeforeUnmount, onMounted, ref } from 'vue'
import { startupUniappStyles } from './startup-uniapp-styles.js'

const emit = defineEmits<{ (e: 'done'): void }>()
const show = ref(true)
const leaving = ref(false)
const status = ref('正在唤醒 AI 底座')
const statuses = ['正在唤醒 AI 底座', '数字员工就位', '工作区准备完毕']
const timers = new Set<ReturnType<typeof setTimeout>>()
let style: HTMLStyleElement | null = null

function schedule(delay: number, callback: () => void): void {
  const timer = setTimeout(() => { timers.delete(timer); callback() }, delay)
  timers.add(timer)
}

onMounted(() => {
  if (typeof document !== 'undefined') { style = document.createElement('style'); style.textContent = startupUniappStyles; document.head.appendChild(style) }
  schedule(525, () => { status.value = statuses[1] })
  schedule(4200, () => { status.value = statuses[2]; leaving.value = true })
  schedule(4520, () => { show.value = false })
})
onBeforeUnmount(() => { for (const timer of timers) clearTimeout(timer); timers.clear(); style?.remove() })
</script>
