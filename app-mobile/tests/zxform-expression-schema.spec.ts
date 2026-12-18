/**
 * ZXForm AST 白名单表达式 / 依赖图 / Standard Schema v1 适配层单测
 */
import { describe, it, expect } from 'vitest'
import {
    BANNED_IDENTIFIERS,
    ZxFormError,
    buildDependencyGraph,
    collectIdentifiers,
    createFixtureModel,
    createStandardSchema,
    evaluateExpression,
    evaluateRules,
    parseExpression,
    parseRuleExpression,
    toRecordSchema,
    toStandardSchema,
    validateFieldValue,
    validateFormValues,
    validateStandardSchema,
    validateStandardSchemaSync,
    ZXFORM_FIXTURE_DEFINITION,
} from '../src/zxform/core/index'
import type { FormDefinition, FormField } from '../src/zxform/core/index'

function expectExprError(source: string): string {
    try {
        parseExpression(source)
    } catch (error) {
        expect(error).toBeInstanceOf(ZxFormError)
        const code = (error as ZxFormError).code
        expect(code).toBe('INVALID_EXPRESSION')
        return (error as ZxFormError).message
    }
    throw new Error(`预期表达式被拒绝: ${source}`)
}

describe('AST 白名单表达式：基础求值', () => {
    it('算术/括号/取模/一元运算', () => {
        expect(evaluateExpression('1 + 2 * 3', {})).toBe(7)
        expect(evaluateExpression('(1 + 2) * 3', {})).toBe(9)
        expect(evaluateExpression('10 % 4', {})).toBe(2)
        expect(evaluateExpression('-2 + 5', {})).toBe(3)
        expect(evaluateExpression('+3', {})).toBe(3)
        expect(evaluateExpression('!false', {})).toBe(true)
    })

    it('比较/逻辑/空值合并/三元', () => {
        expect(evaluateExpression('2 >= 2 && 3 < 4', {})).toBe(true)
        expect(evaluateExpression("kind === 'special' || enabled", { kind: 'normal', enabled: true })).toBe(true)
        expect(evaluateExpression('price > 100 ? "high" : "low"', { price: 150 })).toBe('high')
        expect(evaluateExpression('missing ?? 5', {})).toBe(5)
        expect(evaluateExpression('present ?? 5', { present: 0 })).toBe(0)
        expect(evaluateExpression('a == "1"', { a: 1 })).toBe(true)
        expect(evaluateExpression('a !== 1', { a: 2 })).toBe(true)
    })

    it('只读取 scope 自有属性，不泄漏原型链成员', () => {
        expect(evaluateExpression('toString', {})).toBeUndefined()
        expect(evaluateExpression('hasOwnProperty', {})).toBeUndefined()
        expect(evaluateExpression('unknownField', { a: 1 })).toBeUndefined()
        expect(evaluateExpression('name', { name: 'A' })).toBe('A')
    })

    it('collectIdentifiers 收集字段依赖', () => {
        const ast = parseExpression("kind === 'special' && price > 10 ? a : b")
        expect([...collectIdentifiers(ast)].sort()).toEqual(['a', 'b', 'kind', 'price'])
        expect(parseRuleExpression('price > 10')).toEqual(parseRuleExpression('price > 10'))
    })
})

describe('AST 白名单：禁止语法全部失败关闭', () => {
    it('禁止函数调用', () => {
        expect(expectExprError('foo(1)')).toContain('函数调用')
        expect(expectExprError('eval("1")')).toContain('禁止')
        expect(expectExprError('String(1)')).toContain('函数调用')
    })

    it('禁止成员访问与数组/参数语法', () => {
        expect(expectExprError('a.b')).toBeTruthy()
        expect(expectExprError('a["b"]')).toBeTruthy()
        expect(expectExprError('a[0]')).toBeTruthy()
        expect(expectExprError('foo, bar')).toBeTruthy()
    })

    it('禁止赋值与箭头/花括号等任意脚本', () => {
        expect(expectExprError('a = 1')).toContain('赋值')
        expect(expectExprError('() => 1')).toBeTruthy()
        expect(expectExprError('{ a: 1 }')).toBeTruthy()
        expect(expectExprError('a; b')).toBeTruthy()
        expect(expectExprError('')).toContain('不能为空')
        expect(expectExprError('   ')).toContain('不能为空')
    })

    it('禁止原型/全局对象/脚本执行标识符', () => {
        const banned = [
            '__proto__',
            'constructor',
            'prototype',
            'eval',
            'globalThis',
            'window',
            'document',
            'process',
            'require',
            'Function',
            'import',
            'new',
            'this',
        ]
        for (const name of banned) {
            expect(BANNED_IDENTIFIERS.has(name)).toBe(true)
            expect(expectExprError(name)).toContain('禁止')
        }
        expect(BANNED_IDENTIFIERS.has('price')).toBe(false)
        expect(BANNED_IDENTIFIERS.has('name')).toBe(false)
    })

    it('非法数字/未闭合字符串/未闭合括号被拒绝', () => {
        expect(expectExprError('1.2.3')).toBeTruthy()
        expect(expectExprError('"abc')).toContain('未闭合')
        expect(expectExprError('(1 + 2')).toContain('括号')
        expect(expectExprError('1 +')).toBeTruthy()
    })
})

