<template>
    <scroll-view
        class="home-page"
        :scroll-y="!isSorting"
        :refresher-enabled="!isSorting"
        :refresher-triggered="refresherTriggered"
        @refresherrefresh="onRefresh"
        @touchmove="onPageTouchMove"
    >
        <!-- 顶部标题栏（与子页面统一：page-header 组件，主 tab 页无返回键） -->
        <page-header title="首页" :show-back="false" />
        <view class="home-state" v-if="homeLoading">
            <text class="home-state-text">加载中…</text>
        </view>
        <view class="home-state home-state--error" v-else-if="homeLoadError">
            <text class="home-state-text">{{ homeErrorText }}</text>
            <text class="home-state-retry" @tap="retryHome">重试</text>
        </view>
        <!-- 搜索栏（扫码/消息两入口，40px 热区） -->
        <view class="search-bar" @tap="navigateTo('/pages/products/products')">
            <image class="search-bar-icon" src="/static/icons/sc-search.svg" mode="aspectFit" />
            <text class="search-bar-placeholder">搜索商品/订单/客户</text>
            <view class="search-actions">
                <view class="icon-btn" @tap.stop="onScan">
                    <image class="icon-btn-img" src="/static/icons/hd-scan.svg" mode="aspectFit" />
                </view>
                <view class="icon-btn" @tap.stop="navigateTo('/pages/notifications/notifications')">
                    <image class="icon-btn-img" src="/static/icons/hd-bell.svg" mode="aspectFit" />
                    <view class="icon-btn-dot" v-if="unreadCount > 0"></view>
                </view>
            </view>
        </view>

        <view class="home-sections">
            <!-- 数据卡（今日营业额 / 今日订单 + 环比） -->
            <view
                class="home-data"
                :class="{ 'home-card--dragging': isDragging('data') }"
                :style="{ order: cardOrder('data') }"
                data-card-key="data"
                @touchstart="onCardTouchStart('data', $event)"
                @mousedown="onCardMouseDown('data', $event)"
                @touchmove="onCardTouchMove($event)"
                @touchend="onCardTouchEnd"
                @touchcancel="onCardTouchEnd"
            >
                <view class="home-data-top">
                    <view class="home-data-item home-data-item--main">
                        <text class="home-data-label">今日营业额</text>
                        <animated-number class="home-data-val" :value="stats.todaySales" prefix="¥" />
                        <view class="home-data-trend up">
                            <text class="trend-arrow">▲</text>
                            <text class="trend-text">{{ stats.todaySales > 0 ? '实时' : '—' }}</text>
                        </view>
                    </view>
                    <view class="home-data-item home-data-item--sub">
                        <text class="home-data-label">今日订单</text>
                        <animated-number class="home-data-val" :value="stats.todayOrders" />
                        <view class="home-data-trend up">
                            <text class="trend-arrow">▲</text>
                            <text class="trend-text">{{ stats.todayOrders }}单</text>
                        </view>
                    </view>
                </view>
                <view class="home-data-div"></view>
                <view class="home-data-bot">
                    <view class="db-item">
                        <text class="db-label">本月营业额</text>
                        <animated-number class="db-val" :value="stats.monthSales" prefix="¥" compact />
                    </view>
                    <view class="db-item">
                        <text class="db-label">本月订单</text>
                        <animated-number class="db-val" :value="stats.monthOrders" />
                    </view>
                    <view class="db-item">
                        <text class="db-label">本月毛利</text>
                        <animated-number class="db-val" :value="stats.monthProfit" prefix="¥" compact />
                    </view>
                </view>
            </view>

            <!-- 订单进度四宫格（原稿：四色 tint 卡片，无查看全部） -->
            <view
                class="home-progress"
                :class="{ 'home-card--dragging': isDragging('progress') }"
                :style="{ order: cardOrder('progress') }"
                data-card-key="progress"
                @touchstart="onCardTouchStart('progress', $event)"
                @mousedown="onCardMouseDown('progress', $event)"
                @touchmove="onCardTouchMove($event)"
                @touchend="onCardTouchEnd"
                @touchcancel="onCardTouchEnd"
            >
                <view class="section-head">
                    <view class="section-title-wrap">
                        <view class="title-bar-line"></view>
                        <text class="section-title">订单进度</text>
                    </view>
                    <text class="hp-unfinished-more" @tap="navigateTo('/pages/orders/orders')">查看全部 ›</text>
                </view>
                <view class="hp-row">
                    <view class="hp-item hp-item--warning" @tap="navigateTo('/pages/orders/orders')">
                        <text class="hp-num">{{ stats.pendingDelivery }}</text>
                        <text class="hp-label">待配送</text>
                    </view>
                    <view class="hp-item hp-item--primary" @tap="navigateTo('/pages/orders/orders')">
                        <text class="hp-num">{{ stats.pendingPickup }}</text>
                        <text class="hp-label">待取货</text>
                    </view>
                    <view class="hp-item hp-item--purple" @tap="navigateTo('/pages/orders/orders')">
                        <text class="hp-num">{{ stats.pendingPayment }}</text>
                        <text class="hp-label">待收款</text>
                    </view>
                    <view class="hp-item hp-item--success" @tap="navigateTo('/pages/orders/orders')">
                        <text class="hp-num">{{ stats.completedToday }}</text>
                        <text class="hp-label">已完成</text>
                    </view>
                </view>
                <view class="hp-unfinished">
                    <view class="ho-empty" v-if="recentOrders.length === 0">
                        <text class="ho-empty-text">暂无未完成订单</text>
                        <text class="ho-empty-link" @tap="navigateTo('/pages/orders/orders')">去单据管理 ›</text>
                    </view>
                    <view class="ho-list">
                        <view class="ho-card" v-for="order in recentOrders" :key="order.orderNo" @tap="navigateTo(order.actionPath)">
                            <view class="ho-card-head">
                                <view class="ho-info">
                                    <view class="ho-name">
                                        {{ order.customerName }}
                                        <text class="ho-channel">{{ order.channel }}</text>
                                    </view>
                                    <view class="ho-meta">{{ order.orderNo }} · {{ order.time }}</view>
                                </view>
                                <view class="ho-summary">
                                    <text class="ho-summary-amount">¥{{ formatFull(order.amount) }}</text>
                                    <text class="ho-summary-goods">货 {{ order.goodsText }}</text>
                                </view>
                            </view>
                            <view class="ho-progress-row">
                                <view class="ho-steps">
                                    <view
                                        class="ho-step"
                                        v-for="(step, idx) in order.steps"
                                        :key="step"
                                        :class="{ 'ho-step--done': idx < order.stage, 'ho-step--current': idx === order.stage }"
                                    >
                                        <view
                                            class="ho-step-dot"
                                            :class="{ 'ho-step-dot--done': idx < order.stage, 'ho-step-dot--current': idx === order.stage }"
                                        >
                                            <check-icon v-if="idx < order.stage" class="ho-step-check" />
                                        </view>
                                        <text class="ho-step-label">{{ step }}</text>
                                    </view>
                                </view>
                                <view class="ho-process-btn" @tap.stop="navigateTo(order.actionPath)">去处理 ›</view>
                            </view>
                        </view>
                    </view>
                </view>
            </view>

            <!-- 今日待办（原稿：色点 + 计数行，真实数据：订单状态 + 库存预警） -->
            <view
                class="home-todos"
                :class="{ 'home-card--dragging': isDragging('todos') }"
                :style="{ order: cardOrder('todos') }"
                data-card-key="todos"
                @touchstart="onCardTouchStart('todos', $event)"
                @mousedown="onCardMouseDown('todos', $event)"
                @touchmove="onCardTouchMove($event)"
                @touchend="onCardTouchEnd"
                @touchcancel="onCardTouchEnd"
            >
                <view class="section-head">
                    <view class="section-title-wrap">
                        <view class="title-bar-line"></view>
                        <text class="section-title">今日待办</text>
                    </view>
                    <text class="todo-count">{{ todoTotal }}项需处理</text>
                </view>
                <view class="todo-list" v-if="todoCards.length > 0">
                    <view
                        class="todo-row"
                        v-for="card in visibleTodoCards"
                        :key="card.key"
                        @tap="openTodo(card)"
                    >
                        <view class="todo-dot" :style="{ background: card.color }"></view>
                        <view class="todo-row-info">
                            <text class="todo-row-title">{{ card.title }}</text>
                            <text class="todo-row-desc">{{ card.desc }}</text>
                        </view>
                        <text class="todo-card-badge" :style="{ color: card.color, background: card.soft }">{{ card.badge }}</text>
                    </view>
                </view>
                <view class="todo-empty" v-else>
                    <text class="todo-empty-text">今日暂无待办事项</text>
                </view>
                <view class="todo-more" v-if="todoCards.length > visibleTodoCards.length" @tap="openAllTodos">
                    查看剩余 {{ todoCards.length - visibleTodoCards.length }} 项待办 ›
                </view>
            </view>

            <!-- 7 日趋势 -->
            <view
                class="home-chart"
                :class="{ 'home-card--dragging': isDragging('chart') }"
                :style="{ order: cardOrder('chart') }"
                data-card-key="chart"
                @touchstart="onCardTouchStart('chart', $event)"
                @mousedown="onCardMouseDown('chart', $event)"
                @touchmove="onCardTouchMove($event)"
                @touchend="onCardTouchEnd"
                @touchcancel="onCardTouchEnd"
            >
                <view class="section-head">
                    <view class="section-title-wrap">
                        <view class="title-bar-line"></view>
                        <text class="section-title">7日趋势</text>
                    </view>
                    <text class="chart-daily" v-if="trendList.length > 0">日均 ¥{{ formatFull(averageDaily) }}</text>
                </view>
                <view class="chart-wrap" v-if="trendList.length > 0">
                    <!-- 原稿 drawChart：平滑贝塞尔折线 + 渐变面积 + 三条网格线 + 均值虚线 + 末点脉冲 -->
                    <!-- #ifdef H5 -->
                    <svg class="chart-svg" viewBox="0 0 340 140" preserveAspectRatio="none">
                        <defs>
                            <linearGradient id="chartArea" x1="0" y1="0" x2="0" y2="1">
                                <stop offset="0%" :stop-color="COLOR_PRIMARY" stop-opacity="0.15" />
                                <stop offset="50%" :stop-color="COLOR_PRIMARY" stop-opacity="0.05" />
                                <stop offset="100%" :stop-color="COLOR_PRIMARY" stop-opacity="0" />
                            </linearGradient>
                        </defs>
                        <line v-for="(gy, i) in chartMeta.gridYs" :key="'g' + i" x1="10" :y1="gy" x2="330" :y2="gy" :stroke="COLOR_BLACK_03" stroke-width="1" />
                        <line x1="10" :y1="chartMeta.avgY" x2="330" :y2="chartMeta.avgY" :stroke="COLOR_PRIMARY" stroke-width="0.8" stroke-dasharray="4,4" opacity="0.15" />
                        <text :x="330" :y="chartMeta.avgY - 5" text-anchor="end" font-size="11" font-weight="600" :fill="COLOR_PRIMARY" opacity="0.55">均 {{ formatCn(averageDaily) }}</text>
                        <path :d="chartMeta.area" fill="url(#chartArea)" />
                        <path :d="chartMeta.line" fill="none" :stroke="COLOR_PRIMARY" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round" />
                        <circle v-for="(p, i) in chartMeta.dots" :key="'d' + i" :cx="p.x" :cy="p.y" :r="p.r" :fill="COLOR_WHITE" :stroke="COLOR_PRIMARY" stroke-width="2" />
                        <circle :cx="chartMeta.lastDot.x" :cy="chartMeta.lastDot.y" r="10" :fill="COLOR_PRIMARY" opacity="0.06" class="chart-pulse" />
                        <text :x="chartMeta.lastDot.x" :y="chartMeta.lastDot.y - 12" text-anchor="middle" :fill="COLOR_PRIMARY" font-size="10" font-weight="700">{{ formatCn(chartMeta.lastVal) }}</text>
                    </svg>
                    <!-- #endif -->
                    <!-- #ifndef H5 -->
                    <!-- App/小程序端模板不支持内联 SVG，用 canvas 2d 绘制同款趋势图 -->
                    <canvas id="trendCanvas" type="2d" class="chart-canvas"></canvas>
                    <!-- #endif -->
                </view>
                <view class="chart-labels" v-if="trendList.length > 0">
                    <text class="chart-label" v-for="item in trendList" :key="item.date">{{ item.date }}</text>
                </view>
                <view class="chart-empty" v-else>
                    <text class="chart-empty-text">暂无趋势数据</text>
                </view>
            </view>
        </view>

        <view class="home-bottom-space"></view>
        <app-tab-bar :current="'home'" />
    </scroll-view>
