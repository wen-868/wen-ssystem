/// 混合容器装配（唯一装配入口）：把平台适配器、Bridge 分派器、会话提供者与策略注入通用容器。
///
/// 仅本文件引用 Android 适配实现；业务层与 Bridge 层只依赖自有端口。
library;

import 'package:material_ui/material_ui.dart';

import '../foundation/platform_ports.dart';
import 'android_webview_adapter.dart';
import 'bridge_protocol.dart';
import 'hybrid_session.dart';
import 'platform_method_channel_port.dart';
import 'webview_policy.dart';
import 'zx_hybrid_container.dart';
import 'zx_platform_capability_hub.dart';

/// 从编译期环境读取受控域名白名单（默认空 → fail-closed）。
/// 用法：--dart-define=ZX_HYBRID_ALLOWED_HOSTS=app.example.com,shop.example.com
ZxWebViewUrlPolicy hybridPolicyFromEnvironment() {
  const raw = String.fromEnvironment('ZX_HYBRID_ALLOWED_HOSTS', defaultValue: '');
  final hosts = raw
      .split(',')
      .map((e) => e.trim().toLowerCase())
      .where((e) => e.isNotEmpty)
      .toSet();
  return ZxWebViewUrlPolicy(
    allowedHosts: hosts,
    allowedBundlePrefixes: const <String>{'zx-bundle://assets/'},
  );
}

/// 构建唯一通用 WebView 容器的 Android 装配。
ZxHybridWebViewContainer buildAndroidHybridContainer({
  required String url,
  required SessionStorePort sessionStore,
  required VoidCallback onSessionExpired,
  ZxWebViewUrlPolicy? policy,
  void Function(String blockedUrl)? onExternalBlocked,
  String? title,
}) {
  final session = ZxNativeSessionProvider(
    store: sessionStore,
    clock: const SystemClockPort(),
  );
  final capabilities = ZxPlatformCapabilityHub(
    platform: const PlatformMethodChannelPort(),
  );
  final bridge = ZxBridgeDispatcher(
    capabilities: capabilities,
    session: session,
    onUnauthorized: onSessionExpired,
  );
  return ZxHybridWebViewContainer(
    url: url,
    policy: policy ?? hybridPolicyFromEnvironment(),
    adapter: AndroidWebViewAdapter(),
    bridge: bridge,
    session: session,
    onSessionExpired: onSessionExpired,
    onExternalBlocked: onExternalBlocked,
    title: title,
  );
}
