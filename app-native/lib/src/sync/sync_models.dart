import 'dart:convert';

enum OutboxRecordStatus {
  pending,
  sending,
  succeeded,
  dead,
}

class OutboxRecord {
  final String recordId;
  final String idempotencyKey;
  final String formKey;
  final String operation;
  final Map<String, dynamic> payload;
  /// 入队时所属租户；不同租户的待处理记录不会被其他租户的会话发送。
  final String? tenantId;
  final OutboxRecordStatus status;
  final int attemptCount;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? nextAttemptAt;
  final String? lastErrorCode;
  final String? lastErrorMessage;
  final String? lastHttpStatus;
  final String? serverId;
  /// 服务端返回 `X-Idempotency-Replayed: true`：本次成功响应是重放首次结果，未新建单据。
  final bool serverReplayed;

  const OutboxRecord({
    required this.recordId,
    required this.idempotencyKey,
    required this.formKey,
    required this.operation,
    required this.payload,
    this.tenantId,
    required this.status,
    required this.attemptCount,
    required this.createdAt,
    required this.updatedAt,
    this.nextAttemptAt,
    this.lastErrorCode,
    this.lastErrorMessage,
    this.lastHttpStatus,
    this.serverId,
    this.serverReplayed = false,
  });

  OutboxRecord copyWith({
    OutboxRecordStatus? status,
    int? attemptCount,
    DateTime? updatedAt,
    DateTime? nextAttemptAt,
    bool clearNextAttemptAt = false,
    String? lastErrorCode,
    bool clearLastErrorCode = false,
    String? lastErrorMessage,
    bool clearLastErrorMessage = false,
    String? lastHttpStatus,
    bool clearLastHttpStatus = false,
    String? serverId,
    bool clearServerId = false,
    bool? serverReplayed,
  }) {
    return OutboxRecord(
      recordId: recordId,
      idempotencyKey: idempotencyKey,
      formKey: formKey,
      operation: operation,
      payload: payload,
      tenantId: tenantId,
      status: status ?? this.status,
      attemptCount: attemptCount ?? this.attemptCount,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      nextAttemptAt:
          clearNextAttemptAt ? null : (nextAttemptAt ?? this.nextAttemptAt),
      lastErrorCode:
          clearLastErrorCode ? null : (lastErrorCode ?? this.lastErrorCode),
      lastErrorMessage: clearLastErrorMessage
          ? null
          : (lastErrorMessage ?? this.lastErrorMessage),
      lastHttpStatus:
          clearLastHttpStatus ? null : (lastHttpStatus ?? this.lastHttpStatus),
      serverId: clearServerId ? null : (serverId ?? this.serverId),
      serverReplayed: serverReplayed ?? this.serverReplayed,
    );
  }

  Map<String, dynamic> toJson() => {
        'recordId': recordId,
        'idempotencyKey': idempotencyKey,
        'formKey': formKey,
        'operation': operation,
        'payload': payload,
        'tenantId': tenantId,
        'status': status.name,
        'attemptCount': attemptCount,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'nextAttemptAt': nextAttemptAt?.toIso8601String(),
        'lastErrorCode': lastErrorCode,
        'lastErrorMessage': lastErrorMessage,
        'lastHttpStatus': lastHttpStatus,
        'serverId': serverId,
        'serverReplayed': serverReplayed,
      };

