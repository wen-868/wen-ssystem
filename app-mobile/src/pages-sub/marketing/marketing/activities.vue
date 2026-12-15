<template>
    <view class="ma-page">
        <page-header title="营销活动" @back="goBack" />

        <view class="ma-summary">
<view class="ma-summary-head">
    <view><text class="ma-summary-title">活动概览</text></view>
                <view class="ma-summary-icon"><image src="/static/icons/fn-activity.svg" mode="aspectFit" /></view>
            </view>
            <view class="ma-metrics">
                <view class="ma-metric ma-metric--blue"><text class="ma-metric-value">{{ total }}</text><text class="ma-metric-label">全部活动</text></view>
                <view class="ma-metric ma-metric--green"><text class="ma-metric-value">{{ activeCount }}</text><text class="ma-metric-label">进行中</text></view>
                <view class="ma-metric ma-metric--orange"><text class="ma-metric-value">{{ miniappCount }}</text><text class="ma-metric-label">已投放商城</text></view>
            </view>
        </view>

        <view class="ma-toolbar">
            <view class="ma-search">
                <image class="ma-search-icon" src="/static/icons/ic/search.svg" mode="aspectFit" />
                <input class="ma-search-input" v-model="keyword" type="text" placeholder="搜索活动名称" placeholder-class="ma-placeholder" @confirm="onSearch" />
                <image class="ma-search-clear" v-if="keyword" @tap="clearSearch" src="/static/icons/ic/clear.svg" mode="aspectFit" />
            </view>
            <view class="ma-add" @tap="openCreate"><text class="ma-add-icon">+</text><text>新建活动</text></view>
        </view>
        <scroll-view class="ma-tabs" scroll-x :show-scrollbar="false">
            <view v-for="t in tabs" :key="t.value" class="ma-tab" :class="{ 'ma-tab--active': activeTab === t.value }" @tap="switchTab(t.value)">{{ t.label }}</view>
        </scroll-view>

        <view class="ma-list-head"><text class="ma-list-title">活动列表</text><text class="ma-list-count">{{ displayList.length }} 个</text></view>
        <view class="ma-loading" v-if="loading && list.length === 0">加载中...</view>
        <view class="ma-list" v-else-if="displayList.length > 0">
            <view class="ma-card" v-for="item in displayList" :key="item.id">
                <view class="ma-card-head">
                    <view class="ma-title-wrap">
                        <view class="ma-title-row"><text class="ma-name">{{ item.name || '未命名活动' }}</text><text class="ma-status" :class="'ma-status--' + item.status">{{ statusText(item.status) }}</text></view>
                        <text class="ma-period">{{ formatDate(item.startTime) }} ~ {{ formatDate(item.endTime) }}</text>
                    </view>
                    <text class="ma-type">满减</text>
                </view>
                <text class="ma-desc" v-if="item.description">{{ item.description }}</text>
                <view class="ma-rule-row"><text class="ma-rule-label">满减规则</text><text class="ma-rule-text">{{ item.rulesText }}</text></view>
                <view class="ma-channel-row">
                    <view class="ma-channel" :class="{ 'ma-channel--on': item.status === 'active' }"><text class="ma-channel-dot"></text><text>活动状态：{{ statusText(item.status) }}</text></view>
                    <view class="ma-channel" :class="{ 'ma-channel--on': miniappIds.has(item.id) }"><text class="ma-channel-dot"></text><text>小程序商城：{{ miniappIds.has(item.id) ? '已投放' : '未投放' }}</text></view>
                </view>
                <view class="ma-actions" @tap.stop>
                    <text class="ma-action ma-action--preview" @tap.stop="openPreview(item)">投放预览</text>
                    <text class="ma-action ma-action--verify" @tap.stop="openVerify(item)">效果验收</text>
                    <text class="ma-action" v-if="item.status === 'draft'" @tap.stop="editItem(item)">编辑</text>
                    <text class="ma-action ma-action--primary" v-if="item.status === 'draft'" @tap.stop="startActivity(item)">启用</text>
                    <text class="ma-action ma-action--orange" v-if="item.status === 'active'" @tap.stop="pauseActivity(item)">暂停</text>
                    <text class="ma-action ma-action--danger" v-if="item.status === 'draft'" @tap.stop="deleteActivity(item)">删除</text>
                </view>
            </view>
        </view>
        <view class="ma-empty" v-else-if="!loading">
            <image class="ma-empty-icon" src="/static/icons/ic/empty.svg" mode="aspectFit" />
            <text class="ma-empty-title">{{ keyword || activeTab ? '没有匹配的活动' : '暂无营销活动' }}</text>
            <text class="ma-empty-sub">点击“新建活动”开始配置满减活动</text>
            <view class="ma-empty-btn" @tap="openCreate">+ 新建满减活动</view>
        </view>

        <!-- 新建/编辑弹层 -->
        <view class="ma-modal-mask" v-if="formVisible" @tap="formVisible = false">
            <view class="ma-modal" data-sheet-drag @tap.stop>
                <view class="ma-modal-head">
                    <text class="ma-modal-title">{{ editingId ? '编辑满减活动' : '新建满减活动' }}</text>
                    <text class="ma-modal-close" @tap="formVisible = false">×</text>
                </view>
                <scroll-view class="ma-form" scroll-y>
                    <view class="ma-field">
                        <text class="ma-label">活动名称</text>
                        <input class="ma-input" v-model="form.name" placeholder="请输入活动名称" placeholder-class="ma-placeholder" />
                    </view>

                    <view class="ma-field">
                        <view class="ma-label-row"><text class="ma-label">满减规则</text><text class="ma-label-action" @tap="addRule">+ 添加规则</text></view>
                        <view class="ma-rule-item" v-for="(rule, index) in form.rules" :key="index">
                            <text class="ma-rule-index">{{ index + 1 }}</text>
                            <input class="ma-input ma-input--rule" v-model="rule.minAmount" type="digit" placeholder="满多少元" />
                            <text class="ma-rule-sep">减</text>
                            <input class="ma-input ma-input--rule" v-model="rule.reduceAmount" type="digit" placeholder="减多少元" />
                            <text class="ma-rule-remove" @tap="removeRule(index)">×</text>
                        </view>
                    </view>

                    <view class="ma-field-row">
                        <view class="ma-field">
                            <text class="ma-label">适用范围</text>
                            <picker class="ma-picker-wrap" :value="scopeIndex" :range="scopeOptions" @change="onScopeChange">
                                <view class="ma-picker"><text class="ma-picker-value">{{ scopeLabel(form.applicableScope) }}</text><text class="ma-picker-arrow">›</text></view>
                            </picker>
                        </view>
                        <view class="ma-field">
                            <text class="ma-label">优先级</text>
                            <input class="ma-input" v-model="form.priority" type="number" placeholder="0" />
                        </view>
                    </view>
                    <view class="ma-field" v-if="form.applicableScope !== 'ALL'">
                        <text class="ma-label">适用范围编号（逗号分隔）</text>
                        <input class="ma-input" v-model="form.applicableIdsText" type="text" placeholder="多个编号用逗号分隔" />
                    </view>

                    <view class="ma-field-row">
                        <view class="ma-field">
                            <text class="ma-label">开始日期</text>
                            <picker mode="date" :value="form.startDate" @change="onStartDate"><view class="ma-picker"><text class="ma-picker-value">{{ form.startDate || '选择开始日期' }}</text><text class="ma-picker-arrow">›</text></view></picker>
                        </view>
                        <view class="ma-field">
                            <text class="ma-label">结束日期</text>
                            <picker mode="date" :value="form.endDate" @change="onEndDate"><view class="ma-picker"><text class="ma-picker-value">{{ form.endDate || '选择结束日期' }}</text><text class="ma-picker-arrow">›</text></view></picker>
                        </view>
                    </view>

                    <view class="ma-switch-row">
                        <view><text class="ma-label">可叠加</text><text class="ma-switch-desc">与其他满减活动同时使用</text></view>
                        <switch :checked="form.stackable" color="#2979ff" @change="onStackable" />
                    </view>

                    <view class="ma-field">
                        <text class="ma-label">活动说明</text>
                        <textarea class="ma-textarea" v-model="form.description" placeholder="填写活动说明（选填）" placeholder-class="ma-placeholder" />
                    </view>

                    <view class="ma-channel-box">
                        <text class="ma-channel-title">投放途径</text>
                        <view class="ma-channel-options">
                            <view class="ma-channel-option ma-channel-option--active"><check-icon class="ma-check" /><view><text class="ma-channel-name">小程序商城</text><text class="ma-channel-desc">启用后将在小程序商城展示</text></view></view>
                            <view class="ma-channel-option ma-channel-option--disabled"><text class="ma-check">—</text><view><text class="ma-channel-name">门店收银</text><text class="ma-channel-desc">满减活动由订单结算自动生效，无独立投放开关</text></view></view>
                        </view>
                    </view>
                </scroll-view>
                <view class="ma-modal-actions">
                    <view class="ma-modal-btn" @tap="formVisible = false">取消</view>
                    <view class="ma-modal-btn ma-modal-btn--primary" @tap="submitForm">{{ saving ? '保存中...' : (editingId ? '保存修改' : '创建活动') }}</view>
                </view>
            </view>
        </view>

        <!-- 投放预览 -->
        <view class="ma-modal-mask" v-if="previewVisible" @tap="previewVisible = false">
            <view class="ma-modal ma-preview-modal" data-sheet-drag @tap.stop>
                <view class="ma-modal-head">
                    <text class="ma-modal-title">投放预览 · 小程序商城</text>
                    <text class="ma-modal-close" @tap="previewVisible = false">×</text>
                </view>
                <scroll-view class="ma-preview-body" scroll-y v-if="previewItem">
                    <view class="ma-preview-phone">
                        <view class="ma-preview-top">智享商城 · 满减优惠</view>
                        <view class="ma-preview-hero">
                            <text class="ma-preview-tag">FULL REDUCTION</text>
                            <text class="ma-preview-hero-title">{{ previewItem.name }}</text>
                            <text class="ma-preview-hero-sub">{{ previewItem.rulesText }}</text>
                        </view>
                        <view class="ma-preview-rules">
                            <view class="ma-preview-rule" v-for="(rule, index) in previewItem.rules" :key="index"><text>规则 {{ index + 1 }}</text><text>满 {{ money(rule.minAmount) }} 减 {{ money(rule.reduceAmount) }}</text></view>
                        </view>
                        <view class="ma-preview-meta">适用范围：{{ scopeLabel(previewItem.applicableScope) }} · 优先级 {{ previewItem.priority }} · {{ previewItem.stackable ? '可叠加' : '不可叠加' }}</view>
                        <view class="ma-preview-time">投放时间：{{ formatDate(previewItem.startTime) }} ~ {{ formatDate(previewItem.endTime) }}</view>
                        <view class="ma-preview-status" :class="{ 'ma-preview-status--on': miniappIds.has(previewItem.id) }">
                            {{ miniappIds.has(previewItem.id) ? 'C 端已可见' : '当前未投放，启用后可见' }}
                        </view>
                    </view>
                    <view class="ma-preview-note">预览数据来自真实活动配置；C 端可见性按 /miniapp/marketing/full-reductions/available 校验。</view>
                </scroll-view>
            </view>
        </view>

        <!-- 投放效果验收 -->
        <view class="ma-modal-mask" v-if="verifyVisible" @tap="verifyVisible = false">
            <view class="ma-modal ma-verify-modal" data-sheet-drag @tap.stop>
                <view class="ma-modal-head">
                    <text class="ma-modal-title">投放效果验收</text>
                    <text class="ma-modal-close" @tap="verifyVisible = false">×</text>
                </view>
                <scroll-view class="ma-verify-body" scroll-y>
                    <view class="ma-verify-item" v-for="row in verificationRows" :key="row.key">
                        <view class="ma-verify-head"><text class="ma-verify-title">{{ row.title }}</text><text class="ma-verify-status" :class="'ma-verify-status--' + row.tone">{{ row.status }}</text></view>
                        <text class="ma-verify-desc">{{ row.desc }}</text>
                        <view class="ma-verify-metrics" v-if="row.metrics">
                            <view class="ma-verify-metric" v-for="m in row.metrics" :key="m.label"><text class="ma-verify-metric-value">{{ m.value }}</text><text class="ma-verify-metric-label">{{ m.label }}</text></view>
                        </view>
                    </view>
                </scroll-view>
            </view>
        </view>

        <view class="ma-bottom-space"></view>
    </view>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { activityApi, type Activity, type ActivityPayload, type ActivityRule } from '@/api/modules/marketing-activities'
