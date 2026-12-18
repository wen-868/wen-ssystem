/**
 * ZXForm 字段桥接器（通用渲染层 ↔ 宿主业务）
 *
 * 通用 ZxFormField / ZxFormSection / ZxFormUnitChain 只消费 FormView 字段定义，
 * 不内嵌任何页面的业务实现。宿主（页面）提供桥接器：读值/写值/候选库/业务动作，
 * 商品专属差异（换算、扫码、上传、库选择等）因此留在宿主的字段扩展里，
 * 多个表单共用同一套通用组件与同一份 .zxf-fields 样式。
 */
export interface ZxFieldBridgeOption {
    label: string
    value: unknown
}

export interface ZxFieldBridge {
    /** 当前记录是否可编辑（权限门由宿主判定） */
    readonly editable: boolean
    /** 读取模板字段值（来自 FormModel，唯一记录结构） */
    value(key: string): unknown
    /** 写入模板字段值（宿主负责同步 FormModel 与脏标记） */
    set(key: string, value: unknown): void
    /** 字段候选库（品牌/分类/规格/单位/产地/渠道等），由宿主注入 */
    options(key: string): ZxFieldBridgeOption[]
    /** 业务动作分派：image-action / scan / select-custom / category-picker /
     *  unit / price-* / derived 等；宿主按 op 实现，通用层不认识具体业务 */
    call(op: string, ...args: unknown[]): unknown
}
