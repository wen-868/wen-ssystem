/// 通用受控 HTTP 转发网关测试（原生侧）。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../lib/src/api/zx_api_client.dart';
import '../../lib/src/foundation/memory_adapters.dart';
import '../../lib/src/foundation/platform_ports.dart';
import '../../lib/src/hybrid/http_gateway.dart';
import '../../lib/src/hybrid/hybrid_ports.dart';

class _ScriptedSender implements ZxHttpSender {
  _ScriptedSender(this.responses, {this.delay});
  final List<ZxHttpExchangeResponse> responses;
  final Duration? delay;
  final List<ZxHttpExchangeRequest> requests = <ZxHttpExchangeRequest>[];
  bool failNetwork = false;

  @override
  Future<ZxHttpExchangeResponse> send(ZxHttpExchangeRequest request) async {
    requests.add(request);
    if (delay != null) await Future<void>.delayed(delay!);
    if (failNetwork) throw const SocketException('fixture network failure');
    if (responses.isEmpty) throw StateError('no scripted response');
    return responses.removeAt(0);
  }
}

ZxHttpExchangeResponse _ok(Object? data) => ZxHttpExchangeResponse(
      statusCode: 200,
      body:
          jsonEncode(<String, dynamic>{'code': '0', 'msg': 'ok', 'data': data}),
      headers: const <String, String>{'content-type': 'application/json'},
    );

ZxHttpExchangeResponse _err(int status,
        {String code = '', String msg = 'failed'}) =>
    ZxHttpExchangeResponse(
      statusCode: status,
      body: jsonEncode(<String, dynamic>{
        'code': code.isEmpty ? '$status' : code,
        'msg': msg,
        'data': null,
      }),
      headers: const <String, String>{'content-type': 'application/json'},
    );

final String _access = 'access' + '-fixture';
final String _csrf = 'csrf' + '-fixture';

SessionContext _session({bool signedIn = true}) => SessionContext(
      accessToken: signedIn ? _access : null,
      refreshToken: signedIn ? 'refresh-fixture' : null,
      csrfToken: signedIn ? _csrf : null,
      tenantId: signedIn ? 'tenant-a' : null,
      storeId: signedIn ? '7' : null,
      userId: signedIn ? 'user-1' : null,
    );

class _Harness {
  _Harness(this.sender,
      {bool signedIn = true, Duration timeout = const Duration(seconds: 5)}) {
    store = MemorySessionStorePort(initial: _session(signedIn: signedIn));
    api = ZxApiClient(
      config: ZxApiConfig(
        baseUrl: 'https://api.example.test',
        requestTimeout: timeout,
      ),
      sessionStore: store,
      sender: sender,
    );
    gateway = ZxHybridHttpGateway(api: api, sessionStore: store);
  }

  final _ScriptedSender sender;
  late final MemorySessionStorePort store;
  late final ZxApiClient api;
  late final ZxHybridHttpGateway gateway;
}

