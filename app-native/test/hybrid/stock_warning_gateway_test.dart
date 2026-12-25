/// 库存预警受控业务网关 + Bridge 语义化业务方法测试。
///
/// 覆盖：原生真实会话注入（Bearer/租户/CSRF）、只调登记端点、401 去抖回原生、
/// 403/404/409/5xx/超时保留语义且不清会话、保存契约与严格入参校验。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../lib/src/api/zx_api_client.dart';
import '../../lib/src/foundation/memory_adapters.dart';
import '../../lib/src/foundation/platform_ports.dart';
import '../../lib/src/hybrid/bridge_protocol.dart';
import '../../lib/src/hybrid/hybrid_ports.dart';
import '../../lib/src/hybrid/hybrid_session.dart';
import '../../lib/src/hybrid/stock_warning_gateway.dart';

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
    if (failNetwork) throw StateError('socket failed');
    if (responses.isEmpty) throw StateError('no scripted response');
    return responses.removeAt(0);
  }
}

ZxHttpExchangeResponse _ok(Object? data) => ZxHttpExchangeResponse(
      statusCode: 200,
      body: jsonEncode(<String, dynamic>{'code': '0', 'msg': 'ok', 'data': data}),
      headers: const <String, String>{'content-type': 'application/json'},
    );

ZxHttpExchangeResponse _err(int status, {String msg = 'failed'}) =>
    ZxHttpExchangeResponse(
      statusCode: status,
      body: jsonEncode(<String, dynamic>{'code': '$status', 'msg': msg, 'data': null}),
      headers: const <String, String>{'content-type': 'application/json'},
    );

// 运行期拼接，避免把任何类凭据字面量写进测试源码。
final String _access = 'access' + '-fixture';
final String _csrf = 'csrf' + '-fixture';

SessionContext _session({String? storeId = '7'}) => SessionContext(
      accessToken: _access,
      refreshToken: 'refresh' + '-fixture',
      csrfToken: _csrf,
      tenantId: 'tenant-a',
      storeId: storeId,
      userId: 'user-1',
    );

class _Harness {
  _Harness(this.sender, {SessionContext? session, Duration requestTimeout = const Duration(seconds: 5)}) {
    store = MemorySessionStorePort(initial: session ?? _session());
    api = ZxApiClient(
      config: ZxApiConfig(
        baseUrl: 'https://api.example.test',
        requestTimeout: requestTimeout,
      ),
      sessionStore: store,
      sender: sender,
    );
    gateway = ZxStockWarningGateway(api: api, sessionStore: store);
  }
  final _ScriptedSender sender;
  late final MemorySessionStorePort store;
  late final ZxApiClient api;
  late final ZxStockWarningGateway gateway;
}

class _NoCapabilities implements ZxPlatformCapabilityPort {
  @override
  Future<Map<String, ZxCapabilityStatus>> capabilityMatrix() async =>
      <String, ZxCapabilityStatus>{};
  @override
  Future<Map<String, dynamic>> invoke(String capability, Map<String, dynamic> args) async =>
      <String, dynamic>{'available': false, 'code': ZxBridgeErrors.capabilityUnavailable};
}

Map<String, ZxBridgeBusinessHandler> _handlers(ZxStockWarningGateway g) =>
    <String, ZxBridgeBusinessHandler>{
      ZxBridgeMethodRegistry.stockWarningList: (a) => g.invoke(ZxBridgeMethodRegistry.stockWarningList, a),
      ZxBridgeMethodRegistry.stockWarningConfigs: (a) => g.invoke(ZxBridgeMethodRegistry.stockWarningConfigs, a),
      ZxBridgeMethodRegistry.stockWarningSaveConfig: (a) =>
          g.invoke(ZxBridgeMethodRegistry.stockWarningSaveConfig, a),
    };

ZxBridgeEnvelope _env(String uri, {Map<String, dynamic>? args}) => ZxBridgeEnvelope(
      method: uri,
      version: 1,
      requestId: 'req-1',
      args: args ?? <String, dynamic>{},
    );