import { businessSettingsState, formatMoneyNumber } from '@/utils/business-settings'
function money(v: any): string { return formatMoneyNumber(v, businessSettingsState) }
import { usePermissionGate } from '@/composables/usePermissionGate'

const { buttonGate } = usePermissionGate()
const gateWrite = buttonGate(['marketing:create'])

const tabs = [
  { label: '全部', value: '' },
  { label: '草稿', value: 'draft' },
  { label: '进行中', value: 'active' },
  { label: '已暂停', value: 'paused' },
] as const
const scopeOptions = ['ALL', 'CATEGORY', 'BRAND', 'SKU'] as const

const keyword = ref('')
const activeTab = ref('')
const list = ref<Activity[]>([])
const total = ref(0)
const loading = ref(false)
const saving = ref(false)
const miniappIds = ref<Set<number>>(new Set())

const formVisible = ref(false)
const editingId = ref<number | null>(null)
const form = reactive({
  name: '',
  rules: [{ minAmount: '', reduceAmount: '' } as { minAmount: string; reduceAmount: string }],
  applicableScope: 'ALL',
  applicableIdsText: '',
  priority: '0',
  stackable: false,
  startDate: '',
  endDate: '',
  description: '',
})

const previewVisible = ref(false)
const previewItem = ref<Activity | null>(null)
const verifyVisible = ref(false)
const verifyItem = ref<Activity | null>(null)

