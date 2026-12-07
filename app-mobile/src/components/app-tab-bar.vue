<template>
  <view class="custom-tab-bar">
    <view class="tab-bar-inner">
      <!-- 首页 -->
      <view
        class="tab-item"
        :class="{ 'tab-item--active': current === 'home' }"
        @tap="switchTab('/pages/home/home')"
      >
        <view class="tab-icon icon-home">
          <image
            class="tab-icon-img"
            :src="current === 'home' ? '/static/tabbar/home-active.png' : '/static/tabbar/home.png'"
            mode="aspectFit"
          />
        </view>
        <text class="tab-text">首页</text>
      </view>

      <!-- 商品 -->
      <view
        class="tab-item"
        :class="{ 'tab-item--active': current === 'products' }"
        @tap="switchTab('/pages/products/products')"
      >
        <view class="tab-icon icon-box">
          <image
            class="tab-icon-img"
            :src="current === 'products' ? '/static/tabbar/product-active.png' : '/static/tabbar/product.png'"
            mode="aspectFit"
          />
        </view>
        <text class="tab-text">商品</text>
      </view>

      <!-- AI 圆形按钮（设计：紫色渐变 + 呼吸光环 + 水平垂直居中） -->
      <view
        class="tab-ai"
        :class="{ 'tab-ai--active': current === 'ai' }"
        @tap="switchTab('/pages/ai-chat/ai-chat')"
      >
        <view class="ai-btn-wrap">
          <view class="ai-ring"></view>
          <view class="ai-btn">
            <text class="ai-btn-text">AI</text>
          </view>
        </view>
      </view>

      <!-- 功能 -->
      <view
        class="tab-item"
        :class="{ 'tab-item--active': current === 'functions' }"
        @tap="switchTab('/pages/functions/functions')"
      >
        <view class="tab-icon icon-grid">
          <image
            class="tab-icon-img"
            :src="current === 'functions' ? '/static/tabbar/functions-active.png' : '/static/tabbar/functions.png'"
            mode="aspectFit"
          />
        </view>
        <text class="tab-text">功能</text>
      </view>

      <!-- 我的 -->
      <view
        class="tab-item"
        :class="{ 'tab-item--active': current === 'profile' }"
        @tap="switchTab('/pages/profile/profile')"
      >
        <view class="tab-icon icon-user">
          <image
            class="tab-icon-img"
            :src="current === 'profile' ? '/static/tabbar/user-active.png' : '/static/tabbar/user.png'"
            mode="aspectFit"
          />
        </view>
        <text class="tab-text">我的</text>
      </view>
    </view>
  </view>
</template>

<script setup lang="ts">
// ★ 组件名口径（QODER-25F1）：本组件**不得**再叫 custom-tab-bar，模板标签同理（尖括号写法见守卫）。
//   uni-app 把 `custom-tab-bar` 列为 H5 平台专用组件（node_modules/@dcloudio/uni-cli-shared/
//   dist/easycom.js:212 的 H5_ONLY_COMPONENTS = ['custom-tab-bar']），标签一旦被 easycom
//   自动扫描命中（src/components 默认在扫描目录内），非 H5 端编译就会打
//   「组件是 H5 平台专用组件，在 mp-weixin 平台使用可能导致错误」这条警告（原文由
//   uni-cli-shared 用保留名 custom-tab-bar 拼出标签名后 console.warn）。
//   改名 app-tab-bar 后 easycom 仍能正常解析到本文件，警告归零；CSS 类名 .custom-tab-bar
//   不属组件注册面，保持不变（派单：不要求改 CSS 类名）。
import { onMounted } from 'vue'

defineProps<{
  /** 当前 tab：home / products / functions / profile / ai */
  current: 'home' | 'products' | 'functions' | 'profile' | 'ai'
}>()

// 原生 tabBar 只应在**微信小程序**端保留：
//  · App 端根本不支持 tabBar 的 custom:true（该属性是 mp-weixin 专属），原生栏会与自绘栏叠成双栏；
//  · H5 端同样不认 custom:true，uni-app 照旧渲染原生栏，也与自绘栏叠成双栏。
// 因此隐藏口径必须是 #ifndef MP-WEIXIN（不是只覆盖 APP-PLUS），否则 H5 出现两条底栏。
// tabBar 配置本身保留，uni.switchTab 跳转不受影响。
// #ifndef MP-WEIXIN
onMounted(() => {
  try {
    // 同 App.vue：异步 reject 需显式 catch（非 TabBar 页面 h5 会失败）
    const hideResult = uni.hideTabBar({ animation: false }) as unknown as Promise<void> | undefined
    if (hideResult && typeof (hideResult as any).catch === 'function') (hideResult as any).catch(() => {})
  } catch { /* 未就绪时忽略 */ }
})
// #endif

function switchTab(url: string) {
  uni.switchTab({ url })
}
</script>

