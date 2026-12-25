/// 混合容器装配（唯一装配入口）：把平台适配器、Bridge 分派器、会话提供者与策略注入通用容器。
///
/// 仅本文件引用 Android 适配实现；业务层与 Bridge 层只依赖自有端口。
library;

import 'package:material_ui/material_ui.dart';

import '../api/zx_api_client.dart';
import '../foundation/platform_ports.dart';
import 'android_webview_adapter.dart';
import 'bridge_protocol.dart';
import 'hybrid_pages.dart';
import 'hybrid_session.dart';
import 'platform_capabilities.dart';
import 'stock_warning_gateway.dart';
import 'webview_policy.dart';
import 'zx_hybrid_container.dart';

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

/// 受控 H5 页面专用白名单：只允许编译期 `ZX_H5_BASE_URL` 的 host（https）。
ZxWebViewUrlPolicy hybridPolicyFromH5BaseUrl(String baseUrl) {
  final uri = Uri.tryParse(baseUrl.trim());
  final host =
      (uri != null && uri.scheme == 'https') ? uri.host.toLowerCase() : '';
  return ZxWebViewUrlPolicy(
    allowedHosts: host.isEmpty ? const <String>{} : <String>{host},
    allowedBundlePrefixes: const <String>{'zx-bundle://assets/'},
  );
}

/// 构建唯一通用 WebView 容器的 Android 装配（既有 `/hybrid/webview` 受限入口沿用）。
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
  // 与既有原生页面共用同一个 Hub/端口实例，避免两套平台调用语义漂移。
  final bridge = ZxBridgeDispatcher(
    capabilities: zxPlatformCapabilities,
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

/// 受控 H5 页面入口（如「我的 → 库存预警」）：只登记路由表内的页面，
/// 复用唯一 ZxHybridWebViewContainer；不新增第二个 WebView 容器。
///
/// - H5 基址仅来自编译期 `ZX_H5_BASE_URL`；未配置/非法 → fail-closed 可理解错误页；
/// - 原生侧真实会话注入由受控业务网关完成，H5 不接触长期凭据；
/// - title 传 null：H5 自带页头，避免双标题栏。
Widget buildAndroidHybridPage({
  required String pageKey,
  required SessionStorePort sessionStore,
  required ZxApiClient apiClient,
  required VoidCallback onSessionExpired,
}) {
  final spec = ZxHybridPageRegistry.byKey(pageKey);
  final baseUrl = hybridH5BaseUrlFromEnvironment();
  final target = resolveHybridH5Target(pageKey: pageKey, baseUrl: baseUrl);
  if (spec == null || !target.ok) {
    return ZxHybridUnavailablePage(
      title: spec?.title ?? '暂时无法打开',
      message: target.error ?? '该页面未在受控路由表中登记，暂时无法打开',
    );
  }
  final session = ZxNativeSessionProvider(
    store: sessionStore,
    clock: const SystemClockPort(),
  );
  final gateway = ZxStockWarningGateway(
    api: apiClient,
    sessionStore: sessionStore,
  );
  final bridge = ZxBridgeDispatcher(
    capabilities: zxPlatformCapabilities,
    session: session,
    onUnauthorized: onSessionExpired,
    businessHandlers: <String, ZxBridgeBusinessHandler>{
      ZxBridgeMethodRegistry.stockWarningList: (args) =>
          gateway.invoke(ZxBridgeMethodRegistry.stockWarningList, args),
      ZxBridgeMethodRegistry.stockWarningConfigs: (args) =>
          gateway.invoke(ZxBridgeMethodRegistry.stockWarningConfigs, args),
      ZxBridgeMethodRegistry.stockWarningSaveConfig: (args) =>
          gateway.invoke(ZxBridgeMethodRegistry.stockWarningSaveConfig, args),
    },
  );
  return ZxHybridWebViewContainer(
    url: target.url!,
    policy: hybridPolicyFromH5BaseUrl(baseUrl),
    adapter: AndroidWebViewAdapter(),
    bridge: bridge,
    session: session,
    onSessionExpired: onSessionExpired,
    title: null,
  );
}

/// 基址未配置 / 路由未登记时的 fail-closed 兜底页（不是 WebView，不伪造加载成功）。
class ZxHybridUnavailablePage extends StatelessWidget {
  const ZxHybridUnavailablePage({
    super.key,
    required this.title,
    required this.message,
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title), centerTitle: true),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.error_outline, size: 44),
                const SizedBox(height: 12),
                Text(
                  message,
                  key: const ValueKey('hybrid-unavailable-message'),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('返回'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
