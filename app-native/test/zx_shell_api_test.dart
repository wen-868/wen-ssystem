import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_shell_api.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/foundation/platform_ports.dart';

import 'support/zx_test_support.dart';

ZxShellApi _apiWith(
  ScriptedHttpSender sender, {
  SessionStorePort? sessionStore,
}) {
  final client = ZxApiClient(
    config: const ZxApiConfig(baseUrl: 'https://api.example.test'),
    sessionStore: sessionStore ?? MemorySessionStorePort(initial: testSession()),
    sender: sender,
    idGenerator: SequenceIdGenerator(),
    clock: FixedClockPort(DateTime.utc(2026, 12, 24)),
  );
  return ZxShellApi(client: client);
}

void main() {
  test('经营看板：GET /api/store/dashboard 映射真实统计字段', () async {
    final sender = ScriptedHttpSender((req) async {
      expect(req.method, 'GET');
      expect(req.uri.path, '/api/store/dashboard');
      expect(req.headers['Authorization'], 'Bearer token-abc');
      expect(req.headers['X-Tenant-Id'], 't-1');
      return envelopeResponse(200, data: <String, dynamic>{
        'todayOrderCount': 12,
        'todaySalesAmount': 3456.78,
        'monthSalesAmount': 98765.4,
        'monthOrderCount': 120,
        'monthProfit': -120.5,
        'pendingDeliveryCount': 2,
        'pendingPickupCount': 4,
        'pendingPaymentCount': 6,
        'completedTodayCount': 9,
      });
    });
    final d = await _apiWith(sender).fetchDashboard();
    expect(d.todayOrders, 12);
    expect(d.todaySales, closeTo(3456.78, 1e-9));
    expect(d.monthSales, closeTo(98765.4, 1e-9));
    expect(d.monthOrders, 120);
    expect(d.monthProfit, closeTo(-120.5, 1e-9));
    expect(d.pendingDelivery, 2);
    expect(d.pendingPickup, 4);
    expect(d.pendingPayment, 6);
    expect(d.completedToday, 9);
  });

  test('经营看板：兼容别名并缺省为 0', () async {
    final sender = ScriptedHttpSender(
      (_) async => envelopeResponse(200, data: <String, dynamic>{
        'todaySales': '123.5',
        'todayOrders': 3,
        'monthSales': 456,
        'monthOrders': 7,
      }),
    );
    final d = await _apiWith(sender).fetchDashboard();
    expect(d.todaySales, closeTo(123.5, 1e-9));
    expect(d.todayOrders, 3);
    expect(d.monthSales, closeTo(456, 1e-9));
    expect(d.monthOrders, 7);
    expect(d.monthProfit, 0);
    expect(d.pendingDelivery, 0);
  });

  test('待办：GET /api/admin/dashboard/todos 解析 {total, items}', () async {
    final sender = ScriptedHttpSender((req) async {
      expect(req.uri.path, '/api/admin/dashboard/todos');
      return envelopeResponse(200, data: <String, dynamic>{
        'total': 2,
        'items': <dynamic>[
          <String, dynamic>{
            'type': 'pending_payment',
            'priority': 'urgent',
            'title': '3笔订单待付款',
            'subtitle': '最早: 2026-12-24 08:00',
            'count': 3,
            'link': '/orders?status=PENDING_PAYMENT',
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
    });
    final todos = await _apiWith(sender).fetchTodos();
    expect(todos.length, 2);
    expect(todos.first.title, '3笔订单待付款');
    expect(todos.first.subtitle, '最早: 2026-12-24 08:00');
    expect(todos.first.count, 3);
    expect(todos.first.priority, 'urgent');
    expect(todos.last.type, 'stock_warning');
  });

  test('7日趋势：GET sales-trend-daily?days=7 解析数组并支持空列表', () async {
    var call = 0;
    final sender = ScriptedHttpSender((req) async {
      expect(req.uri.path, '/api/admin/dashboard/sales-trend-daily');
      expect(req.uri.queryParameters['days'], '7');
      call++;
      if (call == 1) {
        return envelopeResponse(200, data: <dynamic>[
          <String, dynamic>{'date': '2026-12-23', 'salesAmount': 1200.5, 'orderCount': 4},
          <String, dynamic>{'date': '2026-12-24', 'salesAmount': 0, 'orderCount': 0},
        ]);
      }
      return envelopeResponse(200, data: <dynamic>[]);
    });
    final api = _apiWith(sender);
    final points = await api.fetchSalesTrend();
    expect(points.length, 2);
    expect(points.first.date, '2026-12-23');
    expect(points.first.amount, closeTo(1200.5, 1e-9));
    expect(points.first.orderCount, 4);
    expect(points.last.amount, 0);
    expect(await api.fetchSalesTrend(), isEmpty);
  });

  test('商品列表：GET /api/store/products 带 keyword/categoryId；records 映射并跳过无 skuId/重复行', () async {
    final sender = ScriptedHttpSender((req) async {
      expect(req.method, 'GET');
      expect(req.uri.path, '/api/store/products');
      expect(req.uri.queryParameters['keyword'], '茅台');
      expect(req.uri.queryParameters['categoryId'], '33');
      expect(req.uri.queryParameters.containsKey('page'), isFalse);
      expect(req.uri.queryParameters.containsKey('pageSize'), isFalse);
      expect(req.headers['Authorization'], 'Bearer token-abc');
      return envelopeResponse(200, data: <String, dynamic>{
        'records': <dynamic>[
          <String, dynamic>{
            'skuId': 101,
            'spuId': 201,
            'productName': '真实商品A',
            'skuName': '500ml',
            'barcode': '690123',
            'retailPrice': '12.50',
            'wholesalePrice': '10.00',
            'availableQty': 9,
          },
          <String, dynamic>{'spuId': 202, 'productName': '缺SKU行'},
          <String, dynamic>{'skuId': 101, 'spuId': 201, 'productName': '重复SKU行'},
          <String, dynamic>{
            'skuId': 102,
            'spuId': 203,
            'productName': '真实商品B',
            'skuName': '真实商品B',
            'retailPrice': 8,
            'wholesalePrice': 7,
            'availableQty': 0,
          },
        ],
      });
    });
    final page = await _apiWith(sender).fetchProducts(
      page: 1,
      pageSize: 20,
      keyword: '茅台',
      categoryId: 33,
    );
    expect(page.items.length, 2);
    expect(page.items.first.skuId, 101);
    expect(page.items.first.spuId, 201);
    expect(page.items.first.spuName, '真实商品A');
    expect(page.items.first.spec, '500ml');
    expect(page.items.first.retailPrice, closeTo(12.5, 1e-9));
    expect(page.items.first.wholesalePrice, closeTo(10, 1e-9));
    expect(page.items.first.availableQty, closeTo(9, 1e-9));
    expect(page.items.last.skuId, 102);
    expect(page.items.last.spec, '');
    expect(page.total, 2);
    expect(page.hasMore, isFalse);
  });

  test('商品列表：服务端 records 无分页 → 本地按 page/pageSize 切片，hasMore 基于真实返回总数', () async {
    final records = <Map<String, dynamic>>[
      for (var i = 1; i <= 5; i++)
        <String, dynamic>{
          'skuId': i,
          'spuId': 100 + i,
          'productName': '商品$i',
          'skuName': '规格$i',
          'retailPrice': '$i.00',
          'wholesalePrice': '$i.00',
          'availableQty': i,
        },
    ];
    final sender = ScriptedHttpSender((req) async {
      expect(req.uri.path, '/api/store/products');
      return envelopeResponse(200, data: <String, dynamic>{'records': records});
    });
    final api = _apiWith(sender);

    final p1 = await api.fetchProducts(page: 1, pageSize: 2);
    expect(p1.items.map((p) => p.skuId).toList(), <int>[1, 2]);
    expect(p1.total, 5);
    expect(p1.page, 1);
    expect(p1.hasMore, isTrue);

    final p3 = await api.fetchProducts(page: 3, pageSize: 2);
    expect(p3.items.map((p) => p.skuId).toList(), <int>[5]);
    expect(p3.hasMore, isFalse);

    final p4 = await api.fetchProducts(page: 4, pageSize: 2);
    expect(p4.items, isEmpty);
    expect(p4.hasMore, isFalse);
  });

  test('商品列表：空 records 返回空列表且无更多', () async {
    final sender = ScriptedHttpSender((req) async {
      expect(req.uri.path, '/api/store/products');
      return envelopeResponse(200, data: const <String, dynamic>{'records': <dynamic>[]});
    });
    final page = await _apiWith(sender).fetchProducts();
    expect(page.items, isEmpty);
    expect(page.total, 0);
    expect(page.hasMore, isFalse);
  });
  test('条码查询：GET by-barcode?barcode=... 命中与未命中', () async {
    var call = 0;
    final sender = ScriptedHttpSender((req) async {
      expect(req.uri.path, '/api/admin/products/by-barcode');
      expect(req.uri.queryParameters['barcode'], '690123');
      call++;
      if (call == 1) {
        return envelopeResponse(200, data: <String, dynamic>{
          'record': <String, dynamic>{
            'skuId': 301,
            'spuId': 401,
            'name': '条码命中商品',
            'retailPrice': 5.5,
            'wholesalePrice': 4.5,
            'availableQty': 2,
            'barcode': '690123',
          },
        });
      }
      return envelopeResponse(200, data: null);
    });
    final api = _apiWith(sender);
    final hit = await api.fetchProductByBarcode('690123');
    expect(hit, isNotNull);
    expect(hit!.skuId, 301);
    expect(hit.spuName, '条码命中商品');
    expect(hit.barcode, '690123');
    expect(await api.fetchProductByBarcode('690123'), isNull);
    expect(await api.fetchProductByBarcode('   '), isNull);
  });

  test('商品分类：GET /api/admin/products/categories 解析 id/name', () async {
    final sender = ScriptedHttpSender((req) async {
      expect(req.uri.path, '/api/admin/products/categories');
      return envelopeResponse(200, data: <String, dynamic>{
        'list': <dynamic>[
          <String, dynamic>{'id': 1, 'name': '酒水饮料'},
          <String, dynamic>{'id': 2, 'name': '休闲食品'},
          <String, dynamic>{'id': 0, 'name': '无效分类'},
        ],
      });
    });
    final categories = await _apiWith(sender).fetchCategories();
    expect(categories.map((c) => c.name).toList(), <String>['酒水饮料', '休闲食品']);
    expect(categories.first.id, 1);
  });

  test('我的：并行读取 /api/store/me 与 /api/store/info', () async {
    final paths = <String>[];
    final sender = ScriptedHttpSender((req) async {
      paths.add(req.uri.path);
      if (req.uri.path == '/api/store/me') {
        expect(req.headers['Authorization'], 'Bearer token-abc');
        return envelopeResponse(200, data: <String, dynamic>{
          'userId': 7,
          'realName': '张三',
          'storeId': 5,
          'role': 'ADMIN',
          'permissions': <String>['dashboard.view'],
          'menus': <String>['home', 'profile'],
        });
      }
      if (req.uri.path == '/api/store/info') {
        return envelopeResponse(200, data: <String, dynamic>{
          'storeName': '总部旗舰店',
          'storeAddress': '某路 1 号',
        });
      }
      return envelopeResponse(404, code: '404', msg: 'not found');
    });
    final profile = await _apiWith(sender).fetchProfile();
    expect(paths.toSet(), <String>{'/api/store/me', '/api/store/info'});
    expect(profile.realName, '张三');
    expect(profile.storeName, '总部旗舰店');
    expect(profile.role, 'ADMIN');
    expect(profile.storeId, 5);
    expect(profile.permissions, <String>['dashboard.view']);
    expect(profile.menus, <String>['home', 'profile']);
  });

  test('我的：/me 401 抛出未授权异常（不吞错、不伪造用户）', () async {
    final sender = ScriptedHttpSender((req) async {
      if (req.uri.path == '/api/store/me') {
        return envelopeResponse(401, code: '401', msg: '登录已过期');
      }
      return envelopeResponse(200, data: <String, dynamic>{'storeName': 'x'});
    });
    await expectLater(
      _apiWith(sender).fetchProfile(),
      throwsA(
        isA<ZxApiException>()
            .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue)
            .having((e) => e.message, 'message', '登录已过期'),
      ),
    );
  });

  test('我的：/api/store/info 失败时整体失败（不编造门店名）', () async {
    final sender = ScriptedHttpSender((req) async {
      if (req.uri.path == '/api/store/me') {
        return envelopeResponse(200, data: <String, dynamic>{
          'realName': '张三',
          'role': 'ADMIN',
        });
      }
      return envelopeResponse(403, code: '403', msg: '无权限');
    });
    await expectLater(
      _apiWith(sender).fetchProfile(),
      throwsA(
        isA<ZxApiException>().having((e) => e.kind, 'kind', ZxApiErrorKind.business),
      ),
    );
  });

  test('经营看板：未登录时不带 Authorization 且 401 向上抛出', () async {
    final sender = ScriptedHttpSender((req) async {
      expect(req.headers.containsKey('Authorization'), isFalse);
      return envelopeResponse(401, code: '401', msg: '登录已过期');
    });
    final api = _apiWith(sender, sessionStore: MemorySessionStorePort());
    await expectLater(
      api.fetchDashboard(),
      throwsA(isA<ZxApiException>().having((e) => e.isUnauthorized, 'isUnauthorized', isTrue)),
    );
  });
}
