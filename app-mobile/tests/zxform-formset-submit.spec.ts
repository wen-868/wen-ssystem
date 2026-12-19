/**
 * MS-MOB-ZXFORM-FORM-SET-02 · 门1 返工 R1–R5 专项契约测试
 *
 * - R1 门店归属：不再静默默认 storeId=1；来自用户门店/门店列表/选择值，无门店被校验阻断；
 * - R2 供应商/客户选择与必填：supplierId/customerId=0 不可提交；
 * - R3 往来主档载荷逐字段对齐真实 API（客户 /store/members/manage、供应商 /admin/suppliers）；
 * - R4 inventory.adjust：CHECK 隐藏明细且只提交 { storeId, remark }，ADJUST 才逐行调整；
 * - R5 8 族真实提交适配（createFormSetSubmitter）的入参契约/响应映射/校验/错误分类。
 */
import { describe, it, expect, beforeEach, vi } from 'vitest'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { FormModel } from '../src/zxform/core/model'
import { buildFormView } from '../src/zxform/renderer/view'
import {
    FORMSET_DEFINITIONS,
    resolveFormSetDefinition,
    type FormSetKey,
} from '../src/zxform/templates/form-set'
import { buildFormSetPayload, createFormSetBridge, formSetValuesFromPayload, resolveInitialStore } from '../src/zxform/formset-bridge'

const apiMocks = vi.hoisted(() => ({
    createOrder: vi.fn(),
    createInStock: vi.fn(),
    saleReturnCreate: vi.fn(),
    purchaseReturnCreate: vi.fn(),
    receiptCreate: vi.fn(),
    paymentCreate: vi.fn(),
    stockCheckCreate: vi.fn(),
    inventoryAdjust: vi.fn(),
    customerManageCreate: vi.fn(),
    customerAdminCreate: vi.fn(),
    supplierCreate: vi.fn(),
}))

vi.mock('../src/api/modules/purchase', () => ({
    purchaseApi: { createOrder: apiMocks.createOrder, createInStock: apiMocks.createInStock },
}))
vi.mock('../src/api/modules/returns', () => ({
    saleReturnApi: { create: apiMocks.saleReturnCreate },
    purchaseReturnApi: { create: apiMocks.purchaseReturnCreate },
}))
vi.mock('../src/api/modules/receipts', () => ({ receiptApi: { create: apiMocks.receiptCreate } }))
vi.mock('../src/api/modules/finance', () => ({ paymentNewApi: { create: apiMocks.paymentCreate } }))
vi.mock('../src/api/modules/stock-check', () => ({ stockCheckApi: { create: apiMocks.stockCheckCreate } }))
vi.mock('../src/api/modules/inventory', () => ({ inventoryApi: { adjust: apiMocks.inventoryAdjust } }))
vi.mock('../src/api/modules/customers', () => ({
    customersApi: { createMemberManage: apiMocks.customerManageCreate, create: apiMocks.customerAdminCreate },
}))
vi.mock('../src/api/modules/suppliers', () => ({ supplierApi: { create: apiMocks.supplierCreate } }))

import { createFormSetSubmitter } from '../src/offline/sync/form-runtime'

const APP_MOBILE_DIR = fileURLToPath(new URL('..', import.meta.url))
const readSrc = (rel: string): string => readFileSync(join(APP_MOBILE_DIR, rel), 'utf8')
const TENANT = 'tenant-formset-submit'

const ROW = {
    id: 'r1',
    skuId: 101,
    skuName: '商品A',
    inputUnit: '件',
    inputQty: 2,
    unitPrice: 10,
    mainUnit: '件',
    units: [{ name: '件', baseFactor: 1, isMain: true }],
    isGift: false,
} as any

function makeModel(formKey: FormSetKey, values: Record<string, unknown> = {}, variant?: string): FormModel {
    const definition = resolveFormSetDefinition(formKey, variant)
    const m = new FormModel({
        definition,
        tenantId: TENANT,
        localId: `local-${formKey}`,
        values,
    })
    const hasCountField = definition.sections.some((s) => s.fields.some((f) => f.key === 'itemCount' && f.type === 'derived'))
    if (hasCountField) m.setValue('itemCount', Array.isArray(values.items) ? values.items.length : 0)
    return m
}

beforeEach(() => {
    for (const fn of Object.values(apiMocks)) fn.mockReset()
})

