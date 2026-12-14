<template>
  <view class="employees-page">
    <page-header title="员工管理" @back="goBack">
      <template #right>
        <text class="header-add" @tap="openCreate">＋</text>
      </template>
    </page-header>

    <!-- 概览 -->
    <view class="emp-summary">
      <view class="summary-item">
        <text class="summary-value">{{ allEmployees.length }}</text>
        <text class="summary-label">员工总数</text>
      </view>
      <view class="summary-divider"></view>
      <view class="summary-item">
        <text class="summary-value summary-value--active">{{ activeCount }}</text>
        <text class="summary-label">在职</text>
      </view>
      <view class="summary-divider"></view>
      <view class="summary-item">
        <text class="summary-value summary-value--inactive">{{ inactiveCount }}</text>
        <text class="summary-label">离职</text>
      </view>
    </view>

    <!-- 搜索与筛选 -->
    <view class="toolbar">
      <view class="search-input-wrap">
        <image class="search-icon ic" src="/static/icons/ic/search.svg" mode="aspectFit"/>
        <input
          class="search-input"
          v-model="keyword"
          type="text"
          placeholder="搜索姓名 / 手机号"
          placeholder-class="search-placeholder"
        />
        <text class="search-clear" v-if="keyword" @tap="keyword = ''">×</text>
      </view>
      <view class="filter-bar">
        <view
          v-for="item in filterOptions"
          :key="item.value"
          class="filter-item"
          :class="{ 'filter-item--active': activeFilter === item.value }"
          @tap="activeFilter = item.value"
        >
          <text class="filter-text">{{ item.label }}</text>
          <text class="filter-count">{{ filterCount(item.value) }}</text>
        </view>
      </view>
    </view>

    <!-- 新建 / 编辑 -->
    <view class="form-panel" v-if="formMode">
      <view class="form-head">
        <text class="form-title">{{ formMode === 'create' ? '新增员工' : '编辑员工' }}</text>
        <text class="form-cancel" @tap="closeForm">取消</text>
      </view>

      <view class="form-row">
        <text class="form-label">姓名</text>
        <input class="form-input" v-model="form.realName" placeholder="请输入员工姓名" placeholder-class="form-placeholder" />
      </view>
      <view class="form-row">
        <text class="form-label">手机号</text>
        <input class="form-input" v-model="form.mobile" type="number" maxlength="11" placeholder="手机号即登录账号" placeholder-class="form-placeholder" />
      </view>
      <view class="form-row">
        <text class="form-label">岗位</text>
        <picker class="form-picker" :range="roleOptions" range-key="label" :value="roleIndex" @change="onRolePick">
          <view class="picker-value" :class="{ 'picker-value--placeholder': !form.roleId }">{{ selectedRoleLabel }}</view>
        </picker>
      </view>
      <view class="form-row">
        <text class="form-label">门店</text>
        <picker class="form-picker" :range="storeOptions" range-key="label" :value="storeIndex" @change="onStorePick">
          <view class="picker-value" :class="{ 'picker-value--placeholder': !form.storeId }">{{ selectedStoreLabel }}</view>
        </picker>
      </view>
      <view class="form-row" v-if="formMode === 'create'">
        <text class="form-label">初始密码</text>
        <input class="form-input" v-model="form.password" password placeholder="留空自动生成" placeholder-class="form-placeholder" />
      </view>

      <button class="save-btn" :disabled="saving" @tap="saveEmployee">{{ saving ? '保存中...' : '保存' }}</button>
    </view>

    <!-- 新建成功后的初始密码，只展示一次 -->
    <view class="credential-panel" v-if="createdCredential">
      <view class="credential-head">
        <text class="credential-title">员工已创建</text>
        <text class="credential-close" @tap="createdCredential = null">×</text>
      </view>
      <view class="credential-line">
        <text class="credential-label">手机号</text>
        <text class="credential-value">{{ createdCredential.username }}</text>
      </view>
      <view class="credential-line" v-if="createdCredential.password">
        <text class="credential-label">初始密码</text>
        <text class="credential-value">{{ createdCredential.password }}</text>
      </view>
      <text class="credential-copy" @tap="copyCredential">复制账号密码</text>
    </view>

    <!-- 员工列表 -->
    <view class="employee-panel" v-if="filteredEmployees.length > 0">
      <view class="employee-row" v-for="item in filteredEmployees" :key="item.id">
        <view class="employee-main" @tap="toggleDetail(item)">
          <view class="employee-avatar">
            <text class="avatar-text">{{ item.name?.charAt(0) || '员' }}</text>
          </view>
          <view class="employee-identity">
            <view class="name-line">
              <text class="employee-name">{{ item.name }}</text>
              <text class="status-dot" :class="item.status === 'active' ? 'status-dot--active' : 'status-dot--inactive'"></text>
            </view>
            <text class="employee-account">{{ item.phone || '未绑定手机号' }}</text>
          </view>
          <view class="employee-role" v-if="roleText(item) !== '未配置岗位'">{{ roleText(item) }}</view>
          <text class="employee-chevron">{{ detailId === item.id ? '⌃' : '⌄' }}</text>
        </view>

        <view class="employee-meta">
          <text class="meta-text">{{ storeText(item) }}</text>
        </view>

        <view class="employee-detail" v-if="detailId === item.id">
          <view class="detail-grid">
            <view class="detail-item">
              <text class="detail-label">手机号</text>
              <text class="detail-value">{{ item.phone || '未绑定' }}</text>
            </view>
            <view class="detail-item">
              <text class="detail-label">岗位</text>
              <text class="detail-value">{{ roleText(item) }}</text>
            </view>
            <view class="detail-item">
              <text class="detail-label">门店</text>
              <text class="detail-value">{{ storeText(item) }}</text>
            </view>
            <view class="detail-item">
              <text class="detail-label">状态</text>
              <text class="detail-value">{{ item.status === 'active' ? '在职' : '离职' }}</text>
            </view>
          </view>
          <view class="detail-actions">
            <button class="detail-btn" @tap.stop="openEdit(item)">编辑</button>
            <button
              class="detail-btn"
              :class="item.status === 'active' ? 'detail-btn--danger' : 'detail-btn--success'"
              @tap.stop="toggleStatus(item)"
            >
              {{ item.status === 'active' ? '离职' : '复职' }}
            </button>
          </view>
        </view>
      </view>
    </view>

    <view class="empty-state" v-else-if="!loading">
      <image class="empty-icon ic" src="/static/icons/ic/empty.svg" mode="aspectFit"/>
      <text class="empty-text">{{ keyword ? '没有匹配的员工' : '暂无员工' }}</text>
    </view>

    <view class="loading-state" v-if="loading">
      <view class="loading-spinner"></view>
      <text class="loading-text">加载中...</text>
    </view>

    <view class="safe-bottom"></view>
  </view>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { employeeApi, type Employee } from '@/api/modules/employees'
