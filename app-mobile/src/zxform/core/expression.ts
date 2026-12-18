/**
 * ZXForm 表达式：AST 白名单求值器（不使用 eval / new Function）
 *
 * 允许：数字/字符串/布尔/null 字面量、字段标识符、括号、一元(! - +)、
 * 算术(+ - * / %)、比较(< <= > >= == != === !==)、逻辑(&& || ??)、三元(?:)。
 * 禁止：函数调用、成员访问(. / [])、赋值、new、原型/全局对象标识符、任意脚本执行。
 */
import { ZxFormError } from './types'

export type ExpressionNode =
    | { type: 'literal'; value: string | number | boolean | null }
    | { type: 'identifier'; name: string }
    | { type: 'unary'; op: '!' | '-' | '+'; argument: ExpressionNode }
    | { type: 'binary'; op: string; left: ExpressionNode; right: ExpressionNode }
    | { type: 'logical'; op: '&&' | '||' | '??'; left: ExpressionNode; right: ExpressionNode }
    | { type: 'conditional'; test: ExpressionNode; consequent: ExpressionNode; alternate: ExpressionNode }

type TokenKind = 'number' | 'string' | 'identifier' | 'operator' | 'punctuation' | 'eof'

interface Token {
    kind: TokenKind
    value: string
    pos: number
}

/** 禁止访问/调用的标识符集合（原型链、全局对象、脚本执行入口） */
export const BANNED_IDENTIFIERS: ReadonlySet<string> = new Set([
    '__proto__',
    'prototype',
    'constructor',
    'eval',
    'Function',
    'globalThis',
    'window',
    'document',
    'process',
    'require',
    'import',
    'this',
    'new',
    'delete',
    'void',
    'typeof',
    'instanceof',
    'in',
    'of',
    'with',
    'yield',
    'await',
    'async',
    'class',
    'function',
    'return',
])

const THREE_CHAR_OPS = ['===', '!==']
const TWO_CHAR_OPS = ['??', '||', '&&', '==', '!=', '<=', '>=']
const SINGLE_CHAR_OPS = ['<', '>', '+', '-', '*', '/', '%', '!', '?', ':']

function fail(message: string): never {
    throw new ZxFormError('INVALID_EXPRESSION', message)
}

function tokenize(source: string): Token[] {
    const tokens: Token[] = []
    const text = String(source ?? '')
    let i = 0
    while (i < text.length) {
        const ch = text[i]
        if (/\s/.test(ch)) {
            i += 1
            continue
        }
        // 数字（不支持前导小数点以外的科学计数法以外的复杂形态，保持可预期）
        if (/[0-9]/.test(ch)) {
            let j = i + 1
            while (j < text.length && /[0-9.]/.test(text[j])) j += 1
            const raw = text.slice(i, j)
            if (!/^\d+(\.\d+)?$/.test(raw)) fail(`非法数字字面量: ${raw}`)
            tokens.push({ kind: 'number', value: raw, pos: i })
            i = j
            continue
        }
        // 字符串（单引号/双引号，支持反斜杠转义）
        if (ch === '"' || ch === "'") {
            let j = i + 1
            let value = ''
            let closed = false
            while (j < text.length) {
                const c = text[j]
                if (c === '\\' && j + 1 < text.length) {
                    value += text[j + 1]
                    j += 2
                    continue
                }
                if (c === ch) {
                    closed = true
                    j += 1
                    break
                }
                value += c
                j += 1
            }
            if (!closed) fail('字符串字面量未闭合')
            tokens.push({ kind: 'string', value, pos: i })
            i = j
            continue
        }
        // 标识符 / 关键字（不允许 $ 开头，避免宿主保留名）
        if (/[A-Za-z_]/.test(ch)) {
            let j = i + 1
            while (j < text.length && /[A-Za-z0-9_]/.test(text[j])) j += 1
            const word = text.slice(i, j)
            tokens.push({ kind: 'identifier', value: word, pos: i })
            i = j
            continue
        }
        // 点号 / 方括号 / 逗号：成员访问与参数分隔一律禁止
        if (ch === '.' || ch === '[' || ch === ']' || ch === ',') {
            fail(`表达式不允许成员访问/数组/参数语法: ${ch}`)
        }
        // 运算符（三字符/双字符优先，再单字符）
        const three = text.slice(i, i + 3)
        if (THREE_CHAR_OPS.includes(three)) {
            tokens.push({ kind: 'operator', value: three, pos: i })
            i += 3
            continue
        }
        const two = text.slice(i, i + 2)
        if (TWO_CHAR_OPS.includes(two)) {
            tokens.push({ kind: 'operator', value: two, pos: i })
            i += 2
            continue
        }
        if (ch === '=') fail('表达式不允许赋值语法')
        if (SINGLE_CHAR_OPS.includes(ch)) {
            tokens.push({ kind: 'operator', value: ch, pos: i })
            i += 1
            continue
        }
        if (ch === '(' || ch === ')') {
            tokens.push({ kind: 'punctuation', value: ch, pos: i })
            i += 1
            continue
        }
        fail(`表达式包含不支持的字符: ${ch}`)
    }
    tokens.push({ kind: 'eof', value: '', pos: text.length })
    return tokens
}

