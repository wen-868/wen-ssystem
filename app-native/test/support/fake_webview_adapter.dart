/// 测试侧 Fake WebView 适配器：不依赖 Android/WebView 插件，驱动容器全部状态机逻辑。
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../lib/src/hybrid/hybrid_ports.dart';

class FakeWebViewAdapter implements ZxWebViewAdapter {
  final List<String> loadedUrls = <String>[];
  final List<String> loadedBundles = <String>[];
  final List<Map<String, dynamic>> injectedContexts = <Map<String, dynamic>>[];
  final List<String> postedMessages = <String>[];
  int reloadCount = 0;
  int goBackCount = 0;
  bool canGoBackValue = false;
  bool throwOnLoad = false;
  String? lastNavigationDecision;

  FutureOr<ZxNavigationDecision> Function(ZxWebViewNavigationEvent)? _decide;
  void Function(String channel, String payload)? _onMessage;
  void Function(ZxWebViewLoadEvent event)? _onLoadEvent;

  /// 模拟平台 onPageStarted。
  void simulatePageStarted(String url) {
    _onLoadEvent?.call(ZxWebViewLoadEvent(
      type: ZxWebViewLoadEventType.started,
      url: url,
    ));
  }

  /// 模拟平台 onPageFinished。
  void simulatePageFinished(String url) {
    _onLoadEvent?.call(ZxWebViewLoadEvent(
      type: ZxWebViewLoadEventType.finished,
      url: url,
    ));
  }

  /// 模拟平台 onWebResourceError（适配层映射后的纯 Dart 事件）。
  void simulateWebResourceError({
    required int errorCode,
    String description = '',
    String url = '',
    bool isMainFrame = true,
  }) {
    _onLoadEvent?.call(ZxWebViewLoadEvent(
      type: ZxWebViewLoadEventType.error,
      url: url,
      isMainFrame: isMainFrame,
      errorCode: errorCode,
      errorDescription: description,
    ));
  }

  /// 模拟平台层触发一次主框架导航，返回容器决策。
  Future<String> simulateNavigation(String url, {bool isMainFrame = true}) async {
    final decision = await _decide?.call(ZxWebViewNavigationEvent(
            url: url, isNavigationForMainFrame: isMainFrame)) ??
        ZxNavigationDecision.navigate;
    lastNavigationDecision = decision.name;
    return decision.name;
  }

  /// 模拟页面通过受控 JS 通道发送消息。
  void simulateMessage(String channel, String payload) {
    _onMessage?.call(channel, payload);
  }

  @override
  Future<void> loadUrl(String url) async {
    if (throwOnLoad) throw StateError('load failed');
    loadedUrls.add(url);
  }

  @override
  Future<void> loadLocalBundle(String bundleKey) async {
    loadedBundles.add(bundleKey);
  }

  @override
  Future<void> reload() async {
    reloadCount++;
  }

  @override
  Future<bool> canGoBack() async => canGoBackValue;

  @override
  Future<void> goBack() async {
    goBackCount++;
  }

  @override
  Future<void> injectContext(Map<String, dynamic> whitelistedContext) async {
    injectedContexts.add(Map<String, dynamic>.from(whitelistedContext));
  }

  @override
  Future<void> postMessage(String channel, String payload) async {
    postedMessages.add(payload);
  }

  @override
  void setNavigationDecide(
      FutureOr<ZxNavigationDecision> Function(ZxWebViewNavigationEvent)? decide) {
    _decide = decide;
  }

  @override
  void setOnMessage(void Function(String channel, String payload)? listener) {
    _onMessage = listener;
  }

  @override
  void setOnLoadEvent(void Function(ZxWebViewLoadEvent event)? listener) {
    _onLoadEvent = listener;
  }

  @override
  Object buildView() => const SizedBox(key: ValueKey('fake-webview-view'));

  @override
  void dispose() {
    _decide = null;
    _onMessage = null;
    _onLoadEvent = null;
  }
}
