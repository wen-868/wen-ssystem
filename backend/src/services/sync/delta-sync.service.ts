/**
 * 增量同步服务 — 用于 App 端离线 SQLite 增量同步
 *
 * 提供 4 个核心函数：
 *  - getProductDelta：增量商品变更（SPU/SKU/完整单位链/价格/库存联合查询）
 *  - getInventoryDelta：增量库存变更
 *  - getMemberDelta：增量客户变更
 *  - submitOfflineOrders：批量提交离线销售单（复用真实销售领域服务 + 服务端幂等）
 *
 * 同步策略：since 时间戳增量拉取，按 (changed_at, id) 游标分页，同一 updated_at 组不拆页。
 * 所有查询使用 queryWithTenant 实现租户隔离。
 *
 * 相关表：
 *  - t_product_sku / t_product_spu / t_product_price / t_product_sku_unit / t_inventory_balance
 *  - t_product_category / t_brand
 *  - t_member
 *  - t_sale_bill / t_sale_bill_item / t_sync_idempotency
 */
import { queryWithTenant } from "../../shared/db";
import { AppError } from "../../shared/app-error";
import { rowErrorMessage } from "../../shared/db-error-message";
import logger from "../../shared/logger";
import type { RowDataPacket } from "mysql2";
import { createSaleBill } from "../store/sale-bill.service";
import { loadSkuUnitContexts, resolveSkuLine } from "../../shared/unit-calc";
import {
  executeSyncIdempotent,
  hashSyncPayload,
  SYNC_IDEMPOTENCY_ACTION_OFFLINE_ORDER,
  SyncIdempotencyError,
} from "./sync-idempotency.service";

// ==================== 数据库行接口定义 ====================

/** 商品增量查询行 — 联合 t_product_sku / t_product_spu / t_product_price 与单位链/库存子查询 */
interface ProductDeltaRow {
    skuId: number;
    spuId: number;
    skuCode: string;
    barcode: string | null;
    skuName: string;
    volume: string | null;
    packaging: string | null;
    baseUnit: string;
    boxUnit: string;
    boxRatio: number;
    temperature: string;
    traceEnabled: number;
    skuStatus: number;
    warningThreshold: number;
    skuUpdatedAt: string | Date;
    spuCode: string | null;
    spuName: string;
    categoryId: number;
    brandId: number | null;
    mainImage: string | null;
    spuStatus: string;
    spuEnabled?: number | null;
    spuUnit?: string | null;
    origin: string | null;
    specs: string | null;
    alcoholContent: string | null;
    categoryName: string | null;
    brandName: string | null;
    retailPrice: number | string;
    wholesalePrice: number | string | null;
    costPrice: number | string;
    miniappPrice: number | string | null;
    storePrice: number | string | null;
    priceUpdatedAt: string | Date | null;
    deletedAt: string | null;
    updatedAt: string | Date;
}

/** SKU 单位链行 — t_product_sku_unit */
interface ProductUnitRow {
    skuId: number;
    unitName: string;
    ratio: number | string;
    barcode: string | null;
    retailPrice: number | string | null;
    wholesalePrice: number | string | null;
    storePrice: number | string | null;
    miniappPrice: number | string | null;
    isBase: number | string | boolean;
    sortNo: number | string | null;
    status: number | string | null;
    updatedAt: string | Date | null;
}

/** 库存余额行 — t_inventory_balance */
interface InventoryBalanceRow {
    storeId: number;
    skuId: number;
    stockType: string;
    physicalQty: number | string;
    lockedQty: number | string;
    availableQty: number | string;
    updatedAt: string | Date;
}

/** 库存增量查询行 — t_inventory_balance JOIN t_product_sku */
interface InventoryDeltaRow {
    storeId: number;
    skuId: number;
    stockType: string;
    physicalQty: number;
    lockedQty: number;
    availableQty: number;
    updatedAt: string | Date;
    skuName: string | null;
}

/** 客户增量查询行 — t_member */
interface MemberDeltaRow {
    memberId: number;
    name: string | null;
    mobile: string;
    customerType: string;
    settlementType: string;
    points: number;
    levelCode: string | null;
    status: number;
    updatedAt: string | Date;
}

// ==================== 类型定义 ====================

/** 增量同步响应 */
export interface SyncDeltaResponse<T = unknown> {
    /** 本次请求的 since 值 */
    since: string;
    /** 本次返回数据的最新时间戳 */
    until: string;
    /** 是否还有更多数据 */
    hasMore: boolean;
    /** 变更条目列表 */
    changes: Array<{
        /** 变更动作：UPSERT 新增/更新、DELETE 删除、STATUS_CHANGE 状态变更 */
        action: "UPSERT" | "DELETE" | "STATUS_CHANGE";
        /** SKU ID（商品/库存场景）或 0（客户场景） */
        skuId: number;
        /** SPU ID（商品场景）或 0 */
        spuId: number;
        /** 变更数据（DELETE 时无） */
        data?: T;
    }>;
}

/** SKU 完整单位链行（t_product_sku_unit 全字段） */
export interface ProductUnitDeltaData {
    unitName: string;
    ratio: number;
    isBase: boolean;
    barcode: string | null;
    retailPrice: number | null;
    wholesalePrice: number | null;
    storePrice: number | null;
    miniappPrice: number | null;
    sortNo: number;
    status: number;
    updatedAt: string | null;
}

/** 商品增量附带库存快照（按门店） */
export interface InventorySnapshotData {
    storeId: number;
    stockType: string;
    physicalQty: number;
    lockedQty: number;
    availableQty: number;
    updatedAt: string;
}

/** 商品增量数据 */
export interface ProductDeltaData {
    skuId: number;
    spuId: number;
    skuCode: string;
    barcode: string | null;
    /** 箱条码：取单位链中箱单位（boxUnit）行的 barcode，未配置时为 null */
    boxBarcode: string | null;
    skuName: string;
    volume: string | null;
    packaging: string | null;
    baseUnit: string;
    boxUnit: string;
    boxRatio: number;
    temperature: string;
    traceEnabled: number;
    status: number;
    spuCode: string | null;
    spuName: string;
    categoryId: number;
    categoryName: string | null;
    brandId: number | null;
    brandName: string | null;
    origin: string | null;
    specs: string | null;
    alcoholContent: string | null;
    spuUnit: string | null;
    spuEnabled: number | null;
    /** SPU 状态：DRAFT/ON_SALE/OFF_SALE/DELETED */
    spuStatus: string;
    mainImage: string | null;
    retailPrice: number;
    wholesalePrice: number | null;
    costPrice: number;
    miniappPrice: number | null;
    storePrice: number | null;
    /** 商品增量附带的库存快照（storeId 给定=该门店，未给定=全部门店） */
    inventory: InventorySnapshotData[];
    inventoryScope: "STORE" | "ALL_STORES";
    storeId: number | null;
    /** 与 inventory 配套的可用库存合计（未传 storeId 时为全门店合计） */
    availableQty: number;
    warningThreshold: number;
    updatedAt: string;
    /** 完整单位链（t_product_sku_unit 全部单位行，按 is_base/sort_no/id 排序） */
    units: ProductUnitDeltaData[];
}

