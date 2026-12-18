/**
 * ZXForm 离线库 schema v1（SQLite）
 *
 * 约束：
 *  - 所有业务表携带 tenant_id（退出登录按租户清理）；
 *  - token / 口令 / CSRF / 私钥不落 SQLite（认证秘密继续走既有加密存储）；
 *  - 本地单据保存“原录入信息与快照”（输入单位、输入数量、因子、主单位、基准数量）；
 *  - 模板与记录分离：zx_form_record 一表承载 N 条记录（一份模板 + N 条数据）。
 */

export const SCHEMA_VERSION = 3

/** 所有携带 tenant_id 的业务表（用于租户清理与静态审计） */
export const TENANT_SCOPED_TABLES: readonly string[] = [
    'zx_form_template',
    'zx_form_record',
    'zx_product_spu',
    'zx_product_sku',
    'zx_product_sku_unit',
    'zx_inventory_snapshot',
    'zx_customer',
    'zx_supplier',
    'zx_local_document',
    'zx_local_document_item',
    'zx_outbox',
    'zx_id_map',
    'zx_sync_cursor',
    'zx_conflict',
]

export const SCHEMA_V1_STATEMENTS: readonly string[] = [
    `CREATE TABLE IF NOT EXISTS zx_schema_version (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        version INTEGER NOT NULL,
        updated_at TEXT NOT NULL
    )`,
    `CREATE TABLE IF NOT EXISTS zx_form_template (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tenant_id TEXT NOT NULL,
        form_key TEXT NOT NULL,
        version INTEGER NOT NULL,
        hash TEXT NOT NULL,
        definition_json TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        UNIQUE (tenant_id, form_key, version)
    )`,
    `CREATE TABLE IF NOT EXISTS zx_form_record (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tenant_id TEXT NOT NULL,
        form_key TEXT NOT NULL,
        template_version INTEGER NOT NULL,
        local_id TEXT NOT NULL,
        values_json TEXT NOT NULL,
        status TEXT NOT NULL,
        server_id TEXT,
        server_no TEXT,
        row_version INTEGER,
        updated_at TEXT NOT NULL,
        UNIQUE (tenant_id, form_key, local_id)
    )`,
    'CREATE INDEX IF NOT EXISTS idx_zx_form_record_tenant_form ON zx_form_record (tenant_id, form_key)',
    `CREATE TABLE IF NOT EXISTS zx_product_spu (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tenant_id TEXT NOT NULL,
        spu_id INTEGER NOT NULL,
        name TEXT,
        category TEXT,
        brand TEXT,
        origin TEXT,
        spec TEXT,
        status INTEGER NOT NULL DEFAULT 1,
        updated_at TEXT NOT NULL,
        UNIQUE (tenant_id, spu_id)
    )`,
    `CREATE TABLE IF NOT EXISTS zx_product_sku (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tenant_id TEXT NOT NULL,
        sku_id INTEGER NOT NULL,
        spu_id INTEGER,
        sku_name TEXT,
        barcode TEXT,
        box_barcode TEXT,
        price REAL,
        status INTEGER NOT NULL DEFAULT 1,
        updated_at TEXT NOT NULL,
        UNIQUE (tenant_id, sku_id)
    )`,
    'CREATE INDEX IF NOT EXISTS idx_zx_product_sku_barcode ON zx_product_sku (tenant_id, barcode)',
    `CREATE TABLE IF NOT EXISTS zx_product_sku_unit (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tenant_id TEXT NOT NULL,
        sku_id INTEGER NOT NULL,
        unit_name TEXT NOT NULL,
        base_factor REAL NOT NULL,
        is_base INTEGER NOT NULL DEFAULT 0,
        is_main INTEGER NOT NULL DEFAULT 0,
        unit_barcode TEXT,
        price REAL,
        UNIQUE (tenant_id, sku_id, unit_name)
    )`,
    `CREATE TABLE IF NOT EXISTS zx_inventory_snapshot (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tenant_id TEXT NOT NULL,
        store_id INTEGER NOT NULL,
        sku_id INTEGER NOT NULL,
        stock_type TEXT NOT NULL DEFAULT 'OFFLINE',
        physical_qty REAL NOT NULL DEFAULT 0,
        available_qty REAL NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL,
        UNIQUE (tenant_id, store_id, sku_id, stock_type)
    )`,
    `CREATE TABLE IF NOT EXISTS zx_customer (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tenant_id TEXT NOT NULL,
        customer_id INTEGER NOT NULL,
        name TEXT,
        mobile TEXT,
        category TEXT,
        price_tier TEXT,
        remark TEXT,
        updated_at TEXT NOT NULL,
        UNIQUE (tenant_id, customer_id)
    )`,
    `CREATE TABLE IF NOT EXISTS zx_supplier (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tenant_id TEXT NOT NULL,
        supplier_id INTEGER NOT NULL,
        name TEXT,
        contact TEXT,
        mobile TEXT,
        remark TEXT,
        updated_at TEXT NOT NULL,
        UNIQUE (tenant_id, supplier_id)
    )`,
    `CREATE TABLE IF NOT EXISTS zx_local_document (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tenant_id TEXT NOT NULL,
        client_id TEXT NOT NULL,
        idempotency_key TEXT NOT NULL,
        doc_type TEXT NOT NULL,
        bill_no TEXT,
        status TEXT NOT NULL,
        row_version INTEGER,
        payload_json TEXT NOT NULL,
        server_snapshot_json TEXT,
        error_code TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        UNIQUE (tenant_id, client_id),
        UNIQUE (tenant_id, idempotency_key)
    )`,
    `CREATE TABLE IF NOT EXISTS zx_local_document_item (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tenant_id TEXT NOT NULL,
        client_id TEXT NOT NULL,
        line_no INTEGER NOT NULL,
        sku_id INTEGER NOT NULL,
        input_unit TEXT,
        input_qty REAL,
        input_factor REAL,
        main_unit TEXT,
        main_factor REAL,
        base_qty REAL,
        unit_price REAL,
        amount REAL,
        is_gift INTEGER NOT NULL DEFAULT 0,
        units_snapshot_json TEXT,
        remark TEXT,
        UNIQUE (tenant_id, client_id, line_no)
    )`,
    `CREATE TABLE IF NOT EXISTS zx_outbox (
        idempotency_key TEXT PRIMARY KEY,
        tenant_id TEXT NOT NULL,
        action TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        status TEXT NOT NULL,
        attempts INTEGER NOT NULL DEFAULT 0,
        next_retry_at TEXT,
        last_error TEXT,
        error_code TEXT,
        server_no TEXT,
        server_id TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
    )`,
    'CREATE INDEX IF NOT EXISTS idx_zx_outbox_tenant_status ON zx_outbox (tenant_id, status)',
    `CREATE TABLE IF NOT EXISTS zx_id_map (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tenant_id TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        client_id TEXT NOT NULL,
        server_id TEXT,
        server_no TEXT,
        created_at TEXT NOT NULL,
        UNIQUE (tenant_id, entity_type, client_id)
    )`,
    `CREATE TABLE IF NOT EXISTS zx_sync_cursor (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tenant_id TEXT NOT NULL,
        dataset TEXT NOT NULL,
        cursor TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        UNIQUE (tenant_id, dataset)
    )`,
    `CREATE TABLE IF NOT EXISTS zx_conflict (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tenant_id TEXT NOT NULL,
        idempotency_key TEXT NOT NULL,
        conflict_code TEXT NOT NULL,
        message TEXT,
        server_version TEXT,
        server_snapshot_json TEXT,
        status TEXT NOT NULL DEFAULT 'open',
        resolution_json TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        UNIQUE (tenant_id, idempotency_key)
    )`,
]

