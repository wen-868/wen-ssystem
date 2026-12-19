/**
 * MS-MOB-ZXFORM-FORM-SET-02 · 其余核心表单族模板定义（8 族）
 *
 * 每个模板族只有一份 FormDefinition（字段/分区/规则由模板驱动），由通用
 * ZxFormSection → ZxFormField / ZxFormLineItems 渲染，业务差异只在模板与
 * formset 桥接器；页面薄壳不含逐字段模板与专属大段 SCSS。
 *
 * 门店/供应商/客户选择：模板提供 selectCustom 选择器字段（widget.picker +
 * pickerAction），由通用薄壳弹出真实接口加载的选项并回填 id + 名称字段；
 * 不写死 storeId=1，不把 supplierId/customerId 做成可手填的裸数字。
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

const META_FIELDS: FormField[] = [
    { key: 'clientId', label: '本地单号', type: 'readonly', hidden: true },
    { key: 'idempotencyKey', label: '幂等键', type: 'readonly', hidden: true },
]

/** 门店选择：id 隐藏保存，名称走通用下拉选择器（不提供 storeId 默认值 1） */
const STORE_FIELDS: FormField[] = [
    { key: 'storeId', label: '门店 ID', type: 'number', hidden: true, defaultValue: 0 },
    {
        key: 'storeName',
        label: '门店',
        type: 'selectCustom',
        placeholder: '请选择门店',
        required: true,
        widget: { picker: true, pickerAction: 'pick-store' },
    },
]

function supplierFields(placeholder = '请选择供应商'): FormField[] {
    return [
        { key: 'supplierId', label: '供应商 ID', type: 'number', hidden: true, defaultValue: 0 },
        {
            key: 'supplierName',
            label: '供应商',
            type: 'selectCustom',
            placeholder,
            required: true,
            widget: { picker: true, pickerAction: 'pick-supplier' },
        },
    ]
}

function customerFields(required: boolean, placeholder = '请选择客户（散客可留空）'): FormField[] {
    return [
        { key: 'customerId', label: '客户 ID', type: 'number', hidden: true, defaultValue: 0 },
        {
            key: 'customerName',
            label: '客户',
            type: 'selectCustom',
            placeholder,
            required,
            widget: { picker: true, pickerAction: 'pick-customer' },
        },
    ]
}

function docSections(headerFields: FormField[], withItems: boolean, summaryFields: FormField[]): FormSection[] {
    const sections: FormSection[] = [
        {
            key: 'header',
            title: '基本信息',
            widget: { grouped: true, layout: 'formset-header' },
            fields: [...META_FIELDS, ...headerFields],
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
    if (summaryFields.length > 0) {
        sections.push({
            key: 'summary',
            title: '汇总',
            widget: { grouped: true, layout: 'formset-summary' },
            fields: summaryFields,
        })
    }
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

const STORE_REQUIRED_RULE = {
    id: 'rule-formset-store-required',
    when: 'storeId <= 0',
    effect: 'error' as const,
    target: 'storeName',
    message: '请选择门店（无可用门店时不可提交）',
}

const SUPPLIER_REQUIRED_RULE = {
    id: 'rule-formset-supplier-required',
    when: 'supplierId <= 0',
    effect: 'error' as const,
    target: 'supplierName',
    message: '请选择供应商',
}

const CUSTOMER_REQUIRED_RULE = {
    id: 'rule-formset-customer-required',
    when: 'customerId <= 0',
    effect: 'error' as const,
    target: 'customerName',
    message: '请选择客户',
}

const ITEMS_PLUGINS = ['unitChain', 'scan']
const NO_ITEMS_PLUGINS = ['scan']

export const PURCHASE_CREATE_DEFINITION: FormDefinition = {
    formKey: 'purchase.create',
    version: 1,
    title: '采购开单',
    sections: docSections(
        [
            ...supplierFields(),
            ...STORE_FIELDS,
            { key: 'orderDate', label: '采购日期', type: 'date' },
            { key: 'taxIncluded', label: '含税单价', type: 'switch' },
            {
                key: 'taxRate',
                label: '税率(%)',
                type: 'number',
                placeholder: '0-100',
                validations: [
                    { rule: 'min', value: 0, message: '税率不能小于 0' },
                    { rule: 'max', value: 100, message: '税率不能大于 100' },
                ],
            },
            { key: 'remark', label: '备注', type: 'textarea' },
        ],
        true,
        SUMMARY_AMOUNT,
    ),
    rules: [ITEM_REQUIRED_RULE, STORE_REQUIRED_RULE, SUPPLIER_REQUIRED_RULE],
    plugins: ITEMS_PLUGINS,
    themeTokenSet: 'zx-business',
}

export const PURCHASE_INBOUND_DEFINITION: FormDefinition = {
    formKey: 'purchase.inbound',
    version: 1,
    title: '采购入库',
    sections: docSections(
        [
            ...supplierFields(),
            ...STORE_FIELDS,
            { key: 'orderNo', label: '采购单号', type: 'text', placeholder: '选填，关联采购订单' },
            { key: 'remark', label: '备注', type: 'textarea' },
        ],
        true,
        SUMMARY_AMOUNT,
    ),
    rules: [ITEM_REQUIRED_RULE, STORE_REQUIRED_RULE, SUPPLIER_REQUIRED_RULE],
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
            ...customerFields(false),
            ...STORE_FIELDS,
            { key: 'remark', label: '备注', type: 'textarea' },
        ],
        true,
        SUMMARY_AMOUNT,
    ),
    rules: [ITEM_REQUIRED_RULE, STORE_REQUIRED_RULE],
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
            ...supplierFields(),
            ...STORE_FIELDS,
            { key: 'remark', label: '备注', type: 'textarea' },
        ],
        true,
        SUMMARY_AMOUNT,
    ),
    rules: [ITEM_REQUIRED_RULE, STORE_REQUIRED_RULE, SUPPLIER_REQUIRED_RULE],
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
            ...customerFields(true, '请选择收款客户'),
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
    rules: [
        { id: 'rule-receipt-amount', when: 'amount <= 0', effect: 'error', target: 'amount', message: '收款金额必须大于 0' },
        CUSTOMER_REQUIRED_RULE,
    ],
    plugins: NO_ITEMS_PLUGINS,
    themeTokenSet: 'zx-business',
}