import { rolesApi, type RoleInfo } from '@/api/modules/roles'
import { storesApi, type StoreInfo } from '@/api/modules/stores'
import { BUILTIN_ROLES, type BuiltinRole } from '@/config/builtin-roles'

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/functions/functions' })
}

const allEmployees = ref<Employee[]>([])
const roles = ref<RoleInfo[]>([])
const stores = ref<StoreInfo[]>([])
const loading = ref(false)
const saving = ref(false)
const keyword = ref('')
const activeFilter = ref<'all' | 'active' | 'inactive'>('all')
const detailId = ref<number | null>(null)
const formMode = ref<'create' | 'edit' | null>(null)
const editingId = ref<number | null>(null)
const createdCredential = ref<{ username: string; password: string } | null>(null)

const form = reactive({
  realName: '',
  mobile: '',
  roleId: '',
  storeId: '',
  password: '',
})

const filterOptions = [
  { label: '全部', value: 'all' as const },
  { label: '在职', value: 'active' as const },
  { label: '离职', value: 'inactive' as const },
]

const activeCount = computed(() => allEmployees.value.filter((item) => item.status === 'active').length)
const inactiveCount = computed(() => allEmployees.value.filter((item) => item.status === 'inactive').length)

function filterCount(value: 'all' | 'active' | 'inactive'): number {
  if (value === 'active') return activeCount.value
  if (value === 'inactive') return inactiveCount.value
  return allEmployees.value.length
}

const roleMap = computed(() => {
  const map = new Map<string, string>()
  roles.value.forEach((role) => {
    if (role.code) map.set(role.code, role.name)
  })
  return map
})

const builtinRoleMap = computed(() => {
  const map = new Map<string, BuiltinRole>()
  BUILTIN_ROLES.forEach((preset) => {
    map.set(preset.code, preset)
    preset.aliases?.forEach((code) => map.set(code, preset))
  })
  return map
})

const storeMap = computed(() => {
  const map = new Map<number, string>()
  stores.value.forEach((store) => map.set(store.id, store.name))
  return map
})