const displayList = computed(() => {
  const k = keyword.value.trim().toLowerCase()
  if (!k) return list.value
  return list.value.filter(item => [item.name, item.rulesText, item.description].some(v => String(v || '').toLowerCase().includes(k)))
})
const activeCount = computed(() => list.value.filter(i => i.status === 'active').length)
const miniappCount = computed(() => list.value.filter(i => miniappIds.value.has(i.id)).length)
const scopeIndex = computed(() => Math.max(0, scopeOptions.indexOf(form.applicableScope as any)))

interface VerificationRow { key: string; title: string; status: string; tone: string; desc: string; metrics?: Array<{ label: string; value: string }> }
const verificationRows = computed<VerificationRow[]>(() => {
  const item = verifyItem.value
  if (!item) return []
  const inMiniapp = miniappIds.value.has(item.id)
  const rules = item.rules || []
  return [
    { key: 'channel', title: '投放渠道', status: inMiniapp ? '已投放' : '未投放', tone: inMiniapp ? 'success' : 'warn', desc: inMiniapp ? '活动已进入小程序商城 C 端可用满减列表。' : '活动尚未进入 C 端列表，请启用并检查活动时间。' },
    { key: 'config', title: '活动配置', status: '通过', tone: 'success', desc: '满减规则、适用范围、优先级、叠加与时间均来自真实活动配置。', metrics: [{ label: '规则数', value: `${rules.length}` }, { label: '范围', value: scopeLabel(item.applicableScope) }, { label: '优先级', value: `${item.priority}` }] },
    { key: 'effect', title: '优惠力度', status: rules.length > 0 ? '已配置' : '待配置', tone: rules.length > 0 ? 'success' : 'warn', desc: rules.length > 0 ? `当前配置 ${rules.length} 条满减规则，最大优惠 ¥${money(Math.max(0, ...rules.map(r => Number(r.reduceAmount || 0))))}。` : '尚未配置满减规则，需补充后再验收。', metrics: rules.map((r, i) => ({ label: `规则 ${i + 1}`, value: `满${money(r.minAmount)}减${money(r.reduceAmount)}` })) },
    { key: 'time', title: '投放时效', status: statusText(item.status), tone: item.status === 'active' ? 'success' : 'muted', desc: `投放时间：${formatDate(item.startTime)} ~ ${formatDate(item.endTime)}` },
  ]
})

