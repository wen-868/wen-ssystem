/**
 * MS-MOB-ZXFORM-FORM-SET-02 · 其余核心表单族模板定义（8 族）
 *
 * 每个模板族只有一份 FormDefinition（字段/分区/规则由模板驱动），由通用
 * ZxFormSection → ZxFormField / ZxFormLineItems 渲染，业务差异只在模板与
 * formset 桥接器；页面薄壳不含逐字段模板与专属大段 SCSS。
 */
import type { FormDefinition, FormField, FormSection, FormVariant } from '../core/types'

export type FormSetKey =
    | 'purchase.create'
    | 'purchase.inbound'
    | 'sale.return'
    | 'purchase.return'
    | 'finance.receipt'
    | 'finance.payment'
    | 'inventory.adjust'
    | 'party.master'

export const FORMSET_FORM_KEYS: readonly FormSetKey[] = [
    'purchase.create',
    'purchase.inbound',
    'sale.return',
    'purchase.return',
    'finance.receipt',
    'finance.payment',
    'inventory.adjust',
    'party.master',
]

const BASE_HEADER_FIELDS: FormField[] = [
    { key: 'clientId', label: '本地单号', type: 'readonly', hidden: true },
    { key: 'idempotencyKey', label: '幂等键', type: 'readonly', hidden: true },
    { key: 'storeId', label: '门店 ID', type: 'number', defaultValue: 1 },
]

function docSections(headerFields: FormField[], withItems: boolean, summaryFields: FormField[]): FormSection[] {
    const sections: FormSection[] = [
        {
            key: 'header',
            title: '基本信息',
            widget: { grouped: true, layout: 'formset-header' },
            fields: [...BASE_HEADER_FIELDS, ...headerFields],
        },
    ]
    if (withItems) {
        sections.push({
            key: 'items',
            title: '商品明细',
            widget: { grouped: true, layout: 'formset-items' },
            fields: [{ key: 'items', label: '商品明细', type: 'lineItems', widget: { variant: 'sale', addLabel: '添加商品', scanLabel: '扫码' } }],
        })
    }
    sections.push({
        key: 'summary',
        title: '汇总',
        widget: { grouped: true, layout: 'formset-summary' },
        fields: summaryFields,
    })
    return sections
}

const SUMMARY_AMOUNT: FormField[] = [
    { key: 'itemCount', label: '商品种数', type: 'derived', widget: { display: 'itemCount' } },
    { key: 'goodsAmount', label: '商品总额', type: 'derived', widget: { display: 'goodsAmount' } },
    { key: 'totalAmount', label: '合计金额', type: 'derived', widget: { display: 'totalAmount' } },
]

const ITEM_REQUIRED_RULE = {
    id: 'rule-formset-items-required',
    when: 'itemCount === 0',
    effect: 'error' as const,
    target: 'items',
    message: '请至少添加一个商品',
}

const ITEMS_PLUGINS = ['unitChain', 'scan']
const NO_ITEMS_PLUGINS = ['scan']

export const PURCHASE_CREATE_DEFINITION: FormDefinition = {
    formKey: 'purchase.create',
    version: 1,
    title: '采购开单',
    sections: docSections(
        [
            { key: 'supplierId', label: '供应商 ID', type: 'number', defaultValue: 0 },
            { key: 'supplierName', label: '供应商', type: 'text', placeholder: '请填写供应商名称' },
            { key: 'orderDate', label: '采购日期', type: 'date' },
            { key: 'remark', label: '备注', type: 'textarea' },
        ],
        true,
        SUMMARY_AMOUNT,
    ),
    rules: [ITEM_REQUIRED_RULE],
    plugins: ITEMS_PLUGINS,
    themeTokenSet: 'zx-business',
}

export const PURCHASE_INBOUND_DEFINITION: FormDefinition = {
    formKey: 'purchase.inbound',
    version: 1,
    title: '采购入库',
    sections: docSections(
        [
            { key: 'supplierId', label: '供应商 ID', type: 'number', defaultValue: 0 },
            { key: 'supplierName', label: '供应商', type: 'text', placeholder: '请填写供应商名称' },
            { key: 'orderNo', label: '采购单号', type: 'text', placeholder: '选填，关联采购订单' },
            { key: 'remark', label: '备注', type: 'textarea' },
        ],
        true,
        SUMMARY_AMOUNT,
    ),
    rules: [ITEM_REQUIRED_RULE],
    plugins: ITEMS_PLUGINS,
    themeTokenSet: 'zx-business',
}

