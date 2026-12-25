import 'dart:async';
import 'dart:math' as math;

import '../foundation/platform_ports.dart';
import 'outbox_store.dart';
import 'sync_models.dart';

abstract class SyncTransport {
  Future<SyncPushResponse> send(OutboxRecord record, SessionContext session);
}

/// 默认传输占位：未接真实后端时由上层注入真实实现。
/// 该实现显式报可重试错误（不伪造业务成功），记录会留在本地队列等待后续真实传输。
class UnconfiguredSyncTransport implements SyncTransport {
  const UnconfiguredSyncTransport();
  @override
  Future<SyncPushResponse> send(OutboxRecord record, SessionContext session) {
    throw const SyncPushException(
      code: 'TRANSPORT_NOT_CONFIGURED',
      message: 'sync transport not configured',
      retryable: true,
      isNetwork: false,
    );
  }
}

/// 基础阶段本地确认传输：仅用于无后端接线阶段的本地闭环与测试基线。
/// 不代表服务端已落单；真实业务接线时必须替换为 HTTP 传输。
class LocalAckSyncTransport implements SyncTransport {
  LocalAckSyncTransport({this.shouldFail, this.delay = Duration.zero});

  final FutureOr<void> Function(OutboxRecord record, SessionContext session)?
      shouldFail;
  final Duration delay;
  final List<String> sentIdempotencyKeys = [];

  @override
  Future<SyncPushResponse> send(OutboxRecord record, SessionContext session) async {
    if (delay != Duration.zero) await Future<void>.delayed(delay);
    final hook = shouldFail;
    if (hook != null) await hook(record, session);
    sentIdempotencyKeys.add(record.idempotencyKey);
    return SyncPushResponse(
      accepted: true,
      duplicate: false,
      serverId: 'local-${record.recordId}',
      httpStatus: 200,
    );
  }
}

class SyncEngine {
  SyncEngine({
    required OutboxStore outbox,
    required NetworkStatusPort network,
    required SessionStorePort sessionStore,
    SyncTransport? transport,
    ClockPort? clock,
    SyncLogger? logger,
    this.maxBackoffSeconds = 300,
    this.baseBackoffSeconds = 2,
  })  : _outbox = outbox,
        _network = network,
        _sessionStore = sessionStore,
        _transport = transport ?? const UnconfiguredSyncTransport(),
        _clock = clock ?? const SystemClockPort(),
        _logger = logger ?? MemorySyncLogger();

  final OutboxStore _outbox;
  final NetworkStatusPort _network;
  final SessionStorePort _sessionStore;
  final SyncTransport _transport;
  final ClockPort _clock;
  final SyncLogger _logger;
  final int maxBackoffSeconds;
  final int baseBackoffSeconds;

  bool _flushing = false;

  SyncLogger get logger => _logger;

  void _log(String level, String event, Map<String, String> fields) {
    _logger.log(SyncLogEvent(
      at: _clock.now(),
      level: level,
      event: event,
      fields: fields,
    ));
  }