describe('依赖图与规则求值', () => {
    it('夹具模板依赖图可构建，且规则依赖字段被收集', () => {
        const graph = buildDependencyGraph(ZXFORM_FIXTURE_DEFINITION)
        expect(graph.order).toEqual(expect.arrayContaining(['remark', 'price']))
        expect(graph.deps.price).toContain('kind')
        expect(graph.rulesByTarget.price.map((rule) => rule.id)).toEqual(
            expect.arrayContaining(['rule-price-disabled', 'rule-price-review']),
        )
    })

    it('循环依赖必须失败关闭（DEPENDENCY_CYCLE）', () => {
        const cyclic: FormDefinition = {
            ...ZXFORM_FIXTURE_DEFINITION,
            rules: [
                { id: 'r1', when: 'b > 0', effect: 'visible', target: 'a' },
                { id: 'r2', when: 'a > 0', effect: 'visible', target: 'b' },
            ],
        }
        try {
            buildDependencyGraph(cyclic)
            throw new Error('预期依赖环节点抛错')
        } catch (error) {
            expect(error).toBeInstanceOf(ZxFormError)
            expect((error as ZxFormError).code).toBe('DEPENDENCY_CYCLE')
        }
    })

    it('evaluateRules 叠加 visible/required/disabled/error', () => {
        const normal = evaluateRules(ZXFORM_FIXTURE_DEFINITION, { kind: 'normal', enabled: true, price: 10 })
        expect(normal.visible.remark).toBe(true)
        expect(normal.required.remark).toBe(false)
        expect(normal.disabled.price).toBe(false)

        const special = evaluateRules(ZXFORM_FIXTURE_DEFINITION, { kind: 'special', enabled: true, price: 1500 })
        expect(special.required.remark).toBe(true)
        expect(special.disabled.price).toBe(true)
        expect(special.errors.price).toBe('价格超过 1000 需复核')

        const hidden = evaluateRules(ZXFORM_FIXTURE_DEFINITION, { kind: 'normal', enabled: false, price: 0 })
        expect(hidden.visible.remark).toBe(false)
    })

    it('FormModel 的规则状态与 evaluateRules 一致', () => {
        const model = createFixtureModel({ kind: 'special', price: 1500 })
        const state = evaluateRules(ZXFORM_FIXTURE_DEFINITION, model.values)
        expect(model.getRuleState()).toEqual(state)
        expect(model.isRequired('remark')).toBe(state.required.remark)
        expect(model.isDisabled('price')).toBe(state.disabled.price)
    })
})

describe('内置字段校验', () => {
    const field = (validations: FormField['validations'], required = false): FormField => ({
        key: 'x',
        label: 'X',
        type: 'text',
        required,
        validations,
    })

    it('required/min/max/minLength/maxLength', () => {
        expect(validateFieldValue(field([], true), '')).toContain('X不能为空')
        expect(validateFieldValue(field([], true), 'a')).toEqual([])
        expect(validateFieldValue(field([], false), undefined)).toEqual([])
        expect(validateFieldValue(field([{ rule: 'min', value: 2, message: 'too small' }]), 1)).toContain('too small')
        expect(validateFieldValue(field([{ rule: 'max', value: 2, message: 'too big' }]), 3)).toContain('too big')
        expect(validateFieldValue(field([{ rule: 'minLength', value: 2, message: 'short' }]), 'a')).toContain('short')
        expect(validateFieldValue(field([{ rule: 'maxLength', value: 2, message: 'long' }]), 'abc')).toContain('long')
    })

    it('integer/positive/pattern', () => {
        const intField = field([{ rule: 'integer', message: '必须整数' }])
        expect(validateFieldValue(intField, '2')).toEqual([])
        expect(validateFieldValue(intField, 2.5)).toContain('必须整数')
        const posField = field([{ rule: 'positive', message: '必须正数' }])
        expect(validateFieldValue(posField, 0)).toContain('必须正数')
        expect(validateFieldValue(posField, 3)).toEqual([])
        const patternField = field([{ rule: 'pattern', value: '^A\\d+$', message: '格式不符' }])
        expect(validateFieldValue(patternField, 'A12')).toEqual([])
        expect(validateFieldValue(patternField, 'B12')).toContain('格式不符')
    })

    it('validateFormValues 只校验可见字段并合并规则错误', () => {
        const result = validateFormValues(ZXFORM_FIXTURE_DEFINITION, {
            name: '夹具记录',
            kind: 'special',
            remark: '',
            enabled: false,
            price: 2000,
        })
        expect(result.errors.remark).toBeUndefined()
        expect(result.errors.price).toContain('价格超过 1000 需复核')
        expect(result.valid).toBe(false)
    })
})

