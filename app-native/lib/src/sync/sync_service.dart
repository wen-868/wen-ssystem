import 'dart:async';
import 'dart:io';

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

  Future<void> flush({String reason = 'manual'}) => engine.flushPending(reason: reason);

  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
  }
}

/// 应用默认装配（可在测试/后续平台适配中替换）。
class ZxSyncBootstrap {
  ZxSyncBootstrap._();

  static final MemoryNetworkStatusPort defaultNetwork = MemoryNetworkStatusPort();
  static final MemorySessionStorePort defaultSessionStore = MemorySessionStorePort();
  static final MemoryAppLifecyclePort defaultLifecycle = MemoryAppLifecyclePort();
  static final MemorySyncLogger defaultLogger = MemorySyncLogger();

  static KeyValueStorePort _buildDefaultStore() {
    try {
      final dir = Directory('${Directory.systemTemp.path}/zhixiang_native_sync');
      return JsonFileKeyValueStore('${dir.path}/outbox.json');
    } catch (_) {
      return MemoryKeyValueStorePort();
    }
  }

  static final KeyValueStorePort defaultKv = _buildDefaultStore();

  static final SyncService service = SyncService(
    outbox: OutboxStore(storage: defaultKv),
    network: defaultNetwork,
    sessionStore: defaultSessionStore,
    lifecycle: defaultLifecycle,
    transport: LocalAckSyncTransport(),
    logger: defaultLogger,
  );

  static void configureForApp(SyncService next) {
    _override = next;
  }

  static SyncService? _override;
  static SyncService get instance => _override ?? service;
}
