<template>
    <scroll-view class="profile-page" scroll-y>
        <!-- 顶部标题栏（与子页面统一：page-header 组件，主 tab 页无返回键） -->
        <page-header title="我的" :show-back="false" />
        <view class="prof-state" v-if="profileLoading">
            <text class="prof-state-text">加载中…</text>
        </view>
        <view class="prof-state prof-state--error" v-else-if="profileLoadError">
            <text class="prof-state-text">{{ profileErrorText }}</text>
            <text class="prof-state-retry" @tap="retryProfile">重试</text>
        </view>
        <!-- 账号卡：整卡可点，进入账号设置 -->
        <view class="prof-card prof-card--account" @tap="openAccountSettings">
            <view class="prof-account-body">
                <view class="prof-avatar">
                    <image v-if="userStore.user?.avatar" class="avatar-img" :src="userStore.user.avatar" mode="aspectFill" />
                    <view v-else class="avatar-placeholder">
                        <text class="avatar-text">{{ initialChar }}</text>
                    </view>
                </view>
                <view class="prof-info">
                    <text class="prof-name">{{ accountLineName }}</text>
                    <text class="prof-store">{{ accountLineSub }}</text>
                </view>
                <view class="prof-status" :class="{ 'prof-status--closed': !isOpenNow }">
                    <text class="prof-status-dot"></text>
                    <text class="prof-status-text">{{ businessStatusText }}</text>
                </view>
            </view>
        </view>

        <!-- 快捷入口 -->
        <view class="prof-shortcuts">
            <view class="prof-sc-item" v-for="item in shortcuts" :key="item.label" @tap="goto(item.path)">
                <view class="ps-ico" :style="{ background: item.bg }">
                    <image v-if="item.icon.startsWith('/static')" class="ps-ico-img" :src="item.icon" mode="aspectFit" />
                    <text v-else class="ps-ico-text">{{ item.icon }}</text>
                </view>
                <text class="ps-label">{{ item.label }}</text>
            </view>
        </view>

        <!-- 门店管理 -->
        <view class="prof-section">
            <text class="prof-section-title">门店管理</text>
            <view class="prof-list">
                <view class="list-item" @tap="navigateTo('/pages-sub/admin/stores/stores')">
                    <view class="li-ico li-ico--dark"><image class="li-ico-img" src="/static/icons/prf-store.svg" mode="aspectFit" /></view>
                    <view class="li-body">
                        <text class="li-title">企业信息</text>
                    </view>
                    <text class="li-arrow">›</text>
                </view>
                <!-- S3-230 入口权限门：员工管理写调用面（POST/PUT /api/admin/staff*），码 system:user:create|edit -->
                <view class="list-item" v-if="canEntry('staff-entry')" @tap="navigateTo('/pages-sub/admin/admin/employees')">
                    <view class="li-ico li-ico--dark"><image class="li-ico-img" src="/static/icons/prf-staff.svg" mode="aspectFit" /></view>
                    <view class="li-body">
                        <text class="li-title">员工管理</text>
                    </view>
                    <text class="li-arrow">›</text>
                </view>
                <!-- S3-230 入口权限门：岗位管理写调用面（/api/admin/system/roles*），码 system:role:create|edit -->
                <view class="list-item" v-if="canEntry('role-entry')" @tap="navigateTo('/pages-sub/admin/roles/roles')">
                    <view class="li-ico li-ico--dark"><image class="li-ico-img" src="/static/icons/prf-staff.svg" mode="aspectFit" /></view>
                    <view class="li-body">
                        <text class="li-title">岗位管理</text>
                    </view>
                    <text class="li-arrow">›</text>
                </view>
                <view class="list-item" @tap="showBusinessHours">
                    <view class="li-ico li-ico--dark"><image class="li-ico-img" src="/static/icons/prf-clock.svg" mode="aspectFit" /></view>
                    <view class="li-body">
                        <text class="li-title">营业时间</text>
                    </view>
                    <text class="li-arrow">›</text>
                </view>
            </view>
        </view>

        <!-- 系统 -->
        <view class="prof-section">
            <text class="prof-section-title">系统</text>
            <view class="prof-list">
                <view class="list-item" @tap="navigateTo('/pages-sub/admin/settings/settings')">
                    <view class="li-ico li-ico--blue"><image class="li-ico-img" src="/static/icons/prf-setting.svg" mode="aspectFit" /></view>
                    <view class="li-body">
                        <text class="li-title">系统设置</text>
                    </view>
                    <text class="li-arrow">›</text>
                </view>
                <view class="list-item" @tap="navigateTo('/pages/notifications/notifications')">
                    <view class="li-ico li-ico--dark"><image class="li-ico-img" src="/static/icons/prf-consume.svg" mode="aspectFit" /></view>
                    <view class="li-body">
                        <text class="li-title">消息推送</text>
                    </view>
                    <text class="li-arrow">›</text>
                </view>
                <view class="list-item" @tap="showCustomerService">
                    <view class="li-ico li-ico--blue"><image class="li-ico-img" src="/static/icons/prf-service.svg" mode="aspectFit" /></view>
                    <view class="li-body">
                        <text class="li-title">客服帮助</text>
                    </view>
                    <text class="li-arrow">›</text>
                </view>
                <view class="list-item" @tap="openAiSettings">
                    <view class="li-ico li-ico--ai"><text class="li-ico-text ai">AI</text></view>
                    <view class="li-body">
                        <text class="li-title">AI 设置</text>
                    </view>
                    <text class="li-arrow">›</text>
                </view>
                <view class="list-item" @tap="showAbout">
                    <view class="li-ico li-ico--dark"><image class="li-ico-img" src="/static/icons/prf-close.svg" mode="aspectFit" /></view>
                    <view class="li-body">
                        <text class="li-title">关于</text>
                    </view>
                    <text class="li-arrow">›</text>
                </view>
            </view>
        </view>

        <!-- 退出登录：行内二次确认，不弹系统确认框 -->
        <view class="logout-section">
            <view class="logout-btn" @tap="handleLogout">
                <text class="logout-text">{{ logoutConfirmVisible ? '确认退出' : '退出登录' }}</text>
            </view>
            <view v-if="logoutConfirmVisible" class="logout-confirm" @tap.stop>
                <text class="logout-confirm-text">将同时清除本机记住的账号密码，下次需重新输入。再点一次确认退出。</text>
            </view>
        </view>

        <view class="safe-bottom"></view>
        <app-tab-bar :current="'profile'" />
    </scroll-view>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue'
