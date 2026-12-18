/**
 * ZXForm Core 引擎单测（无头层）
 */
import { describe, it, expect } from 'vitest'
import {
    ZxFormError,
    FormModel,
    FormRegistry,
    FormStateMachine,
    createPluginRegistry,
    describePluginSlots,
    templateHash,
    stableStringify,
    ZXFORM_FIXTURE_DEFINITION,
    ZXFORM_FIXTURE_UNITS,
    ZXFORM_FIXTURE_UNITS_ALT,
    createFixtureModel,
    createFixtureRecordValues,
} from '../src/zxform/core/index'
import { buildFormView } from '../src/zxform/renderer/view'
import type { FormDefinition, FormSnapshot } from '../src/zxform/core/index'

function expectZxError(fn: () => unknown, code: string): void {
    try {
        fn()
    } catch (error) {
        expect(error).toBeInstanceOf(ZxFormError)
        expect((error as ZxFormError).code).toBe(code)
        return
    }
    throw new Error(`预期抛出 ZxFormError(${code})，但未抛出`)
}

describe('ZXForm 模板注册表：版本精确命中与失败关闭', () => {
    it('注册后可按指定版本精确解析，未指定时取最新版本', () => {
        const registry = new FormRegistry()
        registry.register(ZXFORM_FIXTURE_DEFINITION)
        const resolved = registry.resolve('zxform.engine.fixture', 2)
        expect(resolved.formKey).toBe('zxform.engine.fixture')
        expect(resolved.version).toBe(2)
        expect(registry.resolve('zxform.engine.fixture').version).toBe(2)
        expect(registry.listVersions('zxform.engine.fixture')).toEqual([2])
    })

    it('未知模板版本必须失败关闭（不回退最新版）', () => {
        const registry = new FormRegistry()
        registry.register(ZXFORM_FIXTURE_DEFINITION)
        expectZxError(() => registry.resolve('zxform.engine.fixture', 1), 'UNKNOWN_TEMPLATE_VERSION')
        expectZxError(() => registry.resolve('zxform.missing', 1), 'UNKNOWN_TEMPLATE')
    })

    it('多个版本并存时精确版本优先，缺省取最大版本', () => {
        const registry = new FormRegistry()
        const v2 = { ...ZXFORM_FIXTURE_DEFINITION, version: 2 }
        const v3: FormDefinition = { ...ZXFORM_FIXTURE_DEFINITION, version: 3, title: 'v3' }
        registry.register(v2)
        registry.register(v3)
        expect(registry.resolve('zxform.engine.fixture', 2).version).toBe(2)
        expect(registry.resolve('zxform.engine.fixture').version).toBe(3)
        expect(registry.listVersions('zxform.engine.fixture')).toEqual([2, 3])
    })

    it('相同内容重复注册幂等；相同 formKey+version 不同内容 → TEMPLATE_CONFLICT', () => {
        const registry = new FormRegistry()
        const hash1 = registry.register(ZXFORM_FIXTURE_DEFINITION)
        const hash2 = registry.register(JSON.parse(JSON.stringify(ZXFORM_FIXTURE_DEFINITION)))
        expect(hash1).toBe(hash2)
        expect(hash1).toBe(templateHash(ZXFORM_FIXTURE_DEFINITION))
        const changed: FormDefinition = { ...ZXFORM_FIXTURE_DEFINITION, title: '被篡改' }
        expectZxError(() => registry.register(changed), 'TEMPLATE_CONFLICT')
    })

    it('非法模板（版本非正整数/重复字段 key）→ INVALID_TEMPLATE', () => {
        const registry = new FormRegistry()
        expectZxError(() => registry.register({ ...ZXFORM_FIXTURE_DEFINITION, version: 0 }), 'INVALID_TEMPLATE')
        const dup: FormDefinition = {
            ...ZXFORM_FIXTURE_DEFINITION,
            sections: [
                {
                    key: 'a',
                    fields: [
                        { key: 'x', label: 'x', type: 'text' },
                        { key: 'x', label: 'x2', type: 'text' },
                    ],
                },
            ],
        }
        expectZxError(() => registry.register(dup), 'INVALID_TEMPLATE')
    })

    it('模板哈希对键顺序稳定、对内容变化敏感', () => {
        const a = templateHash({ ...ZXFORM_FIXTURE_DEFINITION, title: 't' })
        const b = templateHash(JSON.parse(JSON.stringify({ ...ZXFORM_FIXTURE_DEFINITION, title: 't' })))
        const c = templateHash({ ...ZXFORM_FIXTURE_DEFINITION, title: 'u' })
        expect(a).toBe(b)
        expect(a).not.toBe(c)
        expect(stableStringify({ b: 1, a: 2 })).toBe(stableStringify({ a: 2, b: 1 }))
    })

    it('租户覆盖层只影响该租户，不修改基础模板', () => {
        const registry = new FormRegistry()
        registry.register(ZXFORM_FIXTURE_DEFINITION)
        const override: FormDefinition = {
            ...ZXFORM_FIXTURE_DEFINITION,
            title: '租户 A 覆盖',
            sections: ZXFORM_FIXTURE_DEFINITION.sections.map((section) => ({
                ...section,
                fields: section.fields.map((field) =>
                    field.key === 'name' ? { ...field, label: '租户A名称' } : field,
                ),
            })),
            rules: [...ZXFORM_FIXTURE_DEFINITION.rules, { id: 'tenant-a-extra', when: 'price > 500', effect: 'error', target: 'price', message: '租户A复核' }],
        }
        registry.registerTenantOverride('tenant-a', override)
        const baseResolved = registry.resolve('zxform.engine.fixture', 2)
        const tenantResolved = registry.resolve('zxform.engine.fixture', 2, 'tenant-a')
        expect(baseResolved.title).toBe(ZXFORM_FIXTURE_DEFINITION.title)
        expect(baseResolved.sections[0].fields[0].label).toBe('名称')
        expect(tenantResolved.title).toBe('租户 A 覆盖')
        expect(tenantResolved.sections[0].fields[0].label).toBe('租户A名称')
        expect(tenantResolved.rules.some((rule) => rule.id === 'tenant-a-extra')).toBe(true)
    })
})

