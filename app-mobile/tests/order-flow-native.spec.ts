/**
 * MS-MOB-NATIVE-ORDER-FLOW-01 · 原生开单流程容器回归
 * 覆盖：真实状态恢复、阶段/动作/风险/幂等、同一商品多行与库存汇总、0 元赠送、
 * 追溯码防重、离线 payload 脱敏、create-sale 页面接线（多行/赠送/连续扫码/离线队列入队/风险确认/快照恢复）。
 */
import { describe, it, expect } from 'vitest'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import {
  SALE_STAGES,
  PURCHASE_STAGES,
  SALE_UI_STEPS,
  PURCHASE_UI_STEPS,
  resolveFlowStage,
  flowCapabilityGaps,
  FLOW_GLOBAL_GAPS,
  flowActions,
  riskForAction,
  confirmMessageForAction,
  makeFlowIdempotencyKey,
  flowIdempotencyContract,
  restoreFlowState,
  isGiftLine,
  shouldWarnBelowCost,
  shouldRepriceOnCustomerChange,
  aggregateProductBaseQty,
  canAddLineWithinStock,
  validateTraceCode,
  assertFlowPayloadSafe,
} from '@/native/order-flow'

const read = (p: string): string => readFileSync(resolve(__dirname, p), 'utf8')
const createSale = read('../src/pages/sales/create-sale.vue')

