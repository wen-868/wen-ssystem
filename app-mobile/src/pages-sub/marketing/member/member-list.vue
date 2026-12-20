<template>
  <!-- 会员列表：模板/搜索/筛选/分页/状态/样式统一由 ZxRecordList 承载，本页仅领域适配器薄壳 -->
  <zx-record-list
    title="会员管理"
    :tabs="tabs"
    :adapter="adapter"
    :page-size="MEMBER_LIST_PAGE_SIZE"
    search-placeholder="搜索客户名称 / 联系人 / 手机号 / 卡号"
    data-boundary="真实在线数据"
    section-title="会员列表"
  >
    <template #actions>
      <header-add-button @click="openNew" />
    </template>
  </zx-record-list>
</template>

<script setup lang="ts">
import ZxRecordList from '@/components/zx-record-list/ZxRecordList.vue'
import HeaderAddButton from '@/components/header-add-button/header-add-button.vue'
import { memberListAdapter, memberListTabs, MEMBER_LIST_PAGE_SIZE } from '@/zxform/lists/member-list'

const tabs = memberListTabs
const adapter = memberListAdapter

function openNew() { uni.navigateTo({ url: '/pages-sub/marketing/member/member-detail?new=1' }) }
</script>