</template>

<script setup lang="ts">
import { scanCode } from '@/native/scan'
import { findProductByBarcode } from '@/utils/barcode-lookup'
import { ref, computed, onMounted, watch, nextTick } from 'vue'
import { dashboardApi, type SalesTrend } from '@/api/modules/dashboard'
import { ordersApi, storeSaleBillsApi, type OrderInfo } from '@/api/modules/orders'
import { notificationsApi, type NotificationItem } from '@/api/modules/notifications'
import { reportsApi } from '@/api/modules/reports'
import { inventoryApi, type InventoryAlert } from '@/api/modules/inventory'
import { salesApi } from '@/api/modules/sales'
import { productsApi } from '@/api/modules/products'
import AppTabBar from '@/components/app-tab-bar.vue'
import { AnimatedNumber } from '@/motion'
import { businessSettingsState, formatMoneyNumber, loadBusinessSettings } from '@/utils/business-settings'
import { COLOR_PRIMARY, COLOR_WHITE, COLOR_BLACK_03 } from '@/constants/colors'
import { useLongPressSort } from '@/composables/useLongPressSort'
import { buildTodoRows, type TodoRow } from '@/utils/todo-events'

// 长按卡片直接拖动排序，松手自动保存；不增加独立设置入口
const {
  isSorting,
  cardOrder,
  isDragging,
  onCardTouchStart,
  onCardTouchMove,
  onCardTouchEnd,
  onCardMouseDown,
  onPageTouchMove,
} = useLongPressSort('home')

