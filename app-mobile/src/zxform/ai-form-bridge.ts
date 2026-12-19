/**
 * MS-MOB-ZXFORM-AI-FORM-01 · AI 写入复用同一 ZXForm FormModel 与审核链
 *
 * - AI 动作意图（ActionIntent / 工具预览）只填充与人工表单同一份 FormDefinition → FormModel；
 *   不另造 AI 表单、不直接操作 DOM、不绕过 ZxFormSection / ZxFormField / ZxFormLineItems 渲染；
 * - 统一确认卡状态机：pending → confirmed → submitting → submitted / queued / failed；取消 / 撤销；
 * - 未确认（confirmed 之前）绝不调用提交器；门店/供应商/客户/明细/金额/手机号校验与人工一致；
 * - 权限守门：无登录态 401、无租户/租户不匹配 403、缺权限码 403，全部不落库；
 * - 提交复用既有 createFormSetSubmitter + outbox / 本地单据链路（sale.create 复用既有 sale outbox 链路）；
 * - 幂等键：tenantId + formKey(action) + docType + clientId，与 MS-MOB-ZXFORM-FORM-SET-02 outbox 稳定键一致；
 * - 审计事件：意图接收、模型填充、确认/取消/提交/失败/撤销、权限拒绝，经 auditSink 输出。
 */
import { FormModel } from '@/zxform/core/model'
import type { FormDefinition, FormLineItem, FormUnitInput } from '@/zxform/core/types'
import { FORMSET_FORM_KEYS, resolveFormSetDefinition, type FormSetKey } from '@/zxform/templates/form-set'
import { SALE_CREATE_DEFINITION } from '@/zxform/templates/sale-create'
import { buildFormView, type FormView } from '@/zxform/renderer/view'
import {
    calculateFormSetRow,
    buildFormSetPayload,
    createFormSetBridge,
    type FormSetBuiltPayload,
} from '@/zxform/formset-bridge'
import { createSaleCreateBridge } from '@/pages/sales/sale-create-bridge'
import type { ZxFieldBridge } from '@/zxform/renderer/field-bridge'
import {
    makeFormSetIdempotencyKey,
    saveFormSetLocalDocument,
    getFormSetLocalDocument,
    type FormSetDocKey,
} from '@/offline/repositories/form-documents'
import {
    makeSaleIdempotencyKey,
    buildSaleOrderPayload,
    saveSaleLocalDocument,
    getSaleLocalDocument,
    type SaleDocumentInput,
    type SaleDocumentItemInput,
} from '@/offline/repositories/sale-documents'
import { enqueueFormOutbox, type FormSetSubmitter } from '@/offline/sync/form-outbox'
import {
    createFormSetSubmitter,
    enqueueAndFlushForm,
    submitFormPreview,
} from '@/offline/sync/form-runtime'
import {
    enqueueSaleOutbox,
    type SaleOrderApiCall,
} from '@/offline/sync/sale-outbox'
import {
    createSaleOrderSubmitter,
    enqueueAndFlushSale,
    submitSaleOrderPreview,
} from '@/offline/sync/sale-runtime'
import { getOutboxRow, deleteOutboxRow } from '@/offline/repositories/outbox-repo'
import { updateLocalDocumentStatus } from '@/offline/repositories/local-documents'
import { hasPermissionCodes } from '@/config/permission-gates'

export type AiFormKey = FormSetKey | 'sale.create'

export const AI_FORM_KEYS: readonly AiFormKey[] = ['sale.create', ...FORMSET_FORM_KEYS]

/** 与人工表单入口完全一致的权限码（null = 后端暂无确定码，与既有 BLOCKED_BACKEND_CODE 口径一致） */
export function aiFormGateCodes(formKey: AiFormKey, variant?: string): string[] | null {
    switch (formKey) {
        case 'sale.create':
            return ['sale:create']
        case 'purchase.create':
            return ['purchase:create']
        case 'purchase.inbound':
            return ['inventory:inbound']
        case 'sale.return':
            return null
        case 'purchase.return':
            return ['sale:return']
        case 'finance.receipt':
            return ['sale:create']
        case 'finance.payment':
            return null
        case 'inventory.adjust':
            return ['inventory:create', 'inventory:adjust']
        case 'party.master':
            return String(variant || 'customer') === 'supplier' ? null : ['customer:create']
        default:
            return null
    }
}

export class AiFormError extends Error {
    code: string
    constructor(code: string, message: string) {
        super(message)
        this.name = 'AiFormError'
        this.code = code
    }
}

export interface AiActionIntent {
    actionId: string
    formKey: AiFormKey
    variant?: string
    /** 永远来自当前操作者上下文，不采信 AI 载荷里的 tenantId */
    tenantId: string
    clientId: string
    confirmationId?: string
    /** optional: 既有 AI 底座确认记录（仅 review-only 记录才允许调用 confirm/cancel） */
    reviewMode?: 'local' | 'ai_base'
    traceId?: string
    reason?: string
    riskLevel?: string
    fields: Record<string, unknown>
    items: Array<Record<string, unknown>>
    ignoredFields: string[]
}

export interface AiIntentContext {
    tenantId?: string | null
    actionId?: string
    clientId?: string
    confirmationId?: string
    traceId?: string
}