/** 库存增量数据 */
export interface InventoryDeltaData {
    storeId: number;
    skuId: number;
    skuName: string | null;
    stockType: string;
    physicalQty: number;
    lockedQty: number;
    availableQty: number;
    updatedAt: string;
}

/** 客户增量数据 */
export interface MemberDeltaData {
    memberId: number;
    name: string | null;
    mobile: string;
    customerType: string;
    settlementType: string;
    points: number;
    levelCode: string | null;
    status: number;
    updatedAt: string;
}

/** 离线销售单明细（App 端提交，兼容旧 boxQty/bottleQty/totalBottleQty 字段） */
export interface OfflineOrderItem {
    skuId: number;
    skuName?: string;
    /** 录入单位（基础单位或该 SKU 已配置的辅单位，如 箱/件/提） */
    unit?: string;
    /** 移动端原始录入单位（与 unit 同值；服务端单位链换算优先使用 inputUnit + inputQty） */
    inputUnit?: string;
    /** 移动端原始录入数量（不得被 quantity 别名覆盖/丢弃） */
    inputQty?: number;
    boxQty?: number;
    bottleQty?: number;
    /** bottleQty 的兼容别名；与 bottleQty 同时存在时优先取 quantity */
    quantity?: number;
    /** 客户端汇总数量：服务端忽略，按真实单位链重算 */
    totalBottleQty?: number;
    unitPrice?: number;
    priceType?: string;
    /** 客户端行小计：服务端忽略，按 服务端单价 × 服务端基准数量 重算 */
    subtotalAmount?: number;
    spec?: string;
    barcode?: string;
    remark?: string;
    discount?: number;
    traceCodes?: string[];
}

/** 离线销售单（App 端提交） */
export interface OfflineOrder {
    /** 稳定幂等键（优先）；兼容旧 draftNo / clientId */
    idempotencyKey?: string;
    clientId?: string;
    /** App 端本地草稿单号（兼容旧调用；用作幂等键兜底） */
    draftNo?: string;
    customerName?: string;
    customerMobile?: string;
    customerId?: number;
    discountAmount?: number;
    roundingAmount?: number;
    saleType?: "CASH" | "CREDIT";
    dueDate?: string;
    internalRemark?: string;
    items: OfflineOrderItem[];
    /** 客户端合计金额：服务端忽略，不得作为落账权威 */
    totalAmount?: number;
    remark?: string;
    /** 离线创建时间（ISO 8601） */
    createdAt?: string;
}

/** 离线订单批量请求 */
export interface OfflineOrderBatch {
    orders: OfflineOrder[];
}

/** 离线订单单条结果 */
export interface OfflineOrderResult {
    /** App 端本地草稿单号（兼容旧字段） */
    draftNo: string;
    clientId?: string;
    idempotencyKey?: string;
    /** 是否成功 */
    success: boolean;
    /** 是否命中幂等记录重放（true=未重复写库） */
    replayed?: boolean;
    /** 成功时返回服务端正式单号 */
    billNo?: string;
    storeId?: number;
    businessStatus?: string;
    collectionStatus?: string;
    fulfillmentStatus?: string;
    goodsAmount?: number;
    receivableAmount?: number;
    receivedAmount?: number;
    unreceivedAmount?: number;
    items?: Array<{
        skuId: number;
        skuName: string;
        boxQty: number;
        bottleQty: number;
        totalBottleQty: number;
        unitPrice: number;
        subtotalAmount: number;
        unit?: string | null;
        priceType?: string;
        /** R1：服务端按数据库完整单位链重算后的原始录入单位/数量与主单位/基准数量快照 */
        inputUnit?: string | null;
        inputQty?: number;
        baseQty?: number;
        mainUnit?: string | null;
        mainFactor?: number;
        factorSnapshot?: number;
        units?: Array<{ name: string; baseFactor: number; isBase: boolean; isMain: boolean }>;
    }>;
    /** 失败时稳定错误码（PAYLOAD_MISMATCH / INSUFFICIENT_STOCK / SKU_UNAVAILABLE 等） */
    errorCode?: string;
    /** 失败时中文提示 */
    errorMsg?: string;
}

/** 离线订单批量提交响应 */
export interface OfflineOrderBatchResult {
    totalCount: number;
    successCount: number;
    failureCount: number;
    results: OfflineOrderResult[];
}

/** 服务端认证上下文（由控制器从 req.user/req.tenantId 解析，不采信客户端伪造） */
export interface OfflineOrderContext {
    storeId?: number | null;
    username?: string | null;
    realName?: string | null;
}

// ==================== 内部辅助函数 ====================

/**
 * 判定商品变更动作
 *  - deletedAt 非空 或 spuStatus = 'DELETED' → DELETE
 *  - skuStatus = 0 / spuStatus = 'OFF_SALE' / spuEnabled = 0 → STATUS_CHANGE
 *  - 其他 → UPSERT
 */
function determineProductAction(row: {
    deletedAt: string | null;
    skuStatus: number;
    spuStatus: string;
    spuEnabled?: number | null;
}): "UPSERT" | "DELETE" | "STATUS_CHANGE" {
    if (row.deletedAt || row.spuStatus === "DELETED") return "DELETE";
    if (
        Number(row.skuStatus) === 0 ||
        row.spuStatus === "OFF_SALE" ||
        (row.spuEnabled !== undefined && row.spuEnabled !== null && Number(row.spuEnabled) === 0)
    ) {
        return "STATUS_CHANGE";
    }
    return "UPSERT";
}

function toNullableNumber(value: unknown): number | null {
    if (value === null || value === undefined || value === "") return null;
    const n = Number(value);
    return Number.isFinite(n) ? n : null;
}

function roundQty(value: number): number {
    return Math.round(value * 1e6) / 1e6;
}

