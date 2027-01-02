/// 版本化 JS Bridge 协议解析与 fail-closed 分派器。
///
/// 协议：`zx://native/<service>/<method>`
/// 禁止 eval、任意脚本执行、反射调用与从 URL 直接执行桥方法：所有方法都在静态白名单
/// 中注册并按固定 schema 校验后分派；未知/版本错配/缺参/越权/能力不可用一律拒绝。
library;

import 'dart:async';
import 'dart:convert';

import 'hybrid_ports.dart';

/// Bridge 方法版本（与原生最低版本握手绑定）。
const int zxBridgeNativeVersion = 1;
const int zxBridgeMinH5Version = 1;

/// 严格解析 `zx://native/<service>/<method>`。
class ZxBridgeUri {
  const ZxBridgeUri({
    required this.service,
    required this.method,
  });

  final String service;
  final String method;

  String get path => 'zx://native/$service/$method';

  static ZxBridgeUri? parse(String raw) {
    final text = raw.trim();
    if (!text.startsWith('zx://native/')) return null;
    final uri = Uri.tryParse(text);
    if (uri == null || uri.scheme != 'zx' || uri.host != 'native') return null;
    if (uri.hasFragment || uri.userInfo.isNotEmpty) return null;
    final segments = uri.pathSegments;
    if (segments.length != 2) return null;
    final service = segments[0];
    final method = segments[1];
    final valid = RegExp(r'^[A-Za-z][A-Za-z0-9_-]{0,31}$');
    if (!valid.hasMatch(service) || !valid.hasMatch(method)) return null;
    return ZxBridgeUri(service: service, method: method);
  }
}

/// 入参类型（schema 校验用，不依赖反射）。
enum ZxArgType { string, number, boolean, map, list }

class ZxArgSpec {
  const ZxArgSpec(this.name, this.type,
      {this.required = true, this.maxLength = 4096});

  final String name;
  final ZxArgType type;
  final bool required;
  final int maxLength;
}

/// 白名单方法契约（每个方法有版本、入参 schema、超时、取消与降级）。
class ZxBridgeMethodSpec {
  const ZxBridgeMethodSpec({
    required this.uri,
    required this.version,
    required this.args,
    required this.timeoutMs,
    this.cancelable = true,
    this.requiresHandshake = true,
    this.requiresCapability,
    this.requiresSession = false,
    this.fallbackCode = ZxBridgeErrors.capabilityUnavailable,
  });

  final String uri;
  final int version;
  final List<ZxArgSpec> args;
  final int timeoutMs;
  final bool cancelable;
  final bool requiresHandshake;
  final String? requiresCapability;
  final bool requiresSession;
  final String fallbackCode;
}

/// Bridge 请求信封（由 H5 受控客户端以结构化 JSON 传入，不执行任意脚本）。
class ZxBridgeEnvelope {
  const ZxBridgeEnvelope({
    required this.method,
    required this.version,
    required this.requestId,
    this.args = const <String, dynamic>{},
  });

  final String method;
  final int version;
  final String requestId;
  final Map<String, dynamic> args;

