/// 版本化 JS Bridge 分派器单元测试：握手/未知方法/版本不匹配/schema/会话/401 去重/能力不可用。
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import '../../lib/src/hybrid/bridge_protocol.dart';
import '../../lib/src/hybrid/hybrid_ports.dart';
import '../../lib/src/hybrid/zx_platform_capability_hub.dart';

/// 会抛未授权异常的真实平台方法端口（走真实 ZxPlatformCapabilityHub 折叠路径）。
class _ThrowingPlatformPort implements ZxPlatformMethodPort {
  int calls = 0;
  @override
  Future<Map<String, dynamic>> invoke(
      String channel, String method, Map<String, dynamic> args) async {
    calls++;
    throw const ZxBridgeUnauthorizedException();
  }
}

class _FakeCapabilities implements ZxPlatformCapabilityPort {
  _FakeCapabilities({this.matrix = const <String, ZxCapabilityStatus>{}, this.throwUnauthorized = false});
  final Map<String, ZxCapabilityStatus> matrix;
  final bool throwUnauthorized;
  final List<String> calls = <String>[];
  @override
  Future<Map<String, ZxCapabilityStatus>> capabilityMatrix() async =>
      Map<dynamic, dynamic>.from(matrix).cast<String, ZxCapabilityStatus>();
  @override
  Future<Map<String, dynamic>> invoke(String capability, Map<String, dynamic> args) async {
    calls.add('$capability:${args.keys.join(',')}');
    if (throwUnauthorized) throw const ZxBridgeUnauthorizedException();
    return <String, dynamic>{'available': true, 'result': 'ok'};
  }
}

class _FakeSession implements ZxHybridSessionProvider {
  _FakeSession({this.tenantId, this.storeId, this.signedIn = true});
  final String? tenantId;
  final String? storeId;
  final bool signedIn;
  int expireCalls = 0;
  Map<String, dynamic> ctx = <String, dynamic>{
    'theme': 'light',
    'priceDecimals': 2,
    'qtyDecimals': 2,
    'tenantId': 't-1',
    'storeId': 's-1',
    'locale': 'zh_CN'
  };
  @override
  Future<ZxShortTicket?> issueShortTicket() async => signedIn
      ? ZxShortTicket(
          value: 'ticket-1',
          issuedAt: DateTime.utc(2026, 12, 25),
          expiresAt: DateTime.utc(2026, 12, 25, 6),
          tenantId: tenantId!,
          storeId: storeId!,
        )
      : null;
  @override
  Future<Map<String, dynamic>> whitelistedContext() async =>
      Map<dynamic, dynamic>.from(ctx).cast<String, dynamic>();
  @override
  Future<void> expireSession() async { expireCalls++; }
}

ZxBridgeEnvelope envelope(String method, {int version = 1, Map<String, dynamic>? args}) =>
    ZxBridgeEnvelope(
        method: method,
        version: version,
        requestId: 'r-${DateTime.now().microsecondsSinceEpoch}',
        args: args ?? <String, dynamic>{});

class _FakeDispatcher {
  _FakeDispatcher({required this.dispatcher, required this.session, required this.caps});
  final ZxBridgeDispatcher dispatcher;
  final _FakeSession session;
  final _FakeCapabilities caps;
}

_FakeDispatcher mk(
    {String? tenantId = 't-1',
    String? storeId = 's-1',
    bool signedIn = true,
    Map<String, dynamic>? sessionCtx,
    Map<String, ZxCapabilityStatus>? matrix,
    bool throwUnauthorized = false}) {
  final session = _FakeSession(
      tenantId: signedIn ? tenantId : null,
      storeId: signedIn ? storeId : null,
      signedIn: signedIn);
  if (sessionCtx != null) session.ctx = Map<dynamic, dynamic>.from(sessionCtx).cast<String, dynamic>();
  final caps = _FakeCapabilities(
      matrix: matrix ?? const <String, ZxCapabilityStatus>{'phone.dial': ZxCapabilityStatus.available},
      throwUnauthorized: throwUnauthorized);
  return _FakeDispatcher(
      dispatcher: ZxBridgeDispatcher(capabilities: caps, session: session),
      session: session,
      caps: caps);
}

Future<_FakeDispatcher> ready({
  String? tenantId = 't-1',
  String? storeId = 's-1',
  bool signedIn = true,
  Map<String, dynamic>? sessionCtx,
  Map<String, ZxCapabilityStatus>? matrix,
  bool throwUnauthorized = false,
}) async {
  final d = mk(
      tenantId: tenantId,
      storeId: storeId,
      signedIn: signedIn,
      sessionCtx: sessionCtx,
      matrix: matrix,
      throwUnauthorized: throwUnauthorized);
  d.dispatcher.bindUnauthorizedHandler(() {
    d.session.expireSession();
  });
  final hs = await d.dispatcher.dispatchEnvelope(envelope(ZxBridgeMethodRegistry.handshake));
  expect(hs.ok, isTrue, reason: 'handshake 应成功');
  return d;
}

