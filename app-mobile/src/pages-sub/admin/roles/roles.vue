<template>
    <view class="rm-page">
        <page-header title="岗位管理" @back="goBack" />

        <view class="rm-summary">
            <view class="rm-summary-head">
                <view><text class="rm-summary-title">岗位与权限概览</text><text class="rm-summary-sub">真实岗位数据</text></view>
                <view class="rm-summary-icon"><image src="/static/icons/fn-role.svg" mode="aspectFit" /></view>
            </view>
            <view class="rm-metrics">
                <view class="rm-metric rm-metric--total"><text class="rm-metric-value">{{ totalRoleCount }}</text><text class="rm-metric-label">岗位总数</text></view>
                <view class="rm-metric rm-metric--on"><text class="rm-metric-value">{{ activeCount }}</text><text class="rm-metric-label">启用中</text></view>
                <view class="rm-metric rm-metric--off"><text class="rm-metric-value">{{ disabledCount }}</text><text class="rm-metric-label">已停用</text></view>
                <view class="rm-metric rm-metric--perm"><text class="rm-metric-value">{{ permissionTotal }}</text><text class="rm-metric-label">授权项</text></view>
            </view>
        </view>

        <view class="rm-toolbar">
            <view class="rm-search">
                <image class="rm-search-icon" src="/static/icons/ic/search.svg" mode="aspectFit" />
                <input class="rm-search-input" v-model="keyword" type="text" placeholder="搜索岗位名称" placeholder-class="rm-placeholder" />
                <image class="rm-search-clear" v-if="keyword" @tap="clearSearch" src="/static/icons/ic/clear.svg" mode="aspectFit" />
            </view>
            <view class="rm-add" v-if="canManageRoles" @tap="handleCreate"><text class="rm-add-icon">+</text><text>新建岗位</text></view>
        </view>

        <scroll-view class="rm-tabs" scroll-x :show-scrollbar="false">
            <view v-for="f in statusFilters" :key="f.value" class="rm-tab" :class="{ 'rm-tab--active': activeStatus === f.value }" @tap="activeStatus = f.value">{{ f.label }}</view>
        </scroll-view>

        <view class="rm-list-head"><text class="rm-list-title">岗位列表</text><text class="rm-list-count">{{ filteredList.length }} 个</text></view>
        <text class="rm-readonly" v-if="!canManageRoles">仅超级管理员和管理员可修改岗位权限</text>

        <view class="rm-loading" v-if="loading && list.length === 0">加载中...</view>
        <view class="rm-list" v-else-if="filteredList.length > 0">
            <view class="rm-card" v-for="role in filteredList" :key="role.created ? role.id : role.code">
                <view class="rm-card-top">
                    <view class="rm-title-wrap">
                        <view class="rm-title-row">
                            <text class="rm-name">{{ role.name || '未命名岗位' }}</text>
                            <text class="rm-builtin" v-if="role.builtin">内置</text>
                        </view>
                    </view>
                    <text class="rm-status" :class="role.status === 1 ? 'rm-status--on' : 'rm-status--off'">{{ role.status === 1 ? '启用' : '停用' }}</text>
                </view>

                <text class="rm-desc" v-if="role.remark">{{ role.remark }}</text>

                <view class="rm-meta">
                    <view class="rm-meta-item"><text class="rm-meta-value">{{ role.permissions?.length || 0 }}</text><text class="rm-meta-label">权限</text></view>
                    <view class="rm-meta-item"><text class="rm-meta-value">{{ scopeLabel(role.dataScope) }}</text><text class="rm-meta-label">数据范围</text></view>
                    <view class="rm-meta-item" :class="{ 'rm-meta-item--link': role.code !== 'SUPER_ADMIN' && canManageRoles }" @tap.stop="handleEditRow(role)">
                        <text class="rm-meta-value" :class="{ 'rm-meta-value--link': role.code !== 'SUPER_ADMIN' && canManageRoles, 'rm-meta-value--muted': role.code === 'SUPER_ADMIN' || !canManageRoles }">{{ role.code === 'SUPER_ADMIN' ? '全部权限' : '修改权限' }}</text>
                        <text class="rm-meta-label">{{ role.code === 'SUPER_ADMIN' ? '不可修改' : (canManageRoles ? '权限配置' : '不可操作') }}</text>
                    </view>
                </view>

                <view class="rm-actions" v-if="canManageRoles && role.created && role.code !== 'SUPER_ADMIN'" @tap.stop>
                    <text class="rm-action" @tap.stop="handleToggleStatus(role)">{{ role.status === 1 ? '停用' : '启用' }}</text>
                    <text class="rm-action rm-action--danger" @tap.stop="handleDelete(role)">删除</text>
                </view>
            </view>
        </view>

        <view class="rm-empty" v-else-if="!loading">
            <image class="rm-empty-icon" src="/static/icons/fn-role.svg" mode="aspectFit" />
            <text class="rm-empty-title">没有匹配的岗位</text>
            <text class="rm-empty-sub">调整搜索关键词或状态筛选</text>
        </view>

        <view class="rm-bottom-space"></view>
    </view>
