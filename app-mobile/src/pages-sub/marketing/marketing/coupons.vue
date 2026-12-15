<template>
    <view class="cp-page">
        <page-header title="优惠券" @back="goBack" />

        <view class="cp-summary">
            <view class="cp-summary-head">
                <view>
                    <text class="cp-summary-title">优惠券概览</text>
                    <text class="cp-summary-sub">按真实模板统计</text>
                </view>
                <view class="cp-summary-icon"><image src="/static/icons/fn-coupon.svg" mode="aspectFit" /></view>
            </view>
            <view class="cp-metrics">
                <view class="cp-metric cp-metric--blue"><text class="cp-metric-value">{{ stats.totalCount }}</text><text class="cp-metric-label">模板数</text></view>
                <view class="cp-metric cp-metric--orange"><text class="cp-metric-value">{{ stats.receivedCount }}</text><text class="cp-metric-label">已领取</text></view>
                <view class="cp-metric cp-metric--green"><text class="cp-metric-value">{{ stats.usedCount }}</text><text class="cp-metric-label">已使用</text></view>
                <view class="cp-metric cp-metric--gray"><text class="cp-metric-value">{{ stats.claimRate }}</text><text class="cp-metric-label">领取率</text></view>
                <view class="cp-metric cp-metric--channel"><text class="cp-metric-value">{{ miniappIds.size }}</text><text class="cp-metric-label">已投放商城</text></view>
            </view>
        </view>

        <view class="cp-actions">
            <view class="cp-action cp-action--create" @tap="goCreate"><text class="cp-action-icon">+</text><text>新建优惠券</text></view>
            <view class="cp-action cp-action--verify" @tap="goVerify"><image src="/static/icons/ic/scan.svg" mode="aspectFit" /><text>核销优惠券</text></view>
        </view>

        <view class="cp-search">
            <image class="cp-search-icon" src="/static/icons/ic/search.svg" mode="aspectFit" />
            <input class="cp-search-input" v-model="keyword" type="text" placeholder="搜索优惠券名称" placeholder-class="cp-placeholder" @confirm="loadCoupons" />
            <image class="cp-search-clear" v-if="keyword" @tap="clearSearch" src="/static/icons/ic/clear.svg" mode="aspectFit" />
        </view>

        <scroll-view class="cp-tabs" scroll-x :show-scrollbar="false">
            <view v-for="tab in tabs" :key="tab.value" class="cp-tab" :class="{ 'cp-tab--active': activeTab === tab.value }" @tap="switchTab(tab.value)">{{ tab.label }}</view>
        </scroll-view>

        <view class="cp-list-head"><text class="cp-list-title">券模板列表</text><text class="cp-list-count">{{ displayList.length }} 张</text></view>

        <view class="cp-loading" v-if="loading && list.length === 0">加载中...</view>
        <view class="cp-list" v-else-if="displayList.length > 0">
            <view class="cp-card" v-for="item in displayList" :key="item.id" @tap="viewDetail(item)">
                <view class="cp-card-left" :class="'cp-card-left--' + item.type">
                    <text class="cp-amount" v-if="item.type === 'discount'">{{ discountText(item.amount) }}<text class="cp-symbol">折</text></text>
                    <text class="cp-amount cp-amount--text" v-else-if="item.type === 'shipping'">包邮</text>
                    <text class="cp-amount" v-else><text class="cp-symbol">¥</text>{{ money(item.amount) }}</text>
                    <text class="cp-condition">{{ item.minAmount > 0 ? '满' + money(item.minAmount) + '可用' : '无门槛' }}</text>
                </view>
                <view class="cp-card-right">
                    <view class="cp-card-head">
                        <text class="cp-name">{{ item.name || '未命名优惠券' }}</text>
                        <text class="cp-status" :class="'cp-status--' + item.status">{{ statusText(item.status) }}</text>
                    </view>
                    <text class="cp-type">{{ item.typeLabel }}</text>
                    <text class="cp-validity">{{ item.validityPeriod || '有效期未设置' }}</text>
                    <view class="cp-stats"><text>领取 {{ item.receivedCount }}/{{ item.totalCount }}</text><text>使用 {{ item.usedCount }}</text></view>
                    <view class="cp-channel" :class="{ 'cp-channel--on': miniappIds.has(item.id) }">
                        <text class="cp-channel-dot"></text>
                        <text>投放商城：{{ miniappIds.has(item.id) ? '已投放' : '未投放' }}</text>
                        <text class="cp-channel-actions" @tap.stop>
                            <text class="cp-mini cp-mini--preview" @tap.stop="openPreview(item)">预览</text>
                            <text class="cp-mini cp-mini--verify" @tap.stop="openVerify(item)">验收</text>
                        </text>
                    </view>
                    <view class="cp-actions-row" @tap.stop>
                        <text class="cp-mini" v-if="item.status === 'not_started'" @tap.stop="editCoupon(item)">编辑</text>
                        <text class="cp-mini cp-mini--primary" v-if="item.status === 'not_started'" @tap.stop="activateCoupon(item)">启用</text>
                        <text class="cp-mini cp-mini--danger" v-if="item.status === 'ongoing'" @tap.stop="stopCoupon(item)">停用</text>
                    </view>
                </view>
            </view>
        </view>
        <view class="cp-empty" v-else-if="!loading">
            <image class="cp-empty-icon" src="/static/icons/ic/empty.svg" mode="aspectFit" />
            <text class="cp-empty-title">{{ keyword || activeTab ? '没有匹配的优惠券' : '暂无优惠券模板' }}</text>
            <text class="cp-empty-sub">点击上方新建优惠券</text>
        </view>

        <!-- 投放预览 -->
        <view class="cp-modal-mask" v-if="previewVisible" @tap="previewVisible = false">
            <view class="cp-modal" @tap.stop>
                <view class="cp-modal-head"><text class="cp-modal-title">投放预览 · 小程序商城</text><text class="cp-modal-close" @tap="previewVisible = false">×</text></view>
                <scroll-view class="cp-modal-body" scroll-y v-if="previewItem">
                    <view class="cp-preview-card" :class="'cp-preview-' + previewItem.type">
                        <view class="cp-preview-left">
                            <template v-if="previewItem.type === 'discount'">
                                <text class="cp-preview-value">{{ discountText(previewItem.amount) }}<text class="cp-preview-symbol">折</text></text>
                            </template>
                            <text class="cp-preview-value" v-else-if="previewItem.type === 'shipping'">包邮</text>
                            <template v-else>
                                <text class="cp-preview-symbol">¥</text><text class="cp-preview-value">{{ money(previewItem.amount) }}</text>
                            </template>
                            <text class="cp-preview-cond">{{ previewItem.minAmount > 0 ? '满' + money(previewItem.minAmount) + '可用' : '无门槛' }}</text>
                        </view>
                        <view class="cp-preview-right">
                            <text class="cp-preview-name">{{ previewItem.name || '未命名优惠券' }}</text>
                            <text class="cp-preview-desc">{{ previewItem.typeLabel }} · {{ previewItem.validityPeriod || '有效期未设置' }}</text>
                            <text class="cp-preview-scope">适用范围：{{ scopeLabel(previewItem.scopeType) }}</text>
                        </view>
                    </view>
                    <view class="cp-preview-note">预览数据来自真实券模板；mall 可见性按 /miniapp/marketing/coupons/available 校验。</view>
                </scroll-view>
            </view>
        </view>

        <!-- 投放效果验收 -->
        <view class="cp-modal-mask" v-if="verifyVisible" @tap="verifyVisible = false">
            <view class="cp-modal" @tap.stop>
                <view class="cp-modal-head"><text class="cp-modal-title">投放效果验收</text><text class="cp-modal-close" @tap="verifyVisible = false">×</text></view>
                <scroll-view class="cp-modal-body" scroll-y>
                    <view class="cp-verify-item" v-for="row in verificationRows" :key="row.key">
                        <view class="cp-verify-head"><text class="cp-verify-title">{{ row.title }}</text><text class="cp-verify-status" :class="'cp-verify-status--' + row.tone">{{ row.status }}</text></view>
                        <text class="cp-verify-desc">{{ row.desc }}</text>
                        <view class="cp-verify-metrics" v-if="row.metrics">
                            <view class="cp-verify-metric" v-for="m in row.metrics" :key="m.label"><text class="cp-verify-metric-value">{{ m.value }}</text><text class="cp-verify-metric-label">{{ m.label }}</text></view>
                        </view>
                    </view>
                </scroll-view>
            </view>
        </view>

        <view class="cp-bottom-space"></view>
    </view>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { couponsApi, type CouponTemplate } from '@/api/modules/coupons'
