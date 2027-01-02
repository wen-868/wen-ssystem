/// ZXForm 表单模板集（逐项对齐 H5 真源）
///
/// 来源：`app-mobile/src/zxform/templates/sale-create.ts` +
///      `app-mobile/src/zxform/templates/form-set.ts`（MS-MOB-NATIVE-H5-PARITY-01）
/// 覆盖：销售开单 + 8 个核心表单族（采购开单/采购入库/收款单/付款单/
///      销售退货/采购退货/库存调整盘点/往来主档客户与供应商）。

import 'form_definition.dart';
import 'product_archive_template.dart';

const ZxFieldDef _hiddenClientId = ZxFieldDef(
    key: 'clientId', label: '单号', type: ZxFieldType.readonly, hidden: true);
const ZxFieldDef _hiddenIdempotency = ZxFieldDef(
    key: 'idempotencyKey',
    label: '幂等键',
    type: ZxFieldType.readonly,
    hidden: true);

const List<ZxFieldDef> _metaFields = [_hiddenClientId, _hiddenIdempotency];

const List<ZxFieldDef> _storeFields = [
  ZxFieldDef(
      key: 'storeId',
      label: '门店 ID',
      type: ZxFieldType.number,
      hidden: true,
      defaultValue: 0),
  ZxFieldDef(
    key: 'storeName',
    label: '门店',
    type: ZxFieldType.selectCustom,
    placeholder: '请选择门店',
    required: true,
    widget: {'picker': true, 'pickerAction': 'pick-store'},
  ),
];

List<ZxFieldDef> _supplierFields([String placeholder = '请选择供应商']) => [
      const ZxFieldDef(
          key: 'supplierId',
          label: '供应商 ID',
          type: ZxFieldType.number,
          hidden: true,
          defaultValue: 0),
      ZxFieldDef(
        key: 'supplierName',
        label: '供应商',
        type: ZxFieldType.selectCustom,
        placeholder: placeholder,
        required: true,
        widget: const {'picker': true, 'pickerAction': 'pick-supplier'},
      ),
    ];

List<ZxFieldDef> _customerFields(bool required,
        [String placeholder = '请选择客户（散客可留空）']) =>
    [
      const ZxFieldDef(
          key: 'customerId',
          label: '客户 ID',
          type: ZxFieldType.number,
          hidden: true,
          defaultValue: 0),
      ZxFieldDef(
        key: 'customerName',
        label: '客户',
        type: ZxFieldType.selectCustom,
        placeholder: placeholder,
        required: required,
        widget: const {'picker': true, 'pickerAction': 'pick-customer'},
      ),
    ];

List<ZxSectionDef> _docSections(
  List<ZxFieldDef> headerFields,
  bool withItems,
  List<ZxFieldDef> summaryFields,
) {
  final sections = <ZxSectionDef>[
    ZxSectionDef(
      key: 'header',
      title: '基本信息',
      widget: const {'grouped': true, 'layout': 'formset-header'},
      fields: [..._metaFields, ...headerFields],
    ),
  ];
  if (withItems) {
    sections.add(const ZxSectionDef(
      key: 'items',
      title: '商品明细',
      widget: {'grouped': true, 'layout': 'formset-items'},
      fields: [
        ZxFieldDef(
          key: 'items',
          label: '商品明细',
          type: ZxFieldType.lineItems,
          widget: {'variant': 'sale', 'addLabel': '添加商品', 'scanLabel': '扫码'},
        ),
      ],
    ));
  }
  if (summaryFields.isNotEmpty) {
    sections.add(ZxSectionDef(
      key: 'summary',
      title: '汇总',
      widget: const {'grouped': true, 'layout': 'formset-summary'},
      fields: summaryFields,
    ));
  }
  return sections;
}