  Future<SyncDispatchResult> enqueueAndFlush({
    required String recordId,
    required String idempotencyKey,
    required String formKey,
    required String operation,
    required Map<String, dynamic> payload,
  }) async {
    final now = _clock.now();
    final session = await _sessionStore.read();
    final tenantId = (session.tenantId ?? '').isEmpty ? null : session.tenantId;
    // 本地幂等去重按 (租户, 幂等键) 隔离；跨租户同键不得互相命中/屏蔽。
    final existing = await _outbox.findByIdempotencyKeyForTenant(
      idempotencyKey: idempotencyKey,
      tenantId: tenantId,
    );
    if (existing != null) {
      _log('info', 'sync.duplicate.enqueue', {
        'recordId': existing.recordId,
        'idempotencyKey': idempotencyKey,
        'formKey': formKey,
        'status': existing.status.name,
      });
      if (existing.status == OutboxRecordStatus.succeeded) {
        return SyncDispatchResult(
          kind: SyncDispatchKind.duplicate,
          recordId: existing.recordId,
          idempotencyKey: idempotencyKey,
          serverId: existing.serverId,
          httpStatus: int.tryParse(existing.lastHttpStatus ?? ''),
          replayed: existing.serverReplayed,
        );
      }
      if (existing.status == OutboxRecordStatus.dead) {
        return SyncDispatchResult(
          kind: SyncDispatchKind.rejected,
          recordId: existing.recordId,
          idempotencyKey: idempotencyKey,
          businessCode: existing.lastErrorCode,
          businessMessage: existing.lastErrorMessage,
          httpStatus: int.tryParse(existing.lastHttpStatus ?? ''),
        );
      }
      // pending/sending: 触发一次 flush，不重复入队。
      await flushPending();
      final after = await _outbox.findByIdempotencyKeyForTenant(
        idempotencyKey: idempotencyKey,
        tenantId: tenantId,
      );
      final afterStatus = after?.status;
      final afterHttp = int.tryParse(after?.lastHttpStatus ?? '');
      if (afterStatus == OutboxRecordStatus.succeeded) {
        return SyncDispatchResult(
          kind: SyncDispatchKind.sent,
          recordId: existing.recordId,
          idempotencyKey: idempotencyKey,
          serverId: after?.serverId,
          httpStatus: afterHttp,
          replayed: after?.serverReplayed ?? false,
        );
      }
      if (afterStatus == OutboxRecordStatus.dead) {
        return SyncDispatchResult(
          kind: SyncDispatchKind.rejected,
          recordId: existing.recordId,
          idempotencyKey: idempotencyKey,
          businessCode: after?.lastErrorCode,
          businessMessage: after?.lastErrorMessage,
          httpStatus: afterHttp,
        );
      }
      return SyncDispatchResult(
        kind: SyncDispatchKind.queued,
        recordId: existing.recordId,
        idempotencyKey: idempotencyKey,
        businessCode: after?.lastErrorCode,
        businessMessage: after?.lastErrorMessage,
        httpStatus: afterHttp,
      );
    }

    final record = OutboxRecord(
      recordId: recordId,
      idempotencyKey: idempotencyKey,
      formKey: formKey,
      operation: operation,
      payload: payload,
      tenantId: tenantId,
      status: OutboxRecordStatus.pending,
      attemptCount: 0,
      createdAt: now,
      updatedAt: now,
    );
    await _outbox.upsert(record);
    _log('info', 'sync.enqueue', {
      'recordId': recordId,
      'idempotencyKey': idempotencyKey,
      'formKey': formKey,
      'operation': operation,
    });

    // 在线优先直发；离线则静默留队。
    if (_network.current.isUnreachable) {
      _log('info', 'sync.queued.offline', {
        'recordId': recordId,
        'idempotencyKey': idempotencyKey,
        'formKey': formKey,
      });
      return SyncDispatchResult(
        kind: SyncDispatchKind.queued,
        recordId: recordId,
        idempotencyKey: idempotencyKey,
      );
    }

    return _sendOne(record);
  }

  Future<void> flushPending({String? reason}) async {
    if (_flushing) {
      _log('debug', 'sync.flush.skip.concurrent', {
        'reason': reason ?? '',
      });
      return;
    }
    _flushing = true;
    try {
      _log('info', 'sync.flush.start', {
        'reason': reason ?? '',
        'network': _network.current.reachability.name,
      });
      if (_network.current.isUnreachable) {
        _log('info', 'sync.flush.skip.offline', {'reason': reason ?? ''});
        return;
      }
      final session = await _sessionStore.read();
      final pending = await _outbox.pending();
      for (final record in pending) {
        if (record.tenantId != null && record.tenantId != session.tenantId) {
          // 历史租户的待处理记录不属于当前会话，不跨租户发送。
          continue;
        }
        final current = await _outbox.findByRecordId(record.recordId);
        if (current == null) continue;
        if (current.status == OutboxRecordStatus.succeeded ||
            current.status == OutboxRecordStatus.dead) {
          continue;
        }
        final nextAt = current.nextAttemptAt;
        if (nextAt != null && nextAt.isAfter(_clock.now())) {
          continue;
        }
        final result = await _sendOne(current);
        if (result.kind == SyncDispatchKind.queued) {
          // 网络/可重试失败：停止本轮，等待下次触发或退避到期。
          final err = current.lastErrorCode ?? '';
          if (_network.current.isUnreachable || err == 'NETWORK_UNREACHABLE') {
            break;
          }
        }
        if (result.kind == SyncDispatchKind.rejected) {
          // 业务拒绝：保留记录为 dead，继续处理后续独立记录。
          continue;
        }
      }
    } finally {
      _flushing = false;
    }
  }

