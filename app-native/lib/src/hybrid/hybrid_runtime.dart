/// 混合容器装配（唯一装配入口）：把平台适配器、Bridge 分派器、会话提供者与策略注入通用容器。
///
/// 仅本文件引用 Android 适配实现；业务层与 Bridge 层只依赖自有端口。
library;

import 'package:material_ui/material_ui.dart';

import '../api/zx_api_client.dart';
import '../foundation/pay_qr_store.dart';
import '../foundation/platform_ports.dart';
import '../sync/sync_service.dart';
import 'android_webview_adapter.dart';
import 'bridge_protocol.dart';
import 'http_gateway.dart';
import 'hybrid_pages.dart';
import 'hybrid_ports.dart';
import 'hybrid_session.dart';
import 'platform_capabilities.dart';
import 'reconciliation_gateway.dart';
import 'stock_warning_gateway.dart';
import 'webview_policy.dart';
import 'zx_hybrid_container.dart';

/// 从编译期环境读取受控域名白名单（默认空 → fail-closed）。
/// 用法：--dart-define=ZX_HYBRID_ALLOWED_HOSTS=app.example.com,shop.example.com
ZxWebViewUrlPolicy hybridPolicyFromEnvironment() {
  const raw =
      String.fromEnvironment('ZX_HYBRID_ALLOWED_HOSTS', defaultValue: '');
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

/// 受控 H5 页面专用白名单：只允许编译期 `ZX_H5_BASE_URL` 的 host（默认 https；
/// 仅当 `allowDebugLoopbackHttp` 显式为 true 且是 loopback http 时接受该 host:port）。
ZxWebViewUrlPolicy hybridPolicyFromH5BaseUrl(
  String baseUrl, {
  bool allowDebugLoopbackHttp = false,
}) {
  final uri = Uri.tryParse(baseUrl.trim());
  if (uri == null) {
    return const ZxWebViewUrlPolicy(
      allowedHosts: <String>{},
      allowedBundlePrefixes: <String>{'zx-bundle://assets/'},
    );
  }
  final loopbackHttp = zxIsDebugLoopbackBaseUri(uri,
      allowDebugLoopbackHttp: allowDebugLoopbackHttp);
  final schemeOk = uri.scheme == 'https' || loopbackHttp;
  final host = schemeOk
      ? (uri.hasPort
          ? '${uri.host.toLowerCase()}:${uri.port}'
          : uri.host.toLowerCase())
      : '';
  return ZxWebViewUrlPolicy(
    allowedHosts: host.isEmpty ? const <String>{} : <String>{host},
    allowedBundlePrefixes: const <String>{'zx-bundle://assets/'},
    allowHttpsOnly: !loopbackHttp,
  );
}

/// 通用 H5 本机缓存（仅限 app-private KV 的专用前缀，隔离会话/队列等敏感键）。
Map<String, ZxBridgeBusinessHandler> _withHybridCacheHandlers(
  Map<String, ZxBridgeBusinessHandler> base, {
  KeyValueStorePort? storage,
}) {
  final kv = storage ?? ZxSyncBootstrap.defaultKv;
  final keyPattern = RegExp(r'^[A-Za-z0-9._-]{1,80}$');
  String? nativeKey(Object? raw) {
    final key = (raw ?? '').toString().trim();
    if (!keyPattern.hasMatch(key)) return null;
    return '${ZxPayQrStore.cachePrefix}$key';
  }

  return <String, ZxBridgeBusinessHandler>{
    ...base,
    ZxBridgeMethodRegistry.cacheGet: (args) async {
      final key = nativeKey(args['key']);
      if (key == null) {
        return <String, dynamic>{
          'available': false,
          'code': 'INVALID_ARGUMENT',
          'message': '缓存键无效',
        };
      }
      final value = await kv.read(key);
      return <String, dynamic>{
        'available': true,
        'found': value != null,
        'value': value ?? '',
      };
    },
    ZxBridgeMethodRegistry.cachePut: (args) async {
      final key = nativeKey(args['key']);
      final value = (args['value'] ?? '').toString();
      if (key == null || value.length > 700000) {
        return <String, dynamic>{
          'available': false,
          'code': 'INVALID_ARGUMENT',
          'message': '缓存内容无效或过大',
        };
      }
      await kv.write(key, value);
      return <String, dynamic>{'available': true, 'saved': true};
    },
  };
}

/// 构建唯一通用 WebView 容器的 Android 装配（既有 `/hybrid/webview` 受限入口沿用）。
ZxHybridWebViewContainer buildAndroidHybridContainer({
  required String url,
  required SessionStorePort sessionStore,
  required VoidCallback onSessionExpired,
  ZxWebViewUrlPolicy? policy,
  void Function(String blockedUrl)? onExternalBlocked,
  String? title,
  List<String> permissions = const <String>[],
  String realName = '',
  List<String> roles = const <String>[],
}) {
  final session = ZxNativeSessionProvider(
    store: sessionStore,
    clock: const SystemClockPort(),
    permissions: List<String>.unmodifiable(permissions),
    realName: realName,
    roles: List<String>.unmodifiable(roles),
  );
  // 与既有原生页面共用同一个 Hub/端口实例，避免两套平台调用语义漂移。
  final bridge = ZxBridgeDispatcher(
    capabilities: zxPlatformCapabilities,
    session: session,
    onUnauthorized: onSessionExpired,
    businessHandlers: _withHybridCacheHandlers(
      const <String, ZxBridgeBusinessHandler>{},
    ),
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

/// 按页面登记受控业务处理器：每个页面只暴露自己页面登记的语义化方法，
/// 不做任意 URL / HTTP 方法转发；共享的 Bridge 方法白名单仍是唯一入口。
Map<String, ZxBridgeBusinessHandler> buildHybridBusinessHandlers({
  required String pageKey,
  required ZxApiClient apiClient,
  required SessionStorePort sessionStore,
  Future<bool> Function(String path)? onNavigateNative,
}) {
  final handlers = <String, ZxBridgeBusinessHandler>{};
  if (pageKey == ZxHybridPageRegistry.stockWarningKey) {
    final stockWarning = ZxStockWarningGateway(
      api: apiClient,
      sessionStore: sessionStore,
    );
    handlers[ZxBridgeMethodRegistry.stockWarningList] = (args) =>
        stockWarning.invoke(ZxBridgeMethodRegistry.stockWarningList, args);
    handlers[ZxBridgeMethodRegistry.stockWarningConfigs] = (args) =>
        stockWarning.invoke(ZxBridgeMethodRegistry.stockWarningConfigs, args);
    handlers[ZxBridgeMethodRegistry.stockWarningSaveConfig] = (args) =>
        stockWarning.invoke(
            ZxBridgeMethodRegistry.stockWarningSaveConfig, args);
  }
  if (pageKey == ZxHybridPageRegistry.reconciliationKey) {
    final reconciliation = ZxReconciliationGateway(
      api: apiClient,
      sessionStore: sessionStore,
    );
    handlers[ZxBridgeMethodRegistry.reconciliationCustomerList] = (args) =>
        reconciliation.invoke(
            ZxBridgeMethodRegistry.reconciliationCustomerList, args);
    handlers[ZxBridgeMethodRegistry.reconciliationCustomerDetail] = (args) =>
        reconciliation.invoke(
            ZxBridgeMethodRegistry.reconciliationCustomerDetail, args);
    handlers[ZxBridgeMethodRegistry.reconciliationConfirmCustomer] = (args) =>
        reconciliation.invoke(
            ZxBridgeMethodRegistry.reconciliationConfirmCustomer, args);
    handlers[ZxBridgeMethodRegistry.reconciliationSupplierList] = (args) =>
        reconciliation.invoke(
            ZxBridgeMethodRegistry.reconciliationSupplierList, args);
    handlers[ZxBridgeMethodRegistry.reconciliationSupplierDetail] = (args) =>
        reconciliation.invoke(
            ZxBridgeMethodRegistry.reconciliationSupplierDetail, args);
    handlers[ZxBridgeMethodRegistry.reconciliationConfirmSupplier] = (args) =>
        reconciliation.invoke(
            ZxBridgeMethodRegistry.reconciliationConfirmSupplier, args);
  }
  // 通用受控 HTTP 转发：让完整 H5 页面（含未登记专用语义网关的页面）在容器内
  // 也能经原生会话调用后端 API；路径/方法/大小均 fail-closed 校验，鉴权由原生注入。
  final httpGateway = ZxHybridHttpGateway(
    api: apiClient,
    sessionStore: sessionStore,
  );
  handlers[ZxBridgeMethodRegistry.httpRequest] = httpGateway.invoke;
  if (onNavigateNative != null) {
    handlers[ZxBridgeMethodRegistry.navigationOpen] = (args) async {
      final normalized = ZxHybridPageRegistry.normalizeNativeOwnedH5Path(
        (args['path'] ?? '').toString(),
      );
      if (normalized == null) {
        return <String, dynamic>{
          'available': false,
          'handled': false,
          'code': ZxBridgeErrors.invalidArgument,
          'message': '不受支持的原生页面路径',
        };
      }
      final handled = await onNavigateNative(normalized);
      return <String, dynamic>{
        'available': handled,
        'handled': handled,
      };
    };
  }
  return handlers;
}

/// 受控 H5 页面入口（如「我的 → 库存预警」「我的 → 对账」）：只登记路由表内的页面，
/// 复用唯一 ZxHybridWebViewContainer；不新增第二个 WebView 容器。
///
/// - H5 基址仅来自编译期 `ZX_H5_BASE_URL`；未配置/非法 → fail-closed 可理解错误页；
/// - 原生侧真实会话注入由受控业务网关完成，H5 不接触长期凭据；
/// - `permissions` 为原生认证态持有的真实权限码（服务端下发），仅随白名单上下文交给 H5
///   既有权限门做按钮显隐，不是凭据、不参与鉴权；写操作始终由后端 requirePermission 校验；
/// - title 传 null：H5 自带页头，避免双标题栏。
Widget buildAndroidHybridPage({
  required String pageKey,
  required SessionStorePort sessionStore,
  required ZxApiClient apiClient,
  required VoidCallback onSessionExpired,
  List<String> permissions = const <String>[],
  String realName = '',
  List<String> roles = const <String>[],
  Future<bool> Function(String path)? onNavigateNative,
}) {
  final spec = ZxHybridPageRegistry.byKey(pageKey);
  final baseUrl = hybridH5BaseUrlFromEnvironment();
  // 仅在 debug 构建 + 显式编译期开关下允许 loopback http（隔离环境真机调试）；
  // 默认/release/任意其它 host 继续保持 https-only fail-closed。
  final allowDebugLoopbackHttp = zxHybridDebugLoopbackEnabled;
  final target = resolveHybridH5Target(
    pageKey: pageKey,
    baseUrl: baseUrl,
    allowDebugLoopbackHttp: allowDebugLoopbackHttp,
  );
  if (spec == null || !target.ok) {
    return ZxHybridUnavailablePage(
      title: spec?.title ?? '暂时无法打开',
      message: target.error ?? '该页面未在受控路由表中登记，暂时无法打开',
    );
  }
  final session = ZxNativeSessionProvider(
    store: sessionStore,
    clock: const SystemClockPort(),
    permissions: List<String>.unmodifiable(permissions),
    realName: realName,
    roles: List<String>.unmodifiable(roles),
  );
  final bridge = ZxBridgeDispatcher(
    capabilities: zxPlatformCapabilities,
    session: session,
    onUnauthorized: onSessionExpired,
    businessHandlers: _withHybridCacheHandlers(
      buildHybridBusinessHandlers(
        pageKey: pageKey,
        apiClient: apiClient,
        sessionStore: sessionStore,
        onNavigateNative: onNavigateNative,
      ),
    ),
  );
  return ZxHybridWebViewContainer(
    url: target.url!,
    policy: hybridPolicyFromH5BaseUrl(
      baseUrl,
      allowDebugLoopbackHttp: allowDebugLoopbackHttp,
    ),
    adapter: AndroidWebViewAdapter(),
    bridge: bridge,
    session: session,
    onSessionExpired: onSessionExpired,
    title: null,
  );
}

/// 动态受控 H5 长尾页面入口：与专用页面共用同一个 WebView 容器、Bridge 与原生会话，
/// 仅路由来自受控 pages/pages-sub 表，不接受任意 URL。
Widget buildAndroidHybridRoutePage({
  required String h5Route,
  required SessionStorePort sessionStore,
  required ZxApiClient apiClient,
  required VoidCallback onSessionExpired,
  List<String> permissions = const <String>[],
  String realName = '',
  List<String> roles = const <String>[],
  Future<bool> Function(String path)? onNavigateNative,
}) {
  final normalized = normalizeHybridH5Route(h5Route);
  final existing =
      normalized == null ? null : ZxHybridPageRegistry.byH5Route(normalized);
  final baseUrl = hybridH5BaseUrlFromEnvironment();
  final allowDebugLoopbackHttp = zxHybridDebugLoopbackEnabled;
  final target = resolveHybridH5TargetByRoute(
    h5Route: h5Route,
    baseUrl: baseUrl,
    allowDebugLoopbackHttp: allowDebugLoopbackHttp,
  );
  if (normalized == null || !target.ok) {
    return ZxHybridUnavailablePage(
      title: existing?.title ?? '暂时无法打开',
      message: target.error ?? '该页面路由无效，暂时无法打开',
    );
  }
  final session = ZxNativeSessionProvider(
    store: sessionStore,
    clock: const SystemClockPort(),
    permissions: List<String>.unmodifiable(permissions),
    realName: realName,
    roles: List<String>.unmodifiable(roles),
  );
  final pageKey = existing?.key ?? 'h5:$normalized';
  final bridge = ZxBridgeDispatcher(
    capabilities: zxPlatformCapabilities,
    session: session,
    onUnauthorized: onSessionExpired,
    businessHandlers: _withHybridCacheHandlers(
      buildHybridBusinessHandlers(
        pageKey: pageKey,
        apiClient: apiClient,
        sessionStore: sessionStore,
        onNavigateNative: onNavigateNative,
      ),
    ),
  );
  return ZxHybridWebViewContainer(
    url: target.url!,
    policy: hybridPolicyFromH5BaseUrl(
      baseUrl,
      allowDebugLoopbackHttp: allowDebugLoopbackHttp,
    ),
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
