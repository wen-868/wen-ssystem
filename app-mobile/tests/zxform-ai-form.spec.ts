/**
 * MS-MOB-ZXFORM-AI-FORM-01 · AI 写入复用同一 ZXForm FormModel 与审核链
 *
 * 覆盖：AI 意图白名单/归一/拒绝、同源模板与 FormModel、统一确认卡只读视图与状态机、
 * 确认/取消/撤销、未确认不落库、权限守门（401/403）、幂等键与重放、既有提交链
 * （createFormSetSubmitter / sale outbox）、审计事件、AI 失败不影响人工页面、静态守卫。
 */
import { describe, it, expect, beforeEach, afterEach, vi } from 'vitest'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { createTestDb, type NodeSqliteTestDb } from './helpers/test-db'
import { openLocalDatabaseWithMigrations } from '../src/offline/db/test-only'
import { FormRegistry } from '../src/zxform/core/registry'
import { FormModel } from '../src/zxform/core/model'
import { FORMSET_FORM_KEYS, resolveFormSetDefinition, type FormSetKey } from '../src/zxform/templates/form-set'
import { SALE_CREATE_DEFINITION } from '../src/zxform/templates/sale-create'
import { buildFormSetPayload } from '../src/zxform/formset-bridge'
import { makeFormSetIdempotencyKey, getFormSetLocalDocument, listFormSetLocalDocuments } from '../src/offline/repositories/form-documents'
import { makeSaleIdempotencyKey, getSaleLocalDocument } from '../src/offline/repositories/sale-documents'
import { getOutboxRow, listOutboxRows, updateOutboxRow } from '../src/offline/repositories/outbox-repo'
import {
    AI_FORM_KEYS,
    aiFormGateCodes,
    aiFormIdempotencyKey,
    buildAiConfirmView,
    buildAiFormModel,
    buildAiFormPayload,
    buildEntryAiIntent,
    canAiFormUndo,
    clearAiFormIntent,
    clickAiFormConfirm,
    consumeAiFormIntent,
    createAiFormController,
    createAiReadonlyBridge,
    decodeAiIntentParam,
    guardAiFormSubmit,
    normalizeAiIntent,
    peekAiFormIntent,
    resolveAiConfirmAction,
    resolveAiFormOnline,
    resolveAiFormDefinition,
    stageAiFormIntent,
    type AiActionIntent,
} from '../src/zxform/ai-form-bridge'

const apiMocks = vi.hoisted(() => ({
    createOrder: vi.fn(),
    createInStock: vi.fn(),
    saleReturnCreate: vi.fn(),
    purchaseReturnCreate: vi.fn(),
    receiptCreate: vi.fn(),
    paymentCreate: vi.fn(),
    stockCheckCreate: vi.fn(),
    inventoryAdjust: vi.fn(),
    customerManageCreate: vi.fn(),
    customerAdminCreate: vi.fn(),
    supplierCreate: vi.fn(),
    submitOfflineOrders: vi.fn(),
}))

vi.mock('../src/api/modules/purchase', () => ({
    purchaseApi: { createOrder: apiMocks.createOrder, createInStock: apiMocks.createInStock },
}))
vi.mock('../src/api/modules/returns', () => ({
    saleReturnApi: { create: apiMocks.saleReturnCreate },
    purchaseReturnApi: { create: apiMocks.purchaseReturnCreate },
}))
vi.mock('../src/api/modules/receipts', () => ({ receiptApi: { create: apiMocks.receiptCreate } }))
vi.mock('../src/api/modules/finance', () => ({ paymentNewApi: { create: apiMocks.paymentCreate } }))
vi.mock('../src/api/modules/stock-check', () => ({ stockCheckApi: { create: apiMocks.stockCheckCreate } }))
vi.mock('../src/api/modules/inventory', () => ({ inventoryApi: { adjust: apiMocks.inventoryAdjust } }))
vi.mock('../src/api/modules/customers', () => ({
    customersApi: { createMemberManage: apiMocks.customerManageCreate, create: apiMocks.customerAdminCreate },
}))
vi.mock('../src/api/modules/suppliers', () => ({ supplierApi: { create: apiMocks.supplierCreate } }))
vi.mock('../src/api/modules/sync', () => ({ syncApi: { submitOfflineOrders: apiMocks.submitOfflineOrders } }))

const APP_MOBILE_DIR = fileURLToPath(new URL('..', import.meta.url))
const readSrc = (rel: string): string => readFileSync(join(APP_MOBILE_DIR, rel), 'utf8')
const TENANT = 'tenant-ai-form'

const ORDER_ITEM = { sku_id: 101, sku_name: '商品A', input_unit: '件', input_qty: 2, unit_price: 10, main_unit: '件' }

function makeIntent(formKey: string, fields: Record<string, unknown>, items: Array<Record<string, unknown>> = [], extra: Record<string, unknown> = {}): AiActionIntent {
    return normalizeAiIntent(
        { actionId: `act-${formKey}`, formKey, fields, items, ...extra },
        { tenantId: TENANT },
    )
}

function purchaseIntent(extra: Record<string, unknown> = {}): AiActionIntent {
    return makeIntent(
        'purchase.create',
        { supplierId: 7, supplierName: '供A', storeId: 9, storeName: '福田店', remark: 'AI 采购', orderDate: '2026-12-19' },
        [ORDER_ITEM],
        extra,
    )
}

const ACTOR = { hasSession: true, tenantId: TENANT, permissions: ['purchase:create', 'sale:create', 'inventory:create', 'inventory:adjust', 'customer:create', 'sale:return', 'inventory:inbound'] }

beforeEach(() => {
    for (const fn of Object.values(apiMocks)) fn.mockReset()
    clearAiFormIntent()
})

