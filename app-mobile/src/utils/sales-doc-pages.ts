/** 8 种单据独立页面路径（与开单页顶部销售/采购分组保持一致） */
export type SalesDocKey =
  | 'sale_order'
  | 'sale_ticket'
  | 'sale_return'
  | 'sale_receipt'
  | 'pur_order'
  | 'pur_inbound'
  | 'pur_return'
  | 'pur_payment'

export const SALES_DOC_PATHS: Record<SalesDocKey, string> = {
  sale_order: '/pages/sales/sales-create',
  sale_ticket: '/pages/sales/sales-create',
  sale_return: '/pages/sales/returns',
  sale_receipt: '/pages/sales/settlement',
  pur_order: '/pages/sales/purchase-create',
  pur_inbound: '/pages/sales/purchase-create',
  pur_return: '/pages/sales/returns',
  pur_payment: '/pages/sales/settlement',
}

/** 分组页路径；带 doc 参数保证分享/深链打开组内正确单据 */
export function salesDocPath(doc: string): string {
  const base = SALES_DOC_PATHS[doc as SalesDocKey] || '/pages/sales/sales-create'
  return `${base}?doc=${encodeURIComponent(doc)}`
}
