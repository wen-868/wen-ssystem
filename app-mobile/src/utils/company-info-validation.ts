/**
 * 企业信息表单校验与更新载荷（企业信息页与测试共用）。
 *
 * 背景：t_tenant.contact_person / contact_mobile 是 NOT NULL 列。
 * 旧保存逻辑漏传 contactPerson，后端把该列写成 NULL 后返回
 * “缺少必填参数：contact_person”。这里统一生成完整更新载荷，
 * 并在提交前按页面顺序给出缺失必填项，供页面逐项定位。
 */

export type CompanyInfoFieldKey =
  | 'companyName'
  | 'companyShortName'
  | 'taxNo'
  | 'contactPerson'
  | 'legalPerson'
  | 'contactMobile'
  | 'contactEmail'
  | 'address'
  | 'businessLicense'

export interface CompanyInfoForm {
  companyName?: string | null
  companyShortName?: string | null
  contactPerson?: string | null
  contactMobile?: string | null
  contactEmail?: string | null
  legalPerson?: string | null
  address?: string | null
  businessLicense?: string | null
  taxNo?: string | null
}

export interface CompanyValidationIssue {
  key: string
  label: string
  message: string
}

export interface CompanyInfoUpdatePayload {
  companyName: string
  companyShortName: string
  contactPerson: string
  contactMobile: string
  contactEmail: string
  legalPerson: string
  address: string
  businessLicense: string
  taxNo: string
}

export const COMPANY_REQUIRED_FIELDS: ReadonlyArray<{
  key: CompanyInfoFieldKey
  label: string
  message: string
}> = [
  { key: 'companyName', label: '公司名称', message: '请填写公司名称' },
  { key: 'contactPerson', label: '联系人', message: '请填写联系人' },
  { key: 'contactMobile', label: '联系电话', message: '请填写联系电话' },
]

function textOf(value: unknown): string {
  return typeof value === 'string' ? value.trim() : ''
}

/** 页面顺序校验；返回全部缺失必填项，页面据此滚动到第一个并逐项标注。 */
export function validateCompanyInfo(value: CompanyInfoForm): CompanyValidationIssue[] {
  const issues: CompanyValidationIssue[] = []
  for (const field of COMPANY_REQUIRED_FIELDS) {
    if (!textOf(value[field.key])) {
      issues.push({ key: field.key, label: field.label, message: field.message })
    }
  }
  return issues
}

/** 提交后端时保留所有既有字段，避免未在表单展示的字段被写成 NULL。 */
export function buildTenantInfoUpdatePayload(value: CompanyInfoForm): CompanyInfoUpdatePayload {
  return {
    companyName: textOf(value.companyName),
    companyShortName: textOf(value.companyShortName),
    contactPerson: textOf(value.contactPerson),
    contactMobile: textOf(value.contactMobile),
    contactEmail: textOf(value.contactEmail),
    legalPerson: textOf(value.legalPerson),
    address: textOf(value.address),
    businessLicense: textOf(value.businessLicense),
    taxNo: textOf(value.taxNo),
  }
}

const FIELD_BY_TOKEN: Record<string, { key: CompanyInfoFieldKey; label: string }> = {
  companyName: { key: 'companyName', label: '公司名称' },
  company_name: { key: 'companyName', label: '公司名称' },
  companyShortName: { key: 'companyShortName', label: '公司简称' },
  company_short_name: { key: 'companyShortName', label: '公司简称' },
  contactPerson: { key: 'contactPerson', label: '联系人' },
  contact_person: { key: 'contactPerson', label: '联系人' },
  contactMobile: { key: 'contactMobile', label: '联系电话' },
  contact_mobile: { key: 'contactMobile', label: '联系电话' },
  contactEmail: { key: 'contactEmail', label: '邮箱' },
  contact_email: { key: 'contactEmail', label: '邮箱' },
  legalPerson: { key: 'legalPerson', label: '法人代表' },
  legal_person: { key: 'legalPerson', label: '法人代表' },
  address: { key: 'address', label: '注册地址' },
  businessLicense: { key: 'businessLicense', label: '营业执照' },
  business_license: { key: 'businessLicense', label: '营业执照' },
  taxNo: { key: 'taxNo', label: '税号' },
  tax_no: { key: 'taxNo', label: '税号' },
}

/**
 * 把后端/数据库的“缺少必填参数：xxx”映射到页面字段，方便直接定位；
 * 无法映射时返回空 key，由页面显示统一错误提示。
 */
export function mapTenantInfoErrorToIssue(rawMessage: unknown): CompanyValidationIssue {
  const message = textOf(rawMessage) || '保存失败，请稍后重试'
  const token = message.match(/缺少必填参数[：:]\s*([A-Za-z0-9_]+)/)?.[1]
  if (token) {
    const field = FIELD_BY_TOKEN[token]
    if (field) {
      return {
        key: field.key,
        label: field.label,
        message: `请填写${field.label}`,
      }
    }
  }
  for (const [tokenKey, field] of Object.entries(FIELD_BY_TOKEN)) {
    if (message.includes(tokenKey)) {
      return {
        key: field.key,
        label: field.label,
        message: `请填写${field.label}`,
      }
    }
  }
  return { key: '', label: '', message }
}
