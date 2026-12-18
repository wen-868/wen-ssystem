/**
 * ZXForm 模板注册表：formKey + version 唯一、模板哈希、未知版本失败关闭、租户覆盖合并。
 */
import { ZxFormError, type FormDefinition, type FormField, type FormRule, type FormSection, type FormVariant } from './types'

/** 稳定字符串化（键排序），用于哈希与比较 */
export function stableStringify(value: unknown): string {
    if (value === null || typeof value !== 'object') return JSON.stringify(value ?? null)
    if (Array.isArray(value)) return `[${value.map((item) => stableStringify(item)).join(',')}]`
    const obj = value as Record<string, unknown>
    const keys = Object.keys(obj).sort()
    return `{${keys.map((key) => `${JSON.stringify(key)}:${stableStringify(obj[key])}`).join(',')}}`
}

/** 双 32 位 FNV-1a 哈希（确定性、无平台依赖） */
export function hashText(text: string): string {
    let h1 = 0x811c9dc5
    let h2 = 0x01000193
    for (let i = 0; i < text.length; i += 1) {
        const code = text.charCodeAt(i)
        h1 = Math.imul(h1 ^ code, 0x01000193) >>> 0
        h2 = Math.imul(h2 + code, 0x85ebca6b) >>> 0
    }
    return h1.toString(16).padStart(8, '0') + h2.toString(16).padStart(8, '0')
}

/** 模板哈希（覆盖整份定义：字段/规则/插件/主题令牌） */
export function templateHash(definition: FormDefinition): string {
    return hashText(stableStringify(definition))
}

function assertValidDefinition(definition: FormDefinition): void {
    if (!definition || typeof definition !== 'object') throw new ZxFormError('INVALID_TEMPLATE', '模板定义必须为对象')
    if (typeof definition.formKey !== 'string' || definition.formKey.trim() === '') {
        throw new ZxFormError('INVALID_TEMPLATE', '模板缺少 formKey')
    }
    if (!Number.isInteger(definition.version) || definition.version < 1) {
        throw new ZxFormError('INVALID_TEMPLATE', `模板版本必须为正整数: ${String(definition.version)}`)
    }
    if (!Array.isArray(definition.sections)) throw new ZxFormError('INVALID_TEMPLATE', '模板 sections 必须为数组')
    const seenFields = new Set<string>()
    for (const section of definition.sections) {
        if (!section || typeof section.key !== 'string' || !Array.isArray(section.fields)) {
            throw new ZxFormError('INVALID_TEMPLATE', '每个 section 必须包含 key 与 fields')
        }
        for (const field of section.fields) {
            if (!field || typeof field.key !== 'string' || typeof field.type !== 'string') {
                throw new ZxFormError('INVALID_TEMPLATE', '字段必须包含 key 与 type')
            }
            if (seenFields.has(field.key)) throw new ZxFormError('INVALID_TEMPLATE', `字段 key 重复: ${field.key}`)
            seenFields.add(field.key)
        }
    }
    if (!Array.isArray(definition.rules)) throw new ZxFormError('INVALID_TEMPLATE', '模板 rules 必须为数组')
    const seenRules = new Set<string>()
    for (const rule of definition.rules) {
        if (!rule || typeof rule.id !== 'string' || typeof rule.when !== 'string') {
            throw new ZxFormError('INVALID_TEMPLATE', '每条规则必须包含 id 与 when')
        }
        if (seenRules.has(rule.id)) throw new ZxFormError('INVALID_TEMPLATE', `规则 id 重复: ${rule.id}`)
        seenRules.add(rule.id)
    }
    if (!Array.isArray(definition.plugins)) throw new ZxFormError('INVALID_TEMPLATE', '模板 plugins 必须为数组')
    if (typeof definition.themeTokenSet !== 'string' || definition.themeTokenSet.trim() === '') {
        throw new ZxFormError('INVALID_TEMPLATE', '模板必须声明 themeTokenSet')
    }
}