import { businessSettingsState, formatMoneyNumber } from '@/utils/business-settings'
function money(v: any): string { return formatMoneyNumber(v, businessSettingsState) }

function goBack(){ const p=getCurrentPages(); p.length>1?uni.navigateBack():uni.reLaunch({url:'/pages/functions/functions'}) }
function goCreate(){ uni.navigateTo({url:'/pages-sub/marketing/marketing/create-coupon'}) }
function goVerify(){ uni.navigateTo({url:'/pages-sub/marketing/marketing/coupon-verify'}) }

const tabs = [
  { label:'全部', value:'' }, { label:'未开始', value:'not_started' },
  { label:'进行中', value:'ongoing' }, { label:'已结束', value:'ended' }, { label:'已暂停', value:'paused' },
]
const keyword = ref('')
const activeTab = ref('')
const list = ref<CouponTemplate[]>([])
const loading = ref(false)
const miniappIds = ref<Set<number>>(new Set())
const previewVisible = ref(false)
const previewItem = ref<CouponTemplate | null>(null)
const verifyVisible = ref(false)
const verifyItem = ref<CouponTemplate | null>(null)
const stats = reactive({
  totalCount: 0, receivedCount: 0, usedCount: 0, claimRate: '0%', totalAmount: 0, usedAmount: 0,
})
const displayList = computed(() => list.value)