const FIELD_ALIASES: Record<string, string> = {
    supplier_id: 'supplierId',
    supplier_name: 'supplierName',
    customer_id: 'customerId',
    customer_name: 'customerName',
    store_id: 'storeId',
    store_name: 'storeName',
    order_no: 'orderNo',
    source_bill_no: 'sourceBillNo',
    receipt_type: 'receiptType',
    payment_method: 'paymentMethod',
    received_date: 'receivedDate',
    paid_date: 'paidDate',
    payment_type: 'paymentType',
    adjust_mode: 'adjustMode',
    expected_date: 'orderDate',
    order_date: 'orderDate',
    customer_mobile: 'customerMobile',
    due_date: 'dueDate',
    sale_type: 'saleType',
    inventory_check: 'inventoryCheck',
    contact_person: 'contactPerson',
    contact_mobile: 'contactMobile',
    supply_type: 'supplyType',
    customer_type: 'customerType',
    settlement_type: 'settlementType',
    settlement_day: 'settlementDay',
    tax_rate: 'taxRate',
    tax_included: 'taxIncluded',
    bank_name: 'bankName',
    bank_account: 'bankAccount',
    bank_account_name: 'bankAccountName',
    short_name: 'shortName',
    card_no: 'cardNo',
    bank_no: 'cardNo',
}

const ITEM_FIELD_ALIASES: Record<string, string> = {
    sku_id: 'skuId',
    sku_name: 'skuName',
    product_name: 'productName',
    input_unit: 'inputUnit',
    input_qty: 'inputQty',
    unit_price: 'unitPrice',
    main_unit: 'mainUnit',
    box_qty: 'boxQty',
    bottle_qty: 'bottleQty',
    total_bottle_qty: 'baseQty',
    is_gift: 'isGift',
    price_type: 'priceType',
    price_manual: 'priceManual',
    trace_codes: 'traceCodes',
    input_factor: 'inputFactor',
    main_factor: 'mainFactor',
    base_qty: 'baseQty',
    line_no: 'lineNo',
}

/** AI 工具名 → 表单 key（白名单；表外工具一律拒绝） */
const TOOL_FORM_KEYS: Record<string, AiFormKey> = {
    createSalesOrder: 'sale.create',
    createSaleOrder: 'sale.create',
    saleCreate: 'sale.create',
    createPurchaseOrder: 'purchase.create',
    purchaseCreate: 'purchase.create',
    createPurchaseInStock: 'purchase.inbound',
    purchaseInbound: 'purchase.inbound',
    createSaleReturn: 'sale.return',
    saleReturn: 'sale.return',
    createPurchaseReturn: 'purchase.return',
    purchaseReturn: 'purchase.return',
    createReceipt: 'finance.receipt',
    confirmReceipt: 'finance.receipt',
    createPayment: 'finance.payment',
    confirmPayment: 'finance.payment',
    adjustInventory: 'inventory.adjust',
    createStockCheck: 'inventory.adjust',
    createMember: 'party.master',
    createCustomer: 'party.master',
    createSupplier: 'party.master',
}

function isRecord(value: unknown): value is Record<string, unknown> {
    return Boolean(value) && typeof value === 'object' && !Array.isArray(value)
}

function num(value: unknown, fallback = 0): number {
    if (value === null || value === undefined || value === '') return fallback
    const n = Number(value)
    return Number.isFinite(n) ? n : fallback
}

function text(value: unknown): string {
    return value === null || value === undefined ? '' : String(value).trim()
}

function mapKeys(raw: Record<string, unknown>, aliases: Record<string, string>): Record<string, unknown> {
    const out: Record<string, unknown> = {}
    for (const [key, value] of Object.entries(raw)) {
        if (key === '__proto__' || key === 'constructor' || key === 'prototype') continue
        const mapped = aliases[key] || key
        out[mapped] = value
    }
    return out
}

/** 解析 AI 意图（兼容直接 intent 与 AI 工具预览 shape）；租户只取操作者上下文 */
export function normalizeAiIntent(raw: unknown, ctx: AiIntentContext): AiActionIntent {
    if (!isRecord(raw)) throw new AiFormError('INVALID_AI_INTENT', 'AI 写入意图格式不正确')
    if (raw.executable === true) {
        throw new AiFormError('EXECUTABLE_CONFIRMATION_CONFLICT', '不接受可执行型 AI 确认；须由 AI 底座以表单预填意图下发，避免绕过确认卡二次写库')
    }
    const tenantId = text(ctx.tenantId)
    if (!tenantId) throw new AiFormError('NO_TENANT', '当前会话缺少租户，禁止 AI 写入')
    const rawTenant = text(raw.tenantId)
    if (rawTenant && rawTenant !== tenantId) throw new AiFormError('TENANT_MISMATCH', 'AI 意图租户与当前会话租户不一致')

    const preview = isRecord(raw.preview) ? raw.preview : null
    const details = isRecord(raw.details) ? raw.details : preview && isRecord(preview.details) ? preview.details : null
    const rawFields = isRecord(raw.fields) ? raw.fields : isRecord(raw.values) ? raw.values : details || {}
    const fields = mapKeys(rawFields, FIELD_ALIASES)
    // 兼容 AI 载荷中 supplier/store/customer 对象引用
    for (const [refKey, idKey, nameKey] of [
        ['supplier', 'supplierId', 'supplierName'],
        ['store', 'storeId', 'storeName'],
        ['customer', 'customerId', 'customerName'],
    ] as const) {
        const ref = rawFields[refKey]
        if (isRecord(ref)) {
            if (ref.id !== undefined && fields[idKey] === undefined) fields[idKey] = ref.id
            if (ref.name !== undefined && fields[nameKey] === undefined) fields[nameKey] = ref.name
        }
    }
    const tool = text(raw.tool)
    let formKey = text(raw.formKey) as AiFormKey
    if (!formKey && tool && TOOL_FORM_KEYS[tool]) formKey = TOOL_FORM_KEYS[tool]
    if (!formKey && isRecord(preview) && text(preview.operation) && TOOL_FORM_KEYS[text(preview.operation)]) {
        formKey = TOOL_FORM_KEYS[text(preview.operation)]
    }
    if (!formKey || !AI_FORM_KEYS.includes(formKey)) {
        throw new AiFormError('UNSUPPORTED_FORM_KEY', `AI 不可触发该表单：${formKey || '(空)'}`)
    }
    const actionId = text(raw.actionId) || text(ctx.actionId)
    if (!actionId) throw new AiFormError('MISSING_ACTION_ID', 'AI 写入意图缺少 actionId')
    const variantRaw = text(raw.variant) || (isRecord(rawFields) ? text(rawFields.variant) : '')
    const variant = formKey === 'party.master' ? (variantRaw === 'supplier' ? 'supplier' : 'customer') : undefined
    const clientId = text(ctx.clientId) || text(raw.clientId) || `ai-${formKey.replace(/\./g, '-')}-${actionId}`
    if (!clientId) throw new AiFormError('MISSING_CLIENT_ID', 'AI 写入意图缺少本地单号 clientId')

    const rawItems = Array.isArray(raw.items)
        ? raw.items
        : Array.isArray(fields.items)
            ? fields.items
            : Array.isArray(details?.items)
                ? details?.items
                : []
    const items = (rawItems as unknown[]).filter(isRecord).map((it) => mapKeys(it, ITEM_FIELD_ALIASES))
    delete fields.items

    // 只保留模板字段（未知字段不进入模型，仅记录字段名用于审计）
    const definition = resolveAiFormDefinition(formKey, variant)
    const allowed = templateFieldKeys(definition)
    const cleanFields: Record<string, unknown> = {}
    const ignoredFields: string[] = []
    for (const [key, value] of Object.entries(fields)) {
        if (allowed.has(key) && key !== 'items') cleanFields[key] = value
        else ignoredFields.push(key)
    }
    return {
        actionId,
        formKey,
        variant,
        tenantId,
        clientId,
        confirmationId: text(ctx.confirmationId) || text(raw.confirmationId) || undefined,
        reviewMode: text(raw.reviewMode) === 'ai_base' ? 'ai_base' : 'local',
        traceId: text(ctx.traceId) || text(raw.traceId) || undefined,
        reason: text(raw.reason) || (preview ? text(preview.summary) : ''),
        riskLevel: text(raw.riskLevel) || undefined,
        fields: cleanFields,
        items,
        ignoredFields,
    }
}

