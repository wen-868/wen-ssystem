/// 混合 WebView 容器的纯 Dart 平台适配端口（不依赖 Android / iOS / HarmonyOS SDK，也不依赖任何 WebView 插件）。
///
/// 业务层、容器层与 Bridge 层只依赖本文件定义的抽象；Android 由
/// `android_webview_adapter.dart` 实现，后续 HarmonyOS/ArkWeb 实现同一契约即可替换。
library;

import 'dart:async';

/// 纯 Dart 导航决策（不依赖 WebView 插件，便于 HarmonyOS 替换实现）。
enum ZxNavigationDecision {
  navigate,
  prevent,

  /// 导航事件被拦截，由容器外部处理（如外链拦截、Bridge 分派）。
  intercepted,
}

/// WebView 容器可见状态（客户界面不出现离线/在线/本地/云端/同步状态词）。
enum ZxWebViewLoadState {
  loading,
  ready,
  empty,
  error,
}

/// URL 白名单/危险协议判定结果。
class ZxUrlVerdict {
  const ZxUrlVerdict({
    required this.allowed,
    this.code = 'OK',
    this.reason = '',
    this.isExternal = false,
  });

  final bool allowed;
  final String code;
  final String reason;
  final bool isExternal;

  static const ok = ZxUrlVerdict(allowed: true);
}

/// WebView 导航事件（由平台适配层上报给容器与策略层）。
class ZxWebViewNavigationEvent {
  const ZxWebViewNavigationEvent({
    required this.url,
    required this.isNavigationForMainFrame,
    this.httpStatus,
    this.errorCode,
    this.errorDescription,
  });

  final String url;
  final bool isNavigationForMainFrame;
  final int? httpStatus;
  final int? errorCode;
  final String? errorDescription;
}

/// WebView 加载生命周期事件类型（由平台适配层的真实加载回调上报）。
enum ZxWebViewLoadEventType { started, finished, error }

/// WebView 加载生命周期事件：映射 onPageStarted / onPageFinished / onWebResourceError。
///
/// 容器只依据这些真实加载事件在 loading → ready / error 之间切换，
/// 不再把「导航请求被允许」当作加载成功。
class ZxWebViewLoadEvent {
  const ZxWebViewLoadEvent({
    required this.type,
    required this.url,
    this.isMainFrame = true,
    this.errorCode,
    this.errorDescription,
  });

  final ZxWebViewLoadEventType type;
  final String url;

  /// 子资源（图片/脚本等）失败不应让整页进入 error；适配层过滤后仍保留标记。
  final bool isMainFrame;
  final int? errorCode;
  final String? errorDescription;
}

/// WebView 平台适配接口；唯一容器通过本接口驱动，不直接持有插件类。
abstract class ZxWebViewAdapter {
  Future<void> loadUrl(String url);
  Future<void> loadLocalBundle(String bundleKey);
  Future<void> reload();
  Future<bool> canGoBack();
  Future<void> goBack();

  /// 仅注入白名单上下文（由实现以固定模板序列化，不开放任意脚本执行）。
  Future<void> injectContext(Map<String, dynamic> whitelistedContext);

  /// 向页面投递一次结构化 Bridge 响应或事件。
  Future<void> postMessage(String channel, String payload);

  /// 绑定容器的导航决策函数：返回 `navigate` 放行，`prevent` 阻止，`intercepted` 外部已处理。
  void setNavigationDecide(
      FutureOr<ZxNavigationDecision> Function(ZxWebViewNavigationEvent)? decide);

  void setOnMessage(void Function(String channel, String payload)? listener);

  /// 绑定真实加载生命周期：started → loading；finished → ready；error → error/重试。
  void setOnLoadEvent(void Function(ZxWebViewLoadEvent event)? listener);

  /// 构建平台 Widget（由平台适配层提供，业务层不感知具体插件）。
  Object buildView();

  void dispose();
}

/// 受控短票据：不包含长期 refresh token / access token / CSRF / 密码 / 密钥。
class ZxShortTicket {
  const ZxShortTicket({
    required this.value,
    required this.issuedAt,
    required this.expiresAt,
    required this.tenantId,
    required this.storeId,
  });

  final String value;
  final DateTime issuedAt;
  final DateTime expiresAt;
  final String tenantId;
  final String storeId;

  bool isExpiredAt(DateTime now) => !now.isBefore(expiresAt);
}

/// 原生壳持有的会话上下文提供者（H5 不持久化长期凭证）。
abstract class ZxHybridSessionProvider {
  Future<ZxShortTicket?> issueShortTicket();
  Future<Map<String, dynamic>> whitelistedContext();
  Future<void> expireSession();
  String? get tenantId;
  String? get storeId;
}

/// 平台能力可用性（不绑定 Android；HarmonyOS 可独立实现同一契约）。
enum ZxCapabilityStatus {
  available,
  unavailable,
  unverified,
}

/// 统一平台能力接口：Android 先适配，未实现返回不可用，不返回假成功。
abstract class ZxPlatformCapabilityPort {
  Future<Map<String, ZxCapabilityStatus>> capabilityMatrix();
  Future<Map<String, dynamic>> invoke(String capability, Map<String, dynamic> args);
}

/// Bridge 响应错误码（稳定、跨端一致；不含敏感信息）。
abstract final class ZxBridgeErrors {
  static const ok = 'OK';
  static const notHandshaked = 'NOT_HANDSHAKED';
  static const unknownMethod = 'UNKNOWN_METHOD';
  static const versionMismatch = 'VERSION_MISMATCH';
  static const invalidArgument = 'INVALID_ARGUMENT';
  static const contextForbidden = 'CONTEXT_FORBIDDEN';
  static const capabilityUnavailable = 'UNAVAILABLE';
  static const timeout = 'TIMEOUT';
  static const cancelled = 'CANCELLED';
  static const unauthorized = 'UNAUTHORIZED';
  static const blockedUrl = 'BLOCKED_URL';
  static const internalError = 'INTERNAL_ERROR';

  /// 受控业务网关的错误语义（403/404/409/5xx/网络类，不伪造成功、不清合法会话）。
  static const forbidden = 'FORBIDDEN';
  static const notFound = 'NOT_FOUND';
  static const conflict = 'CONFLICT';
  static const serverError = 'SERVER_ERROR';
  static const network = 'NETWORK_ERROR';
}

/// 能力调用被服务端/会话判定为未授权时抛出（由分派器统一去重回调原生）。
class ZxBridgeUnauthorizedException implements Exception {
  const ZxBridgeUnauthorizedException([this.message = '登录已失效，请重新登录']);
  final String message;
}
