import { get, post, put, del } from '../request'

/** 岗位信息（对齐 /api/admin/system/roles） */
export interface RoleInfo {
  id: number
  name: string
  code: string
  remark?: string
  status?: number
  userCount?: number
  permissions?: string[]
  dataScope?: string
  createdAt?: string
  updatedAt?: string
}

/** 岗位表单 */
export interface RoleForm {
  id?: number
  name: string
  code: string
  remark?: string
  status?: number
  permissions?: string[]
  dataScope?: string
}

/** 权限节点 */
export interface PermissionNode {
  id: string
  name: string
  type?: string
  locked?: boolean
  children?: PermissionNode[]
}

function parsePermissions(raw: unknown): string[] | undefined {
  if (Array.isArray(raw)) return raw.map(String)
  if (typeof raw === 'string') {
    try {
      const parsed = JSON.parse(raw)
      if (Array.isArray(parsed)) return parsed.map(String)
    } catch {
      return undefined
    }
  }
  return undefined
}

function normalizeStatus(raw: unknown): number {
  if (raw === 1 || raw === '1' || raw === 'ACTIVE') return 1
  if (raw === 0 || raw === '0' || raw === 'DISABLED') return 0
  return 1
}

function mapRole(r: any): RoleInfo {
  return {
    id: Number(r?.id ?? 0),
    name: String(r?.name ?? r?.roleName ?? r?.role_name ?? ''),
    code: String(r?.code ?? r?.roleCode ?? r?.role_code ?? ''),
    remark: r?.remark ?? r?.description ?? '',
    status: normalizeStatus(r?.status),
    userCount: r?.userCount != null ? Number(r.userCount) : undefined,
    permissions: parsePermissions(r?.permissions),
    dataScope: String(r?.dataScope ?? r?.data_scope ?? 'SELF'),
    createdAt: r?.createdAt ?? r?.created_at,
    updatedAt: r?.updatedAt ?? r?.updated_at,
  }
}

function createPayload(data: RoleForm): Record<string, unknown> {
  return {
    roleName: data.name,
    roleCode: data.code,
    description: data.remark ?? '',
    permissions: data.permissions ?? [],
    dataScope: data.dataScope ?? 'SELF',
  }
}

function updatePayload(data: RoleForm): Record<string, unknown> {
  const body: Record<string, unknown> = {}
  if (data.name !== undefined) body.roleName = data.name
  if (data.remark !== undefined) body.description = data.remark
  if (data.permissions !== undefined) body.permissions = data.permissions
  if (data.dataScope !== undefined) body.dataScope = data.dataScope
  if (data.status !== undefined) body.status = data.status === 1 ? 'ACTIVE' : 'DISABLED'
  return body
}

const rolesApi = {
  /** 岗位列表（后端一次返回全部岗位，keyword 由页面本地过滤） */
  async list(params?: { page?: number; pageSize?: number; keyword?: string }): Promise<{ list: RoleInfo[]; total: number }> {
    const res: any = await get('/admin/system/roles', params)
    const raw = res?.result ?? res
    const rows: any[] = Array.isArray(raw) ? raw : (raw?.list ?? raw?.records ?? [])
    return { list: rows.map(mapRole), total: rows.length }
  },

  /** 岗位详情（含权限） */
  async detail(id: number): Promise<RoleInfo> {
    const res: any = await get(`/admin/system/roles/${id}`)
    const raw = res?.result ?? res
    return mapRole(raw?.role ?? raw ?? {})
  },

  /** 新建岗位 */
  async create(data: RoleForm): Promise<any> {
    return post('/admin/system/roles', createPayload(data))
  },

  /** 更新岗位（含权限配置） */
  async update(id: number, data: RoleForm): Promise<any> {
    return put(`/admin/system/roles/${id}`, updatePayload(data))
  },

  /** 启用/停用岗位 */
  async setStatus(id: number, status: 'ACTIVE' | 'DISABLED'): Promise<any> {
    return put(`/admin/system/roles/${id}`, { status })
  },

  /** 删除岗位 */
  async remove(id: number): Promise<any> {
    return del(`/admin/system/roles/${id}`)
  },

  /** 用户岗位列表 */
  async userRoles(userId: number): Promise<RoleInfo[]> {
    const res: any = await get(`/admin/system/roles/users/${userId}/roles`)
    const raw = res?.result ?? res
    const rows: any[] = raw?.list ?? raw ?? (Array.isArray(raw) ? raw : [])
    return rows.map(mapRole)
  },

  /** 设置用户岗位 */
  async setUserRoles(userId: number, roleIds: number[]): Promise<any> {
    return put(`/admin/system/roles/users/${userId}/roles`, { roleIds })
  },
}

export { rolesApi }
