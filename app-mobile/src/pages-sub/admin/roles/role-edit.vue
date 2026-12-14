<template>
    <view class="role-edit-page">
        <page-header :title="pageTitle" @back="goBack" />

        <view class="form-section">
            <view class="form-item">
                <text class="form-label">岗位名称</text>
                <input class="form-input" type="text" v-model="form.name" placeholder="请输入岗位名称" :disabled="!canEditCurrentRole" />
            </view>
            <view class="form-item form-item--textarea">
                <text class="form-label">备注</text>
                <textarea class="form-textarea" v-model="form.remark" placeholder="请输入备注（选填）" :disabled="!canEditCurrentRole" />
            </view>
            <view class="form-item form-item--switch">
                <text class="form-label">状态</text>
                <switch :checked="form.status === 1" @change="onStatusChange" :color="COLOR_PRIMARY" :disabled="!canEditCurrentRole" />
                <text class="switch-text">{{ isSuperAdminRole ? '超级管理员默认启用' : form.status === 1 ? '启用' : '停用' }}</text>
            </view>
        </view>

        <view class="permission-section" :class="{ 'permission-section--readonly': !canEditCurrentRole }">
            <view class="section-title">
                <view class="section-title-left">
                    <text>权限配置</text>
                    <text class="perm-count">已选 {{ selectedPerms.size }} 项</text>
                </view>
                <view class="expand-all" @tap="toggleExpandAll">
                    <text class="expand-text">{{ allExpanded ? '全部收起' : '全部展开' }}</text>
                </view>
            </view>
            <text class="perm-hint">勾选需要的功能权限；勾选模块会全选该模块。</text>

            <view class="permission-tree">
                <view class="perm-node" v-for="node in permissionTree" :key="node.id">
                    <view class="perm-header" @tap="toggleExpand(node.id)">
                        <view class="perm-check">
                            <checkbox
                                :checked="isNodeChecked(node)"
                                :disabled="node.children?.every(child => child.locked)"
                                @tap.stop="toggleNodeCheck(node)"
                                :color="COLOR_PRIMARY"
                            />
                        </view>
                        <text class="perm-name">{{ node.name }}</text>
                        <text class="expand-icon">{{ expandedSet.has(node.id) ? '-' : '+' }}</text>
                    </view>
                    <view class="perm-children" v-if="expandedSet.has(node.id) && node.children">
                        <view class="perm-child" v-for="child in node.children" :key="child.id">
                            <view class="perm-check">
                                <checkbox
                                    :checked="selectedPerms.has(child.id)"
                                    :disabled="child.locked"
                                    @tap.stop="togglePerm(child.id)"
                                    :color="COLOR_PRIMARY"
                                />
                            </view>
                            <text class="perm-child-name">{{ child.name }}</text>
                        </view>
                    </view>
                </view>
                <view class="empty-state" v-if="permissionTree.length === 0">
                    <text class="empty-text">暂无权限数据</text>
                </view>
            </view>
        </view>

        <view class="readonly-tip" v-if="!canEditCurrentRole">{{ isSuperAdminRole ? '超级管理员拥有全部权限，不可修改' : '仅超级管理员和管理员可修改岗位权限' }}</view>
        <view class="bottom-bar" v-if="canEditCurrentRole">
            <view class="btn-primary role-save-btn" @tap="onSave">保存</view>
        </view>
    </view>
</template>

<script setup lang="ts">
function goBack(){
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/functions/functions' })
}

import { COLOR_PRIMARY } from '@/constants/colors'
import { computed, ref, reactive } from 'vue'
import { onLoad } from '@dcloudio/uni-app'
import { rolesApi, type RoleForm, type PermissionNode } from '@/api/modules/roles'
import { PERMISSION_CATALOG } from '@/config/permission-catalog'
import { BUILTIN_ROLES } from '@/config/builtin-roles'
import { useUserStore } from '@/stores/user'

const userStore = useUserStore()
const canManagePermissions = computed(() => {
  const roles = userStore.user?.roles || []
  return roles.includes('SUPER_ADMIN') || roles.includes('ADMIN')
})

const isEdit = ref(false)
const isSuperAdminRole = ref(false)
const presetName = ref('')
const roleId = ref(0)
const canEditCurrentRole = computed(() => canManagePermissions.value && !isSuperAdminRole.value)
const pageTitle = computed(() => presetName.value ? `配置${presetName.value}` : (isEdit.value ? '编辑岗位' : '新建岗位'))

const form = reactive<RoleForm>({
  name: '',
  code: '',
  remark: '',
  status: 1,
  permissions: [],
})

