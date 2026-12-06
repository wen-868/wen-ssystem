<template>
  <transition name="ss-fade" @after-leave="emit('done')">
    <view v-if="show" class="ss-overlay" data-testid="startup-splash" :class="{ 'ss-leaving': leaving }">
      <view class="ss-bg"></view>
      <view class="ss-core">
        <view class="ss-logo" data-testid="startup-logo">
          <text class="ss-logo-mark">智</text>
          <text class="ss-logo-name">智享全链</text>
        </view>
        <view class="ss-dots-wrap" :class="{ visible: dotsIn }" data-testid="startup-dots" aria-hidden="true">
          <view class="ss-dots" :class="{ 'dots-float': leaving }">
            <view v-for="n in 14" :key="n" class="ss-dot lit" :class="{ violet: n % 2 === 0 }"></view>
          </view>
        </view>
        <text class="ss-sub">工作流</text>
      </view>
    </view>
  </transition>
</template>

<script setup lang="ts">
import { onMounted, onBeforeUnmount, ref } from "vue";

const emit = defineEmits<{ (e: "done"): void }>();
const show = ref(true);
const dotsIn = ref(false);
const leaving = ref(false);
let t1: ReturnType<typeof setTimeout> | undefined;
let t2: ReturnType<typeof setTimeout> | undefined;

onMounted(() => {
  // 仅展示启动动画 + 转场；不读/写任何认证，不碰 authApi / DEMO_* / demo 状态机
  t1 = setTimeout(() => { dotsIn.value = true; }, 120);
  t2 = setTimeout(() => { leaving.value = true; setTimeout(() => { show.value = false; }, 320); }, 1500);
});
onBeforeUnmount(() => { if (t1) clearTimeout(t1); if (t2) clearTimeout(t2); });
</script>

<style scoped>
.ss-overlay { position: fixed; left: 0; top: 0; right: 0; bottom: 0; z-index: 9999; display: flex; align-items: center; justify-content: center; background: #f2f5f9; }
.ss-bg { position: absolute; left: 0; top: 0; right: 0; bottom: 0; background: #eef2ff; }
.ss-core { position: relative; z-index: 1; display: flex; flex-direction: column; align-items: center; }
.ss-logo { display: flex; flex-direction: row; align-items: center; }
.ss-logo-mark { width: 96rpx; height: 96rpx; border-radius: 24rpx; background: #4f46e5; color: #fff; display: flex; align-items: center; justify-content: center; font-size: 48rpx; font-weight: 700; margin-right: 24rpx; }
.ss-logo-name { font-size: 44rpx; font-weight: 700; letter-spacing: 4rpx; color: #0a0a0a; }
.ss-sub { margin-top: 28rpx; font-size: 26rpx; color: #737373; }
.ss-dots-wrap { margin-top: 36rpx; opacity: 0; transform: translateY(28rpx); transition: opacity 0.5s ease, transform 0.5s ease; }
.ss-dots-wrap.visible { opacity: 1; transform: translateY(0); }
.ss-dots { display: flex; flex-direction: row; align-items: center; justify-content: center; }
.ss-dot { width: 24rpx; height: 24rpx; border-radius: 50%; background: rgba(15,23,42,0.07); margin: 0 10rpx; }
.ss-dot.lit { background: #4f46e5; }
.ss-dot.lit.violet { background: #8b5cf6; }
.ss-fade-enter-active, .ss-fade-leave-active { transition: opacity 0.32s ease; }
.ss-fade-enter-from, .ss-fade-leave-to { opacity: 0; }
</style>
