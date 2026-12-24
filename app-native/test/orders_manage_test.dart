/// 原生「订单管理」真实接线页面级测试（H5 `pages/orders/orders.vue`）。
///
/// 列表数据全部经 `ZxApiClient → ZxOrderApi → fixture HTTP` 真实契约读取，
/// 不再使用内置示例列表；版式/动效沿用既有页面。

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/main.dart' show ZxFormApp;
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_auth_service.dart';
import 'package:zxform_engine/src/api/zx_order_api.dart';
import 'package:zxform_engine/src/form/doc_flow_stage_store.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/render/zx_doc_page.dart';
import 'package:zxform_engine/src/render/zx_orders_page.dart';
import 'package:zxform_engine/src/splash/login_page.dart';
import 'package:zxform_engine/src/sync/sync_service.dart';

import 'support/zx_order_fixture.dart';
import 'support/zx_test_support.dart';

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

class _OrdersHarness {
  _OrdersHarness(this.sender)
      : store = MemorySessionStorePort(initial: testSession()),
        calls = <String>[] {
    client = ZxApiClient(
      config: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
      sessionStore: store,
      sender: sender,
    );
    api = ZxOrderApi(client: client);
    auth = ZxAuthService(api: client, sessionStore: store);
  }

  final ZxOrderFixtureSender sender;
  final MemorySessionStorePort store;
  final List<String> calls;
  late final ZxApiClient client;
  late final ZxOrderApi api;
  late final ZxAuthService auth;
}

Future<_OrdersHarness> _pumpOrders(
  WidgetTester tester, {
  ZxOrderFixtureSender? sender,
  int pageSize = 20,
  VoidCallback? onSessionExpired,
  bool settle = true,
  String? openViaText,
}) async {
  final h = _OrdersHarness(sender ?? ZxOrderFixtureSender());
  Future<void> build() async {
    if (openViaText != null) {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(ctx).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ZxOrdersPage(
                      pageSize: pageSize,
                      api: h.api,
                      authService: h.auth,
                      onSessionExpired: onSessionExpired,
                    ),
                  ),
                ),
                child: Text(openViaText),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text(openViaText));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    } else {
      await tester.pumpWidget(MaterialApp(
        home: ZxOrdersPage(
          pageSize: pageSize,
          api: h.api,
          authService: h.auth,
          onSessionExpired: onSessionExpired,
        ),
      ));
    }
  }

  await build();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 20));
  if (settle) await tester.pumpAndSettle();
  return h;
}

class _RouteObserver extends NavigatorObserver {
  final List<String?> names = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    names.add(route.settings.name);
    super.didPush(route, previousRoute);
  }
}

