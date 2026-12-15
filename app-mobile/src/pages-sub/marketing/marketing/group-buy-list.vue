<template>
    <view class="gb-page">
        <page-header title="拼团活动" @back="goBack" />

        <view class="gb-summary">
            <view class="gb-summary-head">
                <view><text class="gb-summary-title">拼团概览</text><text class="gb-summary-sub">管理端活动 + 投放状态</text></view>
                <view class="gb-summary-icon"><image src="/static/icons/fn-group-buy.svg" mode="aspectFit" /></view>
            </view>
            <view class="gb-metrics">
                <view class="gb-metric gb-metric--total"><text class="gb-metric-value">{{ total }}</text><text class="gb-metric-label">全部活动</text></view>
                <view class="gb-metric gb-metric--active"><text class="gb-metric-value">{{ activeCount }}</text><text class="gb-metric-label">进行中</text></view>
                <view class="gb-metric gb-metric--channel"><text class="gb-metric-value">{{ miniappCount }}</text><text class="gb-metric-label">已投放商城</text></view>
            </view>
        </view>

        <view class="gb-toolbar">
            <view class="gb-search">
                <image class="gb-search-icon" src="/static/icons/ic/search.svg" mode="aspectFit" />
                <input class="gb-search-input" v-model="keyword" type="text" placeholder="搜索当前列表活动" placeholder-class="gb-placeholder" @confirm="onSearch" />
                <image class="gb-search-clear" v-if="keyword" @tap="clearSearch" src="/static/icons/ic/clear.svg" mode="aspectFit" />
            </view>
            <view class="gb-add" @tap="openCreate"><text class="gb-add-icon">+</text><text>新建活动</text></view>
        </view>

        <scroll-view class="gb-tabs" scroll-x :show-scrollbar="false">
            <view v-for="t in statusTabs" :key="t.value" class="gb-tab" :class="{ 'gb-tab--active': activeStatus === t.value }" @tap="switchStatus(t.value)">{{ t.label }}</view>
        </scroll-view>

        <view class="gb-list-head"><text class="gb-list-title">活动列表</text><text class="gb-list-count">{{ displayList.length }} / {{ total }}</text></view>

        <view class="gb-loading" v-if="loading && list.length === 0">加载中...</view>
        <view class="gb-list" v-else-if="displayList.length > 0">
            <view class="gb-card" v-for="item in displayList" :key="item.id">
                <view class="gb-card-top">
                    <view class="gb-title-wrap">
                        <text class="gb-name">{{ item.name }}</text>
                        <text class="gb-product">{{ productLabel(item) }}</text>
                    </view>
                    <text class="gb-status" :class="'gb-status--' + item.status.toLowerCase()">{{ statusLabel(item.status) }}</text>
                </view>

                <view class="gb-price-row">
                    <view class="gb-price-cell"><text class="gb-price-label">拼团价</text><text class="gb-price">¥{{ money(item.groupPrice) }}</text></view>
                    <view class="gb-price-cell"><text class="gb-price-label">原价</text><text class="gb-origin">¥{{ money(item.originalPrice) }}</text></view>
                    <view class="gb-price-cell"><text class="gb-price-label">折扣</text><text class="gb-discount">{{ discount(item) }}</text></view>
                </view>

                <view class="gb-stock">
                    <view class="gb-stock-head"><text>已售 {{ fmtQty(item.soldCount) }} / {{ fmtQty(item.totalStock) }}</text><text>{{ item.minGroupSize }}~{{ item.maxGroupSize }} 人成团 · {{ item.timeLimitHours }}h</text></view>
                    <view class="gb-stock-track"><view class="gb-stock-fill" :style="{ width: soldPercent(item) + '%' }"></view></view>
                </view>

                <view class="gb-channel-row">
                    <view class="gb-channel" :class="{ 'gb-channel--on': item.status === 'ACTIVE' }"><text class="gb-channel-dot"></text><text>活动状态：{{ statusLabel(item.status) }}</text></view>
                    <view class="gb-channel" :class="{ 'gb-channel--on': miniappIds.has(item.id) }"><text class="gb-channel-dot"></text><text>小程序商城：{{ miniappIds.has(item.id) ? '已投放' : '未投放' }}</text></view>
                </view>

                <view class="gb-card-foot"><text class="gb-time">{{ formatTime(item.startTime) }} ~ {{ formatTime(item.endTime) }}</text></view>
                <view class="gb-action-row" @tap.stop>
                    <text class="gb-action gb-action--preview" @tap.stop="openPreview(item)">投放预览</text>
                    <text class="gb-action gb-action--verify" @tap.stop="openVerify(item)">效果验收</text>
                    <text class="gb-action" v-if="item.status === 'DRAFT' || item.status === 'PAUSED'" @tap.stop="editItem(item)">编辑</text>
                    <text class="gb-action gb-action--primary" v-if="item.status === 'DRAFT' || item.status === 'PAUSED'" @tap.stop="activateItem(item)">启用</text>
                    <text class="gb-action gb-action--warn" v-if="item.status === 'ACTIVE'" @tap.stop="endItem(item)">结束</text>
                    <text class="gb-action gb-action--danger" v-if="item.status === 'DRAFT'" @tap.stop="removeItem(item)">删除</text>
                </view>
            </view>

            <view class="gb-load-more" v-if="list.length < total"><text v-if="loading">加载中...</text><text v-else @tap="loadMore">点击加载更多</text></view>
        </view>

        <view class="gb-empty" v-else-if="!loading">
            <image class="gb-empty-icon" src="/static/icons/ic/users.svg" mode="aspectFit" />
            <text class="gb-empty-title">{{ keyword || activeStatus ? '没有匹配的活动' : '暂无拼团活动' }}</text>
            <text class="gb-empty-sub">点击“新建活动”开始配置</text>
            <view class="gb-empty-btn" @tap="openCreate">+ 新建拼团活动</view>
        </view>

        <!-- 新建/编辑弹层 -->
        <view class="gb-modal-mask" v-if="formVisible" @tap="formVisible = false">
            <view class="gb-modal" data-sheet-drag @tap.stop>
                <view class="gb-modal-head">
                    <text class="gb-modal-title">{{ editingId ? '编辑拼团活动' : '新建拼团活动' }}</text>
                    <text class="gb-modal-close" @tap="formVisible = false">×</text>
                </view>

                <scroll-view class="gb-form" scroll-y>
                    <view class="gb-field">
                        <text class="gb-label">活动名称</text>
                        <input class="gb-input" v-model="form.name" placeholder="请输入活动名称" placeholder-class="gb-placeholder" />
                    </view>

                    <view class="gb-field">
                        <text class="gb-label">拼团商品</text>
                        <view class="gb-picker" @tap="openProductPicker">
                            <text class="gb-picker-value">{{ form.productName || '选择商品' }}</text>
                            <text class="gb-picker-arrow">›</text>
                        </view>
                    </view>

                    <view class="gb-field-row">
                        <view class="gb-field">
                            <text class="gb-label">拼团价</text>
                            <input class="gb-input" v-model="form.groupPrice" type="digit" placeholder="0.00" />
                        </view>
                        <view class="gb-field">
                            <text class="gb-label">原价</text>
                            <input class="gb-input" v-model="form.originalPrice" type="digit" placeholder="0.00" />
                        </view>
                    </view>

                    <view class="gb-field-row">
                        <view class="gb-field">
                            <text class="gb-label">最少成团人数</text>
                            <input class="gb-input" v-model="form.minGroupSize" type="number" placeholder="2" />
                        </view>
                        <view class="gb-field">
                            <text class="gb-label">最多成团人数</text>
                            <input class="gb-input" v-model="form.maxGroupSize" type="number" placeholder="2" />
                        </view>
                    </view>

                    <view class="gb-field-row">
                        <view class="gb-field">
                            <text class="gb-label">成团时限（小时）</text>
                            <input class="gb-input" v-model="form.timeLimitHours" type="number" placeholder="24" />
                        </view>
                        <view class="gb-field">
                            <text class="gb-label">拼团库存</text>
                            <input class="gb-input" v-model="form.totalStock" type="number" placeholder="库存" />
                        </view>
                    </view>

                    <view class="gb-field">
                        <text class="gb-label">开始日期</text>
                        <picker mode="date" :value="form.startDate" @change="onStartDate"><view class="gb-picker"><text class="gb-picker-value">{{ form.startDate || '选择开始日期' }}</text><text class="gb-picker-arrow">›</text></view></picker>
                    </view>
                    <view class="gb-field">
                        <text class="gb-label">结束日期</text>
                        <picker mode="date" :value="form.endDate" @change="onEndDate"><view class="gb-picker"><text class="gb-picker-value">{{ form.endDate || '选择结束日期' }}</text><text class="gb-picker-arrow">›</text></view></picker>
                    </view>

                    <view class="gb-channel-box">
                        <text class="gb-channel-title">投放途径</text>
                        <view class="gb-channel-options">
                            <view class="gb-channel-option gb-channel-option--active"><check-icon class="gb-check" /><view><text class="gb-channel-name">小程序商城</text><text class="gb-channel-desc">启用且在活动时间内 C 端可见；通过 /miniapp/marketing/group-buys/active 校验</text></view></view>
                            <view class="gb-channel-option gb-channel-option--disabled"><text class="gb-check">—</text><view><text class="gb-channel-name">门店收银</text><text class="gb-channel-desc">拼团通过小程序商城参与，门店收银暂不支持单独投放</text></view></view>
                        </view>
                    </view>
                </scroll-view>

                <view class="gb-modal-actions">
                    <view class="gb-modal-btn" @tap="formVisible = false">取消</view>
                    <view class="gb-modal-btn gb-modal-btn--primary" @tap="submitForm">{{ saving ? '保存中...' : (editingId ? '保存修改' : '创建活动') }}</view>
                </view>
            </view>
        </view>

        <!-- 投放预览 -->
        <view class="gb-modal-mask" v-if="previewVisible" @tap="previewVisible = false">
            <view class="gb-modal gb-preview-modal" data-sheet-drag @tap.stop>
                <view class="gb-modal-head">
                    <text class="gb-modal-title">投放预览 · 小程序商城</text>
                    <text class="gb-modal-close" @tap="previewVisible = false">×</text>
                </view>
                <scroll-view class="gb-preview-body" scroll-y v-if="previewItem">
                    <view class="gb-preview-phone">
                        <view class="gb-preview-top">智享商城 · 拼团优惠</view>
                        <view class="gb-preview-hero">
                            <text class="gb-preview-tag">GROUP BUY</text>
                            <text class="gb-preview-hero-title">{{ previewItem.name }}</text>
                            <text class="gb-preview-hero-sub">{{ productLabel(previewItem) }}</text>
                        </view>
                        <view class="gb-preview-card">
                            <view class="gb-preview-thumb"><image src="/static/icons/ic/wine.svg" mode="aspectFit" /></view>
                            <view class="gb-preview-info">
                                <text class="gb-preview-name">{{ productLabel(previewItem) }}</text>
                                <view class="gb-preview-price-row">
                                    <text class="gb-preview-price">¥{{ money(previewItem.groupPrice) }}</text>
                                    <text class="gb-preview-origin">¥{{ money(previewItem.originalPrice) }}</text>
                                </view>
                                <text class="gb-preview-meta">{{ previewItem.minGroupSize }}~{{ previewItem.maxGroupSize }} 人成团 · {{ previewItem.timeLimitHours }}h 内成团</text>
                            </view>
                        </view>
                        <view class="gb-preview-stock">库存 {{ fmtQty(previewItem.totalStock) }} · 已售 {{ fmtQty(previewItem.soldCount) }}</view>
                        <view class="gb-preview-time">投放时间：{{ formatTime(previewItem.startTime) }} ~ {{ formatTime(previewItem.endTime) }}</view>
                        <view class="gb-preview-status" :class="{ 'gb-preview-status--on': miniappIds.has(previewItem.id) }">
                            {{ miniappIds.has(previewItem.id) ? 'C 端已可见' : '当前未投放，启用且在活动时间内可见' }}
                        </view>
                    </view>
                    <view class="gb-preview-note">预览数据来自真实活动配置；C 端可见性按 /miniapp/marketing/group-buys/active 校验。</view>
                </scroll-view>
            </view>
        </view>

        <!-- 投放效果验收 -->
        <view class="gb-modal-mask" v-if="verifyVisible" @tap="verifyVisible = false">
            <view class="gb-modal gb-verify-modal" data-sheet-drag @tap.stop>
                <view class="gb-modal-head">
                    <text class="gb-modal-title">投放效果验收</text>
                    <text class="gb-modal-close" @tap="verifyVisible = false">×</text>
                </view>
                <scroll-view class="gb-verify-body" scroll-y>
                    <view class="gb-verify-item" v-for="row in verificationRows" :key="row.key">
                        <view class="gb-verify-head"><text class="gb-verify-title">{{ row.title }}</text><text class="gb-verify-status" :class="'gb-verify-status--' + row.tone">{{ row.status }}</text></view>
                        <text class="gb-verify-desc">{{ row.desc }}</text>
                        <view class="gb-verify-metrics" v-if="row.metrics">
                            <view class="gb-verify-metric" v-for="m in row.metrics" :key="m.label"><text class="gb-verify-metric-value">{{ m.value }}</text><text class="gb-verify-metric-label">{{ m.label }}</text></view>
                        </view>
                    </view>
                </scroll-view>
            </view>
        </view>

        <!-- 商品选择弹层 -->
        <view class="gb-modal-mask" v-if="productVisible" @tap="productVisible = false">
            <view class="gb-modal gb-product-modal" data-sheet-drag @tap.stop>
                <view class="gb-modal-head">
                    <text class="gb-modal-title">选择拼团商品</text>
                    <text class="gb-modal-close" @tap="productVisible = false">×</text>
                </view>
                <view class="gb-product-search">
                    <input class="gb-input" v-model="productKeyword" placeholder="搜索商品名称" placeholder-class="gb-placeholder" @confirm="loadProducts" />
                    <view class="gb-product-search-btn" @tap="loadProducts">搜索</view>
                </view>
                <scroll-view class="gb-product-list" scroll-y>
                    <view class="gb-product-item" v-for="p in products" :key="p.skuId" @tap="chooseProduct(p)">
                        <view class="gb-product-info"><text class="gb-product-name">{{ p.name }}</text><text class="gb-product-meta">库存 {{ fmtQty(p.stock) }} 件</text></view>
                        <text class="gb-product-price">¥{{ money(p.retailPrice || p.price) }}</text>
                    </view>
                    <view class="gb-product-empty" v-if="products.length === 0">未找到商品</view>
                </scroll-view>
            </view>
        </view>

        <view class="gb-bottom-space"></view>
    </view>