describe('Standard Schema v1 适配层', () => {
    it('toStandardSchema 暴露 ~standard.validate 并校验记录值', () => {
        const schema = toStandardSchema(ZXFORM_FIXTURE_DEFINITION)
        expect(schema['~standard'].version).toBe(1)
        expect(schema['~standard'].vendor).toBe('zxform')
        const good = createFixtureModel().values
        const okResult = validateStandardSchemaSync(schema, good)
        expect(okResult.issues).toBeUndefined()
        expect(okResult.value).toEqual(good)

        const badResult = validateStandardSchemaSync(schema, { name: 'x', kind: 'special', remark: '', price: 10, enabled: true, units: [], mainUnit: '', items: [] })
        expect(badResult.issues?.length).toBeGreaterThan(0)
        expect(badResult.issues?.some((issue) => issue.path?.includes('name'))).toBe(true)
        expect(badResult.issues?.some((issue) => issue.path?.includes('remark'))).toBe(true)
    })

    it('非对象值被拒绝，异步 schema 通过 validateStandardSchema 支持', async () => {
        const schema = toStandardSchema(ZXFORM_FIXTURE_DEFINITION)
        const rejected = validateStandardSchemaSync(schema, 'not-an-object')
        expect(rejected.issues?.[0].message).toContain('对象')

        const asyncSchema = createStandardSchema<number, number>(async (value) => {
            if (typeof value === 'number' && value > 0) return { value }
            return { issues: [{ message: '必须为正数' }] }
        })
        const asyncOk = await validateStandardSchema(asyncSchema, 3)
        expect(asyncOk.value).toBe(3)
        const asyncBad = await validateStandardSchema(asyncSchema, -1)
        expect(asyncBad.issues?.[0].message).toBe('必须为正数')
        expect(() => validateStandardSchemaSync(asyncSchema, 1)).toThrowError('Promise')
    })

    it('toRecordSchema 校验 formKey/templateVersion 与 values', () => {
        const model = createFixtureModel()
        const snapshot = model.toSnapshot()
        const recordSchema = toRecordSchema(ZXFORM_FIXTURE_DEFINITION)
        const ok = validateStandardSchemaSync(recordSchema, snapshot)
        expect(ok.issues).toBeUndefined()
        expect(ok.value?.localId).toBe(model.localId)

        const wrongVersion = validateStandardSchemaSync(recordSchema, { ...snapshot, templateVersion: 1 })
        expect(wrongVersion.issues?.[0].path).toEqual(['templateVersion'])
        const wrongKey = validateStandardSchemaSync(recordSchema, { ...snapshot, formKey: 'other' })
        expect(wrongKey.issues?.[0].path).toEqual(['formKey'])
        const wrongValues = validateStandardSchemaSync(recordSchema, {
            ...snapshot,
            values: { ...snapshot.values, name: 'x' },
        })
        expect(wrongValues.issues?.some((issue) => issue.path?.includes('name'))).toBe(true)
    })

    it('createStandardSchema 自定义校验可同步返回 issues', () => {
        const schema = createStandardSchema((value) => {
            if (value && typeof value === 'object' && !Array.isArray(value)) return { value }
            return { issues: [{ message: '须为对象' }] }
        }, 'custom-vendor')
        expect(schema['~standard'].vendor).toBe('custom-vendor')
        expect(validateStandardSchemaSync(schema, [])?.issues?.[0].message).toBe('须为对象')
    })
})
