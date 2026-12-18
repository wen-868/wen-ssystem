/**
 * ZXForm 插件槽协议：连续扫码、打印、确认、单位关系链、明细行等以插件接入，不侵入核心。
 */
import { ZxFormError, type FormPlugin, type FormPluginContext } from './types'

/** 默认插件槽位（渲染/业务均可按此挂载） */
export const FORM_PLUGIN_SLOTS = ['scan', 'print', 'confirm', 'unitChain', 'lineItems', 'attachment'] as const

export type FormPluginSlot = (typeof FORM_PLUGIN_SLOTS)[number] | string

export class PluginRegistry {
    private readonly plugins = new Map<string, FormPlugin>()

    register(plugin: FormPlugin): void {
        if (!plugin || typeof plugin.id !== 'string' || plugin.id.trim() === '') {
            throw new ZxFormError('INVALID_TEMPLATE', '插件必须包含 id')
        }
        if (!Array.isArray(plugin.slots) || plugin.slots.length === 0) {
            throw new ZxFormError('INVALID_TEMPLATE', `插件 ${plugin.id} 必须声明 slots`)
        }
        if (this.plugins.has(plugin.id)) {
            throw new ZxFormError('TEMPLATE_CONFLICT', `插件 id 重复: ${plugin.id}`)
        }
        this.plugins.set(plugin.id, { ...plugin, slots: [...plugin.slots] })
    }

    has(id: string): boolean {
        return this.plugins.has(id)
    }

    list(): FormPlugin[] {
        return [...this.plugins.values()]
    }

    forSlot(slot: FormPluginSlot): FormPlugin[] {
        return this.list().filter((plugin) => plugin.slots.includes(slot))
    }

    /** 运行某槽位上的所有插件；无 run 的插件按声明式描述跳过执行但不报错 */
    run(slot: FormPluginSlot, ctx: Omit<FormPluginContext, 'slot'>): unknown[] {
        const results: unknown[] = []
        for (const plugin of this.forSlot(slot)) {
            if (typeof plugin.run === 'function') {
                results.push(plugin.run({ ...ctx, slot }))
            }
        }
        return results
    }
}

export function createPluginRegistry(): PluginRegistry {
    return new PluginRegistry()
}

/** 默认槽位描述（供文档/渲染器识别） */
export function describePluginSlots(): Array<{ slot: string; purpose: string }> {
    return [
        { slot: 'scan', purpose: '连续扫码录入（条码/追溯码）' },
        { slot: 'print', purpose: '单据打印输出' },
        { slot: 'confirm', purpose: '提交前风险/确认卡' },
        { slot: 'unitChain', purpose: '单位关系链展示与编辑' },
        { slot: 'lineItems', purpose: '明细行增删改与同一 SKU 多行' },
        { slot: 'attachment', purpose: '附件/凭证附件槽位' },
    ]
}
