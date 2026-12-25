/// 受控 H5 页面路由表与 H5 基址解析（编译期配置，fail-closed）。
///
/// 只登记本卡许可的页面；H5 基址只能来自 `--dart-define=ZX_H5_BASE_URL`（默认仅 https；
/// 隔离环境真机调试可显式开启 debug-only loopback HTTP 入口，见下），未配置或配置非法时
/// 返回可理解错误，绝不回退硬编码生产地址。
library;

import 'package:flutter/foundation.dart' show kDebugMode;

/// 隔离环境真机调试的受控 loopback HTTP 入口（默认关闭）。
///
/// 必须同时满足：debug 构建（release 构建即使误传 define 也拒绝）+ 显式编译期开关
/// `--dart-define=ZX_HYBRID_DEBUG_LOOPBACK=true`；且只能是 http 的 loopback 主机
/// （127.0.0.1 / localhost / ::1）。不得放宽为任意 host、任意 HTTP 或生产域兜底。
const bool zxHybridDebugLoopbackFlag =
    bool.fromEnvironment('ZX_HYBRID_DEBUG_LOOPBACK', defaultValue: false);

bool zxIsLoopbackHostName(String host) {
  final h = host.toLowerCase();
  return h == '127.0.0.1' || h == 'localhost' || h == '::1';
}

/// debug 构建 + 显式开关同时满足时才允许；release 构建即使误传 define 也拒绝。
bool zxHybridDebugLoopbackAllowed({
  required bool debugBuild,
  bool flag = zxHybridDebugLoopbackFlag,
}) =>
    debugBuild && flag;

/// 当前构建是否允许 loopback HTTP 调试入口：必须同时满足 debug 构建 + 显式开关。
bool get zxHybridDebugLoopbackEnabled =>
    zxHybridDebugLoopbackAllowed(debugBuild: kDebugMode);

bool zxIsDebugLoopbackBaseUri(Uri uri, {required bool allowDebugLoopbackHttp}) {
  if (!allowDebugLoopbackHttp) return false;
  if (uri.scheme != 'http') return false;
  if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) return false;
  return zxIsLoopbackHostName(uri.host);
}

class ZxHybridPageSpec {
  const ZxHybridPageSpec({
    required this.key,
    required this.h5Route,
    required this.title,
  });

  /// 原生侧页面标识（受控路由表键）。
  final String key;

  /// H5 页面路由（uni-app pages.json 中的路径）。
  final String h5Route;

  /// 仅供原生不可用兜底页展示的标题；进入容器后由 H5 自带页头显示，避免双标题栏。
  final String title;
}

abstract final class ZxHybridPageRegistry {
  static const String stockWarningKey = 'stock-warning';
  static const String reconciliationKey = 'reconciliation';

  static const ZxHybridPageSpec stockWarning = ZxHybridPageSpec(
    key: stockWarningKey,
    h5Route: 'pages-sub/product/stock-warning/stock-warning',
    title: '库存预警',
  );

  static const ZxHybridPageSpec reconciliation = ZxHybridPageSpec(
    key: reconciliationKey,
    h5Route: 'pages-sub/finance/reconciliation/reconciliation',
    title: '财务对账',
  );

  /// 唯一受控页面表：本卡只登记「库存预警」与本批「财务对账」，不批量接其他页面。
  static const Map<String, ZxHybridPageSpec> entries = <String, ZxHybridPageSpec>{
    stockWarningKey: stockWarning,
    reconciliationKey: reconciliation,
  };

  static ZxHybridPageSpec? byKey(String key) => entries[key];

  static ZxHybridPageSpec? byH5Route(String route) {
    final normalized = route.startsWith('/') ? route.substring(1) : route;
    for (final entry in entries.values) {
      if (entry.h5Route == normalized) return entry;
    }
    return null;
  }
}

class ZxHybridH5Target {
  const ZxHybridH5Target({this.url, this.error});

  final String? url;
  final String? error;

  bool get ok => url != null && error == null;
}

/// H5 基址只允许来自编译期配置（默认空 → fail-closed）。
String hybridH5BaseUrlFromEnvironment() =>
    const String.fromEnvironment('ZX_H5_BASE_URL', defaultValue: '');

/// 把编译期基址 + 受控页面路由解析为唯一容器可加载的 HTTPS 地址
/// （仅当 `allowDebugLoopbackHttp` 显式为 true 且是 loopback http 时作受控调试例外）。
///
/// 基址缺失/非法（非 https/受控 loopback、带凭据/查询/fragment）或页面未登记 → fail-closed。
ZxHybridH5Target resolveHybridH5Target({
  required String pageKey,
  required String baseUrl,
  bool allowDebugLoopbackHttp = false,
}) {
  final spec = ZxHybridPageRegistry.byKey(pageKey);
  if (spec == null) {
    return const ZxHybridH5Target(error: '该页面未在受控路由表中登记，暂时无法打开');
  }
  final raw = baseUrl.trim();
  if (raw.isEmpty) {
    return const ZxHybridH5Target(error: '当前版本未配置 H5 服务地址，暂时无法打开该页面');
  }
  final uri = Uri.tryParse(raw);
  final loopbackHttp = uri != null &&
      zxIsDebugLoopbackBaseUri(uri,
          allowDebugLoopbackHttp: allowDebugLoopbackHttp);
  if (uri == null ||
      (uri.scheme != 'https' && !loopbackHttp) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return const ZxHybridH5Target(error: 'H5 服务地址配置无效，暂时无法打开该页面');
  }
  final base = raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
  // 受控参数告诉 H5 处于 App 混合容器内；业务路由走 hash（uni-app H5 默认路由模式）。
  final url =
      '$base/?zxHybrid=1&zxPage=${Uri.encodeQueryComponent(spec.key)}#/${spec.h5Route}';
  return ZxHybridH5Target(url: url);
}
