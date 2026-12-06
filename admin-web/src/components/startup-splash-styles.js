export const startupSplashStyles = `
/* ============================================================
   智享全链 · 启动登录整合页（Splash → Gate → Login/Register）
   基于 Coze 三态页升级：
   · logo 两阶段动画：① 全笔画描边生长+轮廓停顿 ② 逐笔填充成蓝色实体 → 渐变紫光沿笔画内部逐笔流动
   · 启动→登录：Logo 与标题收缩回归过渡；登录页无外框，字体直呈画布；输入框独立原设计
   · 令牌化动效 + WAAPI 合成线程 + 三档降级
   · 多层光晕 / 噪点 / 14 位数字员工
   ============================================================ */
*,*::before,*::after{margin:0;padding:0;box-sizing:border-box}
:root{
  --brand-50:#eef2ff;
  --brand-400:#818cf8;--brand-600:#4f46e5;--brand-700:#4338ca;
  --gray-50:#fafafa;--gray-100:#f5f5f5;--gray-200:#e5e5e5;--gray-300:#d4d4d4;
  --gray-400:#a3a3a3;--gray-500:#737373;--gray-600:#525252;--gray-700:#404040;
  --gray-800:#262626;--gray-900:#171717;--violet-500:#8b5cf6;
  --red-400:#f87171;--red-500:#ef4444;--green-500:#22c55e;
  /* 动效令牌（唯一真值） */
  --t-enter:280ms;--t-stagger:35ms;--t-fade:180ms;--t-switch:280ms;--t-shrink:860ms;
  --t-micro:120ms;--t-fast:80ms;--t-slow:450ms;--t-bg:400ms;--t-shake:150ms;--t-shine:2200ms;
  --t-draw:620ms;--t-draw-gap:90ms;--t-draw-fill:260ms;--t-draw-fill-gap:110ms;--t-draw-hold:260ms;
  --spring:cubic-bezier(.34,1.56,.64,1);
  --ease-out:cubic-bezier(.16,1,.3,1);--ease-in-out:cubic-bezier(.65,0,.35,1);
  --glass-blur:36px;--glass-saturate:220%;
  /* 工作台对齐：侧栏 224px，前景内容中心右移 112px，与工作台主内容区一致 */
}
html,body{width:100%;height:100%;overflow:hidden;
  font-family:-apple-system,BlinkMacSystemFont,"Segoe UI","PingFang SC","Hiragino Sans GB","Microsoft YaHei",sans-serif;
  background:var(--gray-50);color:var(--gray-900);
  -webkit-font-smoothing:antialiased;-moz-osx-font-smoothing:grayscale}
button,input{font-family:inherit}

/* ── 背景层：浅紫渐变 + 四层光晕漂移 ── */
.splash-bg{position:fixed;inset:0;z-index:0;
  background:
    radial-gradient(120% 80% at 58% 8%,rgba(255,255,255,.92) 0%,rgba(255,255,255,0) 46%),
    radial-gradient(100% 70% at 42% 100%,rgba(239,236,255,.75) 0%,rgba(255,255,255,0) 52%),
    linear-gradient(168deg,#fbfbfe 0%,#f5f4ff 24%,#f0efff 46%,#f6f4ff 66%,#fcfcfe 100%);
  opacity:0;transition:opacity 280ms var(--ease-out)}
.splash-bg.visible{opacity:1}
/* 中心柔光：随 logo 呼吸，凸显视觉重心 */
.splash-bg .core-glow{position:absolute;top:42%;left:58%;width:760px;height:560px;transform:translate(-50%,-50%);
  background:radial-gradient(ellipse at center,rgba(129,140,248,.10),rgba(167,139,250,.05) 42%,transparent 72%);
  filter:blur(6px);opacity:0;animation:coreBreathe 8s var(--ease-in-out) infinite alternate}
.splash-bg.visible .core-glow{opacity:1}
@keyframes coreBreathe{0%{opacity:.55;transform:translate(-50%,-50%) scale(.94)}100%{opacity:1;transform:translate(-50%,-50%) scale(1.06)}}
.splash-bg::before,.splash-bg::after,.bg-glow-3,.bg-glow-4{content:'';position:absolute;border-radius:50%;opacity:0;transition:opacity var(--t-bg) var(--ease-out)}
.splash-bg::before{top:15%;left:50%;width:720px;height:720px;transform:translate(-50%,-40%);
  background:radial-gradient(ellipse at center,rgba(79,70,229,.10),rgba(79,70,229,.05) 30%,rgba(79,70,229,.02) 55%,transparent 75%);
  animation:bgDrift1 75s ease-in-out infinite}
.splash-bg.visible::before{opacity:1}
.splash-bg::after{top:30%;left:58%;width:560px;height:560px;transform:translate(-50%,-30%);
  background:radial-gradient(ellipse at center,rgba(139,92,246,.07),rgba(167,139,250,.04) 35%,rgba(196,181,253,.02) 60%,transparent 75%);
  transition-delay:80ms;animation:bgDrift2 85s ease-in-out infinite}
.splash-bg.visible::after{opacity:1}
.bg-glow-3{top:58%;left:38%;width:440px;height:440px;transform:translate(-50%,-50%);
  background:radial-gradient(ellipse at center,rgba(99,102,241,.06),rgba(79,70,229,.03) 40%,transparent 80%);
  transition-delay:140ms;animation:bgDrift3 65s ease-in-out infinite}
.splash-bg.visible .bg-glow-3{opacity:1}
.bg-glow-4{top:10%;left:72%;width:320px;height:320px;transform:translate(-50%,-50%);
  background:radial-gradient(ellipse at center,rgba(196,181,253,.05),rgba(167,139,250,.02) 50%,transparent 75%);
  transition-delay:200ms;animation:bgDrift4 90s ease-in-out infinite}
.splash-bg.visible .bg-glow-4{opacity:1}
@keyframes bgDrift1{0%,100%{transform:translate(-50%,-40%) scale(1) rotate(0)}33%{transform:translate(-47%,-43%) scale(1.06) rotate(2deg)}66%{transform:translate(-53%,-37%) scale(.94) rotate(-1.5deg)}}
@keyframes bgDrift2{0%,100%{transform:translate(-50%,-30%) scale(1) rotate(0)}40%{transform:translate(-53%,-27%) scale(1.08) rotate(-2.5deg)}70%{transform:translate(-47%,-33%) scale(.95) rotate(1.5deg)}}
@keyframes bgDrift3{0%,100%{transform:translate(-50%,-50%) scale(1)}50%{transform:translate(-46%,-54%) scale(1.1)}}
@keyframes bgDrift4{0%,100%{transform:translate(-50%,-50%) scale(1) rotate(0)}35%{transform:translate(-54%,-46%) scale(1.07) rotate(3deg)}65%{transform:translate(-46%,-54%) scale(.93) rotate(-2deg)}}

/* ── 噪点层 ── */
.splash-noise{position:fixed;inset:0;z-index:1;pointer-events:none;opacity:0;transition:opacity 300ms var(--ease-out)}
.splash-noise.visible{opacity:.05}
.splash-noise svg{width:100%;height:100%}

/* ── 浮动粒子（14颗，克制）── */
.splash-particles{position:fixed;inset:0;z-index:2;pointer-events:none;overflow:hidden}
.particle{position:absolute;border-radius:50%;opacity:0}
.splash-particles.active .particle{animation:particleFloat var(--pd,8s) var(--ease-in-out) infinite alternate,particleBreathe var(--pb,3s) ease-in-out infinite alternate}
@keyframes particleFloat{0%{opacity:0;transform:translateY(0) translateX(0)}15%{opacity:.6}50%{transform:translateY(-18px) translateX(8px);opacity:.9}85%{opacity:.6}100%{opacity:0;transform:translateY(-32px) translateX(-6px)}}
@keyframes particleBreathe{0%{opacity:1}100%{opacity:.35}}

/* ── 主容器 ── */
.splash-container{position:relative;z-index:10;width:100%;height:100%;display:flex;flex-direction:column;align-items:center;justify-content:center}

/* ── Logo 光影系统：透明 logo + 深紫阴影沿笔画内部逐笔流动（multiply 内阴影，无外发光） ── */
/* 唯一 logo 尺寸源：--logo-h 一处驱动 stage/描边/实体/流光四层，收缩时整体 FLIP 不变形 */
.brand-logo-wrap{--logo-h:120px;position:relative;width:auto;height:var(--logo-h);margin-bottom:24px;
  transform:translateY(0);animation:logoBreath 4s var(--ease-in-out) infinite alternate}
.brand-logo-wrap.breath-active{animation:logoBreath 4s var(--ease-in-out) infinite alternate,logoFloat 7s ease-in-out infinite}
.logo-stage{position:relative;height:var(--logo-h,120px);display:inline-flex;align-items:center;justify-content:center;line-height:0}
/* 描边层：矢量路径按笔画生长 */
.logo-svg{position:absolute;top:0;left:0;width:100%;height:100%;overflow:visible;z-index:1;opacity:1;
  pointer-events:none;transform-origin:center center;transition:opacity var(--t-fade) var(--ease-out)}
.logo-svg.done{opacity:0}
.stroke-path{stroke-dasharray:1;stroke-dashoffset:1;fill:#22289a;fill-opacity:0}
/* 实体层：透明 logo 本体（深蓝原色，无白底），描边完成后淡入 */
.brand-logo{height:100%;width:auto;display:block;object-fit:contain;background:transparent;
  filter:drop-shadow(0 6px 18px rgba(34,40,156,.18));
  opacity:0;transform:scale(.96);transition:opacity var(--t-enter) var(--ease-out),transform var(--t-enter) var(--ease-out)}
.brand-logo.visible{opacity:1;transform:scale(1)}
/* 光晕：双层柔光，随呼吸脉动 */
.logo-halo{position:absolute;top:50%;left:50%;width:300px;height:210px;transform:translate(-50%,-50%);
  background:radial-gradient(ellipse at center,rgba(79,70,229,.16),rgba(139,92,246,.08) 42%,rgba(167,139,250,.03) 62%,transparent 74%);
  border-radius:50%;opacity:0;pointer-events:none;z-index:0;filter:blur(2px);
  transition:opacity var(--t-enter) var(--ease-out)}
.logo-halo::after{content:'';position:absolute;top:50%;left:50%;width:150px;height:110px;transform:translate(-50%,-50%);
  background:radial-gradient(ellipse at center,rgba(255,255,255,.7),transparent 70%)}
/* 光晕静态呈现，不做呼吸脉动（脉动会被感知为 logo 一直闪） */
.brand-logo-wrap.lit .logo-halo{opacity:1;animation:none}
/* 液态流层：光带沿笔画【内部】流动（内路径）——加宽光带填满笔画，再用 clipPath 裁进笔画填充形状内，
   整组加 blur 柔化裁剪硬边；光带为比本体稍亮的深蓝，一点淡紫阴影跟随，首尾渐隐无硬截断、无扫光无白光 */
.flow-svg{position:absolute;top:0;left:0;width:100%;height:100%;overflow:visible;z-index:3;
  pointer-events:none;opacity:0;transition:opacity var(--t-fade) var(--ease-out)}
.flow-svg.active{opacity:1}
/* 裁剪组：clipPath 把光带锁进笔画内部后，对整组加模糊 → 裁剪硬边被羽化，流动柔和自然 */
.flow-clip-g{filter:blur(13px)}
/* 流动光带：宽度覆盖整个笔画（860 原始单位），裁进内部后只显笔画内部分；深蓝渐变首尾透明 */
.flow-path{fill:none;stroke:url(#zxql-startup-flow-grad);stroke-width:860;stroke-linecap:round;stroke-linejoin:round;
  stroke-dasharray:.52 .48;stroke-dashoffset:1;
  filter:drop-shadow(0 0 2px rgba(139,92,246,.35))}
@keyframes logoBreath{0%{transform:translateY(3px)}100%{transform:translateY(-3px)}}
@keyframes logoFloat{0%,100%{transform:translateX(0)}50%{transform:translateX(2px)}}

/* ── 品牌字标 ── */
.brand-title-wrap{position:relative}
/* 标题逐字：从 logo 中心向下飞出落位（JS 拆字，水平偏移=各字到标题中心的距离） */
.brand-title .t-ch{display:inline-block;opacity:0;transform:translate(var(--fx,0px),-46px) scale(.4) rotate(var(--rs,-540deg));
  background-image:
    linear-gradient(105deg,transparent 20%,rgba(139,92,246,.62) 40%,rgba(196,181,253,.85) 50%,rgba(139,92,246,.62) 60%,transparent 80%),
    linear-gradient(180deg,#6366f1 0%,#4f46e5 52%,#3730a3 100%);
  background-size:300% 100%,100% 100%;
  background-position:125% 0,0 0;background-repeat:no-repeat;
  -webkit-background-clip:text;background-clip:text;color:transparent;
  filter:drop-shadow(0 2px 6px rgba(79,70,229,.35));
  animation:titleInkFlow 2.4s linear calc(var(--gi,0)*-.6s) infinite;
  transition:opacity var(--t-slow) var(--ease-out),transform 720ms var(--ease-out)}
.brand-title-wrap.visible .brand-title .t-ch{opacity:1;transform:translate(0,0) scale(1) rotate(0deg)}
.brand-title{font-size:40px;font-weight:700;letter-spacing:.08em;user-select:none;
  background:linear-gradient(180deg,#262640 0%,#1b1b33 60%,#2d2d4f 100%);
  -webkit-background-clip:text;background-clip:text;color:transparent}
/* 启动页字标：渐变紫沿笔画内部持续循环流动。首/尾光带完全离开字形（125%→-25%），回绕处无跳变 */
@keyframes titleInkFlow{0%{background-position:125% 0,0 0}100%{background-position:-25% 0,0 0}}

/* ── 副标 ── */
.brand-subtitle{margin-top:60px;font-size:14px;font-weight:400;color:var(--gray-600);letter-spacing:.12em;
  opacity:0;transform:translateY(10px);transition:opacity var(--t-enter) var(--ease-out),transform var(--t-enter) var(--spring)}
.brand-subtitle.visible{opacity:1;transform:translateY(0)}
.brand-subtitle .dot-sep{display:inline-block;width:3px;height:3px;background:var(--gray-300);border-radius:50%;margin:0 10px;vertical-align:middle;position:relative;top:-1px}

/* ── 14 数字员工 + 磨砂面板 ── */
.agent-dots-wrap{margin-top:18px;position:relative;opacity:0;transform:translateY(14px);
  transition:opacity var(--t-enter) var(--ease-out),transform var(--t-enter) var(--spring)}
.agent-dots-wrap.visible{opacity:1;transform:translateY(0)}
.agent-dots{display:flex;align-items:center;justify-content:center;gap:10px;position:relative}
/* 圆点列本身即进度：逐点点亮，不另设横向进度条 */
.agent-dot{width:12px;height:12px;border-radius:50%;background:rgba(15,23,42,.07);position:relative;
  transition:background var(--t-micro) var(--ease-out),box-shadow var(--t-micro) var(--ease-out),transform var(--t-micro) var(--spring)}
.agent-dot.lit{background:linear-gradient(145deg,#8b93ff,var(--brand-600) 55%,#4338ca);
  box-shadow:inset 0 1px 1px rgba(255,255,255,.55),0 0 10px rgba(79,70,229,.45),0 0 3px rgba(79,70,229,.3);transform:scale(1.18)}
.agent-dot.lit.violet{background:linear-gradient(145deg,#c4b5fd,var(--violet-500) 55%,#7c3aed);
  box-shadow:inset 0 1px 1px rgba(255,255,255,.55),0 0 10px rgba(139,92,246,.45),0 0 3px rgba(139,92,246,.3)}
.agent-dot.lit::after{content:'';position:absolute;inset:-3px;border-radius:50%;
  background:radial-gradient(circle at center,rgba(79,70,229,.12),transparent 70%);animation:dotBreathe 2s var(--ease-in-out) infinite}
.agent-dot.lit.violet::after{background:radial-gradient(circle at center,rgba(139,92,246,.12),transparent 70%)}
@keyframes dotBreathe{0%{opacity:.4;transform:scale(1)}50%{opacity:1;transform:scale(1.4)}100%{opacity:.4;transform:scale(1)}}
.agent-dots.dots-float .agent-dot.lit{animation:dotFloat var(--float-dur,3s) var(--ease-in-out) infinite alternate;animation-delay:var(--float-delay,0ms)}
.agent-dot.lit:nth-child(1){--float-delay:0ms;--float-dur:2.8s}.agent-dot.lit:nth-child(2){--float-delay:120ms;--float-dur:3.1s}
.agent-dot.lit:nth-child(3){--float-delay:240ms;--float-dur:2.6s}.agent-dot.lit:nth-child(4){--float-delay:360ms;--float-dur:3.3s}
.agent-dot.lit:nth-child(5){--float-delay:480ms;--float-dur:2.9s}.agent-dot.lit:nth-child(6){--float-delay:600ms;--float-dur:3.5s}
.agent-dot.lit:nth-child(7){--float-delay:720ms;--float-dur:2.7s}.agent-dot.lit:nth-child(8){--float-delay:840ms;--float-dur:3.2s}
.agent-dot.lit:nth-child(9){--float-delay:960ms;--float-dur:3s}.agent-dot.lit:nth-child(10){--float-delay:1080ms;--float-dur:2.5s}
.agent-dot.lit:nth-child(11){--float-delay:1200ms;--float-dur:3.4s}.agent-dot.lit:nth-child(12){--float-delay:1320ms;--float-dur:2.8s}
.agent-dot.lit:nth-child(13){--float-delay:1440ms;--float-dur:3.1s}.agent-dot.lit:nth-child(14){--float-delay:1560ms;--float-dur:2.6s}
@keyframes dotFloat{0%{transform:scale(1.18) translateY(0)}100%{transform:scale(1.18) translateY(-2.5px)}}
.agent-dot .dot-tip{position:absolute;bottom:calc(100% + 8px);left:50%;transform:translateX(-50%) translateY(4px);white-space:nowrap;
  font-size:11px;font-weight:500;color:var(--gray-700);background:rgba(255,255,255,.88);backdrop-filter:blur(16px) saturate(180%);
  padding:4px 10px;border-radius:8px;box-shadow:inset 0 1px 0 rgba(255,255,255,.60),0 2px 8px rgba(0,0,0,.06);opacity:0;pointer-events:none;
  transition:opacity var(--t-fast) var(--ease-out),transform var(--t-fast) var(--spring)}
.agent-dot:hover .dot-tip{opacity:1;transform:translateX(-50%) translateY(0)}
.agent-dots.all-lit{animation:dotsGlow 700ms var(--ease-out) 1}
@keyframes dotsGlow{0%{filter:brightness(1)}45%{filter:brightness(1.38)}100%{filter:brightness(1)}}
.agent-dots-label{text-align:center;margin-top:10px;font-size:12px;font-weight:500;color:var(--gray-500);letter-spacing:.02em;
  font-variant-numeric:tabular-nums;transition:color var(--t-micro) var(--ease-out)}

/* ── 状态文案 ── */
.status-text{margin-top:26px;font-size:13px;font-weight:500;color:var(--gray-400);letter-spacing:.02em;
  height:22px;line-height:22px;text-align:center;opacity:0;transition:opacity var(--t-fade) var(--ease-out)}
.status-text.visible{opacity:1}
.status-text span{display:inline-block;transition:opacity var(--t-switch) var(--ease-out),transform var(--t-switch) var(--spring)}
.status-text span.switching{opacity:0;transform:translateY(-8px)}
.status-text::before{content:'';display:inline-block;width:5px;height:5px;border-radius:50%;background:var(--brand-400);
  margin-right:8px;vertical-align:middle;position:relative;top:-1px;animation:statusDotPulse 1.2s var(--ease-in-out) infinite}
@keyframes statusDotPulse{0%{opacity:.3;transform:scale(.8)}50%{opacity:1;transform:scale(1.2)}100%{opacity:.3;transform:scale(.8)}}
.status-text.ready::before{background:var(--green-500);animation:none;opacity:1}

/* ── 就绪分流态 ── */
.ready-area{position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;opacity:0;
  transform:scale(.88) translateY(18px);pointer-events:none;
  transition:opacity var(--t-enter) var(--ease-out),transform var(--t-enter) var(--spring)}
.ready-area.visible{opacity:1;transform:scale(1) translateY(0);pointer-events:auto}
.ready-panel{display:flex;flex-direction:column;align-items:center;gap:10px;padding:32px 48px;border-radius:24px;
  background:rgba(255,255,255,.65);backdrop-filter:blur(var(--glass-blur)) saturate(var(--glass-saturate));
  -webkit-backdrop-filter:blur(var(--glass-blur)) saturate(var(--glass-saturate));
  box-shadow:inset 0 1px 0 rgba(255,255,255,.72),0 2px 8px rgba(79,70,229,.04),0 8px 40px rgba(79,70,229,.08);
  position:relative}
.ready-panel::before{content:'';position:absolute;inset:0;border-radius:inherit;border:1px solid rgba(255,255,255,.45);pointer-events:none}
.ready-brand{font-size:13px;font-weight:600;color:var(--brand-600);letter-spacing:.06em;margin-bottom:2px}
.ready-divider{width:48px;height:1px;background:linear-gradient(90deg,transparent,var(--gray-200) 30%,var(--gray-200) 70%,transparent)}
.ready-sub{font-size:13px;font-weight:400;color:var(--gray-400);opacity:0;transform:translateY(6px);
  transition:opacity var(--t-enter) var(--ease-out) 200ms,transform var(--t-enter) var(--spring) 200ms}
.ready-area.visible .ready-sub{opacity:1;transform:translateY(0)}
.ready-spinner{width:18px;height:18px;border:2px solid var(--gray-200);border-top-color:var(--brand-600);border-radius:50%;animation:readySpin .8s linear infinite}
@keyframes readySpin{to{transform:rotate(360deg)}}

/* ── 隐藏动画阶段 ── */
.zxql-startup-splash{position:fixed;inset:0;z-index:9999;pointer-events:none;overflow:hidden}
.zxql-startup-splash .logo-stage{display:none}
.anim-phase{display:flex;flex-direction:column;align-items:center;transition:opacity var(--t-fade) var(--ease-out),transform var(--t-fade) var(--ease-out)}
.anim-phase.hidden{opacity:0!important;transform:translateY(-10px) scale(.98);pointer-events:none}

/* ── 启动→登录 唯一 Logo 连续收缩过渡 ── */
.morph-layer{position:fixed;inset:0;z-index:60;pointer-events:none}
.morph-box{position:fixed;transform-origin:top left;will-change:transform}
/* 飞行层 logo 内是完整 .logo-stage（含流光），沿用真身样式，不覆盖 .brand-logo */
.morph-title-box{display:flex;align-items:center;justify-content:center}
.morph-title{font-size:40px;font-weight:700;letter-spacing:.08em;white-space:nowrap;user-select:none;
  background:linear-gradient(180deg,#262640 0%,#1b1b33 60%,#2d2d4f 100%);
  -webkit-background-clip:text;background-clip:text;color:transparent}
@media(max-width:720px){.morph-title{font-size:30px}}
/* 起飞瞬间：启动页 logo/标题立即隐藏（visibility 不可过渡），由飞行层无缝接管，杜绝重影 */
.anim-phase.morphing .brand-logo-wrap,
.anim-phase.morphing .brand-title-wrap{visibility:hidden}
/* 测量登录目标位置：完全复刻 visible 终态（scale(1) translateY(0)），仅隐藏可见性；
   切勿用 transform:none —— 那会让居中布局中心偏移 12px，导致飞行落点与真身错位跳闪 */
.login-card-wrap.morph-measure{opacity:0!important;transform:scale(1) translateY(0)!important;transition:none!important}
.login-card-wrap.morph-measure .login-brand{transform:none!important}
.login-card-wrap.morph-measure .login-brand-name .t-lch{opacity:1!important;transform:none!important;transition:none!important;animation:none!important}
.login-card-wrap.morph-measure .login-logo-slot{animation:none!important;transform:none!important}
/* 飞行期间：登录页品牌区与表单全部隐藏，全程只保留飞行层一个 logo + 一个标题（杜绝叠字/重影） */
.login-card-wrap.morph-flight .login-brand,
.login-card-wrap.morph-flight .auth-view{visibility:hidden;opacity:0}
/* 落地后：仅定格品牌区终态（无翻滚/呼吸/流光重置），与飞行层像素级重合；表单动画不受影响
   注意：只作用于 active-view，绝不覆盖 hidden-view 的隐藏态，否则登录/注册两表单会叠加 */
.login-card-wrap.morph-land .auth-view.active-view{opacity:1;transition:opacity var(--t-enter) var(--ease-out)}
.login-card-wrap.morph-land .login-brand{opacity:1!important;transform:none!important;transition:none!important}
/* 落地只定格位置与入场位移，不禁用字标流光与 logo 呼吸 —— 动画持续运行 */
.login-card-wrap.morph-land .login-brand-name .t-lch{opacity:1!important;transform:none!important;transition:none!important}
/* 落地后 logo 呼吸动画必须继续运行：切勿对 .login-logo-slot 加 transform:none!important，
   否则 !important 会覆盖 loginLogoBreath 的 translateY，动画虽在跑但视觉静止 */

/* ── 底部水印 ── */
.splash-footer{position:fixed;bottom:20px;left:50%;transform:translateX(-50%);z-index:11;
  font-size:11px;font-weight:400;color:var(--gray-300);letter-spacing:.04em;opacity:0;
  transition:opacity 500ms var(--ease-out) 600ms;user-select:none}
.splash-footer.visible{opacity:1}

/* ── 登录卡片 ── */
.login-card-wrap{position:absolute;z-index:20;display:flex;align-items:center;justify-content:center;
  width:100%;height:100%;pointer-events:none;opacity:0;transform:scale(.92) translateY(16px);
  transition:opacity var(--t-switch) var(--ease-out),transform var(--t-switch) var(--spring)}
.login-card-wrap.visible{opacity:1;transform:scale(1) translateY(0);pointer-events:auto}
/* 无外框：字体与控件直接展现在画布上 */
.login-card{position:relative;width:400px;max-width:calc(100vw - 48px);padding:12px 24px 16px;border-radius:0;
  background:transparent;box-shadow:none}
.login-brand{display:flex;flex-direction:column;align-items:center;gap:22px;margin-bottom:28px}
/* 唯一 logo 槽位：启动页真实 logo 收缩飞入此槽，四层同高、无第二套 logo */
.login-logo-slot{--logo-h:76px;position:relative;display:inline-flex;align-items:center;justify-content:center;
  width:108px;height:var(--logo-h);line-height:0;
  animation:loginLogoBreath 4.2s ease-in-out infinite alternate}
.login-logo-slot .logo-stage{height:var(--logo-h)}
@keyframes loginLogoBreath{0%{transform:translateY(2px)}100%{transform:translateY(-2px)}}
.login-brand-name{font-size:23px;font-weight:800;letter-spacing:.22em;position:relative;left:.11em;user-select:none}
/* 登录页四字：品牌蓝主体 + 紫色内阴影光带在字内流动（每字相位错开），翻滚飞出落定 */
.login-brand-name .t-lch{display:inline-block;opacity:0;transform:translate(var(--fx,0px),-40px) scale(.4) rotate(var(--rs,-540deg));
  background-image:
    linear-gradient(105deg,transparent 18%,rgba(139,92,246,.60) 42%,rgba(196,181,253,.78) 50%,rgba(139,92,246,.60) 58%,transparent 82%),
    linear-gradient(180deg,#6366f1 0%,#4f46e5 52%,#3730a3 100%);
  background-size:320% 100%,100% 100%;
  background-position:0 0,0 0;background-repeat:no-repeat;
  -webkit-background-clip:text;background-clip:text;color:transparent;
  filter:drop-shadow(0 2px 6px rgba(79,70,229,.35));
  animation:lchFlow 3.4s var(--ease-in-out) calc(var(--gi,0)*-.85s) infinite;
  transition:opacity var(--t-slow) var(--ease-out),transform 720ms var(--spring)}
.login-card-wrap.visible .login-brand-name .t-lch{opacity:1;transform:translate(0,0) scale(1) rotate(0deg)}
/* 登录字标流光持续循环，不再定格；落地时飞行层渐隐交接，流光无缝延续 */
@keyframes lchFlow{0%{background-position:112% 0,0 0}100%{background-position:-88% 0,0 0}}
/* 飞行层直接复用登录页终态样式：字重/字距/渐变/阴影完全一致，落地零样式跳变 */
/* 关键：飞行层定位框已取自真身 rect（含 left:.11em 补偿），此处不可再加 left，否则偏移叠加两次 → 落地重影 */
.morph-title{font-size:23px;font-weight:800;letter-spacing:.22em;position:relative;left:0;white-space:nowrap;user-select:none;
  background-image:linear-gradient(180deg,#6366f1 0%,#4f46e5 52%,#3730a3 100%);
  -webkit-background-clip:text;background-clip:text;color:transparent}
.morph-logo .brand-logo{filter:drop-shadow(0 4px 12px rgba(34,40,156,.18))}
.login-brand-line{width:72px;height:2px;border-radius:2px;opacity:.9;
  background:linear-gradient(90deg,transparent,var(--brand-400) 30%,var(--brand-600) 50%,var(--brand-400) 70%,transparent)}
.login-title,.register-title{font-size:24px;font-weight:700;color:var(--gray-900);text-align:center;letter-spacing:.02em;margin-bottom:28px}
.register-title{margin-bottom:6px}
.register-subtitle{font-size:13px;font-weight:400;color:var(--gray-400);text-align:center;margin-bottom:24px;letter-spacing:.01em}
.login-form{display:flex;flex-direction:column;gap:18px}
.input-group{position:relative;display:flex;flex-direction:column;gap:6px}
.input-label{font-size:13px;font-weight:500;color:var(--gray-600);letter-spacing:.01em}
.input-field{width:100%;height:44px;padding:0 14px;font-size:15px;font-weight:400;color:var(--gray-800);
  background:rgba(255,255,255,.70);border:1.5px solid var(--gray-200);border-radius:12px;outline:none;
  transition:border-color var(--t-micro) var(--ease-out),box-shadow var(--t-micro) var(--ease-out),background var(--t-micro) var(--ease-out)}
.input-field::placeholder{color:var(--gray-400)}
.input-field:hover{border-color:var(--gray-300);background:rgba(255,255,255,.85)}
.input-field:focus{border-color:var(--brand-400);box-shadow:0 0 0 3px rgba(79,70,229,.10);background:rgba(255,255,255,.90)}
.input-field.has-error{border-color:var(--red-400);box-shadow:0 0 0 3px rgba(239,68,68,.08)}
.input-field.has-error:focus{border-color:var(--red-500);box-shadow:0 0 0 3px rgba(239,68,68,.12)}
.input-error{font-size:12px;color:var(--red-500);min-height:0;max-height:0;overflow:hidden;opacity:0;
  transition:min-height var(--t-micro) var(--ease-out),max-height var(--t-micro) var(--ease-out),opacity var(--t-fast) var(--ease-out)}
.input-error.visible{min-height:18px;max-height:24px;opacity:1}
@keyframes inputShake{0%{transform:translateX(0)}20%{transform:translateX(-6px)}40%{transform:translateX(5px)}60%{transform:translateX(-4px)}80%{transform:translateX(3px)}100%{transform:translateX(0)}}
.input-field.shake{animation:inputShake var(--t-shake) ease-in-out 1}
.login-btn-wrap{margin-top:8px;position:relative}
.login-btn{display:flex;align-items:center;justify-content:center;width:100%;height:46px;font-size:15px;font-weight:600;
  color:#fff;background:linear-gradient(135deg,var(--brand-600),var(--brand-700));border:none;border-radius:14px;cursor:pointer;
  letter-spacing:.03em;box-shadow:0 4px 16px rgba(79,70,229,.25),0 8px 32px rgba(79,70,229,.08),inset 0 1px 0 rgba(255,255,255,.15);
  transition:transform var(--t-micro) var(--spring),box-shadow var(--t-micro) var(--ease-out);
  user-select:none;-webkit-tap-highlight-color:transparent;position:relative;overflow:hidden}
.login-btn::before{content:'';position:absolute;top:0;left:-100%;width:50%;height:100%;
  background:linear-gradient(90deg,transparent,rgba(255,255,255,.12) 50%,transparent);transition:left 400ms var(--ease-in-out)}
.login-btn:hover::before{left:150%}
.login-btn:hover{box-shadow:0 6px 24px rgba(79,70,229,.32),0 12px 48px rgba(79,70,229,.10)}
.login-btn:active{transform:scale(.97);box-shadow:0 2px 8px rgba(79,70,229,.20)}
.login-btn:focus-visible{outline:2px solid var(--brand-400);outline-offset:3px}
.login-btn.loading{pointer-events:none;opacity:.85}
.login-btn.success{background:linear-gradient(135deg,var(--green-500),#16a34a);pointer-events:none}
.login-btn-text{display:inline-flex;align-items:center;gap:8px;transition:opacity var(--t-fast) var(--ease-out),transform var(--t-fast) var(--spring)}
.login-btn-text.hide{opacity:0;transform:scale(.9)}
.btn-arrow{display:inline-block;width:0;height:0;border-top:4px solid transparent;border-bottom:4px solid transparent;
  border-left:6px solid rgba(255,255,255,.75);margin-left:2px;transition:transform var(--t-micro) var(--spring)}
.login-btn:hover .btn-arrow{transform:translateX(3px)}
.btn-spinner{display:none;width:18px;height:18px;border:2px solid rgba(255,255,255,.30);border-top-color:#fff;border-radius:50%;animation:btnSpin .7s linear infinite}
.login-btn.loading .btn-spinner{display:block}
@keyframes btnSpin{to{transform:rotate(360deg)}}
.btn-check{display:none;width:20px;height:20px;position:relative}
.login-btn.success .btn-check{display:block}
.btn-check::after{content:'';position:absolute;top:50%;left:50%;width:8px;height:14px;
  transform:translate(-50%,-60%) rotate(45deg);border:2.5px solid #fff;border-top-color:transparent;border-left-color:transparent;
  animation:checkDraw 300ms var(--spring) 1 forwards}
@keyframes checkDraw{0%{opacity:0;transform:translate(-50%,-60%) rotate(45deg) scale(.3)}100%{opacity:1;transform:translate(-50%,-60%) rotate(45deg) scale(1)}}
.login-footer{margin-top:24px;display:flex;flex-direction:column;align-items:center;gap:10px}
.login-switch-wrap{margin-top:16px;text-align:center;font-size:13px;color:var(--gray-400)}
.login-switch-link{color:var(--brand-600);font-weight:500;cursor:pointer;background:none;border:none;font-size:13px;
  padding:2px 4px;border-radius:6px;transition:color var(--t-micro) var(--ease-out),background var(--t-micro) var(--ease-out)}
.login-switch-link:hover{color:var(--brand-700);background:var(--brand-50)}
.register-footer{margin-top:18px;display:flex;flex-direction:column;align-items:center;gap:8px}
.auth-view{transition:opacity var(--t-switch) var(--ease-out),transform var(--t-switch) var(--spring)}
.auth-view.hidden-view{opacity:0;transform:translateY(8px);pointer-events:none;position:absolute;inset:0}
.auth-view.active-view{opacity:1;transform:translateY(0);pointer-events:auto;position:relative}

/* ── Toast ── */
.toast{position:fixed;top:32px;left:50%;transform:translateX(-50%) translateY(-12px);z-index:1000;padding:10px 22px;
  font-size:13px;font-weight:500;color:var(--gray-700);background:rgba(255,255,255,.82);backdrop-filter:blur(20px) saturate(180%);
  border-radius:12px;box-shadow:inset 0 1px 0 rgba(255,255,255,.60),0 4px 20px rgba(0,0,0,.06);
  border:1px solid rgba(255,255,255,.40);opacity:0;pointer-events:none;
  transition:opacity var(--t-enter) var(--ease-out),transform var(--t-enter) var(--spring)}
.toast.visible{opacity:1;transform:translateX(-50%) translateY(0);pointer-events:auto}
.toast-icon{display:inline-block;margin-right:6px;vertical-align:middle;position:relative;top:-1px}
.login-card.success-transition{animation:cardSuccessScale 400ms var(--spring) 1 forwards}
@keyframes cardSuccessScale{0%{transform:scale(1);opacity:1}50%{transform:scale(1.02);opacity:1}100%{transform:scale(.98);opacity:0}}
*:focus-visible{outline:2px solid var(--brand-400);outline-offset:3px}

/* ── 动效仪表（可折叠）── */
#meter{position:fixed;right:14px;bottom:14px;z-index:200;width:216px;background:rgba(255,255,255,.94);backdrop-filter:blur(10px);
  border:1px solid var(--gray-200);border-radius:11px;color:var(--gray-600);font-size:10.5px;overflow:hidden;box-shadow:0 8px 26px rgba(16,24,40,.10)}
#meter .mh{display:flex;align-items:center;padding:8px 11px;cursor:pointer;justify-content:space-between;color:var(--gray-800);font-weight:600}
#meter .mh span{font-size:10px;color:var(--gray-400);font-weight:400}
#meter .mb{padding:0 11px 10px;display:grid;grid-template-columns:1fr 1fr;gap:6px 8px}
#meter.hide .mb{display:none}
#meter .mi{display:flex;justify-content:space-between;gap:6px}
#meter .mi b{color:var(--brand-600);font-weight:600;font-variant-numeric:tabular-nums}
#meter .mi b.bad{color:var(--red-500)}
#meter .mt{grid-column:1/-1;border-top:1px solid var(--gray-200);padding-top:7px;margin-top:2px;color:var(--gray-400);line-height:1.5}
#meter .mbtns{grid-column:1/-1;display:flex;gap:6px;margin-top:2px}
#meter .mbtns button{flex:1;border:1px solid var(--gray-200);border-radius:6px;color:var(--gray-600);padding:5px 0;font-size:10px;background:#fff;cursor:pointer}
#meter .mbtns button:hover{background:var(--gray-100)}

/* ── 精致化追加：副标逐字 / 卡片错峰 / 常态流光 / 按钮光环 / spinner 双圈 ── */
/* 描边发光上收：拆笔后每笔单独投影开销大，整组一次计算 */
/* 描边加载期：关闭 SVG 发光滤镜与笔尖光珠，杜绝笔画生长时的一闪一闪（描边本身干净呈现） */
.logo-svg{filter:none}
.pen-tip{display:none!important}
.zxql-startup-splash .logo-stage{visibility:hidden!important}
/* 描边完成后才启用柔和发光，与实体层淡入同步 */
.logo-svg.glow{filter:drop-shadow(0 0 4px rgba(99,102,241,.45)) drop-shadow(0 0 12px rgba(79,70,229,.20))}
/* 副标逐字浮现（JS 拆字后逐个过渡） */
.brand-subtitle .ch{display:inline-block;white-space:pre;opacity:0;transform:translateY(-10px);filter:blur(3px);
  transition:opacity var(--t-enter) var(--ease-out),transform var(--t-enter) var(--spring),filter var(--t-enter) var(--ease-out)}
.brand-subtitle .dot-sep{opacity:0;transform:translateY(-10px);filter:blur(3px);
  transition:opacity var(--t-enter) var(--ease-out),transform var(--t-enter) var(--spring),filter var(--t-enter) var(--ease-out)}
.brand-subtitle.visible .ch,.brand-subtitle.visible .dot-sep{opacity:1;transform:translateY(0);filter:blur(0)}
/* 登录卡片内容错峰进场 */
.login-card .st-el{opacity:0;transform:translateY(12px);
  transition:opacity var(--t-enter) var(--ease-out),transform var(--t-enter) var(--spring);transition-delay:var(--sd,0ms)}
/* 仅激活视图的错峰元素显示；隐藏视图（注册/登录切换）必须保持隐藏，杜绝两表单叠加 */
.login-card-wrap.visible .login-card .active-view .st-el,
.login-card-wrap.visible .login-card > .login-brand.st-el{opacity:1;transform:translateY(0)}
/* 登录按钮成功光环 */
.login-btn.success{animation:btnSuccessGlow 700ms var(--ease-out) 1}
@keyframes btnSuccessGlow{0%{box-shadow:0 4px 16px rgba(34,197,94,.30),0 0 0 0 rgba(34,197,94,.35)}
  100%{box-shadow:0 4px 16px rgba(34,197,94,.25),0 0 0 14px rgba(34,197,94,0)}}
/* 就绪 spinner 双圈反转 */
.ready-spinner{position:relative}
.ready-spinner::after{content:'';position:absolute;inset:3px;border:2px solid transparent;
  border-bottom-color:rgba(79,70,229,.35);border-radius:50%;animation:readySpin 1.1s linear infinite reverse}
/* 输入聚焦联动 label */
.input-label{transition:color var(--t-micro) var(--ease-out)}
.input-group:focus-within .input-label{color:var(--brand-600)}
/* 状态文案：上出下入，双向滑动更柔和 */
.status-text span.entering{transition:none!important;opacity:0!important;transform:translateY(8px)!important}
/* ── 进入 gate/login 后暂停装饰动画（省资源）── */
body.phase-gate .splash-particles.active .particle,
body.phase-gate .brand-logo-wrap,
body.phase-gate .logo-halo,
body.phase-gate .agent-dot.lit::after,
body.phase-gate .splash-bg::before,
body.phase-gate .splash-bg::after,
body.phase-gate .bg-glow-3,
body.phase-gate .bg-glow-4{animation-play-state:paused}

/* ── prefers-reduced-motion ── */
@media(prefers-reduced-motion:reduce){
  *,*::before,*::after{animation-duration:.01ms!important;animation-iteration-count:1!important;transition-duration:.01ms!important}
  .brand-logo{opacity:1!important}
  .logo-svg{display:none!important}
  .flow-svg{opacity:0!important}
  .splash-particles{display:none!important}
  .brand-subtitle .ch,.brand-subtitle .dot-sep,.brand-title .t-ch,.login-brand-name .t-lch{transition-delay:0ms!important}
  .login-card .st-el{transition-delay:0ms!important}
  
}
@media(max-width:720px){
  .brand-title{font-size:30px}.brand-subtitle{font-size:13px}
  .brand-logo-wrap{--logo-h:96px}
  .agent-dots{gap:7px}.agent-dot{width:10px;height:10px}
  #meter{width:180px;right:8px;bottom:8px}
}
`;
