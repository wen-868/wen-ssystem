/// 表单页视觉回归（Golden）：固定 390×844 视口，捕捉 H5 对齐基线。

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_order_api.dart';
import 'package:zxform_engine/src/form/form_controller.dart';
import 'package:zxform_engine/src/render/zx_doc_page.dart';
import 'package:zxform_engine/src/render/zx_order_detail_page.dart';

/// 仅用于订单详情视觉基线：固定演示数据渲染既有只读壳层，验证版式不变。
/// 真实读取链路的测试在 `orders_manage_test.dart` 中经 fixture HTTP 全链路覆盖。
class _GoldenOrderDetailApi extends ZxOrderApi {
  _GoldenOrderDetailApi()
      : super(
          client: ZxApiClient(
            config: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
          ),
        );

  static ZxLineItem _item(int skuId, double qty, double unitPrice) {
    final product = zxDemoProducts.firstWhere(
      (p) => p.skuId == skuId,
      orElse: () => zxDemoProducts.first,
    );
    final mainUnit = product.mainUnit.isNotEmpty
        ? product.mainUnit
        : (product.units.isNotEmpty ? product.units.first.name : '');
    return ZxLineItem(
      id: '',
      skuId: product.skuId.toString(),
      spuId: product.spuId.toString(),
      skuName: product.skuName,
      productName: product.spuName.isNotEmpty
          ? product.spuName
          : product.skuName,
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

  @override
  Future<ZxOrderDocDetail> fetchOrderDetail(String docKey, String billNo) async {
    return ZxOrderDocDetail(
      docKey: 'sale_order',
      billNo: 'ORD202612230001',
      customerName: '张先生',
      storeName: zxDefaultStoreName,
      deliveryMethod: '送货上门',
      orderDate: '2026-12-23',
      deliveryDate: '2026-12-24',
      remark: '客户要求上午送达',
      status: 'PENDING',
      amount: 27,
      items: <ZxLineItem>[
        _item(10001, 2, 12.5),
        _item(10003, 1, 2.0),
      ],
    );
  }
}

final ZxOrderApi _goldenOrderDetailApi = _GoldenOrderDetailApi();

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _golden(
  WidgetTester tester,
  String docKey,
  String name,
) async {
  _setView(tester);
  await tester.pumpWidget(MaterialApp(home: ZxDocPage(docKey: docKey)));
  await tester.pump(const Duration(milliseconds: 1200));
  await tester.pumpAndSettle();
  await expectLater(
    find.byType(ZxDocPage),
    matchesGoldenFile('goldens/$name.png'),
  );
}

void main() {
  testWidgets(
      '销售开单视觉基线', (tester) => _golden(tester, 'sale_order', 'form-sale'));
  testWidgets(
      '采购开单视觉基线', (tester) => _golden(tester, 'pur_order', 'form-purchase'));
  testWidgets('采购入库视觉基线',
      (tester) => _golden(tester, 'pur_inbound', 'form-purchase-inbound'));
  testWidgets(
      '收款单视觉基线', (tester) => _golden(tester, 'sale_receipt', 'form-receipt'));
  testWidgets(
      '付款单视觉基线', (tester) => _golden(tester, 'pur_payment', 'form-payment'));
  testWidgets(
      '销售退货视觉基线', (tester) => _golden(tester, 'sale_return', 'form-return'));
  testWidgets(
      '采购退货视觉基线', (tester) => _golden(tester, 'pur_return', 'form-pur-return'));
  testWidgets('订单详情视觉基线', (tester) async {
    _setView(tester);
    await tester.pumpWidget(MaterialApp(
      home: ZxOrderDetailPage(
        orderNo: 'ORD202612230001',
        api: _goldenOrderDetailApi,
      ),
    ));
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(ZxOrderDetailPage),
      matchesGoldenFile('goldens/order-detail.png'),
    );
  });
}