const filteredEmployees = computed(() => {
  const k = keyword.value.trim().toLowerCase()
  return allEmployees.value.filter((item) => {
    if (activeFilter.value !== 'all' && item.status !== activeFilter.value) return false
    if (!k) return true
    return [
      item.name,
      item.phone,
      roleText(item),
      storeText(item),
    ].some((value) => String(value || '').toLowerCase().includes(k))
  })
})

const defaultStore = computed(() => stores.value.find((store) => store.isDefault) || stores.value[0])
const defaultStoreName = computed(() => defaultStore.value?.name || '默认门店')

const roleOptions = computed(() => {
  const options: Array<{ label: string; value: string; presetKey?: string }> = []
  const usedIds = new Set<number>()
  for (const preset of BUILTIN_ROLES) {
    const codes = [preset.code, ...(preset.aliases || [])]
    const actual = roles.value.find((role) => codes.includes(role.code) || role.name === preset.name)
    if (actual) {
      usedIds.add(actual.id)
      options.push({ label: actual.name || preset.name, value: String(actual.id), presetKey: preset.key })
    } else {
      options.push({ label: preset.name, value: `preset:${preset.key}`, presetKey: preset.key })
    }
  }
  roles.value.forEach((role) => {
    if (!usedIds.has(role.id)) options.push({ label: role.name, value: String(role.id) })
  })
  return options
})

const storeOptions = computed(() => stores.value.map((store) => ({ label: store.name, value: String(store.id) })))

const roleIndex = computed(() => {
  const index = roleOptions.value.findIndex((option) => option.value === form.roleId)
  return index < 0 ? 0 : index
})

const storeIndex = computed(() => {
  const index = storeOptions.value.findIndex((option) => option.value === form.storeId)
  return index < 0 ? 0 : index
})

const selectedRoleLabel = computed(() => roleOptions.value[roleIndex.value]?.label || '暂无系统岗位')
const selectedStoreLabel = computed(() => storeOptions.value[storeIndex.value]?.label || defaultStoreName.value)

/** 新员工默认带业务员岗位，避免误选超级管理员 */
function defaultRoleValue(): string {
  return roleOptions.value.find((option) => option.presetKey === 'sales-staff')?.value
    || roleOptions.value[0]?.value
    || ''
}

function roleValueForEmployee(item: Employee): string {
  const roleIds = String(item.roleIds || '').split(',').map((id) => id.trim()).filter(Boolean)
  for (const id of roleIds) {
    const matched = roleOptions.value.find((option) => option.value === id)
    if (matched) return matched.value
  }
  const codes = String(item.roleCodes || '').split(',').map((code) => code.trim()).filter(Boolean)
  for (const code of codes) {
    const preset = builtinRoleMap.value.get(code)
    if (!preset) continue
    const matched = roleOptions.value.find((option) => option.presetKey === preset.key)
    if (matched) return matched.value
  }
  if (item.roleName) {
    const matched = roleOptions.value.find((option) => option.label === item.roleName)
    if (matched) return matched.value
  }
  return defaultRoleValue()
}

function roleText(item: Employee): string {
  if (item.positionName) return item.positionName
  if (item.roleName) return item.roleName
  const firstCode = String(item.roleCodes || '').split(',').map((code) => code.trim()).filter(Boolean)[0]
  if (firstCode && roleMap.value.has(firstCode)) return roleMap.value.get(firstCode)!
  if (firstCode && builtinRoleMap.value.has(firstCode)) return builtinRoleMap.value.get(firstCode)!.name
  return '未配置岗位'
}

function storeText(item: Employee): string {
  if (item.storeName) return item.storeName
  if (item.storeId && storeMap.value.has(Number(item.storeId))) return storeMap.value.get(Number(item.storeId))!
  return defaultStoreName.value
}

function toggleDetail(item: Employee) {
  detailId.value = detailId.value === item.id ? null : item.id
}

function resetForm() {
  form.realName = ''
  form.mobile = ''
  form.roleId = ''
  form.storeId = ''
  form.password = ''
}

function openCreate() {
  resetForm()
  editingId.value = null
  formMode.value = 'create'
  createdCredential.value = null
  form.roleId = defaultRoleValue()
  form.storeId = defaultStore.value ? String(defaultStore.value.id) : ''
  uni.pageScrollTo({ scrollTop: 0, duration: 200 })
}