void main() {
  group('ZxHybridHttpGateway', () {
    test('GET：同源 /api 路径 + query JSON，原生注入真实会话头，返回解包结果', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[
        _ok(<String, dynamic>{
          'records': <Map<String, dynamic>>[
            <String, dynamic>{'id': 1},
          ]
        }),
      ]);
      final h = _Harness(sender);
      final r = await h.gateway.invoke(<String, dynamic>{
        'method': 'GET',
        'path': '/api/admin/users',
        'query': '{"page":"2","keyword":"甲"}',
      });
      expect(r, <String, dynamic>{
        'available': true,
        'status': 200,
        'data': <String, dynamic>{
          'records': <Map<String, dynamic>>[
            <String, dynamic>{'id': 1},
          ],
        },
      });
      final req = sender.requests.single;
      expect(req.method, 'GET');
      expect(req.uri.toString(),
          'https://api.example.test/api/admin/users?page=2&keyword=%E7%94%B2');
      expect(req.headers['Authorization'], 'Bearer $_access');
      expect(req.headers['X-Tenant-Id'], 'tenant-a');
      expect(req.headers['x-csrf-token'], _csrf);
    });

    test('POST：JSON 体原样提交，H5 不能覆盖会话头/租户', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[
        _ok(<String, dynamic>{'id': 9}),
      ]);
      final h = _Harness(sender);
      final r = await h.gateway.invoke(<String, dynamic>{
        'method': 'POST',
        'path': '/api/admin/users',
        'data': '{"name":"甲","tenantId":"evil"}',
      });
      expect((r['data'] as Map)['id'], 9);
      final req = sender.requests.single;
      expect(req.method, 'POST');
      expect(jsonDecode(req.body ?? '{}'), <String, dynamic>{
        'name': '甲',
        'tenantId': 'evil',
      });
      expect(req.headers['X-Tenant-Id'], 'tenant-a');
      expect(req.headers['Authorization'], 'Bearer $_access');
      expect(req.headers.containsKey('tenantId'), isFalse);
    });

    test('只接受安全 /api/ 路径与方法白名单，注入路径不发 HTTP', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[]);
      final h = _Harness(sender);
      for (final path in <String>[
        'https://evil.example.test/api/x',
        '//evil.example.test/api/x',
        '/api/../admin/auth/me',
        '/api//admin/users',
        '/api/admin/users#frag',
        '/api/admin/user s',
        '/admin/users',
      ]) {
        expect(ZxHybridHttpGateway.isAllowedPath(path), isFalse, reason: path);
      }
      for (final method in <String>[
        'HEAD',
        'OPTIONS',
        'TRACE',
        'CONNECT',
        ''
      ]) {
        final r = await h.gateway.invoke(<String, dynamic>{
          'method': method,
          'path': '/api/admin/users',
        });
        expect(r['available'], isFalse, reason: method);
        expect(r['code'], ZxBridgeErrors.invalidArgument, reason: method);
      }
      final badPath = await h.gateway.invoke(<String, dynamic>{
        'method': 'GET',
        'path': '/api/../admin/auth/me',
      });
      expect(badPath['available'], isFalse);
      expect(badPath['code'], ZxBridgeErrors.invalidArgument);
      expect(sender.requests, isEmpty);
    });

    test('无登录会话：抛 UNAUTHORIZED，不发 HTTP', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[]);
      final h = _Harness(sender, signedIn: false);
      await expectLater(
        h.gateway.invoke(
            <String, dynamic>{'method': 'GET', 'path': '/api/admin/users'}),
        throwsA(isA<ZxBridgeUnauthorizedException>()),
      );
      expect(sender.requests, isEmpty);
    });

    test('401 抛 UNAUTHORIZED；403/404/409/400/500 保留语义且不清会话', () async {
      final unauthorized = _Harness(
        _ScriptedSender(
            <ZxHttpExchangeResponse>[_err(401, msg: 'unauthorized')]),
      );
      await expectLater(
        unauthorized.gateway.invoke(
            <String, dynamic>{'method': 'GET', 'path': '/api/admin/users'}),
        throwsA(isA<ZxBridgeUnauthorizedException>()),
      );
      expect((await unauthorized.store.read()).isSignedIn, isTrue);

      for (final c in <List<Object>>[
        <Object>[403, ZxBridgeErrors.forbidden, 'FORBIDDEN'],
        <Object>[404, ZxBridgeErrors.notFound, 'NOT_FOUND'],
        <Object>[409, ZxBridgeErrors.conflict, 'CONFLICT'],
        <Object>[400, ZxBridgeErrors.invalidArgument, '400'],
        <Object>[422, ZxBridgeErrors.invalidArgument, '422'],
        <Object>[500, ZxBridgeErrors.serverError, 'SERVER_ERROR'],
      ]) {
        final h = _Harness(
          _ScriptedSender(<ZxHttpExchangeResponse>[
            _err(c[0] as int, code: c[2] as String)
          ]),
        );
        final r = await h.gateway.invoke(<String, dynamic>{
          'method': 'GET',
          'path': '/api/admin/users',
        });
        expect(r['available'], isFalse, reason: 'status=${c[0]}');
        expect(r['code'], c[1], reason: 'status=${c[0]}');
        expect(r['status'], c[0], reason: 'status=${c[0]}');
        expect((await h.store.read()).isSignedIn, isTrue);
      }
    });

    test('超时/网络失败返回 TIMEOUT / NETWORK_ERROR，不清会话', () async {
      final slow = _Harness(
        _ScriptedSender(<ZxHttpExchangeResponse>[_ok(<dynamic>[])],
            delay: const Duration(milliseconds: 80)),
        timeout: const Duration(milliseconds: 15),
      );
      final t = await slow.gateway.invoke(<String, dynamic>{
        'method': 'GET',
        'path': '/api/admin/users',
      });
      expect(t['available'], isFalse);
      expect(t['code'], ZxBridgeErrors.timeout);
      expect((await slow.store.read()).isSignedIn, isTrue);

      final net = _Harness(
          _ScriptedSender(<ZxHttpExchangeResponse>[])..failNetwork = true);
      final n = await net.gateway.invoke(<String, dynamic>{
        'method': 'GET',
        'path': '/api/admin/users',
      });
      expect(n['available'], isFalse);
      expect(n['code'], ZxBridgeErrors.network);
      expect((await net.store.read()).isSignedIn, isTrue);
    });

    test('query/data 必须是合法 JSON，超限在网关前拒绝', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[]);
      final h = _Harness(sender);
      final badQuery = await h.gateway.invoke(<String, dynamic>{
        'method': 'GET',
        'path': '/api/admin/users',
        'query': '{bad',
      });
      expect(badQuery['code'], ZxBridgeErrors.invalidArgument);
      final badData = await h.gateway.invoke(<String, dynamic>{
        'method': 'POST',
        'path': '/api/admin/users',
        'data': '{bad',
      });
      expect(badData['code'], ZxBridgeErrors.invalidArgument);
      expect(sender.requests, isEmpty);
    });
  });
}
