import { get, post } from '../request'

import { purchaseApi } from './purchase'

// 销售报表类型定义
export interface SalesSummary {
  totalSales: number
  orderCount: number
  itemCount: number
  profit: number
  avgPrice: number
  customerCount: number
  salesGrowth: number
}

export interface SalesTrendItem {
  date: string
  amount: number
  orderCount: number
}

export interface CategorySales {
  id: number
  name: string
  amount: number
  percent: number
}

export interface CustomerLevelDistribution {
  level: string
  name: string
  count: number
  percent: number
}

export interface CustomerContributionItem {
  customerId: number
  customerName: string
  orderCount: number
  totalAmount: number
  receivedAmount: number
  unpaidAmount: number
  avgOrderAmount: number
}

export interface SalesRankItem {
  id: number
  name: string
  spec: string
  image: string
  salesAmount: number
  soldQty: number
}

// 库存报表类型定义
export interface InventorySummary {
  totalQty: number
  totalValue: number
  warningCount: number
}

export interface InventoryTrendItem {
  date: string
  qty: number
  value: number
}

export interface InventoryRankItem {
  id: number
  name: string
  spec: string
  qty: number
  value: number
}

export interface InventoryDetailItem {
  id: number
  type: 'in' | 'out'
  productName: string
  qty: number
  date: string
}

// 财务报表类型定义
export interface FinanceSummary {
  totalIncome: number
  totalExpense: number
  profit: number
  profitMargin: number
  cashFlow: number
}

export interface IncomeExpenseTrendItem {
  date: string
  income: number
  expense: number
  profit: number
}

export interface IncomeCategory {
  name: string
  amount: number
  percent: number
}

export interface ExpenseCategory {
  name: string
  amount: number
  percent: number
}

export interface CashFlowItem {
  id: number
  date: string
  type: 'income' | 'expense'
  amount: number
  description: string
}

export interface CashFlowDetailItem {
  id: number
  transactionType: string
  transactionDate: string
  amount: number
  balanceBefore: number
  balanceAfter: number
  relatedType: string
  relatedNo: string
  remark: string
  createdAt: string
}

function responseRows(res: any): any[] {
  const raw = res?.result ?? res
  return raw?.records ?? raw?.list ?? (Array.isArray(raw) ? raw : [])
}

// 报表导出结果（后端生成 CSV 文本或 Excel 数据，由前端触发下载/保存）
export interface ReportExportResult {
  format: 'csv' | 'excel'
  data: string | any[]
  columns: string[]
  rowCount: number
  message?: string
}