</template>

<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { rolesApi, type RoleInfo } from '@/api/modules/roles'
import { BUILTIN_ROLES, type BuiltinRole } from '@/config/builtin-roles'
import { usePermissionGate } from '@/composables/usePermissionGate'
import { useUserStore } from '@/stores/user'

const { buttonGate } = usePermissionGate()
const userStore = useUserStore()
const gateCreate = buttonGate(['system:role:create'])
const gateEdit = buttonGate(['system:role:edit'])
const canManageRoles = computed(() => {
    const roles = userStore.user?.roles || []
    return roles.includes('SUPER_ADMIN') || roles.includes('ADMIN')
})

const statusFilters = [
  { label: '全部', value: '' },
  { label: '启用', value: 1 },
  { label: '停用', value: 0 },
] as const

interface RoleRow extends RoleInfo {
  builtin: boolean
  created: boolean
  preset?: BuiltinRole
}

const list = ref<RoleInfo[]>([])
const keyword = ref('')
const activeStatus = ref<'' | 0 | 1>('')
const loading = ref(false)

function findBuiltinRole(preset: BuiltinRole): RoleInfo | undefined {
    const codes = [preset.code, ...(preset.aliases || [])]
    return list.value.find(role => codes.includes(role.code) || role.name === preset.name)
}
const allRows = computed<RoleRow[]>(() => {
  const used = new Set<number>()
  const rows: RoleRow[] = []
  for (const preset of BUILTIN_ROLES) {
    const actual = findBuiltinRole(preset)
    if (actual) {
      used.add(actual.id)
      rows.push({ ...actual, builtin: true, created: true, preset })
    } else {
      rows.push({
        id: 0,
        name: preset.name,
        code: preset.code,
        remark: preset.description,
        status: 1,
        permissions: preset.permissions,
        dataScope: preset.dataScope,
        builtin: true,
        created: false,
        preset,
      })
    }
  }
  for (const role of list.value) {
    if (!used.has(role.id)) rows.push({ ...role, builtin: false, created: true })
  }
  return rows
})
const totalRoleCount = computed(() => allRows.value.length)
const activeCount = computed(() => allRows.value.filter(r => r.status === 1).length)
const disabledCount = computed(() => allRows.value.filter(r => r.status !== 1).length)
const permissionTotal = computed(() => allRows.value.reduce((sum, r) => sum + (r.permissions?.length || 0), 0))
const filteredList = computed(() => {
  const k = keyword.value.trim().toLowerCase()
  return allRows.value.filter(role => {
    if (activeStatus.value !== '' && role.status !== activeStatus.value) return false
    if (!k) return true
    return [role.name, role.remark].some(v => String(v || '').toLowerCase().includes(k))
  })
})

const SCOPE_LABELS: Record<string, string> = {
  ALL: '全部数据', DEPARTMENT: '本部门', STORE: '本门店', SELF: '仅本人', CUSTOMER: '指定客户',
}

function scopeLabel(scope?: string): string {
  return SCOPE_LABELS[scope || 'SELF'] || scope || '—'
}
function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/functions/functions' })
}
function showGateDenied(gate: { hint: string }) {
  uni.showToast({ title: gate.hint || '当前账号没有该操作权限', icon: 'none' })
}
function requireManageRoles(): boolean {
  if (canManageRoles.value) return true
  uni.showToast({ title: '仅超级管理员和管理员可修改岗位权限', icon: 'none' })
  return false
}
function handleCreate() {
  if (!requireManageRoles()) return
  if (!gateCreate.value.enabled) { showGateDenied(gateCreate.value); return }
  uni.navigateTo({ url: '/pages-sub/admin/roles/role-edit' })
}
function handleEdit(role: RoleInfo) {
  if (!requireManageRoles()) return
  if (!gateEdit.value.enabled) { showGateDenied(gateEdit.value); return }
  uni.navigateTo({ url: `/pages-sub/admin/roles/role-edit?id=${role.id}` })
}
function handleEditRow(role: RoleRow) {
  if (role.code === 'SUPER_ADMIN') {
    uni.showToast({ title: '超级管理员拥有全部权限，不可修改', icon: 'none' })
    return
  }
  if (!requireManageRoles()) return
  if (role.created) {
    handleEdit(role)
    return
  }
  if (role.preset) {
    if (!gateEdit.value.enabled) { showGateDenied(gateEdit.value); return }
    uni.navigateTo({ url: `/pages-sub/admin/roles/role-edit?preset=${role.preset.key}` })
  }
}
function clearSearch() { keyword.value = '' }

