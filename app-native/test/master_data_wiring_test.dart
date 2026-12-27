import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_auth_service.dart';
import 'package:zxform_engine/src/api/zx_master_api.dart';
import 'package:zxform_engine/src/api/zx_shell_api.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/pages/zx_main_shell.dart';
import 'package:zxform_engine/src/render/zx_member_detail_page.dart';
import 'package:zxform_engine/src/render/zx_product_detail_page.dart';
import 'package:zxform_engine/src/render/zx_supplier_detail_page.dart';
import 'package:zxform_engine/src/render/zx_supplier_list_page.dart';
import 'package:zxform_engine/src/splash/login_page.dart';
import 'package:zxform_engine/src/sync/sync_service.dart';

import 'support/zx_master_fixture.dart';
import 'support/zx_test_support.dart';

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

class _Env {
  _Env({
    required ZxHttpSender sender,
    Duration requestTimeout = const Duration(seconds: 15),
  }) {
    sessionStore = MemorySessionStorePort(initial: testSession());
    apiClient = ZxApiClient(
      config: ZxApiConfig(
        baseUrl: 'https://fixture.example.test',
        requestTimeout: requestTimeout,
      ),
      sessionStore: sessionStore,
      sender: sender,
      idGenerator: SequenceIdGenerator(),
      clock: FixedClockPort(DateTime.utc(2026, 12, 24)),
    );
    masterApi = ZxMasterApi(client: apiClient);
    auth = ZxAuthService(api: apiClient, sessionStore: sessionStore);
  }

  late final MemorySessionStorePort sessionStore;
  late final ZxApiClient apiClient;
  late final ZxMasterApi masterApi;
  late final ZxAuthService auth;
}

class _RecordingFixtureSender implements ZxHttpSender {
  final ZxMasterFixtureSender delegate = ZxMasterFixtureSender();
  final List<ZxHttpExchangeRequest> requests = [];

  @override
  Future<ZxHttpExchangeResponse> send(ZxHttpExchangeRequest request) {
    requests.add(request);
    return delegate.send(request);
  }
}

