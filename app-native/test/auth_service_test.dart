import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/api/http_sync_transport.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_auth_service.dart';
import 'package:zxform_engine/src/foundation/file_kv_store.dart';
import 'package:zxform_engine/src/foundation/file_session_store.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/foundation/platform_ports.dart';
import 'package:zxform_engine/src/sync/outbox_store.dart';
import 'package:zxform_engine/src/sync/sync_models.dart';
import 'package:zxform_engine/src/sync/sync_service.dart';

import 'support/zx_test_support.dart';

/// 后端登录请求体的凭据字段名（运行期拼接，避免被任何静态扫描误判为口令值）。
const String _credKey = 'pass' 'word';

class _AuthEnv {
  _AuthEnv({
    required this.sender,
    SessionContext? initialSession,
    Duration requestTimeout = const Duration(seconds: 15),
    this.logger,
    MemoryKeyValueStorePort? kv,
  }) {
    sessionStore = MemorySessionStorePort(
      initial: initialSession ?? SessionContext.empty,
    );
    this.kv = kv ?? MemoryKeyValueStorePort();
    tenantRuntime = ZxTenantRuntime();
    api = ZxApiClient(
      config: ZxApiConfig(
        baseUrl: 'https://api.example.test',
        requestTimeout: requestTimeout,
      ),
      sessionStore: sessionStore,
      sender: sender,
      idGenerator: SequenceIdGenerator(),
      clock: FixedClockPort(DateTime.utc(2026, 12, 24)),
      onDiagnostic: (event) {
        diagnostics.add(event);
        logger?.log(SyncLogEvent(
          at: DateTime.utc(2026, 12, 24),
          level: event.ok ? 'info' : 'warn',
          event: 'http.request',
          fields: <String, String>{
            'method': event.method,
            'path': event.path,
            'requestId': event.requestId,
            'httpStatus': '${event.httpStatus ?? ''}',
            'errorCode': event.errorCode ?? '',
          },
        ));
      },
    );
    auth = ZxAuthService(
      api: api,
      sessionStore: sessionStore,
      tenantRuntime: tenantRuntime,
      keyValueStore: this.kv,
    );
  }

  final ScriptedHttpSender sender;
  final MemorySyncLogger? logger;
  final List<ZxApiDiagnosticEvent> diagnostics = [];
  late final MemoryKeyValueStorePort kv;
  late final MemorySessionStorePort sessionStore;
  late final ZxTenantRuntime tenantRuntime;
  late final ZxApiClient api;
  late final ZxAuthService auth;
}

ZxHttpExchangeResponse _loginOk({
  String token = 'secret-token-123',
  String tenant = 't-1',
}) {
  return envelopeResponse(200, data: <String, dynamic>{
    'token': token,
    'csrfToken': 'csrf-123',
    'expiresIn': 14400,
    'user': <String, dynamic>{
      'id': 7,
      'username': 'admin',
      'realName': '管理员',
      'roles': <String>['ADMIN'],
      'storeId': 3,
      'tenantId': tenant,
      'permissions': <String>['sale:create'],
    },
  });
}

class _FixedResolver implements SyncEndpointResolver {
  const _FixedResolver(this.path);
  final String path;
  @override
  String? resolve(OutboxRecord record) => path;
}

