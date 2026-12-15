import { queryWithTenant } from "./db";
import {
  calcLineAmount,
  convertQuantityToBase,
  getBaseUnit,
  normalizeBaseFactor,
  normalizeUnitChain,
  resolveMainUnit,
  roundMoney,
  toBaseQuantity,
  unitFactorOf,
  type UnitDefinition,
} from "@zhixiang/calc";

export interface SkuUnitContext {
  skuId: number;
  skuName: string;
  /** 商品配置的主单位（价格单位，可为任意自定义单位） */
  mainUnit: string;
  /** 1 主单位 = mainFactor 个基准单位 */
  mainFactor: number;
  /** 计算基准单位（所有单位中因子最小的单位） */
  baseUnit: string;
  units: UnitDefinition[];
  /** 兼容旧 boxQty：优先取商品 box_unit，否则取因子最大的组合单位 */
  boxUnit: string;
  boxFactor: number;
}

export interface LineQtyInput {
  inputUnit?: string;
  inputQty?: number;
  /** 兼容旧字段：当前录入单位 */
  unit?: string;
  boxQty?: number;
  bottleQty?: number;
  totalBottleQty?: number;
  quantity?: number;
}

export interface ResolvedLineQty {
  baseQty: number;
  inputUnit: string;
  inputQty: number;
  inputFactor: number;
  mainUnit: string;
  mainFactor: number;
  amount: number;
}

interface SkuUnitJoinRow {
  skuId: number | string;
  skuName?: string | null;
  baseUnit?: string | null;
  boxUnit?: string | null;
  boxRatio?: number | string | null;
  unitName?: string | null;
  ratio?: number | string | null;
  isBase?: number | string | null;
  sortNo?: number | string | null;
}

function badRequest(message: string): never {
  throw Object.assign(new Error(message), { statusCode: 400 });
}

function buildContext(
  skuId: number,
  skuName: string,
  baseUnitRaw: string,
  boxUnitRaw: string,
  boxRatioRaw: unknown,
  rawUnits: Array<{ name?: string | null; ratio?: number | string | null; isBase?: number | string | null; sortNo?: number | string | null }>,
): SkuUnitContext {
  let raw = rawUnits
    .map((u) => ({
      name: String(u.name ?? "").trim(),
      ratio: Number(u.ratio),
      isBase: Number(u.isBase ?? 0) === 1,
      sortNo: Number(u.sortNo ?? 0),
    }))
    .filter((u) => u.name)
  if (raw.length === 0) {
    // 历史数据没有单位表时，用 SKU 遗留字段构造主单位 + 最大组合单位
    const mainName = baseUnitRaw || boxUnitRaw || "单位";
    raw = [{ name: mainName, ratio: 1, isBase: true, sortNo: 0 }]
    const legacyBoxFactor = normalizeBaseFactor(boxRatioRaw as number | string | null | undefined);
    const boxName = boxUnitRaw || (legacyBoxFactor > 1 ? "组合单位" : "");
    if (boxName && boxName !== mainName) {
      raw.push({
        name: boxName,
        ratio: legacyBoxFactor,
        isBase: false,
        sortNo: 1,
      })
    }
  }
  const units = normalizeUnitChain(raw)
  const markedMain = units.find((u) => u.isBase)
  const main = markedMain || resolveMainUnit(units, baseUnitRaw) || units[0]
  const base = getBaseUnit(units)
  if (!main || !base) badRequest(`SKU ${skuId} 未配置有效单位`)
  const boxByName = boxUnitRaw ? units.find((u) => u.name === boxUnitRaw) : null
  const maxUnit = units.reduce((max, u) => (u.baseFactor > max.baseFactor ? u : max), units[0])
  const box = boxByName || maxUnit
  return {
    skuId,
    skuName,
    mainUnit: main.name,
    mainFactor: main.baseFactor,
    baseUnit: base.name,
    units,
    boxUnit: box.name,
    boxFactor: box.baseFactor,
  }
}

/**
 * 批量读取 SKU 的完整单位链（t_product_sku_unit）。
 * 纯算法不隔离租户；这里的数据查询按 tenant_id 做隔离。
 */