const List<ZxFieldDef> _summaryAmount = [
  ZxFieldDef(
      key: 'itemCount',
      label: '商品种数',
      type: ZxFieldType.derived,
      widget: {'display': 'itemCount'}),
  ZxFieldDef(
      key: 'goodsAmount',
      label: '商品总额',
      type: ZxFieldType.derived,
      widget: {'display': 'goodsAmount'}),
  ZxFieldDef(
      key: 'totalAmount',
      label: '合计金额',
      type: ZxFieldType.derived,
      widget: {'display': 'totalAmount'}),
];

const List<ZxFieldDef> _orderSummary = [
  ZxFieldDef(
      key: 'itemCount',
      label: '商品种数',
      type: ZxFieldType.derived,
      hidden: true,
      widget: {'display': 'itemCount'}),
  ZxFieldDef(
      key: 'goodsAmount',
      label: '商品总额',
      type: ZxFieldType.derived,
      widget: {'display': 'goodsAmount'}),
  ZxFieldDef(
      key: 'taxAmount',
      label: '税额',
      type: ZxFieldType.derived,
      widget: {'display': 'taxAmount'}),
  ZxFieldDef(
      key: 'deposit', label: '定金金额', type: ZxFieldType.amount, defaultValue: 0),
  ZxFieldDef(
      key: 'shipping', label: '配送费', type: ZxFieldType.amount, defaultValue: 0),
  ZxFieldDef(
      key: 'logisticsNo',
      label: '物流单号',
      type: ZxFieldType.text,
      placeholder: '录入/扫描物流单号'),
  ZxFieldDef(
      key: 'remainAmount',
      label: '剩余尾款',
      type: ZxFieldType.derived,
      widget: {'display': 'receivableAmount'}),
];

const List<ZxFieldDef> _returnSummary = [
  ZxFieldDef(
      key: 'itemCount',
      label: '商品种数',
      type: ZxFieldType.derived,
      hidden: true,
      widget: {'display': 'itemCount'}),
  ZxFieldDef(
      key: 'goodsAmount',
      label: '商品总额',
      type: ZxFieldType.derived,
      widget: {'display': 'goodsAmount'}),
  ZxFieldDef(
      key: 'receivableAmount',
      label: '应收金额',
      type: ZxFieldType.derived,
      widget: {'display': 'receivableAmount'}),
];

const List<ZxFieldDef> _receiptSummary = [
  ZxFieldDef(
      key: 'itemCount',
      label: '商品种数',
      type: ZxFieldType.derived,
      hidden: true,
      widget: {'display': 'itemCount'}),
  ZxFieldDef(
      key: 'pendingVerifyTotal',
      label: '待核销总额',
      type: ZxFieldType.derived,
      widget: {'display': 'pendingVerifyTotal'}),
  ZxFieldDef(
      key: 'verifiedTotal',
      label: '本次核销',
      type: ZxFieldType.derived,
      widget: {'display': 'verifiedTotal'}),
  ZxFieldDef(
      key: 'prepaymentDeduct',
      label: '预付款抵扣',
      type: ZxFieldType.amount,
      defaultValue: 0),
  ZxFieldDef(
      key: 'docTotal',
      label: '实收金额',
      type: ZxFieldType.derived,
      widget: {'display': 'docTotal'}),
];

const ZxRule _itemRequiredRule = ZxRule(
  id: 'rule-formset-items-required',
  when: 'itemCount === 0',
  effect: ZxRuleEffect.error,
  target: 'items',
  message: '请至少添加一个商品',
);

const ZxRule _storeRequiredRule = ZxRule(
  id: 'rule-formset-store-required',
  when: 'storeId <= 0',
  effect: ZxRuleEffect.error,
  target: 'storeName',
  message: '请选择门店（无可用门店时不可提交）',
);

const ZxRule _supplierRequiredRule = ZxRule(
  id: 'rule-formset-supplier-required',
  when: 'supplierId <= 0',
  effect: ZxRuleEffect.error,
  target: 'supplierName',
  message: '请选择供应商',
);

const ZxRule _customerRequiredRule = ZxRule(
  id: 'rule-formset-customer-required',
  when: 'customerId <= 0',
  effect: ZxRuleEffect.error,
  target: 'customerName',
  message: '请选择客户',
);

