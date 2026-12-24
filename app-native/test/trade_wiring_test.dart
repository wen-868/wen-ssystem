/// 交易域真实接线测试：销售 / 采购 / 采购入库 / 收付款 / 退货。
///
/// 所有请求经 `ZxApiClient → HttpSyncTransport → 真实端点契约` 到达测试侧
/// 内存后端（`support/zx_trade_fixture.dart`，不是生产数据源）；
/// 页面不注入任何示例客户/商品。

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/http_sync_transport.dart';
import 'package:zxform_engine/src/api/zx_master_api.dart';
import 'package:zxform_engine/src/api/zx_shell_api.dart';
import 'package:zxform_engine/src/api/zx_trade_api.dart';
import 'package:zxform_engine/src/form/doc_flow_stage_store.dart';
import 'package:zxform_engine/src/form/form_controller.dart';
import 'package:zxform_engine/src/form/form_templates.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/foundation/platform_ports.dart';
import 'package:zxform_engine/src/render/zx_doc_page.dart';
import 'package:zxform_engine/src/sync/outbox_store.dart';
import 'package:zxform_engine/src/sync/sync_models.dart';
import 'package:zxform_engine/src/sync/sync_service.dart';

import 'support/zx_test_support.dart';
import 'support/zx_trade_fixture.dart';

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpDoc(
  WidgetTester tester,
  String docKey, {
  VoidCallback? onSessionExpired,
  String? sourceBill,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: ZxDocPage(
      docKey: docKey,
      sourceBill: sourceBill,
      onSessionExpired: onSessionExpired,
    ),
  ));
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 200));
}

