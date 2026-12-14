<template>
  <create-sale-page
    v-if="ready"
    :key="`${docKey}-${billNo}`"
    :doc="docKey"
    :bill-no="billNo"
    detail-mode
  />
</template>

<script setup lang="ts">
import { ref } from 'vue'
import { onLoad } from '@dcloudio/uni-app'
import CreateSalePage from '@/pages/sales/create-sale.vue'
import type { SalesDocKey } from '@/utils/sales-doc-pages'

/**
 * 统一单据详情入口。
 * 复用开单表单的只读态，避免每种单据各写一套详情页。
 * 仅接收后端已有详情接口的单据类型。
 */
const TYPE_MAP: Record<string, SalesDocKey> = {
  sale_return: 'sale_return',
  sale_receipt: 'sale_receipt',
  purchase_order: 'pur_order',
  purchase_in_stock: 'pur_inbound',
  purchase_return: 'pur_return',
  purchase_payment: 'pur_payment',
  pur_order: 'pur_order',
  pur_inbound: 'pur_inbound',
  pur_return: 'pur_return',
  pur_payment: 'pur_payment',
}

const docKey = ref<SalesDocKey>('sale_return')
const billNo = ref('')
const ready = ref(false)

onLoad((options: any) => {
  const type = String(options?.doc || options?.type || '')
  docKey.value = TYPE_MAP[type] || 'sale_return'
  billNo.value = String(options?.billNo || options?.no || '')
  ready.value = !!billNo.value
})
</script>
