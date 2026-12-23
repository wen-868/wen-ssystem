import 'form_controller.dart';

/// 订单详情数据（对齐 H5 `pages/orders/order-detail.vue` 经 `ordersApi.detail` 加载的订单形态）。
///
/// 原生端当前为纯原生离线演示主数据：订单详情按订单号从内置订单读取；
/// 商品行沿用开单页的 `ZxLineItem`，从而直接复用销售开单详情渲染。
class ZxOrderDetail {
  final String orderNo;
  final String customerName;
  final String storeName;
  final String deliveryMethod;
  final String orderDate;
  final String deliveryDate;
  final String remark;
  final double deposit;
  final bool taxIncluded;
  final double taxRate;
  final String status;
  final List<ZxLineItem> items;

  const ZxOrderDetail({
    required this.orderNo,
    required this.customerName,
    this.storeName = zxDefaultStoreName,
    this.deliveryMethod = '送货上门',
    required this.orderDate,
    this.deliveryDate = '',
    this.remark = '',
    this.deposit = 0,
    this.taxIncluded = false,
    this.taxRate = 0,
    this.status = 'PENDING',
    required this.items,
  });

  bool get confirmed =>
      status == 'APPROVED' || status == 'CONFIRMED' || status == 'COMPLETED';
}

ZxLineItem _orderItem(int skuId, double qty, double unitPrice) {
  final product = zxDemoProducts.firstWhere((p) => p.skuId == skuId,
      orElse: () => zxDemoProducts.first);
  final mainUnit = product.mainUnit.isNotEmpty
      ? product.mainUnit
      : (product.units.isNotEmpty ? product.units.first.name : '');
  return ZxLineItem(
    id: '',
    skuId: product.skuId.toString(),
    spuId: product.spuId.toString(),
    skuName: product.skuName,
    productName: product.spuName.isNotEmpty ? product.spuName : product.skuName,
    spec: product.spec,
    barcode: product.barcode,
    inputUnit: mainUnit,
    inputQty: qty,
    unitPrice: unitPrice,
    mainUnit: mainUnit,
    units: product.units.map((u) => u.copy()).toList(),
    isGift: unitPrice == 0,
    priceType: 'RETAIL',
    traceEnabled: product.traceEnabled,
    traceCodes: const [],
    shelfLifeOn: product.shelfLifeOn,
    expiryDate: '',
    availableQty: product.availableQty,
    baseUnit: product.baseUnit,
    retailPrice: product.retailPrice,
    wholesalePrice: product.wholesalePrice,
  );
}

final List<ZxOrderDetail> zxDemoOrderDetails = [
  ZxOrderDetail(
    orderNo: 'ORD202612230001',
    customerName: '张先生',
    orderDate: '2026-12-23',
    deliveryDate: '2026-12-24',
    remark: '客户要求上午送达',
    status: 'PENDING',
    items: [
      _orderItem(10001, 2, 12.5),
      _orderItem(10003, 1, 2.0),
    ],
  ),
  ZxOrderDetail(
    orderNo: 'ORD202612230002',
    customerName: '兴盛超市',
    orderDate: '2026-12-22',
    deliveryDate: '2026-12-23',
    remark: '',
    status: 'COMPLETED',
    items: [
      _orderItem(10002, 5, 3.0),
    ],
  ),
];

ZxOrderDetail? zxFindOrderDetail(String orderNo) {
  final no = orderNo.trim();
  if (no.isEmpty) return null;
  for (final detail in zxDemoOrderDetails) {
    if (detail.orderNo == no) return detail;
  }
  return null;
}