async function loadList() {
  loading.value = true
  try {
    const result = await rolesApi.list()
    list.value = result.list
  } catch (e) {
    list.value = []
    uni.showToast({ title: '加载岗位失败', icon: 'none' })
  } finally {
    loading.value = false
  }
}

async function handleToggleStatus(role: RoleInfo) {
  if (!requireManageRoles()) return
  if (role.code === 'SUPER_ADMIN') {
    uni.showToast({ title: '超级管理员岗位不可停用', icon: 'none' })
    return
  }
  if (!gateEdit.value.enabled) { showGateDenied(gateEdit.value); return }
  const next = role.status === 1 ? 'DISABLED' : 'ACTIVE'
  try {
    await rolesApi.setStatus(role.id, next)
    uni.showToast({ title: next === 'DISABLED' ? '已停用' : '已启用', icon: 'success' })
    await loadList()
  } catch (e) {
    uni.showToast({ title: '操作失败', icon: 'none' })
  }
}

async function handleDelete(role: RoleInfo) {
  if (!requireManageRoles()) return
  if (role.code === 'SUPER_ADMIN') {
    uni.showToast({ title: '超级管理员岗位不可删除', icon: 'none' })
    return
  }
  if (!gateEdit.value.enabled) { showGateDenied(gateEdit.value); return }
  try {
    await rolesApi.remove(role.id)
    uni.showToast({ title: '删除成功', icon: 'success' })
    await loadList()
  } catch (e) {
    uni.showToast({ title: '删除失败', icon: 'none' })
  }
}

onMounted(loadList)
</script>