describe('R1 · 门店归属不再静默默认 storeId=1', () => {
    it('resolveInitialStore：用户门店优先 → 门店列表首项 → 双缺失返回 0（绝不返回 1）', () => {
        const stores = [{ id: 8, name: '南山店' }, { id: 9, name: '福田店' }]
        expect(resolveInitialStore(9, stores)).toEqual({ storeId: 9, storeName: '福田店' })
        // 用户门店不在列表时仍用用户门店（不是列表首项、更不是 1）
        expect(resolveInitialStore(7, stores)).toEqual({ storeId: 7, storeName: '门店 7' })
        // 用户无门店 → 门店列表首项
        expect(resolveInitialStore(0, stores)).toEqual({ storeId: 8, storeName: '南山店' })
        // 用户无门店且列表为空 → 0，由校验阻断
        expect(resolveInitialStore(0, [])).toEqual({ storeId: 0, storeName: '' })
        expect(resolveInitialStore(undefined, [])).toEqual({ storeId: 0, storeName: '' })
    })

    it('模板去掉了 storeId 默认值 1；选择器字段走 pick-store', () => {
        for (const formKey of ['purchase.create', 'purchase.inbound', 'sale.return', 'purchase.return', 'inventory.adjust'] as FormSetKey[]) {
            const def = FORMSET_DEFINITIONS[formKey]
            const fields = def.sections.flatMap((s) => s.fields)
            const storeIdField = fields.find((f) => f.key === 'storeId')!
            const storeNameField = fields.find((f) => f.key === 'storeName')!
            expect(storeIdField.defaultValue, `${formKey} storeId 不得默认 1`).not.toBe(1)
            expect(storeNameField.widget?.picker).toBe(true)
            expect(storeNameField.widget?.pickerAction).toBe('pick-store')
        }
        const src = readSrc('src/zxform/templates/form-set.ts')
        expect(src).not.toMatch(/key:\s*'storeId'[^\n]*defaultValue:\s*1/)
        expect(src).not.toContain('defaultValue: 1,')
        // 桥接器里不再有 toNumber(v.storeId, 1) 这类静默兜底
        const bridge = readSrc('src/zxform/formset-bridge.ts')
        expect(bridge).not.toMatch(/store(Id|_id)[^\n]*\?\?\s*1/)
        expect(bridge).not.toContain('toNumber(v.storeId, 1)')
        expect(bridge).toContain('resolveInitialStore')
    })

    it('通用薄壳用当前用户门店/门店列表初始化并加载真实接口选项', () => {
        const page = readSrc('src/components/ZxFormSetPage.vue')
        expect(page).toContain('resolveInitialStore')
        expect(page).toContain("(userStore.user as any)?.storeId")
        expect(page).toContain('storesApi.list')
        expect(page).toContain('supplierApi.getList')
        expect(page).toContain('customersApi.list')
        expect(page).toContain("openPicker: (kind) => { openPicker(kind) }")
        expect(page).toContain("bridge.set('storeId', opt.id)")
        expect(page).toContain("bridge.set('storeName', opt.name)")
        expect(page).toContain('filteredPickerOptions')
        const template = readSrc('src/zxform/templates/form-set.ts')
        expect(template).toContain("pickerAction: 'pick-store'")
    })

    it('payload storeId 来自所选/初始化门店；未选时为 0 而不是 1', () => {
        const withStore = buildFormSetPayload('purchase.create', { supplierId: 7, supplierName: '供A', storeId: 9, storeName: '福田店' }, [ROW])
        expect(withStore.payload.storeId).toBe(9)
        expect(withStore.payload.storeName).toBe('福田店')
        const withoutStore = buildFormSetPayload('purchase.create', { supplierId: 7, supplierName: '供A' }, [ROW])
        expect(withoutStore.payload.storeId).toBe(0)
        const inbound = buildFormSetPayload('purchase.inbound', { supplierId: 7, supplierName: '供A', storeId: 9 }, [ROW])
        expect(inbound.payload.store_id).toBe(9)
        const adjustCheck = buildFormSetPayload('inventory.adjust', { storeId: 9, title: '盘点', adjustMode: 'CHECK' }, [])
        expect(adjustCheck.payload.storeId).toBe(9)
    })

    it('门店必填校验：storeId=0 时 5 个门店类模板校验失败并阻断提交', () => {
        for (const formKey of ['purchase.create', 'purchase.inbound', 'purchase.return'] as FormSetKey[]) {
            const model = makeModel(formKey, {
                supplierId: 7, supplierName: '供A', storeId: 0,
                items: [ROW],
            })
            const res = model.validate()
            expect(res.valid, formKey).toBe(false)
            expect((res.errors.storeName || []).join(' ')).toContain('请选择门店')
        }
        const saleReturn = makeModel('sale.return', { storeId: 0, items: [ROW] })
        expect(saleReturn.validate().errors.storeName?.join(' ')).toContain('请选择门店')
        const adjust = makeModel('inventory.adjust', { storeId: 0, title: '盘点', adjustMode: 'CHECK' })
        expect(adjust.validate().errors.storeName?.join(' ')).toContain('请选择门店')
        // storeId 有效时门店校验通过
        const okModel = makeModel('purchase.create', { supplierId: 7, supplierName: '供A', storeId: 9, storeName: '福田店', items: [ROW] })
        expect(okModel.validate().errors.storeName).toBeUndefined()
    })
})

