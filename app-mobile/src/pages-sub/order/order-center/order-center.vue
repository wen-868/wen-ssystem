<template>
  <!-- 订单中心：模板/搜索/筛选/分页/状态/样式统一由 ZxRecordList 承载，本页仅领域适配器薄壳 -->
  <zx-record-list
    title="订单中心"
    :tabs="tabs"
    :adapter="adapter"
    :page-size="ORDER_CENTER_PAGE_SIZE"
    search-placeholder="搜索订单号 / 客户名称 / 手机号"
    data-boundary="真实在线数据"
    section-title="订单列表"
  />
</template>

<script setup lang="ts">
import ZxRecordList from '@/components/zx-record-list/ZxRecordList.vue'
import { orderCenterAdapter, orderCenterTabs, ORDER_CENTER_PAGE_SIZE } from '@/zxform/lists/order-center-list'

const tabs = orderCenterTabs
const adapter = orderCenterAdapter
</script>
