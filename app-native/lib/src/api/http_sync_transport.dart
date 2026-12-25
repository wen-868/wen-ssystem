import '../foundation/platform_ports.dart';
import '../sync/sync_engine.dart';
import '../sync/sync_models.dart';
import 'zx_api_client.dart';

String? _nonEmpty(dynamic raw) {
  if (raw == null) return null;
  final s = raw.toString();
  return s.isEmpty ? null : s;
}

String? _headerValue(Map<String, String> headers, String name) {
  final target = name.toLowerCase();
  for (final e in headers.entries) {
    if (e.key.toLowerCase() == target) return e.value;
  }
  return null;
}

/// 业务单据 → 服务端端点映射。本卡不接业务页面数据，默认映射为空；
/// 后续接线卡提供真实映射即可启用 HTTP 传输。
abstract class SyncEndpointResolver {
  const SyncEndpointResolver();

  String? resolve(OutboxRecord record);
}

class UnmappedSyncEndpointResolver extends SyncEndpointResolver {
  const UnmappedSyncEndpointResolver();

  @override
  String? resolve(OutboxRecord record) => null;
}

/// 真实 HTTP 同步传输：以 [ZxApiClient] 提交队列记录。
///
/// 未映射端点、未配置服务地址、网络失败均显式报可重试错误，记录保持待处理，
/// 不会伪造服务端成功。只有服务端 code=0 的响应才确认成功。
class HttpSyncTransport implements SyncTransport {
  HttpSyncTransport({
    required ZxApiClient client,
    SyncEndpointResolver resolver = const UnmappedSyncEndpointResolver(),
    SyncLogger? logger,
    ClockPort? clock,
  })  : _client = client,
        _resolver = resolver,
        _logger = logger,
        _clock = clock ?? const SystemClockPort();

  final ZxApiClient _client;
  final SyncEndpointResolver _resolver;
  final SyncLogger? _logger;
  final ClockPort _clock;

  void _log(String level, String event, Map<String, String> fields) {
    _logger?.log(SyncLogEvent(
      at: _clock.now(),
      level: level,
      event: event,
      fields: fields,
    ));
  }

  @override
  Future<SyncPushResponse> send(
    OutboxRecord record,
    SessionContext session,
  ) async {
    if (!session.isSignedIn) {
      throw const SyncPushException(
        code: 'AUTH_REQUIRED',
        message: '登录已失效，请重新登录',
        retryable: true,
        isNetwork: false,
      );
    }
    final endpoint = _resolver.resolve(record);
    if (endpoint == null) {
      _log('warn', 'sync.http.unmapped', {
        'recordId': record.recordId,
        'formKey': record.formKey,
        'operation': record.operation,
      });
      throw const SyncPushException(
        code: 'SYNC_ENDPOINT_UNMAPPED',
        message: '该单据尚未接入服务端接口',
        retryable: true,
        isNetwork: false,
      );
    }
    try {
      final res = await _client.request(
        'POST',
        endpoint,
        body: record.payload,
        headers: <String, String>{'X-Idempotency-Key': record.idempotencyKey},
        auth: true,
      );
      final data = res.dataAsMap;
      final duplicate = data['duplicate'] == true;
      // 服务端请求级幂等：同键同载荷重放首次成功响应时返回该头，单号仍来自原响应正文。
      final replayed = _headerValue(res.headers, 'X-Idempotency-Replayed')
              ?.trim()
              .toLowerCase() ==
          'true';
      final serverId = _nonEmpty(data['billNo']) ??
          _nonEmpty(data['orderNo']) ??
          _nonEmpty(data['purchaseNo']) ??
          _nonEmpty(data['receiptNo']) ??
          _nonEmpty(data['paymentNo']) ??
          _nonEmpty(data['returnNo']) ??
          _nonEmpty(data['return_no']) ??
          _nonEmpty(data['stock_no']) ??
          _nonEmpty(data['holdNo']) ??
          _nonEmpty(data['id']) ??
          _nonEmpty(data['serverId']);
      _log('info', 'sync.http.ok', {
        'recordId': record.recordId,
        'requestId': res.requestId,
        'httpStatus': '${res.httpStatus}',
        'endpoint': endpoint,
        'duplicate': duplicate.toString(),
        'replayed': replayed.toString(),
      });
      return SyncPushResponse(
        accepted: true,
        duplicate: duplicate,
        replayed: replayed,
        serverId: serverId,
        httpStatus: res.httpStatus,
      );
    } on ZxApiException catch (e) {
      _log('warn', 'sync.http.failed', {
        'recordId': record.recordId,
        'requestId': e.requestId ?? '',
        'httpStatus': '${e.httpStatus ?? ''}',
        'code': e.code,
        'endpoint': endpoint,
      });
      if (e.httpStatus == 409 && e.code == 'IDEMPOTENCY_IN_PROGRESS') {
        // 同键请求仍在服务端处理：保留同一幂等键与待重试记录，退避后重试；不视为成功。
        throw SyncPushException(
          code: 'IDEMPOTENCY_IN_PROGRESS',
          message: e.userMessage,
          retryable: true,
          httpStatus: e.httpStatus,
          isNetwork: false,
        );
      }
      if (e.kind == ZxApiErrorKind.business) {
        return SyncPushResponse(
          accepted: false,
          businessCode: e.code,
          businessMessage: e.userMessage,
          retryable: false,
          httpStatus: e.httpStatus,
        );
      }
      if (e.kind == ZxApiErrorKind.unauthorized) {
        throw SyncPushException(
          code: 'UNAUTHORIZED',
          message: e.userMessage,
          retryable: false,
          httpStatus: e.httpStatus,
          isNetwork: false,
        );
      }
      if (e.kind == ZxApiErrorKind.timeout) {
        throw const SyncPushException(
          code: 'NETWORK_TIMEOUT',
          message: '请求超时，请检查网络后重试',
          retryable: true,
          isNetwork: true,
        );
      }
      if (e.kind == ZxApiErrorKind.network) {
        throw const SyncPushException(
          code: 'NETWORK_ERROR',
          message: '网络异常，请稍后重试',
          retryable: true,
          isNetwork: true,
        );
      }
      if (e.kind == ZxApiErrorKind.cancelled) {
        throw SyncPushException(
          code: 'CANCELLED',
          message: e.userMessage,
          retryable: true,
          isNetwork: false,
        );
      }
      if (e.kind == ZxApiErrorKind.config) {
        throw SyncPushException(
          code: e.code,
          message: e.userMessage,
          retryable: true,
          isNetwork: false,
        );
      }
      if (e.kind == ZxApiErrorKind.malformed) {
        throw SyncPushException(
          code: 'MALFORMED_RESPONSE',
          message: e.userMessage,
          retryable: true,
          httpStatus: e.httpStatus,
          isNetwork: false,
        );
      }
      throw SyncPushException(
        code: 'SERVER_ERROR',
        message: e.userMessage,
        retryable: true,
        httpStatus: e.httpStatus,
        isNetwork: false,
      );
    }
  }
}