const permissionTree = ref<PermissionNode[]>([])
const selectedPerms = ref<Set<string>>(new Set())
const expandedSet = ref<Set<string>>(new Set())
const allExpanded = ref(false)

function onStatusChange(e: any) {
  if (isSuperAdminRole.value) return
  form.status = e.detail.value ? 1 : 0
}

function toggleExpand(id: string) {
  if (expandedSet.value.has(id)) {
    expandedSet.value.delete(id)
  } else {
    expandedSet.value.add(id)
  }
}

function toggleExpandAll() {
  allExpanded.value = !allExpanded.value
  if (allExpanded.value) {
    permissionTree.value.forEach(node => expandedSet.value.add(node.id))
  } else {
    expandedSet.value.clear()
  }
}

function isNodeChecked(node: PermissionNode): boolean {
  if (!node.children || node.children.length === 0) {
    return selectedPerms.value.has(node.id)
  }
  return node.children.every(child => selectedPerms.value.has(child.id))
}

function toggleNodeCheck(node: PermissionNode) {
  if (!node.children || node.children.length === 0) {
    if (node.locked) return
    togglePerm(node.id)
    return
  }
  const targets = node.children.filter(child => !child.locked)
  if (targets.length === 0) return
  const checked = targets.every(child => selectedPerms.value.has(child.id))
  targets.forEach(child => {
    if (checked) selectedPerms.value.delete(child.id)
    else selectedPerms.value.add(child.id)
  })
}

function togglePerm(id: string) {
  const locked = permissionTree.value.some(module => module.children?.some(child => child.id === id && child.locked))
  if (locked) return
  if (selectedPerms.value.has(id)) {
    selectedPerms.value.delete(id)
  } else {
    selectedPerms.value.add(id)
  }
}

function buildPermissionTree(perms: string[]): PermissionNode[] {
  if (perms.includes('*')) {
    return [{
      id: 'module:all',
      name: '全部权限',
      children: [{ id: '*', name: '全部权限（含后续新增）', locked: true }],
    }]
  }
  const known = new Set<string>()
  const tree: PermissionNode[] = PERMISSION_CATALOG.map(module => {
    const children = module.items.map(item => {
      known.add(item.code)
      return { id: item.code, name: item.name }
    })
    return { id: `module:${module.key}`, name: module.name, children }
  })
  const extras = perms.filter(code => !known.has(code))
  if (extras.length > 0) {
    // 目录外的历史权限不展示技术码，但保留在 selectedPerms 中，保存时原样带回。
    selectedPerms.value = new Set([...selectedPerms.value, ...extras])
  }
  return tree
}

function initPermissionTree(perms: string[]) {
  selectedPerms.value = new Set(perms)
  permissionTree.value = buildPermissionTree(perms)
  expandedSet.value = new Set(permissionTree.value.map(node => node.id))
  allExpanded.value = true
}

async function loadRole(id: number) {
  try {
    const role = await rolesApi.detail(id)
    isEdit.value = true
    roleId.value = id
    isSuperAdminRole.value = role.code === 'SUPER_ADMIN'
    Object.assign(form, {
      name: role.name,
      code: role.code,
      remark: role.remark ?? '',
      status: role.code === 'SUPER_ADMIN' ? 1 : (role.status ?? 1),
      permissions: role.permissions ?? [],
    })
    initPermissionTree(role.permissions ?? [])
  } catch (err) {
    uni.showToast({ title: '加载失败', icon: 'none' })
  }
}

function validate(): boolean {
  if (!form.name || !form.name.trim()) {
    uni.showToast({ title: '请输入岗位名称', icon: 'none' })
    return false
  }
  return true
}

function makeRoleCode(): string {
  return `ROLE_${Date.now().toString(36).toUpperCase()}`
}

async function onSave() {
  if (!canEditCurrentRole.value) {
    uni.showToast({
      title: isSuperAdminRole.value ? '超级管理员拥有全部权限，不可修改' : '仅超级管理员和管理员可修改岗位权限',
      icon: 'none',
    })
    return
  }
  if (!validate()) return
  const data: RoleForm = {
    ...form,
    status: isSuperAdminRole.value ? 1 : form.status,
    permissions: Array.from(selectedPerms.value),
  }
  try {
    if (isEdit.value) {
      await rolesApi.update(roleId.value, data)
    } else {
      await rolesApi.create({ ...data, code: form.code || makeRoleCode() })
    }
    uni.showToast({ title: '保存成功', icon: 'success' })
    setTimeout(goBack, 1000)
  } catch (err) {
    uni.showToast({ title: '保存失败', icon: 'none' })
  }
}