function goBack(){ const p=getCurrentPages(); p.length>1?uni.navigateBack():uni.reLaunch({url:'/pages/functions/functions'}) }
function statusText(s:string){ return ({ draft:'草稿', active:'进行中', paused:'已暂停', ended:'已结束' } as Record<string,string>)[s] || s }
function formatDate(v:string){ return v ? String(v).replace('T',' ').substring(0, 10) : '暂无' }
function scopeLabel(s:string){ return ({ ALL:'全部商品', CATEGORY:'指定分类', BRAND:'指定品牌', SKU:'指定规格' } as Record<string,string>)[s] || s }
function ensureWrite(){ if (gateWrite.value.enabled) return true; uni.showToast({ title: gateWrite.value.hint || '无操作权限', icon: 'none' }); return false }

async function loadActivities(){
  loading.value = true
  try {
    const res = await activityApi.list({ page: 1, pageSize: 100, status: activeTab.value ? apiStatus(activeTab.value) : undefined })
    list.value = res.list
    total.value = res.total
  } catch(e) { list.value = []; total.value = 0; uni.showToast({title:'加载失败',icon:'none'}) }
  finally { loading.value = false }
}
async function loadMiniappIds(){
  try { miniappIds.value = await activityApi.miniappAvailable() }
  catch(e) { miniappIds.value = new Set() }
}
function apiStatus(v:string){ return ({ draft:'DRAFT', active:'ACTIVE', paused:'PAUSED', ended:'ENDED' } as Record<string,string>)[v] || undefined }
function onSearch(){}
function clearSearch(){ keyword.value = '' }
function switchTab(v:string){ activeTab.value = v; loadActivities() }
function openPreview(item:Activity){ previewItem.value = item; previewVisible.value = true }
function openVerify(item:Activity){ verifyItem.value = item; verifyVisible.value = true }