<style lang="scss" scoped>
.rm-page{min-height:100vh;background: transparent;padding-bottom:calc(40rpx + env(safe-area-inset-bottom))}
.rm-summary{margin:$uni-spacing-base;padding:24rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;box-shadow:$uni-shadow-card-sm}
.rm-summary-head{display:flex;align-items:center;justify-content:space-between}.rm-summary-title{display:block;font-size:$zx-font-subtitle;font-weight:700;color:$uni-text-color}.rm-summary-sub{display:block;margin-top:5rpx;font-size:$zx-font-micro;color:$uni-gray-400}
.rm-summary-icon{width:62rpx;height:62rpx;border-radius:50%;background:$uni-color-primary-soft;display:flex;align-items:center;justify-content:center}.rm-summary-icon image{width:36rpx;height:36rpx}
.rm-metrics{display:flex;gap:8rpx;margin-top:18rpx}.rm-metric{flex:1;min-width:0;padding:14rpx 4rpx;border-radius:$uni-border-radius-base;display:flex;flex-direction:column;align-items:center;gap:4rpx}.rm-metric--total{background:$uni-color-primary-soft}.rm-metric--on{background:$uni-color-success-soft}.rm-metric--off{background:$uni-color-warning-soft}.rm-metric--perm{background:$uni-bg-color-page}
.rm-metric-value{font-size:$zx-font-body;font-weight:800;color:$uni-text-color;font-family:'SF Mono','Fira Code',monospace}.rm-metric-label{font-size:$zx-font-micro;color:$uni-gray-400}
.rm-toolbar{display:flex;gap:12rpx;margin:18rpx $uni-spacing-base 0}.rm-search{flex:1;min-width:0;height:72rpx;display:flex;align-items:center;gap:10rpx;padding:0 20rpx;background:$uni-bg-color;border-radius:36rpx;border:1rpx solid $zx-black-30}.rm-search-icon{width:26rpx;height:26rpx;flex-shrink:0}.rm-search-input{flex:1;min-width:0;font-size:$zx-font-caption;color:$uni-text-color}.rm-placeholder{color:$uni-gray-300}.rm-search-clear{width:24rpx;height:24rpx;opacity:.6}
.rm-add{height:72rpx;padding:0 20rpx;border-radius:36rpx;background:$uni-color-primary;color:$uni-text-color-inverse;display:flex;align-items:center;gap:6rpx;font-size:$zx-font-caption;font-weight:600;flex-shrink:0}.rm-add-icon{font-size:$zx-font-title;line-height:1;margin-top:-4rpx}
.rm-tabs{white-space:nowrap;padding:16rpx $uni-spacing-base 0}.rm-tab{display:inline-flex;align-items:center;height:52rpx;padding:0 22rpx;margin-right:10rpx;border-radius:$uni-border-radius-pill;background:$uni-bg-color;border:1rpx solid $zx-black-30;font-size:$zx-font-caption;color:$uni-gray-500}.rm-tab--active{background:$uni-text-color;border-color:$uni-text-color;color:$uni-text-color-inverse;font-weight:600}
.rm-list-head{display:flex;justify-content:space-between;margin:18rpx $uni-spacing-base 10rpx}.rm-list-title{font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.rm-list-count{font-size:$zx-font-micro;color:$uni-gray-400}.rm-loading{padding:80rpx 0;text-align:center;font-size:$zx-font-caption;color:$uni-gray-400}
.rm-readonly{display:block;margin:0 $uni-spacing-base 10rpx;padding:12rpx 16rpx;border-radius:$uni-border-radius-base;background:$uni-color-warning-soft;color:$uni-color-warning;font-size:$zx-font-micro}
.rm-list{padding:0 $uni-spacing-base}.rm-card{padding:20rpx;margin-bottom:14rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;box-shadow:$uni-shadow-card-sm}
.rm-card-top{display:flex;justify-content:space-between;gap:12rpx}.rm-title-wrap{flex:1;min-width:0}.rm-title-row{display:flex;align-items:center;gap:8rpx;flex-wrap:wrap}.rm-name{font-size:$zx-font-body;font-weight:700;color:$uni-text-color;word-break:break-all}.rm-builtin{flex-shrink:0;padding:2rpx 8rpx;border-radius:$uni-border-radius-pill;background:$uni-color-primary-soft;color:$uni-color-primary;font-size:$zx-font-micro;font-weight:600}
.rm-status{flex-shrink:0;height:max-content;padding:4rpx 12rpx;border-radius:$uni-border-radius-pill;font-size:$zx-font-micro;font-weight:600}.rm-status--on{background:$uni-color-success-soft;color:$uni-color-success}.rm-status--off{background:$uni-color-warning-soft;color:$uni-color-warning}
.rm-desc{display:block;margin-top:10rpx;font-size:$zx-font-micro;line-height:1.5;color:$uni-gray-500}
.rm-meta{display:flex;gap:8rpx;margin-top:14rpx}.rm-meta-item{flex:1;min-width:0;padding:12rpx 6rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;display:flex;flex-direction:column;align-items:center;gap:4rpx}.rm-meta-item--link{background:$uni-color-primary-soft}.rm-meta-value{max-width:100%;font-size:$zx-font-caption;font-weight:700;color:$uni-text-color;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.rm-meta-value--link{color:$uni-color-primary}.rm-meta-value--muted{color:$uni-gray-400;font-weight:600}.rm-meta-label{font-size:$zx-font-micro;color:$uni-gray-400}
.rm-actions{display:flex;flex-wrap:wrap;gap:6rpx;margin-top:14rpx;padding-top:12rpx;border-top:1rpx solid $uni-gray-50;justify-content:flex-end}.rm-action{padding:8rpx 16rpx;border-radius:$uni-border-radius-pill;background:$uni-bg-color-page;color:$uni-gray-500;font-size:$zx-font-micro}.rm-action--primary{background:$uni-color-primary;color:$uni-text-color-inverse}.rm-action--danger{background:$uni-color-error-soft;color:$uni-color-error}
.rm-empty{display:flex;flex-direction:column;align-items:center;margin:$uni-spacing-base;padding:60rpx 30rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;text-align:center}.rm-empty-icon{width:84rpx;height:84rpx;opacity:.55}.rm-empty-title{margin-top:16rpx;font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.rm-empty-sub{margin-top:8rpx;font-size:$zx-font-micro;color:$uni-gray-400}
.rm-bottom-space{height:calc(30rpx + env(safe-area-inset-bottom))}
</style>
