/// 原生 AI 助手接入：只复用原生会话调用独立 AI 底座，不把商户长期凭据注入 WebView。
///
/// 与既有 H5 `api/modules/ai.ts` 的 SSE 事件口径保持一致。当前原生端采用完整的
/// 非流式响应后本地解析 SSE（与 H5 非 H5 平台降级路径一致），服务端仍可在完整
/// 返回中携带文本增量、工具结果与写操作确认信息。
library;

import 'dart:async';
import 'dart:convert';

import '../foundation/platform_ports.dart';
import 'zx_api_client.dart';

class ZxAiConfig {
  const ZxAiConfig({
    this.baseUrl = '',
    this.connectTimeout = const Duration(seconds: 8),
    this.requestTimeout = const Duration(seconds: 300),
  });

  final String baseUrl;
  final Duration connectTimeout;
  final Duration requestTimeout;

  static const String _definedBaseUrl =
      String.fromEnvironment('ZX_AI_BASE_URL');

  factory ZxAiConfig.fromEnvironment() =>
      const ZxAiConfig(baseUrl: _definedBaseUrl);

  bool get isConfigured => baseUrl.trim().isNotEmpty;
}

class ZxAiToolPreview {
  const ZxAiToolPreview({
    required this.operation,
    required this.summary,
  });

  final String operation;
  final String summary;
}

class ZxAiChatReply {
  const ZxAiChatReply({
    required this.text,
    this.conversationId,
    this.toolMessages = const <String>[],
    this.preview,
    this.confirmationId,
  });

  final String text;
  final String? conversationId;
  final List<String> toolMessages;
  final ZxAiToolPreview? preview;
  final String? confirmationId;
}

class ZxAiConfirmResult {
  const ZxAiConfirmResult({
    required this.success,
    required this.message,
  });

  final bool success;
  final String message;
}

/// 原生 AI 客户端：baseUrl/会话/发送器均可注入；未配置或未登录时 fail-closed。
class ZxAiClient {
  ZxAiClient({
    ZxAiConfig? config,
    required SessionStorePort sessionStore,
    ZxHttpSender? sender,
    ClockPort? clock,
  })  : _config = config ?? ZxAiConfig.fromEnvironment(),
        _sessionStore = sessionStore,
        _sender = sender ?? const DartIoHttpSender(),
        _clock = clock ?? const SystemClockPort();

  final ZxAiConfig _config;
  final SessionStorePort _sessionStore;
  final ZxHttpSender _sender;
  final ClockPort _clock;

