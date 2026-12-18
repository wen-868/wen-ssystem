/**
 * ZXForm 虚拟列表窗口计算（纯函数）
 * 1 万条记录只渲染当前视口 +/- overscan 的少量行，不为每条记录生成完整模板结构。
 */
export interface VirtualWindowInput {
    total: number
    itemHeight: number
    viewportHeight: number
    scrollTop: number
    overscan?: number
}

export interface VirtualWindow {
    /** 起始下标（含） */
    startIndex: number
    /** 结束下标（不含） */
    endIndex: number
    /** 已渲染行数 */
    visibleCount: number
    /** 顶部占位偏移 */
    offsetTop: number
    /** 列表总高度 */
    totalHeight: number
}

export function computeVirtualWindow(input: VirtualWindowInput): VirtualWindow {
    const total = Math.max(0, Math.floor(Number(input?.total) || 0))
    const itemHeight = Number(input?.itemHeight) > 0 ? Number(input.itemHeight) : 1
    const viewportHeight = Number(input?.viewportHeight) > 0 ? Number(input.viewportHeight) : 1
    const overscan = Math.max(0, Math.floor(Number(input?.overscan ?? 0) || 0))
    const totalHeight = total * itemHeight
    if (total === 0) {
        return { startIndex: 0, endIndex: 0, visibleCount: 0, offsetTop: 0, totalHeight: 0 }
    }
    const maxScroll = Math.max(0, totalHeight - viewportHeight)
    const rawScroll = Number(input?.scrollTop) || 0
    const scrollTop = Math.min(Math.max(0, rawScroll), maxScroll)
    const firstVisible = Math.floor(scrollTop / itemHeight)
    const visibleRows = Math.ceil(viewportHeight / itemHeight)
    const startIndex = Math.max(0, firstVisible - overscan)
    const endIndex = Math.min(total, firstVisible + visibleRows + overscan + 1)
    return {
        startIndex,
        endIndex,
        visibleCount: Math.max(0, endIndex - startIndex),
        offsetTop: startIndex * itemHeight,
        totalHeight,
    }
}
