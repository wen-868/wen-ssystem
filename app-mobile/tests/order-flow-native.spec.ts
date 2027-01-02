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
  nextSaleFlowAction,
  nextPurchaseFlowAction,
  buildPickingTraceGroups,
  flowStageLabel,
  isGiftLine,
  shouldWarnBelowCost,
  shouldRepriceOnCustomerChange,
  aggregateProductBaseQty,
  canAddLineWithinStock,
  purchaseInStockRemainingFromRealDetail,
  validateTraceCode,
  assertFlowPayloadSafe,
} from '@/native/order-flow'

const read = (p: string): string => readFileSync(resolve(__dirname, p), 'utf8')
const createSale = read('../src/pages/sales/create-sale.vue')

describe('原生开单流程容器（MS-MOB-NATIVE-ORDER-FLOW-01）', () => {
  it('① 销售/采购细分阶段覆盖全链路，真实履约接口已接线；全局缺口如实声明', () => {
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
    // 销售单统一履约契约已提供拣货完成/配送派单真实接口，不再声明为阶段缺口
    expect(flowCapabilityGaps('sale')).toEqual([])
    expect(flowCapabilityGaps('purchase')).toEqual([])
    expect(FLOW_GLOBAL_GAPS.join('|')).toMatch(/推送/)
    expect(FLOW_GLOBAL_GAPS.join('|')).toMatch(/幂等/)
    expect(FLOW_GLOBAL_GAPS.join('|')).toMatch(/双人复核/)
    expect(FLOW_GLOBAL_GAPS.join('|')).toMatch(/真机/)
  })

  it('② 真实后端状态优先映射到流程阶段（履约/采购状态，不依赖本地 ref）', () => {
    expect(resolveFlowStage({ kind: 'sale', status: 'PENDING_SHIP' }).stage).toBe('accepted')
    expect(resolveFlowStage({ kind: 'sale', status: 'ACCEPTED' }).stage).toBe('accepted')
    expect(resolveFlowStage({ kind: 'sale', status: 'DELIVERING' }).stage).toBe('delivering')
    expect(resolveFlowStage({ kind: 'sale', status: 'DELIVERED' }).stage).toBe('delivered')
    expect(resolveFlowStage({ kind: 'sale', status: 'UNPAID' }).stage).toBe('payment')
    expect(resolveFlowStage({ kind: 'sale', status: 'PAID' }).stage).toBe('completed')
    expect(resolveFlowStage({ kind: 'sale', docKey: 'sale_receipt' }).uiStage).toBe(3)
    // 销售单统一履约真实状态
    expect(resolveFlowStage({ kind: 'sale', fulfillmentStatus: 'WAREHOUSE_PENDING' })).toMatchObject({ stage: 'accepted', uiStage: 1 })
    expect(resolveFlowStage({ kind: 'sale', fulfillmentStatus: 'PICKING' })).toMatchObject({ stage: 'picking', uiStage: 1 })
    expect(resolveFlowStage({ kind: 'sale', fulfillmentStatus: 'DELIVERY_PENDING' })).toMatchObject({ stage: 'deliveryDispatch', uiStage: 2 })
    expect(resolveFlowStage({ kind: 'sale', fulfillmentStatus: 'DELIVERY_ASSIGNED' })).toMatchObject({ stage: 'deliveryDispatch', uiStage: 2 })
    expect(resolveFlowStage({ kind: 'sale', fulfillmentStatus: 'DELIVERING' })).toMatchObject({ stage: 'delivering', uiStage: 2 })
    expect(resolveFlowStage({ kind: 'sale', fulfillmentStatus: 'COLLECTION_PENDING' })).toMatchObject({ stage: 'payment', uiStage: 3 })
    expect(resolveFlowStage({ kind: 'sale', fulfillmentStatus: 'COMPLETED' })).toMatchObject({ stage: 'completed', uiStage: 3 })
    // 先收款后配送：未送达不得误报完成
    expect(resolveFlowStage({ kind: 'sale', fulfillmentStatus: 'COLLECTION_PENDING', collectionStatus: 'PAID' }).stage).toBe('payment')
    // 采购订单真实状态（DRAFT → PENDING → APPROVED → 入库 → 付款）
    expect(resolveFlowStage({ kind: 'purchase', status: 'DRAFT' })).toMatchObject({ stage: 'submitted', uiStage: 1 })
    expect(resolveFlowStage({ kind: 'purchase', status: 'PENDING' }).stage).toBe('accepted')
    expect(resolveFlowStage({ kind: 'purchase', status: 'APPROVED', warehouseStatus: 'PARTIAL' })).toMatchObject({ stage: 'inbound', uiStage: 2 })
    expect(resolveFlowStage({ kind: 'purchase', status: 'APPROVED', warehouseStatus: 'FULL' })).toMatchObject({ stage: 'payment', uiStage: 3 })
    // R8 三态：0 入库（warehouseStatus 为空）不得误报 PARTIAL，应停留在入库阶段；部分入库 PARTIAL；全部入库 payment
    expect(resolveFlowStage({ kind: 'purchase', status: 'APPROVED', warehouseStatus: '' })).toMatchObject({ stage: 'inbound', uiStage: 2 })
    expect(resolveFlowStage({ kind: 'purchase', status: 'APPROVED', warehouseStatus: 'PARTIAL' })).toMatchObject({ stage: 'inbound', uiStage: 2 })
    expect(resolveFlowStage({ kind: 'purchase', status: 'APPROVED', warehouseStatus: 'FULL' })).toMatchObject({ stage: 'payment', uiStage: 3 })
    // 付款后已结清（PAID）：不再返回 goPayment，避免重复付款（门2 R7）
    expect(nextPurchaseFlowAction({ hasOrder: true, orderStatus: 'PAID', paidAmount: 599, unpaidAmount: 0 })).toBeNull()
    expect(nextPurchaseFlowAction({ hasOrder: true, orderStatus: 'COMPLETED', paidAmount: 599, unpaidAmount: 0 })).toBeNull()
    // APPROVED 且未付款：仍返回 goPayment（付款后由真实状态读回决定）
    expect(nextPurchaseFlowAction({ hasOrder: true, orderStatus: 'APPROVED', warehouseStatus: 'FULL', unpaidAmount: 599 })).toBe('goPayment')
    // 兼容旧状态口径
    expect(resolveFlowStage({ kind: 'purchase', status: 'INBOUND' }).stage).toBe('inbound')
    expect(resolveFlowStage({ kind: 'purchase', docKey: 'pur_payment' }).uiStage).toBe(3)
  })

  it('③ 刷新/重进恢复：只接受真实单据状态；快照/单据 tab 不得伪造已推进阶段', () => {
    const snapshot = { version: 1 as const, kind: 'sale' as const, docKey: 'sale_ticket', billNo: 'B1', stage: 'picking', uiStage: 1, savedAt: 1 }
    const withReal = restoreFlowState({ kind: 'sale', docKey: 'sale_ticket', billNo: 'B1', status: 'DELIVERING', snapshot })
    expect(withReal.stage).toBe('delivering')
    // 无真实状态（status:null 等）时即使有快照或 sale_ticket 入口也只能是开单
    const fromSnap = restoreFlowState({ kind: 'sale', docKey: 'sale_ticket', billNo: 'B1', status: null, snapshot })
    expect(fromSnap.stage).toBe('draft')
    const mismatched = restoreFlowState({ kind: 'sale', docKey: 'sale_order', billNo: 'B1', status: null, snapshot })
    expect(mismatched.stage).toBe('draft')
    const realFulfillment = restoreFlowState({ kind: 'sale', docKey: 'sale_ticket', billNo: 'B1', fulfillmentStatus: 'DELIVERING', snapshot })
    expect(realFulfillment.stage).toBe('delivering')
  })

  it('④ 高风险动作统一二次确认；动作/端点对齐真实履约与采购接口；幂等协议如实标记未验证', () => {
    const saleActions = flowActions('sale')
    expect(saleActions.find((a) => a.action === 'createSale')).toMatchObject({ endpoint: '/api/store/sale-bills', requiresConfirm: true, risk: 'high' })
    expect(saleActions.find((a) => a.action === 'receiveOrder')?.endpoint).toBe('/api/store/sale-bills/:billNo/fulfillment/receive')
    expect(saleActions.find((a) => a.action === 'completePicking')?.endpoint).toBe('/api/store/sale-bills/:billNo/fulfillment/picking-complete')
    expect(saleActions.find((a) => a.action === 'assignDelivery')?.endpoint).toBe('/api/store/sale-bills/:billNo/fulfillment/assign-delivery')
    expect(saleActions.find((a) => a.action === 'startDelivery')?.endpoint).toBe('/api/store/sale-bills/:billNo/fulfillment/start-delivery')
    expect(saleActions.find((a) => a.action === 'completeDelivery')).toMatchObject({ endpoint: '/api/store/sale-bills/:billNo/fulfillment/complete-delivery', requiresConfirm: true })
    expect(saleActions.find((a) => a.action === 'confirmReceipt')?.endpoint).toBe('/api/store/sale-bills/:billNo/offline-payment')
    const purchaseActions = flowActions('purchase')
    expect(purchaseActions.find((a) => a.action === 'submitOrder')?.endpoint).toBe('/api/admin/purchase-orders/:orderNo/submit')
    expect(purchaseActions.find((a) => a.action === 'approveOrder')?.endpoint).toBe('/api/admin/purchase-orders/:orderNo/approve')
    expect(purchaseActions.find((a) => a.action === 'inStock')?.endpoint).toBe('/api/admin/purchase-orders/:orderNo/in-stock')
    expect(purchaseActions.find((a) => a.action === 'createPayment')?.endpoint).toBe('/api/admin/payments-new')
    expect(riskForAction('sale', 'createDraft')?.requiresConfirm).toBe(false)
    expect(riskForAction('sale', 'receiveOrder')?.requiresConfirm).toBe(false)
    expect(riskForAction('sale', 'completeDelivery')?.requiresConfirm).toBe(true)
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

  it('⑩ create-sale 接线：真实状态读回/真实履约动作/采购动作/多行/赠送/追溯/离线/风险确认', () => {
    expect(createSale).toContain("from '@/native/order-flow'")
    expect(createSale).toContain('resolveFlowStage(')
    expect(createSale).toContain('restoreFlowState(')
    expect(createSale).toContain('nextSaleFlowAction(')
    expect(createSale).toContain('nextPurchaseFlowAction(')
    expect(createSale).toContain('flowActions(')
    expect(createSale).toContain('riskForAction(')
    expect(createSale).toContain('flowIdempotencyContract(')
    expect(createSale).toContain('SALE_UI_STEPS.map')
    // 不再用 status:null 或本地快照伪造恢复；快照只存单据号并须重读真实接口
    expect(createSale).not.toContain('status: null')
    expect(createSale).toContain('loadFlowSnapshot()')
    expect(createSale).toContain('saveFlowSnapshot(')
    expect(createSale).toContain('loadSaleFlowState(')
    expect(createSale).toContain('loadPurchaseFlowState(')
    // 真实状态读回：履约详情 / 采购详情（含 404 回退旧详情）
    expect(createSale).toContain('salesApi.getFulfillment(')
    expect(createSale).toContain('purchaseApi.getOrderByNo(')
    // 真实动作接线：销售履约 5 动作 + 收款，采购提交/审核/入库
    expect(createSale).toContain('salesApi.receiveFulfillment(')
    expect(createSale).toContain('salesApi.completePicking(')
    expect(createSale).toContain('salesApi.assignDelivery(')
    expect(createSale).toContain('salesApi.startFulfillmentDelivery(')
    expect(createSale).toContain('salesApi.completeFulfillmentDelivery(')
    expect(createSale).toContain('salesApi.offlinePayment(')
    expect(createSale).toContain('purchaseApi.submitOrder(')
    expect(createSale).toContain('purchaseApi.approveOrder(')
    expect(createSale).toContain('purchaseApi.inStockOrder(')
    // 完成验收由同一登录操作人直接接续入库，不切角色、不停在可编辑入库表单。
    expect(createSale).toContain('async function remainingPurchaseInStockItems')
    expect(createSale).toMatch(
      /key === 'approveOrder'[\s\S]*?await purchaseApi\.approveOrder\(orderNo\)[\s\S]*?purchaseApi\.inStockOrder\(/,
    )
    expect(createSale).toContain('gatePurchaseAcceptAndStock')
    expect(createSale).toContain('buildPickingTraceGroups(')
    // 阶段不能靠点击流转卡片伪造
    expect(createSale).toContain('当前阶段由真实单据状态驱动')
    expect(createSale).toContain('async function runSaleFlowAction(')
    expect(createSale).toContain('async function runPurchaseFlowAction(')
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
    // 风险确认：高风险动作仍走确认卡
    expect(createSale).toContain('confirmFlowRisk(')
    expect(createSale).toContain("confirmFlowRisk('sale', 'createSale')")
    expect(createSale).toContain("confirmFlowRisk('sale', 'confirmReceipt')")
    expect(createSale).toContain("confirmFlowRisk('purchase', 'createPayment')")
    expect(createSale).toContain("confirmFlowRisk('purchase', 'createInStock')")
  })

  it('⑫ R9 采购入库按真实明细计算 remaining（0/部分/全部）：仅提交 remaining，remaining<=0 跳过', () => {
    // 0 入库：全部未入库，按整单 remaining 提交
    expect(purchaseInStockRemainingFromRealDetail([
      { skuId: 10, totalBottleQty: 1, inStockedQty: 0 },
      { skuId: 2, totalBottleQty: 1, inStockedQty: 0 },
    ])).toEqual([
      { skuId: 10, boxQty: 0, bottleQty: 1, inputQty: 1, totalBottleQty: 1, inStockedQty: 0, remainingBottleQty: 1 },
      { skuId: 2, boxQty: 0, bottleQty: 1, inputQty: 1, totalBottleQty: 1, inStockedQty: 0, remainingBottleQty: 1 },
    ])
    // 部分入库：仅第一行 1/1，第二行 0/1 → 只提交第二行（第一行 remaining=0 跳过）
    expect(purchaseInStockRemainingFromRealDetail([
      { skuId: 10, totalBottleQty: 1, inStockedQty: 1 },
      { skuId: 2, totalBottleQty: 1, inStockedQty: 0 },
    ])).toEqual([
      { skuId: 2, boxQty: 0, bottleQty: 1, inputQty: 1, totalBottleQty: 1, inStockedQty: 0, remainingBottleQty: 1 },
    ])
    // 全部入库：无 remaining → 空数组（页面须提示无需再次提交）
    expect(purchaseInStockRemainingFromRealDetail([
      { skuId: 10, totalBottleQty: 2, inStockedQty: 2 },
      { skuId: 2, totalBottleQty: 1, inStockedQty: 1 },
    ])).toEqual([])
    // 超额入库（inStockedQty > total）不产生负数 remaining，跳过
    expect(purchaseInStockRemainingFromRealDetail([
      { skuId: 10, totalBottleQty: 1, inStockedQty: 3 },
    ])).toEqual([])
    // 箱/散瓶换算：1 箱 = 24 瓶，25 瓶 remaining → box 1 + bottle 1
    expect(purchaseInStockRemainingFromRealDetail([
      { skuId: 10, totalBottleQty: 25, inStockedQty: 0 },
    ], 24)).toEqual([
      { skuId: 10, boxQty: 1, bottleQty: 1, inputQty: 25, totalBottleQty: 25, inStockedQty: 0, remainingBottleQty: 25 },
    ])
  })

  it('⑬ R9 页面接线：采购入库提交前按真实明细重读 remaining，不再按 saleItems 整单量提交', () => {
    expect(createSale).toContain('purchaseInStockRemainingFromRealDetail(')
    expect(createSale).toContain('getOrderByNo(orderNo)')
    expect(createSale).toContain('remainingBottleQty')
    // 页面内直接使用 remainingBottleQty 计算/过滤（helper 的返回字段由 ⑫ 覆盖）
    expect(createSale).toContain('remainingBottleQty > 0')
    // 仅提交 remaining：不得再按 saleItems 汇总整单瓶数提交入库
    expect(createSale).toMatch(
      /key === 'inStock'.*?remainingPurchaseInStockItems\(orderNo\)[\s\S]*?purchaseApi\.inStockOrder\([^)]*items:\s*stockItems\s*\}\)/s,
    )
    expect(createSale).not.toContain('cur.boxQty += Number(item.boxQty || 0)')
    expect(createSale).toContain('remaining<=0')
  })

  it('⑭ 输入动作/追溯/离线/风险确认回归（⑪ 汇合，保持覆盖不劣化）', () => {
    // ④ 库存校验按同一商品所有行汇总，拆行不可绕过
    expect(aggregateProductBaseQty([
      { productId: 10, bottleQty: 1 },
      { productId: 10, bottleQty: 2 },
      { productId: 11, bottleQty: 3 },
    ], 10)).toBe(3)
    // ⑤ 追溯码防重/防错行
    expect(validateTraceCode('T1', [{ traceCodes: ['T1'] }, { traceCodes: [] }], 1)).toMatchObject({ ok: false, reason: 'duplicate_other_row' })
    // ⑥ 离线 payload 脱敏键
    expect(assertFlowPayloadSafe({ token: 'x' })).toMatchObject({ ok: false })
    expect(assertFlowPayloadSafe({ remark: 'x' })).toMatchObject({ ok: true })
  })

  it('⑮ 下一真实动作判定：销售仅按真实履约/收款状态，采购按真实订单/入库状态；追溯码分组去重', () => {
    expect(nextSaleFlowAction({ hasBill: false })).toBe('createSale')
    expect(nextSaleFlowAction({ hasBill: true, fulfillmentStatus: 'WAREHOUSE_PENDING' })).toBe('receiveOrder')
    expect(nextSaleFlowAction({ hasBill: true, fulfillmentStatus: 'PICKING' })).toBe('completePicking')
    expect(nextSaleFlowAction({ hasBill: true, fulfillmentStatus: 'DELIVERY_PENDING' })).toBe('assignDelivery')
    expect(nextSaleFlowAction({ hasBill: true, fulfillmentStatus: 'DELIVERY_ASSIGNED' })).toBe('startDelivery')
    expect(nextSaleFlowAction({ hasBill: true, fulfillmentStatus: 'DELIVERING' })).toBe('completeDelivery')
    expect(nextSaleFlowAction({ hasBill: true, fulfillmentStatus: 'COLLECTION_PENDING' })).toBe('confirmReceipt')
    expect(nextSaleFlowAction({ hasBill: true, fulfillmentStatus: 'COMPLETED' })).toBeNull()
    expect(nextSaleFlowAction({ hasBill: true, collectionStatus: 'PAID' })).toBeNull()
    expect(nextSaleFlowAction({ hasBill: true, businessStatus: 'CREATED', collectionStatus: 'UNPAID' })).toBe('confirmReceipt')
    expect(nextPurchaseFlowAction({ hasOrder: false })).toBe('createOrder')
    expect(nextPurchaseFlowAction({ hasOrder: true, orderStatus: 'DRAFT' })).toBe('submitOrder')
    expect(nextPurchaseFlowAction({ hasOrder: true, orderStatus: 'PENDING' })).toBe('approveOrder')
    expect(nextPurchaseFlowAction({ hasOrder: true, orderStatus: 'APPROVED', warehouseStatus: 'PARTIAL' })).toBe('inStock')
    expect(nextPurchaseFlowAction({ hasOrder: true, orderStatus: 'APPROVED', warehouseStatus: 'FULL' })).toBe('goPayment')
    expect(flowStageLabel('sale', 'deliveryDispatch')).toBe('配送派单')
    const groups = buildPickingTraceGroups([
      { skuId: 10, traceCodes: ['T1'] },
      { productId: 10, traceCodes: ['T2', 'T1'] },
      { skuId: 11, traceCodes: [] },
      { skuId: 12, traceCodes: ['T9'] },
    ])
    expect(groups).toEqual([
      { skuId: 10, codes: ['T1', 'T2'] },
      { skuId: 12, codes: ['T9'] },
    ])
  })
})
