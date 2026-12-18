/**
 * 商品档案模板 product.archive（唯一一份 FormDefinition，承载 N 条商品记录）
 *
 * 模板只定义字段语义/布局/规则；任一商品的数据都在 SQLite 记录里（values），
 * 不按商品数量复制模板或表单结构。字段与 GET /api/sync/products/delta（A2 契约）对齐：
 * SPU/SKU、品牌、分类、产地、规格、酒精度、主图、条码/箱条码、完整自定义单位链
 * （含单位条码/排序/状态/各价格档）、五档价格（零售/批发/成本/小程序/门店）、
 * 库存/预警、状态/开关、销售渠道、营销标签与更新时间。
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
            fields: [
                { key: 'spuId', label: 'SPU ID', type: 'readonly' },
                { key: 'skuId', label: 'SKU ID', type: 'readonly' },
                { key: 'spuCode', label: 'SPU 编码', type: 'readonly' },
                { key: 'spuName', label: '商品名称', type: 'text', required: true },
                { key: 'skuName', label: '规格名称', type: 'text' },
                { key: 'skuCode', label: 'SKU 编码', type: 'text' },
                { key: 'categoryId', label: '分类 ID', type: 'readonly' },
                { key: 'categoryName', label: '分类', type: 'text' },
                { key: 'brandName', label: '品牌', type: 'text' },
                { key: 'origin', label: '产地', type: 'text' },
                { key: 'specs', label: '规格', type: 'text' },
                { key: 'alcoholContent', label: '酒精度', type: 'text' },
                { key: 'mainImage', label: '主图', type: 'text' },
                { key: 'mainUnit', label: '主单位', type: 'text' },
                { key: 'status', label: '上架状态', type: 'text', defaultValue: 'ON_SALE' },
                { key: 'skuStatus', label: 'SKU 状态值', type: 'readonly' },
                { key: 'enabled', label: '商品启用', type: 'switch', defaultValue: true },
                { key: 'shelfLifeOn', label: '保质期', type: 'switch', defaultValue: true },
                { key: 'batchOn', label: '批次', type: 'switch', defaultValue: false },
                { key: 'traceEnabled', label: '批次追溯', type: 'switch', defaultValue: false },
                { key: 'isNew', label: '新品', type: 'switch', defaultValue: false },
                { key: 'isRecommend', label: '推荐', type: 'switch', defaultValue: false },
                { key: 'createdAt', label: '创建时间', type: 'readonly' },
                { key: 'updatedAt', label: '更新时间', type: 'readonly' },
            ],
        },
        {
            key: 'codes',
            title: '条码与包装',
            fields: [
                { key: 'barcode', label: '条码', type: 'text' },
                { key: 'boxBarcode', label: '箱条码', type: 'text' },
                { key: 'baseUnit', label: '基础单位', type: 'text' },
                { key: 'boxUnit', label: '箱单位', type: 'text' },
                { key: 'boxRatio', label: '箱规', type: 'number', defaultValue: 1 },
                { key: 'volume', label: '体积/容量', type: 'text' },
                { key: 'packaging', label: '包装', type: 'text' },
                { key: 'temperature', label: '温层', type: 'text' },
            ],
        },
        {
            key: 'prices',
            title: '价格档',
            fields: [
                { key: 'retailPrice', label: '零售价', type: 'amount', defaultValue: 0, validations: [{ rule: 'min', value: 0, message: '零售价不能为负' }] },
                { key: 'wholesalePrice', label: '批发价', type: 'amount', defaultValue: 0 },
                { key: 'costPrice', label: '成本价', type: 'amount', defaultValue: 0 },
                { key: 'miniappPrice', label: '小程序价', type: 'amount', defaultValue: 0 },
                { key: 'storePrice', label: '门店价', type: 'amount', defaultValue: 0 },
            ],
        },
        {
            key: 'stock',
            title: '库存',
            fields: [
                { key: 'availableQty', label: '可用库存', type: 'number', defaultValue: 0 },
                { key: 'warningThreshold', label: '预警阈值', type: 'number', defaultValue: 0 },
            ],
        },
        {
            key: 'units',
            title: '自定义单位链',
            fields: [
                { key: 'units', label: '单位链', type: 'unitChain' },
            ],
        },
        {
            key: 'marketing',
            title: '销售与标签',
            description: '状态与标签字段由模板字段驱动渲染，值来自当前商品记录',
            fields: [
                { key: 'saleChannels', label: '销售渠道', type: 'chips' },
                { key: 'marketingTags', label: '营销标签', type: 'chips' },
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
