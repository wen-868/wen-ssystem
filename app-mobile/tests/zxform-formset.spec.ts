/**
 * MS-MOB-ZXFORM-FORM-SET-02 · 其余核心表单族 ZXForm 原生离线迁移
 *
 * 覆盖：8 个模板族定义/变体、通用渲染复用守卫、本地单据仓库、通用 outbox 同步/冲突/重试、
 * 旧内容相关幂等键残留清理（幂等/租户/sending-done/其他 action 保护）、页面接线静态守卫。
 */
import { describe, it, expect, beforeEach, afterEach } from 'vitest'
import { readFileSync, mkdtempSync, rmSync, existsSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { createTestDb, type NodeSqliteTestDb } from './helpers/test-db'
import { openLocalDatabaseWithMigrations } from '../src/offline/db/test-only'
import { FormRegistry } from '../src/zxform/core/registry'
import { FormModel } from '../src/zxform/core/model'
import { buildFormView } from '../src/zxform/renderer/view'
import {
    FORMSET_FORM_KEYS,
    FORMSET_DEFINITIONS,
    resolveFormSetDefinition,
    type FormSetKey,
} from '../src/zxform/templates/form-set'
import { buildFormSetPayload, calculateFormSetRow, formSetValuesFromPayload } from '../src/zxform/formset-bridge'
import {
    saveFormSetLocalDocument,
    getFormSetLocalDocument,
    listFormSetLocalDocuments,
    makeFormSetIdempotencyKey,
    newFormSetClientId,
    docTypeOfFormSet,
} from '../src/offline/repositories/form-documents'
import {
    enqueueFormOutbox,
    flushFormOutbox,
    retryFormOutboxFailures,
    getFormOutboxStatus,
} from '../src/offline/sync/form-outbox'
import { cleanupLegacySaleOutboxKeys, makeLegacySaleIdempotencyKey } from '../src/offline/sync/legacy-outbox'
import { makeSaleIdempotencyKey, saveSaleLocalDocument } from '../src/offline/repositories/sale-documents'
import { enqueueOutbox } from '../src/offline/sync/outbox'
import { listOutboxRows, getOutboxRow, updateOutboxRow } from '../src/offline/repositories/outbox-repo'

const APP_MOBILE_DIR = fileURLToPath(new URL('..', import.meta.url))
const readSrc = (rel: string): string => readFileSync(join(APP_MOBILE_DIR, rel), 'utf8')
const TENANT = 'tenant-formset'

describe('8 个模板族：一份模板定义 + 通用 ZXForm 渲染', () => {
    it('模板族齐全且可注册：8 个 formKey、各自 sections/字段、版本 1', () => {
        expect(FORMSET_FORM_KEYS.length).toBe(8)
        expect(FORMSET_FORM_KEYS).toEqual([
            'purchase.create',
            'purchase.inbound',
            'sale.return',
            'purchase.return',
            'finance.receipt',
            'finance.payment',
            'inventory.adjust',
            'party.master',
        ])
        const registry = new FormRegistry()
        for (const key of FORMSET_FORM_KEYS) {
            const def = FORMSET_DEFINITIONS[key]
            expect(def.formKey).toBe(key)
            expect(def.version).toBe(1)
            expect(def.sections.length).toBeGreaterThan(0)
            const hash = registry.register(def)
            expect(hash).toMatch(/^[0-9a-f]+$/)
        }
    })

    it('每族模板都可由 FormModel 承载并经 buildFormView 输出通用渲染视图', () => {
        for (const key of FORMSET_FORM_KEYS) {
            const def = FORMSET_DEFINITIONS[key]
            const model = new FormModel({ definition: def, tenantId: TENANT, localId: `local-${key}`, values: {} })
            const view = buildFormView(model)
            expect(view.formKey).toBe(key)
            expect(view.sections.length).toBeGreaterThan(0)
            for (const section of view.sections) {
                expect(Array.isArray(section.fields)).toBe(true)
            }
        }
    })

    it('party.master 变体：customer/supplier 按模板 fieldOverrides 承载不同字段标签与显隐', () => {
        const customer = resolveFormSetDefinition('party.master', 'customer')
        const supplier = resolveFormSetDefinition('party.master', 'supplier')
        const fieldOf = (def: typeof customer, key: string) => def.sections.flatMap((s) => s.fields).find((f) => f.key === key)!
        expect(customer.variant).toBe('customer')
        expect(supplier.variant).toBe('supplier')
        // 客户变体（/store/members/manage 契约）：mobile 必填，供应商字段隐藏
        expect(fieldOf(customer, 'mobile').hidden).toBe(false)
        expect(fieldOf(customer, 'mobile').required).toBe(true)
        expect(fieldOf(customer, 'supplyType').hidden).toBe(true)
        expect(fieldOf(customer, 'contactMobile').hidden).toBe(true)
        expect(fieldOf(customer, 'settlementType').hidden).toBe(true)
        expect(Boolean(fieldOf(customer, 'customerType').hidden)).toBe(false)
        // 供应商变体（/admin/suppliers 契约）：mobile/customerType 隐藏，supplyType/contactMobile 可见
        expect(fieldOf(supplier, 'mobile').hidden).toBe(true)
        expect(fieldOf(supplier, 'customerType').hidden).toBe(true)
        expect(Boolean(fieldOf(supplier, 'supplyType').hidden)).toBe(false)
        expect(Boolean(fieldOf(supplier, 'contactMobile').hidden)).toBe(false)
        expect(Boolean(fieldOf(supplier, 'settlementType').hidden)).toBe(false)
    })

    it('页面薄壳不含页面私有字段模板：通用页经 ZxFormSection → ZxFormField/ZxFormLineItems 渲染', () => {
        const page = readSrc('src/components/ZxFormSetPage.vue')
        expect(page).toContain("import ZxFormSection from '@/zxform/renderer/ZxFormSection.vue'")
        expect(page).toContain('<ZxFormSection')
        expect(page).toContain('v-for="section in view.sections"')
        expect(page).not.toContain('hasField(')
        expect(page).not.toContain('hasSection(')
        const section = readSrc('src/zxform/renderer/ZxFormSection.vue')
        expect(section).toContain("import ZxFormField from './ZxFormField.vue'")
        expect(section).toContain("import ZxFormLineItems from './ZxFormLineItems.vue'")
        expect(section).toContain('<ZxFormField')
        expect(section).toContain('<ZxFormLineItems')
    })

    it('8 个模板族入口接线到 ZxFormSetPage；保留 legacy 回退（不删除旧页面实现）', () => {
        const purchase = readSrc('src/pages/sales/purchase-create.vue')
        expect(purchase).toContain('<ZxFormSetPage')
        expect(purchase).toContain('form-key="purchase.create"')
        expect(purchase).toContain('form-key="purchase.inbound"')
        expect(purchase).toContain('legacy')
        const returns = readSrc('src/pages/sales/returns.vue')
        expect(returns).toContain('form-key="sale.return"')
        expect(returns).toContain('form-key="purchase.return"')
        const settlement = readSrc('src/pages/sales/settlement.vue')
        expect(settlement).toContain('form-key="finance.receipt"')
        expect(settlement).toContain('form-key="finance.payment"')
        const check = readSrc('src/pages-sub/product/stock-check/create-check.vue')
        expect(check).toContain('form-key="inventory.adjust"')
        expect(existsSync(join(APP_MOBILE_DIR, 'src/pages-sub/product/stock-check/create-check-legacy.vue'))).toBe(true)
        const supplier = readSrc('src/pages-sub/product/suppliers/detail.vue')
        expect(supplier).toContain('form-key="party.master"')
        expect(supplier).toContain('variant="supplier"')
        const member = readSrc('src/pages-sub/marketing/member/member-detail.vue')
        expect(member).toContain('form-key="party.master"')
        expect(member).toContain('variant="customer"')
    })

    it('离线与模板新代码不使用 web-view 或 localStorage 冒充离线库', () => {
        for (const rel of [
            'src/components/ZxFormSetPage.vue',
            'src/zxform/formset-bridge.ts',
            'src/zxform/templates/form-set.ts',
            'src/offline/repositories/form-documents.ts',
            'src/offline/sync/form-outbox.ts',
            'src/offline/sync/form-runtime.ts',
            'src/offline/sync/legacy-outbox.ts',
        ]) {
            const src = readSrc(rel)
            expect(src, `${rel} 不得使用 web-view`).not.toContain('web-view')
            expect(src, `${rel} 不得使用 localStorage`).not.toContain('localStorage')
        }
    })
})

describe('业务表单族本地仓库与通用 outbox', () => {
    let db: NodeSqliteTestDb
    beforeEach(async () => {
        db = (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
    })
    afterEach(async () => {
        await db.close()
    })

    it('8 族均可保存/读回/列出本地单据，且幂等键稳定（同 clientId 内容变化不改键）', async () => {
        for (const formKey of FORMSET_FORM_KEYS) {
            const clientId = `client-${formKey}`
            const built1 = buildFormSetPayload(formKey, { name: '测试', supplierName: '供应商', customerName: '客户', title: '标题', amount: 10 }, [])
            const saved1 = await saveFormSetLocalDocument(db, TENANT, { formKey, clientId, payload: built1.payload, items: built1.items })
            expect(saved1.idempotencyKey).toBe(makeFormSetIdempotencyKey(TENANT, formKey, clientId))
            const doc = await getFormSetLocalDocument(db, TENANT, formKey, clientId)
            expect(doc).not.toBeNull()
            expect(doc!.docType).toBe(docTypeOfFormSet(formKey))
            expect(doc!.status).toBe('draft')
            // 同 clientId 内容变化：幂等键不变（稳定键不含 payload）
            const built2 = buildFormSetPayload(formKey, { name: '改后', supplierName: '供应商2', customerName: '客户2', title: '标题2', amount: 99 }, [])
            const saved2 = await saveFormSetLocalDocument(db, TENANT, { formKey, clientId, payload: built2.payload, items: built2.items })
            expect(saved2.idempotencyKey).toBe(saved1.idempotencyKey)
            const list = await listFormSetLocalDocuments(db, TENANT, formKey)
            expect(list.some((d) => d.clientId === clientId)).toBe(true)
        }
    })

    it('租户隔离：其他租户读不到本租户本地单据', async () => {
        const built = buildFormSetPayload('sale.return', { remark: '隔离' }, [])
        await saveFormSetLocalDocument(db, TENANT, { formKey: 'sale.return', clientId: 'client-iso', payload: built.payload, items: built.items })
        expect(await getFormSetLocalDocument(db, 'other-tenant', 'sale.return', 'client-iso')).toBeNull()
        expect((await listFormSetLocalDocuments(db, 'other-tenant', 'sale.return')).length).toBe(0)
    })

    it('刷新/恢复：明细快照（单位链/因子/基准数量/金额）随本地单据读回', async () => {
        const rows = [
            {
                id: 'r1',
                skuId: 101,
                skuName: '规格A',
                inputUnit: '提',
                inputQty: 2,
                unitPrice: 199,
                mainUnit: '盒',
                units: [
                    { name: '支', baseFactor: 1, isBase: true },
                    { name: '盒', baseFactor: 10, isMain: true },
                    { name: '提', baseFactor: 100 },
                ],
                isGift: false,
            },
        ] as any[]
        const calc = calculateFormSetRow(rows[0])
        expect(calc.baseQty).toBe(200)
        expect(calc.amount).toBe(3980)
        const built = buildFormSetPayload('purchase.create', { supplierId: 7, supplierName: '供', storeId: 1 }, rows)
        await saveFormSetLocalDocument(db, TENANT, { formKey: 'purchase.create', clientId: 'client-snap', payload: built.payload, items: built.items })
        const doc = (await getFormSetLocalDocument(db, TENANT, 'purchase.create', 'client-snap'))!
        expect(doc.items).toHaveLength(1)
        expect(doc.items[0]).toMatchObject({ skuId: 101, inputUnit: '提', inputQty: 2, inputFactor: 100, baseQty: 200, mainFactor: 10, amount: 3980 })
        expect(Array.isArray(doc.items[0].unitsSnapshot)).toBe(true)
        // 载荷 → 表单值恢复
        const vals = formSetValuesFromPayload('purchase.create', doc.payload)
        expect(vals.supplierName).toBe('供')
    })

    it('已同步单据拒绝同 clientId 再编辑重提（新单须新 clientId）', async () => {
        const built = buildFormSetPayload('finance.receipt', { customerName: '客户', amount: 10 }, [])
        const saved = await saveFormSetLocalDocument(db, TENANT, { formKey: 'finance.receipt', clientId: 'client-synced', payload: built.payload, items: built.items })
        await updateOutboxRow(db, TENANT, saved.idempotencyKey, { status: 'pending' }).catch(() => undefined)
        // 手动将本地单据标 synced
        await db.execute("UPDATE zx_local_document SET status = 'synced', bill_no = 'SK-1' WHERE tenant_id = ? AND client_id = ?", [TENANT, 'client-synced'])
        await expect(
            saveFormSetLocalDocument(db, TENANT, { formKey: 'finance.receipt', clientId: 'client-synced', payload: built.payload, items: built.items }),
        ).rejects.toThrow(/已同步/)
    })

    it('通用 outbox：入队去重、成功写回正式单号、冲突落 conflict+zx_conflict、重试同键', async () => {
        const built = buildFormSetPayload('purchase.create', { supplierId: 7, supplierName: '供', storeId: 1 }, [])
        const saved = await saveFormSetLocalDocument(db, TENANT, { formKey: 'purchase.create', clientId: 'client-outbox', payload: built.payload, items: built.items })
        const enq1 = await enqueueFormOutbox(db, TENANT, 'purchase.create', saved.document)
        const enq2 = await enqueueFormOutbox(db, TENANT, 'purchase.create', saved.document)
        expect(enq1.idempotencyKey).toBe(saved.idempotencyKey)
        expect(enq2.inserted).toBe(false)
        const sentKeys: string[] = []
        const report = await flushFormOutbox(db, TENANT, 'purchase.create', {
            submit: async (_formKey, payload) => {
                sentKeys.push(String(payload.idempotencyKey))
                return { success: true, serverNo: 'PO-1', serverId: '1' }
            },
        })
        expect(report.succeeded).toBe(1)
        expect(sentKeys).toEqual([saved.idempotencyKey])
        expect((await getFormSetLocalDocument(db, TENANT, 'purchase.create', 'client-outbox'))!.status).toBe('synced')
        expect((await getFormSetLocalDocument(db, TENANT, 'purchase.create', 'client-outbox'))!.billNo).toBe('PO-1')
        // 冲突
        const built2 = buildFormSetPayload('finance.receipt', { customerName: '冲突客户', amount: 5 }, [])
        const saved2 = await saveFormSetLocalDocument(db, TENANT, { formKey: 'finance.receipt', clientId: 'client-conflict', payload: built2.payload, items: built2.items })
        await enqueueFormOutbox(db, TENANT, 'finance.receipt', saved2.document)
        const conflictReport = await flushFormOutbox(db, TENANT, 'finance.receipt', {
            submit: async () => ({ success: false, errorCode: 'INSUFFICIENT_STOCK', errorMsg: '库存不足' }),
        })
        expect(conflictReport.conflicts).toBe(1)
        const conflictDoc = (await getFormSetLocalDocument(db, TENANT, 'finance.receipt', 'client-conflict'))!
        expect(conflictDoc.status).toBe('conflict')
        expect(conflictDoc.errorCode).toBe('INSUFFICIENT_STOCK')
        const conflicts = await db.query<any>('SELECT * FROM zx_conflict WHERE tenant_id = ? AND idempotency_key = ?', [TENANT, saved2.idempotencyKey])
        expect(conflicts.length).toBe(1)
        expect(conflicts[0].conflict_code).toBe('INSUFFICIENT_STOCK')
        // 人工重试：重置 failed/conflict 后同键重提成功
        const retryKeys: string[] = []
        const retried = await retryFormOutboxFailures(db, TENANT, 'finance.receipt', {
            submit: async (_k, payload) => {
                retryKeys.push(String(payload.idempotencyKey))
                return { success: true, serverNo: 'RC-2', serverId: '2' }
            },
        })
        expect(retried.reset).toBe(1)
        expect(retried.report.succeeded).toBe(1)
        expect(retryKeys).toEqual([saved2.idempotencyKey])
        expect((await getFormSetLocalDocument(db, TENANT, 'finance.receipt', 'client-conflict'))!.status).toBe('synced')
    })

    it('outbox 状态条只统计本族 action，不混入其他表单族/商品 outbox', async () => {
        const built = buildFormSetPayload('sale.return', { customerName: '客户' }, [])
        const saved = await saveFormSetLocalDocument(db, TENANT, { formKey: 'sale.return', clientId: 'client-status', payload: built.payload, items: built.items })
        await enqueueFormOutbox(db, TENANT, 'sale.return', saved.document)
        const built2 = buildFormSetPayload('finance.receipt', { customerName: '客户', amount: 1 }, [])
        const saved2 = await saveFormSetLocalDocument(db, TENANT, { formKey: 'finance.receipt', clientId: 'client-status-2', payload: built2.payload, items: built2.items })
        await enqueueFormOutbox(db, TENANT, 'finance.receipt', saved2.document)
        await enqueueOutbox(db, { tenantId: TENANT, action: 'product.archive', entityType: 'product', entityId: 'sku-x', payload: { name: '商品X' } })
        const status = await getFormOutboxStatus(db, TENANT, 'sale.return')
        expect(status.total).toBe(1)
        expect(status.pending).toBe(1)
        expect(status.items.every((r) => r.action === 'sale.return')).toBe(true)
    })
})

describe('旧内容相关幂等键残留清理（前置）', () => {
    let db: NodeSqliteTestDb
    beforeEach(async () => {
        db = (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
    })
    afterEach(async () => {
        await db.close()
    })

    async function makeSaleDoc(clientId: string) {
        const saved = await saveSaleLocalDocument(db, TENANT, {
            clientId,
            customerName: '客户',
            items: [{ skuId: 101, inputUnit: '件', inputQty: 1, inputFactor: 1, mainUnit: '件', mainFactor: 1, baseQty: 1, unitPrice: 10, amount: 10 }],
        })
        return saved
    }

    it('旧键（内容相关）pending 行被清理；稳定键行保留', async () => {
        const saved = await makeSaleDoc('legacy-1')
        // 以旧版内容相关算法入队（enqueueOutbox 默认键 = 含 payload 的内容键）
        await enqueueOutbox(db, { tenantId: TENANT, action: 'sale.create', entityType: 'sale_order', entityId: 'legacy-1', payload: saved.document.payload })
        const legacyKey = makeLegacySaleIdempotencyKey(TENANT, 'legacy-1', saved.document.payload)
        expect(await getOutboxRow(db, TENANT, legacyKey)).not.toBeNull()
        expect(legacyKey).not.toBe(saved.idempotencyKey)
        const res = await cleanupLegacySaleOutboxKeys(db, TENANT)
        expect(res.removed).toBe(1)
        expect(await getOutboxRow(db, TENANT, legacyKey)).toBeNull()
        // 再执行一次：幂等（无旧键再删）
        const res2 = await cleanupLegacySaleOutboxKeys(db, TENANT)
        expect(res2.removed).toBe(0)
        // 稳定键行不受影响
        await enqueueOutbox(db, { tenantId: TENANT, action: 'sale.create', entityType: 'sale_order', entityId: 'legacy-1', payload: { x: 1 } }, { idempotencyKey: saved.idempotencyKey })
        const res3 = await cleanupLegacySaleOutboxKeys(db, TENANT)
        expect(res3.removed).toBe(0)
        expect(await getOutboxRow(db, TENANT, saved.idempotencyKey)).not.toBeNull()
    })

    it('旧键清理只处理同租户同 sale.create，不误删其他 action', async () => {
        const saved = await makeSaleDoc('legacy-2')
        const legacyKey = makeLegacySaleIdempotencyKey(TENANT, 'legacy-2', saved.document.payload)
        const otherKey = makeSaleIdempotencyKey(TENANT, 'legacy-2')
        // 其他 action，但同一 entityId/entityType 且旧键算法等同（只有 action 过滤能保护它）
        await enqueueOutbox(
            db,
            { tenantId: TENANT, action: 'product.archive', entityType: 'sale_order', entityId: 'legacy-2', payload: saved.document.payload },
            { idempotencyKey: legacyKey },
        )
        await enqueueOutbox(db, { tenantId: TENANT, action: 'sale.create', entityType: 'sale_order', entityId: 'legacy-2', payload: saved.document.payload }, { idempotencyKey: otherKey })
        const res = await cleanupLegacySaleOutboxKeys(db, TENANT)
        expect(res.removed).toBe(0)
        expect(await getOutboxRow(db, TENANT, legacyKey)).not.toBeNull()
    })

    it('旧键清理保护 sending/done 行', async () => {
        const saved = await makeSaleDoc('legacy-3')
        const legacyKey = makeLegacySaleIdempotencyKey(TENANT, 'legacy-3', saved.document.payload)
        await enqueueOutbox(db, { tenantId: TENANT, action: 'sale.create', entityType: 'sale_order', entityId: 'legacy-3', payload: saved.document.payload }, { idempotencyKey: legacyKey })
        await updateOutboxRow(db, TENANT, legacyKey, { status: 'sending' })
        const resSending = await cleanupLegacySaleOutboxKeys(db, TENANT)
        expect(resSending.removed).toBe(0)
        expect(await getOutboxRow(db, TENANT, legacyKey)).not.toBeNull()
        await updateOutboxRow(db, TENANT, legacyKey, { status: 'done' })
        const resDone = await cleanupLegacySaleOutboxKeys(db, TENANT)
        expect(resDone.removed).toBe(0)
        expect(await getOutboxRow(db, TENANT, legacyKey)).not.toBeNull()
    })

    it('旧键清理可重复执行幂等', async () => {
        const saved = await makeSaleDoc('legacy-idem')
        const legacyKey = makeLegacySaleIdempotencyKey(TENANT, 'legacy-idem', saved.document.payload)
        await enqueueOutbox(db, { tenantId: TENANT, action: 'sale.create', entityType: 'sale_order', entityId: 'legacy-idem', payload: saved.document.payload }, { idempotencyKey: legacyKey })
        const first = await cleanupLegacySaleOutboxKeys(db, TENANT)
        expect(first.removed).toBe(1)
        const second = await cleanupLegacySaleOutboxKeys(db, TENANT)
        expect(second.removed).toBe(0)
        expect(second.scanned).toBeGreaterThanOrEqual(0)
    })

    it('旧键清理跨租户隔离：只清理指定租户，他租户旧键保留', async () => {
        const savedA = await makeSaleDoc('legacy-a')
        const savedB = await saveSaleLocalDocument(db, 'tenant-other', {
            clientId: 'legacy-b',
            customerName: '客户',
            items: [{ skuId: 101, inputUnit: '件', inputQty: 1, inputFactor: 1, mainUnit: '件', mainFactor: 1, baseQty: 1, unitPrice: 10, amount: 10 }],
        })
        const keyA = makeLegacySaleIdempotencyKey(TENANT, 'legacy-a', savedA.document.payload)
        const keyB = makeLegacySaleIdempotencyKey('tenant-other', 'legacy-b', savedB.document.payload)
        await enqueueOutbox(db, { tenantId: TENANT, action: 'sale.create', entityType: 'sale_order', entityId: 'legacy-a', payload: savedA.document.payload }, { idempotencyKey: keyA })
        await enqueueOutbox(db, { tenantId: 'tenant-other', action: 'sale.create', entityType: 'sale_order', entityId: 'legacy-b', payload: savedB.document.payload }, { idempotencyKey: keyB })
        const res = await cleanupLegacySaleOutboxKeys(db, TENANT)
        expect(res.removed).toBe(1)
        expect(await getOutboxRow(db, TENANT, keyA)).toBeNull()
        expect(await getOutboxRow(db, 'tenant-other', keyB)).not.toBeNull()
    })

    it('无本地单据确认的旧键行不误删；新库空操作', async () => {
        const legacyKey = makeLegacySaleIdempotencyKey(TENANT, 'ghost-client', { a: 1 })
        await enqueueOutbox(db, { tenantId: TENANT, action: 'sale.create', entityType: 'sale_order', entityId: 'ghost-client', payload: { a: 1 } }, { idempotencyKey: legacyKey })
        const res = await cleanupLegacySaleOutboxKeys(db, TENANT)
        expect(res.removed).toBe(0)
        expect(await getOutboxRow(db, TENANT, legacyKey)).not.toBeNull()
        // 新库空操作
        const fresh = (await openLocalDatabaseWithMigrations(createTestDb())).db as NodeSqliteTestDb
        try {
            const resFresh = await cleanupLegacySaleOutboxKeys(fresh)
            expect(resFresh.removed).toBe(0)
        } finally {
            await fresh.close()
        }
    })

    it('文件库重开后清理结果持久化（旧键不残留）', async () => {
        const dir = mkdtempSync(join(tmpdir(), 'zxform-formset-legacy-'))
        const file = join(dir, 'legacy.db')
        try {
            const a = createTestDb(file)
            await a.open()
            const { runMigrations } = await import('../src/offline/db/migrations')
            await runMigrations(a)
            const saved = await saveSaleLocalDocument(a, TENANT, {
                clientId: 'legacy-file',
                customerName: '客户',
                items: [{ skuId: 1, inputUnit: '件', inputQty: 1, inputFactor: 1, mainUnit: '件', mainFactor: 1, baseQty: 1, unitPrice: 1, amount: 1 }],
            })
            const legacyKey = makeLegacySaleIdempotencyKey(TENANT, 'legacy-file', saved.document.payload)
            await enqueueOutbox(a, { tenantId: TENANT, action: 'sale.create', entityType: 'sale_order', entityId: 'legacy-file', payload: saved.document.payload }, { idempotencyKey: legacyKey })
            const res = await cleanupLegacySaleOutboxKeys(a, TENANT)
            expect(res.removed).toBe(1)
            await a.close()
            const b = createTestDb(file)
            await b.open()
            expect(await getOutboxRow(b, TENANT, legacyKey)).toBeNull()
            await b.close()
        } finally {
            rmSync(dir, { recursive: true, force: true })
        }
    })
})
