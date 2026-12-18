/**
 * ZXForm 引擎测试夹具：与业务解耦的测试模板/数据，用于证明“一份模板 + N 条数据”。
 * 不是任何业务页面模板；正式业务模板在后续卡片中新增。
 */
import type { FormDefinition, FormLineItem, FormUnitInput } from './types'
import { FormModel } from './model'

/** 夹具模板：formKey/version 固定；所有字段均为引擎能力演示 */
export const ZXFORM_FIXTURE_DEFINITION: FormDefinition = {
    formKey: 'zxform.engine.fixture',
    version: 2,
    title: 'ZXForm 引擎夹具',
    sections: [
        {
            key: 'base',
            title: '基础字段',
            fields: [
                { key: 'name', label: '名称', type: 'text', required: true, validations: [{ rule: 'minLength', value: 2, message: '名称至少 2 个字符' }] },
                {
                    key: 'kind',
                    label: '类型',
                    type: 'select',
                    defaultValue: 'normal',
                    options: [
                        { label: '普通', value: 'normal' },
                        { label: '特例', value: 'special' },
                    ],
                },
                { key: 'price', label: '价格', type: 'amount', defaultValue: 0, validations: [{ rule: 'min', value: 0, message: '价格不能为负' }] },
                { key: 'remark', label: '备注', type: 'textarea', placeholder: '备注' },
                { key: 'enabled', label: '启用', type: 'switch', defaultValue: true },
                { key: 'createdDate', label: '日期', type: 'date' },
                { key: 'readonlyHint', label: '只读提示', type: 'readonly' },
            ],
        },
        {
            key: 'units',
            title: '动态单位链',
            fields: [
                { key: 'units', label: '单位链', type: 'unitChain' },
                { key: 'mainUnit', label: '主单位', type: 'text' },
            ],
        },
        {
            key: 'lines',
            title: '明细行',
            fields: [{ key: 'items', label: '明细', type: 'lineItems' }],
        },
    ],
    rules: [
        { id: 'rule-remark-required', when: "kind === 'special'", effect: 'required', target: 'remark', message: '特例必须填写备注' },
        { id: 'rule-price-disabled', when: "kind === 'special'", effect: 'disabled', target: 'price' },
        { id: 'rule-remark-visible', when: 'enabled === true', effect: 'visible', target: 'remark' },
        { id: 'rule-price-review', when: 'price > 1000', effect: 'error', target: 'price', message: '价格超过 1000 需复核' },
    ],
    plugins: ['unitChain', 'lineItems', 'scan'],
    themeTokenSet: 'zx-business',
}

/** 夹具动态单位链示例：自定义单位名由记录数据提供，不写死瓶/箱/件 */
export const ZXFORM_FIXTURE_UNITS: FormUnitInput[] = [
    { name: '支', baseFactor: 1, isBase: true },
    { name: '提', baseFactor: 6 },
    { name: '件', baseFactor: 24, isMain: true },
]

/** 另一组单位链（用于证明 模板与单位枚举解耦） */
export const ZXFORM_FIXTURE_UNITS_ALT: FormUnitInput[] = [
    { name: '毫升', baseFactor: 1, isBase: true },
    { name: '升', baseFactor: 1000, isMain: true },
]

export interface FixtureValuesOptions {
    name?: string
    kind?: string
    price?: number
    units?: FormUnitInput[]
    mainUnit?: string
    items?: Array<Partial<FormLineItem>>
    remark?: string
    enabled?: boolean
}

export function createFixtureValues(options: FixtureValuesOptions = {}): Record<string, unknown> {
    const units = options.units || ZXFORM_FIXTURE_UNITS
    const mainUnit = options.mainUnit || units.find((unit) => unit.isMain)?.name || units[0]?.name || ''
    const items = (options.items || []).map((item, index) => ({
        id: item.id || `fix-row-${index + 1}`,
        skuId: item.skuId ?? 'sku-fixture',
        inputUnit: item.inputUnit ?? units[0]?.name ?? '',
        inputQty: item.inputQty ?? 1,
        unitPrice: item.unitPrice ?? 0,
        mainUnit: item.mainUnit ?? mainUnit,
        units: item.units || units,
        isGift: item.isGift ?? (item.unitPrice ?? 0) === 0,
        remark: item.remark,
        skuName: item.skuName,
    }))
    return {
        name: options.name ?? '夹具记录',
        kind: options.kind ?? 'normal',
        price: options.price ?? 10,
        remark: options.remark ?? '',
        enabled: options.enabled ?? true,
        createdDate: '2026-12-19',
        readonlyHint: '只读字段',
        units,
        mainUnit,
        items,
    }
}

/** 创建夹具表单模型 */
export function createFixtureModel(options: FixtureValuesOptions & { tenantId?: string; localId?: string } = {}): FormModel {
    return new FormModel({
        definition: ZXFORM_FIXTURE_DEFINITION,
        tenantId: options.tenantId || 'tenant-fixture',
        localId: options.localId,
        values: createFixtureValues(options),
    })
}

/** 生成 N 条夹具记录值（用于“一份模板承载 N 条数据”与虚拟列表测试；不生成 N 份模板） */
export function createFixtureRecordValues(count: number): Array<Record<string, unknown>> {
    const total = Math.max(0, Math.floor(Number(count) || 0))
    const rows: Array<Record<string, unknown>> = []
    for (let i = 0; i < total; i += 1) {
        const units = i % 2 === 0 ? ZXFORM_FIXTURE_UNITS : ZXFORM_FIXTURE_UNITS_ALT
        const mainUnit = units.find((unit) => unit.isMain)?.name || units[0]?.name || ''
        rows.push({
            name: `夹具记录-${i + 1}`,
            kind: i % 3 === 0 ? 'special' : 'normal',
            price: (i % 97) + 1,
            remark: i % 3 === 0 ? `特例备注 ${i + 1}` : '',
            enabled: true,
            createdDate: '2026-12-19',
            readonlyHint: '只读字段',
            units,
            mainUnit,
            items: [
                {
                    id: `row-${i + 1}-a`,
                    skuId: `sku-${i + 1}`,
                    inputUnit: units[0]?.name || '',
                    inputQty: (i % 5) + 1,
                    unitPrice: i % 4 === 0 ? 0 : 12.5,
                    mainUnit,
                    units,
                    isGift: i % 4 === 0,
                },
            ],
        })
    }
    return rows
}
