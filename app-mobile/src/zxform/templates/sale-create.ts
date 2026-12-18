/**
 * 销售开单模板 sale.create（唯一一份 FormDefinition，承载任意多张销售单记录）
 *
 * 模板只定义字段语义/布局/规则/计算插件；每张销售单的数据在 SQLite 本地单据
 * （zx_local_document + zx_local_document_item）里，不按单据/商品复制模板。
 * 渲染走通用 ZxFormSection / ZxFormField / ZxFormLineItems / ZxFormSummary 壳层，
 * 业务差异仅放在本模板的 type/widget 与宿主字段桥接器（sale-create-bridge）。
 */
import type { FormDefinition } from '../core/types'

export const SALE_CREATE_FORM_KEY = 'sale.create'
export const SALE_CREATE_FORM_VERSION = 1

export const SALE_CREATE_DEFINITION: FormDefinition = {
    formKey: SALE_CREATE_FORM_KEY,
    version: SALE_CREATE_FORM_VERSION,
    title: '销售开单',
    sections: [
        {
            key: 'header',
            title: '客户与单据',
            widget: { grouped: true, layout: 'sale-header' },
            fields: [
                { key: 'clientId', label: '本地单号', type: 'readonly', hidden: true },
                { key: 'idempotencyKey', label: '幂等键', type: 'readonly', hidden: true },
                { key: 'customerId', label: '客户 ID', type: 'readonly', hidden: true },
                { key: 'storeId', label: '门店 ID', type: 'readonly', hidden: true },
                { key: 'storeName', label: '门店', type: 'readonly', hidden: true },
                { key: 'customerName', label: '客户', type: 'selectCustom', placeholder: '请选择客户', widget: { picker: true, pickerAction: 'customer-picker', library: 'customers' } },
                { key: 'saleType', label: '销售类型', type: 'chips', defaultValue: 'CASH', widget: {
                    options: [{ label: '现结', value: 'CASH' }, { label: '赊账', value: 'CREDIT' }],
                    labelText: '销售类型',
                } },
                { key: 'inventoryCheck', label: '库存校验', type: 'switch', defaultValue: true, hint: '关闭时不校验负库存' },
                { key: 'traceRequired', label: '追溯码', type: 'switch', defaultValue: false, hint: '开启后开单需录入追溯码' },
                { key: 'remark', label: '备注', type: 'textarea' },
            ],
        },
        {
            key: 'items',
            title: '商品明细',
            widget: { grouped: true, layout: 'sale-items' },
            fields: [
                { key: 'items', label: '商品明细', type: 'lineItems', widget: { variant: 'sale', addLabel: '添加商品', scanLabel: '扫码' } },
            ],
        },
        {
            key: 'summary',
            title: '金额汇总',
            widget: { grouped: true, layout: 'sale-summary' },
            fields: [
                { key: 'itemCount', label: '商品种数', type: 'derived', widget: { display: 'itemCount' } },
                { key: 'goodsAmount', label: '商品总额', type: 'derived', widget: { display: 'goodsAmount' } },
                { key: 'discountAmount', label: '优惠金额', type: 'derived', widget: { display: 'discountAmount' } },
                { key: 'receivableAmount', label: '应收金额', type: 'derived', widget: { display: 'receivableAmount' } },
            ],
        },
    ],
    rules: [
        { id: 'rule-sale-items-required', when: 'itemCount === 0', effect: 'error', target: 'items', message: '请至少添加一个商品' },
    ],
    plugins: ['unitChain', 'scan'],
    themeTokenSet: 'zx-business',
}
