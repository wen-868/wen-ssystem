/// 通用 WebView 容器 Widget 测试（Fake 适配器，不依赖 Android/WebView 插件）。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../lib/src/hybrid/bridge_protocol.dart';
import '../../lib/src/hybrid/hybrid_ports.dart';
import '../../lib/src/hybrid/webview_policy.dart';
import '../../lib/src/hybrid/zx_hybrid_container.dart';
import '../support/fake_webview_adapter.dart';

class _FakeSession implements ZxHybridSessionProvider {
  int expireCalls = 0;
  bool signedIn = true;
  @override
  String? get tenantId => signedIn ? 't-1' : null;
  @override
  String? get storeId => signedIn ? 's-1' : null;
  @override
  Future<ZxShortTicket?> issueShortTicket() async => signedIn
      ? ZxShortTicket(
          value: 'short-ticket-1',
          issuedAt: DateTime.utc(2026, 12, 25),
          expiresAt: DateTime.utc(2026, 12, 25, 6),
          tenantId: 't-1',
          storeId: 's-1',
        )
      : null;
  @override
  Future<Map<String, dynamic>> whitelistedContext() async => <String, dynamic>{
        'theme': 'light',
        'priceDecimals': 2,
        'qtyDecimals': 2,
        'tenantId': 't-1',
        'storeId': 's-1',
        'locale': 'zh_CN',
        if (signedIn) 'shortTicket': 'short-ticket-1',
      };
  @override
  Future<void> expireSession() async {
    expireCalls++;
    signedIn = false;
  }
}

class _FakeCaps implements ZxPlatformCapabilityPort {
  bool throwUnauthorized = false;
  @override
  Future<Map<String, ZxCapabilityStatus>> capabilityMatrix() async => <String, ZxCapabilityStatus>{
        'phone.dial': ZxCapabilityStatus.available,
        'scanner.scan': ZxCapabilityStatus.available,
        'printer.print': ZxCapabilityStatus.unavailable,
      };
  @override
  Future<Map<String, dynamic>> invoke(String capability, Map<String, dynamic> args) async {
    if (throwUnauthorized) throw const ZxBridgeUnauthorizedException();
    return <String, dynamic>{'available': true, 'invoked': capability};
  }
}

ZxWebViewUrlPolicy _policy() => const ZxWebViewUrlPolicy(
      allowedHosts: <String>{'app.zhixiang.com'},
      allowedBundlePrefixes: <String>{'zx-bundle://assets/'},
    );