function openEdit(item: Employee) {
  resetForm()
  editingId.value = item.id
  formMode.value = 'edit'
  form.realName = item.name
  form.mobile = item.phone || ''
  form.roleId = roleValueForEmployee(item)
  form.storeId = item.storeId ? String(item.storeId) : (defaultStore.value ? String(defaultStore.value.id) : '')
  detailId.value = item.id
  uni.pageScrollTo({ scrollTop: 0, duration: 200 })
}

function closeForm() {
  formMode.value = null
  editingId.value = null
  saving.value = false
}

function onRolePick(event: any) {
  form.roleId = roleOptions.value[Number(event.detail.value)]?.value || ''
}

function onStorePick(event: any) {
  form.storeId = storeOptions.value[Number(event.detail.value)]?.value || ''
}

function validateForm(): boolean {
  if (!form.realName.trim()) {
    uni.showToast({ title: '请输入员工姓名', icon: 'none' })
    return false
  }
  if (!/^1[3-9]\d{9}$/.test(form.mobile.trim())) {
    uni.showToast({ title: '请输入正确的手机号', icon: 'none' })
    return false
  }
  if (formMode.value === 'create') {
    const password = form.password.trim()
    if (password) {
      if (password.length < 8 || !/[a-zA-Z]/.test(password) || !/[0-9]/.test(password) || !/[^a-zA-Z0-9]/.test(password)) {
        uni.showToast({ title: '密码需8位以上，含字母、数字和特殊字符', icon: 'none' })
        return false
      }
    }
  }
  return true
}

async function resolveRoleId(value: string): Promise<number | undefined> {
  if (!value) return undefined
  if (!value.startsWith('preset:')) {
    const id = Number(value)
    return Number.isFinite(id) && id > 0 ? id : undefined
  }
  const preset = BUILTIN_ROLES.find((item) => item.key === value.slice('preset:'.length))
  if (!preset) return undefined
  const codes = [preset.code, ...(preset.aliases || [])]
  const existing = roles.value.find((role) => codes.includes(role.code) || role.name === preset.name)
  if (existing?.id) return existing.id
  // 内置岗位尚未落库时，按系统模板创建后再绑定
  const created: any = await rolesApi.create({
    name: preset.name,
    code: preset.code,
    remark: preset.description,
    permissions: preset.permissions,
    dataScope: preset.dataScope,
    status: 1,
  })
  const id = Number(created?.id ?? created?.roleId ?? 0)
  if (id > 0) roles.value = [...roles.value, { ...preset, id, name: preset.name, code: preset.code } as unknown as RoleInfo]
  return id > 0 ? id : undefined
}

async function saveEmployee() {
  if (saving.value || !validateForm()) return
  saving.value = true
  try {
    if (formMode.value === 'create') {
      const mobile = form.mobile.trim()
      const roleId = await resolveRoleId(form.roleId)
      const result = await employeeApi.addEmployee({
        username: mobile,
        realName: form.realName.trim(),
        mobile,
        roleId,
        storeId: form.storeId ? Number(form.storeId) : undefined,
        password: form.password.trim() || undefined,
      })
      createdCredential.value = {
        username: mobile,
        password: String(result?.initialPassword || form.password.trim() || ''),
      }
      uni.showToast({ title: '创建成功', icon: 'success' })
    } else if (editingId.value) {
      const mobile = form.mobile.trim()
      const roleId = await resolveRoleId(form.roleId)
      await employeeApi.updateEmployee(editingId.value, {
        username: mobile,
        realName: form.realName.trim(),
        mobile,
        roleId: roleId ?? null,
        storeId: form.storeId ? Number(form.storeId) : undefined,
      })
      uni.showToast({ title: '保存成功', icon: 'success' })
    }
    closeForm()
    await loadEmployees()
  } catch (err: any) {
    uni.showToast({ title: String(err?.message || '保存失败'), icon: 'none' })
  } finally {
    saving.value = false
  }
}

function copyCredential() {
  if (!createdCredential.value) return
  const lines = [`账号：${createdCredential.value.username}`]
  if (createdCredential.value.password) lines.push(`密码：${createdCredential.value.password}`)
  uni.setClipboardData({
    data: lines.join('\n'),
    success: () => uni.showToast({ title: '已复制', icon: 'success' }),
  })
}

async function toggleStatus(item: Employee) {
  const next = item.status === 'active' ? 'inactive' : 'active'
  try {
    await employeeApi.toggleStatus(item.id, next)
    item.status = next
    uni.showToast({ title: next === 'active' ? '复职成功' : '离职成功', icon: 'success' })
  } catch (err) {
    uni.showToast({ title: next === 'active' ? '复职失败' : '离职失败', icon: 'none' })
  }
}