export const FINANCE_PAYMENT_DEFINITION: FormDefinition = {
    formKey: 'finance.payment',
    version: 1,
    title: '付款单',
    sections: docSections(
        [
            ...supplierFields(),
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
    rules: [
        { id: 'rule-payment-amount', when: 'amount <= 0', effect: 'error', target: 'amount', message: '付款金额必须大于 0' },
        SUPPLIER_REQUIRED_RULE,
    ],
    plugins: NO_ITEMS_PLUGINS,
    themeTokenSet: 'zx-business',
}

/**
 * 库存调整/盘点：
 * - CHECK（盘点）：后端 POST /admin/stock-checks 真实契约为 { storeId, remark }，
 *   不接受任何商品明细 ⇒ 模板在 CHECK 模式下隐藏 items/汇总（visible 规则），
 *   不得让用户录入后静默丢弃；标题并入备注持久化。
 * - ADJUST（库存调整）：逐行调用 /store/inventory/adjust（真实支持 skuId/change/storeId）。
 */
export const INVENTORY_ADJUST_DEFINITION: FormDefinition = {
    formKey: 'inventory.adjust',
    version: 1,
    title: '库存调整/盘点',
    sections: docSections(
        [
            ...STORE_FIELDS,
            {
                key: 'adjustMode',
                label: '单据类型',
                type: 'chips',
                defaultValue: 'CHECK',
                widget: { options: [{ label: '盘点', value: 'CHECK' }, { label: '库存调整', value: 'ADJUST' }] },
            },
            { key: 'title', label: '标题', type: 'text', placeholder: '盘点/调整标题', required: true },
            { key: 'reason', label: '原因', type: 'text', placeholder: '库存调整原因' },
            { key: 'remark', label: '备注', type: 'textarea' },
        ],
        true,
        [
            { key: 'itemCount', label: '商品种数', type: 'derived', widget: { display: 'itemCount' } },
            { key: 'totalQty', label: '合计数量', type: 'derived', widget: { display: 'totalQty' } },
        ],
    ),
    rules: [
        STORE_REQUIRED_RULE,
        { id: 'rule-inventory-title', when: "title === ''", effect: 'error', target: 'title', message: '请填写标题' },
        // CHECK 模式（盘点创建接口不支持明细）隐藏可录入的明细与数量汇总，避免静默丢弃：
        // visible 规则的语义是「为真才可见」⇒ 仅在 ADJUST 模式可见。
        { id: 'rule-inventory-show-items', when: "adjustMode === 'ADJUST'", effect: 'visible', target: 'items' },
        { id: 'rule-inventory-show-count', when: "adjustMode === 'ADJUST'", effect: 'visible', target: 'itemCount' },
        { id: 'rule-inventory-show-qty', when: "adjustMode === 'ADJUST'", effect: 'visible', target: 'totalQty' },
        { id: 'rule-inventory-show-reason', when: "adjustMode === 'ADJUST'", effect: 'visible', target: 'reason' },
        // ADJUST 模式才要求商品明细
        { id: 'rule-inventory-items-required', when: "adjustMode === 'ADJUST' && itemCount === 0", effect: 'error', target: 'items', message: '请至少添加一个商品' },
    ],
    plugins: ITEMS_PLUGINS,
    themeTokenSet: 'zx-business',
}

const PHONE_VALIDATION = {
    rule: 'pattern' as const,
    value: '^1[3-9]\\d{9}$',
    message: '手机号格式不正确',
}

/**
 * 往来主档字段逐项对齐真实契约：
 * - 客户（customer）：POST /store/members/manage（member-detail.vue 真实新增契约，
 *   权限 customer:create）：name/mobile/customerType(RETAIL|WHOLESALE)/address/
 *   cardNo/contact/gender/birthday/province/city/district/tags/remark。
 * - 供应商（supplier）：POST /admin/suppliers：name/shortName/supplyType/province/
 *   city/district/address/settlementType(CASH|MONTHLY|QUARTERLY)/settlementDay/
 *   taxRate(0..1)/bankName/bankAccount/bankAccountName/contactPerson/contactMobile/remark。
 * 后端不支持的字段（如客户价格档 MEMBER、admin/members 已剥离字段）不进入模板。
 */
const PARTY_HEADER: FormField[] = [
    { key: 'clientId', label: '本地单号', type: 'readonly', hidden: true },
    { key: 'idempotencyKey', label: '幂等键', type: 'readonly', hidden: true },
    { key: 'serverId', label: '服务端 ID', type: 'number', hidden: true, defaultValue: 0 },
    {
        key: 'name',
        label: '名称',
        type: 'text',
        placeholder: '名称',
        required: true,
        validations: [{ rule: 'maxLength', value: 64, message: '名称不能超过 64 字' }],
    },
    // 客户（/store/members/manage）
    { key: 'mobile', label: '手机号', type: 'text', placeholder: '11 位手机号', validations: [PHONE_VALIDATION] },
    {
        key: 'customerType',
        label: '客户类型',
        type: 'chips',
        defaultValue: 'RETAIL',
        widget: { options: [{ label: '零售', value: 'RETAIL' }, { label: '批发', value: 'WHOLESALE' }] },
    },
    { key: 'cardNo', label: '会员卡号', type: 'text' },
    { key: 'contact', label: '联系人', type: 'text' },
    {
        key: 'gender',
        label: '性别',
        type: 'chips',
        widget: { options: [{ label: '男', value: 'MALE' }, { label: '女', value: 'FEMALE' }] },
    },
    { key: 'birthday', label: '生日', type: 'date' },
    { key: 'tags', label: '标签（逗号分隔）', type: 'text', placeholder: '标签1,标签2' },
    // 供应商（/admin/suppliers）
    { key: 'shortName', label: '简称', type: 'text' },
    { key: 'supplyType', label: '供应商分类', type: 'text', placeholder: '供应类型/分类' },
    { key: 'contactPerson', label: '联系人', type: 'text' },
    { key: 'contactMobile', label: '联系电话', type: 'text', placeholder: '联系电话', validations: [PHONE_VALIDATION] },
    {
        key: 'settlementType',
        label: '结算方式',
        type: 'chips',
        defaultValue: 'CASH',
        widget: { options: [{ label: '现结', value: 'CASH' }, { label: '月结', value: 'MONTHLY' }, { label: '季结', value: 'QUARTERLY' }] },
    },
    { key: 'settlementDay', label: '结算日（1-31）', type: 'text', placeholder: '选填' },
    { key: 'taxRate', label: '默认税率(0-1)', type: 'number', validations: [{ rule: 'min', value: 0, message: '税率不能小于 0' }, { rule: 'max', value: 1, message: '税率不能大于 1' }] },
    { key: 'bankName', label: '开户行', type: 'text' },
    { key: 'bankAccount', label: '银行账号', type: 'text' },
    { key: 'bankAccountName', label: '开户名', type: 'text' },
    // 共用
    { key: 'province', label: '省', type: 'text' },
    { key: 'city', label: '市', type: 'text' },
    { key: 'district', label: '区/县', type: 'text' },
    { key: 'address', label: '地址', type: 'text' },
    { key: 'remark', label: '备注', type: 'textarea' },
]

const CUSTOMER_HIDDEN: Record<string, Partial<FormField>> = {
    shortName: { hidden: true },
    supplyType: { hidden: true },
    contactPerson: { hidden: true },
    contactMobile: { hidden: true },
    settlementType: { hidden: true },
    settlementDay: { hidden: true },
    taxRate: { hidden: true },
    bankName: { hidden: true },
    bankAccount: { hidden: true },
    bankAccountName: { hidden: true },
    serverId: { hidden: true },
}

const SUPPLIER_HIDDEN: Record<string, Partial<FormField>> = {
    mobile: { hidden: true },
    customerType: { hidden: true },
    cardNo: { hidden: true },
    contact: { hidden: true },
    gender: { hidden: true },
    birthday: { hidden: true },
    tags: { hidden: true },
    serverId: { hidden: true },
}

const PARTY_VARIANTS: FormVariant[] = [
    {
        name: 'customer',
        title: '客户/会员',
        fieldOverrides: {
            ...CUSTOMER_HIDDEN,
            // 客户新增契约必填：name + mobile（customerType 默认 RETAIL）
            mobile: { hidden: false, required: true, placeholder: '11 位手机号' },
            contact: { label: '联系人' },
        },
    },
    {
        name: 'supplier',
        title: '供应商',
        fieldOverrides: {
            ...SUPPLIER_HIDDEN,
            contactPerson: { label: '联系人' },
            contactMobile: { label: '联系电话' },
            supplyType: { label: '供应商分类' },
            settlementType: { label: '结算方式' },
        },
    },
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
        rules: [...(base.rules || []), ...(v.rules || [])],
    }
}