  static ZxBridgeEnvelope? fromJson(String payload) {
    try {
      final decoded = jsonDecode(payload);
      if (decoded is! Map) return null;
      final m = Map<String, dynamic>.from(decoded);
      final method = m['method']?.toString() ?? '';
      final version = m['version'] is int ? m['version'] as int : -1;
      final requestId = m['requestId']?.toString() ?? '';
      final rawArgs = m['args'];
      final args = rawArgs is Map
          ? Map<String, dynamic>.from(rawArgs)
          : <String, dynamic>{};
      if (method.isEmpty || requestId.isEmpty) return null;
      return ZxBridgeEnvelope(
        method: method,
        version: version,
        requestId: requestId,
        args: args,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Bridge 结构化响应（不含 token/密码/密钥）。
class ZxBridgeResponse {
  final bool ok;
  final String code;
  final String message;
  final String requestId;
  final Map<String, dynamic>? data;
  final int version;

  factory ZxBridgeResponse(String requestId,
      {bool ok = true,
      String code = ZxBridgeErrors.ok,
      String message = '成功',
      Map<String, dynamic>? data,
      int version = zxBridgeNativeVersion}) {
    return ZxBridgeResponse._(
      ok: ok,
      code: code,
      message: message,
      requestId: requestId,
      data: data,
      version: version,
    );
  }

  ZxBridgeResponse._({
    required this.ok,
    required this.code,
    required this.message,
    required this.requestId,
    this.data,
    this.version = zxBridgeNativeVersion,
  });

  static ZxBridgeResponse success(String requestId,
          [Map<String, dynamic>? data]) =>
      ZxBridgeResponse(
        requestId,
        ok: true,
        code: ZxBridgeErrors.ok,
        message: '成功',
        data: data,
      );

  static ZxBridgeResponse error(
    String requestId,
    String code,
    String message, {
    Map<String, dynamic>? data,
  }) =>
      ZxBridgeResponse(
        requestId,
        ok: false,
        code: code,
        message: message,
        data: data,
      );

  String toJson() => jsonEncode(<String, dynamic>{
        'ok': ok,
        'code': code,
        'message': message,
        'requestId': requestId,
        'version': version,
        'data': data,
      });
}

/// 方法白名单（静态表，禁止动态反射或 eval 执行任意方法）。
abstract final class ZxBridgeMethodRegistry {
  static const handshake = 'zx://native/bridge/handshake';
  static const getContext = 'zx://native/session/getContext';
  static const refreshTicket = 'zx://native/session/refreshTicket';
  static const phoneDial = 'zx://native/phone/dial';
  static const scannerScan = 'zx://native/scanner/scan';
  static const printerPrint = 'zx://native/printer/print';
  static const shareShare = 'zx://native/share/share';
  static const filePick = 'zx://native/filePicker/pick';
  static const fileDownload = 'zx://native/filePicker/download';
  static const cameraCapture = 'zx://native/camera/capture';
  static const pushRegister = 'zx://native/push/register';
  static const secureGet = 'zx://native/storage/secureGet';
  static const securePut = 'zx://native/storage/securePut';
  static const cacheGet = 'zx://native/cache/get';
  static const cachePut = 'zx://native/cache/put';

  /// 通用受控 HTTP 转发：仅同源 /api/ 路径 + 方法白名单，由原生注入真实会话。
  static const httpRequest = 'zx://native/http/request';

  /// 首个 H5 长尾页面（库存预警）的受控业务方法（语义化操作，不是通用 HTTP 转发）。
  static const stockWarningList = 'zx://native/stockWarning/list';
  static const stockWarningConfigs = 'zx://native/stockWarning/configs';
  static const stockWarningSaveConfig = 'zx://native/stockWarning/saveConfig';

  /// 第 1 批剩余 H5 页面（财务对账）的 6 个受控业务方法（语义化操作，不是通用 HTTP 转发）。
  static const reconciliationCustomerList =
      'zx://native/reconciliation/customerList';
  static const reconciliationCustomerDetail =
      'zx://native/reconciliation/customerDetail';
  static const reconciliationConfirmCustomer =
      'zx://native/reconciliation/confirmCustomer';
  static const reconciliationSupplierList =
      'zx://native/reconciliation/supplierList';
  static const reconciliationSupplierDetail =
      'zx://native/reconciliation/supplierDetail';
  static const reconciliationConfirmSupplier =
      'zx://native/reconciliation/confirmSupplier';

  /// H5 页头返回：与原生返回同语义（优先 WebView 历史，无历史则关闭容器回原生「我的」）。
  static const navigationBack = 'zx://native/navigation/back';

  /// H5 长尾页进入原生承接的核心业务页（仅限静态白名单路径）。
  static const navigationOpen = 'zx://native/navigation/open';

  static const List<ZxBridgeMethodSpec> specs = <ZxBridgeMethodSpec>[
    ZxBridgeMethodSpec(
      uri: handshake,
      version: 1,
      args: <ZxArgSpec>[
        ZxArgSpec('h5Version', ZxArgType.number, required: false),
      ],
      timeoutMs: 3000,
      requiresHandshake: false,
    ),
    ZxBridgeMethodSpec(
      uri: getContext,
      version: 1,
      args: <ZxArgSpec>[
        ZxArgSpec('tenantId', ZxArgType.string, required: false),
        ZxArgSpec('storeId', ZxArgType.string, required: false),
      ],
      timeoutMs: 3000,
      requiresSession: true,
    ),
    ZxBridgeMethodSpec(
      uri: refreshTicket,
      version: 1,
      args: <ZxArgSpec>[
        ZxArgSpec('tenantId', ZxArgType.string, required: false),
        ZxArgSpec('storeId', ZxArgType.string, required: false),
      ],
      timeoutMs: 3000,
      requiresSession: true,
    ),
    ZxBridgeMethodSpec(
      uri: phoneDial,
      version: 1,
      args: <ZxArgSpec>[ZxArgSpec('phoneNumber', ZxArgType.string)],
      timeoutMs: 5000,
      requiresCapability: 'phone.dial',
    ),
    ZxBridgeMethodSpec(
      uri: scannerScan,
      version: 1,
      args: <ZxArgSpec>[ZxArgSpec('hint', ZxArgType.string, required: false)],
      timeoutMs: 30000,
      requiresCapability: 'scanner.scan',
    ),
    ZxBridgeMethodSpec(
      uri: printerPrint,
      version: 1,
      args: <ZxArgSpec>[ZxArgSpec('docNo', ZxArgType.string)],
      timeoutMs: 15000,
      requiresCapability: 'printer.print',
    ),
    ZxBridgeMethodSpec(
      uri: shareShare,
      version: 1,
      args: <ZxArgSpec>[ZxArgSpec('title', ZxArgType.string)],
      timeoutMs: 10000,
      requiresCapability: 'share.share',
    ),
    ZxBridgeMethodSpec(
      uri: filePick,
      version: 1,
      args: <ZxArgSpec>[ZxArgSpec('accept', ZxArgType.string, required: false)],
      timeoutMs: 30000,
      requiresCapability: 'filePicker.pick',
    ),
    ZxBridgeMethodSpec(
      uri: fileDownload,
      version: 1,
      args: <ZxArgSpec>[ZxArgSpec('url', ZxArgType.string)],
      timeoutMs: 30000,
      requiresCapability: 'filePicker.download',
    ),
    ZxBridgeMethodSpec(
      uri: cameraCapture,
      version: 1,
      args: <ZxArgSpec>[ZxArgSpec('format', ZxArgType.string, required: false)],
      timeoutMs: 30000,
      requiresCapability: 'camera.capture',
    ),
    ZxBridgeMethodSpec(
      uri: pushRegister,
      version: 1,
      args: <ZxArgSpec>[],
      timeoutMs: 10000,
      requiresCapability: 'push.register',
    ),
    ZxBridgeMethodSpec(
      uri: secureGet,
      version: 1,
      args: <ZxArgSpec>[ZxArgSpec('key', ZxArgType.string)],
      timeoutMs: 5000,
      requiresCapability: 'storage.secure',
    ),
    ZxBridgeMethodSpec(
      uri: securePut,
      version: 1,
      args: <ZxArgSpec>[
        ZxArgSpec('key', ZxArgType.string),
        ZxArgSpec('value', ZxArgType.string),
      ],
      timeoutMs: 5000,
      requiresCapability: 'storage.secure',
    ),
    ZxBridgeMethodSpec(
      uri: cacheGet,
      version: 1,
      args: <ZxArgSpec>[ZxArgSpec('key', ZxArgType.string)],
      timeoutMs: 5000,
      requiresCapability: 'cache',
    ),
    ZxBridgeMethodSpec(
      uri: cachePut,
      version: 1,
      args: <ZxArgSpec>[
        ZxArgSpec('key', ZxArgType.string),
        // 固定收款码图片以 data URL 保存，需大于普通表单字段上限。
        ZxArgSpec('value', ZxArgType.string, maxLength: 700000),
      ],
      timeoutMs: 5000,
      requiresCapability: 'cache',
    ),
    ZxBridgeMethodSpec(
      uri: stockWarningList,
      version: 1,
      args: <ZxArgSpec>[],
      timeoutMs: 15000,
    ),
    ZxBridgeMethodSpec(
      uri: stockWarningConfigs,
      version: 1,
      args: <ZxArgSpec>[],
      timeoutMs: 15000,
    ),
    ZxBridgeMethodSpec(
      uri: stockWarningSaveConfig,
      version: 1,
      args: <ZxArgSpec>[
        // 与 H5 Bridge 单参数硬上限 4096 字符对齐（H5 侧按 ≤3500 字符/≤50 条分片提交）。
        ZxArgSpec('payload', ZxArgType.string, maxLength: 4096),
      ],
      timeoutMs: 20000,
    ),
    ZxBridgeMethodSpec(
      uri: reconciliationCustomerList,
      version: 1,
      args: <ZxArgSpec>[
        ZxArgSpec('startDate', ZxArgType.string,
            required: false, maxLength: 10),
        ZxArgSpec('endDate', ZxArgType.string, required: false, maxLength: 10),
      ],
      timeoutMs: 15000,
    ),
    ZxBridgeMethodSpec(
      uri: reconciliationCustomerDetail,
      version: 1,
      args: <ZxArgSpec>[
        ZxArgSpec('customerId', ZxArgType.number),
        ZxArgSpec('startDate', ZxArgType.string,
            required: false, maxLength: 10),
        ZxArgSpec('endDate', ZxArgType.string, required: false, maxLength: 10),
      ],
      timeoutMs: 15000,
    ),
    ZxBridgeMethodSpec(
      uri: reconciliationConfirmCustomer,
      version: 1,
      args: <ZxArgSpec>[ZxArgSpec('customerId', ZxArgType.number)],
      timeoutMs: 20000,
    ),
    ZxBridgeMethodSpec(
      uri: reconciliationSupplierList,
      version: 1,
      args: <ZxArgSpec>[
        ZxArgSpec('startDate', ZxArgType.string,
            required: false, maxLength: 10),
        ZxArgSpec('endDate', ZxArgType.string, required: false, maxLength: 10),
      ],
      timeoutMs: 15000,
    ),
    ZxBridgeMethodSpec(
      uri: reconciliationSupplierDetail,
      version: 1,
      args: <ZxArgSpec>[
        ZxArgSpec('supplierId', ZxArgType.number),
        ZxArgSpec('startDate', ZxArgType.string,
            required: false, maxLength: 10),
        ZxArgSpec('endDate', ZxArgType.string, required: false, maxLength: 10),
      ],
      timeoutMs: 15000,
    ),
    ZxBridgeMethodSpec(
      uri: reconciliationConfirmSupplier,
      version: 1,
      args: <ZxArgSpec>[ZxArgSpec('supplierId', ZxArgType.number)],
      timeoutMs: 20000,
    ),
    ZxBridgeMethodSpec(
      uri: navigationBack,
      version: 1,
      args: <ZxArgSpec>[],
      timeoutMs: 3000,
    ),
    ZxBridgeMethodSpec(
      uri: navigationOpen,
      version: 1,
      args: <ZxArgSpec>[
        ZxArgSpec('path', ZxArgType.string, maxLength: 512),
      ],
      timeoutMs: 3000,
      requiresSession: true,
    ),
    ZxBridgeMethodSpec(
      uri: httpRequest,
      version: 1,
      args: <ZxArgSpec>[
        ZxArgSpec('method', ZxArgType.string),
        ZxArgSpec('path', ZxArgType.string),
        ZxArgSpec('query', ZxArgType.string, required: false, maxLength: 8192),
        ZxArgSpec('data', ZxArgType.string, required: false, maxLength: 200000),
      ],
      timeoutMs: 30000,
      requiresSession: true,
    ),
  ];

  static ZxBridgeMethodSpec? byUri(String uri) {
    for (final s in specs) {
      if (s.uri == uri) return s;
    }
    return null;
  }
}

/// 语义化业务 Bridge 方法处理器（入参已通过静态 schema 校验；401 抛
/// ZxBridgeUnauthorizedException 由分派器统一去抖回调原生）。
typedef ZxBridgeBusinessHandler = Future<Map<String, dynamic>> Function(
    Map<String, dynamic> args);

/// Bridge 分派器：fail-closed 白名单、版本握手、schema、租户/门店越权、超时、401 去重。
class ZxBridgeDispatcher {
  ZxBridgeDispatcher({
    required ZxPlatformCapabilityPort capabilities,
    required ZxHybridSessionProvider session,
    this.nativeVersion = zxBridgeNativeVersion,
    this.unauthorizedDebounce = const Duration(milliseconds: 1500),
    void Function()? onUnauthorized,
    Map<String, ZxBridgeBusinessHandler> businessHandlers =
        const <String, ZxBridgeBusinessHandler>{},
    Future<bool> Function()? onNavigateBack,
  })  : _capabilities = capabilities,
        _session = session,
        _onUnauthorized = onUnauthorized,
        _businessHandlers = businessHandlers,
        _onNavigateBack = onNavigateBack;

  final ZxPlatformCapabilityPort _capabilities;
  final ZxHybridSessionProvider _session;
  final int nativeVersion;
  final Duration unauthorizedDebounce;
  void Function()? _onUnauthorized;
  final Map<String, ZxBridgeBusinessHandler> _businessHandlers;
  Future<bool> Function()? _onNavigateBack;

  bool _handshaked = false;
  DateTime? _lastUnauthorizedAt;
  int _unauthorizedCallbacks = 0;
  Map<String, ZxCapabilityStatus>? _matrixCache;
  final List<String> _auditEvents = <String>[];

  bool get handshaked => _handshaked;
  int get unauthorizedCallbacks => _unauthorizedCallbacks;
  List<String> get auditEvents => List<String>.unmodifiable(_auditEvents);

  /// 容器装配时绑定 401 回原生收口；去重仍由分派器的去抖窗口统一保证。
  void bindUnauthorizedHandler(void Function() handler) {
    _onUnauthorized = handler;
  }

  /// 容器装配时绑定 H5 页头返回：返回 true 表示已处理（WebView 回退或关闭容器）。
  void bindNavigateBackHandler(Future<bool> Function()? handler) {
    _onNavigateBack = handler;
  }

  /// 仅记录方法/错误码/耗时（不含 token/密码/密钥/请求体）。
  void _audit(String method, String code) {
    _auditEvents.add('$method|$code');
    if (_auditEvents.length > 200) _auditEvents.removeAt(0);
  }

  Future<Map<String, ZxCapabilityStatus>> _matrix() async =>
      _matrixCache ??= await _capabilities.capabilityMatrix();

  /// 处理一次 Bridge 原始 JSON 字符串，返回结构化响应（不抛异常给页面）。
  Future<ZxBridgeResponse> dispatch(
    String payload, {
    DateTime? now,
    Future<Map<String, dynamic>> Function(
            ZxBridgeMethodSpec spec, ZxBridgeEnvelope envelope)?
        executor,
  }) async {
    final envelope = ZxBridgeEnvelope.fromJson(payload);
    if (envelope == null) {
      return ZxBridgeResponse.error(
          'unknown', ZxBridgeErrors.invalidArgument, '请求格式无效');
    }
    return dispatchEnvelope(envelope, now: now, executor: executor);
  }

  Future<ZxBridgeResponse> dispatchEnvelope(
    ZxBridgeEnvelope envelope, {
    DateTime? now,
    Future<Map<String, dynamic>> Function(
            ZxBridgeMethodSpec spec, ZxBridgeEnvelope envelope)?
        executor,
  }) async {
    final id = envelope.requestId;
    final parsed = ZxBridgeUri.parse(envelope.method);
    final spec =
        parsed == null ? null : ZxBridgeMethodRegistry.byUri(parsed.path);
    if (parsed == null || spec == null) {
      _audit(envelope.method, ZxBridgeErrors.unknownMethod);
      return ZxBridgeResponse.error(
          id, ZxBridgeErrors.unknownMethod, '未登记的桥方法');
    }
    if (envelope.version != spec.version || envelope.version > nativeVersion) {
      _audit(spec.uri, ZxBridgeErrors.versionMismatch);
      return ZxBridgeResponse.error(
        id,
        ZxBridgeErrors.versionMismatch,
        'Bridge 版本不匹配（需要 v${spec.version}）',
      );
    }
    if (spec.requiresHandshake && !_handshaked) {
      _audit(spec.uri, ZxBridgeErrors.notHandshaked);
      return ZxBridgeResponse.error(
          id, ZxBridgeErrors.notHandshaked, '尚未完成能力握手');
    }
    final schemaError = _validateSchema(spec, envelope.args);
    if (schemaError != null) {
      _audit(spec.uri, ZxBridgeErrors.invalidArgument);
      return ZxBridgeResponse.error(
          id, ZxBridgeErrors.invalidArgument, schemaError);
    }
    final ctxError = _validateContext(spec, envelope.args);
    if (ctxError != null) {
      _audit(spec.uri, ZxBridgeErrors.contextForbidden);
      return ZxBridgeResponse.error(
          id, ZxBridgeErrors.contextForbidden, ctxError);
    }
    try {
      final future = executor != null
          ? executor(spec, envelope)
          : _execute(spec, envelope);
      final result =
          await future.timeout(Duration(milliseconds: spec.timeoutMs));
      if (result['available'] == false) {
        final code = (result['code']?.toString() ?? '').isNotEmpty
            ? result['code'].toString()
            : ZxBridgeErrors.capabilityUnavailable;
        // Hub 会把 capability 的 401 折叠为 available=false 结果，
        // 这里同样走统一去抖回原生清会话，避免真实装配下 401 丢失。
        if (code == ZxBridgeErrors.unauthorized) {
          _notifyUnauthorized(now ?? DateTime.now());
        }
        _audit(spec.uri, code);
        return ZxBridgeResponse.error(
          id,
          code,
          result['message']?.toString() ?? '当前平台能力不可用',
          data: result,
        );
      }
      _audit(spec.uri, ZxBridgeErrors.ok);
      return ZxBridgeResponse.success(id, result);
    } on TimeoutException {
      _audit(spec.uri, ZxBridgeErrors.timeout);
      return ZxBridgeResponse.error(id, ZxBridgeErrors.timeout, 'Bridge 调用超时');
    } on ZxBridgeUnauthorizedException catch (e) {
      _notifyUnauthorized(now ?? DateTime.now());
      _audit(spec.uri, ZxBridgeErrors.unauthorized);
      return ZxBridgeResponse.error(id, ZxBridgeErrors.unauthorized, e.message);
    } catch (_) {
      _audit(spec.uri, ZxBridgeErrors.internalError);
      return ZxBridgeResponse.error(id, ZxBridgeErrors.internalError, '能力执行失败');
    }
  }

  String? _validateSchema(ZxBridgeMethodSpec spec, Map<String, dynamic> args) {
    final allowed = spec.args.map((a) => a.name).toSet();
    for (final key in args.keys) {
      if (!allowed.contains(key)) return '不受支持的入参字段：$key';
    }
    for (final a in spec.args) {
      final value = args[a.name];
      if (value == null) {
        if (a.required) return '缺少必填参数：${a.name}';
        continue;
      }
      if (!_matchesType(value, a.type)) return '参数类型不符：${a.name}';
      if (value is String && value.length > a.maxLength) {
        return '参数过长：${a.name}';
      }
    }
    return null;
  }

  static bool _matchesType(Object value, ZxArgType type) => switch (type) {
        ZxArgType.string => value is String,
        ZxArgType.number => (value is num && value is! bool) ||
            (value is String && num.tryParse(value.trim()) != null),
        ZxArgType.boolean => value is bool,
        ZxArgType.map => value is Map,
        ZxArgType.list => value is List,
      };

  String? _validateContext(ZxBridgeMethodSpec spec, Map<String, dynamic> args) {
    final expectedTenant = _session.tenantId;
    final expectedStore = _session.storeId;
    final argTenant = args['tenantId']?.toString();
    final argStore = args['storeId']?.toString();
    if (argTenant != null &&
        (expectedTenant == null || argTenant != expectedTenant)) {
      return '租户越权';
    }
    if (argStore != null &&
        (expectedStore == null || argStore != expectedStore)) {
      return '门店越权';
    }
    if (spec.requiresSession &&
        (expectedTenant == null || expectedTenant.isEmpty)) {
      return '会话已失效';
    }
    return null;
  }

  Future<Map<String, dynamic>> _execute(
    ZxBridgeMethodSpec spec,
    ZxBridgeEnvelope envelope,
  ) async {
    if (spec.uri == ZxBridgeMethodRegistry.handshake) {
      final requiredH5 = envelope.args['h5Version'] is num
          ? (envelope.args['h5Version'] as num).toInt()
          : 0;
      if (requiredH5 > zxBridgeMinH5Version) {
        throw ArgumentError('h5Version too high');
      }
      final matrix = await _matrix();
      _handshaked = true;
      return <String, dynamic>{
        'nativeVersion': nativeVersion,
        'minH5Version': zxBridgeMinH5Version,
        'supportedMethods':
            ZxBridgeMethodRegistry.specs.map((s) => s.uri).toList(),
        'capabilities': matrix.map((k, v) => MapEntry(k, v.name)),
      };
    }
    // 语义化业务方法（如库存预警、对账、受控缓存）：只走登记的原生处理器，
    // 不做任意 URL/方法转发。业务处理器已明确登记，不依赖平台能力开关。
    final business = _businessHandlers[spec.uri];
    if (business != null) {
      return business(envelope.args);
    }
    if (spec.requiresCapability != null) {
      final matrix = await _matrix();
      final status =
          matrix[spec.requiresCapability] ?? ZxCapabilityStatus.unavailable;
      if (status != ZxCapabilityStatus.available) {
        return <String, dynamic>{
          'available': false,
          'status': status.name,
          'code': spec.fallbackCode,
          'message': '当前平台能力不可用',
        };
      }
    }
    if (spec.uri == ZxBridgeMethodRegistry.getContext ||
        spec.uri == ZxBridgeMethodRegistry.refreshTicket) {
      final ctx = await _session.whitelistedContext();
      final ticket = await _session.issueShortTicket();
      if (ticket == null) throw const ZxBridgeUnauthorizedException();
      final filtered = <String, dynamic>{}..addAll(ctx);
      filtered['shortTicket'] = ticket.value;
      return filtered;
    }
    if (spec.uri == ZxBridgeMethodRegistry.navigationBack) {
      final handled =
          await (_onNavigateBack?.call() ?? Future<bool>.value(false));
      return <String, dynamic>{'available': true, 'handled': handled};
    }
    final capability = spec.uri.split('/')[3];
    final method = spec.uri.split('/')[4];
    final data =
        await _capabilities.invoke('$capability.$method', envelope.args);
    return Map<String, dynamic>.from(data);
  }

  void _notifyUnauthorized(DateTime now) {
    final last = _lastUnauthorizedAt;
    if (last != null && now.difference(last) < unauthorizedDebounce) return;
    _lastUnauthorizedAt = now;
    _unauthorizedCallbacks++;
    _onUnauthorized?.call();
  }
}
