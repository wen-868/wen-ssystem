/// Android 平台 WebView 适配层（唯一通用容器的 Android 实现）。
///
/// 业务 Dart 层、容器层与 Bridge 层不直接引用本文件，只通过
/// `ZxWebViewAdapter` 抽象依赖；后续 HarmonyOS/ArkWeb 可替换此文件，
/// 无需改动容器与 Bridge。
///
/// 安全边界：
/// - JavaScript 仅用于固定模板的上下文注入与 Bridge 响应投递，
///   不开放通用 eval 或任意脚本执行；
/// - 所有 URL 由容器层按 `ZxWebViewUrlPolicy` 校验，本适配层只负责执行
///   已通过校验的加载；
/// - 危险协议（javascript:/data:/file:/intent:...）在容器层被拦截，
///   本层不再处理。
library android_webview_adapter;

import 'dart:async';
import 'dart:io';

import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'hybrid_ports.dart';
import 'platform_capabilities.dart';

/// Android 实现：封装 `webview_flutter` 的 `WebViewController` 与
/// `WebViewWidget`。容器层通过 `ZxWebViewAdapter` 持有，不知具体类。
class AndroidWebViewAdapter implements ZxWebViewAdapter {
  AndroidWebViewAdapter({
    this.javaScriptMode = JavaScriptMode.unrestricted,
  }) : _controller = WebViewController() {
    _controller.setJavaScriptMode(javaScriptMode);
    _controller.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: _onNavigationRequest,
        // 真实加载生命周期：容器据此驱动 loading/ready/error/retry。
        onPageStarted: _onPageStarted,
        onPageFinished: _onPageFinished,
        onWebResourceError: _onWebResourceError,
      ),
    );
    _bindFileSelector();
  }

  /// 让混合容器内的 H5 `<input type="file">` / `uni.chooseImage` 真正打开系统选择器。
  ///
  /// `webview_flutter_android` 默认返回空列表（等于静默取消文件选择）。这里复用既有
  /// `filePicker.pick` 统一平台能力（真实 ACTION_OPEN_DOCUMENT），把选中项的
  /// `content://` URI 回填给 WebView；不伪造路径或成功态。
  void _bindFileSelector() {
    final platform = _controller.platform;
    if (platform is! AndroidWebViewController) return;
    unawaited(platform.setOnShowFileSelector((params) async {
      final accept = params.acceptTypes.join(',');
      final result = await zxPlatformCapabilities.invoke(
        'filePicker.pick',
        <String, dynamic>{'accept': accept},
      );
      return mapFileSelectorUris(result);
    }));
  }

  /// 平台能力结果 → WebView FileChooser 需要的 URI 列表（纯函数，便于单测）。
  static List<String> mapFileSelectorUris(Map<String, dynamic> result) {
    if (result['available'] == false) return const <String>[];
    final uri = (result['uri'] ?? '').toString().trim();
    if (uri.isEmpty) return const <String>[];
    return <String>[uri];
  }

  final WebViewController _controller;
  final JavaScriptMode javaScriptMode;
  FutureOr<ZxNavigationDecision> Function(ZxWebViewNavigationEvent)?
      _decideNavigation;
  void Function(String channel, String payload)? _onMessage;
  void Function(ZxWebViewLoadEvent event)? _onLoadEvent;

  /// 容器绑定导航决策函数：返回 `navigate` 即放行，`prevent` 则阻止导航；
  /// Bridge URL 由容器拦截并不再进入 WebView。
  @override
  void setNavigationDecide(
      FutureOr<ZxNavigationDecision> Function(ZxWebViewNavigationEvent)?
          decide) {
    _decideNavigation = decide;
  }

  @override
  void setOnMessage(void Function(String channel, String payload)? listener) {
    _onMessage = listener;
    _controller.addJavaScriptChannel(
      'ZX_NATIVE_BRIDGE',
      onMessageReceived: (message) {
        _onMessage?.call('ZX_NATIVE_BRIDGE', message.message);
      },
    );
  }

  @override
  void setOnLoadEvent(void Function(ZxWebViewLoadEvent event)? listener) {
    _onLoadEvent = listener;
  }

  void _onPageStarted(String url) {
    _onLoadEvent?.call(ZxWebViewLoadEvent(
      type: ZxWebViewLoadEventType.started,
      url: url,
    ));
  }

  void _onPageFinished(String url) {
    _onLoadEvent?.call(ZxWebViewLoadEvent(
      type: ZxWebViewLoadEventType.finished,
      url: url,
    ));
  }

  void _onWebResourceError(WebResourceError error) {
    final event = mapWebResourceError(error);
    if (event != null) _onLoadEvent?.call(event);
  }

  /// 把 webview_flutter 的 WebResourceError 映射为纯 Dart 加载事件。
  /// 子资源（isForMainFrame == false）失败不影响整页，返回 null 由调用方忽略。
  static ZxWebViewLoadEvent? mapWebResourceError(WebResourceError error) {
    if (error.isForMainFrame == false) return null;
    return ZxWebViewLoadEvent(
      type: ZxWebViewLoadEventType.error,
      url: error.url ?? '',
      isMainFrame: true,
      errorCode: error.errorCode,
      errorDescription: error.description,
    );
  }

  Future<NavigationDecision> _onNavigationRequest(
      NavigationRequest request) async {
    final event = ZxWebViewNavigationEvent(
      url: request.url,
      isNavigationForMainFrame: request.isMainFrame,
    );
    final decision = await _decideNavigation?.call(event);
    if (decision == ZxNavigationDecision.navigate) {
      return NavigationDecision.navigate;
    }
    return NavigationDecision.prevent;
  }

  static String _escapeJsString(String s) {
    // 固定模板注入：仅转义反斜杠、换行/行分隔符与引号，不执行任意脚本。
    return s
        .replaceAll('\\', '\\\\')
        .replaceAll('\r', '\\r')
        .replaceAll('\n', '\\n')
        .replaceAll('\u2028', '\\u2028')
        .replaceAll('\u2029', '\\u2029')
        .replaceAll("'", "\\'");
  }

  /// 固定模板注入白名单上下文（不含 token/密码/密钥，由容器层预过滤）。
  Future<void> injectContext(Map<String, dynamic> whitelistedContext) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError(
          'AndroidWebViewAdapter only supports Android in this stage');
    }
    final json = _jsonEncodeSafe(whitelistedContext);
    await _controller.runJavaScript("window.__ZX_CONTEXT__ = $json;");
  }

  @override
  Future<void> loadUrl(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || uri.scheme.isEmpty) {
      throw ArgumentError('Invalid load url: $url');
    }
    await _controller.loadRequest(uri);
  }

  @override
  Future<void> loadLocalBundle(String bundleKey) async {
    final key = bundleKey.trim();
    final lower = key.toLowerCase();
    if (lower.startsWith('zx-bundle://assets/')) {
      final assetKey = key.substring('zx-bundle://'.length);
      await _controller.loadFlutterAsset(assetKey);
    } else {
      await _controller.loadFile(key);
    }
  }

  @override
  Future<void> reload() async => _controller.reload();

  @override
  Future<bool> canGoBack() async => _controller.canGoBack();

  @override
  Future<void> goBack() async => _controller.goBack();

  @override
  Future<void> postMessage(String channel, String payload) async {
    // 固定模板：投递结构化 Bridge 响应给页面的受控接收器。
    // 真机 WebView 实测：H5 receiveMessage(channel, payload: string) 会对第二个参数
    // 执行 JSON.parse；因此 payload 必须作为 JSON 字符串字面量传入，不能直接嵌对象字面量。
    await _controller.runJavaScript(buildReceiveMessageScript(channel, payload));
  }

  /// 供真机 WebView 与单测共用的固定响应脚本模板：第二个参数是转义后的字符串字面量。
  static String buildReceiveMessageScript(String channel, String payload) {
    final safeChannel = _escapeJsString(channel);
    final safePayload = _escapeJsString(payload);
    return "window.ZX_NATIVE_BRIDGE?.receiveMessage('$safeChannel', '$safePayload');";
  }

  @override
  Object buildView() {
    return WebViewWidget(controller: _controller);
  }

  @override
  void dispose() {
    // WebViewController 在 Widget 销毁时由 WebViewWidget 统一处理，
    // 本层仅释放引用监听。
    _decideNavigation = null;
    _onMessage = null;
    _onLoadEvent = null;
  }

  /// 固定模板 JSON 编码：仅输出基本标量与嵌套对象/数组，不序列化函数。
  static String _jsonEncodeSafe(Map<String, dynamic> map) {
    final buffer = StringBuffer('{');
    final entries = <String>[];
    map.forEach((k, v) {
      entries.add("'${_escapeJsString(k)}':${_encodeValue(v)}");
    });
    buffer.write(entries.join(','));
    buffer.write('}');
    return buffer.toString();
  }

  static String _encodeValue(dynamic v) {
    if (v == null) return 'null';
    if (v is bool) return v ? 'true' : 'false';
    if (v is num) return v.toString();
    if (v is String) return "'${_escapeJsString(v)}'";
    if (v is List) {
      return '[${v.map(_encodeValue).join(',')}]';
    }
    if (v is Map) {
      final entries = <String>[];
      v.forEach((k, vv) {
        entries.add("'${_escapeJsString(k.toString())}':${_encodeValue(vv)}");
      });
      return '{${entries.join(',')}}';
    }
    return 'null';
  }
}