void main() {
  testWidgets('商品详情 401：清会话并回调登录页收口', (tester) async {
    _setView(tester);
    final env = _Env(
      sender: ZxMasterFixtureSender(
        overrides: <String,
            Future<ZxHttpExchangeResponse> Function(ZxHttpExchangeRequest)>{
          'GET /api/admin/products/20001': (_) async =>
              envelopeResponse(401, code: '401', msg: '登录已过期，请重新登录'),
        },
      ),
    );
    var expired = false;
    await tester.pumpWidget(MaterialApp(
      home: ZxProductDetailPage(
        productId: '20001',
        api: env.masterApi,
        authService: env.auth,
        onSessionExpired: () => expired = true,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    expect(expired, isTrue);
    expect((await env.sessionStore.read()).isSignedIn, isFalse);
    expect(env.auth.state.phase, ZxAuthPhase.signedOut);
  });

  testWidgets('商品详情 5xx：显示真实错误态并可重试成功', (tester) async {
    _setView(tester);
    final fallback = ZxMasterFixtureSender();
    var first = true;
    final sender = ScriptedHttpSender((req) async {
      if (req.method == 'GET' &&
          req.uri.path == '/api/admin/products/20001' &&
          first) {
        first = false;
        return envelopeResponse(500, code: '500', msg: '服务暂时不可用，请稍后重试');
      }
      return fallback.send(req);
    });
    final env = _Env(sender: sender);
    await tester.pumpWidget(MaterialApp(
      home: ZxProductDetailPage(
        productId: '20001',
        api: env.masterApi,
        authService: env.auth,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    expect(find.text('商品信息加载失败'), findsOneWidget);
    expect(find.text('服务暂时不可用，请稍后重试'), findsOneWidget);
    expect((await env.sessionStore.read()).isSignedIn, isTrue);
    expect(env.auth.state.phase, isNot(ZxAuthPhase.signedOut));

    await tester.tap(find.text('重试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('商品信息加载失败'), findsNothing);
    expect(find.text('已保存'), findsOneWidget);
    expect(find.text('基本信息'), findsWidgets);
  });

  testWidgets('商品详情 404：显示不存在空态', (tester) async {
    _setView(tester);
    final env = _Env(
      sender: ZxMasterFixtureSender(
        overrides: <String,
            Future<ZxHttpExchangeResponse> Function(ZxHttpExchangeRequest)>{
          'GET /api/admin/products/20001': (_) async =>
              envelopeResponse(404, code: '404', msg: '商品不存在或已失效'),
        },
      ),
    );
    await tester.pumpWidget(MaterialApp(
      home: ZxProductDetailPage(
        productId: '20001',
        api: env.masterApi,
        authService: env.auth,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    expect(find.text('商品不存在或已失效'), findsOneWidget);
    expect(find.text('商品信息加载失败'), findsNothing);
    expect((await env.sessionStore.read()).isSignedIn, isTrue);
  });

  testWidgets('会员详情 403：显示真实错误态且不清会话，重试成功', (tester) async {
    _setView(tester);
    final fallback = ZxMasterFixtureSender();
    var first = true;
    final sender = ScriptedHttpSender((req) async {
      if (req.method == 'GET' &&
          req.uri.path == '/api/store/members/3' &&
          first) {
        first = false;
        return envelopeResponse(403, code: '403', msg: '无权限查看该会员');
      }
      return fallback.send(req);
    });
    final env = _Env(sender: sender);
    await tester.pumpWidget(MaterialApp(
      home: ZxMemberDetailPage(
        memberId: 3,
        api: env.masterApi,
        authService: env.auth,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    expect(find.text('会员信息加载失败'), findsOneWidget);
    expect(find.text('无权限查看该会员'), findsOneWidget);
    expect((await env.sessionStore.read()).isSignedIn, isTrue);
    expect(env.auth.state.phase, isNot(ZxAuthPhase.signedOut));

    await tester.tap(find.text('重试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.text('会员信息加载失败'), findsNothing);
    expect(find.text('张先生'), findsWidgets);
  });

  testWidgets('供应商详情超时：显示超时提示且不清会话，重试成功', (tester) async {
    _setView(tester);
    final fallback = ZxMasterFixtureSender();
    final never = Completer<ZxHttpExchangeResponse>();
    var first = true;
    final sender = ScriptedHttpSender((req) async {
      if (req.method == 'GET' &&
          req.uri.path == '/api/admin/suppliers/2' &&
          first) {
        first = false;
        return never.future;
      }
      return fallback.send(req);
    });
    final env = _Env(
      sender: sender,
      requestTimeout: const Duration(milliseconds: 60),
    );
    await tester.pumpWidget(MaterialApp(
      home: ZxSupplierDetailPage(
        supplierId: 2,
        api: env.masterApi,
        authService: env.auth,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump();

    expect(find.text('供应商信息加载失败'), findsOneWidget);
    expect(find.text('请求超时，请检查网络后重试'), findsOneWidget);
    expect((await env.sessionStore.read()).isSignedIn, isTrue);

    await tester.tap(find.text('重试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.text('供应商信息加载失败'), findsNothing);
    expect(find.text('杭州华商供应链有限公司'), findsWidgets);
  });

  testWidgets('商品详情保存 5xx：保留编辑草稿并提示真实错误，不伪造已保存', (tester) async {
    _setView(tester);
    final fallback = ZxMasterFixtureSender();
    final sender = ScriptedHttpSender((req) async {
      if (req.method == 'PUT' && req.uri.path == '/api/admin/products/20001') {
        return envelopeResponse(500, code: '500', msg: '服务暂时不可用，请稍后重试');
      }
      return fallback.send(req);
    });
    final env = _Env(sender: sender);
    await tester.pumpWidget(MaterialApp(
      home: ZxProductDetailPage(
        productId: '20001',
        api: env.masterApi,
        authService: env.auth,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.text('已保存'), findsOneWidget);

    await tester.tap(find.text('修改'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.text('下架'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('下架'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('有 1 项改动未保存'), findsOneWidget);

    await tester.tap(find.text('保存'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('服务暂时不可用，请稍后重试'), findsOneWidget);
    expect(find.text('未保存'), findsOneWidget);
    expect(find.text('编辑中'), findsNothing);
    expect((await env.sessionStore.read()).isSignedIn, isTrue);
    // 清理 Toast 定时器
    await tester.pump(const Duration(seconds: 2));
  });

  test('18 个 golden 基线逐项核对：既有基线零变更 + 功能/首页/商品/AI/我的页新基线', () {
    const expected = <String, String>{
      'ai-page.png':
          'cb562e7e760165e55ccb6804c31fb6d18314587cd0c12805b0ecafe92c3357a3',
      'form-payment.png': '9b789df4d3df1cb9b2fd4357a67a4419c349f7a481cf1f3df3b7dbd60fda6173',
      'form-pur-return.png': '2557a45d61773845fa52dd7577a08f0bd1bea95d5ed819851466b8d4b5e00a8d',
      'form-purchase-inbound.png': '8e2da95634db598d93f6f55f82bf536714c10325cf330f85a08469ebbf1c7ea2',
      'form-purchase.png': 'c1b6b33a21df9898f582daeb4a2251cae156b0b76beb648232d0334a165def7b',
      'form-receipt.png': '682e36b17f0f645288b0abb1ebffbbefaeca38d0306f20398a09e9971fa3d2fe',
      'form-return.png': 'aee7088405cff6b06b49966b2522b5abe55b86b80d694caf8b76d3fc3338a26d',
      'form-sale.png': '4bca23bc73b42b29bc327f2696a8edaeeb12f7e2fd14ee594f77fa88d5a27e99',
      'functions-page.png': '2e7a53d2ed32fff28ffecf71039c3bcb34e51364479f43420d520c56f15ff915',
      'home-page.png': 'ecc8556c1dc9bb62372b722f630dd75f67acf5d23b65867e838dd40151b08cbd',
      'member-detail-new.png': '1ef323b9588100dd6312b6939b3dc62cdcaab27201f2cdc4f187e37cc4d4f717',
      'member-detail-view.png': '4758a991ab66ad61a45c07a74e89897d2ea0cbee8435804587936e0cd2ee0e0d',
      'order-detail.png': '850be5f28d39f0d978af1a8584f395454ebb82d67e29b767971489e02b5a4241',
      'orders-manage.png': 'bf800dea50357a9da606951bf7f12f51a6c2631aaad97e3fb2cc0fecae551473',
      'products-page.png': '41911f00e0ac5a242ba5c91e5ae3750385025cf7c792a0d478a4454d5b9d462d',
      'profile-page.png': '9ba761c48c1c8255d3c885c699c68cc2b820a4899adf900795cad74a70382a31',
      'supplier-detail-new.png': '7b0e88d1ee1c38c9dc087fdb94d4c8cc4873b5ac438fc368c37099b1e3e61efc',
      'supplier-detail-view.png': '2d9f0910ba18c4ffb41e520daa99d64a468c91b1f534d26ee5cbc8d724a2d11d',
    };
    final dir = Directory('test/goldens');
    final actual = <String, String>{};
    for (final f in dir.listSync().whereType<File>()) {
      if (!f.path.endsWith('.png')) continue;
      final name = f.path.split(Platform.pathSeparator).last;
      actual[name] = sha256.convert(f.readAsBytesSync()).toString();
    }
    expect(actual, expected);
  });

  testWidgets('R1 真实入口 401：主壳商品详情入口收到 401 后清会话并进入登录页', (tester) async {
    _setView(tester);
    final sender = ScriptedHttpSender((req) async {
      switch (req.uri.path) {
        case '/api/store/dashboard':
          return envelopeResponse(200, data: <String, dynamic>{
            'todayOrderCount': 1,
            'todaySalesAmount': 10.0,
            'monthSalesAmount': 100.0,
            'monthOrderCount': 2,
            'monthProfit': 5.0,
            'pendingDeliveryCount': 0,
            'pendingPickupCount': 0,
            'pendingPaymentCount': 0,
            'completedTodayCount': 0,
          });
        case '/api/admin/dashboard/todos':
          return envelopeResponse(200, data: <String, dynamic>{
            'total': 0,
            'items': <dynamic>[],
          });
        case '/api/admin/dashboard/sales-trend-daily':
          return envelopeResponse(200, data: <dynamic>[]);
        case '/api/store/products':
          return envelopeResponse(200, data: <String, dynamic>{
            'records': <dynamic>[
              <String, dynamic>{
                'skuId': 1,
                'spuId': 201,
                'productName': '酒水商品01',
                'skuName': '500ml',
                'categoryId': 1,
                'barcode': '691',
                'retailPrice': '12.5',
                'wholesalePrice': '11.5',
                'availableQty': 120,
              },
            ],
          });
        case '/api/admin/products/categories':
          return envelopeResponse(200, data: <String, dynamic>{
            'list': <dynamic>[
              <String, dynamic>{'id': 1, 'name': '酒水饮料'},
            ],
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
          return envelopeResponse(200, data: <String, dynamic>{'storeName': '总部旗舰店'});
        case '/api/admin/products/201':
          return envelopeResponse(401, code: '401', msg: '登录已过期，请重新登录');
        default:
          return envelopeResponse(200, data: <String, dynamic>{});
      }
    });
    final runtime = ZxAppRuntime.inMemory(
      sender: sender,
      apiConfig: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
    );
    addTearDown(runtime.dispose);
    addTearDown(ZxSyncBootstrap.resetForTest);
    await runtime.sessionStore.save(testSession(tenantId: 't-1'));
    ZxSyncBootstrap.setRuntimeForTest(runtime);
    await tester.pumpWidget(MaterialApp(
      home: ZxMainShell(
        initialTab: ZxTab.products,
        shellApi: ZxShellApi(client: runtime.apiClient),
        authService: runtime.auth,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('酒水商品01'), findsWidgets);
    await tester.tap(find.text('酒水商品01').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect((await runtime.sessionStore.read()).isSignedIn, isFalse);
    expect(find.byType(LoginPage), findsOneWidget);
  });

  testWidgets('真实入口 401：功能页供应商管理进入原生列表后才请求，401 清会话并进入登录页', (tester) async {
    _setView(tester);
    var armed = false;
    final seen = <String>[];
    final sender = ScriptedHttpSender((req) async {
      seen.add('${req.method} ${req.uri.path}');
      if (armed &&
          req.method == 'GET' &&
          req.uri.path == '/api/admin/suppliers') {
        return envelopeResponse(401, code: '401', msg: '登录已过期，请重新登录');
      }
      return envelopeResponse(200, data: <String, dynamic>{
        'records': <dynamic>[],
        'list': <dynamic>[],
      });
    });
    final runtime = ZxAppRuntime.inMemory(
      sender: sender,
      apiConfig: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
    );
    addTearDown(runtime.dispose);
    addTearDown(ZxSyncBootstrap.resetForTest);
    await runtime.sessionStore.save(testSession(tenantId: 't-1'));
    ZxSyncBootstrap.setRuntimeForTest(runtime);
    await tester.pumpWidget(MaterialApp(
      home: ZxMainShell(
        initialTab: ZxTab.functions,
        shellApi: ZxShellApi(client: runtime.apiClient),
        authService: runtime.auth,
      ),
      onGenerateRoute: (settings) {
        if (settings.name == '/pages-sub/product/suppliers/suppliers') {
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (pageContext) => ZxSupplierListPage(
              api: ZxMasterApi(client: runtime.apiClient),
              authService: runtime.auth,
              onSessionExpired: () {
                Navigator.of(pageContext).pushAndRemoveUntil(
                  MaterialPageRoute<void>(
                    builder: (_) => LoginPage(
                      onLoginSuccess: () {},
                    ),
                  ),
                  (route) => false,
                );
              },
            ),
          );
        }
        return null;
      },
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    // 点击前：仍已登录，供应商列表页尚未挂载，不提前发起列表请求。
    expect((await runtime.sessionStore.read()).isSignedIn, isTrue);
    expect(seen.where((e) => e == 'GET /api/admin/suppliers'), isEmpty);
    final tile = find.byKey(const ValueKey('function-entry-供应商管理'));
    expect(tile, findsOneWidget);
    await tester.ensureVisible(tile);
    await tester.pump(const Duration(milliseconds: 100));
    armed = true;
    await tester.tap(tile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(seen.where((e) => e == 'GET /api/admin/suppliers').length, 1);
    expect((await runtime.sessionStore.read()).isSignedIn, isFalse);
    expect(find.byType(LoginPage), findsOneWidget);
  });

  testWidgets('R2 商品保存：按 H5 契约提交 SPU 字段并重读生效，未 dirty 的标签/SKU 信息不重复提交', (tester) async {
    _setView(tester);
    final recorder = _RecordingFixtureSender();
    final env = _Env(sender: recorder);
    await tester.pumpWidget(MaterialApp(
      home: ZxProductDetailPage(
        productId: '20001',
        api: env.masterApi,
        authService: env.auth,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.tap(find.text('修改'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('商品品牌'));
    await tester.pump(const Duration(milliseconds: 200));
    final brandOption = find.byKey(const ValueKey('zx-drop-brand-飞天茅台'));
    await tester.ensureVisible(brandOption);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(brandOption);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('保存'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final putProducts = recorder.requests
        .where((r) =>
            r.method == 'PUT' && r.uri.path == '/api/admin/products/20001')
        .toList();
    expect(putProducts.length, 1);
    final body = decodeRequestBody(putProducts.single);
    expect(
      body.keys.toSet(),
      containsAll(<String>[
        'brand',
        'category',
        'mainImage',
        'isNew',
        'isRecommend',
        'enabled',
        'shelfLifeOn',
        'batchOn',
        'unit',
        'saleChannels',
      ]),
    );
    expect(body.containsKey('brandName'), isFalse);
    expect(body.containsKey('categoryId'), isFalse);
    expect(body.containsKey('marketingTags'), isFalse);
    expect(body.containsKey('barcode'), isFalse);
    expect(body.containsKey('description'), isFalse);
    expect(body['brand'], '飞天茅台');
    expect(body['category'], '酒水饮料');
    expect(body['mainImage'], '');
    expect(body['isNew'], isTrue);
    expect(body['isRecommend'], isFalse);
    expect(body['saleChannels'], <String>['STORE_RETAIL', 'MINIAPP_RETAIL']);

    expect(
      recorder.requests.where((r) => r.uri.path.endsWith('/marketing-tags')),
      isEmpty,
    );
    expect(
      recorder.requests.where((r) =>
          r.method == 'PUT' &&
          r.uri.path == '/api/admin/products/skus/10001'),
      isEmpty,
    );
    final reread = await env.masterApi.fetchProductDetail(20001);
    expect(reread.brandName, '飞天茅台');
    expect(reread.categoryName, '酒水饮料');
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('R2 商品保存：仅 dirty 的营销标签走独立端点，既有 SKU 箱规格不被清空', (tester) async {
    _setView(tester);
    final recorder = _RecordingFixtureSender();
    final env = _Env(sender: recorder);
    await tester.pumpWidget(MaterialApp(
      home: ZxProductDetailPage(
        productId: '20001',
        api: env.masterApi,
        authService: env.auth,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.tap(find.text('修改'));
    await tester.pump(const Duration(milliseconds: 300));
    final tagField = find.byWidgetPredicate((w) =>
        w is TextField && w.decoration?.hintText == '输入标签，回车添加');
    await tester.ensureVisible(tagField);
    await tester.enterText(tagField, '重点新品');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('保存'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final tagPuts = recorder.requests
        .where((r) =>
            r.method == 'PUT' &&
            r.uri.path == '/api/admin/products/20001/marketing-tags')
        .toList();
    expect(tagPuts.length, 1);
    final tagBody = decodeRequestBody(tagPuts.single);
    expect(tagBody['tags'], containsAll(<String>['新品推荐', '重点新品']));

    final putProducts = recorder.requests
        .where((r) =>
            r.method == 'PUT' && r.uri.path == '/api/admin/products/20001')
        .toList();
    expect(putProducts.length, 1);
    expect(decodeRequestBody(putProducts.single).containsKey('marketingTags'),
        isFalse);
    expect(
      recorder.requests.where((r) =>
          r.method == 'PUT' &&
          r.uri.path == '/api/admin/products/skus/10001'),
      isEmpty,
    );
    final reread = await env.masterApi.fetchProductDetail(20001);
    expect(reread.primarySku.boxUnit, '箱');
    expect(reread.primarySku.boxRatio, 6);
    expect(reread.marketingTags, contains('重点新品'));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('R3 供应商详情：历史单据与应付取自 purchase-orders/stats 并展示', (tester) async {
    _setView(tester);
    final sender = ZxMasterFixtureSender(
      overrides: <String,
          Future<ZxHttpExchangeResponse> Function(ZxHttpExchangeRequest)>{
        'GET /api/admin/suppliers/2/purchase-orders': (_) async =>
            envelopeResponse(200, data: <String, dynamic>{
              'records': <dynamic>[
                <String, dynamic>{
                  'order_no': 'PO-R3-1',
                  'supplier_id': 2,
                  'supplier_name': '杭州华商供应链有限公司',
                  'payable_amount': 266.6,
                  'unpaid_amount': 266.6,
                  'order_status': 'PENDING',
                  'created_at': '2026-12-24 09:30',
                },
              ],
              'total': 1,
              'page': 1,
              'pageSize': 50,
            }),
        'GET /api/admin/suppliers/2/stats': (_) async =>
            envelopeResponse(200, data: <String, dynamic>{
              'orderCount': 1,
              'totalAmount': 266.6,
            }),
      },
    );
    final env = _Env(sender: sender);
    await tester.pumpWidget(MaterialApp(
      home: ZxSupplierDetailPage(
        supplierId: 2,
        api: env.masterApi,
        authService: env.auth,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('历史单据（1）'), findsOneWidget);
    expect(find.text('PO-R3-1'), findsOneWidget);
    expect(find.text('待审核'), findsOneWidget);
    expect(find.text('2026-12-24 09:30'), findsWidgets);
    expect(find.text('¥266.60'), findsWidgets);
  });

  testWidgets('R4 会员等级使用真实配置：与示例不同时显示真实等级名/升级规则', (tester) async {
    _setView(tester);
    final sender = ZxMasterFixtureSender(
      overrides: <String,
          Future<ZxHttpExchangeResponse> Function(ZxHttpExchangeRequest)>{
        'GET /api/admin/members/levels/config': (_) async =>
            envelopeResponse(200, data: <dynamic>[
              <String, dynamic>{
                'id': 7,
                'levelName': '新客会员',
                'minPoints': 0,
                'maxPoints': 299,
                'discountRate': 1.0,
                'status': 'active',
              },
              <String, dynamic>{
                'id': 9,
                'levelName': '黑金会员',
                'minPoints': 500,
                'maxPoints': 99999,
                'discountRate': 0.85,
                'status': 'active',
              },
            ]),
      },
    );
    final env = _Env(sender: sender);
    await tester.pumpWidget(MaterialApp(
      home: ZxMemberDetailPage(
        memberId: 1,
        api: env.masterApi,
        authService: env.auth,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('新客会员'), findsWidgets);
    expect(
      find.text('升级规则（累计积分）：新客会员 0+　黑金会员 500+'),
      findsOneWidget,
    );
    expect(find.text('银牌会员'), findsNothing);
    expect(find.text('金牌会员'), findsNothing);
  });
}
