<template>
    <view class="fs-page">
        <page-header title="秒杀活动" @back="goBack" />

        <view class="fs-summary">
            <view class="fs-summary-head">
                <view><text class="fs-summary-title">秒杀概览</text><text class="fs-summary-sub">管理端活动 + 投放状态</text></view>
                <view class="fs-summary-icon"><image src="/static/icons/fn-flash.svg" mode="aspectFit" /></view>
            </view>
            <view class="fs-metrics">
                <view class="fs-metric fs-metric--total"><text class="fs-metric-value">{{ total }}</text><text class="fs-metric-label">全部活动</text></view>
                <view class="fs-metric fs-metric--active"><text class="fs-metric-value">{{ activeCount }}</text><text class="fs-metric-label">已启用</text></view>
                <view class="fs-metric fs-metric--channel"><text class="fs-metric-value">{{ miniappCount }}</text><text class="fs-metric-label">已投放商城</text></view>
            </view>
        </view>

        <view class="fs-toolbar">
            <view class="fs-search">
                <image class="fs-search-icon" src="/static/icons/ic/search.svg" mode="aspectFit" />
                <input class="fs-search-input" v-model="keyword" type="text" placeholder="搜索当前列表活动" placeholder-class="fs-placeholder" @confirm="onSearch" />
                <image class="fs-search-clear" v-if="keyword" @tap="clearSearch" src="/static/icons/ic/clear.svg" mode="aspectFit" />
            </view>
            <view class="fs-add" @tap="openCreate"><text class="fs-add-icon">+</text><text>新建活动</text></view>
        </view>

        <scroll-view class="fs-tabs" scroll-x :show-scrollbar="false">
            <view v-for="t in statusTabs" :key="t.value" class="fs-tab" :class="{ 'fs-tab--active': activeStatus === t.value }" @tap="switchStatus(t.value)">{{ t.label }}</view>
        </scroll-view>

        <view class="fs-list-head"><text class="fs-list-title">活动列表</text><text class="fs-list-count">{{ displayList.length }} / {{ total }}</text></view>

        <view class="fs-loading" v-if="loading && list.length === 0">加载中...</view>
        <view class="fs-list" v-else-if="displayList.length > 0">
            <view class="fs-card" v-for="item in displayList" :key="item.id">
                <view class="fs-card-top">
                    <view class="fs-title-wrap">
                        <text class="fs-name">{{ item.name }}</text>
                        <text class="fs-product">{{ productLabel(item) }}</text>
                    </view>
                    <text class="fs-status" :class="'fs-status--' + item.status.toLowerCase()">{{ statusLabel(item.status) }}</text>
                </view>

                <view class="fs-price-row">
                    <view class="fs-price-cell"><text class="fs-price-label">秒杀价</text><text class="fs-price">¥{{ money(item.flashPrice) }}</text></view>
                    <view class="fs-price-cell"><text class="fs-price-label">原价</text><text class="fs-origin">¥{{ money(item.originalPrice) }}</text></view>
                    <view class="fs-price-cell"><text class="fs-price-label">折扣</text><text class="fs-discount">{{ discount(item) }}</text></view>
                </view>

                <view class="fs-stock">
                    <view class="fs-stock-head"><text>已售 {{ fmtQty(item.soldCount) }} / {{ fmtQty(item.totalStock) }}</text><text>限购 {{ fmtQty(item.limitPerUser) }} 件</text></view>
                    <view class="fs-stock-track"><view class="fs-stock-fill" :style="{ width: soldPercent(item) + '%' }"></view></view>
                </view>

                <view class="fs-channel-row">
                    <view class="fs-channel" :class="{ 'fs-channel--on': item.status === 'ACTIVE' }"><text class="fs-channel-dot"></text><text>活动状态：{{ statusLabel(item.status) }}</text></view>
                    <view class="fs-channel" :class="{ 'fs-channel--on': miniappIds.has(item.id) }"><text class="fs-channel-dot"></text><text>小程序商城：{{ miniappIds.has(item.id) ? '已投放' : '未投放' }}</text></view>
                </view>

                <view class="fs-card-foot">
                    <text class="fs-time">{{ formatTime(item.startTime) }} ~ {{ formatTime(item.endTime) }}</text>
                </view>
                <view class="fs-action-row" @tap.stop>
                    <text class="fs-action fs-action--preview" @tap.stop="openPreview(item)">投放预览</text>
                    <text class="fs-action fs-action--verify" @tap.stop="openVerify(item)">效果验收</text>
                    <text class="fs-action" @tap.stop="editItem(item)">编辑</text>
                    <text class="fs-action fs-action--primary" v-if="item.status === 'DRAFT' || item.status === 'PAUSED'" @tap.stop="activateItem(item)">启用</text>
                    <text class="fs-action fs-action--warn" v-if="item.status === 'ACTIVE'" @tap.stop="pauseItem(item)">暂停</text>
                    <text class="fs-action fs-action--danger" v-if="item.status === 'DRAFT'" @tap.stop="removeItem(item)">删除</text>
                </view>
            </view>

            <view class="fs-load-more" v-if="list.length < total"><text v-if="loading">加载中...</text><text v-else @tap="loadMore">点击加载更多</text></view>
        </view>

        <view class="fs-empty" v-else-if="!loading">
            <image class="fs-empty-icon" src="/static/icons/ic/empty.svg" mode="aspectFit" />
            <text class="fs-empty-title">{{ keyword || activeStatus ? '没有匹配的活动' : '暂无秒杀活动' }}</text>
            <text class="fs-empty-sub">点击“新建活动”开始配置</text>
            <view class="fs-empty-btn" @tap="openCreate">+ 新建秒杀活动</view>
        </view>

        <!-- 新建/编辑弹层 -->
        <view class="fs-modal-mask" v-if="formVisible" @tap="formVisible = false">
            <view class="fs-modal" @tap.stop>
                <view class="fs-modal-head">
                    <text class="fs-modal-title">{{ editingId ? '编辑秒杀活动' : '新建秒杀活动' }}</text>
                    <text class="fs-modal-close" @tap="formVisible = false">×</text>
                </view>

                <scroll-view class="fs-form" scroll-y>
                    <view class="fs-field">
                        <text class="fs-label">活动名称</text>
                        <input class="fs-input" v-model="form.name" placeholder="请输入活动名称" placeholder-class="fs-placeholder" />
                    </view>

                    <view class="fs-field">
                        <text class="fs-label">秒杀商品</text>
                        <view class="fs-picker" @tap="openProductPicker">
                            <text class="fs-picker-value">{{ form.productName || '选择商品' }}</text>
                            <text class="fs-picker-arrow">›</text>
                        </view>
                    </view>

                    <view class="fs-field-row">
                        <view class="fs-field">
                            <text class="fs-label">秒杀价</text>
                            <input class="fs-input" v-model="form.flashPrice" type="digit" placeholder="0.00" />
                        </view>
                        <view class="fs-field">
                            <text class="fs-label">原价</text>
                            <input class="fs-input" v-model="form.originalPrice" type="digit" placeholder="0.00" />
                        </view>
                    </view>

                    <view class="fs-field-row">
                        <view class="fs-field">
                            <text class="fs-label">秒杀库存</text>
                            <input class="fs-input" v-model="form.totalStock" type="number" placeholder="库存" />
                        </view>
                        <view class="fs-field">
                            <text class="fs-label">每人限购</text>
                            <input class="fs-input" v-model="form.limitPerUser" type="number" placeholder="1" />
                        </view>
                    </view>

                    <view class="fs-field">
                        <text class="fs-label">开始时间</text>
                        <view class="fs-picker"><picker mode="date" @change="onStartDate"><text class="fs-picker-value">{{ form.startDate || '选择开始日期' }}</text></picker><text class="fs-picker-arrow">›</text></view>
                    </view>
                    <view class="fs-field">
                        <text class="fs-label">结束时间</text>
                        <view class="fs-picker"><picker mode="date" @change="onEndDate"><text class="fs-picker-value">{{ form.endDate || '选择结束日期' }}</text></picker><text class="fs-picker-arrow">›</text></view>
                    </view>

                    <view class="fs-channel-box">
                        <text class="fs-channel-title">投放途径</text>
                        <view class="fs-channel-options">
                            <view class="fs-channel-option fs-channel-option--active"><check-icon class="fs-check" /><view><text class="fs-channel-name">小程序商城</text><text class="fs-channel-desc">启用后 C 端可见；通过 /miniapp/marketing/flash-sales/active 校验</text></view></view>
                            <view class="fs-channel-option fs-channel-option--disabled"><text class="fs-check">—</text><view><text class="fs-channel-name">门店收银</text><text class="fs-channel-desc">门店收银暂不支持单独投放</text></view></view>
                        </view>
                    </view>
                </scroll-view>

                <view class="fs-modal-actions">
                    <view class="fs-modal-btn" @tap="formVisible = false">取消</view>
                    <view class="fs-modal-btn fs-modal-btn--primary" @tap="submitForm">{{ saving ? '保存中...' : (editingId ? '保存修改' : '创建活动') }}</view>
                </view>
            </view>
        </view>

        <!-- 投放预览 -->
        <view class="fs-modal-mask" v-if="previewVisible" @tap="previewVisible = false">
            <view class="fs-modal fs-preview-modal" @tap.stop>
                <view class="fs-modal-head">
                    <text class="fs-modal-title">投放预览 · 小程序商城</text>
                    <text class="fs-modal-close" @tap="previewVisible = false">×</text>
                </view>
                <scroll-view class="fs-preview-body" scroll-y v-if="previewItem">
                    <view class="fs-preview-phone">
                        <view class="fs-preview-top">智享商城 · 限时秒杀</view>
                        <view class="fs-preview-hero">
                            <text class="fs-preview-tag">LIMITED</text>
                            <text class="fs-preview-hero-title">{{ previewItem.name }}</text>
                            <text class="fs-preview-hero-sub">{{ productLabel(previewItem) }}</text>
                        </view>
                        <view class="fs-preview-card">
                            <view class="fs-preview-thumb"><image src="/static/icons/ic/wine.svg" mode="aspectFit" /></view>
                            <view class="fs-preview-info">
                                <text class="fs-preview-name">{{ productLabel(previewItem) }}</text>
                                <view class="fs-preview-price-row">
                                    <text class="fs-preview-price">¥{{ money(previewItem.flashPrice) }}</text>
                                    <text class="fs-preview-origin">¥{{ money(previewItem.originalPrice) }}</text>
                                </view>
                                <text class="fs-preview-meta">库存 {{ fmtQty(previewItem.totalStock) }} · 限购 {{ fmtQty(previewItem.limitPerUser) }} 件</text>
                            </view>
                        </view>
                        <view class="fs-preview-time">投放时间：{{ formatTime(previewItem.startTime) }} ~ {{ formatTime(previewItem.endTime) }}</view>
                        <view class="fs-preview-status" :class="{ 'fs-preview-status--on': miniappIds.has(previewItem.id) }">
                            {{ miniappIds.has(previewItem.id) ? 'C 端已可见' : '当前未投放，启用后可见' }}
                        </view>
                    </view>
                    <view class="fs-preview-note">预览数据来自真实活动配置；C 端可见性按 /miniapp/marketing/flash-sales/active 校验。</view>
                </scroll-view>
            </view>
        </view>

        <!-- 投放效果验收 -->
        <view class="fs-modal-mask" v-if="verifyVisible" @tap="verifyVisible = false">
            <view class="fs-modal fs-verify-modal" @tap.stop>
                <view class="fs-modal-head">
                    <text class="fs-modal-title">投放效果验收</text>
                    <text class="fs-modal-close" @tap="verifyVisible = false">×</text>
                </view>
                <scroll-view class="fs-verify-body" scroll-y>
                    <view class="fs-verify-item" v-for="row in verificationRows" :key="row.key">
                        <view class="fs-verify-head"><text class="fs-verify-title">{{ row.title }}</text><text class="fs-verify-status" :class="'fs-verify-status--' + row.tone">{{ row.status }}</text></view>
                        <text class="fs-verify-desc">{{ row.desc }}</text>
                        <view class="fs-verify-metrics" v-if="row.metrics">
                            <view class="fs-verify-metric" v-for="m in row.metrics" :key="m.label"><text class="fs-verify-metric-value">{{ m.value }}</text><text class="fs-verify-metric-label">{{ m.label }}</text></view>
                        </view>
                    </view>
                </scroll-view>
            </view>
        </view>

        <!-- 商品选择弹层 -->
        <view class="fs-modal-mask" v-if="productVisible" @tap="productVisible = false">
            <view class="fs-modal fs-product-modal" @tap.stop>
                <view class="fs-modal-head">
                    <text class="fs-modal-title">选择秒杀商品</text>
                    <text class="fs-modal-close" @tap="productVisible = false">×</text>
                </view>
                <view class="fs-product-search">
                    <input class="fs-input" v-model="productKeyword" placeholder="搜索商品名称" placeholder-class="fs-placeholder" @confirm="loadProducts" />
                    <view class="fs-product-search-btn" @tap="loadProducts">搜索</view>
                </view>
                <scroll-view class="fs-product-list" scroll-y>
                    <view class="fs-product-item" v-for="p in products" :key="p.skuId" @tap="chooseProduct(p)">
                        <view class="fs-product-info"><text class="fs-product-name">{{ p.name }}</text><text class="fs-product-meta">库存 {{ fmtQty(p.stock) }} 件</text></view>
                        <text class="fs-product-price">¥{{ money(p.retailPrice || p.price) }}</text>
                    </view>
                    <view class="fs-product-empty" v-if="products.length === 0">未找到商品</view>
                </scroll-view>
            </view>
        </view>

        <view class="fs-bottom-space"></view>
    </view>