export const SALE_RETURN_DEFINITION: FormDefinition = {
    formKey: 'sale.return',
    version: 1,
    title: '销售退货',
    sections: docSections(
        [
            { key: 'sourceBillNo', label: '原销售单号', type: 'text', placeholder: '选填，关联原销售单' },
            { key: 'customerId', label: '客户 ID', type: 'number', defaultValue: 0 },
            { key: 'customerName', label: '客户', type: 'text', placeholder: '散客可留空' },
            { key: 'remark', label: '备注', type: 'textarea' },
        ],
        true,
        SUMMARY_AMOUNT,
    ),
    rules: [ITEM_REQUIRED_RULE],
    plugins: ITEMS_PLUGINS,
    themeTokenSet: 'zx-business',
}

export const PURCHASE_RETURN_DEFINITION: FormDefinition = {
    formKey: 'purchase.return',
    version: 1,
    title: '采购退货',
    sections: docSections(
        [
            { key: 'orderNo', label: '原采购单号', type: 'text', placeholder: '选填，关联采购订单' },
            { key: 'supplierId', label: '供应商 ID', type: 'number', defaultValue: 0 },
            { key: 'supplierName', label: '供应商', type: 'text', placeholder: '请填写供应商名称' },
            { key: 'remark', label: '备注', type: 'textarea' },
        ],
        true,
        SUMMARY_AMOUNT,
    ),
    rules: [ITEM_REQUIRED_RULE],
    plugins: ITEMS_PLUGINS,
    themeTokenSet: 'zx-business',
}

const FINANCE_SUMMARY: FormField[] = [
    { key: 'amountSummary', label: '金额汇总', type: 'derived', widget: { display: 'totalAmount' } },
]

export const FINANCE_RECEIPT_DEFINITION: FormDefinition = {
    formKey: 'finance.receipt',
    version: 1,
    title: '收款单',
    sections: docSections(
        [
            { key: 'customerId', label: '客户 ID', type: 'number', defaultValue: 0 },
            { key: 'customerName', label: '客户', type: 'text', placeholder: '散客可留空' },
            {
                key: 'receiptType',
                label: '收款类型',
                type: 'chips',
                defaultValue: 'SALE',
                widget: { options: [{ label: '销售收款', value: 'SALE' }, { label: '预收', value: 'ADVANCE' }, { label: '其它', value: 'OTHER' }] },
            },
            { key: 'amount', label: '收款金额', type: 'amount', defaultValue: 0, required: true },
            {
                key: 'paymentMethod',
                label: '收款方式',
                type: 'chips',
                defaultValue: 'CASH',
                widget: {
                    options: [
                        { label: '现金', value: 'CASH' },
                        { label: '微信', value: 'WECHAT' },
                        { label: '支付宝', value: 'ALIPAY' },
                        { label: '银行', value: 'BANK' },
                    ],
                },
            },
            { key: 'receivedDate', label: '收款日期', type: 'date' },
            { key: 'remark', label: '备注', type: 'textarea' },
        ],
        false,
        FINANCE_SUMMARY,
    ),
    rules: [{ id: 'rule-receipt-amount', when: 'amount <= 0', effect: 'error', target: 'amount', message: '收款金额必须大于 0' }],
    plugins: NO_ITEMS_PLUGINS,
    themeTokenSet: 'zx-business',
}

export const FINANCE_PAYMENT_DEFINITION: FormDefinition = {
    formKey: 'finance.payment',
    version: 1,
    title: '付款单',
    sections: docSections(
        [
            { key: 'supplierId', label: '供应商 ID', type: 'number', defaultValue: 0 },
            { key: 'supplierName', label: '供应商', type: 'text', placeholder: '请填写供应商名称' },
            {
                key: 'paymentType',
                label: '付款类型',
                type: 'chips',
                defaultValue: 'PURCHASE',
                widget: { options: [{ label: '采购付款', value: 'PURCHASE' }, { label: '预付款', value: 'ADVANCE' }, { label: '其它', value: 'OTHER' }] },
            },
            { key: 'amount', label: '付款金额', type: 'amount', defaultValue: 0, required: true },
            {
                key: 'paymentMethod',
                label: '付款方式',
                type: 'chips',
                defaultValue: 'CASH',
                widget: {
                    options: [
                        { label: '现金', value: 'CASH' },
                        { label: '微信', value: 'WECHAT' },
                        { label: '支付宝', value: 'ALIPAY' },
                        { label: '银行', value: 'BANK' },
                    ],
                },
            },
            { key: 'paidDate', label: '付款日期', type: 'date' },
            { key: 'remark', label: '备注', type: 'textarea' },
        ],
        false,
        FINANCE_SUMMARY,
    ),
    rules: [{ id: 'rule-payment-amount', when: 'amount <= 0', effect: 'error', target: 'amount', message: '付款金额必须大于 0' }],
    plugins: NO_ITEMS_PLUGINS,
    themeTokenSet: 'zx-business',
}