const List<String> _itemsPlugins = ['unitChain', 'scan'];
const List<String> _noItemsPlugins = ['scan'];

// ─────────────────────────────────────────────────────────────
// 销售开单（对齐 create-sale.vue sale_order 真源）
// ─────────────────────────────────────────────────────────────
final ZxFormDefinition saleCreateDefinition = ZxFormDefinition(
  formKey: 'sale.create',
  version: 1,
  title: '销售开单',
  plugins: _itemsPlugins,
  sections: [
    const ZxSectionDef(
      key: 'header',
      title: '客户与单据',
      widget: {'grouped': true, 'layout': 'sale-header'},
      fields: [
        _hiddenClientId,
        _hiddenIdempotency,
        ZxFieldDef(
            key: 'customerId',
            label: '客户 ID',
            type: ZxFieldType.readonly,
            hidden: true),
        ZxFieldDef(
            key: 'storeId',
            label: '门店 ID',
            type: ZxFieldType.readonly,
            hidden: true),
        ZxFieldDef(
          key: 'customerName',
          label: '客户',
          type: ZxFieldType.selectCustom,
          placeholder: '请选择客户',
          widget: {
            'picker': true,
            'pickerAction': 'customer-picker',
            'library': 'customers',
          },
        ),
        ZxFieldDef(key: 'storeName', label: '当前门店', type: ZxFieldType.readonly),
        ZxFieldDef(key: 'orderDate', label: '单据日期', type: ZxFieldType.date),
        ZxFieldDef(
          key: 'deliveryMethod',
          label: '配送方式',
          type: ZxFieldType.selectCustom,
          placeholder: '请选择',
          widget: {
            'options': [
              {'label': '自提', 'value': '自提'},
              {'label': '配送', 'value': '配送'},
            ],
          },
        ),
        ZxFieldDef(
            key: 'deliveryDate',
            label: '交货日期',
            type: ZxFieldType.date,
            placeholder: '请选择'),
        ZxFieldDef(
            key: 'remark',
            label: '备注',
            type: ZxFieldType.textarea,
            placeholder: '请输入备注信息（选填）'),
        ZxFieldDef(
            key: 'taxIncluded',
            label: '是否含税',
            type: ZxFieldType.toggle,
            defaultValue: false),
        ZxFieldDef(
            key: 'taxRate',
            label: '税率',
            type: ZxFieldType.number,
            suffix: '%',
            placeholder: '0-100'),
      ],
    ),
    const ZxSectionDef(
      key: 'items',
      title: '商品明细',
      widget: {'grouped': true, 'layout': 'sale-items'},
      fields: [
        ZxFieldDef(
          key: 'items',
          label: '商品明细',
          type: ZxFieldType.lineItems,
          widget: {'variant': 'sale', 'addLabel': '添加商品', 'scanLabel': '扫码'},
        ),
      ],
    ),
    const ZxSectionDef(
      key: 'summary',
      title: '金额汇总',
      widget: {'grouped': true, 'layout': 'sale-summary'},
      fields: _orderSummary,
    ),
  ],
  rules: const [
    ZxRule(
      id: 'rule-sale-items-required',
      when: 'itemCount === 0',
      effect: ZxRuleEffect.error,
      target: 'items',
      message: '请至少添加一个商品',
    ),
  ],
);

