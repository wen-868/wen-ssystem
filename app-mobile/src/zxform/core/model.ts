/**
 * FormModel：ZXForm 无头核心（UI 无关）
 *
 * 负责：字段值、错误、显隐/必填/禁用、行集合、汇总、脏状态与可序列化快照。
 * 一份模板（FormDefinition）可承载 N 条记录；每个 FormModel 实例只持有自己的 values，
 * 不复制/改写模板定义。
 */
import {
    ZxFormError,
    type FormDefinition,
    type FormField,
    type FormLineItem,
    type FormRecord,
    type FormRecordStatus,
    type FormRule,
    type FormSnapshot,
    type FormSummary,
    type FormUnitInput,
} from './types'
import { collectFields, evaluateRules, type FormRuleState } from './dependency'
import { FormStateMachine, type FormLifecycleState } from './state'
import { validateFormValues, type FormValidationResult } from './validator'
import { calculateLineItems, calculateSummary } from './calculator'
import { stableStringify } from './registry'

export interface FormModelOptions {
    definition: FormDefinition
    tenantId?: string
    localId?: string
    values?: Record<string, unknown>
    templateVersion?: number
    state?: FormLifecycleState
    touched?: string[]
}

function cloneValue<T>(value: T): T {
    if (value === null || value === undefined) return value
    if (typeof value !== 'object') return value
    return JSON.parse(JSON.stringify(value)) as T
}

function generateLocalId(prefix: string): string {
    const rand = Math.floor(Math.random() * 0xffffffff).toString(16).padStart(8, '0')
    return `${prefix}-${Date.now().toString(36)}-${rand}`
}

function normalizeLineItem(raw: unknown, index: number, defaults: { units: FormUnitInput[]; mainUnit?: string }): FormLineItem {
    const item = (raw && typeof raw === 'object' ? raw : {}) as Partial<FormLineItem>
    const unitPrice = Number(item.unitPrice ?? 0)
    const units = Array.isArray(item.units) && item.units.length > 0
        ? (cloneValue(item.units) as FormUnitInput[])
        : cloneValue(defaults.units)
    return {
        ...item,
        id: typeof item.id === 'string' && item.id ? item.id : `row-${index + 1}`,
        skuId: item.skuId ?? '',
        skuName: item.skuName,
        inputUnit: String(item.inputUnit ?? units[0]?.name ?? ''),
        inputQty: Number(item.inputQty ?? 1),
        unitPrice: Number.isFinite(unitPrice) ? unitPrice : 0,
        mainUnit: item.mainUnit ?? defaults.mainUnit,
        units,
        isGift: item.isGift ?? unitPrice === 0,
        remark: item.remark,
    }
}

export class FormModel {
    readonly definition: FormDefinition
    readonly tenantId: string
    readonly formKey: string
    readonly templateVersion: number
    readonly localId: string
    private readonly stateMachine: FormStateMachine
    private _values: Record<string, unknown>
    private _errors: Record<string, string[]> = {}
    private _touched = new Set<string>()
    private _baseline: string
    private _rowSeq = 0

    constructor(options: FormModelOptions) {
        if (!options || !options.definition) throw new ZxFormError('INVALID_TEMPLATE', 'FormModel 需要模板定义')
        this.definition = options.definition
        this.formKey = options.definition.formKey
        const requestedVersion = options.templateVersion ?? options.definition.version
        if (requestedVersion !== options.definition.version) {
            throw new ZxFormError(
                'UNKNOWN_TEMPLATE_VERSION',
                `模板版本不兼容: 记录版本 ${requestedVersion} / 模板版本 ${options.definition.version}`,
            )
        }
        this.templateVersion = options.definition.version
        this.tenantId = options.tenantId || 'default'
        this.localId = options.localId || generateLocalId('zxform')
        this.stateMachine = new FormStateMachine(options.state || 'draft')
        this._values = {}

        // 字段默认值（模板仅提供默认值，不携带任何记录数据）
        for (const field of collectFields(this.definition)) {
            if (field.defaultValue !== undefined) this._values[field.key] = cloneValue(field.defaultValue)
            else if (field.type === 'lineItems') this._values[field.key] = []
            else if (field.type === 'switch') this._values[field.key] = false
            else if (field.type === 'number' || field.type === 'amount') this._values[field.key] = 0
            else if (field.type === 'unitChain') this._values[field.key] = []
            else this._values[field.key] = ''
        }
        // 记录值覆盖默认值（浅合并）
        if (options.values && typeof options.values === 'object') {
            for (const [key, value] of Object.entries(options.values)) {
                this._values[key] = cloneValue(value)
            }
        }
        // 规范明细行结构（同 SKU 可多行，不合并；手填价/0 元行不覆盖）
        for (const field of collectFields(this.definition)) {
            if (field.type === 'lineItems') {
                const rows = Array.isArray(this._values[field.key]) ? (this._values[field.key] as unknown[]) : []
                this._values[field.key] = rows.map((row, index) =>
                    normalizeLineItem(row, index, { units: this.units, mainUnit: this.mainUnit }),
                )
                this._rowSeq = Math.max(this._rowSeq, rows.length)
            }
        }
        for (const key of options.touched || []) this._touched.add(key)
        this._baseline = stableStringify(this._values)
    }