describe('AI 意图白名单与同源模板（不另造 AI 表单）', () => {
    it('AI 可触发白名单 = 8 族 + sale.create；模板定义与人工表单同源同哈希', () => {
        expect(AI_FORM_KEYS).toEqual(['sale.create', ...FORMSET_FORM_KEYS])
        expect(resolveAiFormDefinition('sale.create')).toBe(SALE_CREATE_DEFINITION)
        for (const key of FORMSET_FORM_KEYS) {
            expect(resolveAiFormDefinition(key)).toEqual(resolveFormSetDefinition(key))
        }
        // 同一模板注册哈希与人工一致（不同注册表避免重复注册）
        const humanRegistry = new FormRegistry()
        const aiRegistry = new FormRegistry()
        for (const key of FORMSET_FORM_KEYS) {
            expect(aiRegistry.register(resolveAiFormDefinition(key))).toBe(humanRegistry.register(resolveFormSetDefinition(key)))
        }
        expect(() => resolveAiFormDefinition('unknown.form' as any)).toThrow(/AI 不可触发/)
    })

    it('权限门与人工入口逐字一致（含 null 无码与 party 变体差异）', () => {
        expect(aiFormGateCodes('sale.create')).toEqual(['sale:create'])
        expect(aiFormGateCodes('purchase.create')).toEqual(['purchase:create'])
        expect(aiFormGateCodes('purchase.inbound')).toEqual(['inventory:inbound'])
        expect(aiFormGateCodes('sale.return')).toBeNull()
        expect(aiFormGateCodes('purchase.return')).toEqual(['sale:return'])
        expect(aiFormGateCodes('finance.receipt')).toEqual(['sale:create'])
        expect(aiFormGateCodes('finance.payment')).toBeNull()
        expect(aiFormGateCodes('inventory.adjust')).toEqual(['inventory:create', 'inventory:adjust'])
        expect(aiFormGateCodes('party.master', 'customer')).toEqual(['customer:create'])
        expect(aiFormGateCodes('party.master', 'supplier')).toBeNull()
    })

    it('normalizeAiIntent：字段/明细别名归一、租户只取会话、元素对象展开、未知字段忽略并记录', () => {
        const intent = normalizeAiIntent(
            {
                actionId: 'act-1',
                tool: 'createPurchaseOrder',
                preview: { operation: '创建采购单', summary: 'AI 采购单' },
                fields: {
                    supplier_id: 7,
                    supplier_name: '供A',
                    store: { id: 9, name: '福田店' },
                    order_date: '2026-12-19',
                    notAField: 'x',
                },
                items: [{ sku_id: 101, sku_name: '商品A', input_unit: '件', input_qty: 2, unit_price: 10 }],
            },
            { tenantId: TENANT },
        )
        expect(intent.formKey).toBe('purchase.create')
        expect(intent.tenantId).toBe(TENANT)
        expect(intent.clientId).toBe('ai-purchase-create-act-1')
        expect(intent.fields).toMatchObject({ supplierId: 7, supplierName: '供A', storeId: 9, storeName: '福田店', orderDate: '2026-12-19' })
        expect(intent.fields).not.toHaveProperty('notAField')
        expect(intent.items[0]).toMatchObject({ skuId: 101, skuName: '商品A', inputUnit: '件', inputQty: 2, unitPrice: 10 })
        expect(intent.ignoredFields).toContain('notAField')
        expect(intent.reason).toBe('AI 采购单')
    })

    it('normalizeAiIntent 拒绝条件：表外 formKey、缺 actionId、无租户、租户不一致、可执行型确认', () => {
        expect(() => normalizeAiIntent({ actionId: 'a', formKey: 'unknown.form' }, { tenantId: TENANT })).toThrow(/AI 不可触发/)
        expect(() => normalizeAiIntent({ formKey: 'purchase.create' }, { tenantId: TENANT })).toThrow(/actionId/)
        expect(() => normalizeAiIntent({ actionId: 'a', formKey: 'purchase.create' }, {})).toThrow(/租户/)
        expect(() => normalizeAiIntent({ actionId: 'a', formKey: 'purchase.create', tenantId: 'other-tenant' }, { tenantId: TENANT })).toThrow(/租户/)
        expect(() => normalizeAiIntent({ actionId: 'a', formKey: 'purchase.create', executable: true }, { tenantId: TENANT })).toThrow(/可执行型/)
    })

    it('party.master 变体与 sale.create 均可归一，且 clientId 由 actionId 确定性生成', () => {
        const supplier = normalizeAiIntent({ actionId: 'a1', formKey: 'party.master', variant: 'supplier', fields: { name: '供A' } }, { tenantId: TENANT })
        expect(supplier.variant).toBe('supplier')
        const customer = normalizeAiIntent({ actionId: 'a2', formKey: 'party.master', fields: { name: '张三', mobile: '13800138000' } }, { tenantId: TENANT })
        expect(customer.variant).toBe('customer')
        const sale = normalizeAiIntent({ actionId: 'a3', formKey: 'sale.create', fields: { customerName: '客户A' }, items: [ORDER_ITEM] }, { tenantId: TENANT })
        expect(sale.formKey).toBe('sale.create')
        expect(sale.clientId).toBe('ai-sale-create-a3')
    })
})

