import { get, post } from '../request'
import { normalizeBaseFactor, toBaseQuantity } from '@zhixiang/calc'

export interface SaleItem {
  productId: number
  skuId?: number
  productName: string
  /** 后端单据明细可能返回 skuName（详情页按 productName || skuName 兜底展示） */
  skuName?: string
  /** 后端明细快照：规格（如 "500ml 瓶装"） */
  skuSpec?: string
  price?: number
  /** 手填/改价标记：客户性质切换时不得覆盖手填价格（MS-MOB-NATIVE-ORDER-FLOW-01） */
  priceEdited?: boolean
  /** 客户类型对应价格快照（批发/零售），切换客户时按客户性质重算销售价 */
  retailPrice?: number
  wholesalePrice?: number
  /** 进货价/成本价快照，用于售价低于进货价提示 */
  costPrice?: number | null
  /** 下单时商品可用库存快照，用于负库存销售限制 */
  stock?: number | null
  quantity?: number
  total?: number
  boxQty: number
  bottleQty: number
  inputUnit?: string
  inputQty?: number
  factorSnapshot?: number
  baseQty?: number
  /** 后端明细快照：总瓶数（箱×换算+散瓶） */
  totalBottleQty?: number
  /** 每箱换算瓶数（箱规，如 24 瓶/箱）；用于把整箱数量换算为总瓶数 */
  boxRatio?: number
  unitPrice: number
  subtotalAmount: number
  unit?: string
  /** 主单位（前端默认展示/价格单位，可为中间单位）与换算链 */
  baseUnit?: string
  mainUnit?: string
  mainFactor?: number
  inputFactor?: number
  units?: Array<{ name: string; baseFactor: number; price?: number; retailPrice?: number; wholesalePrice?: number; isBase?: boolean }>
  specs?: string
  /** 后端明细快照：行备注 */
  remark?: string
  /** 后端明细快照：行优惠金额 */
  itemDiscount?: number
  barcode?: string
  /** 追溯码（可多个；后端 store-sale-bill item schema 支持 traceCodes: string[]） */
  traceCodes?: string[]
  /** 商品追溯码开关（false 时不显示追溯码录入/扫码） */
  traceEnabled?: boolean
  /** 商品保质期开关（true 时开单需录入生产日期与保质期） */
  shelfLifeOn?: boolean
  /** 商品批次开关（true 时开单需选择商品批次） */
  batchOn?: boolean
  /** 追溯码录入草稿（输入框中间态，提交时按 traceCodes 数组） */
  draftTrace?: string
}

/**
 * 销售单详情（R96-07 对齐后端 getSaleBillDetail 真实返回：
 * t_sale_bill 行 + items 明细快照；原 totalAmount/status 字段后端不存在）
 */
export interface SaleBillInfo {
  billNo: string
  customerId?: number
  customerName: string
  customerMobile?: string
  /** RETAIL/WHOLESALE 等 */
  customerType?: string
  /** CASH 现金 / CREDIT 赊销 */
  saleType?: string
  /** 业务状态：CREATED 等 */
  businessStatus?: string
  /** 收款状态：UNPAID/PARTIAL/PAID */
  collectionStatus?: string
  /** 销售单统一履约状态：WAREHOUSE_PENDING/PICKING/DELIVERY_PENDING/DELIVERY_ASSIGNED/DELIVERING/COLLECTION_PENDING/COMPLETED/VOIDED */
  fulfillmentStatus?: string
  deliveryPersonId?: number | null
  deliveryPersonName?: string | null
  deliveredAt?: string | null
  /** 商品合计 */
  goodsAmount?: number
  /** 整单优惠 */
  discountAmount?: number
  /** 抹零 */
  roundingAmount?: number
  receivableAmount: number
  receivedAmount: number
  /** 未收金额 */
  unreceivedAmount?: number
  /** 赊销到期日 */
  dueDate?: string
  remark?: string
  operatorName?: string
  auditorName?: string
  salesmanName?: string
  /** 旧字段（列表等场景仍引用；详情接口不返回，详情页勿用） */
  totalAmount?: number
  status?: string
  items: SaleItem[]
  createdAt: string
}

