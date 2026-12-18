/**
 * ZXForm 离线层 · H5 仅开发预览适配
 *
 * 明确标记 previewOnly=true：不持久化、不执行 SQL、不写 localStorage。
 * H5 预览只能用于渲染器/表单模型的界面预览，不能作为离线验收依据。
 */
import { LocalDbError, type LocalDatabase, type LocalExecuteResult, type SqlValue } from './types'

export const H5_PREVIEW_NOTE = 'H5 仅开发预览：不提供本地 SQLite 业务库持久化，不得作为离线验收依据'

export class H5PreviewDriver implements LocalDatabase {
    readonly name: string
    readonly driver = 'h5-preview' as const
    readonly previewOnly = true
    private opened = false

    constructor(name = 'zxform_preview') {
        this.name = name
    }

    async open(): Promise<void> {
        this.opened = true
    }

    async close(): Promise<void> {
        this.opened = false
    }

    async execute(_sql: string, _params?: SqlValue[]): Promise<LocalExecuteResult> {
        throw new LocalDbError('PREVIEW_ONLY', `${H5_PREVIEW_NOTE}；请使用 APP-PLUS 真实 SQLite 驱动`)
    }

    async query<T = Record<string, unknown>>(_sql: string, _params?: SqlValue[]): Promise<T[]> {
        throw new LocalDbError('PREVIEW_ONLY', `${H5_PREVIEW_NOTE}；请使用 APP-PLUS 真实 SQLite 驱动`)
    }

    async transaction<T>(_fn: (tx: LocalDatabase) => Promise<T>): Promise<T> {
        throw new LocalDbError('PREVIEW_ONLY', `${H5_PREVIEW_NOTE}；请使用 APP-PLUS 真实 SQLite 驱动`)
    }

    isOpen(): boolean {
        return this.opened
    }
}

export function createH5PreviewDriver(name?: string): H5PreviewDriver {
    return new H5PreviewDriver(name)
}
