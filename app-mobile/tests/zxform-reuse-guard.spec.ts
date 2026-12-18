/**
 * R5 返工反测：ZXForm 通用渲染层复用与“不得再每页复制表单渲染/SCSS”
 *
 * 1. 商品详情渲染必须经过通用层（ZxFormSection → ZxFormField / ZxFormUnitChain），
 *    通用层改动（渲染或样式）因此必然作用于商品详情。
 * 2. 检测到页面私有字段模板（hasField/hasSection 逐字段手写）或大批量页面专属
 *    表单 SCSS 时必须判红——上面有负向样例自证检测器不是恒绿摆设。
 */
import { describe, it, expect } from 'vitest'
import { existsSync, readFileSync, readdirSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

const APP_MOBILE_DIR = fileURLToPath(new URL('..', import.meta.url))
const read = (rel: string): string => readFileSync(join(APP_MOBILE_DIR, rel), 'utf8')

/** 页面私有字段模板检测：逐字段手写 hasField/hasSection 渲染器即命中 */
function findPrivateFieldTemplate(text: string): string[] {
    const hits: string[] = []
    for (const re of [/hasField\(/g, /hasSection\(/g, /v-if="hasField/g, /v-if="hasSection/g]) {
        const m = text.match(re)
        if (m) hits.push(...m.map((x) => `${re.source}×${m.length}`))
    }
    return hits
}

/** 大批量页面专属表单 SCSS 检测：超过阈值判红 */
const MAX_PAGE_SCSS_LINES = 40
function detectLargePageFormScss(text: string): number {
    return text.split(/\r?\n/).length
}

const DETAIL_COMPONENT = 'src/pages/products/components/ZxProductArchiveDetail.vue'
const SECTION_COMPONENT = 'src/zxform/renderer/ZxFormSection.vue'
const FIELD_COMPONENT = 'src/zxform/renderer/ZxFormField.vue'
const UNIT_COMPONENT = 'src/zxform/renderer/ZxFormUnitChain.vue'
const SHARED_SCSS = 'src/zxform/renderer/zxform-archive-fields.scss'

describe('R5 反测：通用 ZXForm 渲染层复用（通用组件/样式改动商品详情跟随）', () => {
    it('商品详情经通用层渲染：只在页面薄壳里循环模板分区，字段由 ZxFormSection→ZxFormField/ZxFormUnitChain 渲染', () => {
        const detail = read(DETAIL_COMPONENT)
        const section = read(SECTION_COMPONENT)
        // 页面导入并渲染通用分区组件
        expect(detail).toContain("import ZxFormSection from '@/zxform/renderer/ZxFormSection.vue'")
        expect(detail).toContain('<ZxFormSection')
        expect(detail).toContain('v-for="section in view.sections"')
        // 通用分区组件导入通用字段组件与通用单位链组件
        expect(section).toContain("import ZxFormField from './ZxFormField.vue'")
        expect(section).toContain("import ZxFormUnitChain from './ZxFormUnitChain.vue'")
        expect(section).toContain('<ZxFormField')
        expect(section).toContain('<ZxFormUnitChain')
        // 通用字段组件承载富变体（模板 type 驱动）
        const field = read(FIELD_COMPONENT)
        expect(field).toContain('RICH_TYPES')
        expect(field).toContain("field.type === 'priceMatrix'")
        expect(field).toContain("field.type === 'chips'")
        // 通用单位链承载富单位链变体
        expect(read(UNIT_COMPONENT)).toContain('zxf-units--rich')
        // 模板把字段类型交给通用层（而非页面逐字段模板）
        const template = read('src/zxform/templates/product-archive.ts')
        expect(template).toContain("type: 'priceMatrix'")
        expect(template).toContain("type: 'unitChain'")
        expect(template).toContain("type: 'selectCustom'")
        expect(template).toContain("type: 'scanInput'")
    })

    it('页面专属表单 SCSS 已迁移到通用层：通用 SCSS 由 ZxFormSection 导入，页面仅保留最小布局覆盖', () => {
        const section = read(SECTION_COMPONENT)
        expect(section).toContain("@import './zxform-archive-fields.scss'")
        const shared = read(SHARED_SCSS)
        // 通用层用 .zxf-fields 命名空间承载全部字段样式
        expect(shared).toContain('.zxf-fields')
        for (const cls of ['.pd-group', '.f-row', '.rt-row', '.ptable', '.chip']) {
            expect(shared, `通用样式缺少 ${cls}`).toContain(cls)
        }
        // 原 1447 行页面专属 SCSS 必须删除
        expect(existsSync(join(APP_MOBILE_DIR, 'src/pages/products/components/product-detail.scss'))).toBe(false)
        // 页面薄壳的 <style> 只能是小的布局/宿主变量覆盖
        const detail = read(DETAIL_COMPONENT)
        const styleMatch = detail.match(/<style[^>]*>([\s\S]*?)<\/style>/)
        const styleBody = styleMatch ? styleMatch[1] : ''
        expect(detectLargePageFormScss(styleBody)).toBeLessThanOrEqual(MAX_PAGE_SCSS_LINES)
        expect(styleBody).not.toContain('@import')
        // 详情根必须挂 .zxf-fields 命名空间，通用样式才真正作用于该页面
        expect(detail).toContain('class="zx-product-archive-detail zxf-fields"')
    })

    it('页面不得再出现逐字段手写渲染器（负向注入自证检测器会红）', () => {
        const detail = read(DETAIL_COMPONENT)
        expect(findPrivateFieldTemplate(detail)).toEqual([])
        // 负向自证：把旧写法注入临时字符串，检测器必须命中并判红
        const injected = read(DETAIL_COMPONENT) + '\n<view v-if="hasField(\'spuName\')">x</view>\n'
        expect(findPrivateFieldTemplate(injected).length).toBeGreaterThan(0)
        // 页面不再引用已删除的页面专属 SCSS
        expect(detail).not.toContain('product-detail.scss')
        expect(detail).not.toContain('hasField(')
        expect(detail).not.toContain('hasSection(')
    })

    it('通用层每次新增字段变体都集中在一处：页面无逐字段标签，字段渲染集中在 ZxFormField', () => {
        const detail = read(DETAIL_COMPONENT)
        // 页面模板只保留三个平台弹层（单位库/扫码/分类），没有字段级 v-if
        expect(detail).not.toContain('v-if="editable && dropOpen')
        expect(detail).not.toContain('v-if="hasField')
        expect(detail).not.toContain('v-if="hasSection')
        // 字段类型分派集中在通用组件
        const field = read(FIELD_COMPONENT)
        for (const t of ['image', 'selectCustom', 'scanInput', 'chips', 'tags', 'priceMatrix', 'derived']) {
            expect(field, `ZxFormField 缺少变体 ${t}`).toContain(`'${t}'`)
        }
        // 扫描条件编译不得进入通用渲染层（平台能力保留在页面）
        for (const rel of [SECTION_COMPONENT, FIELD_COMPONENT, UNIT_COMPONENT, SHARED_SCSS]) {
            expect(read(rel), `通用层不得含 #ifdef H5: ${rel}`).not.toContain('#ifdef H5')
        }
    })

    it('通用样式零硬编码颜色/时长（改一处样式其他表单一起变化的前提）', () => {
        const shared = read(SHARED_SCSS)
        expect(shared.match(/#[0-9a-fA-F]{3,8}\b/g) || []).toEqual([])
        expect(shared.match(/\b\d+(?:\.\d+)?m?s\b/g) || []).toEqual([])
        // 长动画时长由宿主自定义属性提供
        expect(read(DETAIL_COMPONENT)).toContain('--zx-archive-breath')
        expect(read(DETAIL_COMPONENT)).toContain('--zx-archive-scanline')
        // 通用渲染目录文件清单仅保留既有组件（无新增页面专属组件混入）
        const vueFiles = readdirSync(join(APP_MOBILE_DIR, 'src/zxform/renderer')).filter((n) => n.endsWith('.vue')).sort()
        expect(vueFiles).toEqual([
            'ZxFormField.vue',
            'ZxFormHost.vue',
            'ZxFormLineItems.vue',
            'ZxFormSection.vue',
            'ZxFormStateBanner.vue',
            'ZxFormSummary.vue',
            'ZxFormUnitChain.vue',
            'ZxVirtualList.vue',
        ])
    })
})