void main() {
  group('ZxBridgeDispatcher', () {
    test('handshake 成功并标记已握手', () async {
      final d = mk();
      final r = await d.dispatcher.dispatchEnvelope(envelope(ZxBridgeMethodRegistry.handshake));
      expect(r.ok, isTrue);
      expect(d.dispatcher.handshaked, isTrue);
      final data = r.data!;
      expect(data['nativeVersion'], 1);
      expect(data['supportedMethods'], contains(ZxBridgeMethodRegistry.handshake));
    });

    test('未握手调用普通方法被拒绝', () async {
      final d = mk();
      final r = await d.dispatcher.dispatchEnvelope(envelope(ZxBridgeMethodRegistry.phoneDial));
      expect(r.ok, isFalse);
      expect(r.code, ZxBridgeErrors.notHandshaked);
    });

    test('未知方法被拒绝', () async {
      final d = mk();
      final r = await d.dispatcher
          .dispatchEnvelope(ZxBridgeEnvelope(method: 'zx://native/bridge/nonexistent', version: 1, requestId: 'r-1'));
      expect(r.ok, isFalse);
      expect(r.code, ZxBridgeErrors.unknownMethod);
    });

    test('版本不匹配被拒绝', () async {
      final d = mk();
      final r = await d.dispatcher
          .dispatchEnvelope(ZxBridgeEnvelope(method: ZxBridgeMethodRegistry.handshake, version: 99, requestId: 'r-1'));
      expect(r.ok, isFalse);
      expect(r.code, ZxBridgeErrors.versionMismatch);
    });

    test('入参 schema 缺失/多余/类型错误被拒绝', () async {
      final d = await ready();
      final r = await d.dispatcher.dispatchEnvelope(
          envelope(ZxBridgeMethodRegistry.phoneDial, args: <String, dynamic>{'phoneNumber': 123}));
      expect(r.ok, isFalse);
      expect(r.code, ZxBridgeErrors.invalidArgument);

      final r2 = await d.dispatcher.dispatchEnvelope(envelope(ZxBridgeMethodRegistry.phoneDial,
          args: <String, dynamic>{'phoneNumber': '13800000000', 'extraField': 1}));
      expect(r2.ok, isFalse);
      expect(r2.code, ZxBridgeErrors.invalidArgument);

      final r3 = await d.dispatcher.dispatchEnvelope(
          envelope(ZxBridgeMethodRegistry.phoneDial, args: <String, dynamic>{'phoneNumber': '13800000000'}));
      expect(r3.ok, isTrue);
    });

    test('租户/门店越权被拒绝', () async {
      final d = await ready(tenantId: 't-2', storeId: 's-2');
      final r = await d.dispatcher.dispatchEnvelope(
          envelope(ZxBridgeMethodRegistry.getContext, args: <String, dynamic>{'tenantId': 't-1'}));
      expect(r.ok, isFalse);
      expect(r.code, ZxBridgeErrors.contextForbidden);
    });

    test('未登录会话失效拒绝', () async {
      final d = await ready(signedIn: false);
      final r = await d.dispatcher.dispatchEnvelope(envelope(ZxBridgeMethodRegistry.getContext));
      expect(r.ok, isFalse);
      expect(r.code, ZxBridgeErrors.contextForbidden);
    });

    test('401 去重：短时间内多次只清一次会话', () async {
      final d = await ready(
          matrix: const <String, ZxCapabilityStatus>{'scanner.scan': ZxCapabilityStatus.available},
          throwUnauthorized: true);
      final env = envelope(ZxBridgeMethodRegistry.scannerScan);
      final r1 = await d.dispatcher.dispatchEnvelope(env);
      final r2 = await d.dispatcher.dispatchEnvelope(env);
      expect(r1.code, ZxBridgeErrors.unauthorized);
      expect(r2.code, ZxBridgeErrors.unauthorized);
      expect(d.session.expireCalls, 1);
      expect(d.dispatcher.unauthorizedCallbacks, 1);
    });

    test('真实 Hub 装配：capability 401 折叠为 available=false 仍通知原生清会话（两次去重）', () async {
      // 用真实 ZxPlatformCapabilityHub + 抛未授权异常的端口，覆盖生产装配路径：
      // Hub 把异常折叠成 {available:false, code:UNAUTHORIZED}，分派器也必须回原生。
      final port = _ThrowingPlatformPort();
      final hub = ZxPlatformCapabilityHub(platform: port);
      final session = _FakeSession(tenantId: 't-1', storeId: 's-1');
      final dispatcher = ZxBridgeDispatcher(capabilities: hub, session: session);
      var notified = 0;
      dispatcher.bindUnauthorizedHandler(() {
        notified++;
        unawaited(session.expireSession());
      });
      final hs = await dispatcher.dispatchEnvelope(envelope(ZxBridgeMethodRegistry.handshake));
      expect(hs.ok, isTrue);

      final call = envelope(ZxBridgeMethodRegistry.phoneDial,
          args: <String, dynamic>{'phoneNumber': '13800000000'});
      final r1 = await dispatcher.dispatchEnvelope(call, now: DateTime.utc(2026, 12, 25, 1));
      final r2 = await dispatcher.dispatchEnvelope(call, now: DateTime.utc(2026, 12, 25, 1, 0, 0, 500));
      expect(port.calls, 2, reason: '两次调用都经过真实 Hub → 端口');
      expect(r1.ok, isFalse);
      expect(r1.code, ZxBridgeErrors.unauthorized);
      expect(r2.ok, isFalse);
      expect(r2.code, ZxBridgeErrors.unauthorized);
      expect(notified, 1, reason: '1.5s 去抖窗口内只通知一次原生');
      expect(session.expireCalls, 1, reason: '会话只清一次');
      expect(dispatcher.unauthorizedCallbacks, 1);
    });

    test('能力不可用返回降级，不伪造成功', () async {
      final d = await ready(matrix: <String, ZxCapabilityStatus>{'scanner.scan': ZxCapabilityStatus.unavailable});
      final r = await d.dispatcher.dispatchEnvelope(envelope(ZxBridgeMethodRegistry.scannerScan));
      expect(r.ok, isFalse);
      expect(r.code, ZxBridgeErrors.capabilityUnavailable);
    });

    test('已握手后 handshake 仍可重复（幂等）', () async {
      final d = await ready();
      final r2 = await d.dispatcher.dispatchEnvelope(envelope(ZxBridgeMethodRegistry.handshake));
      expect(r2.ok, isTrue);
    });

    test('cache 业务处理器不依赖平台能力开关，且仍受参数 schema 约束', () async {
      final session = _FakeSession(tenantId: 't-1', storeId: 's-1');
      final caps = _FakeCapabilities(
        matrix: const <String, ZxCapabilityStatus>{
          'cache': ZxCapabilityStatus.unavailable,
        },
      );
      var gets = 0;
      var puts = 0;
      final dispatcher = ZxBridgeDispatcher(
        capabilities: caps,
        session: session,
        businessHandlers: <String, ZxBridgeBusinessHandler>{
          ZxBridgeMethodRegistry.cacheGet: (args) async {
            gets++;
            return <String, dynamic>{
              'available': true,
              'found': args['key'] == 'pay.qr.codes.v1',
              'value': args['key'] == 'pay.qr.codes.v1' ? '{"wechat":""}' : '',
            };
          },
          ZxBridgeMethodRegistry.cachePut: (args) async {
            puts++;
            return <String, dynamic>{'available': true, 'saved': true};
          },
        },
      );
      final hs =
          await dispatcher.dispatchEnvelope(envelope(ZxBridgeMethodRegistry.handshake));
      expect(hs.ok, isTrue);

      final get = await dispatcher.dispatchEnvelope(envelope(
        ZxBridgeMethodRegistry.cacheGet,
        args: <String, dynamic>{'key': 'pay.qr.codes.v1'},
      ));
      expect(get.ok, isTrue);
      expect(get.data!['found'], isTrue);
      expect(gets, 1);

      final put = await dispatcher.dispatchEnvelope(envelope(
        ZxBridgeMethodRegistry.cachePut,
        args: <String, dynamic>{
          'key': 'pay.qr.codes.v1',
          'value': '{"wechat":"data:image/png;base64,AAA"}',
        },
      ));
      expect(put.ok, isTrue);
      expect(puts, 1);

      // 70 万字符上限由 registry schema 强制，超大值不进入处理器。
      final tooLarge = await dispatcher.dispatchEnvelope(envelope(
        ZxBridgeMethodRegistry.cachePut,
        args: <String, dynamic>{
          'key': 'pay.qr.codes.v1',
          'value': List<String>.filled(700001, 'x').join(),
        },
      ));
      expect(tooLarge.ok, isFalse);
      expect(tooLarge.code, ZxBridgeErrors.invalidArgument);
      expect(puts, 1);
    });
  });
}