</template>

<script setup lang="ts">
import { businessSettingsState, formatMoneyNumber, formatQuantityNumber } from '@/utils/business-settings'
import { computed, onMounted, reactive, ref } from 'vue'
import { communityMarketingApi, type GroupBuyActivity, type GroupBuyPayload } from '@/api/modules/community-marketing'
import { productsApi, type ProductInfo } from '@/api/modules/products'
import { usePermissionGate } from '@/composables/usePermissionGate'

const { buttonGate } = usePermissionGate()
const gateWrite = buttonGate(['marketing:create'])

const statusTabs = [
  { label: '全部', value: '' },
  { label: '草稿', value: 'DRAFT' },
  { label: '进行中', value: 'ACTIVE' },
  { label: '已暂停', value: 'PAUSED' },
  { label: '已结束', value: 'ENDED' },
] as const

const keyword = ref('')
const activeStatus = ref('')
const list = ref<GroupBuyActivity[]>([])
const total = ref(0)
const page = ref(1)
const pageSize = 20
const loading = ref(false)
const saving = ref(false)
const miniappIds = ref<Set<number>>(new Set())
const productNames = ref<Map<number, string>>(new Map())

const formVisible = ref(false)
const editingId = ref<number | null>(null)
const form = reactive({
  name: '', productId: 0, skuId: 0, productName: '',
  groupPrice: '', originalPrice: '', minGroupSize: '2', maxGroupSize: '2',
  timeLimitHours: '24', totalStock: '', startDate: '', endDate: '',
})

