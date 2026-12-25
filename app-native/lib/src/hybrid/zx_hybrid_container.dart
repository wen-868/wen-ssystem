/// 唯一通用 WebView 容器（Flutter 业务层，只依赖自有平台适配端口）。
///
/// 不按业务页复制 WebView；提供 loading / ready / empty / error / retry、
/// URL 白名单与危险协议拦截、外链拦截、返回键与 WebView 历史、受控上下文注入。
/// 客户界面不出现离线/在线/本地/云端/待同步/同步中/已同步等状态词。
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'bridge_protocol.dart';
import 'hybrid_ports.dart';
import 'webview_policy.dart';

class ZxHybridWebViewContainer extends StatefulWidget {
  const ZxHybridWebViewContainer({
    super.key,
    required this.url,
    required this.policy,
    required this.adapter,
    required this.bridge,
    required this.session,
    required this.onSessionExpired,
    this.title,
    this.onExternalBlocked,
    this.onBridgeMessage,
  });

  /// 受控路由地址（HTTPS 白名单或受控资源包标识）。
  final String url;
  final ZxWebViewUrlPolicy policy;
  final ZxWebViewAdapter adapter;
  final ZxBridgeDispatcher bridge;
  final ZxHybridSessionProvider session;
  final VoidCallback onSessionExpired;
  final String? title;
  final void Function(String blockedUrl)? onExternalBlocked;
  final void Function(ZxBridgeResponse response)? onBridgeMessage;

  @override
  State<ZxHybridWebViewContainer> createState() =>
      _ZxHybridWebViewContainerState();
}

class _ZxHybridWebViewContainerState extends State<ZxHybridWebViewContainer> {
  ZxWebViewLoadState _state = ZxWebViewLoadState.loading;
  String _errorMessage = '';
  bool _canGoBack = false;
  String? _blockedUrl;

  @override
  void initState() {
    super.initState();
    widget.bridge.bindUnauthorizedHandler(_handleUnauthorized);
    widget.adapter.setNavigationDecide(_onNavigationDecide);
    widget.adapter.setOnMessage(_onMessage);
    _startLoad();
  }

  @override
  void dispose() {
    widget.adapter.dispose();
    super.dispose();
  }

  Future<void> _startLoad() async {
    final verdict = widget.policy.validate(widget.url);
    if (!verdict.allowed) {
      if (mounted) {
        setState(() {
          _state = ZxWebViewLoadState.error;
          _errorMessage = verdict.reason.isEmpty ? '地址不在允许范围内' : verdict.reason;
          _blockedUrl = verdict.isExternal ? widget.url : null;
        });
      }
      if (verdict.isExternal) widget.onExternalBlocked?.call(widget.url);
      return;
    }
    if (mounted) {
      setState(() {
        _state = ZxWebViewLoadState.loading;
        _errorMessage = '';
        _blockedUrl = null;
      });
    }
    try {
      final ctx = await widget.session.whitelistedContext();
      await widget.adapter.injectContext(ZxHybridContextWhitelist.filter(ctx));
      final lower = widget.url.trim().toLowerCase();
      final isBundle = widget.policy.allowedBundlePrefixes.any(
        (p) => lower.startsWith(p.toLowerCase()),
      );
      if (isBundle) {
        await widget.adapter.loadLocalBundle(widget.url.trim());
      } else {
        await widget.adapter.loadUrl(widget.url.trim());
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _state = ZxWebViewLoadState.error;
          _errorMessage = '页面暂时无法打开';
        });
      }
    }
  }

  /// 导航决策：Bridge URI 拦截（不进入 WebView）+ 白名单校验。
  Future<ZxNavigationDecision> _onNavigationDecide(
      ZxWebViewNavigationEvent event) async {
    final parsed = ZxBridgeUri.parse(event.url);
    if (parsed != null) {
      // Bridge 请求：不进入 WebView，由 Bridge 分派器处理并投递结构化响应。
      final uri = Uri.tryParse(event.url);
      final args = <String, dynamic>{};
      uri?.queryParameters.forEach((k, v) => args[k] = v);
      // H5 传回的请求 ID 经 query 传递，供响应匹配；不属于 Bridge 方法入参。
      final requestId = (args.remove('requestId') ?? '').toString();
      final envelope = ZxBridgeEnvelope(
        method: parsed.path,
        version: zxBridgeNativeVersion,
        requestId: requestId.isNotEmpty
            ? requestId
            : 'nav-${DateTime.now().millisecondsSinceEpoch}',
        args: args,
      );
      final response = await widget.bridge.dispatchEnvelope(envelope);
      await widget.adapter.postMessage('ZX_NATIVE_BRIDGE', response.toJson());
      widget.onBridgeMessage?.call(response);
      return ZxNavigationDecision.intercepted;
    }

    final verdict = widget.policy.validate(event.url);
    if (!verdict.allowed) {
      if (verdict.isExternal) {
        widget.onExternalBlocked?.call(event.url);
        if (mounted) {
          setState(() {
            _blockedUrl = event.url;
            _errorMessage = '该地址不在允许范围内';
          });
        }
      } else if (mounted) {
        setState(() {
          _state = ZxWebViewLoadState.error;
          _errorMessage =
              verdict.reason.isEmpty ? '页面暂时无法打开' : verdict.reason;
        });
      }
      return ZxNavigationDecision.prevent;
    }

    if (mounted) {
      setState(() {
        _state = event.url.trim().isEmpty
            ? ZxWebViewLoadState.empty
            : ZxWebViewLoadState.ready;
        _errorMessage = '';
        _blockedUrl = null;
      });
    }
    _canGoBack = await widget.adapter.canGoBack();
    return ZxNavigationDecision.navigate;
  }

  Future<void> _onMessage(String channel, String payload) async {
    if (channel != 'ZX_NATIVE_BRIDGE') return;
    final response = await widget.bridge.dispatch(payload);
    await widget.adapter.postMessage(channel, response.toJson());
    widget.onBridgeMessage?.call(response);
  }

  void _handleUnauthorized() {
    unawaited(widget.session.expireSession());
    widget.onSessionExpired();
  }

  Future<bool> _onPop() async {
    if (_canGoBack || await widget.adapter.canGoBack()) {
      await widget.adapter.goBack();
      return false;
    }
    return true;
  }

  Future<void> _retry() async {
    await _startLoad();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (await _onPop() && mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        appBar: widget.title == null
            ? null
            : AppBar(title: Text(widget.title!), centerTitle: true),
        body: SafeArea(
          child: switch (_state) {
            ZxWebViewLoadState.loading => const Center(
                key: ValueKey('hybrid-loading'),
                child: CircularProgressIndicator()),
            ZxWebViewLoadState.empty => const Center(
                key: ValueKey('hybrid-empty'),
                child: Text('暂无内容')),
            ZxWebViewLoadState.error => Center(
                key: const ValueKey('hybrid-error'),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(_errorMessage),
                    if (_blockedUrl == null)
                      TextButton(
                        onPressed: _retry,
                        child: const Text('重试'),
                      ),
                  ],
                ),
              ),
            ZxWebViewLoadState.ready => _buildWebView(),
          },
        ),
      ),
    );
  }

  Widget _buildWebView() {
    final view = widget.adapter.buildView();
    if (view is Widget) return view;
    return const Center(key: ValueKey('hybrid-empty'), child: Text('暂无内容'));
  }
}
