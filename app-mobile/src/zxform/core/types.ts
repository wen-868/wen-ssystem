/**
 * ZXForm Core 类型契约（UI 无关）
 *
 * 一份模板（FormDefinition）承载 N 条数据（FormRecord[]）；
 * 记录的值与模板定义分离，不在模板里存任何业务数据。
 */

/** 字段渲染类型 */
export type FormFieldType =
    | 'text'
    | 'textarea'
    | 'number'
    | 'amount'
    | 'select'
    | 'date'
    | 'switch'
    | 'readonly'
    | 'unitChain'
    | 'lineItems'
    | 'chips'
    /** 图片选择（主图/附件）：由通用 ZxFormField 渲染，宿主经字段桥接器处理上传 */
    | 'image'
    /** 带基础库候选 + 自定义输入的下拉（品牌/分类/规格/主单位/产地） */
    | 'selectCustom'
    /** 条码输入 + 扫码入口 */
    | 'scanInput'
    /** 标签增删（营销标签） */
    | 'tags'
    /** 五档价 × 单位换算矩阵 */
    | 'priceMatrix'
    /** 派生只读展示（毛利/库存金额/换算链等） */
    | 'derived'

/** 下拉选项 */
export interface FormSelectOption {
    label: string
    value: string | number
}

/** 内置字段校验规则 */
export interface FormFieldValidation {
    rule: 'required' | 'min' | 'max' | 'minLength' | 'maxLength' | 'integer' | 'positive' | 'pattern'
    value?: number | string
    message: string
}

/** 字段定义（模板层，不含记录数据） */
export interface FormField {
    key: string
    label: string
    type: FormFieldType
    required?: boolean
    disabled?: boolean
    readonly?: boolean
    placeholder?: string
    options?: FormSelectOption[]
    defaultValue?: unknown
    validations?: FormFieldValidation[]
    suffix?: string
    span?: number
    /** 纯展示用辅助说明（不参与计算/校验） */
    hint?: string
    /** 通用组件变体配置（控件专属选项/来源标记，不含记录数据） */
    widget?: Record<string, unknown>
    /** 模板层隐藏（内部标识字段，不进入主渲染视图；数据仍在记录里） */
    hidden?: boolean
}

/** 分区 */
export interface FormSection {
    key: string
    title?: string
    description?: string
    fields: FormField[]
    /** 分区级布局变体（由通用 ZxFormSection 解释，如 basic=缩略图+字段栈） */
    widget?: Record<string, unknown>
}

/** 规则效果 */
export type FormRuleEffect = 'visible' | 'required' | 'disabled' | 'readonly' | 'error'

/** 声明式联动规则：when 为 AST 白名单表达式，只能读字段值 */
export interface FormRule {
    id: string
    when: string
    effect: FormRuleEffect
    target?: string
    message?: string
}

/** 表单变体：只覆盖字段属性/追加规则，不复制数据 */
export interface FormVariant {
    name: string
    title?: string
    fieldOverrides?: Record<string, Partial<FormField>>
    rules?: FormRule[]
}

/** 模板定义：formKey + version 唯一 */
export interface FormDefinition {
    formKey: string
    version: number
    title?: string
    variant?: string
    variants?: FormVariant[]
    sections: FormSection[]
    rules: FormRule[]
    plugins: string[]
    themeTokenSet: string
}

/** 记录状态（本地/同步状态） */
export type FormRecordStatus = 'draft' | 'ready' | 'queued' | 'syncing' | 'synced' | 'conflict' | 'failed'

/** 一条业务记录：与模板分离，按模板版本绑定 */
export interface FormRecord<T = Record<string, unknown>> {
    localId: string
    tenantId: string
    formKey: string
    templateVersion: number
    values: T
    status: FormRecordStatus
    serverId?: string
    serverNo?: string
    rowVersion?: number
    updatedAt?: string
}

/** 自定义单位输入（结构兼容 @zhixiang/calc RawUnitDefinition） */
export interface FormUnitInput {
    name: string
    baseFactor: number
    isBase?: boolean
    isMain?: boolean
    barcode?: string
    price?: number
    /** A2 单位链：完整价格档、排序、状态与单位行 ID（服务端返回时） */
    id?: number
    priceTiers?: Record<string, number | null>
    sortNo?: number
    status?: number
}

/** 明细行（同 SKU 可多行，不合并；单价允许 0 元赠送） */
export interface FormLineItem {
    id: string
    skuId: number | string
    skuName?: string
    inputUnit: string
    inputQty: number
    /** 主单位价（手填价不被自动覆盖） */
    unitPrice: number
    mainUnit?: string
    /** 行自带完整动态单位链（允许任意自定义单位名） */
    units: FormUnitInput[]
    isGift?: boolean
    remark?: string
    /** 销售开单行扩展（模板 lineItems 变体与离线单据快照用；缺省不影响既有明细） */
    spuId?: number | string
    spec?: string
    barcode?: string
    priceType?: string
    traceEnabled?: boolean
    traceCodes?: string[]
    productName?: string
    baseUnit?: string
    availableQty?: number | null
    /** 行级价格是否手填（切换客户性质不覆盖手填价） */
    priceManual?: boolean
    /** 行级价格档快照（切换客户性质时仅用于未手填行重定价） */
    priceTiers?: { retail?: number | null; wholesale?: number | null }
    /** @zhixiang/calc 计算结果快照（输入因子/基准数量/主单位因子/行金额） */
    inputFactor?: number
    baseQty?: number
    mainFactor?: number
    amount?: number
}

/** 明细行计算结果（由 @zhixiang/calc 计算插件产出） */
export interface FormLineCalculation {
    id: string
    skuId: number | string
    inputUnit: string
    inputQty: number
    inputFactor: number
    mainUnit: string
    mainFactor: number
    baseQty: number
    mainQty: number
    unitPrice: number
    amount: number
    isGift: boolean
    ok: boolean
    error?: string
}

/** 汇总 */
export interface FormSummary {
    goodsAmount: number
    taxAmount: number
    totalAmount: number
    totalQtyBase: number
    lineCount: number
    giftLineCount: number
    rows: FormLineCalculation[]
}

/** 可序列化快照 */
export interface FormSnapshot {
    localId: string
    tenantId: string
    formKey: string
    templateVersion: number
    values: Record<string, unknown>
    state: string
    touched: string[]
    errors: Record<string, string[]>
}

/** 插件上下文 */
export interface FormPluginContext {
    slot: string
    formKey: string
    record?: FormRecord
    payload?: Record<string, unknown>
}

/** 插件槽协议 */
export interface FormPlugin {
    id: string
    slots: string[]
    title?: string
    description?: string
    run?: (ctx: FormPluginContext) => unknown
}

/** 错误码 */
export type ZxFormErrorCode =
    | 'INVALID_TEMPLATE'
    | 'UNKNOWN_TEMPLATE'
    | 'UNKNOWN_TEMPLATE_VERSION'
    | 'TEMPLATE_CONFLICT'
    | 'INVALID_STATE_TRANSITION'
    | 'INVALID_EXPRESSION'
    | 'DEPENDENCY_CYCLE'
    | 'VALIDATION_FAILED'

/** ZXForm 统一错误（fail-closed） */
export class ZxFormError extends Error {
    readonly code: ZxFormErrorCode

    constructor(code: ZxFormErrorCode, message: string) {
        super(message)
        this.name = 'ZxFormError'
        this.code = code
        Object.setPrototypeOf(this, ZxFormError.prototype)
    }
}
