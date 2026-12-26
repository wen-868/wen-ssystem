import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../foundation/platform_ports.dart';

/// 统一 API 配置。
///
/// base URL 只能来自编译期 `--dart-define=ZX_API_BASE_URL=...` 或显式注入；
/// 未配置时所有请求失败关闭（不硬编码任何生产地址或凭据）。
class ZxApiConfig {
  const ZxApiConfig({
    this.baseUrl = '',
    this.connectTimeout = const Duration(seconds: 8),
    this.requestTimeout = const Duration(seconds: 15),
  });

  final String baseUrl;
  final Duration connectTimeout;
  final Duration requestTimeout;

  static const String _definedBaseUrl = String.fromEnvironment('ZX_API_BASE_URL');

  factory ZxApiConfig.fromEnvironment() =>
      const ZxApiConfig(baseUrl: _definedBaseUrl);

  bool get isConfigured => baseUrl.trim().isNotEmpty;

  Uri resolve(String path, [Map<String, String>? query]) {
    final base = baseUrl.trim();
    final normalized =
        base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    final p = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$normalized$p');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(queryParameters: <String, String>{
      ...uri.queryParameters,
      ...query,
    });
  }
}

enum ZxApiErrorKind {
  config,
  network,
  timeout,
  cancelled,
  unauthorized,
  business,
  http,
  malformed,
}

/// API 失败统一异常。message 是可安全展示给商户的业务/基础提示，
/// 不携带令牌、密码、验证码或手机号等敏感数据。
class ZxApiException implements Exception {
  const ZxApiException({
    required this.kind,
    required this.code,
    required this.message,
    this.httpStatus,
    this.requestId,
    this.traceId,
  });

  final ZxApiErrorKind kind;
  final String code;
  final String message;
  final int? httpStatus;
  final String? requestId;
  final String? traceId;

  bool get isUnauthorized =>
      kind == ZxApiErrorKind.unauthorized || code == '401';

  bool get isCancelled => kind == ZxApiErrorKind.cancelled;

  bool get isRetryable =>
      kind == ZxApiErrorKind.network ||
      kind == ZxApiErrorKind.timeout ||
      (kind == ZxApiErrorKind.http && (httpStatus ?? 0) >= 500);

  String get userMessage => message;

  @override
  String toString() =>
      'ZxApiException(kind=${kind.name}, code=$code, httpStatus=$httpStatus, '
      'requestId=$requestId)';
}

/// 请求取消令牌：调用 [cancel] 后底层连接被强制关闭并抛出取消异常。
class ZxApiCancelToken {
  bool _cancelled = false;
  final Completer<void> _completer = Completer<void>();

  bool get isCancelled => _cancelled;

  Future<void> get whenCancelled => _completer.future;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    if (!_completer.isCompleted) _completer.complete();
  }
}

/// 诊断事件：只含方法、路径、请求 ID、状态码、耗时与错误码，不含请求头/请求体。
class ZxApiDiagnosticEvent {
  const ZxApiDiagnosticEvent({
    required this.method,
    required this.path,
    required this.requestId,
    required this.elapsedMs,
    required this.ok,
    this.httpStatus,
    this.errorCode,
  });

  final String method;
  final String path;
  final String requestId;
  final int elapsedMs;
  final bool ok;
  final int? httpStatus;
  final String? errorCode;
}

typedef ZxApiDiagnosticSink = void Function(ZxApiDiagnosticEvent event);

/// 可替换的 HTTP 发送器（默认使用 dart:io HttpClient；测试可注入脚本化响应）。
class ZxHttpExchangeRequest {
  const ZxHttpExchangeRequest({
    required this.method,
    required this.uri,
    required this.headers,
    required this.connectTimeout,
    required this.requestTimeout,
    this.body,
    this.cancelToken,
  });

  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final String? body;
  final Duration connectTimeout;
  final Duration requestTimeout;
  final ZxApiCancelToken? cancelToken;
}

class ZxHttpExchangeResponse {
  const ZxHttpExchangeResponse({
    required this.statusCode,
    required this.body,
    this.headers = const <String, String>{},
  });

  final int statusCode;
  final String body;
  final Map<String, String> headers;
}

abstract class ZxHttpSender {
  Future<ZxHttpExchangeResponse> send(ZxHttpExchangeRequest request);
}

class DartIoHttpSender implements ZxHttpSender {
  const DartIoHttpSender();

  @override
  Future<ZxHttpExchangeResponse> send(ZxHttpExchangeRequest request) async {
    final client = HttpClient()..connectionTimeout = request.connectTimeout;
    final token = request.cancelToken;
    if (token != null) {
      unawaited(token.whenCancelled.then((_) => client.close(force: true)));
    }
    try {
      final req = await client.openUrl(request.method, request.uri);
      request.headers.forEach((key, value) => req.headers.set(key, value));
      final payload = request.body;
      if (payload != null) {
        final bytes = utf8.encode(payload);
        req.contentLength = bytes.length;
        req.add(bytes);
      }
      final resp = await req.close();
      final body = await utf8.decodeStream(resp);
      final headers = <String, String>{};
      resp.headers.forEach((name, values) {
        headers[name] = values.join(',');
      });
      return ZxHttpExchangeResponse(
        statusCode: resp.statusCode,
        body: body,
        headers: headers,
      );
    } finally {
      client.close(force: true);
    }
  }
}