/** schema v2：商品档案完整字段扩展（主图/规格/酒精度/五档价格档/单位链排序状态/箱条码与单位条码索引） */
export const SCHEMA_V2_STATEMENTS: readonly string[] = [
    'ALTER TABLE zx_product_spu ADD COLUMN main_image TEXT',
    'ALTER TABLE zx_product_spu ADD COLUMN specs TEXT',
    'ALTER TABLE zx_product_spu ADD COLUMN alcohol_content TEXT',
    'ALTER TABLE zx_product_sku ADD COLUMN sku_code TEXT',
    'ALTER TABLE zx_product_sku ADD COLUMN volume TEXT',
    'ALTER TABLE zx_product_sku ADD COLUMN packaging TEXT',
    'ALTER TABLE zx_product_sku ADD COLUMN base_unit TEXT',
    'ALTER TABLE zx_product_sku ADD COLUMN box_unit TEXT',
    'ALTER TABLE zx_product_sku ADD COLUMN box_ratio REAL',
    'ALTER TABLE zx_product_sku ADD COLUMN temperature TEXT',
    'ALTER TABLE zx_product_sku ADD COLUMN trace_enabled INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE zx_product_sku ADD COLUMN price_tiers_json TEXT',
    'ALTER TABLE zx_product_sku ADD COLUMN warning_threshold REAL',
    'ALTER TABLE zx_product_sku ADD COLUMN main_unit TEXT',
    'ALTER TABLE zx_product_sku_unit ADD COLUMN price_tiers_json TEXT',
    'ALTER TABLE zx_product_sku_unit ADD COLUMN sort_no INTEGER',
    'ALTER TABLE zx_product_sku_unit ADD COLUMN status INTEGER NOT NULL DEFAULT 1',
    'ALTER TABLE zx_inventory_snapshot ADD COLUMN locked_qty REAL NOT NULL DEFAULT 0',
    'CREATE INDEX IF NOT EXISTS idx_zx_product_sku_box_barcode ON zx_product_sku (tenant_id, box_barcode)',
    'CREATE INDEX IF NOT EXISTS idx_zx_product_sku_unit_barcode ON zx_product_sku_unit (tenant_id, unit_barcode)',
]

/** schema v3：销售开单本地单据明细扩展（追溯码/价格类型/规格/条码行级快照） */
export const SCHEMA_V3_STATEMENTS: readonly string[] = [
    'ALTER TABLE zx_local_document_item ADD COLUMN trace_codes_json TEXT',
    'ALTER TABLE zx_local_document_item ADD COLUMN price_type TEXT',
    'ALTER TABLE zx_local_document_item ADD COLUMN spec TEXT',
    'ALTER TABLE zx_local_document_item ADD COLUMN barcode TEXT',
]

export interface SchemaMigration {
    version: number
    name: string
    statements: readonly string[]
}

export const MIGRATIONS: readonly SchemaMigration[] = [
    { version: 1, name: 'zxform-schema-v1', statements: SCHEMA_V1_STATEMENTS },
    { version: 2, name: 'zxform-schema-v2-product-archive', statements: SCHEMA_V2_STATEMENTS },
    { version: 3, name: 'zxform-schema-v3-sale-document', statements: SCHEMA_V3_STATEMENTS },
]

/** schema v1 表清单（测试与文档用） */
export const SCHEMA_V1_TABLES: readonly string[] = [
    'zx_schema_version',
    ...TENANT_SCOPED_TABLES,
]