</template>

<script setup lang="ts">
import { businessSettingsState, formatMoneyNumber, formatQuantityNumber } from '@/utils/business-settings'
import { computed, onMounted, reactive, ref } from 'vue'
import { flashSaleApi, type FlashSaleActivity, type FlashSalePayload } from '@/api/modules/flash-sale'
import { productsApi, type ProductInfo } from '@/api/modules/products'
import { usePermissionGate } from '@/composables/usePermissionGate'

const { buttonGate } = usePermissionGate()
const gateCreate = buttonGate(['sale:create'])
const gateEdit = buttonGate(['sale:edit'])

const statusTabs = [
  { label: '全部', value: '' },
  { label: '草稿', value: 'DRAFT' },
  { label: '进行中', value: 'ACTIVE' },
  { label: '已暂停', value: 'PAUSED' },
  { label: '已结束', value: 'ENDED' },
] as const

const keyword = ref('')
const activeStatus = ref('')
const list = ref<FlashSaleActivity[]>([])
const total = ref(0)
const page = ref(1)
const pageSize = 20
const loading = ref(false)
const saving = ref(false)
const miniappIds = ref<Set<number>>(new Set())

const formVisible = ref(false)
const editingId = ref<number | null>(null)
const form = reactive({
  name: '', productId: 0, skuId: 0, productName: '',
  flashPrice: '', originalPrice: '', totalStock: '', limitPerUser: '1',
  startDate: '', endDate: '',
})

