import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_auth_service.dart';
import 'package:zxform_engine/src/api/zx_master_api.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/render/zx_member_detail_page.dart';
import 'package:zxform_engine/src/render/zx_product_detail_page.dart';
import 'package:zxform_engine/src/render/zx_supplier_detail_page.dart';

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

  test('13 个既有 golden 视觉基线字节哈希零变更', () {
    const expected = <String, String>{
      'form-payment.png': '9b789df4d3df1cb9b2fd4357a67a4419c349f7a481cf1f3df3b7dbd60fda6173',
      'form-pur-return.png': '2557a45d61773845fa52dd7577a08f0bd1bea95d5ed819851466b8d4b5e00a8d',
      'form-purchase-inbound.png': '8e2da95634db598d93f6f55f82bf536714c10325cf330f85a08469ebbf1c7ea2',
      'form-purchase.png': 'c1b6b33a21df9898f582daeb4a2251cae156b0b76beb648232d0334a165def7b',
      'form-receipt.png': '682e36b17f0f645288b0abb1ebffbbefaeca38d0306f20398a09e9971fa3d2fe',
      'form-return.png': 'aee7088405cff6b06b49966b2522b5abe55b86b80d694caf8b76d3fc3338a26d',
      'form-sale.png': '4bca23bc73b42b29bc327f2696a8edaeeb12f7e2fd14ee594f77fa88d5a27e99',
      'member-detail-new.png': '1ef323b9588100dd6312b6939b3dc62cdcaab27201f2cdc4f187e37cc4d4f717',
      'member-detail-view.png': '4758a991ab66ad61a45c07a74e89897d2ea0cbee8435804587936e0cd2ee0e0d',
      'order-detail.png': '850be5f28d39f0d978af1a8584f395454ebb82d67e29b767971489e02b5a4241',
      'orders-manage.png': 'bf800dea50357a9da606951bf7f12f51a6c2631aaad97e3fb2cc0fecae551473',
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
}
