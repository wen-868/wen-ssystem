/**
 * 原生底座 · 开单流程容器（MS-MOB-NATIVE-ORDER-FLOW-01）
 *
 * 销售开单与采购开单共用同一套流程状态/阶段/风险/幂等/恢复语义；页面只消费本模块结果。
 * 状态口径严格对齐现有真实接口/文档状态，不臆造后端不存在的流转：
 *  - 销售：开单 → 推送仓库/接单 → 拣货录码/完成 → 配送派单/开始配送/完成配送 → 收款 → 完成
 *  - 采购：采购单 → 确认/验收 → 入库 → 付款 → 完成
 * 后端缺口（不 mock）：拣货完成/派单指派/双人复核/通知推送/通用幂等中间件在现有后端未提供，
 * 统一由 flowCapabilityGaps() 如实声明，页面按能力标记禁用或显示缺口。
 */
import type { SaleItem } from '@/api/modules/sales'

export type OrderFlowKind = 'sale' | 'purchase'

export interface FlowStageDef {
  key: string
  label: string
  role: string
  /** 现有页面四步进度所用的映射序号（-1 表示该细分阶段不直接对应四步卡片） */
  uiStage: number
  /** 后端能力状态：real=已有真实接口可验证；gap=后端未提供 */
  backend: 'real' | 'gap'
  /** 当后端缺口时的精确说明（写进证据/报告，不臆造能力） */
  gap?: string
}

/**
 * 销售开单细分流程阶段（与真实单据/状态对应）。
 * 销售单统一履约契约：/api/store/sale-bills/:billNo/fulfillment/*，
 * 所有阶段都有真实接口与后端状态，不再把拣货完成/配送派单声明为缺口。
 */
export const SALE_STAGES: FlowStageDef[] = [
  { key: 'draft', label: '开单', role: '业务员', uiStage: 0, backend: 'real' },
  { key: 'submitted', label: '提交开单', role: '业务员', uiStage: 0, backend: 'real' },
  { key: 'accepted', label: '仓库接单', role: '仓管员', uiStage: 1, backend: 'real' },
  { key: 'picking', label: '拣货录码', role: '仓管员', uiStage: 1, backend: 'real' },
  { key: 'picked', label: '拣货完成', role: '仓管员', uiStage: 1, backend: 'real' },
  { key: 'deliveryDispatch', label: '配送派单', role: '调度', uiStage: 2, backend: 'real' },
  { key: 'delivering', label: '开始配送', role: '配送员', uiStage: 2, backend: 'real' },
  { key: 'delivered', label: '完成配送/签收', role: '配送员', uiStage: 2, backend: 'real' },
  { key: 'payment', label: '收款确认', role: '财务', uiStage: 3, backend: 'real' },
  { key: 'completed', label: '完成', role: '系统', uiStage: 3, backend: 'real' },
]

/** 采购开单细分流程阶段（采购订单 DRAFT → PENDING → APPROVED → 入库 → 付款） */
export const PURCHASE_STAGES: FlowStageDef[] = [
  { key: 'draft', label: '采购单', role: '采购员', uiStage: 0, backend: 'real' },
  { key: 'submitted', label: '提交采购单', role: '采购员', uiStage: 1, backend: 'real' },
  { key: 'accepted', label: '待验收', role: '仓管员', uiStage: 1, backend: 'real' },
  { key: 'picking', label: '验收明细', role: '仓管员', uiStage: 1, backend: 'real' },
  { key: 'picked', label: '验收完成', role: '仓管员', uiStage: 1, backend: 'real' },
  { key: 'inbound', label: '入库', role: '仓管员', uiStage: 2, backend: 'real' },
  { key: 'payment', label: '付款确认', role: '财务', uiStage: 3, backend: 'real' },
  { key: 'completed', label: '完成', role: '系统', uiStage: 3, backend: 'real' },
]

