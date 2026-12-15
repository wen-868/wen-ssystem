<template>
    <view class="cm-page">
        <page-header title="社群营销" @back="goBack" />

        <view class="cm-summary">
            <view class="cm-summary-head">
                <view><text class="cm-summary-title">社群活动概览</text><text class="cm-summary-sub">拼团 · 砍价 · 秒杀</text></view>
                <view class="cm-summary-icon"><image src="/static/icons/fn-community.svg" mode="aspectFit" /></view>
            </view>
            <view class="cm-metrics">
                <view class="cm-metric cm-metric--total"><text class="cm-metric-value">{{ total }}</text><text class="cm-metric-label">全部活动</text></view>
                <view class="cm-metric cm-metric--active"><text class="cm-metric-value">{{ activeCount }}</text><text class="cm-metric-label">进行中</text></view>
                <view class="cm-metric cm-metric--ended"><text class="cm-metric-value">{{ endedCount }}</text><text class="cm-metric-label">已结束</text></view>
            </view>
        </view>

        <view class="cm-entry-row">
            <view class="cm-entry" @tap="goManage('group_buy')"><image src="/static/icons/fn-group-buy.svg" mode="aspectFit" /><text>拼团管理</text></view>
            <view class="cm-entry" @tap="goManage('bargain')"><image src="/static/icons/fn-bargain.svg" mode="aspectFit" /><text>砍价管理</text></view>
            <view class="cm-entry" @tap="goManage('seckill')"><image src="/static/icons/fn-flash.svg" mode="aspectFit" /><text>秒杀管理</text></view>
        </view>

        <view class="cm-search">
            <image class="cm-search-icon" src="/static/icons/ic/search.svg" mode="aspectFit" />
            <input class="cm-search-input" v-model="keyword" type="text" placeholder="搜索活动名称" placeholder-class="cm-placeholder" @confirm="onSearch" />
            <image class="cm-search-clear" v-if="keyword" @tap="clearSearch" src="/static/icons/ic/clear.svg" mode="aspectFit" />
        </view>

        <scroll-view class="cm-category-tabs" scroll-x :show-scrollbar="false">
            <view v-for="t in categoryTabs" :key="t.value" class="cm-category-tab" :class="{ 'cm-category-tab--active': activeCategory === t.value }" @tap="switchCategory(t.value)">
                <image class="cm-category-icon" :src="t.icon" mode="aspectFit" />
                <text>{{ t.label }}</text>
                <text class="cm-category-count">{{ categoryCount(t.value) }}</text>
            </view>
        </scroll-view>

        <scroll-view class="cm-status-tabs" scroll-x :show-scrollbar="false">
            <view v-for="t in statusTabs" :key="t.value" class="cm-status-tab" :class="{ 'cm-status-tab--active': activeStatus === t.value }" @tap="switchStatus(t.value)">{{ t.label }}</view>
        </scroll-view>

        <view class="cm-list-head"><text class="cm-list-title">活动列表</text><text class="cm-list-count">{{ filteredList.length }} 个</text></view>

        <view class="cm-loading" v-if="loading && total === 0">加载中...</view>
        <view class="cm-list" v-else-if="filteredList.length > 0">
            <view class="cm-card" v-for="item in filteredList" :key="item.type + '_' + item.id">
                <view class="cm-card-top">
                    <view class="cm-title-wrap">
                        <view class="cm-title-row">
                            <text class="cm-type" :class="'cm-type--' + item.type">{{ getTypeLabel(item.type) }}</text>
                            <text class="cm-name">{{ item.name || '未命名活动' }}</text>
                        </view>
                        <text class="cm-period">{{ formatDate(item.startTime) }} ~ {{ formatDate(item.endTime) }}</text>
                    </view>
                    <text class="cm-status" :class="'cm-status--' + item.status.toLowerCase()">{{ getStatusLabel(item.status) }}</text>
                </view>

                <view class="cm-price-row">
                    <text class="cm-price-label">活动价</text>
                    <text class="cm-price">¥{{ money(item.price) }}</text>
                    <text class="cm-origin">¥{{ money(item.originalPrice) }}</text>
                </view>

                <text class="cm-extra">{{ item.extraInfo }}</text>

                <view class="cm-channel-row">
                    <view class="cm-channel" :class="{ 'cm-channel--on': item.status === 'ACTIVE' }"><text class="cm-channel-dot"></text><text>活动状态：{{ getStatusLabel(item.status) }}</text></view>
                    <view class="cm-channel"><text class="cm-channel-dot"></text><text>投放渠道：{{ getTypeLabel(item.type) }}活动页</text></view>
                </view>

                <view class="cm-action-row" @tap.stop>
                    <text class="cm-action" @tap.stop="goDetail(item)">查看详情</text>
                    <text class="cm-action" @tap.stop="goRecords(item)">参与记录</text>
                    <text class="cm-action cm-action--warn" v-if="item.status === 'ACTIVE'" @tap.stop="endActivity(item)">结束活动</text>
                </view>
            </view>
        </view>

        <view class="cm-empty" v-else-if="!loading">
            <image class="cm-empty-icon" src="/static/icons/ic/empty.svg" mode="aspectFit" />
            <text class="cm-empty-title">{{ keyword || activeStatus || activeCategory !== 'all' ? '没有匹配的活动' : '暂无社群活动' }}</text>
            <text class="cm-empty-sub">新建活动请进入对应活动管理页</text>
            <view class="cm-empty-actions">
                <view class="cm-empty-btn" @tap="goManage('group_buy')">拼团管理</view>
                <view class="cm-empty-btn" @tap="goManage('bargain')">砍价管理</view>
                <view class="cm-empty-btn" @tap="goManage('seckill')">秒杀管理</view>
            </view>
        </view>

        <view class="cm-bottom-space"></view>
    </view>
