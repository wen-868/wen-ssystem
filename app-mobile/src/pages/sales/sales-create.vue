<template>
  <!-- AI 写入确认入口（?ai=1）：复用统一确认卡与同一 FormModel/提交链，不改变人工开单默认路径 -->
  <view v-if="aiEntry" class="ai-entry">
    <AiFormConfirmCard v-if="aiIntent" :intent="aiIntent" @done="onAiDone" />
    <view v-else class="ai-entry-empty">
      <text class="ai-entry-empty-text">没有待确认的 AI 写入</text>
      <view class="ai-entry-back" @tap="goBack"><text>返回</text></view>
    </view>
  </view>
  <ZxSaleCreate v-else-if="currentDoc === 'sale_order'" :doc="currentDoc" :group-docs="docs" />
  <create-sale-page v-else :key="currentDoc" :doc="currentDoc" :group-docs="docs" />
</template>

<script setup lang="ts">
import { ref } from 'vue'
import { onLoad } from '@dcloudio/uni-app'
import { useUserStore } from '@/stores/user'
import CreateSalePage from './create-sale.vue'
import ZxSaleCreate from './components/ZxSaleCreate.vue'
import AiFormConfirmCard from '@/components/AiFormConfirmCard.vue'
import {
  buildEntryAiIntent,
  consumeAiFormIntent,
  decodeAiIntentParam,
  type AiActionIntent,
} from '@/zxform/ai-form-bridge'
import type { SalesDocKey } from '@/utils/sales-doc-pages'

const docs: SalesDocKey[] = ['sale_order', 'sale_ticket']
const currentDoc = ref<SalesDocKey>(docs[0])
const userStore = useUserStore()
const aiEntry = ref(false)
const aiIntent = ref<AiActionIntent | null>(null)

onLoad((options: any) => {
  if (String(options?.ai ?? '') === '1') {
    aiEntry.value = true
    const raw = decodeAiIntentParam(String(options?.intent ?? '')) || consumeAiFormIntent()
    if (raw) {
      try {
        aiIntent.value = buildEntryAiIntent(raw, { tenantId: String((userStore.user as any)?.tenantId || '') })
      } catch {
        aiIntent.value = null
      }
    }
    return
  }
  const doc = String(options?.doc || '')
  if (docs.includes(doc as SalesDocKey)) currentDoc.value = doc as SalesDocKey
})

function onAiDone(): void {
  /* AI 确认卡结果通过 audit/submitted 事件消费；此处不改变人工销售开单页面任何状态 */
}

function goBack(): void {
  uni.navigateBack()
}
</script>

<style scoped lang="scss">
.ai-entry { min-height: 100vh; background: $uni-bg-color-grey; }
.ai-entry-empty { padding: 120rpx 32rpx; text-align: center; }
.ai-entry-empty-text { font-size: $zx-font-body; color: $uni-text-color-grey; }
.ai-entry-back { margin: 24rpx auto 0; width: 200rpx; height: 72rpx; line-height: 72rpx; border-radius: $uni-border-radius-pill; background: $uni-color-primary; color: $uni-text-color-inverse; font-size: $zx-font-body; }
</style>