    // ====================== 基础访问 ======================

    get state(): FormLifecycleState {
        return this.stateMachine.state
    }

    get values(): Record<string, unknown> {
        return this._values
    }

    get errors(): Record<string, string[]> {
        return this._errors
    }

    /** 记录级动态单位链（来自记录自身数据，不写死单位名） */
    get units(): FormUnitInput[] {
        const value = this._values.units
        return Array.isArray(value) ? (value as FormUnitInput[]) : []
    }

    get mainUnit(): string | undefined {
        const value = this._values.mainUnit
        return typeof value === 'string' && value ? value : undefined
    }

    getValue(key: string): unknown {
        return this._values[key]
    }

    /** 设置字段值；置脏并推进到 editing（不允许迁移时不强行改状态） */
    setValue(key: string, value: unknown): void {
        this._values[key] = cloneValue(value)
        this._touched.add(key)
        this.stateMachine.tryTransition('editing')
    }

    setValues(patch: Record<string, unknown>): void {
        for (const [key, value] of Object.entries(patch || {})) this.setValue(key, value)
    }

    isDirty(): boolean {
        return stableStringify(this._values) !== this._baseline
    }

    markClean(): void {
        this._baseline = stableStringify(this._values)
    }

    isTouched(key?: string): boolean {
        return key === undefined ? this._touched.size > 0 : this._touched.has(key)
    }

    // ====================== 规则状态 ======================

    getRuleState(): FormRuleState {
        return evaluateRules(this.definition, this._values)
    }

    isVisible(key: string): boolean {
        return this.getRuleState().visible[key] !== false
    }

    isRequired(key: string): boolean {
        return Boolean(this.getRuleState().required[key])
    }

    isDisabled(key: string): boolean {
        return Boolean(this.getRuleState().disabled[key])
    }

    isReadonly(key: string): boolean {
        return Boolean(this.getRuleState().readonly[key])
    }

    /** 可见字段（按 sections 顺序，保留 section 结构） */
    visibleSections(): Array<{ key: string; title?: string; description?: string; fields: FormField[] }> {
        const state = this.getRuleState()
        return (this.definition.sections || []).map((section) => ({
            key: section.key,
            title: section.title,
            description: section.description,
            fields: section.fields.filter((field) => state.visible[field.key] !== false),
        }))
    }

    getErrors(key?: string): string[] | Record<string, string[]> {
        if (key === undefined) return this._errors
        return this._errors[key] || []
    }

    setFieldError(key: string, messages: string[]): void {
        if (messages.length) this._errors[key] = [...messages]
        else delete this._errors[key]
    }

    clearErrors(): void {
        this._errors = {}
    }

    // ====================== 校验与状态机 ======================

    /**
     * 校验当前值：规则 error + 字段内置校验。
     * 状态机：validating → ready（通过）或 failed（不通过）；非法迁移不强行改状态。
     */
    validate(): FormValidationResult {
        this.stateMachine.tryTransition('validating')
        const result = validateFormValues(this.definition, this._values)
        this._errors = result.errors
        if (result.valid) this.stateMachine.tryTransition('ready')
        else this.stateMachine.tryTransition('failed')
        return result
    }

    markSubmitting(): void {
        this.stateMachine.transition('submitting')
        this._errors = {}
    }

    markSynced(info: { serverNo?: string; serverId?: string } = {}): void {
        this.stateMachine.transition('synced')
        this._syncedInfo = { ...this._syncedInfo, ...info }
    }

    markFailed(): void {
        this.stateMachine.transition('failed')
    }

    markConflict(): void {
        this.stateMachine.transition('conflict')
    }

    private _syncedInfo: { serverNo?: string; serverId?: string } = {}

    // ====================== 明细行（不合并同 SKU） ======================

    getRows(fieldKey: string): FormLineItem[] {
        const rows = this._values[fieldKey]
        return Array.isArray(rows) ? (rows as FormLineItem[]) : []
    }

    /** 新增一行：同 SKU 可重复添加，绝不自动合并；手填单价（含 0 元赠送）原样保留 */
    addRow(fieldKey: string, init: Partial<FormLineItem> = {}): FormLineItem {
        const rows = this.getRows(fieldKey)
        this._rowSeq += 1
        const unitPrice = Number(init.unitPrice ?? 0)
        const units = Array.isArray(init.units) && init.units.length > 0 ? cloneValue(init.units) : cloneValue(this.units)
        const row: FormLineItem = {
            ...init,
            id: typeof init.id === 'string' && init.id ? init.id : `row-${this._rowSeq}`,
            skuId: init.skuId ?? '',
            skuName: init.skuName,
            inputUnit: String(init.inputUnit ?? units[0]?.name ?? ''),
            inputQty: Number(init.inputQty ?? 1),
            unitPrice: Number.isFinite(unitPrice) ? unitPrice : 0,
            mainUnit: init.mainUnit ?? this.mainUnit,
            units,
            isGift: init.isGift ?? unitPrice === 0,
            remark: init.remark,
        }
        rows.push(row)
        this._values[fieldKey] = rows
        this._touched.add(fieldKey)
        this.stateMachine.tryTransition('editing')
        return row
    }