describe('R2 · 供应商/客户选择与必填校验', () => {
    it('模板对采购/入库/采购退货/付款要求供应商必填，对收款要求客户必填', () => {
        for (const formKey of ['purchase.create', 'purchase.inbound', 'purchase.return'] as FormSetKey[]) {
            const model = makeModel(formKey, { storeId: 9, storeName: '店', supplierId: 0, supplierName: '', items: [ROW] })
            const res = model.validate()
            expect(res.valid, formKey).toBe(false)
            expect((res.errors.supplierName || []).join(' '), formKey).toContain('请选择供应商')
        }
        const pay = makeModel('finance.payment', { supplierId: 0, supplierName: '', amount: 10 })
        expect(pay.validate().errors.supplierName?.join(' ')).toContain('请选择供应商')
        const receipt = makeModel('finance.receipt', { customerId: 0, customerName: '', amount: 10 })
        expect(receipt.validate().errors.customerName?.join(' ')).toContain('请选择客户')
        // 销售退货允许散客（客户可选）
        const saleReturn = makeModel('sale.return', { storeId: 9, storeName: '店', items: [ROW] })
        expect(saleReturn.validate().valid).toBe(true)
        // 选中供应商/客户后通过
        const okPurchase = makeModel('purchase.create', { storeId: 9, storeName: '店', supplierId: 7, supplierName: '供A', items: [ROW] })
        expect(okPurchase.validate().valid).toBe(true)
        const okReceipt = makeModel('finance.receipt', { customerId: 3, customerName: '客户A', amount: 10 })
        expect(okReceipt.validate().valid).toBe(true)
    })

    it('模板提供真实选择器（非裸数字 supplierId/customerId），页面回填 id + 名称', () => {
        const fields = FORMSET_DEFINITIONS['purchase.create'].sections.flatMap((s) => s.fields)
        const supplierField = fields.find((f) => f.key === 'supplierName')!
        expect(supplierField.type).toBe('selectCustom')
        expect(supplierField.widget?.picker).toBe(true)
        expect(supplierField.widget?.pickerAction).toBe('pick-supplier')
        const receiptFields = FORMSET_DEFINITIONS['finance.receipt'].sections.flatMap((s) => s.fields)
        const customerField = receiptFields.find((f) => f.key === 'customerName')!
        expect(customerField.widget?.pickerAction).toBe('pick-customer')
        const page = readSrc('src/components/ZxFormSetPage.vue')
        expect(page).toContain("bridge.set('supplierId', opt.id)")
        expect(page).toContain("bridge.set('supplierName', opt.name)")
        expect(page).toContain("bridge.set('customerId', opt.id)")
        expect(page).toContain("bridge.set('customerName', opt.name)")
        expect(page).toContain('supplierOptions')
        expect(page).toContain('customerOptions')
    })

    it('提交器硬校验：supplierId/customerId=0 直接拒绝且不调用任何真实 API', async () => {
        const submit = createFormSetSubmitter()
        const r1 = await submit('purchase.create', { supplierId: 0, supplierName: '', storeId: 9, items: [{}] })
        expect(r1.success).toBe(false)
        expect(r1.errorCode).toBe('INVALID_SUPPLIER')
        const r2 = await submit('purchase.inbound', { supplier_id: 0, supplier_name: '', store_id: 9, items: [{}] })
        expect(r2.errorCode).toBe('INVALID_SUPPLIER')
        const r3 = await submit('purchase.return', { supplier_id: 0, supplier_name: '', store_id: 9, items: [{}] })
        expect(r3.errorCode).toBe('INVALID_SUPPLIER')
        const r4 = await submit('finance.payment', { supplierId: 0, supplierName: '', amount: 10 })
        expect(r4.errorCode).toBe('INVALID_SUPPLIER')
        const r5 = await submit('finance.receipt', { customerId: 0, customerName: '', amount: 10 })
        expect(r5.errorCode).toBe('INVALID_CUSTOMER')
        const r6 = await submit('purchase.create', { supplierId: 7, supplierName: '供A', storeId: 0, items: [{}] })
        expect(r6.errorCode).toBe('INVALID_STORE')
        expect(apiMocks.createOrder).not.toHaveBeenCalled()
        expect(apiMocks.createInStock).not.toHaveBeenCalled()
        expect(apiMocks.purchaseReturnCreate).not.toHaveBeenCalled()
        expect(apiMocks.paymentCreate).not.toHaveBeenCalled()
        expect(apiMocks.receiptCreate).not.toHaveBeenCalled()
    })

    it('商品明细必填规则生效，且桥接器在加入商品后同步 itemCount', () => {
        const empty = makeModel('purchase.create', { supplierId: 7, supplierName: '供A', storeId: 9, storeName: '店' })
        const res = empty.validate()
        expect(res.valid).toBe(false)
        expect((res.errors.items || []).join(' ')).toContain('请至少添加一个商品')
        const model = makeModel('purchase.create', { supplierId: 7, supplierName: '供A', storeId: 9, storeName: '店' })
        const editor = createFormSetBridge({
            model: { value: model } as any,
            editable: () => true,
            bump: () => undefined,
            onNeedEdit: () => undefined,
            openProductPicker: () => undefined,
            openScanAdd: () => undefined,
        })
        editor.addProduct({ skuId: 101, skuName: '商品A', mainUnit: '件', units: [{ name: '件', baseFactor: 1, isMain: true }], retailPrice: 10 } as any)
        expect(model.getValue('itemCount')).toBe(1)
        expect(model.validate().valid).toBe(true)
    })
})