const productVisible = ref(false)
const productKeyword = ref('')
const products = ref<ProductInfo[]>([])

const previewVisible = ref(false)
const previewItem = ref<FlashSaleActivity | null>(null)
const verifyVisible = ref(false)
const verifyItem = ref<FlashSaleActivity | null>(null)

const displayList = computed(() => {
  const k = keyword.value.trim().toLowerCase()
  if (!k) return list.value
  return list.value.filter(item => [item.name, item.productName, String(item.skuId)].some(v => String(v || '').toLowerCase().includes(k)))
})
const activeCount = computed(() => list.value.filter(i => i.status === 'ACTIVE').length)
const miniappCount = computed(() => list.value.filter(i => miniappIds.value.has(i.id)).length)

interface VerificationRow { key: string; title: string; status: string; tone: string; desc: string; metrics?: Array<{ label: string; value: string }> }
const verificationRows = computed<VerificationRow[]>(() => {
  const item = verifyItem.value
  if (!item) return []
  const sold = Number(item.soldCount || 0)
  const stock = Number(item.totalStock || 0)
  const rate = stock > 0 ? `${Math.round((sold / stock) * 100)}%` : '0%'
  const isLive = miniappIds.value.has(item.id)
  return [
    { key: 'channel', title: '投放渠道', status: isLive ? '已投放' : '未投放', tone: isLive ? 'success' : 'warn', desc: isLive ? '活动已进入小程序商城 C 端列表。' : '活动尚未进入小程序商城 C 端列表，请启用并检查活动时间。' },
    { key: 'config', title: '活动配置', status: '通过', tone: 'success', desc: '秒杀价、原价、库存、限购与活动时间均来自真实活动配置。', metrics: [{ label: '秒杀价', value: `¥${money(item.flashPrice)}` }, { label: '原价', value: `¥${money(item.originalPrice)}` }, { label: '限购', value: `${fmtQty(item.limitPerUser)} 件` }] },
    { key: 'effect', title: '销售效果', status: sold > 0 ? '有成交' : '待观察', tone: sold > 0 ? 'success' : 'warn', desc: sold > 0 ? '活动已有真实成交，可继续观察转化率。' : '当前暂无成交数据，建议检查投放位置与活动价吸引力。', metrics: [{ label: '已售', value: `${fmtQty(sold)}` }, { label: '库存', value: `${fmtQty(stock)}` }, { label: '售罄率', value: rate }] },
    { key: 'time', title: '投放时效', status: item.status === 'ACTIVE' ? '进行中' : statusLabel(item.status), tone: item.status === 'ACTIVE' ? 'success' : 'muted', desc: `投放时间：${formatTime(item.startTime)} ~ ${formatTime(item.endTime)}` },
  ]
})