<style lang="scss" scoped>
/* ─── 自定义 tabBar：悬浮胶囊 + 中间紫色 AI 圆 + 呼吸光环（R95-02 v2 设计） ─── */
.custom-tab-bar {
  position: fixed;
  left: 24rpx;
  right: 24rpx;
  bottom: calc(20rpx + env(safe-area-inset-bottom));
  z-index: 999;
  background: $zx-white-880;
  /* 毛玻璃：App 端 webview 每帧重算全宽 blur 导致滚动卡死（"滑下去滑不上来"的根因），仅 H5/小程序开启 */
  /* #ifndef APP-PLUS */
  backdrop-filter: blur(48rpx) saturate(1.5);
  -webkit-backdrop-filter: blur(48rpx) saturate(1.5);
  /* #endif */
  /* #ifdef APP-PLUS */
  /* 无毛玻璃时给实底，避免半透明白透出滚动内容 */
  background: $uni-bg-color;
  /* #endif */
  border-radius: 48rpx;
  border: 2rpx solid $zx-black-50;
  box-shadow: 0 8rpx 24rpx $zx-black-140;
  padding: 6rpx 0 calc(6rpx + env(safe-area-inset-bottom));
  /* 裁剪 AI 呼吸光环/圆钮溢出胶囊下缘的部分（溢出会在页面底部形成紫色条） */
  overflow: hidden;
}

.tab-bar-inner {
  position: relative;
  display: flex;
  align-items: center;
  height: 112rpx;
}

.tab-item {
  flex: 1;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 4rpx;
  padding-top: 8rpx;
  position: relative;
}

.tab-item:active .tab-icon-img {
  transform: scale(0.86);
}

.tab-text {
  font-size: 22rpx;
  color: $uni-gray-500;
  line-height: 1;
  transition: all 0.25s ease;
}

.tab-item--active .tab-text {
  color: $uni-color-primary;
  font-weight: 600;
}

/* ─── 图标（外置 SVG，与各 tab 一致） ─── */
.tab-icon {
  position: relative;
  width: 44rpx;
  height: 44rpx;
  display: flex;
  align-items: center;
  justify-content: center;
}

.tab-icon-img {
  width: 44rpx;
  height: 44rpx;
  transition: transform 0.2s ease;
}

/* ─── AI 圆形按钮（紫色渐变 + 呼吸光环，居中） ─── */
.tab-ai {
  flex: 1;
  display: flex;
  align-items: center;
  justify-content: center;
}

.ai-btn-wrap {
  position: relative;
  width: 104rpx;
  height: 104rpx;
  display: flex;
  align-items: center;
  justify-content: center;
}

/* 呼吸光环：以圆钮圆心同心扩散 */
.ai-ring {
  position: absolute;
  left: 50%;
  top: 50%;
  width: 104rpx;
  height: 104rpx;
  border-radius: 50%;
  border: 4rpx solid $zx-violet3-550;
  transform: translate(-50%, -50%);
  /* App 端低端机 webview 上持续动画造成全局卡顿，装饰性动效仅 H5/小程序开启 */
  /* #ifndef APP-PLUS */
  animation: aiRing 2.6s ease-out infinite;
  /* #endif */
  pointer-events: none;
}

.ai-btn {
  width: 104rpx;
  height: 104rpx;
  border-radius: 50%;
  background: linear-gradient(135deg, $zx-violet-600 0%, $zx-purple-600 55%, $zx-purple-500 100%);
  display: flex;
  align-items: center;
  justify-content: center;
  box-shadow: 0 8rpx 32rpx $zx-violet2-350;
  /* #ifndef APP-PLUS */
  animation: aiBreathe 2.6s ease-in-out infinite;
  /* #endif */
  position: relative;
  z-index: 2;
}

.tab-ai--active .ai-btn {
  box-shadow: 0 8rpx 44rpx $zx-violet3-650, 0 0 0 4rpx $zx-violet3-180;
  transform: scale(1.05);
}

.ai-btn-text {
  font-size: 30rpx;
  font-weight: 800;
  color: $ai-bg-page;
  letter-spacing: 0.5rpx;
  line-height: 1;
}

.tab-text--active {
  color: $uni-color-primary;
  font-weight: 600;
}

/* ─── 呼吸动效 ─── */
@keyframes aiBreathe {
  0%,
  100% {
    box-shadow: 0 8rpx 32rpx $zx-violet2-320;
  }
  50% {
    box-shadow: 0 12rpx 56rpx $zx-violet3-600;
  }
}

@keyframes aiRing {
  0% {
    transform: translate(-50%, -50%) scale(0.88);
    opacity: 0.85;
  }
  70% {
    transform: translate(-50%, -50%) scale(1.38);
    opacity: 0;
  }
  100% {
    transform: translate(-50%, -50%) scale(1.38);
    opacity: 0;
  }
}
</style>
