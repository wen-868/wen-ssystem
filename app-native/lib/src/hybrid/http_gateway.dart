/// 通用受控 HTTP 转发网关（原生侧）。
///
/// H5 页面在混合容器内通过统一 `request.ts` → `hybridRequest` → Bridge 发起 API 调用；
/// 长期凭据永不进入 WebView：认证/租户/CSRF 均由原生 [ZxApiClient] 从原生会话注入。
///
/// 约束（fail-closed）：
/// - 只接受相对路径 `/api/...`，禁止 scheme/host、`..`、反斜杠、fragment；
/// - 只接受 GET/POST/PUT/PATCH/DELETE；
/// - 不接受 H5 传入的 header（Authorization/X-Tenant-Id/x-csrf-token 一律由原生注入）；
/// - 请求体/查询参数必须是合法 JSON；401 映射为 Bridge UNAUTHORIZED，其它状态保留业务语义。
library;

import 'dart:convert';

import '../api/zx_api_client.dart';
import '../foundation/platform_ports.dart';
import 'hybrid_ports.dart';

class ZxHybridHttpGateway {
  ZxHybridHttpGateway({
    required ZxApiClient api,
    required SessionStorePort sessionStore,
  })  : _api = api,
        _sessionStore = sessionStore;

  final ZxApiClient _api;
  final SessionStorePort _sessionStore;

  static const Set<String> allowedMethods = <String>{
    'GET',
    'POST',
    'PUT',
    'PATCH',
    'DELETE',
  };

  static final RegExp _pathPattern = RegExp(r'^/api/[A-Za-z0-9_\-./:]+$');

  static const int maxDataChars = 200000;
  static const int maxQueryChars = 8192;

  /// 供 ZxBridgeDispatcher 注册为业务处理器。
  Future<Map<String, dynamic>> invoke(Map<String, dynamic> args) async {
    final session = await _sessionStore.read();
    if (!session.isSignedIn) {
      throw const ZxBridgeUnauthorizedException();
    }

    final method = (args['method'] ?? '').toString().trim().toUpperCase();
    if (!allowedMethods.contains(method)) {
      return _fail(ZxBridgeErrors.invalidArgument, '不支持的请求方法');
    }

    final path = (args['path'] ?? '').toString().trim();
    if (!isAllowedPath(path)) {
      return _fail(ZxBridgeErrors.invalidArgument, '不受支持的请求路径');
    }

    Map<String, String>? query;
    final rawQuery = args['query'];
    if (rawQuery is String && rawQuery.trim().isNotEmpty) {
      if (rawQuery.length > maxQueryChars) {
        return _fail(ZxBridgeErrors.invalidArgument, '请求参数过长');
      }
      try {
        final decoded = jsonDecode(rawQuery);
        if (decoded is! Map) {
          return _fail(ZxBridgeErrors.invalidArgument, '请求参数格式无效');
        }
        query = <String, String>{};
        decoded.forEach((key, value) {
          if (value != null) {
            query![key.toString()] =
                value is String ? value : jsonEncode(value);
          }
        });
      } catch (_) {
        return _fail(ZxBridgeErrors.invalidArgument, '请求参数格式无效');
      }
    }

    Object? body;
    final rawData = args['data'];
    if (rawData is String && rawData.trim().isNotEmpty) {
      if (rawData.length > maxDataChars) {
        return _fail(ZxBridgeErrors.invalidArgument, '请求内容过大');
      }
      try {
        body = jsonDecode(rawData);
      } catch (_) {
        return _fail(ZxBridgeErrors.invalidArgument, '请求内容格式无效');
      }
    }

    try {
      final res = await _api.request(
        method,
        path,
        body: (method == 'GET' || method == 'DELETE') ? null : body,
        query: query,
        auth: true,
      );
      return <String, dynamic>{
        'available': true,
        'status': res.httpStatus,
        'data': res.data,
      };
    } on ZxApiException catch (e) {
      return _mapError(e);
    }
  }

  static bool isAllowedPath(String raw) {
    if (raw.isEmpty || raw.length > 512) return false;
    if (raw.contains('..') ||
        raw.contains('//') ||
        raw.contains('\\') ||
        raw.contains('#') ||
        raw.contains(' ')) {
      return false;
    }
    if (!_pathPattern.hasMatch(raw)) return false;
    return true;
  }

  Map<String, dynamic> _mapError(ZxApiException e) {
    if (e.isUnauthorized) {
      throw const ZxBridgeUnauthorizedException();
    }
    final status = e.httpStatus ?? 0;
    if (status == 403) {
      return _failWith(
        ZxBridgeErrors.forbidden,
        '没有该操作权限',
        status: status,
        backendCode: e.code,
      );
    }
    if (status == 404) {
      return _failWith(
        ZxBridgeErrors.notFound,
        '请求的内容不存在',
        status: status,
        backendCode: e.code,
      );
    }
    if (status == 409) {
      return _failWith(
        ZxBridgeErrors.conflict,
        e.message.isEmpty ? '数据状态已变化，请稍后重试' : e.message,
        status: status,
        backendCode: e.code,
      );
    }
    if (status == 400 || status == 422) {
      return _failWith(
        ZxBridgeErrors.invalidArgument,
        e.message.isEmpty ? '请求参数有误' : e.message,
        status: status,
        backendCode: e.code,
      );
    }
    if (status >= 500) {
      return _failWith(
        ZxBridgeErrors.serverError,
        '系统繁忙，请稍后重试',
        status: status,
        backendCode: e.code,
      );
    }
    if (e.kind == ZxApiErrorKind.timeout) {
      return _fail(ZxBridgeErrors.timeout, '请求超时，请稍后重试');
    }
    if (e.kind == ZxApiErrorKind.network) {
      return _fail(ZxBridgeErrors.network, '网络连接失败，请检查网络后重试');
    }
    if (e.kind == ZxApiErrorKind.cancelled) {
      return _fail(ZxBridgeErrors.cancelled, '请求已取消');
    }
    return _failWith(
      ZxBridgeErrors.internalError,
      e.message.isEmpty ? '操作失败，请稍后重试' : e.message,
      status: status,
      backendCode: e.code,
    );
  }

  static Map<String, dynamic> _fail(String code, String message) =>
      <String, dynamic>{'available': false, 'code': code, 'message': message};

  static Map<String, dynamic> _failWith(
    String code,
    String message, {
    required int status,
    String? backendCode,
  }) =>
      <String, dynamic>{
        'available': false,
        'code': code,
        'message': message,
        'status': status,
        'backendCode': backendCode,
      };
}