void main() {
  Future<void> pumpContainer(
    WidgetTester tester, {
    required FakeWebViewAdapter adapter,
    required ZxBridgeDispatcher bridge,
    required _FakeSession session,
    required String url,
    VoidCallback? onSessionExpired,
    void Function(String)? onExternalBlocked,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: ZxHybridWebViewContainer(
        url: url,
        policy: _policy(),
        adapter: adapter,
        bridge: bridge,
        session: session,
        onSessionExpired: onSessionExpired ?? () {},
        onExternalBlocked: onExternalBlocked,
      ),
    ));
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('初始 loading，导航成功进入 ready 并展示平台视图', (tester) async {
    final adapter = FakeWebViewAdapter();
    final session = _FakeSession();
    final bridge = ZxBridgeDispatcher(capabilities: _FakeCaps(), session: session);
    await pumpContainer(tester, adapter: adapter, bridge: bridge, session: session,
        url: 'https://app.zhixiang.com/page');
    expect(find.byKey(const ValueKey('hybrid-loading')), findsOneWidget);
    expect(adapter.loadedUrls, <String>['https://app.zhixiang.com/page']);
    final decision = await adapter.simulateNavigation('https://app.zhixiang.com/page');
    expect(decision, 'navigate');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('fake-webview-view')), findsOneWidget);
  });

  testWidgets('危险协议 URL 拒绝加载并进入 error 状态', (tester) async {
    final adapter = FakeWebViewAdapter();
    final session = _FakeSession();
    final bridge = ZxBridgeDispatcher(capabilities: _FakeCaps(), session: session);
    await pumpContainer(tester, adapter: adapter, bridge: bridge, session: session,
        url: 'javascript:alert(1)');
    expect(adapter.loadedUrls, isEmpty);
    expect(find.byKey(const ValueKey('hybrid-error')), findsOneWidget);
    expect(find.textContaining('DANGEROUS'), findsNothing);
  });

  testWidgets('未登记外链被拦截并回调 onExternalBlocked', (tester) async {
    final adapter = FakeWebViewAdapter();
    final session = _FakeSession();
    final bridge = ZxBridgeDispatcher(capabilities: _FakeCaps(), session: session);
    var blocked = 0;
    await pumpContainer(tester, adapter: adapter, bridge: bridge, session: session,
        url: 'https://evil.example.com/page',
        onExternalBlocked: (_) => blocked++);
    expect(adapter.loadedUrls, isEmpty);
    expect(blocked, 1);
    expect(find.byKey(const ValueKey('hybrid-error')), findsOneWidget);
  });

  testWidgets('加载失败显示 error，点击重试后重新加载', (tester) async {
    final adapter = FakeWebViewAdapter()..throwOnLoad = true;
    final session = _FakeSession();
    final bridge = ZxBridgeDispatcher(capabilities: _FakeCaps(), session: session);
    await pumpContainer(tester, adapter: adapter, bridge: bridge, session: session,
        url: 'https://app.zhixiang.com/page');
    expect(find.byKey(const ValueKey('hybrid-error')), findsOneWidget);
    adapter.throwOnLoad = false;
    await tester.tap(find.text('重试'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(adapter.loadedUrls, <String>['https://app.zhixiang.com/page']);
    await adapter.simulateNavigation('https://app.zhixiang.com/page');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('fake-webview-view')), findsOneWidget);
  });

  testWidgets('ready 后导航到未登记外链被 prevent 并回调', (tester) async {
    final adapter = FakeWebViewAdapter();
    final session = _FakeSession();
    final bridge = ZxBridgeDispatcher(capabilities: _FakeCaps(), session: session);
    var blocked = 0;
    await pumpContainer(tester, adapter: adapter, bridge: bridge, session: session,
        url: 'https://app.zhixiang.com/page',
        onExternalBlocked: (_) => blocked++);
    await adapter.simulateNavigation('https://app.zhixiang.com/page');
    await tester.pump(const Duration(milliseconds: 50));
    final decision = await adapter.simulateNavigation('https://evil.example.com/x');
    expect(decision, 'prevent');
    expect(blocked, 1);
  });

  testWidgets('受控上下文注入过滤长期凭据', (tester) async {
    final adapter = FakeWebViewAdapter();
    final session = _FakeSession();
    final bridge = ZxBridgeDispatcher(capabilities: _FakeCaps(), session: session);
    await pumpContainer(tester, adapter: adapter, bridge: bridge, session: session,
        url: 'https://app.zhixiang.com/page');
    expect(adapter.injectedContexts, isNotEmpty);
    final ctx = adapter.injectedContexts.first;
    expect(ctx['tenantId'], 't-1');
    expect(ctx['priceDecimals'], 2);
    expect(ctx.containsKey('accessToken'), isFalse);
    expect(ctx.containsKey('refreshToken'), isFalse);
    expect(ctx.containsKey('csrfToken'), isFalse);
  });

  testWidgets('返回键优先走 WebView 历史返回', (tester) async {
    final adapter = FakeWebViewAdapter()..canGoBackValue = true;
    final session = _FakeSession();
    final bridge = ZxBridgeDispatcher(capabilities: _FakeCaps(), session: session);
    await pumpContainer(tester, adapter: adapter, bridge: bridge, session: session,
        url: 'https://app.zhixiang.com/page');
    await adapter.simulateNavigation('https://app.zhixiang.com/page');
    await tester.pump(const Duration(milliseconds: 50));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 50));
    expect(adapter.goBackCount, 1);
  });

  testWidgets('Bridge 握手后经导航 URL 调用 phone/dial 并返回结构化响应', (tester) async {
    final adapter = FakeWebViewAdapter();
    final session = _FakeSession();
    final bridge = ZxBridgeDispatcher(capabilities: _FakeCaps(), session: session);
    await pumpContainer(tester, adapter: adapter, bridge: bridge, session: session,
        url: 'https://app.zhixiang.com/page');
    await adapter.simulateNavigation('https://app.zhixiang.com/page');
    await tester.pump(const Duration(milliseconds: 50));

    // 未握手直接调 dial → 拒绝 NOT_HANDSHAKED
    final r1 = await adapter.simulateNavigation(
        'zx://native/phone/dial?phoneNumber=13800000000');
    expect(r1, 'intercepted');
    final resp1 = jsonDecode(adapter.postedMessages.last) as Map<String, dynamic>;
    expect(resp1['ok'], isFalse);
    expect(resp1['code'], 'NOT_HANDSHAKED');

    // 握手
    final hs = ZxBridgeEnvelope(
        method: ZxBridgeMethodRegistry.handshake,
        version: 1,
        requestId: 'hs-1',
        args: <String, dynamic>{'h5Version': 1});
    adapter.simulateMessage('ZX_NATIVE_BRIDGE', jsonEncode(<String, dynamic>{
      'method': hs.method,
      'version': hs.version,
      'requestId': hs.requestId,
      'args': hs.args,
    }));
    await tester.pump(const Duration(milliseconds: 50));
    final hsResp = jsonDecode(adapter.postedMessages.last) as Map<String, dynamic>;
    expect(hsResp['ok'], isTrue);

    // 握手后调 dial → 成功
    await adapter.simulateNavigation('zx://native/phone/dial?phoneNumber=13800000000');
    final resp2 = jsonDecode(adapter.postedMessages.last) as Map<String, dynamic>;
    expect(resp2['ok'], isTrue);
    expect(resp2['data']['invoked'], 'phone.dial');
  });

  testWidgets('401 经 Bridge 回原生清会话且重复 401 去重', (tester) async {
    final adapter = FakeWebViewAdapter();
    final session = _FakeSession();
    final caps = _FakeCaps()..throwUnauthorized = true;
    final bridge = ZxBridgeDispatcher(capabilities: caps, session: session);
    var expiredCalls = 0;
    await pumpContainer(tester, adapter: adapter, bridge: bridge, session: session,
        url: 'https://app.zhixiang.com/page',
        onSessionExpired: () => expiredCalls++);
    await adapter.simulateNavigation('https://app.zhixiang.com/page');
    await tester.pump(const Duration(milliseconds: 50));

    final hs = jsonEncode(<String, dynamic>{
      'method': ZxBridgeMethodRegistry.handshake,
      'version': 1,
      'requestId': 'hs-1',
      'args': <String, dynamic>{'h5Version': 1},
    });
    adapter.simulateMessage('ZX_NATIVE_BRIDGE', hs);
    await tester.pump(const Duration(milliseconds: 50));

    // 触发两次 401（scanner/scan 能力抛未授权）
    adapter.simulateMessage('ZX_NATIVE_BRIDGE', jsonEncode(<String, dynamic>{
      'method': ZxBridgeMethodRegistry.scannerScan,
      'version': 1,
      'requestId': 'scan-1',
      'args': <String, dynamic>{},
    }));
    adapter.simulateMessage('ZX_NATIVE_BRIDGE', jsonEncode(<String, dynamic>{
      'method': ZxBridgeMethodRegistry.scannerScan,
      'version': 1,
      'requestId': 'scan-2',
      'args': <String, dynamic>{},
    }));
    await tester.pump(const Duration(milliseconds: 100));
    expect(session.expireCalls, 1);
    expect(expiredCalls, 1);
  });

  testWidgets('能力不可用返回 UNAVAILABLE，不伪造成功', (tester) async {
    final adapter = FakeWebViewAdapter();
    final session = _FakeSession();
    final bridge = ZxBridgeDispatcher(capabilities: _FakeCaps(), session: session);
    await pumpContainer(tester, adapter: adapter, bridge: bridge, session: session,
        url: 'https://app.zhixiang.com/page');
    await adapter.simulateNavigation('https://app.zhixiang.com/page');
    await tester.pump(const Duration(milliseconds: 50));
    adapter.simulateMessage('ZX_NATIVE_BRIDGE', jsonEncode(<String, dynamic>{
      'method': ZxBridgeMethodRegistry.handshake,
      'version': 1,
      'requestId': 'hs-1',
      'args': <String, dynamic>{'h5Version': 1},
    }));
    await tester.pump(const Duration(milliseconds: 50));
    adapter.simulateMessage('ZX_NATIVE_BRIDGE', jsonEncode(<String, dynamic>{
      'method': ZxBridgeMethodRegistry.printerPrint,
      'version': 1,
      'requestId': 'pr-1',
      'args': <String, dynamic>{'docNo': 'XS1'},
    }));
    await tester.pump(const Duration(milliseconds: 50));
    final resp = jsonDecode(adapter.postedMessages.last) as Map<String, dynamic>;
    expect(resp['ok'], isFalse);
    expect(resp['code'], ZxBridgeErrors.capabilityUnavailable);
  });
}
