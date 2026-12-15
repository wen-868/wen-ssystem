export const EPSILON: number

export type RoundMode = 'none' | 'fen' | 'jiao' | 'both'
export type GoodsDocKind = 'sale_order' | 'sale_ticket' | 'pur_order' | 'pur_inbound' | 'other'

export interface UnitDefinition {
  name: string
  /** 1 当前单位 = baseFactor 个基准单位，正整数 */
  baseFactor: number
  isBase?: boolean
  isMain?: boolean
  price?: number
}

export interface RawUnitDefinition {
  name?: string
  unitName?: string
  unit_name?: string
  baseFactor?: number
  base_factor?: number
  factor?: number
  ratio?: number
  isBase?: boolean | number
  is_base?: boolean | number
  isMain?: boolean | number
  is_main?: boolean | number
  isDefaultInput?: boolean | number
  is_default_input?: boolean | number
  price?: number | null
}

export interface QuantityConversionResult {
  ok: boolean
  baseQty: number
  factor: number
  error?: string
}

export interface LineFromInput {
  ok: boolean
  error?: string
  baseQty: number
  mainQty: number
  inputFactor: number
  mainFactor: number
  amount: number
}

export interface UnitQuantityPart {
  unit: string
  quantity: number
  baseFactor: number
}

export function roundMoney(value: number): number
export function roundQuantity(value: number): number
export function isNearInteger(value: number, tolerance?: number): boolean
export function normalizeBaseFactor(raw: number | string | null | undefined): number
export function isValidBaseFactor(value: number): boolean
export function normalizeUnitChain(rawUnits?: RawUnitDefinition[]): UnitDefinition[]
export function getBaseUnit(units: RawUnitDefinition[]): UnitDefinition | null
export function resolveMainUnit(units: RawUnitDefinition[], requestedName?: string): UnitDefinition | null
export function unitFactorOf(units: RawUnitDefinition[], unitName?: string): number
export function toBaseQuantity(quantity: number, factor: number): number
export function toMainQuantity(baseQty: number, mainFactor: number): number
export function convertQuantityToBase(quantity: number, units: RawUnitDefinition[], unitName?: string): QuantityConversionResult
export function calcLineAmount(mainUnitPrice: number, baseQty: number, mainFactor: number): number
export function calcLineFromInput(input: {
  units: RawUnitDefinition[]
  mainUnit?: string
  unit?: string
  quantity: number
  price: number
}): LineFromInput
export function calcMaxSellableQuantity(stockBase: number | null | undefined, inputFactor: number): number
export function isQuantityWithinStock(quantity: number, stockBase: number | null | undefined, inputFactor: number): boolean
export function decomposeBaseQuantity(baseQty: number, units: RawUnitDefinition[], mainUnitName?: string): UnitQuantityPart[]
export function formatBaseQuantity(baseQty: number, units: RawUnitDefinition[], mainUnitName?: string): string
export function calcTaxAmount(goodsAmount: number, taxEnabled: boolean, taxRatePercent: number): number
export function calcGoodsDocTotal(input: {
  kind: GoodsDocKind
  goodsAmount: number
  taxAmount: number
  shipping: number
}): number
export function calcSalesTotals(input: {
  goodsAmount: number
  taxEnabled: boolean
  taxRatePercent: number
  shipping: number
  kind: GoodsDocKind
}): { goodsAmount: number; taxAmount: number; totalAmount: number }
export function calcSettlementRoundOff(base: number, mode: RoundMode): number
export function calcMovingAverageInbound(oldQty: number, oldAmountCents: number, inQty: number, inAmountCents: number): { qty: number; amountCents: number; avgCostCents: number }
export function calcMovingAverageOutbound(oldQty: number, oldAmountCents: number, outQty: number): number
