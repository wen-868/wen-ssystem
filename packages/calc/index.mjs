/**
 * 智享全链全局统一计算算法（唯一出处，所有端共用）
 *
 * 模型（基准单位三层模型）：
 *  - 基准单位：最小计算单位（如瓶），固定不可变；库存、成本、流水、汇总一律按基准单位计算。
 *  - 主单位：前端默认录入/展示单位，可切换、可为中间单位（如箱/包/瓶）；只影响默认展示与价格口径。
 *  - 换算因子 baseFactor：1 当前单位 = baseFactor 个基准单位，必须为正整数。
 *  - 录入数量 → baseQty = 录入数量 × baseFactor(录入单位)
 *  - 行金额：单价按主单位报价，金额 = 主单位价 × (baseQty ÷ baseFactor(主单位))，按分精确舍入
 *  - 主单位切换不改基准数量、库存、成本、历史单据。
 *  - 税额：商品总额 × 税率；抹零不进开单计算，由财务整单结算处理。
 *
 * 本模块是纯算法：无租户、无数据库、无网络、无全局状态。
 */

export const EPSILON = 1e-9

function roundN(value, digits) {
  const n = Number(value)
  if (!Number.isFinite(n)) return 0
  const p = 10 ** digits
  return Math.round((n + Number.EPSILON) * p) / p
}

export function roundMoney(value) {
  return roundN(value, 2)
}

export function roundQuantity(value) {
  return roundN(value, 6)
}

/** 是否接近整数 */
export function isNearInteger(value, tolerance = 1e-6) {
  const n = Number(value)
  if (!Number.isFinite(n)) return false
  return Math.abs(n - Math.round(n)) <= tolerance
}

/**
 * 单位换算因子标准口径：1 当前单位 = N 个基准单位。
 * 不再对小于 1 的 ratio 自动取倒数（否则自定义更小单位/半瓶会被反向解释）；
 * 保存校验要求其为正整数，历史数据由单位链按最小因子归一化。
 */
export function normalizeBaseFactor(raw) {
  const n = Number(raw)
  if (!Number.isFinite(n) || n <= 0) return 1
  if (isNearInteger(n)) return Math.round(n)
  return n
}

/** 换算因子校验：1 单位 = N 个基准单位，N 必须是正整数 */
export function isValidBaseFactor(value) {
  const n = Number(value)
  return Number.isFinite(n) && n > 0 && isNearInteger(n)
}

/**
 * 规范化单位链：统一为 baseFactor 并去重；基准单位因子固定为 1。
 * 输入可为 { name, unitName, baseFactor, factor, ratio, isBase, isMain }。
 */
export function normalizeUnitChain(rawUnits = []) {
  const list = Array.isArray(rawUnits) ? rawUnits : []
  const seen = new Set()
  const out = []
  for (const raw of list) {
    if (!raw) continue
    const name = String(raw.name ?? raw.unitName ?? raw.unit_name ?? '').trim()
    if (!name || seen.has(name)) continue
    seen.add(name)
    const isBase = Boolean(Number(raw.isBase ?? raw.is_base ?? 0) === 1 || raw.isBase === true || raw.is_base === true)
    const rawFactor = raw.baseFactor ?? raw.base_factor ?? raw.factor ?? raw.ratio ?? 1
    // ratio/ baseFactor 统一为“1 单位 = N 个基准单位”；主单位(isBase)也可以是基准单位的 N 倍（如主单位=包）
    const baseFactor = normalizeBaseFactor(rawFactor)
    out.push({
      name,
      baseFactor,
      isBase,
      isMain: Boolean(Number(raw.isMain ?? raw.is_main ?? raw.isDefaultInput ?? raw.is_default_input ?? 0) === 1 || raw.isMain === true),
      price: raw.price == null || raw.price === '' ? undefined : Number(raw.price),
    })
  }
  // 无论客户单位叫什么，数值最小的单位就是基准计算单位；统一缩放到最小值=1
  if (out.length > 0) {
    const minFactor = Math.min(...out.map((u) => u.baseFactor))
    if (minFactor > 0 && Math.abs(minFactor - 1) > 1e-9) {
      for (const u of out) {
        const scaled = u.baseFactor / minFactor
        u.baseFactor = isNearInteger(scaled) ? Math.round(scaled) : roundQuantity(scaled)
      }
    }
  }
  return out.sort((a, b) => (a.baseFactor - b.baseFactor) || (Number(b.isBase) - Number(a.isBase)))
}

/** 基准单位（最小计算单位） */
export function getBaseUnit(units) {
  const list = normalizeUnitChain(units)
  return list.find((u) => u.baseFactor === 1)
    || list.reduce((min, u) => (!min || u.baseFactor < min.baseFactor ? u : min), null)
    || null
}

/**
 * 解析主单位（前端默认展示/报价单位）：
 *  - 显式指定且存在于单位链中优先；
 *  - 其次取 isMain / isDefaultInput；
 *  - 否则回退基准单位（兼容现有商品未单独配置主单位的数据）。
 */
