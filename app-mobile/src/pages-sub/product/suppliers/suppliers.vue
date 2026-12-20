<template>
  <!-- 供应商列表：模板/搜索/筛选/分页/状态/样式统一由 ZxRecordList 承载，本页仅领域适配器薄壳 -->
  <zx-record-list
    title="供应商管理"
    :tabs="tabs"
    :adapter="adapter"
    :page-size="SUPPLIER_LIST_PAGE_SIZE"
    search-placeholder="搜索供应商名称 / 编码 / 联系人"
    data-boundary="真实在线数据"
    section-title="供应商列表"
  >
    <template #actions>
      <header-add-button @click="openCreate" />
    </template>
  </zx-record-list>
</template>

<script setup lang="ts">
import ZxRecordList from '@/components/zx-record-list/ZxRecordList.vue'
import HeaderAddButton from '@/components/header-add-button/header-add-button.vue'
import { supplierListAdapter, supplierListTabs, SUPPLIER_LIST_PAGE_SIZE } from '@/zxform/lists/supplier-list'

const tabs = supplierListTabs
const adapter = supplierListAdapter

function openCreate() { uni.navigateTo({ url: '/pages-sub/product/suppliers/detail?id=new' }) }
</script>
