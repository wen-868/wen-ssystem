/**
 * MS-MOB-ZXFORM-SALE-OFFLINE-01：sale.create 单模板 / 本地销售单仓库 / outbox 与 A2
 * `/api/sync/offline-orders` 幂等闭环 / 同 SKU 多行与 0 元赠送 / 动态单位金额 / 反测。
 * 自动化层（node:sqlite 测试适配器），不代表 APP-PLUS 真机离线通过。
 */
import { describe, it, expect, beforeEach, afterEach } from 'vitest'
import { readFileSync, mkdtempSync, rmSync, existsSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { createTestDb, type NodeSqliteTestDb } from './helpers/test-db'
import {
    getSchemaVersion,
    clearTenantData,
    countTenantRows,
    SCHEMA_VERSION,
} from '../src/offline/db/index'
import { openLocalDatabaseWithMigrations } from '../src/offline/db/test-only'
import { FormModel } from '../src/zxform/core/index'
import { SALE_CREATE_DEFINITION, SALE_CREATE_FORM_KEY } from '../src/zxform/templates/sale-create'
import {
    saveSaleLocalDocument,
    getSaleLocalDocument,
    listSaleLocalDocuments,
    buildSaleOrderPayload,
    makeSaleIdempotencyKey,
    newSaleClientId,
    SALE_DOC_TYPE,
    type SaleDocumentInput,
} from '../src/offline/repositories/sale-documents'
import {
    enqueueSaleOutbox,
    flushSaleOutbox,
    getSaleOutboxStatus,
    retrySaleOutboxFailures,
    type SaleOrderApiResult,
} from '../src/offline/sync/sale-outbox'
import { submitSaleOrderPreview, syncSaleOutboxFromServer, enqueueAndFlushSale } from '../src/offline/sync/sale-runtime'
import { enqueueOutbox } from '../src/offline/sync/outbox'
import { createSaleCreateBridge, calculateSaleRow } from '../src/pages/sales/sale-create-bridge'
import type { FormLineItem } from '../src/zxform/core/types'
import { ref } from 'vue'

const APP_MOBILE_DIR = fileURLToPath(new URL('..', import.meta.url))
const TENANT = 'tenant-sale'

function makeInput(overrides: Partial<SaleDocumentInput> = {}): SaleDocumentInput {
    return {
        clientId: 'client-sale-1',
        customerId: 7,
        customerName: '测试客户',
        customerMobile: '13800000000',
        storeId: 26,
        storeName: '测试门店',
        saleType: 'CASH',
        remark: '离线开单',
        items: [
            {
                lineNo: 1,
                skuId: 101,
                skuName: '规格A',
                inputUnit: '提',
                inputQty: 1,
                inputFactor: 100,
                mainUnit: '盒',
                mainFactor: 10,
                baseQty: 100,
                unitPrice: 199,
                amount: 1990,
                isGift: false,
                unitsSnapshot: [
                    { name: '支', baseFactor: 1, isBase: true },
                    { name: '盒', baseFactor: 10, isMain: true },
                    { name: '提', baseFactor: 100 },
                ],
                traceCodes: ['TRACE-1'],
                priceType: 'RETAIL',
                spec: '500ml*6',
                barcode: '6900000000017',
                boxQty: 0,
                bottleQty: 1,
            },
            {
                lineNo: 2,
                skuId: 101,
                skuName: '规格A',
                inputUnit: '盒',
                inputQty: 0,
                inputFactor: 10,
                mainUnit: '盒',
                mainFactor: 10,
                baseQty: 0,
                unitPrice: 0,
                amount: 0,
                isGift: true,
                unitsSnapshot: [{ name: '支', baseFactor: 1, isBase: true }],
                priceType: 'RETAIL',
            },
        ],
        ...overrides,
    }
}

function makeOkResult(over: Partial<SaleOrderApiResult> = {}): SaleOrderApiResult {
    return {
        success: true,
        replayed: false,
        clientId: 'client-sale-1',
        billNo: 'XS202612190001',
        storeId: 26,
        businessStatus: 'COMPLETED',
        collectionStatus: 'UNPAID',
        fulfillmentStatus: 'COMPLETED',
        goodsAmount: 1990,
        receivableAmount: 1990,
        ...over,
    }
}

describe('sale.create 单模板：一份 FormDefinition 承载任意销售单', () => {
    it('模板定义：header/items/summary 分区，items 为 lineItems 销售变体，无按单据复制的模板', () => {
        expect(SALE_CREATE_DEFINITION.formKey).toBe(SALE_CREATE_FORM_KEY)
        expect(SALE_CREATE_FORM_KEY).toBe('sale.create')
        expect(SALE_CREATE_DEFINITION.sections.map((s) => s.key)).toEqual(['header', 'items', 'summary'])
        const items = SALE_CREATE_DEFINITION.sections.find((s) => s.key === 'items')!.fields[0]
        expect(items.type).toBe('lineItems')
        expect(items.widget?.variant).toBe('sale')
        const keys = SALE_CREATE_DEFINITION.sections.flatMap((s) => s.fields.map((f) => f.key))
        for (const key of ['customerName', 'saleType', 'remark', 'inventoryCheck', 'items', 'receivableAmount']) {
            expect(keys).toContain(key)
        }
        // 模板不携带任何商品/单据数据
        expect(JSON.stringify(SALE_CREATE_DEFINITION)).not.toContain('6900000000017')
    })

    it('同一模板对象承载多张销售单：definition 共享、记录值互不干扰', () => {
        const modelA = new FormModel({ definition: SALE_CREATE_DEFINITION, tenantId: TENANT, localId: 'A', values: { customerName: '甲' } })
        const modelB = new FormModel({ definition: SALE_CREATE_DEFINITION, tenantId: TENANT, localId: 'B', values: { customerName: '乙' } })
        expect(modelA.definition).toBe(modelB.definition)
        expect(modelA.definition).toBe(SALE_CREATE_DEFINITION)
        modelA.setValue('customerName', '改甲')
        expect(modelB.getValue('customerName')).toBe('乙')
    })
})

describe('本地销售单仓库（schema v3 + SQLite 事务 + 快照）', () => {
    let db: NodeSqliteTestDb
    beforeEach(async () => {
        db = (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
    })
    afterEach(async () => {
        await db.close()
    })

    it('schema v3：版本 3，销售单据明细扩展列存在', async () => {
        expect(SCHEMA_VERSION).toBe(3)
        expect(await getSchemaVersion(db)).toBe(3)
        const cols = (await db.query<any>('PRAGMA table_info(zx_local_document_item)')).map((c) => c.name)
        expect(cols).toEqual(expect.arrayContaining(['trace_codes_json', 'price_type', 'spec', 'barcode']))
    })

    it('保存主表+明细（同一事务）→ 读回完整快照；clientId 临时、idempotencyKey 稳定；重复保存同键', async () => {
        const saved = await saveSaleLocalDocument(db, TENANT, makeInput())
        expect(saved.clientId).toBe('client-sale-1')
        expect(saved.idempotencyKey).toMatch(/^zx-op-[0-9a-f]+$/)
        expect(saved.document.docType).toBe(SALE_DOC_TYPE)
        expect(saved.document.status).toBe('draft')
        expect(saved.document.items).toHaveLength(2)
        const first = saved.document.items[0]
        expect(first).toMatchObject({
            lineNo: 1,
            skuId: 101,
            inputUnit: '提',
            inputQty: 1,
            inputFactor: 100,
            mainUnit: '盒',
            mainFactor: 10,
            baseQty: 100,
            unitPrice: 199,
            amount: 1990,
            isGift: false,
            priceType: 'RETAIL',
            spec: '500ml*6',
            barcode: '6900000000017',
            traceCodes: ['TRACE-1'],
        })
        expect(Array.isArray(first.unitsSnapshot)).toBe(true)
        // 同内容再次保存：幂等键稳定
        const saved2 = await saveSaleLocalDocument(db, TENANT, makeInput())
        expect(saved2.idempotencyKey).toBe(saved.idempotencyKey)
        // 内容变化但同一 clientId：幂等键仍稳定（门2 R1）；服务端按同键不同体判 PAYLOAD_MISMATCH
        const saved3 = await saveSaleLocalDocument(db, TENANT, makeInput({ remark: '改了备注' }))
        expect(saved3.idempotencyKey).toBe(saved.idempotencyKey)
        // 不同 clientId：幂等键必须不同
        const saved4 = await saveSaleLocalDocument(db, TENANT, makeInput({ clientId: 'client-sale-2' }))
        expect(saved4.idempotencyKey).not.toBe(saved.idempotencyKey)
        const list = await listSaleLocalDocuments(db, TENANT)
        expect(list.map((d) => d.clientId)).toEqual(expect.arrayContaining(['client-sale-1', 'client-sale-2']))
    })

    it('同 SKU 多行不合并、0 元赠送行保留（isGift/amount=0）', async () => {
        const saved = await saveSaleLocalDocument(db, TENANT, makeInput())
        const rows = saved.document.items
        expect(rows.filter((r) => r.skuId === 101)).toHaveLength(2)
        expect(rows[1].isGift).toBe(true)
        expect(rows[1].unitPrice).toBe(0)
        expect(rows[1].amount).toBe(0)
        // 明细表确实两行（未被合并）
        const count = await db.query<any>('SELECT COUNT(*) AS c FROM zx_local_document_item WHERE tenant_id = ? AND client_id = ?', [TENANT, 'client-sale-1'])
        expect(Number(count[0].c)).toBe(2)
    })

    it('杀进程重启恢复：文件库关闭重开后销售单主表/明细/快照仍在', async () => {
        const dir = mkdtempSync(join(tmpdir(), 'zxform-sale-'))
        const file = join(dir, 'sale_offline.db')
        try {
            const fileDb = createTestDb(file)
            await fileDb.open()
            await openLocalDatabaseWithMigrations(fileDb)
            const saved = await saveSaleLocalDocument(fileDb, TENANT, makeInput())
            await fileDb.close()
            const reopened = createTestDb(file)
            await reopened.open()
            expect(await getSchemaVersion(reopened)).toBe(3)
            const doc = await getSaleLocalDocument(reopened, TENANT, 'client-sale-1')
            expect(doc).not.toBeNull()
            expect(doc!.idempotencyKey).toBe(saved.idempotencyKey)
            expect(doc!.items).toHaveLength(2)
            expect(doc!.items[0].traceCodes).toEqual(['TRACE-1'])
            await reopened.close()
        } finally {
            rmSync(dir, { recursive: true, force: true })
        }
    })

    it('租户隔离与清理：其他租户读不到；clearTenantData 清空当前租户销售单据', async () => {
        await saveSaleLocalDocument(db, TENANT, makeInput({ clientId: 'client-a' }))
        await saveSaleLocalDocument(db, 'tenant-other', makeInput({ clientId: 'client-b' }))
        expect(await getSaleLocalDocument(db, TENANT, 'client-b')).toBeNull()
        expect(await getSaleLocalDocument(db, 'tenant-other', 'client-a')).toBeNull()
        await clearTenantData(db, TENANT)
        expect(await countTenantRows(db, 'zx_local_document', TENANT)).toBe(0)
        expect(await countTenantRows(db, 'zx_local_document_item', TENANT)).toBe(0)
        expect((await listSaleLocalDocuments(db, 'tenant-other')).length).toBe(1)
    })
})

describe('outbox 与 A2 /api/sync/offline-orders 闭环：幂等 / 重试 / 冲突 / 鉴权', () => {
    let db: NodeSqliteTestDb
    beforeEach(async () => {
        db = (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
    })
    afterEach(async () => {
        await db.close()
    })

    it('入队去重：同一销售单重复入队只有 1 行 outbox；载荷不内嵌幂等键，发送时注入', async () => {
        const saved = await saveSaleLocalDocument(db, TENANT, makeInput())
        const e1 = await enqueueSaleOutbox(db, TENANT, saved.document)
        const e2 = await enqueueSaleOutbox(db, TENANT, saved.document)
        expect(e1.inserted).toBe(true)
        expect(e2.inserted).toBe(false)
        expect(e1.idempotencyKey).toBe(saved.idempotencyKey)
        const rows = await db.query<any>('SELECT * FROM zx_outbox WHERE tenant_id = ?', [TENANT])
        expect(rows).toHaveLength(1)
        expect(JSON.parse(rows[0].payload_json).idempotencyKey).toBeUndefined()
    })

    it('提交成功：同一幂等键发送给 A2；本地单据 synced + 写回正式单号 + zx_id_map 映射', async () => {
        const saved = await saveSaleLocalDocument(db, TENANT, makeInput())
        await enqueueSaleOutbox(db, TENANT, saved.document)
        const sent: Record<string, unknown>[] = []
        const report = await flushSaleOutbox(db, TENANT, {
            submitOfflineOrders: async (orders) => {
                sent.push(...orders)
                const r = makeOkResult({ idempotencyKey: String(orders[0].idempotencyKey), clientId: String(orders[0].clientId) })
                return { totalCount: 1, successCount: 1, failureCount: 0, results: [r] }
            },
        })
        expect(report.succeeded).toBe(1)
        expect(sent).toHaveLength(1)
        expect(sent[0].idempotencyKey).toBe(saved.idempotencyKey)
        expect(sent[0].clientId).toBe('client-sale-1')
        expect(Array.isArray(sent[0].items)).toBe(true)
        expect((sent[0].items as any[])[0]).toMatchObject({ skuId: 101, unit: '提', quantity: 1, unitPrice: 199 })
        const doc = await getSaleLocalDocument(db, TENANT, 'client-sale-1')
        expect(doc!.status).toBe('synced')
        expect(doc!.billNo).toBe('XS202612190001')
        expect((doc!.serverSnapshot as any).receivableAmount).toBe(1990)
        const idmap = await db.query<any>('SELECT * FROM zx_id_map WHERE tenant_id = ? AND client_id = ?', [TENANT, 'client-sale-1'])
        expect(idmap).toHaveLength(1)
        expect(idmap[0].server_no).toBe('XS202612190001')
    })

    it('超时/5xx 重试使用同一幂等键：服务端按幂等键去重只生成一张正式单', async () => {
        const saved = await saveSaleLocalDocument(db, TENANT, makeInput())
        await enqueueSaleOutbox(db, TENANT, saved.document)
        const seen: string[] = []
        const billsByKey = new Map<string, SaleOrderApiResult>()
        let failFirst = true
        const submit = async (orders: Record<string, unknown>[]) => {
            const key = String(orders[0].idempotencyKey)
            seen.push(key)
            if (failFirst) {
                failFirst = false
                throw Object.assign(new Error('timeout'), { code: 'TIMEOUT' })
            }
            if (!billsByKey.has(key)) billsByKey.set(key, makeOkResult({ idempotencyKey: key, clientId: String(orders[0].clientId) }))
            return { totalCount: 1, successCount: 1, failureCount: 0, results: [billsByKey.get(key)!] }
        }
        const r1 = await flushSaleOutbox(db, TENANT, { submitOfflineOrders: submit })
        expect(r1.attempted).toBe(1)
        expect(r1.retried).toBe(1)
        expect((await getSaleLocalDocument(db, TENANT, 'client-sale-1'))!.status).not.toBe('synced')
        // 退避到期后再次 flush（走同一幂等键）
        await db.execute('UPDATE zx_outbox SET next_retry_at = ? WHERE tenant_id = ?', ['2000-01-01T00:00:00.000Z', TENANT])
        const r2 = await flushSaleOutbox(db, TENANT, { submitOfflineOrders: submit })
        expect(r2.succeeded).toBe(1)
        expect(seen).toHaveLength(2)
        expect(seen[0]).toBe(seen[1])
        expect(billsByKey.size).toBe(1)
        expect((await getSaleLocalDocument(db, TENANT, 'client-sale-1'))!.billNo).toBe('XS202612190001')
    })

    it('冲突（INSUFFICIENT_STOCK）：本地单据 conflict + zx_conflict 记录，保留服务端快照，不静默覆盖', async () => {
        const saved = await saveSaleLocalDocument(db, TENANT, makeInput())
        await enqueueSaleOutbox(db, TENANT, saved.document)
        const report = await flushSaleOutbox(db, TENANT, {
            submitOfflineOrders: async (orders) => ({
                results: [{ success: false, idempotencyKey: String(orders[0].idempotencyKey), errorCode: 'INSUFFICIENT_STOCK', errorMsg: '库存不足' }],
            }),
        })
        expect(report.conflicts).toBe(1)
        const doc = await getSaleLocalDocument(db, TENANT, 'client-sale-1')
        expect(doc!.status).toBe('conflict')
        expect(doc!.errorCode).toBe('INSUFFICIENT_STOCK')
        expect(doc!.payload.items).toHaveLength(2)
        const conflicts = await db.query<any>('SELECT * FROM zx_conflict WHERE tenant_id = ?', [TENANT])
        expect(conflicts).toHaveLength(1)
        expect(conflicts[0].conflict_code).toBe('INSUFFICIENT_STOCK')
    })

    it('401/403 保留本地数据不丢失；重新登录后重试可成功', async () => {
        const saved = await saveSaleLocalDocument(db, TENANT, makeInput())
        await enqueueSaleOutbox(db, TENANT, saved.document)
        await flushSaleOutbox(db, TENANT, {
            submitOfflineOrders: async () => { throw Object.assign(new Error('403 无权限'), { code: 'FORBIDDEN', status: 403 }) },
        })
        const failedDoc = await getSaleLocalDocument(db, TENANT, 'client-sale-1')
        expect(failedDoc).not.toBeNull()
        expect(failedDoc!.items).toHaveLength(2)
        const status = await getSaleOutboxStatus(db, TENANT)
        expect(status.failed).toBe(1)
        // 人工重试走真实入口（resetOutboxOperation → 同幂等键重提），不再用 raw SQL 改库
        const keys: string[] = []
        const retried = await retrySaleOutboxFailures(db, TENANT, {
            submitOfflineOrders: async (orders) => {
                keys.push(String(orders[0].idempotencyKey))
                return { results: [makeOkResult({ idempotencyKey: String(orders[0].idempotencyKey) })] }
            },
        })
        expect(retried.reset).toBe(1)
        expect(retried.report.succeeded).toBe(1)
        expect(keys).toEqual([saved.idempotencyKey])
        expect((await getSaleLocalDocument(db, TENANT, 'client-sale-1'))!.status).toBe('synced')
    })

    it('冲突人工重试：经 retrySaleOutboxFailures 重置后同一幂等键重提，只生成一张正式单', async () => {
        const saved = await saveSaleLocalDocument(db, TENANT, makeInput())
        await enqueueSaleOutbox(db, TENANT, saved.document)
        const keys: string[] = []
        let first = true
        const submit = async (orders: Record<string, unknown>[]) => {
            const key = String(orders[0].idempotencyKey)
            keys.push(key)
            if (first) {
                first = false
                return { results: [{ success: false, idempotencyKey: key, errorCode: 'INSUFFICIENT_STOCK', errorMsg: '库存不足' }] }
            }
            return { results: [makeOkResult({ idempotencyKey: key })] }
        }
        await flushSaleOutbox(db, TENANT, { submitOfflineOrders: submit })
        expect((await getSaleLocalDocument(db, TENANT, 'client-sale-1'))!.status).toBe('conflict')
        const retried = await retrySaleOutboxFailures(db, TENANT, { submitOfflineOrders: submit })
        expect(retried.reset).toBe(1)
        expect(retried.report.succeeded).toBe(1)
        expect(keys).toEqual([saved.idempotencyKey, saved.idempotencyKey])
        expect((await getSaleLocalDocument(db, TENANT, 'client-sale-1'))!.status).toBe('synced')
    })

    it('门2-R2 销售状态条只统计 sale.create，不混入商品等其他 action 的 outbox', async () => {
        const saved = await saveSaleLocalDocument(db, TENANT, makeInput())
        await enqueueSaleOutbox(db, TENANT, saved.document)
        // 混入两条商品档案 outbox（product.archive 动作）
        await enqueueOutbox(db, {
            tenantId: TENANT,
            action: 'product.archive',
            entityType: 'product',
            entityId: 'sku-mix-1',
            payload: { name: '商品A' },
        })
        await enqueueOutbox(db, {
            tenantId: TENANT,
            action: 'product.archive',
            entityType: 'product',
            entityId: 'sku-mix-2',
            payload: { name: '商品B' },
        })
        const saleStatus = await getSaleOutboxStatus(db, TENANT)
        // 销售状态条只看到 1 条 sale.create，商品两条不计入
        expect(saleStatus.total).toBe(1)
        expect(saleStatus.pending).toBe(1)
        expect(saleStatus.items.every((r) => r.action === 'sale.create')).toBe(true)
        // 通用 count 仍统计全部（不破坏既有语义）
        const { outboxCounts } = await import('../src/offline/sync/outbox')
        expect((await outboxCounts(db, TENANT)).pending).toBe(3)
        expect((await outboxCounts(db, TENANT, ['sale.create'])).pending).toBe(1)
    })

    it('门2-R1 服务端已建单但响应丢失→编辑同一 clientId→同键重提只生成一张正式单', async () => {
        const first = makeInput()
        const saved1 = await saveSaleLocalDocument(db, TENANT, first)
        await enqueueSaleOutbox(db, TENANT, saved1.document)
        // 模拟：服务端已按稳定键建单，但响应在网络中丢失 → 客户端只看到 timeout，outbox 回到 pending
        const createdKeys: string[] = []
        const firstFlush = await flushSaleOutbox(db, TENANT, {
            submitOfflineOrders: async (orders) => {
                createdKeys.push(String(orders[0].idempotencyKey))
                // 服务端已建单，但抛超时模拟响应丢失
                throw new Error('network timeout: response lost after server committed')
            },
        })
        expect(createdKeys).toEqual([saved1.idempotencyKey])
        expect(firstFlush.retried).toBe(1)
        // 用户编辑同一 clientId（改数量/备注）→ 同一稳定键、新 payload
        const edited = makeInput({ clientId: saved1.clientId, remark: '编辑后备注', items: [{ ...first.items[0], inputQty: 2, baseQty: 200, amount: 3980 }, first.items[1]] })
        const saved2 = await saveSaleLocalDocument(db, TENANT, edited)
        expect(saved2.idempotencyKey).toBe(saved1.idempotencyKey)
        await enqueueSaleOutbox(db, TENANT, saved2.document)
        // outbox 只有一行，键不变，payload 已更新为新内容
        const rows = await db.query<any>('SELECT idempotency_key, status, payload_json FROM zx_outbox WHERE tenant_id = ? AND action = ?', [TENANT, 'sale.create'])
        expect(rows).toHaveLength(1)
        expect(rows[0].idempotency_key).toBe(saved1.idempotencyKey)
        expect(JSON.parse(rows[0].payload_json).items[0].inputQty).toBe(2)
        // 再次 flush：同键 + 新体 → 服务端按同键不同体返回 PAYLOAD_MISMATCH → 本地 conflict，不再建第二张单
        const sentKeys: string[] = []
        const report = await flushSaleOutbox(db, TENANT, {
            submitOfflineOrders: async (orders) => {
                sentKeys.push(String(orders[0].idempotencyKey))
                expect((orders[0].items as any[])[0].inputQty).toBe(2)
                return { results: [{ success: false, errorCode: 'PAYLOAD_MISMATCH', errorMsg: '同幂等键负载不一致' }] }
            },
        })
        expect(report.conflicts).toBe(1)
        expect(sentKeys).toEqual([saved1.idempotencyKey])
        const doc = (await getSaleLocalDocument(db, TENANT, saved1.clientId))!
        expect(doc.status).toBe('conflict')
        // 服务端正式单只生成一张（createdKeys 只有第一次提交的一键）
        expect(createdKeys).toHaveLength(1)
    })

    it('门2-R1 同内容重试返回同一张正式单；内容变化重提返回 PAYLOAD_MISMATCH conflict', async () => {
        const saved = await saveSaleLocalDocument(db, TENANT, makeInput())
        // 同内容重放：同键同体 → replayed=true，仍一张单
        let replays = 0
        await enqueueSaleOutbox(db, TENANT, saved.document)
        const r1 = await flushSaleOutbox(db, TENANT, {
            submitOfflineOrders: async (orders) => {
                replays += 1
                return { results: [makeOkResult({ idempotencyKey: String(orders[0].idempotencyKey), replayed: replays > 1 })] }
            },
        })
        expect(r1.succeeded).toBe(1)
        // 本地单据已 synced，不可用同 clientId 再保存重提（新单必须显式新 clientId）
        await expect(saveSaleLocalDocument(db, TENANT, makeInput({ clientId: saved.clientId, remark: '改内容' }))).rejects.toThrow(/已同步/)
        // 不同 clientId 作为新单：键不同，可独立新建
        const newDoc = await saveSaleLocalDocument(db, TENANT, makeInput({ clientId: 'client-sale-new' }))
        expect(newDoc.idempotencyKey).not.toBe(saved.idempotencyKey)
    })

    it('R3 重启恢复：文件库关闭重开后用 syncSaleOutboxFromServer 恢复并 flush，只生成一张正式单', async () => {
        const dir = mkdtempSync(join(tmpdir(), 'zxform-sale-restart-'))
        const file = join(dir, 'sale_restart.db')
        try {
            const fileDb = createTestDb(file)
            await fileDb.open()
            await openLocalDatabaseWithMigrations(fileDb)
            const saved = await saveSaleLocalDocument(fileDb, TENANT, makeInput({ clientId: 'client-restart-1' }))
            await enqueueSaleOutbox(fileDb, TENANT, saved.document)
            await fileDb.close()
            // 重启：重新打开数据库（模拟杀进程重启）
            const reopened = createTestDb(file)
            await reopened.open()
            expect(await getSchemaVersion(reopened)).toBe(3)
            const pendingDocs = await listSaleLocalDocuments(reopened, TENANT)
            expect(pendingDocs.some((d) => d.clientId === 'client-restart-1')).toBe(true)
            const sent: string[] = []
            const res = await syncSaleOutboxFromServer(reopened, TENANT, {
                submitOfflineOrders: async (orders) => {
                    sent.push(String(orders[0].idempotencyKey))
                    return { results: [makeOkResult({ idempotencyKey: String(orders[0].idempotencyKey), clientId: String(orders[0].clientId), billNo: 'XS-RESTART-1' })] }
                },
            })
            expect(res.report.succeeded).toBe(1)
            expect(sent).toEqual([saved.idempotencyKey])
            expect((await getSaleLocalDocument(reopened, TENANT, 'client-restart-1'))!.status).toBe('synced')
            expect((await getSaleLocalDocument(reopened, TENANT, 'client-restart-1'))!.billNo).toBe('XS-RESTART-1')
            await reopened.close()
        } finally {
            rmSync(dir, { recursive: true, force: true })
        }
    })

    it('enqueueAndFlushSale：保存入队并 flush 成功，同一 clientId 再编辑被拒绝（不重开正式单）', async () => {
        const saved = await saveSaleLocalDocument(db, TENANT, makeInput({ clientId: 'client-again-1' }))
        const out = await enqueueAndFlushSale(db, TENANT, saved.document, {
            submitOfflineOrders: async (orders) => ({ results: [makeOkResult({ idempotencyKey: String(orders[0].idempotencyKey) })] }),
        })
        expect(out.outcome?.ok).toBe(true)
        expect((await getSaleLocalDocument(db, TENANT, 'client-again-1'))!.status).toBe('synced')
        // 已同步单据不可用同一 clientId 再保存重提
        await expect(saveSaleLocalDocument(db, TENANT, makeInput({ clientId: 'client-again-1', remark: '再次修改' }))).rejects.toThrow(/已同步/)
    })

    it('H5 预览提交器：直接走真实 A2 submitter 并在成功/失败时返回逐单结果', async () => {
        const pay = buildSaleOrderPayload(makeInput(), 'client-sale-1')
        const key = makeSaleIdempotencyKey(TENANT, 'client-sale-1', pay)
        const ok = await submitSaleOrderPreview(
            { ...pay, idempotencyKey: key },
            { submitOfflineOrders: async (orders) => ({ results: [makeOkResult({ idempotencyKey: String(orders[0].idempotencyKey) })] }) },
        )
        expect(ok.ok).toBe(true)
        if (ok.ok) expect(ok.serverNo).toBe('XS202612190001')
        const conflict = await submitSaleOrderPreview(
            { ...pay, idempotencyKey: key },
            { submitOfflineOrders: async () => ({ results: [{ success: false, errorCode: 'SKU_UNAVAILABLE', errorMsg: '商品下架' }] }) },
        )
        expect(conflict.ok).toBe(false)
        if (!conflict.ok) expect(conflict.kind).toBe('conflict')
    })
})

describe('销售业务规则：动态单位 / 同 SKU 多行 / 0 元赠送 / 手填价保护 / 库存 / 追溯码', () => {
    function makeModelWithBridge(customers: any[] = [{ id: 1, name: '批发客户', customerType: 'WHOLESALE' }]) {
        let tick = 0
        const model = ref(new FormModel({ definition: SALE_CREATE_DEFINITION, tenantId: TENANT, localId: 'm1' }))
        const opened: string[] = []
        const editor = createSaleCreateBridge({
            model,
            editable: () => true,
            bump: () => { tick += 1 },
            onNeedEdit: () => {},
            getCustomers: () => customers,
            openCustomerPicker: () => opened.push('customer'),
            openProductPicker: () => opened.push('product'),
            openScanAdd: () => opened.push('scan'),
        })
        return { model, editor, opened }
    }
    const product = {
        skuId: 101,
        spuId: 11,
        skuName: '规格A',
        spuName: '测试商品',
        spec: '500ml',
        barcode: '6900000000017',
        mainUnit: '盒',
        baseUnit: '支',
        units: [
            { name: '支', baseFactor: 1, isBase: true },
            { name: '盒', baseFactor: 10, isMain: true },
            { name: '提', baseFactor: 100 },
        ],
        retailPrice: 20,
        wholesalePrice: 16,
        availableQty: 10,
        traceEnabled: true,
    }

    it('金额按 @zhixiang/calc：主单位价 × 主单位数量（1 提 = 100 支 = 10 盒，盒价 5 → 50）', () => {
        const row: FormLineItem = {
            id: 'r1', skuId: 101, inputUnit: '提', inputQty: 1, unitPrice: 5, mainUnit: '盒',
            units: [
                { name: '支', baseFactor: 1, isBase: true },
                { name: '盒', baseFactor: 10, isMain: true },
                { name: '提', baseFactor: 100 },
            ],
        }
        const calc = calculateSaleRow(row)
        expect(calc.inputFactor).toBe(100)
        expect(calc.baseQty).toBe(100)
        expect(calc.mainFactor).toBe(10)
        expect(calc.amount).toBe(50)
    })

    it('同 SKU 多行不合并、0 元赠送保留；切客户性质不覆盖手填价、只重定未手填行', () => {
        const { model, editor } = makeModelWithBridge()
        const r1 = editor.addProduct(product)
        const r2 = editor.addProduct(product)
        expect(model.value.getRows('items')).toHaveLength(2)
        expect(r1.id).not.toBe(r2.id)
        // 手填第一行价格 5（priceManual=true）
        editor.bridge.call('line-update', { id: r1.id, patch: { unitPrice: 5, priceManual: true } })
        // 第二行设为 0 元赠送
        editor.bridge.call('line-update', { id: r2.id, patch: { unitPrice: 0, priceManual: true } })
        // 切换到批发客户
        editor.bridge.set('customerName', '批发客户')
        const rows = model.value.getRows('items')
        expect(rows[0].unitPrice).toBe(5)
        expect(rows[1].unitPrice).toBe(0)
        expect(rows[1].isGift).toBe(true)
        // 新增第三个未手填行（此时已是批发客户 → 16）
        const r3 = editor.addProduct(product)
        expect(r3.unitPrice).toBe(16)
        expect(r3.priceManual).toBe(false)
    })

    it('库存校验按同 SKU 多行汇总；关闭库存校验后放行；缺失可用量不误报', () => {
        const { editor } = makeModelWithBridge()
        const p = { ...product, availableQty: 10, mainUnit: '盒', units: [
            { name: '支', baseFactor: 1, isBase: true },
            { name: '盒', baseFactor: 10, isMain: true },
        ] }
        const r1 = editor.addProduct(p)
        const r2 = editor.addProduct(p)
        // 每行 1 盒 = base 10，两行合计 20 > 10
        editor.bridge.call('line-update', { id: r1.id, patch: { inputUnit: '盒', inputQty: 1 } })
        editor.bridge.call('line-update', { id: r2.id, patch: { inputUnit: '盒', inputQty: 1 } })
        expect(editor.stockErrors().length).toBeGreaterThan(0)
        editor.bridge.set('inventoryCheck', false)
        expect(editor.stockErrors()).toEqual([])
    })

    it('追溯码写入行快照并随本地单据持久化', async () => {
        const db = (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
        try {
            const { editor } = makeModelWithBridge()
            const r = editor.addProduct(product)
            editor.bridge.call('line-update', { id: r.id, patch: { traceCodes: ['TRACE-9'] } })
            const row = editor.bridge.value('items') as FormLineItem[]
            const input = makeInput({
                items: [{
                    lineNo: 1, skuId: 101, inputUnit: '盒', inputQty: 1, inputFactor: 10, mainUnit: '盒', mainFactor: 10,
                    baseQty: 10, unitPrice: 20, amount: 20, traceCodes: row[0].traceCodes,
                }],
            })
            const saved = await saveSaleLocalDocument(db, TENANT, input)
            expect(saved.document.items[0].traceCodes).toEqual(['TRACE-9'])
        } finally {
            await db.close()
        }
    })

    it('A2 载荷：发送字段为 unit/quantity/unitPrice/priceType/traceCodes；不含顶层客户端 totalAmount', () => {
        const pay = buildSaleOrderPayload(makeInput(), 'client-sale-1') as any
        expect(pay.clientId).toBe('client-sale-1')
        expect(pay.totalAmount).toBeUndefined()
        expect(pay.items[0]).toMatchObject({
            skuId: 101,
            unit: '提',
            quantity: 1,
            unitPrice: 199,
            priceType: 'RETAIL',
            traceCodes: ['TRACE-1'],
        })
    })
})

describe('R5/反测：销售开单复用通用 ZXForm 渲染层（不复制字段模板与专属表单 SCSS）', () => {
    const readSrc = (rel: string) => readFileSync(join(APP_MOBILE_DIR, rel), 'utf8')

    it('ZxSaleCreate 薄壳：模板分区经通用 ZxFormSection/ZxFormField/ZxFormLineItems 渲染，无页面私有字段模板', () => {
        const page = readSrc('src/pages/sales/components/ZxSaleCreate.vue')
        expect(page).toContain("import ZxFormSection from '@/zxform/renderer/ZxFormSection.vue'")
        expect(page).toContain('<ZxFormSection')
        expect(page).toContain('v-for="section in view.sections"')
        expect(page).toContain(':bridge="bridge"')
        expect(page).toContain('SALE_CREATE_DEFINITION')
        expect(page).toContain('buildFormView(model.value)')
        expect(page).toContain('data-zxform-component="ZxSaleCreate"')
        expect(page).not.toContain('hasField(')
        expect(page).not.toContain('hasSection(')
        expect(page).not.toContain('localStorage')
        expect(page).not.toContain("<iframe")
        expect(page).not.toContain('<web-view')
        // 不允许在页面 SCSS 里复制字段级表单样式
        const style = page.match(/<style[^>]*>([\s\S]*?)<\/style>/)?.[1] || ''
        expect(style).not.toContain('.f-row')
        expect(style).not.toContain('.f-input')
        expect(style).not.toContain('.zxf-lines')
        expect(style.split(/\r?\n/).length).toBeLessThan(320)
    })

    it('模板 type/widget 驱动通用字段：客户/销售类型/明细/汇总；业务差异在字段桥接器', () => {
        const tpl = readSrc('src/zxform/templates/sale-create.ts')
        expect(tpl).toContain('sale.create')
        expect(tpl).toContain("type: 'lineItems'")
        expect(tpl).toContain("variant: 'sale'")
        expect(tpl).toContain("type: 'selectCustom'")
        expect(tpl).toContain("type: 'derived'")
        const bridge = readSrc('src/pages/sales/sale-create-bridge.ts')
        expect(bridge).toContain('calculateSaleRow')
        expect(bridge).toContain('@zhixiang/calc')
        expect(bridge).toContain('priceManual')
        expect(bridge).toContain('stockErrors')
        // 通用渲染层被复用（而非页面另起）
        const lineItems = readSrc('src/zxform/renderer/ZxFormLineItems.vue')
        expect(lineItems).toContain("widget?.variant === 'sale'")
        expect(lineItems).toContain("bridge.call('line-update'")
        expect(readSrc('src/zxform/renderer/ZxFormSection.vue')).toContain('ZxFormLineItems')
    })

    it('离线链路只走 SQLite（无 localStorage 假离线）；提交走 A2 /sync/offline-orders', () => {
        for (const rel of [
            'src/offline/repositories/sale-documents.ts',
            'src/offline/sync/sale-outbox.ts',
            'src/offline/sync/sale-runtime.ts',
            'src/pages/sales/sale-create-bridge.ts',
            'src/pages/sales/components/ZxSaleCreate.vue',
        ]) {
            const text = readSrc(rel)
            expect(text, `不得用 localStorage 假离线: ${rel}`).not.toMatch(/localStorage\s*\./)
            expect(text, `不得用 uni.setStorageSync 存业务单据: ${rel}`).not.toMatch(/uni\.setStorageSync\s*\(/)
        }
        const api = readSrc('src/api/modules/sync.ts')
        expect(api).toContain("'/sync/offline-orders'")
        expect(api).toContain('submitOfflineOrders')
        const runtime = readSrc('src/offline/sync/sale-runtime.ts')
        expect(runtime).toContain('syncApi.submitOfflineOrders')
        expect(runtime).toContain('flushSaleOutbox')
        // 同步键注入订单（同幂等键重试）
        const outbox = readSrc('src/offline/sync/sale-outbox.ts')
        expect(outbox).toContain('idempotencyKey: row.idempotencyKey')
        expect(outbox).toContain('INSUFFICIENT_STOCK')
        expect(outbox).toContain('PAYLOAD_MISMATCH')
        // 销售开单页面已接入新 ZXForm 页
        expect(readSrc('src/pages/sales/sales-create.vue')).toContain('ZxSaleCreate')
        // 已验收商品页未回改
        expect(existsSync(join(APP_MOBILE_DIR, 'src/pages/products/components/ZxProductArchiveDetail.vue'))).toBe(true)
        // R2/R3 接线：页面调用真实重试入口与自动 flush / 本地单据恢复
        const page = readSrc('src/pages/sales/components/ZxSaleCreate.vue')
        expect(page).toContain('retrySaleSync(')
        expect(page).toContain('syncSaleOutboxFromServer(')
        expect(page).toContain('enqueueAndFlushSale(')
        expect(page).toContain('listSaleLocalDocuments(')
        expect(page).toContain('getSaleLocalDocument(')
        expect(page).toContain('onShow(')
        expect(page).toContain('onNetworkStatusChange')
        expect(page).toContain('resumeDocument(')
        expect(page).toContain('retrySync')
        expect(page).toContain('conflictSnapshotText')
        const outboxSrc = readSrc('src/offline/sync/sale-outbox.ts')
        // 门2 R1：稳定键（无 payload）+ 同键新体冲突，不再删旧键改发新键
        expect(outboxSrc).toContain('retrySaleOutboxFailures')
        expect(outboxSrc).toContain('PAYLOAD_MISMATCH')
        expect(outboxSrc).not.toContain('deleteOutboxRow')
        expect(outboxSrc).not.toContain('supersedeSaleOutbox')
        // 门2 R2：销售状态条按 action 过滤
        expect(outboxSrc).toContain("outboxCounts(db, tenantId, [SALE_OUTBOX_ACTION])")
        // 门2 R1：幂等键仅由 tenantId + clientId 决定，不含 payload
        const saleDocSrc = readSrc('src/offline/repositories/sale-documents.ts')
        const keyFnBody = saleDocSrc.slice(
            saleDocSrc.indexOf('export function makeSaleIdempotencyKey'),
            saleDocSrc.indexOf('export function buildSaleOrderPayload'),
        )
        expect(keyFnBody).toContain('entityId: clientId,')
        expect(keyFnBody).not.toContain('payload:')
        expect(saleDocSrc).toContain('DOCUMENT_ALREADY_SYNCED')
    })
})