/** 构造 ProductDeltaData（含完整单位链与库存快照） */
function buildProductDeltaData(
    row: ProductDeltaRow,
    units: ProductUnitDeltaData[],
    inventory: InventorySnapshotData[],
    storeId: number | null
): ProductDeltaData {
    const boxUnit = String(row.boxUnit ?? "箱");
    const boxBarcode = units.find((u) => u.unitName === boxUnit)?.barcode ?? null;
    const availableQty = roundQty(inventory.reduce((sum, inv) => sum + Number(inv.availableQty ?? 0), 0));
    return {
        skuId: Number(row.skuId),
        spuId: Number(row.spuId),
        skuCode: String(row.skuCode ?? ""),
        barcode: row.barcode ?? null,
        boxBarcode,
        skuName: String(row.skuName ?? ""),
        volume: row.volume ?? null,
        packaging: row.packaging ?? null,
        baseUnit: String(row.baseUnit ?? "瓶"),
        boxUnit,
        boxRatio: Number(row.boxRatio ?? 1),
        temperature: String(row.temperature ?? "NORMAL"),
        traceEnabled: Number(row.traceEnabled ?? 0),
        status: Number(row.skuStatus ?? 1),
        spuCode: row.spuCode ?? null,
        spuName: String(row.spuName ?? ""),
        categoryId: Number(row.categoryId ?? 0),
        categoryName: row.categoryName ?? null,
        brandId: toNullableNumber(row.brandId),
        brandName: row.brandName ?? null,
        origin: row.origin ?? null,
        specs: row.specs ?? null,
        alcoholContent: row.alcoholContent ?? null,
        spuUnit: row.spuUnit ?? null,
        spuEnabled: toNullableNumber(row.spuEnabled),
        spuStatus: String(row.spuStatus ?? ""),
        mainImage: row.mainImage ?? null,
        retailPrice: Number(row.retailPrice ?? 0),
        wholesalePrice: row.wholesalePrice == null ? null : Number(row.wholesalePrice),
        costPrice: Number(row.costPrice ?? 0),
        miniappPrice: row.miniappPrice == null ? null : Number(row.miniappPrice),
        storePrice: row.storePrice == null ? null : Number(row.storePrice),
        inventory,
        inventoryScope: storeId != null ? "STORE" : "ALL_STORES",
        storeId: storeId ?? null,
        availableQty,
        warningThreshold: Number(row.warningThreshold ?? 0),
        updatedAt: toIsoUtc(row.updatedAt) ?? String(row.updatedAt ?? ""),
        units,
    };
}

/** 批量加载 SKU 完整单位链（t_product_sku_unit），按 skuId 分组 */
async function loadProductUnitsBySkuIds(
    tenantId: string,
    skuIds: number[]
): Promise<Map<number, ProductUnitDeltaData[]>> {
    const map = new Map<number, ProductUnitDeltaData[]>();
    if (skuIds.length === 0) return map;
    const placeholders = skuIds.map(() => "?").join(", ");
    const rows = await queryWithTenant<ProductUnitRow>(
        `SELECT sku_id AS skuId, unit_name AS unitName, ratio, barcode,
                retail_price AS retailPrice, wholesale_price AS wholesalePrice,
                store_price AS storePrice, miniapp_price AS miniappPrice,
                is_base AS isBase, sort_no AS sortNo, status, updated_at AS updatedAt
         FROM t_product_sku_unit
         WHERE tenant_id = ? AND sku_id IN (${placeholders})
         ORDER BY sku_id ASC, is_base DESC, sort_no ASC, id ASC`,
        [tenantId, ...skuIds],
        tenantId
    );
    for (const row of rows ?? []) {
        const name = String(row?.unitName ?? (row as any)?.unit_name ?? "").trim();
        if (!name) continue;
        const skuId = Number(row.skuId);
        if (!Number.isFinite(skuId)) continue;
        const list = map.get(skuId) ?? [];
        const baseRaw = row.isBase as unknown;
        const isBase = baseRaw === true || Number(baseRaw) === 1;
        list.push({
            unitName: name,
            ratio: Number(row.ratio ?? 0),
            isBase,
            barcode: row.barcode ?? null,
            retailPrice: toNullableNumber(row.retailPrice),
            wholesalePrice: toNullableNumber(row.wholesalePrice),
            storePrice: toNullableNumber(row.storePrice),
            miniappPrice: toNullableNumber(row.miniappPrice),
            sortNo: Number(row.sortNo ?? 0),
            status: Number(row.status ?? 1),
            updatedAt: toIsoUtc(row.updatedAt),
        });
        map.set(skuId, list);
    }
    return map;
}

/** 批量加载商品增量配套的真实库存快照（t_inventory_balance，OFFLINE），按 skuId 分组 */
async function loadInventoryBySkuIds(
    tenantId: string,
    skuIds: number[],
    storeId: number | null
): Promise<Map<number, InventorySnapshotData[]>> {
    const map = new Map<number, InventorySnapshotData[]>();
    if (skuIds.length === 0) return map;
    const placeholders = skuIds.map(() => "?").join(", ");
    const params: unknown[] = [tenantId, ...skuIds];
    let storeCond = "";
    if (storeId != null) {
        storeCond = " AND store_id = ?";
        params.push(storeId);
    }
    const rows = await queryWithTenant<InventoryBalanceRow>(
        `SELECT store_id AS storeId, sku_id AS skuId, stock_type AS stockType,
                physical_qty AS physicalQty, locked_qty AS lockedQty, available_qty AS availableQty,
                updated_at AS updatedAt
         FROM t_inventory_balance
         WHERE tenant_id = ? AND stock_type = 'OFFLINE' AND sku_id IN (${placeholders})${storeCond}
         ORDER BY sku_id ASC, store_id ASC`,
        params,
        tenantId
    );
    for (const row of rows ?? []) {
        const skuId = Number(row.skuId);
        const rid = Number(row.storeId);
        if (!Number.isFinite(skuId) || !Number.isFinite(rid)) continue;
        const list = map.get(skuId) ?? [];
        list.push({
            storeId: rid,
            stockType: String(row.stockType ?? "OFFLINE"),
            physicalQty: Number(row.physicalQty ?? 0),
            lockedQty: Number(row.lockedQty ?? 0),
            availableQty: Number(row.availableQty ?? 0),
            updatedAt: toIsoUtc(row.updatedAt) ?? String(row.updatedAt ?? ""),
        });
        map.set(skuId, list);
    }
    return map;
}

// ==================== 游标分页与时间归一化（S3-80） ====================

/** 探针多取 1 行：用于实测"是否还有下一页"（替代 rows.length === pageSize 的近似判断） */
const CURSOR_PROBE_EXTRA = 1;

/**
 * 兼容参数 `page` 的校验（正整数，缺省 1）
 *
 * 游标模式下 `since` 是唯一游标，`page` 不参与取数；本函数只保留调用契约与校验语义，
 * 归一化结果不进任何 SQL / 窗口计算。
 */
function normalizePage(page: number): void {
    void Math.max(1, Number(page) || 1);
}

