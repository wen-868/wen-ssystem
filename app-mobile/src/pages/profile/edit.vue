<template>
  <view class="profile-edit-page">
    <page-header title="账号设置" @back="goBack" />

    <view class="section-head">
      <text class="section-title">个人信息</text>
    </view>

    <!-- 头像区域 -->
    <view class="avatar-section">
      <view class="avatar-wrap" @tap="chooseAvatar">
        <image v-if="form.avatar" class="avatar-img" :src="form.avatar" mode="aspectFill" />
        <view v-else class="avatar-placeholder">
          <image class="avatar-icon ic" src="/static/icons/ic/camera.svg" mode="aspectFit"/>
        </view>
        <view class="avatar-edit-mask">
          <text class="edit-text">更换</text>
        </view>
      </view>
    </view>

    <!-- 编辑表单：ref + :model + :rules -->
    <form ref="formRef" :model="form" class="edit-form">
      <view class="form-group">
        <view class="form-item">
          <text class="form-label">姓名</text>
          <view class="form-control">
            <input
              class="form-input"
              v-model="form.name"
              type="text"
              placeholder="请输入姓名"
              placeholder-class="input-placeholder"
              @blur="onFieldBlur"
            />
          </view>
        </view>
        <view class="form-item">
          <text class="form-label">手机号</text>
          <view class="form-control">
            <input
              class="form-input"
              v-model="form.phone"
              type="tel"
              placeholder="请输入手机号"
              placeholder-class="input-placeholder"
              @blur="onFieldBlur"
            />
          </view>
        </view>
        <view class="form-item" v-if="phoneChanged">
          <text class="form-label">登录密码</text>
          <view class="form-control">
            <input
              class="form-input"
              v-model="verifyPassword"
              type="password"
              placeholder="修改手机号需验证登录密码"
              placeholder-class="input-placeholder"
              @blur="onFieldBlur"
            />
          </view>
        </view>
        <view class="form-item">
          <text class="form-label">岗位</text>
          <view class="form-control">
            <input
              class="form-input form-input--readonly"
              :value="form.role"
              disabled
              placeholder-class="input-placeholder"
            />
          </view>
        </view>
        <view class="form-item">
          <text class="form-label">门店</text>
          <view class="form-control">
            <input
              class="form-input form-input--readonly"
              :value="form.storeName"
              disabled
              placeholder-class="input-placeholder"
            />
          </view>
        </view>
      </view>

      <view class="form-group">
        <view class="form-item">
          <text class="form-label">邮箱</text>
          <view class="form-control">
            <input
              class="form-input"
              v-model="form.email"
              type="email"
              placeholder="请输入邮箱"
              placeholder-class="input-placeholder"
              @blur="onFieldBlur"
            />
          </view>
        </view>
        <view class="form-item form-item--last">
          <text class="form-label">微信号</text>
          <view class="form-control">
            <input
              class="form-input"
              v-model="form.wechat"
              type="text"
              placeholder="请输入微信号"
              placeholder-class="input-placeholder"
              @blur="onFieldBlur"
            />
          </view>
        </view>
      </view>

      <text class="error-text" v-if="errors.name">{{ errors.name }}</text>
      <text class="error-text" v-else-if="errors.phone">{{ errors.phone }}</text>
    </form>

    <!-- 账号安全 -->
    <view class="section-head section-head--security">
      <text class="section-title">账号安全</text>
    </view>
    <view class="action-list">
      <view class="action-item" @tap="goChangePassword">
        <text class="action-text">修改密码</text>
        <image class="action-arrow ic" src="/static/icons/ic/chevron-right.svg" mode="aspectFit"/>
      </view>
      <view class="action-item" @tap="goGesturePassword">
        <text class="action-text">手势密码</text>
        <view class="action-right">
          <text class="action-value">{{ gestureEnabled ? '已开启' : '未设置' }}</text>
          <image class="action-arrow ic" src="/static/icons/ic/chevron-right.svg" mode="aspectFit"/>
        </view>
      </view>
      <view class="action-item action-item--danger" @tap="handleCancelAccount">
        <text class="action-text">账号注销</text>
        <image class="action-arrow ic" src="/static/icons/ic/chevron-right.svg" mode="aspectFit"/>
      </view>
    </view>

    <view class="safe-bottom"></view>
  </view>
</template>

