/// 原生壳会话上下文与受控短票据单元测试（纯 Dart）。
library;

import 'package:flutter_test/flutter_test.dart';

import '../../lib/src/hybrid/hybrid_session.dart';
import '../../lib/src/foundation/platform_ports.dart';

class _FixedClock implements ClockPort {
  _FixedClock(this._now);
  DateTime _now;
  @override
  DateTime now() => _now;
}

Map<String, dynamic> makeStoreInitial({required Map<String, dynamic> initial}) =>
    Map<dynamic, dynamic>.from(initial).cast<String, dynamic>();

void main() {
  group('ZxNativeSessionProvider', () {
    test('issueShortTicket 签发短票据并携带租户/门店', () async {
      final now = DateTime.utc(2026, 12, 25, 4);
      final clock = _FixedClock(now);
      final store = _FakeStore(initial: makeStoreInitial(initial: <String, dynamic>{
        'accessToken': 'at',
        'tenantId': 't-1',
        'storeId': 's-1',
        'userId': 'u-1',
      }));
      final provider = ZxNativeSessionProvider(store: store, clock: clock);
      final ticket = await provider.issueShortTicket();
      expect(ticket, isNotNull);
      expect(ticket!.tenantId, 't-1');
      expect(ticket.storeId, 's-1');
      expect(ticket.expiresAt, now.add(const Duration(minutes: 5)));
    });

    test('未登录不签发短票据', () async {
      final provider = ZxNativeSessionProvider(
          store: _FakeStore(initial: <String, dynamic>{}),
          clock: _FixedClock(DateTime.utc(2026, 12, 25, 4)));
      expect(await provider.issueShortTicket(), isNull);
    });

    test('whitelistedContext 丢弃长期凭据，保留白名单上下文与短票据', () async {
      final now = DateTime.utc(2026, 12, 25, 4);
      final clock = _FixedClock(now);
      final store = _FakeStore(initial: makeStoreInitial(initial: <String, dynamic>{
        'accessToken': 'at',
        'refreshToken': 'rt',
        'csrfToken': 'csrf',
        'tenantId': 't-1',
        'storeId': 's-1',
        'userId': 'u-1',
      }));
      final provider = ZxNativeSessionProvider(store: store, clock: clock);
      final ctx = await provider.whitelistedContext();
      expect(ctx['theme'], 'light');
      expect(ctx['priceDecimals'], 2);
      expect(ctx['qtyDecimals'], 2);
      expect(ctx['tenantId'], 't-1');
      expect(ctx['storeId'], 's-1');
      expect(ctx['locale'], 'zh_CN');
      expect(ctx['shortTicket'], isNotEmpty);
      // 长期凭据必须被白名单严格丢弃
      expect(ctx.containsKey('accessToken'), isFalse);
      expect(ctx.containsKey('refreshToken'), isFalse);
      expect(ctx.containsKey('csrfToken'), isFalse);
    });

    test('短票据在 TTL 内复用，过期后重新签发', () async {
      final now = DateTime.utc(2026, 12, 25, 4);
      final clock = _FixedClock(now);
      final store = _FakeStore(initial: makeStoreInitial(initial: <String, dynamic>{
        'accessToken': 'at',
        'tenantId': 't-1',
        'storeId': 's-1',
        'userId': 'u-1',
      }));
      final provider = ZxNativeSessionProvider(store: store, clock: clock, ticketTtl: const Duration(minutes: 5));
      final t1 = await provider.issueShortTicket();
      final t2 = await provider.issueShortTicket();
      expect(t1, isNotNull);
      expect(t2, isNotNull);
      expect(t1!.value, t2!.value);
      clock._now = now.add(const Duration(minutes: 6));
      final t3 = await provider.issueShortTicket();
      expect(t3, isNotNull);
      expect(t3!.value, isNot(equals(t1.value)));
    });

    test('expireSession 清短票据与会话', () async {
      final store = _FakeStore(initial: makeStoreInitial(initial: <String, dynamic>{
        'accessToken': 'at',
        'tenantId': 't-1',
        'storeId': 's-1',
        'userId': 'u-1',
      }));
      final provider = ZxNativeSessionProvider(store: store, clock: _FixedClock(DateTime.utc(2026, 12, 25, 4)));
      await provider.issueShortTicket();
      await provider.expireSession();
      expect(await provider.issueShortTicket(), isNull);
      final ctx = await provider.whitelistedContext();
      expect(ctx['tenantId'], '');
      expect(ctx['storeId'], '');
    });

    test('tenantId/storeId getter 跟随当前会话', () async {
      final store = _FakeStore(initial: makeStoreInitial(initial: <String, dynamic>{
        'accessToken': 'at',
        'tenantId': 't-1',
        'storeId': 's-1',
        'userId': 'u-1',
      }));
      final provider = ZxNativeSessionProvider(store: store, clock: _FixedClock(DateTime.utc(2026, 12, 25, 4)));
      await provider.issueShortTicket();
      expect(provider.tenantId, 't-1');
      expect(provider.storeId, 's-1');
    });
  });
}

class _FakeStore implements SessionStorePort {
  _FakeStore({required Map<String, dynamic> initial})
      : _ctx = SessionContext.fromJson(initial);
  SessionContext _ctx;
  bool cleared = false;
  @override
  Future<SessionContext> read() async => _ctx;
  @override
  Future<void> save(SessionContext context) async {
    _ctx = context;
  }
  @override
  Future<void> clear() async {
    cleared = true;
    _ctx = SessionContext.empty;
  }
  @override
  Stream<SessionContext> get changes => const Stream<SessionContext>.empty();
}
