/**
 * ZXForm 生命周期状态机
 * draft → editing → validating → ready → submitting → synced / failed / conflict
 * 非法迁移一律 fail-closed（抛 INVALID_STATE_TRANSITION）。
 */
import { ZxFormError } from './types'

export type FormLifecycleState =
    | 'draft'
    | 'editing'
    | 'validating'
    | 'ready'
    | 'submitting'
    | 'synced'
    | 'failed'
    | 'conflict'

export const FORM_LIFECYCLE_STATES: readonly FormLifecycleState[] = [
    'draft',
    'editing',
    'validating',
    'ready',
    'submitting',
    'synced',
    'failed',
    'conflict',
]

/** 允许的迁移表（白名单；未列出即非法） */
export const FORM_STATE_TRANSITIONS: Readonly<Record<FormLifecycleState, readonly FormLifecycleState[]>> = {
    draft: ['editing', 'validating', 'ready'],
    editing: ['validating', 'ready', 'draft'],
    validating: ['ready', 'failed', 'editing'],
    ready: ['submitting', 'editing', 'validating'],
    submitting: ['synced', 'failed', 'conflict'],
    synced: ['editing'],
    failed: ['editing', 'validating', 'submitting'],
    conflict: ['editing', 'validating', 'submitting'],
}

export const UNSYNCED_LIFECYCLE_STATES: readonly FormLifecycleState[] = ['draft', 'editing', 'validating', 'ready', 'failed', 'conflict']

export class FormStateMachine {
    private _state: FormLifecycleState
    private readonly history: FormLifecycleState[] = []

    constructor(initial: FormLifecycleState = 'draft') {
        if (!FORM_LIFECYCLE_STATES.includes(initial)) {
            throw new ZxFormError('INVALID_STATE_TRANSITION', `未知表单状态: ${String(initial)}`)
        }
        this._state = initial
        this.history.push(initial)
    }

    get state(): FormLifecycleState {
        return this._state
    }

    canTransition(next: FormLifecycleState): boolean {
        const allowed = FORM_STATE_TRANSITIONS[this._state]
        return Array.isArray(allowed) && allowed.includes(next)
    }

    /** 迁移到目标状态；非法迁移抛 INVALID_STATE_TRANSITION */
    transition(next: FormLifecycleState): FormLifecycleState {
        if (!FORM_LIFECYCLE_STATES.includes(next)) {
            throw new ZxFormError('INVALID_STATE_TRANSITION', `未知目标状态: ${String(next)}`)
        }
        if (!this.canTransition(next)) {
            throw new ZxFormError('INVALID_STATE_TRANSITION', `非法状态迁移: ${this._state} -> ${next}`)
        }
        this._state = next
        this.history.push(next)
        return next
    }

    /** 仅当迁移合法时执行，供批量 setValue 等路径使用 */
    tryTransition(next: FormLifecycleState): boolean {
        if (!this.canTransition(next)) return false
        this._state = next
        this.history.push(next)
        return true
    }

    getHistory(): FormLifecycleState[] {
        return [...this.history]
    }

    reset(state: FormLifecycleState = 'draft'): void {
        if (!FORM_LIFECYCLE_STATES.includes(state)) {
            throw new ZxFormError('INVALID_STATE_TRANSITION', `未知表单状态: ${String(state)}`)
        }
        this._state = state
        this.history.length = 0
        this.history.push(state)
    }
}
