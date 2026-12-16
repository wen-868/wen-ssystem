<template>
    <view class="zx-register-redirect" />
</template>

<script setup lang="ts">
/**
 * 旧原生注册页已统一收口到原生启动登录壳层（pages/login/login）。
 * 保留 /pages/register/register 路由兼容，仅做一次性跳转到壳层注册视图。
 */
import { onLoad } from '@dcloudio/uni-app'

onLoad(() => {
    uni.redirectTo({
        url: '/pages/login/login?view=register',
        fail: () => { uni.reLaunch({ url: '/pages/login/login?view=register' }) },
    })
})
</script>

<style lang="scss" scoped>
.zx-register-redirect {
  min-height: 100vh;
  background: $uni-bg-color-page;
}
</style>
