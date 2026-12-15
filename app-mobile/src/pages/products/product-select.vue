<template>
  <products-page ref="productPageRef" selection-mode :customer-type="customerType" @select="onSelect" @back="goBack" />
</template>

<script setup lang="ts">
import { ref } from 'vue'
import { onLoad, onShow } from '@dcloudio/uni-app'
import ProductsPage from './products.vue'
import type { ProductInfo } from '@/api/modules/products'

const productPageRef = ref<any>(null)
const customerType = ref('RETAIL')
let firstShow = true

onLoad((options: any) => {
  const raw = String(options?.customerType || '').toUpperCase()
  customerType.value = raw.includes('WHOLESALE') || raw.includes('批发') ? 'WHOLESALE' : 'RETAIL'
})

onShow(() => {
  if (firstShow) {
    firstShow = false
    return
  }
  productPageRef.value?.refreshProducts?.()
})

function onSelect(items: Array<{ product: ProductInfo; qty: number }>) {
  uni.$emit('zx-products-picked', items)
  goBack()
}

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) {
    uni.navigateBack({
      fail: () => uni.reLaunch({ url: '/pages/products/products' }),
    })
    return
  }
  uni.reLaunch({ url: '/pages/products/products' })
}
</script>
