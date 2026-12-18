/**
 * FormModel → 渲染视图（纯函数）：渲染层只消费这份视图，不直接改模板。
 */
import type {
    FormFieldType,
    FormLineItem,
    FormModel,
    FormSelectOption,
    FormSummary,
    FormUnitInput,
} from '../core'

export interface FormViewField {
    key: string
    label: string
    type: FormFieldType
    value: unknown
    visible: boolean
    required: boolean
    disabled: boolean
    readonly: boolean
    options: FormSelectOption[]
    placeholder: string
    errors: string[]
    suffix?: string
    span?: number
    hint?: string
    widget?: Record<string, unknown>
}

export interface FormViewSection {
    key: string
    title?: string
    description?: string
    fields: FormViewField[]
    widget?: Record<string, unknown>
}

export interface FormView {
    formKey: string
    templateVersion: number
    title?: string
    state: string
    sections: FormViewSection[]
    errors: Record<string, string[]>
    dirty: boolean
    summary: FormSummary
    units: FormUnitInput[]
    mainUnit?: string
    rowsByField: Record<string, FormLineItem[]>
}

export interface FormViewExtras {
    title?: string
}

export function buildFormView(model: FormModel, extras: FormViewExtras = {}): FormView {
    const ruleState = model.getRuleState()
    const errors = model.getErrors() as Record<string, string[]>
    const sections: FormViewSection[] = (model.definition.sections || []).map((section) => ({
        key: section.key,
        title: section.title,
        description: section.description,
        widget: section.widget,
        fields: (section.fields || [])
            .filter((field) => !field.hidden && ruleState.visible[field.key] !== false)
            .map((field) => ({
                key: field.key,
                label: field.label,
                type: field.type,
                value: model.getValue(field.key),
                visible: !field.hidden && ruleState.visible[field.key] !== false,
                required: Boolean(ruleState.required[field.key]) || Boolean(field.required),
                disabled: Boolean(ruleState.disabled[field.key]) || Boolean(field.disabled),
                readonly: Boolean(ruleState.readonly[field.key]) || Boolean(field.readonly),
                options: field.options || [],
                placeholder: field.placeholder || '',
                errors: errors[field.key] || [],
                suffix: field.suffix,
                span: field.span,
                hint: field.hint,
                widget: field.widget,
            })),
    }))
    const rowsByField: Record<string, FormLineItem[]> = {}
    for (const section of model.definition.sections || []) {
        for (const field of section.fields || []) {
            if (field.type === 'lineItems') rowsByField[field.key] = model.getRows(field.key).map((row) => ({ ...row }))
        }
    }
    return {
        formKey: model.formKey,
        templateVersion: model.templateVersion,
        title: extras.title ?? model.definition.title,
        state: model.state,
        sections,
        errors,
        dirty: model.isDirty(),
        summary: model.calculate(),
        units: model.units.map((unit) => ({ ...unit })),
        mainUnit: model.mainUnit,
        rowsByField,
    }
}
