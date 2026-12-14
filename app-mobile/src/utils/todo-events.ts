import type { InventoryAlert } from '@/api/modules/inventory'
import type { NotificationItem } from '@/api/modules/notifications'
import { COLOR_ERROR, COLOR_PRIMARY, COLOR_WARNING } from '@/constants/colors'

/** 待办里用到的订单最小字段（首页最新订单与全部待办页共用） */
export interface TodoOrder {
  orderNo: string
  customerName: string
  amount: number
  goodsText: string
  paymentLabel: string
  currentStep: string
  actionPath: string
}

export interface TodoRow {
  key: string
  title: string
  desc: string
  badge: string
  color: string
  soft: string
  path: string
}


function formatAmount(amount: number): string {
  return Math.round(amount || 0).toLocaleString()
}

/** 逐单待办：每张未完成单据一行，不按状态汇总 */
function orderTodoMeta(order: TodoOrder): Omit<TodoRow, 'key' | 'title' | 'desc' | 'path'> | null {
  if (order.paymentLabel === '待收款') {
    return {
      badge: '待收款',
      color: COLOR_PRIMARY,
      soft: 'rgba(37, 99, 235, 0.10)',
    }
  }
  switch (order.currentStep) {
    case '付款':
      return {
        badge: '待付款',
        color: COLOR_WARNING,
        soft: 'rgba(217, 119, 6, 0.10)',
      }
    case '接单':
      return {
        badge: '待配送',
        color: COLOR_WARNING,
        soft: 'rgba(217, 119, 6, 0.10)',
      }
    case '配送':
      return {
        badge: '配送中',
        color: COLOR_PRIMARY,
        soft: 'rgba(37, 99, 235, 0.10)',
      }
    default:
      return null
  }
}

/**
 * 今日待办统一构建：所有行都来自真实业务记录，一条事件一行。
 * - 订单/应收：逐单（ordersApi / storeSaleBillsApi），点击直达单据详情
 * - 库存：逐 SKU（inventoryApi.alerts）
 * - 订单/库存/营销类消息事件：进入待办中心；系统平台消息留在消息中心。
 */
export function buildTodoRows(source: {
  alerts: InventoryAlert[]
  orders: TodoOrder[]
  notifications: NotificationItem[]
}): TodoRow[] {
  const rows: TodoRow[] = []
  const seenOrderNos = new Set<string>()

  for (const order of source.orders) {
    if (!order.orderNo || seenOrderNos.has(order.orderNo)) continue
    const meta = orderTodoMeta(order)
    if (!meta) continue
    seenOrderNos.add(order.orderNo)
    rows.push({
      key: `order-${order.orderNo}`,
      title: `${order.customerName} · ${meta.badge}`,
      desc: `${order.orderNo} · ${order.goodsText} · ¥${formatAmount(order.amount)}`,
      path: order.actionPath,
      ...meta,
    })
  }

  // 同 SKU 线上/门店库存合并为一条，优先门店实库；非预警库存不入列
  const stockBySku = new Map<string, InventoryAlert>()
  for (const item of source.alerts) {
    const level = String(item.warningLevel || '').toUpperCase()
    const isWarning = level === 'LOW' || level === 'HIGH' || item.shortage > 0
      || (item.safetyStock > 0 && item.stock <= item.safetyStock)
      || item.stock <= 5
    if (!isWarning) continue
    const key = String(item.skuId || item.productId || item.productName || '')
    if (!key) continue
    const prev = stockBySku.get(key)
    if (!prev || (prev.stockType === 'ONLINE' && item.stockType !== 'ONLINE')) {
      stockBySku.set(key, item)
    }
  }
  for (const [key, item] of stockBySku) {
    const stockType = item.stockType === 'ONLINE' ? '线上' : '门店'
    rows.push({
      key: `stock-${key}`,
      title: item.productName || '库存预警商品',
      desc: `当前库存 ${item.stock} · ${item.storeName || stockType}`,
      badge: item.shortage > 0 ? `缺 ${item.shortage}` : '低库存',
      color: COLOR_ERROR,
      soft: 'rgba(196, 80, 80, 0.10)',
      path: `/pages/products/product-detail?id=${item.productId || item.skuId}`,
    })
  }

  for (const notice of source.notifications) {
    if (notice.type === 'system') continue
    const meta = NOTICE_TODO_META[notice.type]
    if (!meta) continue
    rows.push({
      key: `notice-${notice.id}`,
      title: notice.title || meta.label,
      desc: notice.summary || notice.content || '待处理',
      badge: meta.label,
      color: meta.color,
      soft: meta.soft,
      path: meta.path,
    })
  }

  return rows
}

/** 订单/库存/营销消息是业务待办，跳对应业务页；系统平台消息不进入待办 */
const NOTICE_TODO_META: Record<string, {
  label: string
  path: string
  color: string
  soft: string
}> = {
  order: {
    label: '订单',
    path: '/pages/orders/orders',
    color: COLOR_PRIMARY,
    soft: 'rgba(37, 99, 235, 0.10)',
  },
  inventory: {
    label: '库存',
    path: '/pages-sub/product/stock-warning/stock-warning',
    color: COLOR_ERROR,
    soft: 'rgba(196, 80, 80, 0.10)',
  },
  marketing: {
    label: '营销',
    path: '/pages-sub/marketing/marketing/activities',
    color: COLOR_WARNING,
    soft: 'rgba(217, 119, 6, 0.10)',
  },
}