class Parser {
    private index = 0

    constructor(private readonly tokens: Token[]) {}

    private peek(): Token {
        return this.tokens[this.index]
    }

    private next(): Token {
        const token = this.tokens[this.index]
        this.index += 1
        return token
    }

    private matchOperator(value: string): boolean {
        const token = this.peek()
        if (token.kind === 'operator' && token.value === value) {
            this.index += 1
            return true
        }
        return false
    }

    parse(): ExpressionNode {
        const node = this.parseConditional()
        if (this.peek().kind !== 'eof') {
            fail(`表达式存在未预期的标记: ${this.peek().value}`)
        }
        return node
    }

    private parseConditional(): ExpressionNode {
        const test = this.parseNullish()
        if (this.matchOperator('?')) {
            const consequent = this.parseConditional()
            if (!this.matchOperator(':')) fail('三元表达式缺少冒号')
            const alternate = this.parseConditional()
            return { type: 'conditional', test, consequent, alternate }
        }
        return test
    }

    private parseNullish(): ExpressionNode {
        let left = this.parseOr()
        while (this.peek().kind === 'operator' && this.peek().value === '??') {
            this.next()
            left = { type: 'logical', op: '??', left, right: this.parseOr() }
        }
        return left
    }

    private parseOr(): ExpressionNode {
        let left = this.parseAnd()
        while (this.matchOperator('||')) {
            left = { type: 'logical', op: '||', left, right: this.parseAnd() }
        }
        return left
    }

    private parseAnd(): ExpressionNode {
        let left = this.parseEquality()
        while (this.matchOperator('&&')) {
            left = { type: 'logical', op: '&&', left, right: this.parseEquality() }
        }
        return left
    }

    private parseEquality(): ExpressionNode {
        let left = this.parseRelational()
        while (this.peek().kind === 'operator' && ['===', '!==', '==', '!='].includes(this.peek().value)) {
            const op = this.next().value
            left = { type: 'binary', op, left, right: this.parseRelational() }
        }
        return left
    }

    private parseRelational(): ExpressionNode {
        let left = this.parseAdditive()
        while (this.peek().kind === 'operator' && ['<', '<=', '>', '>='].includes(this.peek().value)) {
            const op = this.next().value
            left = { type: 'binary', op, left, right: this.parseAdditive() }
        }
        return left
    }

    private parseAdditive(): ExpressionNode {
        let left = this.parseMultiplicative()
        while (this.peek().kind === 'operator' && ['+', '-'].includes(this.peek().value)) {
            const op = this.next().value
            left = { type: 'binary', op, left, right: this.parseMultiplicative() }
        }
        return left
    }

    private parseMultiplicative(): ExpressionNode {
        let left = this.parseUnary()
        while (this.peek().kind === 'operator' && ['*', '/', '%'].includes(this.peek().value)) {
            const op = this.next().value
            left = { type: 'binary', op, left, right: this.parseUnary() }
        }
        return left
    }

    private parseUnary(): ExpressionNode {
        const token = this.peek()
        if (token.kind === 'operator' && ['!', '-', '+'].includes(token.value)) {
            this.next()
            return { type: 'unary', op: token.value as '!' | '-' | '+', argument: this.parseUnary() }
        }
        return this.parsePrimary()
    }

