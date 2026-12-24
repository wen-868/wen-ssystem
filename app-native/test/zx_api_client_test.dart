import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/foundation/platform_ports.dart';

import 'support/zx_test_support.dart';

void main() {
  setUpAll(() {
    // 纯 Dart 测试：确保真实 loopback HttpServer/HttpClient 不被测试绑定拦截。
    HttpOverrides.global = null;
  });

  ZxApiClient buildClient(
    ScriptedHttpSender sender, {
    ZxApiConfig config = const ZxApiConfig(
      baseUrl: 'https://api.example.test',
    ),
    SessionStorePort? sessionStore,
    List<ZxApiDiagnosticEvent>? diagnostics,
  }) {
    return ZxApiClient(
      config: config,
      sessionStore: sessionStore ??
          MemorySessionStorePort(initial: testSession()),
      sender: sender,
      idGenerator: SequenceIdGenerator(),
      clock: FixedClockPort(DateTime.utc(2026, 12, 24)),
      onDiagnostic: diagnostics?.add,
    );
  }

  test('请求携带请求ID/认证/租户/CSRF头与JSON体，并解析统一响应', () async {
    final sender = ScriptedHttpSender(
      (_) async => envelopeResponse(200, data: <String, dynamic>{'token': 't'}),
    );
    final diagnostics = <ZxApiDiagnosticEvent>[];
    final client = buildClient(sender, diagnostics: diagnostics);

    final res = await client.request(
      'POST',
      '/api/store/auth/login',
      body: <String, dynamic>{'username': 'admin'},
      headers: <String, String>{'X-Custom': 'v'},
    );

    final request = sender.requests.single;
    expect(request.method, 'POST');
    expect(request.uri.toString(), 'https://api.example.test/api/store/auth/login');
    expect(request.headers['Authorization'], 'Bearer token-abc');
    expect(request.headers['X-Tenant-Id'], 't-1');
    expect(request.headers['x-csrf-token'], 'csrf-xyz');
    expect(request.headers['X-Custom'], 'v');
    expect(request.headers['Content-Type'], contains('application/json'));
    final requestId = request.headers['X-Request-Id'];
    expect(requestId, isNotNull);
    expect(requestId, isNotEmpty);
    expect(decodeRequestBody(request)['username'], 'admin');

    expect(res.httpStatus, 200);
    expect(res.dataAsMap['token'], 't');
    expect(res.requestId, requestId);
    expect(res.traceId, 'trace-1');
    expect(diagnostics.single.ok, isTrue);
    expect(diagnostics.single.requestId, requestId);
    expect(diagnostics.single.httpStatus, 200);
    expect(diagnostics.single.errorCode, isNull);
  });

  test('认证请求未登录时不带 Authorization；auth=false 时不带认证三头', () async {
    final sender = ScriptedHttpSender(
      (_) async => envelopeResponse(200, data: <String, dynamic>{}),
    );
    final client = buildClient(
      sender,
      sessionStore: MemorySessionStorePort(),
    );
    await client.request('GET', '/api/admin/auth/me');
    expect(sender.requests.last.headers.containsKey('Authorization'), isFalse);
    expect(sender.requests.last.headers.containsKey('X-Tenant-Id'), isFalse);
    await client.request(
      'POST',
      '/api/tenant/register',
      body: <String, dynamic>{'companyName': 'A'},
      auth: false,
    );
    expect(sender.requests.last.headers.containsKey('Authorization'), isFalse);
    expect(sender.requests.last.headers.containsKey('X-Tenant-Id'), isFalse);
    expect(sender.requests.last.headers.containsKey('x-csrf-token'), isFalse);
  });

  test('HTTP 200 但业务码非 0 按业务错误处理，不当作成功', () async {
    final sender = ScriptedHttpSender(
      (_) async => envelopeResponse(200, code: '400', msg: '账号或密码错误'),
    );
    final diagnostics = <ZxApiDiagnosticEvent>[];
    final client = buildClient(sender, diagnostics: diagnostics);
    await expectLater(
      client.request('POST', '/api/store/auth/login',
          body: <String, dynamic>{'username': 'a'}, auth: false),
      throwsA(
        isA<ZxApiException>()
            .having((e) => e.kind, 'kind', ZxApiErrorKind.business)
            .having((e) => e.code, 'code', '400')
            .having((e) => e.message, 'message', '账号或密码错误'),
      ),
    );
    expect(diagnostics.single.ok, isFalse);
    expect(diagnostics.single.errorCode, '400');
    expect(diagnostics.single.httpStatus, 200);
  });

  test('HTTP 401 映射为未授权异常', () async {
    final sender = ScriptedHttpSender(
      (_) async => envelopeResponse(401, code: '401', msg: '登录已过期，请重新登录'),
    );
    final client = buildClient(sender);
    await expectLater(
      client.request('GET', '/api/admin/auth/me'),
      throwsA(
        isA<ZxApiException>()
            .having((e) => e.kind, 'kind', ZxApiErrorKind.unauthorized)
            .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue)
            .having((e) => e.httpStatus, 'httpStatus', 401)
            .having((e) => e.message, 'message', '登录已过期，请重新登录'),
      ),
    );
  });

  test('请求超时映射为超时异常并带请求ID', () async {
    final never = Completer<ZxHttpExchangeResponse>();
    final sender = ScriptedHttpSender((_) => never.future);
    final client = buildClient(
      sender,
      config: const ZxApiConfig(
        baseUrl: 'https://api.example.test',
        connectTimeout: Duration(milliseconds: 20),
        requestTimeout: Duration(milliseconds: 40),
      ),
    );
    await expectLater(
      client.request('POST', '/api/store/auth/login', auth: false),
      throwsA(
        isA<ZxApiException>()
            .having((e) => e.kind, 'kind', ZxApiErrorKind.timeout)
            .having((e) => e.code, 'code', 'TIMEOUT')
            .having((e) => e.userMessage, 'userMessage', '请求超时，请检查网络后重试')
            .having((e) => e.requestId, 'requestId', isNotNull),
      ),
    );
  });

  test('网络异常映射为网络异常', () async {
    final sender = ScriptedHttpSender(
      (_) async => throw const SocketException('connection refused'),
    );
    final client = buildClient(sender);
    await expectLater(
      client.request('GET', '/api/admin/auth/me'),
      throwsA(
        isA<ZxApiException>()
            .having((e) => e.kind, 'kind', ZxApiErrorKind.network)
            .having((e) => e.code, 'code', 'NETWORK_ERROR')
            .having((e) => e.userMessage, 'userMessage', '网络异常，请稍后重试'),
      ),
    );
  });

  test('取消令牌中止请求', () async {
    final never = Completer<ZxHttpExchangeResponse>();
    final sender = ScriptedHttpSender((_) => never.future);
    final client = buildClient(sender);
    final token = ZxApiCancelToken();
    final future = client.request(
      'GET',
      '/api/admin/auth/me',
      cancelToken: token,
    );
    token.cancel();
    await expectLater(
      future,
      throwsA(
        isA<ZxApiException>()
            .having((e) => e.kind, 'kind', ZxApiErrorKind.cancelled)
            .having((e) => e.isCancelled, 'isCancelled', isTrue)
            .having((e) => e.code, 'code', 'CANCELLED'),
      ),
    );
  });

  test('base URL 未配置时失败关闭，不发起请求', () async {
    final sender = ScriptedHttpSender(
      (_) async => envelopeResponse(200, data: <String, dynamic>{}),
    );
    final client = buildClient(sender, config: const ZxApiConfig());
    await expectLater(
      client.request('GET', '/api/admin/auth/me'),
      throwsA(
        isA<ZxApiException>()
            .having((e) => e.kind, 'kind', ZxApiErrorKind.config)
            .having((e) => e.code, 'code', 'API_BASE_NOT_CONFIGURED')
            .having((e) => e.userMessage, 'userMessage', '服务暂不可用，请稍后重试'),
      ),
    );
    expect(sender.requests, isEmpty);
  });

  test('非 JSON 的 2xx 响应按响应异常处理', () async {
    final sender = ScriptedHttpSender(
      (_) async => const ZxHttpExchangeResponse(
        statusCode: 200,
        body: '<html>unexpected</html>',
      ),
    );
    final client = buildClient(sender);
    await expectLater(
      client.request('GET', '/api/admin/auth/me'),
      throwsA(
        isA<ZxApiException>()
            .having((e) => e.kind, 'kind', ZxApiErrorKind.malformed)
            .having((e) => e.code, 'code', 'MALFORMED_RESPONSE'),
      ),
    );
  });

  test('真实 HTTP：本地回环服务完成统一响应解析与 401 识别', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async => server.close(force: true));
    server.listen((req) async {
      if (req.uri.path == '/api/store/auth/login' && req.method == 'POST') {
        final raw = await utf8.decoder.bind(req).join();
        final body = jsonDecode(raw) as Map;
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(<String, dynamic>{
            'code': '0',
            'msg': '成功',
            'data': <String, dynamic>{
              'username': body['username'],
              'hasRequestId': (req.headers.value('x-request-id') ?? '').isNotEmpty,
            },
            'traceId': 'loopback-trace',
          }));
      } else {
        req.response
          ..statusCode = 401
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(<String, dynamic>{
            'code': '401',
            'msg': '登录已过期',
            'data': null,
            'traceId': 'loopback-trace-401',
          }));
      }
      await req.response.close();
    });

    final client = ZxApiClient(
      config: ZxApiConfig(baseUrl: 'http://127.0.0.1:${server.port}'),
      sessionStore: MemorySessionStorePort(initial: testSession()),
      sender: const DartIoHttpSender(),
    );

    final ok = await client.request(
      'POST',
      '/api/store/auth/login',
      body: <String, dynamic>{'username': 'admin'},
      auth: false,
    );
    expect(ok.dataAsMap['username'], 'admin');
    expect(ok.dataAsMap['hasRequestId'], isTrue);
    expect(ok.traceId, 'loopback-trace');

    await expectLater(
      client.request('GET', '/api/admin/auth/me'),
      throwsA(
        isA<ZxApiException>()
            .having((e) => e.kind, 'kind', ZxApiErrorKind.unauthorized)
            .having((e) => e.httpStatus, 'httpStatus', 401)
            .having((e) => e.message, 'message', '登录已过期'),
      ),
    );
  });
}
