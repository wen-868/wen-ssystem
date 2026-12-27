import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_shell_api.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/pages/zx_main_shell.dart';
import 'package:zxform_engine/src/render/zx_theme.dart';

import 'support/zx_test_support.dart';

ZxShellApi _shellApi(ScriptedHttpSender sender) {
  return ZxShellApi(
    client: ZxApiClient(
      config: const ZxApiConfig(
        baseUrl: 'https://fixture.example.test',
      ),
      sessionStore: MemorySessionStorePort(initial: testSession()),
      sender: sender,
      idGenerator: SequenceIdGenerator(),
      clock: FixedClockPort(DateTime.utc(2026, 12, 24)),
    ),
  );
}

ZxHttpExchangeResponse _dashboard({bool empty = false}) {
  if (empty) {
    return envelopeResponse(200, data: const <String, dynamic>{});
  }
  return envelopeResponse(200, data: const <String, dynamic>{
    'todayOrderCount': 12,
    'todaySalesAmount': 3456.78,
    'monthSalesAmount': 98765.4,
    'monthOrderCount': 120,
    'monthProfit': 1234.0,
    'pendingDeliveryCount': 2,
    'pendingPickupCount': 4,
    'pendingPaymentCount': 6,
    'completedTodayCount': 9,
  });
}

ZxHttpExchangeResponse _todos({bool empty = false}) {
  if (empty) {
    return envelopeResponse(200, data: const <String, dynamic>{
      'total': 0,
      'items': <dynamic>[],
    });
  }
  final items = <Map<String, dynamic>>[
    <String, dynamic>{
      'type': 'pending_payment',
      'priority': 'urgent',
      'title': '3笔订单待付款',
      'subtitle': '最早: 2026-12-24 08:00',
      'count': 3,
    },
    <String, dynamic>{
      'type': 'stock_warning',
      'priority': 'warning',
      'title': '2项库存预警',
      'subtitle': '酒水A 库存:1',
      'count': 2,
    },
    for (var i = 0; i < 9; i++)
      <String, dynamic>{
        'type': 'pending_delivery',
        'priority': 'normal',
        'title': '${i + 1}笔订单待配送',
        'subtitle': '预计今日送达',
        'count': i + 1,
      },
  ];
  return envelopeResponse(200, data: <String, dynamic>{
    'total': items.length,
    'items': items,
  });
}

ZxHttpExchangeResponse _trend() {
  return envelopeResponse(200, data: <dynamic>[
    for (var i = 0; i < 7; i++)
      <String, dynamic>{
        'date': '2026-12-${18 + i}',
        'salesAmount': (i + 1) * 100,
        'orderCount': i + 1,
      },
  ]);
}

ScriptedHttpSender _sender({
  bool empty = false,
  bool withOrders = true,
}) {
  return ScriptedHttpSender((request) async {
    switch (request.uri.path) {
      case '/api/store/dashboard':
        return _dashboard(empty: empty);
      case '/api/admin/dashboard/todos':
        return _todos(empty: empty);
      case '/api/admin/dashboard/sales-trend-daily':
        return empty
            ? envelopeResponse(200, data: const <dynamic>[])
            : _trend();
      case '/api/admin/orders':
        if (empty || !withOrders) {
          return envelopeResponse(200, data: const <dynamic>[]);
        }
        return envelopeResponse(200, data: <dynamic>[
          <String, dynamic>{
            'orderNo': 'WX2026122401',
            'customerName': '王女士',
            'channel': 'meituan',
            'totalAmount': 88.5,
            'status': 'PENDING',
            'createdAt': '2026-12-24 09:30',
            'itemCount': 2,
          },
        ]);
      case '/api/store/sale-bills':
        if (empty || !withOrders) {
          return envelopeResponse(200, data: const <dynamic>[]);
        }
        return envelopeResponse(200, data: <dynamic>[
          <String, dynamic>{
            'billNo': 'XS2026122401',
            'partyName': '张先生',
            'customerType': 'WHOLESALE',
            'amount': 260,
            'status': 'PARTIAL',
            'createdAt': '2026-12-24 10:00',
            'itemCount': 3,
          },
        ]);
      default:
        return envelopeResponse(404, code: '404', msg: 'not found');
    }
  });
}

