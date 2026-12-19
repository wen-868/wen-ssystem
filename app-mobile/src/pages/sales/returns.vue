<template>
  <ZxFormSetPage v-if="zxform && currentDoc === 'sale_return'" form-key="sale.return" title="销售退货" :gate-codes="null" />
  <ZxFormSetPage v-else-if="zxform && currentDoc === 'pur_return'" form-key="purchase.return" title="采购退货" :gate-codes="['sale:return']" />
  <create-sale-page v-else :key="currentDoc" :doc="currentDoc" :group-docs="docs" />
</template>

<script setup lang="ts">
import { ref } from 'vue'
import { onLoad } from '@dcloudio/uni-app'
import CreateSalePage from './create-sale.vue'
import ZxFormSetPage from '@/components/ZxFormSetPage.vue'
import type { SalesDocKey } from '@/utils/sales-doc-pages'

const docs: SalesDocKey[] = ['sale_return', 'pur_return']
const currentDoc = ref<SalesDocKey>(docs[0])
const zxform = ref(true)

onLoad((options: any) => {
  const doc = String(options?.doc || '')
  if (docs.includes(doc as SalesDocKey)) currentDoc.value = doc as SalesDocKey
  if (String(options?.legacy || '') === '1') zxform.value = false
})
</script>
