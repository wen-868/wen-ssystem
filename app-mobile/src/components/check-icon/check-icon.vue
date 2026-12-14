<template>
  <view class="zx-check-icon"></view>
</template>

<script setup lang="ts">
/**
 * 全站统一勾号：使用 CSS 绘制，跟随父级 font-size 和 color。
 * 页面不要再直接写 <check-icon /> 文本字符。
 */
</script>

<style lang="scss" scoped>
.zx-check-icon {
  --zx-check-x: 0em;
  --zx-check-y: 0em;
  display: inline-block;
  width: 1em;
  height: 0.55em;
  border-left: 0.14em solid currentColor;
  border-bottom: 0.14em solid currentColor;
  transform: translate(var(--zx-check-x), var(--zx-check-y)) rotate(-45deg);
  box-sizing: border-box;
  vertical-align: middle;
  flex-shrink: 0;
}
</style>