describe('R3 · party.master 载荷逐字段对齐真实 API 契约', () => {
    const customerValues = {
        name: ' 张三 ',
        mobile: '13800138000',
        customerType: 'WHOLESALE',
        contact: '李四',
        address: '南山区 1 号',
        cardNo: 'C-001',
        gender: 'MALE',
        birthday: '1990-01-01',
        province: '广东省',
        city: '深圳市',
        district: '南山区',
        tags: 'VIP,老客',
        remark: '备注',
        // 供应商/无效字段：不应出现在客户载荷
        supplyType: '水饮',
        priceTier: 'MEMBER',
        category: 'x',
        contactPerson: 'x',
    }

    it('客户载荷只包含 /store/members/manage zod 字段（customerType/contact/会员扩展字段），无 priceTier/category/contactPerson', () => {
        const built = buildFormSetPayload('party.master', customerValues, [], { partyKind: 'customer' })
        expect(built.payload).toEqual({
            partyKind: 'customer',
            name: '张三',
            mobile: '13800138000',
            customerType: 'WHOLESALE',
            contact: '李四',
            address: '南山区 1 号',
            cardNo: 'C-001',
            gender: 'MALE',
            birthday: '1990-01-01',
            province: '广东省',
            city: '深圳市',
            district: '南山区',
            tags: 'VIP,老客',
            remark: '备注',
        })
        expect(built.payload).not.toHaveProperty('priceTier')
        expect(built.payload).not.toHaveProperty('category')
        expect(built.payload).not.toHaveProperty('contactPerson')
        expect(built.payload).not.toHaveProperty('supplyType')
        // 后端不支持的客户类型（MEMBER）归一为 RETAIL，不再发送 MEMBER
        const member = buildFormSetPayload('party.master', { name: '李', mobile: '13900139000', customerType: 'MEMBER' }, [], { partyKind: 'customer' })
        expect(member.payload.customerType).toBe('RETAIL')
        const opts = FORMSET_DEFINITIONS['party.master'].sections.flatMap((s) => s.fields).find((f) => f.key === 'customerType')!.widget?.options as any[]
        expect(opts.map((o) => o.value)).toEqual(['RETAIL', 'WHOLESALE'])
    })

    it('客户提交走 POST /store/members/manage（createMemberManage），入参剥离 partyKind，响应 id 映射 serverId', async () => {
        apiMocks.customerManageCreate.mockResolvedValue({ id: 88 })
        const built = buildFormSetPayload('party.master', customerValues, [], { partyKind: 'customer' })
        const submit = createFormSetSubmitter()
        const res = await submit('party.master', built.payload)
        expect(res.success).toBe(true)
        expect(res.serverId).toBe('88')
        expect(res.serverNo).toBe('张三')
        expect(apiMocks.customerManageCreate).toHaveBeenCalledTimes(1)
        const arg = apiMocks.customerManageCreate.mock.calls[0][0]
        expect(arg).not.toHaveProperty('partyKind')
        expect(arg).toMatchObject({ name: '张三', mobile: '13800138000', customerType: 'WHOLESALE', contact: '李四' })
        expect(arg).not.toHaveProperty('priceTier')
        expect(arg).not.toHaveProperty('category')
        expect(arg).not.toHaveProperty('contactPerson')
        expect(apiMocks.customerAdminCreate).not.toHaveBeenCalled()
    })

    it('客户手机号：模板格式校验 + 必填；提交器拒绝非法手机号', async () => {
        const empty = makeModel('party.master', { name: '张三', mobile: '' }, 'customer')
        const emptyRes = empty.validate()
        expect(emptyRes.valid).toBe(false)
        expect(emptyRes.errors.mobile?.join(' ')).toContain('不能为空')
        const bad = makeModel('party.master', { name: '张三', mobile: '12345' }, 'customer')
        expect(bad.validate().errors.mobile?.join(' ')).toContain('手机号格式不正确')
        const good = makeModel('party.master', { name: '张三', mobile: '13800138000' }, 'customer')
        expect(good.validate().valid).toBe(true)
        const submit = createFormSetSubmitter()
        const r = await submit('party.master', { partyKind: 'customer', name: '张三', mobile: '12345', customerType: 'RETAIL' })
        expect(r.success).toBe(false)
        expect(r.errorCode).toBe('INVALID_MOBILE')
        expect(apiMocks.customerManageCreate).not.toHaveBeenCalled()
    })

    it('供应商载荷包含 /admin/suppliers 字段（supplyType/contactMobile/settlementType 等），无客户字段', async () => {
        const built = buildFormSetPayload('party.master', {
            name: '供A',
            shortName: 'A',
            supplyType: '水饮',
            contactPerson: '王五',
            contactMobile: '13700137000',
            settlementType: 'MONTHLY',
            settlementDay: '15',
            taxRate: 0.13,
            bankName: '某银行',
            bankAccount: '6222',
            bankAccountName: '供A',
            province: '广东省',
            city: '深圳市',
            district: '宝安区',
            address: '路 2 号',
            remark: '主供',
            // 客户/无效字段不应出现
            mobile: '13800138000',
            customerType: 'WHOLESALE',
            contact: 'x',
            priceTier: 'MEMBER',
            category: 'x',
        }, [], { partyKind: 'supplier' })
        expect(built.payload).toEqual({
            partyKind: 'supplier',
            name: '供A',
            shortName: 'A',
            supplyType: '水饮',
            contactPerson: '王五',
            contactMobile: '13700137000',
            settlementType: 'MONTHLY',
            settlementDay: 15,
            taxRate: 0.13,
            bankName: '某银行',
            bankAccount: '6222',
            bankAccountName: '供A',
            province: '广东省',
            city: '深圳市',
            district: '宝安区',
            address: '路 2 号',
            remark: '主供',
        })
        expect(built.payload).not.toHaveProperty('mobile')
        expect(built.payload).not.toHaveProperty('customerType')
        expect(built.payload).not.toHaveProperty('category')
        expect(built.payload).not.toHaveProperty('priceTier')
        // 供应商联系电话格式校验（可选但填写后须合法）
        const badMobile = makeModel('party.master', { name: '供A', contactMobile: 'abc' }, 'supplier')
        expect(badMobile.validate().errors.contactMobile?.join(' ')).toContain('手机号格式不正确')
        apiMocks.supplierCreate.mockResolvedValue({ id: 5, name: '供A' })
        const submit = createFormSetSubmitter()
        const res = await submit('party.master', built.payload)
        expect(res.success).toBe(true)
        expect(res.serverId).toBe('5')
        expect(apiMocks.supplierCreate).toHaveBeenCalledTimes(1)
        const arg = apiMocks.supplierCreate.mock.calls[0][0]
        expect(arg).not.toHaveProperty('partyKind')
        expect(arg).toMatchObject({ name: '供A', supplyType: '水饮', contactMobile: '13700137000', settlementType: 'MONTHLY', settlementDay: 15, taxRate: 0.13 })
    })

    it('模板/提交器均不再出现旧 admin/members 客户契约的 priceTier/category 字段', () => {
        const def = resolveFormSetDefinition('party.master', 'customer')
        const keys = def.sections.flatMap((s) => s.fields).filter((f) => !f.hidden).map((f) => f.key)
        expect(keys).not.toContain('priceTier')
        expect(keys).not.toContain('category')
        expect(keys).not.toContain('contactPerson')
        expect(keys).toEqual(expect.arrayContaining(['name', 'mobile', 'customerType', 'contact', 'cardNo', 'gender', 'birthday', 'tags']))
        const restored = formSetValuesFromPayload('party.master', { name: '供A', supplyType: '水饮', contactMobile: '13700137000', settlementDay: 15 })
        expect(restored.supplyType).toBe('水饮')
        expect(restored.contactMobile).toBe('13700137000')
        expect(restored.settlementDay).toBe(15)
    })
})