/**
 * 归一化为 ISO 8601 UTC 字符串（YYYY-MM-DDTHH:mm:ss.sssZ）
 *
 * 底层驱动/表达式可能返回 JS `Date` 对象、ISO 字符串、MySQL DATETIME 文本（`YYYY-MM-DD HH:mm:ss`）
 * 或时间戳数字，一律归一化后再对外返回——客户端会把上一页的 `until` 原样作为下一页的 `since` 回传。
 */
function toIsoUtc(value: unknown): string | null {
    if (value === null || value === undefined) return null;
    if (value instanceof Date) {
        return Number.isNaN(value.getTime()) ? null : value.toISOString();
    }
    if (typeof value === "number") {
        const fromNumber = new Date(value);
        return Number.isNaN(fromNumber.getTime()) ? null : fromNumber.toISOString();
    }
    const text = String(value).trim();
    if (!text) return null;
    const mysqlDatetime = text.match(/^(\d{4}-\d{2}-\d{2})[ T](\d{2}:\d{2}:\d{2})(\.\d+)?$/);
    if (mysqlDatetime) {
        const fraction = (mysqlDatetime[3] ?? ".").padEnd(4, "0").slice(0, 4);
        const fromMysql = new Date(`${mysqlDatetime[1]}T${mysqlDatetime[2]}${fraction}Z`);
        return Number.isNaN(fromMysql.getTime()) ? null : fromMysql.toISOString();
    }
    const parsed = new Date(text);
    return Number.isNaN(parsed.getTime()) ? null : parsed.toISOString();
}

/** 游标分页所需的三个查询（每个 delta 接口按自己的表结构提供实现） */
interface DeltaCursorQueries<T> {
    /** 探针查询：按 (updated_at, id) 升序取 limit 条 */
    probe: (since: string, limit: number) => Promise<T[]>;
    /** 整页查询：取 updated_at <= boundary 的全部记录（同一 updated_at 整组不拆页） */
    fillTo: (since: string, boundary: string) => Promise<T[]>;
    /** 探针查询：updated_at > boundary 是否还有记录（hasMore 的真值） */
    hasAfter: (since: string, boundary: string) => Promise<boolean>;
    /** 读取该行的变更时间（updated_at，或商品联合查询的 GREATEST(...)） */
    changedAtOf: (row: T) => unknown;
}

/**
 * 游标分页取数：`since` 是唯一游标，`page` 不参与取数
 *
 * 分页规则：
 *  1. 窗口 = `changed_at > since`，排序 `changed_at ASC, id ASC`；
 *  2. 探针多取 1 行实测 `hasMore`，不再用 `rows.length === pageSize` 近似；
 *  3. 第 pageSize 条与第 pageSize+1 条同刻 ⇒ 同刻组被切断 ⇒ 整组补齐（本页行数可大于 pageSize）；
 *  4. `until` = 本页最大 `changed_at`（本页无记录时 = 生效的 `since`），归一化为 ISO 8601。
 */
async function fetchDeltaCursorPage<T>(
    since: string,
    pageSize: number,
    queries: DeltaCursorQueries<T>
): Promise<{ rows: T[]; until: string; hasMore: boolean }> {
    const probeRows = await queries.probe(since, pageSize + CURSOR_PROBE_EXTRA);
    if (probeRows.length === 0) {
        return { rows: [], until: since, hasMore: false };
    }
    if (probeRows.length <= pageSize) {
        const until = toIsoUtc(queries.changedAtOf(probeRows[probeRows.length - 1])) ?? since;
        return { rows: probeRows, until, hasMore: false };
    }

    const boundary = toIsoUtc(queries.changedAtOf(probeRows[pageSize - 1]));
    // 同一 updated_at 的记录必须整组同页：第 pageSize+1 条与第 pageSize 条同刻 ⇒ 补齐整组
    if (boundary !== null && toIsoUtc(queries.changedAtOf(probeRows[pageSize])) === boundary) {
        const rows = await queries.fillTo(since, boundary);
        const hasMore = await queries.hasAfter(since, boundary);
        return { rows, until: boundary, hasMore };
    }

    // 第 pageSize+1 条更晚 ⇒ 本页正好 pageSize 条，且必还有更新的记录（探针实测）
    return { rows: probeRows.slice(0, pageSize), until: boundary ?? since, hasMore: true };
}

// ==================== 1. 商品增量同步 ====================

export interface ProductDeltaOptions {
    /** 指定门店时，商品库存快照与库存变更窗口仅取该门店；未指定时取全部门店合计 */
    storeId?: number | null;
}

/**
 * 获取指定时间之后的商品增量变更
 *
 * 变更时间 = GREATEST(SKU/SPU/价格/单位链(MAX updated_at)/库存(MAX updated_at)的 updated_at) 子查询，
 * 任一维度变化都进入增量窗口。单位链与库存按返回的 SKU 批量补齐，避免多门店库存把同一 SKU 重复展开。
 *
 * @param since ISO 8601 时间戳（空字符串视为 1970-01-01）
 * @param tenantId 租户ID
 * @param page 页码（兼容参数：仅校验，不参与取数）
 * @param pageSize 每页大小
 * @param options.storeId 可选门店过滤
 */