import { onShow } from '@dcloudio/uni-app'
import { useUserStore } from '@/stores/user'
import AppTabBar from '@/components/app-tab-bar.vue'
// S3-230 入口权限门：员工/岗位管理入口、库存预警/对账快捷入口按码显隐
import { usePermissionGate } from '@/composables/usePermissionGate'
import { retailShopApi, retailShopConfigNotice } from '@/api/modules/retail-shop'
import { sysConfigApi } from '@/api/modules/sys-config'
import {
  AI_BG_SOFT,
  AI_TAB_ACTIVE,
  AI_SUCCESS_SOFT,
  AI_SUCCESS,
  AI_WARNING_SOFT,
  AI_WARNING,
  AI_DANGER_SOFT,
  AI_DANGER,
  AI_BG_GAP,
  AI_TEXT_MID,
} from '@/constants/colors'

const userStore = useUserStore()
const { canEntry } = usePermissionGate()

const userName = computed(() => userStore.user?.realName || userStore.user?.name || '未登录')
const storeName = computed(() => userStore.user?.storeName || '')
const companyName = ref('')

const initialChar = computed(() => {
  const name = userName.value
  return name && name !== '未登录' ? name.charAt(0) : 'U'
})

const roleText = computed(() => {
  const map: Record<string, string> = {
    SUPER_ADMIN: '超级管理员',
    ADMIN: '管理员',
    STORE_MANAGER: '店长',
    STAFF: '员工'
  }
  const roles = userStore.user?.roles
  return roles && roles.length > 0 ? map[roles[0]] || roles[0] : ''
})

/** 账号卡两行：第一行姓名，第二行公司名称；不再显示岗位/ID/说明文字 */
const accountLineName = computed(() => {
  if (roleText.value === '超级管理员') return userName.value
  return roleText.value || userName.value
})

const accountLineSub = computed(() => {
  if (roleText.value === '超级管理员') return companyName.value || storeName.value
  return userName.value
})

/** 「我的」页快捷入口：`gate` = 入口权限门 id（S3-230，注册表 config/permission-gates.ts） */
interface ProfileShortcut {
  icon: string
  label: string
  path: string
  bg: string
  color: string
  gate?: string
}