const statusText = (s: string) => ({ not_started:'未开始', ongoing:'进行中', ended:'已结束', paused:'已暂停' } as Record<string,string>)[s] || s
const scopeLabel = (s: string) => ({ all:'全部商品', category:'指定分类', product:'指定商品' } as Record<string,string>)[s] || s
function discountText(v: number | string): string {
  const n = Number(v || 0)
  if (!Number.isFinite(n) || n <= 0) return '0'
  return String(Math.round(n * 1000) / 100)
}
function valueText(item: CouponTemplate): string {
  if (item.type === 'discount') return `${discountText(item.amount)}折`
  if (item.type === 'shipping') return '包邮'
  return `¥${money(item.amount)}`
}

interface VerificationRow { key: string; title: string; status: string; tone: string; desc: string; metrics?: Array<{ label: string; value: string }> }
const verificationRows = computed<VerificationRow[]>(() => {
  const item = verifyItem.value
  if (!item) return []
  const inMiniapp = miniappIds.value.has(item.id)
  const issued = Number(item.receivedCount || 0)
  const used = Number(item.usedCount || 0)
  const useRate = issued > 0 ? `${Math.round((used / issued) * 100)}%` : '0%'
  return [
    { key:'channel', title:'投放渠道', status:inMiniapp?'已投放':'未投放', tone:inMiniapp?'success':'warn', desc:inMiniapp?'券模板已进入小程序商城可用券列表。':'券模板未进入 C 端可用券列表，请启用并检查有效期。' },
    { key:'config', title:'券配置', status:'通过', tone:'success', desc:'名称、类型、面额/折扣、门槛、有效期均来自真实券模板。', metrics:[{label:'面额/值',value:valueText(item)},{label:'门槛',value:item.minAmount>0?`满${money(item.minAmount)}`:'无门槛'},{label:'范围',value:scopeLabel(item.scopeType)}] },
    { key:'effect', title:'领取与使用', status:used>0?'有核销':issued>0?'已领取':'待领取', tone:used>0?'success':issued>0?'warn':'muted', desc:used>0?'已有真实使用记录。':issued>0?'已有领取，暂未产生核销，可继续观察。':'当前暂无领取记录。', metrics:[{label:'已领取',value:String(issued)},{label:'已使用',value:String(used)},{label:'使用率',value:useRate}] },
    { key:'time', title:'投放时效', status:statusText(item.status), tone:item.status==='ongoing'?'success':'muted', desc:item.validityPeriod||'有效期未设置' },
  ]
})

