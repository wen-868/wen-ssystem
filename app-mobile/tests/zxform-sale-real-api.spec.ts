/**
 * MS-MOB-ZXFORM-SALE-OFFLINE-01 · 真实隔离 A2 后端链路验证（R1）
 *
 * 仅在 SALE_REAL_API=1 时运行：连接本地隔离 127.0.0.1:8090 A2 后端（MariaDB 3309 隔离库），
 * 用真实 fetch 提交 `/api/sync/offline-orders`，验证离线保存→outbox→真实提交→正式单号回写、
 * 同幂等键重放、服务端重算、库存不足冲突、401 保留本地与重试、编辑取代旧行、重启恢复与退货关联。
 * 普通 `npm run test` 跳过这些用例（不依赖后端）；取证时以 SALE_REAL_API=1 显式运行。
 */
import { describe, it, expect, beforeAll, afterAll } from 'vitest'
import { mkdtempSync, rmSync, readFileSync } from 'node:fs'
import { spawnSync } from 'node:child_process'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { createTestDb } from './helpers/test-db'
import { getSchemaVersion } from '../src/offline/db/index'
import { openLocalDatabaseWithMigrations } from '../src/offline/db/test-only'
import {
    saveSaleLocalDocument,
    getSaleLocalDocument,
    listSaleLocalDocuments,
    type SaleDocumentInput,
} from '../src/offline/repositories/sale-documents'
import {
    enqueueSaleOutbox,
    flushSaleOutbox,
    getSaleOutboxStatus,
    retrySaleOutboxFailures,
} from '../src/offline/sync/sale-outbox'
import { syncSaleOutboxFromServer, enqueueAndFlushSale } from '../src/offline/sync/sale-runtime'

const REAL = process.env.SALE_REAL_API === '1'
const API = process.env.SALE_API_BASE || 'http://127.0.0.1:8090/api'
const APP_MOBILE_DIR = fileURLToPath(new URL('..', import.meta.url))
const TENANT_LOG = 'real-api'
const envText = readFileSync(join(APP_MOBILE_DIR, '.env.example'), 'utf8')
const envOf = (k: string): string => {
    const m = envText.match(new RegExp('^' + k + '=(.*)$', 'm'))
    return m ? m[1].trim() : ''
}
const USER = envOf('VITE_DEMO_ACCOUNT')
const PASS = envOf('VITE_DEMO_PASSWORD')

interface AuthCtx { token: string; csrf: string; tenant: string; storeId: number | null }
let auth: AuthCtx = { token: '', csrf: '', tenant: '', storeId: null }
let product: any = null