class ZxApiResponse {
  const ZxApiResponse({
    required this.httpStatus,
    required this.requestId,
    this.code,
    this.msg,
    this.data,
    this.traceId,
    this.headers = const <String, String>{},
  });

  final int httpStatus;
  final String requestId;
  final String? code;
  final String? msg;
  final dynamic data;
  final String? traceId;
  /// 响应头（小写/原样由底层发送器决定；读取幂等重放头时须大小写不敏感）。
  final Map<String, String> headers;

  Map<String, dynamic> get dataAsMap {
    final raw = data;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }
}

class _ZxCancelSignal implements Exception {
  const _ZxCancelSignal();
}

/// 统一 HTTP 客户端：超时、取消、统一 {code,msg,data,traceId} 解析、请求 ID
/// 与 401 识别。所有请求都带 X-Request-Id；认证请求自动带 Bearer /
/// X-Tenant-Id / x-csrf-token 三个头。
class ZxApiClient {
  ZxApiClient({
    ZxApiConfig? config,
    SessionStorePort? sessionStore,
    ZxHttpSender? sender,
    IdGeneratorPort? idGenerator,
    ClockPort? clock,
    ZxApiDiagnosticSink? onDiagnostic,
  })  : _config = config ?? const ZxApiConfig(),
        _sessionStore = sessionStore,
        _sender = sender ?? const DartIoHttpSender(),
        _ids = idGenerator ?? TimeSeedIdGenerator(clock: clock),
        _clock = clock ?? const SystemClockPort(),
        _onDiagnostic = onDiagnostic;

  final ZxApiConfig _config;
  final SessionStorePort? _sessionStore;
  final ZxHttpSender _sender;
  final IdGeneratorPort _ids;
  final ClockPort _clock;
  final ZxApiDiagnosticSink? _onDiagnostic;

  /// 供同仓受控上传等非 JSON 请求复用同一配置与会话（不在页面散落令牌）。
  ZxApiConfig get config => _config;
  SessionStorePort? get sessionStore => _sessionStore;