Future<void> _pumpHome(
  WidgetTester tester, {
  required ScriptedHttpSender sender,
  required List<String> paths,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ZxTheme.light,
      home: Scaffold(
        body: ZxHomePage(
          onNavigate: paths.add,
          api: _shellApi(sender),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1200));
  await tester.pump();
}

void main() {
  testWidgets('首页 390×844 几何、四色宫格、最新订单流程链与待办徽标对齐 H5', (tester) async {
    final paths = <String>[];
    await _pumpHome(tester, sender: _sender(), paths: paths);

    final header =
        tester.getRect(find.byKey(const ValueKey('home-page-header')));
    expect(header.top, 0);
    expect(header.height, moreOrLessEquals(45.76, epsilon: 0.05));
    expect(header.width, 390);

    final search =
        tester.getRect(find.byKey(const ValueKey('home-search-bar')));
    expect(search.left, moreOrLessEquals(14.56, epsilon: 0.1));
    expect(search.top, moreOrLessEquals(56.16, epsilon: 0.1));
    expect(search.width, moreOrLessEquals(360.88, epsilon: 0.2));
    expect(search.height, moreOrLessEquals(43.68, epsilon: 0.05));

    final scan =
        tester.getRect(find.byKey(const ValueKey('home-search-scan')));
    expect(scan.width, moreOrLessEquals(41.59, epsilon: 0.05));
    expect(scan.height, moreOrLessEquals(41.59, epsilon: 0.05));

    final data =
        tester.getRect(find.byKey(const ValueKey('home-data-card')));
    expect(data.left, moreOrLessEquals(12.48, epsilon: 0.1));
    expect(data.top, moreOrLessEquals(116.48, epsilon: 0.8));
    expect(data.width, moreOrLessEquals(365.04, epsilon: 0.2));
    expect(data.height, moreOrLessEquals(170.28, epsilon: 2.5));

    final progress =
        tester.getRect(find.byKey(const ValueKey('home-progress-card')));
    expect(progress.left, moreOrLessEquals(12.48, epsilon: 0.1));
    expect(progress.width, moreOrLessEquals(365.04, epsilon: 0.2));

    final delivery = tester.getRect(
        find.byKey(const ValueKey('home-progress-tile-待配送')));
    final pickup = tester.getRect(
        find.byKey(const ValueKey('home-progress-tile-待取货')));
    expect(delivery.width, moreOrLessEquals(79.1, epsilon: 0.3));
    expect(pickup.left - delivery.right, moreOrLessEquals(5.2, epsilon: 0.1));

    expect(find.text('张先生'), findsOneWidget);
    expect(find.text('门店批发'), findsOneWidget);
    expect(find.text('开单'), findsOneWidget);
    expect(find.text('拣货录入'), findsOneWidget);
    expect(find.text('配送'), findsWidgets);
    expect(find.text('收款'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('home-order-process-XS2026122401')),
      findsOneWidget,
    );

    final orderCard = tester.getRect(
      find.byKey(const ValueKey('home-order-card-XS2026122401')),
    );
    expect(orderCard.left, moreOrLessEquals(19.64, epsilon: 0.3));
    expect(orderCard.width, moreOrLessEquals(350.72, epsilon: 0.4));

    expect(find.text('3笔订单待付款'), findsOneWidget);
    expect(find.text('待付款'), findsOneWidget);
    expect(find.text('低库存'), findsOneWidget);
    expect(find.text('查看剩余 1 项待办 ›'), findsOneWidget);

    final chart =
        tester.getRect(find.byKey(const ValueKey('home-chart-wrap')));
    expect(chart.height, moreOrLessEquals(156, epsilon: 0.05));
    expect(find.text('12/18'), findsOneWidget);
    expect(find.text('12/24'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-chart-wrap')),
        matching: find.byType(CustomPaint),
      ),
      findsWidgets,
    );
  });

  testWidgets('首页入口、四宫格、待办与最新订单交互走真实导航路径', (tester) async {
    final paths = <String>[];
    await _pumpHome(tester, sender: _sender(), paths: paths);

    await tester.tap(find.byKey(const ValueKey('home-search-bar')));
    await tester.pump();
    expect(paths.last, '/pages/products/products');

    await tester.tap(
      find.byKey(const ValueKey('home-progress-tile-待配送')),
    );
    await tester.pump();
    expect(paths.last, '/pages/orders/orders');

    await tester.tap(
      find.byKey(const ValueKey('home-order-process-XS2026122401')),
    );
    await tester.pump();
    expect(
      paths.last,
      '/pages-sub/order/sales/sale-detail?billNo=XS2026122401&action=collect',
    );

    await tester.tap(
      find.byKey(const ValueKey('home-order-card-XS2026122401')),
    );
    await tester.pump();
    expect(
      paths.last,
      '/pages-sub/order/sales/sale-detail?billNo=XS2026122401&action=collect',
    );

    await tester.tap(find.byKey(const ValueKey('home-todo-row-0')));
    await tester.pump();
    expect(paths.last, '/pages/orders/orders');

    await tester.ensureVisible(
      find.byKey(const ValueKey('home-todo-more')),
    );
    await tester.tap(find.byKey(const ValueKey('home-todo-more')));
    await tester.pump();
    expect(paths.last, '/pages/todos/todos');
  });

  testWidgets('首页空数据使用 H5 空态，不伪造订单/待办/趋势', (tester) async {
    final paths = <String>[];
    await _pumpHome(
      tester,
      sender: _sender(empty: true),
      paths: paths,
    );

    expect(find.text('暂无未完成订单'), findsOneWidget);
    expect(find.text('去单据管理 ›'), findsOneWidget);
    expect(find.text('今日暂无待办事项'), findsOneWidget);
    expect(find.text('暂无趋势数据'), findsOneWidget);
    expect(find.text('低库存'), findsNothing);
    expect(find.text('待付款'), findsNothing);

    final emptyOrder = tester.getRect(find.text('暂无未完成订单'));
    final manage = tester.getRect(find.text('去单据管理 ›'));
    expect((emptyOrder.center.dy - manage.center.dy).abs(), lessThan(1));
  });

  testWidgets('首页 zxCardIn、按压缩放/透明度和当前步骤呼吸动效与 H5 对齐', (tester) async {
    final paths = <String>[];
    final sender = _sender();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ZxTheme.light,
        home: Scaffold(
          body: ZxHomePage(
            onNavigate: paths.add,
            api: _shellApi(sender),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));

    final dataCard = find.byKey(const ValueKey('home-data-card'));
    final entryOpacity = tester.widget<Opacity>(
      find.ancestor(of: dataCard, matching: find.byType(Opacity)).first,
    );
    expect(entryOpacity.opacity, moreOrLessEquals(0.35, epsilon: 0.03));
    await tester.pump(const Duration(milliseconds: 140));
    final midOpacity = tester.widget<Opacity>(
      find.ancestor(of: dataCard, matching: find.byType(Opacity)).first,
    );
    expect(midOpacity.opacity, greaterThan(0.35));
    expect(midOpacity.opacity, lessThan(1));
    await tester.pump(const Duration(milliseconds: 300));

    final tile = find.byKey(const ValueKey('home-progress-tile-待配送'));
    final tileGesture = await tester.startGesture(tester.getCenter(tile));
    await tester.pump(const Duration(milliseconds: 140));
    final tileScale = tester.widget<AnimatedScale>(
      find.descendant(of: tile, matching: find.byType(AnimatedScale)).first,
    );
    expect(tileScale.scale, 0.95);
    await tileGesture.cancel();
    await tester.pump(const Duration(milliseconds: 140));

    final scan = find.byKey(const ValueKey('home-search-scan'));
    final scanGesture = await tester.startGesture(tester.getCenter(scan));
    await tester.pump(const Duration(milliseconds: 140));
    final scanScale = tester.widget<AnimatedScale>(
      find.descendant(of: scan, matching: find.byType(AnimatedScale)).first,
    );
    expect(scanScale.scale, 0.88);
    await scanGesture.cancel();
    await tester.pump(const Duration(milliseconds: 140));

    final order = find.byKey(
      const ValueKey('home-order-card-XS2026122401'),
    );
    final orderGesture = await tester.startGesture(tester.getCenter(order));
    await tester.pump(const Duration(milliseconds: 140));
    final orderOpacity = tester.widget<AnimatedOpacity>(
      find
          .descendant(of: order, matching: find.byType(AnimatedOpacity))
          .first,
    );
    expect(orderOpacity.opacity, 0.8);
    await orderGesture.cancel();
    await tester.pump(const Duration(milliseconds: 140));

    final currentStep = find.byKey(const ValueKey('home-order-step-收款'));
    expect(
      find.descendant(of: currentStep, matching: find.byType(FadeTransition)),
      findsOneWidget,
    );
  });

  testWidgets('首页 390×844 视觉基线', (tester) async {
    final paths = <String>[];
    await _pumpHome(tester, sender: _sender(), paths: paths);
    await expectLater(
      find.byType(ZxHomePage),
      matchesGoldenFile('goldens/home-page.png'),
    );
  });
}
