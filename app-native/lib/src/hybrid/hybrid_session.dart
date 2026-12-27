/// 原生壳持有的会话上下文与受控短票据（H5 不持久化长期 refresh token）。
///
/// 不向 WebView URL 注入 token/密码/密钥；H5 只通过 Bridge 获取短票据与白名单上下文。
library;

import 'dart:async';
import 'dart:math';

import '../foundation/platform_ports.dart';
import 'hybrid_ports.dart';
import 'webview_policy.dart';

/// 可注入的票据生成端口（测试可确定性注入；生产用随机加密安全源）。
abstract class ZxShortTicketGenerator {
  String next();
}

class ZxRandomShortTicketGenerator implements ZxShortTicketGenerator {
  const ZxRandomShortTicketGenerator();

  @override
  String next() {
    final r = Random.secure();
    final bytes = List<int>.generate(24, (_) => r.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}

/// 长期会话由原生壳持有；短票据仅在内存存在且有短时有效期。
class ZxNativeSessionProvider implements ZxHybridSessionProvider {
  ZxNativeSessionProvider({
    required this.store,
    required this.clock,
    ZxShortTicketGenerator? generator,
    this.ticketTtl = const Duration(minutes: 5),
    this.theme = 'light',
    this.priceDecimals = 2,
    this.qtyDecimals = 2,
    this.locale = 'zh_CN',
    this.permissions = const <String>[],
    this.realName = '',
    this.roles = const <String>[],
  }) : _generator = generator ?? const ZxRandomShortTicketGenerator();

  final SessionStorePort store;
  final ClockPort clock;
  final ZxShortTicketGenerator _generator;
  final Duration ticketTtl;
  final String theme;
  final int priceDecimals;
  final int qtyDecimals;
  final String locale;

  /// 真实登录用户的权限码（由原生认证态经 /admin/auth/me 或登录响应获得，服务端真源）。
  /// 仅供 H5 既有权限门做按钮显隐；写操作仍由后端 requirePermission 校验，不是安全边界。
  final List<String> permissions;
  final String realName;
  final List<String> roles;

  ZxShortTicket? _ticket;

  @override
  String? get tenantId => _currentTenant;
  String? _currentTenant;

  @override
  String? get storeId => _currentStore;
  String? _currentStore;

  Future<SessionContext> _sync() async {
    final session = await store.read();
    _currentTenant = session.tenantId;
    _currentStore = session.storeId;
    return session;
  }

  @override
  Future<ZxShortTicket?> issueShortTicket() async {
    final session = await _sync();
    if (!session.isSignedIn) {
      _ticket = null;
      return null;
    }
    final now = clock.now();
    final existing = _ticket;
    if (existing != null &&
        !existing.isExpiredAt(now) &&
        existing.tenantId == session.tenantId &&
        existing.storeId == session.storeId) {
      return existing;
    }
    _ticket = ZxShortTicket(
      value: _generator.next(),
      issuedAt: now,
      expiresAt: now.add(ticketTtl),
      tenantId: session.tenantId ?? '',
      storeId: session.storeId ?? '',
    );
    return _ticket;
  }

  @override
  Future<Map<String, dynamic>> whitelistedContext() async {
    final session = await _sync();
    final ticket = await issueShortTicket();
    final raw = <String, dynamic>{
      'theme': theme,
      'priceDecimals': priceDecimals,
      'qtyDecimals': qtyDecimals,
      'tenantId': session.tenantId ?? '',
      'storeId': session.storeId ?? '',
      'userId': session.userId ?? '',
      'locale': locale,
      'permissions': permissions,
      'realName': realName,
      'roles': roles,
      if (ticket != null) 'shortTicket': ticket.value,
      // 故意加入长期凭据字段，验证白名单严格丢弃，不进入 H5 上下文。
      'accessToken': session.accessToken,
      'refreshToken': session.refreshToken,
      'csrfToken': session.csrfToken,
    };
    return ZxHybridContextWhitelist.filter(raw);
  }

  @override
  Future<void> expireSession() async {
    _ticket = null;
    _currentTenant = null;
    _currentStore = null;
    await store.clear();
  }
}
