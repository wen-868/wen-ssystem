import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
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
    sessionStore:
        sessionStore ?? MemorySessionStorePort(initial: testSession()),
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

Map<String, dynamic> _storeRow(
  int skuId,
  int spuId,
  String productName,
  int categoryId, {
  String skuName = '500ml',
  double retail = 12.5,
  double wholesale = 11.5,
  double qty = 120,
}) {
  return <String, dynamic>{
    'skuId': skuId,
    'spuId': spuId,
    'productName': productName,
    'skuName': skuName,
    'categoryId': categoryId,
    'barcode': '69$skuId',
    'retailPrice': '$retail',
    'wholesalePrice': '$wholesale',
    'availableQty': qty,
  };
}

ScriptedHttpSender _productsSender() {
  // 与后端 /api/store/products 契约一致的脚本化边界：服务端按 keyword/categoryId 真过滤。
  final fixtures = <Map<String, dynamic>>[
    _storeRow(1, 201, '酒水商品01', 1),
    _storeRow(2, 202, '酒水商品02', 1),
    _storeRow(3, 203, '酒水商品03', 1),
    _storeRow(31, 231, '休闲商品甲', 2,
        skuName: '原味', retail: 8.5, wholesale: 7.5, qty: 30),
    _storeRow(32, 232, '休闲商品乙', 2,
        skuName: '香辣', retail: 9.5, wholesale: 8.5, qty: 0),
  ];
  return ScriptedHttpSender((req) async {
    if (req.uri.path == '/api/admin/products/categories') {
      return envelopeResponse(200, data: <String, dynamic>{
        'list': <dynamic>[
          <String, dynamic>{'id': 1, 'name': '酒水饮料'},
          <String, dynamic>{'id': 2, 'name': '休闲食品'},
          <String, dynamic>{'id': 3, 'name': '空分类'},
        ],
      });
    }
    if (req.uri.path == '/api/admin/products/by-barcode') {
      return envelopeResponse(200, data: <String, dynamic>{
        'record': _productRow(301, 401, '条码命中商品',
            retail: 5.5, wholesale: 4.5, qty: 2),
      });
    }
    if (req.uri.path == '/api/store/products') {
      final keyword = (req.uri.queryParameters['keyword'] ?? '').trim();
      final catRaw = req.uri.queryParameters['categoryId'];
      final cat = catRaw == null ? null : int.tryParse(catRaw);
      final filtered = fixtures.where((r) {
        if (cat != null && r['categoryId'] != cat) return false;
        if (keyword.isNotEmpty) {
          final hay = '${r['productName']} ${r['skuName']}';
          if (!hay.contains(keyword)) return false;
        }
        return true;
      }).toList();
      return envelopeResponse(200,
          data: <String, dynamic>{'records': filtered});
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
      case '/api/admin/inventory-alerts':
        return envelopeResponse(200, data: <dynamic>[
          <String, dynamic>{
            'skuId': '101',
            'skuName': '酒水A',
            'currentStock': 1,
            'minQty': 5,
            'warningLevel': 'WARNING',
            'stockType': 'STORE',
          },
          <String, dynamic>{
            'skuId': '102',
            'skuName': '酒水B',
            'currentStock': 2,
            'minQty': 5,
            'warningLevel': 'LOW',
            'stockType': 'STORE',
          },
        ]);
      case '/api/admin/notifications':
        return envelopeResponse(200, data: <String, dynamic>{
          'list': <dynamic>[
            <String, dynamic>{
              'id': 1,
              'type': 'MARKETING',
              'title': '会员营销活动待发布',
              'summary': '双旦活动草稿',
            },
          ],
          'total': 1,
        });
      case '/api/store/products':
        return envelopeResponse(200, data: <String, dynamic>{
          'records': <dynamic>[_storeRow(101, 201, '真实商品甲', 1)],
        });
      case '/api/admin/products/categories':
        return envelopeResponse(200, data: <String, dynamic>{
          'list': <dynamic>[
            <String, dynamic>{'id': 1, 'name': '酒水饮料'},
          ],
        });
      case '/api/admin/products/by-barcode':
        return envelopeResponse(200, data: <String, dynamic>{
          'record': _productRow(301, 401, '条码命中商品',
              retail: 5.5, wholesale: 4.5, qty: 2),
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
          case '/api/admin/dashboard/sales-trend-daily':
            return _trendOk();
          case '/api/admin/inventory-alerts':
            return envelopeResponse(200, data: <dynamic>[
              <String, dynamic>{
                'skuId': '101',
                'skuName': '酒水A',
                'currentStock': 1,
                'minQty': 5,
                'warningLevel': 'WARNING',
              },
              <String, dynamic>{
                'skuId': '102',
                'skuName': '酒水B',
                'currentStock': 2,
                'minQty': 5,
                'warningLevel': 'LOW',
              },
            ]);
          case '/api/admin/notifications':
            return envelopeResponse(200, data: <String, dynamic>{
              'list': <dynamic>[
                <String, dynamic>{
                  'id': 1,
                  'type': 'MARKETING',
                  'title': '会员营销活动待发布',
                  'summary': '双旦活动草稿',
                },
              ],
              'total': 1,
            });
          default:
            return envelopeResponse(404, code: '404', msg: 'not found');
        }
      });
      final api = _shellApi(sender);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: ZxHomePage(onNavigate: (_) {}, api: api)),
      ));
      await tester.pump();
      expect(find.text('加载中…'), findsOneWidget);
      gate.complete(_dashboardOk());
      await tester.pump();
      await tester.pump();

      expect(find.text('¥3,456.78'), findsOneWidget);
      expect(find.text('¥98,765.4'), findsOneWidget);
      expect(find.text('120'), findsOneWidget);
      expect(find.text('¥1,234'), findsOneWidget);
      expect(find.text('酒水A'), findsOneWidget);
      expect(find.text('酒水B'), findsOneWidget);
      expect(find.text('会员营销活动待发布'), findsOneWidget);
      expect(find.text('今日待办'), findsOneWidget);
      expect(find.text('3项需处理'), findsOneWidget);
      expect(find.text('日均 ¥400.00'), findsOneWidget);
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
      expect(find.byKey(const ValueKey('home-state-bar')), findsOneWidget);
      expect(find.text('网络异常，请稍后重试'), findsOneWidget);
      expect(find.text('¥3,456.78'), findsNothing);
      expect(find.text('¥8,640.00'), findsNothing);

      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.pump();
      expect(dashboardCalls, 2);
      expect(find.text('¥3,456.78'), findsOneWidget);
      expect(find.text('网络异常，请稍后重试'), findsNothing);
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
      expect(find.text('加载中…'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump();
      expect(find.text('加载超时，请检查网络后重试'), findsOneWidget);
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
      expect(find.text('今日暂无待办事项'), findsOneWidget);
      expect(find.text('暂无趋势数据'), findsOneWidget);
      expect(find.text('0项需处理'), findsOneWidget);
      expect(find.text('¥0'), findsWidgets);
      expect(find.text('¥186,420'), findsNothing);
    });

    testWidgets('403 无权限：显示服务端业务提示与重试，不伪造数据、不清会话', (tester) async {
      _setView(tester);
      final store = MemorySessionStorePort(
        initial: testSession(accessToken: 'tok-keep', tenantId: 't-keep'),
      );
      final runtime = ZxTenantRuntime()..activate(tenantId: 't-keep');
      final sender = ScriptedHttpSender((req) async {
        if (req.uri.path == '/api/store/dashboard') {
          return envelopeResponse(403, code: '403', msg: '无权查看看板');
        }
        if (req.uri.path == '/api/admin/dashboard/todos') return _todosOk();
        return _trendOk();
      });
      final client = _client(sender, sessionStore: store);
      final auth = ZxAuthService(
        api: client,
        sessionStore: store,
        tenantRuntime: runtime,
      );
      var expired = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ZxHomePage(
            onNavigate: (_) {},
            api: ZxShellApi(client: client),
            authService: auth,
            onSessionExpired: () => expired = true,
          ),
        ),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('home-state-bar')), findsOneWidget);
      expect(find.text('无权限查看经营数据，请联系管理员授权'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      expect(expired, isFalse);
      expect((await store.read()).isSignedIn, isTrue);
      expect(runtime.tenantId, 't-keep');
      expect(find.text('¥8,640.00'), findsNothing);
    });
  });

  group('商品页（ZxProductsPage 主壳模式）', () {
    testWidgets('真实列表/详情入口/本地分页追加；无示例商品', (tester) async {
      _setView(tester);
      final paths = <String>[];
      final sender = _productsSender();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ZxProductsPage(
            onNavigate: paths.add,
            api: _shellApi(sender),
            pageSize: 2,
          ),
        ),
      ));
      await tester.pump();
      await tester.pump();

      expect(find.text('酒水商品01'), findsOneWidget);
      expect(find.text('酒水商品02'), findsOneWidget);
      expect(find.text('酒水商品03'), findsNothing);
      expect(find.text('休闲商品甲'), findsNothing);
      expect(find.text('酒水饮料'), findsOneWidget);
      expect(find.text('休闲食品'), findsOneWidget);
      expect(find.text('批 ¥11.5'), findsWidgets);
      expect(find.text('零 ¥12.5'), findsWidgets);
      expect(find.text('库 120'), findsWidgets);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsNothing);
      expect(find.text('可口可乐 330ml×24'), findsNothing);

      await tester.tap(find.text('酒水商品01'));
      await tester.pump();
      expect(paths, <String>['/pages/products/product-detail?id=201']);

      expect(find.text('加载更多'), findsNothing);
      await tester.drag(
        find.byKey(const ValueKey('products-list')),
        const Offset(0, -600),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('酒水商品03'), findsOneWidget);
      expect(find.text('休闲商品甲'), findsOneWidget);
      expect(find.text('休闲商品乙'), findsNothing);

      await tester.drag(
        find.byKey(const ValueKey('products-list')),
        const Offset(0, -600),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('休闲商品乙'), findsOneWidget);
      expect(find.text('加载更多'), findsNothing);

      final productReqs = sender.requests
          .where((r) => r.uri.path == '/api/store/products')
          .toList();
      expect(productReqs.length, 3);
      expect(
          productReqs.every((r) => !r.uri.queryParameters.containsKey('page')),
          isTrue);
      expect(
          productReqs
              .every((r) => !r.uri.queryParameters.containsKey('pageSize')),
          isTrue);
    });

    testWidgets('搜索：提交关键词走真实列表接口并刷新结果', (tester) async {
      _setView(tester);
      final sender = _productsSender();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ZxProductsPage(
            onNavigate: (_) {},
            api: _shellApi(sender),
            pageSize: 2,
          ),
        ),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.text('酒水商品01'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, '休闲');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump();
      final req = sender.requests
          .where((r) => r.uri.path == '/api/store/products')
          .last;
      expect(req.uri.queryParameters['keyword'], '休闲');
      expect(find.text('休闲商品甲'), findsOneWidget);
      expect(find.text('休闲商品乙'), findsOneWidget);
      expect(find.text('酒水商品01'), findsNothing);
    });

    testWidgets('分类筛选：只显示该分类、空分类空态、取消恢复全部、分类内翻页', (tester) async {
      _setView(tester);
      final sender = _productsSender();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ZxProductsPage(
            onNavigate: (_) {},
            api: _shellApi(sender),
            pageSize: 2,
          ),
        ),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.text('酒水商品01'), findsOneWidget);
      expect(find.text('休闲商品甲'), findsNothing);

      // 切换到「休闲食品」：只显示该分类（后端按 categoryId 过滤的真实语义）
      await tester.tap(find.text('休闲食品'));
      await tester.pump();
      await tester.pump();
      var req = sender.requests
          .where((r) => r.uri.path == '/api/store/products')
          .last;
      expect(req.uri.queryParameters['categoryId'], '2');
      expect(find.text('休闲商品甲'), findsOneWidget);
      expect(find.text('休闲商品乙'), findsOneWidget);
      expect(find.text('酒水商品01'), findsNothing);
      expect(find.text('加载更多'), findsNothing);

      // 空分类 → 真实空态
      await tester.tap(find.text('空分类'));
      await tester.pump();
      await tester.pump();
      req = sender.requests
          .where((r) => r.uri.path == '/api/store/products')
          .last;
      expect(req.uri.queryParameters['categoryId'], '3');
      expect(find.text('暂无商品数据'), findsOneWidget);
      expect(find.text('休闲商品甲'), findsNothing);

      // 取消分类（全部）→ 恢复完整列表
      await tester.tap(find.text('全部'));
      await tester.pump();
      await tester.pump();
      req = sender.requests
          .where((r) => r.uri.path == '/api/store/products')
          .last;
      expect(req.uri.queryParameters.containsKey('categoryId'), isFalse);
      expect(find.text('酒水商品01'), findsOneWidget);
      expect(find.text('酒水商品02'), findsOneWidget);
      expect(find.text('休闲商品甲'), findsNothing);
      expect(find.text('加载更多'), findsNothing);

      // 分类内翻页：「酒水饮料」共 3 条、pageSize 2 → 加载更多后补齐且不再有更多
      await tester.tap(find.text('酒水饮料'));
      await tester.pump();
      await tester.pump();
      req = sender.requests
          .where((r) => r.uri.path == '/api/store/products')
          .last;
      expect(req.uri.queryParameters['categoryId'], '1');
      expect(find.text('酒水商品01'), findsOneWidget);
      expect(find.text('酒水商品02'), findsOneWidget);
      expect(find.text('酒水商品03'), findsNothing);
      expect(find.text('宠物商品'), findsNothing);
      expect(find.text('加载更多'), findsNothing);
      await tester.drag(
        find.byKey(const ValueKey('products-list')),
        const Offset(0, -600),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('酒水商品03'), findsOneWidget);
      expect(find.text('休闲商品甲'), findsNothing);
      expect(find.text('加载更多'), findsNothing);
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
        if (req.uri.path == '/api/store/products') {
          productCalls++;
          if (productCalls == 1) throw const SocketException('refused');
          return envelopeResponse(200, data: <String, dynamic>{
            'records': <dynamic>[_storeRow(101, 201, '重试后的真实商品', 1)],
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
      expect(find.text('网络异常，请稍后重试'), findsOneWidget);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsNothing);

      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.pump();
      expect(productCalls, 2);
      expect(find.text('重试后的真实商品'), findsOneWidget);
      expect(find.text('网络异常，请稍后重试'), findsNothing);
    });

    testWidgets('空列表显示暂无商品，不回落示例数据', (tester) async {
      _setView(tester);
      final sender = ScriptedHttpSender((req) async {
        if (req.uri.path == '/api/admin/products/categories') {
          return envelopeResponse(200,
              data: const <String, dynamic>{'list': <dynamic>[]});
        }
        if (req.uri.path == '/api/store/products') {
          return envelopeResponse(200,
              data: const <String, dynamic>{'records': <dynamic>[]});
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
      expect(find.text('暂无商品数据'), findsOneWidget);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsNothing);
      expect(find.text('可口可乐 330ml×24'), findsNothing);
    });

    testWidgets('扫码入口直接打开相机扫描（单次）查询条码：真实 by-barcode 命中后进入详情，无手动输入框',
        (tester) async {
      _setView(tester);
      const channel = MethodChannel('com.zhixiang.zxform_engine/platform');
      Map<dynamic, dynamic>? scanArgs;
      var scanCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'scan') {
          scanCalls++;
          scanArgs = call.arguments as Map<dynamic, dynamic>;
          return <String, dynamic>{
            'codes': <String>['690123'],
            'code': '690123',
            'format': 'CODE_128',
            'formats': <String>['CODE_128'],
            'source': 'preview',
          };
        }
        return null;
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));
      final sender = _productsSender();
      final paths = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ZxProductsPage(onNavigate: paths.add, api: _shellApi(sender)),
        ),
      ));
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byType(ZxScanIcon));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(scanCalls, 1,
          reason: '商品 Tab 的扫码入口必须直接调用统一 Hub 的 scanner.scan（相机预览）');
      expect(scanArgs?['continuous'], isFalse,
          reason: '商品条码查询为单次扫描：识别成功后原生自动回传并关闭相机');
      expect(scanArgs?['hint'], '商品条码查询');
      expect(find.byType(AlertDialog), findsNothing,
          reason: '商品页扫码查询不弹出手动输入对话框');
      expect(find.text('请输入商品条码'), findsNothing);
      expect(paths, <String>['/pages/products/product-detail?id=401']);
      expect(find.text('条码命中商品'), findsNothing);
      expect(find.text('酒水商品01'), findsOneWidget);
      final req = sender.requests
          .where((r) => r.uri.path == '/api/admin/products/by-barcode')
          .single;
      expect(req.uri.queryParameters['barcode'], '690123');
    });
  });

  group('我的页（ZxProfilePage）', () {
    test('营业状态按真实配置和当前时间计算，未知状态不伪造为营业中', () {
      final open = DateTime(2026, 12, 24, 10, 30);
      final closed = DateTime(2026, 12, 24, 23, 0);
      final overnight = DateTime(2026, 12, 24, 2, 0);
      expect(
        zxBusinessStatusLabel(
            known: false, loading: true, hours: '', now: open),
        '加载中',
      );
      expect(
        zxBusinessStatusLabel(
            known: false, loading: false, hours: '', now: open),
        '状态未知',
      );
      expect(
        zxBusinessStatusLabel(
            known: true, loading: false, hours: '', now: open),
        '休息中',
      );
      expect(
        zxBusinessStatusLabel(
            known: true, loading: false, hours: '09:00-22:00', now: open),
        '营业中',
      );
      expect(
        zxBusinessStatusLabel(
            known: true, loading: false, hours: '09:00-22:00', now: closed),
        '休息中',
      );
      expect(
        zxBusinessStatusLabel(
            known: true, loading: false, hours: '20:00-06:00', now: overnight),
        '营业中',
      );
    });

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

      expect(find.text('管理员'), findsOneWidget);
      expect(find.text('张三'), findsOneWidget);
      expect(find.text('总部旗舰店 · ADMIN'), findsNothing);
      expect(find.text('智享商户'), findsNothing);
      expect(find.text('默认门店 · 管理员'), findsNothing);
      expect(find.text('营业中'), findsNothing);
      expect(find.text('状态未知'), findsOneWidget);
      expect(find.text('退出登录'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.text('退出登录'));
      await tester.tap(find.text('退出登录'));
      await tester.pump();
      expect(find.text('确认退出'), findsOneWidget);
      expect((await store.read()).isSignedIn, isTrue,
          reason: '第一次点击只展开二次确认，不清除会话');
      await tester.tap(find.text('确认退出'));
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

    testWidgets('失败显示错误与重试（失败态仍保留退出入口），重试后显示真实信息', (tester) async {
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
      // 我的页加载失败时仍必须保留退出入口（不得形成无路可退死路）
      expect(find.text('退出登录'), findsOneWidget);
      await tester.ensureVisible(find.text('退出登录'));
      expect(find.text('退出登录'), findsOneWidget);

      await tester.ensureVisible(find.text('重试'));
      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.pump();
      expect(meCalls, 2);
      expect(find.text('员工'), findsOneWidget);
      expect(find.text('李四'), findsOneWidget);
      expect(find.text('东区店 · STAFF'), findsNothing);
      expect(find.text('退出登录'), findsOneWidget);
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
      expect(find.text('确认退出'), findsOneWidget);
      await tester.tap(find.text('确认退出'));
      await tester.pump();
      await tester.pump();

      expect(find.text('退出失败，请稍后重试'), findsOneWidget);
      expect(loggedOut, isFalse);
      expect((await store.read()).isSignedIn, isTrue);
      expect(tenantRuntime.tenantId, 't1');
      expect(find.text('张三'), findsOneWidget);
    });

    testWidgets('403 无权限：显示业务提示且仍保留退出入口，不清会话', (tester) async {
      _setView(tester);
      final store = MemorySessionStorePort(
        initial: testSession(accessToken: 'tok-keep', tenantId: 't-keep'),
      );
      final runtime = ZxTenantRuntime()..activate(tenantId: 't-keep');
      final sender = ScriptedHttpSender((req) async {
        if (req.uri.path == '/api/store/me') {
          return envelopeResponse(403, code: '403', msg: '无权限查看账号信息');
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
        tenantRuntime: runtime,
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
      expect(find.text('账号信息加载失败'), findsOneWidget);
      expect(find.text('无权限查看账号信息'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      expect(find.text('退出登录'), findsOneWidget);
      expect((await store.read()).isSignedIn, isTrue);
      expect(runtime.tenantId, 't-keep');
      expect(loggedOut, isFalse);
    });
  });

  group('完整 ZxMainShell 390×844 渲染与 401 统一回登录页', () {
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

    testWidgets('经营页请求 401 → 清会话与租户运行态并进入登录页', (tester) async {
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
      final base = _shellSender();
      final sender = ScriptedHttpSender((req) async {
        if (req.uri.path == '/api/store/dashboard') {
          return envelopeResponse(401, code: '401', msg: '登录已过期');
        }
        return base.handler(req);
      });
      final client = _client(sender, sessionStore: store);
      final auth = ZxAuthService(
        api: client,
        sessionStore: store,
        tenantRuntime: tenantRuntime,
      );
      await tester.pumpWidget(MaterialApp(
        home: ZxMainShell(
          shellApi: ZxShellApi(client: client),
          authService: auth,
        ),
      ));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pump();

      expect(find.byType(LoginPage), findsOneWidget);
      expect((await store.read()).isSignedIn, isFalse);
      expect(tenantRuntime.tenantId, isNull);
      expect(tenantRuntime.userId, isNull);
      expect(tenantRuntime.profile, isNull);
      expect(tenantRuntime.cache, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('商品页请求 401 → 清会话与租户运行态并进入登录页', (tester) async {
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
      final base = _shellSender();
      final sender = ScriptedHttpSender((req) async {
        if (req.uri.path == '/api/store/products') {
          return envelopeResponse(401, code: '401', msg: '登录已过期');
        }
        return base.handler(req);
      });
      final client = _client(sender, sessionStore: store);
      final auth = ZxAuthService(
        api: client,
        sessionStore: store,
        tenantRuntime: tenantRuntime,
      );
      await tester.pumpWidget(MaterialApp(
        home: ZxMainShell(
          initialTab: ZxTab.products,
          shellApi: ZxShellApi(client: client),
          authService: auth,
        ),
      ));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pump();

      expect(find.byType(LoginPage), findsOneWidget);
      expect((await store.read()).isSignedIn, isFalse);
      expect(tenantRuntime.tenantId, isNull);
      expect(tenantRuntime.userId, isNull);
      expect(tenantRuntime.profile, isNull);
      expect(tenantRuntime.cache, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('我的页请求 401 → 清会话与租户运行态并进入登录页', (tester) async {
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
      final base = _shellSender();
      final sender = ScriptedHttpSender((req) async {
        if (req.uri.path == '/api/store/me') {
          return envelopeResponse(401, code: '401', msg: '登录已过期');
        }
        return base.handler(req);
      });
      final client = _client(sender, sessionStore: store);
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
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pump();

      expect(find.byType(LoginPage), findsOneWidget);
      expect((await store.read()).isSignedIn, isFalse);
      expect(tenantRuntime.tenantId, isNull);
      expect(tenantRuntime.userId, isNull);
      expect(tenantRuntime.profile, isNull);
      expect(tenantRuntime.cache, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('主壳并发多个 401 去重：只回登录页一次并清会话/租户', (tester) async {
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
      final sender = ScriptedHttpSender(
        (_) async => envelopeResponse(401, code: '401', msg: '登录已过期'),
      );
      final client = _client(sender, sessionStore: store);
      final auth = ZxAuthService(
        api: client,
        sessionStore: store,
        tenantRuntime: tenantRuntime,
      );
      await tester.pumpWidget(MaterialApp(
        home: ZxMainShell(
          shellApi: ZxShellApi(client: client),
          authService: auth,
        ),
      ));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pump();

      expect(find.byType(LoginPage), findsOneWidget);
      expect((await store.read()).isSignedIn, isFalse);
      expect(tenantRuntime.tenantId, isNull);
      expect(tenantRuntime.cache, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}
