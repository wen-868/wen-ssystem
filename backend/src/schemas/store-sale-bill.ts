import { z } from "zod";

export const storeSaleBillItemSchema = z.object({
  skuId: z.number(),
  boxQty: z.number().optional(),
  bottleQty: z.number().optional(),
  quantity: z.number().optional(),
  totalBottleQty: z.number().optional(),
  inputUnit: z.string().optional(),
  inputQty: z.number().optional(),
  unitPrice: z.number().optional(),
  mainUnit: z.string().optional(),
  mainFactor: z.number().optional(),
  priceType: z.enum(["RETAIL", "WHOLESALE", "STORE"]).optional(),
  spec: z.string().optional(),
  unit: z.string().optional(),
  barcode: z.string().optional(),
  remark: z.string().optional(),
  discount: z.number().optional(),
  traceCodes: z.array(z.string()).optional()
}).transform((item: any, ctx: any) => {
  const totalBottleQty = item.totalBottleQty ?? item.quantity;
  const hasInputUnitQty = !!item.inputUnit && Number(item.inputQty) > 0;
  const hasLegacyQty = (Number(item.boxQty) > 0) || (Number(item.bottleQty) > 0) || (totalBottleQty != null && totalBottleQty > 0);
  if (!hasInputUnitQty && !hasLegacyQty) {
    ctx.addIssue({ code: z.ZodIssueCode.custom, message: "录入单位数量或 totalBottleQty 必须大于 0" });
    return z.NEVER;
  }
  return {
    skuId: item.skuId,
    boxQty: item.boxQty ?? 0,
    bottleQty: item.bottleQty ?? item.quantity ?? totalBottleQty ?? 0,
    totalBottleQty: totalBottleQty ?? 0,
    inputUnit: item.inputUnit,
    inputQty: item.inputQty,
    unitPrice: item.unitPrice,
    mainUnit: item.mainUnit,
    mainFactor: item.mainFactor,
    priceType: item.priceType,
    spec: item.spec,
    unit: item.unit,
    barcode: item.barcode,
    remark: item.remark,
    discount: item.discount,
    traceCodes: item.traceCodes,
  };
});

export function normalizeStoreSaleBillItem(input: unknown) {
  return storeSaleBillItemSchema.parse(input);
}
