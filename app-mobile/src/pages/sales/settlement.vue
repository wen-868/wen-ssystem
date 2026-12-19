<template>
  <ZxFormSetPage v-if="zxform && currentDoc === 'sale_receipt'" form-key="finance.receipt" title="收款单" :gate-codes="['sale:create']" />
  <ZxFormSetPage v-else-if="zxform && currentDoc === 'pur_payment'" form-key="finance.payment" title="付款单" :gate-codes="null" />
  <create-sale-page v-else :key="currentDoc + sourceBill" :doc="currentDoc" :group-docs="docs" :source-bill="sourceBill" />
</template>

<script setup lang="ts">
import { ref } from 'vue'
import { onLoad } from '@dcloudio/uni-app'
import CreateSalePage from './create-sale.vue'
import ZxFormSetPage from '@/components/ZxFormSetPage.vue'
import type { SalesDocKey } from '@/utils/sales-doc-pages'

const docs: SalesDocKey[] = ['sale_receipt', 'pur_payment']
const currentDoc = ref<SalesDocKey>(docs[0])
const sourceBill = ref('')
const zxform = ref(true)

onLoad((options: any) => {
  const doc = String(options?.doc || '')
  if (docs.includes(doc as SalesDocKey)) currentDoc.value = doc as SalesDocKey
  sourceBill.value = String(options?.source || '')
  if (String(options?.legacy || '') === '1') zxform.value = false
})
</script>
