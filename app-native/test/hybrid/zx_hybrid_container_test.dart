/// 通用 WebView 容器 Widget 测试（Fake 适配器，不依赖 Android/WebView 插件）。
///
/// 状态机由适配器的真实加载生命周期回调（started/finished/error）驱动：
/// 导航请求被允许不再直接等于 ready；失败进入可重试 error；空入口进入 empty。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../lib/src/hybrid/bridge_protocol.dart';
import '../../lib/src/hybrid/hybrid_ports.dart';
import '../../lib/src/hybrid/webview_policy.dart';
import '../../lib/src/hybrid/zx_hybrid_container.dart';
import '../../lib/src/hybrid/zx_platform_capability_hub.dart';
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

/// 抛未授权异常的真实平台方法端口：经真实 ZxPlatformCapabilityHub 折叠为
/// `{available:false, code:UNAUTHORIZED}`，用于覆盖生产装配路径。
class _ThrowingPlatformPort implements ZxPlatformMethodPort {
  int calls = 0;
  @override
  Future<Map<String, dynamic>> invoke(
      String channel, String method, Map<String, dynamic> args) async {
    calls++;
    throw const ZxBridgeUnauthorizedException();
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

  testWidgets('初始 loading，导航放行与 onPageStarted 仍 loading，onPageFinished 才 ready', (tester) async {
    final adapter = FakeWebViewAdapter();
    final session = _FakeSession();
    final bridge = ZxBridgeDispatcher(capabilities: _FakeCaps(), session: session);
    await pumpContainer(tester, adapter: adapter, bridge: bridge, session: session,
        url: 'https://app.zhixiang.com/page');
    expect(find.byKey(const ValueKey('hybrid-loading')), findsOneWidget);
    expect(adapter.loadedUrls, <String>['https://app.zhixiang.com/page']);
    expect(find.byKey(const ValueKey('fake-webview-view')), findsNothing);

    final decision = await adapter.simulateNavigation('https://app.zhixiang.com/page');
    expect(decision, 'navigate');
    await tester.pump(const Duration(milliseconds: 50));
    // 关键：放行导航不等于加载成功，仍保持 loading。
    expect(find.byKey(const ValueKey('hybrid-loading')), findsOneWidget);
    expect(find.byKey(const ValueKey('fake-webview-view')), findsNothing);

    adapter.simulatePageStarted('https://app.zhixiang.com/page');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('hybrid-loading')), findsOneWidget);

    adapter.simulatePageFinished('https://app.zhixiang.com/page');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('hybrid-loading')), findsNothing);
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

  testWidgets('真实加载失败（onWebResourceError 主框架）进入 error，点击重试加载成功恢复 ready', (tester) async {
    final adapter = FakeWebViewAdapter();
    final session = _FakeSession();
    final bridge = ZxBridgeDispatcher(capabilities: _FakeCaps(), session: session);
    await pumpContainer(tester, adapter: adapter, bridge: bridge, session: session,
        url: 'https://app.zhixiang.com/page');
    adapter.simulatePageStarted('https://app.zhixiang.com/page');
    await tester.pump(const Duration(milliseconds: 50));
    adapter.simulateWebResourceError(
      errorCode: -2,
      description: 'net::ERR_NAME_NOT_RESOLVED',
      url: 'https://app.zhixiang.com/page',
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('hybrid-error')), findsOneWidget);
    expect(find.text('页面暂时无法打开'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.byKey(const ValueKey('fake-webview-view')), findsNothing);

    await tester.tap(find.text('重试'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(adapter.loadedUrls, <String>[
      'https://app.zhixiang.com/page',
      'https://app.zhixiang.com/page',
    ]);
    expect(find.byKey(const ValueKey('hybrid-loading')), findsOneWidget);

    adapter.simulatePageFinished('https://app.zhixiang.com/page');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('hybrid-error')), findsNothing);
    expect(find.byKey(const ValueKey('fake-webview-view')), findsOneWidget);
  });

  testWidgets('真机错误时序：主框架 error 后仍回调 onPageFinished（原生错误页），保持 error+重试而非被覆盖为 ready', (tester) async {
    final adapter = FakeWebViewAdapter();
    final session = _FakeSession();
    final bridge = ZxBridgeDispatcher(capabilities: _FakeCaps(), session: session);
    await pumpContainer(tester, adapter: adapter, bridge: bridge, session: session,
        url: 'https://app.zhixiang.com/page');
    adapter.simulatePageStarted('https://app.zhixiang.com/page');
    await tester.pump(const Duration(milliseconds: 50));
    adapter.simulateWebResourceError(
      errorCode: -2,
      description: 'net::ERR_EMPTY_RESPONSE',
      url: 'https://app.zhixiang.com/page',
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('hybrid-error')), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);

    // Android WebView 真机顺序：onReceivedError 后仍会 onPageFinished（加载原生错误页）。
    adapter.simulatePageFinished('https://app.zhixiang.com/page');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('hybrid-error')), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.byKey(const ValueKey('fake-webview-view')), findsNothing);

    // 点重试：重新 loading；新一次加载的 finished 才允许进入 ready。
    await tester.tap(find.text('重试'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('hybrid-loading')), findsOneWidget);
    adapter.simulatePageStarted('https://app.zhixiang.com/page');
    adapter.simulatePageFinished('https://app.zhixiang.com/page');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('hybrid-error')), findsNothing);
    expect(find.byKey(const ValueKey('fake-webview-view')), findsOneWidget);
  });

  testWidgets('loadUrl 同步抛错也进入 error，重试后恢复', (tester) async {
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
    expect(find.byKey(const ValueKey('hybrid-loading')), findsOneWidget);
    adapter.simulatePageFinished('https://app.zhixiang.com/page');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('fake-webview-view')), findsOneWidget);
  });

  testWidgets('子资源错误不覆盖已 ready 页面', (tester) async {
    final adapter = FakeWebViewAdapter();
    final session = _FakeSession();
    final bridge = ZxBridgeDispatcher(capabilities: _FakeCaps(), session: session);
    await pumpContainer(tester, adapter: adapter, bridge: bridge, session: session,
        url: 'https://app.zhixiang.com/page');
    adapter.simulatePageFinished('https://app.zhixiang.com/page');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('fake-webview-view')), findsOneWidget);

    adapter.simulateWebResourceError(
      errorCode: -6,
      description: 'net::ERR_CONNECTION_REFUSED',
      url: 'https://app.zhixiang.com/static/logo.png',
      isMainFrame: false,
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('hybrid-error')), findsNothing);
    expect(find.byKey(const ValueKey('fake-webview-view')), findsOneWidget);
  });

  testWidgets('空 URL 入口进入可达的 empty 状态，不加载也不误报错误', (tester) async {
    final adapter = FakeWebViewAdapter();
    final session = _FakeSession();
    final bridge = ZxBridgeDispatcher(capabilities: _FakeCaps(), session: session);
    await pumpContainer(tester, adapter: adapter, bridge: bridge, session: session,
        url: '   ');
    expect(adapter.loadedUrls, isEmpty);
    expect(adapter.loadedBundles, isEmpty);
    expect(find.byKey(const ValueKey('hybrid-empty')), findsOneWidget);
    expect(find.text('暂无内容'), findsOneWidget);
    expect(find.byKey(const ValueKey('hybrid-error')), findsNothing);
    expect(find.byKey(const ValueKey('hybrid-loading')), findsNothing);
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
    adapter.simulatePageFinished('https://app.zhixiang.com/page');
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
    adapter.simulatePageFinished('https://app.zhixiang.com/page');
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
    adapter.simulatePageFinished('https://app.zhixiang.com/page');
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

  testWidgets('真实 Hub 装配：capability 401 回原生清会话且两次 401 去重', (tester) async {
    final adapter = FakeWebViewAdapter();
    final session = _FakeSession();
    final port = _ThrowingPlatformPort();
    final hub = ZxPlatformCapabilityHub(platform: port);
    final bridge = ZxBridgeDispatcher(capabilities: hub, session: session);
    var expiredCalls = 0;
    await pumpContainer(tester, adapter: adapter, bridge: bridge, session: session,
        url: 'https://app.zhixiang.com/page',
        onSessionExpired: () => expiredCalls++);
    await adapter.simulateNavigation('https://app.zhixiang.com/page');
    adapter.simulatePageFinished('https://app.zhixiang.com/page');
    await tester.pump(const Duration(milliseconds: 50));

    final hs = jsonEncode(<String, dynamic>{
      'method': ZxBridgeMethodRegistry.handshake,
      'version': 1,
      'requestId': 'hs-1',
      'args': <String, dynamic>{'h5Version': 1},
    });
    adapter.simulateMessage('ZX_NATIVE_BRIDGE', hs);
    await tester.pump(const Duration(milliseconds: 50));

    // 生产装配路径：真实 Hub 把端口 401 折叠成 {available:false, code:UNAUTHORIZED}。
    // 两次调用快速连发，去抖窗口内只通知一次原生。
    for (final id in <String>['dial-1', 'dial-2']) {
      adapter.simulateMessage('ZX_NATIVE_BRIDGE', jsonEncode(<String, dynamic>{
        'method': ZxBridgeMethodRegistry.phoneDial,
        'version': 1,
        'requestId': id,
        'args': <String, dynamic>{'phoneNumber': '13800000000'},
      }));
    }
    await tester.pump(const Duration(milliseconds: 100));
    expect(port.calls, 2, reason: '两次请求都经真实 Hub 到端口');
    expect(session.expireCalls, 1, reason: '会话只清一次');
    expect(expiredCalls, 1, reason: 'onSessionExpired 只回调一次');
    expect(session.signedIn, isFalse, reason: '会话已被清掉');
    expect(session.tenantId, isNull);
    final last = jsonDecode(adapter.postedMessages.last) as Map<String, dynamic>;
    expect(last['ok'], isFalse);
    expect(last['code'], ZxBridgeErrors.unauthorized);
  });

  testWidgets('能力不可用返回 UNAVAILABLE，不伪造成功', (tester) async {
    final adapter = FakeWebViewAdapter();
    final session = _FakeSession();
    final bridge = ZxBridgeDispatcher(capabilities: _FakeCaps(), session: session);
    await pumpContainer(tester, adapter: adapter, bridge: bridge, session: session,
        url: 'https://app.zhixiang.com/page');
    await adapter.simulateNavigation('https://app.zhixiang.com/page');
    adapter.simulatePageFinished('https://app.zhixiang.com/page');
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

  testWidgets('H5 页头返回：有历史先走 WebView 返回，无历史关闭容器回上一页', (tester) async {
    final adapter = FakeWebViewAdapter()..canGoBackValue = true;
    final session = _FakeSession();
    final bridge = ZxBridgeDispatcher(capabilities: _FakeCaps(), session: session);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: TextButton(
              key: const ValueKey('open-hybrid'),
              onPressed: () => Navigator.of(ctx).push(
                MaterialPageRoute<void>(
                  builder: (_) => ZxHybridWebViewContainer(
                    url: 'https://app.zhixiang.com/page',
                    policy: _policy(),
                    adapter: adapter,
                    bridge: bridge,
                    session: session,
                    onSessionExpired: () {},
                  ),
                ),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const ValueKey('open-hybrid')));
    // loading 态有动画（CircularProgressIndicator），不能用 pumpAndSettle。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    adapter.simulatePageFinished('https://app.zhixiang.com/page');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(ZxHybridWebViewContainer), findsOneWidget);

    adapter.simulateMessage('ZX_NATIVE_BRIDGE', jsonEncode(<String, dynamic>{
      'method': ZxBridgeMethodRegistry.handshake,
      'version': 1,
      'requestId': 'hs-1',
      'args': <String, dynamic>{'h5Version': 1},
    }));
    await tester.pump(const Duration(milliseconds: 50));

    var seq = 0;
    Future<void> h5Back() async {
      adapter.simulateMessage('ZX_NATIVE_BRIDGE', jsonEncode(<String, dynamic>{
        'method': ZxBridgeMethodRegistry.navigationBack,
        'version': 1,
        'requestId': 'back-${seq++}',
        'args': <String, dynamic>{},
      }));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
    }

    // 有 WebView 历史：走 goBack，不关闭容器、不把用户送回 H5 首页。
    await h5Back();
    expect(adapter.goBackCount, 1);
    expect(find.byType(ZxHybridWebViewContainer), findsOneWidget);

    // 回到上一页后 finished 刷新 canGoBack；无历史时关闭容器回原生上一页。
    adapter.canGoBackValue = false;
    adapter.simulatePageFinished('https://app.zhixiang.com/page');
    await tester.pump(const Duration(milliseconds: 50));
    await h5Back();
    expect(adapter.goBackCount, 1, reason: '无历史时不应再调 WebView goBack');
    // 关闭容器在 post-frame 回调触发，随后还有路由 pop 过渡；多推几帧直至过渡结束。
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(ZxHybridWebViewContainer), findsNothing);
    expect(find.byKey(const ValueKey('open-hybrid')), findsOneWidget);
  });
}
