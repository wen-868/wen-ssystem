<template>
  <ZxFormSetPage v-if="zxform && currentDoc === 'pur_order'" form-key="purchase.create" title="采购开单" :gate-codes="['purchase:create']" />
  <ZxFormSetPage v-else-if="zxform && currentDoc === 'pur_inbound'" form-key="purchase.inbound" title="采购入库" :gate-codes="['inventory:inbound']" />
  <create-sale-page v-else :key="currentDoc" :doc="currentDoc" :group-docs="docs" />
</template>

<script setup lang="ts">
import { ref } from 'vue'
import { onLoad } from '@dcloudio/uni-app'
import CreateSalePage from './create-sale.vue'
import ZxFormSetPage from '@/components/ZxFormSetPage.vue'
import type { SalesDocKey } from '@/utils/sales-doc-pages'

const docs: SalesDocKey[] = ['pur_order', 'pur_inbound']
const currentDoc = ref<SalesDocKey>(docs[0])
const zxform = ref(true)

onLoad((options: any) => {
  const doc = String(options?.doc || '')
  if (docs.includes(doc as SalesDocKey)) currentDoc.value = doc as SalesDocKey
  // 回退依据：?legacy=1 仍走既有 create-sale.vue（不删除旧实现）
  if (String(options?.legacy || '') === '1') zxform.value = false
})
</script>