// ─────────────────────────────────────────────────────────────
// 采购开单
// ─────────────────────────────────────────────────────────────
final ZxFormDefinition purchaseCreateDefinition = ZxFormDefinition(
  formKey: 'purchase.create',
  version: 1,
  title: '采购开单',
  plugins: _itemsPlugins,
  sections: _docSections(
    [
      ..._supplierFields(),
      ..._storeFields,
      const ZxFieldDef(key: 'orderDate', label: '单据日期', type: ZxFieldType.date),
      const ZxFieldDef(
          key: 'deliveryDate',
          label: '到货日期',
          type: ZxFieldType.date,
          placeholder: '请选择'),
      const ZxFieldDef(
          key: 'taxIncluded', label: '是否含税', type: ZxFieldType.toggle),
      const ZxFieldDef(
        key: 'taxRate',
        label: '税率',
        type: ZxFieldType.number,
        suffix: '%',
        validations: [
          ZxValidation(rule: 'min', value: 0, message: '税率不能小于 0'),
          ZxValidation(rule: 'max', value: 100, message: '税率不能大于 100'),
        ],
      ),
      const ZxFieldDef(
          key: 'remark',
          label: '备注',
          type: ZxFieldType.textarea,
          placeholder: '请输入备注信息（选填）'),
    ],
    true,
    _orderSummary,
  ),
  rules: const [
    _itemRequiredRule,
    _storeRequiredRule,
    _supplierRequiredRule,
  ],
);

// ─────────────────────────────────────────────────────────────
// 采购入库
// ─────────────────────────────────────────────────────────────
final ZxFormDefinition purchaseInboundDefinition = ZxFormDefinition(
  formKey: 'purchase.inbound',
  version: 1,
  title: '采购入库',
  plugins: _itemsPlugins,
  sections: _docSections(
    [
      ..._supplierFields(),
      ..._storeFields,
      const ZxFieldDef(
          key: 'orderNo',
          label: '采购单号',
          type: ZxFieldType.text,
          placeholder: '选填，关联采购订单'),
      const ZxFieldDef(key: 'remark', label: '备注', type: ZxFieldType.textarea),
    ],
    true,
    _summaryAmount,
  ),
  rules: const [
    _itemRequiredRule,
    _storeRequiredRule,
    _supplierRequiredRule,
  ],
);

// ─────────────────────────────────────────────────────────────
// 销售退货
// ─────────────────────────────────────────────────────────────
final ZxFormDefinition saleReturnDefinition = ZxFormDefinition(
  formKey: 'sale.return',
  version: 1,
  title: '销售退货',
  plugins: _itemsPlugins,
  sections: _docSections(
    [
      const ZxFieldDef(
          key: 'sourceBillNo',
          label: '关联原单',
          type: ZxFieldType.text,
          placeholder: '请选择'),
      const ZxFieldDef(
        key: 'returnReason',
        label: '退货原因',
        type: ZxFieldType.selectCustom,
        placeholder: '请选择',
        widget: {'picker': true, 'pickerAction': 'pick-return-reason'},
      ),
      ..._customerFields(false),
      ..._storeFields,
      const ZxFieldDef(
          key: 'remark',
          label: '备注',
          type: ZxFieldType.textarea,
          placeholder: '请输入备注信息（选填）'),
    ],
    true,
    _returnSummary,
  ),
  rules: const [
    _itemRequiredRule,
    _storeRequiredRule,
  ],
);

// ─────────────────────────────────────────────────────────────
// 采购退货
// ─────────────────────────────────────────────────────────────
final ZxFormDefinition purchaseReturnDefinition = ZxFormDefinition(
  formKey: 'purchase.return',
  version: 1,
  title: '采购退货',
  plugins: _itemsPlugins,
  sections: _docSections(
    [
      const ZxFieldDef(
          key: 'orderNo',
          label: '原采购单号',
          type: ZxFieldType.text,
          placeholder: '选填，关联采购订单'),
      ..._supplierFields(),
      ..._storeFields,
      const ZxFieldDef(key: 'remark', label: '备注', type: ZxFieldType.textarea),
    ],
    true,
    _summaryAmount,
  ),
  rules: const [
    _itemRequiredRule,
    _storeRequiredRule,
    _supplierRequiredRule,
  ],
);

// ─────────────────────────────────────────────────────────────
// 收款单（内部单据键仍为 finance.receipt，兼容既有接口与路由）
// ─────────────────────────────────────────────────────────────
const List<ZxOption> _paymentMethodOptions = [
  ZxOption('现金', 'CASH'),
  ZxOption('银行转账', 'BANK_TRANSFER'),
  ZxOption('微信', 'WECHAT'),
  ZxOption('支付宝', 'ALIPAY'),
];