describe('AI 意图 → 同一 FormModel / 载荷（同一校验与计算口径）', () => {
    it('purchase.create：字段与明细进入 FormModel，金额走 @zhixiang/calc 同一公式，校验与人工一致', () => {
        const intent = makeIntent(
            'purchase.create',
            { supplierId: 7, supplierName: '供A', storeId: 9, storeName: '福田店' },
            [{ sku_id: 101, sku_name: '商品A', input_unit: '箱', input_qty: 2, unit_price: 5, main_unit: '件', units: [{ name: '件', baseFactor: 1, isBase: true, isMain: true }, { name: '箱', baseFactor: 10 }] }],
        )
        const model = buildAiFormModel(intent)
        expect(model.definition.formKey).toBe('purchase.create')
        expect(model.getValue('supplierId')).toBe(7)
        expect(model.getValue('storeName')).toBe('福田店')
        expect(model.getValue('itemCount')).toBe(1)
        const row = model.getRows('items')[0]
        expect(row.inputQty).toBe(2)
        expect(row.baseQty).toBe(20)
        expect(row.amount).toBe(100)
        expect(model.validate().valid).toBe(true)
        // 同一校验：缺门店即失败（与人工模板一致）
        const bad = buildAiFormModel(makeIntent('purchase.create', { supplierId: 7, supplierName: '供A', storeId: 0 }, [ORDER_ITEM]))
        const res = bad.validate()
        expect(res.valid).toBe(false)
        expect((res.errors.storeName || []).join(' ')).toContain('请选择门店')
    })

    it('载荷与人工 buildFormSetPayload 逐字段一致；不再单独拼一套 AI 提交格式', () => {
        const intent = purchaseIntent()
        const model = buildAiFormModel(intent)
        const aiBuilt = buildAiFormPayload(intent, model)
        const humanBuilt = buildFormSetPayload('purchase.create', model.values, model.getRows('items'))
        expect(aiBuilt.formKey).toBe('purchase.create')
        expect(aiBuilt.payload).toEqual(humanBuilt.payload)
        expect(aiBuilt.items).toEqual(humanBuilt.items)
        expect(aiBuilt.payload).toMatchObject({ supplierId: 7, supplierName: '供A', storeId: 9, expectedDate: '2026-12-19' })
    })

    it('sale.create：同一 SALE_CREATE_DEFINITION 与 FormModel，载荷走 buildSaleOrderPayload', () => {
        const intent = makeIntent(
            'sale.create',
            { customerId: 3, customerName: '客户A', storeId: 9, storeName: '福田店', saleType: 'CASH', remark: 'AI 销售' },
            [ORDER_ITEM],
        )
        const model = buildAiFormModel(intent)
        expect(model.definition).toBe(SALE_CREATE_DEFINITION)
        expect(model.getValue('itemCount')).toBe(1)
        expect(model.validate().valid).toBe(true)
        const built = buildAiFormPayload(intent, model)
        expect(built.saleDoc).toBeTruthy()
        expect(built.payload).toMatchObject({ clientId: intent.clientId, customerName: '客户A', storeId: 9, saleType: 'CASH' })
        expect((built.payload.items as any[])[0]).toMatchObject({ skuId: 101, quantity: 2, unitPrice: 10 })
    })

    it('确认视图只读：字段统一 disabled/readonly，桥接 editable=false（复用 ZxFormSection 渲染）', () => {
        const intent = purchaseIntent()
        const model = buildAiFormModel(intent)
        const view = buildAiConfirmView(model)
        const fields = view.sections.flatMap((s) => s.fields)
        expect(fields.length).toBeGreaterThan(0)
        expect(fields.every((f) => f.disabled === true && f.readonly === true)).toBe(true)
        expect(fields.find((f) => f.key === 'supplierName')?.value).toBe('供A')
        const readonly = createAiReadonlyBridge('purchase.create', model)
        expect(readonly.bridge.editable).toBe(false)
        expect(String(readonly.bridge.call('derived', 'itemCount', 'x'))).toBe('1')
        expect(String(readonly.bridge.call('derived', 'totalAmount', 'x'))).toContain('20.00')
    })
})

describe('幂等键（与 FORM-SET-02 outbox 稳定键一致）', () => {
    it('8 族稳定键 = makeFormSetIdempotencyKey(tenantId, formKey, clientId)，不含内容/actionId；sale.create 同 sale 键', () => {
        for (const key of FORMSET_FORM_KEYS) {
            const intent = makeIntent(key, { name: '测试', title: '标题' }, [], { actionId: 'act-key' })
            expect(aiFormIdempotencyKey(intent)).toBe(makeFormSetIdempotencyKey(TENANT, key as FormSetKey, intent.clientId))
            expect(buildAiFormModel(intent).getValue('idempotencyKey')).toBe(aiFormIdempotencyKey(intent))
        }
        const sale = makeIntent('sale.create', { customerName: '客户' }, [ORDER_ITEM], { actionId: 'act-sale' })
        expect(aiFormIdempotencyKey(sale)).toBe(makeSaleIdempotencyKey(TENANT, sale.clientId))
        // 同 clientId 内容变化不改键
        const same = makeIntent('purchase.create', { supplierId: 8, supplierName: '供B', storeId: 9, storeName: '店' }, [ORDER_ITEM])
        const first = makeIntent('purchase.create', { supplierId: 7, supplierName: '供A', storeId: 9, storeName: '店', remark: 'A' }, [ORDER_ITEM])
        const again = makeIntent('purchase.create', { supplierId: 7, supplierName: '供A', storeId: 9, storeName: '店', remark: 'B' }, [ORDER_ITEM])
        expect(aiFormIdempotencyKey(again)).toBe(aiFormIdempotencyKey(first))
        expect(aiFormIdempotencyKey(same)).toBe(aiFormIdempotencyKey(first))
    })
})

