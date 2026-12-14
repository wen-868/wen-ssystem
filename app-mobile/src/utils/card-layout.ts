/**
 * 全局卡片排列 · 本机设置
 *
 * 主页面卡片长按后可拖动排序；顺序只保存在本机，
 * 不改变业务数据、接口与权限。
 */

export type CardLayoutPage = 'home' | 'functions'

export interface CardLayoutItem {
  key: string
}

export type CardLayoutState = Record<CardLayoutPage, CardLayoutItem[]>

export const CARD_LAYOUT_STORAGE_KEY = 'global_card_layout_v1'

const DEFAULT_KEYS: Record<CardLayoutPage, string[]> = {
  home: ['data', 'progress', 'todos', 'chart'],
  functions: ['quick', 'hot', 'tools', 'groups'],
}

export function createDefaultCardLayout(): CardLayoutState {
  return {
    home: DEFAULT_KEYS.home.map((key) => ({ key })),
    functions: DEFAULT_KEYS.functions.map((key) => ({ key })),
  }
}

function normalizePage(page: CardLayoutPage, raw: unknown): CardLayoutItem[] {
  const keys = DEFAULT_KEYS[page]
  const rows = Array.isArray(raw) ? raw : []
  const byKey = new Map<string, CardLayoutItem>()
  for (const row of rows) {
    if (!row || typeof row !== 'object') continue
    const item = row as Partial<CardLayoutItem>
    if (!item.key || !keys.includes(item.key)) continue
    byKey.set(item.key, { key: item.key })
  }
  const ordered = rows
    .map((row: any) => byKey.get(row?.key))
    .filter((item: CardLayoutItem | undefined): item is CardLayoutItem => !!item)
  // 新增卡片版本时按默认位置补齐，避免升级后卡片消失或跑到末尾
  for (let i = 0; i < keys.length; i++) {
    const key = keys[i]
    if (!ordered.some((row) => row.key === key)) ordered.splice(Math.min(i, ordered.length), 0, { key })
  }
  return ordered
}

export function loadCardLayout(): CardLayoutState {
  const defaults = createDefaultCardLayout()
  try {
    const raw = uni.getStorageSync(CARD_LAYOUT_STORAGE_KEY)
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return defaults
    const source = raw as Partial<CardLayoutState>
    return {
      home: normalizePage('home', source.home),
      functions: normalizePage('functions', source.functions),
    }
  } catch {
    return defaults
  }
}

export function saveCardLayout(state: CardLayoutState): void {
  try {
    uni.setStorageSync(CARD_LAYOUT_STORAGE_KEY, state)
  } catch {
    // 本机偏好保存失败不阻断拖动
  }
}

export function cardOrder(state: CardLayoutState, page: CardLayoutPage, key: string): number {
  const index = state[page].findIndex((item) => item.key === key)
  return index < 0 ? 999 : index
}
