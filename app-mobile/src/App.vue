<script setup lang="ts">
import { onLaunch, onShow, onHide } from '@dcloudio/uni-app'
import { checkAppUpdate } from '@/utils/update'
import { useUserStore } from '@/stores/user'

const userStore = useUserStore()

onLaunch(() => {
  // 启动检查更新（有新版本及时提示）
  checkAppUpdate()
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
  // 检查登录状态
  const token = uni.getStorageSync('merchant_token')
  if (!token) {
    let redirectedToStartup = false
    // #ifdef H5
    // H5 端统一使用原型启动登录页（成品稿：启动动画 + 自动登录 + 注册）
    // 直接替换为静态页，避免旧登录页一闪而过
    window.location.replace('/static/zxql-startup-login.html')
    redirectedToStartup = true
    // #endif
    // 非 H5 端未登录，跳转原生登录页；H5 已替换为启动登录页。
    if (!redirectedToStartup) uni.reLaunch({ url: '/pages/login/login' })
    return
  }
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
})

onHide(() => {
})
</script>

<style lang="scss">
/* 全局样式 */
/* R96-01: 此处原为 @import '@/uni.scss'; 已删除。
   原因：@dcloudio/vite-plugin-uni 会把 src/uni.scss 全文作为 additionalData
   前置注入到每一个 scss 文件（见 vite-plugin-uni/dist/config/css.js 的 resolveAdditionalData），
   uni.scss 的变量与样式类本就全局可用，该 @import 纯属冗余；
   且它会导致 uni.scss 的 30 个 CSS 类在每个组件里被重复输出一遍，
   同时触发 Dart Sass 的 @import 弃用警告（Dart Sass 3.0.0 将移除该规则）。 */

page {
  background-color: $zx-bg-f5;
  font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", "Microsoft YaHei", sans-serif;
  /* 安全区统一变量：H5/浏览器用 env；App webview 中 env 恒为 0，
     导致页头顶进系统信号栏，App 端改用 uni 内置 --status-bar-height */
  --safe-top: env(safe-area-inset-top);
}

/* #ifdef APP-PLUS */
page {
  --safe-top: var(--status-bar-height);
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

/* 无障碍：用户开启「减少动态效果」时全局降级动画与过渡（spec06/12）
   ★ MOBILE-28F1：prelude 为 `*` 通配，微信 WXSS 不支持 ⇒ 同样只在非微信小程序端编译；
     H5/App 的 reduced-motion 降级行为保持不变（不得删规则）。 */
/* #ifndef MP-WEIXIN */
@media (prefers-reduced-motion: reduce) {
  *,
  *::before,
  *::after {
    animation-duration: 0.01ms !important;
    animation-iteration-count: 1 !important;
    transition-duration: 0.01ms !important;
  }
}
/* #endif */
</style>