  static OutboxRecord fromJson(Map<String, dynamic> json) {
    OutboxRecordStatus parseStatus(String? raw) {
      for (final s in OutboxRecordStatus.values) {
        if (s.name == raw) return s;
      }
      return OutboxRecordStatus.pending;
    }

    DateTime parseTime(String? raw, DateTime fallback) {
      if (raw == null || raw.isEmpty) return fallback;
      return DateTime.tryParse(raw) ?? fallback;
    }

    DateTime? parseMaybe(String? raw) {
      if (raw == null || raw.isEmpty) return null;
      return DateTime.tryParse(raw);
    }

    final now = DateTime.fromMillisecondsSinceEpoch(0);
    final payloadRaw = json['payload'];
    return OutboxRecord(
      recordId: (json['recordId'] ?? '').toString(),
      idempotencyKey: (json['idempotencyKey'] ?? '').toString(),
      formKey: (json['formKey'] ?? '').toString(),
      operation: (json['operation'] ?? '').toString(),
      payload: payloadRaw is Map
          ? Map<String, dynamic>.from(payloadRaw)
          : <String, dynamic>{},
      tenantId: (json['tenantId'] == null || json['tenantId'].toString().isEmpty)
          ? null
          : json['tenantId'].toString(),
      status: parseStatus(json['status']?.toString()),
      attemptCount: (json['attemptCount'] is num)
          ? (json['attemptCount'] as num).toInt()
          : 0,
      createdAt: parseTime(json['createdAt']?.toString(), now),
      updatedAt: parseTime(json['updatedAt']?.toString(), now),
      nextAttemptAt: parseMaybe(json['nextAttemptAt']?.toString()),
      lastErrorCode: json['lastErrorCode']?.toString(),
      lastErrorMessage: json['lastErrorMessage']?.toString(),
      lastHttpStatus: json['lastHttpStatus']?.toString(),
      serverId: json['serverId']?.toString(),
      serverReplayed: json['serverReplayed'] == true,
    );
  }

  static String encodeList(List<OutboxRecord> records) =>
      jsonEncode(records.map((e) => e.toJson()).toList());

  static List<OutboxRecord> decodeList(String raw) {
    if (raw.trim().isEmpty) return [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];
    final out = <OutboxRecord>[];
    for (final item in decoded) {
      if (item is Map) {
        final record = OutboxRecord.fromJson(Map<String, dynamic>.from(item));
        if (record.recordId.isNotEmpty && record.idempotencyKey.isNotEmpty) {
          out.add(record);
        }
      }
    }
    return out;
  }
}

enum SyncDispatchKind {
  sent,
  queued,
  duplicate,
  rejected,
}

class SyncDispatchResult {
  final SyncDispatchKind kind;
  final String recordId;
  final String idempotencyKey;
  final String? serverId;
  final String? businessCode;
  final String? businessMessage;
  final int? httpStatus;
  /// 服务端 `X-Idempotency-Replayed: true` 重放（同一正式单号、未重复建单）。
  final bool replayed;

  const SyncDispatchResult({
    required this.kind,
    required this.recordId,
    required this.idempotencyKey,
    this.serverId,
    this.businessCode,
    this.businessMessage,
    this.httpStatus,
    this.replayed = false,
  });

  bool get isSent => kind == SyncDispatchKind.sent;
  bool get isQueued => kind == SyncDispatchKind.queued;
  bool get isDuplicate => kind == SyncDispatchKind.duplicate;
  bool get isRejected => kind == SyncDispatchKind.rejected;
  bool get isReplayed => replayed;
}

class SyncPushResponse {
  final bool accepted;
  final bool duplicate;
  final String? serverId;
  final String? businessCode;
  final String? businessMessage;
  final bool retryable;
  final int? httpStatus;
  /// 服务端响应头 `X-Idempotency-Replayed: true`。
  final bool replayed;

  const SyncPushResponse({
    required this.accepted,
    this.duplicate = false,
    this.serverId,
    this.businessCode,
    this.businessMessage,
    this.retryable = false,
    this.httpStatus,
    this.replayed = false,
  });
}

class SyncPushException implements Exception {
  final String code;
  final String message;
  final bool retryable;
  final int? httpStatus;
  final bool isNetwork;

  const SyncPushException({
    required this.code,
    required this.message,
    this.retryable = true,
    this.httpStatus,
    this.isNetwork = false,
  });

  @override
  String toString() => 'SyncPushException($code,$httpStatus,retryable=$retryable)';
}

class SyncLogEvent {
  final DateTime at;
  final String level;
  final String event;
  final Map<String, String> fields;

  const SyncLogEvent({
    required this.at,
    required this.level,
    required this.event,
    required this.fields,
  });
}

abstract class SyncLogger {
  void log(SyncLogEvent event);
}

class MemorySyncLogger implements SyncLogger {
  final List<SyncLogEvent> events = [];
  @override
  void log(SyncLogEvent event) {
    events.add(event);
  }
}