  Uri _resolve(String path) {
    final raw = _config.baseUrl.trim();
    if (raw.isEmpty) {
      throw const ZxApiException(
        kind: ZxApiErrorKind.config,
        code: 'AI_BASE_NOT_CONFIGURED',
        message: 'AI 服务暂不可用，请稍后重试',
      );
    }
    final base = raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
    final uri = Uri.tryParse('$base$path');
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const ZxApiException(
        kind: ZxApiErrorKind.config,
        code: 'AI_BASE_INVALID',
        message: 'AI 服务配置无效，请稍后重试',
      );
    }
    return uri;
  }

  Future<ZxHttpExchangeResponse> _send(
    String method,
    String path, {
    Object? body,
    required String accept,
  }) async {
    final session = await _sessionStore.read();
    if (!session.isSignedIn) {
      throw const ZxApiException(
        kind: ZxApiErrorKind.unauthorized,
        code: '401',
        message: '登录已失效，请重新登录',
        httpStatus: 401,
      );
    }
    final uri = _resolve(path);
    final headers = <String, String>{
      'Accept': accept,
      'X-Request-Id': 'native-ai-${_clock.now().microsecondsSinceEpoch}',
    };
    if (body != null) {
      headers['Content-Type'] = 'application/json; charset=utf-8';
    }
    if ((session.accessToken ?? '').isNotEmpty) {
      headers['Authorization'] = 'Bearer ${session.accessToken}';
    }
    if ((session.tenantId ?? '').isNotEmpty) {
      headers['X-Tenant-Id'] = session.tenantId!;
    }
    if ((session.csrfToken ?? '').isNotEmpty) {
      headers['x-csrf-token'] = session.csrfToken!;
    }
    final request = ZxHttpExchangeRequest(
      method: method,
      uri: uri,
      headers: headers,
      body: body == null ? null : jsonEncode(body),
      connectTimeout: _config.connectTimeout,
      requestTimeout: _config.requestTimeout,
    );
    try {
      return await _sender.send(request).timeout(_config.requestTimeout);
    } on TimeoutException {
      throw const ZxApiException(
        kind: ZxApiErrorKind.timeout,
        code: 'TIMEOUT',
        message: 'AI 响应超时，请稍后重试',
      );
    } on ZxApiException {
      rethrow;
    } catch (_) {
      throw const ZxApiException(
        kind: ZxApiErrorKind.network,
        code: 'NETWORK_ERROR',
        message: '网络连接失败，请检查网络后重试',
      );
    }
  }

  static void _throwHttpError(int status, String body) {
    if (status == 401) {
      throw ZxApiException(
        kind: ZxApiErrorKind.unauthorized,
        code: '401',
        message: '登录已失效，请重新登录',
        httpStatus: status,
      );
    }
    String message = status >= 500 ? '系统繁忙，请稍后重试' : '请求失败，请稍后重试';
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final raw = decoded['message'] ?? decoded['msg'] ?? decoded['error'];
        if (raw != null && raw.toString().trim().isNotEmpty) {
          message = raw.toString().trim();
        }
      }
    } catch (_) {
      // 非 JSON 错误体不直接显示给客户，避免泄漏服务端内部信息。
    }
    throw ZxApiException(
      kind: status >= 500 ? ZxApiErrorKind.http : ZxApiErrorKind.business,
      code: '$status',
      message: message,
      httpStatus: status,
    );
  }

  Future<ZxAiChatReply> chat(
    String message, {
    String? conversationId,
  }) async {
    final text = message.trim();
    if (text.isEmpty) {
      throw const ZxApiException(
        kind: ZxApiErrorKind.business,
        code: 'EMPTY_MESSAGE',
        message: '请输入问题',
      );
    }
    final res = await _send(
      'POST',
      '/api/chat',
      body: <String, dynamic>{
        'message': text,
        if (conversationId != null && conversationId.trim().isNotEmpty)
          'conversationId': conversationId.trim(),
      },
      accept: 'text/event-stream',
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwHttpError(res.statusCode, res.body);
    }
    return _parseChatSse(res.body);
  }

  Future<ZxAiConfirmResult> confirm(
    String confirmationId, {
    required bool confirm,
  }) async {
    final id = confirmationId.trim();
    if (id.isEmpty || id.length > 256 || RegExp(r'[\s/\\?#]').hasMatch(id)) {
      throw const ZxApiException(
        kind: ZxApiErrorKind.business,
        code: 'INVALID_CONFIRMATION',
        message: '待确认操作无效',
      );
    }
    final action = confirm ? 'confirm' : 'cancel';
    final res = await _send(
      'POST',
      '/api/chat/confirmations/$id/$action',
      body: const <String, dynamic>{},
      accept: 'application/json',
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwHttpError(res.statusCode, res.body);
    }
    Map<String, dynamic> data = const <String, dynamic>{};
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map) data = Map<String, dynamic>.from(decoded);
    } catch (_) {
      // 空或非 JSON 2xx 响应按请求成功但文案使用通用结果。
    }
    return ZxAiConfirmResult(
      success: data['success'] != false,
      message: (data['message'] ?? data['msg'] ?? (confirm ? '操作已执行' : '操作已取消'))
          .toString(),
    );
  }

  static ZxAiChatReply _parseChatSse(String body) {
    final text = StringBuffer();
    final tools = <String>[];
    String? conversationId;
    ZxAiToolPreview? preview;
    String? confirmationId;
    var eventCount = 0;

    void consume(Map<String, dynamic> event) {
      eventCount++;
      final type = (event['type'] ?? '').toString();
      if (type == 'text') {
        final content = event['content'];
        if (content != null) text.write(content.toString());
      } else if (type == 'tool_result') {
        final tool = event['tool']?.toString() ?? '';
        final ok = event['success'] != false;
        if (!ok) {
          final raw = event['message'] ?? event['error'] ?? '工具执行失败，请重新描述需求';
          tools.add(raw.toString());
        } else if (tool.isNotEmpty) {
          tools.add('工具 $tool 已执行');
        }
        final rawPreview = event['preview'];
        if (rawPreview is Map) {
          preview = ZxAiToolPreview(
            operation: (rawPreview['operation'] ?? '待确认操作').toString(),
            summary: (rawPreview['summary'] ?? '').toString(),
          );
          final id = event['confirmationId'];
          if (id != null && id.toString().trim().isNotEmpty) {
            confirmationId = id.toString();
          }
        }
      } else if (type == 'done') {
        final id = event['conversationId'];
        if (id != null && id.toString().trim().isNotEmpty) {
          conversationId = id.toString();
        }
      } else if (type == 'error') {
        final msg = event['message'] ?? 'AI 暂时无法回答，请稍后重试';
        throw ZxApiException(
          kind: ZxApiErrorKind.business,
          code: 'AI_ERROR',
          message: msg.toString(),
        );
      }
    }

    for (final rawLine in body.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (!line.startsWith('data:')) continue;
      final payload = line.substring(5).trim();
      if (payload.isEmpty) continue;
      try {
        final decoded = jsonDecode(payload);
        if (decoded is Map) {
          consume(Map<String, dynamic>.from(decoded));
        }
      } catch (e) {
        if (e is ZxApiException) rethrow;
        // 无法解析的单条事件忽略，避免 SSE 末尾控制帧导致整次回答失败。
      }
    }

    if (eventCount == 0) {
      final trimmed = body.trim();
      if (trimmed.isNotEmpty && !trimmed.startsWith('{')) {
        return ZxAiChatReply(text: trimmed);
      }
      throw const ZxApiException(
        kind: ZxApiErrorKind.malformed,
        code: 'AI_EMPTY_RESPONSE',
        message: 'AI 服务返回了无法解析的响应',
      );
    }

    return ZxAiChatReply(
      text: text.toString().trim(),
      conversationId: conversationId,
      toolMessages: List<String>.unmodifiable(tools),
      preview: preview,
      confirmationId: confirmationId,
    );
  }
}