export function resolveMainUnit(units, requestedName) {
  const list = normalizeUnitChain(units)
  if (!list.length) return null
  if (requestedName) {
    const hit = list.find((u) => u.name === requestedName)
    if (hit) return hit
  }
  return list.find((u) => u.isMain) || list.find((u) => u.isBase) || getBaseUnit(list) || list[0]
}

/** 查询单位换算因子（1 单位 = N 个基准单位）；未找到时按基准单位 1 兜底 */
export function unitFactorOf(units, unitName) {
  const list = normalizeUnitChain(units)
  if (!list.length) return 1
  if (!unitName) return getBaseUnit(list)?.baseFactor || 1
  const hit = list.find((u) => u.name === unitName)
  return hit ? hit.baseFactor : (getBaseUnit(list)?.baseFactor || 1)
}

/** 录入数量换算基准数量：baseQty = qty × baseFactor */
export function toBaseQuantity(quantity, factor) {
  const qty = Number(quantity)
  if (!Number.isFinite(qty)) return 0
  const f = Number(factor)
  const safeFactor = Number.isFinite(f) && f > 0 ? f : 1
  return roundQuantity(qty * safeFactor)
}

/** 基准数量换算主单位数量：mainQty = baseQty ÷ mainFactor */
export function toMainQuantity(baseQty, mainFactor) {
  const qty = Number(baseQty)
  if (!Number.isFinite(qty)) return 0
  const f = Number(mainFactor)
  const safeFactor = Number.isFinite(f) && f > 0 ? f : 1
  return roundQuantity(qty / safeFactor)
}

/**
 * 校验并换算录入数量：按文档要求，换算后的基准数量必须是整数（不允许隐式舍入）。
 * @returns {{ ok: boolean, baseQty: number, factor: number, error?: string }}
 */
export function convertQuantityToBase(quantity, units, unitName) {
  const qty = Number(quantity)
  if (!Number.isFinite(qty) || qty < 0) return { ok: false, baseQty: 0, factor: 1, error: '数量无效' }
  const factor = unitFactorOf(units, unitName)
  const rawBase = qty * factor
  if (!isNearInteger(rawBase)) {
    return {
      ok: false,
      baseQty: roundQuantity(rawBase),
      factor,
      error: '换算后基准数量不是整数，请改用组合单位录入',
    }
  }
  return { ok: true, baseQty: Math.round(rawBase), factor }
}

/**
 * 行金额（单价按主单位报价）：
 * amountCents = round(主单位价(分) × baseQty ÷ mainFactor)
 * 先按分整数计算再一次性舍入，避免 50元/24瓶 这类价格产生逐瓶舍入误差。
 */
export function calcLineAmount(mainUnitPrice, baseQty, mainFactor) {
  const price = Number(mainUnitPrice)
  const qty = Number(baseQty)
  const f = Number(mainFactor)
  if (!Number.isFinite(price) || !Number.isFinite(qty)) return 0
  const safeFactor = Number.isFinite(f) && f > 0 ? f : 1
  const priceCents = Math.round((price + Number.EPSILON) * 100)
  const amountCents = Math.round((priceCents * qty) / safeFactor)
  return amountCents / 100
}

/** 按录入单位和数量直接计算行结果 */
export function calcLineFromInput(input) {
  const units = normalizeUnitChain(input.units || [])
  const main = resolveMainUnit(units, input.mainUnit)
  const mainFactor = main?.baseFactor || 1
  const inputFactor = unitFactorOf(units, input.unit)
  const baseQty = toBaseQuantity(input.quantity, inputFactor)
  const converted = convertQuantityToBase(input.quantity, units, input.unit)
  return {
    ok: converted.ok,
    error: converted.error,
    baseQty,
    mainQty: toMainQuantity(baseQty, mainFactor),
    inputFactor,
    mainFactor,
    amount: calcLineAmount(input.price, baseQty, mainFactor),
  }
}

/** 当前录入单位下可售最大数量（库存以基准单位记录） */
export function calcMaxSellableQuantity(stockBase, inputFactor) {
  if (stockBase == null) return Infinity
  const limit = Number(stockBase)
  const f = Number(inputFactor)
  if (!Number.isFinite(limit)) return 0
  const safeFactor = Number.isFinite(f) && f > 0 ? f : 1
  return Math.max(0, Math.floor(limit / safeFactor + 1e-9))
}

/** 当前录入单位数量是否在库存范围内（库存为基准单位） */
export function isQuantityWithinStock(quantity, stockBase, inputFactor) {
  if (stockBase == null) return true
  const limit = Number(stockBase)
  const qty = Number(quantity)
  const f = Number(inputFactor)
  if (!Number.isFinite(limit) || !Number.isFinite(qty)) return false
  const safeFactor = Number.isFinite(f) && f > 0 ? f : 1
  return qty * safeFactor <= limit + 1e-9
}