describe('FormModel：默认值、脏状态、规则叠加与校验', () => {
    it('夹具记录默认值正确；修改后置脏，markClean 后干净', () => {
        const model = createFixtureModel()
        expect(model.formKey).toBe('zxform.engine.fixture')
        expect(model.templateVersion).toBe(2)
        expect(model.getValue('kind')).toBe('normal')
        expect(model.getValue('enabled')).toBe(true)
        expect(model.getValue('name')).toBe('夹具记录')
        expect(model.isDirty()).toBe(false)
        model.setValue('name', '改名')
        expect(model.getValue('name')).toBe('改名')
        expect(model.isDirty()).toBe(true)
        expect(model.isTouched('name')).toBe(true)
        expect(model.state).toBe('editing')
        model.markClean()
        expect(model.isDirty()).toBe(false)
    })

    it('模板版本不兼容的记录必须失败关闭', () => {
        expectZxError(
            () =>
                new FormModel({
                    definition: ZXFORM_FIXTURE_DEFINITION,
                    tenantId: 't1',
                    templateVersion: 1,
                    values: { name: '名字' },
                }),
            'UNKNOWN_TEMPLATE_VERSION',
        )
    })

    it('联动规则：visible/required/disabled/error 按字段值叠加', () => {
        const model = createFixtureModel({ kind: 'normal', remark: '', price: 10 })
        expect(model.isVisible('remark')).toBe(true)
        expect(model.isRequired('remark')).toBe(false)
        expect(model.isDisabled('price')).toBe(false)

        model.setValue('kind', 'special')
        expect(model.isRequired('remark')).toBe(true)
        expect(model.isDisabled('price')).toBe(true)

        model.setValue('enabled', false)
        expect(model.isVisible('remark')).toBe(false)
        expect(model.visibleSections().find((s) => s.key === 'base')?.fields.some((f) => f.key === 'remark')).toBe(false)

        model.setValue('enabled', true)
        model.setValue('price', 1500)
        const state = model.getRuleState()
        expect(state.errors.price).toBe('价格超过 1000 需复核')
    })

    it('校验：普通合法记录 → ready；必填缺失 → failed 并返回错误', () => {
        const okModel = createFixtureModel()
        const ok = okModel.validate()
        expect(ok.valid).toBe(true)
        expect(okModel.state).toBe('ready')

        const badModel = createFixtureModel({ name: 'x' })
        const bad = badModel.validate()
        expect(bad.valid).toBe(false)
        expect(bad.errors.name).toContain('名称至少 2 个字符')
        expect(badModel.state).toBe('failed')

        const special = createFixtureModel({ kind: 'special', remark: '' })
        const specialResult = special.validate()
        expect(specialResult.valid).toBe(false)
        expect(specialResult.errors.remark).toEqual(expect.arrayContaining(['特例必须填写备注']))
    })

    it('不可见字段不参与必填校验；规则 error 并入校验结果', () => {
        const hidden = createFixtureModel({ kind: 'special', remark: '', enabled: false })
        expect(hidden.isVisible('remark')).toBe(false)
        const hiddenResult = hidden.validate()
        expect(hiddenResult.errors.remark).toBeUndefined()
        expect(hiddenResult.valid).toBe(true)

        const priceError = createFixtureModel({ price: 1500 })
        const priceResult = priceError.validate()
        expect(priceResult.valid).toBe(false)
        expect(priceResult.errors.price).toContain('价格超过 1000 需复核')
    })

    it('金额下限校验（min）与数字校验', () => {
        const model = createFixtureModel({ price: -1 })
        const result = model.validate()
        expect(result.errors.price).toContain('价格不能为负')
    })
})