export async function getProductDelta(
    since: string,
    tenantId: string,
    page: number = 1,
    pageSize: number = 100,
    options: ProductDeltaOptions = {}
): Promise<SyncDeltaResponse<ProductDeltaData>> {
    const safeSince = since || "1970-01-01T00:00:00Z";
    const safePageSize = Math.max(1, Math.min(500, Number(pageSize) || 100));
    normalizePage(page);
    const storeId =
        options?.storeId !== undefined && options?.storeId !== null && Number.isFinite(Number(options.storeId))
            ? Number(options.storeId)
            : null;

    // 库存维度：同一 SKU 多门店时用 MAX(updated_at) 子查询，避免多行库存把 SKU 重复展开
    const invChangedSub = storeId != null
        ? `IFNULL((SELECT MAX(ib2.updated_at) FROM t_inventory_balance ib2 WHERE ib2.sku_id = s.id AND ib2.tenant_id = s.tenant_id AND ib2.stock_type = 'OFFLINE' AND ib2.store_id = ?), s.updated_at)`
        : `IFNULL((SELECT MAX(ib2.updated_at) FROM t_inventory_balance ib2 WHERE ib2.sku_id = s.id AND ib2.tenant_id = s.tenant_id AND ib2.stock_type = 'OFFLINE'), s.updated_at)`;
    const changedAt = `GREATEST(
         s.updated_at,
         IFNULL(p.updated_at, s.updated_at),
         IFNULL(pp.updated_at, s.updated_at),
         IFNULL((SELECT MAX(u2.updated_at) FROM t_product_sku_unit u2 WHERE u2.sku_id = s.id AND u2.tenant_id = s.tenant_id), s.updated_at),
         ${invChangedSub}
       )`;
    const deltaSelect = `SELECT
       s.id AS skuId, s.spu_id AS spuId, s.sku_code AS skuCode, s.barcode, s.sku_name AS skuName,
       s.volume, s.packaging, s.base_unit AS baseUnit, s.box_unit AS boxUnit, s.box_ratio AS boxRatio,
       s.temperature, s.trace_enabled AS traceEnabled, s.status AS skuStatus,
       s.warning_threshold AS warningThreshold, s.updated_at AS skuUpdatedAt,
       p.spu_code AS spuCode, p.name AS spuName, p.category_id AS categoryId, p.brand_id AS brandId,
       p.status AS spuStatus, p.enabled AS spuEnabled, p.unit AS spuUnit,
       p.origin AS origin, p.specs AS specs, p.alcohol_content AS alcoholContent,
       p.main_image AS mainImage,
       c.name AS categoryName,
       COALESCE(b.name, p.brand) AS brandName,
       pp.retail_price AS retailPrice, pp.wholesale_price AS wholesalePrice, pp.cost_price AS costPrice,
       pp.miniapp_price AS miniappPrice, pp.store_price AS storePrice, pp.updated_at AS priceUpdatedAt,
       NULL AS deletedAt,
       ${changedAt} AS updatedAt`;
    const invExistsCond = storeId != null
        ? `AND ib.store_id = ? AND ib.updated_at > ?`
        : `AND ib.updated_at > ?`;
    const deltaFrom = `FROM t_product_sku s
     INNER JOIN t_product_spu p ON p.id = s.spu_id AND p.tenant_id = s.tenant_id
     LEFT JOIN t_product_category c ON c.id = p.category_id AND c.tenant_id = p.tenant_id
     LEFT JOIN t_brand b ON b.id = p.brand_id AND b.tenant_id = p.tenant_id
     LEFT JOIN t_product_price pp ON pp.sku_id = s.id AND pp.tenant_id = s.tenant_id
     WHERE s.tenant_id = ?
       AND (
         s.updated_at > ? OR
         p.updated_at > ? OR
         pp.updated_at > ? OR
         EXISTS (SELECT 1 FROM t_product_sku_unit u WHERE u.sku_id = s.id AND u.tenant_id = s.tenant_id AND u.updated_at > ?) OR
         EXISTS (SELECT 1 FROM t_inventory_balance ib WHERE ib.sku_id = s.id AND ib.tenant_id = s.tenant_id AND ib.stock_type = 'OFFLINE' ${invExistsCond})
       )`;

    /** 构造查询 [SELECT 中 changedAt 的 storeId(可选)] + WHERE 参数 */
    const buildParams = (cursorSince: string): unknown[] => {
        const params: unknown[] = [];
        if (storeId != null) params.push(storeId);
        params.push(tenantId, cursorSince, cursorSince, cursorSince, cursorSince);
        if (storeId != null) params.push(storeId);
        params.push(cursorSince);
        return params;
    };
    const changedAtBoundaryParams = storeId != null ? [storeId] : [];

    // 游标取数：page 不参与；ORDER BY 补 id 次级键；同 updated_at 整组不拆页；hasMore 由探针实测
    const { rows, until, hasMore } = await fetchDeltaCursorPage<ProductDeltaRow>(
        safeSince,
        safePageSize,
        {
            probe: (cursorSince, limit) =>
                queryWithTenant<ProductDeltaRow>(
                    `${deltaSelect} ${deltaFrom} ORDER BY updatedAt ASC, s.id ASC LIMIT ?`,
                    [...buildParams(cursorSince), limit],
                    tenantId
                ),
            fillTo: (cursorSince, boundary) =>
                queryWithTenant<ProductDeltaRow>(
                    `${deltaSelect} ${deltaFrom} AND ${changedAt} <= ? ORDER BY updatedAt ASC, s.id ASC`,
                    [...buildParams(cursorSince), ...changedAtBoundaryParams, boundary],
                    tenantId
                ),
            hasAfter: async (cursorSince, boundary) => {
                const probeRows = await queryWithTenant<{ hasMoreRow: number }>(
                    `SELECT 1 AS hasMoreRow ${deltaFrom} AND ${changedAt} > ? LIMIT 1`,
                    [...buildParams(cursorSince), ...changedAtBoundaryParams, boundary],
                    tenantId
                );
                return probeRows.length > 0;
            },
            changedAtOf: (row) => row.updatedAt,
        }
    );

    // 批量补齐单位链与库存快照（同 SKU 多门店库存汇总为一条 SKU 变更）
    const skuIds = [...new Set(rows.map((r) => Number(r.skuId)).filter((id) => Number.isFinite(id)))];
    const unitMap = await loadProductUnitsBySkuIds(tenantId, skuIds);
    const inventoryMap = await loadInventoryBySkuIds(tenantId, skuIds, storeId);

    const changes: SyncDeltaResponse<ProductDeltaData>["changes"] = rows.map((row) => {
        const action = determineProductAction({
            deletedAt: row.deletedAt,
            skuStatus: Number(row.skuStatus),
            spuStatus: String(row.spuStatus ?? ""),
            spuEnabled: row.spuEnabled,
        });
        const skuId = Number(row.skuId);
        return {
            action,
            skuId,
            spuId: Number(row.spuId),
            data: action === "DELETE"
                ? undefined
                : buildProductDeltaData(
                    row,
                    unitMap.get(skuId) ?? [],
                    inventoryMap.get(skuId) ?? [],
                    storeId
                ),
        };
    });

    return { since: safeSince, until, hasMore, changes };
}

// ==================== 2. 库存增量同步 ====================

/**
 * 获取指定时间之后的库存增量变更
 *
 * 读取 t_inventory_balance WHERE updated_at > since，返回库存快照。
 */