/** 现有页面四步流转卡片标签（保持冻结视觉/顺序，不改页面已验收层级） */
export const SALE_UI_STEPS = [
  { label: '开单', role: '业务员' },
  { label: '拣货录入', role: '仓管员' },
  { label: '配送', role: '配送员' },
  { label: '收款', role: '财务' },
] as const

export const PURCHASE_UI_STEPS = [
  { label: '采购单', role: '采购员' },
  { label: '验收', role: '仓管员' },
  { label: '入库', role: '仓管员' },
  { label: '付款', role: '财务' },
] as const

export interface FlowState {
  kind: OrderFlowKind
  /** 细分阶段 key（见 SALE_STAGES / PURCHASE_STAGES） */
  stage: string
  /** 当前四步卡片序号（0..3） */
  uiStage: number
  /** 从后端真实状态恢复的原始状态（无则空串） */
  backendStatus: string
  /** 无法从后端状态/细分阶段继续推进时的缺口（非空即 UI 不得显示成功） */
  gap: string
}

export interface OrderFlowCapabilityGap {
  stage: string
  capability: string
  detail: string
}

/** 后端能力缺口清单（如实声明，供页面/证据/报告使用，不 mock） */
export function flowCapabilityGaps(kind: OrderFlowKind): OrderFlowCapabilityGap[] {
  const stages = kind === 'sale' ? SALE_STAGES : PURCHASE_STAGES
  return stages
    .filter((s) => s.backend === 'gap')
    .map((s) => ({ stage: s.key, capability: s.label, detail: s.gap || '' }))
}

/** 后端未提供或不可得、必须如实写入证据的全局缺口（不得用 PASS 代替） */
export const FLOW_GLOBAL_GAPS = [
  '外部推送：站内通知由销售单履约后端真实落库，但无有效推送 Token 时外部推送失败（push_status=FAILED/push_error）；不得宣称已送达外部设备',
  '通用幂等：X-Idempotency-Key 仅由本端写入，后端无通用幂等中间件校验（履约写动作由服务端状态机按单据幂等；离线队列 idempotencyContract.serverVerified=false）',
  '双人复核：后端无高风险动作双人复核状态/接口，高风险动作仅做前端二次确认；双人复核记 BLOCKED/UNVERIFIED',
  '真机：真实扫码设备、蓝牙打印、小程序/App 原生渲染与真机离线网络切换未在本卡验证，记 BLOCKED/UNVERIFIED',
] as const

