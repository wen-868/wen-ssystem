/// 财务对账受控业务网关（原生侧）。
///
/// 只实现登记的 6 个语义化业务操作，不接受任意 URL / HTTP 方法 / header：
/// - reconciliation/customerList    → GET  /api/admin/reconciliation/customer
/// - reconciliation/customerDetail  → GET  /api/admin/reconciliation/customer/:customerId
/// - reconciliation/confirmCustomer → POST /api/admin/reconciliation/customer/:customerId/confirm
/// - reconciliation/supplierList    → GET  /api/admin/reconciliation/supplier
/// - reconciliation/supplierDetail  → GET  /api/admin/reconciliation/supplier/:supplierId
/// - reconciliation/confirmSupplier → POST /api/admin/reconciliation/supplier/:supplierId/confirm
///
/// 认证/租户/CSRF 由原生 [ZxApiClient] 从原生会话注入，H5 永不接触长期凭据；
/// customerId/supplierId 必须是正整数，startDate/endDate 只接受 YYYY-MM-DD；
/// 非法入参在发 HTTP 之前拒绝。401 抛出 ZxBridgeUnauthorizedException 由分派器统一去抖回原生清会话；
/// 403/404/409/5xx/超时保留业务错误语义、不清会话、不伪造成功。
library;

import '../api/zx_api_client.dart';
import '../foundation/platform_ports.dart';
import 'bridge_protocol.dart';
import 'hybrid_ports.dart';

class ZxReconciliationGateway {
  ZxReconciliationGateway({
    required ZxApiClient api,
    required SessionStorePort sessionStore,
  })  : _api = api,
        _sessionStore = sessionStore;

  final ZxApiClient _api;
  final SessionStorePort _sessionStore;

  // ZxApiConfig.resolve 只做 base+path 拼接（不自动加 /api）；原生 base 约定为 http://host:port。
  // 前缀必须与后端 routeConfig.prefix（/api/admin/reconciliation）对齐，测试有对齐守卫。
  static const String prefix = '/api/admin/reconciliation';
  static const String customerPath = '$prefix/customer';
  static const String supplierPath = '$prefix/supplier';

  static const List<String> dateArgs = <String>['startDate', 'endDate'];

  /// 供 ZxBridgeDispatcher 注册为业务处理器。
  Future<Map<String, dynamic>> invoke(
    String uri,
    Map<String, dynamic> args,
  ) async {
    final session = await _sessionStore.read();
    if (!session.isSignedIn) {
      throw const ZxBridgeUnauthorizedException();
    }
    try {
      switch (uri) {
        case ZxBridgeMethodRegistry.reconciliationCustomerList:
          return await _fetchList(customerPath, args);
        case ZxBridgeMethodRegistry.reconciliationSupplierList:
          return await _fetchList(supplierPath, args);
        case ZxBridgeMethodRegistry.reconciliationCustomerDetail:
          return await _fetchDetail(customerPath, 'customerId', args);
        case ZxBridgeMethodRegistry.reconciliationSupplierDetail:
          return await _fetchDetail(supplierPath, 'supplierId', args);
        case ZxBridgeMethodRegistry.reconciliationConfirmCustomer:
          return await _confirm(customerPath, 'customerId', args);
        case ZxBridgeMethodRegistry.reconciliationConfirmSupplier:
          return await _confirm(supplierPath, 'supplierId', args);
      }
      return _fail(ZxBridgeErrors.unknownMethod, '未登记的业务方法');
    } on ZxApiException catch (e) {
      return _mapError(e);
    }
  }

  /// 只读取白名单查询参数 startDate/endDate；任一非法即返回 null（不得发 HTTP）。
  Map<String, String>? _dateQuery(Map<String, dynamic> args) {
    final query = <String, String>{};
    for (final key in dateArgs) {
      if (!args.containsKey(key) || args[key] == null) continue;
      final raw = args[key];
      if (raw is! String || !_isValidDate(raw)) return null;
      query[key] = raw;
    }
    return query;
  }

  static final RegExp _datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  static bool _isValidDate(String raw) {
    if (!_datePattern.hasMatch(raw)) return false;
    final year = int.parse(raw.substring(0, 4));
    final month = int.parse(raw.substring(5, 7));
    final day = int.parse(raw.substring(8, 10));
    if (year < 1 || month < 1 || month > 12 || day < 1 || day > 31) {
      return false;
    }
    final parsed = DateTime.utc(year, month, day);
    return parsed.year == year && parsed.month == month && parsed.day == day;
  }

