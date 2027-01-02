/// 开单子页面页面级模型（逐字对齐 H5 `create-sale.vue` 的 docConfig + 模板结构）
///
/// 覆盖 H5 全部 8 类单据：sale_order / sale_ticket / sale_return / sale_receipt /
/// pur_order / pur_inbound / pur_return / pur_payment。
/// 与 `form_templates.dart` 通用 ZXForm 模板不同：这里按 H5 真源按单据类型
/// 条件渲染「图标行 / 商品明细 / 待核销 / 金额汇总 / 三按钮底栏」。

import 'form_controller.dart';
import 'form_definition.dart';

class ZxDocAction {
  final String label;
  final bool primary;
  final bool share;
  final bool soft;
  final bool needsSaved;

  const ZxDocAction({
    required this.label,
    this.primary = false,
    this.share = false,
    this.soft = false,
    this.needsSaved = false,
  });
}

class ZxDocConfig {
  final String formKey;
  final String title;

  /// 只读单据详情页标题；为空时使用 `${title}详情`。
  /// 收银台是功能页名称，单据本身仍叫「收款单」。
  final String? detailTitle;
  final String docMain; // sale | purchase
  final bool showStore;
  final bool showSourceBill;
  final String sourceBillLabel;
  final bool showCustomer;
  final String customerLabel;
  final bool showReceiptCustomer;
  final String receiptCustomerLabel;
  final bool showSupplier;
  final bool showPayment;
  final String paymentLabel;
  final bool showDelivery;
  final bool showOrderDate;
  final String orderDateLabel;
  final bool showDeliveryDate;
  final String deliveryDateLabel;
  final bool showProducts;
  final bool showReturnHeader;
  final bool showReason;
  final bool showBatch;
  final bool showVerify;
  final bool showAmount;
  final String amountLabel;
  final bool showRemark;
  final bool showTax;
  final bool showDeposit;
  final bool showLogistics;
  final bool showShipping;
  final String summaryMode;
  final List<ZxDocAction> actions;

  const ZxDocConfig({
    required this.formKey,
    required this.title,
    this.detailTitle,
    this.docMain = 'sale',
    required this.showStore,
    required this.showSourceBill,
    required this.sourceBillLabel,
    required this.showCustomer,
    required this.customerLabel,
    required this.showReceiptCustomer,
    required this.receiptCustomerLabel,
    required this.showSupplier,
    required this.showPayment,
    required this.paymentLabel,
    required this.showDelivery,
    required this.showOrderDate,
    required this.orderDateLabel,
    required this.showDeliveryDate,
    required this.deliveryDateLabel,
    required this.showProducts,
    required this.showReturnHeader,
    required this.showReason,
    required this.showBatch,
    required this.showVerify,
    required this.showAmount,
    required this.amountLabel,
    required this.showRemark,
    required this.showTax,
    required this.showDeposit,
    required this.showLogistics,
    required this.showShipping,
    required this.summaryMode,
    required this.actions,
  });
}