onLoad((options: any) => {
  if (options.id) {
    loadRole(Number(options.id))
    return
  }
  if (options.preset) {
    const preset = BUILTIN_ROLES.find(item => item.key === options.preset)
    if (preset) {
      presetName.value = preset.name
      isSuperAdminRole.value = preset.code === 'SUPER_ADMIN'
      Object.assign(form, {
        name: preset.name,
        code: preset.code,
        remark: preset.description,
        status: 1,
        permissions: preset.permissions,
        dataScope: preset.dataScope,
      })
      initPermissionTree(preset.permissions)
      return
    }
  }
  initPermissionTree([])
})
</script>

<style lang="scss" scoped>
.role-edit-page { min-height: 100vh; background: transparent;padding-bottom: 140rpx; }
.page-header { padding: 24rpx 32rpx; padding-top: calc(24rpx + var(--safe-top)); background: $uni-bg-color; }
.header-title { font-size: $zx-font-title; font-weight: 700; color: $uni-gray-700; }
.form-section { background: $uni-bg-color; margin: $uni-spacing-sm $uni-spacing-base; border-radius: $uni-border-radius-xs; padding: $uni-spacing-xs $uni-spacing-lg; box-shadow: $uni-shadow-card-sm; }
.form-item { display: flex; align-items: center; padding: $uni-spacing-base 0; border-bottom: 1rpx solid $uni-bg-color-grey; }
.form-item:last-child { border-bottom: none; }
.form-item--textarea { flex-direction: column; align-items: stretch; }
.form-item--switch { gap: $uni-spacing-sm; }
.form-label { font-size: $zx-font-body; color: $uni-gray-700; width: 160rpx; flex-shrink: 0; }
.form-item--textarea .form-label { margin-bottom: $uni-spacing-sm; width: auto; }
.form-input { flex: 1; height: 60rpx; font-size: $zx-font-body; color: $uni-gray-700; }
.form-textarea { width: 100%; min-height: 100rpx; font-size: $zx-font-body; color: $uni-gray-700; }
.switch-text { font-size: $zx-font-body; color: $uni-gray-400; }
.permission-section { background: $uni-bg-color; margin: $uni-spacing-sm $uni-spacing-base; border-radius: $uni-border-radius-xs; padding: $uni-spacing-base; box-shadow: $uni-shadow-card-sm; }
.permission-section--readonly { opacity: .62; pointer-events: none; }
.section-title { display: flex; justify-content: space-between; align-items: center; margin-bottom: $uni-spacing-sm; }
.section-title text { font-size: $zx-font-subtitle; font-weight: 600; color: $uni-gray-700; }
.section-title-left { display: flex; align-items: center; gap: 10rpx; }
.section-title .perm-count { font-size: $zx-font-micro; font-weight: 600; color: $uni-color-primary; background: $uni-color-primary-soft; padding: 3rpx 10rpx; border-radius: $uni-border-radius-pill; }
.perm-hint { display: block; margin: -6rpx 0 10rpx; font-size: $zx-font-micro; line-height: 1.5; color: $uni-gray-400; }
.expand-all { }
.expand-text { font-size: $zx-font-caption; color: $uni-color-primary; }
.permission-tree { }
.perm-node { margin-bottom: $uni-spacing-xs; }
.perm-header { display: flex; align-items: center; gap: 12rpx; padding: 16rpx 0; border-bottom: 1rpx solid $uni-bg-color-grey; }
.perm-check { }
.perm-name { flex: 1; font-size: $zx-font-body; color: $uni-gray-700; font-weight: 500; }
.expand-icon { font-size: $zx-font-body; color: $uni-gray-400; width: 40rpx; text-align: center; }
.perm-children { padding-left: $uni-spacing-xl; }
.perm-child { display: flex; align-items: center; gap: $uni-spacing-sm; padding: $uni-spacing-sm 0; }
.perm-child-name { flex: 1; min-width: 0; font-size: $zx-font-body; color: $uni-gray-500; }
.empty-state { display: flex; justify-content: center; padding: 60rpx 0; }
.empty-text { font-size: $zx-font-body; color: $uni-gray-300; }
.readonly-tip { margin: 24rpx; padding: 16rpx; border-radius: $uni-border-radius-base; background: $uni-color-warning-soft; color: $uni-color-warning; font-size: $zx-font-caption; text-align: center; }
.bottom-bar { position: fixed; left: 24rpx; right: 24rpx; bottom: calc(20rpx + env(safe-area-inset-bottom)); padding: 0; background: transparent; box-shadow: none; z-index: 20; }
.role-save-btn { width: 100%; height: 88rpx; padding: 0; display: flex; align-items: center; justify-content: center; }
</style>