export async function getInventoryDelta(
    since: string,
    tenantId: string,
    page: number = 1,
    pageSize: number = 100
): Promise<SyncDeltaResponse<InventoryDeltaData>> {
    const safeSince = since || "1970-01-01T00:00:00Z";
    const safePageSize = Math.max(1, Math.min(500, Number(pageSize) || 100));
    normalizePage(page);

    const deltaSelect = `SELECT
       ib.store_id AS storeId, ib.sku_id AS skuId, ib.stock_type AS stockType,
       ib.physical_qty AS physicalQty, ib.locked_qty AS lockedQty, ib.available_qty AS availableQty,
       ib.updated_at AS updatedAt,
       s.sku_name AS skuName`;
    const deltaFrom = `FROM t_inventory_balance ib
     LEFT JOIN t_product_sku s ON s.id = ib.sku_id AND s.tenant_id = ib.tenant_id
     WHERE ib.tenant_id = ? AND ib.updated_at > ?`;

    // 游标取数：page 不参与；ORDER BY 补 id 次级键；同 updated_at 整组不拆页；hasMore 由探针实测
    const { rows, until, hasMore } = await fetchDeltaCursorPage<InventoryDeltaRow>(
        safeSince,
        safePageSize,
        {
            probe: (cursorSince, limit) =>
                queryWithTenant<InventoryDeltaRow>(
                    `${deltaSelect} ${deltaFrom} ORDER BY ib.updated_at ASC, ib.id ASC LIMIT ?`,
                    [tenantId, cursorSince, limit],
                    tenantId
                ),
            fillTo: (cursorSince, boundary) =>
                queryWithTenant<InventoryDeltaRow>(
                    `${deltaSelect} ${deltaFrom} AND ib.updated_at <= ? ORDER BY ib.updated_at ASC, ib.id ASC`,
                    [tenantId, cursorSince, boundary],
                    tenantId
                ),
            hasAfter: async (cursorSince, boundary) => {
                const probeRows = await queryWithTenant<{ hasMoreRow: number }>(
                    `SELECT 1 AS hasMoreRow ${deltaFrom} AND ib.updated_at > ? LIMIT 1`,
                    [tenantId, cursorSince, boundary],
                    tenantId
                );
                return probeRows.length > 0;
            },
            changedAtOf: (row) => row.updatedAt,
        }
    );

    const changes: SyncDeltaResponse<InventoryDeltaData>["changes"] = rows.map((row) => ({
        action: "UPSERT" as const,
        skuId: Number(row.skuId),
        spuId: 0,
        data: {
            storeId: Number(row.storeId),
            skuId: Number(row.skuId),
            skuName: row.skuName ?? null,
            stockType: String(row.stockType ?? "OFFLINE"),
            physicalQty: Number(row.physicalQty ?? 0),
            lockedQty: Number(row.lockedQty ?? 0),
            availableQty: Number(row.availableQty ?? 0),
            updatedAt: toIsoUtc(row.updatedAt) ?? String(row.updatedAt ?? ""),
        },
    }));

    return { since: safeSince, until, hasMore, changes };
}

// ==================== 3. 客户增量同步 ====================

/**
 * 获取指定时间之后的客户增量变更
 *
 * 读取 t_member WHERE updated_at > since。
 */
export async function getMemberDelta(
    since: string,
    tenantId: string,
    page: number = 1,
    pageSize: number = 100
): Promise<SyncDeltaResponse<MemberDeltaData>> {
    const safeSince = since || "1970-01-01T00:00:00Z";
    const safePageSize = Math.max(1, Math.min(500, Number(pageSize) || 100));
    normalizePage(page);

    const deltaSelect = `SELECT
       id AS memberId, name, mobile, customer_type AS customerType,
       settlement_type AS settlementType, points, level_code AS levelCode,
       status, updated_at AS updatedAt`;
    const deltaFrom = `FROM t_member
     WHERE tenant_id = ? AND updated_at > ?`;

    // 游标取数：page 不参与；ORDER BY 补 id 次级键；同 updated_at 整组不拆页；hasMore 由探针实测
    const { rows, until, hasMore } = await fetchDeltaCursorPage<MemberDeltaRow>(
        safeSince,
        safePageSize,
        {
            probe: (cursorSince, limit) =>
                queryWithTenant<MemberDeltaRow>(
                    `${deltaSelect} ${deltaFrom} ORDER BY updated_at ASC, id ASC LIMIT ?`,
                    [tenantId, cursorSince, limit],
                    tenantId
                ),
            fillTo: (cursorSince, boundary) =>
                queryWithTenant<MemberDeltaRow>(
                    `${deltaSelect} ${deltaFrom} AND updated_at <= ? ORDER BY updated_at ASC, id ASC`,
                    [tenantId, cursorSince, boundary],
                    tenantId
                ),
            hasAfter: async (cursorSince, boundary) => {
                const probeRows = await queryWithTenant<{ hasMoreRow: number }>(
                    `SELECT 1 AS hasMoreRow ${deltaFrom} AND updated_at > ? LIMIT 1`,
                    [tenantId, cursorSince, boundary],
                    tenantId
                );
                return probeRows.length > 0;
            },
            changedAtOf: (row) => row.updatedAt,
        }
    );

    const changes: SyncDeltaResponse<MemberDeltaData>["changes"] = rows.map((row) => {
        const action = Number(row.status) === 0 ? "STATUS_CHANGE" : "UPSERT";
        return {
            action: action as "UPSERT" | "STATUS_CHANGE",
            skuId: 0,
            spuId: 0,
            data: {
                memberId: Number(row.memberId),
                name: row.name ?? null,
                mobile: String(row.mobile ?? ""),
                customerType: String(row.customerType ?? "RETAIL"),
                settlementType: String(row.settlementType ?? "CASH"),
                points: Number(row.points ?? 0),
                levelCode: row.levelCode ?? null,
                status: Number(row.status ?? 1),
                updatedAt: toIsoUtc(row.updatedAt) ?? String(row.updatedAt ?? ""),
            },
        };
    });

    return { since: safeSince, until, hasMore, changes };
}

// ==================== 4. 离线销售单批量提交 ====================

/** 稳定错误码映射（把领域服务的 AppError / 冲突统一映射为同步契约错误码） */
export function mapOfflineOrderError(err: unknown): { code: string; message: string; statusCode: number } {
    if (err instanceof SyncIdempotencyError) {
        return { code: err.code, message: err.message, statusCode: err.statusCode };
    }
    const anyErr = (err ?? {}) as { code?: string; errno?: number; message?: string; statusCode?: number };
    const msg = String(anyErr.message ?? "离线订单提交失败");
    if (anyErr.code === "ER_DUP_ENTRY" || anyErr.errno === 1062) {
        return { code: "DUPLICATE_BILL", message: "该单据号已存在，请勿重复提交", statusCode: 409 };
    }
    if (/库存不足/.test(msg)) {
        return { code: "INSUFFICIENT_STOCK", message: msg, statusCode: 409 };
    }
    if (/SKU不存在|商品不存在|已下架|不可售|OFF_SALE|停用/.test(msg)) {
        return { code: "SKU_UNAVAILABLE", message: msg, statusCode: 409 };
    }
    if (/不支持单位|箱规未配置/.test(msg)) {
        return { code: "INVALID_UNIT", message: msg, statusCode: 400 };
    }
    if (/单价|数量|负数|明细/.test(msg)) {
        return { code: "INVALID_PAYLOAD", message: msg, statusCode: 400 };
    }
    if (/追溯码/.test(msg)) {
        return { code: "TRACE_CODE_INVALID", message: msg, statusCode: 400 };
    }
    return { code: "ORDER_CREATE_FAILED", message: msg, statusCode: anyErr.statusCode ?? 500 };
}