/** 页面四步卡片 → 细分阶段（用于从真实单据/状态恢复） */
export function resolveFlowStage(input: {
  kind: OrderFlowKind
  docKey?: string
  status?: string | null
  deliveryStatus?: string | null
  collectionStatus?: string | null
  /** 销售单统一履约状态：WAREHOUSE_PENDING/PICKING/DELIVERY_PENDING/DELIVERY_ASSIGNED/DELIVERING/COLLECTION_PENDING/COMPLETED/VOIDED */
  fulfillmentStatus?: string | null
  /** 采购订单入库进度：PARTIAL/FULL */
  warehouseStatus?: string | null
  flowManual?: number | null
}): FlowState {
  const kind = input.kind
  const status = String(input.status || '').trim().toUpperCase()
  const delivery = String(input.deliveryStatus || '').trim().toUpperCase()
  const collection = String(input.collectionStatus || '').trim().toUpperCase()
  const fulfillment = String(input.fulfillmentStatus || '').trim().toUpperCase()
  const warehouse = String(input.warehouseStatus || '').trim().toUpperCase()
  const stages = kind === 'sale' ? SALE_STAGES : PURCHASE_STAGES
  const byKey = (key: string): FlowState => {
    const def = stages.find((s) => s.key === key) || stages[0]
    return { kind, stage: def.key, uiStage: def.uiStage, backendStatus: status, gap: def.gap || '' }
  }

  // 真实后端状态优先（从真实单据/进度接口恢复，不依赖本地 ref）
  if (kind === 'sale') {
    // 1) 统一履约状态（真实销售单 fulfillmentStatus）优先，包含未送达前提前收款的真实语义：
    //    已收款未送达时仍停留在履约阶段，不得误报「完成」。
    if (fulfillment && fulfillment !== 'NOT_TRACKED') {
      if (fulfillment === 'VOIDED') return byKey('draft')
      if (fulfillment === 'WAREHOUSE_PENDING') return byKey('accepted')
      if (fulfillment === 'PICKING') return byKey('picking')
      if (fulfillment === 'DELIVERY_PENDING' || fulfillment === 'DELIVERY_ASSIGNED') return byKey('deliveryDispatch')
      if (fulfillment === 'DELIVERING') return byKey('delivering')
      if (fulfillment === 'COLLECTION_PENDING') return byKey('payment')
      if (fulfillment === 'COMPLETED') return byKey('completed')
    }
    if (status === 'CANCELLED' || status === 'REJECTED' || status === 'REFUNDED') return byKey('draft')
    if (collection === 'PAID' || status === 'PAID' || status === 'COMPLETED' || status === 'CLOSED') return byKey('completed')
    if (status === 'DELIVERING' || delivery === 'DELIVERING') return byKey('delivering')
    if (status === 'DELIVERED' || delivery === 'COMPLETED' || delivery === 'SIGNED') return byKey('delivered')
    if (status === 'WAIT_DELIVERY' || status === 'PENDING_SHIP') return byKey('accepted')
    if (status === 'ACCEPTED' || status === 'CONFIRMED' || status === 'APPROVED') return byKey('accepted')
    if (status === 'PICKED') return byKey('picked')
    if (status === 'PICKING') return byKey('picking')
    if (status === 'PENDING' || status === 'CREATED') return byKey('submitted')
    if (status === 'UNPAID') return byKey('payment')
    // 无真实状态时：页面四步手动阶段优先（保持现有四步卡片口径）
    if (typeof input.flowManual === 'number') {
      const keys = ['draft', 'picking', 'delivering', 'payment']
      return byKey(keys[Math.max(0, Math.min(3, input.flowManual))])
    }
    const doc = input.docKey || ''
    if (doc === 'sale_receipt') return byKey('payment')
    if (doc === 'sale_ticket') {
      if (typeof input.flowManual === 'number') {
        if (input.flowManual >= 2) return byKey('delivering')
        return byKey('picking')
      }
      return byKey('picking')
    }
    if (doc === 'sale_order') return byKey('draft')
  } else {
    // 采购订单真实状态：DRAFT → PENDING → APPROVED；入库进度 warehouseStatus FULL 表示已入库
    if (status === 'CANCELLED' || status === 'REJECTED') return byKey('draft')
    if (status === 'COMPLETED' || status === 'PAID' || status === 'CLOSED') return byKey('completed')
    if (status === 'APPROVED') return warehouse === 'FULL' ? byKey('payment') : byKey('inbound')
    if (status === 'PENDING') return byKey('accepted')
    if (status === 'DRAFT') return byKey('submitted')
    if (warehouse === 'FULL') return byKey('payment')
    if (status === 'PAYMENT' || status === 'UNPAID') return byKey('payment')
    if (status === 'INBOUND' || status === 'IN_STOCK' || status === 'RECEIVED') return byKey('inbound')
    if (status === 'ACCEPTED' || status === 'CONFIRMED') return byKey('accepted')
    if (status === 'CREATED') return byKey('submitted')
    if (typeof input.flowManual === 'number') {
      const keys = ['draft', 'accepted', 'inbound', 'payment']
      return byKey(keys[Math.max(0, Math.min(3, input.flowManual))])
    }
    const doc = input.docKey || ''
    if (doc === 'pur_payment') return byKey('payment')
    if (doc === 'pur_inbound') return byKey('inbound')
    if (doc === 'pur_order') return byKey('draft')
  }
  return byKey('draft')
}