</template>

<script setup lang="ts">
import { businessSettingsState, formatMoneyNumber, formatQuantityNumber } from '@/utils/business-settings'
import { computed, onMounted, ref } from 'vue'
import { communityMarketingApi, type GroupBuyActivity, type BargainActivity, type SeckillActivity } from '@/api/modules/community-marketing'

type ActivityType = 'group_buy' | 'bargain' | 'seckill'
interface ActivityItem {
  id: number
  type: ActivityType
  name: string
  price: number
  originalPrice: number
  extraInfo: string
  startTime: string
  endTime: string
  status: string
}

const categoryTabs = [
  { label: '全部', value: 'all', icon: '/static/icons/ic/gift.svg' },
  { label: '拼团', value: 'group_buy', icon: '/static/icons/fn-group-buy.svg' },
  { label: '砍价', value: 'bargain', icon: '/static/icons/fn-bargain.svg' },
  { label: '秒杀', value: 'seckill', icon: '/static/icons/fn-flash.svg' },
] as const

const statusTabs = [
  { label: '全部状态', value: '' },
  { label: '进行中', value: 'ACTIVE' },
  { label: '未开始', value: 'DRAFT' },
  { label: '已结束', value: 'ENDED' },
] as const

const activeCategory = ref('all')
const activeStatus = ref('')
const keyword = ref('')
const groupBuyList = ref<GroupBuyActivity[]>([])
const bargainList = ref<BargainActivity[]>([])
const seckillList = ref<SeckillActivity[]>([])
const loading = ref(false)

