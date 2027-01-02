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

  test('18 个 golden 基线逐项核对：主题中心统一后的视觉基线', () {
    const expected = <String, String>{
      'ai-page.png':
          'cea31dde8440db70e18d8cf7facf01247b34f2c41e19baf8074d5354d657eb00',
      'form-payment.png':
          'cf12adaa6cf6a3e474df23680a54845cf5f97a7d655ecde415c4facdca554fb2',
      'form-pur-return.png':
          '26a5b78258246cb15da052eb4b1d93a193b384c4da3afe876b085f44dd46fb93',
      'form-purchase-inbound.png':
          '5e14b934bfd639d567b951e4ac7add3f0e7aa33996445cf7192f067ef66e5f37',
      'form-purchase.png':
          'c52092c3390c5b9faddfe56485528fdd429fb37d52ac9639dec4901f4f558496',
      'form-receipt.png':
          '96315846edff8fdc5dd6f3d1d510736865952573c2e9bd0e63b18103bb9562c0',
      'form-return.png':
          'f10c22962046fae3ad45f621de4ecfe5ba117555b04bfe558bf19a0a0af57ac2',
      'form-sale.png':
          'b722c7024cfb137f52b0a528d8bd7921d7db496fe77688edba744dab1bc43d51',
      'functions-page.png':
          'b05ec3b774e035bf8a9d6f215c51ddfa317cb1328cbbf06f7ab0c3b022dabc00',
      'home-page.png':
          '03d2303d01efb9c3f233be191235d05f26c48622613df4b5ab46b077e7c1fa82',
      'member-detail-new.png':
          'b4b913ad130bcf2acc89cb3f75e214ea4f461a5474083c77728fb4975f9a3b87',
      'member-detail-view.png':
          '2607e2160896591a077d8f27096a39bad84c6ca422631c085a2ff38a419f565a',
      'order-detail.png':
          '003cc7adc37f913c2add32b535109cd2a10a845f6d1e110fa7f4a5955a087bd9',
      'orders-manage.png':
          '0ecece010f8642d47aa7ab510c12d4a2571d459e9aff6d5b544a70f7020190d2',
      'products-page.png':
          '0f8fda6fbf8cd0e36110717968bca951b1e349e492f22eccba8f652b72969764',
      'profile-page.png':
          '9f8c64b502e77696041b9dac297417dd543311cecebda52122ddbd03c40c9032',
      'supplier-detail-new.png':
          '310cc2ceeb1d70f52d2ebcc9e8aff5b23d75f546e9c2f6916c227c75e200afcd',
      'supplier-detail-view.png':
          '9c1b37b09fa2f146096fef7e854363310e106c0fcff28a7e72ed3f4e9b3ef1fc',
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
          return envelopeResponse(200,
              data: <String, dynamic>{'storeName': '总部旗舰店'});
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

  testWidgets('R2 商品保存：按 H5 契约提交 SPU 字段并重读生效，未 dirty 的标签/SKU 信息不重复提交',
      (tester) async {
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
          r.method == 'PUT' && r.uri.path == '/api/admin/products/skus/10001'),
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
    final tagField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '输入标签，回车添加');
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
          r.method == 'PUT' && r.uri.path == '/api/admin/products/skus/10001'),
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
