/**
 * ZXForm Standard Schema v1 适配层 + 内置字段校验
 *
 * 参考 Standard Schema v1 形状：`~standard.validate(value)` 返回
 * `{ value }` 或 `{ issues: [{ message, path }] }`（同步或 Promise）。
 * 前后端可复用同一 `StandardSchemaV1`；服务端为最终权威。
 */
import type { FormDefinition, FormField, FormSnapshot } from './types'
import { collectFields, evaluateRules } from './dependency'

/** Standard Schema issue（Path 支持标准属性键与带 key 的对象） */
export interface StandardSchemaIssue {
    message: string
    path?: ReadonlyArray<PropertyKey | { key: PropertyKey }>
}

export interface StandardSchemaResult<Output = unknown> {
    value?: Output
    issues?: ReadonlyArray<StandardSchemaIssue>
}

export interface StandardSchemaV1Props<Input = unknown, Output = Input> {
    readonly version: 1
    readonly vendor: string
    readonly validate: (value: unknown) => StandardSchemaResult<Output> | Promise<StandardSchemaResult<Output>>
    readonly types?: { readonly input: Input; readonly output: Output }
}

export interface StandardSchemaV1<Input = unknown, Output = Input> {
    readonly '~standard': StandardSchemaV1Props<Input, Output>
}

/** 校验结果（FormModel / 渲染层使用） */
export interface FormValidationResult {
    valid: boolean
    errors: Record<string, string[]>
}

function issue(message: string, path?: ReadonlyArray<PropertyKey | { key: PropertyKey }>): StandardSchemaIssue {
    return path ? { message, path } : { message }
}

/** 把任意带 ~standard 的 schema 适配为统一校验函数 */
export function validateStandardSchema(schema: StandardSchemaV1, value: unknown): Promise<StandardSchemaResult> {
    return Promise.resolve(schema['~standard'].validate(value))
}

/** 同步版本（FormModel 内置 schema 保证同步；遇到异步 schema 结果时 fail-closed） */
export function validateStandardSchemaSync(schema: StandardSchemaV1, value: unknown): StandardSchemaResult {
    const result = schema['~standard'].validate(value)
    if (typeof (result as Promise<unknown>)?.then === 'function') {
        throw new Error('Standard Schema validate 返回了 Promise，请改用 validateStandardSchema')
    }
    return result as StandardSchemaResult
}

/** 由校验函数创建 Standard Schema v1（同步或异步均可） */
export function createStandardSchema<Input = unknown, Output = Input>(
    validate: (value: unknown) => StandardSchemaResult<Output> | Promise<StandardSchemaResult<Output>>,
    vendor = 'zxform',
): StandardSchemaV1<Input, Output> {
    return {
        '~standard': {
            version: 1,
            vendor,
            validate,
        },
    }
}

function isEmptyValue(value: unknown): boolean {
    if (value === undefined || value === null) return true
    if (typeof value === 'string') return value.trim() === ''
    if (Array.isArray(value)) return value.length === 0
    return false
}

/** 内置字段级校验；返回错误消息数组（requiredMessage 为规则层必填文案，优先于默认文案） */
export function validateFieldValue(field: FormField, value: unknown, requiredMessage?: string): string[] {
    const errors: string[] = []
    const rules = field.validations || []
    const required = Boolean(field.required) || rules.some((r) => r.rule === 'required')
    if (required && isEmptyValue(value)) {
        const rule = rules.find((r) => r.rule === 'required')
        errors.push(requiredMessage || rule?.message || `${field.label}不能为空`)
    }
    if (isEmptyValue(value)) return errors
    for (const rule of rules) {
        switch (rule.rule) {
            case 'required':
                break
            case 'min': {
                const min = Number(rule.value)
                if (Number.isFinite(min) && !(Number(value) >= min)) errors.push(rule.message)
                break
            }
            case 'max': {
                const max = Number(rule.value)
                if (Number.isFinite(max) && !(Number(value) <= max)) errors.push(rule.message)
                break
            }
            case 'minLength': {
                const min = Number(rule.value)
                if (Number.isFinite(min) && String(value).length < min) errors.push(rule.message)
                break
            }
            case 'maxLength': {
                const max = Number(rule.value)
                if (Number.isFinite(max) && String(value).length > max) errors.push(rule.message)
                break
            }
            case 'integer': {
                const n = Number(value)
                if (!Number.isFinite(n) || !Number.isInteger(n)) errors.push(rule.message)
                break
            }
            case 'positive': {
                const n = Number(value)
                if (!Number.isFinite(n) || !(n > 0)) errors.push(rule.message)
                break
            }
            case 'pattern': {
                try {
                    const re = new RegExp(String(rule.value ?? ''))
                    if (!re.test(String(value))) errors.push(rule.message)
                } catch {
                    errors.push(rule.message)
                }
                break
            }
        }
    }
    return errors
}