const shortcuts = computed<ProfileShortcut[]>(() =>
  (
    [
      { icon: '/static/icons/prf-work.svg', label: '工作记录', path: '/pages/todos/todos', bg: AI_BG_SOFT, color: AI_TAB_ACTIVE },
      // 库存预警页写调用面：POST /api/admin/stock-warnings/config ⇒ 码 inventory:adjust
      { icon: '/static/icons/prf-todo.svg', label: '库存预警', path: '/pages-sub/product/stock-warning/stock-warning', bg: AI_BG_SOFT, color: AI_TAB_ACTIVE, gate: 'fx-stock-warning' },
      // 对账页写调用面：POST /api/admin/reconciliation/{customer,supplier}/:id/confirm ⇒ 码 report:finance
      { icon: '/static/icons/prf-recon.svg', label: '对账', path: '/pages-sub/finance/reconciliation/reconciliation', bg: AI_BG_SOFT, color: AI_TAB_ACTIVE, gate: 'fin-recon-confirm' },
      { icon: '/static/icons/prf-print.svg', label: '打印设置', path: '/pages-sub/admin/print/print-settings', bg: AI_BG_SOFT, color: AI_TAB_ACTIVE },
    ] as ProfileShortcut[]
  ).filter((item) => !item.gate || canEntry(item.gate))
)

/** 真实数据：门店营业时间 / 租户联系方式 / 应用版本 */
const businessHours = ref('')
/** 营业时间配置是否已成功读取：接口失败时为 false，不能把「未知」显示成「休息中」 */
const businessHoursKnown = ref(false)
const profileLoading = ref(false)
const profileLoadError = ref('')
const profileErrorText = computed(() => {
  // 门店营业时间/企业信息属于非关键配置：失败时只做解释性、非阻断提示，
  // 不把底层「服务器内部错误」原文抛给用户，也不影响账号卡与退出登录。
  return retailShopConfigNotice(profileLoadError.value)
})
function retryProfile() {
  void loadProfileExtras()
}

/** 解析营业时间文本 → [开始分钟数, 结束分钟数]；兼容 09:00-22:00 / 9:00~22:00 / 09:00 至 22:00 */
function parseBusinessHours(text: string): [number, number] | null {
  if (!text) return null
  const m = text.match(/(\d{1,2})\s*[:：]\s*(\d{2})\s*[-~—至到]\s*(\d{1,2})\s*[:：]\s*(\d{2})/)
  if (!m) return null
  return [Number(m[1]) * 60 + Number(m[2]), Number(m[3]) * 60 + Number(m[4])]
}

/** 是否正在营业：未设置或无法解析时按"休息中"处理，不再硬编码营业中 */
const isOpenNow = computed(() => {
  const range = parseBusinessHours(businessHours.value)
  if (!range) return false
  const now = new Date()
  const cur = now.getHours() * 60 + now.getMinutes()
  const [start, end] = range
  // 跨夜班次（如 20:00-06:00）：结束早于开始则视为跨天
  return end > start ? cur >= start && cur < end : cur >= start || cur < end
})

const businessStatusText = computed(() => {
  if (!businessHoursKnown.value) return profileLoading.value ? '加载中' : '状态未知'
  if (!businessHours.value) return '休息中'
  return isOpenNow.value ? '营业中' : '休息中'
})
async function loadProfileExtras() {
  profileLoading.value = true
  profileLoadError.value = ''
  let firstErr = ''
  try {
    const [config, tenant] = await Promise.all([
      // 非关键扩展配置：silent 读取（不弹全局原始错误 toast），失败由本页给出解释性非阻断提示与重试
      retailShopApi.get({ silent: true }).catch((e) => { firstErr = firstErr || String((e as Error)?.message || ''); return null }),
      sysConfigApi.getTenantInfo({ silent: true }).catch((e) => { firstErr = firstErr || String((e as Error)?.message || ''); return null }),
    ])
    if (config) {
      businessHours.value = config.businessHours || ''
      businessHoursKnown.value = true
    } else {
      businessHours.value = ''
      businessHoursKnown.value = false
    }
    companyName.value = tenant?.companyName || tenant?.companyShortName || ''
    if (firstErr) profileLoadError.value = firstErr
  } catch (err) {
    businessHours.value = ''
    businessHoursKnown.value = false
    profileLoadError.value = (err as Error)?.message || ''
  } finally {
    profileLoading.value = false
  }
}

function showBusinessHours() {
  navigateTo('/pages-sub/admin/stores/business-hours')
}

function showCustomerService() {
  try { uni.setStorageSync('ai_chat_scene', 'service') } catch { /* 场景标记失败时仍进入普通 AI 页 */ }
  uni.switchTab({ url: '/pages/ai-chat/ai-chat' })
}