async function loadCoupons(){
  loading.value = true
  try {
    const res = await couponsApi.list({ page:1, pageSize:100, keyword:keyword.value || undefined, status:activeTab.value || undefined })
    list.value = res.list
  } catch(e){ list.value=[]; uni.showToast({title:'加载失败',icon:'none'}) }
  finally { loading.value=false }
}
async function loadStats(){
  try { Object.assign(stats, await couponsApi.statistics()) } catch { /* 统计失败不阻塞列表 */ }
}
async function loadMiniappIds(){
  try {
    const rows = await couponsApi.miniappAvailable()
    miniappIds.value = new Set(rows.map(item => Number(item.id)).filter(Boolean))
  } catch(e) { miniappIds.value = new Set() }
}
function openPreview(item:CouponTemplate){ previewItem.value=item; previewVisible.value=true }
function openVerify(item:CouponTemplate){ verifyItem.value=item; verifyVisible.value=true }
function clearSearch(){ keyword.value=''; loadCoupons() }
function switchTab(v:string){ activeTab.value=v; loadCoupons() }
function viewDetail(item:CouponTemplate){ openPreview(item) }
function editCoupon(item:CouponTemplate){ uni.navigateTo({url:`/pages-sub/marketing/marketing/create-coupon?id=${item.id}`}) }
async function activateCoupon(item:CouponTemplate){ try{ await couponsApi.activate(item.id); uni.showToast({title:'已启用',icon:'success'}); await Promise.all([loadCoupons(),loadStats()]) }catch(e){ uni.showToast({title:'启用失败',icon:'none'}) } }
async function stopCoupon(item:CouponTemplate){ try{ await couponsApi.pause(item.id); uni.showToast({title:'已停用',icon:'success'}); await Promise.all([loadCoupons(),loadStats()]) }catch(e){ uni.showToast({title:'停用失败',icon:'none'}) } }
onMounted(()=>{ loadCoupons(); loadStats(); loadMiniappIds() })
</script>