interface DashboardData {
  todaySales: number
  todayOrders: number
  monthSales: number
  monthOrders: number
  monthProfit: number
  customerCount: number
  pendingDelivery: number
  pendingPickup: number
  pendingPayment: number
  completedToday: number
}

interface HomeOrder {
  orderNo: string
  customerName: string
  channel: string
  time: string
  amount: number
  currentStep: string
  steps: string[]
  stage: number
  paymentLabel: string
  goodsText: string
  createdAt: string
  actionLabel: string
  actionPath: string
}

const stats = ref<DashboardData>({
  todaySales: 0,
  todayOrders: 0,
  monthSales: 0,
  monthOrders: 0,
  monthProfit: 0,
  customerCount: 0,
  pendingDelivery: 0,
  pendingPickup: 0,
  pendingPayment: 0,
  completedToday: 0
})

const alertItems = ref<InventoryAlert[]>([])
const recentOrders = ref<HomeOrder[]>([])
const notificationItems = ref<NotificationItem[]>([])
const trendList = ref<SalesTrend[]>([])
const refresherTriggered = ref(false)
const unreadCount = ref(0)
const homeLoading = ref(false)
const homeLoadError = ref('')
const homeErrorText = computed(() => {
  const msg = String(homeLoadError.value || '')
  if (/403|无权限|权限不足/i.test(msg)) return '无权限查看经营数据，请联系管理员授权'
  if (/超时|timeout/i.test(msg)) return '加载超时，请检查网络后重试'
  return msg || '加载失败，请重试'
})
function retryHome() {
  void loadData()
}


const todoCards = computed<TodoRow[]>(() => buildTodoRows({
  alerts: alertItems.value,
  orders: recentOrders.value,
  notifications: notificationItems.value,
}))

const todoTotal = computed(() => todoCards.value.length)
const visibleTodoCards = computed(() => todoCards.value.slice(0, 10))

function openTodo(card: TodoRow) {
  navigateTo(card.path)
}

function openAllTodos() {
  navigateTo('/pages/todos/todos')
}

const averageDaily = computed(() => {
  if (trendList.value.length === 0) return 0
  const sum = trendList.value.reduce((acc, item) => acc + item.amount, 0)
  return sum / trendList.value.length
})

const maxTrendAmount = computed(() => {
  if (trendList.value.length === 0) return 1
  return Math.max(...trendList.value.map((item) => item.amount), 1)
})

/** 原稿 drawChart 的 SVG 几何：平滑贝塞尔折线 + 面积 + 均线 + 网格 */
const chartMeta = computed(() => {
  const data = trendList.value.map((t) => t.amount)
  const n = data.length
  const w = 340
  const h = 140
  const pad = { t: 20, b: 20, l: 10, r: 10 }
  const uw = w - pad.l - pad.r
  const uh = h - pad.t - pad.b
  const empty = { line: '', area: '', avgY: h - pad.b, gridYs: [] as number[], dots: [] as Array<{ x: number; y: number; r: number }>, lastDot: { x: 0, y: 0 }, lastVal: 0 }
  if (n < 2) return empty
  const min = Math.min(...data) * 0.88
  const max = Math.max(...data) * 1.06
  const range = max - min || 1
  const pts = data.map((v, i) => ({
    x: pad.l + (i / (n - 1)) * uw,
    y: pad.t + uh - ((v - min) / range) * uh
  }))
  let line = `M${pts[0].x.toFixed(1)},${pts[0].y.toFixed(1)}`
  for (let i = 0; i < n - 1; i++) {
    const p0 = pts[Math.max(0, i - 1)]
    const p1 = pts[i]
    const p2 = pts[i + 1]
    const p3 = pts[Math.min(n - 1, i + 2)]
    const c1x = p1.x + (p2.x - p0.x) / 6
    const c1y = p1.y + (p2.y - p0.y) / 6
    const c2x = p2.x - (p3.x - p1.x) / 6
    const c2y = p2.y - (p3.y - p1.y) / 6
    line += ` C${c1x.toFixed(1)},${c1y.toFixed(1)} ${c2x.toFixed(1)},${c2y.toFixed(1)} ${p2.x.toFixed(1)},${p2.y.toFixed(1)}`
  }
  const area = `${line} L${pts[n - 1].x.toFixed(1)},${h - pad.b} L${pts[0].x.toFixed(1)},${h - pad.b} Z`
  const avg = data.reduce((a, b) => a + b, 0) / n
  const avgY = pad.t + uh - ((avg - min) / range) * uh
  const gridYs = [0, 1, 2].map((g) => pad.t + (uh / 3) * g)
  const dots = pts.slice(0, -1).map((p, i) => ({ x: +p.x.toFixed(1), y: +p.y.toFixed(1), r: i === 0 ? 3 : 3 }))
  return {
    line,
    area,
    avgY: +avgY.toFixed(1),
    gridYs: gridYs.map((y) => +y.toFixed(1)),
    dots,
    lastDot: { x: +pts[n - 1].x.toFixed(1), y: +pts[n - 1].y.toFixed(1) },
    lastVal: data[n - 1]
  }
})

/** 金额展示：按全局价格小数位设置 */
function formatFull(amount: number): string {
  return formatMoneyNumber(amount, businessSettingsState)
}

