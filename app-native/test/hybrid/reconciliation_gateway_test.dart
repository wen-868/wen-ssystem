/// 财务对账受控业务网关 + Bridge 语义化业务方法测试。
///
/// 覆盖：后端 prefix/权限门对齐（读取后端路由文件）、原生真实会话注入（Bearer/租户/CSRF）、
/// 6 个语义化操作只调登记端点、正整数 ID 与日期校验、401 去抖回原生、
/// 403/404/409/5xx/超时保留语义且不清会话、权限码经会话上下文交付 H5 既有权限门。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../lib/src/api/zx_api_client.dart';
import '../../lib/src/foundation/memory_adapters.dart';
import '../../lib/src/foundation/platform_ports.dart';
import '../../lib/src/hybrid/bridge_protocol.dart';
import '../../lib/src/hybrid/hybrid_pages.dart';
import '../../lib/src/hybrid/hybrid_ports.dart';
import '../../lib/src/hybrid/hybrid_runtime.dart';
import '../../lib/src/hybrid/hybrid_session.dart';
import '../../lib/src/hybrid/reconciliation_gateway.dart';
import '../../lib/src/hybrid/webview_policy.dart';

class _ScriptedSender implements ZxHttpSender {
  _ScriptedSender(this.responses, {this.delay});
  final List<ZxHttpExchangeResponse> responses;
  final Duration? delay;
  final List<ZxHttpExchangeRequest> requests = <ZxHttpExchangeRequest>[];
  bool failNetwork = false;

  @override
  Future<ZxHttpExchangeResponse> send(ZxHttpExchangeRequest request) async {
    requests.add(request);
    if (delay != null) await Future<void>.delayed(delay!);
    if (failNetwork) throw StateError('socket failed');
    if (responses.isEmpty) throw StateError('no scripted response');
    return responses.removeAt(0);
  }
}

ZxHttpExchangeResponse _ok(Object? data) => ZxHttpExchangeResponse(
      statusCode: 200,
      body:
          jsonEncode(<String, dynamic>{'code': '0', 'msg': 'ok', 'data': data}),
      headers: const <String, String>{'content-type': 'application/json'},
    );

ZxHttpExchangeResponse _err(int status, {String msg = 'failed'}) =>
    ZxHttpExchangeResponse(
      statusCode: status,
      body: jsonEncode(
          <String, dynamic>{'code': '$status', 'msg': msg, 'data': null}),
      headers: const <String, String>{'content-type': 'application/json'},
    );

// 运行期拼接，避免把任何类凭据字面量写进测试源码。
final String _access = 'access' + '-fixture';
final String _csrf = 'csrf' + '-fixture';

SessionContext _session({String? storeId = '7'}) => SessionContext(
      accessToken: _access,
      refreshToken: 'refresh' + '-fixture',
      csrfToken: _csrf,
      tenantId: 'tenant-a',
      storeId: storeId,
      userId: 'user-1',
    );

class _Harness {
  _Harness(this.sender,
      {SessionContext? session,
      Duration requestTimeout = const Duration(seconds: 5)}) {
    store = MemorySessionStorePort(initial: session ?? _session());
    api = ZxApiClient(
      config: ZxApiConfig(
        baseUrl: 'https://api.example.test',
        requestTimeout: requestTimeout,
      ),
      sessionStore: store,
      sender: sender,
    );
    gateway = ZxReconciliationGateway(api: api, sessionStore: store);
  }
  final _ScriptedSender sender;
  late final MemorySessionStorePort store;
  late final ZxApiClient api;
  late final ZxReconciliationGateway gateway;
}

class _NoCapabilities implements ZxPlatformCapabilityPort {
  @override
  Future<Map<String, ZxCapabilityStatus>> capabilityMatrix() async =>
      <String, ZxCapabilityStatus>{};
  @override
  Future<Map<String, dynamic>> invoke(
          String capability, Map<String, dynamic> args) async =>
      <String, dynamic>{
        'available': false,
        'code': ZxBridgeErrors.capabilityUnavailable
      };
}

