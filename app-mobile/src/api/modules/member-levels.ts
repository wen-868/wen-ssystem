import { get, post, put, del } from '../request'

export interface MemberLevel {
  id: number
  /**
   * 兼容旧调用：等于 levelName
   * 注意：创建/更新请使用 MemberLevelPayload.levelName
   */
  name: string
  levelName?: string
  minPoints: number
  maxPoints: number
  discountRate: number
  benefits?: Record<string, unknown> | string | null
  /** 兼容旧展示：有 description 时展示，否则可由 benefits 解析 */
  description?: string
  sortOrder: number
  status: 'active' | 'disabled'
  statusText?: string
  createdAt?: string
  updatedAt?: string
}

export interface MemberLevelListParams {
  page?: number
  pageSize?: number
  keyword?: string
}

export interface MemberLevelListResult {
  list: MemberLevel[]
  total: number
  page: number
  pageSize: number
}

/** 后端创建/更新会员等级的入参（对齐 points.controller.ts） */
export interface MemberLevelPayload {
  levelName: string
  minPoints: number
  maxPoints: number
  discountRate: number
  benefits?: Record<string, unknown> | string
  status: 'active' | 'disabled'
}

const memberLevelApi = {
  async list(params?: MemberLevelListParams): Promise<MemberLevelListResult> {
    // R94-03：原 /admin/member/levels 不存在，改为 /admin/members/levels/config（points.routes.ts）
    const res: any = await get('/admin/members/levels/config', params)
    const raw = res?.result ?? res
    const rows: any[] = raw?.records ?? raw?.list ?? (Array.isArray(raw) ? raw : [])
    let list = rows.map(mapLevel)
    const keyword = (params?.keyword || '').trim().toLowerCase()
    if (keyword) {
      list = list.filter((item) =>
        String(item.levelName || item.name).toLowerCase().includes(keyword)
      )
    }
    return {
      list,
      total: keyword ? list.length : (raw?.total ?? rows.length),
      page: raw?.page ?? params?.page ?? 1,
      pageSize: raw?.pageSize ?? params?.pageSize ?? 20,
    }
  },

  async detail(id: number): Promise<MemberLevel> {
    // 后端仅提供列表接口，详情从列表按 id 本地查找（不编造数据）
    const res: any = await get('/admin/members/levels/config')
    const rows: any[] = res?.records ?? res?.list ?? (Array.isArray(res) ? res : [])
    const found = rows.find((r: any) => Number(r.id) === Number(id))
    return mapLevel(found ?? {})
  },

  async create(data: MemberLevelPayload): Promise<MemberLevel> {
    const res: any = await post('/admin/members/levels/config', data)
    return (res?.result ?? res) as MemberLevel
  },

  async update(id: number, data: MemberLevelPayload): Promise<MemberLevel> {
    const res: any = await put(`/admin/members/levels/config/${id}`, data)
    return (res?.result ?? res) as MemberLevel
  },

  async delete(id: number): Promise<void> {
    return del(`/admin/members/levels/config/${id}`)
  },

  async toggleStatus(id: number, status: string): Promise<void> {
    return put(`/admin/members/levels/config/${id}/status`, { status })
  }
}

function mapLevel(r: any): MemberLevel {
  const status = normalizeLevelStatus(r.status)
  const levelName = r.levelName ?? r.level_name ?? r.name ?? ''
  return {
    id: r.id,
    name: levelName,
    levelName,
    minPoints: Number(r.minPoints ?? r.min_points ?? 0),
    maxPoints: Number(r.maxPoints ?? r.max_points ?? 0),
    discountRate: Number(r.discountRate ?? r.discount_rate ?? r.discount ?? 0),
    benefits: r.benefits,
    description: r.description ?? r.remark,
    sortOrder: Number(r.sortOrder ?? r.sort_order ?? 0),
    status,
    statusText: status === 'active' ? '启用' : '停用',
    createdAt: r.createdAt ?? r.created_at,
    updatedAt: r.updatedAt ?? r.updated_at,
  }
}

function normalizeLevelStatus(status: any): MemberLevel['status'] {
  if (status === undefined || status === null || status === '') return 'active'
  if (status === 0 || status === '0' || status === false) return 'disabled'
  const v = String(status).toUpperCase()
  if (v === 'DISABLED' || v === 'INACTIVE' || v === 'OFF') return 'disabled'
  return 'active'
}

export { memberLevelApi }