/** 当前四步 UI 阶段（保持现有页面四步卡片口径） */
export function resolveUiStage(input: Parameters<typeof resolveFlowStage>[0]): number {
  return resolveFlowStage(input).uiStage
}

/** 各阶段可执行动作及真实接口（页面按钮/证据共用；缺失标 gap） */
export interface FlowActionDef {
  action: string
  label: string
  endpoint?: string
  method?: 'POST' | 'PUT'
  backend: 'real' | 'gap'
  risk: 'low' | 'medium' | 'high'
  requiresConfirm: boolean
}

export function flowActions(kind: OrderFlowKind): FlowActionDef[] {
  if (kind === 'sale') {
    return [
      { action: 'createDraft', label: '保存/暂存开单', endpoint: '/api/store/hold-orders', method: 'POST', backend: 'real', risk: 'low', requiresConfirm: false },
      { action: 'createSale', label: '提交开单', endpoint: '/api/store/sale-bills', method: 'POST', backend: 'real', risk: 'high', requiresConfirm: true },
      { action: 'receiveOrder', label: '仓库接单', endpoint: '/api/store/sale-bills/:billNo/fulfillment/receive', method: 'POST', backend: 'real', risk: 'medium', requiresConfirm: false },
      { action: 'completePicking', label: '拣货完成并录码', endpoint: '/api/store/sale-bills/:billNo/fulfillment/picking-complete', method: 'POST', backend: 'real', risk: 'medium', requiresConfirm: false },
      { action: 'assignDelivery', label: '配送派单', endpoint: '/api/store/sale-bills/:billNo/fulfillment/assign-delivery', method: 'POST', backend: 'real', risk: 'medium', requiresConfirm: true },
      { action: 'startDelivery', label: '开始配送', endpoint: '/api/store/sale-bills/:billNo/fulfillment/start-delivery', method: 'POST', backend: 'real', risk: 'medium', requiresConfirm: true },
      { action: 'completeDelivery', label: '完成配送/签收', endpoint: '/api/store/sale-bills/:billNo/fulfillment/complete-delivery', method: 'POST', backend: 'real', risk: 'high', requiresConfirm: true },
      { action: 'confirmReceipt', label: '收款确认', endpoint: '/api/store/sale-bills/:billNo/offline-payment', method: 'POST', backend: 'real', risk: 'high', requiresConfirm: true },
      { action: 'cancelSale', label: '取消/作废销售单', endpoint: '/api/admin/sale-bills/:billNo/cancel', method: 'POST', backend: 'real', risk: 'high', requiresConfirm: true },
    ]
  }
  return [
    { action: 'createOrder', label: '提交采购单', endpoint: '/api/admin/purchase-orders', method: 'POST', backend: 'real', risk: 'high', requiresConfirm: true },
    { action: 'submitOrder', label: '提交验收', endpoint: '/api/admin/purchase-orders/:orderNo/submit', method: 'POST', backend: 'real', risk: 'medium', requiresConfirm: false },
    { action: 'approveOrder', label: '确认验收', endpoint: '/api/admin/purchase-orders/:orderNo/approve', method: 'POST', backend: 'real', risk: 'high', requiresConfirm: true },
    { action: 'inStock', label: '采购入库', endpoint: '/api/admin/purchase-orders/:orderNo/in-stock', method: 'POST', backend: 'real', risk: 'high', requiresConfirm: true },
    { action: 'createPayment', label: '付款确认', endpoint: '/api/admin/payments-new', method: 'POST', backend: 'real', risk: 'high', requiresConfirm: true },
  ]
}

export function riskForAction(kind: OrderFlowKind, action: string): FlowActionDef | null {
  return flowActions(kind).find((a) => a.action === action) || null
}

/** 高风险动作统一要求二次确认（返回文案；未知动作返回空串） */
export function confirmMessageForAction(kind: OrderFlowKind, action: string): string {
  const def = riskForAction(kind, action)
  if (!def || !def.requiresConfirm) return ''
  return `【风险确认】${def.label}将写入真实业务数据（风险等级：${def.risk}），是否继续？`
}

