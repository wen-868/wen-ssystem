<template>
    <view class="bg-page">
        <page-header title="砍价活动" @back="goBack" />

        <view class="bg-summary">
            <view class="bg-summary-head">
                <view><text class="bg-summary-title">砍价概览</text><text class="bg-summary-sub">真实活动数据</text></view>
                <view class="bg-summary-icon"><image src="/static/icons/fn-bargain.svg" mode="aspectFit" /></view>
            </view>
            <view class="bg-metrics">
                <view class="bg-metric bg-metric--total"><text class="bg-metric-value">{{ total }}</text><text class="bg-metric-label">全部活动</text></view>
                <view class="bg-metric bg-metric--active"><text class="bg-metric-value">{{ activeCount }}</text><text class="bg-metric-label">进行中</text></view>
                <view class="bg-metric bg-metric--ended"><text class="bg-metric-value">{{ endedCount }}</text><text class="bg-metric-label">已结束</text></view>
            </view>
        </view>

        <view class="bg-toolbar">
            <view class="bg-search">
                <image class="bg-search-icon" src="/static/icons/ic/search.svg" mode="aspectFit" />
                <input class="bg-search-input" v-model="keyword" type="text" placeholder="搜索砍价活动" placeholder-class="bg-placeholder" @confirm="onSearch" />
                <image class="bg-search-clear" v-if="keyword" @tap="clearSearch" src="/static/icons/ic/clear.svg" mode="aspectFit" />
            </view>
            <view class="bg-add" @tap="openCreate"><text class="bg-add-icon">+</text><text>新建活动</text></view>
        </view>

        <scroll-view class="bg-tabs" scroll-x :show-scrollbar="false">
            <view v-for="t in statusTabs" :key="t.value" class="bg-tab" :class="{ 'bg-tab--active': activeStatus === t.value }" @tap="switchStatus(t.value)">{{ t.label }}</view>
        </scroll-view>

        <view class="bg-notice">
            <text class="bg-notice-title">活动说明</text>
            <text class="bg-notice-text">新建与编辑砍价活动功能暂未开放，敬请期待。</text>
        </view>

        <view class="bg-list-head"><text class="bg-list-title">活动列表</text><text class="bg-list-count">{{ displayList.length }} / {{ total }}</text></view>

        <view class="bg-loading" v-if="loading && list.length === 0">加载中...</view>
        <view class="bg-list" v-else-if="displayList.length > 0">
            <view class="bg-card" v-for="item in displayList" :key="item.id">
                <view class="bg-card-top">
                    <view class="bg-title-wrap">
                        <text class="bg-name">{{ item.activityName }}</text>
                        <text class="bg-product">{{ productLabel(item) }}</text>
                    </view>
                    <text class="bg-status" :class="'bg-status--' + item.status.toLowerCase()">{{ statusLabel(item.status) }}</text>
                </view>

                <view class="bg-price-row">
                    <view class="bg-price-cell"><text class="bg-price-label">底价</text><text class="bg-price">¥{{ money(item.minPrice) }}</text></view>
                    <view class="bg-price-cell"><text class="bg-price-label">原价</text><text class="bg-origin">¥{{ money(item.originalPrice) }}</text></view>
                    <view class="bg-price-cell"><text class="bg-price-label">已砍</text><text class="bg-sold">{{ fmtQty(item.soldCount) }} 件</text></view>
                </view>

                <view class="bg-stock">
                    <view class="bg-stock-head"><text>最多砍 {{ item.bargainTimes }} 刀</text><text>每刀 ¥{{ money(item.helpMinAmount) }} ~ ¥{{ money(item.helpMaxAmount) }}</text></view>
                    <view class="bg-stock-track"><view class="bg-stock-fill" :style="{ width: soldPercent(item) + '%' }"></view></view>
                </view>

                <view class="bg-channel-row">
                    <view class="bg-channel" :class="{ 'bg-channel--on': item.status === 'ACTIVE' }"><text class="bg-channel-dot"></text><text>活动状态：{{ statusLabel(item.status) }}</text></view>
                    <view class="bg-channel"><text class="bg-channel-dot"></text><text>小程序商城：未投放</text></view>
                </view>

                <view class="bg-card-foot"><text class="bg-time">{{ formatTime(item.startTime) }} ~ {{ formatTime(item.endTime) }} · {{ item.timeLimitHours }}h 内完成</text></view>
                <view class="bg-action-row" @tap.stop>
                    <text class="bg-action bg-action--preview" @tap.stop="openPreview(item)">投放预览</text>
                    <text class="bg-action bg-action--verify" @tap.stop="openVerify(item)">效果验收</text>
                    <text class="bg-action" @tap.stop="goRecords(item)">参与记录</text>
                    <text class="bg-action" @tap.stop="goDetail(item)">详情</text>
                    <text class="bg-action bg-action--warn" v-if="item.status === 'ACTIVE'" @tap.stop="endItem(item)">结束</text>
                </view>
            </view>

            <view class="bg-load-more" v-if="list.length < total"><text v-if="loading">加载中...</text><text v-else @tap="loadMore">点击加载更多</text></view>
        </view>

        <view class="bg-empty" v-else-if="!loading">
            <image class="bg-empty-icon" src="/static/icons/ic/tag.svg" mode="aspectFit" />
            <text class="bg-empty-title">{{ keyword || activeStatus ? '没有匹配的活动' : '暂无砍价活动' }}</text>
            <text class="bg-empty-sub">新建砍价活动功能暂未开放</text>
        </view>

        <!-- 投放预览 -->
        <view class="bg-modal-mask" v-if="previewVisible" @tap="previewVisible = false">
            <view class="bg-modal bg-preview-modal" data-sheet-drag @tap.stop>
                <view class="bg-modal-head">
                    <text class="bg-modal-title">投放预览 · 小程序商城</text>
                    <text class="bg-modal-close" @tap="previewVisible = false">×</text>
                </view>
                <scroll-view class="bg-preview-body" scroll-y v-if="previewItem">
                    <view class="bg-preview-phone">
                        <view class="bg-preview-top">智享商城 · 砍价优惠</view>
                        <view class="bg-preview-hero">
                            <text class="bg-preview-tag">BARGAIN</text>
                            <text class="bg-preview-hero-title">{{ previewItem.activityName }}</text>
                            <text class="bg-preview-hero-sub">最低可砍至 ¥{{ money(previewItem.minPrice) }}</text>
                        </view>
                        <view class="bg-preview-card">
                            <view class="bg-preview-thumb"><image src="/static/icons/ic/wine.svg" mode="aspectFit" /></view>
                            <view class="bg-preview-info">
                                <text class="bg-preview-name">{{ productLabel(previewItem) }}</text>
                                <view class="bg-preview-price-row"><text class="bg-preview-price">¥{{ money(previewItem.minPrice) }}</text><text class="bg-preview-origin">¥{{ money(previewItem.originalPrice) }}</text></view>
                                <text class="bg-preview-meta">最多 {{ previewItem.bargainTimes }} 刀 · 每刀 ¥{{ money(previewItem.helpMinAmount) }} ~ ¥{{ money(previewItem.helpMaxAmount) }}</text>
                            </view>
                        </view>
                        <view class="bg-preview-time">活动时间：{{ formatTime(previewItem.startTime) }} ~ {{ formatTime(previewItem.endTime) }}</view>
                        <view class="bg-preview-status">投放状态暂未同步</view>
                    </view>
                    <view class="bg-preview-note">预览数据来自当前砍价活动，实际投放以小程序商城展示为准。</view>
                </scroll-view>
            </view>
        </view>

        <!-- 投放效果验收 -->
        <view class="bg-modal-mask" v-if="verifyVisible" @tap="verifyVisible = false">
            <view class="bg-modal bg-verify-modal" data-sheet-drag @tap.stop>
                <view class="bg-modal-head">
                    <text class="bg-modal-title">投放效果验收</text>
                    <text class="bg-modal-close" @tap="verifyVisible = false">×</text>
                </view>
                <scroll-view class="bg-verify-body" scroll-y>
                    <view class="bg-verify-item" v-for="row in verificationRows" :key="row.key">
                        <view class="bg-verify-head"><text class="bg-verify-title">{{ row.title }}</text><text class="bg-verify-status" :class="'bg-verify-status--' + row.tone">{{ row.status }}</text></view>
                        <text class="bg-verify-desc">{{ row.desc }}</text>
                        <view class="bg-verify-metrics" v-if="row.metrics">
                            <view class="bg-verify-metric" v-for="m in row.metrics" :key="m.label"><text class="bg-verify-metric-value">{{ m.value }}</text><text class="bg-verify-metric-label">{{ m.label }}</text></view>
                        </view>
                    </view>
                    <view class="bg-verify-loading" v-if="verifyLoading">正在读取真实参与记录...</view>
                </scroll-view>
            </view>
        </view>

        <view class="bg-bottom-space"></view>
    </view>
