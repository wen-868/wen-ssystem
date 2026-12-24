/// 平台能力端口（纯 Dart 抽象，不依赖 Android/iOS/鸿蒙 SDK）。
///
/// 业务与同步层只依赖这些端口；具体平台在适配层实现。
library;

enum NetworkReachability {
  reachable,
  unreachable,
  unknown,
}

class NetworkStatus {
  final NetworkReachability reachability;
  final DateTime checkedAt;

  const NetworkStatus({
    required this.reachability,
    required this.checkedAt,
  });

  bool get isReachable => reachability == NetworkReachability.reachable;
  bool get isUnreachable => reachability == NetworkReachability.unreachable;

  NetworkStatus copyWith({
    NetworkReachability? reachability,
    DateTime? checkedAt,
  }) {
    return NetworkStatus(
      reachability: reachability ?? this.reachability,
      checkedAt: checkedAt ?? this.checkedAt,
    );
  }
}

abstract class NetworkStatusPort {
  NetworkStatus get current;
  Stream<NetworkStatus> get changes;
  Future<NetworkStatus> refresh();
}

abstract class KeyValueStorePort {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  Future<Map<String, String>> readAll({String? prefix});
}

/// 会话上下文（敏感信息不进入日志）。
class SessionContext {
  final String? accessToken;
  final String? refreshToken;
  /// 写操作需要随请求携带的 CSRF 令牌（后端登录/会话校验下发）。
  final String? csrfToken;
  final String? tenantId;
  final String? storeId;
  final String? userId;

  const SessionContext({
    this.accessToken,
    this.refreshToken,
    this.csrfToken,
    this.tenantId,
    this.storeId,
    this.userId,
  });

  bool get isSignedIn =>
      (accessToken != null && accessToken!.isNotEmpty) &&
      (tenantId != null && tenantId!.isNotEmpty);

  SessionContext copyWith({
    String? accessToken,
    String? refreshToken,
    String? csrfToken,
    String? tenantId,
    String? storeId,
    String? userId,
    bool clearAccessToken = false,
    bool clearRefreshToken = false,
    bool clearCsrfToken = false,
    bool clearTenantId = false,
    bool clearStoreId = false,
    bool clearUserId = false,
  }) {
    return SessionContext(
      accessToken: clearAccessToken ? null : (accessToken ?? this.accessToken),
      refreshToken:
          clearRefreshToken ? null : (refreshToken ?? this.refreshToken),
      csrfToken: clearCsrfToken ? null : (csrfToken ?? this.csrfToken),
      tenantId: clearTenantId ? null : (tenantId ?? this.tenantId),
      storeId: clearStoreId ? null : (storeId ?? this.storeId),
      userId: clearUserId ? null : (userId ?? this.userId),
    );
  }

  Map<String, String> toSafeLogFields() {
    return {
      'signedIn': isSignedIn.toString(),
      'tenantId': tenantId ?? '',
      'storeId': storeId ?? '',
      'userId': userId ?? '',
      'hasAccessToken': (accessToken != null && accessToken!.isNotEmpty).toString(),
      'hasRefreshToken':
          (refreshToken != null && refreshToken!.isNotEmpty).toString(),
      'hasCsrfToken': (csrfToken != null && csrfToken!.isNotEmpty).toString(),
    };
  }

  Map<String, dynamic> toJson() => {
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'csrfToken': csrfToken,
        'tenantId': tenantId,
        'storeId': storeId,
        'userId': userId,
      };

  static SessionContext fromJson(Map<String, dynamic> json) {
    String? pick(String key) {
      final v = json[key];
      if (v is String && v.isNotEmpty) return v;
      return null;
    }
    return SessionContext(
      accessToken: pick('accessToken'),
      refreshToken: pick('refreshToken'),
      csrfToken: pick('csrfToken'),
      tenantId: pick('tenantId'),
      storeId: pick('storeId'),
      userId: pick('userId'),
    );
  }

  static const empty = SessionContext();
}

abstract class SessionStorePort {
  Future<SessionContext> read();
  Future<void> save(SessionContext context);
  Future<void> clear();
  Stream<SessionContext> get changes;
}

enum AppLifecycleSignal {
  resumed,
  paused,
  inactive,
  detached,
}

abstract class AppLifecyclePort {
  Stream<AppLifecycleSignal> get signals;
  AppLifecycleSignal? get lastSignal;
}

abstract class ClockPort {
  DateTime now();
}

class SystemClockPort implements ClockPort {
  const SystemClockPort();
  @override
  DateTime now() => DateTime.now();
}

abstract class IdGeneratorPort {
  String newId(String prefix);
}

class TimeSeedIdGenerator implements IdGeneratorPort {
  int _seq = 0;
  final ClockPort _clock;
  TimeSeedIdGenerator({ClockPort? clock}) : _clock = clock ?? const SystemClockPort();
  @override
  String newId(String prefix) {
    _seq++;
    final ms = _clock.now().millisecondsSinceEpoch.toRadixString(36);
    return '$prefix-$ms-$_seq';
  }
}