final ZxFormDefinition financeReceiptDefinition = ZxFormDefinition(
  formKey: 'finance.receipt',
  version: 1,
  title: '收款单',
  plugins: _noItemsPlugins,
  sections: _docSections(
    [
      const ZxFieldDef(
          key: 'sourceBillNo',
          label: '关联销售单',
          type: ZxFieldType.text,
          placeholder: '请选择'),
      ..._customerFields(true, '请选择收款客户'),
      const ZxFieldDef(
        key: 'paymentMethod',
        label: '收款方式',
        type: ZxFieldType.chips,
        defaultValue: 'CASH',
        options: _paymentMethodOptions,
        widget: {'labelText': '收款方式'},
      ),
      const ZxFieldDef(
          key: 'receivedDate', label: '收款日期', type: ZxFieldType.date),
      const ZxFieldDef(
          key: 'amount',
          label: '收款金额',
          type: ZxFieldType.amount,
          defaultValue: 0,
          required: true),
      const ZxFieldDef(
          key: 'remark',
          label: '备注',
          type: ZxFieldType.textarea,
          placeholder: '请输入备注信息（选填）'),
    ],
    false,
    _receiptSummary,
  ),
  rules: const [
    ZxRule(
      id: 'rule-receipt-amount',
      when: 'amount <= 0',
      effect: ZxRuleEffect.error,
      target: 'amount',
      message: '收款金额必须大于 0',
    ),
    _customerRequiredRule,
  ],
);

// ─────────────────────────────────────────────────────────────
// 付款单
// ─────────────────────────────────────────────────────────────
final ZxFormDefinition financePaymentDefinition = ZxFormDefinition(
  formKey: 'finance.payment',
  version: 1,
  title: '付款单',
  plugins: _noItemsPlugins,
  sections: _docSections(
    [
      const ZxFieldDef(
          key: 'sourceBillNo',
          label: '关联采购单',
          type: ZxFieldType.text,
          placeholder: '请选择'),
      ..._supplierFields(),
      const ZxFieldDef(
        key: 'paymentType',
        label: '付款类型',
        type: ZxFieldType.chips,
        defaultValue: 'PURCHASE',
        options: [
          ZxOption('采购付款', 'PURCHASE'),
          ZxOption('预付款', 'ADVANCE'),
          ZxOption('其它', 'OTHER'),
        ],
      ),
      const ZxFieldDef(
        key: 'paymentMethod',
        label: '付款方式',
        type: ZxFieldType.chips,
        defaultValue: 'CASH',
        options: _paymentMethodOptions,
        widget: {'labelText': '付款方式'},
      ),
      const ZxFieldDef(key: 'paidDate', label: '付款日期', type: ZxFieldType.date),
      const ZxFieldDef(
          key: 'amount',
          label: '付款金额',
          type: ZxFieldType.amount,
          defaultValue: 0,
          required: true),
      const ZxFieldDef(
          key: 'remark',
          label: '备注',
          type: ZxFieldType.textarea,
          placeholder: '请输入备注信息（选填）'),
    ],
    false,
    _receiptSummary,
  ),
  rules: const [
    ZxRule(
      id: 'rule-payment-amount',
      when: 'amount <= 0',
      effect: ZxRuleEffect.error,
      target: 'amount',
      message: '付款金额必须大于 0',
    ),
    _supplierRequiredRule,
  ],
);