</template>

<script setup lang="ts">
import { businessSettingsState, formatMoneyNumber, formatQuantityNumber } from '@/utils/business-settings'
import { computed, onMounted, ref } from 'vue'
import { communityMarketingApi, type BargainActivity, type ParticipationRecordListResult } from '@/api/modules/community-marketing'
import { productsApi } from '@/api/modules/products'
import { usePermissionGate } from '@/composables/usePermissionGate'

const { buttonGate } = usePermissionGate()
const gateWrite = buttonGate(['marketing:create'])

const statusTabs = [
  { label: '全部', value: '' },
  { label: '进行中', value: 'ACTIVE' },
  { label: '未开始', value: 'DRAFT' },
  { label: '已结束', value: 'ENDED' },
] as const

const keyword = ref('')
const activeStatus = ref('')
const list = ref<BargainActivity[]>([])
const total = ref(0)
const page = ref(1)
const pageSize = 20
const loading = ref(false)
const productNames = ref<Map<number, string>>(new Map())

const previewVisible = ref(false)
const previewItem = ref<BargainActivity | null>(null)
const verifyVisible = ref(false)
const verifyItem = ref<BargainActivity | null>(null)
const verifyLoading = ref(false)
const verifyRecordResult = ref<ParticipationRecordListResult | null>(null)