function templateFieldKeys(definition: FormDefinition): Set<string> {
    const keys = new Set<string>()
    for (const section of definition.sections || []) {
        for (const field of section.fields || []) keys.add(field.key)
    }
    return keys
}

/** AI 与人工使用同一份模板定义（不另造 AI 表单） */
export function resolveAiFormDefinition(formKey: AiFormKey, variant?: string): FormDefinition {
    if (formKey === 'sale.create') {
        if (!AI_FORM_KEYS.includes(formKey)) throw new AiFormError('UNSUPPORTED_FORM_KEY', `AI 不可触发该表单：${formKey}`)
        return SALE_CREATE_DEFINITION
    }
    if (!FORMSET_FORM_KEYS.includes(formKey as FormSetKey)) {
        throw new AiFormError('UNSUPPORTED_FORM_KEY', `AI 不可触发该表单：${formKey}`)
    }
    return resolveFormSetDefinition(formKey as FormSetKey, variant)
}

/** 幂等键：与 MS-MOB-ZXFORM-FORM-SET-02 outbox 稳定键一致（tenantId+formKey+docType+clientId） */
export function aiFormIdempotencyKey(intent: Pick<AiActionIntent, 'tenantId' | 'formKey' | 'clientId'>): string {
    if (intent.formKey === 'sale.create') return makeSaleIdempotencyKey(intent.tenantId, intent.clientId)
    return makeFormSetIdempotencyKey(intent.tenantId, intent.formKey as FormSetDocKey, intent.clientId)
}

function buildUnits(raw: Record<string, unknown>, inputUnit: string, mainUnit: string): FormUnitInput[] {
    if (Array.isArray(raw.units) && raw.units.length > 0) {
        return raw.units.filter(isRecord).map((u) => ({
            name: text(u.name || u.unitName || u.unit) || inputUnit || mainUnit || '件',
            baseFactor: num(u.baseFactor ?? u.factor ?? u.ratio, 1) || 1,
            ...(u.isBase !== undefined ? { isBase: Boolean(u.isBase) } : {}),
            ...(u.isMain !== undefined ? { isMain: Boolean(u.isMain) } : {}),
            ...(u.barcode !== undefined ? { barcode: text(u.barcode) } : {}),
        }))
    }
    const name = inputUnit || mainUnit || '件'
    return [{ name, baseFactor: 1, isBase: true, isMain: true }]
}

function mapAiItem(raw: Record<string, unknown>): Partial<FormLineItem> {
    const inputUnit = text(raw.inputUnit ?? raw.input_unit ?? raw.unit) || text(raw.mainUnit ?? raw.main_unit) || '件'
    const mainUnit = text(raw.mainUnit ?? raw.main_unit) || inputUnit
    const inputQty = num(raw.inputQty ?? raw.input_qty ?? raw.quantity ?? raw.bottleQty ?? raw.bottle_qty, 0)
    const unitPrice = num(raw.unitPrice ?? raw.unit_price ?? raw.price, 0)
    const traceRaw = raw.traceCodes ?? raw.trace_codes
    return {
        skuId: num(raw.skuId ?? raw.sku_id, 0),
        skuName: text(raw.skuName ?? raw.sku_name ?? raw.productName ?? raw.product_name),
        productName: text(raw.productName ?? raw.product_name ?? raw.skuName ?? raw.sku_name),
        spec: text(raw.spec),
        barcode: text(raw.barcode),
        inputUnit,
        inputQty,
        unitPrice,
        mainUnit,
        units: buildUnits(raw, inputUnit, mainUnit),
        priceType: text(raw.priceType ?? raw.price_type) || 'RETAIL',
        priceManual: raw.priceManual === true || raw.price_manual === true,
        isGift: raw.isGift === true || raw.is_gift === true || unitPrice === 0,
        traceCodes: Array.isArray(traceRaw) ? traceRaw.map(String) : undefined,
    }
}

