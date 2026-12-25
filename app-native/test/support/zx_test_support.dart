import 'dart:convert';

import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/foundation/platform_ports.dart';
import 'package:zxform_engine/src/sync/sync_engine.dart';
import 'package:zxform_engine/src/sync/sync_models.dart';

/// 脚本化 HTTP 发送器：在 HTTP 边界替换真实插座，用于确定性驱动测试；
/// 它不模拟业务成功——测试里每个响应都由用例显式写出。
class ScriptedHttpSender implements ZxHttpSender {
  ScriptedHttpSender(this.handler);

  final Future<ZxHttpExchangeResponse> Function(ZxHttpExchangeRequest request)
      handler;
  final List<ZxHttpExchangeRequest> requests = [];

  @override
  Future<ZxHttpExchangeResponse> send(ZxHttpExchangeRequest request) {
    requests.add(request);
    return handler(request);
  }
}

ZxHttpExchangeResponse envelopeResponse(
  int status, {
  String code = '0',
  String msg = '成功',
  dynamic data,
  String traceId = 'trace-1',
  Map<String, String> headers = const <String, String>{},
}) {
  return ZxHttpExchangeResponse(
    statusCode: status,
    body: jsonEncode(<String, dynamic>{
      'code': code,
      'msg': msg,
      'data': data,
      'traceId': traceId,
    }),
    headers: headers,
  );
}

Map<String, dynamic> decodeRequestBody(ZxHttpExchangeRequest request) {
  final raw = request.body;
  if (raw == null || raw.isEmpty) return <String, dynamic>{};
  return Map<String, dynamic>.from(jsonDecode(raw) as Map);
}

SessionContext testSession({
  String? accessToken = 'token-abc',
  String? csrfToken = 'csrf-xyz',
  String? tenantId = 't-1',
  String? storeId = 's-1',
  String? userId = 'u-1',
}) {
  return SessionContext(
    accessToken: accessToken,
    csrfToken: csrfToken,
    tenantId: tenantId,
    storeId: storeId,
    userId: userId,
  );
}

class RecordingSyncTransport implements SyncTransport {
  RecordingSyncTransport({this.delay = Duration.zero});

  final Duration delay;
  final List<String> sentKeys = [];
  final List<String> sentRecordIds = [];
  final List<String?> sentTenants = [];

  @override
  Future<SyncPushResponse> send(
    OutboxRecord record,
    SessionContext session,
  ) async {
    if (delay != Duration.zero) {
      await Future<void>.delayed(delay);
    }
    sentKeys.add(record.idempotencyKey);
    sentRecordIds.add(record.recordId);
    sentTenants.add(session.tenantId);
    return SyncPushResponse(
      accepted: true,
      duplicate: false,
      serverId: 'srv-${record.recordId}',
      httpStatus: 200,
    );
  }
}
