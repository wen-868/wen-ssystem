import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_auth_service.dart';
import 'package:zxform_engine/src/api/zx_shell_api.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/foundation/platform_ports.dart';
import 'package:zxform_engine/src/pages/zx_main_shell.dart';
import 'package:zxform_engine/src/render/zx_form_field.dart';
import 'package:zxform_engine/src/splash/login_page.dart';

import 'support/zx_test_support.dart';

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

ZxApiClient _client(
  ScriptedHttpSender sender, {
  SessionStorePort? sessionStore,
  Duration requestTimeout = const Duration(seconds: 15),
}) {
  return ZxApiClient(
    config: ZxApiConfig(
      baseUrl: 'https://api.example.test',
      requestTimeout: requestTimeout,
    ),
    sessionStore: sessionStore ?? MemorySessionStorePort(initial: testSession()),
    sender: sender,
    idGenerator: SequenceIdGenerator(),
    clock: FixedClockPort(DateTime.utc(2026, 12, 24)),
  );
}

ZxShellApi _shellApi(
  ScriptedHttpSender sender, {
  SessionStorePort? sessionStore,
  Duration requestTimeout = const Duration(seconds: 15),
}) {
  return ZxShellApi(
    client: _client(
      sender,
      sessionStore: sessionStore,
      requestTimeout: requestTimeout,
    ),
  );
}

ZxHttpExchangeResponse _dashboardOk({
  double todaySales = 3456.78,
  int todayOrders = 12,
  double monthSales = 98765.4,
  int monthOrders = 120,
  double monthProfit = 1234.0,
}) {
  return envelopeResponse(200, data: <String, dynamic>{
    'todayOrderCount': todayOrders,
    'todaySalesAmount': todaySales,
    'monthSalesAmount': monthSales,
    'monthOrderCount': monthOrders,
    'monthProfit': monthProfit,
    'pendingDeliveryCount': 2,
    'pendingPickupCount': 4,
    'pendingPaymentCount': 6,
    'completedTodayCount': 9,
  });
}

ZxHttpExchangeResponse _todosOk() {
  return envelopeResponse(200, data: <String, dynamic>{
    'total': 2,
    'items': <dynamic>[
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
    ],
  });
}

ZxHttpExchangeResponse _trendOk() {
  return envelopeResponse(200, data: <dynamic>[
    for (var i = 0; i < 7; i++)
      <String, dynamic>{
        'date': '2026-12-${18 + i}',
        'salesAmount': (i + 1) * 100,
        'orderCount': i + 1,
      },
  ]);
}

Map<String, dynamic> _productRow(int skuId, int spuId, String name,
    {double retail = 12.5, double wholesale = 11.5, double qty = 120}) {
  return <String, dynamic>{
    'skuId': skuId,
    'spuId': spuId,
    'name': name,
    'specs': '500ml',
    'baseUnit': '瓶',
    'retailPrice': '$retail',
    'wholesalePrice': '$wholesale',
    'availableQty': qty,
    'status': 'ON_SALE',
  };
}

ScriptedHttpSender _productsSender() {
  return ScriptedHttpSender((req) async {
    if (req.uri.path == '/api/admin/products/categories') {
      return envelopeResponse(200, data: <String, dynamic>{
        'list': <dynamic>[
          <String, dynamic>{'id': 1, 'name': '酒水饮料'},
          <String, dynamic>{'id': 2, 'name': '休闲食品'},
        ],
      });
    }
    if (req.uri.path == '/api/admin/products/by-barcode') {
      return envelopeResponse(200, data: <String, dynamic>{
        'record': _productRow(301, 401, '条码命中商品', retail: 5.5, wholesale: 4.5, qty: 2),
      });
    }
    if (req.uri.path == '/api/admin/products') {
      final page = int.tryParse(req.uri.queryParameters['page'] ?? '1') ?? 1;
      final keyword = req.uri.queryParameters['keyword'] ?? '';
      if (keyword.isNotEmpty) {
        return envelopeResponse(200, data: <String, dynamic>{
          'records': <dynamic>[_productRow(105, 205, '筛选商品丁')],
          'total': 1,
          'page': 1,
          'pageSize': 20,
        });
      }
      if (page == 1) {
        return envelopeResponse(200, data: <String, dynamic>{
          'records': <dynamic>[
            _productRow(101, 201, '真实商品甲'),
            _productRow(102, 202, '真实商品乙'),
          ],
          'total': 25,
          'page': 1,
          'pageSize': 20,
        });
      }
      return envelopeResponse(200, data: <String, dynamic>{
        'records': <dynamic>[_productRow(103, 203, '真实商品丙')],
        'total': 25,
        'page': 2,
        'pageSize': 20,
      });
    }
    return envelopeResponse(404, code: '404', msg: 'not found');
  });
}