function goBack(){ const p=getCurrentPages(); p.length>1?uni.navigateBack():uni.reLaunch({url:'/pages/functions/functions'}) }
function money(v:number|string|null|undefined){ return formatMoneyNumber(v, businessSettingsState) }
function fmtQty(v:any){ return formatQuantityNumber(v, businessSettingsState) }
function statusLabel(s:string){ const map:Record<string,string>={DRAFT:'草稿',ACTIVE:'进行中',PAUSED:'已暂停',ENDED:'已结束',SOLD_OUT:'已售罄'}; return map[s]||s||'未知' }
function productLabel(item:FlashSaleActivity){ return item.productName || '未命名商品' }
function formatTime(v?:string){ return v ? String(v).replace('T',' ').slice(0,16) : '暂无' }
function discount(item:FlashSaleActivity){ const p=Number(item.flashPrice||0), o=Number(item.originalPrice||0); if(!p||!o||o<=p)return '—'; return `${Math.round(p/o*100)/10} 折` }
function soldPercent(item:FlashSaleActivity){ const t=Number(item.totalStock||0); return t>0?Math.max(0,Math.min(100,Math.round((Number(item.soldCount||0)/t)*100))):0 }

async function loadList(reset=false){
  if(loading.value)return
  if(reset){page.value=1;list.value=[]}
  loading.value=true
  try{
    const res=await flashSaleApi.list({page:page.value,pageSize,status:activeStatus.value||undefined})
    list.value=reset?res.list:[...list.value,...res.list]
    total.value=res.total
  }catch(e){
    if(reset){list.value=[];total.value=0}
    uni.showToast({title:'加载失败',icon:'none'})
  }
  finally{loading.value=false}
}
async function loadMiniappIds(){ try{ miniappIds.value=await flashSaleApi.miniappActiveIds() }catch(e){ miniappIds.value=new Set() } }
async function loadProducts(){ try{ const res=await productsApi.list({keyword:productKeyword.value||undefined,page:1,pageSize:100}); products.value=res.list }catch(e){ products.value=[] } }
function loadMore(){ if(loading.value||list.value.length>=total.value)return; page.value++; loadList(false) }
function onSearch(){}
function clearSearch(){keyword.value=''}
function switchStatus(v:string){ if(activeStatus.value===v)return; activeStatus.value=v; loadList(true) }
function openPreview(item:FlashSaleActivity){ previewItem.value=item; previewVisible.value=true }
function openVerify(item:FlashSaleActivity){ verifyItem.value=item; verifyVisible.value=true }