describe('状态机：合法迁移与非法迁移失败关闭', () => {
    it('draft → editing → ready → submitting → synced → editing 全链路', () => {
        const model = createFixtureModel()
        expect(model.state).toBe('draft')
        model.setValue('remark', '编辑')
        expect(model.state).toBe('editing')
        expect(model.validate().valid).toBe(true)
        expect(model.state).toBe('ready')
        model.markSubmitting()
        expect(model.state).toBe('submitting')
        model.markSynced({ serverNo: 'SN-0001', serverId: 'srv-1' })
        expect(model.state).toBe('synced')
        const record = model.toRecord()
        expect(record.status).toBe('synced')
        expect(record.serverNo).toBe('SN-0001')
        expect(record.serverId).toBe('srv-1')
        model.setValue('remark', '同步后再编辑')
        expect(model.state).toBe('editing')
    })

    it('非法迁移必须抛 INVALID_STATE_TRANSITION', () => {
        const machine = new FormStateMachine('draft')
        expectZxError(() => machine.transition('submitting'), 'INVALID_STATE_TRANSITION')
        expectZxError(() => machine.transition('synced'), 'INVALID_STATE_TRANSITION')
        expect(machine.tryTransition('submitting')).toBe(false)
        expect(machine.state).toBe('draft')
        expect(machine.tryTransition('editing')).toBe(true)
        expect(machine.getHistory()).toEqual(['draft', 'editing'])
        expect(machine.canTransition('ready')).toBe(true)
        expect(machine.canTransition('synced')).toBe(false)
    })

    it('未校验的编辑态不可直接提交；failed/conflict 可经人工回到编辑或重试', () => {
        const model = createFixtureModel()
        model.setValue('remark', '编辑中')
        expectZxError(() => model.markSubmitting(), 'INVALID_STATE_TRANSITION')
        const machine = new FormStateMachine('submitting')
        machine.transition('conflict')
        expect(machine.state).toBe('conflict')
        machine.transition('editing')
        expect(machine.state).toBe('editing')
        const failed = new FormStateMachine('submitting')
        failed.transition('failed')
        failed.transition('validating')
        failed.transition('ready')
        expect(failed.state).toBe('ready')
        expectZxError(() => new FormStateMachine('unknown' as never), 'INVALID_STATE_TRANSITION')
    })
})