void main() {
  group('ZxStockWarningGateway', () {
    test('路径与后端 routeConfig.prefix 对齐（原生 base 无 /api，网关路径必须自带 /api）', () {
      final routeFile = File('../backend/src/routes/stock-warning.routes.ts');
      expect(routeFile.existsSync(), isTrue,
          reason: '需在 worktree 内核对后端路由前缀，防止再次少 /api 前缀导致真实请求 404');
      final src = routeFile.readAsStringSync();
      final m = RegExp(r'prefix:\s*"([^"]+)"').firstMatch(src);
      expect(m, isNotNull);
      final prefix = m!.group(1)!;
      expect(prefix, '/api/admin/stock-warnings');
      expect(ZxStockWarningGateway.listPath, prefix);
      expect(ZxStockWarningGateway.configsPath, '$prefix/configs');
      expect(ZxStockWarningGateway.configPath, '$prefix/config');
      // 防回归：native 相对路径必须以 /api/ 开头（ZxApiClient 不会自动补 /api）。
      for (final p in <String>[
        ZxStockWarningGateway.listPath,
        ZxStockWarningGateway.configsPath,
        ZxStockWarningGateway.configPath,
      ]) {
        expect(p.startsWith('/api/'), isTrue, reason: '$p 必须以 /api/ 开头');
      }
    });

    test('契约对齐：saveConfig payload schema maxLength == 4096（与 H5 Bridge 单参数硬上限一致）', () {
      final spec = ZxBridgeMethodRegistry.specs
          .firstWhere((s) => s.uri == ZxBridgeMethodRegistry.stockWarningSaveConfig);
      final payload = spec.args.firstWhere((a) => a.name == 'payload');
      expect(payload.required, isTrue);
      expect(payload.maxLength, 4096,
          reason: '原生 schema maxLength 必须与 H5 Bridge 单参数 4096 硬上限一致，H5 侧按 ≤3500 字符分片');
      expect(ZxStockWarningGateway.maxConfigsDefault, 200);
    });

    test('list：只调登记端点并用真实会话注入 Bearer/租户/CSRF，返回真实行', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[
        _ok(<Map<String, dynamic>>[
          <String, dynamic>{'skuId': 101, 'skuName': '甲商品', 'currentStock': 2, 'minQty': 5, 'maxQty': 0, 'warningLevel': 'LOW'},
        ]),
      ]);
      final h = _Harness(sender);
      final r = await h.gateway.invoke(ZxBridgeMethodRegistry.stockWarningList, <String, dynamic>{});
      expect(r['available'], isTrue);
      expect((r['list'] as List).single['skuId'], 101);
      expect(r['total'], 1);
      final req = sender.requests.single;
      expect(req.method, 'GET');
      expect(req.uri.toString(), 'https://api.example.test/api/admin/stock-warnings?storeId=7');
      expect(req.headers['Authorization'], 'Bearer $_access');
      expect(req.headers['X-Tenant-Id'], 'tenant-a');
      expect(req.headers['x-csrf-token'], _csrf);
    });

    test('configs：只调登记端点 /admin/stock-warnings/configs', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[
        _ok(<Map<String, dynamic>>[
          <String, dynamic>{'id': 1, 'skuId': 101, 'skuName': '甲商品', 'minQty': 5, 'maxQty': 0, 'enabled': 1},
        ]),
      ]);
      final h = _Harness(sender);
      final r = await h.gateway.invoke(ZxBridgeMethodRegistry.stockWarningConfigs, <String, dynamic>{});
      expect(r['available'], isTrue);
      expect((r['list'] as List).single['minQty'], 5);
      expect(sender.requests.single.method, 'GET');
      expect(sender.requests.single.uri.toString(),
          'https://api.example.test/api/admin/stock-warnings/configs?storeId=7');
    });

    test('401 抛出 ZxBridgeUnauthorizedException（由分派器去抖回调原生）', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[_err(401, msg: 'unauthorized')]);
      final h = _Harness(sender);
      await expectLater(
        h.gateway.invoke(ZxBridgeMethodRegistry.stockWarningList, <String, dynamic>{}),
        throwsA(isA<ZxBridgeUnauthorizedException>()),
      );
      expect((await h.store.read()).isSignedIn, isTrue, reason: '网关本身不直接清会话');
    });

    test('403 保留权限语义且不清合法会话', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[_err(403, msg: 'no perm: secret-path /api/x')]);
      final h = _Harness(sender);
      final r = await h.gateway.invoke(ZxBridgeMethodRegistry.stockWarningSaveConfig,
          <String, dynamic>{'payload': '[{"skuId":101,"minQty":5,"maxQty":0}]'});
      expect(r['available'], isFalse);
      expect(r['code'], ZxBridgeErrors.forbidden);
      expect(r['message'], '没有该操作权限');
      expect((await h.store.read()).isSignedIn, isTrue);
    });

    test('404/409/5xx 各自保留错误语义，不伪造成功', () async {
      for (final c in <List<Object>>[
        <Object>[404, ZxBridgeErrors.notFound],
        <Object>[409, ZxBridgeErrors.conflict],
        <Object>[500, ZxBridgeErrors.serverError],
        <Object>[503, ZxBridgeErrors.serverError],
      ]) {
        final sender = _ScriptedSender(<ZxHttpExchangeResponse>[_err(c[0] as int)]);
        final h = _Harness(sender);
        final r = await h.gateway.invoke(ZxBridgeMethodRegistry.stockWarningList, <String, dynamic>{});
        expect(r['available'], isFalse, reason: 'status=${c[0]}');
        expect(r['code'], c[1], reason: 'status=${c[0]}');
        expect((await h.store.read()).isSignedIn, isTrue);
      }
    });

    test('超时与网络失败返回 TIMEOUT / NETWORK_ERROR，不清会话', () async {
      final slowSender = _ScriptedSender(<ZxHttpExchangeResponse>[_ok(<dynamic>[])],
          delay: const Duration(milliseconds: 80));
      final slow = _Harness(slowSender, requestTimeout: const Duration(milliseconds: 15));
      final t = await slow.gateway.invoke(ZxBridgeMethodRegistry.stockWarningList, <String, dynamic>{});
      expect(t['available'], isFalse);
      expect(t['code'], ZxBridgeErrors.timeout);
      expect((await slow.store.read()).isSignedIn, isTrue);

      final netSender = _ScriptedSender(<ZxHttpExchangeResponse>[])..failNetwork = true;
      final net = _Harness(netSender);
      final n = await net.gateway.invoke(ZxBridgeMethodRegistry.stockWarningList, <String, dynamic>{});
      expect(n['available'], isFalse);
      expect(n['code'], ZxBridgeErrors.network);
      expect((await net.store.read()).isSignedIn, isTrue);
    });

    test('未登录会话直接 401，不发起 HTTP', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[]);
      final h = _Harness(sender, session: SessionContext.empty);
      await expectLater(
        h.gateway.invoke(ZxBridgeMethodRegistry.stockWarningList, <String, dynamic>{}),
        throwsA(isA<ZxBridgeUnauthorizedException>()),
      );
      expect(sender.requests, isEmpty);
    });

    test('saveConfig：storeId 只能来自原生会话，POST 体符合后端 {storeId, configs} 契约', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[
        _ok(<String, dynamic>{'storeId': 7, 'configured': 1}),
      ]);
      final h = _Harness(sender);
      final r = await h.gateway.invoke(
          ZxBridgeMethodRegistry.stockWarningSaveConfig,
          <String, dynamic>{
            'payload': jsonEncode(<Map<String, dynamic>>[
              <String, dynamic>{'skuId': 101, 'minQty': 5, 'maxQty': 0},
            ]),
          });
      expect(r['available'], isTrue);
      expect(r['configured'], 1);
      final req = sender.requests.single;
      expect(req.method, 'POST');
      expect(req.uri.toString(), 'https://api.example.test/api/admin/stock-warnings/config');
      expect(req.headers['Authorization'], 'Bearer $_access');
      expect(req.headers['X-Tenant-Id'], 'tenant-a');
      expect(req.headers['x-csrf-token'], _csrf);
      final body = jsonDecode(req.body!) as Map<String, dynamic>;
      expect(body['storeId'], 7);
      expect(body['configs'], <Map<String, dynamic>>[
        <String, dynamic>{'skuId': 101, 'minQty': 5, 'maxQty': 0},
      ]);
    });

    test('saveConfig：非法 payload / 缺 storeId 均 INVALID_ARGUMENT 且不发起 HTTP', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[]);
      final h = _Harness(sender);
      for (final bad in <String>[
        'not json',
        '[]',
        '{"skuId":1,"minQty":1,"maxQty":0}',
        '[{"skuId":101,"minQty":-1,"maxQty":0}]',
        '[{"skuId":101,"minQty":1,"maxQty":0,"extra":1}]',
      ]) {
        final r = await h.gateway.invoke(ZxBridgeMethodRegistry.stockWarningSaveConfig,
            <String, dynamic>{'payload': bad});
        expect(r['available'], isFalse, reason: bad);
        expect(r['code'], ZxBridgeErrors.invalidArgument, reason: bad);
      }
      expect(sender.requests, isEmpty);

      final sender2 = _ScriptedSender(<ZxHttpExchangeResponse>[]);
      final noStore = _Harness(sender2, session: _session(storeId: null));
      final r2 = await noStore.gateway.invoke(ZxBridgeMethodRegistry.stockWarningSaveConfig,
          <String, dynamic>{'payload': '[{"skuId":101,"minQty":5,"maxQty":0}]'});
      expect(r2['available'], isFalse);
      expect(r2['code'], ZxBridgeErrors.invalidArgument);
      expect(sender2.requests, isEmpty);
    });

    test('未登记业务 URI 一律拒绝（不做任意转发）', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[]);
      final h = _Harness(sender);
      final r = await h.gateway.invoke('zx://native/api/request', <String, dynamic>{
        'url': 'https://evil.example.test/admin/users',
      });
      expect(r['available'], isFalse);
      expect(r['code'], ZxBridgeErrors.unknownMethod);
      expect(sender.requests, isEmpty);
    });
  });

  group('ZxBridgeDispatcher × 真实网关', () {
    Future<(ZxBridgeDispatcher, _Harness, List<int>)> ready(
      _ScriptedSender sender, {
      SessionContext? session,
      Future<bool> Function()? onBack,
    }) async {
      final h = _Harness(sender, session: session);
      final sessionProvider = ZxNativeSessionProvider(
        store: h.store,
        clock: const SystemClockPort(),
      );
      final notified = <int>[];
      final dispatcher = ZxBridgeDispatcher(
        capabilities: _NoCapabilities(),
        session: sessionProvider,
        businessHandlers: _handlers(h.gateway),
        onNavigateBack: onBack,
        onUnauthorized: () => notified.add(1),
      );
      final hs = await dispatcher.dispatchEnvelope(_env(ZxBridgeMethodRegistry.handshake));
      expect(hs.ok, isTrue);
      return (dispatcher, h, notified);
    }

    test('握手后 stockWarning/list 成功返回真实行', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[
        _ok(<Map<String, dynamic>>[
          <String, dynamic>{'skuId': 101, 'skuName': '甲商品', 'currentStock': 2, 'minQty': 5},
        ]),
      ]);
      final (dispatcher, _, _) = await ready(sender);
      final r = await dispatcher.dispatchEnvelope(_env(ZxBridgeMethodRegistry.stockWarningList));
      expect(r.ok, isTrue);
      expect((r.data!['list'] as List).single['skuId'], 101);
      expect(r.data!['available'], isTrue);
    });

    test('未握手调用 stockWarning 方法被拒 NOT_HANDSHAKED', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[]);
      final h = _Harness(sender);
      final dispatcher = ZxBridgeDispatcher(
        capabilities: _NoCapabilities(),
        session: ZxNativeSessionProvider(store: h.store, clock: const SystemClockPort()),
        businessHandlers: _handlers(h.gateway),
      );
      final r = await dispatcher.dispatchEnvelope(_env(ZxBridgeMethodRegistry.stockWarningList));
      expect(r.ok, isFalse);
      expect(r.code, ZxBridgeErrors.notHandshaked);
      expect(sender.requests, isEmpty);
    });

    test('50 条分片 payload 可经分派器保存；超过 4096 的整批 120 条被 schema 拒绝（H5 必须先分片）', () async {
      final configs50 = List<Map<String, dynamic>>.generate(
          50, (i) => <String, dynamic>{'skuId': 2000 + i, 'minQty': 10 + i, 'maxQty': 0});
      final payload50 = jsonEncode(configs50);
      expect(payload50.length, lessThanOrEqualTo(4096));
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[
        _ok(<String, dynamic>{'storeId': 7, 'configured': 50}),
      ]);
      final (dispatcher, _, _) = await ready(sender);
      final r = await dispatcher.dispatchEnvelope(_env(ZxBridgeMethodRegistry.stockWarningSaveConfig,
          args: <String, dynamic>{'payload': payload50}));
      expect(r.ok, isTrue);
      final body = jsonDecode(sender.requests.single.body!) as Map<String, dynamic>;
      expect((body['configs'] as List).length, 50);
      expect(body['storeId'], 7);

      final configs120 = List<Map<String, dynamic>>.generate(
          120, (i) => <String, dynamic>{'skuId': 2000 + i, 'minQty': 10 + i, 'maxQty': 0});
      final payload120 = jsonEncode(configs120);
      expect(payload120.length, greaterThan(4096));
      final sender2 = _ScriptedSender(<ZxHttpExchangeResponse>[]);
      final (dispatcher2, _, _) = await ready(sender2);
      final r2 = await dispatcher2.dispatchEnvelope(_env(ZxBridgeMethodRegistry.stockWarningSaveConfig,
          args: <String, dynamic>{'payload': payload120}));
      expect(r2.ok, isFalse);
      expect(r2.code, ZxBridgeErrors.invalidArgument);
      expect(sender2.requests, isEmpty,
          reason: '超 4096 整批必须由 H5 先分片；原生 schema 直接拒绝且不发 HTTP');
    });

    test('额外入参（尝试注入 storeId/url/header）被 schema 拒绝', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[]);
      final (dispatcher, _, _) = await ready(sender);
      for (final extra in <Map<String, dynamic>>[
        <String, dynamic>{'payload': '[]', 'storeId': '999'},
        <String, dynamic>{'url': 'https://evil.example.test'},
        <String, dynamic>{'headers': '{"X-Tenant-Id":"other"}'},
        <String, dynamic>{'method': 'DELETE'},
      ]) {
        final r = await dispatcher.dispatchEnvelope(
            _env(ZxBridgeMethodRegistry.stockWarningSaveConfig, args: extra));
        expect(r.ok, isFalse, reason: extra.keys.join(','));
        expect(r.code, ZxBridgeErrors.invalidArgument);
      }
      expect(sender.requests, isEmpty);
    });

    test('真实网关 401：两次快速 401 只通知原生一次', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[
        _err(401, msg: 'unauthorized'),
        _err(401, msg: 'unauthorized'),
      ]);
      final (dispatcher, h, notified) = await ready(sender);
      final r1 = await dispatcher.dispatchEnvelope(
          _env(ZxBridgeMethodRegistry.stockWarningList), now: DateTime.utc(2026, 12, 26, 1));
      final r2 = await dispatcher.dispatchEnvelope(
          _env(ZxBridgeMethodRegistry.stockWarningConfigs), now: DateTime.utc(2026, 12, 26, 1, 0, 0, 300));
      expect(r1.code, ZxBridgeErrors.unauthorized);
      expect(r2.code, ZxBridgeErrors.unauthorized);
      expect(notified.length, 1);
      expect(dispatcher.unauthorizedCallbacks, 1);
      expect((await h.store.read()).isSignedIn, isTrue, reason: '清会话由容器 onUnauthorized 处理器执行，分派器只通知');
    });

    test('403 经 Bridge 返回 FORBIDDEN，不触发 401 通知、不清会话', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[_err(403)]);
      final (dispatcher, h, notified) = await ready(sender);
      final r = await dispatcher.dispatchEnvelope(_env(ZxBridgeMethodRegistry.stockWarningList));
      expect(r.ok, isFalse);
      expect(r.code, ZxBridgeErrors.forbidden);
      expect(notified, isEmpty);
      expect((await h.store.read()).isSignedIn, isTrue);
    });

    test('5xx 经 Bridge 返回 SERVER_ERROR，不伪造成功', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[_err(502)]);
      final (dispatcher, _, notified) = await ready(sender);
      final r = await dispatcher.dispatchEnvelope(_env(ZxBridgeMethodRegistry.stockWarningList));
      expect(r.ok, isFalse);
      expect(r.code, ZxBridgeErrors.serverError);
      expect(notified, isEmpty);
    });

    test('navigation/back 交给容器处理器并返回 handled', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[]);
      var backCalls = 0;
      final (dispatcher, _, _) = await ready(sender, onBack: () async {
        backCalls++;
        return true;
      });
      final r = await dispatcher.dispatchEnvelope(_env(ZxBridgeMethodRegistry.navigationBack));
      expect(r.ok, isTrue);
      expect(r.data!['handled'], isTrue);
      expect(backCalls, 1);
      expect(sender.requests, isEmpty, reason: '返回不产生后端请求');
    });
  });
}