const productVisible = ref(false)
const productKeyword = ref('')
const products = ref<ProductInfo[]>([])

const previewVisible = ref(false)
const previewItem = ref<GroupBuyActivity | null>(null)
const verifyVisible = ref(false)
const verifyItem = ref<GroupBuyActivity | null>(null)

const displayList = computed(() => {
  const k = keyword.value.trim().toLowerCase()
  if (!k) return list.value
  return list.value.filter(item => [item.name, productLabel(item), String(item.skuId)].some(v => String(v || '').toLowerCase().includes(k)))
})
const activeCount = computed(() => list.value.filter(i => i.status === 'ACTIVE').length)
const miniappCount = computed(() => list.value.filter(i => miniappIds.value.has(i.id)).length)

interface VerificationRow { key: string; title: string; status: string; tone: string; desc: string; metrics?: Array<{ label: string; value: string }> }
const verificationRows = computed<VerificationRow[]>(() => {
  const item = verifyItem.value
  if (!item) return []
  const inMiniapp = miniappIds.value.has(item.id)
  const sold = Number(item.soldCount || 0)
  const stock = Number(item.totalStock || 0)
  const rate = stock > 0 ? `${Math.round((sold / stock) * 100)}%` : '0%'
  return [
    { key: 'channel', title: '投放渠道', status: inMiniapp ? '已投放' : '未投放', tone: inMiniapp ? 'success' : 'warn', desc: inMiniapp ? '活动已进入小程序商城 C 端拼团列表。' : '活动尚未进入 C 端列表，请启用并检查活动时间。' },
    { key: 'config', title: '活动配置', status: '通过', tone: 'success', desc: '拼团价、原价、成团人数与成团时限均来自真实活动配置。', metrics: [{ label: '拼团价', value: `¥${money(item.groupPrice)}` }, { label: '原价', value: `¥${money(item.originalPrice)}` }, { label: '成团', value: `${item.minGroupSize}~${item.maxGroupSize}人` }] },
    { key: 'effect', title: '成团与库存', status: sold > 0 ? '有成交' : '待观察', tone: sold > 0 ? 'success' : 'warn', desc: sold > 0 ? '活动已有真实参与记录，可继续观察成团率。' : '当前暂无参与记录，建议检查投放位置与拼团价吸引力。', metrics: [{ label: '已售', value: `${fmtQty(sold)}` }, { label: '库存', value: `${fmtQty(stock)}` }, { label: '售罄率', value: rate }] },
    { key: 'time', title: '投放时效', status: item.status === 'ACTIVE' ? '进行中' : statusLabel(item.status), tone: item.status === 'ACTIVE' ? 'success' : 'muted', desc: `投放时间：${formatTime(item.startTime)} ~ ${formatTime(item.endTime)}；成团时限 ${item.timeLimitHours} 小时。` },
  ]
})

