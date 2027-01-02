import 'dart:async';

import '../api/http_sync_transport.dart';
import '../api/zx_trade_api.dart';
import '../api/zx_api_client.dart';
import '../api/zx_auth_service.dart';
import '../foundation/app_private_storage.dart';
import '../foundation/file_session_store.dart';
import '../foundation/file_sync_logger.dart';
import '../foundation/platform_ports.dart';
import '../foundation/memory_adapters.dart';
import '../foundation/file_kv_store.dart';
import 'outbox_store.dart';
import 'sync_engine.dart';
import 'sync_models.dart';

/// 同步服务：绑定触发源（网络恢复/前台/登录/手动），不向 UI 暴露同步状态文案。
class SyncService {
  SyncService({
    required OutboxStore outbox,
    required NetworkStatusPort network,
    required SessionStorePort sessionStore,
    required AppLifecyclePort lifecycle,
    SyncTransport? transport,
    ClockPort? clock,
    SyncLogger? logger,
  })  : _network = network,
        _sessionStore = sessionStore,
        _lifecycle = lifecycle,
        _logger = logger ?? MemorySyncLogger(),
        engine = SyncEngine(
          outbox: outbox,
          network: network,
          sessionStore: sessionStore,
          transport: transport,
          clock: clock,
          logger: logger,
        ) {
    _subs.add(_network.changes.listen((status) {
      if (status.isReachable) {
        unawaited(engine.flushPending(reason: 'network_recovered'));
      }
    }));
    _subs.add(_lifecycle.signals.listen((signal) {
      if (signal == AppLifecycleSignal.resumed) {
        unawaited(engine.flushPending(reason: 'app_resumed'));
      }
    }));
    _subs.add(_sessionStore.changes.listen((session) {
      if (session.isSignedIn) {
        unawaited(engine.flushPending(reason: 'session_signed_in'));
      }
    }));
  }

  final NetworkStatusPort _network;
  final SessionStorePort _sessionStore;
  final AppLifecyclePort _lifecycle;
  final SyncLogger _logger;
  final List<StreamSubscription<dynamic>> _subs = [];

  final SyncEngine engine;
  SyncLogger get logger => _logger;

  Future<SyncDispatchResult> submit({
    required String recordId,
    required String idempotencyKey,
    required String formKey,
    required String operation,
    required Map<String, dynamic> payload,
  }) {
    return engine.enqueueAndFlush(
      recordId: recordId,
      idempotencyKey: idempotencyKey,
      formKey: formKey,
      operation: operation,
      payload: payload,
    );
  }

  Future<void> flush({String reason = 'manual'}) =>
      engine.flushPending(reason: reason);

  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
  }
}

/// 应用运行时装配：同步服务 + 认证服务 + app-private 存储 + 持久诊断日志。
class ZxAppRuntime {
  ZxAppRuntime({
    required this.network,
    required this.sessionStore,
    required this.lifecycle,
    required this.logger,
    required this.kv,
    required this.apiClient,
    required this.auth,
    required this.sync,
    required this.tenantRuntime,
  });

  final MemoryNetworkStatusPort network;
  final SessionStorePort sessionStore;
  final MemoryAppLifecyclePort lifecycle;
  final SyncLogger logger;
  final KeyValueStorePort kv;
  final ZxApiClient apiClient;
  final ZxAuthService auth;
  final SyncService sync;
  final ZxTenantRuntime tenantRuntime;

  /// 测试/默认内存运行时。默认传输是 [HttpSyncTransport]（未映射端点失败关闭），
  /// 不再是 LocalAckSyncTransport；默认内存日志仅用于无持久目录的降级场景。
  factory ZxAppRuntime.inMemory({
    ZxApiConfig? apiConfig,
    SyncTransport? transport,
    SyncLogger? logger,
    ZxHttpSender? sender,
    SessionStorePort? sessionStore,
  }) {
    final net = MemoryNetworkStatusPort();
    final life = MemoryAppLifecyclePort();
    final kv = MemoryKeyValueStorePort();
    final sess = sessionStore ?? MemorySessionStorePort();
    final log = logger ?? MemorySyncLogger();
    final tenant = ZxTenantRuntime();
    final clock = const SystemClockPort();
    final client = ZxApiClient(
      config: apiConfig ?? ZxApiConfig.fromEnvironment(),
      sessionStore: sess,
      sender: sender,
      clock: clock,
      onDiagnostic: (event) => log.log(SyncLogEvent(
        at: clock.now(),
        level: event.ok ? 'info' : 'warn',
        event: 'http.request',
        fields: <String, String>{
          'method': event.method,
          'path': event.path,
          'requestId': event.requestId,
          'httpStatus': '${event.httpStatus ?? ''}',
          'elapsedMs': '${event.elapsedMs}',
          'errorCode': event.errorCode ?? '',
          'ok': '${event.ok}',
        },
      )),
    );
    final auth = ZxAuthService(
      api: client,
      sessionStore: sess,
      tenantRuntime: tenant,
      keyValueStore: kv,
    );
    final service = SyncService(
      outbox: OutboxStore(storage: kv),
      network: net,
      sessionStore: sess,
      lifecycle: life,
      transport: transport ??
          HttpSyncTransport(
              client: client,
              logger: log,
              resolver: const ZxTradeEndpointResolver()),
      clock: clock,
      logger: log,
    );
    return ZxAppRuntime(
      network: net,
      sessionStore: sess,
      lifecycle: life,
      logger: log,
      kv: kv,
      apiClient: client,
      auth: auth,
      sync: service,
      tenantRuntime: tenant,
    );
  }

