/**
 * 商品 mock handlers: products, product_sku, product_spu, product_price, product_price_log
 */
import { state, pendingProduct, result, Row } from "./mock-db-state";

const mockUnits: Row[] = [];
let mockUnitSeq = 1;

function ensureMockBaseUnit(product: Row): Row {
  const skuId = Number(product.skuId);
  const existing = mockUnits.find((u) => Number(u.skuId) === skuId && Number(u.isBase) === 1);
  if (existing) return existing;
  const base: Row = {
    id: mockUnitSeq++,
    skuId,
    unitName: product.baseUnit || "瓶",
    ratio: 1,
    barcode: product.barcode ?? null,
    retailPrice: product.retailPrice ?? null,
    wholesalePrice: product.wholesalePrice ?? null,
    storePrice: product.storePrice ?? null,
    miniappPrice: product.miniappPrice ?? null,
    isBase: 1,
    sortNo: 0
  };
  mockUnits.push(base);
  return base;
}

export const queryHandlers: Array<(s: string, params: unknown[]) => Row[] | null> = [
  // 商品保存存在性校验（updateProduct 读取原 SPU 行）
  (s, params) => {
    if (/^select \* from t_product_spu where id = \?/.test(s)) {
      const spuId = Number(params[0]);
      const product = state.products.find((p) => Number(p.spuId) === spuId);
      return product ? [{
        ...product,
        id: product.spuId,
        category_id: product.categoryId ?? null,
        brand: product.brandName ?? null,
        brand_id: product.brandId ?? null,
        enabled: product.enabled ?? 1,
        shelfLifeOn: product.shelfLifeOn ?? 1,
        batchOn: product.batchOn ?? 0
      }] : [];
    }
    return null;
  },

  // SKU 保存存在性校验（updateSku 读取原 SKU 行）
  (s, params) => {
    if (/^select id from t_product_sku where id = \?/.test(s)) {
      const skuId = Number(params[0]);
      const product = state.products.find((p) => Number(p.skuId) === skuId);
      return product ? [{ id: product.skuId }] : [];
    }
    return null;
  },

  // product_spu detail（GET /admin/products/:spuId）
  (s, params) => {
    if (s.includes("from t_product_spu p") && s.includes("where p.id = ?") && !s.includes("from t_product_sku")) {
      const spuId = Number(params[0]);
      const product = state.products.find((p) => Number(p.spuId) === spuId);
      if (!product) return [];
      const category = state.productCategories.find((c) => Number(c.id) === Number(product.categoryId));
      const asJson = (value: unknown, fallback: unknown) => {
        if (value == null || value === "") return fallback;
        if (typeof value !== "string") return value;
        try { return JSON.parse(value); } catch { return fallback; }
      };
      return [{
        id: product.spuId,
        spuCode: product.spuCode ?? `SPU-${product.spuId}`,
        name: product.name,
        categoryId: product.categoryId ?? null,
        categoryName: product.categoryName ?? category?.name ?? null,
        allowOnlineSale: product.allowOnlineSale ?? category?.allowOnlineSale ?? 1,
        brandId: product.brandId ?? null,
        brandName: product.brandName ?? null,
        unit: product.unit ?? null,
        specs: product.specs ?? null,
        alcoholContent: product.alcoholContent ?? null,
        origin: product.origin ?? null,
        mainImage: product.mainImage ?? null,
        imageUrls: asJson(product.imageUrls, []),
        detail: product.detail ?? null,
        saleChannels: asJson(product.saleChannels, []),
        sortNo: product.sortNo ?? 0,
        isNew: product.isNew ? 1 : 0,
        isRecommend: product.isRecommend ? 1 : 0,
        enabled: product.enabled ?? 1,
        shelfLifeOn: product.shelfLifeOn ?? 1,
        batchOn: product.batchOn ?? 0,
        description: product.description ?? null,
        marketingTags: asJson(product.marketingTags, []),
        status: product.status ?? "ON_SALE",
        createdAt: product.createdAt ?? new Date().toISOString(),
        updatedAt: product.updatedAt ?? new Date().toISOString()
      }];
    }
    return null;
  },

  // product_sku detail（getProductDetail 的 SKU 列表）
  (s, params) => {
    if (s.includes("from t_product_sku s") && s.includes("where s.spu_id = ?") && s.includes("left join t_product_price")) {
      const spuId = Number(params[0]);
      return state.products
        .filter((product) => Number(product.spuId) === spuId)
        .map((product) => {
          const inv = state.inventory.find((i) => Number(i.skuId) === Number(product.skuId) && i.stockType === "OFFLINE");
          return {
            id: product.skuId,
            skuCode: product.skuCode ?? `SKU-${product.skuId}`,
            skuName: product.skuName ?? product.name,
            barcode: product.barcode ?? null,
            boxBarcode: product.boxBarcode ?? null,
            volume: product.volume ?? null,
            packaging: product.packaging ?? null,
            baseUnit: product.baseUnit ?? "瓶",
            boxUnit: product.boxUnit ?? "箱",
            boxRatio: product.boxRatio ?? 1,
            temperature: product.temperature ?? "NORMAL",
            traceEnabled: product.traceEnabled ? 1 : 0,
            warningThreshold: product.warningThreshold ?? 0,
            costPrice: Number(product.costPrice ?? 0),
            retailPrice: Number(product.retailPrice ?? 0),
            wholesalePrice: product.wholesalePrice == null ? null : Number(product.wholesalePrice),
            miniappPrice: product.miniappPrice == null ? null : Number(product.miniappPrice),
            storePrice: product.storePrice == null ? null : Number(product.storePrice),
            availableQty: Number(inv?.availableQty ?? product.availableQty ?? 0)
          };
        });
    }
    return null;
  },

  // 单据单位链查询（loadSkuUnitContexts）：t_product_sku LEFT JOIN t_product_sku_unit
  (s, params) => {
    if (s.includes("from t_product_sku s") && s.includes("left join t_product_sku_unit")) {
      const ids = params.slice(0, -1).map(Number);
      const rows: Row[] = [];
      for (const skuId of ids) {
        const product = state.products.find((p) => Number(p.skuId) === skuId);
        if (!product) continue;
        ensureMockBaseUnit(product);
        const units = mockUnits
          .filter((u) => Number(u.skuId) === skuId)
          .sort((a, b) => Number(b.isBase) - Number(a.isBase) || Number(a.sortNo) - Number(b.sortNo));
        if (units.length === 0) {
          rows.push({
            skuId,
            skuName: product.skuName,
            baseUnit: product.baseUnit ?? product.skuName,
            boxUnit: product.boxUnit ?? null,
            boxRatio: product.boxRatio ?? 1,
            unitName: null,
            ratio: null,
            isBase: null,
            sortNo: null,
          });
          continue;
        }
        for (const u of units) {
          rows.push({
            skuId,
            skuName: product.skuName,
            baseUnit: product.baseUnit ?? "瓶",
            boxUnit: product.boxUnit ?? "箱",
            boxRatio: product.boxRatio ?? 1,
            unitName: u.unitName,
            ratio: u.ratio,
            isBase: u.isBase,
            sortNo: u.sortNo,
          });
        }
      }
      return rows;
    }
    return null;
  },

  // 商品单位详情（getProductDetail：按 sku_id IN (...) 查询）
  (s, params) => {
    if (s.includes("from t_product_sku_unit") && s.includes("sku_id in")) {
      const skuIds = params.slice(0, -1).map(Number);
      const rows: Row[] = [];
      for (const skuId of skuIds) {
        const product = state.products.find((p) => Number(p.skuId) === skuId);
        if (product) ensureMockBaseUnit(product);
        const units = mockUnits
          .filter((u) => Number(u.skuId) === skuId)
          .sort((a, b) => Number(b.isBase) - Number(a.isBase) || Number(a.sortNo) - Number(b.sortNo));
        for (const u of units) {
          rows.push({
            id: u.id,
            skuId: u.skuId,
            unitName: u.unitName,
            ratio: u.ratio,
            barcode: u.barcode,
            retailPrice: u.retailPrice,
            wholesalePrice: u.wholesalePrice,
            storePrice: u.storePrice,
            miniappPrice: u.miniappPrice,
            isBase: u.isBase,
            sortNo: u.sortNo
          });
        }
      }
      return rows;
    }
    return null;
  },

  // 单位存在性校验（updateSkuUnit / deleteSkuUnit）
  (s, params) => {
    if (s.includes("from t_product_sku_unit") && s.includes("select id, is_base")) {
      const unitId = Number(params[0]);
      const skuId = Number(params[1]);
      const unit = mockUnits.find((u) => Number(u.id) === unitId && Number(u.skuId) === skuId);
      return unit ? [{ id: unit.id, is_base: unit.isBase }] : [];
    }
    return null;
  },

  // 基础单位存在性校验（ensureBaseSkuUnit）
  (s, params) => {
    if (s.includes("from t_product_sku_unit") && s.includes("is_base = 1 limit 1")) {
      const skuId = Number(params[0]);
      const product = state.products.find((p) => Number(p.skuId) === skuId);
      if (!product) return [];
      const base = ensureMockBaseUnit(product);
      return [{ id: base.id }];
    }
    return null;
  },

  // 同步旧字段单位查询（syncSkuLegacyUnits）
  (s, params) => {
    if (s.includes("from t_product_sku_unit") && s.includes("select unit_name")) {
      const skuId = Number(params[0]);
      return mockUnits
        .filter((u) => Number(u.skuId) === skuId)
        .sort((a, b) => Number(b.isBase) - Number(a.isBase) || Number(a.sortNo) - Number(b.sortNo))
        .map((u) => ({ unit_name: u.unitName, ratio: u.ratio, barcode: u.barcode, is_base: u.isBase }));
    }
    return null;
  },

  // product_category 列表（供收银台分类栏使用）
  (s, _params) => {
    if (s.includes("from t_product_category") || s.includes("from product_category")) {
      return state.productCategories.map((c) => ({
        id: c.id,
        name: c.name,
        parent_id: c.parentId,
        parentId: c.parentId,
        sort_no: c.sortNo,
        sortNo: c.sortNo,
        status: c.status
      }));
    }
    return null;
  },

  // product_sku count
  (s, _params) => {
    if ((s.includes("from t_product_sku") || s.includes("from t_product_sku")) && s.includes("count(*)")) return [{ total: state.products.length }];
    return null;
  },

  // sale_bill_item join t_sale_bill by customer_id
  (s, params) => {
    if ((s.includes("from t_sale_bill_item") || s.includes("from t_sale_bill_item")) && (s.includes("join t_sale_bill") || s.includes("join t_sale_bill")) && s.includes("customer_id")) {
      const memberId = Number(params[0]);
      const skuId = Number(params[1]);
      const bills = state.saleBills.filter((b) => Number(b.customerId ?? b.customer_id) === memberId);
      const records = bills.flatMap((bill) =>
        state.saleBillItems
          .filter((item) => (item.billNo === bill.billNo || item.bill_no === bill.bill_no) && Number(item.skuId ?? item.sku_id) === skuId)
          .map((item) => ({
            skuId: item.skuId,
            skuName: item.skuName,
            unitPrice: item.unitPrice,
            billNo: bill.billNo,
            createdAt: bill.createdAt
          }))
      );
      return records;
    }
    return null;
  },

  // product_sku join t_product_price
  (s, params) => {
    if (s.includes("select s.sku_name") && (s.includes("from t_product_sku s") || s.includes("from t_product_sku s")) && (s.includes("join t_product_price") || s.includes("join t_product_price"))) {
      const product = state.products.find((p) => p.skuId === params[0]);
      return product
        ? [{
            sku_name: product.skuName,
            retail_price: product.retailPrice,
            wholesale_price: product.wholesalePrice,
            miniapp_price: product.miniappPrice,
            store_price: product.storePrice
          }]
        : [];
    }
    return null;
  },

  // product_sku join t_product_spu join t_product_price (product listing)
  (s, _params) => {
    if ((s.includes("from t_product_sku") || s.includes("from t_product_sku")) && (s.includes("join t_product_spu") || s.includes("join t_product_spu")) && (s.includes("join t_product_price") || s.includes("join t_product_price"))) {
      const lowerSql = s.toLowerCase();
      const isNewSearch = lowerSql.includes("trim(coalesce(s.barcode") || lowerSql.includes("exists (");
      // 新查询参数：[tenantId, 6×like, 6×kw, 2×like, pageSize, offset]
      // 旧查询参数：[storeId, tenantId, keyword, %kw%, %kw%, %kw%, barcode, barcode, (categoryId)]
      const keyword = isNewSearch ? String(_params[7] ?? "").trim() : String(_params[2] ?? "");
      const barcode = isNewSearch ? "" : String(_params[6] ?? "");
      const categoryId = isNewSearch ? 0 : Number(_params[8] ?? 0);
      return state.products
        .filter((product) => {
          if (categoryId && Number(product.categoryId) !== categoryId) return false;
          if (barcode) {
            if (String(product.barcode) !== barcode) return false;
          } else if (keyword) {
            const unitBarcodes = mockUnits
              .filter((u) => Number(u.skuId) === Number(product.skuId))
              .map((u) => String(u.barcode ?? ""))
              .join(" ");
            const haystack = `${product.name} ${product.skuName} ${product.skuCode} ${product.barcode ?? ""} ${product.boxBarcode ?? ""} ${unitBarcodes}`.toLowerCase();
            if (!haystack.includes(keyword.toLowerCase())) return false;
          }
          return true;
        })
        .map((product) => {
        const offline = state.inventory.find((inv) => inv.skuId === product.skuId && inv.stockType === "OFFLINE");
        const online = state.inventory.find((inv) => inv.skuId === product.skuId && inv.stockType === "ONLINE");
        return {
          ...product,
          productName: product.name,
          categoryId: product.categoryId,
          storePrice: product.storePrice ?? product.retailPrice,
          availableQty: online?.availableQty ?? 0,
          available_qty: online?.availableQty ?? 0,
          offlineAvailableQty: offline?.availableQty ?? 0
        };
      });
    }
    return null;
  },

  // product_price 查询
  (s, params) => {
    if (s.includes("from t_product_price") || s.includes("from t_product_price")) {
      const skuId = Number(params[0]);
      const product = state.products.find((p) => p.skuId === skuId);
      if (!product) return [];
      return [{
        sku_id: product.skuId,
        cost_price: Number(product.costPrice ?? 0),
        retail_price: Number(product.retailPrice ?? 0),
        wholesale_price: product.wholesalePrice == null ? null : Number(product.wholesalePrice),
        miniapp_price: product.miniappPrice == null ? null : Number(product.miniappPrice),
        store_price: product.storePrice == null ? null : Number(product.storePrice)
      }];
    }
    return null;
  },

  // product_price UPDATE (query handler)
  (s, params) => {
    if (s.startsWith("update t_product_price") || s.startsWith("update t_product_price")) {
      const skuId = Number(params[params.length - 1]);
      const product = state.products.find((p) => p.skuId === skuId);
      if (product) {
        if (params[0] != null) (product as Row).costPrice = Number(params[0]);
        if (params[1] != null) product.retailPrice = Number(params[1]);
        if (params[2] !== undefined) product.wholesalePrice = params[2] == null ? null : Number(params[2]);
        if (params[3] !== undefined) product.miniappPrice = params[3] == null ? null : Number(params[3]);
        if (params[4] !== undefined) (product as Row).storePrice = params[4] == null ? null : Number(params[4]);
      }
      return [];
    }
    return null;
  },
];