/** 录入行重算（与人工桥接同一 @zhixiang/calc 口径） */
function recalcAiRows(model: FormModel): void {
    for (const row of [...model.getRows('items')]) {
        const calc = calculateFormSetRow(row)
        model.updateRow('items', row.id, {
            mainUnit: calc.mainUnit,
            inputFactor: calc.inputFactor,
            baseQty: calc.baseQty,
            mainFactor: calc.mainFactor,
            amount: calc.amount,
            isGift: Boolean(row.isGift || num(row.unitPrice, 0) === 0),
        })
    }
    const hasCount = (model.definition.sections || []).some((s) => s.fields.some((f) => f.key === 'itemCount' && f.type === 'derived'))
    if (hasCount) model.setValue('itemCount', model.getRows('items').length)
}

/** AI 意图 → 同一 ZXForm FormModel（字段/明细填充；不触碰 DOM） */
export function buildAiFormModel(intent: AiActionIntent): FormModel {
    const definition = resolveAiFormDefinition(intent.formKey, intent.variant)
    const values: Record<string, unknown> = {
        clientId: intent.clientId,
        idempotencyKey: aiFormIdempotencyKey(intent),
        ...intent.fields,
    }
    const allowed = templateFieldKeys(definition)
    if (allowed.has('items')) {
        const rows = intent.items.map((it) => mapAiItem(it)).filter((it) => num(it.skuId, 0) > 0 || text(it.skuName))
        values.items = rows
    }
    const model = new FormModel({
        definition,
        tenantId: intent.tenantId,
        localId: intent.clientId,
        values,
    })
    recalcAiRows(model)
    return model
}

/** 只读确认视图：复用通用 view 构建，字段置只读/禁用（确认卡不可编辑） */
export function buildAiConfirmView(model: FormModel): FormView {
    const view = buildFormView(model)
    return {
        ...view,
        sections: view.sections.map((section) => ({
            ...section,
            fields: section.fields.map((field) => ({
                ...field,
                disabled: true,
                readonly: true,
                required: false,
            })),
        })),
    }
}

/** 确认卡只读桥接：与人工表单同一 bridge 实现（formset / sale.create），仅关闭编辑能力 */
export function createAiReadonlyBridge(formKey: AiFormKey, model: FormModel): { bridge: ZxFieldBridge; call: (op: string, ...args: unknown[]) => unknown } {
    const ref = { value: model }
    if (formKey === 'sale.create') {
        const editor = createSaleCreateBridge({
            model: ref as any,
            editable: () => false,
            bump: () => undefined,
            onNeedEdit: () => undefined,
            getCustomers: () => [],
            openCustomerPicker: () => undefined,
            openProductPicker: () => undefined,
            openScanAdd: () => undefined,
        })
        return { bridge: editor.bridge, call: (op, ...args) => editor.bridge.call(op, ...args) }
    }
    const editor = createFormSetBridge({
        model: ref as any,
        editable: () => false,
        bump: () => undefined,
        onNeedEdit: () => undefined,
        openProductPicker: () => undefined,
        openScanAdd: () => undefined,
    })
    return { bridge: editor.bridge, call: (op, ...args) => editor.bridge.call(op, ...args) }
}

export interface AiBuiltPayload {
    formKey: AiFormKey
    payload: Record<string, unknown>
    items: Array<Record<string, unknown>>
    saleDoc?: SaleDocumentInput
}

/** 提交载荷：formset 8 族直接复用 buildFormSetPayload；sale.create 复用 buildSaleOrderPayload */
export function buildAiFormPayload(intent: AiActionIntent, model: FormModel): AiBuiltPayload {
    if (intent.formKey === 'sale.create') {
        const v = model.values
        const items: SaleDocumentItemInput[] = model.getRows('items').map((row, index) => {
            const calc = calculateFormSetRow(row)
            return {
                lineNo: index + 1,
                skuId: num(row.skuId, 0),
                skuName: text(row.skuName || row.productName),
                inputUnit: row.inputUnit,
                inputQty: num(row.inputQty, 0),
                inputFactor: calc.inputFactor,
                mainUnit: calc.mainUnit,
                mainFactor: calc.mainFactor,
                baseQty: calc.baseQty,
                unitPrice: num(row.unitPrice, 0),
                amount: calc.amount,
                isGift: Boolean(row.isGift || num(row.unitPrice, 0) === 0),
                unitsSnapshot: row.units,
                remark: row.remark,
                traceCodes: row.traceCodes,
                priceType: row.priceType,
                spec: row.spec,
                barcode: row.barcode,
                boxQty: 0,
                bottleQty: num(row.inputQty, 0),
            }
        })
        const saleDoc: SaleDocumentInput = {
            clientId: intent.clientId,
            customerId: num(v.customerId, 0) > 0 ? num(v.customerId, 0) : null,
            customerName: text(v.customerName),
            customerMobile: text(v.customerMobile),
            storeId: num(v.storeId, 0) > 0 ? num(v.storeId, 0) : null,
            storeName: text(v.storeName),
            saleType: text(v.saleType) || 'CASH',
            remark: text(v.remark),
            inventoryCheck: v.inventoryCheck !== false,
            dueDate: text(v.dueDate),
            items,
        }
        const payload = buildSaleOrderPayload(saleDoc, intent.clientId)
        return {
            formKey: intent.formKey,
            payload,
            items: items as unknown as Array<Record<string, unknown>>,
            saleDoc,
        }
    }
    const built: FormSetBuiltPayload = buildFormSetPayload(
        intent.formKey as FormSetKey,
        model.values,
        model.getRows('items'),
        { partyKind: intent.variant || 'customer' },
    )
    return {
        formKey: intent.formKey,
        payload: built.payload,
        items: built.items as unknown as Array<Record<string, unknown>>,
    }
}