  /// App 启动装配：app-private 目录下的会话、队列与诊断日志；默认 HTTP 传输。
  static Future<ZxAppRuntime> openAppPrivate({
    String? dataDirOverride,
    ZxApiConfig? apiConfig,
  }) async {
    final paths = await AppPrivatePaths.resolve(overrideDir: dataDirOverride);
    final kv = JsonFileKeyValueStore(paths.kvFile);
    final sess = FileSessionStore(storage: kv);
    final log = FileSyncLogger(paths.syncLogFile);
    final net = MemoryNetworkStatusPort();
    final life = MemoryAppLifecyclePort();
    final tenant = ZxTenantRuntime();
    final clock = const SystemClockPort();
    final client = ZxApiClient(
      config: apiConfig ?? ZxApiConfig.fromEnvironment(),
      sessionStore: sess,
      clock: clock,
      onDiagnostic: (event) => log.log(SyncLogEvent(
        at: clock.now(),
        level: event.ok ? 'info' : 'warn',
        event: 'http.request',
        fields: <String, String>{
          'method': event.method,
          'path': event.path,
          'requestId': event.requestId,
          'httpStatus': '${event.httpStatus ?? ''}',
          'elapsedMs': '${event.elapsedMs}',
          'errorCode': event.errorCode ?? '',
          'ok': '${event.ok}',
        },
      )),
    );
    final auth = ZxAuthService(
      api: client,
      sessionStore: sess,
      tenantRuntime: tenant,
      keyValueStore: kv,
    );
    final service = SyncService(
      outbox: OutboxStore(storage: kv),
      network: net,
      sessionStore: sess,
      lifecycle: life,
      transport: HttpSyncTransport(
        client: client,
        logger: log,
        clock: clock,
        resolver: const ZxTradeEndpointResolver(),
      ),
      clock: clock,
      logger: log,
    );
    return ZxAppRuntime(
      network: net,
      sessionStore: sess,
      lifecycle: life,
      logger: log,
      kv: kv,
      apiClient: client,
      auth: auth,
      sync: service,
      tenantRuntime: tenant,
    );
  }

  Future<void> flushDiagnostics() async {
    final current = logger;
    if (current is FileSyncLogger) await current.flush();
  }

  Future<void> dispose() async {
    await sync.dispose();
    await flushDiagnostics();
    await auth.dispose();
    final sess = sessionStore;
    if (sess is FileSessionStore) await sess.dispose();
  }
}

/// 应用默认装配（可由平台/测试替换运行时）。
class ZxSyncBootstrap {
  ZxSyncBootstrap._();

  static ZxAppRuntime? _runtime;
  static SyncService? _override;

  static ZxAppRuntime get runtime => _runtime ??= ZxAppRuntime.inMemory();

  static MemoryNetworkStatusPort get defaultNetwork => runtime.network;
  static SessionStorePort get defaultSessionStore => runtime.sessionStore;
  static MemoryAppLifecyclePort get defaultLifecycle => runtime.lifecycle;
  static SyncLogger get defaultLogger => runtime.logger;
  static KeyValueStorePort get defaultKv => runtime.kv;
  static SyncService get service => runtime.sync;
  static ZxAuthService get auth => runtime.auth;

  static void configureForApp(SyncService next) {
    _override = next;
  }

  static SyncService get instance => _override ?? service;

  /// App 启动装配（main 调用）：解析 app-private 目录、持久会话/队列/日志与真实 HTTP 传输。
  static Future<void> initialize({
    String? dataDirOverride,
    ZxAppRuntime? runtimeOverride,
  }) async {
    _override = null;
    _runtime = runtimeOverride ??
        await ZxAppRuntime.openAppPrivate(dataDirOverride: dataDirOverride);
  }

  static void setRuntimeForTest(ZxAppRuntime next) {
    _override = null;
    _runtime = next;
  }

  static void resetForTest() {
    _override = null;
    _runtime = null;
  }
}
