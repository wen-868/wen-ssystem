/**
 * 商品档案模板 product.archive（唯一一份 FormDefinition，承载 N 条商品记录）
 *
 * 模板只定义字段语义/布局/规则；任一商品的数据都在 SQLite 记录里（values），
 * 不按商品数量复制模板或表单结构。字段与 GET /api/sync/products/delta（A2 契约）对齐：
 * SPU/SKU、品牌、分类、产地、规格、酒精度、主图、条码/箱条码、完整自定义单位链
 * （含单位条码/排序/状态/各价格档）、五档价格（零售/批发/成本/小程序/门店）、
 * 库存/预警、状态/开关、销售渠道、营销标签与更新时间。
 *
 * 渲染分工（首个 DOM→ZXForm 试点）：场的每个可见字段由 `type` 指定通用组件变体，
 * 由 ZxFormSection → ZxFormField / ZxFormUnitChain 统一渲染；商品专属差异只放在
 * 本模板的 widget 配置与页面提供的字段桥接器里，页面组件不含逐字段模板与表单 SCSS。
 */
import type { FormDefinition } from '../core/types'

export const PRODUCT_ARCHIVE_FORM_KEY = 'product.archive'
export const PRODUCT_ARCHIVE_FORM_VERSION = 1

export const PRODUCT_ARCHIVE_DEFINITION: FormDefinition = {
    formKey: PRODUCT_ARCHIVE_FORM_KEY,
    version: PRODUCT_ARCHIVE_FORM_VERSION,
    title: '商品档案',
    sections: [
        {
            key: 'basic',
            title: '基础信息',
            widget: { layout: 'basic', stackKeys: ['spuName', 'skuName', 'brandName', 'categoryName'] },
            fields: [
                { key: 'spuId', label: 'SPU ID', type: 'readonly', hidden: true },
                { key: 'skuId', label: 'SKU ID', type: 'readonly', hidden: true },
                { key: 'spuCode', label: 'SPU 编码', type: 'readonly', hidden: true },
                { key: 'skuCode', label: 'SKU 编码', type: 'text', hidden: true },
                { key: 'categoryId', label: '分类 ID', type: 'readonly', hidden: true },
                { key: 'skuStatus', label: 'SKU 状态值', type: 'readonly', hidden: true },
                { key: 'mainImage', label: '主图', type: 'image', widget: { initial: '商', action: 'image-action' } },
                { key: 'spuName', label: '商品名称', type: 'text', required: true },
                { key: 'skuName', label: '规格名称', type: 'text' },
                { key: 'brandName', label: '品牌', type: 'selectCustom', widget: { library: 'brands' } },
                { key: 'categoryName', label: '分类', type: 'selectCustom', widget: { library: 'categories', picker: true } },
                { key: 'specs', label: '规格', type: 'selectCustom', widget: { library: 'specs' } },
                { key: 'mainUnit', label: '主单位', type: 'selectCustom', widget: { library: 'units' } },
                { key: 'barcode', label: '商品条码', type: 'scanInput', widget: { scanType: 'base' } },
                { key: 'origin', label: '产地', type: 'selectCustom', widget: { library: 'origins' } },
                { key: 'alcoholContent', label: '酒精度', type: 'text', widget: { suffix: '%vol' } },
                { key: 'status', label: '上架状态', type: 'chips', defaultValue: 'ON_SALE', widget: {
                    options: [{ label: '上架', value: 'ON_SALE' }, { label: '下架', value: 'OFF_SALE' }],
                    labelText: '状态',
                } },
            ],
        },
        {
            key: 'codes',
            title: '条码与包装',
            widget: { grouped: true },
            fields: [
                { key: 'boxBarcode', label: '箱条码', type: 'text' },
                { key: 'boxUnit', label: '箱单位', type: 'text' },
                { key: 'boxRatio', label: '箱规', type: 'number', defaultValue: 1 },
                { key: 'baseUnit', label: '基础单位', type: 'text', hidden: true },
                { key: 'volume', label: '体积/容量', type: 'text' },
                { key: 'packaging', label: '包装', type: 'text' },
                { key: 'temperature', label: '温层', type: 'text' },
            ],
        },
        {
            key: 'units',
            title: '自定义单位链',
            widget: { grouped: true },
            fields: [
                { key: 'units', label: '单位链', type: 'unitChain', widget: { rich: true, action: 'unit' } },
            ],
        },
        {
            key: 'prices',
            title: '价格档',
            widget: { grouped: true },
            fields: [
                { key: 'retailPrice', label: '零售价', type: 'amount', hidden: true, defaultValue: 0, validations: [{ rule: 'min', value: 0, message: '零售价不能为负' }] },
                { key: 'wholesalePrice', label: '批发价', type: 'amount', hidden: true, defaultValue: 0 },
                { key: 'costPrice', label: '成本价', type: 'amount', hidden: true, defaultValue: 0 },
                { key: 'miniappPrice', label: '小程序价', type: 'amount', hidden: true, defaultValue: 0 },
                { key: 'storePrice', label: '门店价', type: 'amount', hidden: true, defaultValue: 0 },
                { key: 'priceMatrix', label: '价格档矩阵', type: 'priceMatrix', widget: { rows: 'systemPriceTypes' } },
                { key: 'margin', label: '零售毛利 / 毛利率', type: 'derived', widget: { display: 'margin' } },
            ],
        },
        {
            key: 'stock',
            title: '库存',
            widget: { grouped: true, badge: 'stockBreakdown' },
            fields: [
                { key: 'availableQty', label: '当前库存', type: 'derived', widget: { display: 'stockBreakdown', badge: true } },
                { key: 'warningThreshold', label: '预警阈值', type: 'number', defaultValue: 0 },
                { key: 'stockAmount', label: '按成本价计算的库存金额', type: 'derived', widget: { display: 'stockAmount' } },
            ],
        },
        {
            key: 'marketing',
            title: '销售与标签',
            widget: { grouped: true },
            fields: [
                { key: 'saleChannels', label: '销售渠道', type: 'chips', widget: { options: [
                    { label: '门店零售', value: 'STORE_RETAIL' },
                    { label: '门店批发', value: 'STORE_WHOLESALE' },
                    { label: '小程序零售', value: 'MINIAPP_RETAIL' },
                    { label: '小程序批发', value: 'MINIAPP_WHOLESALE' },
                    { label: '京东秒送', value: 'jd' },
                    { label: '美团', value: 'mt' },
                    { label: '饿了么', value: 'ele' },
                ] } },
            ],
        },
        {
            key: 'extended',
            title: '扩展信息',
            widget: { grouped: true },
            fields: [
                { key: 'enabled', label: '商品启用', type: 'switch', defaultValue: true, hint: '停用后开单/采购选不到该商品，历史单据不受影响' },
                { key: 'traceEnabled', label: '启用追溯码', type: 'switch', defaultValue: false, hint: '开单时需扫码录入追溯信息' },
                { key: 'shelfLifeOn', label: '保质期', type: 'switch', defaultValue: true, hint: '开单时需录入生产日期与保质期' },
                { key: 'batchOn', label: '批次', type: 'switch', defaultValue: false, hint: '开单时需选择商品批次' },
                { key: 'onSale', label: '上架销售', type: 'switch', widget: { display: 'status' }, hint: '关闭后开单时不再显示' },
                { key: 'createdAt', label: '创建时间', type: 'derived', widget: { display: 'createdAt' } },
                { key: 'updatedAt', label: '更新时间', type: 'derived', widget: { display: 'updatedAt' } },
            ],
        },
        {
            key: 'tags',
            title: '销售与标签',
            widget: { grouped: true },
            fields: [
                { key: 'marketingTags', label: '营销标签', type: 'tags' },
                { key: 'isRecommend', label: '推荐', type: 'switch', hidden: true, defaultValue: false },
                { key: 'isNew', label: '商品标记', type: 'chips', widget: {
                    marks: true,
                    options: [{ label: '新品', value: 'isNew' }, { label: '推荐', value: 'isRecommend' }],
                    labelText: '商品标记',
                } },
            ],
        },
    ],
    rules: [
        { id: 'rule-spu-name-required', when: "spuName === ''", effect: 'error', target: 'spuName', message: '商品名称不能为空' },
        { id: 'rule-retail-negative', when: 'retailPrice < 0', effect: 'error', target: 'retailPrice', message: '零售价不能为负' },
    ],
    plugins: ['unitChain', 'scan'],
    themeTokenSet: 'zx-business',
}