/** 稳定幂等键：同一流程动作 + 单据 + 负载内容恒定，重复提交不生成新键 */
export function makeFlowIdempotencyKey(input: {
  kind: OrderFlowKind
  action: string
  billNo?: string
  payload?: unknown
  flowId?: string
}): string {
  const payloadText = input.payload === undefined ? '' : stableStringify(input.payload)
  const raw = `${input.kind}:${input.action}:${input.billNo || ''}:${input.flowId || ''}:${payloadText}`
  let h1 = 0x811c9dc5
  let h2 = 0x01000193
  for (let i = 0; i < raw.length; i += 1) {
    const c = raw.charCodeAt(i)
    h1 = Math.imul(h1 ^ c, 0x01000193)
    h2 = Math.imul(h2 + c, 0x85ebca6b)
  }
  return `flow-${input.kind}-${Math.abs(h1).toString(36)}${Math.abs(h2).toString(36)}`
}

function stableStringify(value: unknown): string {
  if (value === null || typeof value !== 'object') return JSON.stringify(value ?? null)
  if (Array.isArray(value)) return `[${value.map((v) => stableStringify(v)).join(',')}]`
  const obj = value as Record<string, unknown>
  return `{${Object.keys(obj).sort().map((k) => `${JSON.stringify(k)}:${stableStringify(obj[k])}`).join(',')}}`
}

/** 幂等协议边界（与 native/offline-queue 的 idempotencyContract 同口径） */
export function flowIdempotencyContract(): { header: string; serverVerified: boolean; note: string } {
  return {
    header: 'X-Idempotency-Key',
    serverVerified: false,
    note: '本端用稳定幂等键防重复提交/离线重放；后端无通用幂等中间件校验该头（销售单履约动作由服务端按单据状态机幂等），通用服务端幂等未验证',
  }
}

// ========== 页面刷新/重新进入恢复（本地快照 + 真实单据状态优先） ==========

export interface FlowSnapshot {
  version: 1
  kind: OrderFlowKind
  docKey: string
  billNo: string
  stage: string
  uiStage: number
  savedAt: number
  draft?: unknown
}

const SNAPSHOT_KEY = 'native_order_flow_snapshot_v1'

export function saveFlowSnapshot(snapshot: Omit<FlowSnapshot, 'version' | 'savedAt'>): void {
  try {
    const value: FlowSnapshot = { ...snapshot, version: 1, savedAt: Date.now() }
    uni.setStorageSync(SNAPSHOT_KEY, JSON.stringify(value))
  } catch {
    /* 本地快照失败不阻断真实提交；恢复仍可从后端单据状态读取 */
  }
}

export function loadFlowSnapshot(): FlowSnapshot | null {
  try {
    const raw = uni.getStorageSync(SNAPSHOT_KEY)
    if (!raw) return null
    const parsed = typeof raw === 'string' ? JSON.parse(raw) : raw
    if (!parsed || parsed.version !== 1 || !parsed.kind || !parsed.docKey) return null
    return parsed as FlowSnapshot
  } catch {
    return null
  }
}

export function clearFlowSnapshot(): void {
  try { uni.removeStorageSync(SNAPSHOT_KEY) } catch { /* ignore */ }
}

/**
 * 恢复流程阶段：只接受真实后端状态（fulfillment/status/delivery/collection/warehouse）恢复。
 * 本地快照不得再把未提交或已过期的阶段当作后端事实（门2 R1 返工）；
 * snapshot 参数仅为兼容旧调用保留，不参与阶段判定。
 */