ScriptedHttpSender _shellSender() {
  return ScriptedHttpSender((req) async {
    switch (req.uri.path) {
      case '/api/store/dashboard':
        return _dashboardOk();
      case '/api/admin/dashboard/todos':
        return _todosOk();
      case '/api/admin/dashboard/sales-trend-daily':
        return _trendOk();
      case '/api/admin/products/categories':
        return envelopeResponse(200, data: <String, dynamic>{
          'list': <dynamic>[
            <String, dynamic>{'id': 1, 'name': '酒水饮料'},
          ],
        });
      case '/api/admin/products':
        return envelopeResponse(200, data: <String, dynamic>{
          'records': <dynamic>[_productRow(101, 201, '真实商品甲')],
          'total': 1,
          'page': 1,
          'pageSize': 20,
        });
      case '/api/store/me':
        return envelopeResponse(200, data: <String, dynamic>{
          'userId': 7,
          'realName': '张三',
          'storeId': 5,
          'role': 'ADMIN',
          'permissions': <String>['dashboard.view'],
          'menus': <String>['home', 'profile'],
        });
      case '/api/store/info':
        return envelopeResponse(200, data: <String, dynamic>{
          'storeName': '总部旗舰店',
        });
      default:
        return envelopeResponse(404, code: '404', msg: 'not found');
    }
  });
}

class _ThrowingClearSessionStore extends MemorySessionStorePort {
  _ThrowingClearSessionStore({required super.initial});

  @override
  Future<void> clear() async {
    throw StateError('clear failed');
  }
}