function goBack(){ const p=getCurrentPages(); p.length>1?uni.navigateBack():uni.reLaunch({url:'/pages/functions/functions'}) }
function money(v:number|string|null|undefined){ return formatMoneyNumber(v, businessSettingsState) }
function fmtQty(v:any){ return formatQuantityNumber(v, businessSettingsState) }
function statusLabel(s:string){ const map:Record<string,string>={DRAFT:'草稿',ACTIVE:'进行中',PAUSED:'已暂停',ENDED:'已结束'}; return map[s]||s||'未知' }
function productLabel(item:GroupBuyActivity){ return item.productName || productNames.value.get(item.skuId) || '未命名商品' }
function formatTime(v?:string){ return v ? String(v).replace('T',' ').slice(0,16) : '暂无' }
function discount(item:GroupBuyActivity){ const p=Number(item.groupPrice||0), o=Number(item.originalPrice||0); if(!p||!o||o<=p)return '—'; return `${Math.round(p/o*100)/10} 折` }
function soldPercent(item:GroupBuyActivity){ const t=Number(item.totalStock||0); return t>0?Math.max(0,Math.min(100,Math.round((Number(item.soldCount||0)/t)*100))):0 }
function ensureWrite(){ if (gateWrite.value.enabled) return true; uni.showToast({ title: gateWrite.value.hint || '无操作权限', icon: 'none' }); return false }