export function restoreFlowState(input: {
  kind: OrderFlowKind
  docKey: string
  billNo?: string
  status?: string | null
  deliveryStatus?: string | null
  collectionStatus?: string | null
  fulfillmentStatus?: string | null
  warehouseStatus?: string | null
  /** @deprecated 不参与阶段计算，仅在无真实状态时作表单草稿指针 */
  snapshot?: FlowSnapshot | null
}): FlowState {
  const hasRealStatus = !!(
    input.status || input.deliveryStatus || input.collectionStatus ||
    input.fulfillmentStatus || input.warehouseStatus
  )
  if (!hasRealStatus) {
    // 无真实单据状态：只能是开单阶段，绝不从快照/单据 tab/手动阶段伪造已推进阶段
    return resolveFlowStage({ kind: input.kind, docKey: input.kind === 'sale' ? 'sale_order' : 'pur_order' })
  }
  return resolveFlowStage({
    kind: input.kind,
    docKey: input.docKey,
    status: input.status,
    deliveryStatus: input.deliveryStatus,
    collectionStatus: input.collectionStatus,
    fulfillmentStatus: input.fulfillmentStatus,
    warehouseStatus: input.warehouseStatus,
  })
}

// ========== 下一真实动作（页面按钮只消费该判定） ==========

export type SaleFlowActionKey =
  | 'createSale'
  | 'receiveOrder'
  | 'completePicking'
  | 'assignDelivery'
  | 'startDelivery'
  | 'completeDelivery'
  | 'confirmReceipt'

/**
 * 销售单下一可执行真实动作：
 * 有真实销售单时按 fulfillmentStatus 驱动；无履约状态（历史单）按真实收款/业务状态决定是否可收款。
 */
export function nextSaleFlowAction(input: {
  hasBill: boolean
  fulfillmentStatus?: string | null
  businessStatus?: string | null
  collectionStatus?: string | null
}): SaleFlowActionKey | null {
  if (!input.hasBill) return 'createSale'
  const f = String(input.fulfillmentStatus || '').trim().toUpperCase()
  if (f && f !== 'NOT_TRACKED') {
    if (f === 'WAREHOUSE_PENDING') return 'receiveOrder'
    if (f === 'PICKING') return 'completePicking'
    if (f === 'DELIVERY_PENDING') return 'assignDelivery'
    if (f === 'DELIVERY_ASSIGNED') return 'startDelivery'
    if (f === 'DELIVERING') return 'completeDelivery'
    if (f === 'COLLECTION_PENDING') return 'confirmReceipt'
    return null
  }
  // 历史单据（无履约状态）：真实收款/业务状态决定；两者都缺失时不得猜动作
  const collection = String(input.collectionStatus || '').trim().toUpperCase()
  const business = String(input.businessStatus || '').trim().toUpperCase()
  if (!collection && !business) return null
  if (collection === 'PAID' || business === 'COMPLETED' || business === 'VOIDED' || business === 'RETURNED') return null
  return 'confirmReceipt'
}

export type PurchaseFlowActionKey = 'createOrder' | 'submitOrder' | 'approveOrder' | 'inStock' | 'goPayment'

/** 采购单下一可执行真实动作（采购订单 DRAFT → PENDING → APPROVED → 入库 → 付款 → 完成） */
export function nextPurchaseFlowAction(input: {
  hasOrder: boolean
  orderStatus?: string | null
  warehouseStatus?: string | null
  /** 应付金额：与 paidAmount/unpaidAmount 一并用于判断付款是否已结清 */
  payableAmount?: number | null
  paidAmount?: number | null
  unpaidAmount?: number | null
}): PurchaseFlowActionKey | null {
  if (!input.hasOrder) return 'createOrder'
  const status = String(input.orderStatus || '').trim().toUpperCase()
  const warehouse = String(input.warehouseStatus || '').trim().toUpperCase()
  const unpaid = Number(input.unpaidAmount ?? 0)
  const payable = Number(input.payableAmount ?? 0)
  const paid = Number(input.paidAmount ?? 0)
  // 已结清/完成态（后端真实状态已更新为 PAID/COMPLETED/CLOSED 且未付<=0）：不再返回 goPayment，
  // 避免重复进入付款（门2 R7）。APPROVED 本身仍应返回 goPayment/inStock，由付款后真实状态读回决定。
  if (status === 'PAID' || status === 'COMPLETED' || status === 'CLOSED') {
    if (unpaid <= 0 || (payable > 0 && paid >= payable)) return null
  }
  if (status === 'DRAFT') return 'submitOrder'
  if (status === 'PENDING') return 'approveOrder'
  if (status === 'APPROVED') return warehouse === 'FULL' ? 'goPayment' : 'inStock'
  return null
}