export interface CreateSaleParams {
  customerId?: number
  customerName: string
  customerMobile?: string
  items: SaleItem[]
  taxEnabled?: boolean
  taxRate?: number
  remark?: string
}

export interface SaleBillListParams {
  page?: number
  pageSize?: number
  status?: string
  keyword?: string
  startDate?: string
  endDate?: string
}

export interface SaleBillListResult {
  list: SaleBillInfo[]
  total: number
  page: number
  pageSize: number
}

/** 销售单统一履约动作返回（MS-ZF 契约：`/api/store/sale-bills/:billNo/fulfillment/*`） */
export interface SaleFulfillmentActionResult {
  billNo: string
  fulfillmentStatus: string
  businessStatus?: string
  collectionStatus?: string
  idempotent?: boolean
  notifications?: Array<{ stage: string; recipientId: number; notificationId: number }>
  deliveryPersonId?: number | null
  deliveryPersonName?: string | null
  deliveredAt?: string | null
}

export interface SaleFulfillmentDetail {
  bill: Record<string, any>
  items: Array<Record<string, any>>
  events?: Array<Record<string, any>>
}

const salesApi = {
  async createSale(params: CreateSaleParams): Promise<SaleBillInfo> {
    // R94-03：原 POST /admin/sales 后端不存在；创建销售单真实接口为 /store/sale-bills（store-sale-bill.routes.ts）
    // 结构适配：后端 items 要求 skuId + totalBottleQty>0（store-sale-bill schema），前端 item 仅有 productId/boxQty/bottleQty
    const res: any = await post('/store/sale-bills', {
      customerId: params.customerId ?? null,
      customerName: params.customerName,
      customerMobile: params.customerMobile,
      remark: params.remark,
      saleType: 'CASH',
      items: params.items.map((it) => {
        const boxQty = Number(it.boxQty ?? 0)
        const bottleQty = Number(it.bottleQty ?? 0)
        const boxFactor = normalizeBaseFactor(it.boxRatio)
        // 统一换算为基准数量（最小单位），并保留 quantity 字段保证向后兼容
        const totalBottleQty = Number(
          it.totalBottleQty != null
            ? it.totalBottleQty
            : toBaseQuantity(boxQty, boxFactor) + bottleQty
        )
        return {
          skuId: it.skuId ?? it.productId,
          boxQty,
          bottleQty,
          inputUnit: it.inputUnit ?? it.unit,
          inputQty: it.inputQty ?? it.quantity,
          quantity: totalBottleQty,
          totalBottleQty,
          unitPrice: it.unitPrice ?? 0,
          unit: it.unit,
          mainUnit: it.mainUnit,
          mainFactor: it.mainFactor,
          subtotalAmount: it.subtotalAmount,
          traceCodes: it.traceCodes?.length ? it.traceCodes : undefined,
        }
      }),
    })
    return (res?.result ?? res) as SaleBillInfo
  },

  async list(params?: SaleBillListParams): Promise<SaleBillListResult> {
    // R94-03：原 /admin/sales 不存在；销售单列表真实接口为 /admin/sale-bills（admin-order.routes.ts）
    const res: any = await get('/admin/sale-bills', params)
    const raw = res?.result ?? res
    const rows: any[] = raw?.records ?? raw?.list ?? (Array.isArray(raw) ? raw : [])
    return {
      list: rows.map((r: any) => ({
        billNo: r.billNo ?? r.bill_no ?? '',
        customerId: r.customerId != null ? Number(r.customerId) : r.customer_id != null ? Number(r.customer_id) : undefined,
        customerName: r.customerName ?? r.customer_name ?? '',
        customerMobile: r.customerMobile ?? r.customer_mobile,
        itemCount: Number(r.itemCount ?? r.item_count ?? 0),
        paymentMethod: r.paymentMethod ?? r.payment_method ?? null,
        collectionStatus: r.collectionStatus ?? r.collection_status ?? '',
        businessStatus: r.businessStatus ?? r.business_status ?? '',
        totalAmount: Number(r.totalAmount ?? r.total_amount ?? 0),
        receivableAmount: Number(r.receivableAmount ?? r.receivable_amount ?? 0),
        receivedAmount: Number(r.receivedAmount ?? r.received_amount ?? 0),
        status: r.status ?? '',
        items: r.items ?? [],
        createdAt: r.createdAt ?? r.created_at ?? '',
      })),
      total: raw?.total ?? rows.length,
      page: raw?.page ?? params?.page ?? 1,
      pageSize: raw?.pageSize ?? params?.pageSize ?? 20,
    }
  },

  async detail(billNo: string): Promise<SaleBillInfo> {
    // R94-03：原 /admin/sales/:billNo 不存在；销售单详情真实接口为 /store/sale-bills/:billNo
    const res: any = await get(`/store/sale-bills/${billNo}`)
    return (res?.result ?? res) as SaleBillInfo
  },

  async offlinePayment(billNo: string, amount: number, channel: string): Promise<any> {
    // R94-03：真实接口为 /store/sale-bills/:billNo/offline-payment（收款确认；送达后全额收款置 COMPLETED）
    return post(`/store/sale-bills/${encodeURIComponent(billNo)}/offline-payment`, { amount, paymentMethod: channel })
  },

  // ========== 销售单统一履约（契约：/api/store/sale-bills/:billNo/fulfillment/*） ==========

  /** 履约详情 + 事件轨迹（真实状态读回；404 时由页面回退旧销售单详情，不伪造状态） */
  async getFulfillment(billNo: string): Promise<SaleFulfillmentDetail> {
    return get<SaleFulfillmentDetail>(`/store/sale-bills/${encodeURIComponent(billNo)}/fulfillment`, undefined, { silent: true })
  },

  /** 仓库接单/开始拣货：WAREHOUSE_PENDING → PICKING */
  async receiveFulfillment(billNo: string): Promise<SaleFulfillmentActionResult> {
    return post(`/store/sale-bills/${encodeURIComponent(billNo)}/fulfillment/receive`, {})
  },

  /** 拣货完成并录入追溯码：PICKING → DELIVERY_PENDING */
  async completePicking(
    billNo: string,
    traceCodes?: Array<{ itemId?: number; skuId: number; codes: string[] }>,
  ): Promise<SaleFulfillmentActionResult> {
    const body: Record<string, any> = {}
    if (traceCodes && traceCodes.length) body.traceCodes = traceCodes
    return post(`/store/sale-bills/${encodeURIComponent(billNo)}/fulfillment/picking-complete`, body)
  },

  /** 配送派单到人：DELIVERY_PENDING → DELIVERY_ASSIGNED */
  async assignDelivery(
    billNo: string,
    deliveryPersonId: number,
    deliveryRemark?: string,
  ): Promise<SaleFulfillmentActionResult> {
    return post(`/store/sale-bills/${encodeURIComponent(billNo)}/fulfillment/assign-delivery`, { deliveryPersonId, deliveryRemark })
  },

  /** 配送员接单/开始配送：DELIVERY_ASSIGNED → DELIVERING */
  async startFulfillmentDelivery(billNo: string): Promise<SaleFulfillmentActionResult> {
    return post(`/store/sale-bills/${encodeURIComponent(billNo)}/fulfillment/start-delivery`, {})
  },

  /** 完成配送/送达：DELIVERING → COLLECTION_PENDING（已全额收款则 COMPLETED） */
  async completeFulfillmentDelivery(billNo: string): Promise<SaleFulfillmentActionResult> {
    return post(`/store/sale-bills/${encodeURIComponent(billNo)}/fulfillment/complete-delivery`, {})
  },

  async createCollectionLink(billNo: string, data: {
    amount: number
    expireHours?: number
    shareChannel?: string
    taxEnabled?: boolean
    taxRate?: number
  }): Promise<{ linkNo: string; token: string; shareUrl: string }> {
    // R94-03：真实接口为 /store/sale-bills/:billNo/collection-link
    return post(`/store/sale-bills/${billNo}/collection-link`, data)
  }
}

export { salesApi }