  Future<SyncDispatchResult> _sendOne(OutboxRecord record) async {
    final session = await _sessionStore.read();
    if (record.tenantId != null && record.tenantId != session.tenantId) {
      return SyncDispatchResult(
        kind: SyncDispatchKind.queued,
        recordId: record.recordId,
        idempotencyKey: record.idempotencyKey,
      );
    }
    final now = _clock.now();
    final sending = record.copyWith(
      status: OutboxRecordStatus.sending,
      attemptCount: record.attemptCount + 1,
      updatedAt: now,
      clearLastErrorCode: true,
      clearLastErrorMessage: true,
      clearLastHttpStatus: true,
      clearNextAttemptAt: true,
    );
    await _outbox.upsert(sending);
    _log('info', 'sync.send.start', {
      'recordId': record.recordId,
      'idempotencyKey': record.idempotencyKey,
      'formKey': record.formKey,
      'attempt': sending.attemptCount.toString(),
    });

    try {
      final response = await _transport.send(sending, session);
      if (response.accepted) {
        final done = sending.copyWith(
          status: OutboxRecordStatus.succeeded,
          updatedAt: _clock.now(),
          serverId: response.serverId,
          serverReplayed: response.replayed,
          lastHttpStatus: response.httpStatus?.toString(),
          clearLastErrorCode: true,
          clearLastErrorMessage: true,
          clearNextAttemptAt: true,
        );
        await _outbox.upsert(done);
        final event = response.replayed
            ? 'sync.send.replayed'
            : (response.duplicate ? 'sync.send.duplicate' : 'sync.send.ok');
        _log('info', event, {
          'recordId': record.recordId,
          'idempotencyKey': record.idempotencyKey,
          'formKey': record.formKey,
          'attempt': sending.attemptCount.toString(),
          'httpStatus': (response.httpStatus ?? '').toString(),
          'serverId': response.serverId ?? '',
          'replayed': response.replayed.toString(),
        });
        return SyncDispatchResult(
          kind: response.duplicate ? SyncDispatchKind.duplicate : SyncDispatchKind.sent,
          recordId: record.recordId,
          idempotencyKey: record.idempotencyKey,
          serverId: response.serverId,
          httpStatus: response.httpStatus,
          replayed: response.replayed,
        );
      }

      // 明确业务拒绝：不重试，不冒充网络/同步状态；返回业务错误给上层。
      final rejected = sending.copyWith(
        status: OutboxRecordStatus.dead,
        updatedAt: _clock.now(),
        lastErrorCode: response.businessCode ?? 'BUSINESS_REJECTED',
        lastErrorMessage: response.businessMessage ?? '业务请求被拒绝',
        lastHttpStatus: response.httpStatus?.toString(),
        clearNextAttemptAt: true,
      );
      await _outbox.upsert(rejected);
      _log('warn', 'sync.send.rejected', {
        'recordId': record.recordId,
        'idempotencyKey': record.idempotencyKey,
        'formKey': record.formKey,
        'httpStatus': (response.httpStatus ?? '').toString(),
        'businessCode': response.businessCode ?? '',
      });
      return SyncDispatchResult(
        kind: SyncDispatchKind.rejected,
        recordId: record.recordId,
        idempotencyKey: record.idempotencyKey,
        businessCode: response.businessCode,
        businessMessage: response.businessMessage,
        httpStatus: response.httpStatus,
      );
    } catch (e) {
      final ex = _asPushException(e);
      final retryable = ex.retryable;
      final nowErr = _clock.now();
      if (!retryable) {
        final dead = sending.copyWith(
          status: OutboxRecordStatus.dead,
          updatedAt: nowErr,
          lastErrorCode: ex.code,
          lastErrorMessage: ex.message,
          lastHttpStatus: ex.httpStatus?.toString(),
          clearNextAttemptAt: true,
        );
        await _outbox.upsert(dead);
        _log('error', 'sync.send.dead', {
          'recordId': record.recordId,
          'idempotencyKey': record.idempotencyKey,
          'formKey': record.formKey,
          'code': ex.code,
          'httpStatus': (ex.httpStatus ?? '').toString(),
        });
        return SyncDispatchResult(
          kind: SyncDispatchKind.rejected,
          recordId: record.recordId,
          idempotencyKey: record.idempotencyKey,
          businessCode: ex.code,
          businessMessage: ex.message,
          httpStatus: ex.httpStatus,
        );
      }

      final backoff = _backoffForAttempt(sending.attemptCount);
      final pending = sending.copyWith(
        status: OutboxRecordStatus.pending,
        updatedAt: nowErr,
        nextAttemptAt: nowErr.add(backoff),
        lastErrorCode: ex.code,
        lastErrorMessage: ex.message,
        lastHttpStatus: ex.httpStatus?.toString(),
      );
      await _outbox.upsert(pending);
      _log('warn', 'sync.send.retry_later', {
        'recordId': record.recordId,
        'idempotencyKey': record.idempotencyKey,
        'formKey': record.formKey,
        'attempt': sending.attemptCount.toString(),
        'code': ex.code,
        'httpStatus': (ex.httpStatus ?? '').toString(),
        'nextAttemptAt': pending.nextAttemptAt?.toIso8601String() ?? '',
      });
      return SyncDispatchResult(
        kind: SyncDispatchKind.queued,
        recordId: record.recordId,
        idempotencyKey: record.idempotencyKey,
        businessCode: ex.code,
        businessMessage: ex.message,
        httpStatus: ex.httpStatus,
      );
    }
  }

  SyncPushException _asPushException(Object e) {
    if (e is SyncPushException) return e;
    return SyncPushException(
      code: 'TRANSPORT_ERROR',
      message: e.toString(),
      retryable: true,
    );
  }

  Duration _backoffForAttempt(int attempt) {
    final exp = math.min(attempt - 1, 8);
    final seconds = math.min(maxBackoffSeconds, baseBackoffSeconds * math.pow(2, exp).toInt());
    return Duration(seconds: seconds);
  }
}