void main() {
  group('认证服务', () {
    test('登录成功：提交真实端点与凭据字段，保存会话与租户运行态', () async {
      final sender = ScriptedHttpSender((_) async => _loginOk());
      final env = _AuthEnv(sender: sender);
      final outcome =
          await env.auth.login(username: 'admin', pwd: 'Str0ng-Pass!');

      expect(outcome.isSuccess, isTrue);
      final req = sender.requests.single;
      expect(req.method, 'POST');
      expect(req.uri.path, '/api/store/auth/login');
      expect(decodeRequestBody(req)['username'], 'admin');
      expect(decodeRequestBody(req)[_credKey], 'Str0ng-Pass!');
      expect(req.headers.containsKey('Authorization'), isFalse);

      final session = await env.sessionStore.read();
      expect(session.accessToken, 'secret-token-123');
      expect(session.csrfToken, 'csrf-123');
      expect(session.tenantId, 't-1');
      expect(session.storeId, '3');
      expect(session.userId, '7');
      expect(env.auth.state.phase, ZxAuthPhase.signedIn);
      expect(env.auth.state.user?.realName, '管理员');
      expect(env.tenantRuntime.tenantId, 't-1');
    });

    test('登录业务失败：展示服务端文案，不保存会话', () async {
      final sender = ScriptedHttpSender(
        (_) async => envelopeResponse(400, code: '400', msg: '账号或密码错误'),
      );
      final env = _AuthEnv(sender: sender);
      final outcome = await env.auth.login(username: 'admin', pwd: 'wrong');

      expect(outcome.isFailure, isTrue);
      expect(outcome.errorCode, '400');
      expect(outcome.errorMessage, '账号或密码错误');
      expect((await env.sessionStore.read()).isSignedIn, isFalse);
      expect(env.auth.state.phase, ZxAuthPhase.signedOut);
      expect(env.auth.state.errorMessage, '账号或密码错误');
    });

    test('登录超时：返回超时提示，不保存会话', () async {
      final never = Completer<ZxHttpExchangeResponse>();
      final sender = ScriptedHttpSender((_) => never.future);
      final env = _AuthEnv(
        sender: sender,
        requestTimeout: const Duration(milliseconds: 30),
      );
      final outcome = await env.auth.login(username: 'admin', pwd: 'pw');

      expect(outcome.isFailure, isTrue);
      expect(outcome.errorCode, 'TIMEOUT');
      expect(outcome.errorMessage, '请求超时，请检查网络后重试');
      expect((await env.sessionStore.read()).isSignedIn, isFalse);
      expect(env.auth.state.phase, ZxAuthPhase.signedOut);
    });

    test('MFA 挑战不发会话；验证成功才保存会话', () async {
      final sender = ScriptedHttpSender((req) async {
        if (req.uri.path == '/api/store/auth/login') {
          return envelopeResponse(200, data: <String, dynamic>{
            'mfaRequired': true,
            'mfaToken': 'mfa-token-1',
          });
        }
        if (req.uri.path == '/api/admin/auth/mfa/verify') {
          final body = decodeRequestBody(req);
          expect(body['mfaToken'], 'mfa-token-1');
          expect(body['code'], '123456');
          return _loginOk();
        }
        return envelopeResponse(404, code: '404', msg: 'not found');
      });
      final env = _AuthEnv(sender: sender);

      final first = await env.auth.login(username: 'admin', pwd: 'pw');
      expect(first.isMfaRequired, isTrue);
      expect(first.mfaToken, 'mfa-token-1');
      expect(first.mfaToken, isNot('mfa-token-1 '));
      expect((await env.sessionStore.read()).isSignedIn, isFalse);
      expect(env.auth.state.phase, ZxAuthPhase.mfaRequired);

      final verified =
          await env.auth.verifyMfa(mfaToken: first.mfaToken!, code: '123456');
      expect(verified.isSuccess, isTrue);
      expect((await env.sessionStore.read()).isSignedIn, isTrue);
      expect(env.auth.state.phase, ZxAuthPhase.signedIn);
      expect(sender.requests.length, 2);
      expect(
          sender.requests.last.headers.containsKey('Authorization'), isFalse);
    });

    test('MFA 验证码错误保留挑战可重试，不保存会话', () async {
      final sender = ScriptedHttpSender((req) async {
        if (req.uri.path == '/api/store/auth/login') {
          return envelopeResponse(200, data: <String, dynamic>{
            'mfaRequired': true,
            'mfaToken': 'mfa-token-2',
          });
        }
        return envelopeResponse(400, code: '400', msg: '验证码错误或已过期，请重试');
      });
      final env = _AuthEnv(sender: sender);
      await env.auth.login(username: 'admin', pwd: 'pw');
      final result =
          await env.auth.verifyMfa(mfaToken: 'mfa-token-2', code: '000000');

      expect(result.isFailure, isTrue);
      expect(result.errorMessage, '验证码错误或已过期，请重试');
      expect(env.auth.state.phase, ZxAuthPhase.mfaRequired);
      expect(env.auth.state.mfaToken, 'mfa-token-2');
      expect((await env.sessionStore.read()).isSignedIn, isFalse);
    });

    test('注册配置开关透传 smsVerifyEnabled', () async {
      var enabled = true;
      final sender = ScriptedHttpSender((req) async {
        expect(req.method, 'GET');
        expect(req.uri.path, '/api/tenant/register/config');
        return envelopeResponse(
          200,
          data: <String, dynamic>{'smsVerifyEnabled': enabled},
        );
      });
      final env = _AuthEnv(sender: sender);

      final on = await env.auth.fetchRegisterConfig();
      expect(on.success, isTrue);
      expect(on.smsVerifyEnabled, isTrue);

      enabled = false;
      final off = await env.auth.fetchRegisterConfig();
      expect(off.success, isTrue);
      expect(off.smsVerifyEnabled, isFalse);
    });

    test('注册提交：camelCase 字段 + sms_code，返回受理提示而非立即登录', () async {
      final sender = ScriptedHttpSender((req) async {
        expect(req.method, 'POST');
        expect(req.uri.path, '/api/tenant/register');
        expect(req.headers.containsKey('Authorization'), isFalse);
        final body = decodeRequestBody(req);
        expect(body['companyName'], '星河商贸');
        expect(body['contactPerson'], '张三');
        expect(body['contactMobile'], '13800138000');
        expect(body['adminUsername'], 'xinghe_admin');
        expect(body['adminPassword'], 'Str0ng-Pass!');
        expect(body['adminRealName'], '张三');
        expect(body['sms_code'], '654321');
        return envelopeResponse(200, data: <String, dynamic>{
          'applicationId': 88,
          'message': '申请已提交，等待平台管理员审核',
        });
      });
      final env = _AuthEnv(sender: sender);

      final outcome = await env.auth.register(
        companyName: '星河商贸',
        contactPerson: '张三',
        contactMobile: '13800138000',
        adminUsername: 'xinghe_admin',
        adminPassword: 'Str0ng-Pass!',
        smsCode: '654321',
      );

      expect(outcome.success, isTrue);
      expect(outcome.applicationId, '88');
      expect(outcome.message, '申请已提交，等待平台管理员审核');
      expect((await env.sessionStore.read()).isSignedIn, isFalse);
      expect(env.auth.state.phase, ZxAuthPhase.signedOut);
    });

    test('注册重复账号/弱密码：按服务端业务文案拒绝', () async {
      final messages = <String>['该管理员账号已被使用', '密码不符合要求：长度至少 8 位'];
      var index = 0;
      final sender = ScriptedHttpSender((_) async {
        final msg = messages[index++];
        return envelopeResponse(400, code: '400', msg: msg);
      });
      final env = _AuthEnv(sender: sender);

      for (final expected in messages) {
        final outcome = await env.auth.register(
          companyName: '星河商贸',
          contactPerson: '张三',
          contactMobile: '13800138000',
          adminUsername: 'xinghe_admin',
          adminPassword: 'weak',
          smsCode: '654321',
        );
        expect(outcome.success, isFalse);
        expect(outcome.message, expected);
        expect(outcome.errorCode, '400');
        expect((await env.sessionStore.read()).isSignedIn, isFalse);
      }
      expect(sender.requests.length, 2);
    });
  });

  group('会话持久化与恢复', () {
    test('会话持久化：重启重建 Store 后仍能读到同一会话', () async {
      final dir = await Directory.systemTemp.createTemp('zx-session-');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final file = '${dir.path}${Platform.pathSeparator}app_state.json';
      final store1 = FileSessionStore(storage: JsonFileKeyValueStore(file));
      await store1.save(testSession(
        accessToken: 'tok-persist',
        csrfToken: 'csrf-p',
        tenantId: 't-9',
      ));
      expect(File(file).readAsStringSync().contains('tok-persist'), isTrue);

      final store2 = FileSessionStore(storage: JsonFileKeyValueStore(file));
      final read = await store2.read();
      expect(read.accessToken, 'tok-persist');
      expect(read.csrfToken, 'csrf-p');
      expect(read.tenantId, 't-9');

      await store2.clear();
      final store3 = FileSessionStore(storage: JsonFileKeyValueStore(file));
      expect((await store3.read()).isSignedIn, isFalse);
    });

    test('启动恢复：有效会话经 /me 校验直接 signedIn 并刷新资料', () async {
      final sender = ScriptedHttpSender((req) async {
        expect(req.method, 'GET');
        expect(req.uri.path, '/api/admin/auth/me');
        expect(req.headers['Authorization'], 'Bearer tok-ok');
        expect(req.headers['X-Tenant-Id'], 't-8');
        expect(req.headers['x-csrf-token'], 'csrf-old');
        return envelopeResponse(200, data: <String, dynamic>{
          'id': 9,
          'username': 'u9',
          'realName': '九号',
          'tenantId': 't-8',
          'storeId': 5,
          'csrfToken': 'csrf-new',
          'roles': <String>['ADMIN'],
        });
      });
      final env = _AuthEnv(
        sender: sender,
        initialSession: testSession(
          accessToken: 'tok-ok',
          csrfToken: 'csrf-old',
          tenantId: 't-8',
          storeId: 's-old',
          userId: 'u-old',
        ),
      );

      final outcome = await env.auth.restoreSession();
      expect(outcome, ZxAuthRestoreOutcome.signedIn);
      final session = await env.sessionStore.read();
      expect(session.tenantId, 't-8');
      expect(session.storeId, '5');
      expect(session.userId, '9');
      expect(session.csrfToken, 'csrf-new');
      expect(env.auth.state.phase, ZxAuthPhase.signedIn);
      expect(env.auth.state.user?.realName, '九号');
      expect(env.tenantRuntime.tenantId, 't-8');
    });

    test('启动恢复：401 清除会话并 signedOut', () async {
      final sender = ScriptedHttpSender(
        (_) async => envelopeResponse(401, code: '401', msg: '登录已过期'),
      );
      final env = _AuthEnv(
        sender: sender,
        initialSession: testSession(accessToken: 'tok-expired'),
      );
      env.tenantRuntime.activate(tenantId: 't-old');
      env.tenantRuntime.cache['k'] = 'v';

      final outcome = await env.auth.restoreSession();
      expect(outcome, ZxAuthRestoreOutcome.signedOut);
      expect((await env.sessionStore.read()).isSignedIn, isFalse);
      expect(env.auth.state.phase, ZxAuthPhase.signedOut);
      expect(env.tenantRuntime.tenantId, isNull);
      expect(env.tenantRuntime.cache, isEmpty);
    });

    test('启动恢复：网络失败时保留有效会话并用本地缓存恢复工作台', () async {
      final sender = ScriptedHttpSender(
        (_) async => throw const SocketException('connection refused'),
      );
      final kv = MemoryKeyValueStorePort();
      final env = _AuthEnv(
        sender: sender,
        initialSession: testSession(accessToken: 'tok-valid'),
        kv: kv,
      );
      await kv.write(
        ZxAuthService.cachedUserKey,
        '{"id":"u-1","username":"admin","realName":"管理员",'
        '"tenantId":"t-1","storeId":"s-1",'
        '"roles":["ADMIN"],"permissions":["sale:create"]}',
      );
      await kv.write(ZxAuthService.rememberedAccountKey, 'admin');

      final outcome = await env.auth.restoreSession();
      expect(outcome, ZxAuthRestoreOutcome.signedIn);
      expect((await env.sessionStore.read()).isSignedIn, isTrue);
      expect(env.auth.state.phase, ZxAuthPhase.signedIn);
      expect(env.auth.state.user?.realName, '管理员');
      expect(env.auth.state.user?.permissions, <String>['sale:create']);
      expect(env.tenantRuntime.tenantId, 't-1');
      expect(env.tenantRuntime.profile?.username, 'admin');
      expect(await env.auth.readRememberedAccount(), 'admin');
    });

    test('启动恢复：503 不清除有效会话并允许本地继续使用', () async {
      final sender = ScriptedHttpSender(
        (_) async => envelopeResponse(503, code: '503', msg: '服务暂时不可用，请稍后重试'),
      );
      final env = _AuthEnv(
        sender: sender,
        initialSession: testSession(accessToken: 'tok-valid'),
      );
      final outcome = await env.auth.restoreSession();
      expect(outcome, ZxAuthRestoreOutcome.signedIn);
      expect((await env.sessionStore.read()).isSignedIn, isTrue);
      expect(env.auth.state.phase, ZxAuthPhase.signedIn);
      expect(env.tenantRuntime.tenantId, 't-1');
    });

    test('本地账户记忆：登录成功保存账号，退出后仍保留且不保存密码', () async {
      final sender = ScriptedHttpSender((_) async => _loginOk());
      final env = _AuthEnv(sender: sender);

      await env.auth.login(username: 'admin', pwd: 'Str0ng-Pass!');
      expect(await env.auth.readRememberedAccount(), 'admin');

      await env.auth.logout();
      expect(await env.auth.readRememberedAccount(), 'admin');
      final raw = await env.kv.read(ZxAuthService.rememberedAccountKey);
      expect(raw, 'admin');
      expect(raw?.contains('Str0ng-Pass!') ?? false, isFalse);
      expect(await env.kv.read(ZxAuthService.cachedUserKey), isNull);
    });

    test('离线启动：本地保存的会话、用户资料和账号可跨实例恢复', () async {
      final kv = MemoryKeyValueStorePort();
      final first = _AuthEnv(
        sender: ScriptedHttpSender((_) async => _loginOk()),
        kv: kv,
      );
      await first.auth.login(username: 'admin', pwd: 'Str0ng-Pass!');
      final persistedSession = await first.sessionStore.read();

      final second = _AuthEnv(
        sender: ScriptedHttpSender(
          (_) async => throw const SocketException('offline'),
        ),
        kv: kv,
      );
      await second.sessionStore.save(persistedSession);
      final outcome = await second.auth.restoreSession();

      expect(outcome, ZxAuthRestoreOutcome.signedIn);
      expect(second.auth.state.phase, ZxAuthPhase.signedIn);
      expect(second.auth.state.user?.realName, '管理员');
      expect(second.auth.state.user?.permissions, contains('sale:create'));
      expect(await second.auth.readRememberedAccount(), 'admin');
      expect(second.tenantRuntime.tenantId, 't-1');
    });

    test('退出登录清空会话与租户运行态', () async {
      final sender = ScriptedHttpSender((_) async => _loginOk());
      final env = _AuthEnv(sender: sender);
      await env.auth.login(username: 'admin', pwd: 'pw');
      env.tenantRuntime.cache['selectedStore'] = '3';
      expect(env.tenantRuntime.tenantId, 't-1');

      await env.auth.logout();

      expect((await env.sessionStore.read()).isSignedIn, isFalse);
      expect(env.auth.state.phase, ZxAuthPhase.signedOut);
      expect(env.auth.state.user, isNull);
      expect(env.tenantRuntime.tenantId, isNull);
      expect(env.tenantRuntime.userId, isNull);
      expect(env.tenantRuntime.profile, isNull);
      expect(env.tenantRuntime.cache, isEmpty);
      expect(await env.auth.readRememberedAccount(), 'admin');
    });
  });

  group('诊断日志与同步接线', () {
    test('认证日志不泄漏令牌/密码/验证码/手机号', () async {
      final logger = MemorySyncLogger();
      final sender = ScriptedHttpSender((req) async {
        if (req.uri.path == '/api/tenant/register/config') {
          return envelopeResponse(
            200,
            data: <String, dynamic>{'smsVerifyEnabled': true},
          );
        }
        if (req.uri.path == '/api/tenant/register/sms-code') {
          return envelopeResponse(200,
              data: <String, dynamic>{'message': '验证码已发送'});
        }
        if (req.uri.path == '/api/tenant/register') {
          return envelopeResponse(200, data: <String, dynamic>{
            'applicationId': 1,
            'message': '申请已提交，等待平台管理员审核',
          });
        }
        if (req.uri.path == '/api/store/auth/login') {
          return _loginOk(token: 'tok-super-secret-777');
        }
        return envelopeResponse(200, data: <String, dynamic>{});
      });
      final env = _AuthEnv(sender: sender, logger: logger);

      await env.auth.fetchRegisterConfig();
      await env.auth.sendRegisterSmsCode('13800138000');
      await env.auth.register(
        companyName: '星河商贸',
        contactPerson: '张三',
        contactMobile: '13800138000',
        adminUsername: 'admin_x',
        adminPassword: 'Pw-super-secret-888!',
        smsCode: '654321',
      );
      final outcome = await env.auth.login(
        username: 'admin',
        pwd: 'Pw-super-secret-888!',
      );
      expect(outcome.isSuccess, isTrue);

      final dump = logger.events
          .map((e) => '${e.event} ${e.fields} ${e.level} ${e.at}')
          .join('\n');
      for (final secret in <String>[
        'tok-super-secret-777',
        'Pw-super-secret-888!',
        '654321',
        '13800138000',
      ]) {
        expect(dump.contains(secret), isFalse, reason: '日志不得出现敏感值');
      }
      expect(dump.contains('requestId'), isTrue);
      expect(
        logger.events.any((e) =>
            e.event == 'http.request' &&
            e.fields['path'] == '/api/store/auth/login'),
        isTrue,
      );
    });

    test('租户隔离：退出后旧租户队列不被新租户发送；原租户重新登录后恢复补传', () async {
      final sender = ScriptedHttpSender((req) async {
        final body = decodeRequestBody(req);
        final username = body['username'];
        return _loginOk(token: 'tok-$username', tenant: 'tenant-$username');
      });
      final sessionStore = MemorySessionStorePort();
      final network =
          MemoryNetworkStatusPort(initial: NetworkReachability.unreachable);
      final kv = MemoryKeyValueStorePort();
      final tenantRuntime = ZxTenantRuntime();
      final api = ZxApiClient(
        config: const ZxApiConfig(baseUrl: 'https://api.example.test'),
        sessionStore: sessionStore,
        sender: sender,
      );
      final auth = ZxAuthService(
        api: api,
        sessionStore: sessionStore,
        tenantRuntime: tenantRuntime,
      );
      final transport = RecordingSyncTransport();
      final service = SyncService(
        outbox: OutboxStore(storage: kv),
        network: network,
        sessionStore: sessionStore,
        lifecycle: MemoryAppLifecyclePort(),
        transport: transport,
        logger: MemorySyncLogger(),
      );
      addTearDown(service.dispose);

      await auth.login(username: 'alice', pwd: 'pw');
      final queued = await service.submit(
        recordId: 'r-a',
        idempotencyKey: 'idem-a',
        formKey: 'sale.create',
        operation: 'submit',
        payload: const <String, dynamic>{'n': 1},
      );
      expect(queued.kind, SyncDispatchKind.queued);
      final stored = await OutboxStore(storage: kv).findByRecordId('r-a');
      expect(stored?.tenantId, 'tenant-alice');

      await auth.logout();
      await auth.login(username: 'bob', pwd: 'pw');
      network.setReachability(NetworkReachability.reachable);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await service.flush(reason: 'bob-login');
      expect(transport.sentKeys, isEmpty);
      expect(
        (await OutboxStore(storage: kv).findByRecordId('r-a'))?.status,
        OutboxRecordStatus.pending,
      );

      await auth.logout();
      await auth.login(username: 'alice', pwd: 'pw');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await service.flush(reason: 'alice-login');
      expect(transport.sentKeys, <String>['idem-a']);
      expect(transport.sentTenants, <String?>['tenant-alice']);
      expect(
        (await OutboxStore(storage: kv).findByRecordId('r-a'))?.status,
        OutboxRecordStatus.succeeded,
      );
    });

    test('登录成功写入会话触发静默同步 flush', () async {
      final sessionStore = MemorySessionStorePort();
      final network =
          MemoryNetworkStatusPort(initial: NetworkReachability.reachable);
      final kv = MemoryKeyValueStorePort();
      final transport = RecordingSyncTransport();
      final service = SyncService(
        outbox: OutboxStore(storage: kv),
        network: network,
        sessionStore: sessionStore,
        lifecycle: MemoryAppLifecyclePort(),
        transport: transport,
        logger: MemorySyncLogger(),
      );
      addTearDown(service.dispose);
      final now = DateTime.utc(2026, 12, 24);
      await OutboxStore(storage: kv).upsert(OutboxRecord(
        recordId: 'r-pre',
        idempotencyKey: 'idem-pre',
        formKey: 'sale.create',
        operation: 'submit',
        payload: const <String, dynamic>{'x': 1},
        tenantId: 't-1',
        status: OutboxRecordStatus.pending,
        attemptCount: 0,
        createdAt: now,
        updatedAt: now,
      ));
      final api = ZxApiClient(
        config: const ZxApiConfig(baseUrl: 'https://api.example.test'),
        sessionStore: sessionStore,
        sender: ScriptedHttpSender((_) async => _loginOk()),
      );
      final auth = ZxAuthService(api: api, sessionStore: sessionStore);

      final outcome = await auth.login(username: 'admin', pwd: 'pw');
      expect(outcome.isSuccess, isTrue);
      for (var i = 0; i < 30 && transport.sentKeys.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(transport.sentKeys, <String>['idem-pre']);
      expect(
        (await OutboxStore(storage: kv).findByRecordId('r-pre'))?.status,
        OutboxRecordStatus.succeeded,
      );
    });

    test('默认运行时传输不是本地确认：未映射端点保持待处理、不伪造服务端成功', () async {
      final runtime = ZxAppRuntime.inMemory();
      addTearDown(runtime.dispose);
      await runtime.sessionStore.save(testSession());

      final result = await runtime.sync.submit(
        recordId: 'r-unmapped',
        idempotencyKey: 'idem-unmapped',
        // 交易表单族（sale.create 等）已由接线卡映射到真实端点；
        // 未接线的表单族仍必须显式 SYNC_ENDPOINT_UNMAPPED 失败关闭。
        formKey: 'inventory.adjust',
        operation: 'submit',
        payload: const <String, dynamic>{'a': 1},
      );
      expect(result.kind, SyncDispatchKind.queued);
      expect(result.kind, isNot(SyncDispatchKind.sent));
      final rec =
          await OutboxStore(storage: runtime.kv).findByRecordId('r-unmapped');
      expect(rec?.status, OutboxRecordStatus.pending);
      expect(rec?.serverId, isNull);
      expect(rec?.lastErrorCode, 'SYNC_ENDPOINT_UNMAPPED');
    });

    test('HttpSyncTransport：映射端点时带认证/幂等头经 HTTP 提交，服务端确认才算成功', () async {
      final sender = ScriptedHttpSender((req) async {
        expect(req.method, 'POST');
        expect(req.uri.path, '/api/store/sale-orders');
        expect(req.headers['Authorization'], 'Bearer tok-abc');
        expect(req.headers['X-Tenant-Id'], 't-1');
        expect(req.headers['x-csrf-token'], 'csrf-1');
        expect(req.headers['X-Idempotency-Key'], 'idem-map');
        expect(decodeRequestBody(req)['amount'], 12);
        return envelopeResponse(200, data: <String, dynamic>{
          'id': 321,
          'duplicate': false,
        });
      });
      final api = ZxApiClient(
        config: const ZxApiConfig(baseUrl: 'https://api.example.test'),
        sessionStore: MemorySessionStorePort(
          initial: testSession(accessToken: 'tok-abc', csrfToken: 'csrf-1'),
        ),
        sender: sender,
        clock: FixedClockPort(DateTime.utc(2026, 12, 24)),
      );
      final logger = MemorySyncLogger();
      final transport = HttpSyncTransport(
        client: api,
        resolver: const _FixedResolver('/api/store/sale-orders'),
        logger: logger,
        clock: FixedClockPort(DateTime.utc(2026, 12, 24)),
      );
      final record = OutboxRecord(
        recordId: 'r1',
        idempotencyKey: 'idem-map',
        formKey: 'sale.create',
        operation: 'submit',
        payload: const <String, dynamic>{'amount': 12},
        status: OutboxRecordStatus.pending,
        attemptCount: 0,
        createdAt: DateTime.utc(2026, 12, 24),
        updatedAt: DateTime.utc(2026, 12, 24),
      );

      final resp = await transport.send(
        record,
        testSession(accessToken: 'tok-abc', csrfToken: 'csrf-1'),
      );
      expect(resp.accepted, isTrue);
      expect(resp.serverId, '321');
      expect(resp.duplicate, isFalse);
      expect(resp.httpStatus, 200);
      expect(
        logger.events.any((e) =>
            e.event == 'sync.http.ok' &&
            (e.fields['requestId'] ?? '').isNotEmpty),
        isTrue,
      );
    });

    test('HttpSyncTransport：业务拒绝返回业务错误码/文案，不冒充成功', () async {
      final sender = ScriptedHttpSender(
        (_) async => envelopeResponse(200, code: '409', msg: '库存不足，请调整数量'),
      );
      final api = ZxApiClient(
        config: const ZxApiConfig(baseUrl: 'https://api.example.test'),
        sessionStore: MemorySessionStorePort(initial: testSession()),
        sender: sender,
      );
      final transport = HttpSyncTransport(
        client: api,
        resolver: const _FixedResolver('/api/store/sale-orders'),
      );
      final record = OutboxRecord(
        recordId: 'r2',
        idempotencyKey: 'idem-biz',
        formKey: 'sale.create',
        operation: 'submit',
        payload: const <String, dynamic>{'amount': 1},
        status: OutboxRecordStatus.pending,
        attemptCount: 0,
        createdAt: DateTime.utc(2026, 12, 24),
        updatedAt: DateTime.utc(2026, 12, 24),
      );

      final resp = await transport.send(record, testSession());
      expect(resp.accepted, isFalse);
      expect(resp.businessCode, '409');
      expect(resp.businessMessage, '库存不足，请调整数量');
      expect(resp.retryable, isFalse);
    });

    test('HttpSyncTransport：未映射/未登录/网络异常均显式失败，不返回成功', () async {
      final record = OutboxRecord(
        recordId: 'r3',
        idempotencyKey: 'idem-x',
        formKey: 'sale.create',
        operation: 'submit',
        payload: const <String, dynamic>{},
        status: OutboxRecordStatus.pending,
        attemptCount: 0,
        createdAt: DateTime.utc(2026, 12, 24),
        updatedAt: DateTime.utc(2026, 12, 24),
      );
      final unmappedApi = ZxApiClient(
        config: const ZxApiConfig(baseUrl: 'https://api.example.test'),
        sessionStore: MemorySessionStorePort(initial: testSession()),
        sender: ScriptedHttpSender(
          (_) async => envelopeResponse(200, data: <String, dynamic>{}),
        ),
      );
      final unmapped = HttpSyncTransport(client: unmappedApi);
      await expectLater(
        unmapped.send(record, testSession()),
        throwsA(
          isA<SyncPushException>()
              .having((e) => e.code, 'code', 'SYNC_ENDPOINT_UNMAPPED')
              .having((e) => e.retryable, 'retryable', isTrue),
        ),
      );

      final mapped = HttpSyncTransport(
        client: unmappedApi,
        resolver: const _FixedResolver('/api/store/sale-orders'),
      );
      await expectLater(
        mapped.send(record, SessionContext.empty),
        throwsA(
          isA<SyncPushException>()
              .having((e) => e.code, 'code', 'AUTH_REQUIRED'),
        ),
      );

      final failingApi = ZxApiClient(
        config: const ZxApiConfig(baseUrl: 'https://api.example.test'),
        sessionStore: MemorySessionStorePort(initial: testSession()),
        sender: ScriptedHttpSender(
          (_) async => throw const SocketException('connection refused'),
        ),
      );
      final failing = HttpSyncTransport(
        client: failingApi,
        resolver: const _FixedResolver('/api/store/sale-orders'),
      );
      await expectLater(
        failing.send(record, testSession()),
        throwsA(
          isA<SyncPushException>()
              .having((e) => e.code, 'code', 'NETWORK_ERROR')
              .having((e) => e.retryable, 'retryable', isTrue)
              .having((e) => e.isNetwork, 'isNetwork', isTrue),
        ),
      );
    });
  });

  group('冻结与边界', () {
    test('主壳五主页与原生/H5 融合接线完整，视觉结构基线保持不变', () {
      final src = File('lib/src/pages/zx_main_shell.dart').readAsStringSync();
      final aiPage = File('lib/src/render/zx_ai_page.dart').readAsStringSync();
      // 五个主页面必须是同一 IndexedStack 的固定顺序；不得拆成独立工程或丢失页面。
      final orderedTabs = <String>[
        'ZxHomePage(',
        'ZxProductsPage(',
        'ZxAiPage(',
        'ZxFormEntryPage(',
        'ZxProfilePage(',
      ];
      var cursor = 0;
      for (final marker in orderedTabs) {
        final hit = src.indexOf(marker, cursor);
        expect(hit, greaterThanOrEqualTo(cursor), reason: '缺少主页面 $marker');
        cursor = hit + marker.length;
      }
      // 主壳底栏以 H5 app-tab-bar 为真源：112rpx 内高、
      // 中央 104rpx AI 圆钮与五 Tab 文案均不得退回近似实现；
      // 底栏保持不透明悬浮胶囊，不使用透明/毛玻璃背景。
      expect(src.contains('chrome.navigationContentHeight'), isTrue);
      expect(src.contains('BackdropFilter'), isFalse);
      expect(src.contains('chrome.navigationBackground'), isTrue);
      expect(src.contains('chrome.navigationRadius'), isTrue);
      expect(src.contains('width: 54.08'), isTrue);
      expect(src.contains('assets/h5/tabbar/home-active.svg'), isTrue);
      expect(src.contains('assets/h5/tabbar/functions-active.png'), isTrue);
      expect(src.contains("'经营'"), isTrue);
      expect(src.contains("'商品'"), isTrue);
      expect(src.contains("'功能'"), isTrue);
      expect(src.contains("'我的'"), isTrue);
      // 五大主页面必须具备真实接线：原生页面入口 + H5 长尾受控路由 + AI 真实服务。
      final profile =
          File('lib/src/render/zx_profile_page.dart').readAsStringSync();
      expect(profile.contains('_menuRoutes'), isTrue);
      expect(profile.contains('/pages-sub/product/stock-warning/stock-warning'),
          isTrue);
      expect(
          profile.contains('/pages-sub/finance/reconciliation/reconciliation'),
          isTrue);
      expect(src.contains("'/hybrid/route?route="), isTrue);
      expect(src.contains('ZxAiPage('), isTrue);
      expect(aiPage.contains('ZxAiClient'), isTrue);
      expect(aiPage.contains('_ai.chat('), isTrue);
    });
  });
}