// #ifndef H5
/** App/小程序端：模板内联 SVG 不渲染，用 canvas 2d 绘制同款 7 日趋势图 */
function drawTrendChart() {
  const data = trendList.value.map((t) => t.amount)
  if (data.length < 2) return
  uni.createSelectorQuery()
    .select('#trendCanvas')
    .fields({ node: true, size: true }, (res: any) => {
      if (!res || !res.node) return
      const canvas: any = res.node
      const dpr: number = (uni.getSystemInfoSync().pixelRatio as number) || 2
      canvas.width = res.width * dpr
      canvas.height = res.height * dpr
      const ctx = canvas.getContext('2d')
      if (!ctx) return
      ctx.scale(dpr, dpr)
      renderTrendChart(ctx, res.width, res.height, data)
    })
    .exec()
}

function renderTrendChart(ctx: any, w: number, h: number, data: number[]) {
  const pad = { t: 20, b: 20, l: 10, r: 10 }
  const uw = w - pad.l - pad.r
  const uh = h - pad.t - pad.b
  const max = Math.max(...data) * 1.06
  const min = Math.min(...data) * 0.88
  const range = max - min || 1
  const n = data.length
  const px = (i: number) => pad.l + (uw * i) / (n - 1)
  const py = (v: number) => pad.t + uh - ((v - min) / range) * uh
  // 网格（三条）
  ctx.strokeStyle = 'rgba(0,0,0,0.08)'
  ctx.lineWidth = 1
  for (let g = 0; g < 3; g++) {
    const y = pad.t + (uh / 3) * g
    ctx.beginPath()
    ctx.moveTo(pad.l, y)
    ctx.lineTo(w - pad.r, y)
    ctx.stroke()
  }
  // 渐变面积（用固定透明度近似 SVG 渐变）
  const pts = data.map((v, i) => [px(i), py(v)] as [number, number])
  ctx.beginPath()
  ctx.moveTo(pts[0][0], h - pad.b)
  pts.forEach((p) => ctx.lineTo(p[0], p[1]))
  ctx.lineTo(pts[n - 1][0], h - pad.b)
  ctx.closePath()
  ctx.fillStyle = 'rgba(37,99,235,0.10)'
  ctx.fill()
  // 折线
  ctx.beginPath()
  pts.forEach((p, i) => (i === 0 ? ctx.moveTo(p[0], p[1]) : ctx.lineTo(p[0], p[1])))
  ctx.strokeStyle = COLOR_PRIMARY
  ctx.lineWidth = 2.5
  ctx.lineJoin = 'round'
  ctx.lineCap = 'round'
  ctx.stroke()
  // 均值虚线
  const avg = data.reduce((a, b) => a + b, 0) / n
  ctx.setLineDash([4, 4])
  ctx.beginPath()
  ctx.moveTo(pad.l, py(avg))
  ctx.lineTo(w - pad.r, py(avg))
  ctx.strokeStyle = 'rgba(37,99,235,0.35)'
  ctx.lineWidth = 1
  ctx.stroke()
  ctx.setLineDash([])
  // 数据点（白底蓝边圆点）
  pts.forEach((p) => {
    ctx.beginPath()
    ctx.arc(p[0], p[1], 3.5, 0, Math.PI * 2)
    ctx.fillStyle = COLOR_WHITE
    ctx.fill()
    ctx.strokeStyle = COLOR_PRIMARY
    ctx.lineWidth = 2
    ctx.stroke()
  })
  // 末点数值标签
  ctx.fillStyle = COLOR_PRIMARY
  ctx.font = 'bold 11px sans-serif'
  ctx.textAlign = 'center'
  ctx.fillText(formatCn(data[n - 1]), pts[n - 1][0], Math.max(pts[n - 1][1] - 10, 12))
}

watch(trendList, () => {
  nextTick(() => setTimeout(drawTrendChart, 80))
})
// #endif

/** 中文缩写金额：≥1万用「万」（图表数值标签，spec13 一致性） */
function formatCn(amount: number): string {
  const v = amount || 0
  return v >= 10000
    ? formatMoneyNumber(v / 10000, businessSettingsState) + '万'
    : formatMoneyNumber(v, businessSettingsState)
}

function barHeight(amount: number): string {
  const ratio = maxTrendAmount.value > 0 ? amount / maxTrendAmount.value : 0
  const height = Math.max(8, Math.round(ratio * 120))
  return height + 'rpx'
}
void barHeight


function retailCurrentStep(status: string): string {
  const key = String(status || '').toUpperCase()
  if (key === 'PENDING_PAYMENT' || key === 'UNPAID') return '付款'
  if (key === 'PENDING' || key === 'ACCEPTED') return '接单'
  if (key === 'DELIVERING') return '配送'
  return '完成'
}

function retailStage(status: string): number {
  const key = String(status || '').toUpperCase()
  if (key === 'PENDING_PAYMENT' || key === 'UNPAID') return 0
  if (key === 'PENDING' || key === 'ACCEPTED') return 1
  if (key === 'DELIVERING') return 2
  return 3
}

function customerTypeChannel(customerType?: string | null): string {
  const key = String(customerType || '').toUpperCase()
  if (key === 'WHOLESALE') return '门店批发'
  if (key === 'RETAIL') return '门店零售'
  return '—'
}

function retailPaymentLabel(status: string): string {
  const key = String(status || '').toUpperCase()
  return key === 'COMPLETED' || key === 'PAID' ? '已收款' : '待收款'
}


function retailGoodsText(order: any): string {
  const qty = Array.isArray(order.items)
    ? order.items.reduce((sum: number, item: any) => sum + Number(item.quantity ?? 0), 0)
    : 0
  const count = qty || Number(order.itemCount ?? 0)
  return count > 0 ? `${count} 件` : '—'
}

function retailActionLabel(status: string): string {
  return retailCurrentStep(status)
}



function navigateTo(url: string) {
  uni.navigateTo({ url })
}

/** 搜索栏扫码入口：扫条码 → 按条码查商品 → 进商品详情（与商品页扫码逻辑一致） */
async function onScan() {
  try {
    const result = await scanCode()
    const code = result?.code
    if (!code) return
    uni.showLoading({ title: '查询商品...' })
    const matched = await findProductByBarcode(code)
    uni.hideLoading()
    if (matched) {
      // QODER-26：商品列表是 SKU 粒度（matched.id = SKU 行主键），详情接口只认 SPU 主键
      if (matched.spuId > 0) {
        uni.navigateTo({ url: `/pages/products/product-detail?id=${matched.spuId}` })
      } else {
        uni.showToast({ title: '该商品信息不完整，暂时无法打开详情', icon: 'none' })
      }
    } else {
      uni.showToast({ title: '未找到该条码商品', icon: 'none' })
    }
  } catch (err) {
    uni.hideLoading()
    uni.showToast({ title: (err as Error)?.message || '扫码失败', icon: 'none' })
  }
}