const displayList = computed(() => {
  const k = keyword.value.trim().toLowerCase()
  if (!k) return list.value
  return list.value.filter(item => [item.activityName, productLabel(item)].some(v => String(v || '').toLowerCase().includes(k)))
})
const activeCount = computed(() => list.value.filter(i => i.status === 'ACTIVE').length)
const endedCount = computed(() => list.value.filter(i => i.status === 'ENDED').length)

interface VerificationRow { key: string; title: string; status: string; tone: string; desc: string; metrics?: Array<{ label: string; value: string }> }
const verificationRows = computed<VerificationRow[]>(() => {
  const item = verifyItem.value
  if (!item) return []
  const records = Number(verifyRecordResult.value?.total ?? 0)
  return [
    { key: 'channel', title: '投放渠道', status: '未确认', tone: 'warn', desc: '暂无法确认小程序商城的实际展示情况。' },
    { key: 'config', title: '活动配置', status: '通过', tone: 'success', desc: '底价、原价、砍价刀数与单刀金额均来自真实活动配置。', metrics: [{ label: '底价', value: `¥${money(item.minPrice)}` }, { label: '原价', value: `¥${money(item.originalPrice)}` }, { label: '刀数', value: `${item.bargainTimes}` }] },
    { key: 'effect', title: '参与效果', status: records > 0 ? '有参与' : '待观察', tone: records > 0 ? 'success' : 'muted', desc: records > 0 ? '已读取到真实砍价参与记录。' : '当前暂无砍价参与记录。', metrics: [{ label: '参与记录', value: `${records}` }, { label: '已售', value: `${fmtQty(item.soldCount)}` }, { label: '库存', value: `${fmtQty(item.totalStock)}` }] },
    { key: 'time', title: '活动时效', status: item.status === 'ACTIVE' ? '进行中' : statusLabel(item.status), tone: item.status === 'ACTIVE' ? 'success' : 'muted', desc: `活动时间：${formatTime(item.startTime)} ~ ${formatTime(item.endTime)}；${item.timeLimitHours} 小时内完成。` },
  ]
})