// ─────────────────────────────────────────────────────────────
// 库存调整/盘点
// ─────────────────────────────────────────────────────────────
final ZxFormDefinition inventoryAdjustDefinition = ZxFormDefinition(
  formKey: 'inventory.adjust',
  version: 1,
  title: '库存调整/盘点',
  plugins: _itemsPlugins,
  sections: _docSections(
    [
      ..._storeFields,
      const ZxFieldDef(
        key: 'adjustMode',
        label: '单据类型',
        type: ZxFieldType.chips,
        defaultValue: 'CHECK',
        options: [
          ZxOption('盘点', 'CHECK'),
          ZxOption('库存调整', 'ADJUST'),
        ],
      ),
      const ZxFieldDef(
          key: 'title',
          label: '标题',
          type: ZxFieldType.text,
          placeholder: '盘点/调整标题',
          required: true),
      const ZxFieldDef(
          key: 'reason',
          label: '原因',
          type: ZxFieldType.text,
          placeholder: '库存调整原因'),
      const ZxFieldDef(key: 'remark', label: '备注', type: ZxFieldType.textarea),
    ],
    true,
    const [
      ZxFieldDef(
          key: 'itemCount',
          label: '商品种数',
          type: ZxFieldType.derived,
          widget: {'display': 'itemCount'}),
      ZxFieldDef(
          key: 'totalQty',
          label: '合计数量',
          type: ZxFieldType.derived,
          widget: {'display': 'totalQty'}),
    ],
  ),
  rules: const [
    _storeRequiredRule,
    ZxRule(
      id: 'rule-inventory-title',
      when: "title === ''",
      effect: ZxRuleEffect.error,
      target: 'title',
      message: '请填写标题',
    ),
    ZxRule(
      id: 'rule-inventory-show-items',
      when: "adjustMode === 'ADJUST'",
      effect: ZxRuleEffect.visible,
      target: 'items',
    ),
    ZxRule(
      id: 'rule-inventory-show-count',
      when: "adjustMode === 'ADJUST'",
      effect: ZxRuleEffect.visible,
      target: 'itemCount',
    ),
    ZxRule(
      id: 'rule-inventory-show-qty',
      when: "adjustMode === 'ADJUST'",
      effect: ZxRuleEffect.visible,
      target: 'totalQty',
    ),
    ZxRule(
      id: 'rule-inventory-show-reason',
      when: "adjustMode === 'ADJUST'",
      effect: ZxRuleEffect.visible,
      target: 'reason',
    ),
    ZxRule(
      id: 'rule-inventory-items-required',
      when: "adjustMode === 'ADJUST' && itemCount === 0",
      effect: ZxRuleEffect.error,
      target: 'items',
      message: '请至少添加一个商品',
    ),
  ],
);

// ─────────────────────────────────────────────────────────────
// 往来主档（客户/会员 + 供应商）
// ─────────────────────────────────────────────────────────────
const ZxValidation _phoneValidation = ZxValidation(
  rule: 'pattern',
  value: r'^1[3-9]\d{9}$',
  message: '手机号格式不正确',
);