export async function loadSkuUnitContexts(
  skuIds: number[],
  tenantId: string,
  options: { fallbackMissing?: boolean } = {},
): Promise<Map<number, SkuUnitContext>> {
  const ids = [...new Set(skuIds.map(Number).filter((n) => Number.isFinite(n) && n > 0))]
  const map = new Map<number, SkuUnitContext>()
  if (ids.length === 0) return map
  const placeholders = ids.map(() => "?").join(",")
  const rows = await queryWithTenant<SkuUnitJoinRow>(
    `SELECT s.id AS skuId, s.sku_name AS skuName, s.base_unit AS baseUnit,
            s.box_unit AS boxUnit, s.box_ratio AS boxRatio,
            u.unit_name AS unitName, u.ratio, u.is_base AS isBase, u.sort_no AS sortNo
     FROM t_product_sku s
     LEFT JOIN t_product_sku_unit u
       ON u.sku_id = s.id AND u.tenant_id = s.tenant_id AND u.status = 1
     WHERE s.id IN (${placeholders}) AND s.tenant_id = ?
     ORDER BY s.id ASC, u.is_base DESC, u.sort_no ASC, u.id ASC`,
    [...ids, tenantId],
    tenantId,
  )
  const rowList: any[] = Array.isArray(rows) ? rows : []
  const grouped = new Map<number, SkuUnitJoinRow[]>()
  for (const row of rowList) {
    const id = Number(row?.skuId ?? row?.id)
    if (!Number.isFinite(id) || id <= 0) continue
    const list = grouped.get(id) || []
    list.push(row)
    grouped.set(id, list)
  }
  for (const [id, skuRows] of grouped) {
    const first: any = skuRows[0]
    const hasSkuRowData = ["skuName", "sku_name", "baseUnit", "base_unit", "boxUnit", "box_unit", "boxRatio", "box_ratio", "unitName", "unit_name"]
      .some((key) => first?.[key] != null)
    if (!hasSkuRowData) continue
    const units = skuRows
      .filter((r: any) => r.unitName != null && String(r.unitName).trim() !== "")
      .map((r: any) => ({ name: r.unitName, ratio: r.ratio, isBase: r.isBase, sortNo: r.sortNo }))
    // 兼容旧单测/遗留查询只返回 { id, box_ratio } 的情况
    const legacyBoxRatio = first.boxRatio ?? first.box_ratio
    const legacyBoxUnit = first.boxUnit ?? first.box_unit
    map.set(
      id,
      buildContext(
        id,
        String(first.skuName ?? first.sku_name ?? ""),
        String(first.baseUnit ?? first.base_unit ?? "").trim(),
        String(legacyBoxUnit ?? "").trim(),
        legacyBoxRatio,
        units,
      ),
    )
  }
  // 查询结果缺失时给出最小单位上下文（真实库有效 SKU 一定会返回产品行；这里兜底旧测试/历史数据）
  if (options.fallbackMissing !== false) {
    for (const id of ids) {
      if (!map.has(id)) {
        map.set(id, buildContext(id, "", "单位", "", 1, []))
      }
    }
  }
  return map
}

/** 单 SKU 上下文（不存在时返回 null） */
export async function loadSkuUnitContext(
  skuId: number,
  tenantId: string,
): Promise<SkuUnitContext | null> {
  const map = await loadSkuUnitContexts([skuId], tenantId)
  return map.get(Number(skuId)) || null
}

export function getSkuUnitContext(
  contexts: Map<number, SkuUnitContext>,
  skuId: number,
): SkuUnitContext {
  const ctx = contexts.get(Number(skuId))
  if (!ctx) badRequest(`SKU不存在或未配置单位：${skuId}`)
  return ctx
}

export function factorOfUnit(ctx: SkuUnitContext, unitName?: string): number {
  const name = String(unitName ?? "").trim()
  if (!name) badRequest(`SKU ${ctx.skuId} 未指定录入单位`)
  const hit = ctx.units.find((u) => u.name === name)
  if (!hit) badRequest(`SKU ${ctx.skuId} 不存在单位「${name}」`)
  return hit.baseFactor
}

/**
 * 服务端独立重算单据行数量与金额：
 *  - 优先使用 inputUnit + inputQty，从数据库单位链换算基准数量；
 *  - 兼容旧 boxQty/bottleQty、totalBottleQty；
 *  - 主单位价按数据库主单位因子换算，不信任前端 mainFactor / totalBottleQty 快照。
 */
