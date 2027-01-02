/// 只读订单/单据详情真实接线页面级测试。
///
/// 覆盖：销售单/采购单/收付款/退货/销售订单真实读取与只读字段、
/// 404、空单号、401 清会话+回登录页、403/5xx/超时不误清会话并可重试。

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_auth_service.dart';
import 'package:zxform_engine/src/api/zx_order_api.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/render/zx_doc_page.dart';
import 'package:zxform_engine/src/render/zx_order_detail_page.dart';

import 'support/zx_order_fixture.dart';
import 'support/zx_test_support.dart';

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

class _DetailEnv {
  _DetailEnv(
      {Map<String,
              Future<ZxHttpExchangeResponse> Function(ZxHttpExchangeRequest)>?
          overrides})
      : sender = ZxOrderFixtureSender(overrides: overrides) {
    store = MemorySessionStorePort(initial: testSession());
    client = ZxApiClient(
      config: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
      sessionStore: store,
      sender: sender,
    );
    api = ZxOrderApi(client: client);
    auth = ZxAuthService(api: client, sessionStore: store);
  }

  final ZxOrderFixtureSender sender;
  late final MemorySessionStorePort store;
  late final ZxApiClient client;
  late final ZxOrderApi api;
  late final ZxAuthService auth;
}

Future<void> _pumpDoc(
  WidgetTester tester,
  _DetailEnv env, {
  required String docKey,
  required String billNo,
  VoidCallback? onSessionExpired,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: ZxDocPage(
      docKey: docKey,
      detailMode: true,
      billNo: billNo,
      api: env.api,
      authService: env.auth,
      onSessionExpired: onSessionExpired,
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1200));
  await tester.pumpAndSettle();
}

Future<void> _pumpOrderDetail(
  WidgetTester tester,
  _DetailEnv env, {
  required String orderNo,
  VoidCallback? onSessionExpired,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: ZxOrderDetailPage(
      orderNo: orderNo,
      api: env.api,
      authService: env.auth,
      onSessionExpired: onSessionExpired,
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1200));
  await tester.pumpAndSettle();
}

