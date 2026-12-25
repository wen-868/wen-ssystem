/// 库存预警受控业务网关（原生侧）。
///
/// 仅实现登记的 3 个语义化业务操作，不接受任意 URL / HTTP 方法 / header：
/// - stockWarning/list        → GET  /api/admin/stock-warnings
/// - stockWarning/configs     → GET  /api/admin/stock-warnings/configs
/// - stockWarning/saveConfig  → POST /api/admin/stock-warnings/config
///
/// 认证/租户/CSRF 由原生 [ZxApiClient] 从原生会话注入，H5 永不接触长期凭据；
/// 401 抛出 ZxBridgeUnauthorizedException 由分派器统一去抖回原生清会话；
/// 403/404/409/5xx/超时保留业务错误语义、不清会话、不伪造成功。
library;

import 'dart:convert';

import '../api/zx_api_client.dart';
import '../foundation/platform_ports.dart';
import 'bridge_protocol.dart';
import 'hybrid_ports.dart';

class ZxStockWarningGateway {
  ZxStockWarningGateway({
    required ZxApiClient api,
    required SessionStorePort sessionStore,
    this.maxConfigs = maxConfigsDefault,
  })  : _api = api,
        _sessionStore = sessionStore;

  final ZxApiClient _api;
  final SessionStorePort _sessionStore;

  /// 单次保存允许的阈值配置条数防御上限（实际受 schema 4096 字符限制；
  /// H5 侧按 ≤50 条且序列化 ≤3500 字符分片提交，单片远低于该上限）。
  static const int maxConfigsDefault = 200;
  final int maxConfigs;

  // ZxApiConfig.resolve 只做 base+path 拼接（不自动加 /api）；原生 base 约定为 http://host:port。
  // 路径必须与后端 routeConfig.prefix（/api/admin/stock-warnings）对齐，测试有对齐守卫。
  static const String listPath = '/api/admin/stock-warnings';
  static const String configsPath = '/api/admin/stock-warnings/configs';
  static const String configPath = '/api/admin/stock-warnings/config';

  /// 供 ZxBridgeDispatcher 注册为业务处理器。
  Future<Map<String, dynamic>> invoke(
    String uri,
    Map<String, dynamic> args,
  ) async {
    final session = await _sessionStore.read();
    if (!session.isSignedIn) {
      throw const ZxBridgeUnauthorizedException();
    }
    switch (uri) {
      case ZxBridgeMethodRegistry.stockWarningList:
        return _fetchList(session, listPath);
      case ZxBridgeMethodRegistry.stockWarningConfigs:
        return _fetchList(session, configsPath);
      case ZxBridgeMethodRegistry.stockWarningSaveConfig:
        return _saveConfig(session, args);
    }
    return _fail(ZxBridgeErrors.unknownMethod, '未登记的业务方法');
  }

  Map<String, String> _storeQuery(SessionContext session) {
    final storeId = (session.storeId ?? '').trim();
    if (storeId.isEmpty) return const <String, String>{};
    return <String, String>{'storeId': storeId};
  }

  Future<Map<String, dynamic>> _fetchList(
      SessionContext session, String path) async {
    try {
      final res = await _api.request('GET', path,
          query: _storeQuery(session), auth: true);
      final rows = _rows(res.data);
      return <String, dynamic>{
        'available': true,
        'list': rows,
        'total': rows.length,
      };
    } on ZxApiException catch (e) {
      return _mapError(e);
    }
  }

  Future<Map<String, dynamic>> _saveConfig(
    SessionContext session,
    Map<String, dynamic> args,
  ) async {
    final payload = args['payload'];
    if (payload is! String) {
      return _fail(ZxBridgeErrors.invalidArgument, '阈值配置格式无效');
    }
    final items = _parseItems(payload);
    if (items == null) {
      return _fail(ZxBridgeErrors.invalidArgument, '阈值配置格式无效');
    }
    final storeId = int.tryParse((session.storeId ?? '').trim());
    if (storeId == null || storeId <= 0) {
      return _fail(ZxBridgeErrors.invalidArgument, '当前登录未绑定门店，无法保存阈值');
    }
    try {
      final res = await _api.request(
        'POST',
        configPath,
        body: <String, dynamic>{'storeId': storeId, 'configs': items},
        auth: true,
      );
      final data = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : <String, dynamic>{};
      return <String, dynamic>{
        'available': true,
        'configured': data['configured'] ?? items.length,
      };
    } on ZxApiException catch (e) {
      return _mapError(e);
    }
  }

  /// 只接受 `[{skuId,minQty,maxQty}]` 严格形状（与后端 POST /config 契约一致）。
  List<Map<String, dynamic>>? _parseItems(String payload) {
    late final dynamic decoded;
    try {
      decoded = jsonDecode(payload);
    } catch (_) {
      return null;
    }
    if (decoded is! List || decoded.isEmpty || decoded.length > maxConfigs) {
      return null;
    }
    final out = <Map<String, dynamic>>[];
    for (final raw in decoded) {
      if (raw is! Map) return null;
      final keys = raw.keys.map((k) => k.toString()).toSet();
      if (keys.length != 3 ||
          !keys.containsAll(<String>{'skuId', 'minQty', 'maxQty'})) {
        return null;
      }
      final skuId = _asInt(raw['skuId']);
      final minQty = _asInt(raw['minQty']);
      final maxQty = _asInt(raw['maxQty']);
      if (skuId == null ||
          skuId <= 0 ||
          minQty == null ||
          minQty < 0 ||
          maxQty == null ||
          maxQty < 0) {
        return null;
      }
      out.add(<String, dynamic>{
        'skuId': skuId,
        'minQty': minQty,
        'maxQty': maxQty,
      });
    }
    return out;
  }

  static int? _asInt(dynamic v) {
    if (v is int) return v;
    if (v is num && v == v.roundToDouble()) return v.toInt();
    return null;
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