function goBack(){ const p=getCurrentPages(); p.length>1?uni.navigateBack():uni.reLaunch({url:'/pages/functions/functions'}) }
function money(v:number|string|null|undefined){ return formatMoneyNumber(v, businessSettingsState) }
function fmtQty(v:any){ return formatQuantityNumber(v, businessSettingsState) }
function statusLabel(s:string){ const map:Record<string,string>={DRAFT:'未开始',ACTIVE:'进行中',ENDED:'已结束'}; return map[s]||s||'未知' }
function productLabel(item:BargainActivity){ return productNames.value.get(item.skuId) || '未命名商品' }
function formatTime(v?:string){ return v ? String(v).replace('T',' ').slice(0,16) : '暂无' }
function soldPercent(item:BargainActivity){ const t=Number(item.totalStock||0); return t>0?Math.max(0,Math.min(100,Math.round((Number(item.soldCount||0)/t)*100))):0 }
function ensureWrite(){ if (gateWrite.value.enabled) return true; uni.showToast({ title: gateWrite.value.hint || '无操作权限', icon: 'none' }); return false }

async function loadList(reset=false){
  if(loading.value)return
  if(reset){page.value=1;list.value=[]}
  loading.value=true
  try{
    const res=await communityMarketingApi.listBargains({page:page.value,pageSize,status:activeStatus.value||undefined})
    list.value=reset?res.records:[...list.value,...res.records]
    total.value=Number(res.total ?? list.value.length)
  }catch(e){
    if(reset){list.value=[];total.value=0}
    uni.showToast({title:'加载失败',icon:'none'})
  }
  finally{loading.value=false}
}
async function loadProducts(){
  try{
    const res=await productsApi.list({page:1,pageSize:100})
    const map=new Map(productNames.value)
    res.list.forEach(p=>{ if(p.skuId) map.set(Number(p.skuId), p.name) })
    productNames.value=map
  }catch(e){ /* 商品名称加载失败时回退展示 SKU */ }
}
function loadMore(){ if(loading.value||list.value.length>=total.value)return; page.value++; loadList(false) }
function onSearch(){}
function clearSearch(){keyword.value=''}
function switchStatus(v:string){ if(activeStatus.value===v)return; activeStatus.value=v; loadList(true) }
function openPreview(item:BargainActivity){ previewItem.value=item; previewVisible.value=true }
async function openVerify(item:BargainActivity){
  verifyItem.value=item; verifyVisible.value=true; verifyRecordResult.value=null; verifyLoading.value=true
  try{ verifyRecordResult.value=await communityMarketingApi.getBargainRecords(item.id,{page:1,pageSize:1}) }
  catch(e){ verifyRecordResult.value=null }
  finally{ verifyLoading.value=false }
}

function openCreate(){ if(!ensureWrite())return; uni.showToast({title:'新建砍价活动功能暂未开放，敬请期待',icon:'none'}) }

function goDetail(item:BargainActivity){ uni.navigateTo({url:`/pages-sub/marketing/marketing/bargain-detail?id=${item.id}`}) }
function goRecords(item:BargainActivity){ uni.navigateTo({url:`/pages-sub/marketing/marketing/participation-records?type=bargain&activityId=${item.id}`}) }
function endItem(item:BargainActivity){
  if(!ensureWrite())return
  void (async()=>{ try{ await communityMarketingApi.endBargain(item.id); uni.showToast({title:'操作成功',icon:'success'}); await loadList(true) }catch(e){ uni.showToast({title:'操作失败',icon:'none'}) } })()
}
onMounted(()=>{ loadList(true); loadProducts() })
</script>