const reportsApi = {
  // 销售报表接口
  async getSalesSummary(params?: {
    startDate?: string
    endDate?: string
    storeId?: string
    salesmanId?: string
  }): Promise<SalesSummary> {
    // R94-03：原 /admin/reports/sales-summary 不存在；经营汇总真实接口为 /admin/reports/business-overview
    const res: any = await get('/admin/reports/business-overview', params)
    return {
      totalSales: Number(res?.todaySalesAmount ?? res?.monthSalesAmount ?? res?.yearSalesAmount ?? 0),
      orderCount: Number(res?.todayOrderCount ?? res?.monthOrderCount ?? res?.yearOrderCount ?? 0),
      itemCount: 0, // business-overview 未提供件数
      profit: 0, // business-overview 未提供利润
      avgPrice: Number(res?.avgOrderAmount ?? 0),
      customerCount: Number(res?.customerCount ?? res?.customer_count ?? 0),
      salesGrowth: Number(res?.salesGrowthRate ?? res?.sales_growth_rate ?? 0)
    }
  },

  async getSalesTrend(params?: {
    granularity?: 'day' | 'week' | 'month'
  }): Promise<SalesTrendItem[]> {
    const res: any = await get('/admin/reports/sales-trend', params)
    return (res?.list ?? res ?? []) as SalesTrendItem[]
  },

  async getCategorySales(_params?: {
    startDate?: string
    endDate?: string
  }): Promise<CustomerLevelDistribution[]> {
    // 等级配置只提供名称；客户人数从真实会员列表按当前等级聚合，不能把配置行伪装成分组统计。
    const [configRes, memberRes] = await Promise.all([
      get('/admin/members/levels/config'),
      get('/admin/members', { page: 1, pageSize: 1000 }),
    ])
    const configs = responseRows(configRes)
    const members = responseRows(memberRes)
    const counts = new Map<string, number>()
    for (const member of members) {
      const levelName = String(member.levelName ?? member.memberLevel ?? member.level_name ?? '').trim() || '未分级'
      counts.set(levelName, (counts.get(levelName) || 0) + 1)
    }
    const total = members.length
    const result: CustomerLevelDistribution[] = []
    const seen = new Set<string>()
    for (const [idx, config] of configs.entries()) {
      const name = String(config.levelName ?? config.name ?? '').trim() || `等级${idx + 1}`
      const level = String(config.levelCode ?? config.level ?? config.id ?? `level-${idx + 1}`)
      const count = counts.get(name) || 0
      seen.add(name)
      result.push({
        level,
        name,
        count,
        percent: total > 0 ? Number(((count / total) * 100).toFixed(1)) : 0,
      })
    }
    for (const [name, count] of counts.entries()) {
      if (seen.has(name)) continue
      result.push({
        level: 'other',
        name,
        count,
        percent: total > 0 ? Number(((count / total) * 100).toFixed(1)) : 0,
      })
    }
    return result
  },

  /** 客户消费贡献排行（真实销售单聚合） */
  async getCustomerContribution(params?: {
    startDate?: string
    endDate?: string
    page?: number
    pageSize?: number
  }): Promise<{ list: CustomerContributionItem[]; total: number }> {
    const res: any = await get('/admin/reports/customer-contribution', {
      dateStart: params?.startDate || undefined,
      dateEnd: params?.endDate || undefined,
      page: params?.page ?? 1,
      pageSize: params?.pageSize ?? 20,
    })
    const raw = res?.result ?? res
    const rows = raw?.records ?? raw?.list ?? (Array.isArray(raw) ? raw : [])
    return {
      list: rows.map((r: any, idx: number) => ({
        customerId: Number(r.customerId ?? r.customer_id ?? idx + 1),
        customerName: String(r.customerName ?? r.customer_name ?? '--'),
        orderCount: Number(r.orderCount ?? r.order_count ?? 0),
        totalAmount: Number(r.totalAmount ?? r.total_amount ?? 0),
        receivedAmount: Number(r.receivedAmount ?? r.received_amount ?? 0),
        unpaidAmount: Number(r.unpaidAmount ?? r.unpaid_amount ?? 0),
        avgOrderAmount: Number(r.avgOrderAmount ?? r.avg_order_amount ?? 0),
      })),
      total: Number(raw?.total ?? rows.length),
    }
  },

  async getSalesRank(params?: {
    startDate?: string
    endDate?: string
    limit?: number
  }): Promise<SalesRankItem[]> {
    // R94-03：原 /admin/reports/sales-rank 不存在；商品销售排行真实接口为 /admin/reports/sales-ranking（dimension=product）
    const res: any = await get('/admin/reports/sales-ranking', {
      dateStart: params?.startDate || undefined,
      dateEnd: params?.endDate || undefined,
      limit: params?.limit,
      dimension: 'product',
    })
    const rows: any[] = res?.list ?? res?.records ?? (Array.isArray(res) ? res : [])
    return rows.map((r: any) => ({
      id: r.id ?? r.skuId ?? r.productId,
      name: r.name ?? r.skuName ?? r.productName ?? '',
      spec: r.spec ?? r.specs ?? '',
      image: r.image ?? r.mainImage ?? '',
      salesAmount: Number(r.salesAmount ?? r.amount ?? r.totalAmount ?? 0),
      soldQty: Number(r.soldQty ?? r.quantity ?? r.qty ?? 0),
    }))
  },

  // 库存报表接口
  async getInventorySummary(params?: {
    startDate?: string
    endDate?: string
  }): Promise<InventorySummary> {
    // R94-03 结构对齐：/admin/reports/inventory-summary 返回库存行数组，聚合为汇总值
    const res: any = await get('/admin/reports/inventory-summary', params)
    const rows: any[] = res?.records ?? res?.list ?? (Array.isArray(res) ? res : [])
    return {
      totalQty: rows.reduce((s: number, r: any) => s + Number(r.availableQty ?? r.physicalQty ?? 0), 0),
      totalValue: rows.reduce((s: number, r: any) => s + Number(r.totalAmount ?? r.amount ?? 0), 0),
      warningCount: rows.filter((r: any) => Number(r.availableQty ?? 0) <= 0).length,
    }
  },

  async getInventoryTrend(params?: {
    startDate?: string
    endDate?: string
    period?: 'day' | 'week' | 'month'
  }): Promise<InventoryTrendItem[]> {
    // R94-03：原 /admin/reports/inventory-trend 不存在；库存成本趋势真实接口为 /admin/inventory/cost-trend
    const res: any = await get('/admin/inventory/cost-trend', params)
    const rows: any[] = res?.list ?? res?.records ?? (Array.isArray(res) ? res : [])
    return rows.map((r: any) => ({
      date: r.date ?? r.day ?? r.month ?? '',
      qty: Number(r.qty ?? r.quantity ?? r.stockQty ?? 0),
      value: Number(r.value ?? r.amount ?? r.costAmount ?? 0),
    }))
  },

  async getInventoryRank(params?: {
    limit?: number
  }): Promise<InventoryRankItem[]> {
    // R94-03：原 /admin/reports/inventory-rank 不存在；库存周转排行真实接口为 /admin/reports/inventory-turnover
    const res: any = await get('/admin/reports/inventory-turnover', params)
    const rows: any[] = res?.list ?? res?.records ?? (Array.isArray(res) ? res : [])
    return rows.map((r: any) => ({
      id: r.id ?? r.skuId ?? r.productId,
      name: r.name ?? r.skuName ?? r.productName ?? '',
      spec: r.spec ?? r.specs ?? '',
      qty: Number(r.qty ?? r.quantity ?? r.turnoverQty ?? 0),
      value: Number(r.value ?? r.amount ?? r.turnoverAmount ?? 0),
    }))
  },

  async getInventoryDetail(params?: {
    startDate?: string
    endDate?: string
    type?: 'in' | 'out' | 'all'
    page?: number
    pageSize?: number
  }): Promise<InventoryDetailItem[]> {
    // 出入库明细必须使用库存流水接口；库存账龄接口只返回存量账龄，不能冒充出入库方向。
    const res: any = await get('/admin/inventory-logs', {
      page: params?.page ?? 1,
      pageSize: params?.pageSize ?? 20,
    })
    const rows = responseRows(res)
    return rows.map((r: any, idx: number) => {
      const changeQty = Number(r.changeQty ?? r.change_qty ?? r.qty ?? r.quantity ?? 0)
      return {
        id: Number(r.id ?? idx + 1),
        type: changeQty >= 0 ? 'in' : 'out',
        productName: String(r.skuName ?? r.productName ?? r.sku_name ?? r.product_name ?? '--'),
        qty: Math.abs(changeQty),
        date: String(r.createdAt ?? r.created_at ?? r.date ?? ''),
      }
    })
  },

  // 财务报表接口
  async getFinanceSummary(params?: {
    startDate?: string
    endDate?: string
  }): Promise<FinanceSummary> {
    // R94-03：原 /admin/reports/finance-summary 不存在；财务汇总真实接口为 /admin/reports/profit
    const res: any = await get('/admin/reports/profit', {
      dateStart: params?.startDate || undefined,
      dateEnd: params?.endDate || undefined,
    })
    const income = Number(res?.income ?? 0)
    const expense = Number(res?.cost ?? 0) + Number(res?.returns ?? 0)
    const profit = Number(res?.grossProfit ?? 0)
    return {
      totalIncome: income,
      totalExpense: expense,
      profit,
      profitMargin: Number(res?.grossProfitRate ?? 0),
      cashFlow: income - expense,
    }
  },

  async getIncomeExpenseTrend(params?: {
    startDate?: string
    endDate?: string
    period?: 'day' | 'week' | 'month'
  }): Promise<IncomeExpenseTrendItem[]> {
    // R94-03：原 /admin/reports/income-expense-trend 不存在；收支趋势真实接口为 /admin/finance/profit-trend
    const res: any = await get('/admin/finance/profit-trend', { months: params?.period === 'month' ? 12 : 7 })
    const rows: any[] = res?.list ?? res?.records ?? (Array.isArray(res) ? res : [])
    return rows.map((r: any) => ({
      date: r.month ?? r.date ?? '',
      income: Number(r.income ?? 0),
      expense: Number(r.expense ?? 0),
      profit: Number(r.profit ?? 0),
    }))
  },

  async getIncomeCategory(params?: {
    startDate?: string
    endDate?: string
  }): Promise<IncomeCategory[]> {
    // R94-03：原 /admin/reports/income-category 不存在；收入分类真实接口为 /admin/finance/income-by-category
    const res: any = await get('/admin/finance/income-by-category', params)
    const rows: any[] = res?.list ?? res?.records ?? (Array.isArray(res) ? res : [])
    return rows.map((r: any) => ({
      name: r.name ?? r.category ?? r.categoryName ?? '',
      amount: Number(r.amount ?? 0),
      percent: Number(r.percent ?? 0),
    }))
  },

  async getExpenseCategory(params?: {
    startDate?: string
    endDate?: string
  }): Promise<ExpenseCategory[]> {
    // R94-03：原 /admin/reports/expense-category 不存在；支出分类真实接口为 /admin/finance/expense-by-category
    const res: any = await get('/admin/finance/expense-by-category', params)
    const rows: any[] = res?.list ?? res?.records ?? (Array.isArray(res) ? res : [])
    return rows.map((r: any) => ({
      name: r.name ?? r.category ?? r.categoryName ?? '',
      amount: Number(r.amount ?? 0),
      percent: Number(r.percent ?? 0),
    }))
  },

  async getCashFlow(_params?: {
    startDate?: string
    endDate?: string
    page?: number
    pageSize?: number
  }): Promise<CashFlowItem[]> {
    // 资金流水汇总趋势 /admin/finance/cash-flow；按日期筛选的逐笔明细使用 /finance/cash-flow-detail
    const res: any = await get('/admin/finance/cash-flow')
    const rows = responseRows(res)
    return rows.map((r: any, idx: number) => {
      const net = Number(r.netCashFlow ?? (Number(r.income ?? 0) - Number(r.expense ?? 0)))
      return {
        id: r.id ?? idx,
        date: r.month ?? r.date ?? '',
        type: net >= 0 ? 'income' : 'expense',
        amount: Math.abs(net),
        description: r.payment ? `净现金流（含支付 ${r.payment}）` : '月度净现金流',
      }
    })
  },

  async getCashFlowDetail(params?: {
    startDate?: string
    endDate?: string
    type?: string
    page?: number
    pageSize?: number
  }): Promise<{ list: CashFlowDetailItem[]; total: number }> {
    const res: any = await get('/admin/finance/cash-flow-detail', {
      startDate: params?.startDate || undefined,
      endDate: params?.endDate || undefined,
      type: params?.type || undefined,
      page: params?.page ?? 1,
      pageSize: params?.pageSize ?? 100,
    })
    const raw = res?.result ?? res
    const rows = raw?.records ?? raw?.list ?? (Array.isArray(raw) ? raw : [])
    return {
      list: rows.map((r: any, idx: number) => ({
        id: Number(r.id ?? idx + 1),
        transactionType: String(r.transactionType ?? r.transaction_type ?? ''),
        transactionDate: String(r.transactionDate ?? r.transaction_date ?? ''),
        amount: Number(r.amount ?? 0),
        balanceBefore: Number(r.balanceBefore ?? r.balance_before ?? 0),
        balanceAfter: Number(r.balanceAfter ?? r.balance_after ?? 0),
        relatedType: String(r.relatedType ?? r.related_type ?? ''),
        relatedNo: String(r.relatedNo ?? r.related_no ?? ''),
        remark: String(r.remark ?? ''),
        createdAt: String(r.createdAt ?? r.created_at ?? ''),
      })),
      total: Number(raw?.total ?? rows.length),
    }
  },

  // 采购报表接口
  async getPurchaseReport(params?: {
    dateStart?: string
    dateEnd?: string
  }): Promise<{
    summary: { totalAmount: string; orderCount: number; supplierCount: number }
    supplierList: any[]
    detailList: any[]
  }> {
    const startDate = params?.dateStart || undefined
    const endDate = params?.dateEnd || undefined
    const [summaryRes, supplierRes, orderRes] = await Promise.all([
      get('/admin/reports/purchase-summary', { dateStart: startDate, dateEnd: endDate }),
      get('/admin/reports/supplier-ranking', { dateStart: startDate, dateEnd: endDate, limit: 100 }),
      purchaseApi.getOrderList({
        page: 1,
        pageSize: 10,
        startDate,
        endDate,
      }),
    ])
    const summaryData = summaryRes?.result ?? summaryRes ?? {}
    const allSupplierRows = responseRows(supplierRes)
    const supplierTotal = allSupplierRows.reduce((sum: number, r: any) => sum + Number(r.totalAmount ?? r.total_amount ?? 0), 0)
    const supplierRows = allSupplierRows.slice(0, 10)
    const orderRows = orderRes?.list ?? []
    return {
      summary: {
        totalAmount: Number(summaryData.goodsAmount ?? summaryData.totalAmount ?? summaryData.payableAmount ?? 0).toFixed(2),
        orderCount: Number(summaryData.orderCount ?? orderRes?.total ?? 0),
        supplierCount: allSupplierRows.length,
      },
      supplierList: supplierRows.map((r: any, idx: number) => {
        const amount = Number(r.totalAmount ?? r.total_amount ?? 0)
        return {
          id: Number(r.supplierId ?? r.supplier_id ?? idx + 1),
          name: String(r.supplierName ?? r.supplier_name ?? '--'),
          category: `${Number(r.orderCount ?? r.order_count ?? 0)} 笔采购`,
          amount: amount.toFixed(2),
          ratio: supplierTotal > 0 ? Number(((amount / supplierTotal) * 100).toFixed(1)) : 0,
        }
      }),
      detailList: orderRows.map((o: any, idx: number) => ({
        id: o.id ?? idx + 1,
        orderNo: o.orderNo ?? '',
        supplierName: o.supplierName ?? '--',
        amount: Number(o.totalAmount ?? o.payableAmount ?? 0).toFixed(2),
        date: String(o.orderDate ?? o.createdAt ?? '').slice(0, 10),
      })),
    }
  },

  // 导出销售报表（CSV，filters 与后端 report-export.service 的 sales 查询对齐）
  async exportSalesReport(params?: {
    startDate?: string
    endDate?: string
    storeId?: string
  }): Promise<ReportExportResult> {
    const res: any = await post('/admin/reports/export', {
      report_type: 'sales',
      format: 'csv',
      filters: {
        startDate: params?.startDate,
        endDate: params?.endDate,
        storeId: params?.storeId,
      },
    }) 
    return res as ReportExportResult
  },

  /** 导出损耗/溢余报表（CSV，后端 report-export.service 的 loss_gain 查询） */
  async exportLossGainReport(params?: {
    startDate?: string
    endDate?: string
    storeId?: string
    type?: 'LOSS' | 'GAIN'
  }): Promise<ReportExportResult> {
    const res: any = await post('/admin/reports/export', {
      report_type: 'loss_gain',
      format: 'csv',
      filters: {
        startDate: params?.startDate,
        endDate: params?.endDate,
        storeId: params?.storeId,
        type: params?.type,
      },
    })
    return res as ReportExportResult
  },
}

export { reportsApi }