export type AiFormStatus = 'pending' | 'confirmed' | 'submitting' | 'queued' | 'submitted' | 'cancelled' | 'undone' | 'failed'

export type AiFormAuditEventName =
    | 'ai.form.intent.received'
    | 'ai.form.model.filled'
    | 'ai.form.confirm_card.shown'
    | 'ai.form.confirmed'
    | 'ai.form.cancelled'
    | 'ai.form.submit.started'
    | 'ai.form.submitted'
    | 'ai.form.replayed'
    | 'ai.form.queued'
    | 'ai.form.failed'
    | 'ai.form.undone'
    | 'ai.form.undo.rejected'
    | 'ai.form.permission.denied'

export interface AiFormAuditEvent {
    event: AiFormAuditEventName
    at: string
    actionId: string
    tenantId: string
    formKey: AiFormKey
    clientId: string
    idempotencyKey: string
    confirmationId?: string
    traceId?: string
    detail?: Record<string, unknown>
}

export interface AiActor {
    hasSession: boolean
    tenantId?: string | null
    permissions?: string[] | null
}

export interface AiReviewChain {
    confirm?: (confirmationId: string) => Promise<unknown> | unknown
    cancel?: (confirmationId: string) => Promise<unknown> | unknown
}

export interface AiFormDeps {
    actor: AiActor
    db?: LocalDatabaseLike | null
    previewOnly?: boolean
    /** false = 离线只入 outbox 队列不发送；默认按在线处理 */
    online?: boolean
    submit?: FormSetSubmitter
    saleSubmit?: SaleOrderApiCall
    reviewChain?: AiReviewChain
    auditSink?: (event: AiFormAuditEvent) => void
    now?: () => string
}

interface LocalDatabaseLike {
    execute: (sql: string, params?: unknown[]) => Promise<unknown>
    query: <T = Record<string, unknown>>(sql: string, params?: unknown[]) => Promise<T[]>
    transaction?: (fn: () => Promise<void>) => Promise<void>
    close?: () => Promise<void>
}

export interface AiFormGuardResult {
    ok: boolean
    status: 200 | 401 | 403
    errorCode?: string
    message?: string
}

/** 权限守门：未登录 401 / 无租户或租户不匹配 403 / 缺权限码 403（代码复用既有权限判定） */
export function guardAiFormSubmit(intent: AiActionIntent, actor: AiActor | null | undefined): AiFormGuardResult {
    if (!actor || !actor.hasSession) {
        return { ok: false, status: 401, errorCode: 'UNAUTHENTICATED', message: '未登录，禁止执行 AI 写入' }
    }
    const actorTenant = text(actor.tenantId)
    if (!actorTenant) {
        return { ok: false, status: 403, errorCode: 'NO_TENANT', message: '当前会话无租户，禁止执行 AI 写入' }
    }
    if (actorTenant !== intent.tenantId) {
        return { ok: false, status: 403, errorCode: 'TENANT_MISMATCH', message: '租户不匹配，禁止执行 AI 写入' }
    }
    const codes = aiFormGateCodes(intent.formKey, intent.variant)
    if (codes && codes.length > 0 && !hasPermissionCodes(actor.permissions, codes)) {
        return { ok: false, status: 403, errorCode: 'FORBIDDEN', message: '当前账号没有该 AI 写入操作权限' }
    }
    return { ok: true, status: 200 }
}

export interface AiActionResult {
    ok: boolean
    errorCode?: string
    message?: string
    status?: number
}

export interface AiSubmitResult extends AiActionResult {
    replayed?: boolean
    serverNo?: string
    serverId?: string
    idempotencyKey?: string
    errors?: Record<string, string[]>
    conflictCode?: string
}

export interface AiFormControllerState {
    status: AiFormStatus
    confirmed: boolean
    errorCode: string
    message: string
    serverNo: string
    serverId: string
    replayed: boolean
    undoAvailable: boolean
    validationErrors: Record<string, string[]>
    auditEvents: AiFormAuditEvent[]
}