const Map<String, ZxDocConfig> kDocConfigs = {
  'sale_order': ZxDocConfig(
    formKey: 'sale.create',
    title: '销售开单',
    docMain: 'sale',
    showStore: true,
    showSourceBill: false,
    sourceBillLabel: '',
    showCustomer: true,
    customerLabel: '客户',
    showReceiptCustomer: false,
    receiptCustomerLabel: '',
    showSupplier: false,
    showPayment: false,
    paymentLabel: '',
    showDelivery: true,
    showOrderDate: true,
    orderDateLabel: '单据日期',
    showDeliveryDate: true,
    deliveryDateLabel: '交货日期',
    showProducts: true,
    showReturnHeader: false,
    showReason: false,
    showBatch: false,
    showVerify: false,
    showAmount: false,
    amountLabel: '',
    showRemark: true,
    showTax: true,
    showDeposit: true,
    showLogistics: true,
    showShipping: true,
    summaryMode: 'sale_order',
    actions: [
      ZxDocAction(label: '保存'),
      ZxDocAction(label: '完成开单', primary: true),
      ZxDocAction(label: '分享', share: true),
    ],
  ),
  'sale_ticket': ZxDocConfig(
    formKey: 'sale.ticket',
    title: '销售单',
    docMain: 'sale',
    showStore: true,
    showSourceBill: false,
    sourceBillLabel: '',
    showCustomer: true,
    customerLabel: '客户',
    showReceiptCustomer: false,
    receiptCustomerLabel: '',
    showSupplier: false,
    showPayment: false,
    paymentLabel: '',
    showDelivery: true,
    showOrderDate: true,
    orderDateLabel: '单据日期',
    showDeliveryDate: false,
    deliveryDateLabel: '',
    showProducts: true,
    showReturnHeader: false,
    showReason: false,
    showBatch: false,
    showVerify: false,
    showAmount: false,
    amountLabel: '',
    showRemark: true,
    showTax: true,
    showDeposit: false,
    showLogistics: true,
    showShipping: true,
    summaryMode: 'sale_ticket',
    actions: [
      ZxDocAction(label: '保存'),
      ZxDocAction(label: '去收银台', primary: true, needsSaved: true),
      ZxDocAction(label: '分享', share: true),
    ],
  ),
  'pur_order': ZxDocConfig(
    formKey: 'purchase.create',
    title: '采购开单',
    docMain: 'purchase',
    showStore: true,
    showSourceBill: false,
    sourceBillLabel: '',
    showCustomer: false,
    customerLabel: '',
    showReceiptCustomer: false,
    receiptCustomerLabel: '',
    showSupplier: true,
    showPayment: false,
    paymentLabel: '',
    showDelivery: false,
    showOrderDate: true,
    orderDateLabel: '单据日期',
    showDeliveryDate: true,
    deliveryDateLabel: '到货日期',
    showProducts: true,
    showReturnHeader: false,
    showReason: false,
    showBatch: false,
    showVerify: false,
    showAmount: false,
    amountLabel: '',
    showRemark: true,
    showTax: true,
    showDeposit: true,
    showLogistics: false,
    showShipping: false,
    summaryMode: 'pur_order',
    actions: [
      ZxDocAction(label: '保存'),
      ZxDocAction(label: '转入库单', primary: true, needsSaved: true),
      ZxDocAction(label: '分享', share: true),
    ],
  ),
  'pur_inbound': ZxDocConfig(
    formKey: 'purchase.inbound',
    title: '采购入库',
    docMain: 'purchase',
    showStore: true,
    showSourceBill: false,
    sourceBillLabel: '',
    showCustomer: false,
    customerLabel: '',
    showReceiptCustomer: false,
    receiptCustomerLabel: '',
    showSupplier: true,
    showPayment: false,
    paymentLabel: '',
    showDelivery: false,
    showOrderDate: true,
    orderDateLabel: '单据日期',
    showDeliveryDate: false,
    deliveryDateLabel: '',
    showProducts: true,
    showReturnHeader: false,
    showReason: false,
    showBatch: true,
    showVerify: false,
    showAmount: false,
    amountLabel: '',
    showRemark: true,
    showTax: true,
    showDeposit: false,
    showLogistics: false,
    showShipping: false,
    summaryMode: 'pur_inbound',
    actions: [
      ZxDocAction(label: '保存'),
      ZxDocAction(label: '完成入库', primary: true, needsSaved: true),
      ZxDocAction(label: '分享', share: true),
    ],
  ),
  'sale_receipt': ZxDocConfig(
    formKey: 'finance.receipt',
    title: '收银台',
    detailTitle: '收款单详情',
    docMain: 'sale',
    showStore: true,
    showSourceBill: false,
    sourceBillLabel: '关联销售单',
    showCustomer: false,
    customerLabel: '',
    showReceiptCustomer: true,
    receiptCustomerLabel: '收款客户',
    showSupplier: false,
    showPayment: true,
    paymentLabel: '收款方式',
    showDelivery: false,
    showOrderDate: true,
    orderDateLabel: '收款日期',
    showDeliveryDate: false,
    deliveryDateLabel: '',
    showProducts: false,
    showReturnHeader: false,
    showReason: false,
    showBatch: false,
    showVerify: true,
    showAmount: true,
    amountLabel: '收款金额',
    showRemark: true,
    showTax: false,
    showDeposit: false,
    showLogistics: false,
    showShipping: false,
    summaryMode: 'money',
    actions: [
      ZxDocAction(label: '保存'),
      ZxDocAction(label: '确认收款', primary: true),
      ZxDocAction(label: '分享', share: true),
    ],
  ),
  'pur_payment': ZxDocConfig(
    formKey: 'finance.payment',
    title: '付款单',
    docMain: 'purchase',
    showStore: true,
    showSourceBill: false,
    sourceBillLabel: '关联采购订单',
    showCustomer: false,
    customerLabel: '',
    showReceiptCustomer: false,
    receiptCustomerLabel: '',
    showSupplier: true,
    showPayment: true,
    paymentLabel: '付款方式',
    showDelivery: false,
    showOrderDate: true,
    orderDateLabel: '付款日期',
    showDeliveryDate: false,
    deliveryDateLabel: '',
    showProducts: false,
    showReturnHeader: false,
    showReason: false,
    showBatch: false,
    showVerify: true,
    showAmount: true,
    amountLabel: '付款金额',
    showRemark: true,
    showTax: false,
    showDeposit: false,
    showLogistics: false,
    showShipping: false,
    summaryMode: 'money',
    actions: [
      ZxDocAction(label: '保存'),
      ZxDocAction(label: '确认付款', primary: true),
      ZxDocAction(label: '分享', share: true),
    ],
  ),
  'sale_return': ZxDocConfig(
    formKey: 'sale.return',
    title: '销售退货',
    docMain: 'sale',
    showStore: true,
    showSourceBill: false,
    sourceBillLabel: '',
    showCustomer: false,
    customerLabel: '',
    showReceiptCustomer: true,
    receiptCustomerLabel: '客户',
    showSupplier: false,
    showPayment: false,
    paymentLabel: '',
    showDelivery: false,
    showOrderDate: false,
    orderDateLabel: '',
    showDeliveryDate: false,
    deliveryDateLabel: '',
    showProducts: true,
    showReturnHeader: true,
    showReason: true,
    showBatch: false,
    showVerify: false,
    showAmount: false,
    amountLabel: '',
    showRemark: true,
    showTax: false,
    showDeposit: false,
    showLogistics: false,
    showShipping: false,
    summaryMode: 'return',
    actions: [
      ZxDocAction(label: '保存'),
      ZxDocAction(label: '分享', share: true),
    ],
  ),
  'pur_return': ZxDocConfig(
    formKey: 'purchase.return',
    title: '采购退货',
    docMain: 'purchase',
    showStore: true,
    showSourceBill: false,
    sourceBillLabel: '',
    showCustomer: false,
    customerLabel: '',
    showReceiptCustomer: false,
    receiptCustomerLabel: '',
    showSupplier: true,
    showPayment: false,
    paymentLabel: '',
    showDelivery: false,
    showOrderDate: false,
    orderDateLabel: '',
    showDeliveryDate: false,
    deliveryDateLabel: '',
    showProducts: true,
    showReturnHeader: true,
    showReason: true,
    showBatch: false,
    showVerify: false,
    showAmount: false,
    amountLabel: '',
    showRemark: true,
    showTax: false,
    showDeposit: false,
    showLogistics: false,
    showShipping: false,
    summaryMode: 'return',
    actions: [
      ZxDocAction(label: '保存'),
      ZxDocAction(label: '分享', share: true),
    ],
  ),
};

