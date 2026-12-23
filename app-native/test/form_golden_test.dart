/// 表单页视觉回归（Golden）：固定 390×844 视口，捕捉 H5 对齐基线。

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/render/zx_doc_page.dart';
import 'package:zxform_engine/src/render/zx_order_detail_page.dart';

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
    await tester.pumpWidget(const MaterialApp(
      home: ZxOrderDetailPage(orderNo: 'ORD202612230001'),
    ));
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(ZxOrderDetailPage),
      matchesGoldenFile('goldens/order-detail.png'),
    );
  });
}
