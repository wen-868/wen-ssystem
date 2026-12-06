<template>
  <transition name="ss-fade" @after-leave="finish">
    <div v-if="show" class="ss-root zxql-startup-splash" data-testid="startup-splash">
      <div class="splash-bg visible"><div class="core-glow"></div><div class="bg-glow-3"></div><div class="bg-glow-4"></div></div>
      <div class="splash-container">
      <div class="ss-logo-slot" :class="{ hidden: morphing }">
        <div class="ss-logo-origin">
          <div class="brand-logo-wrap breath-active" :class="{ lit }" data-testid="startup-logo">
            <div class="logo-halo" />
            <img class="brand-logo visible" src="/zxql-frozen-logo.png" alt="智享全链" />
<svg class="logo-svg" viewBox="0 0 556 392" preserveAspectRatio="xMidYMid meet" aria-hidden="true">
<g :transform="logoTransform" fill="#22289a" stroke="#6366f1" stroke-width="110" stroke-linejoin="round" stroke-linecap="round">
<path v-for="path in logoPaths" :key="path.d" class="stroke-path" pathLength="1" :d="path.d" />
<circle class="pen-tip" r="130" fill="#a5b4fc" style="opacity:0" />
</g>
</svg>
            <svg class="flow-svg active" viewBox="0 0 556 392" preserveAspectRatio="xMidYMid meet" aria-hidden="true">
              <defs>
                <linearGradient id="zxql-startup-flow-grad" x1="0" y1="0" x2="1" y2="1">
                  <stop offset="0%" stop-color="#22289a" stop-opacity="0" />
                  <stop offset="7%" stop-color="#282f9e" stop-opacity=".45" />
                  <stop offset="15%" stop-color="#3037a4" stop-opacity=".9" />
                  <stop offset="24%" stop-color="#2b32a0" stop-opacity=".7" />
                  <stop offset="33%" stop-color="#353ca7" stop-opacity="1" />
                  <stop offset="42%" stop-color="#2d34a2" stop-opacity=".75" />
                  <stop offset="50%" stop-color="#363da9" stop-opacity=".95" />
                  <stop offset="58%" stop-color="#2d34a2" stop-opacity=".75" />
                  <stop offset="67%" stop-color="#353ca7" stop-opacity="1" />
                  <stop offset="76%" stop-color="#2b32a0" stop-opacity=".7" />
                  <stop offset="85%" stop-color="#3037a4" stop-opacity=".9" />
                  <stop offset="93%" stop-color="#282f9e" stop-opacity=".45" />
                  <stop offset="100%" stop-color="#22289a" stop-opacity="0" />
                </linearGradient>
                <clipPath id="zxql-startup-logo-clip" clipPathUnits="userSpaceOnUse">
          <path v-for="path in logoPaths" :key="path.d" :d="path.d" fill="#fff" />
                </clipPath>
              </defs>
              <g :transform="logoTransform" class="flow-clip-g" clip-path="url(#zxql-startup-logo-clip)">
                <path v-for="path in logoPaths" :key="path.d" class="flow-path" :d="path.d" />
              </g>
            </svg>
          </div>
        </div>
      </div>
      <div class="brand-title-wrap visible"><div class="brand-title">智享全链</div></div>
      <div class="brand-subtitle visible">AI 数字员工<span class="dot-sep"></span>正在为你开工</div>
      <div class="status-text visible"><span>{{ statusText }}</span></div>
      <div class="agent-dots-wrap visible">
        <div class="agent-dots">
          <span v-for="n in 14" :key="n" class="agent-dot" :class="{ lit: n <= litCount, violet: n % 2 === 0 }"></span>
        </div>
        <div class="agent-dots-label">{{ dotsLabel }}</div>
      </div>
      </div>
    </div>
  </transition>
</template>

<script setup lang="ts">
import { nextTick, onBeforeUnmount, onMounted, ref } from "vue";
import { startupLogoSvg } from "./startup-logo.js";
import { startupSplashStyles } from "./startup-splash-styles.js";