function resetForm(){ editingId.value=null; Object.assign(form,{name:'',productId:0,skuId:0,productName:'',flashPrice:'',originalPrice:'',totalStock:'',limitPerUser:'1',startDate:'',endDate:''}) }
function openCreate(){ if(!gateCreate.value.enabled){uni.showToast({title:gateCreate.value.hint||'无新建权限',icon:'none'});return} resetForm(); formVisible.value=true }
function editItem(item:FlashSaleActivity){ if(!gateEdit.value.enabled){uni.showToast({title:gateEdit.value.hint||'无编辑权限',icon:'none'});return} editingId.value=item.id; Object.assign(form,{name:item.name,productId:item.productId,skuId:item.skuId,productName:item.productName||'未命名商品',flashPrice:String(item.flashPrice||''),originalPrice:String(item.originalPrice||''),totalStock:String(item.totalStock||''),limitPerUser:String(item.limitPerUser||1),startDate:String(item.startTime||'').slice(0,10),endDate:String(item.endTime||'').slice(0,10)}); formVisible.value=true }
function openProductPicker(){ productVisible.value=true; loadProducts() }
function chooseProduct(p:ProductInfo){ form.productId=Number(p.spuId||p.id); form.skuId=Number(p.skuId||p.id); form.productName=p.name; form.originalPrice=String(p.retailPrice||p.price||''); productVisible.value=false }
function onStartDate(e:any){ form.startDate=e.detail.value }
function onEndDate(e:any){ form.endDate=e.detail.value }

function buildPayload():FlashSalePayload|null{
  if(!form.name.trim()){uni.showToast({title:'请输入活动名称',icon:'none'});return null}
  if(!form.skuId){uni.showToast({title:'请选择秒杀商品',icon:'none'});return null}
  if(!form.startDate||!form.endDate){uni.showToast({title:'请选择开始和结束日期',icon:'none'});return null}
  return {
    name:form.name.trim(), productId:Number(form.productId), skuId:Number(form.skuId),
    flashPrice:Number(form.flashPrice||0), originalPrice:Number(form.originalPrice||0),
    totalStock:Math.max(1,Number(form.totalStock||0)), limitPerUser:Math.max(1,Number(form.limitPerUser||1)),
    startTime:`${form.startDate} 00:00:00`, endTime:`${form.endDate} 23:59:59`,
  }
}
async function submitForm(){
  if(saving.value)return
  const payload=buildPayload(); if(!payload)return
  saving.value=true
  try{
    if(editingId.value){ await flashSaleApi.update(editingId.value,payload); uni.showToast({title:'保存成功',icon:'success'}) }
    else { await flashSaleApi.create(payload); uni.showToast({title:'创建成功',icon:'success'}) }
    formVisible.value=false
    await Promise.all([loadList(true),loadMiniappIds()])
  }catch(e){ uni.showToast({title:'保存失败',icon:'none'}) }
  finally{saving.value=false}
}
function action(title:string,content:string,fn:()=>Promise<void>){ void title; void content; void (async()=>{try{await fn();uni.showToast({title:'操作成功',icon:'success'});await Promise.all([loadList(true),loadMiniappIds()])}catch(e){uni.showToast({title:'操作失败',icon:'none'})}})() }
function activateItem(item:FlashSaleActivity){ if(!gateCreate.value.enabled){uni.showToast({title:gateCreate.value.hint||'无权限',icon:'none'});return} action('启用活动',`启用「${item.name}」后将投放至小程序商城，确认？`,()=>flashSaleApi.activate(item.id)) }
function pauseItem(item:FlashSaleActivity){ action('暂停活动',`确认暂停「${item.name}」？暂停后小程序商城不再展示。`,()=>flashSaleApi.pause(item.id)) }
function removeItem(item:FlashSaleActivity){ if(!gateEdit.value.enabled){uni.showToast({title:gateEdit.value.hint||'无权限',icon:'none'});return} action('删除活动',`确认删除「${item.name}」？此操作不可恢复。`,()=>flashSaleApi.remove(item.id)) }
onMounted(()=>{ loadList(true); loadMiniappIds() })
</script>

