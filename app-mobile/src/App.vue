<script setup lang="ts">
import { onLaunch, onShow, onHide } from '@dcloudio/uni-app'
import { checkAppUpdate } from '@/utils/update'
import { initGlobalMotion, installPageViewRuntime } from '@/motion'
import { initGlobalNumberInput } from '@/utils/number-input'
import { loadBusinessSettings } from '@/utils/business-settings'
import { useUserStore } from '@/stores/user'
import { applyUITheme } from '@/theme'
import {
  decideHybridLaunch,
  ensureHybridLaunchApproved,
  getHybridContext,
  isHybridRequested,
  presentHybridLaunchError,
} from '@/utils/hybrid-runtime'
// #ifdef H5
import { initH5PickerInteraction } from '@/utils/h5-picker'
// #endif

const userStore = useUserStore()

/** 客户通过分享链接打开单据页：无需登录，不触发登录跳转与更新弹窗 */
function isPublicShareRoute(): boolean {
  let publicShare = false
  // #ifdef H5
  try {
    const initialHash = (window as any).__ZX_INITIAL_HASH__ || ''
    const hash = `${window.location.hash || ''} ${initialHash}`
    publicShare = /pages\/sales\/share-preview(?:[?#\s]|$)/.test(hash)
  } catch {
    publicShare = false
  }
  // #endif
  return publicShare
}

onLaunch(async () => {
  const publicShare = isPublicShareRoute()
  const hybridRequested = isHybridRequested()
  // 混合启动校验：只有真实握手成功 + 原生会话已登录（getContext 含租户）才为 true；
  // 普通浏览器 hybridRequested=false，不 await，保持原同步启动顺序。
  const hybridApproved = hybridRequested ? await ensureHybridLaunchApproved() : false
  const hybridDecision = decideHybridLaunch(hybridRequested, hybridApproved)
  if (hybridDecision === 'safeError') {
    // 混合容器内握手失败/审批超时/原生未登录：不得 reLaunch 到无法调用接口的 H5 登录页
    // （request.ts 对未激活的混合请求 fail-closed，登录页请求会被拦），改为容器内安全错误态（可重试）。
    presentHybridLaunchError()
    return
  }
  // 主题中心：统一下发字号、卡片、按钮、输入框、导航等组件变量
  applyUITheme()
  // 启动检查更新（有新版本及时提示；客户分享页不打断查看）
  // App 端等自定义启动页动画播放后再弹更新提示，避免更新弹窗压在启动页上
  if (!publicShare) {
    // #ifdef APP-PLUS
    setTimeout(() => {
      if (!publicShare) checkAppUpdate()
    }, 6500)
    // #endif
    // #ifndef APP-PLUS
    // 仅「已批准（真实握手成功 + 原生已登录）」才跳过更新检查这类非白名单启动副作用；
    // 普通浏览器照原逻辑调用（未批准混合请求已在 safeError 分支提前返回）。
    if (!hybridApproved) checkAppUpdate()
    // #endif
  }
  // #ifdef APP-PLUS
  // 兜底：登录页 onReady 未触发时也必须关闭原生启动界面，避免卡在启动页
  setTimeout(() => {
    try {
      plus.navigator.closeSplashscreen()
    } catch { /* ignore */ }
  }, 1500)
  // #endif
  // #ifndef MP-WEIXIN
  initGlobalMotion()
  // 数字输入统一交互：聚焦归零 + 前导零归一
  initGlobalNumberInput()
  setTimeout(() => installPageViewRuntime(), 360)
  // #endif
  // #ifdef H5
  // 选择器统一交互：点选项直接上屏，点空白取消
  initH5PickerInteraction()
  // #endif
  // #ifndef MP-WEIXIN
  // 原生 tabBar 的 custom:true 只有微信小程序认（App 与 H5 都不认），原生栏会与自绘
  // app-tab-bar 叠成双栏；启动即隐藏原生栏（页面组件挂载后还会兜底隐藏一次）。
  // 口径与 components/app-tab-bar.vue 保持一致：#ifndef MP-WEIXIN，不是只盖 APP-PLUS。
  try {
    // uni 的异步 API 在非 TabBar 页面会 reject（{errMsg:'hideTabBar:fail not TabBar page'}），
    // try/catch 抓不到 Promise 拒绝，必须显式 catch，避免控制台未处理拒绝噪音。
    const hideResult = uni.hideTabBar({ animation: false }) as unknown as Promise<void> | undefined
    if (hideResult && typeof (hideResult as any).catch === 'function') (hideResult as any).catch(() => {})
  } catch { /* tabBar 未就绪时忽略 */ }
  // #endif
  // 混合容器启动分支：
  // 只有真实 Bridge 握手成功且原生会话已登录（getContext 返回租户）才跳过 H5 本地登录守卫
  // 与非白名单启动副作用（更新检查/业务设置/用户态恢复）；不写任何伪 token、不写 storage。
  if (hybridDecision === 'approved') {
    // 仅内存：把原生会话上下文里的真实权限码（来自服务端登录响应或 /admin/auth/me）交给
    // 既有 H5 权限门（fin-recon-confirm / buttonGate(['report:finance'])）做按钮显隐。
    // 权限码不是凭据；写操作仍由后端 requirePermission 真校验；不落任何 storage。
    const hybridContext = getHybridContext()
    userStore.user = {
      id: hybridContext.userId,
      realName: hybridContext.realName,
      roles: Array.isArray(hybridContext.roles) ? [...hybridContext.roles] : [],
      permissions: Array.isArray(hybridContext.permissions) ? [...hybridContext.permissions] : [],
      tenantId: hybridContext.tenantId,
      storeId: hybridContext.storeId,
    } as any
    // 长尾 H5 页面沿用与普通 H5 相同的金额/数量小数位、负库存销售等业务规则；
    // 该请求经原生会话注入走受控 HTTP Bridge，不读取或写入任何长期凭据。
    void loadBusinessSettings()
    return
  }
  // 检查登录状态
  const token = uni.getStorageSync('merchant_token')
  if (!token) {
    // 客户分享落地页允许匿名访问，不能把客户送到商家登录页
    if (publicShare) return
    // 三端统一：未登录进入原生启动登录页（uni-app Vue 页面，非静态 HTML）
    uni.reLaunch({ url: '/pages/login/login' })
    return
  }
  if (publicShare) return
  // 启动即加载全局业务规则（小数位 / 负库存销售等），各页共用响应式状态
  void loadBusinessSettings()
  // S3-161：本地已有 token ⇒ 恢复用户态（拉 /me 重建 user/initialized）。
  // 缺口补齐：stores/user.ts 的 init() 此前定义了但全仓无人调用，
  // 导致「有 token 却停在登录页/首页拿不到用户信息」。
  // 真 401（token 确实失效）时 request.ts 会清 token 并 reLaunch 登录页，
  // 此处不重复处理、也不改 request.ts 的 401 逻辑（派单红线）。
  userStore.init().catch((err: any) => {
    console.error('[app] 恢复登录态失败:', err?.message || err)
  })
})

onShow(() => {
  // #ifndef MP-WEIXIN
  setTimeout(() => installPageViewRuntime(), 80)
  // #endif
})

onHide(() => {
})
</script>

<style lang="scss">
@import './motion/styles.scss';
/* 全局样式 */
/* R96-01: 此处原为 @import '@/uni.scss'; 已删除。
   原因：@dcloudio/vite-plugin-uni 会把 src/uni.scss 全文作为 additionalData
   前置注入到每一个 scss 文件（见 vite-plugin-uni/dist/config/css.js 的 resolveAdditionalData），
   uni.scss 的变量与样式类本就全局可用，该 @import 纯属冗余；
   且它会导致 uni.scss 的 30 个 CSS 类在每个组件里被重复输出一遍，
   同时触发 Dart Sass 的 @import 弃用警告（Dart Sass 3.0.0 将移除该规则）。 */

html,
body,
page,
uni-page-body {
  font-family: var(
    --zx-font-family,
    -apple-system,
    BlinkMacSystemFont,
    "PingFang SC",
    "HarmonyOS Sans SC",
    "Noto Sans SC",
    "Microsoft YaHei",
    "Helvetica Neue",
    Arial,
    sans-serif
  );
  -webkit-font-smoothing: antialiased;
  -moz-osx-font-smoothing: grayscale;
  text-rendering: optimizeLegibility;
  font-variant-numeric: tabular-nums;
}

html,
body,
page {
  /* 底布底板：纯白，页面层半透明白叠上去保持通透 */
  background-color: #ffffff;
}

uni-page-body {
  /* 全站底布：由主题中心统一管理，页面根节点不要各自写死 */
  background-color: var(--zx-page-backdrop, rgba(255,255,255,.76));
  --safe-top: env(safe-area-inset-top);
}

/* 全站标准卡片：高度、圆角、内边距、阴影、边框统一由主题中心控制 */
.zx-card {
  box-sizing: border-box;
  min-height: $zx-card-min-height;
  padding: $zx-card-padding;
  background: $zx-card-bg;
  border: 1rpx solid $zx-card-border;
  border-radius: $zx-card-radius;
  box-shadow: $zx-card-shadow;
}

/* #ifndef MP-WEIXIN */
/* 全局卡片文字层级：页面不再各自定义不一致的卡片字号 */
uni-page-body [class*="-card-title"],
uni-page-body [class*="-card-name"] {
  font-size: $zx-card-title-font !important;
  font-weight: 600 !important;
  line-height: 1.35 !important;
  letter-spacing: 0 !important;
}

/* 操作按钮类卡片标题按全局标签档，不套用卡片主标题 */
uni-page-body .action-card-title {
  font-size: $zx-info-label-font !important;
  font-weight: $zx-info-weight !important;
  line-height: 1.35 !important;
}

/* 统一模块/页面标题字重，避免中文合成粗体发糙 */
uni-page-body .section-title,
uni-page-body .pd-gtitle,
uni-page-body .header-title,
uni-page-body .hd-title,
uni-page-body .about-card-title {
  font-weight: 600 !important;
  letter-spacing: 0 !important;
}

uni-page-body [class*="-card-label"],
uni-page-body [class*="-card-desc"],
uni-page-body [class*="-card-meta"],
uni-page-body [class*="-card-sub"],
uni-page-body [class*="-card-date"],
uni-page-body [class*="-card-foot"],
uni-page-body [class*="-card-badge"] {
  font-size: $zx-card-label-font !important;
  font-weight: $zx-info-weight !important;
  line-height: 1.4 !important;
}

uni-page-body [class*="-card-no"] {
  font-size: $zx-font-body !important;
  line-height: 1.4 !important;
}

/* 信息行统一：商品/客户/门店等普通信息只靠字号和颜色分层，不用粗体 */
uni-page-body .prod-name,
uni-page-body .prod-spec,
uni-page-body .fr-label,
uni-page-body .fr-value,
uni-page-body .fr-value--date,
uni-page-body .sc-label,
uni-page-body .sc-name,
uni-page-body .qc-val,
uni-page-body .ho-name,
uni-page-body .todo-row-title,
uni-page-body .todo-row-desc,
uni-page-body [class*="-info-name"],
uni-page-body [class*="-info-value"],
uni-page-body [class*="-card-label"],
uni-page-body [class*="-card-desc"] {
  font-weight: $zx-info-weight !important;
  line-height: 1.35 !important;
}

uni-page-body .prod-name,
uni-page-body .fr-value,
uni-page-body .sc-name,
uni-page-body .qc-val,
uni-page-body .ho-name,
uni-page-body [class*="-info-name"] {
  font-size: $zx-info-name-font !important;
}

uni-page-body .prod-spec,
uni-page-body .fr-label,
uni-page-body .sc-label,
uni-page-body .todo-row-desc,
uni-page-body [class*="-info-label"],
uni-page-body [class*="-info-desc"] {
  font-size: $zx-info-label-font !important;
}

uni-page-body .todo-row-title {
  font-size: $zx-list-title-font !important;
  line-height: 1.35 !important;
}

uni-page-body .todo-row-desc,
uni-page-body .todo-card-badge {
  font-size: $zx-list-desc-font !important;
  line-height: 1.35 !important;
}

uni-page-body .ho-summary {
  flex-shrink: 0;
  display: flex;
  flex-direction: row !important;
  align-items: center;
  justify-content: flex-end;
  gap: 10rpx !important;
}

uni-page-body .ho-progress-row {
  align-items: center !important;
}

uni-page-body .ho-step,
uni-page-body .ho-step-dot,
uni-page-body .ho-step-label {
  line-height: 1.2 !important;
}

uni-page-body .ho-step--current .ho-step-label {
  font-weight: $zx-info-weight !important;
}

uni-page-body .ho-step-dot--current,
uni-page-body .ho-step-dot--done {
  background: currentColor;
}

uni-page-body .ho-step-dot--current {
  color: $uni-color-primary;
  background: $uni-color-primary !important;
}

uni-page-body .ho-step-dot--done {
  color: $uni-color-success;
  background: $uni-color-success !important;
}

uni-page-body .ho-step-dot--done .ho-step-check {
  color: #fff !important;
}

uni-page-body .ho-step-check {
  color: #fff !important;
  font-weight: $zx-info-weight !important;
}

uni-page-body [class*="-card-amount"],
uni-page-body [class*="-card-value"] {
  font-size: $zx-card-value-font !important;
  line-height: 1.2 !important;
  font-variant-numeric: tabular-nums;
}

/* 图标与文字垂直对齐规范 */
image.ic,
uni-page-body [class*="-ico"],
uni-page-body [class*="-icon"] {
  vertical-align: middle;
  flex-shrink: 0;
}

uni-page-body [class*="-ico"],
uni-page-body [class*="-icon"] {
  display: inline-flex !important;
  align-items: center !important;
  justify-content: center !important;
  vertical-align: $zx-icon-align !important;
  line-height: $zx-icon-line-height !important;
  flex-shrink: 0;
}

/* 图标与相邻文字行高一致：H5/App 统一收口到主题中心，页面不重复定义 */
uni-page-body .sc-ico,
uni-page-body .fr-ico,
uni-page-body .hp-ico,
uni-page-body .icon-btn,
uni-page-body .todo-dot,
uni-page-body [class*="-ico"],
uni-page-body [class*="-icon"] {
  align-items: center !important;
  justify-content: center !important;
  vertical-align: $zx-icon-align !important;
  line-height: $zx-icon-line-height !important;
  flex-shrink: 0;
}

/* 全站图标列 + 文字列对齐网格：门店卡、客户/配送/日期行共用同一图标框和行间距 */
uni-page-body .sc-ico,
uni-page-body .fr-ico {
  width: $zx-icon-box !important;
  height: $zx-icon-box !important;
  border-radius: $zx-icon-radius !important;
  flex-shrink: 0;
}

uni-page-body .sc-ico-img,
uni-page-body .fr-ico-img {
  width: $zx-icon-inner !important;
  height: $zx-icon-inner !important;
}

uni-page-body .sc-main,
uni-page-body .form-row {
  gap: $zx-row-gap !important;
  align-items: center !important;
}

uni-page-body .sc-arrow,
uni-page-body .fr-arrow {
  font-size: $zx-font-subtitle !important;
  line-height: 1 !important;
  flex-shrink: 0;
}
/* #endif */

/* #ifdef APP-PLUS */
page {
  --safe-top: var(--status-bar-height);
  background-color: #f2f1ff;
}
/* #endif */

/* 根治：uni-app H5 大量容器用 width:100% + 水平 padding 但未设 box-sizing，
   默认 content-box 导致 宽度+padding 超出视口、右边距/右缘被裁。全局补 border-box，
   让所有 padding 计入 width（绝大多数页都预期 border-box 语义）。
   ★ MOBILE-28F1：`*` 通配 prelude 微信 WXSS 不支持（preview 报 unexpected token '*'），
     故用样式级条件编译只在**非微信小程序**端编译（H5 / App 行为原样保留），MP 侧整块隔掉。 */
/* #ifndef MP-WEIXIN */
*,
*::before,
*::after {
  box-sizing: border-box;
}
/* #endif */

/* 根治：uni-app H5 把 <form> 编译成 <uni-form>（未知自定义元素），
   浏览器默认 display:inline，导致其内部块级子元素突破容器、左右 padding/边距失效、
   内容满宽贴边并与上方元素重叠。补 display:block 恢复原生 <form> 的盒模型语义。 */
uni-form {
  display: block;
}

/* 全局隐藏 H5 滚动条（原稿 reset：::-webkit-scrollbar display:none） */
::-webkit-scrollbar,
uni-scroll-view .uni-scroll-view::-webkit-scrollbar {
  display: none;
  width: 0;
  height: 0;
}

/* 全局根治：长值文本允许换行+收缩，避免右侧溢出裁剪（uni-app <text> 为行内 uni-text，
   需 min-width:0 + word-break 才能在 flex row 内收缩，否则长值贴右溢出） */
.info-value,
.filter-value,
.picker-text,
.mf-li-desc,
.li-desc,
.info-value text {
  min-width: 0;
  overflow-wrap: anywhere;
  word-break: break-word;
}

/* 隐藏 H5 端原生 tabBar（custom:true 时仍渲染占位，避免与自定义悬浮胶囊形成双栏） */
uni-tabbar {
  display: none !important;
}

/* 线框图标（iconfont 字符全面替换后统一尺寸：跟随所在类名字号） */
image.ic {
  width: 1em;
  height: 1em;
}

</style>