async function loadEmployees() {
  if (loading.value) return
  loading.value = true
  try {
    const result = await employeeApi.getEmployees({ page: 1, pageSize: 200 })
    allEmployees.value = result.records
  } catch (err) {
    uni.showToast({ title: '加载失败', icon: 'none' })
  } finally {
    loading.value = false
  }
}

async function loadOptions() {
  const [roleResult, storeResult] = await Promise.all([
    rolesApi.list({ page: 1, pageSize: 100 }).catch(() => ({ list: [] as RoleInfo[], total: 0 })),
    storesApi.list({ page: 1, pageSize: 100 }).catch(() => ({ list: [] as StoreInfo[], total: 0 })),
  ])
  roles.value = roleResult.list || []
  stores.value = storeResult.list || []
}

onMounted(() => {
  loadEmployees()
  loadOptions()
})
</script>

<style lang="scss" scoped>
.employees-page {
  min-height: 100vh;
  background: transparent;
  padding-bottom: env(safe-area-inset-bottom);
}

.header-add {
  width: 64rpx;
  height: 64rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-headline;
  line-height: 1;
  color: $uni-color-primary;
  font-weight: 400;
}

.emp-summary {
  display: flex;
  align-items: center;
  margin: 24rpx 32rpx 0;
  padding: 28rpx 16rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card;
}

.summary-item {
  flex: 1;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6rpx;
}

.summary-value {
  font-size: $zx-font-headline;
  font-weight: 700;
  color: $uni-gray-700;
  line-height: 1.1;
}

.summary-value--active { color: $uni-color-success; }
.summary-value--inactive { color: $uni-gray-400; }