function groupBuyItems(): ActivityItem[] {
  return groupBuyList.value.map(item => ({
    id: item.id,
    type: 'group_buy' as const,
    name: item.name,
    price: item.groupPrice,
    originalPrice: item.originalPrice,
    extraInfo: `${item.minGroupSize}~${item.maxGroupSize} 人成团 · 已售 ${item.soldCount} · 库存 ${item.totalStock}`,
    startTime: item.startTime,
    endTime: item.endTime,
    status: item.status,
  }))
}
function bargainItems(): ActivityItem[] {
  return bargainList.value.map(item => ({
    id: item.id,
    type: 'bargain' as const,
    name: item.activityName,
    price: item.minPrice,
    originalPrice: item.originalPrice,
    extraInfo: `最多 ${item.bargainTimes} 刀 · 已砍 ${item.soldCount} 件 · 库存 ${item.totalStock}`,
    startTime: item.startTime,
    endTime: item.endTime,
    status: item.status,
  }))
}
function seckillItems(): ActivityItem[] {
  return seckillList.value.map(item => ({
    id: item.id,
    type: 'seckill' as const,
    name: item.productName,
    price: item.seckillPrice,
    originalPrice: item.originalPrice,
    extraInfo: `剩余 ${item.availableStock} 件 · 每人限购 ${item.limitPerUser} 件`,
    startTime: item.startTime,
    endTime: item.endTime,
    status: item.status,
  }))
}
const allItems = computed(() => [...groupBuyItems(), ...bargainItems(), ...seckillItems()])
const total = computed(() => allItems.value.length)
const activeCount = computed(() => allItems.value.filter(i => i.status === 'ACTIVE').length)
const endedCount = computed(() => allItems.value.filter(i => i.status === 'ENDED').length)
const filteredList = computed(() => {
  let list = activeCategory.value === 'all' ? allItems.value : allItems.value.filter(i => i.type === activeCategory.value)
  if (activeStatus.value) list = list.filter(i => i.status === activeStatus.value)
  const k = keyword.value.trim().toLowerCase()
  if (k) list = list.filter(i => [i.name, getTypeLabel(i.type), i.extraInfo].some(v => String(v || '').toLowerCase().includes(k)))
  return list
})

function categoryCount(type: string){ return type === 'all' ? total.value : allItems.value.filter(i => i.type === type).length }
function getTypeLabel(type: string){ const map:Record<string,string>={group_buy:'拼团',bargain:'砍价',seckill:'秒杀'}; return map[type]||'活动' }
function getStatusLabel(status: string){ const map:Record<string,string>={DRAFT:'未开始',ACTIVE:'进行中',PAUSED:'已暂停',ENDED:'已结束'}; return map[status]||status }
function formatDate(v:string){ return v ? String(v).replace('T',' ').substring(0,10) : '暂无' }
function money(v:number|string|null|undefined){ return formatMoneyNumber(v, businessSettingsState) }
function goBack(){ const p=getCurrentPages(); p.length>1?uni.navigateBack():uni.reLaunch({url:'/pages/functions/functions'}) }
function onSearch(){}
function clearSearch(){ keyword.value='' }
function switchCategory(v:string){ activeCategory.value=v }
function switchStatus(v:string){ activeStatus.value=v }
function goManage(type:ActivityType){ const map:Record<ActivityType,string>={group_buy:'/pages-sub/marketing/marketing/group-buy-list',bargain:'/pages-sub/marketing/marketing/bargain-list',seckill:'/pages-sub/marketing/marketing/seckill-list'}; uni.navigateTo({url:map[type]}) }
function goDetail(item:ActivityItem){ const map:Record<ActivityType,string>={group_buy:`/pages-sub/marketing/marketing/group-buy-detail?id=${item.id}`,bargain:`/pages-sub/marketing/marketing/bargain-detail?id=${item.id}`,seckill:`/pages-sub/marketing/marketing/seckill-detail?id=${item.id}`}; uni.navigateTo({url:map[item.type]}) }
function goRecords(item:ActivityItem){ uni.navigateTo({url:`/pages-sub/marketing/marketing/participation-records?type=${item.type}&activityId=${item.id}`}) }
function endActivity(item:ActivityItem){
  void (async()=>{
    try{
      if(item.type==='group_buy') await communityMarketingApi.endGroupBuy(item.id)
      else if(item.type==='bargain') await communityMarketingApi.endBargain(item.id)
      else await communityMarketingApi.endSeckill(item.id)
      uni.showToast({title:'活动已结束',icon:'success'})
      await loadAllActivities()
    }catch(e){ uni.showToast({title:'操作失败',icon:'none'}) }
  })()
}

