/**
 * ZXForm 渲染层单测：虚拟列表窗口（1 万条只渲染少量行）+ 原生组件静态约束
 */
import { describe, it, expect } from 'vitest'
import { readFileSync, readdirSync, statSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { computeVirtualWindow } from '../src/zxform/renderer/virtual-list'
import { buildFormView } from '../src/zxform/renderer/view'
import {
    createFixtureModel,
    createFixtureRecordValues,
    FormModel,
    ZXFORM_FIXTURE_DEFINITION,
} from '../src/zxform/core/index'

const APP_MOBILE_DIR = fileURLToPath(new URL('..', import.meta.url))
const RENDERER_DIR = join(APP_MOBILE_DIR, 'src/zxform/renderer')

function readRenderer(name: string): string {
    return readFileSync(join(RENDERER_DIR, name), 'utf8')
}

function listSourceFiles(dir: string): string[] {
    const out: string[] = []
    const walk = (current: string): void => {
        for (const name of readdirSync(current)) {
            const full = join(current, name)
            if (statSync(full).isDirectory()) walk(full)
            else if (/\.(ts|vue|scss)$/.test(name)) out.push(full)
        }
    }
    walk(dir)
    return out
}

describe('虚拟列表窗口计算：1 万条数据只渲染视口附近的行', () => {
    const config = { total: 10000, itemHeight: 72, viewportHeight: 480, overscan: 4 }

    it('顶部窗口：渲染 12 行而非 10000 行，总高度正确', () => {
        const win = computeVirtualWindow({ ...config, scrollTop: 0 })
        expect(win.startIndex).toBe(0)
        expect(win.endIndex).toBe(12)
        expect(win.visibleCount).toBe(12)
        expect(win.visibleCount).toBeLessThan(20)
        expect(win.offsetTop).toBe(0)
        expect(win.totalHeight).toBe(720000)
    })

    it('中部滚动：窗口跟随且带 overscan 上下缓冲', () => {
        const win = computeVirtualWindow({ ...config, scrollTop: 72 * 100 })
        expect(win.startIndex).toBe(96)
        expect(win.endIndex).toBe(112)
        expect(win.visibleCount).toBe(16)
        expect(win.offsetTop).toBe(96 * 72)
    })

    it('滚动到底部：末尾精确收口，不越界，渲染行数仍很少', () => {
        const win = computeVirtualWindow({ ...config, scrollTop: 99999999 })
        expect(win.endIndex).toBe(10000)
        expect(win.startIndex).toBeGreaterThan(9800)
        expect(win.visibleCount).toBeLessThan(20)
        expect(win.totalHeight).toBe(720000)
        // 实际只对 10000 条数据切片出可见窗口
        const records = createFixtureRecordValues(10000)
        expect(records).toHaveLength(10000)
        const rendered = records.slice(win.startIndex, win.endIndex)
        expect(rendered).toHaveLength(win.visibleCount)
        expect(rendered.length).toBeLessThan(20)
    })

    it('空数据 / 非法参数 / 无 overscan 边界', () => {
        expect(computeVirtualWindow({ total: 0, itemHeight: 72, viewportHeight: 480, scrollTop: 0 })).toEqual({
            startIndex: 0,
            endIndex: 0,
            visibleCount: 0,
            offsetTop: 0,
            totalHeight: 0,
        })
        const noOverscan = computeVirtualWindow({ total: 100, itemHeight: 50, viewportHeight: 200, scrollTop: 0, overscan: 0 })
        expect(noOverscan.visibleCount).toBeLessThanOrEqual(6)
        const negative = computeVirtualWindow({ total: 100, itemHeight: 50, viewportHeight: 200, scrollTop: -100, overscan: 0 })
        expect(negative.startIndex).toBe(0)
        expect(negative.offsetTop).toBe(0)
        // 小于视口的列表全部渲染
        const small = computeVirtualWindow({ total: 3, itemHeight: 50, viewportHeight: 480, scrollTop: 0, overscan: 2 })
        expect(small.startIndex).toBe(0)
        expect(small.endIndex).toBe(3)
        expect(small.visibleCount).toBe(3)
    })
})

describe('渲染层静态约束：原生组件 / 无 web-view / 无 localStorage / 主题令牌', () => {
    const vueFiles = readdirSync(RENDERER_DIR).filter((name) => name.endsWith('.vue'))

    it('统一原生壳层组件齐全且使用 uni 原生标签', () => {
        expect(vueFiles.sort()).toEqual([
            'ZxFormField.vue',
            'ZxFormHost.vue',
            'ZxFormLineItems.vue',
            'ZxFormSection.vue',
            'ZxFormStateBanner.vue',
            'ZxFormSummary.vue',
            'ZxFormUnitChain.vue',
            'ZxVirtualList.vue',
        ])
        const host = readRenderer('ZxFormHost.vue')
        expect(host).toContain('<view')
        expect(host).toContain('<scroll-view')
        expect(host).toContain('<ZxFormStateBanner')
        expect(host).toContain('<ZxFormSection')
        expect(host).toContain('<ZxFormSummary')
        expect(readRenderer('ZxFormField.vue')).toContain('<input')
        expect(readRenderer('ZxFormField.vue')).toContain('<switch')
        expect(readRenderer('ZxFormField.vue')).toContain('<picker')
        expect(readRenderer('ZxFormField.vue')).toContain('<textarea')
        expect(readRenderer('ZxVirtualList.vue')).toContain('<scroll-view')
        expect(readRenderer('ZxFormStateBanner.vue')).toContain('<view')
    })

    it('渲染层不允许 web-view/iframe，也不允许 localStorage/uni.setStorageSync 业务库', () => {
        for (const name of vueFiles) {
            const text = readRenderer(name)
            expect(text).not.toMatch(/<web-view\b/i)
            expect(text).not.toMatch(/<iframe\b/i)
            expect(text).not.toMatch(/\bv-html\b/)
            expect(text).not.toMatch(/localStorage\s*\./)
            expect(text).not.toMatch(/uni\.setStorageSync\s*\(/)
            expect(text).not.toMatch(/element-plus|uview|ant-design/i)
            expect(text).toContain('<template>')
            expect(text).toContain('<script setup lang="ts">')
        }
    })

    it('单位链组件按记录动态数据渲染，不写死瓶/箱/件等固定单位枚举', () => {
        const chain = readRenderer('ZxFormUnitChain.vue')
        expect(chain).toContain('v-for="(unit, index) in units"')
        expect(chain).toContain('placeholder="单位名"')
        expect(chain).toContain('placeholder="因子"')
        expect(chain).toContain('设为主单位')
        expect(chain).toContain("emit('update'")
        expect(chain).toContain('单位因子必须为正数')
        expect(chain).not.toContain('瓶')
        expect(chain).not.toContain('箱')
        expect(chain).not.toMatch(/'件'|"件"/)
    })

    it('明细行组件逐行渲染、不按 SKU 合并、保留 0 元赠送标签', () => {
        const lines = readRenderer('ZxFormLineItems.vue')
        expect(lines).toContain('v-for="(row, index) in rows"')
        expect(lines).toContain(":key=\"row.id\"")
        expect(lines).toContain('0 元赠送')
        expect(lines).toContain("emit('add')")
        expect(lines).toContain("emit('remove', id)")
        expect(lines).toContain("emit('update'")
        expect(lines).not.toMatch(/\.reduce\(|groupBy|mergeRows|uniqBy/)
        const section = readRenderer('ZxFormSection.vue')
        expect(section).toContain(':rows="rowsByField?.[field.key] || []"')
        expect(section).toContain("emit('row-add', field.key)")
        expect(section).toContain("emit('row-remove', field.key, $event)")
    })

    it('虚拟列表只渲染窗口切片，不对 1 万条全量 v-for', () => {
        const virtual = readRenderer('ZxVirtualList.vue')
        expect(virtual).toContain('computeVirtualWindow')
        expect(virtual).toContain('props.items.slice(win.value.startIndex, win.value.endIndex)')
        expect(virtual).toContain('v-for="(item, i) in visibleItems"')
        expect(virtual).toContain('win.totalHeight')
        expect(virtual).toContain('win.offsetTop')
        const template = virtual.slice(0, virtual.indexOf('<script'))
        expect(template).not.toMatch(/v-for="[^"]*in items"/)
        expect(template).not.toMatch(/v-for="[^"]*in props\.items"/)
    })

    it('状态条展示离线/待同步/冲突/失败与重试；壳层汇总接入计算插件', () => {
        const banner = readRenderer('ZxFormStateBanner.vue')
        for (const label of ['草稿', '编辑中', '校验中', '待提交', '提交中', '已同步', '提交失败', '存在冲突']) {
            expect(banner).toContain(label)
        }
        expect(banner).toContain('加载中')
        expect(banner).toContain('离线中，数据保存在本地')
        expect(banner).toContain("emit('retry')")
        const summary = readRenderer('ZxFormSummary.vue')
        expect(summary).toContain('describeBaseQuantity')
        expect(summary).toContain('商品金额')
        expect(summary).toContain('基准数量')
        expect(summary).toContain('数量拆解')
        const host = readRenderer('ZxFormHost.vue')
        expect(host).toContain('buildFormView')
        expect(host).toContain('props.model.validate()')
    })

    it('新增源码零硬编码颜色/时长（不抬高主题硬编码基线）且不含 #ifdef H5 降级', () => {
        const hex = /#[0-9a-fA-F]{3,8}\b/g
        const duration = /\b\d+(?:\.\d+)?m?s\b/g
        const files = [
            ...listSourceFiles(join(APP_MOBILE_DIR, 'src/zxform')),
            ...listSourceFiles(join(APP_MOBILE_DIR, 'src/offline')),
        ]
        expect(files.length).toBeGreaterThan(20)
        for (const file of files) {
            const text = readFileSync(file, 'utf8')
            expect(text.match(hex) || [], `硬编码颜色: ${file}`).toEqual([])
            expect(text.match(duration) || [], `硬编码时长: ${file}`).toEqual([])
            expect(text).not.toMatch(/<web-view\b/i)
            expect(text).not.toMatch(/localStorage\s*\./)
            expect(text).not.toMatch(/uni\.setStorageSync\s*\(/)
            expect(text).not.toContain('#ifdef H5')
        }
    })
})

describe('一份模板 + 1 万条记录：视图只构建当前记录，不复制模板', () => {
    it('万条记录共享同一模板定义；单条记录视图独立；虚拟列表只切片渲染', () => {
        const valuesList = createFixtureRecordValues(10000)
        expect(valuesList).toHaveLength(10000)
        const definition = ZXFORM_FIXTURE_DEFINITION
        const first = new FormModel({ definition, tenantId: 'tenant-1', localId: 'r-1', values: valuesList[0] as Record<string, unknown> })
        const second = new FormModel({ definition, tenantId: 'tenant-1', localId: 'r-2', values: valuesList[1] as Record<string, unknown> })
        expect(first.definition).toBe(definition)
        expect(second.definition).toBe(definition)
        expect(definition.sections.length).toBe(3)
        const viewFirst = buildFormView(first)
        expect(viewFirst.rowsByField.items).toHaveLength(1)
        expect(viewFirst.summary.lineCount).toBe(1)
        // 第 1 条记录是 3 的倍数 → 特例；第 2 条是普通
        expect(first.getValue('kind')).toBe('special')
        expect(second.getValue('kind')).toBe('normal')
        first.setValue('name', '只改第 1 条')
        expect(second.getValue('name')).toBe('夹具记录-2')
        expect(definition.sections[0].fields[0].label).toBe('名称')

        const win = computeVirtualWindow({ total: valuesList.length, itemHeight: 96, viewportHeight: 640, scrollTop: 96 * 5000, overscan: 6 })
        expect(win.visibleCount).toBeLessThan(24)
        expect(win.endIndex - win.startIndex).toBe(win.visibleCount)
        const slice = valuesList.slice(win.startIndex, win.endIndex)
        expect(slice).toHaveLength(win.visibleCount)
        expect(win.startIndex).toBeGreaterThan(4900)
    })

    it('视图构建不修改模板定义（深比较）', () => {
        const before = JSON.stringify(ZXFORM_FIXTURE_DEFINITION)
        const model = createFixtureModel({ items: [{ skuId: 1, inputUnit: '支', inputQty: 2, unitPrice: 1 }] })
        buildFormView(model)
        model.addRow('items', { skuId: 2, inputUnit: '提', inputQty: 1, unitPrice: 5 })
        buildFormView(model)
        expect(JSON.stringify(ZXFORM_FIXTURE_DEFINITION)).toBe(before)
    })
})