describe('明细行：同 SKU 多行不合并、0 元赠送、手填价与动态单位链计算', () => {
    it('同 SKU 两行不合并，逐行按 @zhixiang/calc 计算并汇总', () => {
        const model = createFixtureModel({ items: [] })
        const row1 = model.addRow('items', { skuId: 101, inputUnit: '支', inputQty: 12, unitPrice: 2.5 })
        const row2 = model.addRow('items', { skuId: 101, inputUnit: '件', inputQty: 1, unitPrice: 48 })
        const rows = model.getRows('items')
        expect(rows).toHaveLength(2)
        expect(row1.id).not.toBe(row2.id)
        expect(rows[0].skuId).toBe(rows[1].skuId)

        const summary = model.calculate()
        expect(summary.lineCount).toBe(2)
        const [first, second] = summary.rows
        expect(first.inputFactor).toBe(1)
        expect(first.mainFactor).toBe(24)
        expect(first.baseQty).toBe(12)
        expect(first.amount).toBe(1.25)
        expect(second.baseQty).toBe(24)
        expect(second.amount).toBe(48)
        expect(summary.goodsAmount).toBe(49.25)
        expect(summary.totalQtyBase).toBe(36)
        expect(summary.giftLineCount).toBe(0)
    })

    it('手填主单位价与 0 元赠品行保留，不自动合并/覆盖', () => {
        const model = createFixtureModel({ items: [] })
        const gift = model.addRow('items', { skuId: 101, inputUnit: '支', inputQty: 6, unitPrice: 0 })
        expect(gift.unitPrice).toBe(0)
        expect(gift.isGift).toBe(true)
        const manual = model.addRow('items', { skuId: 102, inputUnit: '件', inputQty: 1, unitPrice: 3.33 })
        expect(manual.unitPrice).toBe(3.33)
        const summary = model.calculate()
        expect(summary.giftLineCount).toBe(1)
        expect(summary.rows[0].amount).toBe(0)
        expect(summary.rows[1].amount).toBe(3.33)

        const updated = model.updateRow('items', gift.id, { unitPrice: 4 })
        expect(updated?.unitPrice).toBe(4)
        expect(updated?.isGift).toBe(false)
        expect(model.calculate().rows[0].amount).toBe(1)

        expect(model.removeRow('items', manual.id)).toBe(true)
        expect(model.getRows('items')).toHaveLength(1)
        expect(model.removeRow('items', 'not-exist')).toBe(false)
    })

    it('行内动态单位链：毫升/升（用户自定义单位名，非固定枚举）', () => {
        const model = createFixtureModel({
            units: ZXFORM_FIXTURE_UNITS_ALT,
            mainUnit: '升',
            items: [{ skuId: 'sku-l', inputUnit: '毫升', inputQty: 1500, unitPrice: 100 }],
        })
        const summary = model.calculate()
        expect(summary.rows[0].mainUnit).toBe('升')
        expect(summary.rows[0].inputFactor).toBe(1)
        expect(summary.rows[0].mainFactor).toBe(1000)
        expect(summary.rows[0].baseQty).toBe(1500)
        expect(summary.rows[0].amount).toBe(150)
        expect(summary.totalQtyBase).toBe(1500)
    })

    it('任意自定义单位链（颗/盒）计算结果来自记录单位数据', () => {
        const customUnits = [
            { name: '颗', baseFactor: 1, isBase: true },
            { name: '盒', baseFactor: 10, isMain: true },
        ]
        const model = createFixtureModel({
            units: customUnits,
            mainUnit: '盒',
            items: [{ skuId: 'sku-c', inputUnit: '盒', inputQty: 2, unitPrice: 30 }],
        })
        const summary = model.calculate()
        expect(summary.rows[0].inputFactor).toBe(10)
        expect(summary.rows[0].baseQty).toBe(20)
        expect(summary.rows[0].amount).toBe(60)
        // 基准数量按主单位拆解：20 颗 = 2 盒
        expect(summary.rows[0].mainQty).toBe(2)
    })

    it('明细行计算与 @zhixiang/calc 结果对账（直接调用共享包）', async () => {
        const calc = await import('@zhixiang/calc')
        const expected = calc.calcLineFromInput({
            units: ZXFORM_FIXTURE_UNITS,
            mainUnit: '件',
            unit: '提',
            quantity: 7,
            price: 50,
        })
        const model = createFixtureModel({ items: [{ skuId: 1, inputUnit: '提', inputQty: 7, unitPrice: 50 }] })
        const line = model.calculate().rows[0]
        expect(line.baseQty).toBe(expected.baseQty)
        expect(line.mainQty).toBe(expected.mainQty)
        expect(line.amount).toBe(expected.amount)
        expect(line.inputFactor).toBe(expected.inputFactor)
        expect(line.mainFactor).toBe(expected.mainFactor)
    })

    it('updateRow 保持行 id；setRows 规范行结构但不合并同 SKU', () => {
        const model = createFixtureModel({ items: [] })
        const row = model.addRow('items', { skuId: 9, inputUnit: '支', inputQty: 3, unitPrice: 1.5 })
        const changed = model.updateRow('items', row.id, { inputQty: 9 })
        expect(changed?.id).toBe(row.id)
        expect(changed?.inputQty).toBe(9)
        expect(model.updateRow('items', 'missing', { inputQty: 1 })).toBeNull()
        model.setRows('items', [
            { id: 'a', skuId: 9, inputUnit: '支', inputQty: 1, unitPrice: 0, units: ZXFORM_FIXTURE_UNITS, mainUnit: '件' } as never,
            { id: 'b', skuId: 9, inputUnit: '支', inputQty: 2, unitPrice: 2, units: ZXFORM_FIXTURE_UNITS, mainUnit: '件' } as never,
        ])
        expect(model.getRows('items')).toHaveLength(2)
        expect(model.getRows('items').map((r) => r.id)).toEqual(['a', 'b'])
    })
})