export function resolveSkuLine(
  ctx: SkuUnitContext,
  input: LineQtyInput,
  mainUnitPrice: number,
): ResolvedLineQty {
  const unitName = String(input.inputUnit ?? input.unit ?? "").trim()
  const rawInputQty = input.inputQty
  if (unitName && rawInputQty != null && Number.isFinite(Number(rawInputQty))) {
    const converted = convertQuantityToBase(Number(rawInputQty), ctx.units, unitName)
    if (!converted.ok) badRequest(converted.error || "换算后基准数量必须为整数")
    const factor = factorOfUnit(ctx, unitName)
    const amount = calcLineAmount(mainUnitPrice, converted.baseQty, ctx.mainFactor)
    return {
      baseQty: converted.baseQty,
      inputUnit: unitName,
      inputQty: Number(rawInputQty),
      inputFactor: factor,
      mainUnit: ctx.mainUnit,
      mainFactor: ctx.mainFactor,
      amount,
    }
  }
  const boxQty = Number(input.boxQty || 0)
  const bottleQty = Number(input.bottleQty || 0)
  if (boxQty > 0 || bottleQty > 0) {
    const fromBox = toBaseQuantity(boxQty, ctx.boxFactor)
    const rawBase = fromBox + bottleQty
    if (Math.abs(rawBase - Math.round(rawBase)) > 1e-6) badRequest("换算后基准数量必须为整数")
    const baseQty = Math.round(rawBase)
    const amount = calcLineAmount(mainUnitPrice, baseQty, ctx.mainFactor)
    return {
      baseQty,
      inputUnit: boxQty > 0 ? ctx.boxUnit : ctx.baseUnit,
      inputQty: boxQty > 0 ? boxQty : baseQty,
      inputFactor: boxQty > 0 ? ctx.boxFactor : 1,
      mainUnit: ctx.mainUnit,
      mainFactor: ctx.mainFactor,
      amount,
    }
  }
  const legacyBaseQty = Number(input.totalBottleQty ?? input.quantity ?? 0)
  if (legacyBaseQty > 0) {
    if (Math.abs(legacyBaseQty - Math.round(legacyBaseQty)) > 1e-6) badRequest("基准数量必须为整数")
    const baseQty = Math.round(legacyBaseQty)
    return {
      baseQty,
      inputUnit: ctx.baseUnit,
      inputQty: baseQty,
      inputFactor: 1,
      mainUnit: ctx.mainUnit,
      mainFactor: ctx.mainFactor,
      amount: calcLineAmount(mainUnitPrice, baseQty, ctx.mainFactor),
    }
  }
  // 兼容历史草稿/空行：数量为 0 时返回 0 行金额（不代表允许无数量提交，入口 schema 仍校验）
  return {
    baseQty: 0,
    inputUnit: ctx.baseUnit,
    inputQty: 0,
    inputFactor: 1,
    mainUnit: ctx.mainUnit,
    mainFactor: ctx.mainFactor,
    amount: 0,
  }
}

/** 主单位价换算为基准单位成本（用于库存移动加权平均） */
export function resolveBaseUnitCost(ctx: SkuUnitContext, mainUnitPrice: number): number {
  return roundMoney(calcLineAmount(mainUnitPrice, 1, ctx.mainFactor))
}

export { unitFactorOf };

/**
 * 给单据详情行补全单位链与快照字段：
 *  - 优先保留单据行已落库的快照（inputUnit/inputQty/factorSnapshot/mainUnit/mainFactor/baseQty）；
 *  - units 从商品当前完整单位链读取，供详情单位胶囊与可编辑单据预览换算使用。
 */
export async function attachUnitChainsToItems<T extends Record<string, any>>(
  items: T[],
  tenantId: string,
): Promise<T[]> {
  const list = Array.isArray(items) ? items : []
  const ids = list
    .map((item: any) => Number(item?.skuId ?? item?.sku_id ?? item?.productId ?? item?.product_id))
    .filter((n) => Number.isFinite(n) && n > 0)
  if (ids.length === 0) return list
  const contexts = await loadSkuUnitContexts(ids, tenantId, { fallbackMissing: false })
  return list.map((item: any) => {
    const skuId = Number(item?.skuId ?? item?.sku_id ?? item?.productId ?? item?.product_id)
    const ctx = contexts.get(skuId)
    if (!ctx) return item
    const inputUnit = String(item.inputUnit ?? item.input_unit ?? item.unit ?? ctx.mainUnit)
    const rawInputFactor = Number(item.factorSnapshot ?? item.factor_snapshot ?? item.inputFactor)
    const inputFactor = Number.isFinite(rawInputFactor) && rawInputFactor > 0
      ? rawInputFactor
      : unitFactorOf(ctx.units, inputUnit)
    const mainUnit = String(item.mainUnit ?? item.main_unit ?? ctx.mainUnit)
    const rawMainFactor = Number(item.mainFactor ?? item.main_factor)
    const mainFactor = Number.isFinite(rawMainFactor) && rawMainFactor > 0
      ? rawMainFactor
      : unitFactorOf(ctx.units, mainUnit)
    const baseQty = Number(
      item.baseQty ?? item.base_qty ?? item.totalBottleQty ?? item.total_bottle_qty ??
      item.bottleQty ?? item.bottle_qty ?? item.quantity ?? 0,
    ) || 0
    const rawInputQty = item.inputQty ?? item.input_qty
    const inputQty = rawInputQty != null && Number.isFinite(Number(rawInputQty))
      ? Number(rawInputQty)
      : (inputFactor > 0 ? baseQty / inputFactor : baseQty)
    return {
      ...item,
      inputUnit,
      inputQty,
      factorSnapshot: inputFactor,
      mainUnit,
      mainFactor,
      baseQty,
      units: ctx.units.map((u) => ({
        name: u.name,
        baseFactor: u.baseFactor,
        isBase: !!u.isBase,
        isMain: !!u.isMain,
      })),
    }
  })
}