function formatOrderTime(createdAt?: string): string {
  if (!createdAt) return ''
  const date = new Date(createdAt)
  if (Number.isNaN(date.getTime())) return createdAt.slice(5, 16)
  const hh = String(date.getHours()).padStart(2, '0')
  const mm = String(date.getMinutes()).padStart(2, '0')
  return `${hh}:${mm}`
}

/** 趋势日期格式化为 M/D（设计稿 chart-labels：1/10、1/11…） */
function formatTrendDate(d: string): string {
  if (!d) return ''
  const m = d.match(/(\d{4})-(\d{2})-(\d{2})/)
  if (m) return `${Number(m[2])}/${Number(m[3])}`
  return d
}

async function loadData() {
  homeLoading.value = true
  homeLoadError.value = ''
  try {
    const [statsData, trendData, orderResult, saleBillResult, noticeResult, summaryResult, alertResult] = await Promise.all([
      dashboardApi.getStats(),
      dashboardApi.getSalesTrend(7),
      ordersApi.list({ page: 1, pageSize: 20 }).catch(() => null),
      storeSaleBillsApi.list({ page: 1, pageSize: 20 }).catch(() => null),
      notificationsApi.list({ page: 1, pageSize: 50 }).catch(() => null),
      reportsApi.getSalesSummary().catch(() => null),
      inventoryApi.alerts().catch(() => [] as never[])
    ])
    const notices = noticeResult?.list ?? []
    notificationItems.value = notices.filter((item) => item.type !== 'system')
    unreadCount.value = notices.filter((item) => item.type === 'system' && !item.read).length
    alertItems.value = Array.isArray(alertResult) ? (alertResult as InventoryAlert[]) : []
    const s = statsData as any
    stats.value = {
      todaySales: s.todaySales || 0,
      todayOrders: s.todayOrders || 0,
      monthSales: s.monthSales || s.monthTotal || 0,
      monthOrders: s.monthOrders || 0,
      monthProfit: s.monthProfit || s.monthGrossProfit || 0,
      customerCount: summaryResult?.customerCount || 0,
      pendingDelivery: s.pendingDelivery || s.toDeliver || 0,
      pendingPickup: s.pendingPickup || s.toPickup || 0,
      pendingPayment: s.pendingPayment || s.toCollect || 0,
      completedToday: s.completedToday || 0
    }
    // 取最近 7 天（接口按日期升序返回；补零后恒为 7 条，slice(-7) 防上游多返回丢掉今天）
    trendList.value = trendData.slice(-7).map((t) => ({ ...t, date: formatTrendDate(t.date) }))
    // 最新订单：即时零售未完成订单 + 门店销售单未完成订单，一并按时间倒序展示
    const retailDone = new Set(['COMPLETED', 'CANCELLED', 'REFUNDED', 'CLOSED'])
    const retailOrders = ((orderResult?.list ?? []) as OrderInfo[])
      .filter((o) => !retailDone.has(String(o.status || '').toUpperCase()))
      .map((o) => ({
        orderNo: o.orderNo || '',
        customerName: o.customerName || '客户',
        channel: o.channel || '—',
        time: formatOrderTime(o.createdAt || o.createTime),
        amount: Number(o.totalAmount ?? o.receivableAmount ?? 0),
        currentStep: retailCurrentStep(o.status || ''),
        steps: ['付款', '接单', '配送', '完成'],
        stage: retailStage(o.status || ''),
        paymentLabel: retailPaymentLabel(o.status || ''),
        goodsText: retailGoodsText(o),
        createdAt: String(o.createdAt || o.createTime || ''),
        actionLabel: retailActionLabel(o.status || ''),
        actionPath: `/pages/orders/order-detail?orderNo=${encodeURIComponent(o.orderNo || '')}`,
      }))

    const billDone = new Set(['PAID', 'COMPLETED', 'CANCELLED', 'REFUNDED', 'VOIDED'])
    const saleOrders = (saleBillResult?.list ?? [])
      .filter((b) => !billDone.has(String(b.status || '').toUpperCase()))
      .map((b) => {
        const key = String(b.status || '').toUpperCase()
        return {
          orderNo: b.billNo || '',
          customerName: b.partyName || '客户',
          channel: customerTypeChannel(b.customerType),
          time: formatOrderTime(b.createdAt),
          amount: Number(b.amount ?? 0),
          currentStep: '收款',
          steps: ['开单', '拣货录入', '配送', '收款'],
          stage: 3,
          paymentLabel: '待收款',
          goodsText: Number(b.itemCount ?? 0) > 0 ? `${b.itemCount} 种` : '—',
          createdAt: String(b.createdAt || ''),
          actionLabel: '收款',
          actionPath: `/pages-sub/order/sales/sale-detail?billNo=${encodeURIComponent(b.billNo || '')}&action=collect`,
        }
      })

    // 列表接口未带 itemCount 时，按销售单详情补算货品件数（只补首页会展示的前 8 条）
    await Promise.all(saleOrders.filter((order) => order.goodsText === '—').slice(0, 8).map(async (order) => {
      try {
        const detail = await salesApi.detail(order.orderNo)
        const items = Array.isArray(detail.items) ? detail.items : []
        const qty = items.reduce((sum, item: any) => sum + Number(item.quantity ?? item.totalBottleQty ?? 0), 0)
        if (qty > 0) order.goodsText = `${qty} 件`
        else if (items.length > 0) order.goodsText = `${items.length} 种`
      } catch { /* 详情获取失败保留 — */ }
    }))

    recentOrders.value = [...saleOrders, ...retailOrders]
      .sort((a, b) => String(b.createdAt).localeCompare(String(a.createdAt)))
      .slice(0, 10)
  } catch (err) {
    console.error('加载首页数据失败:', err)
    homeLoadError.value = (err as Error)?.message || '加载失败，请重试'
  } finally {
    homeLoading.value = false
  }
}

// 下拉刷新并发防护：refresh 触发期间再次下拉/切换可能叠加 loadData，
// 造成重复请求与 refresher 状态错乱
let refreshing = false
async function onRefresh() {
  if (refreshing) return
  refreshing = true
  refresherTriggered.value = true
  try {
    await loadData()
  } finally {
    refreshing = false
    refresherTriggered.value = false
  }
}

onMounted(() => {
  void loadBusinessSettings()
  loadData()
})
</script>

<style lang="scss" scoped>
.home-bottom-space {
  height: calc(176rpx + env(safe-area-inset-bottom));
}

.home-page {
  /* scroll-view 必须固定高度：无高度时 App 端页面级滚动与 refresher 冲突，
     表现为"滑下去就滑不上来"（下拉刷新手势锁死滚动）。
     安全区由内部 page-header 自带的 padding-top 承接，这里不能重复加 */
  height: 100vh;
  /* 首页底布由全局 uni-page-body 统一提供，这里不再单独铺色 */
  background: transparent;
  padding-bottom: env(safe-area-inset-bottom);
  box-sizing: border-box;
}