    updateRow(fieldKey: string, rowId: string, patch: Partial<FormLineItem>): FormLineItem | null {
        const rows = this.getRows(fieldKey)
        const index = rows.findIndex((row) => row.id === rowId)
        if (index < 0) return null
        const current = rows[index]
        const next: FormLineItem = {
            ...current,
            ...patch,
            id: current.id,
            units: patch.units ? cloneValue(patch.units) : current.units,
        }
        if (patch.unitPrice !== undefined && patch.isGift === undefined) {
            next.isGift = Number(patch.unitPrice) === 0
        }
        rows[index] = next
        this._values[fieldKey] = rows
        this._touched.add(fieldKey)
        this.stateMachine.tryTransition('editing')
        return next
    }

    removeRow(fieldKey: string, rowId: string): boolean {
        const rows = this.getRows(fieldKey)
        const index = rows.findIndex((row) => row.id === rowId)
        if (index < 0) return false
        rows.splice(index, 1)
        this._values[fieldKey] = rows
        this._touched.add(fieldKey)
        this.stateMachine.tryTransition('editing')
        return true
    }

    setRows(fieldKey: string, rows: FormLineItem[]): void {
        this._values[fieldKey] = (rows || []).map((row, index) =>
            normalizeLineItem(row, index, { units: this.units, mainUnit: this.mainUnit }),
        )
        this._touched.add(fieldKey)
        this.stateMachine.tryTransition('editing')
    }

    // ====================== 计算（委托 @zhixiang/calc 插件） ======================

    calculateRows(fieldKey: string) {
        return calculateLineItems(this.getRows(fieldKey))
    }

    /** 计算所有明细行字段的汇总（金额/基准数量/赠送行数） */
    calculate(options: { taxEnabled?: boolean; taxRatePercent?: number; shipping?: number } = {}): FormSummary {
        const allRows: FormLineItem[] = []
        for (const field of collectFields(this.definition)) {
            if (field.type === 'lineItems') allRows.push(...this.getRows(field.key))
        }
        const opts = {
            taxEnabled: Boolean(this._values.taxEnabled ?? options.taxEnabled ?? false),
            taxRatePercent: Number(this._values.taxRatePercent ?? options.taxRatePercent ?? 0),
            shipping: Number(this._values.shipping ?? options.shipping ?? 0),
        }
        return calculateSummary(allRows, opts)
    }

    // ====================== 快照 / 记录 ======================

    toSnapshot(): FormSnapshot {
        return {
            localId: this.localId,
            tenantId: this.tenantId,
            formKey: this.formKey,
            templateVersion: this.templateVersion,
            values: cloneValue(this._values),
            state: this.state,
            touched: [...this._touched],
            errors: cloneValue(this._errors),
        }
    }

    toRecord(status?: FormRecordStatus): FormRecord {
        const mapped: FormRecordStatus =
            status ||
            (this.state === 'synced'
                ? 'synced'
                : this.state === 'submitting'
                  ? 'syncing'
                  : this.state === 'conflict'
                    ? 'conflict'
                    : this.state === 'failed'
                      ? 'failed'
                      : this.state === 'ready'
                        ? 'ready'
                        : 'draft')
        return {
            localId: this.localId,
            tenantId: this.tenantId,
            formKey: this.formKey,
            templateVersion: this.templateVersion,
            values: cloneValue(this._values),
            status: mapped,
            serverId: this._syncedInfo.serverId,
            serverNo: this._syncedInfo.serverNo,
            updatedAt: new Date().toISOString(),
        }
    }

    static fromSnapshot(definition: FormDefinition, snapshot: FormSnapshot): FormModel {
        if (!snapshot || typeof snapshot !== 'object') throw new ZxFormError('INVALID_TEMPLATE', '快照无效')
        return new FormModel({
            definition,
            tenantId: snapshot.tenantId,
            localId: snapshot.localId,
            values: snapshot.values,
            templateVersion: snapshot.templateVersion,
            state: snapshot.state as FormLifecycleState,
            touched: snapshot.touched,
        })
    }

    static fromRecord(definition: FormDefinition, record: FormRecord): FormModel {
        if (!record || typeof record !== 'object') throw new ZxFormError('INVALID_TEMPLATE', '记录无效')
        return new FormModel({
            definition,
            tenantId: record.tenantId,
            localId: record.localId,
            values: record.values,
            templateVersion: record.templateVersion,
        })
    }
}

/** 规则 id 排序用的辅助（用于稳定快照/比较） */
export function sortedRuleIds(definition: FormDefinition): string[] {
    return (definition.rules || []).map((rule: FormRule) => rule.id).sort()
}