export const executeHandlers: Array<(s: string, params: unknown[]) => Row[] | null> = [
  // product_spu UPDATE（商品详情保存：基础信息 / 状态 / 扩展信息开关）
  (s, params) => {
    const matched = s.match(/^update t_product_spu set (.+) where id = \?/);
    if (!matched) return null;
    const columnMap: Record<string, string> = {
      name: "name",
      category_id: "categoryId",
      brand_id: "brandId",
      brand: "brandName",
      unit: "unit",
      specs: "specs",
      main_image: "mainImage",
      image_urls: "imageUrls",
      detail: "detail",
      alcohol_content: "alcoholContent",
      origin: "origin",
      sale_channels: "saleChannels",
      status: "status",
      sort_no: "sortNo",
      is_new: "isNew",
      is_recommend: "isRecommend",
      enabled: "enabled",
      shelf_life_on: "shelfLifeOn",
      batch_on: "batchOn",
      description: "description"
    };
    const updated: Row = {};
    let paramIndex = 0;
    for (const assignment of matched[1].split(",")) {
      const [rawCol, rawExpr] = assignment.split("=").map((part) => part.trim());
      if (rawExpr.includes("?")) {
        const value = params[paramIndex++];
        const key = columnMap[rawCol];
        if (key) updated[key] = value;
      } else if (rawExpr === "now()") {
        updated.updatedAt = new Date().toISOString();
      }
    }
    if (paramIndex === 0) {
      // 纯常量 set（如 status = 'OFF_SALE'）
      const statusMatch = s.match(/^update t_product_spu set status = '([^']+)'/);
      if (statusMatch) updated.status = statusMatch[1];
    }
    const spuId = Number(params[paramIndex]);
    for (const product of state.products) {
      if (Number(product.spuId) === spuId) Object.assign(product, updated);
    }
    return result();
  },

  // product_sku_unit barcode 同步（改 SKU 主条码时同步基础单位行）
  (s, params) => {
    if (/^update t_product_sku_unit set barcode = \? where sku_id = \?/i.test(s)) {
      const barcode = params[0] ?? null;
      const skuId = Number(params[1]);
      for (const u of mockUnits) {
        if (Number(u.skuId) === skuId && Number(u.isBase) === 1) u.barcode = barcode;
      }
      return result();
    }
    return null;
  },

  // product_sku UPDATE（追溯码开关 / 预警阈值 / SKU 档案）
  (s, params) => {
    const matched = s.match(/^update t_product_sku set (.+) where id = \?(?: and tenant_id = \?)?/i);
    if (!matched) return null;
    const columnMap: Record<string, string> = {
      sku_name: "skuName",
      barcode: "barcode",
      volume: "volume",
      packaging: "packaging",
      base_unit: "baseUnit",
      box_unit: "boxUnit",
      box_barcode: "boxBarcode",
      box_ratio: "boxRatio",
      temperature: "temperature",
      trace_enabled: "traceEnabled",
      warning_threshold: "warningThreshold"
    };
    const updated: Row = {};
    let paramIndex = 0;
    for (const assignment of matched[1].split(",")) {
      const [rawCol, rawExpr] = assignment.split("=").map((part) => part.trim());
      if (rawExpr.includes("?")) {
        const value = params[paramIndex++];
        const key = columnMap[rawCol];
        if (key) updated[key] = value;
      } else if (rawExpr === "now()") {
        updated.updatedAt = new Date().toISOString();
      }
    }
    const skuId = Number(params[paramIndex]);
    for (const product of state.products) {
      if (Number(product.skuId) === skuId) Object.assign(product, updated);
    }
    return result();
  },

  // product_sku_unit INSERT（新建商品基础单位 / 新增辅单位）
  (s, params) => {
    if (s.includes("insert into t_product_sku_unit") || s.includes("insert ignore into t_product_sku_unit")) {
      const isAddSelect = s.includes("select ?");
      const skuId = Number(params[0]);
      const unitName = String(params[1] ?? "").trim();
      if (!unitName) return result();
      if (mockUnits.some((u) => Number(u.skuId) === skuId && String(u.unitName) === unitName)) {
        return result();
      }
      const product = state.products.find((p) => Number(p.skuId) === skuId);
      const values = isAddSelect
        ? {
            ratio: params[2],
            barcode: params[3] ?? null,
            retailPrice: params[4] ?? null,
            wholesalePrice: params[5] ?? null,
            storePrice: params[6] ?? null,
            miniappPrice: params[7] ?? null,
            isBase: 0
          }
        : {
            ratio: 1,
            barcode: params[2] ?? null,
            retailPrice: params[3] ?? null,
            wholesalePrice: params[4] ?? null,
            storePrice: params[5] ?? null,
            miniappPrice: params[6] ?? null,
            isBase: 1
          };
      const maxSort = mockUnits
        .filter((u) => Number(u.skuId) === skuId)
        .reduce((max, u) => Math.max(max, Number(u.sortNo) || 0), 0);
      const unit = {
        id: mockUnitSeq++,
        skuId,
        unitName,
        ratio: values.ratio,
        barcode: values.barcode,
        retailPrice: values.retailPrice,
        wholesalePrice: values.wholesalePrice,
        storePrice: values.storePrice,
        miniappPrice: values.miniappPrice,
        isBase: values.isBase,
        sortNo: isAddSelect ? maxSort + 1 : 1
      };
      mockUnits.push(unit);
      if (product && unit.isBase) {
        product.baseUnit = unitName;
      }
      return result(Number(unit.id));
    }
    return null;
  },

  // product_sku_unit UPDATE
  (s, params) => {
    const matched = s.match(/^update t_product_sku_unit set (.+) where id = \?/);
    if (!matched) return null;
    const columnMap: Record<string, string> = {
      unit_name: "unitName",
      ratio: "ratio",
      barcode: "barcode",
      retail_price: "retailPrice",
      wholesale_price: "wholesalePrice",
      store_price: "storePrice",
      miniapp_price: "miniappPrice",
      status: "status"
    };
    const updated: Row = {};
    let paramIndex = 0;
    for (const assignment of matched[1].split(",")) {
      const [rawCol, rawExpr] = assignment.split("=").map((part) => part.trim());
      if (rawExpr.includes("?")) {
        const key = columnMap[rawCol];
        if (key) updated[key] = params[paramIndex];
        paramIndex++;
      }
    }
    const unitId = Number(params[paramIndex]);
    const skuId = Number(params[paramIndex + 1]);
    const unit = mockUnits.find((u) => Number(u.id) === unitId && Number(u.skuId) === skuId);
    if (unit) Object.assign(unit, updated);
    return result();
  },

  // product_sku_unit DELETE
  (s, params) => {
    if (s.startsWith("delete from t_product_sku_unit")) {
      const unitId = Number(params[0]);
      const skuId = Number(params[1]);
      const idx = mockUnits.findIndex((u) => Number(u.id) === unitId && Number(u.skuId) === skuId);
      if (idx >= 0) mockUnits.splice(idx, 1);
      return result();
    }
    return null;
  },

  // product_spu UPDATE status
  (s, params) => {
    if (s.startsWith("update t_product_spu set status") || s.startsWith("update t_product_spu set status")) {
      const status = params[0];
      const spuId = Number(params[1]);
      for (const product of state.products) {
        if (Number(product.spuId) === spuId) product.status = status;
      }
      return result();
    }
    return null;
  },

  // product_price_log INSERT
  (s, params) => {
    if (s.includes("insert into t_product_price_log") || s.includes("insert into t_product_price_log")) {
      state.priceLogs.unshift({
        id: state.priceLogs.length + 1,
        skuId: params[0],
        operatorId: params[1],
        priceType: params[2],
        oldPrice: params[3],
        newPrice: params[4],
        actionType: "UPDATE",
        createdAt: new Date().toISOString()
      });
      return result();
    }
    return null;
  },

  // product_spu INSERT
  (s, params) => {
    if (s.includes("insert into t_product_spu") || s.includes("insert into t_product_spu")) {
      const spuId = state.products.reduce((max, p) => Math.max(max, Number(p.spuId) || 0), 0) + 1;
      pendingProduct.spu = {
        spuId,
        spuCode: params[0],
        name: params[1],
        categoryId: params[2],
        brandId: params[3] ?? null,
        unit: params[4] ?? null,
        specs: params[5] ?? null,
        mainImage: params[6] ?? null,
        imageUrls: params[7] ?? null,
        saleChannels: params[8] ?? null,
        alcoholContent: params[9] ?? null,
        origin: params[10] ?? null,
        sortNo: params[11] ?? 0,
        isNew: params[12] ? 1 : 0,
        isRecommend: params[13] ? 1 : 0,
        description: params[14] ?? null,
        detail: params[15] ?? null,
        status: "DRAFT"
      };
      return result(spuId);
    }
    return null;
  },

  // product_sku INSERT
  (s, params) => {
    if (s.includes("insert into t_product_sku") || s.includes("insert into t_product_sku")) {
      const skuId = state.products.reduce((max, p) => Math.max(max, Number(p.skuId) || 0), 0) + 1;
      pendingProduct.sku = {
        skuId,
        spuId: params[0],
        skuCode: params[1],
        barcode: params[2] ?? null,
        skuName: params[3],
        volume: params[4] ?? null,
        packaging: params[5] ?? null,
        baseUnit: params[6] ?? "瓶",
        boxUnit: params[7] ?? "箱",
        boxRatio: params[8] ?? 1,
        temperature: params[9] ?? "NORMAL",
        traceEnabled: params[10] ? 1 : 0,
        warningThreshold: params[11] ?? 0
      };
      return result(skuId);
    }
    return null;
  },

  // product_price INSERT
  (s, params) => {
    if (s.includes("insert into t_product_price") || s.includes("insert into t_product_price")) {
      if (pendingProduct.spu && pendingProduct.sku) {
        state.products.push({
          spuId: pendingProduct.spu.spuId,
          skuId: pendingProduct.sku.skuId,
          categoryId: pendingProduct.spu.categoryId,
          brandId: pendingProduct.spu.brandId,
          name: pendingProduct.spu.name,
          mainImage: pendingProduct.spu.mainImage,
          imageUrls: pendingProduct.spu.imageUrls,
          saleChannels: pendingProduct.spu.saleChannels,
          unit: pendingProduct.spu.unit,
          specs: pendingProduct.spu.specs,
          alcoholContent: pendingProduct.spu.alcoholContent,
          origin: pendingProduct.spu.origin,
          sortNo: pendingProduct.spu.sortNo,
          isNew: pendingProduct.spu.isNew,
          isRecommend: pendingProduct.spu.isRecommend,
          description: pendingProduct.spu.description,
          detail: pendingProduct.spu.detail,
          skuName: pendingProduct.sku.skuName,
          skuCode: pendingProduct.sku.skuCode,
          barcode: pendingProduct.sku.barcode,
          volume: pendingProduct.sku.volume,
          packaging: pendingProduct.sku.packaging,
          baseUnit: pendingProduct.sku.baseUnit,
          boxUnit: pendingProduct.sku.boxUnit,
          boxRatio: pendingProduct.sku.boxRatio,
          temperature: pendingProduct.sku.temperature,
          traceEnabled: pendingProduct.sku.traceEnabled,
          warningThreshold: pendingProduct.sku.warningThreshold,
          costPrice: Number(params[1] ?? 0),
          retailPrice: Number(params[2] ?? 0),
          wholesalePrice: params[3] != null ? Number(params[3]) : null,
          miniappPrice: params[4] != null ? Number(params[4]) : null,
          storePrice: params[5] != null ? Number(params[5]) : null,
          status: "DRAFT",
          createdAt: new Date().toISOString()
        });
        pendingProduct.spu = undefined;
        pendingProduct.sku = undefined;
      }
      return result();
    }
    return null;
  },

  // product_price UPDATE (execute handler)
  (s, params) => {
    if (s.includes("update t_product_price") || s.includes("update t_product_price")) {
      const skuId = Number(params[params.length - 1]);
      const product = state.products.find((p) => p.skuId === skuId);
      if (product) {
        if (params[1] != null) product.retailPrice = Number(params[1]);
        if (params[2] != null) product.wholesalePrice = Number(params[2]);
        if (params[3] != null) product.miniappPrice = Number(params[3]);
      }
      return result();
    }
    return null;
  },
];