function navigateTo(url: string) {
  uni.navigateTo({ url })
}

function goto(path: string) {
  if (path) {
    uni.navigateTo({ url: path })
  } else {
    uni.showToast({ title: '页面不存在', icon: 'none' })
  }
}

/** AI 设置：跳转 AI 助手页（顶部模型选择/参数配置为真实功能） */
function openAiSettings() {
  uni.switchTab({ url: '/pages/ai-chat/ai-chat' })
}

function openAccountSettings() {
  navigateTo('/pages/profile/edit')
}

function showAbout() {
  navigateTo('/pages-sub/settings/about')
}

/**
 * 退出登录（S3-162：退出登录 ＝ 退出凭证的唯一出口）
 *
 * 退出会同时清除本机记住的账号密码，采用「两段确认」替代系统弹窗：
 * 第一次点击把行内提示展开，第二次点击「确认退出」才执行；
 * 点击其它区域或再次点击退出收起提示，不清凭据、不复位勾选态、不跳转。
 */
const logoutConfirmVisible = ref(false)

function handleLogout() {
  if (!logoutConfirmVisible.value) {
    logoutConfirmVisible.value = true
    return
  }
  logoutConfirmVisible.value = false
  userStore.logout()
}

onShow(() => {
  loadProfileExtras()
})

</script>

<style lang="scss" scoped>
.profile-page {
  min-height: 100vh;
  background: transparent;padding-bottom: calc(136rpx + env(safe-area-inset-bottom));
}

/* 账号管理卡（原稿用户卡升级：标题 + 账号信息 + 设置入口） */
.prof-state {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: $uni-spacing-sm;
  margin: 0 $uni-spacing-base 16rpx;
  padding: 16rpx 24rpx;
  background: $uni-bg-color;
  border: 1rpx solid $zx-black-30;
  border-radius: $uni-border-radius-base;
}

.prof-state-text {
  flex: 1;
  font-size: $zx-font-caption;
  color: $uni-text-color-grey;
  line-height: 1.4;
}

.prof-state-retry {
  flex-shrink: 0;
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-color-primary;
}

.prof-card {
  margin: $uni-spacing-base $uni-spacing-base 0;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-xl;
  padding: 32rpx 36rpx;
  display: flex;
  flex-direction: column;
  gap: 20rpx;
  box-shadow: $uni-shadow-card;
  border: 1rpx solid $zx-black-30;
  position: relative;
  overflow: hidden;
}

.prof-account-body {
  display: flex;
  align-items: center;
  gap: $uni-spacing-lg;
}

.prof-avatar {
  width: 108rpx;
  height: 108rpx;
  border-radius: 50%;
  overflow: hidden;
  border: none;
  margin-right: 0;
  flex-shrink: 0;
  background: linear-gradient(135deg, $uni-color-primary-light, $zx-indigo-100);
  display: flex;
  align-items: center;
  justify-content: center;
  box-shadow: 0 8rpx 24rpx $zx-primary-100;
}

.avatar-img {
  width: 100%;
  height: 100%;
}

.avatar-text {
  font-size: $zx-font-headline;
  font-weight: 800;
  color: $uni-color-primary;
}

.prof-info {
  flex: 1;
  min-width: 0;
}

.prof-name {
  font-size: $zx-font-title;
  font-weight: 700;
  color: $uni-text-color;
  letter-spacing: -0.4rpx;
  display: block;
}

.prof-role-row {
  display: flex;
  align-items: center;
  gap: $uni-spacing-sm;
  margin-top: $uni-spacing-xs;
}

.prof-role {
  font-size: $zx-font-caption;
  color: $uni-gray-500;
  font-weight: 500;
}