describe('R4 · inventory.adjust 的 CHECK/ADJUST 分支（不静默丢弃已录明细）', () => {
    it('CHECK 模式隐藏 items/数量汇总/原因；ADJUST 模式显示并要求至少一个商品', () => {
        const checkModel = makeModel('inventory.adjust', { storeId: 9, storeName: '店', title: '盘点', adjustMode: 'CHECK', items: [ROW] })
        const checkView = buildFormView(checkModel)
        const visibleKeys = (view: ReturnType<typeof buildFormView>) => view.sections.flatMap((s) => s.fields.map((f) => f.key))
        expect(visibleKeys(checkView)).not.toContain('items')
        expect(visibleKeys(checkView)).not.toContain('itemCount')
        expect(visibleKeys(checkView)).not.toContain('totalQty')
        expect(visibleKeys(checkView)).not.toContain('reason')
        // CHECK 模式即使没有商品也可通过（不要求明细）
        expect(checkModel.validate().valid).toBe(true)

        const adjustModel = makeModel('inventory.adjust', { storeId: 9, storeName: '店', title: '调整', adjustMode: 'ADJUST' })
        const adjustView = buildFormView(adjustModel)
        expect(visibleKeys(adjustView)).toEqual(expect.arrayContaining(['items', 'itemCount', 'totalQty', 'reason']))
        const emptyRes = adjustModel.validate()
        expect(emptyRes.valid).toBe(false)
        expect((emptyRes.errors.items || []).join(' ')).toContain('请至少添加一个商品')
    })

    it('CHECK 载荷/本地快照 items 为空（不把隐藏行假装提交）；ADJUST 才携带明细', () => {
        const checkBuilt = buildFormSetPayload('inventory.adjust', { storeId: 9, title: '盘点', adjustMode: 'CHECK' }, [ROW])
        expect((checkBuilt.payload.items as any[]).length).toBe(0)
        expect(checkBuilt.items.length).toBe(0)
        const adjustBuilt = buildFormSetPayload('inventory.adjust', { storeId: 9, title: '调整', adjustMode: 'ADJUST', reason: '损耗' }, [ROW])
        expect((adjustBuilt.payload.items as any[]).length).toBe(1)
        expect(adjustBuilt.items.length).toBe(1)
        expect(adjustBuilt.payload.items[0]).toMatchObject({ skuId: 101, change: 2 })
    })

    it('CHECK 提交器只调 stockCheckApi.create({ storeId, remark })，标题并入备注；ADJUST 逐行调 inventoryApi.adjust 并带门店', async () => {
        const submit = createFormSetSubmitter()
        apiMocks.stockCheckCreate.mockResolvedValue({ checkId: 9, checkNo: 'PD-1' })
        const checkBuilt = buildFormSetPayload('inventory.adjust', { storeId: 9, title: '2026 年 7 月盘点', adjustMode: 'CHECK', remark: '季度盘点' }, [ROW])
        const r1 = await submit('inventory.adjust', checkBuilt.payload)
        expect(r1.success).toBe(true)
        expect(r1.serverNo).toBe('PD-1')
        expect(r1.serverId).toBe('9')
        expect(apiMocks.stockCheckCreate).toHaveBeenCalledTimes(1)
        const checkArg = apiMocks.stockCheckCreate.mock.calls[0][0]
        expect(checkArg).toEqual({ storeId: 9, remark: '2026 年 7 月盘点 · 季度盘点' })
        expect(checkArg).not.toHaveProperty('items')
        expect(apiMocks.inventoryAdjust).not.toHaveBeenCalled()

        apiMocks.stockCheckCreate.mockClear()
        apiMocks.inventoryAdjust.mockResolvedValue(undefined)
        const adjustBuilt = buildFormSetPayload('inventory.adjust', { storeId: 9, title: '调整', adjustMode: 'ADJUST', reason: '损耗', items: [ROW] }, [ROW])
        const r2 = await submit('inventory.adjust', adjustBuilt.payload)
        expect(r2.success).toBe(true)
        expect(apiMocks.inventoryAdjust).toHaveBeenCalledTimes(1)
        expect(apiMocks.inventoryAdjust).toHaveBeenCalledWith(101, 2, '损耗', 'OFFLINE', 9)
        expect(apiMocks.stockCheckCreate).not.toHaveBeenCalled()
    })

    it('ADJUST 无明细/无门店直接拒绝；CHECK 缺门店直接拒绝', async () => {
        const submit = createFormSetSubmitter()
        const r1 = await submit('inventory.adjust', { adjustMode: 'ADJUST', storeId: 9, title: '调整', reason: 'x', items: [] })
        expect(r1.errorCode).toBe('INVALID_ITEMS')
        const r2 = await submit('inventory.adjust', { adjustMode: 'CHECK', storeId: 0, title: '盘点', remark: '' })
        expect(r2.errorCode).toBe('INVALID_STORE')
        expect(apiMocks.stockCheckCreate).not.toHaveBeenCalled()
        expect(apiMocks.inventoryAdjust).not.toHaveBeenCalled()
    })
})