function safeNonNegative(value: unknown, label: string): number {
    if (value === undefined || value === null || value === "") return 0;
    const n = Number(value);
    if (!Number.isFinite(n) || n < 0) throw new AppError(`${label}不能为负数`, 400);
    return n;
}

function normalizeOfflineOrderItems(order: OfflineOrder) {
    if (!Array.isArray(order.items) || order.items.length === 0) {
        throw new AppError("订单明细不能为空", 400);
    }
    return order.items.map((item) => {
        const skuId = Number(item?.skuId);
        if (!Number.isInteger(skuId) || skuId <= 0) {
            throw new AppError("SKU 参数不合法", 400);
        }
        // 保留移动端真实录入单位与数量：createSaleBill/resolveSkuLine 优先按 inputUnit+inputQty
        // 从 t_product_sku_unit 动态单位链换算；缺省时回退旧版 unit+quantity/boxQty+bottleQty 兼容字段。
        const rawInputUnit = item.inputUnit !== undefined && item.inputUnit !== null ? item.inputUnit : item.unit;
        const inputUnit =
            typeof rawInputUnit === "string" && rawInputUnit.trim() ? rawInputUnit.trim() : undefined;
        const rawInputQty = item.inputQty !== undefined && item.inputQty !== null ? item.inputQty : item.quantity;
        const inputQty =
            rawInputQty !== undefined && rawInputQty !== null && Number.isFinite(Number(rawInputQty))
                ? Number(rawInputQty)
                : undefined;
        const bottleQty = item.bottleQty !== undefined && item.bottleQty !== null ? item.bottleQty : item.quantity;
        const unitPrice =
            item.unitPrice === undefined || item.unitPrice === null ? undefined : Number(item.unitPrice);
        if (unitPrice !== undefined && (!Number.isFinite(unitPrice) || unitPrice < 0)) {
            throw new AppError("单价不能为负数", 400);
        }
        return {
            skuId,
            boxQty: Number(item.boxQty ?? 0),
            bottleQty: Number(bottleQty ?? 0),
            // totalBottleQty 不传客户端值：createSaleBill 按完整单位链服务端重算
            totalBottleQty: 0,
            unitPrice,
            priceType: item.priceType,
            spec: item.spec,
            unit: item.unit,
            inputUnit,
            inputQty,
            barcode: item.barcode,
            remark: item.remark,
            discount: item.discount,
            traceCodes: Array.isArray(item.traceCodes) ? item.traceCodes.map(String) : undefined,
        };
    });
}

/**
 * 离线开单库存前置校验（集成适配）：当前基线 createSaleBill 把库存校验/扣减放在收款出库
 * （offlinePayment / paymentOnSaleBill），开单阶段不再校验库存；为保持离线同步契约
 * 「库存不足零副作用（不落单、不占幂等记录）」在同步提交层先按同租户+认证门店校验可用库存。
 * 命中 allow_negative_stock_sale=1/true 时跳过；库存要求复用共享单位链
 * （loadSkuUnitContexts + resolveSkuLine）按 t_product_sku_unit 动态换算每行基准数量后按 SKU 汇总，
 * 与 createSaleBill 使用同一套 resolveSkuLine 算法，不得再用遗留 box_ratio 硬算。
 */
async function assertOfflineOrderStock(
    items: Array<{ skuId: number; boxQty: number; bottleQty: number; inputUnit?: string; inputQty?: number; unit?: string }>,
    tenantId: string,
    storeId: number
): Promise<void> {
    const setting = await queryWithTenant<{ configValue?: string | number | null }>(
        "SELECT config_value AS configValue FROM t_sys_config WHERE config_key = 'allow_negative_stock_sale' AND tenant_id = ? LIMIT 1",
        [tenantId],
        tenantId
    );
    const settingValue = String(setting?.[0]?.configValue ?? "").trim().toLowerCase();
    if (settingValue === "1" || settingValue === "true") return;
    const skuIds = [...new Set(items.map((it) => Number(it.skuId)))].filter((id) => Number.isFinite(id) && id > 0);
    if (skuIds.length === 0) return;
    // fallbackMissing:false —— 本租户不存在的 SKU 不在前置校验报库存不足，交 createSaleBill 抛 SKU_UNAVAILABLE
    const unitContexts = await loadSkuUnitContexts(skuIds, tenantId, { fallbackMissing: false });
    if (unitContexts.size === 0) return;
    const placeholders = skuIds.map(() => "?").join(",");
    const required = new Map<number, number>();
    for (const it of items) {
        const skuId = Number(it.skuId);
        const ctx = unitContexts.get(skuId);
        if (!ctx) continue;
        // 与 createSaleBill 相同的共享换算函数：优先 inputUnit+inputQty，主单位价无关（传 0 只取基准数量）
        const resolved = resolveSkuLine(ctx, it, 0);
        required.set(skuId, (required.get(skuId) ?? 0) + resolved.baseQty);
    }
    const stockRows = await queryWithTenant<{ skuId?: number | string; availableQty?: number | string | null }>(
        `SELECT sku_id AS skuId, COALESCE(SUM(available_qty), 0) AS availableQty
         FROM t_inventory_balance
         WHERE tenant_id = ? AND store_id = ? AND stock_type = 'OFFLINE' AND sku_id IN (${placeholders})
         GROUP BY sku_id`,
        [tenantId, storeId, ...skuIds],
        tenantId
    );
    const stockMap = new Map((stockRows ?? []).map((r) => [Number(r.skuId), Number(r.availableQty) || 0]));
    for (const [skuId, req] of required) {
        if (req <= 0) continue;
        const available = stockMap.get(skuId) ?? 0;
        if (available < req) {
            throw new AppError(`库存不足，无法开单（SKU ${skuId} 可用库存 ${available}，本单合计 ${req}）`, 409);
        }
    }
}