<script setup lang="ts">
import pageHeader from '@/components/page-header/page-header.vue'
import { computed, ref, reactive, watch } from 'vue'
import { onLoad, onShow } from '@dcloudio/uni-app'
import { useFormValidation, type Rules } from '@/composables/useFormValidation'
import { profileApi } from '@/api/modules/profile'
import { authApi } from '@/api/modules/auth'
import { rolesApi } from '@/api/modules/roles'
import { storesApi } from '@/api/modules/stores'
import { BUILTIN_ROLES } from '@/config/builtin-roles'
import { useUserStore } from '@/stores/user'
import { getSecureStorage } from '@/utils/crypto'

const userStore = useUserStore()

async function goBack() {
  await saveIfNeeded(true)
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages/profile/profile' })
}

const formRef = ref<any>(null)
const form = reactive({
  avatar: '',
  name: '',
  phone: '',
  role: '',
  storeName: '',
  email: '',
  wechat: '',
})
const initial = reactive({ ...form })
const dirty = ref(false)
const verifyPassword = ref('')
const phoneChanged = computed(() => form.phone !== initial.phone)

watch(form, () => {
  dirty.value = true
}, { deep: true })
const rules: Rules = {
  name: [
    { required: true, message: '请输入姓名' },
    { minLength: 2, message: '姓名至少2个字' },
  ],
  phone: [
    { required: true, message: '请输入手机号' },
    { pattern: /^1[3-9]\d{9}$/, message: '请输入正确的手机号' },
  ],
  email: [
    { pattern: /^[^\s@]+@[^\s@]+\.[^\s@]+$/, message: '请输入正确的邮箱格式' },
  ],
}
const { errors, validate, clearError } = useFormValidation(form, rules)
const gestureEnabled = ref(false)

function refreshGestureStatus() {
  gestureEnabled.value = !!getSecureStorage('gesture_pattern_hash')
}

function chooseAvatar() {
  uni.chooseImage({
    count: 1,
    sizeType: ['compressed'],
    sourceType: ['album', 'camera'],
    success: async (res) => {
      if (res.tempFilePaths && res.tempFilePaths.length > 0) {
        uni.showLoading({ title: '上传头像...' })
        try {
          const up = await profileApi.uploadAvatar(res.tempFilePaths[0])
          form.avatar = up.avatar
          uni.hideLoading()
          uni.showToast({ title: '头像已上传', icon: 'success' })
          void saveIfNeeded(true)
        } catch (err: any) {
          uni.hideLoading()
          uni.showToast({ title: err?.message || '头像上传失败', icon: 'none' })
        }
      }
    },
  })
}

async function saveIfNeeded(silent = true): Promise<boolean> {
  if (!dirty.value) return true
  const valid = await validate()
  if (!valid) return false
  if (phoneChanged.value) {
    if (!verifyPassword.value) {
      uni.showToast({ title: '修改手机号需验证登录密码', icon: 'none' })
      return false
    }
    try {
      await authApi.login({
        username: userStore.user?.username || form.phone,
        password: verifyPassword.value,
        rememberMe: false,
      })
    } catch (err: any) {
      uni.showToast({ title: err?.message || '登录密码不正确', icon: 'none' })
      return false
    }
  }
  try {
    await profileApi.updateProfile({
      realName: form.name,
      phone: form.phone,
      email: form.email,
      avatar: form.avatar,
    })
    Object.assign(initial, { ...form })
    dirty.value = false
    verifyPassword.value = ''
    if (!silent) uni.showToast({ title: '已保存', icon: 'success' })
    return true
  } catch (err) {
    console.error('保存失败:', err)
    uni.showToast({ title: '保存失败', icon: 'none' })
    return false
  }
}

function onFieldBlur() {
  if (!dirty.value) return
  if (phoneChanged.value && !verifyPassword.value) return
  void saveIfNeeded(true)
}

function goChangePassword() {
  uni.navigateTo({ url: '/pages/profile/change-password' })
}

function goGesturePassword() {
  uni.navigateTo({ url: '/pages/profile/gesture-password' })
}

function handleCancelAccount() {
  uni.showToast({ title: '账号注销需管理员审核，请联系管理员处理', icon: 'none' })
}

