<template>
  <create-sale-page :key="currentDoc" :doc="currentDoc" :group-docs="docs" />
</template>

<script setup lang="ts">
import { ref } from 'vue'
import { onLoad } from '@dcloudio/uni-app'
import CreateSalePage from './create-sale.vue'
import type { SalesDocKey } from '@/utils/sales-doc-pages'

const docs: SalesDocKey[] = ['sale_return', 'pur_return']
const currentDoc = ref<SalesDocKey>(docs[0])

onLoad((options: any) => {
  const doc = String(options?.doc || '')
  if (docs.includes(doc as SalesDocKey)) currentDoc.value = doc as SalesDocKey
})
</script>