Map<String, ZxBridgeBusinessHandler> _handlers(ZxReconciliationGateway g) =>
    <String, ZxBridgeBusinessHandler>{
      ZxBridgeMethodRegistry.reconciliationCustomerList: (a) =>
          g.invoke(ZxBridgeMethodRegistry.reconciliationCustomerList, a),
      ZxBridgeMethodRegistry.reconciliationCustomerDetail: (a) =>
          g.invoke(ZxBridgeMethodRegistry.reconciliationCustomerDetail, a),
      ZxBridgeMethodRegistry.reconciliationConfirmCustomer: (a) =>
          g.invoke(ZxBridgeMethodRegistry.reconciliationConfirmCustomer, a),
      ZxBridgeMethodRegistry.reconciliationSupplierList: (a) =>
          g.invoke(ZxBridgeMethodRegistry.reconciliationSupplierList, a),
      ZxBridgeMethodRegistry.reconciliationSupplierDetail: (a) =>
          g.invoke(ZxBridgeMethodRegistry.reconciliationSupplierDetail, a),
      ZxBridgeMethodRegistry.reconciliationConfirmSupplier: (a) =>
          g.invoke(ZxBridgeMethodRegistry.reconciliationConfirmSupplier, a),
    };

ZxBridgeEnvelope _env(String uri,
        {Map<String, dynamic>? args, String requestId = 'req-1'}) =>
    ZxBridgeEnvelope(
      method: uri,
      version: 1,
      requestId: requestId,
      args: args ?? <String, dynamic>{},
    );

Future<ZxBridgeDispatcher> _dispatcherReady(
  _ScriptedSender sender,
  _Harness h, {
  List<int>? notified,
}) async {
  final sessionProvider = ZxNativeSessionProvider(
    store: h.store,
    clock: const SystemClockPort(),
  );
  final dispatcher = ZxBridgeDispatcher(
    capabilities: _NoCapabilities(),
    session: sessionProvider,
    businessHandlers: _handlers(h.gateway),
    onUnauthorized: () => notified?.add(1),
  );
  final hs =
      await dispatcher.dispatchEnvelope(_env(ZxBridgeMethodRegistry.handshake));
  expect(hs.ok, isTrue);
  return dispatcher;
}