describe('一份模板 + N 条数据：记录隔离与快照往返', () => {
    it('同一模板定义承载多条记录，互不干扰，模板对象不被复制/改写', () => {
        const registry = new FormRegistry()
        registry.register(ZXFORM_FIXTURE_DEFINITION)
        const definition = registry.resolve('zxform.engine.fixture', 2)
        const allValues = createFixtureRecordValues(50)
        const models = allValues.map(
            (values, index) =>
                new FormModel({ definition, tenantId: 'tenant-1', localId: `rec-${index + 1}`, templateVersion: 2, values }),
        )
        expect(models).toHaveLength(50)
        expect(models[0].definition).toBe(definition)
        expect(models[49].definition).toBe(definition)
        models[0].setValue('name', '仅改第一条')
        expect(models[1].getValue('name')).toBe('夹具记录-2')
        expect(definition.title).toBe('ZXForm 引擎夹具')
        expect(definition.sections[0].fields[0].label).toBe('名称')
        // 模板只定义一次：字段结构仍为一份
        expect(new Set(models.map((model) => model.definition)).size).toBe(1)
    })

    it('快照往返保留值/状态/错误，且恢复后 isDirty=false', () => {
        const model = createFixtureModel({ name: 'A', items: [] })
        model.addRow('items', { skuId: 8, inputUnit: '提', inputQty: 1, unitPrice: 12 })
        model.setValue('kind', 'special')
        model.validate()
        const snapshot: FormSnapshot = model.toSnapshot()
        expect(snapshot.formKey).toBe('zxform.engine.fixture')
        expect(snapshot.templateVersion).toBe(2)
        expect(snapshot.state).toBe('failed')
        const restored = FormModel.fromSnapshot(ZXFORM_FIXTURE_DEFINITION, snapshot)
        expect(restored.localId).toBe(model.localId)
        expect(restored.getValue('name')).toBe('A')
        expect(restored.getRows('items')).toHaveLength(1)
        expect(restored.getRows('items')[0].unitPrice).toBe(12)
        expect(restored.state).toBe('failed')
        expect(restored.isDirty()).toBe(false)
        expect(JSON.parse(JSON.stringify(snapshot))).toEqual(snapshot)
    })

    it('FormModel.fromRecord 只接受匹配模板版本', () => {
        const model = createFixtureModel()
        const record = model.toRecord()
        const restored = FormModel.fromRecord(ZXFORM_FIXTURE_DEFINITION, record)
        expect(restored.templateVersion).toBe(2)
        expect(restored.getValue('name')).toBe('夹具记录')
        expectZxError(
            () => FormModel.fromRecord(ZXFORM_FIXTURE_DEFINITION, { ...record, templateVersion: 1 }),
            'UNKNOWN_TEMPLATE_VERSION',
        )
    })

    it('夹具可生成 N 条不同记录（10000 条）且只有一份模板定义', () => {
        const rows = createFixtureRecordValues(10000)
        expect(rows).toHaveLength(10000)
        expect(rows[0].units).not.toBe(rows[1].units)
        expect(ZXFORM_FIXTURE_DEFINITION.sections.length).toBe(3)
    })
})

describe('插件槽协议与视图构建', () => {
    it('插件注册、按槽位筛选与运行；重复 id 冲突', () => {
        const plugins = createPluginRegistry()
        plugins.register({
            id: 'scan-fixture',
            slots: ['scan'],
            run: (ctx) => `${ctx.formKey}:${ctx.slot}`,
        })
        expect(plugins.has('scan-fixture')).toBe(true)
        expect(plugins.forSlot('print')).toHaveLength(0)
        expect(plugins.forSlot('scan')).toHaveLength(1)
        expect(plugins.run('scan', { formKey: 'f' })).toEqual(['f:scan'])
        expectZxError(
            () => plugins.register({ id: 'scan-fixture', slots: ['scan'] }),
            'TEMPLATE_CONFLICT',
        )
        expect(describePluginSlots().map((item) => item.slot)).toEqual(
            expect.arrayContaining(['scan', 'print', 'confirm', 'unitChain', 'lineItems']),
        )
    })

    it('buildFormView 输出可见字段/规则状态/汇总，不复制模板', () => {
        const model = createFixtureModel({ kind: 'special', items: [{ skuId: 1, inputUnit: '支', inputQty: 24, unitPrice: 2 }] })
        const view = buildFormView(model)
        const base = view.sections.find((section) => section.key === 'base')
        const remark = base?.fields.find((field) => field.key === 'remark')
        const price = base?.fields.find((field) => field.key === 'price')
        const name = base?.fields.find((field) => field.key === 'name')
        expect(remark?.required).toBe(true)
        expect(price?.disabled).toBe(true)
        expect(name?.required).toBe(true)
        expect(view.summary.goodsAmount).toBe(2)
        expect(view.summary.lineCount).toBe(1)
        expect(Object.keys(view.rowsByField)).toEqual(['items'])
        expect(view.rowsByField.items[0].inputUnit).toBe('支')
    })
})