const List<ZxOption> kPaymentOptions = [
  ZxOption('现金', 'CASH'),
  ZxOption('银行转账', 'BANK_TRANSFER'),
  ZxOption('微信支付', 'WECHAT'),
  ZxOption('支付宝', 'ALIPAY'),
];

/// H5 `deliveryOptions = ['送货上门', '到店自提', '物流配送']`
const List<String> kDeliveryOptions = ['送货上门', '到店自提', '物流配送'];

/// H5 `returnReasonOptions`
const List<String> kReturnReasons = [
  '质量问题',
  '规格不符',
  '临期商品',
  '客户取消',
  '运输损坏',
  '其他原因',
];

const List<ZxParty> kDocCustomers = [
  ZxParty(id: 3001, name: '兴盛超市', mobile: '13800138001', type: 'WHOLESALE'),
  ZxParty(id: 3002, name: '便民小店', mobile: '13900139002', type: 'RETAIL'),
  ZxParty(id: 3003, name: '张先生', mobile: '13700137003', type: 'RETAIL'),
  ZxParty(id: 3004, name: '赵女士', mobile: '13600136004', type: 'RETAIL'),
];

const List<ZxParty> kDocSuppliers = [
  ZxParty(id: 2001, name: '杭州华商供应链有限公司', mobile: '13800138021', type: '酒水饮料'),
  ZxParty(id: 2002, name: '义乌百汇商贸有限公司', mobile: '13900139022', type: '休闲食品'),
];

ZxDocConfig resolveDocConfig(String docKey) {
  return kDocConfigs[docKey] ?? kDocConfigs['sale_order']!;
}