    private parsePrimary(): ExpressionNode {
        const token = this.next()
        if (token.kind === 'number') return { type: 'literal', value: Number(token.value) }
        if (token.kind === 'string') return { type: 'literal', value: token.value }
        if (token.kind === 'punctuation' && token.value === '(') {
            const node = this.parseConditional()
            const close = this.next()
            if (close.kind !== 'punctuation' || close.value !== ')') fail('括号未闭合')
            return node
        }
        if (token.kind === 'identifier') {
            if (BANNED_IDENTIFIERS.has(token.value)) fail(`表达式禁止使用标识符: ${token.value}`)
            if (token.value === 'true') return { type: 'literal', value: true }
            if (token.value === 'false') return { type: 'literal', value: false }
            if (token.value === 'null') return { type: 'literal', value: null }
            if (token.value === 'undefined') return { type: 'literal', value: null }
            const after = this.peek()
            if (after.kind === 'punctuation' && after.value === '(') {
                fail('表达式禁止函数调用')
            }
            return { type: 'identifier', name: token.value }
        }
        if (token.kind === 'eof') fail('表达式不完整')
        fail(`表达式存在非法语法: ${token.value}`)
    }
}

/** 解析表达式为 AST；任何非白名单语法均抛出 INVALID_EXPRESSION */
export function parseExpression(source: string): ExpressionNode {
    if (typeof source !== 'string' || source.trim() === '') fail('表达式不能为空')
    return new Parser(tokenize(source)).parse()
}

/** 收集 AST 引用的字段标识符 */
export function collectIdentifiers(node: ExpressionNode, out: Set<string> = new Set()): Set<string> {
    switch (node.type) {
        case 'identifier':
            out.add(node.name)
            break
        case 'literal':
            break
        case 'unary':
            collectIdentifiers(node.argument, out)
            break
        case 'binary':
        case 'logical':
            collectIdentifiers(node.left, out)
            collectIdentifiers(node.right, out)
            break
        case 'conditional':
            collectIdentifiers(node.test, out)
            collectIdentifiers(node.consequent, out)
            collectIdentifiers(node.alternate, out)
            break
    }
    return out
}

function lookup(scope: Record<string, unknown>, name: string): unknown {
    if (BANNED_IDENTIFIERS.has(name)) fail(`表达式禁止使用标识符: ${name}`)
    if (!Object.prototype.hasOwnProperty.call(scope, name)) return undefined
    return scope[name]
}

function toNumber(value: unknown): number {
    const n = Number(value)
    return Number.isFinite(n) ? n : NaN
}

/** 以 AST 白名单求值；scope 只做自有属性读取，绝不访问原型链 */
export function evaluateNode(node: ExpressionNode, scope: Record<string, unknown>): unknown {
    switch (node.type) {
        case 'literal':
            return node.value
        case 'identifier':
            return lookup(scope, node.name)
        case 'unary': {
            const arg = evaluateNode(node.argument, scope)
            if (node.op === '!') return !arg
            if (node.op === '-') return -toNumber(arg)
            return toNumber(arg)
        }
        case 'logical': {
            const left = evaluateNode(node.left, scope)
            if (node.op === '??') return left === null || left === undefined ? evaluateNode(node.right, scope) : left
            if (node.op === '&&') return left ? evaluateNode(node.right, scope) : left
            return left ? left : evaluateNode(node.right, scope)
        }
        case 'conditional':
            return evaluateNode(node.test, scope) ? evaluateNode(node.consequent, scope) : evaluateNode(node.alternate, scope)
        case 'binary': {
            const left = evaluateNode(node.left, scope)
            const right = evaluateNode(node.right, scope)
            switch (node.op) {
                case '+':
                    return toNumber(left) + toNumber(right)
                case '-':
                    return toNumber(left) - toNumber(right)
                case '*':
                    return toNumber(left) * toNumber(right)
                case '/':
                    return toNumber(left) / toNumber(right)
                case '%':
                    return toNumber(left) % toNumber(right)
                case '<':
                    return toNumber(left) < toNumber(right)
                case '<=':
                    return toNumber(left) <= toNumber(right)
                case '>':
                    return toNumber(left) > toNumber(right)
                case '>=':
                    return toNumber(left) >= toNumber(right)
                case '===':
                    return left === right
                case '!==':
                    return left !== right
                case '==':
                    return looseEqual(left, right)
                case '!=':
                    return !looseEqual(left, right)
                default:
                    fail(`不支持的运算符: ${node.op}`)
            }
        }
    }
}

function looseEqual(left: unknown, right: unknown): boolean {
    if (left === right) return true
    if (left === null || left === undefined) return right === null || right === undefined
    if (right === null || right === undefined) return false
    if (typeof left === 'number' || typeof right === 'number') {
        const a = Number(left)
        const b = Number(right)
        return Number.isFinite(a) && Number.isFinite(b) && a === b
    }
    return false
}

/** 解析并求值（每次调用都经过白名单解析） */
export function evaluateExpression(source: string, scope: Record<string, unknown>): unknown {
    return evaluateNode(parseExpression(source), scope)
}