async function loadList(reset=false){
  if(loading.value)return
  if(reset){page.value=1;list.value=[]}
  loading.value=true
  try{
    const res=await communityMarketingApi.adminListGroupBuys({page:page.value,pageSize,status:activeStatus.value||undefined})
    list.value=reset?res.records:[...list.value,...res.records]
    total.value=res.total
  }catch(e){
    if(reset){list.value=[];total.value=0}
    uni.showToast({title:'加载失败',icon:'none'})
  }
  finally{loading.value=false}
}
async function loadMiniappIds(){ try{ miniappIds.value=await communityMarketingApi.miniappActiveGroupBuyIds() }catch(e){ miniappIds.value=new Set() } }
async function loadProducts(){
  try{
    const res=await productsApi.list({keyword:productKeyword.value||undefined,page:1,pageSize:100})
    products.value=res.list
    const map=new Map(productNames.value)
    res.list.forEach(p=>{ if(p.skuId) map.set(Number(p.skuId), p.name) })
    productNames.value=map
  }catch(e){ products.value=[] }
}
function loadMore(){ if(loading.value||list.value.length>=total.value)return; page.value++; loadList(false) }
function onSearch(){}
function clearSearch(){keyword.value=''}
function switchStatus(v:string){ if(activeStatus.value===v)return; activeStatus.value=v; loadList(true) }
function openPreview(item:GroupBuyActivity){ previewItem.value=item; previewVisible.value=true }
function openVerify(item:GroupBuyActivity){ verifyItem.value=item; verifyVisible.value=true }

function resetForm(){ editingId.value=null; Object.assign(form,{name:'',productId:0,skuId:0,productName:'',groupPrice:'',originalPrice:'',minGroupSize:'2',maxGroupSize:'2',timeLimitHours:'24',totalStock:'',startDate:'',endDate:''}) }
function openCreate(){ if(!ensureWrite())return; resetForm(); formVisible.value=true }
function editItem(item:GroupBuyActivity){
  if(!ensureWrite())return
  editingId.value=item.id
  Object.assign(form,{
    name:item.name, productId:item.productId, skuId:item.skuId,
    productName:productLabel(item), groupPrice:String(item.groupPrice||''),
    originalPrice:String(item.originalPrice||''), minGroupSize:String(item.minGroupSize||2),
    maxGroupSize:String(item.maxGroupSize||2), timeLimitHours:String(item.timeLimitHours||24),
    totalStock:String(item.totalStock||''), startDate:String(item.startTime||'').slice(0,10),
    endDate:String(item.endTime||'').slice(0,10),
  })
  formVisible.value=true
}
function openProductPicker(){ productVisible.value=true; loadProducts() }
function chooseProduct(p:ProductInfo){ form.productId=Number(p.spuId||p.id); form.skuId=Number(p.skuId||p.id); form.productName=p.name; form.originalPrice=String(p.retailPrice||p.price||''); productVisible.value=false }
function onStartDate(e:any){ form.startDate=e.detail.value }
function onEndDate(e:any){ form.endDate=e.detail.value }

function buildPayload():GroupBuyPayload|null{
  if(!form.name.trim()){uni.showToast({title:'请输入活动名称',icon:'none'});return null}
  if(!form.skuId){uni.showToast({title:'请选择拼团商品',icon:'none'});return null}
  const minGroupSize=Number(form.minGroupSize||0), maxGroupSize=Number(form.maxGroupSize||0)
  if(minGroupSize<2||maxGroupSize<2){uni.showToast({title:'成团人数至少为 2 人',icon:'none'});return null}
  if(maxGroupSize<minGroupSize){uni.showToast({title:'最多成团人数不能小于最少成团人数',icon:'none'});return null}
  if(!form.startDate||!form.endDate){uni.showToast({title:'请选择开始和结束日期',icon:'none'});return null}
  return {
    name:form.name.trim(), productId:Number(form.productId), skuId:Number(form.skuId),
    groupPrice:Number(form.groupPrice||0), originalPrice:Number(form.originalPrice||0),
    minGroupSize, maxGroupSize, timeLimitHours:Math.max(1,Number(form.timeLimitHours||24)),
    totalStock:Math.max(0,Number(form.totalStock||0)),
    startTime:`${form.startDate} 00:00:00`, endTime:`${form.endDate} 23:59:59`,
  }
}
async function submitForm(){
  if(saving.value || !ensureWrite())return
  const payload=buildPayload(); if(!payload)return
  saving.value=true
  try{
    if(editingId.value){ await communityMarketingApi.updateGroupBuyActivity(editingId.value,payload); uni.showToast({title:'保存成功',icon:'success'}) }
    else { await communityMarketingApi.createGroupBuyActivity(payload); uni.showToast({title:'创建成功',icon:'success'}) }
    formVisible.value=false
    await Promise.all([loadList(true),loadMiniappIds()])
  }catch(e){ uni.showToast({title:'保存失败',icon:'none'}) }
  finally{ saving.value=false }
}
function action(title:string,content:string,fn:()=>Promise<void>){
  void title
  void content
  if(!ensureWrite())return
  void (async()=>{ try{ await fn(); uni.showToast({title:'操作成功',icon:'success'}); await Promise.all([loadList(true),loadMiniappIds()]) }catch(e){ uni.showToast({title:'操作失败',icon:'none'}) } })()
}
function activateItem(item:GroupBuyActivity){ action('启用活动',`启用「${item.name}」后将按活动时间投放小程序商城，确认？`,()=>communityMarketingApi.activateGroupBuyActivity(item.id)) }
function endItem(item:GroupBuyActivity){ action('结束活动',`确认结束「${item.name}」？结束后 C 端不再展示。`,async()=>{ await communityMarketingApi.endGroupBuy(item.id) }) }
function removeItem(item:GroupBuyActivity){ action('删除活动',`确认删除「${item.name}」？仅草稿状态可删除，此操作不可恢复。`,()=>communityMarketingApi.deleteGroupBuyActivity(item.id)) }
onMounted(()=>{ loadList(true); loadMiniappIds(); loadProducts() })
</script>