const emit = defineEmits<{ (e: "done"): void }>();
type LogoPath = { d: string };

const show = ref(true);
const leaving = ref(false);
const morphing = ref(false);
const lit = ref(false);
const statusText = ref("正在唤醒 AI 底座");
const dotsLabel = ref("数字员工唤醒中");
const litCount = ref(0);
const logoPaths = ref<LogoPath[]>([]);
const logoTransform = ref("translate(0.000000,392.000000) scale(0.100000,-0.100000)");
const timers = new Set<number>();
const style = typeof document !== "undefined" ? document.createElement("style") : null;
let finished = false;
let animation: Animation | null = null;

function schedule(delay: number, callback: () => void): void {
  const timer = window.setTimeout(() => { timers.delete(timer); callback(); }, delay);
  timers.add(timer);
}
function finish(): void { if (!finished) { finished = true; emit("done"); } }
function getCssNumber(name: string, fallback: number): number {
  const value = Number.parseInt(getComputedStyle(document.documentElement).getPropertyValue(name).trim(), 10);
  return Number.isFinite(value) ? value : fallback;
}
function prepareLogo(): void {
  const source = document.createElement("div");
  source.innerHTML = startupLogoSvg.replace("aria-hidden", "data-source");
  const svg = source.querySelector("svg");
  if (!svg) return;
  logoTransform.value = svg.querySelector("g")?.getAttribute("transform") || logoTransform.value;
  logoPaths.value = Array.from(svg.querySelectorAll("path.stroke-path")).map((path) => ({ d: path.getAttribute("d") || "" }));
}

onMounted(async () => {
  schedule(9500, () => { if (show.value) { show.value = false; finish(); } });
  for (let n = 1; n <= 14; n++) schedule(240 + n * 235, () => { litCount.value = n; });
  schedule(1500, () => { statusText.value = "数字员工就位"; });
  schedule(3350, () => { statusText.value = "工作区准备完毕"; dotsLabel.value = "数字员工准备到位"; });
  await nextTick();
  if (style) { style.textContent = startupSplashStyles; document.head.appendChild(style); }
  prepareLogo();
  await new Promise<void>((resolve) => window.setTimeout(resolve, 100));
  if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) { lit.value = true; schedule(4200, startMorph); return; }

  const origin = document.querySelector<HTMLElement>(".ss-logo-origin");
  const logoSvg = origin?.querySelector<SVGSVGElement>(".logo-svg");
  const png = origin?.querySelector<HTMLImageElement>(".brand-logo");
  const strokePaths = Array.from(origin?.querySelectorAll<SVGGeometryElement>(".stroke-path") || []);
  if (!origin || !logoSvg || !png || strokePaths.length === 0) { lit.value = true; schedule(4200, startMorph); return; }

  const lengths = strokePaths.map((path) => (typeof path.getTotalLength === "function" ? path.getTotalLength() : 1));
  const total = lengths.reduce((sum, length) => sum + length, 0) || 1;
  const average = total / strokePaths.length;
  const base = getCssNumber("--t-draw", 620);
  const pause = Math.max(90, Math.round(getCssNumber("--t-draw-gap", 90) * 1.2));
  const fillDuration = getCssNumber("--t-draw-fill", 260);
  const fillGap = getCssNumber("--t-draw-fill-gap", 110);
  const outlineHold = getCssNumber("--t-draw-hold", 260);
  const steps: Array<{ element: SVGGeometryElement; duration: number; delay: number }> = [];
  let cursor = 0;
  let strokeEnd = 0;
  strokePaths.forEach((element, index) => {
    const duration = Math.max(420, Math.min(1050, Math.round(base * 1.3 * (lengths[index] / average))));
    const delay = Math.round(cursor);
    cursor = delay + duration * 0.82 + pause;
    strokeEnd = Math.max(strokeEnd, delay + duration);
    steps.push({ element, duration, delay });
  });
  let fillCursor = strokeEnd + outlineHold;
  let allEnd = fillCursor;
  const fills: Array<{ element: SVGGeometryElement; delay: number }> = [];
  strokePaths.forEach((element) => {
    const delay = Math.round(fillCursor);
    fillCursor = delay + fillGap + fillDuration * 0.3;
    allEnd = Math.max(allEnd, delay + fillDuration);
    fills.push({ element, delay });
  });
  for (const step of steps) {
    step.element.style.strokeDasharray = "1";
    step.element.style.strokeDashoffset = "1";
    step.element.style.fillOpacity = "0";
    step.element.style.strokeOpacity = "1";
    step.element.animate([{ strokeDashoffset: 1 }, { strokeDashoffset: 0 }], { duration: step.duration, delay: step.delay, easing: "cubic-bezier(.45,.05,.55,.95)", fill: "forwards" });
  }
  for (const fill of fills) {
    fill.element.animate([{ fillOpacity: 0 }, { fillOpacity: 1 }], { duration: fillDuration, delay: fill.delay, easing: "cubic-bezier(.16,1,.3,1)", fill: "forwards" });
    fill.element.animate([{ strokeOpacity: 1 }, { strokeOpacity: 0 }], { duration: fillDuration, delay: fill.delay, easing: "ease-out", fill: "forwards" });
  }
  schedule(220, () => { lit.value = true; });
  schedule(allEnd + 80, () => { logoSvg.classList.add("done"); logoSvg.classList.add("glow"); png.classList.add("visible"); });
  schedule(4200, startMorph);
});