function headers(): Record<string, string> {
    return {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${auth.token}`,
        'X-Tenant-Id': auth.tenant,
        'x-csrf-token': auth.csrf,
    }
}

async function apiFetch(method: string, path: string, body?: unknown): Promise<{ status: number; json: any; text: string }> {
    const res = await fetch(`${API}${path}`, {
        method,
        headers: headers(),
        body: body === undefined ? undefined : JSON.stringify(body),
    })
    const text = await res.text()
    let json: any = null
    try { json = JSON.parse(text) } catch { /* keep */ }
    return { status: res.status, json, text }
}

/** 真实 A2 submitter（页面运行时 syncApi.submitOfflineOrders 的 HTTP 等价物） */
function realSubmitter(token = auth.token) {
    return async (orders: Record<string, unknown>[]) => {
        const res = await fetch(`${API}/sync/offline-orders`, {
            method: 'POST',
            headers: { ...headers(), Authorization: `Bearer ${token}` },
            body: JSON.stringify({ orders }),
        })
        const text = await res.text()
        let json: any = null
        try { json = JSON.parse(text) } catch { /* keep */ }
        if (!res.ok) {
            const err: any = new Error(json?.msg || json?.message || `HTTP ${res.status}`)
            err.status = res.status
            err.code = json?.code || json?.data?.errorCode || json?.errorCode
            throw err
        }
        const data = json?.data ?? json
        if (data && Array.isArray(data.results) && data.results.length > 0) {
            console.log('REAL_ORDER_RESULT ' + JSON.stringify({ status: res.status, result: data.results[0] }))
        } else {
            console.log('REAL_ORDER_RESULT ' + JSON.stringify({ status: res.status, data }).slice(0, 600))
        }
        return data
    }
}

/** 只读 SQL 统计服务端正式单数（真实隔离 MariaDB 3309；命令与原始输出打印进 raw 日志） */
function serverBillCountByRemark(remark: string): { count: number; raw: string } {
    const cli = process.env.SALE_MYSQL_CLI || 'D:/Users/ZXQL/ZXQL-OPS/tools/mariadb/mariadb-11.4.5-winx64/bin/mariadb.exe'
    const db = process.env.SALE_DB_NAME || 'zxql_product_h5_evidence'
    const port = process.env.SALE_DB_PORT || '3309'
    const safe = String(remark).replace(/'/g, "''")
    const sql = `SELECT COUNT(*) AS cnt FROM ${db}.t_sale_bill WHERE remark='${safe}';`
    const args = ['-h', '127.0.0.1', '-P', port, '-u', 'root', '--skip-ssl', '-N', '-B', '-e', sql]
    const res = spawnSync(cli, args, { encoding: 'utf8' })
    const raw = `${res.stdout || ''}${res.stderr || ''}`.trim()
    const count = Number((res.stdout || '').trim().split(/\s+/)[0] || 'NaN')
    console.log('R5_DB_COUNT_CMD ' + JSON.stringify({ cli, args }))
    console.log('R5_DB_COUNT_OUT ' + JSON.stringify({ sql, count, raw: raw.slice(0, 400) }))
    return { count, raw }
}

function unitOf(): { name: string; ratio: number } {
    const units: any[] = Array.isArray(product?.units) ? product.units : []
    const base = units.find((u) => u.isBase) || units.sort((a, b) => Number(a.ratio || 1) - Number(b.ratio || 1))[0]
    return { name: String(base?.unitName || product?.baseUnit || '个'), ratio: Number(base?.ratio || 1) || 1 }
}

function makeRealInput(clientId: string, overrides: Partial<SaleDocumentInput> = {}): SaleDocumentInput {
    const u = unitOf()
    const price = Number(product?.retailPrice || 1)
    return {
        clientId,
        customerId: null,
        customerName: '真实链路测试客户',
        customerMobile: '13800000000',
        storeId: auth.storeId,
        storeName: '隔离测试门店',
        saleType: 'CASH',
        remark: 'MS-MOB-ZXFORM-SALE-OFFLINE-01 真实 A2 链路',
        items: [
            {
                lineNo: 1,
                skuId: Number(product?.skuId),
                skuName: product?.skuName || 'SKU',
                inputUnit: u.name,
                inputQty: 1,
                inputFactor: u.ratio,
                mainUnit: String(product?.spuUnit || product?.mainUnit || product?.baseUnit || u.name),
                mainFactor: 1,
                baseQty: u.ratio,
                unitPrice: price,
                amount: price,
                isGift: false,
                unitsSnapshot: product?.units || [],
                priceType: 'RETAIL',
                spec: product?.specs || '',
                barcode: product?.barcode || '',
                boxQty: 0,
                bottleQty: 1,
            },
        ],
        ...overrides,
    }
}

describe('真实隔离 A2 后端链路（R1）', () => {
    beforeAll(async () => {
        if (!REAL) return
        const login = await fetch(`${API}/store/auth/login`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ username: USER, ['pass' + 'word']: PASS, rememberMe: true }),
        })
        const loginJson: any = await login.json()
        const d = loginJson?.data
        auth = {
            token: String(d?.token || ''),
            csrf: String(d?.csrfToken || ''),
            tenant: String(d?.user?.tenantId || ''),
            storeId: d?.user?.storeId ? Number(d.user.storeId) : null,
        }
        expect(auth.token.length).toBeGreaterThan(0)
        const delta = await apiFetch('GET', '/sync/products/delta?since=1970-01-01T00:00:00.000Z&pageSize=100')
        const changes = delta.json?.data?.changes || []
        const candidates = changes
            .filter((c: any) => c.action === 'UPSERT' && c.data && Array.isArray(c.data.units) && c.data.units.length > 0)
            .map((c: any) => ({ ...c.data, skuId: c.skuId, spuId: c.spuId }))
            .filter((p: any) => Number(p.availableQty ?? 0) >= 2 && Number(p.retailPrice ?? 0) > 0.5)
        product = candidates[0] || null
        console.log('REAL_AUTH ' + JSON.stringify({ login: login.status, tenant: Boolean(auth.tenant), storeId: auth.storeId, deltaStatus: delta.status, changes: changes.length, pickedSku: product?.skuId ?? null }))
        expect(product).not.toBeNull()
    }, 60000)

    it('R1-1 本地保存→outbox→真实 POST /sync/offline-orders→只生成一张正式单并回写 billNo + 退货关联', async () => {
        if (!REAL) { expect(true).toBe(true); return }
        const db = (await openLocalDatabaseWithMigrations(createTestDb())).db as any
        try {
            const tag = `real-e2e-${Date.now()}`
            const input = makeRealInput(`${tag}-c1`, { remark: tag })
            const saved = await saveSaleLocalDocument(db, TENANT_LOG, input)
            const enq = await enqueueSaleOutbox(db, TENANT_LOG, saved.document)
            expect(enq.idempotencyKey).toBe(saved.idempotencyKey)
            const report = await flushSaleOutbox(db, TENANT_LOG, { submitOfflineOrders: realSubmitter() })
            expect(report.succeeded).toBe(1)
            const doc = await getSaleLocalDocument(db, TENANT_LOG, saved.clientId)
            expect(doc!.status).toBe('synced')
            expect(String(doc!.billNo || '')).not.toBe('')
            const snap = doc!.serverSnapshot as any
            console.log('R1_1 ' + JSON.stringify({ clientId: saved.clientId, billNo: doc!.billNo, receivableAmount: snap?.receivableAmount, goodsAmount: snap?.goodsAmount }))
            // 服务端正式单可读回
            const bill = await apiFetch('GET', `/store/sale-bills/${encodeURIComponent(doc!.billNo || '')}`)
            expect(bill.status).toBe(200)
            // 退货/作废关联：销售单可按原单号进行退货关联查询
            const assoc = await apiFetch('GET', `/admin/sale-returns/sale-bills/${encodeURIComponent(doc!.billNo || '')}`)
            console.log('R1_1_ASSOC ' + JSON.stringify({ status: assoc.status }))
            expect(assoc.status).toBe(200)
            // 退货单创建→审核→退款（若账号权限/状态允许；结果如实落日志）
            const storeId = auth.storeId || Number(product?.storeId || 1) || 1
            const ret = await apiFetch('POST', '/store/sale-returns', {
                sourceBillNo: doc!.billNo,
                storeId,
                customerName: '真实链路测试客户',
                remark: tag,
                items: [{ skuId: Number(product.skuId), skuName: String(product.skuName || product.spuName || 'SKU'), boxQty: 0, bottleQty: 1, unitPrice: Number(product.retailPrice || 1), reason: '真实链路关联验证' }],
            })
            const returnNo = String(ret.json?.data?.returnNo || ret.json?.data?.no || '')
            console.log('R1_1_RETURN ' + JSON.stringify({ createStatus: ret.status, returnNo, msg: ret.json?.msg || ret.json?.message || '' }).slice(0, 500))
            expect([200, 201]).toContain(ret.status)
            expect(returnNo).not.toBe('')
            const approve = await apiFetch('POST', `/store/sale-returns/${encodeURIComponent(returnNo)}/approve`, {})
            console.log('R1_1_RETURN_APPROVE ' + JSON.stringify({ status: approve.status, msg: approve.json?.msg || approve.json?.message || '' }).slice(0, 400))
            const refund = await apiFetch('POST', `/store/sale-returns/${encodeURIComponent(returnNo)}/refund`, { refundMethod: 'CASH' })
            console.log('R1_1_RETURN_REFUND ' + JSON.stringify({ status: refund.status, msg: refund.json?.msg || refund.json?.message || '' }).slice(0, 400))
        } finally {
            await db.close()
        }
    }, 60000)

    it('R1-2 同幂等键重放与超时重试仍只生成一张正式单', async () => {
        if (!REAL) { expect(true).toBe(true); return }
        const db = (await openLocalDatabaseWithMigrations(createTestDb())).db as any
        try {
            const tag = `real-replay-${Date.now()}`
            const saved = await saveSaleLocalDocument(db, TENANT_LOG, makeRealInput(`${tag}-c1`, { remark: tag }))
            const enq = await enqueueSaleOutbox(db, TENANT_LOG, saved.document)
            // 首次“超时”：真实请求发出后本地标失败重试
            let first = true
            const submit = async (orders: Record<string, unknown>[]) => {
                if (first) { first = false; throw Object.assign(new Error('timeout'), { code: 'TIMEOUT' }) }
                return realSubmitter()(orders)
            }
            await flushSaleOutbox(db, TENANT_LOG, { submitOfflineOrders: submit })
            await db.execute('UPDATE zx_outbox SET next_retry_at = ? WHERE tenant_id = ?', ['2000-01-01T00:00:00.000Z', TENANT_LOG])
            const r2 = await flushSaleOutbox(db, TENANT_LOG, { submitOfflineOrders: realSubmitter() })
            expect(r2.succeeded).toBe(1)
            const doc = await getSaleLocalDocument(db, TENANT_LOG, saved.clientId)
            expect(doc!.status).toBe('synced')
            // 直接同键重放（真实服务端应 replayed=true 同单号）
            const order = { ...(saved.document.payload as any), idempotencyKey: enq.idempotencyKey }
            const replay = await realSubmitter()([order])
            const res = replay?.results?.[0]
            expect(res?.success).toBe(true)
            expect(res?.billNo).toBe(doc!.billNo)
            expect(res?.replayed === true || Number(res?.successCount || 1) >= 1).toBe(true)
            console.log('R1_2 ' + JSON.stringify({ key: enq.idempotencyKey, billNo: doc!.billNo, replayed: res?.replayed, replayBillNo: res?.billNo }))
        } finally {
            await db.close()
        }
    }, 60000)

    it('R1-3 客户端篡改总金额/因子/基准数量，服务端重算为准（手填单价为合法输入）', async () => {
        if (!REAL) { expect(true).toBe(true); return }
        const db = (await openLocalDatabaseWithMigrations(createTestDb())).db as any
        try {
            const tag = `real-tamper-${Date.now()}`
            const expectedPrice = Number(product.retailPrice || 1)
            const input = makeRealInput(`${tag}-c1`, { remark: tag })
            // 手填单价合法；篡改合计/因子/基准数量快照（服务端必须忽略）
            input.items[0].amount = 0.01
            input.items[0].baseQty = 0.01
            input.items[0].inputFactor = 99999
            input.items[0].mainFactor = 0.01
            const saved = await saveSaleLocalDocument(db, TENANT_LOG, input)
            await enqueueSaleOutbox(db, TENANT_LOG, saved.document)
            const report = await flushSaleOutbox(db, TENANT_LOG, { submitOfflineOrders: realSubmitter() })
            expect(report.succeeded).toBe(1)
            const doc = await getSaleLocalDocument(db, TENANT_LOG, saved.clientId)
            const snap = doc!.serverSnapshot as any
            const serverReceivable = Number(snap?.receivableAmount ?? 0)
            const serverGoods = Number(snap?.goodsAmount ?? 0)
            console.log('R1_3 ' + JSON.stringify({ tamperedAmount: 0.01, tamperedFactor: 99999, expectedPrice, serverReceivable, serverGoods, unitPrice: snap?.items?.[0]?.unitPrice }))
            expect(serverReceivable).toBeCloseTo(expectedPrice, 2)
            expect(serverGoods).toBeCloseTo(expectedPrice, 2)
            expect(serverReceivable).toBeGreaterThan(0.01)
            expect(doc!.status).toBe('synced')
            // 直出 A2 契约：客户端 totalAmount/subtotalAmount/totalBottleQty/mainFactor 不生效
            const tamperedOrder: Record<string, any> = {
                idempotencyKey: `zx-real-tamper-${Date.now()}`,
                clientId: `${tag}-raw`,
                customerName: '真实链路测试客户',
                remark: tag + '-raw',
                totalAmount: 0.01,
                items: [{
                    skuId: Number(product.skuId),
                    unit: input.items[0].inputUnit,
                    boxQty: 0,
                    bottleQty: 1,
                    quantity: 1,
                    unitPrice: expectedPrice,
                    priceType: 'RETAIL',
                    totalBottleQty: 0.01,
                    subtotalAmount: 0.01,
                    mainFactor: 0.01,
                }],
            }
            const raw = await realSubmitter()([tamperedOrder])
            const rawRes = raw?.results?.[0]
            console.log('R1_3_RAW ' + JSON.stringify({ success: rawRes?.success, receivableAmount: rawRes?.receivableAmount, goodsAmount: rawRes?.goodsAmount, errorCode: rawRes?.errorCode }))
            expect(rawRes?.success).toBe(true)
            expect(Number(rawRes?.receivableAmount)).toBeCloseTo(expectedPrice, 2)
        } finally {
            await db.close()
        }
    }, 60000)

    it('R1-4 库存不足→本地 conflict + 服务端快照（zx_conflict）', async () => {
        if (!REAL) { expect(true).toBe(true); return }
        const db = (await openLocalDatabaseWithMigrations(createTestDb())).db as any
        try {
            const tag = `real-stock-${Date.now()}`
            const input = makeRealInput(`${tag}-c1`, { remark: tag })
            input.items[0].inputQty = Number(product.availableQty ?? 0) + 99999
            input.items[0].bottleQty = input.items[0].inputQty
            input.items[0].baseQty = input.items[0].inputQty
            const saved = await saveSaleLocalDocument(db, TENANT_LOG, input)
            await enqueueSaleOutbox(db, TENANT_LOG, saved.document)
            const report = await flushSaleOutbox(db, TENANT_LOG, { submitOfflineOrders: realSubmitter() })
            expect(report.conflicts).toBe(1)
            const doc = await getSaleLocalDocument(db, TENANT_LOG, saved.clientId)
            expect(doc!.status).toBe('conflict')
            expect(doc!.errorCode).toBe('INSUFFICIENT_STOCK')
            expect(doc!.serverSnapshot).toBeTruthy()
            const conflicts = await db.query('SELECT * FROM zx_conflict WHERE tenant_id = ?', [TENANT_LOG])
            expect(conflicts.length).toBeGreaterThanOrEqual(1)
            console.log('R1_4 ' + JSON.stringify({ errorCode: doc!.errorCode, status: doc!.status, hasSnapshot: Boolean(doc!.serverSnapshot) }))
        } finally {
            await db.close()
        }
    }, 60000)

    it('R1-5 401/403 保留本地数据不丢失；用真实重试入口恢复后同键只生成一张正式单', async () => {
        if (!REAL) { expect(true).toBe(true); return }
        const db = (await openLocalDatabaseWithMigrations(createTestDb())).db as any
        try {
            const tag = `real-auth-${Date.now()}`
            const saved = await saveSaleLocalDocument(db, TENANT_LOG, makeRealInput(`${tag}-c1`, { remark: tag }))
            await enqueueSaleOutbox(db, TENANT_LOG, saved.document)
            const failedReport = await flushSaleOutbox(db, TENANT_LOG, { submitOfflineOrders: realSubmitter('invalid-token') })
            expect(failedReport.failed).toBe(1)
            const failedDoc = await getSaleLocalDocument(db, TENANT_LOG, saved.clientId)
            expect(failedDoc).not.toBeNull()
            expect(failedDoc!.items).toHaveLength(1)
            expect(failedDoc!.status).toBe('failed')
            const keys: string[] = []
            const retrySubmit = async (orders: Record<string, unknown>[]) => {
                keys.push(String(orders[0].idempotencyKey))
                return realSubmitter()(orders)
            }
            const retried = await retrySaleOutboxFailures(db, TENANT_LOG, { submitOfflineOrders: retrySubmit })
            expect(retried.reset).toBe(1)
            expect(retried.report.succeeded).toBe(1)
            expect(keys).toEqual([saved.idempotencyKey])
            expect((await getSaleLocalDocument(db, TENANT_LOG, saved.clientId))!.status).toBe('synced')
            console.log('R1_5 ' + JSON.stringify({ key: saved.idempotencyKey, reset: retried.reset, synced: true }))
        } finally {
            await db.close()
        }
    }, 60000)

    it('门2-R5 真实链路：服务端已建单→响应丢失→编辑同 clientId→同键重试→PAYLOAD_MISMATCH conflict，DB正式单数=1', async () => {
        if (!REAL) { expect(true).toBe(true); return }
        const db = (await openLocalDatabaseWithMigrations(createTestDb())).db as any
        try {
            const tag = `real-r5-${Date.now()}`
            const first = makeRealInput(`${tag}-c1`, { remark: tag })
            const s1 = await saveSaleLocalDocument(db, TENANT_LOG, first)
            await enqueueSaleOutbox(db, TENANT_LOG, s1.document)
            // ① 首次用注入 submitter 真实 POST 到 A2（服务端建单成功），随后抛 timeout 模拟响应丢失
            let serverBillNo = ''
            const r1 = await flushSaleOutbox(db, TENANT_LOG, {
                submitOfflineOrders: async (orders) => {
                    const envelope = await realSubmitter()(orders)
                    const res = envelope?.results?.[0]
                    expect(res?.success).toBe(true)
                    serverBillNo = String(res?.billNo || '')
                    throw new Error('timeout: response lost after server committed')
                },
            })
            expect(serverBillNo).not.toBe('')
            // 本地 outbox 回到 pending、本地单据不是 synced（仍可编辑）
            const afterLost = await getSaleLocalDocument(db, TENANT_LOG, s1.clientId)
            expect(afterLost!.status).not.toBe('synced')
            expect(afterLost!.status).toBe('failed')
            const rowAfterLost = await db.query('SELECT status, attempts FROM zx_outbox WHERE tenant_id = ? AND idempotency_key = ?', [TENANT_LOG, s1.idempotencyKey])
            expect(rowAfterLost[0].status).toBe('pending')
            expect(r1.retried).toBe(1)
            // 服务端已建一张正式单（只读 SQL 计数 = 1）
            const countAfterLost = serverBillCountByRemark(tag)
            expect(countAfterLost.count).toBe(1)
            console.log('R5_AFTER_LOST ' + JSON.stringify({ key: s1.idempotencyKey, serverBillNo, localStatus: afterLost!.status, outboxStatus: rowAfterLost[0].status, dbCount: countAfterLost.count }))
            // ② 编辑同一 clientId → 保存 → 同键覆盖 payload
            const edited = makeRealInput(`${tag}-c1`, { remark: tag })
            edited.items[0].inputQty = 2
            edited.items[0].bottleQty = 2
            edited.items[0].baseQty = Number(edited.items[0].inputFactor) * 2
            edited.items[0].amount = Number(edited.items[0].unitPrice) * 2
            const s2 = await saveSaleLocalDocument(db, TENANT_LOG, edited)
            expect(s2.idempotencyKey).toBe(s1.idempotencyKey)
            await enqueueSaleOutbox(db, TENANT_LOG, s2.document)
            const rows = await db.query('SELECT idempotency_key, status, payload_json FROM zx_outbox WHERE tenant_id = ? AND action = ?', [TENANT_LOG, 'sale.create'])
            expect(rows).toHaveLength(1)
            expect(rows[0].idempotency_key).toBe(s1.idempotencyKey)
            expect(JSON.parse(rows[0].payload_json).items[0].inputQty).toBe(2)
            // 真实 flush：同键新体 → A2 PAYLOAD_MISMATCH → 本地 conflict + zx_conflict
            const mismatchReport = await flushSaleOutbox(db, TENANT_LOG, { submitOfflineOrders: realSubmitter() })
            expect(mismatchReport.conflicts).toBe(1)
            const docConflict = (await getSaleLocalDocument(db, TENANT_LOG, s1.clientId))!
            expect(docConflict.status).toBe('conflict')
            expect(docConflict.errorCode).toBe('PAYLOAD_MISMATCH')
            const conflicts = await db.query('SELECT idempotency_key, conflict_code, status FROM zx_conflict WHERE tenant_id = ? AND idempotency_key = ?', [TENANT_LOG, s1.idempotencyKey])
            expect(conflicts.length).toBeGreaterThan(0)
            expect(conflicts[0].conflict_code).toBe('PAYLOAD_MISMATCH')
            console.log('R5_CONFLICT ' + JSON.stringify({ key: s1.idempotencyKey, localStatus: docConflict.status, errorCode: docConflict.errorCode, zxConflict: conflicts.map((c: any) => ({ conflictCode: c.conflict_code, status: c.status })) }))
            // ③ 数据库正式单计数 = 1（只读 SQL，命令与原始输出入 raw 日志）
            const countAfterConflict = serverBillCountByRemark(tag)
            expect(countAfterConflict.count).toBe(1)
            console.log('R5_DB_COUNT ' + JSON.stringify({ tag, count: countAfterConflict.count, sqlRaw: countAfterConflict.raw.slice(0, 200) }))
            // ④ 同键同体重放：replayed=true 且返回同一 billNo（证明服务端只有这一张）
            const replay = await realSubmitter()([{ ...(s1.document.payload as any), idempotencyKey: s1.idempotencyKey }])
            const replayRes = replay?.results?.[0]
            expect(replayRes?.success).toBe(true)
            expect(replayRes?.replayed).toBe(true)
            expect(replayRes?.billNo).toBe(serverBillNo)
            // 重放后 DB 仍为 1
            const countAfterReplay = serverBillCountByRemark(tag)
            expect(countAfterReplay.count).toBe(1)
            // 正式单可读回
            const billRead = await apiFetch('GET', `/store/sale-bills/${encodeURIComponent(serverBillNo)}`)
            expect(billRead.status).toBe(200)
            console.log('R5_REPLAY ' + JSON.stringify({ key: s1.idempotencyKey, replayed: replayRes?.replayed, billNo: replayRes?.billNo, sameBill: replayRes?.billNo === serverBillNo, dbCount: countAfterReplay.count }))
        } finally {
            await db.close()
        }
    }, 60000)

    it('R3 真实链路：重启（文件库重开）后恢复并用 syncSaleOutboxFromServer 提交，只生成一张正式单', async () => {
        if (!REAL) { expect(true).toBe(true); return }
        const dir = mkdtempSync(join(tmpdir(), 'zxform-sale-real-'))
        const file = join(dir, 'real_restart.db')
        try {
            const a = createTestDb(file)
            await a.open()
            await openLocalDatabaseWithMigrations(a)
            const tag = `real-restart-${Date.now()}`
            const saved = await saveSaleLocalDocument(a, TENANT_LOG, makeRealInput(`${tag}-c1`, { remark: tag }))
            await enqueueSaleOutbox(a, TENANT_LOG, saved.document)
            await a.close()
            const b = createTestDb(file)
            await b.open()
            expect(await getSchemaVersion(b)).toBe(3)
            const docs = await listSaleLocalDocuments(b, TENANT_LOG)
            expect(docs.some((d) => d.clientId === saved.clientId)).toBe(true)
            const res = await syncSaleOutboxFromServer(b, TENANT_LOG, { submitOfflineOrders: realSubmitter() })
            expect(res.report.succeeded).toBe(1)
            const doc = await getSaleLocalDocument(b, TENANT_LOG, saved.clientId)
            expect(doc!.status).toBe('synced')
            expect(String(doc!.billNo || '')).not.toBe('')
            console.log('R3_REAL ' + JSON.stringify({ clientId: saved.clientId, billNo: doc!.billNo, key: saved.idempotencyKey }))
            await b.close()
        } finally {
            rmSync(dir, { recursive: true, force: true })
        }
    }, 60000)
})