async function loadProfile() {
  try {
    const res = await profileApi.getProfile()
    const [roleResult, storeResult] = await Promise.all([
      rolesApi.list().catch(() => ({ list: [], total: 0 })),
      storesApi.list({ page: 1, pageSize: 100 }).catch(() => ({ list: [], total: 0 })),
    ])

    const roleNames = new Map<string, string>()
    roleResult.list.forEach((role) => roleNames.set(role.code, role.name))
    BUILTIN_ROLES.forEach((preset) => {
      roleNames.set(preset.code, preset.name)
      preset.aliases?.forEach((code) => roleNames.set(code, preset.name))
    })

    const roleCodes = res.roles?.length ? res.roles : (res.role ? [res.role] : [])
    const roleText = roleCodes.map((code) => roleNames.get(code) || code).filter(Boolean).join('、')
    const storeMap = new Map(storeResult.list.map((store) => [store.id, store.name]))
    const defaultStore = storeResult.list.find((store) => store.isDefault) || storeResult.list[0]
    const storeName = res.storeName
      || (res.storeId ? storeMap.get(Number(res.storeId)) : '')
      || defaultStore?.name
      || '默认门店'

    form.avatar = res.avatar || ''
    form.name = res.realName || ''
    form.phone = res.phone || ''
    form.role = roleText || '未配置岗位'
    form.storeName = roleCodes.includes('SUPER_ADMIN') ? '总部' : storeName
    form.email = res.email || ''
    Object.assign(initial, { ...form })
    dirty.value = false
  } catch (err) {
    console.error('加载个人资料失败:', err)
  }
}

onLoad(() => {
  loadProfile()
  uni.setNavigationBarTitle({ title: '账号设置' })
})

onShow(() => {
  refreshGestureStatus()
})
</script>

<style lang="scss" scoped>
.profile-edit-page { min-height: 100vh; background: transparent;}
.section-head {
  padding: 28rpx $uni-spacing-base 12rpx;
}
.section-head--security {
  padding-top: 8rpx;
}
.section-title {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-gray-500;
}
.avatar-section {
  display: flex; justify-content: center;
  padding: $uni-spacing-xl 0 $uni-spacing-lg;
  background: $uni-bg-color;
}
.avatar-wrap {
  width: 160rpx; height: 160rpx;
  border-radius: 80rpx;
  position: relative;
  overflow: hidden;
  background: $uni-bg-color-grey;
}
.avatar-img { width: 100%; height: 100%; }
.avatar-placeholder {
  width: 100%; height: 100%;
  display: flex; align-items: center; justify-content: center;
  background: $uni-gray-100;
}
.avatar-icon { font-size: $zx-icon-lg; color: $uni-gray-300; }
.avatar-edit-mask {
  position: absolute;
  left: 0; right: 0; bottom: 0;
  height: 40rpx;
  background: $zx-black-500;
  display: flex; align-items: center; justify-content: center;
}
.edit-text { font-size: $zx-font-micro; color: $uni-text-color-inverse; }
.edit-form { padding: $uni-spacing-base; }
.form-group {
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  padding: 0 $uni-spacing-base;
  margin-bottom: $uni-spacing-base;
  box-shadow: $uni-shadow-card-sm;
}
.form-item {
  display: flex;
  align-items: center;
  padding: $uni-spacing-base 0;
  border-bottom: 1rpx solid $uni-bg-color-grey;
}
.form-item--last { border-bottom: none; }
.form-label {
  width: 140rpx;
  font-size: $zx-font-body;
  color: $uni-gray-700;
  font-weight: 500;
  flex-shrink: 0;
}
.form-control { flex: 1; }
.form-input {
  width: 100%;
  font-size: $zx-font-body;
  color: $uni-gray-700;
  text-align: right;
}
.form-input--readonly { color: $uni-gray-400; }
.input-placeholder { color: $uni-gray-300; font-size: $zx-font-body; }
.error-text {
  display: block;
  font-size: $zx-font-caption;
  color: $uni-color-error;
  margin-bottom: $uni-spacing-sm;
  text-align: right;
  padding-right: $uni-spacing-base;
}
.action-list {
  margin: 0 $uni-spacing-base;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xs;
  overflow: hidden;
  box-shadow: $uni-shadow-card-sm;
}
.action-item {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: $uni-spacing-base $uni-spacing-base;
  border-bottom: 1rpx solid $uni-bg-color-grey;
}
.action-item:last-child { border-bottom: none; }
.action-text { font-size: $zx-font-body; color: $uni-gray-700; }
.action-right {
  display: flex;
  align-items: center;
  gap: 10rpx;
}
.action-value {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}
.action-item--danger .action-text { color: $uni-color-error; }
.action-arrow { font-size: $zx-font-caption; color: $uni-gray-400; }
.safe-bottom { height: 40rpx; }
</style>