<style lang="scss" scoped>
.gb-page{min-height:100vh;background: transparent;padding-bottom:calc(40rpx + env(safe-area-inset-bottom))}
.gb-summary{margin:$uni-spacing-base;padding:24rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;box-shadow:$uni-shadow-card-sm}
.gb-summary-head{display:flex;align-items:center;justify-content:space-between}.gb-summary-title{display:block;font-size:$zx-font-subtitle;font-weight:700;color:$uni-text-color}.gb-summary-sub{display:block;margin-top:5rpx;font-size:$zx-font-micro;color:$uni-gray-400}
.gb-summary-icon{width:62rpx;height:62rpx;border-radius:50%;background:$uni-color-success-soft;display:flex;align-items:center;justify-content:center}.gb-summary-icon image{width:36rpx;height:36rpx}
.gb-metrics{display:flex;gap:8rpx;margin-top:18rpx}.gb-metric{flex:1;padding:14rpx 4rpx;border-radius:$uni-border-radius-base;display:flex;flex-direction:column;align-items:center;gap:4rpx}.gb-metric--total{background:$uni-color-success-soft}.gb-metric--active{background:$uni-color-primary-soft}.gb-metric--channel{background:$uni-color-warning-soft}
.gb-metric-value{font-size:$zx-font-body;font-weight:800;color:$uni-text-color;font-family:'SF Mono','Fira Code',monospace}.gb-metric-label{font-size:$zx-font-micro;color:$uni-gray-400}
.gb-toolbar{display:flex;gap:12rpx;margin:18rpx $uni-spacing-base 0}.gb-search{flex:1;min-width:0;height:72rpx;display:flex;align-items:center;gap:10rpx;padding:0 20rpx;background:$uni-bg-color;border-radius:36rpx;border:1rpx solid $zx-black-30}.gb-search-icon{width:26rpx;height:26rpx;flex-shrink:0}.gb-search-input{flex:1;min-width:0;font-size:$zx-font-caption;color:$uni-text-color}.gb-placeholder{color:$uni-gray-300}.gb-search-clear{width:24rpx;height:24rpx;opacity:.6}
.gb-add{height:72rpx;padding:0 20rpx;border-radius:36rpx;background:$uni-color-primary;color:$uni-text-color-inverse;display:flex;align-items:center;gap:6rpx;font-size:$zx-font-caption;font-weight:600;flex-shrink:0}.gb-add-icon{font-size:$zx-font-title;line-height:1;margin-top:-4rpx}
.gb-tabs{white-space:nowrap;padding:16rpx $uni-spacing-base 0}.gb-tab{display:inline-flex;align-items:center;height:52rpx;padding:0 20rpx;margin-right:10rpx;border-radius:$uni-border-radius-pill;background:$uni-bg-color;border:1rpx solid $zx-black-30;font-size:$zx-font-caption;color:$uni-gray-500}.gb-tab--active{background:$uni-text-color;border-color:$uni-text-color;color:$uni-text-color-inverse;font-weight:600}
.gb-list-head{display:flex;justify-content:space-between;margin:18rpx $uni-spacing-base 10rpx}.gb-list-title{font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.gb-list-count{font-size:$zx-font-micro;color:$uni-gray-400}.gb-loading{padding:80rpx 0;text-align:center;font-size:$zx-font-caption;color:$uni-gray-400}
.gb-list{padding:0 $uni-spacing-base}.gb-card{margin-bottom:14rpx;padding:20rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;box-shadow:$uni-shadow-card-sm}
.gb-card-top{display:flex;justify-content:space-between;gap:12rpx}.gb-title-wrap{flex:1;min-width:0}.gb-name{font-size:$zx-font-body;font-weight:700;color:$uni-text-color;word-break:break-all}.gb-product{display:block;font-size:$zx-font-micro;color:$uni-gray-400;margin-top:5rpx;word-break:break-all}
.gb-status{flex-shrink:0;padding:4rpx 12rpx;border-radius:$uni-border-radius-pill;font-size:$zx-font-micro;font-weight:600;height:max-content}.gb-status--draft{background:$uni-color-primary-soft;color:$uni-color-primary}.gb-status--active{background:$uni-color-success-soft;color:$uni-color-success}.gb-status--paused{background:$uni-color-warning-soft;color:$uni-color-warning}.gb-status--ended{background:$uni-bg-color-soft;color:$uni-gray-400}
.gb-price-row{display:flex;gap:8rpx;margin-top:16rpx}.gb-price-cell{flex:1;padding:12rpx 6rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;display:flex;flex-direction:column;align-items:center;gap:4rpx}.gb-price-label{font-size:$zx-font-micro;color:$uni-gray-400}.gb-price{font-size:$zx-font-body;font-weight:800;color:$uni-color-success;font-family:'SF Mono','Fira Code',monospace}.gb-origin{font-size:$zx-font-caption;color:$uni-gray-300;text-decoration:line-through}.gb-discount{font-size:$zx-font-caption;font-weight:700;color:$uni-color-warning}
.gb-stock{margin-top:14rpx}.gb-stock-head{display:flex;justify-content:space-between;font-size:$zx-font-micro;color:$uni-gray-400}.gb-stock-track{height:8rpx;margin-top:8rpx;border-radius:4rpx;background:$uni-gray-100;overflow:hidden}.gb-stock-fill{height:100%;border-radius:4rpx;background:$uni-color-success}
.gb-channel-row{display:flex;gap:8rpx;margin-top:14rpx}.gb-channel{flex:1;display:flex;align-items:center;gap:6rpx;padding:10rpx 12rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;font-size:$zx-font-micro;color:$uni-gray-400}.gb-channel--on{background:$uni-color-success-soft;color:$uni-color-success}.gb-channel-dot{width:10rpx;height:10rpx;border-radius:50%;background:currentColor;flex-shrink:0}
.gb-card-foot{margin-top:12rpx}.gb-time{font-size:$zx-font-micro;color:$uni-gray-400}
.gb-action-row{display:flex;flex-wrap:wrap;gap:6rpx;margin-top:14rpx;padding-top:12rpx;border-top:1rpx solid $uni-gray-50;justify-content:flex-end}
.gb-action{padding:7rpx 12rpx;border-radius:$uni-border-radius-pill;background:$uni-bg-color-page;color:$uni-gray-500;font-size:$zx-font-micro}
.gb-action--preview{background:$uni-color-primary-soft;color:$uni-color-primary}.gb-action--verify{background:$uni-color-success-soft;color:$uni-color-success}.gb-action--primary{background:$uni-color-primary;color:$uni-text-color-inverse}.gb-action--warn{background:$uni-color-warning-soft;color:$uni-color-warning}.gb-action--danger{background:$uni-color-error-soft;color:$uni-color-error}.gb-load-more{padding:18rpx 0;text-align:center;font-size:$zx-font-caption;color:$uni-gray-400}
.gb-empty{display:flex;flex-direction:column;align-items:center;margin:$uni-spacing-base;padding:60rpx 30rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;text-align:center}.gb-empty-icon{width:84rpx;height:84rpx;opacity:.55}.gb-empty-title{margin-top:16rpx;font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.gb-empty-sub{margin-top:8rpx;font-size:$zx-font-micro;color:$uni-gray-400}.gb-empty-btn{margin-top:20rpx;padding:0 24rpx;height:60rpx;border-radius:30rpx;background:$uni-color-primary;color:$uni-text-color-inverse;font-size:$zx-font-caption;line-height:60rpx}
.gb-modal-mask{position:fixed;inset:0;z-index:100;background:$zx-black-500;display:flex;align-items:flex-end}.gb-modal{width:100%;max-height:92vh;background:$uni-bg-color;border-radius:$uni-border-radius-lg $uni-border-radius-lg 0 0;display:flex;flex-direction:column}.gb-product-modal{height:82vh}
.gb-modal-head{height:88rpx;padding:0 28rpx;display:flex;align-items:center;justify-content:space-between;border-bottom:1rpx solid $uni-gray-50}.gb-modal-title{font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.gb-modal-close{font-size:$zx-font-headline;color:$uni-gray-400;line-height:1}
.gb-form{padding:20rpx 28rpx;flex:1}.gb-field{margin-bottom:18rpx;min-width:0}.gb-field-row{display:flex;gap:12rpx}.gb-field-row .gb-field{flex:1;min-width:0}.gb-label{display:block;margin-bottom:8rpx;font-size:$zx-font-caption;font-weight:600;color:$uni-text-color}.gb-input{width:100%;height:78rpx;padding:0 18rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;border:1rpx solid $zx-black-30;font-size:$zx-font-caption;color:$uni-text-color;box-sizing:border-box}
.gb-picker{height:78rpx;padding:0 18rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;border:1rpx solid $zx-black-30;display:flex;align-items:center;justify-content:space-between}.gb-picker-value{font-size:$zx-font-caption;color:$uni-text-color}.gb-picker-arrow{font-size:$zx-font-subtitle;color:$uni-gray-300}
.gb-channel-box{padding:18rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;margin-top:6rpx}.gb-channel-title{display:block;font-size:$zx-font-caption;font-weight:700;color:$uni-text-color;margin-bottom:12rpx}.gb-channel-options{display:flex;flex-direction:column;gap:10rpx}.gb-channel-option{display:flex;align-items:flex-start;gap:10rpx;padding:14rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color;border:1rpx solid $zx-black-30}.gb-channel-option--active{border-color:$uni-color-success}.gb-channel-option--disabled{opacity:.55}.gb-check{width:32rpx;height:32rpx;border-radius:50%;display:flex;align-items:center;justify-content:center;background:$uni-color-success;color:$uni-text-color-inverse;font-size:$zx-font-micro;flex-shrink:0}.gb-channel-name{display:block;font-size:$zx-font-caption;font-weight:600;color:$uni-text-color}.gb-channel-desc{display:block;margin-top:4rpx;font-size:$zx-font-micro;line-height:1.4;color:$uni-gray-400}
.gb-modal-actions{display:flex;gap:12rpx;padding:18rpx 28rpx calc(18rpx + env(safe-area-inset-bottom));border-top:1rpx solid $uni-gray-50}.gb-modal-btn{flex:1;height:82rpx;border-radius:$uni-border-radius-pill;background:$uni-bg-color-page;display:flex;align-items:center;justify-content:center;font-size:$zx-font-body;color:$uni-gray-500}.gb-modal-btn--primary{background:$uni-color-primary;color:$uni-text-color-inverse;font-weight:600}
.gb-product-search{display:flex;gap:10rpx;padding:18rpx 28rpx}.gb-product-search-btn{padding:0 22rpx;border-radius:$uni-border-radius-pill;background:$uni-color-primary;color:$uni-text-color-inverse;display:flex;align-items:center;font-size:$zx-font-caption}.gb-product-list{flex:1;padding:0 28rpx}.gb-product-item{display:flex;align-items:center;justify-content:space-between;gap:12rpx;padding:18rpx 0;border-bottom:1rpx solid $uni-gray-50}.gb-product-name{font-size:$zx-info-name-font;font-weight:$zx-info-weight;color:$uni-text-color}.gb-product-meta{display:block;margin-top:5rpx;font-size:$zx-info-label-font;font-weight:$zx-info-weight;color:$uni-gray-400}.gb-product-price{font-size:$zx-info-name-font;font-weight:$zx-info-weight;color:$uni-color-error}.gb-product-empty{padding:50rpx 0;text-align:center;font-size:$zx-font-caption;color:$uni-gray-400}
.gb-bottom-space{height:calc(30rpx + env(safe-area-inset-bottom))}
.gb-preview-modal{height:80vh}.gb-preview-body{padding:24rpx 28rpx;flex:1}.gb-preview-phone{background:#fff;border:1rpx solid $zx-black-30;border-radius:32rpx;padding:20rpx}.gb-preview-top{text-align:center;font-size:$zx-font-caption;font-weight:700;color:$uni-text-color;padding-bottom:18rpx;border-bottom:1rpx solid $uni-gray-50}.gb-preview-hero{margin-top:18rpx;padding:24rpx;border-radius:20rpx;background:linear-gradient(135deg,$uni-color-success,$uni-color-primary);color:$uni-text-color-inverse;display:flex;flex-direction:column;gap:8rpx}.gb-preview-tag{font-size:$zx-font-micro;letter-spacing:2rpx;opacity:.82}.gb-preview-hero-title{font-size:$zx-font-title;font-weight:800}.gb-preview-hero-sub{font-size:$zx-font-caption;opacity:.9}.gb-preview-card{display:flex;gap:16rpx;align-items:center;margin-top:18rpx;padding:16rpx;border-radius:18rpx;background:$uni-bg-color-page}.gb-preview-thumb{width:96rpx;height:96rpx;border-radius:16rpx;background:$uni-color-success-soft;display:flex;align-items:center;justify-content:center}.gb-preview-thumb image{width:52rpx;height:52rpx}.gb-preview-info{flex:1;min-width:0}.gb-preview-name{font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.gb-preview-price-row{display:flex;align-items:baseline;gap:10rpx;margin-top:6rpx}.gb-preview-price{font-size:$zx-font-subtitle;font-weight:800;color:$uni-color-success}.gb-preview-origin{font-size:$zx-font-micro;color:$uni-gray-300;text-decoration:line-through}.gb-preview-meta{display:block;margin-top:5rpx;font-size:$zx-font-micro;color:$uni-gray-400}.gb-preview-stock{margin-top:16rpx;font-size:$zx-font-micro;color:$uni-gray-500}.gb-preview-time{margin-top:8rpx;font-size:$zx-font-micro;color:$uni-gray-400}.gb-preview-status{margin-top:12rpx;padding:12rpx 16rpx;border-radius:14rpx;background:$uni-bg-color-page;color:$uni-gray-500;font-size:$zx-font-micro;text-align:center}.gb-preview-status--on{background:$uni-color-success-soft;color:$uni-color-success}.gb-preview-note{margin-top:18rpx;font-size:$zx-font-micro;line-height:1.5;color:$uni-gray-400}
.gb-verify-modal{height:82vh}.gb-verify-body{padding:20rpx 28rpx;flex:1}.gb-verify-item{padding:18rpx;margin-bottom:14rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;border:1rpx solid $zx-black-30}.gb-verify-head{display:flex;align-items:center;justify-content:space-between;gap:12rpx}.gb-verify-title{font-size:$zx-font-caption;font-weight:700;color:$uni-text-color}.gb-verify-status{padding:4rpx 12rpx;border-radius:$uni-border-radius-pill;font-size:$zx-font-micro;font-weight:600}.gb-verify-status--success{background:$uni-color-success-soft;color:$uni-color-success}.gb-verify-status--warn{background:$uni-color-warning-soft;color:$uni-color-warning}.gb-verify-status--muted{background:$uni-bg-color-soft;color:$uni-gray-400}.gb-verify-desc{display:block;margin-top:8rpx;font-size:$zx-font-micro;line-height:1.5;color:$uni-gray-500}.gb-verify-metrics{display:flex;flex-wrap:wrap;gap:8rpx;margin-top:12rpx}.gb-verify-metric{flex:1;min-width:120rpx;padding:10rpx;border-radius:12rpx;background:$uni-bg-color;display:flex;flex-direction:column;align-items:center;gap:4rpx}.gb-verify-metric-value{font-size:$zx-font-caption;font-weight:700;color:$uni-text-color}.gb-verify-metric-label{font-size:$zx-font-micro;color:$uni-gray-400}
</style>