  /// customerId/supplierId 严格正整数。
  ///
  /// 真实 WebView 的 Bridge 入参来自 `zx://native/...?customerId=12` 的 query（全部是字符串），
  /// 因此接受规范十进制正整数字符串与 Dart int；零/负/小数/前导零/科学计数/注入串一律拒绝。
  static final RegExp _positiveIntPattern = RegExp(r'^[1-9]\d{0,17}$');

  static int? _positiveInt(dynamic raw) {
    if (raw is int) return raw > 0 ? raw : null;
    if (raw is String) {
      if (!_positiveIntPattern.hasMatch(raw)) return null;
      final parsed = int.tryParse(raw);
      return (parsed != null && parsed > 0) ? parsed : null;
    }
    return null;
  }

  Future<Map<String, dynamic>> _fetchList(
    String basePath,
    Map<String, dynamic> args,
  ) async {
    final query = _dateQuery(args);
    if (query == null) {
      return _fail(ZxBridgeErrors.invalidArgument, '查询参数无效');
    }
    final res = await _api.request(
      'GET',
      basePath,
      query: query.isEmpty ? null : query,
      auth: true,
    );
    final rows = _rows(res.data);
    return <String, dynamic>{
      'available': true,
      'list': rows,
      'total': rows.length,
    };
  }

  Future<Map<String, dynamic>> _fetchDetail(
    String basePath,
    String idKey,
    Map<String, dynamic> args,
  ) async {
    final id = _positiveInt(args[idKey]);
    if (id == null) {
      return _fail(ZxBridgeErrors.invalidArgument, '请求参数无效');
    }
    final query = _dateQuery(args);
    if (query == null) {
      return _fail(ZxBridgeErrors.invalidArgument, '查询参数无效');
    }
    final res = await _api.request(
      'GET',
      '$basePath/$id',
      query: query.isEmpty ? null : query,
      auth: true,
    );
    if (res.data is! Map) {
      return _fail(ZxBridgeErrors.internalError, '操作失败，请稍后重试');
    }
    final detail = Map<String, dynamic>.from(res.data as Map);
    return <String, dynamic>{'available': true, 'detail': detail};
  }

  Future<Map<String, dynamic>> _confirm(
    String basePath,
    String idKey,
    Map<String, dynamic> args,
  ) async {
    final id = _positiveInt(args[idKey]);
    if (id == null) {
      return _fail(ZxBridgeErrors.invalidArgument, '请求参数无效');
    }
    final res = await _api.request(
      'POST',
      '$basePath/$id/confirm',
      body: const <String, dynamic>{},
      auth: true,
    );
    final data = res.data is Map
        ? Map<String, dynamic>.from(res.data as Map)
        : <String, dynamic>{};
    final status = data['status'];
    // 只回传服务端真实返回的状态；服务端未给出时保持空串，绝不本地伪造 CONFIRMED。
    return <String, dynamic>{
      'available': true,
      idKey: id,
      'status': status is String ? status : '',
    };
  }

  static List<Map<String, dynamic>> _rows(dynamic data) {
    dynamic raw = data;
    if (data is Map) {
      raw = data['list'] ?? data['records'] ?? data['items'] ?? data['rows'];
    }
    if (raw is! List) return <Map<String, dynamic>>[];
    final out = <Map<String, dynamic>>[];
    for (final row in raw) {
      if (row is Map) out.add(Map<String, dynamic>.from(row));
    }
    return out;
  }

  Map<String, dynamic> _mapError(ZxApiException e) {
    if (e.isUnauthorized) {
      throw const ZxBridgeUnauthorizedException();
    }
    final status = e.httpStatus ?? 0;
    if (status == 403) return _fail(ZxBridgeErrors.forbidden, '没有该操作权限');
    if (status == 404) return _fail(ZxBridgeErrors.notFound, '请求的内容不存在');
    if (status == 409) {
      return _fail(ZxBridgeErrors.conflict, '数据状态已变化，请稍后重试');
    }
    if (status >= 500) return _fail(ZxBridgeErrors.serverError, '系统繁忙，请稍后重试');
    if (e.kind == ZxApiErrorKind.timeout) {
      return _fail(ZxBridgeErrors.timeout, '请求超时，请稍后重试');
    }
    if (e.kind == ZxApiErrorKind.network) {
      return _fail(ZxBridgeErrors.network, '网络连接失败，请检查网络后重试');
    }
    if (e.kind == ZxApiErrorKind.cancelled) {
      return _fail(ZxBridgeErrors.cancelled, '请求已取消');
    }
    return _fail(ZxBridgeErrors.internalError, '操作失败，请稍后重试');
  }

  static Map<String, dynamic> _fail(String code, String message) =>
      <String, dynamic>{'available': false, 'code': code, 'message': message};
}