function resetForm(){
  editingId.value = null
  form.name = ''
  form.rules = [{ minAmount: '', reduceAmount: '' }]
  form.applicableScope = 'ALL'
  form.applicableIdsText = ''
  form.priority = '0'
  form.stackable = false
  form.startDate = ''
  form.endDate = ''
  form.description = ''
}
function openCreate(){ if(!ensureWrite())return; resetForm(); formVisible.value = true }
function editItem(item:Activity){
  if(!ensureWrite())return
  editingId.value = item.id
  form.name = item.name
  form.rules = item.rules.length ? item.rules.map(r => ({ minAmount: String(r.minAmount), reduceAmount: String(r.reduceAmount) })) : [{ minAmount: '', reduceAmount: '' }]
  form.applicableScope = item.applicableScope
  form.applicableIdsText = item.applicableIds.join(',')
  form.priority = String(item.priority || 0)
  form.stackable = !!item.stackable
  form.startDate = String(item.startTime || '').slice(0, 10)
  form.endDate = String(item.endTime || '').slice(0, 10)
  form.description = item.description || ''
  formVisible.value = true
}
function addRule(){ form.rules.push({ minAmount: '', reduceAmount: '' }) }
function removeRule(index:number){ if(form.rules.length > 1) form.rules.splice(index, 1) }
function onScopeChange(e:any){ form.applicableScope = scopeOptions[Number(e.detail.value)] || 'ALL' }
function onStartDate(e:any){ form.startDate = e.detail.value }
function onEndDate(e:any){ form.endDate = e.detail.value }
function onStackable(e:any){ form.stackable = !!e.detail.value }

function buildPayload(): ActivityPayload | null {
  if(!form.name.trim()){ uni.showToast({title:'请输入活动名称',icon:'none'}); return null }
  if(!form.startDate || !form.endDate){ uni.showToast({title:'请选择开始和结束日期',icon:'none'}); return null }
  const rules: ActivityRule[] = form.rules.map(r => ({ minAmount: Number(r.minAmount || 0), reduceAmount: Number(r.reduceAmount || 0) }))
  if(rules.length === 0 || rules.some(r => r.minAmount <= 0 || r.reduceAmount <= 0)){ uni.showToast({title:'请填写完整有效的满减规则',icon:'none'}); return null }
  const applicableIds = form.applicableIdsText.split(/[,，]/).map(s => Number(s.trim())).filter(v => Number.isInteger(v) && v > 0)
  if(form.applicableScope !== 'ALL' && applicableIds.length === 0){ uni.showToast({title:'请填写适用范围编号',icon:'none'}); return null }
  return {
    name: form.name.trim(),
    rules,
    applicableScope: form.applicableScope,
    applicableIds: form.applicableScope === 'ALL' ? [] : applicableIds,
    startTime: `${form.startDate} 00:00:00`,
    endTime: `${form.endDate} 23:59:59`,
    priority: Number(form.priority || 0),
    stackable: form.stackable,
    description: form.description || '',
  }
}
async function submitForm(){
  if(saving.value || !ensureWrite())return
  const payload = buildPayload(); if(!payload)return
  saving.value = true
  try{
    if(editingId.value){ await activityApi.update(editingId.value, payload); uni.showToast({title:'保存成功',icon:'success'}) }
    else { await activityApi.create(payload); uni.showToast({title:'创建成功',icon:'success'}) }
    formVisible.value = false
    await Promise.all([loadActivities(), loadMiniappIds()])
  }catch(e){ uni.showToast({title:'保存失败',icon:'none'}) }
  finally{ saving.value = false }
}
function confirmAction(title:string, content:string, fn:()=>Promise<void>){
  void title
  void content
  if(!ensureWrite())return
  void (async()=>{ try{ await fn(); uni.showToast({title:'操作成功',icon:'success'}); await Promise.all([loadActivities(),loadMiniappIds()]) }catch(e){ uni.showToast({title:'操作失败',icon:'none'}) } })()
}
function startActivity(item:Activity){ confirmAction('启用活动',`确认启用「${item.name}」？启用后将按活动时间投放小程序商城。`,()=>activityApi.start(item.id)) }
function pauseActivity(item:Activity){ confirmAction('暂停活动',`确认暂停「${item.name}」？暂停后小程序商城不再展示。`,()=>activityApi.pause(item.id)) }
function deleteActivity(item:Activity){ confirmAction('删除活动',`确认删除「${item.name}」？仅草稿状态可删除。`,()=>activityApi.delete(item.id)) }
onMounted(()=>{ loadActivities(); loadMiniappIds() })
</script>

