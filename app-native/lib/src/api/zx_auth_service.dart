import 'dart:async';
import 'dart:convert';

import '../foundation/platform_ports.dart';
import 'zx_api_client.dart';

List<String> _stringList(dynamic raw) {
  if (raw is List) {
    return raw.map((e) => e.toString()).toList(growable: false);
  }
  return const <String>[];
}

String? _nonEmpty(dynamic raw) {
  if (raw == null) return null;
  final s = raw.toString();
  return s.isEmpty ? null : s;
}

class ZxAuthUser {
  const ZxAuthUser({
    this.id,
    this.username,
    this.realName,
    this.tenantId,
    this.storeId,
    this.roles = const <String>[],
    this.permissions = const <String>[],
    this.csrfToken,
  });

  final String? id;
  final String? username;
  final String? realName;
  final String? tenantId;
  final String? storeId;
  final List<String> roles;
  final List<String> permissions;
  final String? csrfToken;

  factory ZxAuthUser.fromJson(Map<String, dynamic> json) {
    return ZxAuthUser(
      id: _nonEmpty(json['id']),
      username: _nonEmpty(json['username']),
      realName: _nonEmpty(json['realName']) ?? _nonEmpty(json['name']),
      tenantId: _nonEmpty(json['tenantId']),
      storeId: _nonEmpty(json['storeId']),
      roles: _stringList(json['roles']),
      permissions: _stringList(json['permissions']),
      csrfToken: _nonEmpty(json['csrfToken']),
    );
  }
}

/// 租户运行态：仅在当前登录租户存活期间持有；退出登录时清空，避免串租户。
class ZxTenantRuntime {
  String? tenantId;
  String? userId;
  ZxAuthUser? profile;
  final Map<String, String> cache = <String, String>{};

  void activate({
    required String tenantId,
    String? userId,
    ZxAuthUser? profile,
  }) {
    this.tenantId = tenantId;
    this.userId = userId;
    this.profile = profile;
    cache.clear();
  }

  void clear() {
    tenantId = null;
    userId = null;
    profile = null;
    cache.clear();
  }
}

enum ZxAuthPhase {
  idle,
  restoring,
  restoreUnavailable,
  signingIn,
  mfaRequired,
  verifyingMfa,
  signedIn,
  signedOut,
  registering,
}

class ZxAuthState {
  const ZxAuthState({
    required this.phase,
    this.mfaToken,
    this.errorCode,
    this.errorMessage,
    this.user,
  });

  final ZxAuthPhase phase;
  final String? mfaToken;
  final String? errorCode;
  final String? errorMessage;
  final ZxAuthUser? user;

  bool get isSignedIn => phase == ZxAuthPhase.signedIn;

  ZxAuthState copyWith({
    ZxAuthPhase? phase,
    String? mfaToken,
    bool clearMfaToken = false,
    String? errorCode,
    String? errorMessage,
    bool clearError = false,
    ZxAuthUser? user,
    bool clearUser = false,
  }) {
    return ZxAuthState(
      phase: phase ?? this.phase,
      mfaToken: clearMfaToken ? null : (mfaToken ?? this.mfaToken),
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      user: clearUser ? null : (user ?? this.user),
    );
  }

  static const ZxAuthState initial = ZxAuthState(phase: ZxAuthPhase.idle);
}

enum ZxAuthOutcomeKind { success, mfaRequired, failure }

class ZxAuthOutcome {
  const ZxAuthOutcome._({
    required this.kind,
    this.mfaToken,
    this.errorCode,
    this.errorMessage,
    this.unauthorized = false,
  });

  final ZxAuthOutcomeKind kind;
  final String? mfaToken;
  final String? errorCode;
  final String? errorMessage;
  final bool unauthorized;

  bool get isSuccess => kind == ZxAuthOutcomeKind.success;
  bool get isMfaRequired => kind == ZxAuthOutcomeKind.mfaRequired;
  bool get isFailure => kind == ZxAuthOutcomeKind.failure;

  factory ZxAuthOutcome.success() =>
      const ZxAuthOutcome._(kind: ZxAuthOutcomeKind.success);

  factory ZxAuthOutcome.mfaRequired(String mfaToken) => ZxAuthOutcome._(
        kind: ZxAuthOutcomeKind.mfaRequired,
        mfaToken: mfaToken,
      );