function startMorph(): void {
  if (leaving.value || morphing.value) return;
  morphing.value = true;
  const source = document.querySelector<HTMLElement>(".ss-logo-origin");
  const sourcePng = source?.querySelector<HTMLElement>(".brand-logo");
  if (!source || !sourcePng) { show.value = false; finish(); return; }
  const target = document.querySelector<HTMLElement>(".login-logo-slot");
  const rect = sourcePng.getBoundingClientRect();
  const targetRect = target?.getBoundingClientRect() || rect;
  const morph = source.cloneNode(true) as HTMLElement;
  morph.classList.add("zxql-startup-morph-layer");
  morph.style.position = "fixed";
  morph.style.left = `${targetRect.left}px`;
  morph.style.top = `${targetRect.top}px`;
  morph.style.width = `${targetRect.width}px`;
  morph.style.height = `${targetRect.height}px`;
  morph.style.zIndex = "10000";
  morph.style.pointerEvents = "none";
  morph.style.transformOrigin = "top left";
  const scaleX = rect.width / targetRect.width || 1;
  const scaleY = rect.height / targetRect.height || 1;
  const from = `translate(${rect.left - targetRect.left}px, ${rect.top - targetRect.top}px) scale(${scaleX}, ${scaleY})`;
  morph.style.transform = from;
  document.body.appendChild(morph);
  animation = morph.animate([{ transform: from }, { transform: "translate(0px, 0px) scale(1, 1)" }], { duration: getCssNumber("--t-shrink", 860), easing: "cubic-bezier(.65,0,.35,1)", fill: "forwards" });
  animation.finished.then(() => { morph.remove(); leaving.value = true; show.value = false; }).catch(() => { morph.remove(); leaving.value = true; show.value = false; });
}

onBeforeUnmount(() => { for (const timer of timers) window.clearTimeout(timer); timers.clear(); animation?.cancel(); style?.remove(); });
</script>

<style scoped>
.ss-root { position: fixed; inset: 0; z-index: 9999; pointer-events: none; }
.ss-logo-slot { position: relative; pointer-events: none; }
.ss-logo-slot.hidden { visibility: hidden; }
.ss-logo-origin { position: relative; height: 120px; }
.ss-fade-leave-active { transition: opacity 180ms cubic-bezier(.16,1,.3,1); }
.ss-fade-leave-to { opacity: 0; }
</style>
