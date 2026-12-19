<template>
  <ZxFormSetPage v-if="zxform" form-key="inventory.adjust" title="库存调整/盘点" :gate-codes="['inventory:create', 'inventory:adjust']" />
  <create-check-legacy v-else />
</template>

<script setup lang="ts">
import { ref } from 'vue'
import { onLoad } from '@dcloudio/uni-app'
import ZxFormSetPage from '@/components/ZxFormSetPage.vue'
import CreateCheckLegacy from './create-check-legacy.vue'

const zxform = ref(true)
onLoad((options: any) => {
  // 回退依据：?legacy=1 走既有盘点页（不删除旧实现）
  if (String(options?.legacy || '') === '1') zxform.value = false
})
</script>