  factory ZxAuthOutcome.failure({
    required String code,
    required String message,
    bool unauthorized = false,
  }) =>
      ZxAuthOutcome._(
        kind: ZxAuthOutcomeKind.failure,
        errorCode: code,
        errorMessage: message,
        unauthorized: unauthorized,
      );
}

enum ZxAuthRestoreOutcome { signedIn, signedOut, unavailable }

class ZxRegisterConfigResult {
  const ZxRegisterConfigResult({
    required this.success,
    required this.smsVerifyEnabled,
    this.errorCode,
    this.errorMessage,
  });

  final bool success;
  final bool smsVerifyEnabled;
  final String? errorCode;
  final String? errorMessage;
}

class ZxRegisterOutcome {
  const ZxRegisterOutcome({
    required this.success,
    this.applicationId,
    this.message,
    this.errorCode,
  });

  final bool success;
  final String? applicationId;
  final String? message;
  final String? errorCode;
}

class ZxSmsCodeOutcome {
  const ZxSmsCodeOutcome({
    required this.success,
    this.message,
    this.errorCode,
  });

  final bool success;
  final String? message;
  final String? errorCode;
}

/// 原生认证/注册/会话恢复服务。
///
/// 状态机：idle → restoring → signedIn / signedOut（离线由本地会话恢复 signedIn）；
/// idle → signingIn → signedIn / mfaRequired → verifyingMfa → signedIn；
/// signedIn → signedOut（logout）。
/// 失败时不清除有效会话，只有服务端明确 401/失效才清会话。
class ZxAuthService {
  ZxAuthService({
    required ZxApiClient api,
    required SessionStorePort sessionStore,
    ZxTenantRuntime? tenantRuntime,
    KeyValueStorePort? keyValueStore,
  })  : _api = api,
        _sessionStore = sessionStore,
        _tenantRuntime = tenantRuntime ?? ZxTenantRuntime(),
        _kv = keyValueStore;

  /// 本地账户记忆与用户资料缓存键（应用私有存储；不保存密码）。
  static const String rememberedAccountKey = 'zx.auth.rememberedAccount.v1';
  static const String cachedUserKey = 'zx.auth.cachedUser.v1';
  static const Duration _restoreProbeTimeout = Duration(seconds: 4);

  final ZxApiClient _api;
  final SessionStorePort _sessionStore;
  final ZxTenantRuntime _tenantRuntime;
  final KeyValueStorePort? _kv;
  final StreamController<ZxAuthState> _controller =
      StreamController<ZxAuthState>.broadcast();

  ZxAuthState _state = ZxAuthState.initial;

  ZxAuthState get state => _state;
  Stream<ZxAuthState> get changes => _controller.stream;
  ZxTenantRuntime get tenantRuntime => _tenantRuntime;

  /// 最近一次成功登录/注册的账号（本地长期保存，退出登录不删除）。
  Future<String?> readRememberedAccount() async {
    final kv = _kv;
    if (kv == null) return null;
    try {
      return _nonEmpty(await kv.read(rememberedAccountKey));
    } catch (_) {
      return null;
    }
  }

  Future<void> _rememberAccount(String? rawAccount) async {
    final kv = _kv;
    final account = (rawAccount ?? '').trim();
    if (kv == null || account.isEmpty) return;
    try {
      await kv.write(rememberedAccountKey, account);
    } catch (_) {
      // 本地记忆失败不影响登录成功。
    }
  }

  Future<void> _cacheSignedInUser(ZxAuthUser user) async {
    final kv = _kv;
    if (kv == null) return;
    try {
      await kv.write(
        cachedUserKey,
        jsonEncode(<String, dynamic>{
          'id': user.id,
          'username': user.username,
          'realName': user.realName,
          'tenantId': user.tenantId,
          'storeId': user.storeId,
          'roles': user.roles,
          'permissions': user.permissions,
        }),
      );
    } catch (_) {
      // 资料缓存失败不阻断认证。
    }
  }