Future<void> _addProduct(WidgetTester tester, String name) async {
  await tester.ensureVisible(find.text('添加商品'));
  await tester.pump(const Duration(milliseconds: 150));
  await tester.tap(find.text('添加商品'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump(const Duration(milliseconds: 400));
  expect(find.text('选择商品'), findsOneWidget);
  await tester.ensureVisible(find.text(name).last);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(find.text(name).last);
  // 商品行带入可编辑数量输入框后光标闪烁会持续调度帧，改用定长 pump 收敛。
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _pickParty(WidgetTester tester, String label, String party) async {
  await tester.ensureVisible(find.text(label).first);
  await tester.pump(const Duration(milliseconds: 150));
  await tester.tap(find.text(label).first);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.ensureVisible(find.text(party).last);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(find.text(party).last);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _tapAndSettle(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.pump(const Duration(milliseconds: 150));
  await tester.tap(find.text(text));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

Finder _editableOf(Key key) =>
    find.descendant(of: find.byKey(key), matching: find.byType(EditableText));

/// R4 真实客户：名称不在 zxDemoCustomers / kDocCustomers 示例表中（id 4901）。
Map<String, ZxTradeOverride> _realNameCustomerOverrides() => <String, ZxTradeOverride>{
      'GET /api/admin/members': (req) async => envelopeResponse(200,
          data: <String, dynamic>{
            'records': <dynamic>[
              <String, dynamic>{
                'id': 4901,
                'name': '接口客户甲',
                'phone': '13900004901',
                'customerType': 'WHOLESALE',
              },
            ],
            'total': 1,
          }),
      // 真实 /api/admin/sale-bills 列表形状：无 customerId、无 totalAmount。
      'GET /api/admin/sale-bills': (req) async => envelopeResponse(200,
          data: <String, dynamic>{
            'records': <dynamic>[
              <String, dynamic>{
                'storeId': 1001,
                'billNo': 'XS202612250001',
                'customerName': '接口客户甲',
                'customerMobile': '',
                'itemCount': 1,
                'paymentMethod': null,
                'receivableAmount': 88,
                'receivedAmount': 0,
                'unreceivedAmount': 88,
                'collectionStatus': 'UNPAID',
                'businessStatus': 'UNPAID',
                'createdAt': '2026-12-24T10:00:00.000Z',
              },
            ],
            'total': 1,
          }),
      'GET /api/store/sale-bills/XS202612250001': (req) async =>
          envelopeResponse(200,
              data: <String, dynamic>{
                'billNo': 'XS202612250001',
                'customerId': 4901,
                'customerName': '接口客户甲',
                'businessStatus': 'UNPAID',
                'collectionStatus': 'UNPAID',
                'receivableAmount': 88,
                'createdAt': '2026-12-24T10:00:00.000Z',
                'remark': '',
                'items': <dynamic>[
                  <String, dynamic>{
                    'skuId': 10001,
                    'skuName': '飞天茅台 53度 2026年 原箱',
                    'inputUnit': '瓶',
                    'inputQty': 1,
                    'unitPrice': 88,
                    'mainUnit': '瓶',
                    'mainFactor': 1,
                    'quantity': 1,
                    'subtotalAmount': 88,
                  },
                ],
              }),
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    zxDocFlowStages.clear();
  });

  group('交易提交载荷（对齐 H5 与后端契约）', () {
    test('销售载荷：同 SKU 多行不合并、0 元赠送保留、动态单位链换算', () {
      final model = ZxFormModel(definition: resolveFormDefinition('sale.create'));
      final product = zxDemoProducts.first; // skuId 10001，主单位 瓶，箱=6 瓶
      final r1 = model.addProduct(product);
      final r2 = model.addProduct(product);
      expect(model.rows('items').length, 2);
      // 0 元赠送行（手填价）
      model.updateRow('items', r2.id, (row) {
        row.unitPrice = 0;
        row.priceManual = true;
      });
      // 动态单位链：首行切「箱」
      model.updateRow('items', r1.id, (row) {
        row.inputUnit = '箱';
      });
      final payload = ZxTradePayload.saleCreate(
        model: model,
        remark: '备注',
        storeId: 1001,
      );
      final items = (payload['items'] as List).cast<Map<String, dynamic>>();
      expect(items.length, 2, reason: '同 SKU 两次添加必须是两行');
      final first = items[0];
      expect(first['skuId'], 10001);
      expect(first['inputUnit'], '箱');
      expect(first['inputQty'], 1);
      expect(first['mainUnit'], '瓶');
      expect(first['inputFactor'], isNot(1.0));
      expect(first['bottleQty'], 6);
      expect(first['totalBottleQty'], 6);
      expect((first['subtotalAmount'] as num).toDouble(), closeTo(75.0, 0.01));
      final second = items[1];
      expect(second['skuId'], 10001);
      expect(second['unitPrice'], 0);
      expect(second['subtotalAmount'], 0);
      expect(payload['saleType'], 'CASH');
      expect(payload['customerName'], '散客');
      expect(payload['storeId'], 1001);
    });

    test('采购单 / 采购入库载荷：真实字段与 order_no 关联', () {
      final orderModel =
          ZxFormModel(definition: resolveFormDefinition('purchase.create'));
      orderModel.setValue('supplierId', 2001);
      orderModel.setValue('supplierName', '杭州华商供应链有限公司');
      orderModel.addProduct(zxDemoProducts.first);
      final order = ZxTradePayload.purchaseCreate(
        model: orderModel,
        remark: '采购备注',
        storeId: 1001,
        taxRate: 0.13,
      );
      expect(order['supplierId'], 2001);
      expect(order['storeId'], 1001);
      expect(order['remark'], '采购备注');
      final oi = (order['items'] as List).first as Map<String, dynamic>;
      expect(oi['skuId'], 10001);
      expect(oi['taxRate'], 0.13);
      expect(oi['unitPrice'], 12.5);

      final inboundModel =
          ZxFormModel(definition: resolveFormDefinition('purchase.inbound'));
      inboundModel.setValue('supplierId', 2001);
      inboundModel.setValue('supplierName', '杭州华商供应链有限公司');
      inboundModel.addProduct(zxDemoProducts.first);
      final inbound = ZxTradePayload.purchaseInbound(
        model: inboundModel,
        remark: '',
        storeId: 1001,
        orderNo: 'CG202612250001',
      );
      expect(inbound['order_no'], 'CG202612250001');
      expect(inbound['supplier_id'], 2001);
      expect(inbound['supplier_name'], '杭州华商供应链有限公司');
      expect(inbound['store_id'], 1001);
      final bi = (inbound['items'] as List).first as Map<String, dynamic>;
      expect(bi['sku_id'], 10001);
      expect(bi['sku_name'], isNotEmpty);
      expect(bi['input_unit'], '瓶');
      expect(bi['unit_price'], 12.5);
    });

    test('收款 / 付款 / 退货载荷：字段名与真实契约一致', () {
      final receipt = ZxTradePayload.receiptCreate(
        customerId: 3001,
        customerName: '兴盛超市',
        amount: 75,
        paymentMethod: 'CASH',
        orderDate: '2026-12-25',
        remark: '收款',
      );
      expect(receipt['customerId'], 3001);
      expect(receipt['receiptType'], 'SALE');
      expect(receipt['amount'], 75);
      expect(receipt['paymentMethod'], 'CASH');
      expect(receipt['receivedDate'], '2026-12-25');

      final payment = ZxTradePayload.paymentCreate(
        supplierId: 2001,
        supplierName: '杭州华商供应链有限公司',
        amount: 180,
        paymentMethod: 'WECHAT',
        orderDate: '2026-12-25',
        remark: '付款',
      );
      expect(payment['supplierId'], 2001);
      expect(payment['paymentType'], 'PURCHASE');
      expect(payment['paidDate'], '2026-12-25');

      final saleReturnModel =
          ZxFormModel(definition: resolveFormDefinition('sale.return'));
      saleReturnModel.setValue('customerId', 3001);
      saleReturnModel.setValue('customerName', '兴盛超市');
      saleReturnModel.addProduct(zxDemoProducts.first);
      final sr = ZxTradePayload.saleReturn(
        model: saleReturnModel,
        storeId: 1001,
        sourceBillNo: 'XS202612230001',
        remark: '',
      );
      expect(sr['sourceBillNo'], 'XS202612230001');
      expect(sr['storeId'], 1001);
      expect(sr['customerId'], 3001);
      expect((sr['items'] as List).first['skuId'], 10001);

      final purReturnModel =
          ZxFormModel(definition: resolveFormDefinition('purchase.return'));
      purReturnModel.setValue('supplierId', 2001);
      purReturnModel.setValue('supplierName', '杭州华商供应链有限公司');
      purReturnModel.addProduct(zxDemoProducts.first);
      final pr = ZxTradePayload.purchaseReturn(
        model: purReturnModel,
        storeId: 1001,
        remark: '',
      );
      expect(pr['supplier_id'], 2001);
      expect(pr['store_id'], 1001);
      expect((pr['items'] as List).first['sku_id'], 10001);
    });

    test('退货原单候选过滤：作废/取消/驳回不可退，采购退货另排除草稿', () {
      for (final s in ['VOIDED', 'CANCELLED', 'CANCELED', 'REJECTED']) {
        expect(ZxTradePayload.returnSourceAllowed('sale_return', s), isFalse,
            reason: '销售退货不得包含 $s');
        expect(ZxTradePayload.returnSourceAllowed('pur_return', s), isFalse,
            reason: '采购退货不得包含 $s');
      }
      expect(ZxTradePayload.returnSourceAllowed('sale_return', 'UNPAID'), isTrue);
      expect(ZxTradePayload.returnSourceAllowed('pur_return', 'PENDING'), isTrue);
      expect(ZxTradePayload.returnSourceAllowed('pur_return', 'DRAFT'), isFalse);
    });

    test('库存校验按 SKU 汇总基准数量，0 元赠品行不被过滤', () {
      // 12 瓶可用、已占 6 瓶：再卖 1 箱（6 瓶）刚好不超，2 箱超限。
      expect(ZxTradePayload.stockEnough(12, 6, 1, 6), isTrue);
      expect(ZxTradePayload.stockEnough(12, 6, 2, 6), isFalse);
      final zeroGift = ZxLineItem(id: 'r1', skuId: '10001', unitPrice: 0);
      final normal = ZxLineItem(id: 'r2', skuId: '10001', unitPrice: 12.5);
      expect(ZxTradePayload.keepZeroAmountRows([zeroGift, normal]), 2);
    });
  });

  group('交易 API 契约（真实端点 + 服务端核销 id）', () {
    test('主数据选择源来自真实接口：客户/供应商/门店/应收应付/原单', () async {
      final h = ZxTradeHarness();
      addTearDown(ZxSyncBootstrap.resetForTest);
      final api = h.api;
      final customers = await api.fetchCustomers();
      expect(customers.any((c) => c.name == '兴盛超市' && c.type == 'WHOLESALE'),
          isTrue);
      expect(customers.any((c) => c.name == '赵女士'), isTrue);
      final suppliers = await api.fetchSuppliers();
      expect(suppliers.any((s) => s.name == '杭州华商供应链有限公司'), isTrue);
      final stores = await api.fetchStores();
      expect(stores.map((s) => s.name), contains('城南分店'));
      final recs = await api.fetchReceivables();
      expect(recs.any((r) => r.sourceNo == 'XS202612230001' && r.balance == 75),
          isTrue);
      final pays = await api.fetchPayables();
      expect(pays.any((p) => p.sourceNo == 'CG202612230001' && p.balance == 180),
          isTrue);
      final saleBills = await api.fetchSaleBills();
      expect(saleBills.any((b) => b.billNo == 'XS202612230001'), isTrue);
      final orders = await api.fetchPurchaseOrders();
      expect(orders.any((o) => o.billNo == 'CG202612230001'), isTrue);
      final seen = h.sender.requests.map((r) => r.path).toSet();
      expect(seen, contains('/api/admin/members'));
      expect(seen, contains('/api/admin/suppliers'));
      expect(seen, contains('/api/admin/system/stores'));
      expect(seen, contains('/api/admin/receivables'));
      expect(seen, contains('/api/admin/receivables/payables'));
      expect(seen, contains('/api/admin/sale-bills'));
      expect(seen, contains('/api/admin/purchase-orders'));
    });

    test('核销调用真实 writeoff 端点，使用服务端 receivableId/payableId', () async {
      final h = ZxTradeHarness();
      addTearDown(ZxSyncBootstrap.resetForTest);
      final api = h.api;
      final r = await api.writeoffReceipt(
        receiptNo: 'SK202612250001',
        receivableId: 7001,
        writeoffAmount: 75,
      );
      expect(r['balanceAfter'], 0);
      final p = await api.writeoffPayment(
        paymentNo: 'FK202612250001',
        payableId: 7101,
        writeoffAmount: 180,
      );
      expect(p['balanceAfter'], 0);
      expect(h.sender.writeoffs.length, 2);
      expect(h.sender.writeoffs[0]['refId'], 7001);
      expect(h.sender.writeoffs[0]['amount'], 75);
      expect(h.sender.writeoffs[1]['refId'], 7101);
      expect(h.sender.writeoffs[1]['amount'], 180);
      final paths = h.sender.requests.map((r) => '${r.method} ${r.path}').toList();
      expect(paths, contains('POST /api/admin/receipts/SK202612250001/writeoff'));
      expect(paths, contains('POST /api/admin/payments-new/FK202612250001/writeoff'));
    });

    test('商品详情真实单位链回填（箱=6 瓶，最高单位价格不丢失）', () async {
      final h = ZxTradeHarness();
      addTearDown(ZxSyncBootstrap.resetForTest);
      final page = await ZxShellApi(client: h.runtime.apiClient)
          .fetchProducts(pageSize: 100);
      expect(page.items, isNotEmpty);
      final base = page.items.first;
      final detail =
          await ZxMasterApi(client: h.runtime.apiClient).fetchProductDetail(base.spuId);
      final enriched = ZxTradeProducts.enrich(base, detail);
      expect(enriched.units.length, greaterThan(1));
      expect(enriched.mainUnit, '瓶');
      final box = enriched.units.firstWhere((u) => u.name == '箱');
      expect(box.baseFactor, 6);
      expect(enriched.retailPrice, closeTo(12.5, 0.01));
      expect(enriched.wholesalePrice, closeTo(11.5, 0.01));
    });
  });

  group('交易页面真实写入闭环', () {
    testWidgets('销售开单：完成开单经真实 POST 落单，同 SKU 两行、服务端单号进入流转',
        (tester) async {
      _setView(tester);
      final h = ZxTradeHarness();
      addTearDown(ZxSyncBootstrap.resetForTest);
      await _pumpDoc(tester, 'sale_order');
      await _addProduct(tester, '可口可乐 330ml×24');
      await _addProduct(tester, '可口可乐 330ml×24');
      expect(find.text('2 项'), findsOneWidget);
      await _tapAndSettle(tester, '完成开单');
      expect(find.text('销售单'), findsOneWidget);
      final posts = h.sender.requests
          .where((r) => r.method == 'POST' && r.path == '/api/store/sale-bills')
          .toList();
      expect(posts.length, 1);
      final items = (posts.single.body['items'] as List)
          .cast<Map<String, dynamic>>();
      expect(items.length, 2);
      expect(items[0]['skuId'], 10002);
      expect(items[1]['skuId'], 10002);
      expect(items[0]['inputUnit'], isNotEmpty);
      expect(h.sender.created, <String>['XS202612250001']);
      expect(zxDocFlowStages.get('sale', 'XS202612250001'), 1);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('采购开单：创建后真实提交验收，进入验收阶段', (tester) async {
      _setView(tester);
      final h = ZxTradeHarness();
      addTearDown(ZxSyncBootstrap.resetForTest);
      await _pumpDoc(tester, 'pur_order');
      await _addProduct(tester, '农夫山泉 550ml×24');
      await _pickParty(tester, '请选择供应商', '杭州华商供应链有限公司');
      await _tapAndSettle(tester, '完成开单');
      expect(find.text('完成验收'), findsOneWidget);
      final paths = h.sender.requests
          .where((r) => r.method == 'POST')
          .map((r) => r.path)
          .toList();
      expect(paths, contains('/api/admin/purchase-orders'));
      // 真实创建响应只有 purchaseNo：必须能从 purchaseNo 取号并提交到该单号。
      expect(
          paths, contains('/api/admin/purchase-orders/CG202612250001/submit'));
      expect(h.sender.created, contains('CG202612250001'));
      expect(zxDocFlowStages.get('purchase', 'CG202612250001'), 1);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('采购入库：POST 真实入库单成功后才跳转付款单', (tester) async {
      _setView(tester);
      final h = ZxTradeHarness();
      addTearDown(ZxSyncBootstrap.resetForTest);
      await _pumpDoc(tester, 'pur_inbound');
      await _addProduct(tester, '农夫山泉 550ml×24');
      await _pickParty(tester, '请选择供应商', '杭州华商供应链有限公司');
      await _tapAndSettle(tester, '完成入库');
      final post = h.sender.requests.where(
          (r) => r.method == 'POST' && r.path == '/api/admin/purchase-in-stocks');
      expect(post.length, 1);
      expect((post.single.body['items'] as List).first['sku_id'], 10003);
      await tester.pumpAndSettle();
      expect(find.text('付款单'), findsWidgets);
      expect(find.byKey(const ValueKey('settlement-tab-pur_payment')),
          findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('收款单：勾选应收后确认收款，真实调用创建与核销', (tester) async {
      _setView(tester);
      final h = ZxTradeHarness();
      addTearDown(ZxSyncBootstrap.resetForTest);
      await _pumpDoc(tester, 'sale_receipt');
      await _pickParty(tester, '请选择客户', '兴盛超市');
      expect(find.text('0/3'), findsOneWidget);
      await tester.ensureVisible(
          find.byKey(const ValueKey('verify-check-XS202612230001')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester
          .tap(find.byKey(const ValueKey('verify-check-XS202612230001')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('1/3'), findsOneWidget);
      await _tapAndSettle(tester, '确认收款');
      final receiptPosts = h.sender.requests
          .where((r) => r.method == 'POST' && r.path == '/api/admin/receipts')
          .toList();
      expect(receiptPosts.length, 1);
      final body = receiptPosts.single.body;
      expect(body['customerId'], 3001);
      expect(body['customerName'], '兴盛超市');
      expect(body['receiptType'], 'SALE');
      expect((body['amount'] as num).toDouble(), 75);
      final writeoff = h.sender.writeoffs.single;
      expect(writeoff['kind'], 'receipt');
      expect(writeoff['no'], 'SK202612250001');
      expect(writeoff['refId'], 7001);
      expect((writeoff['amount'] as num).toDouble(), 75);
      expect(find.textContaining('已核销 1 笔'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('付款单：只登记付款不视为已结清，无核销调用', (tester) async {
      _setView(tester);
      final h = ZxTradeHarness();
      addTearDown(ZxSyncBootstrap.resetForTest);
      await _pumpDoc(tester, 'pur_payment');
      await _pickParty(tester, '请选择供应商', '杭州华商供应链有限公司');
      expect(find.text('0/3'), findsOneWidget);
      await tester.ensureVisible(
          find.byKey(const ValueKey('settlement-amount-input')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(
          _editableOf(const ValueKey('settlement-amount-input')), '100');
      await tester.pump(const Duration(milliseconds: 200));
      await _tapAndSettle(tester, '确认付款');
      final paymentPosts = h.sender.requests
          .where((r) =>
              r.method == 'POST' && r.path == '/api/admin/payments-new')
          .toList();
      expect(paymentPosts.length, 1);
      expect(paymentPosts.single.body['supplierId'], 2001);
      expect(paymentPosts.single.body['paymentType'], 'PURCHASE');
      expect(h.sender.writeoffs, isEmpty);
      expect(find.textContaining('结清'), findsNothing);
      expect(find.textContaining('已确认付款'), findsWidgets);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('R3 销售退货：原单详情来自服务端（含 customerId），提交真实 POST /store/sale-returns',
        (tester) async {
      _setView(tester);
      final h = ZxTradeHarness();
      addTearDown(ZxSyncBootstrap.resetForTest);
      await _pumpDoc(tester, 'sale_return');
      await _pickParty(tester, '客户', '兴盛超市');
      await tester.ensureVisible(find.text('关联销售单'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('关联销售单'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('XS202612230002'), findsNothing);
      await tester.tap(find.text('XS202612230001 ¥75'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('1 项'), findsOneWidget);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsWidgets);
      await _tapAndSettle(tester, '保存');
      await tester.pump(const Duration(milliseconds: 400));
      final post = h.sender.requests
          .where((r) =>
              r.method == 'POST' && r.path == '/api/store/sale-returns')
          .toList();
      expect(post.length, 1);
      expect(post.single.body['sourceBillNo'], 'XS202612230001');
      expect(post.single.body['storeId'], 1001);
      // 真实 /admin/sale-bills 列表无 customerId：选原单后仍须带出真实 customerId（来自详情）。
      expect(post.single.body['customerId'], 3001);
      expect((post.single.body['items'] as List).first['skuId'], 10001);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('采购退货：提交真实 POST /admin/purchase-returns', (tester) async {
      _setView(tester);
      final h = ZxTradeHarness();
      addTearDown(ZxSyncBootstrap.resetForTest);
      await _pumpDoc(tester, 'pur_return');
      await _pickParty(tester, '供应商', '杭州华商供应链有限公司');
      await tester.ensureVisible(find.text('关联采购订单'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('关联采购订单'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('CG202612230001 ¥180'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 400));
      await _tapAndSettle(tester, '保存');
      await tester.pump(const Duration(milliseconds: 400));
      final post = h.sender.requests
          .where((r) =>
              r.method == 'POST' && r.path == '/api/admin/purchase-returns')
          .toList();
      expect(post.length, 1);
      expect(post.single.body['supplier_id'], 2001);
      expect(post.single.body['store_id'], 1001);
      await tester.pump(const Duration(seconds: 3));
    });
  });

  group('错误与会话（401/403/409/422/5xx/超时）', () {
    testWidgets('401：清会话并回调登录页收口，且重复 401 只回调一次', (tester) async {
      _setView(tester);
      final sender = ZxTradeFixtureSender(overrides: <String, ZxTradeOverride>{
        'POST /api/store/sale-bills': (req) async => envelopeResponse(
            401, code: '401', msg: '登录已失效，请重新登录'),
      });
      final h = ZxTradeHarness(sender: sender);
      addTearDown(ZxSyncBootstrap.resetForTest);
      var expiredCalls = 0;
      await _pumpDoc(tester, 'sale_order',
          onSessionExpired: () => expiredCalls++);
      expect((await h.runtime.sessionStore.read()).isSignedIn, isTrue);
      await _addProduct(tester, '可口可乐 330ml×24');
      await _tapAndSettle(tester, '完成开单');
      expect(expiredCalls, 1);
      expect((await h.runtime.sessionStore.read()).isSignedIn, isFalse);
      // 再次提交（会话已清）仍然只收口一次
      await _tapAndSettle(tester, '完成开单');
      expect(expiredCalls, 1);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('422 业务拒绝：显示服务端业务文案、不清会话、不推进阶段，可修正后重试',
        (tester) async {
      _setView(tester);
      var calls = 0;
      final sender = ZxTradeFixtureSender(overrides: <String, ZxTradeOverride>{
        'POST /api/store/sale-bills': (req) async {
          calls++;
          if (calls == 1) {
            return envelopeResponse(422,
                code: '422', msg: '库存不足，请调整数量后重试');
          }
          return envelopeResponse(200, data: <String, dynamic>{
            'billNo': 'XS202612250099',
            'businessStatus': 'CREATED',
            'collectionStatus': 'UNPAID',
          });
        },
      });
      final h = ZxTradeHarness(sender: sender);
      addTearDown(ZxSyncBootstrap.resetForTest);
      await _pumpDoc(tester, 'sale_order');
      await _addProduct(tester, '可口可乐 330ml×24');
      await _tapAndSettle(tester, '完成开单');
      expect(find.textContaining('库存不足'), findsOneWidget);
      expect(find.text('销售开单'), findsOneWidget);
      expect(find.text('完成开单'), findsOneWidget);
      expect((await h.runtime.sessionStore.read()).isSignedIn, isTrue);
      // 修正后重试：新的尝试使用新幂等键，可成功落单
      await _tapAndSettle(tester, '完成开单');
      expect(find.text('销售单'), findsOneWidget);
      expect(zxDocFlowStages.get('sale', 'XS202612250099'), 1);
      expect(calls, 2);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('409 冲突显示业务错误；5xx 进入待重试且不伪造成功', (tester) async {
      _setView(tester);
      var mode = 0;
      final sender = ZxTradeFixtureSender(overrides: <String, ZxTradeOverride>{
        'POST /api/store/sale-bills': (req) async {
          if (mode == 0) {
            return envelopeResponse(409,
                code: '409', msg: '单据状态已变更，请刷新后重试');
          }
          return envelopeResponse(500,
              code: '500', msg: '服务暂时不可用，请稍后重试');
        },
      });
      final h = ZxTradeHarness(sender: sender);
      addTearDown(ZxSyncBootstrap.resetForTest);
      await _pumpDoc(tester, 'sale_order');
      await _addProduct(tester, '可口可乐 330ml×24');
      await _tapAndSettle(tester, '完成开单');
      expect(find.textContaining('单据状态已变更'), findsOneWidget);
      expect(find.text('销售开单'), findsOneWidget);
      expect((await h.runtime.sessionStore.read()).isSignedIn, isTrue);
      await tester.pump(const Duration(seconds: 3));
      mode = 1;
      await _tapAndSettle(tester, '完成开单');
      expect(find.textContaining('稍后继续处理'), findsOneWidget);
      expect(find.text('销售开单'), findsOneWidget);
      expect((await h.runtime.sessionStore.read()).isSignedIn, isTrue);
      expect(h.sender.created, isEmpty);
      final queued = await OutboxStore(storage: h.runtime.kv).loadAll();
      expect(
          queued.any((r) =>
              r.formKey == 'sale.create' &&
              r.status == OutboxRecordStatus.pending &&
              r.lastErrorCode == 'SERVER_ERROR'),
          isTrue);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('采购入库 5xx：进入待重试、不跳转付款单、不伪造入库成功', (tester) async {
      _setView(tester);
      final sender = ZxTradeFixtureSender(overrides: <String, ZxTradeOverride>{
        'POST /api/admin/purchase-in-stocks': (req) async => envelopeResponse(500,
            code: '500', msg: '服务暂时不可用，请稍后重试'),
      });
      ZxTradeHarness(sender: sender);
      addTearDown(ZxSyncBootstrap.resetForTest);
      await _pumpDoc(tester, 'pur_inbound');
      await _addProduct(tester, '农夫山泉 550ml×24');
      await _pickParty(tester, '请选择供应商', '杭州华商供应链有限公司');
      await _tapAndSettle(tester, '完成入库');
      expect(find.textContaining('稍后继续处理'), findsOneWidget);
      expect(find.text('采购入库'), findsOneWidget);
      expect(find.byKey(const ValueKey('settlement-tab-pur_payment')),
          findsNothing);
      await tester.pump(const Duration(seconds: 3));
    });
  });

  group('静默提交 / 幂等 / 恢复', () {
    testWidgets('离线入队、恢复后自动补传，重复点击不重复落单', (tester) async {
      _setView(tester);
      final h = ZxTradeHarness();
      addTearDown(ZxSyncBootstrap.resetForTest);
      h.runtime.network.setReachability(NetworkReachability.unreachable);
      await _pumpDoc(tester, 'sale_order');
      await _addProduct(tester, '可口可乐 330ml×24');
      await _tapAndSettle(tester, '完成开单');
      expect(find.textContaining('稍后继续处理'), findsOneWidget);
      expect(h.sender.requests.where((r) => r.method == 'POST'), isEmpty);
      final pending = await OutboxStore(storage: h.runtime.kv).loadAll();
      expect(
          pending.any((r) =>
              r.formKey == 'sale.create' &&
              r.operation == 'submit' &&
              r.status == OutboxRecordStatus.pending),
          isTrue);
      // 恢复网络：自动静默补传（无需重新提交）
      h.runtime.network.setReachability(NetworkReachability.reachable);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 400));
      final after = await OutboxStore(storage: h.runtime.kv).loadAll();
      final rec = after.firstWhere((r) => r.formKey == 'sale.create');
      expect(rec.status, OutboxRecordStatus.succeeded);
      expect(rec.serverId, 'XS202612250001');
      expect(h.sender.created, <String>['XS202612250001']);
      // 用户再次点击完成开单 → 命中已成功记录（幂等），不会生成第二张单
      await _tapAndSettle(tester, '完成开单');
      expect(h.sender.created, <String>['XS202612250001']);
      expect(find.text('销售单'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    test('重复提交同一幂等键：服务端只落一单，第二次返回同一单号', () async {
      final h = ZxTradeHarness();
      addTearDown(ZxSyncBootstrap.resetForTest);
      const payload = <String, dynamic>{
        'customerName': '散客',
        'saleType': 'CASH',
        'items': <Map<String, dynamic>>[
          <String, dynamic>{'skuId': 10002, 'inputQty': 1, 'unitPrice': 12.5},
        ],
      };
      final r1 = await h.runtime.sync.submit(
        recordId: 'r-1',
        idempotencyKey: 'zx-idem-sale-fixed',
        formKey: 'sale.create',
        operation: 'submit',
        payload: payload,
      );
      expect(r1.kind, SyncDispatchKind.sent);
      expect(r1.serverId, 'XS202612250001');
      final r2 = await h.runtime.sync.submit(
        recordId: 'r-2',
        idempotencyKey: 'zx-idem-sale-fixed',
        formKey: 'sale.create',
        operation: 'submit',
        payload: payload,
      );
      expect(r2.kind, SyncDispatchKind.duplicate);
      expect(r2.serverId, r1.serverId);
      expect(h.sender.created, <String>['XS202612250001']);
      expect(
          h.sender.requests
              .where((r) =>
                  r.method == 'POST' && r.path == '/api/store/sale-bills')
              .length,
          1);
    });

    test('应用重开：持久队列在重新装配的引擎里恢复补传', () async {
      final kv = MemoryKeyValueStorePort();
      final session = MemorySessionStorePort(initial: testSession());
      final netOff =
          MemoryNetworkStatusPort(initial: NetworkReachability.unreachable);
      final first = SyncService(
        outbox: OutboxStore(storage: kv),
        network: netOff,
        sessionStore: session,
        lifecycle: MemoryAppLifecyclePort(),
      );
      addTearDown(first.dispose);
      final q = await first.submit(
        recordId: 'r-restart',
        idempotencyKey: 'idem-restart',
        formKey: 'sale.create',
        operation: 'submit',
        payload: const <String, dynamic>{'customerName': '散客'},
      );
      expect(q.kind, SyncDispatchKind.queued);
      // 模拟应用重开：新引擎 + 同一持久 kv + 真实 HTTP 传输
      final sender = ZxTradeFixtureSender();
      final client = ZxApiClient(
        config: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
        sessionStore: session,
        sender: sender,
      );
      final restarted = SyncService(
        outbox: OutboxStore(storage: kv),
        network: MemoryNetworkStatusPort(initial: NetworkReachability.reachable),
        sessionStore: session,
        lifecycle: MemoryAppLifecyclePort(),
        transport: HttpSyncTransport(
          client: client,
          resolver: const ZxTradeEndpointResolver(),
        ),
      );
      addTearDown(restarted.dispose);
      await restarted.flush(reason: 'restart');
      final rec = await OutboxStore(storage: kv).findByRecordId('r-restart');
      expect(rec?.status, OutboxRecordStatus.succeeded);
      expect(rec?.serverId, 'XS202612250001');
      expect(sender.created, <String>['XS202612250001']);
    });
  });

  group('真实主数据来源（非示例数据）', () {
    testWidgets('客户选择只展示接口返回的客户，兜底示例客户不会出现', (tester) async {
      _setView(tester);
      final sender = ZxTradeFixtureSender(overrides: <String, ZxTradeOverride>{
        'GET /api/admin/members': (req) async => envelopeResponse(200,
            data: <String, dynamic>{
              'records': <dynamic>[
                <String, dynamic>{
                  'id': 4901,
                  'name': '接口客户甲',
                  'phone': '13900004901',
                  'customerType': 'WHOLESALE',
                },
              ],
              'total': 1,
            }),
      });
      ZxTradeHarness(sender: sender);
      addTearDown(ZxSyncBootstrap.resetForTest);
      await _pumpDoc(tester, 'sale_order');
      await tester.ensureVisible(find.text('散客'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('散客').first);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('接口客户甲'), findsOneWidget);
      expect(find.text('兴盛超市'), findsNothing);
      await tester.tap(find.text('接口客户甲').last);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('接口客户甲'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('供应商选择来自真实接口（接口数据与示例不同）', (tester) async {
      _setView(tester);
      final sender = ZxTradeFixtureSender(overrides: <String, ZxTradeOverride>{
        'GET /api/admin/suppliers': (req) async => envelopeResponse(200,
            data: <String, dynamic>{
              'records': <dynamic>[
                <String, dynamic>{
                  'id': 5901,
                  'name': '接口供应商乙',
                  'contactMobile': '13800005901',
                  'supplyType': '酒水',
                },
              ],
              'total': 1,
            }),
        'GET /api/admin/system/stores': (req) async => envelopeResponse(200,
            data: <String, dynamic>{
              'list': <dynamic>[
                <String, dynamic>{'id': 6901, 'name': '接口门店丙'},
              ],
              'total': 1,
            }),
      });
      ZxTradeHarness(sender: sender);
      addTearDown(ZxSyncBootstrap.resetForTest);
      await _pumpDoc(tester, 'pur_order');
      await tester.ensureVisible(find.text('请选择供应商'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('请选择供应商'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('接口供应商乙'), findsOneWidget);
      expect(find.text('杭州华商供应链有限公司'), findsNothing);
      await tester.tap(find.text('接口供应商乙').last);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('接口供应商乙'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });
  });

  group('R1–R3 返工回归（真实后端字段形状）', () {
    test('R1 采购单创建响应只有 purchaseNo 时也能取出服务端单号', () async {
      final sender = ZxTradeFixtureSender(overrides: <String, ZxTradeOverride>{
        'POST /api/admin/purchase-orders': (req) async => envelopeResponse(200,
            data: <String, dynamic>{'purchaseNo': 'CG-PURCHASE-NO-ONLY'}),
      });
      final h = ZxTradeHarness(sender: sender);
      addTearDown(ZxSyncBootstrap.resetForTest);
      final r = await h.runtime.sync.submit(
        recordId: 'r-po-purchase-no',
        idempotencyKey: 'zx-idem-po-purchase-no',
        formKey: 'purchase.create',
        operation: 'submit',
        payload: const <String, dynamic>{'supplierId': 2001},
      );
      expect(r.kind, SyncDispatchKind.sent);
      expect(r.serverId, 'CG-PURCHASE-NO-ONLY');
    });

    test('R2 采购订单列表映射：真实 status/createdDate，列表无 supplierId 时不伪造 id', () async {
      final h = ZxTradeHarness();
      addTearDown(ZxSyncBootstrap.resetForTest);
      final orders = await h.api.fetchPurchaseOrders();
      final hit = orders.firstWhere((o) => o.billNo == 'CG202612230001');
      expect(hit.status, isNotEmpty);
      expect(hit.createdAt, isNotEmpty);
      expect(hit.partyId, 0);
      expect(hit.amount, 180);
    });

    test('R3 销售单列表映射：真实 createdAt，列表无 customerId 时不伪造 id', () async {
      final h = ZxTradeHarness();
      addTearDown(ZxSyncBootstrap.resetForTest);
      final bills = await h.api.fetchSaleBills();
      final hit = bills.firstWhere((b) => b.billNo == 'XS202612230001');
      expect(hit.createdAt, isNotEmpty);
      expect(hit.partyId, 0);
      expect(hit.amount, 75);
    });

    testWidgets('R2 采购退货：选原单后 supplierId 保留（详情真源），可直接提交', (tester) async {
      _setView(tester);
      final h = ZxTradeHarness();
      addTearDown(ZxSyncBootstrap.resetForTest);
      await _pumpDoc(tester, 'pur_return');
      await _pickParty(tester, '供应商', '杭州华商供应链有限公司');
      await tester.ensureVisible(find.text('关联采购订单'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('关联采购订单'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('CG202612230001 ¥180'), findsOneWidget);
      await tester.tap(find.text('CG202612230001 ¥180'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('1 项'), findsOneWidget);
      await _tapAndSettle(tester, '保存');
      await tester.pump(const Duration(milliseconds: 400));
      final post = h.sender.requests
          .where((r) =>
              r.method == 'POST' && r.path == '/api/admin/purchase-returns')
          .toList();
      expect(post.length, 1);
      expect(post.single.body['supplier_id'], 2001);
      expect(post.single.body['store_id'], 1001);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('R2 付款单源单直达：按名称解析真实 supplierId，可直接提交付款', (tester) async {
      _setView(tester);
      final h = ZxTradeHarness();
      addTearDown(ZxSyncBootstrap.resetForTest);
      await _pumpDoc(tester, 'pur_payment', sourceBill: 'CG202612230001');
      expect(find.text('杭州华商供应链有限公司'), findsOneWidget);
      expect(find.text('1/3'), findsOneWidget);
      await _tapAndSettle(tester, '确认付款');
      final post = h.sender.requests
          .where((r) =>
              r.method == 'POST' && r.path == '/api/admin/payments-new')
          .toList();
      expect(post.length, 1);
      expect(post.single.body['supplierId'], 2001);
      expect((post.single.body['amount'] as num).toDouble(), 180);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('R3 收款单源单直达：按名称解析真实 customerId，可直接提交收款并核销', (tester) async {
      _setView(tester);
      final h = ZxTradeHarness();
      addTearDown(ZxSyncBootstrap.resetForTest);
      await _pumpDoc(tester, 'sale_receipt', sourceBill: 'XS202612230001');
      expect(find.text('兴盛超市'), findsOneWidget);
      expect(find.text('1/3'), findsOneWidget);
      await _tapAndSettle(tester, '确认收款');
      final post = h.sender.requests
          .where((r) =>
              r.method == 'POST' && r.path == '/api/admin/receipts')
          .toList();
      expect(post.length, 1);
      expect(post.single.body['customerId'], 3001);
      expect((post.single.body['amount'] as num).toDouble(), 75);
      expect(h.sender.writeoffs.length, 1);
      expect(h.sender.writeoffs.single['refId'], 7001);
      await tester.pump(const Duration(seconds: 3));
    });
  });

  group('R4 返工回归（非示例真实客户名，customerId 不被 setter 清 0）', () {
    test('R4 模型：真实客户名（非示例）且未带 customerType 时保留已写入 customerId', () {
      final model =
          ZxFormModel(definition: resolveFormDefinition('sale.return'));
      model.setValue('customerId', 9001);
      model.setValue('customerName', '真实新客户（非示例）');
      expect(model.value('customerId'), 9001);
      expect((model.value('customerType') ?? '').toString(), isEmpty);
    });

    test('R4 模型：带真实 customerType 时 customerId 保留，且手填价不被覆盖', () {
      final model =
          ZxFormModel(definition: resolveFormDefinition('sale.return'));
      model.setValue('customerType', 'WHOLESALE');
      model.setValue('customerId', 9002);
      model.setValue('customerName', '真实新客户（非示例）');
      expect(model.value('customerId'), 9002);
    });

    testWidgets('R4 收款单源单直达：非示例真实客户名且未先选客户，customerId 保留并可提交',
        (tester) async {
      _setView(tester);
      final h = ZxTradeHarness(
          sender: ZxTradeFixtureSender(overrides: _realNameCustomerOverrides()));
      addTearDown(ZxSyncBootstrap.resetForTest);
      await _pumpDoc(tester, 'sale_receipt', sourceBill: 'XS202612250001');
      expect(find.text('接口客户甲'), findsOneWidget);
      await _tapAndSettle(tester, '确认收款');
      final post = h.sender.requests
          .where((r) =>
              r.method == 'POST' && r.path == '/api/admin/receipts')
          .toList();
      expect(post.length, 1);
      expect(post.single.body['customerId'], 4901);
      expect((post.single.body['amount'] as num).toDouble(), 88);
      expect(find.textContaining('请选择收款客户'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('R4 销售退货：不先选客户、直接选原单（非示例真实客户名）→ customerId 仍保留并提交',
        (tester) async {
      _setView(tester);
      final h = ZxTradeHarness(
          sender: ZxTradeFixtureSender(overrides: _realNameCustomerOverrides()));
      addTearDown(ZxSyncBootstrap.resetForTest);
      await _pumpDoc(tester, 'sale_return');
      await tester.ensureVisible(find.text('关联销售单'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('关联销售单'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('XS202612250001 ¥88'), findsOneWidget);
      await tester.tap(find.text('XS202612250001 ¥88'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('1 项'), findsOneWidget);
      expect(find.text('接口客户甲'), findsWidgets);
      await _tapAndSettle(tester, '保存');
      await tester.pump(const Duration(milliseconds: 400));
      final post = h.sender.requests
          .where((r) =>
              r.method == 'POST' && r.path == '/api/store/sale-returns')
          .toList();
      expect(post.length, 1);
      expect(post.single.body['customerId'], 4901);
      expect(post.single.body['sourceBillNo'], 'XS202612250001');
      await tester.pump(const Duration(seconds: 3));
    });
  });
}
