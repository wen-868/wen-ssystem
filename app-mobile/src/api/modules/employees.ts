import { get, post, put } from '../request'

export interface Employee {
  id: number
  name: string
  username?: string
  phone: string
  roleName?: string
  roleCodes?: string
  roleIds?: string
  positionId?: number | null
  positionName?: string
  departmentName?: string
  storeId?: number | null
  storeName?: string
  hireDate?: string
  createdAt?: string
  status: 'active' | 'inactive'
  statusLabel?: string
}

export interface EmployeeCreateInput {
  username: string
  realName: string
  mobile?: string
  roleId?: number
  storeId?: number
  positionId?: number
  password?: string
  status?: number
}

export interface EmployeeUpdateInput {
  username?: string
  realName?: string
  mobile?: string
  roleId?: number | null
  storeId?: number
  positionId?: number | null
  status?: number
}

export interface EmployeeListParams {
  keyword?: string
  status?: string
  page?: number
  pageSize?: number
}

export interface PositionInfo {
  id: number
  positionName: string
  positionCode?: string | null
}

export const positionsApi = {
  async listAll(): Promise<PositionInfo[]> {
    const res: any = await get('/admin/positions/all')
    const raw = res?.result ?? res
    const rows: any[] = Array.isArray(raw) ? raw : (raw?.records ?? raw?.list ?? [])
    return rows.map((row: any) => ({
      id: Number(row.id),
      positionName: String(row.positionName ?? row.position_name ?? ''),
      positionCode: row.positionCode ?? row.position_code ?? null,
    }))
  },
}

const employeeApi = {
  async getEmployees(params?: EmployeeListParams): Promise<{ records: Employee[]; total: number }> {
    // R94-03：原 /admin/staff/list 不存在，改为 /admin/staff（admin-staff.routes.ts）
    const res: any = await get('/admin/staff', params)
    const raw = res?.result ?? res
    const rows: any[] = raw?.records ?? raw?.list ?? (Array.isArray(raw) ? raw : [])
    return {
      records: rows.map((r: any) => ({
        id: r.staffId ?? r.id,
        name: r.realName ?? r.real_name ?? r.name ?? '',
        username: r.username ?? '',
        phone: r.phone ?? r.mobile ?? '',
        roleName: r.roleName ?? r.role_name,
        roleCodes: r.roleCodes ?? r.role_codes,
        roleIds: r.roleIds ?? r.role_ids,
        positionId: r.positionId ?? r.position_id ?? null,
        positionName: r.positionName ?? r.position_name ?? '',
        departmentName: r.departmentName ?? r.department_name ?? '',
        storeId: r.storeId ?? r.store_id ?? null,
        storeName: r.storeName ?? r.store_name,
        hireDate: r.hireDate ?? r.hire_date,
        createdAt: r.createdAt ?? r.created_at,
        status: r.status === 0 || r.status === 'INACTIVE' ? 'inactive' : 'active',
      })),
      total: raw?.total ?? rows.length
    }
  },

  async addEmployee(data: EmployeeCreateInput): Promise<any> {
    const res: any = await post('/admin/staff', data)
    return res?.result ?? res
  },

  async updateEmployee(id: number, data: EmployeeUpdateInput): Promise<Employee> {
    const res: any = await put(`/admin/staff/${id}`, data)
    return res
  },

  async toggleStatus(id: number, status: 'active' | 'inactive'): Promise<void> {
    // 禁用走 PUT /admin/staff/:id/disable；启用走 POST /admin/staff/:id/restore
    if (status === 'inactive') {
      await put(`/admin/staff/${id}/disable`, { status })
    } else {
      await post(`/admin/staff/${id}/restore`)
    }
  }
}

export { employeeApi }
