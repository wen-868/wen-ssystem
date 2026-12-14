<template>
  <create-sale-page
    v-if="ready"
    :key="orderNo"
    doc="sale_order"
    :bill-no="orderNo"
    detail-mode
  />
</template>

<script setup lang="ts">
import { ref } from 'vue'
import { onLoad } from '@dcloudio/uni-app'
import CreateSalePage from '@/pages/sales/create-sale.vue'

/**
 * 订单详情统一复用开单表单只读态。
 * 保留原路由，兼容首页快捷入口、订单中心、单据管理旧入口。
 */
const orderNo = ref('')
const ready = ref(false)

onLoad((options: any) => {
  orderNo.value = String(options?.orderNo || options?.billNo || '')
  ready.value = !!orderNo.value
})
</script>
