/**
 * 主数据基础仓库：商品 SPU/SKU/动态单位链、库存快照、客户、供应商
 * 单位名/因子/主单位/单位条码均为记录级数据（不写死瓶/箱/件）。
 */
import { nowIso, type LocalDatabase } from '../db/types'
import { assertTenantId } from '../session-scope'

export interface ProductSkuInput {
    skuId: number
    skuName?: string
    barcode?: string
    boxBarcode?: string
    price?: number
    status?: number
    units: Array<{ name: string; baseFactor: number; isBase?: boolean; isMain?: boolean; barcode?: string; price?: number }>
}

export interface ProductInput {
    spuId: number
    name?: string
    category?: string
    brand?: string
    origin?: string
    spec?: string
    status?: number
    skus: ProductSkuInput[]
}

/** 事务内 upsert 一个商品（SPU + SKU + 完整单位链） */
export async function upsertProduct(db: LocalDatabase, tenantId: string, product: ProductInput): Promise<void> {
    const tenant = assertTenantId(tenantId)
    const now = nowIso()
    await db.transaction(async (tx) => {
        await tx.execute(
            `INSERT INTO zx_product_spu (tenant_id, spu_id, name, category, brand, origin, spec, status, updated_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
             ON CONFLICT(tenant_id, spu_id) DO UPDATE SET
                name = excluded.name, category = excluded.category, brand = excluded.brand, origin = excluded.origin,
                spec = excluded.spec, status = excluded.status, updated_at = excluded.updated_at`,
            [
                tenant,
                product.spuId,
                product.name ?? null,
                product.category ?? null,
                product.brand ?? null,
                product.origin ?? null,
                product.spec ?? null,
                product.status ?? 1,
                now,
            ],
        )
        for (const sku of product.skus || []) {
            await tx.execute(
                `INSERT INTO zx_product_sku (tenant_id, sku_id, spu_id, sku_name, barcode, box_barcode, price, status, updated_at)
                 VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                 ON CONFLICT(tenant_id, sku_id) DO UPDATE SET
                    spu_id = excluded.spu_id, sku_name = excluded.sku_name, barcode = excluded.barcode, box_barcode = excluded.box_barcode,
                    price = excluded.price, status = excluded.status, updated_at = excluded.updated_at`,
                [
                    tenant,
                    sku.skuId,
                    product.spuId,
                    sku.skuName ?? product.name ?? null,
                    sku.barcode ?? null,
                    sku.boxBarcode ?? null,
                    sku.price ?? null,
                    sku.status ?? 1,
                    now,
                ],
            )
            await tx.execute('DELETE FROM zx_product_sku_unit WHERE tenant_id = ? AND sku_id = ?', [tenant, sku.skuId])
            for (const unit of sku.units || []) {
                await tx.execute(
                    `INSERT INTO zx_product_sku_unit (tenant_id, sku_id, unit_name, base_factor, is_base, is_main, unit_barcode, price)
                     VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
                    [
                        tenant,
                        sku.skuId,
                        String(unit.name ?? ''),
                        Number(unit.baseFactor) || 1,
                        unit.isBase ? 1 : 0,
                        unit.isMain ? 1 : 0,
                        unit.barcode ?? null,
                        unit.price ?? null,
                    ],
                )
            }
        }
    })
}

export interface ProductSkuDetail {
    skuId: number
    spuId: number | null
    skuName: string | null
    barcode: string | null
    boxBarcode: string | null
    price: number | null
    status: number
    units: Array<{ name: string; baseFactor: number; isBase: boolean; isMain: boolean; barcode?: string | null; price?: number | null }>
}

interface SkuDbRow {
    tenant_id: string
    sku_id: number | string
    spu_id: number | string | null
    sku_name: string | null
    barcode: string | null
    box_barcode: string | null
    price: number | string | null
    status: number | string
}

interface UnitDbRow {
    unit_name: string
    base_factor: number | string
    is_base: number | string
    is_main: number | string
    unit_barcode: string | null
    price: number | string | null
}

async function hydrateSku(db: LocalDatabase, tenant: string, row: SkuDbRow): Promise<ProductSkuDetail> {
    const skuId = Number(row.sku_id)
    const unitRows = await db.query<UnitDbRow>(
        'SELECT unit_name, base_factor, is_base, is_main, unit_barcode, price FROM zx_product_sku_unit WHERE tenant_id = ? AND sku_id = ? ORDER BY base_factor ASC',
        [tenant, skuId],
    )
    return {
        skuId,
        spuId: row.spu_id === null ? null : Number(row.spu_id),
        skuName: row.sku_name,
        barcode: row.barcode,
        boxBarcode: row.box_barcode,
        price: row.price === null ? null : Number(row.price),
        status: Number(row.status ?? 1),
        units: (unitRows || []).map((unit) => ({
            name: unit.unit_name,
            baseFactor: Number(unit.base_factor),
            isBase: Number(unit.is_base) === 1,
            isMain: Number(unit.is_main) === 1,
            barcode: unit.unit_barcode,
            price: unit.price === null ? null : Number(unit.price),
        })),
    }
}

export async function getProductSku(db: LocalDatabase, tenantId: string, skuId: number): Promise<ProductSkuDetail | null> {
    const tenant = assertTenantId(tenantId)
    const rows = await db.query<SkuDbRow>(
        'SELECT tenant_id, sku_id, spu_id, sku_name, barcode, box_barcode, price, status FROM zx_product_sku WHERE tenant_id = ? AND sku_id = ?',
        [tenant, skuId],
    )
    if (!rows || rows.length === 0) return null
    return hydrateSku(db, tenant, rows[0])
}

export async function findSkuByBarcode(db: LocalDatabase, tenantId: string, barcode: string): Promise<ProductSkuDetail | null> {
    const tenant = assertTenantId(tenantId)
    const rows = await db.query<SkuDbRow>(
        'SELECT tenant_id, sku_id, spu_id, sku_name, barcode, box_barcode, price, status FROM zx_product_sku WHERE tenant_id = ? AND barcode = ? LIMIT 1',
        [tenant, barcode],
    )
    if (!rows || rows.length === 0) return null
    return hydrateSku(db, tenant, rows[0])
}

export async function listProductSkus(
    db: LocalDatabase,
    tenantId: string,
    options: { limit?: number; offset?: number } = {},
): Promise<ProductSkuDetail[]> {
    const tenant = assertTenantId(tenantId)
    const limit = Math.max(1, Math.min(10000, Math.floor(Number(options.limit ?? 200))))
    const offset = Math.max(0, Math.floor(Number(options.offset ?? 0)))
    const rows = await db.query<SkuDbRow>(
        'SELECT tenant_id, sku_id, spu_id, sku_name, barcode, box_barcode, price, status FROM zx_product_sku WHERE tenant_id = ? ORDER BY sku_id ASC LIMIT ? OFFSET ?',
        [tenant, limit, offset],
    )
    const result: ProductSkuDetail[] = []
    for (const row of rows || []) result.push(await hydrateSku(db, tenant, row))
    return result
}

export async function upsertInventorySnapshot(
    db: LocalDatabase,
    tenantId: string,
    snapshot: { storeId: number; skuId: number; stockType?: string; physicalQty: number; availableQty: number },
): Promise<void> {
    const tenant = assertTenantId(tenantId)
    await db.execute(
        `INSERT INTO zx_inventory_snapshot (tenant_id, store_id, sku_id, stock_type, physical_qty, available_qty, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(tenant_id, store_id, sku_id, stock_type) DO UPDATE SET
            physical_qty = excluded.physical_qty, available_qty = excluded.available_qty, updated_at = excluded.updated_at`,
        [tenant, snapshot.storeId, snapshot.skuId, snapshot.stockType || 'OFFLINE', Number(snapshot.physicalQty) || 0, Number(snapshot.availableQty) || 0, nowIso()],
    )
}

export async function getInventoryAvailable(
    db: LocalDatabase,
    tenantId: string,
    storeId: number,
    skuId: number,
    stockType = 'OFFLINE',
): Promise<number | null> {
    const tenant = assertTenantId(tenantId)
    const rows = await db.query<{ available_qty: number | string }>(
        'SELECT available_qty FROM zx_inventory_snapshot WHERE tenant_id = ? AND store_id = ? AND sku_id = ? AND stock_type = ?',
        [tenant, storeId, skuId, stockType],
    )
    return rows && rows.length > 0 ? Number(rows[0].available_qty) : null
}

export async function upsertCustomer(
    db: LocalDatabase,
    tenantId: string,
    customer: { customerId: number; name?: string; mobile?: string; category?: string; priceTier?: string; remark?: string },
): Promise<void> {
    const tenant = assertTenantId(tenantId)
    await db.execute(
        `INSERT INTO zx_customer (tenant_id, customer_id, name, mobile, category, price_tier, remark, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(tenant_id, customer_id) DO UPDATE SET name = excluded.name, mobile = excluded.mobile, category = excluded.category,
            price_tier = excluded.price_tier, remark = excluded.remark, updated_at = excluded.updated_at`,
        [tenant, customer.customerId, customer.name ?? null, customer.mobile ?? null, customer.category ?? null, customer.priceTier ?? null, customer.remark ?? null, nowIso()],
    )
}

export async function upsertSupplier(
    db: LocalDatabase,
    tenantId: string,
    supplier: { supplierId: number; name?: string; contact?: string; mobile?: string; remark?: string },
): Promise<void> {
    const tenant = assertTenantId(tenantId)
    await db.execute(
        `INSERT INTO zx_supplier (tenant_id, supplier_id, name, contact, mobile, remark, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(tenant_id, supplier_id) DO UPDATE SET name = excluded.name, contact = excluded.contact, mobile = excluded.mobile,
            remark = excluded.remark, updated_at = excluded.updated_at`,
        [tenant, supplier.supplierId, supplier.name ?? null, supplier.contact ?? null, supplier.mobile ?? null, supplier.remark ?? null, nowIso()],
    )
}