<style lang="scss" scoped>
.cp-page{min-height:100vh;background: transparent;padding-bottom:calc(40rpx + env(safe-area-inset-bottom))}
.cp-summary{margin:$uni-spacing-base $uni-spacing-base 0;padding:24rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;box-shadow:$uni-shadow-card-sm}
.cp-summary-head{display:flex;align-items:center;justify-content:space-between}
.cp-summary-title{display:block;font-size:$zx-font-subtitle;font-weight:700;color:$uni-text-color}
.cp-summary-sub{display:block;margin-top:5rpx;font-size:$zx-font-micro;color:$uni-gray-400}
.cp-summary-icon{width:62rpx;height:62rpx;border-radius:50%;display:flex;align-items:center;justify-content:center;background:$uni-color-primary-soft}
.cp-summary-icon image{width:36rpx;height:36rpx}
.cp-metrics{display:flex;gap:8rpx;margin-top:18rpx}
.cp-metric{flex:1;min-width:0;padding:14rpx 4rpx;border-radius:$uni-border-radius-base;display:flex;flex-direction:column;align-items:center;gap:4rpx}
.cp-metric--blue{background:$uni-color-primary-soft}.cp-metric--orange{background:$uni-color-warning-soft}.cp-metric--green{background:$uni-color-success-soft}.cp-metric--gray{background:$uni-bg-color-page}
.cp-metric-value{font-size:$zx-font-body;font-weight:800;color:$uni-text-color;font-family:'SF Mono','Fira Code',monospace}.cp-metric--blue .cp-metric-value{color:$uni-color-primary}.cp-metric--orange .cp-metric-value{color:$uni-color-warning}.cp-metric--green .cp-metric-value{color:$uni-color-success}
.cp-metric-label{font-size:$zx-font-micro;color:$uni-gray-400}
.cp-actions{display:flex;gap:12rpx;margin:18rpx $uni-spacing-base 0}
.cp-action{flex:1;height:76rpx;border-radius:$uni-border-radius-pill;display:flex;align-items:center;justify-content:center;gap:10rpx;font-size:$zx-font-caption;font-weight:600}
.cp-action--create{background:linear-gradient(135deg,$uni-color-error,$uni-color-warning);color:$uni-text-color-inverse}
.cp-action--verify{background:$uni-color-primary;color:$uni-text-color-inverse}
.cp-action-icon{font-size:$zx-font-title;line-height:1;margin-top:-4rpx}
.cp-action image{width:30rpx;height:30rpx}
.cp-search{display:flex;align-items:center;gap:10rpx;height:70rpx;margin:18rpx $uni-spacing-base 0;padding:0 20rpx;background:$uni-bg-color;border-radius:35rpx;border:1rpx solid $zx-black-30}
.cp-search-icon{width:26rpx;height:26rpx;flex-shrink:0}.cp-search-input{flex:1;min-width:0;font-size:$zx-font-caption;color:$uni-text-color}.cp-placeholder{color:$uni-gray-300}.cp-search-clear{width:24rpx;height:24rpx;opacity:.6}
.cp-tabs{white-space:nowrap;padding:16rpx $uni-spacing-base 0}
.cp-tab{display:inline-flex;align-items:center;height:52rpx;padding:0 20rpx;margin-right:10rpx;border-radius:$uni-border-radius-pill;background:$uni-bg-color;border:1rpx solid $zx-black-30;font-size:$zx-font-caption;color:$uni-gray-500}
.cp-tab--active{background:$uni-text-color;border-color:$uni-text-color;color:$uni-text-color-inverse;font-weight:600}
.cp-list-head{display:flex;justify-content:space-between;align-items:baseline;margin:18rpx $uni-spacing-base 10rpx}
.cp-list-title{font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.cp-list-count{font-size:$zx-font-micro;color:$uni-gray-400}
.cp-loading{padding:80rpx 0;text-align:center;font-size:$zx-font-caption;color:$uni-gray-400}
.cp-list{padding:0 $uni-spacing-base}
.cp-card{display:flex;background:$uni-bg-color;border-radius:$uni-border-radius-lg;overflow:hidden;margin-bottom:14rpx;border:1rpx solid $zx-black-30;box-shadow:$uni-shadow-card-sm}
.cp-card-left{width:180rpx;flex-shrink:0;display:flex;flex-direction:column;align-items:center;justify-content:center;padding:20rpx 8rpx;position:relative}
.cp-card-left::after{content:'';position:absolute;right:0;top:0;bottom:0;width:2rpx;background-image:radial-gradient(circle,$uni-bg-color 3rpx,transparent 3rpx);background-size:2rpx 12rpx}
.cp-card-left--full{background:$uni-color-error}.cp-card-left--discount{background:$uni-color-warning}.cp-card-left--shipping{background:$uni-color-success}
.cp-amount{font-size:$zx-font-headline;font-weight:800;color:$uni-text-color-inverse;line-height:1}.cp-amount--text{font-size:$zx-font-subtitle}.cp-symbol{font-size:$zx-font-caption;margin-right:2rpx}
.cp-condition{font-size:$zx-font-micro;color:$zx-white-850;margin-top:8rpx}
.cp-card-right{flex:1;min-width:0;padding:18rpx;display:flex;flex-direction:column;gap:6rpx}
.cp-card-head{display:flex;align-items:flex-start;justify-content:space-between;gap:10rpx}
.cp-name{flex:1;min-width:0;font-size:$zx-font-body;font-weight:700;color:$uni-text-color;line-height:1.35;word-break:break-all}
.cp-status{flex-shrink:0;padding:4rpx 12rpx;border-radius:$uni-border-radius-pill;font-size:$zx-font-micro;font-weight:600}
.cp-status--not_started{background:$uni-color-primary-soft;color:$uni-color-primary}.cp-status--ongoing{background:$uni-color-success-soft;color:$uni-color-success}.cp-status--ended{background:$uni-bg-color-soft;color:$uni-gray-400}.cp-status--paused{background:$uni-color-warning-soft;color:$uni-color-warning}
.cp-type{font-size:$zx-font-micro;color:$uni-color-primary}.cp-validity{font-size:$zx-font-micro;color:$uni-gray-400}
.cp-stats{display:flex;gap:18rpx;margin-top:4rpx;font-size:$zx-font-micro;color:$uni-gray-500}
.cp-actions-row{display:flex;gap:8rpx;margin-top:6rpx}
.cp-mini{padding:7rpx 16rpx;border-radius:$uni-border-radius-pill;background:$uni-bg-color-page;color:$uni-gray-500;font-size:$zx-font-micro}
.cp-mini--primary{background:$uni-color-primary;color:$uni-text-color-inverse}.cp-mini--danger{background:$uni-color-error-soft;color:$uni-color-error}
.cp-empty{display:flex;flex-direction:column;align-items:center;margin:$uni-spacing-base;padding:60rpx 30rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;text-align:center}
.cp-empty-icon{width:84rpx;height:84rpx;opacity:.55}.cp-empty-title{margin-top:16rpx;font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.cp-empty-sub{margin-top:8rpx;font-size:$zx-font-micro;color:$uni-gray-400}
.cp-bottom-space{height:calc(30rpx + env(safe-area-inset-bottom))}
.cp-metric--channel{background:$uni-color-primary-soft}.cp-metric--channel .cp-metric-value{color:$uni-color-primary}
.cp-channel{display:flex;align-items:center;gap:8rpx;margin-top:6rpx;padding:8rpx 10rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;font-size:$zx-font-micro;color:$uni-gray-400}.cp-channel--on{background:$uni-color-success-soft;color:$uni-color-success}.cp-channel-dot{width:10rpx;height:10rpx;border-radius:50%;background:currentColor;flex-shrink:0}.cp-channel-actions{margin-left:auto;display:flex;gap:6rpx}
.cp-mini--preview{background:$uni-color-primary-soft;color:$uni-color-primary}.cp-mini--verify{background:$uni-color-success-soft;color:$uni-color-success}
.cp-modal-mask{position:fixed;inset:0;z-index:100;background:$zx-black-500;display:flex;align-items:center;justify-content:center}.cp-modal{width:620rpx;max-height:82vh;background:$uni-bg-color;border-radius:$uni-border-radius-lg;display:flex;flex-direction:column}.cp-modal-head{height:80rpx;padding:0 24rpx;border-bottom:1rpx solid $uni-gray-50;display:flex;align-items:center;justify-content:space-between}.cp-modal-title{font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.cp-modal-close{font-size:$zx-font-headline;color:$uni-gray-400;line-height:1}.cp-modal-body{padding:24rpx;flex:1}
.cp-preview-card{display:flex;border-radius:22rpx;overflow:hidden;border:1rpx solid $zx-black-30}.cp-preview-left{width:220rpx;padding:34rpx 12rpx;display:flex;flex-direction:column;align-items:center;justify-content:center;background:$uni-color-error;color:$uni-text-color-inverse}.cp-preview-discount .cp-preview-left{background:$uni-color-warning}.cp-preview-shipping .cp-preview-left{background:$uni-color-success}.cp-preview-symbol{font-size:$zx-font-body}.cp-preview-value{font-size:$zx-font-display;font-weight:800;line-height:1}.cp-preview-cond{margin-top:10rpx;font-size:$zx-font-micro}.cp-preview-right{flex:1;min-width:0;padding:24rpx;display:flex;flex-direction:column;gap:8rpx}.cp-preview-name{font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.cp-preview-desc,.cp-preview-scope{font-size:$zx-font-micro;line-height:1.5;color:$uni-gray-500}.cp-preview-note{margin-top:18rpx;font-size:$zx-font-micro;line-height:1.5;color:$uni-gray-400}
.cp-verify-item{padding:16rpx;margin-bottom:12rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;border:1rpx solid $zx-black-30}.cp-verify-head{display:flex;align-items:center;justify-content:space-between}.cp-verify-title{font-size:$zx-font-caption;font-weight:700;color:$uni-text-color}.cp-verify-status{padding:4rpx 10rpx;border-radius:$uni-border-radius-pill;font-size:$zx-font-micro;font-weight:600}.cp-verify-status--success{background:$uni-color-success-soft;color:$uni-color-success}.cp-verify-status--warn{background:$uni-color-warning-soft;color:$uni-color-warning}.cp-verify-status--muted{background:$uni-bg-color-soft;color:$uni-gray-400}.cp-verify-desc{display:block;margin-top:8rpx;font-size:$zx-font-micro;line-height:1.5;color:$uni-gray-500}.cp-verify-metrics{display:flex;gap:8rpx;margin-top:10rpx}.cp-verify-metric{flex:1;padding:10rpx;border-radius:12rpx;background:$uni-bg-color;display:flex;flex-direction:column;align-items:center}.cp-verify-metric-value{font-size:$zx-font-caption;font-weight:700;color:$uni-text-color}.cp-verify-metric-label{font-size:$zx-font-micro;color:$uni-gray-400}
</style>
