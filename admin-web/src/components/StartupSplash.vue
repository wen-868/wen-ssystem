<template>
  <transition name="ss-fade" @after-leave="emit('done')">
    <div v-if="show" class="ss-overlay" data-testid="startup-splash" :class="{ 'ss-leaving': leaving }">
      <div class="ss-bg" />
      <div class="ss-core">
        <div class="ss-logo" data-testid="startup-logo">
          <span class="ss-logo-mark">智</span>
          <span class="ss-logo-name">智享全链</span>
        </div>
        <div class="ss-dots-wrap" :class="{ visible: dotsIn }" data-testid="startup-dots" aria-hidden="true">
          <div class="ss-dots" :class="{ 'dots-float': leaving }">
            <i v-for="n in 14" :key="n" class="ss-dot lit" :class="{ violet: n % 2 === 0 }" />
          </div>
        </div>
        <p class="ss-sub">工作流</p>
      </div>
    </div>
  </transition>
</template>

<script setup lang="ts">
import { onMounted, onBeforeUnmount, ref } from "vue";

const emit = defineEmits<{ (e: "done"): void }>();
const show = ref(true);
const dotsIn = ref(false);
const leaving = ref(false);
let t1: number | undefined;
let t2: number | undefined;

onMounted(() => {
  // 启动动画：点阵入场 → 转场跳出（不阻塞、不影响真实登录）
  t1 = window.setTimeout(() => { dotsIn.value = true; }, 120);
  t2 = window.setTimeout(() => { leaving.value = true; window.setTimeout(() => { show.value = false; }, 320); }, 1500);
});
onBeforeUnmount(() => { if (t1) clearTimeout(t1); if (t2) clearTimeout(t2); });
</script>

<style scoped>
.ss-overlay {
  position: fixed; inset: 0; z-index: 9999;
  display: flex; align-items: center; justify-content: center;
  background: #f2f5f9;
}
.ss-bg {
  position: absolute; inset: 0;
  background:
    radial-gradient(60vmax 60vmax at 50% 50%, rgba(79,70,229,.10), transparent 70%),
    linear-gradient(180deg,#f2f5f9,#eef2ff);
  animation: ssCoreBreathe 4s ease-in-out infinite;
}
.ss-core { position: relative; z-index: 1; display: flex; flex-direction: column; align-items: center; }
.ss-logo { display: flex; align-items: center; gap: 12px; animation: ssLogoBreath 2.4s ease-in-out infinite alternate, ssLogoFloat 3s ease-in-out infinite; }
.ss-logo-mark { width: 48px; height: 48px; border-radius: 12px; background: #4f46e5; color: #fff; display: flex; align-items: center; justify-content: center; font-size: 24px; font-weight: 700; }
.ss-logo-name { font-size: 22px; font-weight: 700; letter-spacing: 2px; color: #0a0a0a; }
.ss-sub { margin: 14px 0 0; font-size: 13px; color: #737373; }
.ss-dots-wrap { margin-top: 18px; opacity: 0; transform: translateY(14px); transition: opacity .5s ease, transform .5s ease; }
.ss-dots-wrap.visible { opacity: 1; transform: translateY(0); }
.ss-dots { display: flex; align-items: center; justify-content: center; gap: 10px; }
.ss-dot { width: 12px; height: 12px; border-radius: 50%; background: rgba(15,23,42,.07); position: relative; }
.ss-dot.lit { background: linear-gradient(145deg,#8b93ff,#4f46e5 55%,#4338ca); }
.ss-dot.lit.violet { background: linear-gradient(145deg,#c4b5fd,#8b5cf6 55%,#7c3aed); }
.ss-dot.lit::after { content: ''; position: absolute; inset: -3px; border-radius: 50%; background: radial-gradient(circle at center,rgba(79,70,229,.12),transparent 70%); animation: ssDotBreathe 2s ease-in-out infinite; }
.ss-dots.dots-float .ss-dot.lit { animation: ssDotFloat var(--d,3s) ease-in-out infinite alternate; }
@keyframes ssCoreBreathe { 0%{opacity:.55;transform:scale(.98)} 100%{opacity:1;transform:scale(1.04)} }
@keyframes ssLogoBreath { 0%{transform:translateY(3px)} 100%{transform:translateY(-3px)} }
@keyframes ssLogoFloat { 0%,100%{transform:translateX(0)} 50%{transform:translateX(2px)} }
@keyframes ssDotBreathe { 0%{opacity:.4;transform:scale(1)} 50%{opacity:1;transform:scale(1.4)} 100%{opacity:.4;transform:scale(1)} }
@keyframes ssDotFloat { 0%{transform:scale(1.18) translateY(0)} 100%{transform:scale(1.18) translateY(-2.5px)} }
.ss-fade-enter-active, .ss-fade-leave-active { transition: opacity .32s ease; }
.ss-fade-enter-from, .ss-fade-leave-to { opacity: 0; }
</style>
