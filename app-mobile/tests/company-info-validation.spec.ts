import { describe, expect, it } from 'vitest'
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import {
  buildTenantInfoUpdatePayload,
  mapTenantInfoErrorToIssue,
  validateCompanyInfo,
} from '../src/utils/company-info-validation'

const read = (rel: string) =>
  readFileSync(fileURLToPath(new URL(rel, import.meta.url)), 'utf8')

describe('company-info-validation', () => {
  it('按页面顺序返回缺失必填项：公司名称、联系人、联系电话', () => {
    const issues = validateCompanyInfo({
      companyName: '',
      contactPerson: ' ',
      contactMobile: '',
    })
    expect(issues.map((v) => v.key)).toEqual(['companyName', 'contactPerson', 'contactMobile'])
    expect(issues.map((v) => v.message)).toEqual([
      '请填写公司名称',
      '请填写联系人',
      '请填写联系电话',
    ])
  })

  it('必填齐全时校验通过，非必填字段不阻断保存', () => {
    expect(
      validateCompanyInfo({
        companyName: '智享全链',
        contactPerson: '张三',
        contactMobile: '13800138000',
        contactEmail: '',
        address: '',
      }),
    ).toEqual([])
  })

  it('更新载荷必须带出联系人/营业执照等既有字段，避免后端置 NULL 触发缺少必填参数', () => {
    const payload = buildTenantInfoUpdatePayload({
      companyName: ' 智享全链 ',
      companyShortName: '智享',
      contactPerson: '张三',
      contactMobile: '13800138000',
      contactEmail: 'a@b.com',
      legalPerson: '李四',
      address: '广州',
      businessLicense: '91440101TEST',
      taxNo: '91440101TEST',
    })
    expect(payload).toEqual({
      companyName: '智享全链',
      companyShortName: '智享',
      contactPerson: '张三',
      contactMobile: '13800138000',
      contactEmail: 'a@b.com',
      legalPerson: '李四',
      address: '广州',
      businessLicense: '91440101TEST',
      taxNo: '91440101TEST',
    })
  })

  it('后端缺少必填参数：contact_person / contact_mobile 映射到对应页面字段', () => {
    expect(mapTenantInfoErrorToIssue('缺少必填参数：contact_person')).toMatchObject({
      key: 'contactPerson',
      label: '联系人',
    })
    expect(mapTenantInfoErrorToIssue('缺少必填参数：contact_mobile')).toMatchObject({
      key: 'contactMobile',
      label: '联系电话',
    })
    expect(mapTenantInfoErrorToIssue('缺少必填参数：company_name')).toMatchObject({
      key: 'companyName',
      label: '公司名称',
    })
  })

  it('无法映射的错误保留统一提示文案，不丢失服务端消息', () => {
    expect(mapTenantInfoErrorToIssue('系统繁忙，请稍后重试')).toEqual({
      key: '',
      label: '',
      message: '系统繁忙，请稍后重试',
    })
  })

  it('公司信息只保留原门店/仓库表单，旧设置页不再出现第二套公司信息', () => {
    const stores = read('../src/pages-sub/admin/stores/stores.vue')
    const settings = read('../src/pages-sub/settings/settings.vue')
    const admin = read('../src/pages-sub/admin/admin/admin.vue')

    expect(stores).toContain('公司信息与门店/仓库')
    expect(stores).toContain('function saveCompany')
    expect(settings).not.toContain("activeTab === 'company'")
    expect(settings).not.toContain('companyInfo')
    expect(settings).not.toContain("value: 'company'")
    expect(settings).toContain("uni.redirectTo({ url: '/pages-sub/admin/stores/stores' })")
    expect(admin).toContain("uni.navigateTo({ url: '/pages-sub/admin/settings/settings' })")
    expect(admin).not.toContain("settings/settings?tab=company")
  })
})