void main() {
  group('只读详情真实读取', () {
    testWidgets('销售单详情：真实主表/商品行/单位链/金额，复用只读壳层', (tester) async {
      _setView(tester);
      final env = _DetailEnv();
      await _pumpDoc(tester, env,
          docKey: 'sale_ticket', billNo: 'XS202612230001');

      expect(env.sender.seen.last, 'GET /api/store/sale-bills/XS202612230001');
      expect(find.text('销售单详情'), findsOneWidget);
      expect(find.text('兴盛超市'), findsWidgets);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsOneWidget);
      expect(find.text('500ml×6瓶/箱'), findsOneWidget);
      expect(find.text('¥75'), findsWidgets);
      // 真实录入快照：1 箱 = 6 瓶，单价 12.5/瓶 → 金额 75。
      expect(find.text('1'), findsWidgets);
      expect(find.text('箱'), findsWidgets);
      expect(find.text('/瓶'), findsWidgets);
      // 只读态：已保存显示「修改」，无添加商品/扫码按钮。
      expect(find.text('修改'), findsOneWidget);
      expect(find.text('添加商品'), findsNothing);
      expect(find.text('扫码'), findsNothing);
    });

    testWidgets('只读详情：所有底部动作不发写请求、不写本地草稿，仅提示只读', (tester) async {
      _setView(tester);
      final env = _DetailEnv();
      await _pumpDoc(tester, env,
          docKey: 'sale_ticket', billNo: 'XS202612230001');
      final before = env.sender.seen.length;
      expect(before, greaterThan(0));
      expect(env.sender.seen.every((s) => s.startsWith('GET ')), isTrue);

      await tester.tap(find.text('修改'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('当前为只读详情，不支持修改'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));

      await tester.tap(find.text('完成开单'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('当前为只读详情，不支持修改'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));

      expect(env.sender.seen.length, before);
      expect(env.sender.seen.every((s) => s.startsWith('GET ')), isTrue);
      expect(find.text('销售单详情'), findsOneWidget);
      expect(find.byType(ZxDocPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('收款单详情：按来源销售单完整展示商品明细', (tester) async {
      _setView(tester);
      final env = _DetailEnv();
      await _pumpDoc(tester, env,
          docKey: 'sale_receipt', billNo: 'SK202612230001');
      expect(
          env.sender.seen, contains('GET /api/admin/receipts/SK202612230001'));
      expect(env.sender.seen,
          contains('GET /api/store/sale-bills/XS202612230001'));
      expect(find.text('收款单详情'), findsOneWidget);
      expect(find.text('兴盛超市'), findsWidgets);
      expect(find.text('现金'), findsWidgets);
      expect(find.text('¥75'), findsWidgets);
      expect(find.text('商品明细'), findsOneWidget);
      expect(find.text('来源单据 XS202612230001'), findsOneWidget);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsWidgets);
      expect(find.text('关联单据'), findsNothing);
      expect(find.text('未结款单据'), findsNothing);
      expect(find.text('核销关联单据'), findsNothing);
      expect(find.text('单据编号'), findsOneWidget);
      expect(find.text('SK202612230001'), findsWidgets);
      expect(find.text('单据状态'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('settlement-detail-status-text')),
        findsOneWidget,
      );
      expect(find.text('订单已完成'), findsWidgets);
      expect(
          find.byKey(const ValueKey('settlement-amount-input')), findsNothing);
      expect(find.byKey(const ValueKey('verify-input-XS202612230001')),
          findsNothing);
      expect(find.text('修改'), findsNothing);
      expect(find.text('完成开单'), findsNothing);
    });

    testWidgets('付款单详情：按来源采购单完整展示商品明细', (tester) async {
      _setView(tester);
      final env = _DetailEnv();
      await _pumpDoc(tester, env,
          docKey: 'pur_payment', billNo: 'FK202612230001');
      expect(env.sender.seen,
          contains('GET /api/admin/payments-new/FK202612230001'));
      expect(env.sender.seen,
          contains('GET /api/admin/purchase-orders/CG202612230001'));
      expect(find.text('付款单详情'), findsOneWidget);
      expect(find.text('杭州华商供应链有限公司'), findsWidgets);
      expect(find.text('现金'), findsWidgets);
      expect(find.text('¥180'), findsWidgets);
      expect(find.text('商品明细'), findsOneWidget);
      expect(find.text('来源单据 CG202612230001'), findsOneWidget);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsWidgets);
      expect(find.text('关联单据'), findsNothing);
      expect(find.text('未结款单据'), findsNothing);
      expect(find.text('核销关联单据'), findsNothing);
      expect(find.text('单据编号'), findsOneWidget);
      expect(find.text('FK202612230001'), findsWidgets);
      expect(find.text('订单已完成'), findsWidgets);
      expect(find.byKey(const ValueKey('settlement-detail-status-bar')),
          findsOneWidget);
      expect(find.text('修改'), findsNothing);
      expect(find.text('完成开单'), findsNothing);
    });

    testWidgets('付款单详情未关来源单时显示商品明细空态并冻结底部状态', (tester) async {
      _setView(tester);
      final env = _DetailEnv(overrides: {
        'GET /api/admin/payments-new/FK202612230001': (req) async =>
            envelopeResponse(200, data: <String, dynamic>{
              'paymentNo': 'FK202612230001',
              'supplierId': 1,
              'supplierName': '杭州华商供应链有限公司',
              'paymentType': 'PURCHASE',
              'amount': 180,
              'paymentMethod': 'CASH',
              'paidDate': '2026-12-23 00:00:00',
              'status': 'CONFIRMED',
              'remark': '货款月结',
              'writeoffs': <Map<String, dynamic>>[],
            }),
      });
      await _pumpDoc(tester, env,
          docKey: 'pur_payment', billNo: 'FK202612230001');

      expect(find.text('付款单详情'), findsOneWidget);
      expect(find.text('FK202612230001'), findsWidgets);
      expect(find.text('杭州华商供应链有限公司'), findsWidgets);
      expect(find.text('现金'), findsWidgets);
      expect(find.text('¥180'), findsWidgets);
      expect(find.text('商品明细'), findsOneWidget);
      expect(find.text('该凭证未关联来源单据，暂无商品明细'), findsOneWidget);
      expect(find.text('关联单据'), findsNothing);
      expect(find.text('未结款单据'), findsNothing);
      expect(find.text('核销关联单据'), findsNothing);
      expect(find.text('货款月结'), findsOneWidget);
      expect(find.byKey(const ValueKey('settlement-remark-readonly')),
          findsOneWidget);
      expect(
        find.byKey(const ValueKey('settlement-detail-status-text')),
        findsOneWidget,
      );
      expect(find.text('订单已完成'), findsWidgets);
      expect(find.text('修改'), findsNothing);
      expect(find.text('完成开单'), findsNothing);
      expect(find.text('分享'), findsNothing);
      expect(env.sender.seen.every((s) => s.startsWith('GET ')), isTrue);
    });

    testWidgets('销售退货详情：客户/关联销售单/退货商品行来自真实接口', (tester) async {
      _setView(tester);
      final env = _DetailEnv();
      await _pumpDoc(tester, env,
          docKey: 'sale_return', billNo: 'XT202612230001');
      expect(
          env.sender.seen.last, 'GET /api/store/sale-returns/XT202612230001');
      expect(find.text('销售退货详情'), findsOneWidget);
      expect(find.text('张先生'), findsWidgets);
      expect(find.text('XS202612220002'), findsWidgets);
      expect(find.text('可口可乐 330ml×24'), findsOneWidget);
      expect(find.text('¥6'), findsWidgets);
    });

    testWidgets('采购退货详情：供应商/关联采购单/退货商品行来自真实接口', (tester) async {
      _setView(tester);
      final env = _DetailEnv();
      await _pumpDoc(tester, env,
          docKey: 'pur_return', billNo: 'CT202612230001');
      expect(env.sender.seen.last,
          'GET /api/admin/purchase-returns/CT202612230001');
      expect(find.text('采购退货详情'), findsOneWidget);
      expect(find.text('杭州华商供应链有限公司'), findsWidgets);
      expect(find.text('CG202612230001'), findsWidgets);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsOneWidget);
      expect(find.text('¥12'), findsWidgets);
    });

    testWidgets('采购单详情：供应商/到货日期/商品行/金额来自真实接口', (tester) async {
      _setView(tester);
      final env = _DetailEnv();
      await _pumpDoc(tester, env,
          docKey: 'pur_order', billNo: 'CG202612230001');
      expect(env.sender.seen.last,
          'GET /api/admin/purchase-orders/CG202612230001');
      expect(find.text('采购开单详情'), findsOneWidget);
      expect(find.text('杭州华商供应链有限公司'), findsWidgets);
      expect(find.text('2026-12-25'), findsWidgets);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsOneWidget);
      expect(find.text('¥180'), findsWidgets);
      expect(find.text('添加商品'), findsNothing);
    });

    testWidgets(
        '销售订单详情（/pages/orders/order-detail）：读取 /api/admin/orders/:orderNo 真实字段',
        (tester) async {
      _setView(tester);
      final env = _DetailEnv();
      await _pumpOrderDetail(tester, env, orderNo: 'ORD202612230001');
      expect(env.sender.seen.last, 'GET /api/admin/orders/ORD202612230001');
      expect(find.text('销售开单详情'), findsOneWidget);
      expect(find.text('待确认 · 已保存'), findsOneWidget);
      expect(find.text('张先生'), findsWidgets);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsOneWidget);
      expect(find.text('农夫山泉 550ml×24'), findsOneWidget);
      expect(find.text('¥25'), findsWidgets);
      expect(find.text('¥2'), findsWidgets);
      expect(find.text('¥27'), findsWidgets);
      expect(find.text('添加商品'), findsNothing);
    });
  });

  group('只读详情错误态与 401 收口', () {
    testWidgets('404：显示单据不存在空态（不伪造详情）', (tester) async {
      _setView(tester);
      final env = _DetailEnv();
      await _pumpDoc(tester, env, docKey: 'sale_ticket', billNo: 'NOPE-001');
      expect(find.text('单据不存在或已失效'), findsOneWidget);
      expect(find.byKey(const ValueKey('order-detail-empty')), findsOneWidget);
      expect(find.text('兴盛超市'), findsNothing);

      await _pumpOrderDetail(tester, env, orderNo: 'NOPE-002');
      expect(find.text('单据不存在或已失效'), findsOneWidget);
    });

    testWidgets('空单号：不发请求，显示缺少单据编号', (tester) async {
      _setView(tester);
      final env = _DetailEnv();
      await _pumpDoc(tester, env, docKey: 'sale_ticket', billNo: '  ');
      expect(find.text('缺少单据编号'), findsOneWidget);
      expect(env.sender.seen, isEmpty);

      await _pumpOrderDetail(tester, env, orderNo: '');
      expect(find.text('缺少单据编号'), findsOneWidget);
      expect(env.sender.seen, isEmpty);
    });

    testWidgets('详情 401：清会话并回调登录页一次性收口', (tester) async {
      _setView(tester);
      var callbacks = 0;
      final env = _DetailEnv(overrides: {
        'GET /api/store/sale-bills/XS202612230001': (_) async =>
            envelopeResponse(401, code: '401', msg: '登录已失效，请重新登录'),
      });
      await _pumpDoc(tester, env,
          docKey: 'sale_ticket',
          billNo: 'XS202612230001',
          onSessionExpired: () => callbacks++);
      expect((await env.store.read()).isSignedIn, isFalse);
      expect(callbacks, 1);
      expect(find.text('登录已失效，请重新登录'), findsWidgets);
      expect(find.byType(ZxDocPage), findsOneWidget);
    });

    testWidgets('销售订单详情 401：清会话并回调登录页', (tester) async {
      _setView(tester);
      var callbacks = 0;
      final env = _DetailEnv(overrides: {
        'GET /api/admin/orders/ORD202612230001': (_) async =>
            envelopeResponse(401, code: '401', msg: '登录已失效，请重新登录'),
      });
      await _pumpOrderDetail(tester, env,
          orderNo: 'ORD202612230001', onSessionExpired: () => callbacks++);
      expect((await env.store.read()).isSignedIn, isFalse);
      expect(callbacks, 1);
    });

    testWidgets('详情 403：显示无权限错误态、不清会话，重试成功', (tester) async {
      _setView(tester);
      var calls = 0;
      late _DetailEnv env;
      env = _DetailEnv(overrides: {
        'GET /api/store/sale-bills/XS202612230001': (req) async {
          calls++;
          if (calls == 1) {
            return envelopeResponse(403, code: '403', msg: '无权限访问');
          }
          return env.sender.respond(req);
        },
      });
      await _pumpDoc(tester, env,
          docKey: 'sale_ticket', billNo: 'XS202612230001');
      expect(find.text('无权限查看该单据'), findsOneWidget);
      expect((await env.store.read()).isSignedIn, isTrue);

      await tester.tap(find.byKey(const ValueKey('order-detail-retry')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pumpAndSettle();
      expect(find.text('销售单详情'), findsOneWidget);
      expect(find.text('兴盛超市'), findsWidgets);
    });

    testWidgets('详情重复 401：清会话与登录页回调只收口一次（去重）', (tester) async {
      _setView(tester);
      var callbacks = 0;
      final env = _DetailEnv(overrides: {
        'GET /api/store/sale-bills/XS202612230001': (_) async =>
            envelopeResponse(401, code: '401', msg: '登录已失效，请重新登录'),
      });
      await _pumpDoc(tester, env,
          docKey: 'sale_ticket',
          billNo: 'XS202612230001',
          onSessionExpired: () => callbacks++);
      expect(callbacks, 1);
      expect((await env.store.read()).isSignedIn, isFalse);
      expect(find.byKey(const ValueKey('order-detail-retry')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('order-detail-retry')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(callbacks, 1);
      expect((await env.store.read()).isSignedIn, isFalse);
      expect(find.text('登录已失效，请重新登录'), findsWidgets);
    });

    testWidgets('详情 5xx：显示真实错误、不清会话，重试成功', (tester) async {
      _setView(tester);
      var calls = 0;
      late _DetailEnv env;
      env = _DetailEnv(overrides: {
        'GET /api/admin/orders/ORD202612230001': (req) async {
          calls++;
          if (calls == 1) {
            return envelopeResponse(500, code: '500', msg: '服务暂时不可用');
          }
          return env.sender.respond(req);
        },
      });
      await _pumpOrderDetail(tester, env, orderNo: 'ORD202612230001');
      expect(find.text('单据详情加载失败'), findsOneWidget);
      expect(find.text('服务暂时不可用'), findsOneWidget);
      expect((await env.store.read()).isSignedIn, isTrue);

      await tester.tap(find.byKey(const ValueKey('order-detail-retry')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pumpAndSettle();
      expect(find.text('张先生'), findsWidgets);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsOneWidget);
    });

    testWidgets('详情超时：显示超时提示、不清会话，重试成功', (tester) async {
      _setView(tester);
      var calls = 0;
      late _DetailEnv env;
      env = _DetailEnv(overrides: {
        'GET /api/admin/receipts/SK202612230001': (req) async {
          calls++;
          if (calls == 1) {
            throw TimeoutException('simulated timeout');
          }
          return env.sender.respond(req);
        },
      });
      await _pumpDoc(tester, env,
          docKey: 'sale_receipt', billNo: 'SK202612230001');
      expect(find.text('请求超时，请检查网络后重试'), findsOneWidget);
      expect((await env.store.read()).isSignedIn, isTrue);

      await tester.tap(find.byKey(const ValueKey('order-detail-retry')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pumpAndSettle();
      expect(find.text('收款单详情'), findsOneWidget);
      expect(find.text('兴盛超市'), findsWidgets);
    });
  });
}