describe('原生开单流程容器（MS-MOB-NATIVE-ORDER-FLOW-01）', () => {
  it('① 销售/采购细分阶段覆盖全链路，缺口如实声明不屈不挠', () => {
    const saleKeys = SALE_STAGES.map((s) => s.key)
    for (const k of ['draft', 'submitted', 'accepted', 'picking', 'picked', 'deliveryDispatch', 'delivering', 'delivered', 'payment', 'completed']) {
      expect(saleKeys).toContain(k)
    }
    const purchaseKeys = PURCHASE_STAGES.map((s) => s.key)
    for (const k of ['draft', 'submitted', 'accepted', 'picking', 'picked', 'inbound', 'payment', 'completed']) {
      expect(purchaseKeys).toContain(k)
    }
    expect(SALE_UI_STEPS.map((s) => s.label)).toEqual(['开单', '拣货录入', '配送', '收款'])
    expect(PURCHASE_UI_STEPS.map((s) => s.label)).toEqual(['采购单', '验收', '入库', '付款'])
    const saleGaps = flowCapabilityGaps('sale').map((g) => g.stage)
    expect(saleGaps).toContain('picked')
    expect(saleGaps).toContain('deliveryDispatch')
    expect(FLOW_GLOBAL_GAPS.join('|')).toMatch(/通知推送/)
    expect(FLOW_GLOBAL_GAPS.join('|')).toMatch(/幂等/)
    expect(FLOW_GLOBAL_GAPS.join('|')).toMatch(/双人复核/)
  })

  it('② 真实后端状态优先映射到流程阶段（不依赖本地 ref）', () => {
    expect(resolveFlowStage({ kind: 'sale', status: 'PENDING_SHIP' }).stage).toBe('accepted')
    expect(resolveFlowStage({ kind: 'sale', status: 'ACCEPTED' }).stage).toBe('accepted')
    expect(resolveFlowStage({ kind: 'sale', status: 'DELIVERING' }).stage).toBe('delivering')
    expect(resolveFlowStage({ kind: 'sale', status: 'DELIVERED' }).stage).toBe('delivered')
    expect(resolveFlowStage({ kind: 'sale', status: 'UNPAID' }).stage).toBe('payment')
    expect(resolveFlowStage({ kind: 'sale', status: 'PAID' }).stage).toBe('completed')
    expect(resolveFlowStage({ kind: 'sale', docKey: 'sale_ticket' }).uiStage).toBe(1)
    expect(resolveFlowStage({ kind: 'sale', docKey: 'sale_receipt' }).uiStage).toBe(3)
    expect(resolveFlowStage({ kind: 'purchase', status: 'INBOUND' }).stage).toBe('inbound')
    expect(resolveFlowStage({ kind: 'purchase', docKey: 'pur_payment' }).uiStage).toBe(3)
    expect(resolveFlowStage({ kind: 'sale', docKey: 'sale_ticket', flowManual: 2 }).stage).toBe('delivering')
    expect(resolveFlowStage({ kind: 'purchase', docKey: 'pur_order', flowManual: 1 }).stage).toBe('accepted')
  })

  it('③ 刷新/重进恢复：真实单据状态优先，本地快照只在无真实状态时兜底', () => {
    const snapshot = { version: 1 as const, kind: 'sale' as const, docKey: 'sale_ticket', billNo: 'B1', stage: 'picking', uiStage: 1, savedAt: 1 }
    const withReal = restoreFlowState({ kind: 'sale', docKey: 'sale_ticket', billNo: 'B1', status: 'DELIVERING', snapshot })
    expect(withReal.stage).toBe('delivering')
    const fromSnap = restoreFlowState({ kind: 'sale', docKey: 'sale_ticket', billNo: 'B1', status: null, snapshot })
    expect(fromSnap.stage).toBe('picking')
    const mismatched = restoreFlowState({ kind: 'sale', docKey: 'sale_order', billNo: 'B1', status: null, snapshot })
    expect(mismatched.stage).toBe('draft')
  })

  it('④ 高风险动作统一二次确认；动作/端点对齐真实接口；幂等协议如实标记未验证', () => {
    const actions = flowActions('sale')
    expect(actions.find((a) => a.action === 'createSale')).toMatchObject({ endpoint: '/api/store/sale-bills', requiresConfirm: true, risk: 'high' })
    expect(actions.find((a) => a.action === 'acceptOrder')?.endpoint).toBe('/api/store/orders/:orderNo/accept')
    expect(actions.find((a) => a.action === 'completeDelivery')?.requiresConfirm).toBe(true)
    expect(actions.find((a) => a.action === 'confirmReceipt')?.endpoint).toBe('/api/admin/receipts')
    expect(riskForAction('sale', 'createDraft')?.requiresConfirm).toBe(false)
    expect(confirmMessageForAction('sale', 'createSale')).toMatch(/风险确认/)
    expect(confirmMessageForAction('sale', 'createDraft')).toBe('')
    expect(flowIdempotencyContract().serverVerified).toBe(false)
  })

  it('⑤ 幂等键稳定：同动作+同负载恒定，负载键顺序无关；不同负载不同键', () => {
    const a = makeFlowIdempotencyKey({ kind: 'sale', action: 'createSale', payload: { a: 1, b: [1, 2] } })
    const b = makeFlowIdempotencyKey({ kind: 'sale', action: 'createSale', payload: { b: [1, 2], a: 1 } })
    const c = makeFlowIdempotencyKey({ kind: 'sale', action: 'createSale', payload: { a: 2, b: [1, 2] } })
    expect(a).toBe(b)
    expect(a).not.toBe(c)
    expect(a).toMatch(/^flow-sale-/)
  })

  it('⑥ 同一商品多行不合并；库存按同商品所有行合计基准数量校验（拆行不能绕过）', () => {
    const items = [
      { productId: 7, productName: 'A', price: 10, totalBottleQty: 6, boxQty: 0, bottleQty: 6, unitPrice: 10, subtotalAmount: 60 },
      { productId: 7, productName: 'A', price: 0, totalBottleQty: 2, boxQty: 0, bottleQty: 2, unitPrice: 0, subtotalAmount: 0 },
    ]
    expect(aggregateProductBaseQty(items, 7)).toBe(8)
    const over = canAddLineWithinStock({ kind: 'sale', items, productId: 7, stockLimit: 10, allowNegativeStock: false, addBaseQty: 3 })
    expect(over.ok).toBe(false)
    expect(over.currentBaseQty).toBe(8)
    const ok = canAddLineWithinStock({ kind: 'sale', items, productId: 7, stockLimit: 10, allowNegativeStock: false, addBaseQty: 2 })
    expect(ok.ok).toBe(true)
    // 采购类不校验库存；允许负库存时也不拦截
    expect(canAddLineWithinStock({ kind: 'purchase', items, productId: 7, stockLimit: 10, allowNegativeStock: false, addBaseQty: 99 }).ok).toBe(true)
    expect(canAddLineWithinStock({ kind: 'sale', items, productId: 7, stockLimit: 10, allowNegativeStock: true, addBaseQty: 99 }).ok).toBe(true)
  })

  it('⑦ 0 元赠送行识别与低于成本价提示豁免；切换客户性质不覆盖手填/赠送价格', () => {
    expect(isGiftLine({ price: 0 })).toBe(true)
    expect(isGiftLine({ price: 12 })).toBe(false)
    expect(shouldWarnBelowCost({ price: 0, costPrice: 50 }, true)).toBe(false)
    expect(shouldWarnBelowCost({ price: 10, costPrice: 50 }, true)).toBe(true)
    expect(shouldWarnBelowCost({ price: 10, costPrice: 50 }, false)).toBe(false)
    expect(shouldRepriceOnCustomerChange({ priceEdited: true, price: 10 })).toBe(false)
    expect(shouldRepriceOnCustomerChange({ price: 0 })).toBe(false)
    expect(shouldRepriceOnCustomerChange({ price: 10 })).toBe(true)
  })

  it('⑧ 追溯码同码防重与跨行防错单占用；空码/唯一码判定正确', () => {
    const items = [{ traceCodes: ['T1', 'T2'] }, { traceCodes: [] }]
    expect(validateTraceCode('', items, 0)).toMatchObject({ ok: false, reason: 'empty' })
    expect(validateTraceCode('T1', items, 0)).toMatchObject({ ok: false, reason: 'duplicate_in_row' })
    expect(validateTraceCode('T2', items, 1)).toMatchObject({ ok: false, reason: 'duplicate_other_row' })
    expect(validateTraceCode('T3', items, 1)).toEqual({ ok: true })
  })

  it('⑨ 离线流程 payload 禁止敏感键；允许仅含业务字段', () => {
    expect(assertFlowPayloadSafe({ traceCode: 'T1', productId: 1, billNo: 'B1' })).toEqual({ ok: true })
    expect(assertFlowPayloadSafe({ traceCode: 'T1', mobile: '138' })).toMatchObject({ ok: false, key: 'mobile' })
    expect(assertFlowPayloadSafe({ token: 'x' })).toMatchObject({ ok: false, key: 'token' })
  })

  it('⑩ create-sale 接线：多行不合并/库存汇总/0元赠送/追溯防重/连续扫码/离线队列/风险确认/快照恢复', () => {
    expect(createSale).toContain("from '@/native/order-flow'")
    expect(createSale).toContain('resolveFlowStage(')
    expect(createSale).toContain('SALE_UI_STEPS.map')
    // 多行：不再合并同商品行，库存按商品汇总
    expect(createSale).not.toContain('const existingIndex = saleItems.findIndex')
    expect(createSale).toContain('aggregateProductBaseQty(')
    expect(createSale).toContain('canAddLineWithinStock(')
    expect(createSale).toContain('rowStockLimit(')
    // 0 元赠送：价格标记/赠送标签/不覆盖手填价/不触发低于成本价
    expect(createSale).toContain('item.priceEdited = true')
    expect(createSale).toContain('class="prod-gift"')
    expect(createSale).toContain('shouldRepriceOnCustomerChange(item)')
    expect(createSale).toContain('shouldWarnBelowCost(item, true)')
    // 追溯码防重 + 连续扫码
    expect(createSale).toContain('validateTraceCode(code, saleItems, index)')
    expect(createSale).toContain("from '@/native/continuous-scan'")
    expect(createSale).toContain('startContinuousScanSession(')
    expect(createSale).toContain('handleContinuousScanTrace(index)')
    // 离线队列入队/flush
    expect(createSale).toContain("from '@/native/offline-queue'")
    expect(createSale).toContain('queueOfflineFlowWrite(')
    expect(createSale).toContain('flushOfflineFlowQueue(')
    expect(createSale).toContain('makeFlowIdempotencyKey(')
    // 风险确认
    expect(createSale).toContain('confirmFlowRisk(')
    expect(createSale).toContain("confirmFlowRisk('sale', 'createSale')")
    expect(createSale).toContain("confirmFlowRisk('sale', 'confirmReceipt')")
    expect(createSale).toContain("confirmFlowRisk('purchase', 'createPayment')")
    expect(createSale).toContain("confirmFlowRisk('purchase', 'createInStock')")
    // 快照恢复/保存
    expect(createSale).toContain('loadFlowSnapshot()')
    expect(createSale).toContain('saveFlowSnapshot(')
    expect(createSale).toContain('restoreFlowState(')
  })
})
