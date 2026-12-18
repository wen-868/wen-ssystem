/**
 * ZXForm 声明式依赖图与规则求值
 *
 * - 规则 when 表达式经 AST 白名单解析后，按字段标识符建立依赖边；
 * - 依赖图用于拓扑排序与环检测（存在循环依赖即 fail-closed）；
 * - evaluateRules 输出 visible/required/disabled/readonly/errors 叠加结果。
 */
import { ZxFormError, type FormDefinition, type FormRule } from './types'
import { collectIdentifiers, evaluateNode, parseExpression, type ExpressionNode } from './expression'

export interface FormDependencyGraph {
    /** 规则目标 → 依赖字段列表 */
    deps: Record<string, string[]>
    /** 目标字段拓扑顺序（依赖在前） */
    order: string[]
    /** 目标字段 → 规则列表 */
    rulesByTarget: Record<string, FormRule[]>
}

export interface FormRuleState {
    visible: Record<string, boolean>
    required: Record<string, boolean>
    disabled: Record<string, boolean>
    readonly: Record<string, boolean>
    /** error 类规则命中后的错误文案 */
    errors: Record<string, string>
    /** required 类规则命中后的必填文案（供校验使用） */
    requiredMessages: Record<string, string>
}

const astCache = new Map<string, ExpressionNode>()

export function parseRuleExpression(source: string): ExpressionNode {
    const cached = astCache.get(source)
    if (cached) return cached
    const ast = parseExpression(source)
    astCache.set(source, ast)
    return ast
}

/**
 * 构建依赖图：按规则 target 汇总依赖字段，并对 target 做拓扑排序。
 * 发现环（target A 依赖 target B 且 B 依赖 A）时抛出 DEPENDENCY_CYCLE。
 */
export function buildDependencyGraph(definition: FormDefinition): FormDependencyGraph {
    const rules = Array.isArray(definition.rules) ? definition.rules : []
    const rulesByTarget: Record<string, FormRule[]> = {}
    const deps: Record<string, string[]> = {}
    for (const rule of rules) {
        if (!rule || typeof rule.id !== 'string' || typeof rule.when !== 'string') {
            throw new ZxFormError('INVALID_TEMPLATE', '规则必须包含 id 与 when 表达式')
        }
        const ast = parseRuleExpression(rule.when)
        const identifiers = [...collectIdentifiers(ast)]
        const target = rule.target || `@rule:${rule.id}`
        if (!rulesByTarget[target]) rulesByTarget[target] = []
        rulesByTarget[target].push(rule)
        const existing = deps[target] ? [...deps[target]] : []
        for (const id of identifiers) {
            if (id !== target && !existing.includes(id)) existing.push(id)
        }
        deps[target] = existing
    }

    // 拓扑排序（仅按 target 之间的依赖边；字段依赖不算节点依赖）
    const targetKeys = Object.keys(rulesByTarget)
    const graph: Record<string, string[]> = {}
    for (const target of targetKeys) {
        graph[target] = (deps[target] || []).filter((dep) => targetKeys.includes(dep))
    }
    const order: string[] = []
    const visiting = new Set<string>()
    const visited = new Set<string>()
    const visit = (key: string, trail: string[]): void => {
        if (visited.has(key)) return
        if (visiting.has(key)) {
            throw new ZxFormError('DEPENDENCY_CYCLE', `规则依赖存在环: ${[...trail, key].join(' -> ')}`)
        }
        visiting.add(key)
        for (const dep of graph[key] || []) visit(dep, [...trail, key])
        visiting.delete(key)
        visited.add(key)
        order.push(key)
    }
    for (const key of targetKeys) visit(key, [])

    return { deps, order, rulesByTarget }
}

/**
 * 求值规则并叠加字段状态。
 *  - visible：默认 true；存在 visible 规则时全部为真才可见（AND）。
 *  - required：字段默认 required 为真，或任一 required 规则为真。
 *  - disabled / readonly：字段默认值为真，或任一规则为真。
 *  - error：任一 error 规则为真 → 记录错误文案。
 */
export function evaluateRules(definition: FormDefinition, values: Record<string, unknown>): FormRuleState {
    const state: FormRuleState = { visible: {}, required: {}, disabled: {}, readonly: {}, errors: {}, requiredMessages: {} }
    const visibleRules: Record<string, boolean[]> = {}
    const rules = Array.isArray(definition.rules) ? definition.rules : []
    const scope = values && typeof values === 'object' ? values : {}
    for (const field of collectFields(definition)) {
        state.visible[field.key] = true
        if (field.required) state.required[field.key] = true
        if (field.disabled) state.disabled[field.key] = true
        if (field.readonly) state.readonly[field.key] = true
    }
    for (const rule of rules) {
        if (!rule || typeof rule.when !== 'string') continue
        const value = Boolean(evaluateNode(parseRuleExpression(rule.when), scope))
        const target = rule.target
        if (!target) continue
        switch (rule.effect) {
            case 'visible':
                if (!visibleRules[target]) visibleRules[target] = []
                visibleRules[target].push(value)
                break
            case 'required':
                state.required[target] = Boolean(state.required[target]) || value
                if (value && rule.message) state.requiredMessages[target] = rule.message
                break
            case 'disabled':
                state.disabled[target] = Boolean(state.disabled[target]) || value
                break
            case 'readonly':
                state.readonly[target] = Boolean(state.readonly[target]) || value
                break
            case 'error':
                if (value) state.errors[target] = rule.message || '字段校验未通过'
                break
        }
    }
    for (const [target, results] of Object.entries(visibleRules)) {
        state.visible[target] = results.every(Boolean)
    }
    return state
}

/** 收集模板所有字段（sections 顺序） */
export function collectFields(definition: FormDefinition) {
    const fields = []
    for (const section of definition.sections || []) {
        for (const field of section.fields || []) fields.push(field)
    }
    return fields
}
