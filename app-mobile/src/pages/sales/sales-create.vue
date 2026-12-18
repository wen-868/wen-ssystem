<template>
  <ZxSaleCreate v-if="currentDoc === 'sale_order'" :doc="currentDoc" :group-docs="docs" />
  <create-sale-page v-else :key="currentDoc" :doc="currentDoc" :group-docs="docs" />
</template>

<script setup lang="ts">
import { ref } from 'vue'
import { onLoad } from '@dcloudio/uni-app'
import CreateSalePage from './create-sale.vue'
import ZxSaleCreate from './components/ZxSaleCreate.vue'
import type { SalesDocKey } from '@/utils/sales-doc-pages'

const docs: SalesDocKey[] = ['sale_order', 'sale_ticket']
const currentDoc = ref<SalesDocKey>(docs[0])

onLoad((options: any) => {
  const doc = String(options?.doc || '')
  if (docs.includes(doc as SalesDocKey)) currentDoc.value = doc as SalesDocKey
})
</script>