function mergeVariant(base: FormDefinition, variantName?: string): FormDefinition {
    if (!variantName) return base
    const variant = (base.variants || []).find((item) => item.name === variantName)
    if (!variant) return base
    const sections: FormSection[] = base.sections.map((section) => ({
        ...section,
        fields: section.fields.map((field) => {
            const patch = variant.fieldOverrides?.[field.key]
            return patch ? ({ ...field, ...patch } as FormField) : { ...field }
        }),
    }))
    const rules: FormRule[] = [...base.rules]
    for (const rule of variant.rules || []) {
        const idx = rules.findIndex((item) => item.id === rule.id)
        if (idx >= 0) rules[idx] = { ...rule }
        else rules.push({ ...rule })
    }
    return { ...base, variant: variant.name, sections, rules }
}

/** 合并租户覆盖层：字段属性按 key 覆盖、规则按 id 覆盖/追加、插件并集、主题令牌覆盖 */
export function mergeTenantOverride(base: FormDefinition, override: FormDefinition): FormDefinition {
    if (override.formKey !== base.formKey || override.version !== base.version) {
        throw new ZxFormError('INVALID_TEMPLATE', '租户覆盖模板的 formKey/version 必须与基础模板一致')
    }
    const overrideFieldMap: Record<string, Partial<FormField>> = {}
    for (const section of override.sections || []) {
        for (const field of section.fields || []) overrideFieldMap[field.key] = field
    }
    const sections: FormSection[] = (base.sections || []).map((section) => ({
        ...section,
        fields: section.fields.map((field) => {
            const patch = overrideFieldMap[field.key]
            return patch ? ({ ...field, ...patch } as FormField) : { ...field }
        }),
    }))
    // 覆盖层里新增的字段（base 未定义的）附加到同名 section 或末尾
    const baseFieldKeys = new Set(Object.values(sections).flatMap((s) => s.fields.map((f) => f.key)))
    for (const section of override.sections || []) {
        const extra = section.fields.filter((f) => !baseFieldKeys.has(f.key))
        if (!extra.length) continue
        const target = sections.find((item) => item.key === section.key)
        if (target) target.fields = [...target.fields, ...extra]
        else sections.push({ ...section, fields: [...extra] })
    }
    const rules = [...base.rules]
    for (const rule of override.rules || []) {
        const idx = rules.findIndex((item) => item.id === rule.id)
        if (idx >= 0) rules[idx] = { ...rule }
        else rules.push({ ...rule })
    }
    const plugins = [...new Set([...(base.plugins || []), ...(override.plugins || [])])]
    return {
        ...base,
        title: override.title || base.title,
        sections,
        rules,
        plugins,
        themeTokenSet: override.themeTokenSet || base.themeTokenSet,
        variants: override.variants || base.variants,
    }
}

interface RegistryEntry {
    definition: FormDefinition
    hash: string
}

/** 模板注册表：未知版本失败关闭；不存在“自动回退到最新版本”的放行 */
export class FormRegistry {
    private readonly entries = new Map<string, RegistryEntry>()
    private readonly overrides = new Map<string, RegistryEntry>()

    private key(formKey: string, version: number): string {
        return `${formKey}@${version}`
    }

    /** 注册模板；同 formKey+version 已存在且内容不同 → TEMPLATE_CONFLICT */
    register(definition: FormDefinition): string {
        assertValidDefinition(definition)
        const key = this.key(definition.formKey, definition.version)
        const hash = templateHash(definition)
        const existing = this.entries.get(key)
        if (existing) {
            if (existing.hash !== hash) {
                throw new ZxFormError('TEMPLATE_CONFLICT', `模板 ${key} 已存在且内容不同`)
            }
            return hash
        }
        this.entries.set(key, { definition: deepFreeze(cloneFormDefinition(definition)), hash })
        return hash
    }

    /** 注册租户覆盖层（相同 formKey/version 的 base 必须已存在或随后存在） */
    registerTenantOverride(tenantId: string, definition: FormDefinition): string {
        assertValidDefinition(definition)
        if (typeof tenantId !== 'string' || tenantId.trim() === '') {
            throw new ZxFormError('INVALID_TEMPLATE', '租户覆盖必须提供 tenantId')
        }
        const key = `${tenantId}:${this.key(definition.formKey, definition.version)}`
        const hash = templateHash(definition)
        const existing = this.overrides.get(key)
        if (existing && existing.hash !== hash) {
            throw new ZxFormError('TEMPLATE_CONFLICT', `租户覆盖模板 ${key} 已存在且内容不同`)
        }
        this.overrides.set(key, { definition: cloneFormDefinition(definition), hash })
        return hash
    }