  Future<ZxApiResponse> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    Map<String, String>? headers,
    bool auth = true,
    ZxApiCancelToken? cancelToken,
  }) async {
    final started = _clock.now();
    final requestId = _ids.newId('req');

    void report({int? httpStatus, String? errorCode, required bool ok}) {
      final sink = _onDiagnostic;
      if (sink == null) return;
      try {
        sink(ZxApiDiagnosticEvent(
          method: method.toUpperCase(),
          path: path,
          requestId: requestId,
          httpStatus: httpStatus,
          errorCode: errorCode,
          elapsedMs: _clock.now().difference(started).inMilliseconds,
          ok: ok,
        ));
      } catch (_) {
        // 诊断失败不影响业务请求。
      }
    }

    if (!_config.isConfigured) {
      report(ok: false, errorCode: 'API_BASE_NOT_CONFIGURED');
      throw ZxApiException(
        kind: ZxApiErrorKind.config,
        code: 'API_BASE_NOT_CONFIGURED',
        message: '服务暂不可用，请稍后重试',
        requestId: requestId,
      );
    }

    final Uri uri;
    try {
      uri = _config.resolve(path, query);
    } catch (_) {
      report(ok: false, errorCode: 'API_BASE_INVALID');
      throw ZxApiException(
        kind: ZxApiErrorKind.config,
        code: 'API_BASE_INVALID',
        message: '服务暂不可用，请稍后重试',
        requestId: requestId,
      );
    }
    final validUri = uri.hasScheme &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
    if (!validUri) {
      report(ok: false, errorCode: 'API_BASE_INVALID');
      throw ZxApiException(
        kind: ZxApiErrorKind.config,
        code: 'API_BASE_INVALID',
        message: '服务暂不可用，请稍后重试',
        requestId: requestId,
      );
    }

    if (cancelToken != null && cancelToken.isCancelled) {
      report(ok: false, errorCode: 'CANCELLED');
      throw ZxApiException(
        kind: ZxApiErrorKind.cancelled,
        code: 'CANCELLED',
        message: '请求已取消',
        requestId: requestId,
      );
    }

    SessionContext session = SessionContext.empty;
    final sessionStore = _sessionStore;
    if (auth && sessionStore != null) {
      session = await sessionStore.read();
    }

    final requestHeaders = <String, String>{
      'Accept': 'application/json',
      'X-Request-Id': requestId,
    };
    if (body != null) {
      requestHeaders['Content-Type'] = 'application/json; charset=utf-8';
    }
    if (auth) {
      final accessToken = session.accessToken ?? '';
      if (accessToken.isNotEmpty) {
        requestHeaders['Authorization'] = 'Bearer $accessToken';
      }
      final tenantId = session.tenantId ?? '';
      if (tenantId.isNotEmpty) requestHeaders['X-Tenant-Id'] = tenantId;
      final csrfToken = session.csrfToken ?? '';
      if (csrfToken.isNotEmpty) requestHeaders['x-csrf-token'] = csrfToken;
    }
    headers?.forEach((key, value) => requestHeaders[key] = value);

    final exchange = ZxHttpExchangeRequest(
      method: method.toUpperCase(),
      uri: uri,
      headers: requestHeaders,
      body: body == null ? null : jsonEncode(body),
      connectTimeout: _config.connectTimeout,
      requestTimeout: _config.requestTimeout,
      cancelToken: cancelToken,
    );

    final ZxHttpExchangeResponse raw;
    try {
      Future<ZxHttpExchangeResponse> effective =
          _sender.send(exchange).timeout(_config.requestTimeout);
      if (cancelToken != null) {
        effective = Future.any<ZxHttpExchangeResponse>([
          effective,
          cancelToken.whenCancelled
              .then<ZxHttpExchangeResponse>((_) => throw const _ZxCancelSignal()),
        ]);
      }
      raw = await effective;
    } on TimeoutException {
      report(ok: false, errorCode: 'TIMEOUT');
      throw ZxApiException(
        kind: ZxApiErrorKind.timeout,
        code: 'TIMEOUT',
        message: '请求超时，请检查网络后重试',
        requestId: requestId,
      );
    } on _ZxCancelSignal {
      report(ok: false, errorCode: 'CANCELLED');
      throw ZxApiException(
        kind: ZxApiErrorKind.cancelled,
        code: 'CANCELLED',
        message: '请求已取消',
        requestId: requestId,
      );
    } on ZxApiException {
      rethrow;
    } catch (_) {
      if (cancelToken?.isCancelled ?? false) {
        report(ok: false, errorCode: 'CANCELLED');
        throw ZxApiException(
          kind: ZxApiErrorKind.cancelled,
          code: 'CANCELLED',
          message: '请求已取消',
          requestId: requestId,
        );
      }
      report(ok: false, errorCode: 'NETWORK_ERROR');
      throw ZxApiException(
        kind: ZxApiErrorKind.network,
        code: 'NETWORK_ERROR',
        message: '网络异常，请稍后重试',
        requestId: requestId,
      );
    }

    Map<String, dynamic>? envelope;
    String? code;
    String? msg;
    dynamic data;
    String? traceId;
    if (raw.body.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw.body);
        if (decoded is Map) {
          envelope = Map<String, dynamic>.from(decoded);
          code = envelope['code']?.toString();
          msg = envelope['msg']?.toString();
          data = envelope['data'];
          traceId = envelope['traceId']?.toString();
        }
      } catch (_) {
        envelope = null;
      }
    }

    final status = raw.statusCode;
    if (status == 401 || code == '401') {
      final message = (msg != null && msg.isNotEmpty)
          ? msg
          : '登录已失效，请重新登录';
      report(httpStatus: status, ok: false, errorCode: '401');
      throw ZxApiException(
        kind: ZxApiErrorKind.unauthorized,
        code: code ?? '401',
        message: message,
        httpStatus: status,
        requestId: requestId,
        traceId: traceId,
      );
    }

    if (status >= 200 && status < 300) {
      if (envelope == null) {
        report(httpStatus: status, ok: false, errorCode: 'MALFORMED_RESPONSE');
        throw ZxApiException(
          kind: ZxApiErrorKind.malformed,
          code: 'MALFORMED_RESPONSE',
          message: '服务响应异常，请稍后重试',
          httpStatus: status,
          requestId: requestId,
        );
      }
      if (code == '0') {
        report(httpStatus: status, ok: true);
        return ZxApiResponse(
          httpStatus: status,
          code: code,
          msg: msg,
          data: data,
          traceId: traceId,
          requestId: requestId,
          headers: raw.headers,
        );
      }
      final message =
          (msg != null && msg.isNotEmpty) ? msg : '请求失败，请稍后重试';
      report(httpStatus: status, ok: false, errorCode: code ?? 'BUSINESS_ERROR');
      throw ZxApiException(
        kind: ZxApiErrorKind.business,
        code: code ?? 'BUSINESS_ERROR',
        message: message,
        httpStatus: status,
        requestId: requestId,
        traceId: traceId,
      );
    }

    if (status >= 500) {
      final message =
          (msg != null && msg.isNotEmpty) ? msg : '服务暂时不可用，请稍后重试';
      report(httpStatus: status, ok: false, errorCode: code ?? '$status');
      throw ZxApiException(
        kind: ZxApiErrorKind.http,
        code: code ?? '$status',
        message: message,
        httpStatus: status,
        requestId: requestId,
        traceId: traceId,
      );
    }

    final message =
        (msg != null && msg.isNotEmpty) ? msg : '请求失败，请稍后重试';
    report(httpStatus: status, ok: false, errorCode: code ?? '$status');
    throw ZxApiException(
      kind: ZxApiErrorKind.business,
      code: code ?? '$status',
      message: message,
      httpStatus: status,
      requestId: requestId,
      traceId: traceId,
    );
  }
}