/* 隐藏 H5 滚动条（原稿 ::-webkit-scrollbar display:none，含 uni-scroll-view 内层容器） */
.home-page ::-webkit-scrollbar,
.home-page .uni-scroll-view ::-webkit-scrollbar,
uni-scroll-view ::-webkit-scrollbar {
  display: none;
  width: 0;
  height: 0;
}

/* 搜索栏 */
.search-bar {
  margin: 20rpx 28rpx 0;
  height: 84rpx;
  background: $uni-bg-color;
  border: 1rpx solid $zx-black-60;
  border-radius: $uni-border-radius-pill;
  display: flex;
  align-items: center;
  padding: 0 32rpx;
  gap: 20rpx;
  box-shadow: 0 2rpx 8rpx $zx-black-30;
}

.search-bar-icon {
  width: 34rpx;
  height: 34rpx;
  flex-shrink: 0;
}

.search-bar-placeholder {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-body;
  color: $uni-gray-500;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

/* 三入口图标按钮：视觉 36rpx，热区 72rpx（spec12 触摸目标） */
.search-actions {
  display: flex;
  align-items: center;
  gap: 4rpx;
}

/* 三入口图标按钮：视觉 36rpx，热区 80rpx=40px（原稿 icon-btn） */
.icon-btn {
  width: 80rpx;
  height: 80rpx;
  margin: -10rpx 0;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: 50%;
  position: relative;
  transition: transform 0.15s ease;
}

.icon-btn:active {
  transform: scale(0.88);
}

.icon-btn-img {
  width: 36rpx;
  height: 36rpx;
}

.icon-btn-dot {
  position: absolute;
  top: 8rpx;
  right: 8rpx;
  width: 14rpx;
  height: 14rpx;
  border-radius: 50%;
  background: $uni-color-error;
  border: 3rpx solid $uni-bg-color;
}

/* 卡片排序容器：顺序由全局卡片排列设置驱动 */
.home-sections {
  display: flex;
  flex-direction: column;
}

/* 长按进入拖动时的卡片反馈 */
.home-card--dragging {
  position: relative;
  z-index: 2;
  outline: 2rpx solid $uni-color-primary;
  outline-offset: -2rpx;
  transform: scale(0.985);
  opacity: 0.94;
}

/* 数据卡 */
.home-data {
  margin: $uni-spacing-lg $uni-spacing-base 0;
  background: $zx-blue-50;
  border-radius: $zx-card-radius;
  padding: $zx-card-padding;
  position: relative;
  overflow: hidden;
  box-shadow: 0 8rpx 32rpx $zx-primary-60, 0 2rpx 6rpx $zx-black-40;
  border: 1rpx solid $zx-primary-80;
}

.home-data-top {
  display: flex;
  gap: 0;
}

.home-data-item {
  flex: 1;
}

/* 设计稿 v1.2：营业额占 2/3，订单占 1/3 居中 */
.home-data-item--main {
  flex: 1;
  text-align: center;
}

.home-data-item--sub {
  flex: 1;
  text-align: center;
}

.home-data-item--main .home-data-trend {
  justify-content: center;
  padding-left: 0;
}

.home-data-item--sub .home-data-trend {
  justify-content: center;
}

.home-data-label {
  font-size: $zx-font-caption;
  color: $uni-gray-500;
  font-weight: 500;
  letter-spacing: 1rpx;
  display: flex;
  align-items: center;
  gap: $uni-spacing-sm;
}

/* 原稿：标签前置 14×1px 蓝色短横线 */
.home-data-label::before {
  content: '';
  width: 28rpx;
  height: 2rpx;
  border-radius: 2rpx;
  background: $zx-primary-200;
  flex-shrink: 0;
}

.home-data-item--main .home-data-label {
  justify-content: center;
  padding-left: 0;
}

.home-data-item--main .home-data-val {
  padding-left: 0;
}

.home-data-item--main .home-data-trend {
  padding-left: 0;
}

.home-data-item--sub .home-data-label {
  justify-content: center;
}

.home-data-val {
  display: block;
  font-size: $zx-font-display;
  font-weight: 800;
  margin-top: 6rpx;
  color: $uni-color-primary;
  line-height: 1.1;
  letter-spacing: -1rpx;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.home-data-trend {
  display: flex;
  align-items: center;
  gap: $uni-spacing-xs;
  margin-top: 4rpx;
}

.home-data-trend.up {
  color: $zx-success-text;
}

.home-data-trend.up .trend-text {
  color: $zx-success-text;
}

.trend-arrow {
  font-size: $zx-font-micro;
}

.trend-text {
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.home-data-div {
  height: 1rpx;
  background: $uni-color-primary-soft;
  margin: 24rpx 0 16rpx;
}

/* 原稿主项错落缩进：val 缩 5px、trend 缩 33px */
.home-data-item--main .home-data-val {
  padding-left: 0;
}

.home-data-item--main .home-data-trend {
  padding-left: 0;
}

.home-data-bot {
  display: flex;
}

/* 三项居中 + 渐变竖分隔线（原稿：db-item 全部 text-align:center） */
.db-item {
  flex: 1;
  text-align: center;
  position: relative;
}

.db-item:not(:last-child)::after {
  content: '';
  position: absolute;
  right: 0;
  top: 12rpx;
  bottom: 12rpx;
  width: 1rpx;
  background: linear-gradient(180deg, transparent, $zx-primary-80, transparent);
}

.db-label {
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.db-val {
  display: block;
  font-size: $zx-font-subtitle;
  font-weight: 800;
  margin-top: 6rpx;
  color: $uni-color-primary;
  letter-spacing: -0.6rpx;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

/* 通用区块 */
.section-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 0;
  margin-bottom: $uni-spacing-lg;
}

.section-title-wrap {
  display: flex;
  align-items: center;
  gap: $uni-spacing-sm;
}

.title-bar-line {
  width: 8rpx;
  height: 32rpx;
  border-radius: 4rpx;
  background: $uni-color-primary;
}

.section-title {
  font-size: $zx-font-subtitle;
  font-weight: 600;
  color: $uni-text-color;
  letter-spacing: -0.5rpx;
  line-height: 1.3;
}

.section-more {
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

/* 订单进度（原稿：白色卡片包裹标题 + 四色 tint 宫格） */
.home-progress {
  margin: $uni-spacing-lg $uni-spacing-base 0;
  background: $zx-card-bg;
  border-radius: $zx-card-radius;
  padding: $zx-card-padding;
  min-height: $zx-card-min-height;
  box-sizing: border-box;
  box-shadow: $zx-card-shadow;
  border: 1rpx solid $zx-card-border;
}

.home-progress .section-head {
  margin-bottom: $zx-card-section-gap;
}

.hp-row {
  display: grid;
  grid-template-columns: repeat(4, 1fr);
  gap: 10rpx;
}

.hp-item {
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 16rpx 8rpx;
  border-radius: $uni-border-radius-base;
  background: $zx-black-15;
  border: 1rpx solid $zx-black-30;
}

.hp-item:active {
  transform: scale(0.95);
}

.hp-item--warning {
  background: $zx-warning2-40;
  border-color: $zx-warning2-80;
}

.hp-item--primary {
  background: $zx-primary-30;
  border-color: $zx-primary-60;
}

.hp-item--purple {
  background: $zx-violet2-30;
  border-color: $zx-violet2-60;
}

.hp-item--success {
  background: $zx-success2-30;
  border-color: $zx-success2-60;
}

.hp-ico {
  width: 56rpx;
  height: 56rpx;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  margin-bottom: $uni-spacing-sm;
}

.hp-ico--orange { background: $zx-warning2-100; }
.hp-ico--blue { background: $zx-primary-80; }
.hp-ico--purple { background: $zx-violet2-80; }
.hp-ico--green { background: $zx-success-chip-bg; }

.hp-ico-img {
  width: 28rpx;
  height: 28rpx;
}

.hp-item--warning .hp-num { color: $uni-color-warning; }
.hp-item--primary .hp-num { color: $uni-color-primary; }
.hp-item--purple .hp-num { color: $zx-violet-600; }
.hp-item--success .hp-num { color: $uni-color-success; }

.hp-num {
  font-size: $zx-font-title;
  font-weight: $zx-info-weight;
  line-height: 1;
  font-family: 'SF Mono', 'Fira Code', monospace;
  letter-spacing: -0.6rpx;
}

.hp-label {
  font-size: $zx-info-label-font;
  color: $uni-gray-500;
  margin-top: 6rpx;
  font-weight: $zx-info-weight;
}


.hp-unfinished {
  margin-top: 18rpx;
  padding-top: 16rpx;
  border-top: 1rpx solid $uni-gray-50;
}

.hp-unfinished-more {
  font-size: $zx-font-caption;
  color: $uni-color-primary;
}

/* 最新订单（原稿尺寸：name 13px / meta 11px mono / amount 15px mono） */
.home-state {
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

.home-state-text {
  flex: 1;
  font-size: $zx-font-caption;
  color: $uni-text-color-grey;
  line-height: 1.4;
}

.home-state-retry {
  flex-shrink: 0;
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-color-primary;
}

.ho-empty {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
  padding: 16rpx 0;
}

.ho-empty-text {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.ho-empty-link {
  font-size: $zx-font-caption;
  color: $uni-color-primary;
}

.ho-list {
  display: flex;
  flex-direction: column;
  gap: 12rpx;
}

.ho-card {
  min-width: 0;
  display: flex;
  flex-direction: column;
  margin-left: -18rpx;
  margin-right: -18rpx;
  padding: 16rpx 18rpx;
  border-radius: $uni-border-radius-base;
  background: $uni-bg-color-page;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
}

.ho-card:active {
  opacity: 0.8;
}

.ho-card-head {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 16rpx;
}

.ho-info {
  flex: 1;
  min-width: 0;
  padding-left: $zx-card-padding;
}

.ho-right {
  flex-shrink: 0;
  display: flex;
  flex-direction: column;
  align-items: flex-end;
  gap: 6rpx;
}

.ho-name {
  font-size: $zx-info-name-font;
  font-weight: $zx-info-weight;
  color: $uni-text-color;
  line-height: 1.35;
  word-break: break-all;
}

.ho-channel {
  display: inline-block;
  font-size: $zx-list-desc-font;
  color: $uni-gray-600;
  background: $uni-bg-color-grey;
  padding: 1rpx 6rpx;
  border-radius: 6rpx;
  margin-left: 4rpx;
  font-weight: $zx-info-weight;
  vertical-align: middle;
}


.ho-meta {
  margin-top: 6rpx;
  font-size: $zx-list-desc-font;
  color: $uni-gray-400;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  font-family: 'SF Mono', 'Fira Code', monospace;
}

.ho-amount {
  margin-top: 0;
  font-size: $zx-font-body;
  font-weight: 800;
  color: $uni-text-color;
  font-family: 'SF Mono', 'Fira Code', monospace;
  letter-spacing: -0.6rpx;
}

.ho-summary {
  flex-shrink: 0;
  display: flex;
  flex-direction: row;
  align-items: center;
  gap: 10rpx;
}

.ho-summary-amount {
  font-size: $zx-card-label-font;
  font-weight: $zx-info-weight;
  color: $uni-text-color;
  font-family: 'SF Mono', 'Fira Code', monospace;
  letter-spacing: -0.4rpx;
}

.ho-summary-goods {
  font-size: $zx-info-label-font;
  color: $uni-gray-500;
  white-space: nowrap;
}

.ho-progress-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
  margin-top: 10rpx;
  padding-top: 10rpx;
  border-top: 1rpx solid $uni-gray-50;
}

.ho-steps {
  width: 58%;
  display: flex;
  align-items: flex-start;
}

.ho-step {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6rpx;
  position: relative;
}

.ho-step:not(:last-child)::after {
  content: '';
  position: absolute;
  top: 13rpx;
  left: calc(50% + 16rpx);
  width: calc(100% - 32rpx);
  height: 3rpx;
  background: $uni-gray-200;
}

.ho-step--done:not(:last-child)::after {
  background: $uni-color-success;
}

.ho-step-dot {
  width: 28rpx;
  height: 28rpx;
  border-radius: 50%;
  border: 3rpx solid $uni-gray-200;
  background: $uni-bg-color;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.ho-step-dot--done {
  background: $uni-color-success;
  border-color: $uni-color-success;
}

.ho-step-dot--current {
  border-color: $uni-color-primary;
  background: $uni-color-primary;
  animation: zxProgressBreathe var(--zx-motion-progress-breathe, 1600ms) var(--zx-ease-inout, ease-in-out) infinite;
  will-change: transform, opacity, box-shadow;
}

.ho-step-check {
  --zx-check-x: 0em;
  --zx-check-y: -0.177em;
  font-size: $zx-font-micro;
  line-height: 1;
  color: #fff;
  font-weight: $zx-info-weight;
}

.ho-process-btn {
  flex-shrink: 0;
  padding: 5rpx 16rpx;
  border-radius: $uni-border-radius-pill;
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-size: $zx-card-label-font;
  font-weight: $zx-info-weight;
}

.ho-step-label {
  max-width: none;
  font-size: $zx-list-desc-font;
  line-height: 1.2;
  color: $uni-gray-500;
  white-space: nowrap;
  overflow: visible;
  text-overflow: clip;
}

.ho-step--done .ho-step-label {
  color: $uni-color-success;
}

.ho-step--current .ho-step-label {
  color: $uni-color-primary;
  font-weight: $zx-info-weight;
  animation: zxProgressLabelBreathe var(--zx-motion-progress-breathe, 1600ms) var(--zx-ease-inout, ease-in-out) infinite;
}


.badge {
  display: inline-flex;
  align-items: center;
  padding: 4rpx 16rpx;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-font-caption;
  font-weight: 600;
  margin-top: 8rpx;
}

/* 徽章文字加深至 4.5:1 对比度（spec12） */
.badge-green { background: $uni-color-success-soft; color: $zx-success-text; }
.badge-orange { background: $uni-color-warning-soft; color: $zx-amber-700; }
.badge-red { background: $uni-color-error-soft; color: $zx-red-700; }
.badge-gray { background: $uni-border-color-light; color: $zx-ant-gray-500; }

/* 7 日趋势（原稿：SVG 平滑折线 + 底部日期行） */
.home-chart {
  margin: $uni-spacing-lg $uni-spacing-base 0;
  background: $zx-card-bg;
  border-radius: $zx-card-radius;
  padding: $zx-card-padding;
  min-height: $zx-card-min-height;
  box-sizing: border-box;
  box-shadow: $zx-card-shadow;
  border: 1rpx solid $zx-card-border;
}

.home-chart .section-head {
  margin-bottom: $zx-card-section-gap;
}

.chart-daily {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.chart-wrap {
  height: 300rpx;
}

.chart-svg {
  width: 100%;
  height: 100%;
  overflow: visible;
}

/* App/小程序 canvas 趋势图，与 SVG 版同尺寸 */
.chart-canvas {
  width: 100%;
  height: 100%;
}

/* 末点脉冲光圈（原稿 animate r 10→16）；App 端关闭以消除持续重绘卡顿 */
.chart-pulse {
  /* #ifndef APP-PLUS */
  animation: zxChartPulse 2.5s ease-in-out infinite;
  /* #endif */
  transform-box: fill-box;
  transform-origin: center;
}

.chart-labels {
  display: flex;
  justify-content: space-between;
  margin-top: $uni-spacing-md;
  padding: 0 4rpx;
}

.chart-label {
  font-size: $zx-font-caption;
  color: $uni-gray-500;
  font-weight: 500;
}

.chart-empty {
  height: 220rpx;
  display: flex;
  align-items: center;
  justify-content: center;
}

.chart-empty-text {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

/* 待办提醒（原稿：左侧 3px 蓝色竖线卡片） */
.home-todos {
  margin: $uni-spacing-lg $uni-spacing-base 0;
  background: $zx-card-bg;
  border-radius: $zx-card-radius;
  padding: $zx-card-padding;
  min-height: $zx-card-min-height;
  box-sizing: border-box;
  box-shadow: $zx-card-shadow;
  border: 1rpx solid $zx-card-border;
}

.home-todos .section-head {
  margin-bottom: $zx-card-section-gap;
}

.todo-count {
  font-size: $zx-font-caption;
  color: $uni-gray-500;
  font-weight: 400;
}

.todo-list {
  display: flex;
  flex-direction: column;
}

.todo-empty {
  padding: 44rpx 4rpx 28rpx;
  display: flex;
  align-items: center;
  justify-content: center;
}

.todo-empty-text {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.todo-row {
  display: flex;
  align-items: center;
  gap: 12rpx;
  padding: 22rpx 0;
  border-bottom: 1rpx dashed $uni-gray-100;
}

.todo-row:last-child {
  border-bottom: none;
}

.todo-dot {
  width: 12rpx;
  height: 12rpx;
  border-radius: 50%;
  flex-shrink: 0;
  box-shadow: 0 0 0 6rpx rgba(15, 23, 42, .03);
}

.todo-row-info {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 4rpx;
}

.todo-row-title {
  font-size: $zx-list-title-font;
  font-weight: $zx-info-weight;
  line-height: 1.35;
  color: $uni-text-color;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.todo-row-desc {
  font-size: $zx-list-desc-font;
  font-weight: $zx-info-weight;
  line-height: 1.35;
  color: $uni-gray-400;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.todo-card-head {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 8rpx;
}

.todo-card-info {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}

.todo-card-title {
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-text-color;
  line-height: 1.3;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.todo-card-desc {
  font-size: $zx-font-micro;
  color: $uni-gray-400;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.todo-card-side {
  flex-shrink: 0;
  display: flex;
  flex-direction: row;
  align-items: center;
  gap: 10rpx;
}

.todo-card-badge {
  padding: 4rpx 12rpx;
  border-radius: $uni-border-radius-pill;
  font-size: $zx-list-badge-font;
  font-weight: $zx-info-weight;
  white-space: nowrap;
}

.todo-action {
  padding: 2rpx 8rpx;
  border-radius: $uni-border-radius-pill;
  border: 1rpx solid $uni-color-primary;
  color: $uni-color-primary;
  font-size: $zx-font-micro;
  font-weight: 600;
  background: $uni-bg-color;
}

.todo-action:active {
  background: $uni-color-primary-soft;
}

.todo-flow {
  display: flex;
  align-items: center;
  gap: 2rpx;
  margin-top: 10rpx;
  padding-top: 8rpx;
  border-top: 1rpx solid $uni-gray-50;
}

.todo-flow-step {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6rpx;
  position: relative;
}

.todo-flow-step:not(:last-child)::after {
  content: '';
  position: absolute;
  top: 5rpx;
  left: calc(50% + 8rpx);
  width: calc(100% - 16rpx);
  height: 1rpx;
  background: $uni-gray-100;
}

.todo-flow-dot {
  width: 10rpx;
  height: 10rpx;
  border-radius: 50%;
  background: $uni-gray-200;
}

.todo-flow-text {
  font-size: $zx-font-micro;
  line-height: 1.2;
  color: $uni-gray-300;
  white-space: nowrap;
}

.todo-flow-step--active .todo-flow-text {
  color: $uni-gray-500;
}

.todo-more {
  margin-top: 16rpx;
  padding: 18rpx;
  text-align: center;
  font-size: $zx-font-caption;
  color: $uni-color-primary;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-base;
  border: 1rpx solid $zx-black-30;
}

</style>