/** 阶段可读标签（用于真实状态展示） */
export function flowStageLabel(kind: OrderFlowKind, stageKey: string): string {
  const list = kind === 'sale' ? SALE_STAGES : PURCHASE_STAGES
  return list.find((s) => s.key === stageKey)?.label || stageKey
}

/** 拣货录码分组：按 skuId 分组并去重（同 SKU 多行由后端按真实数量切分，不合并行） */
export function buildPickingTraceGroups(
  items: Array<{ skuId?: number; productId?: number; traceCodes?: string[] }>
): Array<{ skuId: number; codes: string[] }> {
  const grouped = new Map<number, string[]>()
  for (const item of items) {
    const skuId = Number(item.skuId ?? item.productId ?? 0)
    if (!Number.isFinite(skuId) || skuId <= 0) continue
    for (const raw of item.traceCodes || []) {
      const code = String(raw || '').trim()
      if (!code) continue
      const list = grouped.get(skuId) || []
      if (!list.includes(code)) list.push(code)
      grouped.set(skuId, list)
    }
  }
  return Array.from(grouped.entries())
    .map(([skuId, codes]) => ({ skuId, codes }))
    .filter((g) => g.codes.length > 0)
}

// ========== 同一商品多行 / 0 元赠送 / 库存汇总 / 追溯码 ==========

/** 行是否 0 元赠送（单价 <= 0） */
export function isGiftLine(item: Pick<SaleItem, 'price'>): boolean {
  return Number(item.price ?? 0) <= 0
}

/** 低于成本价提示：0 元赠送不触发提示 */
export function shouldWarnBelowCost(item: Pick<SaleItem, 'price' | 'costPrice'>, warningEnabled: boolean): boolean {
  if (!warningEnabled) return false
  if (isGiftLine(item)) return false
  const cost = Number(item.costPrice ?? 0)
  return cost > 0 && Number(item.price ?? 0) < cost
}

/** 客户性质切换时是否重算价格：手填/0 元行的价格不得被覆盖 */
export function shouldRepriceOnCustomerChange(item: Pick<SaleItem, 'priceEdited' | 'price'>): boolean {
  if (item.priceEdited) return false
  if (isGiftLine(item)) return false
  return true
}

type FlowLineQty = Partial<Pick<SaleItem, 'productId' | 'bottleQty' | 'totalBottleQty' | 'quantity'>>

/** R9：采购入库按真实明细计算 remaining（总量 - 已入库），只提交 remaining；remaining<=0 的 SKU 跳过。
 *  固定容器：进箱/散瓶单位换算（1 箱 boxRatio 瓶），向下取整保整、余数为散瓶；不改变原始库存校验口径。 */
export interface PurchaseInStockRealLine {
  skuId: number
  boxQty: number
  bottleQty: number
  inputQty: number
  totalBottleQty: number
  inStockedQty: number
  remainingBottleQty: number
}