describe('统一确认卡状态机：确认/取消/撤销/提交（走既有 createFormSetSubmitter）', () => {
    it('未确认绝不落库：submit() → NOT_CONFIRMED，业务 API 零调用；确认后提交调用既有提交器并写回 serverNo', async () => {
        apiMocks.createOrder.mockResolvedValue({ purchaseNo: 'PO-AI-1', id: 11 })
        const intent = purchaseIntent()
        const audit: string[] = []
        const controller = createAiFormController(intent, {
            actor: ACTOR,
            previewOnly: true,
            auditSink: (ev) => audit.push(ev.event),
            now: () => '2026-12-19T00:00:00.000Z',
        })
        const before = await controller.submit()
        expect(before.ok).toBe(false)
        expect(before.errorCode).toBe('NOT_CONFIRMED')
        expect(apiMocks.createOrder).not.toHaveBeenCalled()
        expect(controller.state.status).toBe('pending')
        expect(audit).not.toContain('ai.form.submit.started')

        expect((await controller.confirm()).ok).toBe(true)
        const res = await controller.submit()
        expect(res.ok).toBe(true)
        expect(res.serverNo).toBe('PO-AI-1')
        expect(controller.state.status).toBe('submitted')
        expect(apiMocks.createOrder).toHaveBeenCalledTimes(1)
        const arg = apiMocks.createOrder.mock.calls[0][0]
        expect(arg).toMatchObject({ supplierId: 7, supplierName: '供A', storeId: 9, expectedDate: '2026-12-19' })
        expect(arg).not.toHaveProperty('storeName')
        expect(arg.items[0]).toMatchObject({ skuId: 101, skuName: '商品A', inputQty: 2, unitPrice: 10 })
        expect(audit).toEqual(expect.arrayContaining(['ai.form.intent.received', 'ai.form.model.filled', 'ai.form.confirmed', 'ai.form.submit.started', 'ai.form.submitted']))
    })

    it('取消：pending/confirmed 可取消且不落库；review-only 确认链 cancel 被调用；取消后 submit 拒绝', async () => {
        const intent = purchaseIntent({ confirmationId: 'conf-1', reviewMode: 'ai_base' })
        const reviewCancel = vi.fn().mockResolvedValue({ success: true })
        const reviewConfirm = vi.fn().mockResolvedValue({ success: true })
        const controller = createAiFormController(intent, {
            actor: ACTOR,
            previewOnly: true,
            reviewChain: { confirm: reviewConfirm, cancel: reviewCancel },
        })
        expect((await controller.confirm()).ok).toBe(true)
        expect((await controller.cancel()).ok).toBe(true)
        expect(reviewCancel).toHaveBeenCalledWith('conf-1')
        expect(reviewCancel).toHaveBeenCalledTimes(1)
        expect(controller.state.status).toBe('cancelled')
        const res = await controller.submit()
        expect(res.ok).toBe(false)
        expect(res.errorCode).toBe('NOT_CONFIRMED')
        expect(apiMocks.createOrder).not.toHaveBeenCalled()
        expect(reviewConfirm).not.toHaveBeenCalled()
        expect(controller.state.auditEvents.map((e) => e.event)).toContain('ai.form.cancelled')
    })

    it('review-only 确认链：提交前调用 confirm(confirmationId)；确认链失败则不落库', async () => {
        apiMocks.createOrder.mockResolvedValue({ purchaseNo: 'PO-AI-2', id: 12 })
        const reviewConfirm = vi.fn().mockResolvedValue({ success: true })
        const controller = createAiFormController(purchaseIntent({ confirmationId: 'conf-2', reviewMode: 'ai_base' }), {
            actor: ACTOR,
            previewOnly: true,
            reviewChain: { confirm: reviewConfirm },
        })
        await controller.confirm()
        const res = await controller.submit()
        expect(res.ok).toBe(true)
        expect(reviewConfirm).toHaveBeenCalledWith('conf-2')
        expect(apiMocks.createOrder).toHaveBeenCalledTimes(1)

        apiMocks.createOrder.mockClear()
        const failing = createAiFormController(purchaseIntent({ confirmationId: 'conf-3', reviewMode: 'ai_base' }), {
            actor: ACTOR,
            previewOnly: true,
            reviewChain: { confirm: vi.fn().mockRejectedValue(new Error('审核拒绝')) },
        })
        await failing.confirm()
        const failed = await failing.submit()
        expect(failed.ok).toBe(false)
        expect(failed.errorCode).toBe('REVIEW_CONFIRM_FAILED')
        expect(apiMocks.createOrder).not.toHaveBeenCalled()
        expect(failing.state.status).toBe('confirmed')
    })

    it('失败/冲突可重试同幂等键：第一次 409 冲突失败，第二次成功，两次调用同一 idempotencyKey', async () => {
        apiMocks.createOrder
            .mockRejectedValueOnce(Object.assign(new Error('库存不足'), { statusCode: 409, code: 'INSUFFICIENT_STOCK' }))
            .mockResolvedValueOnce({ purchaseNo: 'PO-AI-3', id: 13 })
        const controller = createAiFormController(purchaseIntent(), { actor: ACTOR, previewOnly: true })
        await controller.confirm()
        const r1 = await controller.submit()
        expect(r1.ok).toBe(false)
        expect(r1.errorCode).toBe('INSUFFICIENT_STOCK')
        expect(controller.state.status).toBe('failed')
        expect(controller.state.confirmed).toBe(true)
        const r2 = await controller.submit()
        expect(r2.ok).toBe(true)
        expect(r2.serverNo).toBe('PO-AI-3')
        expect(apiMocks.createOrder).toHaveBeenCalledTimes(2)
        expect(apiMocks.createOrder.mock.calls[0][0].idempotencyKey).toBe(apiMocks.createOrder.mock.calls[1][0].idempotencyKey)
        expect(apiMocks.createOrder.mock.calls[0][0].idempotencyKey).toBe(controller.idempotencyKey)
    })

    it('撤销：预览/已提交不可撤销（UNDO_UNAVAILABLE + 审计 undo.rejected）', async () => {
        apiMocks.createOrder.mockResolvedValue({ purchaseNo: 'PO-AI-4' })
        const controller = createAiFormController(purchaseIntent(), { actor: ACTOR, previewOnly: true })
        await controller.confirm()
        await controller.submit()
        const undo = await controller.undo()
        expect(undo.ok).toBe(false)
        expect(undo.errorCode).toBe('UNDO_UNAVAILABLE')
        expect(controller.state.status).toBe('submitted')
        expect(controller.state.auditEvents.map((e) => e.event)).toContain('ai.form.undo.rejected')
    })
})

describe('权限守门：未登录 401 / 无租户或无权 403，不落库', () => {
    async function expectDenied(actor: any, intent: AiActionIntent, status: number, code: string) {
        const controller = createAiFormController(intent, { actor, previewOnly: true })
        await controller.confirm()
        const res = await controller.submit()
        expect(res.ok).toBe(false)
        expect(res.status).toBe(status)
        expect(res.errorCode).toBe(code)
        expect(controller.state.status).toBe('confirmed')
        expect(controller.state.auditEvents.map((e) => e.event)).toContain('ai.form.permission.denied')
    }

    it('未登录 → 401 UNAUTHENTICATED；无租户 → 403 NO_TENANT；租户不一致 → 403 TENANT_MISMATCH', async () => {
        const intent = purchaseIntent()
        await expectDenied({ hasSession: false, tenantId: TENANT, permissions: ['purchase:create'] }, intent, 401, 'UNAUTHENTICATED')
        await expectDenied({ hasSession: true, tenantId: '', permissions: ['purchase:create'] }, intent, 403, 'NO_TENANT')
        await expectDenied({ hasSession: true, tenantId: 'other-tenant', permissions: ['purchase:create'] }, intent, 403, 'TENANT_MISMATCH')
        expect(apiMocks.createOrder).not.toHaveBeenCalled()
    })

    it('缺权限码 → 403 FORBIDDEN（权限未取到按失败关闭）；inventory.adjust 需两码全持', async () => {
        await expectDenied({ hasSession: true, tenantId: TENANT, permissions: [] }, purchaseIntent(), 403, 'FORBIDDEN')
        await expectDenied({ hasSession: true, tenantId: TENANT, permissions: null }, purchaseIntent(), 403, 'FORBIDDEN')
        const adjust = makeIntent('inventory.adjust', { storeId: 9, storeName: '店', adjustMode: 'CHECK', title: '盘点' })
        await expectDenied({ hasSession: true, tenantId: TENANT, permissions: ['inventory:adjust'] }, adjust, 403, 'FORBIDDEN')
        expect(apiMocks.createOrder).not.toHaveBeenCalled()
        expect(apiMocks.stockCheckCreate).not.toHaveBeenCalled()
    })

    it('守门函数直接校验；无码表单（sale.return）仍校验登录+租户，不伪造权限码', () => {
        const saleReturn = makeIntent('sale.return', { storeId: 9, storeName: '店' }, [ORDER_ITEM])
        expect(guardAiFormSubmit(saleReturn, { hasSession: true, tenantId: TENANT, permissions: [] }).ok).toBe(true)
        expect(guardAiFormSubmit(saleReturn, { hasSession: false, tenantId: TENANT, permissions: [] }).status).toBe(401)
        expect(guardAiFormSubmit(saleReturn, { hasSession: true, tenantId: '', permissions: [] }).status).toBe(403)
        expect(guardAiFormSubmit(purchaseIntent(), { hasSession: true, tenantId: TENANT, permissions: [] }).status).toBe(403)
    })

    it('有权限（含通配/域通配）时放行：sale.return 无码表单提交成功', async () => {
        apiMocks.saleReturnCreate.mockResolvedValue({ returnNo: 'XT-AI-1' })
        const intent = makeIntent('sale.return', { storeId: 9, storeName: '店', customerName: '散客' }, [ORDER_ITEM])
        const controller = createAiFormController(intent, { actor: { hasSession: true, tenantId: TENANT, permissions: [] }, previewOnly: true })
        await controller.confirm()
        const res = await controller.submit()
        expect(res.ok).toBe(true)
        expect(res.serverNo).toBe('XT-AI-1')
        expect(apiMocks.saleReturnCreate).toHaveBeenCalledTimes(1)
        expect(apiMocks.saleReturnCreate.mock.calls[0][0]).toMatchObject({ storeId: 9, customerName: '散客' })
        expect(apiMocks.saleReturnCreate.mock.calls[0][0]).not.toHaveProperty('storeName')
    })
})