export function createAiFormController(intent: AiActionIntent, deps: AiFormDeps) {
    const definition = resolveAiFormDefinition(intent.formKey, intent.variant)
    const model = buildAiFormModel(intent)
    const idempotencyKey = aiFormIdempotencyKey(intent)
    const now = deps.now || (() => new Date().toISOString())
    const state: AiFormControllerState = {
        status: 'pending',
        confirmed: false,
        errorCode: '',
        message: '',
        serverNo: '',
        serverId: '',
        replayed: false,
        undoAvailable: false,
        validationErrors: {},
        auditEvents: [],
    }

    function emit(event: AiFormAuditEventName, detail?: Record<string, unknown>): void {
        const ev: AiFormAuditEvent = {
            event,
            at: now(),
            actionId: intent.actionId,
            tenantId: intent.tenantId,
            formKey: intent.formKey,
            clientId: intent.clientId,
            idempotencyKey,
            confirmationId: intent.confirmationId,
            traceId: intent.traceId,
            detail,
        }
        state.auditEvents.push(ev)
        try { deps.auditSink?.(ev) } catch { /* 审计输出失败不影响状态机 */ }
    }

    emit('ai.form.intent.received', { ignoredFields: intent.ignoredFields })
    emit('ai.form.model.filled', { template: `${definition.formKey}@${definition.version}`, fieldCount: Object.keys(model.values).length })

    const submitter = (): FormSetSubmitter => deps.submit ?? createFormSetSubmitter()
    const saleSubmitter = (): SaleOrderApiCall => deps.saleSubmit ?? createSaleOrderSubmitter()
    const hasDb = (): boolean => Boolean(deps.db) && !deps.previewOnly

    function resetError(): void {
        state.errorCode = ''
        state.message = ''
        state.validationErrors = {}
    }

    async function confirm(): Promise<AiActionResult> {
        if (state.status !== 'pending') {
            return { ok: false, errorCode: 'INVALID_STATE', message: `当前状态 ${state.status} 不能再次确认` }
        }
        state.confirmed = true
        state.status = 'confirmed'
        resetError()
        emit('ai.form.confirmed')
        return { ok: true }
    }

    async function cancel(): Promise<AiActionResult> {
        if (state.status !== 'pending' && state.status !== 'confirmed') {
            return { ok: false, errorCode: 'INVALID_STATE', message: `当前状态 ${state.status} 不能取消` }
        }
        if (intent.reviewMode === 'ai_base' && intent.confirmationId && deps.reviewChain?.cancel) {
            try {
                await deps.reviewChain.cancel(intent.confirmationId)
            } catch (error) {
                state.errorCode = 'REVIEW_CANCEL_FAILED'
                state.message = error instanceof Error ? error.message : '取消 AI 审核记录失败'
                return { ok: false, errorCode: state.errorCode, message: state.message }
            }
        }
        state.status = 'cancelled'
        state.confirmed = false
        state.undoAvailable = false
        resetError()
        emit('ai.form.cancelled')
        return { ok: true }
    }

    async function submit(): Promise<AiSubmitResult> {
        // 未确认绝不落库（必须先在确认卡确认）
        if (!state.confirmed || (state.status !== 'confirmed' && state.status !== 'failed')) {
            if (state.status === 'submitted') {
                return { ok: true, replayed: true, idempotencyKey, serverNo: state.serverNo, serverId: state.serverId }
            }
            return { ok: false, errorCode: 'NOT_CONFIRMED', status: 409, message: '写操作尚未在确认卡确认，禁止落库' }
        }
        const guard = guardAiFormSubmit(intent, deps.actor)
        if (!guard.ok) {
            state.errorCode = guard.errorCode || 'FORBIDDEN'
            state.message = guard.message || '无权限执行 AI 写入'
            emit('ai.form.permission.denied', { status: guard.status, errorCode: guard.errorCode })
            return { ok: false, errorCode: state.errorCode, message: state.message, status: guard.status }
        }
        const validation = model.validate()
        if (!validation.valid) {
            state.validationErrors = validation.errors
            state.errorCode = 'VALIDATION_FAILED'
            state.message = `表单校验未通过，禁止提交：${summarizeAiValidationErrors(validation.errors)}；请取消后重新下发 AI 指令或改走人工录入`
            emit('ai.form.failed', { stage: 'validation', errorCode: 'VALIDATION_FAILED' })
            return { ok: false, errorCode: 'VALIDATION_FAILED', message: state.message, errors: validation.errors }
        }
        resetError()
        state.status = 'submitting'
        emit('ai.form.submit.started')

        // 既有 AI 底座确认链（仅 review-only 记录）
        if (intent.reviewMode === 'ai_base' && intent.confirmationId && deps.reviewChain?.confirm) {
            try {
                await deps.reviewChain.confirm(intent.confirmationId)
            } catch (error) {
                state.status = 'confirmed'
                state.confirmed = true
                state.errorCode = 'REVIEW_CONFIRM_FAILED'
                state.message = error instanceof Error ? error.message : 'AI 审核确认失败'
                emit('ai.form.failed', { stage: 'review', errorCode: 'REVIEW_CONFIRM_FAILED' })
                return { ok: false, errorCode: state.errorCode, message: state.message }
            }
        }

        const built = buildAiFormPayload(intent, model)

        // H5 预览（无 SQLite 本地库）：只走一次既有在线提交，不冒充离线
        if (!hasDb()) {
            const outcome = intent.formKey === 'sale.create'
                ? await submitSaleOrderPreview({ ...built.payload, idempotencyKey }, { submitOfflineOrders: saleSubmitter() })
                : await submitFormPreview(intent.formKey as FormSetDocKey, { ...built.payload, idempotencyKey }, { submit: submitter() })
            if (outcome.ok) {
                state.status = 'submitted'
                state.serverNo = String(outcome.serverNo || '')
                state.serverId = String(outcome.serverId || outcome.serverNo || '')
                state.message = outcome.serverNo ? `已提交，正式单号 ${outcome.serverNo}` : '已提交'
                emit('ai.form.submitted', { mode: 'preview', serverNo: state.serverNo })
                return { ok: true, serverNo: state.serverNo, serverId: state.serverId, idempotencyKey }
            }
            state.status = 'failed'
            state.errorCode = String(outcome.conflictCode || outcome.kind || 'SUBMIT_FAILED')
            state.message = outcome.message || '提交失败'
            emit('ai.form.failed', { mode: 'preview', errorCode: state.errorCode })
            return { ok: false, errorCode: state.errorCode, message: state.message, conflictCode: outcome.conflictCode }
        }

        const db = deps.db as LocalDatabaseLike
        try {
            // 幂等重放：同一 clientId + 稳定键已同步的单据直接回放结果，不再触达业务 API
            if (intent.formKey === 'sale.create') {
                const existing = await getSaleLocalDocument(db as any, intent.tenantId, intent.clientId)
                if (existing && existing.status === 'synced') {
                    state.status = 'submitted'
                    state.confirmed = true
                    state.replayed = true
                    state.serverNo = existing.billNo || ''
                    state.serverId = existing.billNo || ''
                    state.message = `已同步，正式单号 ${state.serverNo || '-'}（幂等重放）`
                    emit('ai.form.replayed', { serverNo: state.serverNo })
                    return { ok: true, replayed: true, serverNo: state.serverNo, serverId: state.serverId, idempotencyKey }
                }
            } else {
                const existing = await getFormSetLocalDocument(db as any, intent.tenantId, intent.formKey as FormSetDocKey, intent.clientId)
                if (existing && existing.status === 'synced') {
                    state.status = 'submitted'
                    state.confirmed = true
                    state.replayed = true
                    state.serverNo = existing.billNo || ''
                    state.serverId = existing.billNo || ''
                    state.message = `已同步，正式单号 ${state.serverNo || '-'}（幂等重放）`
                    emit('ai.form.replayed', { serverNo: state.serverNo })
                    return { ok: true, replayed: true, serverNo: state.serverNo, serverId: state.serverId, idempotencyKey }
                }
            }

            // 复用既有本地单据 + outbox 链路
            let doc: any
            if (intent.formKey === 'sale.create') {
                const saved = await saveSaleLocalDocument(db as any, intent.tenantId, built.saleDoc as SaleDocumentInput)
                doc = saved.document
                if (deps.online === false) {
                    await enqueueSaleOutbox(db as any, intent.tenantId, doc)
                    state.status = 'queued'
                    state.undoAvailable = true
                    state.message = '已进入离线 outbox 队列，联网后同幂等键同步'
                    emit('ai.form.queued')
                    return { ok: true, idempotencyKey, serverNo: '' }
                }
                await enqueueAndFlushSale(db as any, intent.tenantId, doc, { submitOfflineOrders: saleSubmitter() })
            } else {
                const saved = await saveFormSetLocalDocument(db as any, intent.tenantId, {
                    formKey: intent.formKey as FormSetDocKey,
                    clientId: intent.clientId,
                    payload: built.payload,
                    items: built.items as any,
                })
                doc = saved.document
                if (deps.online === false) {
                    await enqueueFormOutbox(db as any, intent.tenantId, intent.formKey as FormSetDocKey, doc)
                    state.status = 'queued'
                    state.undoAvailable = true
                    state.message = '已进入离线 outbox 队列，联网后同幂等键同步'
                    emit('ai.form.queued')
                    return { ok: true, idempotencyKey, serverNo: '' }
                }
                await enqueueAndFlushForm(db as any, intent.tenantId, intent.formKey as FormSetDocKey, doc, { submit: submitter() })
            }
            const fresh = intent.formKey === 'sale.create'
                ? await getSaleLocalDocument(db as any, intent.tenantId, intent.clientId)
                : await getFormSetLocalDocument(db as any, intent.tenantId, intent.formKey as FormSetDocKey, intent.clientId)
            if (fresh && fresh.status === 'synced') {
                state.status = 'submitted'
                state.serverNo = fresh.billNo || ''
                state.serverId = fresh.billNo || ''
                state.message = fresh.billNo ? `已提交，正式单号 ${fresh.billNo}` : '已提交'
                emit('ai.form.submitted', { mode: 'sqlite', serverNo: state.serverNo })
                return { ok: true, serverNo: state.serverNo, serverId: state.serverId, idempotencyKey }
            }
            state.status = 'failed'
            state.errorCode = String(fresh?.errorCode || 'SUBMIT_FAILED')
            state.message = fresh?.errorCode ? `提交失败（${fresh.errorCode}），本单已保留可重试` : '提交失败，本单已保留可重试'
            emit('ai.form.failed', { mode: 'sqlite', errorCode: state.errorCode })
            return { ok: false, errorCode: state.errorCode, message: state.message, conflictCode: state.errorCode, idempotencyKey }
        } catch (error: any) {
            const code = String(error?.code || error?.message || 'AI_SUBMIT_FAILED')
            state.status = 'failed'
            state.errorCode = code
            state.message = String(error?.message || 'AI 写入提交失败')
            emit('ai.form.failed', { stage: 'exception', errorCode: code })
            return { ok: false, errorCode: code, message: state.message }
        }
    }

    async function undo(): Promise<AiActionResult> {
        if (!hasDb() || state.status !== 'queued') {
            emit('ai.form.undo.rejected', { status: state.status })
            return { ok: false, errorCode: 'UNDO_UNAVAILABLE', message: '仅尚未发送的离线队列单据可撤销；已提交/已同步单据请走业务作废流程' }
        }
        const db = deps.db as LocalDatabaseLike
        try {
            const row = await getOutboxRow(db as any, intent.tenantId, idempotencyKey)
            if (!row || row.status !== 'pending') {
                emit('ai.form.undo.rejected', { outboxStatus: row?.status || 'missing' })
                return { ok: false, errorCode: 'UNDO_UNAVAILABLE', message: '队列记录已在发送或已完成，不能撤销' }
            }
            await deleteOutboxRow(db as any, intent.tenantId, idempotencyKey)
            await updateLocalDocumentStatus(db as any, intent.tenantId, intent.clientId, { status: 'cancelled', errorCode: null })
            state.status = 'undone'
            state.confirmed = false
            state.undoAvailable = false
            state.message = '已撤销离线队列中的 AI 写入，未发送至服务端'
            emit('ai.form.undone')
            return { ok: true }
        } catch (error: any) {
            emit('ai.form.undo.rejected', { error: String(error?.message || error) })
            return { ok: false, errorCode: 'UNDO_FAILED', message: String(error?.message || '撤销失败') }
        }
    }

    function noteShown(): void {
        emit('ai.form.confirm_card.shown', { template: `${definition.formKey}@${definition.version}` })
    }

    return {
        intent,
        definition,
        templateTag: `${definition.formKey}@${definition.version}`,
        model,
        idempotencyKey,
        state,
        confirm,
        cancel,
        submit,
        undo,
        noteShown,
    }
}