export function purchaseInStockRemainingFromRealDetail(
  realItems: Array<{
    skuId?: number | string
    totalBottleQty?: number | string
    total_bottle_qty?: number | string
    inStockedQty?: number | string
    in_stocked_qty?: number | string
  }>,
  boxRatio?: number,
): PurchaseInStockRealLine[] {
  const ratio = Number(boxRatio) > 0 ? Number(boxRatio) : 1
  return (realItems || [])
    .map((it) => {
      const skuId = Number(it.skuId ?? 0)
      const total = Number(it.totalBottleQty ?? it.total_bottle_qty ?? 0)
      const stocked = Number(it.inStockedQty ?? it.in_stocked_qty ?? 0)
      const remaining = Math.max(0, total - stocked)
      // 未传换算（ratio=1）时按散瓶提交：1 瓶 = 1 瓶，不把散瓶误当整箱
      const asBox = ratio > 1
      return {
        skuId,
        boxQty: asBox ? Math.floor(remaining / ratio) : 0,
        bottleQty: asBox ? remaining % ratio : remaining,
        inputQty: remaining,
        totalBottleQty: total,
        inStockedQty: stocked,
        remainingBottleQty: remaining,
      }
    })
    .filter((it) => Number.isFinite(it.skuId) && it.skuId > 0 && it.remainingBottleQty > 0)
}

/** 同一商品当前所有行的基准数量合计（库存校验必须按商品汇总，拆行不可绕过） */
export function aggregateProductBaseQty(items: FlowLineQty[], productId: number): number {
  let sum = 0
  for (const it of items) {
    if (Number(it.productId) !== Number(productId)) continue
    const q = Number(it.totalBottleQty ?? it.bottleQty ?? it.quantity ?? 0)
    sum += Number.isFinite(q) ? q : 0
  }
  return sum
}

/**
 * 新增一行该商品后是否仍满足库存（按同商品所有行合计基准数量校验）。
 * 采购类不校验库存；允许负库存时也不拦截。
 */
export function canAddLineWithinStock(input: {
  kind: OrderFlowKind
  items: FlowLineQty[]
  productId: number
  stockLimit: number | null | undefined
  allowNegativeStock: boolean
  addBaseQty: number
}): { ok: boolean; currentBaseQty: number; nextBaseQty: number; maxBaseQty: number | null } {
  const current = aggregateProductBaseQty(input.items, input.productId)
  const next = current + Math.max(0, Number(input.addBaseQty) || 0)
  if (input.kind === 'purchase' || input.allowNegativeStock || input.stockLimit == null) {
    return { ok: true, currentBaseQty: current, nextBaseQty: next, maxBaseQty: input.stockLimit ?? null }
  }
  const max = Number(input.stockLimit)
  return { ok: next <= max, currentBaseQty: current, nextBaseQty: next, maxBaseQty: max }
}

export type TraceCodeCheck =
  | { ok: true }
  | { ok: false; reason: 'empty' | 'duplicate_in_row' | 'duplicate_other_row'; message: string }

/** 追溯码录入校验：同码防重、防错行占用（跨行重复直接拒绝，不错误占用库存/追溯码） */
export function validateTraceCode(
  code: string,
  items: Array<{ traceCodes?: string[]; productId?: number }>,
  targetIndex: number
): TraceCodeCheck {
  const text = String(code || '').trim()
  if (!text) return { ok: false, reason: 'empty', message: '请输入追溯码' }
  for (let i = 0; i < items.length; i += 1) {
    const list = items[i]?.traceCodes || []
    if (!list.includes(text)) continue
    if (i === targetIndex) return { ok: false, reason: 'duplicate_in_row', message: `追溯码 ${text} 已在当前商品行录入，请勿重复` }
    return { ok: false, reason: 'duplicate_other_row', message: `追溯码 ${text} 已被其他商品行占用，请核对后重新扫码` }
  }
  return { ok: true }
}

/** 离线队列 payload 脱敏键限制：开单流程离线写不得携带这些键（与 native/offline-queue 同口径） */
export function assertFlowPayloadSafe(payload: Record<string, unknown>): { ok: boolean; key?: string } {
  const sensitive = /^(token|access[_-]?token|passw(?:or)?d|pwd|secret|authorization|bearer|api[_-]?key|csrf|id[_-]?card|mobile|phone)$/i
  for (const k of Object.keys(payload)) {
    if (sensitive.test(k)) return { ok: false, key: k }
  }
  return { ok: true }
}