describe('R5 · 8 族真实提交适配（createFormSetSubmitter）契约与映射', () => {
    it('purchase.create：剔除 storeName，按真实契约发送 storeId/supplierId/expectedDate/含税税率，响应 purchaseNo 映射', async () => {
        apiMocks.createOrder.mockResolvedValue({ purchaseNo: 'PO-1', id: 11 })
        const built = buildFormSetPayload('purchase.create', {
            supplierId: 7, supplierName: '供A', storeId: 9, storeName: '福田店',
            orderDate: '2026-12-19', taxIncluded: true, taxRate: 13, remark: '急采',
        }, [ROW])
        const res = await createFormSetSubmitter()('purchase.create', built.payload)
        expect(res).toMatchObject({ success: true, serverNo: 'PO-1', serverId: '11' })
        const arg = apiMocks.createOrder.mock.calls[0][0]
        expect(arg).not.toHaveProperty('storeName')
        expect(arg).toMatchObject({ supplierId: 7, supplierName: '供A', storeId: 9, expectedDate: '2026-12-19', discountAmount: 0, remark: '急采' })
        expect(arg.items[0]).toMatchObject({ skuId: 101, skuName: '商品A', inputUnit: '件', inputQty: 2, unitPrice: 10, taxRate: 0.13 })
    })

    it('purchase.inbound：snake_case 契约（store_id/supplier_id/order_no/items.sku_id），响应 inStockNo 映射', async () => {
        apiMocks.createInStock.mockResolvedValue({ inStockNo: 'RK-1', id: 12 })
        const built = buildFormSetPayload('purchase.inbound', { supplierId: 7, supplierName: '供A', storeId: 9 }, [ROW])
        const res = await createFormSetSubmitter()('purchase.inbound', built.payload)
        expect(res).toMatchObject({ success: true, serverNo: 'RK-1', serverId: '12' })
        const arg = apiMocks.createInStock.mock.calls[0][0]
        expect(arg).not.toHaveProperty('storeName')
        expect(arg).toMatchObject({ supplier_id: 7, supplier_name: '供A', store_id: 9, order_no: '' })
        expect(arg.items[0]).toMatchObject({ sku_id: 101, sku_name: '商品A', box_qty: 0, bottle_qty: 2, input_unit: '件', input_qty: 2, unit_price: 10 })
    })

    it('sale.return：storeId 必填、客户可选（未选不发送 customerId）；响应 returnNo 映射', async () => {
        apiMocks.saleReturnCreate.mockResolvedValue({ returnNo: 'XT-1' })
        const built = buildFormSetPayload('sale.return', { storeId: 9 }, [ROW])
        const res = await createFormSetSubmitter()('sale.return', built.payload)
        expect(res).toMatchObject({ success: true, serverNo: 'XT-1', serverId: 'XT-1' })
        const arg = apiMocks.saleReturnCreate.mock.calls[0][0]
        expect(arg).not.toHaveProperty('storeName')
        expect(arg.customerId).toBeUndefined()
        expect(arg.customerName).toBe('散客')
        expect(arg.storeId).toBe(9)
        expect(arg.items[0]).toMatchObject({ skuId: 101, skuName: '商品A', inputQty: 2, unitPrice: 10 })
    })

    it('purchase.return：snake_case 契约（supplier_id/store_id），响应 returnNo 映射', async () => {
        apiMocks.purchaseReturnCreate.mockResolvedValue({ returnNo: 'CT-1', id: 3 })
        const built = buildFormSetPayload('purchase.return', { supplierId: 7, supplierName: '供A', storeId: 9 }, [ROW])
        const res = await createFormSetSubmitter()('purchase.return', built.payload)
        expect(res).toMatchObject({ success: true, serverNo: 'CT-1', serverId: '3' })
        const arg = apiMocks.purchaseReturnCreate.mock.calls[0][0]
        expect(arg).not.toHaveProperty('storeName')
        expect(arg).toMatchObject({ supplier_id: 7, supplier_name: '供A', store_id: 9 })
    })

    it('finance.receipt：customerId 必填/金额>0，响应 receiptNo 映射', async () => {
        apiMocks.receiptCreate.mockResolvedValue({ receiptNo: 'SK-1' })
        const built = buildFormSetPayload('finance.receipt', { customerId: 3, customerName: '客户A', amount: 50, paymentMethod: 'WECHAT', receivedDate: '2026-12-19', remark: '收款' }, [])
        const res = await createFormSetSubmitter()('finance.receipt', built.payload)
        expect(res).toMatchObject({ success: true, serverNo: 'SK-1', serverId: 'SK-1' })
        expect(apiMocks.receiptCreate.mock.calls[0][0]).toMatchObject({ customerId: 3, customerName: '客户A', receiptType: 'SALE', amount: 50, paymentMethod: 'WECHAT', receivedDate: '2026-12-19', remark: '收款' })
        const zeroAmount = await createFormSetSubmitter()('finance.receipt', { customerId: 3, amount: 0 })
        expect(zeroAmount.errorCode).toBe('INVALID_AMOUNT')
    })

    it('finance.payment：supplierId 必填/金额>0，响应 paymentNo 映射', async () => {
        apiMocks.paymentCreate.mockResolvedValue({ paymentNo: 'FK-1' })
        const built = buildFormSetPayload('finance.payment', { supplierId: 7, supplierName: '供A', amount: 30, paymentType: 'PURCHASE', paymentMethod: 'CASH', paidDate: '2026-12-19' }, [])
        const res = await createFormSetSubmitter()('finance.payment', built.payload)
        expect(res).toMatchObject({ success: true, serverNo: 'FK-1', serverId: 'FK-1' })
        expect(apiMocks.paymentCreate.mock.calls[0][0]).toMatchObject({ supplierId: 7, supplierName: '供A', paymentType: 'PURCHASE', amount: 30, paymentMethod: 'CASH', paidDate: '2026-12-19' })
        const zeroAmount = await createFormSetSubmitter()('finance.payment', { supplierId: 7, amount: 0 })
        expect(zeroAmount.errorCode).toBe('INVALID_AMOUNT')
    })

    it('错误分类：冲突码/409 保留为冲突码；普通异常归 FORM_SUBMIT_FAILED', async () => {
        const submit = createFormSetSubmitter()
        apiMocks.createOrder.mockRejectedValue(Object.assign(new Error('库存不足'), { statusCode: 409, code: 'INSUFFICIENT_STOCK' }))
        const built = buildFormSetPayload('purchase.create', { supplierId: 7, supplierName: '供A', storeId: 9 }, [ROW])
        const r1 = await submit('purchase.create', built.payload)
        expect(r1.success).toBe(false)
        expect(r1.errorCode).toBe('INSUFFICIENT_STOCK')
        apiMocks.createOrder.mockRejectedValue(new Error('网络异常'))
        const r2 = await submit('purchase.create', built.payload)
        expect(r2.success).toBe(false)
        expect(r2.errorCode).toBe('FORM_SUBMIT_FAILED')
        expect(r2.errorMsg).toBe('网络异常')
        apiMocks.createOrder.mockRejectedValue(Object.assign(new Error('参数错误'), { statusCode: 400, code: 'INVALID_INPUT' }))
        const r3 = await submit('purchase.create', built.payload)
        expect(r3.errorCode).toBe('INVALID_INPUT')
    })

    it('未知表单族返回 UNKNOWN_FORM；8 族覆盖不缺分支', async () => {
        const submit = createFormSetSubmitter()
        const r = await submit('unknown.form' as any, {})
        expect(r.success).toBe(false)
        expect(r.errorCode).toBe('UNKNOWN_FORM')
        // 8 族模板提交器分支均存在（源码静态守卫：每个 formKey 在 submitter 都有显式分支）
        const runtime = readSrc('src/offline/sync/form-runtime.ts')
        for (const key of ['purchase.create', 'purchase.inbound', 'sale.return', 'purchase.return', 'finance.receipt', 'finance.payment', 'inventory.adjust', 'party.master']) {
            expect(runtime, `提交器缺少 ${key} 分支`).toContain(`formKey === '${key}'`)
        }
    })
})
