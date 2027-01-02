/// 原生「收付款开单」页面级对齐测试（H5 `pages/sales/settlement.vue` +
/// `create-sale.vue` 的 sale_receipt / pur_payment 分支）。
///
/// 已按业主裁定修正 H5 逻辑错误：移除「关联销售单 / 关联采购订单」行，
/// 选择客户/供应商后拉取其名下全部应收/应付款进入「关联单据」并展示商品明细。

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/render/zx_doc_page.dart';
import 'package:zxform_engine/src/render/zx_form_primitives.dart';
import 'package:zxform_engine/src/render/zx_h5_svg_assets.dart';
import 'package:zxform_engine/src/render/zx_h5_svg_icon.dart';
import 'package:zxform_engine/src/render/zx_products_page.dart';
import 'package:zxform_engine/src/form/doc_flow_stage_store.dart';
import 'package:zxform_engine/src/foundation/pay_qr_store.dart';
import 'package:zxform_engine/src/sync/sync_service.dart';

import 'support/zx_trade_fixture.dart';
import 'support/zx_test_support.dart';

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpSettlement(
  WidgetTester tester, {
  String docKey = 'sale_receipt',
  String? sourceBill,
  bool sourceCashier = false,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: ZxDocPage(
      docKey: docKey,
      sourceBill: sourceBill,
      sourceCashier: sourceCashier,
    ),
  ));
  await tester.pump(const Duration(milliseconds: 700));
}

Future<void> _pickParty(WidgetTester tester, String label, String party) async {
  await tester.ensureVisible(find.text(label));
  await tester.pump(const Duration(milliseconds: 150));
  await tester.tap(find.text(label));
  await tester.pump(const Duration(milliseconds: 260));
  await tester.ensureVisible(find.text(party).last);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(find.text(party).last);
  await tester.pumpAndSettle();
}

Finder _editableOf(Key key) =>
    find.descendant(of: find.byKey(key), matching: find.byType(EditableText));