function summarizeAiValidationErrors(errors: Record<string, string[]>): string {
    const parts: string[] = []
    for (const messages of Object.values(errors || {})) {
        for (const message of messages || []) {
            const clean = String(message || '').trim()
            if (clean && !parts.includes(clean)) parts.push(clean)
        }
    }
    if (parts.length === 0) return '存在未通过校验的字段'
    return parts.slice(0, 3).join('；')
}

/* ── 确认卡 UI 点击流程（组件 onConfirm / canUndo 实际调用的处理器；单测可直接驱动） ── */

export type AiConfirmAction = 'confirm' | 'submit'

/**
 * 点击「确认并提交 / 重试提交 / 重新校验」时应执行的动作：
 *  - 仅 pending 需要先 confirm()（确认一次写入审阅）；
 *  - confirmed（含校验失败后仍保持的已确认态）/ failed 直接 submit()，复用同一 clientId 与幂等键；
 *  - 其它终态（submitting/queued/submitted/cancelled/undone）不可再点。
 */
export function resolveAiConfirmAction(status: AiFormStatus): AiConfirmAction | null {
    if (status === 'pending') return 'confirm'
    if (status === 'confirmed' || status === 'failed') return 'submit'
    return null
}

/** 确认卡撤销按钮可见/可用判定：仅离线入队且 outbox 行尚未发送（queued + undoAvailable）可撤销 */
export function canAiFormUndo(state: Pick<AiFormControllerState, 'status' | 'undoAvailable'>): boolean {
    return state.status === 'queued' && state.undoAvailable !== false
}

