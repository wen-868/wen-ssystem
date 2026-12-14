<template>
  <create-sale-page :key="currentDoc + sourceBill" :doc="currentDoc" :group-docs="docs" :source-bill="sourceBill" />
</template>

<script setup lang="ts">
import { ref } from 'vue'
import { onLoad } from '@dcloudio/uni-app'
import CreateSalePage from './create-sale.vue'
import type { SalesDocKey } from '@/utils/sales-doc-pages'

const docs: SalesDocKey[] = ['sale_receipt', 'pur_payment']
const currentDoc = ref<SalesDocKey>(docs[0])
const sourceBill = ref('')

onLoad((options: any) => {
  const doc = String(options?.doc || '')
  if (docs.includes(doc as SalesDocKey)) currentDoc.value = doc as SalesDocKey
  sourceBill.value = String(options?.source || '')
})
</script>