/**
 * 校验一条记录的值（模板字段 + 规则状态 + 内置校验）。
 * 只校验可见字段；规则 error 也并入结果。
 */
export function validateFormValues(definition: FormDefinition, values: Record<string, unknown>): FormValidationResult {
    const errors: Record<string, string[]> = {}
    const scope = values && typeof values === 'object' ? values : {}
    const state = evaluateRules(definition, scope)
    for (const field of collectFields(definition)) {
        if (state.visible[field.key] === false) continue
        const effective: FormField = {
            ...field,
            required: Boolean(field.required) || Boolean(state.required[field.key]),
        }
        const fieldErrors = validateFieldValue(effective, scope[field.key], state.requiredMessages[field.key])
        if (state.errors[field.key]) fieldErrors.push(state.errors[field.key])
        if (fieldErrors.length > 0) errors[field.key] = fieldErrors
    }
    for (const [key, message] of Object.entries(state.errors)) {
        if (!errors[key]) errors[key] = []
        if (!errors[key].includes(message)) errors[key].push(message)
    }
    return { valid: Object.keys(errors).length === 0, errors }
}

/**
 * 把 FormDefinition 适配为标准 Standard Schema v1：
 * 值域为记录 values（未知字段保留），校验规则来自模板字段与联动规则。
 */
export function toStandardSchema(definition: FormDefinition): StandardSchemaV1<Record<string, unknown>, Record<string, unknown>> {
    return createStandardSchema<Record<string, unknown>, Record<string, unknown>>((value) => {
        if (!value || typeof value !== 'object' || Array.isArray(value)) {
            return { issues: [issue('表单值必须为对象')] }
        }
        const values = value as Record<string, unknown>
        const result = validateFormValues(definition, values)
        if (result.valid) return { value: values }
        const issues: StandardSchemaIssue[] = []
        for (const [key, messages] of Object.entries(result.errors)) {
            for (const message of messages) issues.push(issue(message, [key]))
        }
        return { issues }
    }, 'zxform')
}

/**
 * 记录快照级 Standard Schema：校验快照携带的 formKey/templateVersion 与模板匹配，
 * 并把 values 交给模板 schema 校验（便于服务端/跨端复核）。
 */
export function toRecordSchema(definition: FormDefinition): StandardSchemaV1<FormSnapshot, FormSnapshot> {
    return createStandardSchema<FormSnapshot, FormSnapshot>((value) => {
        if (!value || typeof value !== 'object' || Array.isArray(value)) {
            return { issues: [issue('记录快照必须为对象')] }
        }
        const snapshot = value as FormSnapshot
        if (snapshot.formKey !== definition.formKey) {
            return { issues: [issue('记录 formKey 与模板不匹配', ['formKey'])] }
        }
        if (Number(snapshot.templateVersion) !== Number(definition.version)) {
            return { issues: [issue('记录模板版本与当前模板不兼容', ['templateVersion'])] }
        }
        const inner = toStandardSchema(definition)['~standard'].validate(snapshot.values)
        if ('issues' in inner && inner.issues && inner.issues.length > 0) return { issues: inner.issues }
        return { value: snapshot }
    }, 'zxform')
}
