<template>
  <create-sale-page
    v-if="ready"
    :key="billNo"
    doc="sale_ticket"
    :bill-no="billNo"
    detail-mode
  />
</template>

<script setup lang="ts">
import { ref } from 'vue'
import { onLoad } from '@dcloudio/uni-app'
import CreateSalePage from '@/pages/sales/create-sale.vue'

const billNo = ref('')
const ready = ref(false)

onLoad((options: any) => {
  billNo.value = String(options?.billNo || '')
  ready.value = true
})
</script>