.summary-label {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.summary-divider {
  width: 1rpx;
  height: 48rpx;
  background: $uni-gray-100;
}

.toolbar {
  margin: 20rpx 32rpx 0;
}

.search-input-wrap {
  display: flex;
  align-items: center;
  height: 76rpx;
  padding: 0 24rpx;
  background: $uni-bg-color;
  border-radius: 38rpx;
  border: 1rpx solid $zx-black-30;
}

.search-icon {
  width: 34rpx;
  height: 34rpx;
  margin-right: 12rpx;
}

.search-input {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-body;
  color: $uni-gray-700;
}

.search-placeholder {
  color: $uni-gray-300;
  font-size: $zx-font-body;
}

.search-clear {
  width: 44rpx;
  text-align: center;
  font-size: $zx-font-title;
  color: $uni-gray-300;
}

.filter-bar {
  display: flex;
  gap: 14rpx;
  margin-top: 18rpx;
}

.filter-item {
  display: flex;
  align-items: center;
  gap: 8rpx;
  padding: 10rpx 22rpx;
  border-radius: 999rpx;
  background: rgba(255, 255, 255, 0.7);
  border: 1rpx solid $zx-black-30;
}

.filter-item--active {
  background: $uni-color-primary;
  border-color: $uni-color-primary;
}

.filter-text {
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.filter-count {
  font-size: $zx-font-micro;
  color: $uni-gray-300;
}

.filter-item--active .filter-text,
.filter-item--active .filter-count {
  color: $uni-text-color-inverse;
}

.form-panel,
.credential-panel {
  margin: 20rpx 32rpx 0;
  padding: 24rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card;
}

.form-head,
.credential-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-bottom: 12rpx;
}

.form-title,
.credential-title {
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-gray-700;
}

.form-cancel,
.credential-close {
  font-size: $zx-font-body;
  color: $uni-gray-400;
  padding: 4rpx 8rpx;
}

.form-row {
  display: flex;
  align-items: center;
  min-height: 88rpx;
  border-bottom: 1rpx dashed $uni-gray-100;
}

.form-row:last-of-type {
  border-bottom: none;
}

.form-label {
  width: 150rpx;
  flex-shrink: 0;
  font-size: $zx-font-body;
  color: $uni-gray-500;
}

.form-input,
.form-picker {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-body;
  color: $uni-gray-700;
}

.form-picker {
  padding: 20rpx 0;
}

.picker-value {
  font-size: $zx-font-body;
  color: $uni-gray-700;
}

.picker-value--placeholder {
  color: $uni-gray-300;
}

.form-placeholder {
  color: $uni-gray-300;
  font-size: $zx-font-body;
}

.save-btn {
  width: 100%;
  height: 82rpx;
  margin-top: 20rpx;
  border: none;
  border-radius: 41rpx;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-size: $zx-font-body;
  font-weight: 600;
  line-height: 82rpx;
}

.save-btn::after {
  border: none;
}

.save-btn[disabled] {
  opacity: 0.6;
}

.credential-panel {
  border-color: rgba(58, 157, 92, 0.24);
  background: $uni-color-success-soft;
}

.credential-title {
  color: $uni-color-success;
}

.credential-line {
  display: flex;
  justify-content: space-between;
  padding: 10rpx 0;
}

.credential-label {
  font-size: $zx-font-body;
  color: $uni-gray-500;
}

.credential-value {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-gray-700;
}

.credential-copy {
  display: inline-block;
  margin-top: 10rpx;
  font-size: $zx-font-caption;
  color: $uni-color-primary;
}

.employee-panel {
  margin: 20rpx 32rpx 0;
  padding: 4rpx 24rpx;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card;
}

.employee-row {
  border-bottom: 1rpx dashed $uni-gray-100;
}

.employee-row:last-child {
  border-bottom: none;
}

.employee-main {
  display: flex;
  align-items: center;
  gap: 16rpx;
  padding: 22rpx 0 10rpx;
}

.employee-avatar {
  width: 72rpx;
  height: 72rpx;
  border-radius: 22rpx;
  background: linear-gradient(135deg, $uni-color-primary, #6d9cf7);
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.avatar-text {
  font-size: $zx-font-subtitle;
  font-weight: 600;
  color: $uni-text-color-inverse;
}

.employee-identity {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 4rpx;
}

.name-line {
  display: flex;
  align-items: center;
  gap: 10rpx;
}

.employee-name {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-gray-700;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.status-dot {
  width: 12rpx;
  height: 12rpx;
  border-radius: 50%;
  flex-shrink: 0;
}

.status-dot--active { background: $uni-color-success; }
.status-dot--inactive { background: $uni-gray-300; }

.employee-account {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.employee-role {
  max-width: 150rpx;
  flex-shrink: 0;
  padding: 4rpx 12rpx;
  border-radius: 999rpx;
  background: $uni-color-primary-soft;
  color: $uni-color-primary;
  font-size: $zx-font-micro;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.employee-chevron {
  width: 28rpx;
  flex-shrink: 0;
  text-align: center;
  font-size: $zx-font-body;
  color: $uni-gray-300;
}

.employee-meta {
  display: flex;
  align-items: center;
  gap: 8rpx;
  padding: 0 0 18rpx 88rpx;
}

.meta-text {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.employee-detail {
  margin-bottom: 20rpx;
  padding: 18rpx 20rpx;
  border-radius: $uni-border-radius-sm;
  background: $uni-bg-color-page;
}

.detail-grid {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 16rpx 20rpx;
}

.detail-item {
  display: flex;
  flex-direction: column;
  gap: 4rpx;
  min-width: 0;
}

.detail-label {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
}

.detail-value {
  font-size: $zx-font-caption;
  color: $uni-gray-700;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.detail-actions {
  display: flex;
  gap: 16rpx;
  margin-top: 20rpx;
}

.detail-btn {
  flex: 1;
  height: 64rpx;
  line-height: 64rpx;
  border: none;
  border-radius: 32rpx;
  font-size: $zx-font-body;
  background: $uni-bg-color;
  color: $uni-gray-600;
  box-shadow: 0 2rpx 10rpx rgba(15, 23, 42, 0.06);
}

.detail-btn::after {
  border: none;
}

.detail-btn--danger {
  color: $uni-color-error;
  background: $uni-color-error-soft;
}

.detail-btn--success {
  color: $uni-color-success;
  background: $uni-color-success-soft;
}

.empty-state,
.loading-state {
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 160rpx 0;
}

.empty-icon {
  font-size: $zx-icon-lg;
  color: $uni-gray-300;
  margin-bottom: $uni-spacing-md;
}

.empty-text,
.loading-text {
  font-size: $zx-font-body;
  color: $uni-gray-400;
}

.loading-spinner {
  width: 44rpx;
  height: 44rpx;
  border: 4rpx solid $uni-gray-100;
  border-top-color: $uni-color-primary;
  border-radius: 50%;
  animation: zxSpin 1s linear infinite;
  margin-bottom: 16rpx;
}

.safe-bottom {
  height: 40rpx;
}
</style>