const List<ZxFieldDef> _partyHeader = [
  _hiddenClientId,
  _hiddenIdempotency,
  ZxFieldDef(
      key: 'serverId',
      label: '服务端 ID',
      type: ZxFieldType.number,
      hidden: true,
      defaultValue: 0),
  ZxFieldDef(
    key: 'name',
    label: '名称',
    type: ZxFieldType.text,
    placeholder: '名称',
    required: true,
    validations: [
      ZxValidation(rule: 'maxLength', value: 64, message: '名称不能超过 64 字'),
    ],
  ),
  ZxFieldDef(
    key: 'mobile',
    label: '手机号',
    type: ZxFieldType.text,
    placeholder: '11 位手机号',
    validations: [_phoneValidation],
  ),
  ZxFieldDef(
    key: 'customerType',
    label: '客户类型',
    type: ZxFieldType.chips,
    defaultValue: 'RETAIL',
    options: [ZxOption('零售', 'RETAIL'), ZxOption('批发', 'WHOLESALE')],
  ),
  ZxFieldDef(key: 'cardNo', label: '会员卡号', type: ZxFieldType.text),
  ZxFieldDef(key: 'contact', label: '联系人', type: ZxFieldType.text),
  ZxFieldDef(
    key: 'gender',
    label: '性别',
    type: ZxFieldType.chips,
    options: [ZxOption('男', 'MALE'), ZxOption('女', 'FEMALE')],
  ),
  ZxFieldDef(key: 'birthday', label: '生日', type: ZxFieldType.date),
  ZxFieldDef(
      key: 'tags',
      label: '标签（逗号分隔）',
      type: ZxFieldType.text,
      placeholder: '标签1,标签2'),
  ZxFieldDef(key: 'shortName', label: '简称', type: ZxFieldType.text),
  ZxFieldDef(
      key: 'supplyType',
      label: '供应商分类',
      type: ZxFieldType.text,
      placeholder: '供应类型/分类'),
  ZxFieldDef(key: 'contactPerson', label: '联系人', type: ZxFieldType.text),
  ZxFieldDef(
      key: 'contactMobile',
      label: '联系电话',
      type: ZxFieldType.text,
      placeholder: '联系电话',
      validations: [_phoneValidation]),
  ZxFieldDef(
    key: 'settlementType',
    label: '结算方式',
    type: ZxFieldType.chips,
    defaultValue: 'CASH',
    options: [
      ZxOption('现结', 'CASH'),
      ZxOption('月结', 'MONTHLY'),
      ZxOption('季结', 'QUARTERLY'),
    ],
  ),
  ZxFieldDef(
      key: 'settlementDay',
      label: '结算日（1-31）',
      type: ZxFieldType.text,
      placeholder: '选填'),
  ZxFieldDef(
    key: 'taxRate',
    label: '默认税率(0-1)',
    type: ZxFieldType.number,
    validations: [
      ZxValidation(rule: 'min', value: 0, message: '税率不能小于 0'),
      ZxValidation(rule: 'max', value: 1, message: '税率不能大于 1'),
    ],
  ),
  ZxFieldDef(key: 'bankName', label: '开户行', type: ZxFieldType.text),
  ZxFieldDef(key: 'bankAccount', label: '银行账号', type: ZxFieldType.text),
  ZxFieldDef(key: 'bankAccountName', label: '开户名', type: ZxFieldType.text),
  ZxFieldDef(key: 'province', label: '省', type: ZxFieldType.text),
  ZxFieldDef(key: 'city', label: '市', type: ZxFieldType.text),
  ZxFieldDef(key: 'district', label: '区/县', type: ZxFieldType.text),
  ZxFieldDef(key: 'address', label: '地址', type: ZxFieldType.text),
  ZxFieldDef(key: 'remark', label: '备注', type: ZxFieldType.textarea),
];

const List<ZxFieldPatch> _customerHiddenPatches = [
  ZxFieldPatch(key: 'shortName', hidden: true),
  ZxFieldPatch(key: 'supplyType', hidden: true),
  ZxFieldPatch(key: 'contactPerson', hidden: true),
  ZxFieldPatch(key: 'contactMobile', hidden: true),
  ZxFieldPatch(key: 'settlementType', hidden: true),
  ZxFieldPatch(key: 'settlementDay', hidden: true),
  ZxFieldPatch(key: 'taxRate', hidden: true),
  ZxFieldPatch(key: 'bankName', hidden: true),
  ZxFieldPatch(key: 'bankAccount', hidden: true),
  ZxFieldPatch(key: 'bankAccountName', hidden: true),
  ZxFieldPatch(key: 'serverId', hidden: true),
];

const List<ZxFieldPatch> _supplierHiddenPatches = [
  ZxFieldPatch(key: 'mobile', hidden: true),
  ZxFieldPatch(key: 'customerType', hidden: true),
  ZxFieldPatch(key: 'cardNo', hidden: true),
  ZxFieldPatch(key: 'contact', hidden: true),
  ZxFieldPatch(key: 'gender', hidden: true),
  ZxFieldPatch(key: 'birthday', hidden: true),
  ZxFieldPatch(key: 'tags', hidden: true),
  ZxFieldPatch(key: 'serverId', hidden: true),
];