.prof-id {
  font-size: $zx-font-caption;
  color: $uni-gray-500;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.prof-store {
  display: block;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
  margin-top: 4rpx;
}

/* 营业中徽章（原稿：绿色 pill + 脉冲点） */
.prof-status {
  display: flex;
  align-items: center;
  gap: 10rpx;
  background: $zx-badge-success-bg;
  border: 1rpx solid $zx-emerald-soft-10;
  border-radius: 999rpx;
  padding: 8rpx 24rpx;
  flex-shrink: 0;
}

/* 休息中/未设置：徽章转为中性灰，避免与"营业中"同为绿色造成误读 */
.prof-status--closed {
  background: $uni-bg-color-grey;
  border-color: $uni-gray-300;
}
.prof-status--closed .prof-status-dot {
  background: $uni-gray-500;
}
.prof-status--closed .prof-status-text {
  color: $uni-gray-500;
}

.prof-status-dot {
  width: 12rpx;
  height: 12rpx;
  border-radius: 50%;
  background: $zx-success-text;
  animation: zxPulseDot 2s infinite;
}

.prof-status-text {
  font-size: $zx-font-caption;
  color: $zx-success-text;
  font-weight: 600;
}

/* 快捷入口（原稿：统一蓝底浅蓝图标） */
.prof-shortcuts {
  margin: $uni-spacing-base $uni-spacing-base 0;
  display: grid;
  grid-template-columns: repeat(4, 1fr);
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  padding: 36rpx $uni-spacing-sm;
  box-shadow: $uni-shadow-card;
  border: 1rpx solid $zx-black-30;
}

.prof-sc-item {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: $uni-spacing-sm;
}

.prof-sc-item:active {
  transform: scale(0.94);
}

.ps-ico {
  width: 76rpx;
  height: 76rpx;
  border-radius: $uni-border-radius-sm;
  display: flex;
  align-items: center;
  justify-content: center;
}

.ps-ico-text {
  font-size: $zx-font-subtitle;
  font-weight: 700;
}

.ps-ico-img {
  width: 40rpx;
  height: 40rpx;
}

.ps-label {
  font-size: $zx-font-caption;
  color: $uni-gray-600;
  font-weight: 500;
}

/* 分区（原稿：标题 12px 灰 + 大写间距，列表 20px 圆角） */
.prof-section {
  margin: 36rpx $uni-spacing-base 0;
}

.prof-section-title {
  display: block;
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-gray-500;
  padding: 0 $uni-spacing-xs $uni-spacing-md;
  letter-spacing: 1rpx;
  text-transform: uppercase;
}

.prof-list {
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  overflow: hidden;
  box-shadow: $uni-shadow-card;
  border: 1rpx solid $zx-black-30;
}

.list-item {
  display: flex;
  align-items: center;
  padding: $uni-spacing-base $uni-spacing-base;
  gap: $uni-spacing-md;
  border-bottom: 1rpx solid $zx-black-40;
}

.list-item:last-child {
  border-bottom: none;
}

.list-item:active {
  background: $uni-bg-color-grey;
}

.li-ico {
  width: 72rpx;
  height: 72rpx;
  border-radius: $uni-border-radius-sm;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.li-ico--blue { background: $uni-color-primary-soft; color: $uni-color-primary; }
.li-ico--orange { background: $uni-color-warning-soft; color: $uni-color-warning; }
.li-ico--purple { background: $uni-color-purple-soft; color: $uni-color-purple; }
.li-ico--dark { background: $uni-bg-color-grey; color: $uni-gray-500; }
.li-ico--ai {
  background: $uni-gradient-blue;
  color: $uni-text-color-inverse;
}

.li-ico-text {
  font-size: $zx-font-body;
  font-weight: 700;
}

.li-ico-img {
  width: 40rpx;
  height: 40rpx;
}

.li-ico-text.ai {
  font-size: $zx-font-caption;
}

.li-body {
  flex: 1;
  min-width: 0;
}

.li-title {
  display: block;
  font-size: $zx-font-caption;
  font-weight: 500;
  color: $uni-text-color;
}

.li-arrow {
  font-size: $zx-font-subtitle;
  color: $uni-gray-300;
}

.menu-badge {
  min-width: 36rpx;
  height: 36rpx;
  background: $uni-color-error;
  border-radius: 18rpx;
  font-size: $zx-font-micro;
  color: $uni-text-color-inverse;
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 0 10rpx;
}

/* 退出登录 */
.logout-section {
  margin: 40rpx $uni-spacing-base 0;
}

.logout-btn {
  height: 88rpx;
  background: $uni-bg-color;
  border-radius: 44rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  border: 2rpx solid $uni-color-error-soft;
  box-shadow: $uni-shadow-card;
}

.logout-btn:active {
  background: $uni-color-error-soft;
}

.logout-text {
  font-size: $zx-font-subtitle;
  color: $uni-color-error;
  font-weight: 500;
}

.logout-confirm {
  margin-top: 16rpx;
  padding: 20rpx 24rpx;
  border-radius: 20rpx;
  background: $uni-color-error-soft;
}

.logout-confirm-text {
  font-size: $zx-font-caption;
  line-height: 1.5;
  color: $uni-color-error;
}

.safe-bottom {
  height: 40rpx;
}
</style>