void main() {
  setUp(() {
    zxDocFlowStages.clear();
    ZxTradeHarness();
  });
  tearDown(() {
    ZxSyncBootstrap.resetForTest();
  });

  group('收付款开单页面级对齐（H5 pages/sales/settlement）', () {
    testWidgets('收银台：线下零售开单复用标准商品选择页', (tester) async {
      _setView(tester);
      await _pumpSettlement(tester);

      // 收付款需同时提供收银台与付款单入口，不再只剩收款。
      expect(find.text('收银台'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('settlement-tab-sale_receipt')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('settlement-tab-pur_payment')),
          findsOneWidget);
      expect(find.text('付款单'), findsOneWidget);
      // 共享壳层：门店卡 + 客户/收款日期两行卡，主页面没有收款方式
      expect(find.text('当前门店'), findsOneWidget);
      expect(find.text('默认门店'), findsOneWidget);
      expect(find.text('关联销售单'), findsNothing);
      expect(find.text('关联采购订单'), findsNothing);
      expect(find.text('收银中'), findsOneWidget);
      expect(find.text('散客'), findsOneWidget);
      expect(find.text('收款方式'), findsNothing);
      expect(find.text('销售单号'), findsNothing);
      expect(find.text('收款日期'), findsOneWidget);
      final settlementIcons = tester
          .widgetList<ZxH5SvgIcon>(find.byType(ZxH5SvgIcon))
          .map((icon) => icon.asset)
          .toList();
      expect(
        settlementIcons,
        containsAll(<String>[
          'assets/h5/icons/ic/users-blue.svg',
          'assets/h5/icons/ic/calendar-blue.svg',
        ]),
      );
      for (final asset in settlementIcons) {
        expect(zxH5SvgAssets.containsKey(asset), isTrue, reason: asset);
      }
      // 商品明细走既有标准商品选择页，不再出现旧核销空态。
      expect(find.text('商品明细'), findsOneWidget);
      expect(find.text('0 种'), findsOneWidget);
      expect(find.text('添加商品'), findsOneWidget);
      expect(find.text('扫码'), findsOneWidget);
      expect(find.text('关联单据'), findsNothing);
      // 原稿“收款信息”卡：商品总额 / 优惠金额 / 抹零 / 实收金额 / 应收金额
      expect(find.text('收款金额'), findsNothing);
      expect(find.text('金额汇总'), findsNothing);
      expect(find.text('收款信息'), findsOneWidget);
      expect(find.text('商品总额'), findsOneWidget);
      expect(find.text('优惠金额'), findsOneWidget);
      expect(find.text('抹零'), findsOneWidget);
      expect(find.text('不抹'), findsOneWidget);
      expect(find.text('抹分'), findsOneWidget);
      expect(find.text('抹角'), findsOneWidget);
      expect(find.text('抹角分'), findsOneWidget);
      expect(find.text('实收金额'), findsOneWidget);
      expect(
          find.byKey(const ValueKey('cashier-discount-input')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('cashier-received-input')), findsOneWidget);
      expect(find.text('应收金额'), findsOneWidget);
      expect(find.text('¥0.00'), findsWidgets);
      expect(find.text('-¥0.00'), findsWidgets);
      expect(find.text('0.00'), findsOneWidget); // 实收金额占位
      // 收银台底栏按业主确认的全局流程样式：收款（主按钮）/ 打印 / 分享（最右）
      expect(find.text('收款 ¥0.00'), findsOneWidget);
      expect(find.text('打印'), findsOneWidget);
      expect(find.text('分享'), findsOneWidget);
      expect(find.text('挂单'), findsNothing);
      expect(
        tester.getCenter(find.text('收款 ¥0.00')).dx,
        lessThan(tester.getCenter(find.text('打印')).dx),
      );
      expect(
        tester.getCenter(find.text('打印')).dx,
        lessThan(tester.getCenter(find.text('分享')).dx),
      );
      expect(find.text('保存'), findsNothing);
      expect(find.text('确认收款'), findsNothing);
      expect(find.text('备注'), findsOneWidget);

      await tester.ensureVisible(find.text('添加商品'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('添加商品'));
      await tester.pumpAndSettle();
      expect(find.text('选择商品'), findsOneWidget);
      expect(find.byType(ZxProductsPage), findsOneWidget);
      expect(find.byKey(const ValueKey('products-search-bar')), findsOneWidget);
      expect(find.byKey(const ValueKey('products-list')), findsOneWidget);
      expect(find.text('选好了'), findsOneWidget);
      expect(find.text('建议核价'), findsNothing);
    });

    testWidgets('收银台：切换客户自动带出该客户未结款单据，散客清空', (tester) async {
      _setView(tester);
      await _pumpSettlement(tester);

      expect(find.text('未结款单据'), findsNothing);
      await _pickParty(tester, '客户', '张先生');
      expect(find.text('未结款单据'), findsOneWidget);
      expect(find.text('1 笔'), findsOneWidget);
      expect(find.text('销售单 XS202612230003'), findsOneWidget);
      expect(find.text('未结清'), findsOneWidget);
      expect(find.text('可口可乐 330ml×24'), findsWidgets);
      expect(find.text('核销关联单据'), findsNothing);
      expect(find.text('暂无可核销单据'), findsNothing);
      expect(
        find.byKey(const ValueKey('cashier-pending-XS202612230003')),
        findsOneWidget,
      );
      // 已驳回单据不能作为未结款单据带出。
      expect(find.text('销售单 XS202612210010'), findsNothing);

      await _pickParty(tester, '客户', '散客');
      expect(find.text('未结款单据'), findsNothing);
    });

    testWidgets('收银台：真实销售单列表无 customerId 时按客户名带出未结款单据', (tester) async {
      _setView(tester);
      final sender = ZxTradeFixtureSender(overrides: {
        'GET /api/admin/sale-bills': (_) async => envelopeResponse(200, data: {
              'records': [
                {
                  'billNo': 'XS-MISMATCH-0001',
                  'customerName': '张先生',
                  'receivableAmount': 88,
                  'receivedAmount': 0,
                  'unreceivedAmount': 88,
                  'businessStatus': 'CREATED',
                  'collectionStatus': 'UNPAID',
                },
              ],
              'total': 1,
            }),
        'GET /api/admin/receivables': (_) async => envelopeResponse(200, data: {
              'records': <dynamic>[],
              'total': 0,
            }),
      });
      final h = ZxTradeHarness(sender: sender);
      addTearDown(() => ZxTradeHarness.disposeHarness(h));
      await _pumpSettlement(tester);

      // 真实 GET /api/admin/sale-bills 列表不含 customerId，只能按客户名匹配；
      // 未结款金额取服务端 unreceivedAmount，而不是销售单总额。
      await _pickParty(tester, '客户', '张先生');
      expect(find.text('未结款单据'), findsOneWidget);
      expect(find.text('1 笔'), findsOneWidget);
      expect(find.text('销售单 XS-MISMATCH-0001'), findsOneWidget);
      expect(find.text('¥88.00'), findsOneWidget);
    });

    testWidgets('收银台：标准选品回填后建销售单并对同一单完成线下收款', (tester) async {
      _setView(tester);
      final h = ZxTradeHarness();
      addTearDown(ZxSyncBootstrap.resetForTest);
      await ZxPayQrStore.write(<String, String>{
        'wechat':
            'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      });
      await _pumpSettlement(tester);

      // 标准商品选择页（ZxProductsPage selectionMode）回填
      await tester.ensureVisible(find.text('添加商品'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('添加商品'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('可口可乐 330ml×24').last);
      await tester.pump();
      await tester.tap(find.text('选好了'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('可口可乐 330ml×24'), findsWidgets);
      expect(find.text('1 种'), findsOneWidget);
      expect(find.text('收款 ¥3.00'), findsOneWidget);
      // 原稿收款信息：优惠 + 抹分实时重算应收金额和底栏按钮。
      await tester.enterText(
        _editableOf(const ValueKey('cashier-discount-input')),
        '0.05',
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('收款 ¥2.95'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cashier-round-fen')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('收款 ¥2.90'), findsOneWidget);

      // 点底栏“收款”进入收款确认弹窗，主页面不再有收款方式输入行。
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.tap(find.text('收款 ¥2.90'));
      await tester.pump(const Duration(milliseconds: 350));
      // 默认直接展示微信收款二维码（码在上方），不显示收款详情与“固定个人收款码”。
      expect(find.text('收款二维码'), findsOneWidget);
      expect(
          find.byKey(const ValueKey('cashier-method-WECHAT')), findsOneWidget);
      expect(find.byKey(const ValueKey('cashier-method-CASH')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('cashier-method-ALIPAY')), findsOneWidget);
      expect(find.byKey(const ValueKey('cashier-method-BANK_TRANSFER')),
          findsOneWidget);
      expect(
          find.byKey(const ValueKey('cashier-method-CREDIT')), findsOneWidget);
      expect(find.byKey(const ValueKey('cashier-payment-qr')), findsOneWidget);
      final amountText =
          tester.widget<Text>(find.byKey(const ValueKey('cashier-qr-amount')));
      expect(amountText.data, '¥2.90');
      expect(find.textContaining('微信支付收款码'), findsOneWidget);
      expect(find.text('固定个人收款码'), findsNothing);
      expect(find.byKey(const ValueKey('cashier-detail-view')), findsNothing);
      expect(find.text('去上传收款码 ›'), findsNothing);
      await tester
          .ensureVisible(find.byKey(const ValueKey('cashier-method-CASH')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('cashier-method-CASH')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('收款确认'), findsOneWidget);
      expect(find.byKey(const ValueKey('cashier-detail-view')), findsOneWidget);
      expect(find.byKey(const ValueKey('cashier-dialog-received')),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cashier-confirm-pay')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      final creates = h.sender.requests
          .where((r) => r.method == 'POST' && r.path == '/api/store/sale-bills')
          .toList();
      expect(creates.length, 1);
      expect(creates.single.body['fulfillmentType'], 'PICKUP');
      expect(creates.single.body['customerName'], '散客');
      expect(creates.single.body['saleType'], 'CASH');
      expect((creates.single.body['discountAmount'] as num).toDouble(), 0.05);
      expect((creates.single.body['roundingAmount'] as num).toDouble(), 0.05);
      final billNo = h.sender.created.last;
      final payments = h.sender.requests
          .where((r) =>
              r.method == 'POST' &&
              r.path ==
                  '/api/store/sale-bills/${Uri.encodeComponent(billNo)}/offline-payment')
          .toList();
      expect(payments.length, 1);
      expect(payments.single.body['paymentMethod'], 'CASH');
      expect((payments.single.body['amount'] as num).toDouble(), 2.9);
      expect(
        h.sender.requests
            .any((r) => r.method == 'POST' && r.path == '/api/admin/receipts'),
        isFalse,
      );
      expect(find.text('已收款'), findsOneWidget);
      expect(find.text('下一单'), findsOneWidget);
      expect(find.text('打印小票'), findsOneWidget);
      expect(find.text('分享'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('付款单：字段/金额标签/预付款抵扣/供应商联动全部应付', (tester) async {
      _setView(tester);
      await _pumpSettlement(tester, docKey: 'pur_payment');

      expect(find.text('付款单'), findsNWidgets(2));
      expect(find.text('关联采购订单'), findsNothing);
      expect(find.text('销售单'), findsNothing);
      expect(find.text('供应商'), findsOneWidget);
      expect(find.text('请选择供应商'), findsOneWidget);
      expect(find.text('付款方式'), findsOneWidget);
      expect(find.text('付款日期'), findsOneWidget);
      // 付款金额标签修正（不得再出现收款金额）
      expect(find.text('付款金额'), findsOneWidget);
      expect(find.text('收款金额'), findsNothing);
      // 核销空态纯立方体图标 + 预付款抵扣行 + 汇总字段
      expect(find.text('关联单据'), findsOneWidget);
      expect(find.text('0/0'), findsOneWidget);
      expect(find.text('选择供应商后显示未结款单据与商品明细'), findsOneWidget);
      expect(find.byType(ZxEsBoxIcon), findsOneWidget);
      expect(find.byIcon(Icons.inventory_2_outlined), findsNothing);
      expect(find.text('预付款抵扣'), findsNWidgets(2)); // 行内 + 汇总
      expect(find.text('待核销总额'), findsOneWidget);
      expect(find.text('本次核销'), findsOneWidget);
      expect(find.text('实付金额'), findsOneWidget);
      expect(find.text('实收金额'), findsNothing);
      expect(find.text('保存'), findsOneWidget);
      expect(find.text('确认付款'), findsOneWidget);
      expect(find.text('分享'), findsOneWidget);

      // 选择供应商 → 该供应商名下 3 张真实应付采购订单进入待核销（草稿过滤）
      await _pickParty(tester, '请选择供应商', '杭州华商供应链有限公司');
      expect(find.text('杭州华商供应链有限公司'), findsOneWidget);
      expect(find.text('0/3'), findsOneWidget);
      expect(find.text('采购订单 CG202612230001'), findsOneWidget);
      expect(find.text('采购订单 CG202612220003'), findsOneWidget);
      expect(find.text('采购订单 CG202612200007'), findsOneWidget);
      expect(find.text('采购订单 CG202612210005'), findsNothing); // 草稿
      expect(find.text('销售单'), findsNothing);
      expect(find.text('¥405'), findsOneWidget); // 180+150+75
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsWidgets);
      expect(find.text('核销关联单据'), findsNothing);
      expect(find.text('暂无可核销单据'), findsNothing);

      // 勾选首张 180 → 本次核销 180 / 实付 180
      await tester.ensureVisible(
          find.byKey(const ValueKey('verify-check-CG202612230001')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester
          .tap(find.byKey(const ValueKey('verify-check-CG202612230001')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('1/3'), findsOneWidget);
      expect(find.text('¥180'), findsWidgets);

      // 预付款抵扣 50 → 汇总抵扣 -¥50、实付 130
      await tester
          .ensureVisible(find.byKey(const ValueKey('settlement-prepay-input')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.enterText(
          _editableOf(const ValueKey('settlement-prepay-input')), '50');
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('-¥50'), findsOneWidget);
      expect(find.text('¥130'), findsWidgets);

      // 付款方式行内下拉
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.ensureVisible(find.text('付款方式'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('付款方式'));
      await tester.pump(const Duration(milliseconds: 220));
      await tester.tap(find.byKey(const ValueKey('payment-option-ALIPAY')));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('支付宝'), findsOneWidget);
    });

    testWidgets('收银台与付款单分组均可切换，付款单字段保持完整', (tester) async {
      _setView(tester);
      await _pumpSettlement(tester);

      expect(find.text('收银台'), findsNWidgets(2));
      expect(find.text('散客'), findsOneWidget);
      expect(find.byKey(const ValueKey('settlement-tab-pur_payment')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('settlement-tab-sale_receipt')),
          findsOneWidget);

      await tester
          .tap(find.byKey(const ValueKey('settlement-tab-pur_payment')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('settlement-tab-pur_payment')),
          findsOneWidget);
      expect(find.text('付款单'), findsNWidgets(2));
      expect(find.text('供应商'), findsOneWidget);
      expect(find.text('请选择供应商'), findsOneWidget);
      expect(find.text('付款金额'), findsOneWidget);
      expect(find.text('0/0'), findsOneWidget);
      expect(find.text('散客'), findsNothing);
      expect(find.text('添加商品'), findsNothing);

      await tester
          .tap(find.byKey(const ValueKey('settlement-tab-sale_receipt')));
      await tester.pumpAndSettle();
      expect(find.text('收银台'), findsNWidgets(2));
      expect(find.text('散客'), findsOneWidget);
      expect(find.text('添加商品'), findsOneWidget);
    });

    testWidgets('核销清单过滤已付款/已完成/已作废/已取消/已驳回/草稿状态', (tester) async {
      _setView(tester);
      // source 路由为收款核销模式；无匹配源单时仍可按客户加载全部应收。
      await _pumpSettlement(tester, sourceBill: 'XS-NO-MATCH');

      // 张先生：仅 PARTIAL 销售单可核销，REJECTED 已驳回被过滤
      await _pickParty(tester, '请选择客户', '张先生');
      expect(find.text('0/1'), findsOneWidget);
      expect(find.text('销售单 XS202612230003'), findsOneWidget);
      expect(find.text('销售单 XS202612210010'), findsNothing); // REJECTED

      // 便民小店：PAID 已付款 002 排除，CONFIRMED 006/012 保留
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.ensureVisible(find.text('收款客户'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('收款客户'));
      await tester.pump(const Duration(milliseconds: 260));
      await tester.tap(find.text('便民小店').last);
      await tester.pumpAndSettle();
      expect(find.text('0/2'), findsOneWidget);
      expect(find.text('销售单 XS202612230002'), findsNothing); // PAID
      expect(find.text('销售单 XS202612220006'), findsOneWidget);
      expect(find.text('销售单 XS202612200012'), findsOneWidget);

      // 付款单：杭州华商仅 PENDING/PARTIAL/CONFIRMED 保留（DRAFT 005 排除）
      await _pumpSettlement(tester, docKey: 'pur_payment');
      await _pickParty(tester, '请选择供应商', '杭州华商供应链有限公司');
      expect(find.text('0/3'), findsOneWidget);
      expect(find.text('采购订单 CG202612210005'), findsNothing); // DRAFT

      // 义乌百汇：COMPLETED/CANCELLED/VOIDED 全部排除，仅 APPROVED 0002 保留
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.ensureVisible(find.text('供应商'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('供应商'));
      await tester.pump(const Duration(milliseconds: 260));
      await tester.tap(find.text('义乌百汇商贸有限公司').last);
      await tester.pumpAndSettle();
      expect(find.text('0/1'), findsOneWidget);
      expect(find.text('采购订单 CG202612230002'), findsOneWidget);
      expect(find.text('采购订单 CG202612220004'), findsNothing); // COMPLETED
      expect(find.text('采购订单 CG202612210006'), findsNothing); // CANCELLED
      expect(find.text('采购订单 CG202612190008'), findsNothing); // VOIDED
    });

    testWidgets('source 路由：自动带出往来单位与源单核销，并显示对应流转条', (tester) async {
      _setView(tester);
      await _pumpSettlement(tester,
          docKey: 'sale_receipt', sourceBill: 'XS202612230001');
      // 源单流向：销售四步流转条，不显示分组 tabs
      expect(find.text('业务员'), findsOneWidget);
      expect(find.text('仓管员'), findsOneWidget);
      expect(find.text('配送员'), findsOneWidget);
      expect(find.text('财务'), findsOneWidget);
      expect(find.byKey(const ValueKey('settlement-tab-sale_receipt')),
          findsNothing);
      expect(find.text('兴盛超市'), findsOneWidget);
      expect(find.text('1/3'), findsOneWidget);
      expect(find.text('销售单 XS202612230001'), findsOneWidget);
      expect(
          tester
              .widget<EditableText>(
                  _editableOf(const ValueKey('settlement-amount-input')))
              .controller
              .text,
          '75');

      await tester.pumpWidget(MaterialApp(
        home: ZxDocPage(docKey: 'pur_payment', sourceBill: 'CG202612230001'),
      ));
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.text('采购员'), findsOneWidget);
      expect(find.text('验收'), findsOneWidget);
      expect(find.text('入库'), findsOneWidget);
      expect(find.text('付款'), findsOneWidget);
      expect(find.byKey(const ValueKey('settlement-tab-pur_payment')),
          findsNothing);
      expect(find.text('杭州华商供应链有限公司'), findsOneWidget);
      expect(find.text('1/3'), findsOneWidget);
      expect(find.text('采购订单 CG202612230001'), findsOneWidget);
      expect(find.text('付款金额'), findsOneWidget);
    });

    testWidgets('收银台路由：销售源单收款进入统一收银台而非旧收款单表单', (tester) async {
      _setView(tester);
      final h = ZxTradeHarness();
      const billNo = 'XS202612250001';
      h.sender.saleBillStates[billNo] = <String, dynamic>{
        'billNo': billNo,
        'storeId': 1001,
        'customerId': 3001,
        'customerName': '兴盛超市',
        'businessStatus': 'CREATED',
        'collectionStatus': 'UNPAID',
        'fulfillmentStatus': 'COLLECTION_PENDING',
        'goodsAmount': 75,
        'discountAmount': 0,
        'roundingAmount': 0,
        'receivableAmount': 75,
        'receivedAmount': 0,
        'unreceivedAmount': 75,
        'items': <dynamic>[
          <String, dynamic>{
            'skuId': 10001,
            'skuName': '飞天茅台 53度 2026年 原箱',
            'inputUnit': '瓶',
            'inputQty': 1,
            'unitPrice': 75,
            'mainUnit': '瓶',
            'mainFactor': 1,
            'quantity': 1,
            'subtotalAmount': 75,
          },
        ],
      };

      await _pumpSettlement(
        tester,
        sourceBill: billNo,
        sourceCashier: true,
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('收银台'), findsOneWidget);
      expect(find.textContaining('收款 ¥'), findsOneWidget);
      expect(find.text('分享'), findsOneWidget);
      expect(find.text('打印'), findsOneWidget);
      // 流程流转进入收银台只针对当前源单，不展示同客户其他未结款单据卡片。
      expect(find.text('未结款单据'), findsNothing);
      expect(
        find.byKey(const ValueKey('cashier-pending-XS202612230004')),
        findsNothing,
      );
      expect(
        tester.getCenter(find.textContaining('收款 ¥')).dx,
        lessThan(tester.getCenter(find.text('打印')).dx),
      );
      expect(
        tester.getCenter(find.text('打印')).dx,
        lessThan(tester.getCenter(find.text('分享')).dx),
      );
      expect(find.text('确认收款'), findsNothing);
      expect(find.text('收款方式'), findsNothing);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsWidgets);
      expect(find.textContaining('兴盛超市'), findsWidgets);
      expect(
        h.sender.requests.any((r) =>
            r.method == 'POST' &&
            r.path == '/api/store/sale-bills/$billNo/offline-payment'),
        isFalse,
      );
    });

    test('收银台路由口径：带源单的销售收款统一进入收银台', () {
      expect(
        zxShouldOpenCashierFromRoute(
          doc: 'sale_receipt',
          source: 'XS202612250001',
          cashier: null,
        ),
        isTrue,
      );
      expect(
        zxShouldOpenCashierFromRoute(
          doc: null,
          source: 'XS202612250001',
          cashier: null,
        ),
        isTrue,
      );
      expect(
        zxShouldOpenCashierFromRoute(
          doc: 'sale_receipt',
          source: '',
          cashier: '1',
        ),
        isTrue,
      );
      expect(
        zxShouldOpenCashierFromRoute(
          doc: 'sale_receipt',
          source: '',
          cashier: null,
        ),
        isFalse,
      );
      expect(
        zxShouldOpenCashierFromRoute(
          doc: 'pur_payment',
          source: 'CG202612250001',
          cashier: null,
        ),
        isFalse,
      );
    });
  });
}