/**
 * 批量提交离线销售单
 *
 *  - 逐条处理，单条失败不影响其他订单（错误隔离）
 *  - 每条订单以服务端 t_sync_idempotency 记录为幂等权威（租户 + 动作 + 幂等键唯一）：
 *    同体重复返回首次成功结果（replayed=true），同键不同体 PAYLOAD_MISMATCH，并发只执行一路
 *  - 实际落单复用 sale-bill.service.createSaleBill：服务端单位链换算、库存锁与汇总校验、
 *    同 SKU 拆行、0 元赠送、金额重算、销售单/明细/进度落库；客户端 totalAmount/subtotalAmount/
 *    totalBottleQty 均不作为落账权威
 *  - 租户/操作人/门店来自认证上下文（tenantId、operatorId、context.storeId），不信任客户端提交
 *
 * @param orders 离线订单列表
 * @param tenantId 租户ID（认证上下文）
 * @param operatorId 操作人ID（认证上下文）
 * @param context 认证上下文补充（storeId/username/realName）
 */
export async function submitOfflineOrders(
    orders: OfflineOrder[],
    tenantId: string,
    operatorId: number,
    context: OfflineOrderContext = {}
): Promise<OfflineOrderBatchResult> {
    const results: OfflineOrderResult[] = [];
    let successCount = 0;
    let failureCount = 0;
    const storeId =
        context.storeId !== undefined && context.storeId !== null && Number.isFinite(Number(context.storeId)) && Number(context.storeId) > 0
            ? Number(context.storeId)
            : 1;

    for (const order of orders) {
        const rawKey = String(
            order?.idempotencyKey ?? order?.clientId ?? order?.draftNo ?? ""
        ).trim();
        const draftNo = String(order?.draftNo ?? "").trim();
        const clientId = String(order?.clientId ?? draftNo ?? rawKey).trim();
        const displayNo = clientId || draftNo || rawKey;

        try {
            if (!order || typeof order !== "object") {
                throw new AppError("离线订单不能为空", 400);
            }
            if (!rawKey) {
                throw new SyncIdempotencyError("IDEMPOTENCY_KEY_REQUIRED", "幂等键不能为空（idempotencyKey/clientId/draftNo 至少提供一个）", 400);
            }
            if (rawKey.length > 128) {
                throw new SyncIdempotencyError("IDEMPOTENCY_KEY_TOO_LONG", "幂等键长度不能超过 128", 400);
            }
            if (!Array.isArray(order.items) || order.items.length === 0) {
                throw new AppError("订单明细不能为空", 400);
            }

            const items = normalizeOfflineOrderItems(order);
            const seedKey = String(order?.clientId ?? order?.draftNo ?? rawKey).trim();
            const payloadHash = hashSyncPayload({
                idempotencyKey: rawKey,
                clientId: seedKey,
                order: { ...order, idempotencyKey: undefined, clientId: undefined, draftNo: undefined },
            });
            const discountAmount = safeNonNegative(order.discountAmount, "优惠金额");
            const roundingAmount = safeNonNegative(order.roundingAmount, "抹零金额");
            const saleType = order.saleType === "CREDIT" ? "CREDIT" : "CASH";

            const outcome = await executeSyncIdempotent<OfflineOrderResult>({
                tenantId,
                action: SYNC_IDEMPOTENCY_ACTION_OFFLINE_ORDER,
                idempotencyKey: rawKey,
                payloadHash,
                execute: async () => {
                    await assertOfflineOrderStock(items, tenantId, storeId);
                    const created = await createSaleBill({
                        storeId,
                        customerId: order.customerId ?? null,
                        customerName: order.customerName,
                        customerMobile: order.customerMobile,
                        discountAmount,
                        roundingAmount,
                        remark: order.remark,
                        internalRemark: order.internalRemark,
                        saleType,
                        dueDate: order.dueDate,
                        items,
                        userId: operatorId,
                        tenantId,
                        operatorId,
                        operatorName: context.realName ?? context.username ?? undefined,
                    });
                    return {
                        draftNo: seedKey,
                        clientId: seedKey,
                        idempotencyKey: rawKey,
                        success: true,
                        replayed: false,
                        billNo: created.billNo,
                        storeId: Number(created.storeId),
                        businessStatus: created.businessStatus,
                        collectionStatus: created.collectionStatus,
                        fulfillmentStatus: (created as { fulfillmentStatus?: string }).fulfillmentStatus ?? undefined,
                        goodsAmount: roundQty(Number((created as any).goodsAmount ?? created.receivableAmount ?? 0)),
                        receivableAmount: Number(created.receivableAmount ?? 0),
                        receivedAmount: Number(created.receivedAmount ?? 0),
                        unreceivedAmount: Number(created.unreceivedAmount ?? 0),
                        items: (created.items ?? []).map((it: any) => ({
                            skuId: Number(it.skuId),
                            skuName: String(it.skuName ?? ""),
                            boxQty: Number(it.boxQty ?? 0),
                            bottleQty: Number(it.bottleQty ?? 0),
                            totalBottleQty: Number(it.totalBottleQty ?? 0),
                            unitPrice: Number(it.unitPrice ?? 0),
                            subtotalAmount: Number(it.subtotalAmount ?? 0),
                            unit: it.unit ?? null,
                            priceType: it.priceType,
                            inputUnit: it.inputUnit ?? null,
                            inputQty: it.inputQty !== undefined && it.inputQty !== null ? Number(it.inputQty) : undefined,
                            baseQty: it.baseQty !== undefined && it.baseQty !== null ? Number(it.baseQty) : undefined,
                            mainUnit: it.mainUnit ?? null,
                            mainFactor: it.mainFactor !== undefined && it.mainFactor !== null ? Number(it.mainFactor) : undefined,
                            factorSnapshot: it.factorSnapshot !== undefined && it.factorSnapshot !== null ? Number(it.factorSnapshot) : undefined,
                            units: Array.isArray(it.units)
                                ? it.units.map((u: any) => ({
                                    name: String(u.name ?? ""),
                                    baseFactor: Number(u.baseFactor ?? 1),
                                    isBase: !!u.isBase,
                                    isMain: !!u.isMain,
                                }))
                                : undefined,
                        })),
                    };
                },
            });

            results.push({ ...outcome.result, replayed: outcome.replayed });
            successCount++;
        } catch (err: unknown) {
            // 错误隔离：单条失败不影响其他订单
            const mapped = mapOfflineOrderError(err);
            let errorMsg = mapped.message;
            if (mapped.code === "ORDER_CREATE_FAILED") {
                errorMsg = rowErrorMessage(err, { dupMessage: "该单据号已存在，请勿重复提交" });
            }
            logger.warn(`[离线订单提交] 失败 idempotencyKey=${rawKey}: ${mapped.code} ${errorMsg}`);
            results.push({
                draftNo: displayNo,
                clientId: displayNo,
                idempotencyKey: rawKey,
                success: false,
                replayed: false,
                errorCode: mapped.code,
                errorMsg,
            });
            failureCount++;
        }
    }

    return {
        totalCount: orders.length,
        successCount,
        failureCount,
        results,
    };
}