/** 真实联网状态：浏览器 navigator.onLine === false 或 uni 网络事件报告断开 → 离线 */
export function resolveAiFormOnline(env?: { online?: boolean }): boolean {
    if (env && env.online === false) return false
    if (env && env.online === true) return true
    try {
        if (typeof navigator !== 'undefined' && (navigator as any).onLine === false) return false
    } catch {
        /* navigator 不可用时按在线处理 */
    }
    return true
}

export interface AiConfirmClickDeps {
    controller: ReturnType<typeof createAiFormController>
    ready: boolean
    submitting: boolean
    gate?: { enabled: boolean; hint?: string } | null
    /** 点击前同步当前会话/联网状态（组件用于刷新 actor 与 deps.online） */
    before?: () => void
}

export interface AiConfirmClickResult {
    clicked: boolean
    action?: AiConfirmAction
    ok: boolean
    status: AiFormStatus
    errorCode?: string
    message?: string
    toast?: string
    result?: AiSubmitResult
}

/**
 * 确认卡「确认并提交 / 重试提交 / 重新校验」点击流程：
 *  - pending → confirm() → submit()；
 *  - confirmed / failed → 直接 submit()（不重复 confirm，不新建 clientId/幂等键）；
 *  - 校验失败保持 confirmed + errorCode=VALIDATION_FAILED + 明确指引，再次点击仍只做校验、零业务 API。
 */
export async function clickAiFormConfirm(deps: AiConfirmClickDeps): Promise<AiConfirmClickResult> {
    const c = deps.controller
    if (!deps.ready || deps.submitting) {
        return { clicked: false, ok: false, status: c.state.status }
    }
    try { deps.before?.() } catch { /* 状态同步失败不阻断点击 */ }
    if (deps.gate && !deps.gate.enabled) {
        return { clicked: false, ok: false, status: c.state.status, toast: deps.gate.hint || '当前无权执行 AI 写入' }
    }
    const action = resolveAiConfirmAction(c.state.status)
    if (!action) {
        return { clicked: false, ok: false, status: c.state.status, errorCode: 'INVALID_STATE', message: `当前状态 ${c.state.status} 不可提交` }
    }
    if (action === 'confirm') {
        const confirmed = await c.confirm()
        if (!confirmed.ok) {
            return {
                clicked: true,
                action,
                ok: false,
                status: c.state.status,
                errorCode: confirmed.errorCode,
                message: confirmed.message,
            }
        }
    }
    const result = await c.submit()
    return {
        clicked: true,
        action,
        ok: result.ok,
        status: c.state.status,
        errorCode: result.errorCode,
        message: result.message,
        result,
    }
}

/* ── AI 意图交接（AI 对话/工具预览 → 移动端确认卡入口；仅进程内存 + TTL，不写任何持久存储） ── */

interface StagedIntent {
    raw: unknown
    at: number
}

const HANDOFF_TTL_MS = 10 * 60 * 1000
let stagedIntent: StagedIntent | null = null

export function stageAiFormIntent(raw: unknown, nowMs = Date.now()): void {
    stagedIntent = { raw, at: nowMs }
}

export function peekAiFormIntent(nowMs = Date.now()): unknown | null {
    if (!stagedIntent) return null
    if (nowMs - stagedIntent.at > HANDOFF_TTL_MS) {
        stagedIntent = null
        return null
    }
    return stagedIntent.raw
}

export function consumeAiFormIntent(nowMs = Date.now()): unknown | null {
    const raw = peekAiFormIntent(nowMs)
    stagedIntent = null
    return raw
}

export function clearAiFormIntent(): void {
    stagedIntent = null
}

/** 解码入口 query 的 intent 参数（URI 编码 JSON；AI 预填入口用于 H5 联调/证据） */
export function decodeAiIntentParam(encoded: string): unknown | null {
    const value = text(encoded)
    if (!value) return null
    try {
        return JSON.parse(value)
    } catch { /* try decodeURIComponent */ }
    try {
        return JSON.parse(decodeURIComponent(value))
    } catch {
        return null
    }
}

/** 入口页面统一构造意图：租户只取当前登录会话，不采信 URL/AI 载荷里的 tenantId */
export function buildEntryAiIntent(raw: unknown, ctx: AiIntentContext): AiActionIntent {
    return normalizeAiIntent(raw, ctx)
}

export default {
    AI_FORM_KEYS,
    aiFormGateCodes,
    normalizeAiIntent,
    resolveAiFormDefinition,
    aiFormIdempotencyKey,
    buildAiFormModel,
    buildAiConfirmView,
    createAiReadonlyBridge,
    buildAiFormPayload,
    guardAiFormSubmit,
    createAiFormController,
    stageAiFormIntent,
    peekAiFormIntent,
    consumeAiFormIntent,
    clearAiFormIntent,
    decodeAiIntentParam,
    buildEntryAiIntent,
}