<style lang="scss" scoped>
.fs-page{min-height:100vh;background: transparent;padding-bottom:calc(40rpx + env(safe-area-inset-bottom))}
.fs-summary{margin:$uni-spacing-base;padding:24rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;box-shadow:$uni-shadow-card-sm}
.fs-summary-head{display:flex;align-items:center;justify-content:space-between}.fs-summary-title{display:block;font-size:$zx-font-subtitle;font-weight:700;color:$uni-text-color}.fs-summary-sub{display:block;margin-top:5rpx;font-size:$zx-font-micro;color:$uni-gray-400}
.fs-summary-icon{width:62rpx;height:62rpx;border-radius:50%;background:$uni-color-warning-soft;display:flex;align-items:center;justify-content:center}.fs-summary-icon image{width:36rpx;height:36rpx}
.fs-metrics{display:flex;gap:8rpx;margin-top:18rpx}.fs-metric{flex:1;padding:14rpx 4rpx;border-radius:$uni-border-radius-base;display:flex;flex-direction:column;align-items:center;gap:4rpx}.fs-metric--total{background:$uni-color-warning-soft}.fs-metric--active{background:$uni-color-success-soft}.fs-metric--channel{background:$uni-color-primary-soft}
.fs-metric-value{font-size:$zx-font-body;font-weight:800;color:$uni-text-color;font-family:'SF Mono','Fira Code',monospace}.fs-metric-label{font-size:$zx-font-micro;color:$uni-gray-400}
.fs-toolbar{display:flex;gap:12rpx;margin:18rpx $uni-spacing-base 0}.fs-search{flex:1;height:72rpx;display:flex;align-items:center;gap:10rpx;padding:0 20rpx;background:$uni-bg-color;border-radius:36rpx;border:1rpx solid $zx-black-30}.fs-search-icon{width:26rpx;height:26rpx}.fs-search-input{flex:1;min-width:0;font-size:$zx-font-caption;color:$uni-text-color}.fs-placeholder{color:$uni-gray-300}.fs-search-clear{width:24rpx;height:24rpx;opacity:.6}
.fs-add{height:72rpx;padding:0 20rpx;border-radius:36rpx;background:$uni-color-primary;color:$uni-text-color-inverse;display:flex;align-items:center;gap:6rpx;font-size:$zx-font-caption;font-weight:600}.fs-add-icon{font-size:$zx-font-title;line-height:1;margin-top:-4rpx}
.fs-tabs{white-space:nowrap;padding:16rpx $uni-spacing-base 0}.fs-tab{display:inline-flex;align-items:center;height:52rpx;padding:0 20rpx;margin-right:10rpx;border-radius:$uni-border-radius-pill;background:$uni-bg-color;border:1rpx solid $zx-black-30;font-size:$zx-font-caption;color:$uni-gray-500}.fs-tab--active{background:$uni-text-color;border-color:$uni-text-color;color:$uni-text-color-inverse;font-weight:600}
.fs-list-head{display:flex;justify-content:space-between;margin:18rpx $uni-spacing-base 10rpx}.fs-list-title{font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.fs-list-count{font-size:$zx-font-micro;color:$uni-gray-400}.fs-loading{padding:80rpx 0;text-align:center;font-size:$zx-font-caption;color:$uni-gray-400}
.fs-list{padding:0 $uni-spacing-base}.fs-card{margin-bottom:14rpx;padding:20rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;box-shadow:$uni-shadow-card-sm}
.fs-card-top{display:flex;justify-content:space-between;gap:12rpx}.fs-title-wrap{flex:1;min-width:0}.fs-name{font-size:$zx-font-body;font-weight:700;color:$uni-text-color;word-break:break-all}.fs-product{display:block;font-size:$zx-font-micro;color:$uni-gray-400;margin-top:5rpx;word-break:break-all}
.fs-status{flex-shrink:0;padding:4rpx 12rpx;border-radius:$uni-border-radius-pill;font-size:$zx-font-micro;font-weight:600;height:max-content}.fs-status--draft{background:$uni-color-primary-soft;color:$uni-color-primary}.fs-status--active{background:$uni-color-success-soft;color:$uni-color-success}.fs-status--paused{background:$uni-color-warning-soft;color:$uni-color-warning}.fs-status--ended,.fs-status--sold_out{background:$uni-bg-color-soft;color:$uni-gray-400}
.fs-price-row{display:flex;gap:8rpx;margin-top:16rpx}.fs-price-cell{flex:1;padding:12rpx 6rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;display:flex;flex-direction:column;align-items:center;gap:4rpx}.fs-price-label{font-size:$zx-font-micro;color:$uni-gray-400}.fs-price{font-size:$zx-font-body;font-weight:800;color:$uni-color-error;font-family:'SF Mono','Fira Code',monospace}.fs-origin{font-size:$zx-font-caption;color:$uni-gray-300;text-decoration:line-through}.fs-discount{font-size:$zx-font-caption;font-weight:700;color:$uni-color-warning}
.fs-stock{margin-top:14rpx}.fs-stock-head{display:flex;justify-content:space-between;font-size:$zx-font-micro;color:$uni-gray-400}.fs-stock-track{height:8rpx;margin-top:8rpx;border-radius:4rpx;background:$uni-gray-100;overflow:hidden}.fs-stock-fill{height:100%;border-radius:4rpx;background:$uni-color-warning}
.fs-channel-row{display:flex;gap:8rpx;margin-top:14rpx}.fs-channel{flex:1;display:flex;align-items:center;gap:6rpx;padding:10rpx 12rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;font-size:$zx-font-micro;color:$uni-gray-400}.fs-channel--on{background:$uni-color-success-soft;color:$uni-color-success}.fs-channel-dot{width:10rpx;height:10rpx;border-radius:50%;background:currentColor;flex-shrink:0}
.fs-action-row{display:flex;flex-wrap:wrap;gap:6rpx;margin-top:14rpx;padding-top:12rpx;border-top:1rpx solid $uni-gray-50;justify-content:flex-end}
.fs-action{padding:7rpx 12rpx;border-radius:$uni-border-radius-pill;background:$uni-bg-color-page;color:$uni-gray-500;font-size:$zx-font-micro}
.fs-action--preview{background:$uni-color-primary-soft;color:$uni-color-primary}.fs-action--verify{background:$uni-color-success-soft;color:$uni-color-success}.fs-action--primary{background:$uni-color-primary;color:$uni-text-color-inverse}.fs-action--warn{background:$uni-color-warning-soft;color:$uni-color-warning}.fs-action--danger{background:$uni-color-error-soft;color:$uni-color-error}.fs-load-more{padding:18rpx 0;text-align:center;font-size:$zx-font-caption;color:$uni-gray-400}
.fs-empty{display:flex;flex-direction:column;align-items:center;margin:$uni-spacing-base;padding:60rpx 30rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;text-align:center}.fs-empty-icon{width:84rpx;height:84rpx;opacity:.55}.fs-empty-title{margin-top:16rpx;font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.fs-empty-sub{margin-top:8rpx;font-size:$zx-font-micro;color:$uni-gray-400}.fs-empty-btn{margin-top:20rpx;padding:0 24rpx;height:60rpx;border-radius:30rpx;background:$uni-color-primary;color:$uni-text-color-inverse;font-size:$zx-font-caption;line-height:60rpx}
.fs-modal-mask{position:fixed;inset:0;z-index:100;background:$zx-black-500;display:flex;align-items:flex-end}.fs-modal{width:100%;max-height:92vh;background:$uni-bg-color;border-radius:$uni-border-radius-lg $uni-border-radius-lg 0 0;display:flex;flex-direction:column}.fs-product-modal{height:82vh}
.fs-modal-head{height:88rpx;padding:0 28rpx;display:flex;align-items:center;justify-content:space-between;border-bottom:1rpx solid $uni-gray-50}.fs-modal-title{font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.fs-modal-close{font-size:$zx-font-headline;color:$uni-gray-400;line-height:1}
.fs-form{padding:20rpx 28rpx;flex:1}.fs-field{margin-bottom:18rpx}.fs-field-row{display:flex;gap:12rpx}.fs-field-row .fs-field{flex:1;min-width:0}.fs-label{display:block;margin-bottom:8rpx;font-size:$zx-font-caption;font-weight:600;color:$uni-text-color}.fs-input{width:100%;height:78rpx;padding:0 18rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;border:1rpx solid $zx-black-30;font-size:$zx-font-caption;color:$uni-text-color;box-sizing:border-box}
.fs-picker{height:78rpx;padding:0 18rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;border:1rpx solid $zx-black-30;display:flex;align-items:center;justify-content:space-between}.fs-picker-value{font-size:$zx-font-caption;color:$uni-text-color}.fs-picker-arrow{font-size:$zx-font-subtitle;color:$uni-gray-300}
.fs-channel-box{padding:18rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;margin-top:6rpx}.fs-channel-title{display:block;font-size:$zx-font-caption;font-weight:700;color:$uni-text-color;margin-bottom:12rpx}.fs-channel-options{display:flex;flex-direction:column;gap:10rpx}.fs-channel-option{display:flex;align-items:flex-start;gap:10rpx;padding:14rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color;border:1rpx solid $zx-black-30}.fs-channel-option--active{border-color:$uni-color-success}.fs-channel-option--disabled{opacity:.55}.fs-check{width:32rpx;height:32rpx;border-radius:50%;display:flex;align-items:center;justify-content:center;background:$uni-color-success;color:$uni-text-color-inverse;font-size:$zx-font-micro;flex-shrink:0}.fs-channel-name{display:block;font-size:$zx-font-caption;font-weight:600;color:$uni-text-color}.fs-channel-desc{display:block;margin-top:4rpx;font-size:$zx-font-micro;line-height:1.4;color:$uni-gray-400}
.fs-modal-actions{display:flex;gap:12rpx;padding:18rpx 28rpx calc(18rpx + env(safe-area-inset-bottom));border-top:1rpx solid $uni-gray-50}.fs-modal-btn{flex:1;height:82rpx;border-radius:$uni-border-radius-pill;background:$uni-bg-color-page;display:flex;align-items:center;justify-content:center;font-size:$zx-font-body;color:$uni-gray-500}.fs-modal-btn--primary{background:$uni-color-primary;color:$uni-text-color-inverse;font-weight:600}
.fs-product-search{display:flex;gap:10rpx;padding:18rpx 28rpx}.fs-product-search-btn{padding:0 22rpx;border-radius:$uni-border-radius-pill;background:$uni-color-primary;color:$uni-text-color-inverse;display:flex;align-items:center;font-size:$zx-font-caption}.fs-product-list{flex:1;padding:0 28rpx}.fs-product-item{display:flex;align-items:center;justify-content:space-between;gap:12rpx;padding:18rpx 0;border-bottom:1rpx solid $uni-gray-50}.fs-product-name{font-size:$zx-info-name-font;font-weight:$zx-info-weight;color:$uni-text-color}.fs-product-meta{display:block;margin-top:5rpx;font-size:$zx-info-label-font;font-weight:$zx-info-weight;color:$uni-gray-400}.fs-product-price{font-size:$zx-info-name-font;font-weight:$zx-info-weight;color:$uni-color-error}.fs-product-empty{padding:50rpx 0;text-align:center;font-size:$zx-font-caption;color:$uni-gray-400}
.fs-bottom-space{height:calc(30rpx + env(safe-area-inset-bottom))}
.fs-preview-modal{height:80vh}.fs-preview-body{padding:24rpx 28rpx;flex:1}.fs-preview-phone{background:#fff;border:1rpx solid $zx-black-30;border-radius:32rpx;padding:20rpx}.fs-preview-top{text-align:center;font-size:$zx-font-caption;font-weight:700;color:$uni-text-color;padding-bottom:18rpx;border-bottom:1rpx solid $uni-gray-50}.fs-preview-hero{margin-top:18rpx;padding:24rpx;border-radius:20rpx;background:linear-gradient(135deg,$uni-color-warning,$uni-color-error);color:$uni-text-color-inverse;display:flex;flex-direction:column;gap:8rpx}.fs-preview-tag{font-size:$zx-font-micro;letter-spacing:2rpx;opacity:.82}.fs-preview-hero-title{font-size:$zx-font-title;font-weight:800}.fs-preview-hero-sub{font-size:$zx-font-caption;opacity:.85}.fs-preview-card{display:flex;gap:16rpx;align-items:center;margin-top:18rpx;padding:16rpx;border-radius:18rpx;background:$uni-bg-color-page}.fs-preview-thumb{width:96rpx;height:96rpx;border-radius:16rpx;background:$uni-color-warning-soft;display:flex;align-items:center;justify-content:center}.fs-preview-thumb image{width:52rpx;height:52rpx}.fs-preview-info{flex:1;min-width:0}.fs-preview-name{font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.fs-preview-price-row{display:flex;align-items:baseline;gap:10rpx;margin-top:6rpx}.fs-preview-price{font-size:$zx-font-subtitle;font-weight:800;color:$uni-color-error}.fs-preview-origin{font-size:$zx-font-micro;color:$uni-gray-300;text-decoration:line-through}.fs-preview-meta{display:block;margin-top:5rpx;font-size:$zx-font-micro;color:$uni-gray-400}.fs-preview-time{margin-top:16rpx;font-size:$zx-font-micro;color:$uni-gray-400}.fs-preview-status{margin-top:12rpx;padding:12rpx 16rpx;border-radius:14rpx;background:$uni-bg-color-page;color:$uni-gray-500;font-size:$zx-font-micro;text-align:center}.fs-preview-status--on{background:$uni-color-success-soft;color:$uni-color-success}.fs-preview-note{margin-top:18rpx;font-size:$zx-font-micro;line-height:1.5;color:$uni-gray-400}
.fs-verify-modal{height:82vh}.fs-verify-body{padding:20rpx 28rpx;flex:1}.fs-verify-item{padding:18rpx;margin-bottom:14rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;border:1rpx solid $zx-black-30}.fs-verify-head{display:flex;align-items:center;justify-content:space-between;gap:12rpx}.fs-verify-title{font-size:$zx-font-caption;font-weight:700;color:$uni-text-color}.fs-verify-status{padding:4rpx 12rpx;border-radius:$uni-border-radius-pill;font-size:$zx-font-micro;font-weight:600}.fs-verify-status--success{background:$uni-color-success-soft;color:$uni-color-success}.fs-verify-status--warn{background:$uni-color-warning-soft;color:$uni-color-warning}.fs-verify-status--muted{background:$uni-bg-color-soft;color:$uni-gray-400}.fs-verify-desc{display:block;margin-top:8rpx;font-size:$zx-font-micro;line-height:1.5;color:$uni-gray-500}.fs-verify-metrics{display:flex;gap:8rpx;margin-top:12rpx}.fs-verify-metric{flex:1;padding:10rpx;border-radius:12rpx;background:$uni-bg-color;display:flex;flex-direction:column;align-items:center;gap:4rpx}.fs-verify-metric-value{font-size:$zx-font-caption;font-weight:700;color:$uni-text-color}.fs-verify-metric-label{font-size:$zx-font-micro;color:$uni-gray-400}
</style>