final ZxFormDefinition partyMasterDefinition = ZxFormDefinition(
  formKey: 'party.master',
  version: 1,
  title: '往来主档',
  plugins: _noItemsPlugins,
  sections: const [
    ZxSectionDef(
      key: 'header',
      title: '往来主档',
      widget: {'grouped': true, 'layout': 'formset-header'},
      fields: _partyHeader,
    ),
  ],
  rules: const [
    ZxRule(
      id: 'rule-party-name',
      when: "name === ''",
      effect: ZxRuleEffect.error,
      target: 'name',
      message: '请填写名称',
    ),
  ],
  variants: const [
    ZxVariant(
      name: 'customer',
      title: '客户/会员',
      fieldOverrides: [
        ..._customerHiddenPatches,
        ZxFieldPatch(
            key: 'mobile',
            hidden: false,
            required: true,
            placeholder: '11 位手机号'),
        ZxFieldPatch(key: 'contact', label: '联系人'),
      ],
    ),
    ZxVariant(
      name: 'supplier',
      title: '供应商',
      fieldOverrides: [
        ..._supplierHiddenPatches,
        ZxFieldPatch(key: 'contactPerson', label: '联系人'),
        ZxFieldPatch(key: 'contactMobile', label: '联系电话'),
        ZxFieldPatch(key: 'supplyType', label: '供应商分类'),
        ZxFieldPatch(key: 'settlementType', label: '结算方式'),
      ],
    ),
  ],
);

// ─────────────────────────────────────────────────────────────
// 模板注册表 + 页面文案映射
// ─────────────────────────────────────────────────────────────
final ZxFormDefinition saleTicketDefinition = ZxFormDefinition(
  formKey: 'sale.ticket',
  version: saleCreateDefinition.version,
  title: '销售单',
  sections: saleCreateDefinition.sections,
  rules: saleCreateDefinition.rules,
  variants: saleCreateDefinition.variants,
  plugins: saleCreateDefinition.plugins,
  themeTokenSet: saleCreateDefinition.themeTokenSet,
);

final Map<String, ZxFormDefinition> kFormDefinitions = {
  'sale.create': saleCreateDefinition,
  'sale.ticket': saleTicketDefinition,
  'purchase.create': purchaseCreateDefinition,
  'purchase.inbound': purchaseInboundDefinition,
  'sale.return': saleReturnDefinition,
  'purchase.return': purchaseReturnDefinition,
  'finance.receipt': financeReceiptDefinition,
  'finance.payment': financePaymentDefinition,
  'inventory.adjust': inventoryAdjustDefinition,
  'party.master': partyMasterDefinition,
  'product.archive': productArchiveDefinition,
};

const Map<String, String> kSubmitLabels = {
  'purchase.create': '转入库单',
  'purchase.inbound': '转付款单',
  'sale.return': '保存',
  'purchase.return': '保存',
  'finance.receipt': '确认收款',
  'finance.payment': '确认付款',
};

/// 解析模板（不存在时抛异常——模板注册表由本文件封闭维护）。
ZxFormDefinition resolveFormDefinition(String formKey, {String? variant}) {
  final base = kFormDefinitions[formKey];
  if (base == null) {
    throw ArgumentError('未注册表单族模板: $formKey');
  }
  return base.resolve(variant);
}

/// 主按钮文案：与 H5 `ZxFormSetPage` / `ZxSaleCreate` 逐字一致。
String submitLabelFor(ZxFormDefinition def, {String? titleOverride}) {
  final mapped = kSubmitLabels[def.formKey];
  if (mapped != null) return mapped;
  if (def.formKey == 'sale.create') return '转销售单';
  final title = titleOverride ?? def.title;
  return '提交$title';
}

/// 各表单族支持的弹层选择器类型（门店/供应商/客户/退货原因）。
bool formNeedsStore(String formKey) => const [
      'purchase.create',
      'purchase.inbound',
      'sale.return',
      'purchase.return',
      'inventory.adjust',
    ].contains(formKey);

bool formNeedsSupplier(String formKey) => const [
      'purchase.create',
      'purchase.inbound',
      'purchase.return',
      'finance.payment',
    ].contains(formKey);

bool formNeedsCustomer(String formKey) => const [
      'sale.return',
      'finance.receipt',
    ].contains(formKey);