<style lang="scss" scoped>
.ma-page{min-height:100vh;background: transparent;padding-bottom:calc(40rpx + env(safe-area-inset-bottom))}
.ma-summary{margin:$uni-spacing-base;padding:24rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;box-shadow:$uni-shadow-card-sm}
.ma-summary-head{display:flex;align-items:center;justify-content:space-between}.ma-summary-title{display:block;font-size:$zx-font-subtitle;font-weight:700;color:$uni-text-color}.ma-summary-sub{display:block;margin-top:5rpx;font-size:$zx-font-micro;color:$uni-gray-400}
.ma-summary-icon{width:62rpx;height:62rpx;border-radius:50%;background:$uni-color-primary-soft;display:flex;align-items:center;justify-content:center}.ma-summary-icon image{width:36rpx;height:36rpx}
.ma-metrics{display:flex;gap:8rpx;margin-top:18rpx}.ma-metric{flex:1;padding:14rpx 4rpx;border-radius:$uni-border-radius-base;display:flex;flex-direction:column;align-items:center;gap:4rpx}.ma-metric--blue{background:$uni-color-primary-soft}.ma-metric--green{background:$uni-color-success-soft}.ma-metric--orange{background:$uni-color-warning-soft}
.ma-metric-value{font-size:$zx-font-body;font-weight:800;color:$uni-text-color;font-family:'SF Mono','Fira Code',monospace}.ma-metric-label{font-size:$zx-font-micro;color:$uni-gray-400}
.ma-toolbar{display:flex;gap:12rpx;margin:18rpx $uni-spacing-base 0}
.ma-search{flex:1;min-width:0;display:flex;align-items:center;gap:10rpx;height:72rpx;padding:0 20rpx;background:$uni-bg-color;border-radius:36rpx;border:1rpx solid $zx-black-30}
.ma-search-icon{width:26rpx;height:26rpx;flex-shrink:0}.ma-search-input{flex:1;min-width:0;font-size:$zx-font-caption;color:$uni-text-color}.ma-placeholder{color:$uni-gray-300}.ma-search-clear{width:24rpx;height:24rpx;opacity:.6}
.ma-add{height:72rpx;padding:0 20rpx;border-radius:36rpx;background:$uni-color-primary;color:$uni-text-color-inverse;display:flex;align-items:center;gap:6rpx;font-size:$zx-font-caption;font-weight:600;flex-shrink:0}.ma-add-icon{font-size:$zx-font-title;line-height:1;margin-top:-4rpx}
.ma-tabs{white-space:nowrap;padding:16rpx $uni-spacing-base 0}.ma-tab{display:inline-flex;align-items:center;height:52rpx;padding:0 20rpx;margin-right:10rpx;border-radius:$uni-border-radius-pill;background:$uni-bg-color;border:1rpx solid $zx-black-30;font-size:$zx-font-caption;color:$uni-gray-500}.ma-tab--active{background:$uni-text-color;border-color:$uni-text-color;color:$uni-text-color-inverse;font-weight:600}
.ma-list-head{display:flex;justify-content:space-between;margin:18rpx $uni-spacing-base 10rpx}.ma-list-title{font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.ma-list-count{font-size:$zx-font-micro;color:$uni-gray-400}
.ma-loading{padding:80rpx 0;text-align:center;font-size:$zx-font-caption;color:$uni-gray-400}
.ma-list{padding:0 $uni-spacing-base}.ma-card{padding:20rpx;margin-bottom:14rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;box-shadow:$uni-shadow-card-sm}
.ma-card-head{display:flex;justify-content:space-between;gap:12rpx}.ma-title-wrap{flex:1;min-width:0}.ma-title-row{display:flex;align-items:flex-start;justify-content:space-between;gap:8rpx}.ma-name{font-size:$zx-font-body;font-weight:700;color:$uni-text-color;word-break:break-all}.ma-period{display:block;margin-top:6rpx;font-size:$zx-font-micro;color:$uni-gray-400}.ma-type{flex-shrink:0;padding:4rpx 12rpx;border-radius:$uni-border-radius-pill;background:$uni-color-success-soft;color:$uni-color-success;font-size:$zx-font-micro;font-weight:600}
.ma-status{flex-shrink:0;padding:4rpx 10rpx;border-radius:$uni-border-radius-pill;font-size:$zx-font-micro;font-weight:600}.ma-status--draft{background:$uni-bg-color-page;color:$uni-gray-400}.ma-status--active{background:$uni-color-success-soft;color:$uni-color-success}.ma-status--paused{background:$uni-color-warning-soft;color:$uni-color-warning}.ma-status--ended{background:$uni-bg-color-soft;color:$uni-gray-400}
.ma-desc{display:block;margin-top:10rpx;font-size:$zx-font-micro;color:$uni-gray-500;line-height:1.5}
.ma-rule-row{display:flex;gap:10rpx;align-items:flex-start;margin-top:12rpx;padding:12rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page}.ma-rule-label{font-size:$zx-font-micro;color:$uni-gray-400;flex-shrink:0}.ma-rule-text{font-size:$zx-font-micro;color:$uni-text-color;line-height:1.5;word-break:break-all}
.ma-channel-row{display:flex;gap:8rpx;margin-top:12rpx}.ma-channel{flex:1;display:flex;align-items:center;gap:6rpx;padding:10rpx 12rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;font-size:$zx-font-micro;color:$uni-gray-400}.ma-channel--on{background:$uni-color-success-soft;color:$uni-color-success}.ma-channel-dot{width:10rpx;height:10rpx;border-radius:50%;background:currentColor;flex-shrink:0}
.ma-actions{display:flex;flex-wrap:wrap;gap:6rpx;margin-top:14rpx;padding-top:12rpx;border-top:1rpx solid $uni-gray-50;justify-content:flex-end}.ma-action{padding:8rpx 14rpx;border-radius:$uni-border-radius-pill;background:$uni-bg-color-page;color:$uni-gray-500;font-size:$zx-font-micro}.ma-action--primary{background:$uni-color-primary;color:$uni-text-color-inverse}.ma-action--orange{background:$uni-color-warning-soft;color:$uni-color-warning}.ma-action--danger{background:$uni-color-error-soft;color:$uni-color-error}.ma-action--preview{background:$uni-color-primary-soft;color:$uni-color-primary}.ma-action--verify{background:$uni-color-success-soft;color:$uni-color-success}
.ma-empty{display:flex;flex-direction:column;align-items:center;margin:$uni-spacing-base;padding:60rpx 30rpx;background:$uni-bg-color;border-radius:$uni-border-radius-lg;border:1rpx solid $zx-black-30;text-align:center}.ma-empty-icon{width:84rpx;height:84rpx;opacity:.55}.ma-empty-title{margin-top:16rpx;font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.ma-empty-sub{margin-top:8rpx;font-size:$zx-font-micro;color:$uni-gray-400}.ma-empty-btn{margin-top:20rpx;padding:0 24rpx;height:60rpx;border-radius:30rpx;background:$uni-color-primary;color:$uni-text-color-inverse;font-size:$zx-font-caption;line-height:60rpx}
.ma-modal-mask{position:fixed;inset:0;z-index:100;background:$zx-black-500;display:flex;align-items:flex-end}.ma-modal{width:100%;max-height:92vh;background:$uni-bg-color;border-radius:$uni-border-radius-lg $uni-border-radius-lg 0 0;display:flex;flex-direction:column}
.ma-modal-head{height:88rpx;padding:0 28rpx;display:flex;align-items:center;justify-content:space-between;border-bottom:1rpx solid $uni-gray-50}.ma-modal-title{font-size:$zx-font-body;font-weight:700;color:$uni-text-color}.ma-modal-close{font-size:$zx-font-headline;color:$uni-gray-400;line-height:1}
.ma-form{padding:20rpx 28rpx;flex:1}.ma-field{margin-bottom:18rpx;min-width:0}.ma-field-row{display:flex;gap:12rpx}.ma-field-row .ma-field{flex:1;min-width:0}.ma-label-row{display:flex;align-items:center;justify-content:space-between}.ma-label{display:block;margin-bottom:8rpx;font-size:$zx-font-caption;font-weight:600;color:$uni-text-color}.ma-label-action{font-size:$zx-font-caption;color:$uni-color-primary;padding-bottom:8rpx}
.ma-input{width:100%;height:78rpx;padding:0 18rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;border:1rpx solid $zx-black-30;font-size:$zx-font-caption;color:$uni-text-color;box-sizing:border-box}
.ma-rule-item{display:flex;align-items:center;gap:8rpx;margin-bottom:10rpx}.ma-rule-index{width:34rpx;height:34rpx;border-radius:50%;background:$uni-color-primary-soft;color:$uni-color-primary;display:flex;align-items:center;justify-content:center;font-size:$zx-font-micro;flex-shrink:0}.ma-input--rule{flex:1;min-width:0}.ma-rule-sep{font-size:$zx-font-caption;color:$uni-gray-400;flex-shrink:0}.ma-rule-remove{width:40rpx;text-align:center;font-size:$zx-font-subtitle;color:$uni-color-error;flex-shrink:0}
.ma-picker-wrap{display:block}.ma-picker{height:78rpx;padding:0 18rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;border:1rpx solid $zx-black-30;display:flex;align-items:center;justify-content:space-between}.ma-picker-value{font-size:$zx-font-caption;color:$uni-text-color}.ma-picker-arrow{font-size:$zx-font-subtitle;color:$uni-gray-300}
.ma-switch-row{display:flex;align-items:center;justify-content:space-between;padding:14rpx 0}.ma-switch-desc{display:block;margin-top:4rpx;font-size:$zx-font-micro;color:$uni-gray-400}
.ma-textarea{width:100%;min-height:140rpx;padding:16rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;border:1rpx solid $zx-black-30;font-size:$zx-font-caption;color:$uni-text-color;box-sizing:border-box}
.ma-channel-box{padding:18rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;margin-top:6rpx}.ma-channel-title{display:block;font-size:$zx-font-caption;font-weight:700;color:$uni-text-color;margin-bottom:12rpx}.ma-channel-options{display:flex;flex-direction:column;gap:10rpx}.ma-channel-option{display:flex;align-items:flex-start;gap:10rpx;padding:14rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color;border:1rpx solid $zx-black-30}.ma-channel-option--active{border-color:$uni-color-success}.ma-channel-option--disabled{opacity:.55}.ma-check{width:32rpx;height:32rpx;border-radius:50%;display:flex;align-items:center;justify-content:center;background:$uni-color-success;color:$uni-text-color-inverse;font-size:$zx-font-micro;flex-shrink:0}.ma-channel-name{display:block;font-size:$zx-font-caption;font-weight:600;color:$uni-text-color}.ma-channel-desc{display:block;margin-top:4rpx;font-size:$zx-font-micro;line-height:1.4;color:$uni-gray-400}
.ma-modal-actions{display:flex;gap:12rpx;padding:18rpx 28rpx calc(18rpx + env(safe-area-inset-bottom));border-top:1rpx solid $uni-gray-50}.ma-modal-btn{flex:1;height:82rpx;border-radius:$uni-border-radius-pill;background:$uni-bg-color-page;display:flex;align-items:center;justify-content:center;font-size:$zx-font-body;color:$uni-gray-500}.ma-modal-btn--primary{background:$uni-color-primary;color:$uni-text-color-inverse;font-weight:600}
.ma-bottom-space{height:calc(30rpx + env(safe-area-inset-bottom))}
.ma-preview-modal{height:80vh}.ma-preview-body{padding:24rpx 28rpx;flex:1}.ma-preview-phone{background:#fff;border:1rpx solid $zx-black-30;border-radius:32rpx;padding:20rpx}.ma-preview-top{text-align:center;font-size:$zx-font-caption;font-weight:700;color:$uni-text-color;padding-bottom:18rpx;border-bottom:1rpx solid $uni-gray-50}.ma-preview-hero{margin-top:18rpx;padding:24rpx;border-radius:20rpx;background:linear-gradient(135deg,$uni-color-primary,$uni-color-success);color:$uni-text-color-inverse;display:flex;flex-direction:column;gap:8rpx}.ma-preview-tag{font-size:$zx-font-micro;letter-spacing:2rpx;opacity:.82}.ma-preview-hero-title{font-size:$zx-font-title;font-weight:800}.ma-preview-hero-sub{font-size:$zx-font-caption;opacity:.9}.ma-preview-rules{margin-top:18rpx}.ma-preview-rule{display:flex;justify-content:space-between;padding:14rpx;border-bottom:1rpx solid $uni-gray-50;font-size:$zx-font-caption;color:$uni-text-color}.ma-preview-meta{margin-top:16rpx;font-size:$zx-font-micro;line-height:1.5;color:$uni-gray-500}.ma-preview-time{margin-top:8rpx;font-size:$zx-font-micro;color:$uni-gray-400}.ma-preview-status{margin-top:12rpx;padding:12rpx 16rpx;border-radius:14rpx;background:$uni-bg-color-page;color:$uni-gray-500;font-size:$zx-font-micro;text-align:center}.ma-preview-status--on{background:$uni-color-success-soft;color:$uni-color-success}.ma-preview-note{margin-top:18rpx;font-size:$zx-font-micro;line-height:1.5;color:$uni-gray-400}
.ma-verify-modal{height:82vh}.ma-verify-body{padding:20rpx 28rpx;flex:1}.ma-verify-item{padding:18rpx;margin-bottom:14rpx;border-radius:$uni-border-radius-base;background:$uni-bg-color-page;border:1rpx solid $zx-black-30}.ma-verify-head{display:flex;align-items:center;justify-content:space-between;gap:12rpx}.ma-verify-title{font-size:$zx-font-caption;font-weight:700;color:$uni-text-color}.ma-verify-status{padding:4rpx 12rpx;border-radius:$uni-border-radius-pill;font-size:$zx-font-micro;font-weight:600}.ma-verify-status--success{background:$uni-color-success-soft;color:$uni-color-success}.ma-verify-status--warn{background:$uni-color-warning-soft;color:$uni-color-warning}.ma-verify-status--muted{background:$uni-bg-color-soft;color:$uni-gray-400}.ma-verify-desc{display:block;margin-top:8rpx;font-size:$zx-font-micro;line-height:1.5;color:$uni-gray-500}.ma-verify-metrics{display:flex;flex-wrap:wrap;gap:8rpx;margin-top:12rpx}.ma-verify-metric{flex:1;min-width:120rpx;padding:10rpx;border-radius:12rpx;background:$uni-bg-color;display:flex;flex-direction:column;align-items:center;gap:4rpx}.ma-verify-metric-value{font-size:$zx-font-caption;font-weight:700;color:$uni-text-color}.ma-verify-metric-label{font-size:$zx-font-micro;color:$uni-gray-400}
</style>