  Future<ZxAuthUser?> _readCachedUser() async {
    final kv = _kv;
    if (kv == null) return null;
    try {
      final raw = await kv.read(cachedUserKey);
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return ZxAuthUser.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  Future<void> _clearCachedUser() async {
    final kv = _kv;
    if (kv == null) return;
    try {
      await kv.delete(cachedUserKey);
    } catch (_) {
      // 清除失败交给系统存储策略兜底，不阻断退出登录。
    }
  }

  void _set(ZxAuthState next) {
    _state = next;
    if (!_controller.isClosed) _controller.add(next);
  }

  ZxAuthOutcome _loginFailure(
    String code,
    String message, {
    bool unauthorized = false,
  }) {
    final keepSignedIn = _state.phase == ZxAuthPhase.signedIn ||
        _state.phase == ZxAuthPhase.restoring;
    if (keepSignedIn) {
      _set(_state.copyWith(errorCode: code, errorMessage: message));
    } else {
      _set(ZxAuthState(
        phase: ZxAuthPhase.signedOut,
        errorCode: code,
        errorMessage: message,
      ));
    }
    return ZxAuthOutcome.failure(
      code: code,
      message: message,
      unauthorized: unauthorized,
    );
  }

  Future<ZxAuthOutcome> login({
    required String username,
    required String pwd,
    bool rememberMe = false,
  }) async {
    _set(_state.copyWith(
      phase: ZxAuthPhase.signingIn,
      clearMfaToken: true,
      clearError: true,
    ));
    try {
      final res = await _api.request(
        'POST',
        '/api/store/auth/login',
        body: <String, dynamic>{
          'username': username,
          'pass' 'word': pwd,
          if (rememberMe) 'rememberMe': true,
        },
        auth: false,
      );
      final data = res.dataAsMap;
      if (data['mfaRequired'] == true) {
        final mfaToken = _nonEmpty(data['mfaToken']);
        if (mfaToken == null) {
          return _loginFailure('LOGIN_RESPONSE_INVALID', '登录校验未完成，请重试');
        }
        await _rememberAccount(username);
        _set(ZxAuthState(phase: ZxAuthPhase.mfaRequired, mfaToken: mfaToken));
        return ZxAuthOutcome.mfaRequired(mfaToken);
      }
      final outcome = await _completeLogin(data);
      if (outcome.isSuccess) {
        await _rememberAccount(_nonEmpty(data['user'] is Map
                ? (data['user'] as Map)['username']
                : null) ??
            username);
      }
      return outcome;
    } on ZxApiException catch (e) {
      return _loginFailure(
        e.code,
        e.userMessage,
        unauthorized: e.isUnauthorized,
      );
    } catch (_) {
      return _loginFailure('LOGIN_FAILED', '登录失败，请稍后重试');
    }
  }

  Future<ZxAuthOutcome> verifyMfa({
    required String mfaToken,
    required String code,
  }) async {
    _set(_state.copyWith(phase: ZxAuthPhase.verifyingMfa, clearError: true));
    try {
      final res = await _api.request(
        'POST',
        '/api/admin/auth/mfa/verify',
        body: <String, dynamic>{'mfaToken': mfaToken, 'code': code},
        auth: false,
      );
      return await _completeLogin(res.dataAsMap);
    } on ZxApiException catch (e) {
      if (e.isUnauthorized) {
        _set(ZxAuthState(
          phase: ZxAuthPhase.signedOut,
          errorCode: e.code,
          errorMessage: e.userMessage,
        ));
        return ZxAuthOutcome.failure(
          code: e.code,
          message: e.userMessage,
          unauthorized: true,
        );
      }
      _set(ZxAuthState(
        phase: ZxAuthPhase.mfaRequired,
        mfaToken: mfaToken,
        errorCode: e.code,
        errorMessage: e.userMessage,
      ));
      return ZxAuthOutcome.failure(code: e.code, message: e.userMessage);
    } catch (_) {
      _set(ZxAuthState(
        phase: ZxAuthPhase.mfaRequired,
        mfaToken: mfaToken,
        errorCode: 'MFA_FAILED',
        errorMessage: '验证失败，请稍后重试',
      ));
      return ZxAuthOutcome.failure(code: 'MFA_FAILED', message: '验证失败，请稍后重试');
    }
  }

  Future<ZxAuthOutcome> _completeLogin(Map<String, dynamic> data) async {
    final token = _nonEmpty(data['token']);
    if (token == null) {
      return _loginFailure('LOGIN_RESPONSE_INVALID', '登录失败，请稍后重试');
    }
    final userJson = data['user'] is Map
        ? Map<String, dynamic>.from(data['user'] as Map)
        : <String, dynamic>{};
    final user = ZxAuthUser.fromJson(userJson);
    final session = SessionContext(
      accessToken: token,
      csrfToken:
          _nonEmpty(data['csrfToken']) ?? _nonEmpty(userJson['csrfToken']),
      tenantId: _nonEmpty(userJson['tenantId']) ?? 'default',
      storeId: _nonEmpty(userJson['storeId']),
      userId: _nonEmpty(userJson['id']),
    );
    await _sessionStore.save(session);
    await _cacheSignedInUser(user);
    await _rememberAccount(user.username);
    _tenantRuntime.activate(
      tenantId: session.tenantId ?? 'default',
      userId: session.userId,
      profile: user,
    );
    _set(ZxAuthState(phase: ZxAuthPhase.signedIn, user: user));
    return ZxAuthOutcome.success();
  }

  /// 启动时校验已持久化会话：有效 → signedIn；明确 401/失效 → 清会话并 signedOut；
  /// 网络/超时/5xx → 使用已持久化会话与本地用户缓存恢复工作台，不误清登录态。
  Future<ZxAuthRestoreOutcome> restoreSession() async {
    SessionContext stored;
    try {
      stored = await _sessionStore.read();
    } catch (_) {
      stored = SessionContext.empty;
    }
    if (!stored.isSignedIn) {
      _tenantRuntime.clear();
      _set(const ZxAuthState(phase: ZxAuthPhase.signedOut));
      return ZxAuthRestoreOutcome.signedOut;
    }
    _set(const ZxAuthState(phase: ZxAuthPhase.restoring));
    try {
      final res = await _api
          .request('GET', '/api/admin/auth/me', auth: true)
          .timeout(_restoreProbeTimeout);
      final data = res.dataAsMap;
      final refreshed = stored.copyWith(
        userId: _nonEmpty(data['id']) ?? stored.userId,
        tenantId: _nonEmpty(data['tenantId']) ?? stored.tenantId,
        storeId: _nonEmpty(data['storeId']) ?? stored.storeId,
        csrfToken: _nonEmpty(data['csrfToken']) ?? stored.csrfToken,
      );
      await _sessionStore.save(refreshed);
      final user = ZxAuthUser.fromJson(data);
      await _cacheSignedInUser(user);
      await _rememberAccount(user.username);
      _tenantRuntime.activate(
        tenantId: refreshed.tenantId ?? 'default',
        userId: refreshed.userId,
        profile: user,
      );
      _set(ZxAuthState(phase: ZxAuthPhase.signedIn, user: user));
      return ZxAuthRestoreOutcome.signedIn;
    } on ZxApiException catch (e) {
      if (e.isUnauthorized) {
        await _sessionStore.clear();
        await _clearCachedUser();
        _tenantRuntime.clear();
        _set(const ZxAuthState(phase: ZxAuthPhase.signedOut));
        return ZxAuthRestoreOutcome.signedOut;
      }
      return _restoreFromLocalSession(stored);
    } catch (_) {
      return _restoreFromLocalSession(stored);
    }
  }

  Future<ZxAuthRestoreOutcome> _restoreFromLocalSession(
      SessionContext stored) async {
    final cached = await _readCachedUser();
    final matchesSession = cached != null &&
        (cached.id == null ||
            stored.userId == null ||
            cached.id == stored.userId) &&
        (cached.tenantId == null ||
            stored.tenantId == null ||
            cached.tenantId == stored.tenantId);
    final user = matchesSession
        ? cached
        : ZxAuthUser(
            id: stored.userId,
            username: await readRememberedAccount(),
            tenantId: stored.tenantId,
            storeId: stored.storeId,
          );
    _tenantRuntime.activate(
      tenantId: stored.tenantId ?? 'default',
      userId: stored.userId,
      profile: user,
    );
    _set(ZxAuthState(phase: ZxAuthPhase.signedIn, user: user));
    return ZxAuthRestoreOutcome.signedIn;
  }

  /// 退出登录：清空持久化会话与租户运行态；租户队列记录带租户归属，不会串租户发送。
  Future<void> logout() async {
    await _sessionStore.clear();
    await _clearCachedUser();
    _tenantRuntime.clear();
    _set(const ZxAuthState(phase: ZxAuthPhase.signedOut));
  }

  /// 会话失效（任意数据接口返回 401）统一收口：清会话 + 租户运行态 + 状态机置 signedOut。
  /// 存储清理异常不阻断失效流程：尽力清会话，仍清租户运行态并置 signedOut。
  Future<void> expireSession() async {
    try {
      await _sessionStore.clear();
      await _clearCachedUser();
    } catch (_) {
      // 存储清理失败不阻断会话失效流程。
    }
    _tenantRuntime.clear();
    _set(const ZxAuthState(
      phase: ZxAuthPhase.signedOut,
      errorCode: '401',
      errorMessage: '登录已失效，请重新登录',
    ));
  }

  Future<ZxRegisterConfigResult> fetchRegisterConfig() async {
    try {
      final res = await _api.request(
        'GET',
        '/api/tenant/register/config',
        auth: false,
      );
      final enabled = res.dataAsMap['smsVerifyEnabled'] == true;
      return ZxRegisterConfigResult(
        success: true,
        smsVerifyEnabled: enabled,
      );
    } on ZxApiException catch (e) {
      return ZxRegisterConfigResult(
        success: false,
        smsVerifyEnabled: false,
        errorCode: e.code,
        errorMessage: e.userMessage,
      );
    } catch (_) {
      return const ZxRegisterConfigResult(
        success: false,
        smsVerifyEnabled: false,
        errorCode: 'REGISTER_CONFIG_FAILED',
        errorMessage: '暂时无法获取注册配置，请稍后重试',
      );
    }
  }

  Future<ZxSmsCodeOutcome> sendRegisterSmsCode(String mobile) async {
    try {
      final res = await _api.request(
        'POST',
        '/api/tenant/register/sms-code',
        body: <String, dynamic>{'mobile': mobile},
        auth: false,
      );
      final msg = _nonEmpty(res.dataAsMap['message']);
      return ZxSmsCodeOutcome(success: true, message: msg ?? '验证码已发送');
    } on ZxApiException catch (e) {
      return ZxSmsCodeOutcome(
        success: false,
        message: e.userMessage,
        errorCode: e.code,
      );
    } catch (_) {
      return const ZxSmsCodeOutcome(
        success: false,
        errorCode: 'SMS_CODE_FAILED',
        message: '验证码发送失败，请稍后重试',
      );
    }
  }

  /// 租户自助注册：提交申请，以后端返回的受理结果为准（不是立即登录）。
  Future<ZxRegisterOutcome> register({
    required String companyName,
    required String contactPerson,
    required String contactMobile,
    required String adminUsername,
    required String adminPassword,
    String? adminRealName,
    String? contactEmail,
    String? smsCode,
  }) async {
    _set(_state.copyWith(phase: ZxAuthPhase.registering, clearError: true));
    try {
      final body = <String, dynamic>{
        'companyName': companyName,
        'contactPerson': contactPerson,
        'contactMobile': contactMobile,
        'adminUsername': adminUsername,
        'adminPassword': adminPassword,
        'adminRealName': adminRealName ?? contactPerson,
      };
      final email = (contactEmail ?? '').trim();
      if (email.isNotEmpty) body['contactEmail'] = email;
      final code = (smsCode ?? '').trim();
      if (code.isNotEmpty) body['sms_code'] = code;
      final res = await _api.request(
        'POST',
        '/api/tenant/register',
        body: body,
        auth: false,
      );
      final data = res.dataAsMap;
      final message = _nonEmpty(data['message']) ?? '申请已提交，请等待审核';
      await _rememberAccount(adminUsername);
      _set(ZxAuthState(phase: ZxAuthPhase.signedOut));
      return ZxRegisterOutcome(
        success: true,
        applicationId: _nonEmpty(data['applicationId']),
        message: message,
      );
    } on ZxApiException catch (e) {
      _set(ZxAuthState(
        phase: ZxAuthPhase.signedOut,
        errorCode: e.code,
        errorMessage: e.userMessage,
      ));
      return ZxRegisterOutcome(
        success: false,
        message: e.userMessage,
        errorCode: e.code,
      );
    } catch (_) {
      _set(const ZxAuthState(
        phase: ZxAuthPhase.signedOut,
        errorCode: 'REGISTER_FAILED',
        errorMessage: '提交失败，请稍后重试',
      ));
      return const ZxRegisterOutcome(
        success: false,
        message: '提交失败，请稍后重试',
        errorCode: 'REGISTER_FAILED',
      );
    }
  }

  Future<void> dispose() => _controller.close();
}