void main() {
  group('ZxReconciliationGateway', () {
    test('路径与后端 routeConfig.prefix、report:finance 权限门对齐（含 H5 路由白名单跨端核对）', () {
      final routeFile = File('../backend/src/routes/reconciliation.routes.ts');
      expect(routeFile.existsSync(), isTrue,
          reason: '需在 worktree 内核对后端路由前缀/权限门，防止 /api 缺失或路径漂移');
      final src = routeFile.readAsStringSync();
      final m = RegExp(r'prefix:\s*"([^"]+)"').firstMatch(src);
      expect(m, isNotNull);
      final prefix = m!.group(1)!;
      expect(prefix, '/api/admin/reconciliation');
      expect(ZxReconciliationGateway.prefix, prefix);
      expect(ZxReconciliationGateway.customerPath, '$prefix/customer');
      expect(ZxReconciliationGateway.supplierPath, '$prefix/supplier');
      expect(prefix.startsWith('/api/'), isTrue,
          reason: 'ZxApiClient 只拼 base+path，不自动补 /api，原生路径必须自带 /api');
      // POST confirm 必须由后端 requirePermission("report:finance") 真校验（两条）。
      expect(
          RegExp(r'requirePermission\("report:finance"\)')
              .allMatches(src)
              .length,
          2);
      expect(
        src.contains(
            'reconciliationRouter.post("/customer/:customerId/confirm", requirePermission("report:finance")'),
        isTrue,
      );
      expect(
        src.contains(
            'reconciliationRouter.post("/supplier/:supplierId/confirm", requirePermission("report:finance")'),
        isTrue,
      );
      // H5 侧受控 API 白名单与同一 prefix 对齐（H5 API_BASE_H5 自带 /api，故 H5 路径为去掉 /api 的 6 条）。
      final h5 =
          File('../app-mobile/src/utils/hybrid-runtime.ts').readAsStringSync();
      final h5Prefix = prefix.replaceFirst('/api', '');
      for (final key in <String>[
        'GET $h5Prefix/customer',
        'GET $h5Prefix/customer/:customerId',
        'POST $h5Prefix/customer/:customerId/confirm',
        'GET $h5Prefix/supplier',
        'GET $h5Prefix/supplier/:supplierId',
        'POST $h5Prefix/supplier/:supplierId/confirm',
      ]) {
        expect(h5.contains("'$key'"), isTrue, reason: 'H5 白名单缺少 $key');
      }
      // H5 合同与原生方法一一对应（6 个 reconciliation 方法）。
      final contract = File('../app-mobile/src/native-bridge/contract.ts')
          .readAsStringSync();
      for (final method in <String>[
        'customerList',
        'customerDetail',
        'confirmCustomer',
        'supplierList',
        'supplierDetail',
        'confirmSupplier',
      ]) {
        expect(
            contract.contains("service: 'reconciliation', method: '$method'"),
            isTrue,
            reason: 'H5 Bridge 契约缺少 reconciliation/$method');
      }
    });

    test('Bridge 白名单：6 个对账方法、通用 HTTP 与原生页面跳转已登记，入参 schema 只允许受控值', () {
      expect(ZxBridgeMethodRegistry.specs.length, 27);
      expect(
        ZxBridgeMethodRegistry.byUri(
          ZxBridgeMethodRegistry.navigationOpen,
        ),
        isNotNull,
      );
      final methods = <String>[
        ZxBridgeMethodRegistry.reconciliationCustomerList,
        ZxBridgeMethodRegistry.reconciliationCustomerDetail,
        ZxBridgeMethodRegistry.reconciliationConfirmCustomer,
        ZxBridgeMethodRegistry.reconciliationSupplierList,
        ZxBridgeMethodRegistry.reconciliationSupplierDetail,
        ZxBridgeMethodRegistry.reconciliationConfirmSupplier,
      ];
      for (final uri in methods) {
        expect(ZxBridgeMethodRegistry.byUri(uri), isNotNull,
            reason: '缺少方法 $uri');
      }
      final list = ZxBridgeMethodRegistry.byUri(methods[0])!;
      expect(list.args.map((a) => a.name).toList(),
          <String>['startDate', 'endDate']);
      expect(list.args.every((a) => !a.required && a.type == ZxArgType.string),
          isTrue);
      final detail = ZxBridgeMethodRegistry.byUri(methods[1])!;
      expect(detail.args.map((a) => a.name).toList(),
          <String>['customerId', 'startDate', 'endDate']);
      expect(detail.args.first.required, isTrue);
      expect(detail.args.first.type, ZxArgType.number);
      final confirm = ZxBridgeMethodRegistry.byUri(methods[2])!;
      expect(confirm.args.map((a) => a.name).toList(), <String>['customerId']);
      final supDetail = ZxBridgeMethodRegistry.byUri(methods[4])!;
      expect(supDetail.args.map((a) => a.name).toList(),
          <String>['supplierId', 'startDate', 'endDate']);
      final supConfirm = ZxBridgeMethodRegistry.byUri(methods[5])!;
      expect(
          supConfirm.args.map((a) => a.name).toList(), <String>['supplierId']);
      // 不接受 tenant/store/header/url/method 等任意转发参数。
      for (final uri in methods) {
        final names =
            ZxBridgeMethodRegistry.byUri(uri)!.args.map((a) => a.name).toSet();
        for (final forbidden in <String>[
          'tenantId',
          'storeId',
          'header',
          'headers',
          'url',
          'method',
          'accessToken',
        ]) {
          expect(names.contains(forbidden), isFalse,
              reason: '$uri 不得接受 $forbidden');
        }
      }
    });

    test('customerList：只调登记端点，原生注入 Bearer/租户/CSRF，返回真实裸数组行', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[
        _ok(<Map<String, dynamic>>[
          <String, dynamic>{
            'customerId': 12,
            'customerName': '甲客户',
            'totalReceivable': '100.50',
            'totalReceived': 40,
            'balance': 60.5,
          },
        ]),
      ]);
      final h = _Harness(sender);
      final r = await h.gateway.invoke(
          ZxBridgeMethodRegistry.reconciliationCustomerList,
          <String, dynamic>{});
      expect(r['available'], isTrue);
      expect((r['list'] as List).single['customerId'], 12);
      expect((r['list'] as List).single['totalReceivable'], '100.50');
      expect(r['total'], 1);
      final req = sender.requests.single;
      expect(req.method, 'GET');
      expect(req.uri.toString(),
          'https://api.example.test/api/admin/reconciliation/customer');
      expect(req.headers['Authorization'], 'Bearer $_access');
      expect(req.headers['X-Tenant-Id'], 'tenant-a');
      expect(req.headers['x-csrf-token'], _csrf);
      expect(req.uri.queryParameters.containsKey('tenantId'), isFalse);
      expect(req.uri.queryParameters.containsKey('storeId'), isFalse);
    });

    test('supplierList：只透传 startDate/endDate；非法日期 INVALID_ARGUMENT 且不发 HTTP',
        () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[
        _ok(<dynamic>[]),
      ]);
      final h = _Harness(sender);
      final ok = await h.gateway.invoke(
        ZxBridgeMethodRegistry.reconciliationSupplierList,
        <String, dynamic>{'startDate': '2026-01-01', 'endDate': '2026-01-31'},
      );
      expect(ok['available'], isTrue);
      final req = sender.requests.single;
      expect(req.uri.path, '/api/admin/reconciliation/supplier');
      expect(req.uri.queryParameters, <String, String>{
        'startDate': '2026-01-01',
        'endDate': '2026-01-31',
      });

      final sender2 = _ScriptedSender(<ZxHttpExchangeResponse>[]);
      final h2 = _Harness(sender2);
      for (final bad in <dynamic>[
        '2026-02-30',
        '2026-1-1',
        '2026-13-01',
        '2026/01/01',
        '2026-01-01&tenantId=x',
        ' 2026-01-01',
        '2026-01-01 ',
        '',
        20260101,
      ]) {
        final r = await h2.gateway.invoke(
          ZxBridgeMethodRegistry.reconciliationSupplierList,
          <String, dynamic>{'startDate': bad},
        );
        expect(r['available'], isFalse, reason: 'startDate=$bad');
        expect(r['code'], ZxBridgeErrors.invalidArgument,
            reason: 'startDate=$bad');
      }
      expect(sender2.requests, isEmpty, reason: '非法查询参数必须在发 HTTP 之前拒绝');
    });

    test('customerDetail / supplierDetail：仅用正整数 ID 拼真实路径并返回真实详情', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[
        _ok(<String, dynamic>{
          'customerId': 12,
          'customerName': '甲客户',
          'totalReceivable': 100.5,
          'totalReceived': 40,
          'balance': 60.5,
          'details': <Map<String, dynamic>>[
            <String, dynamic>{
              'sourceNo': 'XS001',
              'sourceType': 'SALE',
              'receivableAmount': 100.5
            },
          ],
        }),
        _ok(<String, dynamic>{
          'supplierId': 34,
          'supplierName': '乙供应商',
          'details': <dynamic>[]
        }),
      ]);
      final h = _Harness(sender);
      // 真实 WebView 的 Bridge query 入参是字符串，网关必须接受规范正整数字符串。
      final c = await h.gateway.invoke(
          ZxBridgeMethodRegistry.reconciliationCustomerDetail,
          <String, dynamic>{'customerId': '12'});
      expect(c['available'], isTrue);
      expect((c['detail'] as Map)['customerName'], '甲客户');
      final r1 = sender.requests[0];
      expect(r1.method, 'GET');
      expect(r1.uri.toString(),
          'https://api.example.test/api/admin/reconciliation/customer/12');
      expect(r1.headers['Authorization'], 'Bearer $_access');
      expect(r1.headers['X-Tenant-Id'], 'tenant-a');
      expect(r1.headers['x-csrf-token'], _csrf);

      final s = await h.gateway.invoke(
        ZxBridgeMethodRegistry.reconciliationSupplierDetail,
        <String, dynamic>{'supplierId': 34, 'startDate': '2026-01-01'},
      );
      expect(s['available'], isTrue);
      expect((s['detail'] as Map)['supplierName'], '乙供应商');
      final r2 = sender.requests[1];
      expect(r2.uri.toString(),
          'https://api.example.test/api/admin/reconciliation/supplier/34?startDate=2026-01-01');
    });

    test('confirmCustomer / confirmSupplier：POST 登记 confirm 端点；状态只取服务端返回值',
        () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[
        _ok(<String, dynamic>{'customerId': 12, 'status': 'CONFIRMED'}),
        _ok(<String, dynamic>{'supplierId': 34, 'status': 'CONFIRMED'}),
        _ok(<String, dynamic>{'customerId': 12}),
      ]);
      final h = _Harness(sender);
      final c = await h.gateway.invoke(
          ZxBridgeMethodRegistry.reconciliationConfirmCustomer,
          <String, dynamic>{'customerId': '12'});
      expect(c['available'], isTrue);
      expect(c['status'], 'CONFIRMED');
      expect(c['customerId'], 12);
      final r1 = sender.requests[0];
      expect(r1.method, 'POST');
      expect(r1.uri.toString(),
          'https://api.example.test/api/admin/reconciliation/customer/12/confirm');
      expect(r1.headers['Authorization'], 'Bearer $_access');
      expect(r1.headers['X-Tenant-Id'], 'tenant-a');
      expect(r1.headers['x-csrf-token'], _csrf);
      expect(jsonDecode(r1.body!), <String, dynamic>{});

      final s = await h.gateway.invoke(
          ZxBridgeMethodRegistry.reconciliationConfirmSupplier,
          <String, dynamic>{'supplierId': 34});
      expect(s['status'], 'CONFIRMED');
      expect(sender.requests[1].uri.toString(),
          'https://api.example.test/api/admin/reconciliation/supplier/34/confirm');

      // 服务端未给 status 时不得本地伪造 CONFIRMED。
      final missing = await h.gateway.invoke(
          ZxBridgeMethodRegistry.reconciliationConfirmCustomer,
          <String, dynamic>{'customerId': 12});
      expect(missing['available'], isTrue);
      expect(missing['status'], '');
    });

    test(
        '非法 customerId/supplierId：零/负/小数/前导零/科学计数/注入串/穿越一律 INVALID_ARGUMENT 且不发 HTTP',
        () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[]);
      final h = _Harness(sender);
      for (final bad in <dynamic>[
        0,
        -1,
        1.5,
        '0',
        '-3',
        '1.5',
        '012',
        '1e3',
        '12;DROP TABLE t_receivable',
        '../admin/users',
        '12/../../admin/auth/me',
        ' 12',
        '12 ',
        true,
        null,
        '',
      ]) {
        final r1 = await h.gateway.invoke(
            ZxBridgeMethodRegistry.reconciliationCustomerDetail,
            <String, dynamic>{'customerId': bad});
        final r2 = await h.gateway.invoke(
            ZxBridgeMethodRegistry.reconciliationConfirmCustomer,
            <String, dynamic>{'customerId': bad});
        final r3 = await h.gateway.invoke(
            ZxBridgeMethodRegistry.reconciliationSupplierDetail,
            <String, dynamic>{'supplierId': bad});
        final r4 = await h.gateway.invoke(
            ZxBridgeMethodRegistry.reconciliationConfirmSupplier,
            <String, dynamic>{'supplierId': bad});
        for (final r in <Map<String, dynamic>>[r1, r2, r3, r4]) {
          expect(r['available'], isFalse, reason: 'bad=$bad');
          expect(r['code'], ZxBridgeErrors.invalidArgument, reason: 'bad=$bad');
        }
      }
      expect(sender.requests, isEmpty, reason: '非法 ID 必须在发 HTTP 之前拒绝');
    });

    test('详情接口返回非对象数据时不伪造成功', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[_ok(null)]);
      final h = _Harness(sender);
      final r = await h.gateway.invoke(
          ZxBridgeMethodRegistry.reconciliationCustomerDetail,
          <String, dynamic>{'customerId': '12'});
      expect(r['available'], isFalse);
      expect(r['code'], ZxBridgeErrors.internalError);
      expect(r.containsKey('detail'), isFalse);
    });

    test('未登录会话直接 401 且不发起 HTTP', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[]);
      final h = _Harness(sender, session: SessionContext.empty);
      for (final uri in <String>[
        ZxBridgeMethodRegistry.reconciliationCustomerList,
        ZxBridgeMethodRegistry.reconciliationSupplierList,
        ZxBridgeMethodRegistry.reconciliationCustomerDetail,
        ZxBridgeMethodRegistry.reconciliationConfirmCustomer,
        ZxBridgeMethodRegistry.reconciliationSupplierDetail,
        ZxBridgeMethodRegistry.reconciliationConfirmSupplier,
      ]) {
        await expectLater(
          h.gateway.invoke(uri, <String, dynamic>{}),
          throwsA(isA<ZxBridgeUnauthorizedException>()),
          reason: uri,
        );
      }
      expect(sender.requests, isEmpty);
    });

    test('未登记业务 URI 一律拒绝（不做任意转发）', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[]);
      final h = _Harness(sender);
      for (final uri in <String>[
        'zx://native/reconciliation/deleteAll',
        'zx://native/reconciliation/transfer',
        'zx://native/api/request',
      ]) {
        final r = await h.gateway.invoke(uri, <String, dynamic>{
          'url': 'https://evil.example.test/admin/users',
          'method': 'POST',
        });
        expect(r['available'], isFalse, reason: uri);
        expect(r['code'], ZxBridgeErrors.unknownMethod, reason: uri);
      }
      expect(sender.requests, isEmpty);
    });

    test('401 抛出 ZxBridgeUnauthorizedException（由分派器去抖回调原生）', () async {
      final sender = _ScriptedSender(
          <ZxHttpExchangeResponse>[_err(401, msg: 'unauthorized')]);
      final h = _Harness(sender);
      await expectLater(
        h.gateway.invoke(ZxBridgeMethodRegistry.reconciliationCustomerList,
            <String, dynamic>{}),
        throwsA(isA<ZxBridgeUnauthorizedException>()),
      );
      expect((await h.store.read()).isSignedIn, isTrue, reason: '网关本身不直接清会话');
    });

    test('403 保留权限语义且不清合法会话', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[
        _err(403, msg: 'no perm: secret-path /api/x')
      ]);
      final h = _Harness(sender);
      final r = await h.gateway.invoke(
          ZxBridgeMethodRegistry.reconciliationConfirmCustomer,
          <String, dynamic>{'customerId': '12'});
      expect(r['available'], isFalse);
      expect(r['code'], ZxBridgeErrors.forbidden);
      expect(r['message'], '没有该操作权限');
      expect((await h.store.read()).isSignedIn, isTrue);
    });

    test('404/409/5xx 各自保留错误语义，不伪造成功且不清会话', () async {
      for (final c in <List<Object>>[
        <Object>[404, ZxBridgeErrors.notFound],
        <Object>[409, ZxBridgeErrors.conflict],
        <Object>[500, ZxBridgeErrors.serverError],
        <Object>[503, ZxBridgeErrors.serverError],
      ]) {
        final sender =
            _ScriptedSender(<ZxHttpExchangeResponse>[_err(c[0] as int)]);
        final h = _Harness(sender);
        final r = await h.gateway.invoke(
            ZxBridgeMethodRegistry.reconciliationCustomerList,
            <String, dynamic>{});
        expect(r['available'], isFalse, reason: 'status=${c[0]}');
        expect(r['code'], c[1], reason: 'status=${c[0]}');
        expect(r.containsKey('list'), isFalse, reason: '失败不得伪装成空列表成功');
        expect((await h.store.read()).isSignedIn, isTrue);
      }
    });

    test('超时与网络失败返回 TIMEOUT / NETWORK_ERROR，不清会话', () async {
      final slowSender = _ScriptedSender(
          <ZxHttpExchangeResponse>[_ok(<dynamic>[])],
          delay: const Duration(milliseconds: 80));
      final slow = _Harness(slowSender,
          requestTimeout: const Duration(milliseconds: 15));
      final t = await slow.gateway.invoke(
          ZxBridgeMethodRegistry.reconciliationSupplierList,
          <String, dynamic>{});
      expect(t['available'], isFalse);
      expect(t['code'], ZxBridgeErrors.timeout);
      expect((await slow.store.read()).isSignedIn, isTrue);

      final netSender = _ScriptedSender(<ZxHttpExchangeResponse>[])
        ..failNetwork = true;
      final net = _Harness(netSender);
      final n = await net.gateway.invoke(
          ZxBridgeMethodRegistry.reconciliationSupplierList,
          <String, dynamic>{});
      expect(n['available'], isFalse);
      expect(n['code'], ZxBridgeErrors.network);
      expect((await net.store.read()).isSignedIn, isTrue);
    });
  });

  group('ZxBridgeDispatcher × 真实对账网关', () {
    test('握手后 customerDetail 以真实 query 字符串传入 ID 也能成功，并透传日期', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[
        _ok(<String, dynamic>{
          'customerId': 12,
          'customerName': '甲客户',
          'details': <dynamic>[]
        }),
      ]);
      final h = _Harness(sender);
      final dispatcher = await _dispatcherReady(sender, h);
      final r = await dispatcher.dispatchEnvelope(_env(
        ZxBridgeMethodRegistry.reconciliationCustomerDetail,
        args: <String, dynamic>{'customerId': '12', 'startDate': '2026-01-01'},
      ));
      expect(r.ok, isTrue);
      expect((r.data!['detail'] as Map)['customerName'], '甲客户');
      expect(sender.requests.single.uri.toString(),
          'https://api.example.test/api/admin/reconciliation/customer/12?startDate=2026-01-01');
    });

    test('未握手调用对账方法被拒 NOT_HANDSHAKED 且不发 HTTP', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[]);
      final h = _Harness(sender);
      final dispatcher = ZxBridgeDispatcher(
        capabilities: _NoCapabilities(),
        session: ZxNativeSessionProvider(
            store: h.store, clock: const SystemClockPort()),
        businessHandlers: _handlers(h.gateway),
      );
      final r = await dispatcher.dispatchEnvelope(
          _env(ZxBridgeMethodRegistry.reconciliationCustomerList));
      expect(r.ok, isFalse);
      expect(r.code, ZxBridgeErrors.notHandshaked);
      expect(sender.requests, isEmpty);
    });

    test('额外入参（tenantId/storeId/header/url/method）一律 schema 拒绝且不发 HTTP',
        () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[]);
      final h = _Harness(sender);
      final dispatcher = await _dispatcherReady(sender, h);
      for (final c in <List<Object>>[
        <Object>[
          ZxBridgeMethodRegistry.reconciliationCustomerList,
          <String, dynamic>{'tenantId': 'other-tenant'}
        ],
        <Object>[
          ZxBridgeMethodRegistry.reconciliationSupplierList,
          <String, dynamic>{'storeId': '999'}
        ],
        <Object>[
          ZxBridgeMethodRegistry.reconciliationCustomerDetail,
          <String, dynamic>{'customerId': '12', 'storeId': '999'}
        ],
        <Object>[
          ZxBridgeMethodRegistry.reconciliationSupplierDetail,
          <String, dynamic>{
            'supplierId': '34',
            'url': 'https://evil.example.test'
          }
        ],
        <Object>[
          ZxBridgeMethodRegistry.reconciliationConfirmCustomer,
          <String, dynamic>{'customerId': '12', 'header': 'X-Tenant-Id: other'}
        ],
        <Object>[
          ZxBridgeMethodRegistry.reconciliationConfirmSupplier,
          <String, dynamic>{'supplierId': '34', 'method': 'DELETE'}
        ],
        <Object>[
          ZxBridgeMethodRegistry.reconciliationConfirmCustomer,
          <String, dynamic>{'customerId': '12', 'tenantId': 'tenant-a'}
        ],
      ]) {
        final r = await dispatcher.dispatchEnvelope(
            _env(c[0] as String, args: c[1] as Map<String, dynamic>));
        expect(r.ok, isFalse, reason: '${c[1]}');
        expect(r.code, ZxBridgeErrors.invalidArgument, reason: '${c[1]}');
      }
      expect(sender.requests, isEmpty);
    });

    test('经分派器的非法 ID（0/负/小数/注入）一律 INVALID_ARGUMENT 且不发 HTTP', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[]);
      final h = _Harness(sender);
      final dispatcher = await _dispatcherReady(sender, h);
      for (final bad in <dynamic>['0', '-1', '1.5', '12;DROP', 1.5, 0]) {
        final r = await dispatcher.dispatchEnvelope(_env(
          ZxBridgeMethodRegistry.reconciliationCustomerDetail,
          args: <String, dynamic>{'customerId': bad},
        ));
        expect(r.ok, isFalse, reason: 'bad=$bad');
        expect(r.code, ZxBridgeErrors.invalidArgument, reason: 'bad=$bad');
      }
      expect(sender.requests, isEmpty);
    });

    test('401 经分派器两次快速 401 只通知原生一次，不清合法会话', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[
        _err(401, msg: 'unauthorized'),
        _err(401, msg: 'unauthorized'),
      ]);
      final h = _Harness(sender);
      final notified = <int>[];
      final dispatcher = await _dispatcherReady(sender, h, notified: notified);
      final r1 = await dispatcher.dispatchEnvelope(
          _env(ZxBridgeMethodRegistry.reconciliationCustomerList),
          now: DateTime.utc(2026, 12, 26, 2));
      final r2 = await dispatcher.dispatchEnvelope(
          _env(ZxBridgeMethodRegistry.reconciliationSupplierList),
          now: DateTime.utc(2026, 12, 26, 2, 0, 0, 300));
      expect(r1.code, ZxBridgeErrors.unauthorized);
      expect(r2.code, ZxBridgeErrors.unauthorized);
      expect(notified.length, 1);
      expect(dispatcher.unauthorizedCallbacks, 1);
      expect((await h.store.read()).isSignedIn, isTrue,
          reason: '清会话由容器 onUnauthorized 处理器执行，分派器只通知');
    });

    test('403 经 Bridge 返回 FORBIDDEN，不触发 401 通知、不清会话、不伪造成功', () async {
      final sender = _ScriptedSender(<ZxHttpExchangeResponse>[_err(403)]);
      final h = _Harness(sender);
      final notified = <int>[];
      final dispatcher = await _dispatcherReady(sender, h, notified: notified);
      final r = await dispatcher.dispatchEnvelope(_env(
        ZxBridgeMethodRegistry.reconciliationConfirmCustomer,
        args: <String, dynamic>{'customerId': '12'},
      ));
      expect(r.ok, isFalse);
      expect(r.code, ZxBridgeErrors.forbidden);
      expect(notified, isEmpty);
      expect((await h.store.read()).isSignedIn, isTrue);
    });

    test('404/409/5xx/超时经 Bridge 各自保留错误语义，不伪造成功', () async {
      for (final c in <List<Object>>[
        <Object>[404, ZxBridgeErrors.notFound],
        <Object>[409, ZxBridgeErrors.conflict],
        <Object>[502, ZxBridgeErrors.serverError],
      ]) {
        final sender =
            _ScriptedSender(<ZxHttpExchangeResponse>[_err(c[0] as int)]);
        final h = _Harness(sender);
        final dispatcher = await _dispatcherReady(sender, h);
        final r = await dispatcher.dispatchEnvelope(
            _env(ZxBridgeMethodRegistry.reconciliationSupplierList));
        expect(r.ok, isFalse, reason: 'status=${c[0]}');
        expect(r.code, c[1], reason: 'status=${c[0]}');
        expect(r.data!, isNot(contains('list')));
      }
      final slowSender = _ScriptedSender(
          <ZxHttpExchangeResponse>[_ok(<dynamic>[])],
          delay: const Duration(milliseconds: 80));
      final slow = _Harness(slowSender,
          requestTimeout: const Duration(milliseconds: 15));
      final dispatcher = await _dispatcherReady(slowSender, slow);
      final t = await dispatcher.dispatchEnvelope(
          _env(ZxBridgeMethodRegistry.reconciliationCustomerList));
      expect(t.ok, isFalse);
      expect(t.code, ZxBridgeErrors.timeout);
    });
  });

  group('权限上下文与页面业务处理器', () {
    test('真实权限码经白名单上下文交付 H5：保留字符串权限码，丢弃凭据/非字符串', () async {
      final store = MemorySessionStorePort(initial: _session());
      final provider = ZxNativeSessionProvider(
        store: store,
        clock: const SystemClockPort(),
        permissions: const <String>['report:finance', 'goods:view'],
      );
      final ctx = await provider.whitelistedContext();
      expect(ctx['permissions'], <String>['report:finance', 'goods:view']);
      expect(ctx.containsKey('accessToken'), isFalse);
      expect(ctx.containsKey('refreshToken'), isFalse);
      expect(ctx.containsKey('csrfToken'), isFalse);
      // 白名单只保留字符串权限码（上限 512），不接受任意对象/数字。
      final filtered = ZxHybridContextWhitelist.filter(<String, dynamic>{
        'permissions': <dynamic>[
          'report:finance',
          5,
          <String, dynamic>{'x': 1},
          null
        ],
        'accessToken': _access,
      });
      expect(filtered['permissions'], <String>['report:finance']);
      expect(filtered.containsKey('accessToken'), isFalse);
    });

    test('页面业务处理器按页面隔离：专用方法隔离，通用 HTTP 网关仅作为唯一共享入口', () {
      final store = MemorySessionStorePort(initial: _session());
      final api = ZxApiClient(
        config: const ZxApiConfig(baseUrl: 'https://api.example.test'),
        sessionStore: store,
      );
      final recon = buildHybridBusinessHandlers(
          pageKey: 'reconciliation', apiClient: api, sessionStore: store);
      expect(recon.keys.toSet(), <String>{
        ZxBridgeMethodRegistry.reconciliationCustomerList,
        ZxBridgeMethodRegistry.reconciliationCustomerDetail,
        ZxBridgeMethodRegistry.reconciliationConfirmCustomer,
        ZxBridgeMethodRegistry.reconciliationSupplierList,
        ZxBridgeMethodRegistry.reconciliationSupplierDetail,
        ZxBridgeMethodRegistry.reconciliationConfirmSupplier,
        ZxBridgeMethodRegistry.httpRequest,
      });
      expect(recon.keys.any((k) => k.contains('stockWarning')), isFalse);
      final stock = buildHybridBusinessHandlers(
          pageKey: 'stock-warning', apiClient: api, sessionStore: store);
      expect(stock.length, 4);
      expect(stock.containsKey(ZxBridgeMethodRegistry.httpRequest), isTrue);
      expect(stock.keys.any((k) => k.contains('reconciliation')), isFalse);
      final unknown = buildHybridBusinessHandlers(
          pageKey: 'unknown', apiClient: api, sessionStore: store);
      expect(
        unknown.keys.toSet(),
        <String>{ZxBridgeMethodRegistry.httpRequest},
      );
      // 防止常量被误写：路由注册键必须是本批登记的两个页面键。
      expect(ZxHybridPageRegistry.reconciliationKey, 'reconciliation');
    });
  });
}
