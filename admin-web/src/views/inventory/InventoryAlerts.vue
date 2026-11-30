<template>
  <div class="page inventory-alerts-page">
    <div class="page-header">
      <div class="page-header-main">
        <h2 class="page-title">库存预警</h2>
        <p class="page-desc">低库存与缺货商品预警列表</p>
      </div>
    </div>

    <PageCard>
      <el-form :inline="true" class="filter-bar" @submit.prevent>
        <el-form-item>
          <el-button @click="loadAlerts">
            <el-icon><Refresh /></el-icon>&nbsp;刷新
          </el-button>
        </el-form-item>
      </el-form>

      <DataTable
        :columns="columns"
        :data="alerts"
        :loading="loading"
        :total="total"
        v-model:page="page"
        v-model:page-size="pageSize"
        @update:page="loadAlerts"
        @update:page-size="loadAlerts"
        empty-text="暂无库存预警"
      >
        <template #inventoryType="{ row }">
          <el-tag v-if="row.inventoryType === 'NORMAL'" type="primary">正常库存</el-tag>
          <el-tag v-else-if="row.inventoryType === 'LOW'" type="warning">低库存</el-tag>
          <el-tag v-else-if="row.inventoryType === 'OUT'" type="danger">缺货</el-tag>
          <el-tag v-else>{{ fmtInventoryType(row.inventoryType) }}</el-tag>
        </template>

        <template #availableQty="{ row }">
          <span :class="{ 'low-stock': row.inventoryType === 'LOW' || row.inventoryType === 'OUT' }">
            {{ Number(row.availableQty || 0).toFixed(0) }}
          </span>
        </template>

        <template #empty>
          <el-empty description="暂无库存预警" :image-size="80" />
        </template>
      </DataTable>
    </PageCard>

    <!-- 同屏预警详情区块：选中预警项的真实库存信息 -->
    <el-card class="detail-card">
      <template #header><div class="detail-header"><span>预警详情</span></div></template>
      <el-descriptions :column="3" border>
        <el-descriptions-item label="门店">{{ selectedAlert?.storeName || '—' }}</el-descriptions-item>
        <el-descriptions-item label="商品">{{ selectedAlert?.productName || '—' }}</el-descriptions-item>
        <el-descriptions-item label="SKU">{{ selectedAlert?.skuCode || '—' }}</el-descriptions-item>
        <el-descriptions-item label="可用库存">{{ selectedAlert != null ? Number(selectedAlert.availableQty || 0).toFixed(0) : '—' }}</el-descriptions-item>
        <el-descriptions-item label="预警阈值">{{ selectedAlert?.warningQty ?? '—' }}</el-descriptions-item>
        <el-descriptions-item label="类型">{{ selectedAlert ? fmtInventoryType(selectedAlert.inventoryType) : '—' }}</el-descriptions-item>
      </el-descriptions>
    </el-card>
  </div>
</template>

<script setup lang="ts">
import { onMounted, ref } from "vue";
import { fmtInventoryType } from "../../utils/enums";
import { ElMessage } from "element-plus";
import { Refresh } from "@element-plus/icons-vue";
import { fetchInventoryAlerts } from "../../api";
import DataTable from "../../components/DataTable.vue";
import PageCard from "../../components/PageCard.vue";

const loading = ref(false);
const alerts = ref<any[]>([]);
const selectedAlert = ref<any>(null);
const total = ref(0);
const page = ref(1);
const pageSize = ref(20);

const columns = [
  { prop: "storeName", label: "门店", width: 160 },
  { prop: "productName", label: "商品", minWidth: 200 },
  { prop: "skuCode", label: "SKU编码", width: 160 },
  { prop: "inventoryType", label: "库存类型", width: 120, slot: "inventoryType" },
  { prop: "availableQty", label: "可用库存", width: 120, slot: "availableQty" },
  { prop: "warningQty", label: "预警阈值", width: 120 },
  { prop: "unit", label: "单位", width: 80 }
];

async function loadAlerts() {
  loading.value = true;
  try {
    const data = await fetchInventoryAlerts();
    const list = Array.isArray(data) ? data : (data.records || []);
    total.value = list.length;
    const start = (page.value - 1) * pageSize.value;
    const end = start + pageSize.value;
    alerts.value = list.slice(start, end);
    selectedAlert.value = alerts.value[0] || null;
  } catch (e: any) {
    ElMessage.error(e.response?.data?.msg || "加载失败");
  } finally {
    loading.value = false;
  }
}

onMounted(() => {
  loadAlerts();
});
</script>

<style scoped>
.page {
  padding: 0;
}
.low-stock {
  color: var(--color-danger);
  font-weight: 600;
}
</style>