void main() {
  group('经营页（ZxHomePage）', () {
    testWidgets('加载中 → 真实看板/待办/趋势（不回退示例数据）', (tester) async {
      _setView(tester);
      final gate = Completer<ZxHttpExchangeResponse>();
      final sender = ScriptedHttpSender((req) async {
        switch (req.uri.path) {
          case '/api/store/dashboard':
            return gate.future;
          case '/api/admin/dashboard/todos':
            return _todosOk();
          case '/api/admin/dashboard/sales-trend-daily':
            return _trendOk();
          default:
            return envelopeResponse(404, code: '404', msg: 'not found');
        }
      });
      final api = _shellApi(sender);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: ZxHomePage(onNavigate: (_) {}, api: api)),
      ));
      await tester.pump();
      expect(find.text('正在加载首页数据'), findsOneWidget);
      gate.complete(_dashboardOk());
      await tester.pump();
      await tester.pump();

      expect(find.text('¥3,456.78'), findsOneWidget);
      expect(find.text('¥98,765'), findsOneWidget);
      expect(find.text('120'), findsOneWidget);
      expect(find.text('¥1,234'), findsOneWidget);
      expect(find.text('3笔订单待付款'), findsOneWidget);
      expect(find.text('最早: 2026-12-24 08:00'), findsOneWidget);
      expect(find.text('2项库存预警'), findsOneWidget);
      expect(find.text('2项需处理'), findsOneWidget);
      expect(find.text('日均 ¥400'), findsOneWidget);
      for (final legacy in <String>[
        '¥8,640.00',
        '¥186,420',
        '¥32,180',
        '日均 ¥1,280',
        '库存预警',
        '待收款订单',
      ]) {
        expect(find.text(legacy), findsNothing, reason: '不得回退示例经营数据: $legacy');
      }
    });

    testWidgets('失败显示错误与重试；点重试后恢复真实数据', (tester) async {
      _setView(tester);
      var dashboardCalls = 0;
      final sender = ScriptedHttpSender((req) async {
        switch (req.uri.path) {
          case '/api/store/dashboard':
            dashboardCalls++;
            if (dashboardCalls == 1) throw const SocketException('refused');
            return _dashboardOk();
          case '/api/admin/dashboard/todos':
            return _todosOk();
          case '/api/admin/dashboard/sales-trend-daily':
            return _trendOk();
          default:
            return envelopeResponse(404, code: '404', msg: 'not found');
        }
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ZxHomePage(onNavigate: (_) {}, api: _shellApi(sender)),
        ),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.text('首页数据加载失败'), findsOneWidget);
      expect(find.text('网络异常，请稍后重试'), findsOneWidget);
      expect(find.text('¥3,456.78'), findsNothing);
      expect(find.text('¥8,640.00'), findsNothing);

      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.pump();
      expect(dashboardCalls, 2);
      expect(find.text('¥3,456.78'), findsOneWidget);
      expect(find.text('首页数据加载失败'), findsNothing);
    });

    testWidgets('超时显示超时提示，不回落示例数据', (tester) async {
      _setView(tester);
      final never = Completer<ZxHttpExchangeResponse>();
      final sender = ScriptedHttpSender((req) async {
        if (req.uri.path == '/api/store/dashboard') return never.future;
        if (req.uri.path == '/api/admin/dashboard/todos') return _todosOk();
        return _trendOk();
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ZxHomePage(
            onNavigate: (_) {},
            api: _shellApi(
              sender,
              requestTimeout: const Duration(milliseconds: 80),
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(find.text('正在加载首页数据'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump();
      expect(find.text('请求超时，请检查网络后重试'), findsOneWidget);
      expect(find.text('¥8,640.00'), findsNothing);
    });

    testWidgets('空数据展示真实空态（零值、暂无待办/趋势）', (tester) async {
      _setView(tester);
      final sender = ScriptedHttpSender((req) async {
        switch (req.uri.path) {
          case '/api/store/dashboard':
            return envelopeResponse(200, data: const <String, dynamic>{});
          case '/api/admin/dashboard/todos':
            return envelopeResponse(200, data: const <String, dynamic>{
              'total': 0,
              'items': <dynamic>[],
            });
          case '/api/admin/dashboard/sales-trend-daily':
            return envelopeResponse(200, data: const <dynamic>[]);
          default:
            return envelopeResponse(404, code: '404', msg: 'not found');
        }
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ZxHomePage(onNavigate: (_) {}, api: _shellApi(sender)),
        ),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.text('暂无待办'), findsOneWidget);
      expect(find.text('暂无趋势数据'), findsOneWidget);
      expect(find.text('0项需处理'), findsOneWidget);
      expect(find.text('¥0.00'), findsWidgets);
      expect(find.text('¥186,420'), findsNothing);
    });

    testWidgets('401/无权限显示服务端业务提示，不显示示例数据', (tester) async {
      _setView(tester);
      final sender = ScriptedHttpSender((req) async {
        if (req.uri.path == '/api/store/dashboard') {
          return envelopeResponse(401, code: '401', msg: '登录已过期');
        }
        if (req.uri.path == '/api/admin/dashboard/todos') return _todosOk();
        return _trendOk();
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ZxHomePage(onNavigate: (_) {}, api: _shellApi(sender)),
        ),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.text('首页数据加载失败'), findsOneWidget);
      expect(find.text('登录已过期'), findsOneWidget);
      expect(find.text('¥8,640.00'), findsNothing);
    });
  });

  group('商品页（ZxProductsPage 主壳模式）', () {
    testWidgets('真实列表/分类/详情入口；无示例商品；加载更多分页追加', (tester) async {
      _setView(tester);
      final paths = <String>[];
      final sender = _productsSender();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ZxProductsPage(onNavigate: paths.add, api: _shellApi(sender)),
        ),
      ));
      await tester.pump();
      await tester.pump();

      expect(find.text('真实商品甲'), findsOneWidget);
      expect(find.text('真实商品乙'), findsOneWidget);
      expect(find.text('酒水饮料'), findsOneWidget);
      expect(find.text('休闲食品'), findsOneWidget);
      expect(find.text('批 ¥11.5'), findsWidgets);
      expect(find.text('零 ¥12.5'), findsWidgets);
      expect(find.text('库 120'), findsWidgets);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsNothing);
      expect(find.text('可口可乐 330ml×24'), findsNothing);

      await tester.tap(find.text('真实商品甲'));
      await tester.pump();
      expect(paths, <String>['/pages/products/product-detail?id=201']);

      expect(find.text('加载更多'), findsOneWidget);
      await tester.tap(find.text('加载更多'));
      await tester.pump();
      await tester.pump();
      expect(find.text('真实商品丙'), findsOneWidget);
      expect(find.text('加载更多'), findsNothing);
      final productReqs = sender.requests
          .where((r) => r.uri.path == '/api/admin/products')
          .toList();
      expect(productReqs.length, 2);
      expect(productReqs.first.uri.queryParameters['page'], '1');
      expect(productReqs.last.uri.queryParameters['page'], '2');
    });

    testWidgets('搜索：提交关键词走真实列表接口并刷新结果', (tester) async {
      _setView(tester);
      final sender = _productsSender();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ZxProductsPage(onNavigate: (_) {}, api: _shellApi(sender)),
        ),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.text('真实商品甲'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, '酒');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump();
      final req = sender.requests
          .where((r) => r.uri.path == '/api/admin/products')
          .last;
      expect(req.uri.queryParameters['keyword'], '酒');
      expect(find.text('筛选商品丁'), findsOneWidget);
      expect(find.text('真实商品甲'), findsNothing);
    });

    testWidgets('分类：点击真实分类以 categoryId 请求列表', (tester) async {
      _setView(tester);
      final sender = _productsSender();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ZxProductsPage(onNavigate: (_) {}, api: _shellApi(sender)),
        ),
      ));
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('休闲食品'));
      await tester.pump();
      await tester.pump();
      final req = sender.requests
          .where((r) => r.uri.path == '/api/admin/products')
          .last;
      expect(req.uri.queryParameters['categoryId'], '2');
    });

    testWidgets('失败显示错误与重试，不显示示例商品；重试恢复真实列表', (tester) async {
      _setView(tester);
      var productCalls = 0;
      final sender = ScriptedHttpSender((req) async {
        if (req.uri.path == '/api/admin/products/categories') {
          return envelopeResponse(200, data: <String, dynamic>{
            'list': <dynamic>[
              <String, dynamic>{'id': 1, 'name': '酒水饮料'},
            ],
          });
        }
        if (req.uri.path == '/api/admin/products') {
          productCalls++;
          if (productCalls == 1) throw const SocketException('refused');
          return envelopeResponse(200, data: <String, dynamic>{
            'records': <dynamic>[_productRow(101, 201, '重试后的真实商品')],
            'total': 1,
            'page': 1,
            'pageSize': 20,
          });
        }
        return envelopeResponse(404, code: '404', msg: 'not found');
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ZxProductsPage(onNavigate: (_) {}, api: _shellApi(sender)),
        ),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.text('商品加载失败'), findsOneWidget);
      expect(find.text('网络异常，请稍后重试'), findsOneWidget);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsNothing);

      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.pump();
      expect(productCalls, 2);
      expect(find.text('重试后的真实商品'), findsOneWidget);
      expect(find.text('商品加载失败'), findsNothing);
    });

    testWidgets('空列表显示暂无商品，不回落示例数据', (tester) async {
      _setView(tester);
      final sender = ScriptedHttpSender((req) async {
        if (req.uri.path == '/api/admin/products/categories') {
          return envelopeResponse(200, data: const <String, dynamic>{'list': <dynamic>[]});
        }
        if (req.uri.path == '/api/admin/products') {
          return envelopeResponse(200, data: const <String, dynamic>{
            'records': <dynamic>[],
            'total': 0,
            'page': 1,
            'pageSize': 20,
          });
        }
        return envelopeResponse(404, code: '404', msg: 'not found');
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ZxProductsPage(onNavigate: (_) {}, api: _shellApi(sender)),
        ),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.text('暂无商品'), findsOneWidget);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsNothing);
      expect(find.text('可口可乐 330ml×24'), findsNothing);
    });

    testWidgets('扫码入口打开条码查询：真实 by-barcode 接口命中后展示结果', (tester) async {
      _setView(tester);
      final sender = _productsSender();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ZxProductsPage(onNavigate: (_) {}, api: _shellApi(sender)),
        ),
      ));
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byType(ZxScanIcon));
      await tester.pumpAndSettle();
      expect(find.text('条码查询'), findsOneWidget);
      final dialogField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(dialogField, '690123');
      await tester.tap(find.text('查询'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('条码命中商品'), findsOneWidget);
      expect(find.text('真实商品甲'), findsNothing);
      final req = sender.requests
          .where((r) => r.uri.path == '/api/admin/products/by-barcode')
          .single;
      expect(req.uri.queryParameters['barcode'], '690123');
    });
  });

  group('我的页（ZxProfilePage）', () {
    testWidgets('真实账号/门店/角色；退出点击清会话与租户运行态并回登录页', (tester) async {
      _setView(tester);
      final store = MemorySessionStorePort(
        initial: testSession(
          accessToken: 'tok-real',
          tenantId: 'tenant-real',
          userId: '7',
        ),
      );
      final tenantRuntime = ZxTenantRuntime()
        ..activate(tenantId: 'tenant-real', userId: '7')
        ..cache['k'] = 'v';
      final client = _client(_shellSender(), sessionStore: store);
      final auth = ZxAuthService(
        api: client,
        sessionStore: store,
        tenantRuntime: tenantRuntime,
      );
      await tester.pumpWidget(MaterialApp(
        home: ZxMainShell(
          initialTab: ZxTab.profile,
          shellApi: ZxShellApi(client: client),
          authService: auth,
        ),
      ));
      await tester.pump();
      await tester.pump();

      expect(find.text('张三'), findsOneWidget);
      expect(find.text('总部旗舰店 · ADMIN'), findsOneWidget);
      expect(find.text('智享商户'), findsNothing);
      expect(find.text('默认门店 · 管理员'), findsNothing);
      expect(find.text('退出登录'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.text('退出登录'));
      await tester.tap(find.text('退出登录'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pump();

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.text('退出登录'), findsNothing);
      expect((await store.read()).isSignedIn, isFalse);
      expect(tenantRuntime.tenantId, isNull);
      expect(tenantRuntime.userId, isNull);
      expect(tenantRuntime.profile, isNull);
      expect(tenantRuntime.cache, isEmpty);
    });

    testWidgets('失败显示错误与重试，重试后显示真实信息', (tester) async {
      _setView(tester);
      var meCalls = 0;
      final sender = ScriptedHttpSender((req) async {
        if (req.uri.path == '/api/store/me') {
          meCalls++;
          if (meCalls == 1) throw const SocketException('refused');
          return envelopeResponse(200, data: <String, dynamic>{
            'realName': '李四',
            'role': 'STAFF',
            'storeId': 9,
          });
        }
        if (req.uri.path == '/api/store/info') {
          return envelopeResponse(200, data: <String, dynamic>{
            'storeName': '东区店',
          });
        }
        return envelopeResponse(404, code: '404', msg: 'not found');
      });
      final store = MemorySessionStorePort(initial: testSession());
      final client = _client(sender, sessionStore: store);
      final auth = ZxAuthService(api: client, sessionStore: store);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ZxProfilePage(
            onNavigate: (_) {},
            api: ZxShellApi(client: client),
            authService: auth,
          ),
        ),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.text('账号信息加载失败'), findsOneWidget);
      expect(find.text('网络异常，请稍后重试'), findsOneWidget);
      expect(find.text('智享商户'), findsNothing);

      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.pump();
      expect(meCalls, 2);
      expect(find.text('李四'), findsOneWidget);
      expect(find.text('东区店 · STAFF'), findsOneWidget);
    });

    testWidgets('退出失败不伪造成功：保留登录态并显示业务提示', (tester) async {
      _setView(tester);
      final store = _ThrowingClearSessionStore(
        initial: testSession(
          accessToken: 'tok-keep',
          tenantId: 't1',
        ),
      );
      final tenantRuntime = ZxTenantRuntime()..activate(tenantId: 't1');
      final sender = ScriptedHttpSender((req) async {
        if (req.uri.path == '/api/store/me') {
          return envelopeResponse(200, data: <String, dynamic>{
            'realName': '张三',
            'role': 'ADMIN',
            'storeId': 5,
          });
        }
        if (req.uri.path == '/api/store/info') {
          return envelopeResponse(200, data: <String, dynamic>{
            'storeName': '总部旗舰店',
          });
        }
        return envelopeResponse(404, code: '404', msg: 'not found');
      });
      final client = _client(sender, sessionStore: store);
      final auth = ZxAuthService(
        api: client,
        sessionStore: store,
        tenantRuntime: tenantRuntime,
      );
      var loggedOut = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ZxProfilePage(
            onNavigate: (_) {},
            api: ZxShellApi(client: client),
            authService: auth,
            onLoggedOut: () => loggedOut = true,
          ),
        ),
      ));
      await tester.pump();
      await tester.pump();
      await tester.ensureVisible(find.text('退出登录'));
      await tester.tap(find.text('退出登录'));
      await tester.pump();
      await tester.pump();

      expect(find.text('退出失败，请稍后重试'), findsOneWidget);
      expect(loggedOut, isFalse);
      expect((await store.read()).isSignedIn, isTrue);
      expect(tenantRuntime.tenantId, 't1');
      expect(find.text('张三'), findsOneWidget);
    });
  });

  group('完整 ZxMainShell 390×844 渲染', () {
    testWidgets('修复既有 Expanded 嵌套断言：完整主壳渲染与主页面切换无异常', (tester) async {
      _setView(tester);
      final store = MemorySessionStorePort(initial: testSession());
      final client = _client(_shellSender(), sessionStore: store);
      final auth = ZxAuthService(api: client, sessionStore: store);
      await tester.pumpWidget(MaterialApp(
        home: ZxMainShell(
          shellApi: ZxShellApi(client: client),
          authService: auth,
        ),
      ));
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('¥3,456.78'), findsOneWidget);

      await tester.tap(find.text('商品'));
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('真实商品甲'), findsOneWidget);

      await tester.tap(find.text('我的'));
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('张三'), findsOneWidget);

      await tester.tap(find.text('功能'));
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('经营'));
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('¥3,456.78'), findsOneWidget);
    });
  });
}