    has(formKey: string, version?: number): boolean {
        if (version === undefined) return this.listVersions(formKey).length > 0
        return this.entries.has(this.key(formKey, version))
    }

    listVersions(formKey: string): number[] {
        const versions: number[] = []
        for (const key of this.entries.keys()) {
            if (key.startsWith(`${formKey}@`)) {
                const version = Number(key.slice(formKey.length + 1))
                if (Number.isFinite(version)) versions.push(version)
            }
        }
        return versions.sort((a, b) => a - b)
    }

    hashOf(formKey: string, version: number): string {
        const entry = this.entries.get(this.key(formKey, version))
        if (!entry) throw new ZxFormError('UNKNOWN_TEMPLATE_VERSION', `未注册模板版本: ${formKey}@${version}`)
        return entry.hash
    }

    /**
     * 解析模板：
     *  - 指定 version：必须精确命中该版本，否则 UNKNOWN_TEMPLATE_VERSION（不回退最新版）；
     *  - 未指定 version：取该 formKey 的最大版本；
     *  - 指定 tenantId 且存在覆盖层时合并后返回。
     */
    resolve(formKey: string, version?: number, tenantId?: string): FormDefinition {
        let entry: RegistryEntry | undefined
        if (version === undefined) {
            const versions = this.listVersions(formKey)
            if (!versions.length) throw new ZxFormError('UNKNOWN_TEMPLATE', `未注册模板: ${formKey}`)
            entry = this.entries.get(this.key(formKey, versions[versions.length - 1]))
        } else {
            entry = this.entries.get(this.key(formKey, version))
            if (!entry) {
                const baseExists = this.listVersions(formKey).length > 0
                throw new ZxFormError(
                    baseExists ? 'UNKNOWN_TEMPLATE_VERSION' : 'UNKNOWN_TEMPLATE',
                    baseExists ? `模板 ${formKey} 不存在版本 ${version}` : `未注册模板: ${formKey}`,
                )
            }
        }
        if (!entry) throw new ZxFormError('UNKNOWN_TEMPLATE', `未注册模板: ${formKey}@${String(version)}`)
        if (tenantId) {
            const override = this.overrides.get(`${tenantId}:${this.key(formKey, entry.definition.version)}`)
            if (override) return mergeVariant(mergeTenantOverride(entry.definition, override.definition), entry.definition.variant)
        }
        return entry.definition
    }

    /** 校验记录声明的模板版本与模板一致；不兼容即失败关闭 */
    assertCompatible(definition: FormDefinition, expectedVersion: number): void {
        if (!Number.isInteger(expectedVersion) || expectedVersion < 1) {
            throw new ZxFormError('UNKNOWN_TEMPLATE_VERSION', `非法模板版本: ${String(expectedVersion)}`)
        }
        if (expectedVersion !== definition.version) {
            throw new ZxFormError(
                'UNKNOWN_TEMPLATE_VERSION',
                `记录模板版本 ${expectedVersion} 与已解析模板版本 ${definition.version} 不兼容`,
            )
        }
    }
}

function cloneFormDefinition(def: FormDefinition): FormDefinition {
    return JSON.parse(JSON.stringify(def)) as FormDefinition
}

function deepFreeze<T>(value: T): T {
    if (value && typeof value === 'object') {
        Object.freeze(value)
        for (const key of Object.keys(value as Record<string, unknown>)) {
            deepFreeze((value as Record<string, unknown>)[key])
        }
    }
    return value
}

/** 便捷：创建带默认测试模板的注册表（可选） */
export function createFormRegistry(): FormRegistry {
    return new FormRegistry()
}

/** 导出供类型层使用（避免仅类型引用被误删） */
export type { FormVariant }