/**
 * 基准数量按主单位向下拆解显示（不包含主单位以上的单位）：
 * 例：89瓶，主单位包 → 14包5瓶；主单位箱 → 3箱2包5瓶。
 */
export function decomposeBaseQuantity(baseQty, units, mainUnitName) {
  const list = normalizeUnitChain(units)
  const quantity = Number(baseQty)
  if (!list.length || !Number.isFinite(quantity)) return []
  const main = resolveMainUnit(list, mainUnitName) || list[0]
  const maxFactor = main.baseFactor
  const chain = list
    .filter((u) => u.baseFactor <= maxFactor + 1e-9)
    .sort((a, b) => b.baseFactor - a.baseFactor)
  let remainder = quantity
  const parts = []
  for (const unit of chain) {
    const f = unit.baseFactor
    if (!(f > 0)) continue
    const count = Math.floor(remainder / f + 1e-9)
    if (count > 0) {
      parts.push({ unit: unit.name, quantity: count, baseFactor: f })
      remainder = roundQuantity(remainder - count * f)
    }
  }
  if (parts.length === 0) {
    return [{ unit: main.name, quantity: 0, baseFactor: main.baseFactor }]
  }
  return parts
}

/** 基准数量拆解为展示字符串（如 3箱2包5瓶） */
export function formatBaseQuantity(baseQty, units, mainUnitName) {
  return decomposeBaseQuantity(baseQty, units, mainUnitName)
    .map((p) => `${p.quantity}${p.unit}`)
    .join('')
}

/** 税额：开启含税后按商品总额 × 税率计算（价外税并计入总额） */
export function calcTaxAmount(goodsAmount, taxEnabled, taxRatePercent) {
  if (!taxEnabled) return 0
  const base = Number(goodsAmount)
  const rate = Number(taxRatePercent) / 100
  if (!Number.isFinite(base) || !Number.isFinite(rate) || rate <= 0) return 0
  return roundMoney(base * rate)
}

/**
 * 商品类单据总额：商品总额 + 税额 + 运费（不含抹零）。
 * 抹零只允许财务收款/付款结算时对整单处理，不参与开单计算。
 */
export function calcGoodsDocTotal(input) {
  const goods = Number(input.goodsAmount) || 0
  const tax = Number(input.taxAmount) || 0
  const shipping = Number(input.shipping) || 0
  if (input.kind === 'other') return roundMoney(goods)
  return roundMoney(goods + tax + shipping)
}

/** 标准单据汇总：商品总额 → 税额 → 应收/应付总额（抹零不在其中） */
export function calcSalesTotals(input) {
  const goodsAmount = roundMoney(Number(input.goodsAmount) || 0)
  const taxAmount = calcTaxAmount(goodsAmount, input.taxEnabled, input.taxRatePercent)
  const shipping = Number(input.shipping) || 0
  const totalAmount = calcGoodsDocTotal({
    kind: input.kind,
    goodsAmount,
    taxAmount,
    shipping,
  })
  return { goodsAmount, taxAmount, totalAmount }
}

/**
 * 财务整单抹零：仅用于收款/付款结算环节，返回应从整单结算金额中扣除的抹零款。
 *  mode: none | fen(抹分) | jiao(抹角) | both(抹角分)
 */
export function calcSettlementRoundOff(base, mode) {
  if (!mode || mode === 'none') return 0
  const n = Number(base)
  if (!Number.isFinite(n) || n < 0) return 0
  const yuan = Math.floor(n)
  const frac = roundMoney(n - yuan)
  if (mode === 'fen') {
    const jiao = Math.floor(frac * 10 + 1e-9) / 10
    return roundMoney(frac - jiao)
  }
  if (mode === 'jiao' || mode === 'both') return frac
  return 0
}

/** 移动加权平均：入库后的库存数量/金额/平均成本（分） */
export function calcMovingAverageInbound(oldQty, oldAmountCents, inQty, inAmountCents) {
  const qty = Number(oldQty) + Number(inQty)
  const amountCents = Math.round(Number(oldAmountCents) + Number(inAmountCents))
  if (qty <= 0) return { qty: 0, amountCents: 0, avgCostCents: 0 }
  return { qty, amountCents, avgCostCents: amountCents / qty }
}

/**
 * 移动加权平均：出库成本（分）。
 * 清仓时直接取剩余金额抹平累计尾差，避免金额残留。
 */
export function calcMovingAverageOutbound(oldQty, oldAmountCents, outQty) {
  const qty = Number(oldQty)
  const amount = Number(oldAmountCents)
  const out = Number(outQty)
  if (!Number.isFinite(qty) || !Number.isFinite(amount) || !Number.isFinite(out)) return 0
  if (out <= 0) return 0
  if (out >= qty) return Math.round(amount)
  if (qty <= 0) return Math.round(amount * out / Math.max(qty, 1))
  return Math.round(amount * out / qty)
}