export const INVENTORY_ADJUST_DEFINITION: FormDefinition = {
    formKey: 'inventory.adjust',
    version: 1,
    title: '库存调整/盘点',
    sections: docSections(
        [
            { key: 'title', label: '标题', type: 'text', placeholder: '盘点/调整标题', required: true },
            {
                key: 'adjustMode',
                label: '单据类型',
                type: 'chips',
                defaultValue: 'CHECK',
                widget: { options: [{ label: '盘点', value: 'CHECK' }, { label: '库存调整', value: 'ADJUST' }] },
            },
            { key: 'reason', label: '原因', type: 'text', placeholder: '盘点/调整原因' },
            { key: 'remark', label: '备注', type: 'textarea' },
        ],
        true,
        [
            { key: 'itemCount', label: '商品种数', type: 'derived', widget: { display: 'itemCount' } },
            { key: 'totalQty', label: '合计数量', type: 'derived', widget: { display: 'totalQty' } },
        ],
    ),
    rules: [{ id: 'rule-inventory-title', when: "title === ''", effect: 'error', target: 'title', message: '请填写标题' }],
    plugins: ITEMS_PLUGINS,
    themeTokenSet: 'zx-business',
}

const PARTY_HEADER: FormField[] = [
    { key: 'clientId', label: '本地单号', type: 'readonly', hidden: true },
    { key: 'idempotencyKey', label: '幂等键', type: 'readonly', hidden: true },
    { key: 'serverId', label: '服务端 ID', type: 'number', defaultValue: 0 },
    { key: 'name', label: '名称', type: 'text', placeholder: '名称', required: true },
    { key: 'mobile', label: '电话', type: 'text', placeholder: '联系电话' },
    { key: 'category', label: '分类', type: 'text', placeholder: '分类' },
    { key: 'priceTier', label: '价格档', type: 'chips', defaultValue: 'RETAIL', widget: { options: [{ label: '零售', value: 'RETAIL' }, { label: '批发', value: 'WHOLESALE' }, { label: '会员', value: 'MEMBER' }] } },
    { key: 'contactPerson', label: '联系人', type: 'text' },
    { key: 'address', label: '地址', type: 'text' },
    { key: 'remark', label: '备注', type: 'textarea' },
]

const PARTY_VARIANTS: FormVariant[] = [
    { name: 'customer', title: '客户/会员', fieldOverrides: { contactPerson: { hidden: true }, category: { label: '客户分类' } } },
    { name: 'supplier', title: '供应商', fieldOverrides: { priceTier: { hidden: true }, contactPerson: { label: '联系人' }, category: { label: '供应商分类' } } },
]

export const PARTY_MASTER_DEFINITION: FormDefinition = {
    formKey: 'party.master',
    version: 1,
    title: '往来主档',
    variants: PARTY_VARIANTS,
    sections: [
        {
            key: 'header',
            title: '往来主档',
            widget: { grouped: true, layout: 'formset-header' },
            fields: PARTY_HEADER,
        },
    ],
    rules: [{ id: 'rule-party-name', when: "name === ''", effect: 'error', target: 'name', message: '请填写名称' }],
    plugins: NO_ITEMS_PLUGINS,
    themeTokenSet: 'zx-business',
}

export const FORMSET_DEFINITIONS: Record<FormSetKey, FormDefinition> = {
    'purchase.create': PURCHASE_CREATE_DEFINITION,
    'purchase.inbound': PURCHASE_INBOUND_DEFINITION,
    'sale.return': SALE_RETURN_DEFINITION,
    'purchase.return': PURCHASE_RETURN_DEFINITION,
    'finance.receipt': FINANCE_RECEIPT_DEFINITION,
    'finance.payment': FINANCE_PAYMENT_DEFINITION,
    'inventory.adjust': INVENTORY_ADJUST_DEFINITION,
    'party.master': PARTY_MASTER_DEFINITION,
}

/** 解析模板变体（按 variant.fieldOverrides 合并字段属性；不改记录数据） */
export function resolveFormSetDefinition(formKey: FormSetKey, variant?: string): FormDefinition {
    const base = FORMSET_DEFINITIONS[formKey]
    if (!base) throw new Error(`未注册表单族模板: ${formKey}`)
    if (!variant) return base
    const v = (base.variants || []).find((item) => item.name === variant)
    if (!v) return base
    return {
        ...base,
        variant: v.name,
        title: v.title || base.title,
        sections: base.sections.map((section) => ({
            ...section,
            fields: section.fields.map((field) => {
                const patch = v.fieldOverrides?.[field.key]
                return patch ? ({ ...field, ...patch } as FormField) : { ...field }
            }),
        })),
    }
}