void main() {
  setUp(() {
    zxDocFlowStages.clear();
    // H5 `getDocFlowStage`：本机已完成到收款阶段的销售单（仅本机阶段，非业务数据）。
    zxDocFlowStages.set('sale', 'XS202612230001', 3);
  });

  group('订单管理真实读取（fixture HTTP 全链路）', () {
    testWidgets('订单管理：页头/三大分类/子标签/搜索/日期分节/卡片字段与流转链', (tester) async {
      _setView(tester);
      final h = await _pumpOrders(tester);

      // 真实端点：统一历史 + 门店销售单补 customerType + 退货/收付款独立接口。
      expect(h.sender.seen.any((s) => s.startsWith('GET /api/admin/bills/history')), isTrue);
      expect(h.sender.seen.any((s) => s.startsWith('GET /api/store/sale-bills')), isTrue);
      expect(h.sender.seen.any((s) => s.startsWith('GET /api/store/sale-returns')), isTrue);
      expect(h.sender.seen.any((s) => s.startsWith('GET /api/admin/receipts')), isTrue);
      expect(h.sender.seen.any((s) => s.startsWith('GET /api/admin/purchase-orders')), isFalse);

      // 页头
      expect(find.text('订单管理'), findsOneWidget);
      expect(find.text('筛选'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_left), findsOneWidget);
      // 三大分类
      expect(find.text('门店销售单据'), findsOneWidget);
      expect(find.text('即时零售单据'), findsOneWidget);
      expect(find.text('采购单据'), findsOneWidget);
      for (final sub in ['sale_bill', 'sale_return', 'sale_receipt']) {
        expect(find.byKey(ValueKey('orders-sub-$sub')), findsOneWidget);
      }
      expect(find.text('搜索订单号 / 客户 / 商品'), findsOneWidget);

      // 日期分节（真实响应合并后 12月23日 7 笔）
      expect(find.text('12月23日 · 共 7 笔'), findsOneWidget);

      // 首卡 XS202612230001：兴盛超市（WHOLESALE 来自门店销售单接口补齐）75 元
      final firstCard =
          find.byKey(const ValueKey('orders-card-XS202612230001'));
      expect(firstCard, findsOneWidget);
      Finder inFirst(String text) =>
          find.descendant(of: firstCard, matching: find.text(text));
      expect(inFirst('兴盛超市'), findsOneWidget);
      expect(inFirst('门店批发'), findsOneWidget);
      expect(inFirst('待收款'), findsOneWidget);
      expect(inFirst('XS202612230001'), findsOneWidget);
      expect(inFirst('12月23日 11:20'), findsOneWidget);
      expect(inFirst('¥'), findsOneWidget);
      expect(inFirst('75'), findsOneWidget);
      for (final step in ['开单', '拣货录入', '配送', '收款']) {
        expect(inFirst(step), findsOneWidget);
      }
      // 本机流转阶段 3：前 3 步打勾
      expect(find.descendant(of: firstCard, matching: find.byIcon(Icons.check)),
          findsNWidgets(3));

      // 收款单（真实 /api/admin/receipts）：SK202612230001 已完成
      final receiptCard =
          find.byKey(const ValueKey('orders-card-SK202612230001'));
      expect(receiptCard, findsOneWidget);
      expect(find.descendant(of: receiptCard, matching: find.text('已完成')),
          findsOneWidget);

      // 即时零售分类（真实 /api/admin/instant-retail/orders）
      await tester.tap(find.byKey(const ValueKey('orders-cat-instant')));
      await tester.pumpAndSettle();
      expect(h.sender.seen.any((s) => s.startsWith('GET /api/admin/instant-retail/orders')), isTrue);
      for (final channel in ['jd', 'mt', 'ele']) {
        expect(find.byKey(ValueKey('orders-sub-$channel')), findsOneWidget);
      }
      final instantCard =
          find.byKey(const ValueKey('orders-card-JD202612230001'));
      expect(instantCard, findsOneWidget);
      expect(find.descendant(of: instantCard, matching: find.text('京东秒送')),
          findsOneWidget);
      expect(find.descendant(of: instantCard, matching: find.text('待配送')),
          findsOneWidget);
      for (final step in ['接单', '配送', '完成']) {
        expect(find.descendant(of: instantCard, matching: find.text(step)),
            findsOneWidget);
      }

      // 采购分类
      await tester.tap(find.byKey(const ValueKey('orders-cat-purchase')));
      await tester.pumpAndSettle();
      expect(h.sender.seen.any((s) => s.startsWith('GET /api/admin/purchase-returns')), isTrue);
      expect(h.sender.seen.any((s) => s.startsWith('GET /api/admin/payments-new')), isTrue);
      final purchaseCard =
          find.byKey(const ValueKey('orders-card-CG202612230001'));
      expect(purchaseCard, findsOneWidget);
      expect(
          find.descendant(
              of: purchaseCard, matching: find.text('杭州华商供应链有限公司')),
          findsOneWidget);
      expect(find.descendant(of: purchaseCard, matching: find.text('待验收')),
          findsOneWidget);
    });

    testWidgets('订单管理：子标签筛选与再次点击取消、即时零售按平台细分', (tester) async {
      _setView(tester);
      final h = await _pumpOrders(tester);
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')), findsOneWidget);

      // 选择销售退货：走 /api/store/sale-returns
      final before = h.sender.seen.length;
      await tester.tap(find.byKey(const ValueKey('orders-sub-sale_return')));
      await tester.pumpAndSettle();
      expect(h.sender.seen.skip(before).any((s) => s.startsWith('GET /api/store/sale-returns')), isTrue);
      final xtCard = find.byKey(const ValueKey('orders-card-XT202612230001'));
      expect(xtCard, findsOneWidget);
      expect(find.descendant(of: xtCard, matching: find.text('门店零售')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')), findsNothing);

      // 再次点击取消，回到该分类全部
      await tester.tap(find.byKey(const ValueKey('orders-sub-sale_return')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')), findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-XT202612230001')), findsOneWidget);

      // 即时零售按平台细分
      await tester.tap(find.byKey(const ValueKey('orders-cat-instant')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('orders-sub-jd')));
      await tester.pumpAndSettle();
      expect(h.sender.seen.any((s) => s.contains('/api/admin/instant-retail/orders') && s.contains('platform=jd')), isTrue);
      expect(find.byKey(const ValueKey('orders-card-JD202612230001')), findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-MT202612230001')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('orders-sub-jd')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('orders-card-MT202612230001')), findsOneWidget);

      // 采购按类型筛选
      await tester.tap(find.byKey(const ValueKey('orders-cat-purchase')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('orders-sub-purchase_return')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('orders-card-CT202612230001')), findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-CG202612230001')), findsNothing);
    });

    testWidgets('订单管理：搜索 300ms 防抖与清除（关键词传给真实历史接口）', (tester) async {
      _setView(tester);
      final h = await _pumpOrders(tester);
      final searchField = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == '搜索订单号 / 客户 / 商品');

      await tester.enterText(searchField, 'XS202612230002');
      await tester.pump(const Duration(milliseconds: 250));
      // 250ms 内不触发重载
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')), findsOneWidget);
      expect(h.sender.seen.where((s) => s.contains('keyword=XS202612230002')), isEmpty);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(h.sender.seen.any((s) => s.startsWith('GET /api/admin/bills/history?keyword=XS202612230002')), isTrue);
      expect(h.sender.seen.any((s) => s.startsWith('GET /api/store/sale-bills?page=1') && s.contains('keyword=XS202612230002')), isTrue);
      expect(find.byKey(const ValueKey('orders-card-XS202612230002')), findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')), findsNothing);

      // 清除后恢复全部
      await tester.tap(find.text('×'));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')), findsOneWidget);
    });

    testWidgets('订单管理：无本机阶段时按真实状态推导流转链', (tester) async {
      _setView(tester);
      zxDocFlowStages.clear();
      await _pumpOrders(tester);
      final firstCard = find.byKey(const ValueKey('orders-card-XS202612230001'));
      expect(firstCard, findsOneWidget);
      // 待收款但无本机进度：按真实状态显示待拣货（stage 1）。
      expect(find.descendant(of: firstCard, matching: find.text('待拣货')),
          findsOneWidget);
      expect(find.descendant(of: firstCard, matching: find.byIcon(Icons.check)),
          findsNWidgets(1));
    });

    testWidgets('订单管理：筛选面板、组内 OR/组间 AND、重置、角标与点击外部收起', (tester) async {
      _setView(tester);
      await _pumpOrders(tester);
      double panelOpacity() => tester
          .widget<Opacity>(find.byKey(const ValueKey('orders-filter-opacity')))
          .opacity;
      expect(panelOpacity(), 0);
      double panelHeightFactor() => tester
          .widget<Align>(find.byKey(const ValueKey('orders-filter-size')))
          .heightFactor!;
      expect(panelHeightFactor(), 0);

      await tester.tap(find.byKey(const ValueKey('orders-filter-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(panelOpacity() > 0 && panelOpacity() < 1, isTrue);
      await tester.pump(const Duration(milliseconds: 250));
      expect(panelOpacity(), closeTo(1, 0.01));
      expect(panelHeightFactor(), closeTo(1, 0.001));
      expect(find.text('筛选条件'), findsOneWidget);

      // 状态多选 OR：待收款 + 已收款
      await tester.tap(find.byKey(const ValueKey('orders-status-unpaid')));
      await tester.pump(const Duration(milliseconds: 20));
      expect(
          tester
              .widget<Text>(find.descendant(
                  of: find.byKey(const ValueKey('orders-filter-badge')),
                  matching: find.byType(Text)))
              .data,
          '1');
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')), findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-XS202612230002')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('orders-status-paid')));
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.byKey(const ValueKey('orders-card-XS202612230002')), findsOneWidget);

      // 属性组 AND：批发 仅保留批发单
      await tester.tap(find.byKey(const ValueKey('orders-attr-wholesale')));
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')), findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-XS202612230002')), findsNothing);

      // 重置清空状态/属性标签
      await tester.tap(find.byKey(const ValueKey('orders-filter-reset')));
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.byKey(const ValueKey('orders-filter-badge')), findsNothing);
      expect(find.byKey(const ValueKey('orders-card-XS202612230002')), findsOneWidget);

      // 点击面板外收起
      await tester.tap(find.text('订单管理'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(panelOpacity() > 0 && panelOpacity() < 1, isTrue);
      await tester.pump(const Duration(milliseconds: 250));
      expect(panelOpacity(), closeTo(0, 0.01));
      expect(panelHeightFactor(), 0);
    });
  });

  group('订单管理状态与分页（真实响应）', () {
    testWidgets('订单管理：首载中不显示空态，完成后展示真实数据', (tester) async {
      _setView(tester);
      final completer = Completer<ZxHttpExchangeResponse>();
      late ZxOrderFixtureSender fixture;
      ZxHttpExchangeRequest? captured;
      fixture = ZxOrderFixtureSender(overrides: {
        'GET /api/admin/bills/history': (req) {
          if (captured == null) {
            captured = req;
            return completer.future;
          }
          return fixture.respond(req);
        },
      });
      final h = _OrdersHarness(fixture);
      await tester.pumpWidget(MaterialApp(
        home: ZxOrdersPage(api: h.api, authService: h.auth),
      ));
      await tester.pump();
      expect(find.text('没有找到匹配的订单'), findsNothing);
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')), findsNothing);

      completer.complete(fixture.respond(captured!));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')), findsOneWidget);
    });

    testWidgets('订单管理：加载更多按页码请求、尾部空页显示没有更多了、下拉刷新重置', (tester) async {
      _setView(tester);
      final h = await _pumpOrders(tester);
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')), findsOneWidget);

      final scrollable = find.descendant(
          of: find.byType(ListView), matching: find.byType(Scrollable));
      final state = tester.state<ScrollableState>(scrollable);
      state.position.jumpTo(state.position.maxScrollExtent);
      await tester.pump();
      await tester.pumpAndSettle();
      // 真实历史接口下一页为空：落 noMore 文案，不重复造数据。
      expect(h.sender.seen.any((s) => s.contains('/api/admin/bills/history') && s.contains('page=2')), isTrue);
      expect(find.text('没有更多了'), findsOneWidget);

      // 下拉刷新：回到第 1 页（顶部卡片可见、noMore 复位）。
      final before = h.sender.seen.length;
      final refresh = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator));
      final future = refresh.onRefresh();
      await tester.pump();
      await future;
      await tester.pump();
      await tester.pumpAndSettle();
      expect(h.sender.seen.length, greaterThan(before));
      final afterRefresh = tester.state<ScrollableState>(scrollable);
      afterRefresh.position.jumpTo(0);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')), findsOneWidget);
      expect(find.text('没有更多了'), findsNothing);
    });

    testWidgets('订单管理：全部来源为空时显示空态', (tester) async {
      _setView(tester);
      final sender = ScriptedHttpSender((req) async => envelopeResponse(200,
          data: <String, dynamic>{
            'records': <dynamic>[],
            'total': 0,
            'page': 1,
            'pageSize': 20,
          }));
      final store = MemorySessionStorePort(initial: testSession());
      final client = ZxApiClient(
        config: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
        sessionStore: store,
        sender: sender,
      );
      await tester.pumpWidget(MaterialApp(
        home: ZxOrdersPage(api: ZxOrderApi(client: client)),
      ));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('没有找到匹配的订单'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    });

    testWidgets('订单管理 401：清会话并回调登录页收口', (tester) async {
      _setView(tester);
      var callbacks = 0;
      final h = _OrdersHarness(ZxOrderFixtureSender(overrides: {
        'GET /api/admin/bills/history': (_) async =>
            envelopeResponse(401, code: '401', msg: '登录已过期，请重新登录'),
      }));
      await tester.pumpWidget(MaterialApp(
        home: ZxOrdersPage(
          api: h.api,
          authService: h.auth,
          onSessionExpired: () => callbacks++,
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect((await h.store.read()).isSignedIn, isFalse);
      expect(callbacks, 1);
      expect(find.text('登录已失效，请重新登录'), findsOneWidget);
    });

    testWidgets('订单管理 403：显示无权限错误态、不清会话，重试成功', (tester) async {
      _setView(tester);
      var calls = 0;
      late ZxOrderFixtureSender fixture;
      fixture = ZxOrderFixtureSender(overrides: {
        'GET /api/admin/bills/history': (req) async {
          calls++;
          if (calls == 1) {
            return envelopeResponse(403, code: '403', msg: '无权限访问');
          }
          return fixture.respond(req);
        },
      });
      final h = _OrdersHarness(fixture);
      await tester.pumpWidget(MaterialApp(
        home: ZxOrdersPage(api: h.api, authService: h.auth),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pumpAndSettle();
      expect(find.text('无权限查看订单'), findsOneWidget);
      expect(find.byKey(const ValueKey('orders-retry')), findsOneWidget);
      expect((await h.store.read()).isSignedIn, isTrue);

      await tester.tap(find.byKey(const ValueKey('orders-retry')));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')), findsOneWidget);
    });

    testWidgets('订单管理重复 401：清会话与登录页回调只收口一次（去重）', (tester) async {
      _setView(tester);
      var callbacks = 0;
      final h = _OrdersHarness(ZxOrderFixtureSender(overrides: {
        'GET /api/admin/bills/history': (_) async =>
            envelopeResponse(401, code: '401', msg: '登录已过期，请重新登录'),
      }));
      await tester.pumpWidget(MaterialApp(
        home: ZxOrdersPage(
          api: h.api,
          authService: h.auth,
          onSessionExpired: () => callbacks++,
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect((await h.store.read()).isSignedIn, isFalse);
      expect(callbacks, 1);
      expect(find.byKey(const ValueKey('orders-retry')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('orders-retry')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(callbacks, 1);
      expect(find.text('登录已失效，请重新登录'), findsOneWidget);
      expect(find.byKey(const ValueKey('orders-retry')), findsOneWidget);
    });

    testWidgets('订单管理 5xx：显示服务错误、不清会话，重试成功', (tester) async {
      _setView(tester);
      var calls = 0;
      late ZxOrderFixtureSender fixture;
      fixture = ZxOrderFixtureSender(overrides: {
        'GET /api/admin/bills/history': (req) async {
          calls++;
          if (calls == 1) {
            return envelopeResponse(500, code: '500', msg: '服务暂时不可用');
          }
          return fixture.respond(req);
        },
      });
      final h = _OrdersHarness(fixture);
      await tester.pumpWidget(MaterialApp(
        home: ZxOrdersPage(api: h.api, authService: h.auth),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pumpAndSettle();
      expect(find.text('服务暂时不可用'), findsOneWidget);
      expect((await h.store.read()).isSignedIn, isTrue);
      await tester.tap(find.byKey(const ValueKey('orders-retry')));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')), findsOneWidget);
    });

    testWidgets('订单管理超时：显示超时提示、不清会话，重试成功', (tester) async {
      _setView(tester);
      var calls = 0;
      late ZxOrderFixtureSender fixture;
      fixture = ZxOrderFixtureSender(overrides: {
        'GET /api/admin/bills/history': (req) async {
          calls++;
          if (calls == 1) {
            throw TimeoutException('simulated timeout');
          }
          return fixture.respond(req);
        },
      });
      final h = _OrdersHarness(fixture);
      await tester.pumpWidget(MaterialApp(
        home: ZxOrdersPage(api: h.api, authService: h.auth),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pumpAndSettle();
      expect(find.text('请求超时，请检查网络后重试'), findsOneWidget);
      expect((await h.store.read()).isSignedIn, isTrue);
      await tester.tap(find.byKey(const ValueKey('orders-retry')));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')), findsOneWidget);
    });
  });

  group('订单管理导航与动效', () {
    testWidgets('订单管理：卡片点击进入真实销售单详情、返回刷新并保留筛选', (tester) async {
      _setView(tester);
      final observer = _RouteObserver();
      final h = _OrdersHarness(ZxOrderFixtureSender());
      await tester.pumpWidget(MaterialApp(
        navigatorObservers: [observer],
        home: ZxOrdersPage(api: h.api, authService: h.auth),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pumpAndSettle();

      // 开启筛选：待收款（角标 1），并收起面板
      await tester.tap(find.byKey(const ValueKey('orders-filter-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.byKey(const ValueKey('orders-status-unpaid')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.tap(find.text('订单管理'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byKey(const ValueKey('orders-filter-badge')), findsOneWidget);

      final beforeDetail = h.sender.seen.length;
      await tester.tap(find.byKey(const ValueKey('orders-card-XS202612230001')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('销售单详情'), findsOneWidget);
      expect(find.text('兴盛超市'), findsWidgets);
      expect(
          h.sender.seen
              .skip(beforeDetail)
              .any((s) => s == 'GET /api/store/sale-bills/XS202612230001'),
          isTrue);
      expect(
          observer.names.contains(
              '/pages-sub/order/sales/sale-detail?billNo=XS202612230001'),
          isTrue);

      // 返回：刷新列表并保留筛选
      final beforeBack = h.sender.seen.length;
      await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('订单管理'), findsOneWidget);
      expect(h.sender.seen.length, greaterThan(beforeBack));
      expect(find.byKey(const ValueKey('orders-filter-badge')), findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')), findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-XS202612230002')), findsNothing);

      // 即时零售卡片点击提示即将开放（H5 行为）
      await tester.tap(find.byKey(const ValueKey('orders-cat-instant')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('orders-card-JD202612230001')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('该单据类型详情页即将开放'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('订单管理：页面/卡片入场动效存在且按压缩放保持', (tester) async {
      _setView(tester);
      await _pumpOrders(tester);
      expect(find.byKey(const ValueKey('page-opacity')), findsOneWidget);
      expect(find.byKey(const ValueKey('card-XS202612230001-opacity')),
          findsOneWidget);
      expect(
          tester
              .widget<Opacity>(find.byKey(const ValueKey('page-opacity')))
              .opacity,
          closeTo(1, 0.01));
      expect(
          tester
              .widget<Opacity>(
                  find.byKey(const ValueKey('card-XS202612230001-opacity')))
              .opacity,
          closeTo(1, 0.01));

      final card = find.byKey(const ValueKey('orders-card-XS202612230001'));
      final cardScale =
          find.descendant(of: card, matching: find.byType(AnimatedScale));
      var gesture = await tester.startGesture(tester.getCenter(card));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.widget<AnimatedScale>(cardScale).scale, 0.985);
      await gesture.cancel();
      await tester.pump();

      final filterBtn = find.byKey(const ValueKey('orders-filter-button'));
      final filterScale =
          find.descendant(of: filterBtn, matching: find.byType(AnimatedScale));
      gesture = await tester.startGesture(tester.getCenter(filterBtn));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.widget<AnimatedScale>(filterScale).scale, 0.96);
      await gesture.cancel();
      await tester.pump();

      final cat = find.byKey(const ValueKey('orders-cat-store'));
      final catScale =
          find.descendant(of: cat, matching: find.byType(AnimatedScale));
      gesture = await tester.startGesture(tester.getCenter(cat));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.widget<AnimatedScale>(catScale).scale, 0.96);
      await gesture.cancel();
      await tester.pump();

      final sub = find.byKey(const ValueKey('orders-sub-sale_bill'));
      final subScale =
          find.descendant(of: sub, matching: find.byType(AnimatedScale));
      gesture = await tester.startGesture(tester.getCenter(sub));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.widget<AnimatedScale>(subScale).scale, 0.96);
      await gesture.cancel();
      await tester.pump();
    });

    testWidgets('订单管理视觉基线', (tester) async {
      _setView(tester);
      await _pumpOrders(tester);
      await expectLater(
        find.byType(ZxOrdersPage),
        matchesGoldenFile('goldens/orders-manage.png'),
      );
    });
  });

  group('订单管理真实命名路由 401 收口（main.dart）', () {
    Future<ZxAppRuntime> readyAtLogin(WidgetTester tester) async {
      final sender = ScriptedHttpSender((req) async {
        return envelopeResponse(401, code: '401', msg: '登录已过期');
      });
      final runtime = ZxAppRuntime.inMemory(
        apiConfig: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
        sender: sender,
      );
      addTearDown(runtime.dispose);
      addTearDown(ZxSyncBootstrap.resetForTest);
      await runtime.sessionStore.save(testSession(tenantId: 't-1'));
      ZxSyncBootstrap.setRuntimeForTest(runtime);
      await tester.pumpWidget(const ZxFormApp());
      await tester.pump(const Duration(milliseconds: 5500));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pump();
      expect(find.byType(LoginPage), findsOneWidget);
      return runtime;
    }

    testWidgets('真实路由 /pages/orders/orders：401 清会话并回登录页', (tester) async {
      _setView(tester);
      final runtime = await readyAtLogin(tester);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pushNamed('/pages/orders/orders');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byType(ZxOrdersPage), findsNothing);
      expect(find.byType(LoginPage), findsOneWidget);
      expect((await runtime.sessionStore.read()).isSignedIn, isFalse);
    });

    testWidgets('真实路由 /pages/orders/order-detail：401 清会话并回登录页', (tester) async {
      _setView(tester);
      final runtime = await readyAtLogin(tester);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pushNamed('/pages/orders/order-detail?orderNo=ORD202612230001');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byType(ZxDocPage), findsNothing);
      expect(find.byType(LoginPage), findsOneWidget);
      expect((await runtime.sessionStore.read()).isSignedIn, isFalse);
    });
  });
}