<style lang="scss" scoped>
.bg-page{min-height:100vh;background: transparent;padding-bottom:calc(40rpx + env(safe-area-inset-bottom))}
.bg-summary{margin:$uni-spacing-base;padding:24rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;box-shadow:$uni-shadow-card-sm}
.bg-summary-head{display:flex;align-items:center;justify-content:space-between}.bg-summary-title{display:block;font-size:$zx-font-subtitle;font-weight:700;color:$uni-text-color}.bg-summary-sub{display:block;margin-top:5rpx;font-size:$zx-font-micro;color:$uni-gray-400}
.bg-summary-icon{width:62rpx;height:62rpx;border-radius:50%;background:$uni-color-error-soft;display:flex;align-items:center;justify-content:center}.bg-summary-icon image{width:36rpx;height:36rpx}
.bg-metrics{display:flex;gap:8rpx;margin-top:18rpx}.bg-metric{flex:1;padding:14rpx 4rpx;border-radius:$uni-border-radius-base;display:flex;flex-direction:column;align-items:center;gap:4rpx}.bg-metric--total{background:$uni-color-error-soft}.bg-metric--active{background:$uni-color-success-soft}.bg-metric--ended{background:$uni-bg-color-page}
.bg-metric-value{font-size:$zx-font-body;font-weight:800;color:$uni-text-color;font-family:'SF Mono','Fira Code',monospace}.bg-metric-label{font-size:$zx-font-micro;color:$uni-gray-400}
.bg-toolbar{display:flex;gap:12rpx;margin:18rpx $uni-spacing-base 0}.bg-search{flex:1;min-width:0;height:72rpx;display:flex;align-items:center;gap:10rpx;padding:0 20rpx;background:$uni-bg-color;border-radius:36rpx;border:1rpx solid $zx-black-30}.bg-search-icon{width:26rpx;height:26rpx;flex-shrink:0}.bg-search-input{flex:1;min-width:0;font-size:$zx-font-caption;color:$uni-text-color}.bg-placeholder{color:$uni-gray-300}.bg-search-clear{width:24rpx;height:24rpx;opacity:.6}
.bg-add{height:72rpx;padding:0 20rpx;border-radius:36rpx;background:$uni-color-primary;color:$uni-text-color-inverse;display:flex;align-items:center;gap:6rpx;font-size:$zx-font-caption;font-weight:600;flex-shrink:0}.bg-add-icon{font-size:$zx-font-title;line-height:1;margin-top:-4rpx}
.bg-tabs{white-space:nowrap;padding:16rpx $uni-spacing-base 0}.bg-tab{display:inline-flex;align-items:center;height:52rpx;padding:0 20rpx;margin-right:10rpx;border-radius:$uni-border-radius-pill;background:$uni-bg-color;border:1rpx solid $zx-black-30;font-size:$zx-font-caption;color:$uni-gray-500}.bg-tab--active{background:$uni-text-color;border-color:$uni-text-color;color:$uni-text-color-inverse;font-weight:600}
.bg-notice{margin:14rpx $uni-spacing-base 0;padding:14rpx 18rpx;border-radius:$uni-border-radius-base;background:$uni-color-warning-soft;border:1rpx solid $uni-color-warning}.bg-notice-title{display:block;font-size:$zx-font-caption;font-weight:700;color:$uni-color-warning}.bg-notice-text{display:block;margin-top:5rpx;font-size:$zx-font-micro;line-height:1.5;color:$uni-gray-500}
.bg-list-head{display:flex;justify-content:space-between;margin:18rpx $uni-spacing-base 10rpx}.bg-list-title{font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.bg-list-count{font-size:$zx-font-micro;color:$uni-gray-400}.bg-loading{padding:80rpx 0;text-align:center;font-size:$zx-font-caption;color:$uni-gray-400}
.bg-list{padding:0 $uni-spacing-base}.bg-card{margin-bottom:14rpx;padding:20rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;box-shadow:$uni-shadow-card-sm}
.bg-card-top{display:flex;justify-content:space-between;gap:12rpx}.bg-title-wrap{flex:1;min-width:0}.bg-name{font-size:$zx-font-body;font-weight:700;color:$uni-text-color;word-break:break-all}.bg-product{display:block;font-size:$zx-font-micro;color:$uni-gray-400;margin-top:5rpx;word-break:break-all}
.bg-status{flex-shrink:0;padding:4rpx 12rpx;border-radius:$uni-border-radius-pill;font-size:$zx-font-micro;font-weight:600;height:max-content}
.bg-price-row{display:flex;gap:8rpx;margin-top:16rpx}.bg-price-cell{flex:1;padding:12rpx 6rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;display:flex;flex-direction:column;align-items:center;gap:4rpx}.bg-price-label{font-size:$zx-font-micro;color:$uni-gray-400}.bg-price{font-size:$zx-font-body;font-weight:800;color:$uni-color-error;font-family:'SF Mono','Fira Code',monospace}.bg-origin{font-size:$zx-font-caption;color:$uni-gray-300;text-decoration:line-through}.bg-sold{font-size:$zx-font-caption;font-weight:700;color:$uni-gray-500}
.bg-stock{margin-top:14rpx}.bg-stock-head{display:flex;justify-content:space-between;font-size:$zx-font-micro;color:$uni-gray-400}.bg-stock-track{height:8rpx;margin-top:8rpx;border-radius:4rpx;background:$uni-gray-100;overflow:hidden}.bg-stock-fill{height:100%;border-radius:4rpx;background:$uni-color-error}
.bg-channel-row{display:flex;gap:8rpx;margin-top:14rpx}.bg-channel{flex:1;display:flex;align-items:center;gap:6rpx;padding:10rpx 12rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;font-size:$zx-font-micro;color:$uni-gray-400}.bg-channel--on{background:$uni-color-success-soft;color:$uni-color-success}.bg-channel-dot{width:10rpx;height:10rpx;border-radius:50%;background:currentColor;flex-shrink:0}
.bg-card-foot{margin-top:12rpx}.bg-time{font-size:$zx-font-micro;color:$uni-gray-400}
.bg-action-row{display:flex;flex-wrap:wrap;gap:6rpx;margin-top:14rpx;padding-top:12rpx;border-top:1rpx solid $uni-gray-50;justify-content:flex-end}
.bg-action{padding:7rpx 12rpx;border-radius:$uni-border-radius-pill;background:$uni-bg-color-page;color:$uni-gray-500;font-size:$zx-font-micro}
.bg-action--preview{background:$uni-color-primary-soft;color:$uni-color-primary}.bg-action--verify{background:$uni-color-success-soft;color:$uni-color-success}.bg-action--warn{background:$uni-color-warning-soft;color:$uni-color-warning}.bg-load-more{padding:18rpx 0;text-align:center;font-size:$zx-font-caption;color:$uni-gray-400}
.bg-empty{display:flex;flex-direction:column;align-items:center;margin:$uni-spacing-base;padding:60rpx 30rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;text-align:center}.bg-empty-icon{width:84rpx;height:84rpx;opacity:.55}.bg-empty-title{margin-top:16rpx;font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.bg-empty-sub{margin-top:8rpx;font-size:$zx-font-micro;color:$uni-gray-400}
.bg-modal-mask{position:fixed;inset:0;z-index:100;background:$zx-black-500;display:flex;align-items:flex-end}.bg-modal{width:100%;max-height:92vh;background:$uni-bg-color;border-radius:$uni-border-radius-lg $uni-border-radius-lg 0 0;display:flex;flex-direction:column}
.bg-modal-head{height:88rpx;padding:0 28rpx;display:flex;align-items:center;justify-content:space-between;border-bottom:1rpx solid $uni-gray-50}.bg-modal-title{font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.bg-modal-close{font-size:$zx-font-headline;color:$uni-gray-400;line-height:1}
.bg-field-row 






.bg-bottom-space{height:calc(30rpx + env(safe-area-inset-bottom))}
.bg-preview-modal{height:80vh}.bg-preview-body{padding:24rpx 28rpx;flex:1}.bg-preview-phone{background:#fff;border:1rpx solid $zx-black-30;border-radius:32rpx;padding:20rpx}.bg-preview-top{text-align:center;font-size:$zx-font-caption;font-weight:700;color:$uni-text-color;padding-bottom:18rpx;border-bottom:1rpx solid $uni-gray-50}.bg-preview-hero{margin-top:18rpx;padding:24rpx;border-radius:20rpx;background:linear-gradient(135deg,$uni-color-error,$uni-color-warning);color:$uni-text-color-inverse;display:flex;flex-direction:column;gap:8rpx}.bg-preview-tag{font-size:$zx-font-micro;letter-spacing:2rpx;opacity:.82}.bg-preview-hero-title{font-size:$zx-font-title;font-weight:800}.bg-preview-hero-sub{font-size:$zx-font-caption;opacity:.9}.bg-preview-card{display:flex;gap:16rpx;align-items:center;margin-top:18rpx;padding:16rpx;border-radius:18rpx;background:$uni-bg-color-page}.bg-preview-thumb{width:96rpx;height:96rpx;border-radius:16rpx;background:$uni-color-error-soft;display:flex;align-items:center;justify-content:center}.bg-preview-thumb image{width:52rpx;height:52rpx}.bg-preview-info{flex:1;min-width:0}.bg-preview-name{font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.bg-preview-price-row{display:flex;align-items:baseline;gap:10rpx;margin-top:6rpx}.bg-preview-price{font-size:$zx-font-subtitle;font-weight:800;color:$uni-color-error}.bg-preview-origin{font-size:$zx-font-micro;color:$uni-gray-300;text-decoration:line-through}.bg-preview-meta{display:block;margin-top:5rpx;font-size:$zx-font-micro;color:$uni-gray-400}.bg-preview-time{margin-top:16rpx;font-size:$zx-font-micro;color:$uni-gray-400}.bg-preview-status{margin-top:12rpx;padding:12rpx 16rpx;border-radius:14rpx;background:$uni-color-warning-soft;color:$uni-color-warning;font-size:$zx-font-micro;text-align:center}.bg-preview-note{margin-top:18rpx;font-size:$zx-font-micro;line-height:1.5;color:$uni-gray-400}
.bg-verify-modal{height:82vh}.bg-verify-body{padding:20rpx 28rpx;flex:1}.bg-verify-item{padding:18rpx;margin-bottom:14rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;border:1rpx solid $zx-black-30}.bg-verify-head{display:flex;align-items:center;justify-content:space-between;gap:12rpx}.bg-verify-title{font-size:$zx-font-caption;font-weight:700;color:$uni-text-color}.bg-verify-status{padding:4rpx 12rpx;border-radius:$uni-border-radius-pill;font-size:$zx-font-micro;font-weight:600}.bg-verify-desc{display:block;margin-top:8rpx;font-size:$zx-font-micro;line-height:1.5;color:$uni-gray-500}.bg-verify-metrics{display:flex;flex-wrap:wrap;gap:8rpx;margin-top:12rpx}.bg-verify-metric{flex:1;min-width:120rpx;padding:10rpx;border-radius:12rpx;background:$uni-bg-color;display:flex;flex-direction:column;align-items:center;gap:4rpx}.bg-verify-metric-value{font-size:$zx-font-caption;font-weight:700;color:$uni-text-color}.bg-verify-metric-label{font-size:$zx-font-micro;color:$uni-gray-400}.bg-verify-loading{padding:24rpx 0;text-align:center;font-size:$zx-font-micro;color:$uni-gray-400}
.bg-status--draft{background:$uni-color-primary-soft;color:$uni-color-primary}.bg-status--active{background:$uni-color-success-soft;color:$uni-color-success}.bg-status--ended{background:$uni-bg-color-soft;color:$uni-gray-400}
.bg-verify-status--success{background:$uni-color-success-soft;color:$uni-color-success}.bg-verify-status--warn{background:$uni-color-warning-soft;color:$uni-color-warning}.bg-verify-status--muted{background:$uni-bg-color-soft;color:$uni-gray-400}
</style>