async function loadAllActivities(){
  loading.value = true
  try{
    const [groupRes, bargainRes, seckillRes] = await Promise.all([
      communityMarketingApi.listGroupBuys({page:1,pageSize:100}),
      communityMarketingApi.listBargains({page:1,pageSize:100}),
      communityMarketingApi.listSeckills({page:1,pageSize:100}),
    ])
    groupBuyList.value = groupRes.records || []
    bargainList.value = bargainRes.records || []
    seckillList.value = seckillRes.records || []
  }catch(e){
    groupBuyList.value=[]
    bargainList.value=[]
    seckillList.value=[]
    uni.showToast({title:'加载失败',icon:'none'})
  }
  finally{ loading.value=false }
}
onMounted(loadAllActivities)
</script>

<style lang="scss" scoped>
.cm-page{min-height:100vh;background: transparent;padding-bottom:calc(40rpx + env(safe-area-inset-bottom))}
.cm-summary{margin:$uni-spacing-base;padding:24rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;box-shadow:$uni-shadow-card-sm}
.cm-summary-head{display:flex;align-items:center;justify-content:space-between}.cm-summary-title{display:block;font-size:$zx-font-subtitle;font-weight:700;color:$uni-text-color}.cm-summary-sub{display:block;margin-top:5rpx;font-size:$zx-font-micro;color:$uni-gray-400}
.cm-summary-icon{width:62rpx;height:62rpx;border-radius:50%;background:$uni-color-primary-soft;display:flex;align-items:center;justify-content:center}.cm-summary-icon image{width:36rpx;height:36rpx}
.cm-metrics{display:flex;gap:8rpx;margin-top:18rpx}.cm-metric{flex:1;padding:14rpx 4rpx;border-radius:$uni-border-radius-base;display:flex;flex-direction:column;align-items:center;gap:4rpx}.cm-metric--total{background:$uni-color-primary-soft}.cm-metric--active{background:$uni-color-success-soft}.cm-metric--ended{background:$uni-bg-color-page}
.cm-metric-value{font-size:$zx-font-body;font-weight:800;color:$uni-text-color;font-family:'SF Mono','Fira Code',monospace}.cm-metric-label{font-size:$zx-font-micro;color:$uni-gray-400}
.cm-entry-row{display:flex;gap:10rpx;margin:0 $uni-spacing-base}.cm-entry{flex:1;height:76rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color;border:1rpx solid $zx-black-30;display:flex;align-items:center;justify-content:center;gap:8rpx;font-size:$zx-font-caption;color:$uni-text-color}.cm-entry image{width:30rpx;height:30rpx}
.cm-search{display:flex;align-items:center;gap:10rpx;height:70rpx;margin:18rpx $uni-spacing-base 0;padding:0 20rpx;background:$uni-bg-color;border-radius:35rpx;border:1rpx solid $zx-black-30}.cm-search-icon{width:26rpx;height:26rpx}.cm-search-input{flex:1;min-width:0;font-size:$zx-font-caption;color:$uni-text-color}.cm-placeholder{color:$uni-gray-300}.cm-search-clear{width:24rpx;height:24rpx;opacity:.6}
.cm-category-tabs{white-space:nowrap;padding:16rpx $uni-spacing-base 0}.cm-category-tab{display:inline-flex;align-items:center;gap:6rpx;height:56rpx;padding:0 18rpx;margin-right:10rpx;border-radius:$uni-border-radius-pill;background:$uni-bg-color;border:1rpx solid $zx-black-30;font-size:$zx-font-caption;color:$uni-gray-500}.cm-category-tab--active{background:$uni-text-color;border-color:$uni-text-color;color:$uni-text-color-inverse;font-weight:600}.cm-category-icon{width:26rpx;height:26rpx}.cm-category-count{font-size:$zx-font-micro;opacity:.75}
.cm-status-tabs{white-space:nowrap;padding:12rpx $uni-spacing-base 0}.cm-status-tab{display:inline-flex;align-items:center;height:48rpx;padding:0 18rpx;margin-right:8rpx;border-radius:$uni-border-radius-pill;background:$uni-bg-color-page;border:1rpx solid $uni-gray-100;font-size:$zx-font-micro;color:$uni-gray-500}.cm-status-tab--active{background:$uni-color-primary-soft;border-color:$uni-color-primary;color:$uni-color-primary;font-weight:600}
.cm-list-head{display:flex;justify-content:space-between;margin:18rpx $uni-spacing-base 10rpx}.cm-list-title{font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.cm-list-count{font-size:$zx-font-micro;color:$uni-gray-400}.cm-loading{padding:80rpx 0;text-align:center;font-size:$zx-font-caption;color:$uni-gray-400}
.cm-list{padding:0 $uni-spacing-base}.cm-card{padding:20rpx;margin-bottom:14rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;box-shadow:$uni-shadow-card-sm}
.cm-card-top{display:flex;justify-content:space-between;gap:12rpx}.cm-title-wrap{flex:1;min-width:0}.cm-title-row{display:flex;align-items:center;gap:8rpx;flex-wrap:wrap}.cm-type{padding:3rpx 10rpx;border-radius:$uni-border-radius-pill;font-size:$zx-font-micro;font-weight:600;color:$uni-text-color-inverse}.cm-type--group_buy{background:$uni-color-success}.cm-type--bargain{background:$uni-color-error}.cm-type--seckill{background:$uni-color-warning}.cm-name{font-size:$zx-font-body;font-weight:700;color:$uni-text-color;word-break:break-all}.cm-period{display:block;margin-top:6rpx;font-size:$zx-font-micro;color:$uni-gray-400}
.cm-status{flex-shrink:0;padding:4rpx 10rpx;border-radius:$uni-border-radius-pill;font-size:$zx-font-micro;font-weight:600;height:max-content}.cm-status--draft{background:$uni-color-primary-soft;color:$uni-color-primary}.cm-status--active{background:$uni-color-success-soft;color:$uni-color-success}.cm-status--paused{background:$uni-color-warning-soft;color:$uni-color-warning}.cm-status--ended{background:$uni-bg-color-soft;color:$uni-gray-400}
.cm-price-row{display:flex;align-items:baseline;gap:8rpx;margin-top:14rpx}.cm-price-label{font-size:$zx-font-micro;color:$uni-gray-400}.cm-price{font-size:$zx-font-body;font-weight:800;color:$uni-color-error;font-family:'SF Mono','Fira Code',monospace}.cm-origin{font-size:$zx-font-micro;color:$uni-gray-300;text-decoration:line-through}.cm-extra{display:block;margin-top:8rpx;font-size:$zx-font-micro;color:$uni-gray-500}
.cm-channel-row{display:flex;gap:8rpx;margin-top:12rpx}.cm-channel{flex:1;display:flex;align-items:center;gap:6rpx;padding:10rpx 12rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;font-size:$zx-font-micro;color:$uni-gray-400}.cm-channel--on{background:$uni-color-success-soft;color:$uni-color-success}.cm-channel-dot{width:10rpx;height:10rpx;border-radius:50%;background:currentColor;flex-shrink:0}
.cm-action-row{display:flex;gap:8rpx;margin-top:14rpx;padding-top:12rpx;border-top:1rpx solid $uni-gray-50;justify-content:flex-end}.cm-action{padding:8rpx 16rpx;border-radius:$uni-border-radius-pill;background:$uni-bg-color-page;color:$uni-gray-500;font-size:$zx-font-micro}.cm-action--warn{background:$uni-color-warning-soft;color:$uni-color-warning}
.cm-empty{display:flex;flex-direction:column;align-items:center;margin:$uni-spacing-base;padding:60rpx 30rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;text-align:center}.cm-empty-icon{width:84rpx;height:84rpx;opacity:.55}.cm-empty-title{margin-top:16rpx;font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.cm-empty-sub{margin-top:8rpx;font-size:$zx-font-micro;color:$uni-gray-400}.cm-empty-actions{display:flex;gap:10rpx;margin-top:20rpx}.cm-empty-btn{padding:0 18rpx;height:58rpx;line-height:58rpx;border-radius:29rpx;background:$uni-color-primary-soft;color:$uni-color-primary;font-size:$zx-font-micro}
.cm-bottom-space{height:calc(30rpx + env(safe-area-inset-bottom))}
</style>