describe('SQLite 本地单据 + outbox：幂等重放、离线队列与撤销、冲突重试', () => {
    let db: NodeSqliteTestDb
    beforeEach(async () => {
        db = (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
    })
    afterEach(async () => {
        await db.close()
    })

    it('走既有 outbox 提交成功并回写本地单据；同一意图重放只调用一次业务 API 并返回同 serverNo', async () => {
        apiMocks.createOrder.mockResolvedValue({ purchaseNo: 'PO-DB-1', id: 21 })
        const intent = purchaseIntent({ actionId: 'act-replay' })
        const audit: string[] = []
        const deps = { actor: ACTOR, db, previewOnly: false, online: true, auditSink: (ev: any) => audit.push(ev.event) }
        const c1 = createAiFormController(intent, deps)
        await c1.confirm()
        const r1 = await c1.submit()
        expect(r1.ok).toBe(true)
        expect(r1.serverNo).toBe('PO-DB-1')
        expect(c1.state.status).toBe('submitted')
        expect(apiMocks.createOrder).toHaveBeenCalledTimes(1)
        const doc1 = await getFormSetLocalDocument(db, TENANT, 'purchase.create', intent.clientId)
        expect(doc1?.status).toBe('synced')
        expect(doc1?.billNo).toBe('PO-DB-1')
        const row = await getOutboxRow(db, TENANT, c1.idempotencyKey)
        expect(row?.status).toBe('done')
        expect(audit).toContain('ai.form.submitted')

        // 同一意图（同 clientId / 同稳定键）再次确认+提交：幂等重放，不触达业务 API
        const c2 = createAiFormController(intent, deps)
        await c2.confirm()
        const r2 = await c2.submit()
        expect(r2.ok).toBe(true)
        expect(r2.replayed).toBe(true)
        expect(r2.serverNo).toBe('PO-DB-1')
        expect(apiMocks.createOrder).toHaveBeenCalledTimes(1)
        expect(c2.state.auditEvents.map((e) => e.event)).toContain('ai.form.replayed')
        // 同 key 不同内容的意图也命中同一已同步单据，不再写第二张正式单
        const c3 = createAiFormController(makeIntent('purchase.create', { supplierId: 7, supplierName: '供A', storeId: 9, storeName: '店', remark: '改动' }, [ORDER_ITEM], { actionId: 'act-replay' }), deps)
        await c3.confirm()
        const r3 = await c3.submit()
        expect(r3.ok).toBe(true)
        expect(r3.replayed).toBe(true)
        expect(apiMocks.createOrder).toHaveBeenCalledTimes(1)
    })

    it('离线（online=false）仅入 outbox 队列不发送；撤销删除队列行并标本地 cancel；二次撤销 UNDO_UNAVAILABLE', async () => {
        const intent = purchaseIntent({ actionId: 'act-offline' })
        const controller = createAiFormController(intent, { actor: ACTOR, db, previewOnly: false, online: false })
        await controller.confirm()
        const res = await controller.submit()
        expect(res.ok).toBe(true)
        expect(controller.state.status).toBe('queued')
        expect(controller.state.undoAvailable).toBe(true)
        expect(apiMocks.createOrder).not.toHaveBeenCalled()
        const queuedRow = await getOutboxRow(db, TENANT, controller.idempotencyKey)
        expect(queuedRow?.status).toBe('pending')
        const doc = await getFormSetLocalDocument(db, TENANT, 'purchase.create', intent.clientId)
        expect(doc?.status).toBe('draft')
        expect(controller.state.auditEvents.map((e) => e.event)).toContain('ai.form.queued')

        const undone = await controller.undo()
        expect(undone.ok).toBe(true)
        expect(controller.state.status).toBe('undone')
        expect(await getOutboxRow(db, TENANT, controller.idempotencyKey)).toBeNull()
        const after = await getFormSetLocalDocument(db, TENANT, 'purchase.create', intent.clientId)
        expect(after?.status).toBe('cancelled')
        expect(controller.state.auditEvents.map((e) => e.event)).toContain('ai.form.undone')

        const again = await controller.undo()
        expect(again.ok).toBe(false)
        expect(again.errorCode).toBe('UNDO_UNAVAILABLE')
    })

    it('sale.create 走既有 sale outbox（A2 offline-orders）并可幂等重放；本地单据与 outbox 同一稳定键', async () => {
        apiMocks.submitOfflineOrders.mockResolvedValue({ results: [{ success: true, billNo: 'SO-AI-1', replayed: false }] })
        const intent = makeIntent(
            'sale.create',
            { customerId: 3, customerName: '客户A', storeId: 9, storeName: '福田店', saleType: 'CASH', remark: 'AI 销售单' },
            [ORDER_ITEM],
            { actionId: 'act-sale-db' },
        )
        const deps = { actor: ACTOR, db, previewOnly: false, online: true }
        const c1 = createAiFormController(intent, deps)
        await c1.confirm()
        const r1 = await c1.submit()
        expect(r1.ok).toBe(true)
        expect(r1.serverNo).toBe('SO-AI-1')
        expect(apiMocks.submitOfflineOrders).toHaveBeenCalledTimes(1)
        const orders = apiMocks.submitOfflineOrders.mock.calls[0][0]
        expect(orders[0]).toMatchObject({ clientId: intent.clientId, idempotencyKey: c1.idempotencyKey, customerName: '客户A', storeId: 9 })
        const doc = await getSaleLocalDocument(db, TENANT, intent.clientId)
        expect(doc?.status).toBe('synced')
        const row = await getOutboxRow(db, TENANT, c1.idempotencyKey)
        expect(row?.status).toBe('done')
        expect(row?.action).toBe('sale.create')
        expect(c1.idempotencyKey).toBe(makeSaleIdempotencyKey(TENANT, intent.clientId))

        const c2 = createAiFormController(intent, deps)
        await c2.confirm()
        const r2 = await c2.submit()
        expect(r2.ok).toBe(true)
        expect(r2.replayed).toBe(true)
        expect(apiMocks.submitOfflineOrders).toHaveBeenCalledTimes(1)
    })

    it('sale.create 离线队列撤销：删除 sale outbox pending 行并标本地 cancel', async () => {
        const intent = makeIntent('sale.create', { customerId: 3, customerName: '客户A', storeId: 9, storeName: '店', saleType: 'CASH' }, [ORDER_ITEM], { actionId: 'act-sale-offline' })
        const controller = createAiFormController(intent, { actor: ACTOR, db, previewOnly: false, online: false })
        await controller.confirm()
        expect((await controller.submit()).ok).toBe(true)
        expect(controller.state.status).toBe('queued')
        expect(apiMocks.submitOfflineOrders).not.toHaveBeenCalled()
        expect(await getOutboxRow(db, TENANT, controller.idempotencyKey)).not.toBeNull()
        expect((await controller.undo()).ok).toBe(true)
        expect(await getOutboxRow(db, TENANT, controller.idempotencyKey)).toBeNull()
        expect((await getSaleLocalDocument(db, TENANT, intent.clientId))?.status).toBe('cancelled')
    })
})

describe('确认卡 UI 点击流程（组件 onConfirm/撤销实际调用的处理器）', () => {
    let db: NodeSqliteTestDb
    beforeEach(async () => {
        db = (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
    })
    afterEach(async () => {
        await db.close()
    })

    it('点击动作判定：仅 pending 先 confirm；confirmed/failed 直接 submit；终态不再可点', () => {
        expect(resolveAiConfirmAction('pending')).toBe('confirm')
        expect(resolveAiConfirmAction('confirmed')).toBe('submit')
        expect(resolveAiConfirmAction('failed')).toBe('submit')
        for (const status of ['submitting', 'queued', 'submitted', 'cancelled', 'undone'] as const) {
            expect(resolveAiConfirmAction(status)).toBeNull()
        }
        expect(resolveAiFormOnline({ online: false })).toBe(false)
        expect(resolveAiFormOnline({ online: true })).toBe(true)
        expect(typeof resolveAiFormOnline()).toBe('boolean')
    })

    it('R1 失败后点「重试提交」：首次失败→再次点击直接 submit（不重复 confirm），两次同一 idempotencyKey、只生成一单', async () => {
        apiMocks.createOrder
            .mockRejectedValueOnce(Object.assign(new Error('库存不足'), { statusCode: 409, code: 'INSUFFICIENT_STOCK' }))
            .mockResolvedValueOnce({ purchaseNo: 'PO-RETRY-1', id: 51 })
        const intent = purchaseIntent({ actionId: 'act-retry-ui' })
        const controller = createAiFormController(intent, { actor: ACTOR, db, previewOnly: false, online: true })

        const first = await clickAiFormConfirm({ controller, ready: true, submitting: false, gate: null })
        expect(first.clicked).toBe(true)
        expect(first.action).toBe('confirm')
        expect(first.ok).toBe(false)
        expect(first.errorCode).toBe('INSUFFICIENT_STOCK')
        expect(first.status).toBe('failed')
        expect(controller.state.status).toBe('failed')
        expect(apiMocks.createOrder).toHaveBeenCalledTimes(1)
        expect(await getOutboxRow(db, TENANT, controller.idempotencyKey)).toMatchObject({ status: 'conflict' })

        // 用户再次点击「重试提交」（failed → 直接 submit，不再 confirm）
        const second = await clickAiFormConfirm({ controller, ready: true, submitting: false, gate: null })
        expect(second.clicked).toBe(true)
        expect(second.action).toBe('submit')
        expect(second.ok).toBe(true)
        expect(second.status).toBe('submitted')
        expect(second.result?.serverNo).toBe('PO-RETRY-1')

        expect(apiMocks.createOrder).toHaveBeenCalledTimes(2)
        expect(apiMocks.createOrder.mock.calls[0][0].idempotencyKey).toBe(controller.idempotencyKey)
        expect(apiMocks.createOrder.mock.calls[1][0].idempotencyKey).toBe(controller.idempotencyKey)
        expect(controller.state.auditEvents.filter((e) => e.event === 'ai.form.confirmed')).toHaveLength(1)

        // 本次意图生命周期内只有 1 张本地单据 / 1 行 outbox（同 clientId 同键，不新建单）
        const docs = await listFormSetLocalDocuments(db, TENANT, 'purchase.create')
        expect(docs).toHaveLength(1)
        expect(docs[0]).toMatchObject({ clientId: intent.clientId, status: 'synced', billNo: 'PO-RETRY-1' })
        const rows = (await listOutboxRows(db, TENANT)).filter((r) => r.action === 'purchase.create')
        expect(rows).toHaveLength(1)
        expect(rows[0]).toMatchObject({ idempotencyKey: controller.idempotencyKey, status: 'done' })
    })

    it('R1 校验失败路径：状态与提示一致可恢复（重新校验同键零业务 API，可取消），不落任何本地单据/outbox', async () => {
        const intent = makeIntent(
            'purchase.create',
            { supplierId: 7, supplierName: '供A', storeId: 0, storeName: '' },
            [ORDER_ITEM],
            { actionId: 'act-validation-ui' },
        )
        const controller = createAiFormController(intent, { actor: ACTOR, db, previewOnly: false, online: true })

        const first = await clickAiFormConfirm({ controller, ready: true, submitting: false, gate: null })
        expect(first.action).toBe('confirm')
        expect(first.ok).toBe(false)
        expect(first.errorCode).toBe('VALIDATION_FAILED')
        expect(first.status).toBe('confirmed')
        expect(controller.state.errorCode).toBe('VALIDATION_FAILED')
        expect(controller.state.message).toContain('表单校验未通过')
        expect(controller.state.message).toContain('取消后重新下发')
        expect(apiMocks.createOrder).not.toHaveBeenCalled()
        expect(await listFormSetLocalDocuments(db, TENANT, 'purchase.create')).toHaveLength(0)
        expect(await listOutboxRows(db, TENANT)).toHaveLength(0)

        // 再次点击「重新校验」：confirmed → submit（不重复 confirm），仍只做校验、零业务 API
        const second = await clickAiFormConfirm({ controller, ready: true, submitting: false, gate: null })
        expect(second.action).toBe('submit')
        expect(second.ok).toBe(false)
        expect(second.errorCode).toBe('VALIDATION_FAILED')
        expect(controller.state.status).toBe('confirmed')
        expect(apiMocks.createOrder).not.toHaveBeenCalled()
        expect(await listFormSetLocalDocuments(db, TENANT, 'purchase.create')).toHaveLength(0)
        expect(controller.state.auditEvents.filter((e) => e.event === 'ai.form.confirmed')).toHaveLength(1)
        expect(canAiFormUndo(controller.state)).toBe(false)

        // 可恢复路径：取消（未落库）
        const cancelled = await controller.cancel()
        expect(cancelled.ok).toBe(true)
        expect(controller.state.status).toBe('cancelled')
    })

    it('R2 离线（未联网 + SQLite 可用）点击确认：进入 queued 且显示撤销；撤销后本地 cancelled 且 outbox 行删除', async () => {
        const online = resolveAiFormOnline({ online: false })
        expect(online).toBe(false)
        const intent = purchaseIntent({ actionId: 'act-offline-ui' })
        const controller = createAiFormController(intent, { actor: ACTOR, db, previewOnly: false, online })

        const queued = await clickAiFormConfirm({ controller, ready: true, submitting: false, gate: null })
        expect(queued.ok).toBe(true)
        expect(queued.status).toBe('queued')
        expect(controller.state.undoAvailable).toBe(true)
        expect(canAiFormUndo(controller.state)).toBe(true)
        expect(apiMocks.createOrder).not.toHaveBeenCalled()
        const row = await getOutboxRow(db, TENANT, controller.idempotencyKey)
        expect(row?.status).toBe('pending')
        expect((await getFormSetLocalDocument(db, TENANT, 'purchase.create', intent.clientId))?.status).toBe('draft')

        // 点击「撤销」：仅 pending 行可删；本地单据置 cancelled
        const undone = await controller.undo()
        expect(undone.ok).toBe(true)
        expect(controller.state.status).toBe('undone')
        expect(canAiFormUndo(controller.state)).toBe(false)
        expect(await getOutboxRow(db, TENANT, controller.idempotencyKey)).toBeNull()
        expect((await getFormSetLocalDocument(db, TENANT, 'purchase.create', intent.clientId))?.status).toBe('cancelled')
        expect(apiMocks.createOrder).not.toHaveBeenCalled()
    })

    it('R2 已发送/已完成不可撤销：outbox 行 sending 时撤销返回 UNDO_UNAVAILABLE，本地单据与队列保持', async () => {
        const intent = purchaseIntent({ actionId: 'act-offline-sent' })
        const controller = createAiFormController(intent, { actor: ACTOR, db, previewOnly: false, online: false })
        const queued = await clickAiFormConfirm({ controller, ready: true, submitting: false, gate: null })
        expect(queued.status).toBe('queued')
        expect(await updateOutboxRow(db, TENANT, controller.idempotencyKey, { status: 'sending' })).toBe(true)

        const rejected = await controller.undo()
        expect(rejected.ok).toBe(false)
        expect(rejected.errorCode).toBe('UNDO_UNAVAILABLE')
        expect(controller.state.status).toBe('queued')
        expect(controller.state.auditEvents.map((e) => e.event)).toContain('ai.form.undo.rejected')
        expect(await getOutboxRow(db, TENANT, controller.idempotencyKey)).not.toBeNull()
        expect((await getFormSetLocalDocument(db, TENANT, 'purchase.create', intent.clientId))?.status).toBe('draft')

        // 已完成（done）同样不可撤销
        expect(await updateOutboxRow(db, TENANT, controller.idempotencyKey, { status: 'done' })).toBe(true)
        const again = await controller.undo()
        expect(again.ok).toBe(false)
        expect(again.errorCode).toBe('UNDO_UNAVAILABLE')
    })

    it('R2 组件接线静态守卫：在线状态来自真实网络探测（非硬编码 true），点击委托同一处理器，撤销按钮由 queued/undoAvailable 驱动', () => {
        const card = readSrc('src/components/AiFormConfirmCard.vue')
        expect(card).toContain('resolveAiFormOnline')
        expect(card).toContain('clickAiFormConfirm')
        expect(card).toContain('canAiFormUndo')
        expect(card).toContain('onNetworkStatusChange')
        expect(card).toContain("addEventListener('offline'")
        expect(card).not.toContain('online: true')
        expect(card.indexOf('clickAiFormConfirm({')).toBeGreaterThan(0)
        expect(card.indexOf('controller.value.confirm()')).toBeLessThan(0)
        // 撤销按钮仅在 canUndo 时显示
        expect(card).toContain('v-if="canUndo"')
        // 失败/校验失败按钮文案与状态提示
        expect(card).toContain("state.value.status === 'failed'")
        expect(card).toContain("'重试提交'")
        expect(card).toContain("'校验未通过'")
    })
})

describe('AI 失败不阻断人工 ZXForm 页面 + 入口接线 + 静态守卫', () => {
    it('AI 失败只改变确认卡自身状态；人工 ZXForm 页面不引用 AI 桥接，人工 FormModel 不受影响', async () => {
        apiMocks.createOrder.mockRejectedValue(new Error('AI 后端不可用'))
        const humanDefinition = resolveFormSetDefinition('purchase.create')
        const humanModel = new FormModel({ definition: humanDefinition, tenantId: TENANT, localId: 'human-1', values: {} })
        humanModel.setValue('supplierId', 7)
        humanModel.setValue('supplierName', '人工供')
        humanModel.setValue('storeId', 9)
        humanModel.setValue('storeName', '人工店')
        const controller = createAiFormController(purchaseIntent(), { actor: ACTOR, previewOnly: true })
        await controller.confirm()
        const res = await controller.submit()
        expect(res.ok).toBe(false)
        expect(controller.state.status).toBe('failed')
        expect(humanModel.getValue('supplierName')).toBe('人工供')
        expect(humanModel.getValue('storeId')).toBe(9)
        expect(humanModel.getRows('items')).toHaveLength(0)
        // 静态：人工通用页不依赖 AI 模块（AI 不可用不阻断人工页面）
        const page = readSrc('src/components/ZxFormSetPage.vue')
        expect(page).not.toContain('ai-form-bridge')
        expect(page).not.toContain('AiFormConfirmCard')
        // 静态：AI 确认卡复用通用渲染链（ZxFormSection → ZxFormField / ZxFormLineItems），不另造 AI 表单
        const card = readSrc('src/components/AiFormConfirmCard.vue')
        expect(card).toContain("import ZxFormSection from '@/zxform/renderer/ZxFormSection.vue'")
        expect(card).toContain('<ZxFormSection')
        expect(card).toContain('v-for="section in view.sections"')
        expect(card).toContain(':disabled="true"')
        expect(card).toContain(':bridge="bridge"')
        expect(card).toContain('确认并提交')
        expect(card).toContain('取消')
        expect(card).toContain('撤销')
        expect(card).not.toContain('<input')
        expect(card).not.toContain('web-view')
        expect(card).not.toContain('localStorage')
        const section = readSrc('src/zxform/renderer/ZxFormSection.vue')
        expect(section).toContain("import ZxFormField from './ZxFormField.vue'")
        expect(section).toContain("import ZxFormLineItems from './ZxFormLineItems.vue'")
    })

    it('AI 提交复用既有 createFormSetSubmitter / 既有 outbox，不另造业务 API 写库通道', () => {
        const bridge = readSrc('src/zxform/ai-form-bridge.ts')
        expect(bridge).toContain("from '@/offline/sync/form-runtime'")
        expect(bridge).toContain('createFormSetSubmitter')
        expect(bridge).toContain('enqueueAndFlushForm')
        expect(bridge).toContain('submitFormPreview')
        expect(bridge).toContain('deps.submit ?? createFormSetSubmitter()')
        expect(bridge).toContain('enqueueFormOutbox')
        expect(bridge).toContain('enqueueSaleOutbox')
        expect(bridge).toContain('buildFormSetPayload')
        // 不直接 import 业务 API 模块绕过提交器（确认卡只允许引用 AI 审核链 confirm/cancel 端点）
        for (const mod of ['purchase', 'returns', 'receipts', 'finance', 'stock-check', 'inventory', 'sales', 'customers', 'suppliers']) {
            expect(bridge).not.toContain(`@/api/modules/${mod}`)
        }
        const card = readSrc('src/components/AiFormConfirmCard.vue')
        for (const mod of ['purchase', 'returns', 'receipts', 'finance', 'stock-check', 'inventory', 'sales', 'customers', 'suppliers']) {
            expect(card).not.toContain(`@/api/modules/${mod}`)
        }
        expect(card).toContain("import { confirmAiOperation, cancelAiOperation } from '@/api/modules/ai'")
        // 新 AI 代码不使用 web-view / localStorage 冒充离线库
        for (const rel of ['src/zxform/ai-form-bridge.ts', 'src/components/AiFormConfirmCard.vue', 'src/pages/sales/sales-create.vue']) {
            const src = readSrc(rel)
            expect(src, `${rel} 不得使用 web-view`).not.toContain('web-view')
            expect(src, `${rel} 不得使用 localStorage`).not.toContain('localStorage')
        }
    })

    it('入口接线：sales-create?ai=1 与 member-detail?ai=1 渲染统一确认卡；默认人工路径保留', () => {
        const sales = readSrc('src/pages/sales/sales-create.vue')
        expect(sales).toContain('AiFormConfirmCard')
        expect(sales).toContain("String(options?.ai ?? '') === '1'")
        expect(sales).toContain('buildEntryAiIntent')
        expect(sales).toContain('consumeAiFormIntent')
        expect(sales).toContain('<ZxSaleCreate')
        expect(sales).toContain('<create-sale-page')
        const member = readSrc('src/pages-sub/marketing/member/member-detail.vue')
        expect(member).toContain('AiFormConfirmCard')
        expect(member).toContain('aiCustomerIntent')
        expect(member).toContain("String(query?.ai ?? '') === '1'")
        expect(member).toContain('<ZxFormSetPage v-else-if="zxformCustomer"')
    })

    it('AI 意图交接与 query 解码：仅内存 TTL，不写存储；租户仍只取当前会话', () => {
        const raw = { actionId: 'act-h', formKey: 'purchase.create', tenantId: 'evil', fields: { supplierId: 7, storeId: 9 }, items: [ORDER_ITEM] }
        stageAiFormIntent(raw, 1000)
        expect(peekAiFormIntent(2000)).toBe(raw)
        expect(peekAiFormIntent(1000 + 10 * 60 * 1000 + 1)).toBeNull()
        stageAiFormIntent(raw, 1000)
        expect(consumeAiFormIntent(2000)).toBe(raw)
        expect(peekAiFormIntent(2000)).toBeNull()
        const decoded = decodeAiIntentParam(encodeURIComponent(JSON.stringify(raw)))
        expect(decoded).toMatchObject({ actionId: 'act-h', formKey: 'purchase.create' })
        expect(() => buildEntryAiIntent(raw, { tenantId: TENANT })).toThrow(/租户/)
        const built = buildEntryAiIntent({ ...raw, tenantId: undefined }, { tenantId: TENANT })
        expect(built.tenantId).toBe(TENANT)
        const src = readSrc('src/zxform/ai-form-bridge.ts')
        expect(src).not.toContain('localStorage')
        expect(src).not.toContain('setStorage')
    })
})
