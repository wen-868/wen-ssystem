/// 受控 H5 页面路由表 / H5 基址解析 / fail-closed 入口测试。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../lib/src/api/zx_api_client.dart';
import '../../lib/src/foundation/memory_adapters.dart';
import '../../lib/src/hybrid/bridge_protocol.dart';
import '../../lib/src/hybrid/hybrid_pages.dart';
import '../../lib/src/hybrid/hybrid_ports.dart';
import '../../lib/src/hybrid/hybrid_runtime.dart';

void main() {
  test('路由表只登记 stock-warning 与本批 reconciliation → 后端真实 H5 路由', () {
    expect(ZxHybridPageRegistry.entries.length, 2);
    final spec = ZxHybridPageRegistry.byKey('stock-warning');
    expect(spec, isNotNull);
    expect(spec!.h5Route, 'pages-sub/product/stock-warning/stock-warning');
    final recon = ZxHybridPageRegistry.byKey('reconciliation');
    expect(recon, isNotNull);
    expect(recon!.h5Route, 'pages-sub/finance/reconciliation/reconciliation');
    expect(recon.title, '财务对账');
    expect(ZxHybridPageRegistry.byKey('unknown-page'), isNull);
    expect(
      ZxHybridPageRegistry.byH5Route(
          '/pages-sub/product/stock-warning/stock-warning'),
      isNotNull,
    );
    expect(
      ZxHybridPageRegistry.byH5Route(
          '/pages-sub/finance/reconciliation/reconciliation'),
      isNotNull,
    );
    expect(ZxHybridPageRegistry.byH5Route('pages/products/product-detail'),
        isNull);
  });

  test('H5 基址缺失 fail-closed，不回退任何硬编码地址', () {
    final t = resolveHybridH5Target(pageKey: 'stock-warning', baseUrl: '');
    expect(t.ok, isFalse);
    expect(t.url, isNull);
    expect(t.error, contains('未配置 H5 服务地址'));
    // 默认编译期环境（测试进程未 --dart-define）也必须是空 → fail-closed。
    expect(hybridH5BaseUrlFromEnvironment(), '');
  });

  test('H5 基址非法（http/带凭据/带查询/fragment）一律拒绝', () {
    for (final bad in <String>[
      'http://app.example.test',
      'https://user:pass@app.example.test',
      'https://app.example.test?next=x',
      'https://app.example.test/#/x',
      'not-a-url',
      'javascript:alert(1)',
    ]) {
      final t = resolveHybridH5Target(pageKey: 'stock-warning', baseUrl: bad);
      expect(t.ok, isFalse, reason: 'base=$bad');
      expect(t.url, isNull, reason: 'base=$bad');
    }
  });

  test('未登记页面即使基址合法也 fail-closed', () {
    final t = resolveHybridH5Target(
        pageKey: 'products-detail', baseUrl: 'https://app.example.test');
    expect(t.ok, isFalse);
    expect(t.error, contains('未在受控路由表中登记'));
  });

  test('合法基址解析为受控 URL，且派生白名单只允许该 https host', () {
    final t = resolveHybridH5Target(
      pageKey: 'stock-warning',
      baseUrl: 'https://app.example.test',
    );
    expect(t.ok, isTrue);
    expect(
      t.url,
      'https://app.example.test/?zxHybrid=1&zxPage=stock-warning#/pages-sub/product/stock-warning/stock-warning',
    );
    final policy = hybridPolicyFromH5BaseUrl('https://app.example.test');
    expect(policy.validate(t.url!).allowed, isTrue);
    expect(policy.validate('https://evil.example.test/x').allowed, isFalse);
    // http / 危险协议仍被拒。
    expect(
      policy.validate('http://app.example.test/?zxHybrid=1').allowed,
      isFalse,
    );
    expect(policy.validate('javascript:alert(1)').allowed, isFalse);
    // 非 https 基址派生空白名单。
    final noHost = hybridPolicyFromH5BaseUrl('http://app.example.test');
    expect(noHost.validate('http://app.example.test/x').allowed, isFalse);
  });

  test('reconciliation 解析为唯一受控 URL：zxHybrid=1 + 财务对账 H5 路由', () {
    final t = resolveHybridH5Target(
      pageKey: 'reconciliation',
      baseUrl: 'https://app.example.test',
    );
    expect(t.ok, isTrue);
    expect(
      t.url,
      'https://app.example.test/?zxHybrid=1&zxPage=reconciliation#/pages-sub/finance/reconciliation/reconciliation',
    );
    final policy = hybridPolicyFromH5BaseUrl('https://app.example.test');
    expect(policy.validate(t.url!).allowed, isTrue);
    expect(policy.validate('https://evil.example.test/x').allowed, isFalse);
  });

  test('动态 H5 长尾路由：只接受 pages/pages-sub，拒绝登录注册与路径注入', () {
    expect(
      normalizeHybridH5Route('/pages/functions/functions'),
      'pages/functions/functions',
    );
    expect(
      normalizeHybridH5Route(
        'pages-sub/marketing/member/member-list?keyword=%E5%BC%A0',
      ),
      'pages-sub/marketing/member/member-list?keyword=%E5%BC%A0',
    );
    for (final bad in <String>[
      '',
      'https://evil.example.test/pages/home/home',
      '/pages/login/login',
      '/pages/register/register',
      '/pages/../secret',
      '//evil.example.test/pages/home/home',
      'pages/home/home#frag',
      'pages/home/home\\evil',
    ]) {
      expect(normalizeHybridH5Route(bad), isNull, reason: bad);
    }
    final target = resolveHybridH5TargetByRoute(
      h5Route: 'pages-sub/admin/settings/settings',
      baseUrl: 'https://app.example.test',
    );
    expect(target.ok, isTrue);
    expect(
      target.url,
      'https://app.example.test/?zxHybrid=1&zxPage=pages-sub%2Fadmin%2Fsettings%2Fsettings#/pages-sub/admin/settings/settings',
    );
  });

  test('原生承接核心路由仅放行静态白名单，不接受外部 URL', () {
    expect(
      ZxHybridPageRegistry.normalizeNativeOwnedH5Path(
        '/pages/sales/returns?doc=pur_return',
      ),
      '/pages/sales/returns?doc=pur_return',
    );
    for (final bad in <String>[
      '',
      'https://evil.example.test/pages/sales/sales-create',
      '//evil.example.test/pages/sales/sales-create',
      '/pages/sales/sales-create/../secret',
      '/pages/sales/sales-create?x=1#frag',
      '/pages/functions/functions',
    ]) {
      expect(
        ZxHybridPageRegistry.normalizeNativeOwnedH5Path(bad),
        isNull,
        reason: bad,
      );
    }
  });

  test('navigation/open 只通过白名单回调触达原生页面，拒绝任意路径', () async {
    final store = MemorySessionStorePort();
    final api = ZxApiClient(config: const ZxApiConfig(), sessionStore: store);
    final navigated = <String>[];
    final handlers = buildHybridBusinessHandlers(
      pageKey: 'h5:pages/functions/functions',
      apiClient: api,
      sessionStore: store,
      onNavigateNative: (path) async {
        navigated.add(path);
        return true;
      },
    );
    final opened = await handlers[ZxBridgeMethodRegistry.navigationOpen]!(
      <String, dynamic>{'path': '/pages/orders/orders'},
    );
    expect(opened['available'], isTrue);
    expect(opened['handled'], isTrue);
    expect(navigated, <String>['/pages/orders/orders']);
    final rejected = await handlers[ZxBridgeMethodRegistry.navigationOpen]!(
      <String, dynamic>{'path': 'https://evil.example.test/x'},
    );
    expect(rejected['available'], isFalse);
    expect(rejected['code'], ZxBridgeErrors.invalidArgument);
  });

  testWidgets('基址未配置时入口展示可理解错误页（不是 WebView，也不假装加载成功）', (tester) async {
    final store = MemorySessionStorePort();
    final api = ZxApiClient(config: const ZxApiConfig(), sessionStore: store);
    await tester.pumpWidget(MaterialApp(
      home: buildAndroidHybridPage(
        pageKey: 'stock-warning',
        sessionStore: store,
        apiClient: api,
        onSessionExpired: () {},
      ),
    ));
    await tester.pump();
    expect(find.byType(ZxHybridUnavailablePage), findsOneWidget);
    expect(find.text('库存预警'), findsOneWidget);
    expect(find.textContaining('未配置 H5 服务地址'), findsOneWidget);
    expect(find.byKey(const ValueKey('hybrid-loading')), findsNothing);
  });

  testWidgets('未登记页面入口也 fail-closed，展示未登记错误', (tester) async {
    final store = MemorySessionStorePort();
    final api = ZxApiClient(config: const ZxApiConfig(), sessionStore: store);
    await tester.pumpWidget(MaterialApp(
      home: buildAndroidHybridPage(
        pageKey: 'some-other-page',
        sessionStore: store,
        apiClient: api,
        onSessionExpired: () {},
      ),
    ));
    await tester.pump();
    expect(find.textContaining('未在受控路由表中登记'), findsOneWidget);
  });

  testWidgets('财务对账基址未配置时同样 fail-closed，展示可理解错误页', (tester) async {
    final store = MemorySessionStorePort();
    final api = ZxApiClient(config: const ZxApiConfig(), sessionStore: store);
    await tester.pumpWidget(MaterialApp(
      home: buildAndroidHybridPage(
        pageKey: 'reconciliation',
        sessionStore: store,
        apiClient: api,
        onSessionExpired: () {},
      ),
    ));
    await tester.pump();
    expect(find.byType(ZxHybridUnavailablePage), findsOneWidget);
    expect(find.text('财务对账'), findsOneWidget);
    expect(find.textContaining('未配置 H5 服务地址'), findsOneWidget);
    expect(find.byKey(const ValueKey('hybrid-loading')), findsNothing);
  });

  group('隔离真机调试 loopback HTTP 受控入口（debug-only，默认关闭）', () {
    test('默认关闭：http loopback 仍被拒绝；debugBuild+flag 必须同时为 true 才启用', () {
      for (final base in <String>[
        'http://127.0.0.1:18080',
        'http://localhost:18080'
      ]) {
        final t =
            resolveHybridH5Target(pageKey: 'reconciliation', baseUrl: base);
        expect(t.ok, isFalse, reason: base);
      }
      expect(
          zxHybridDebugLoopbackAllowed(debugBuild: true, flag: false), isFalse);
      expect(
          zxHybridDebugLoopbackAllowed(debugBuild: false, flag: true), isFalse);
      expect(
          zxHybridDebugLoopbackAllowed(debugBuild: true, flag: true), isTrue);
      expect(zxHybridDebugLoopbackEnabled, isFalse,
          reason:
              '测试进程未传 --dart-define=ZX_HYBRID_DEBUG_LOOPBACK=true，必须 fail-closed');
    });

    test('显式允许时只接受 loopback http（127.0.0.1/localhost/::1），策略只允许该 host:port',
        () {
      for (final base in <String>[
        'http://127.0.0.1:18080',
        'http://localhost:18080',
        'http://[::1]:18080',
      ]) {
        final t = resolveHybridH5Target(
            pageKey: 'reconciliation',
            baseUrl: base,
            allowDebugLoopbackHttp: true);
        expect(t.ok, isTrue, reason: base);
        expect(t.url!, startsWith('$base/?zxHybrid=1&zxPage=reconciliation#/'));
        final p = hybridPolicyFromH5BaseUrl(base, allowDebugLoopbackHttp: true);
        expect(p.validate(t.url!).allowed, isTrue, reason: base);
        expect(
            p.validate(base.replaceFirst(':18080', ':19999')).allowed, isFalse,
            reason: '$base 只允许该 host:port');
        expect(p.validate('http://evil.example.test:18080/?zxHybrid=1').allowed,
            isFalse);
      }
    });

    test('debug loopback 例外不放宽非 loopback/危险协议/带凭据或 query/fragment', () {
      for (final bad in <String>[
        'http://192.168.1.50:18080',
        'http://10.0.0.2:18080',
        'http://evil.example.test:18080',
        'http://user:pass@127.0.0.1:18080',
        'http://127.0.0.1:18080?next=x',
        'http://127.0.0.1:18080/#/x',
      ]) {
        final t = resolveHybridH5Target(
            pageKey: 'reconciliation',
            baseUrl: bad,
            allowDebugLoopbackHttp: true);
        expect(t.ok, isFalse, reason: bad);
      }
      final p = hybridPolicyFromH5BaseUrl('http://127.0.0.1:18080',
          allowDebugLoopbackHttp: true);
      expect(p.validate('javascript:alert(1)').allowed, isFalse);
      expect(p.validate('data:text/html,x').allowed, isFalse);
      expect(p.validate('http://127.0.0.1:18080.evil.example.test/x').allowed,
          isFalse);
      // 未显式允许时策略仍是空白名单 + https-only。
      final strict = hybridPolicyFromH5BaseUrl('http://127.0.0.1:18080');
      expect(strict.validate('http://127.0.0.1:18080/?zxHybrid=1').allowed,
          isFalse);
    });
  });
}
