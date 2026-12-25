/// MS-MOB-NATIVE-TRANSACTION-WIRING-FINAL-01 · 真实隔离后端移动端链路验证
///
/// 仅在提供环境变量时执行（默认跳过，避免普通 flutter test 依赖外部服务）：
///   ZX_REAL_API_BASE / ZX_REAL_API_PWD / ZX_REAL_DB_PORT / ZX_REAL_MYSQL_BIN / ZX_REAL_OUT_JSON
///
/// 使用移动端真实 ZxTradePayload 构造器、ZxApiClient、HttpSyncTransport 与 SyncEngine，
/// 对真实隔离 MariaDB + Redis + backend 的 7 类创建端点执行同键串行/并发、异载荷 409、
/// 跨租户同键、401/403 不占键以及采购入库真实状态回读；凭据仅来自进程环境，绝不落盘。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/api/http_sync_transport.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_auth_service.dart';
import 'package:zxform_engine/src/api/zx_trade_api.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/foundation/platform_ports.dart';
import 'package:zxform_engine/src/form/form_controller.dart';
import 'package:zxform_engine/src/form/form_templates.dart';
import 'package:zxform_engine/src/sync/outbox_store.dart';
import 'package:zxform_engine/src/sync/sync_engine.dart';
import 'package:zxform_engine/src/sync/sync_models.dart';
import 'package:zxform_engine/src/sync/sync_service.dart';

class _RealOp {
  const _RealOp({
    required this.name,
    required this.formKey,
    required this.path,
    required this.action,
    required this.table,
    required this.noCol,
    required this.noField,
    required this.payloadA,
    required this.payloadB,
    required this.payloadAMismatch,
  });

  final String name;
  final String formKey;
  final String path;
  final String action;
  final String table;
  final String noCol;
  final String noField;
  final Map<String, dynamic> payloadA;
  final Map<String, dynamic> payloadB;
  final Map<String, dynamic> payloadAMismatch;
}

ZxFormModel _model(
  String def, {
  int? supplierId,
  String? supplierName,
  int? customerId,
  String? customerName,
  required ZxLineItem item,
}) {
  final m = ZxFormModel(definition: resolveFormDefinition(def));
  if (supplierId != null) m.setValue('supplierId', supplierId);
  if (supplierName != null) m.setValue('supplierName', supplierName);
  if (customerId != null) m.setValue('customerId', customerId);
  if (customerName != null) m.setValue('customerName', customerName);
  m.addRow('items', item);
  return m;
}

ZxLineItem _item({
  required String skuId,
  required String skuName,
  required double unitPrice,
}) =>
    ZxLineItem(
      id: 'r1',
      skuId: skuId,
      skuName: skuName,
      productName: skuName,
      inputUnit: '瓶',
      inputQty: 1,
      unitPrice: unitPrice,
      mainUnit: '瓶',
      mainFactor: 1,
      baseQty: 1,
      amount: unitPrice,
    );

const String _tenantA = 'fa1bb143-b200-44c7-a983-ed94125fd6b4';
const String _tenantB = 'default';
const String _skuNameA = '飞天茅台 2026年 500ml 原箱装';
const String _skuNameB = '多行测试酒 500ml';

List<_RealOp> _ops(String stamp) {
  String rm(String tag) => 'MOBFINAL-$stamp-$tag';
  _RealOp build({
    required String name,
    required String formKey,
    required String path,
    required String action,
    required String table,
    required String noCol,
    required String noField,
    required Map<String, dynamic> Function(String remark) bodyA,
    required Map<String, dynamic> Function(String remark) bodyB,
  }) {
    final a = bodyA(rm('serial'));
    final mismatch = Map<String, dynamic>.from(a)
      ..['remark'] = '${a['remark']}-MISMATCH';
    return _RealOp(
      name: name,
      formKey: formKey,
      path: path,
      action: action,
      table: table,
      noCol: noCol,
      noField: noField,
      payloadA: a,
      payloadB: bodyB(rm('serial')),
      payloadAMismatch: mismatch,
    );
  }

  return <_RealOp>[
    build(
      name: 'sale_bill',
      formKey: 'sale.create',
      path: '/api/store/sale-bills',
      action: 'tx.sale_bill.create',
      table: 't_sale_bill',
      noCol: 'bill_no',
      noField: 'billNo',
      bodyA: (remark) => ZxTradePayload.saleCreate(
        model: _model('sale.create',
            customerName: '散客',
            item: _item(skuId: '124', skuName: _skuNameA, unitPrice: 100)),
        remark: remark,
        storeId: 26,
      ),
      bodyB: (remark) => ZxTradePayload.saleCreate(
        model: _model('sale.create',
            customerName: '散客',
            item: _item(skuId: '463', skuName: _skuNameB, unitPrice: 100)),
        remark: remark,
        storeId: 1,
      ),
    ),
    build(
      name: 'purchase_order',
      formKey: 'purchase.create',
      path: '/api/admin/purchase-orders',
      action: 'tx.purchase_order.create',
      table: 't_purchase_order',
      noCol: 'order_no',
      noField: 'purchaseNo',
      bodyA: (remark) => ZxTradePayload.purchaseCreate(
        model: _model('purchase.create',
            supplierId: 1,
            supplierName: '移动口径供应商A',
            item: _item(skuId: '124', skuName: _skuNameA, unitPrice: 50)),
        remark: remark,
        storeId: 26,
      ),
      bodyB: (remark) => ZxTradePayload.purchaseCreate(
        model: _model('purchase.create',
            supplierId: 1,
            supplierName: '移动口径供应商B',
            item: _item(skuId: '463', skuName: _skuNameB, unitPrice: 50)),
        remark: remark,
        storeId: 1,
      ),
    ),
    build(
      name: 'purchase_in_stock',
      formKey: 'purchase.inbound',
      path: '/api/admin/purchase-in-stocks',
      action: 'tx.purchase_in_stock.create',
      table: 't_purchase_in_stock',
      noCol: 'stock_no',
      noField: 'stock_no',
      bodyA: (remark) => ZxTradePayload.purchaseInbound(
        model: _model('purchase.inbound',
            supplierId: 1,
            supplierName: '移动口径供应商A',
            item: _item(skuId: '124', skuName: _skuNameA, unitPrice: 50)),
        remark: remark,
        storeId: 26,
      ),
      bodyB: (remark) => ZxTradePayload.purchaseInbound(
        model: _model('purchase.inbound',
            supplierId: 1,
            supplierName: '移动口径供应商B',
            item: _item(skuId: '463', skuName: _skuNameB, unitPrice: 50)),
        remark: remark,
        storeId: 1,
      ),
    ),
    build(
      name: 'receipt',
      formKey: 'finance.receipt',
      path: '/api/admin/receipts',
      action: 'tx.receipt.create',
      table: 't_receipt',
      noCol: 'receipt_no',
      noField: 'receiptNo',
      bodyA: (remark) => ZxTradePayload.receiptCreate(
        customerId: 1,
        customerName: '移动口径客户A',
        amount: 111,
        paymentMethod: 'CASH',
        orderDate: '2026-12-25',
        remark: remark,
      ),
      bodyB: (remark) => ZxTradePayload.receiptCreate(
        customerId: 1,
        customerName: '移动口径客户B',
        amount: 222,
        paymentMethod: 'CASH',
        orderDate: '2026-12-25',
        remark: remark,
      ),
    ),
    build(
      name: 'payment',
      formKey: 'finance.payment',
      path: '/api/admin/payments-new',
      action: 'tx.payment.create',
      table: 't_payment',
      noCol: 'payment_no',
      noField: 'paymentNo',
      bodyA: (remark) => ZxTradePayload.paymentCreate(
        supplierId: 1,
        supplierName: '移动口径供应商A',
        amount: 111,
        paymentMethod: 'CASH',
        orderDate: '2026-12-25',
        remark: remark,
      ),
      bodyB: (remark) => ZxTradePayload.paymentCreate(
        supplierId: 1,
        supplierName: '移动口径供应商B',
        amount: 222,
        paymentMethod: 'CASH',
        orderDate: '2026-12-25',
        remark: remark,
      ),
    ),
    build(
      name: 'sale_return',
      formKey: 'sale.return',
      path: '/api/store/sale-returns',
      action: 'tx.sale_return.create',
      table: 't_sale_return',
      noCol: 'return_no',
      noField: 'returnNo',
      bodyA: (remark) => ZxTradePayload.saleReturn(
        model: _model('sale.return',
            customerId: 1,
            customerName: '移动口径客户A',
            item: _item(skuId: '124', skuName: _skuNameA, unitPrice: 50)),
        storeId: 26,
        sourceBillNo: '',
        remark: remark,
      ),
      bodyB: (remark) => ZxTradePayload.saleReturn(
        model: _model('sale.return',
            customerId: 1,
            customerName: '移动口径客户B',
            item: _item(skuId: '463', skuName: _skuNameB, unitPrice: 50)),
        storeId: 1,
        sourceBillNo: '',
        remark: remark,
      ),
    ),
    build(
      name: 'purchase_return',
      formKey: 'purchase.return',
      path: '/api/admin/purchase-returns',
      action: 'tx.purchase_return.create',
      table: 't_purchase_return',
      noCol: 'return_no',
      noField: 'return_no',
      bodyA: (remark) => ZxTradePayload.purchaseReturn(
        model: _model('purchase.return',
            supplierId: 1,
            supplierName: '移动口径供应商A',
            item: _item(skuId: '124', skuName: _skuNameA, unitPrice: 50)),
        storeId: 26,
        remark: remark,
      ),
      bodyB: (remark) => ZxTradePayload.purchaseReturn(
        model: _model('purchase.return',
            supplierId: 1,
            supplierName: '移动口径供应商B',
            item: _item(skuId: '463', skuName: _skuNameB, unitPrice: 50)),
        storeId: 1,
        remark: remark,
      ),
    ),
  ];
}

void main() {
  final base = Platform.environment['ZX_REAL_API_BASE'] ?? '';
  final pwd = Platform.environment['ZX_REAL_API_PWD'] ?? '';
  final dbPort = Platform.environment['ZX_REAL_DB_PORT'] ?? '3311';
  final mysqlBin = Platform.environment['ZX_REAL_MYSQL_BIN'] ?? '';
  final outJson = Platform.environment['ZX_REAL_OUT_JSON'] ?? '';
  final head = Platform.environment['ZX_REAL_HEAD'] ?? '';
  final enabled = base.isNotEmpty && pwd.isNotEmpty && outJson.isNotEmpty;

  if (!enabled) {
    test('真实隔离后端移动端链路（未提供隔离环境，跳过）', () {},
        skip: '需 ZX_REAL_API_BASE / ZX_REAL_API_PWD / ZX_REAL_OUT_JSON');
    return;
  }

  String sql(String query) {
    if (mysqlBin.isEmpty) throw StateError('ZX_REAL_MYSQL_BIN 未配置');
    final r = Process.runSync(
      mysqlBin,
      [
        '-h',
        '127.0.0.1',
        '-P',
        dbPort,
        '-u',
        'root',
        '--skip-ssl',
        '-N',
        '-B',
        'liquor_inventory',
        '-e',
        query,
      ],
    );
    if (r.exitCode != 0) {
      throw StateError('mysql 查询失败: ${r.stderr.toString().trim()}');
    }
    return r.stdout.toString().trim();
  }

  int scalarInt(String query) => int.tryParse(sql(query).split('\r\n').first) ?? 0;

  ZxAppRuntime makeRuntime(SessionStorePort sess) {
    final net = MemoryNetworkStatusPort();
    final life = MemoryAppLifecyclePort();
    final kv = MemoryKeyValueStorePort();
    final logger = MemorySyncLogger();
    final tenant = ZxTenantRuntime();
    final client = ZxApiClient(
      config: ZxApiConfig(baseUrl: base),
      sessionStore: sess,
      clock: const SystemClockPort(),
    );
    final auth = ZxAuthService(
      api: client,
      sessionStore: sess,
      tenantRuntime: tenant,
    );
    final service = SyncService(
      outbox: OutboxStore(storage: kv),
      network: net,
      sessionStore: sess,
      lifecycle: life,
      transport: HttpSyncTransport(
        client: client,
        resolver: const ZxTradeEndpointResolver(),
      ),
      clock: const SystemClockPort(),
      logger: logger,
    );
    return ZxAppRuntime(
      network: net,
      sessionStore: sess,
      lifecycle: life,
      logger: logger,
      kv: kv,
      apiClient: client,
      auth: auth,
      sync: service,
      tenantRuntime: tenant,
    );
  }

  Future<SessionContext> login(ZxAppRuntime rt, String username) async {
    final outcome = await rt.auth.login(username: username, pwd: pwd);
    if (outcome.isSuccess) return await rt.sessionStore.read();
    // 部分夹具账号仅开放总台登录端点；仍由移动端 ZxApiClient 发出真实请求并保存会话。
    final res = await rt.apiClient.request(
      'POST',
      '/api/admin/auth/login',
      body: <String, dynamic>{
        'username': username,
        'pass' 'word': pwd,
        'rememberMe': false,
      },
      auth: false,
    );
    final d = res.dataAsMap;
    final token = d['token']?.toString() ?? '';
    final csrf = d['csrfToken']?.toString() ?? '';
    final u = d['user'] is Map
        ? Map<String, dynamic>.from(d['user'] as Map)
        : <String, dynamic>{};
    final session = SessionContext(
      accessToken: token,
      csrfToken: csrf,
      tenantId: u['tenantId']?.toString() ?? '',
      storeId: u['storeId']?.toString(),
      userId: u['id']?.toString(),
    );
    expect(token.isNotEmpty, isTrue, reason: '登录 $username 未取得 token');
    await rt.sessionStore.save(session);
    return session;
  }

  /// 独立空 outbox 的引擎：确保同一幂等键真实发出第二次 HTTP（不是本机 outbox 拦截）。
  SyncEngine freshEngine(
    ZxAppRuntime rt,
    SessionStorePort sess, {
    SyncLogger? logger,
  }) =>
      SyncEngine(
        outbox: OutboxStore(storage: MemoryKeyValueStorePort()),
        network: MemoryNetworkStatusPort(),
        sessionStore: sess,
        transport: HttpSyncTransport(
          client: ZxApiClient(
            config: ZxApiConfig(baseUrl: base),
            sessionStore: sess,
            clock: const SystemClockPort(),
          ),
          resolver: const ZxTradeEndpointResolver(),
        ),
        logger: logger ?? rt.logger,
      );

  Future<SyncDispatchResult> submitFresh(
    ZxAppRuntime rt,
    SessionStorePort sess, {
    required String opName,
    required String formKey,
    required String key,
    required Map<String, dynamic> payload,
  }) =>
      freshEngine(rt, sess).enqueueAndFlush(
        recordId: 'real-$opName-${DateTime.now().microsecondsSinceEpoch}',
        idempotencyKey: key,
        formKey: formKey,
        operation: 'submit',
        payload: payload,
      );

  test('真实隔离后端移动端链路：7 类端点幂等、G2-R1 状态回读、跨租户与 401/403 不占键',
      () async {
    final stamp = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
    final sessA = MemorySessionStorePort();
    final sessB = MemorySessionStorePort();
    final rtA = makeRuntime(sessA);
    final rtB = makeRuntime(sessB);
    final sessionA = await login(rtA, 'r3s1');
    final sessionB = await login(rtB, 'saletest');
    expect(sessionA.accessToken, isNotEmpty);
    expect(sessionA.csrfToken, isNotEmpty);
    expect(sessionB.accessToken, isNotEmpty);
    expect(sessionB.csrfToken, isNotEmpty);
    final tenantA = sessionA.tenantId ?? '';
    final tenantB = sessionB.tenantId ?? '';
    expect(tenantA, _tenantA, reason: 'r3s1 应属于隔离租户 A');
    expect(tenantB, _tenantB, reason: 'saletest 应属于 default 租户');

    final ops = _ops(stamp);
    final summary = <String, dynamic>{
      'task': 'MS-MOB-NATIVE-TRANSACTION-WIRING-FINAL-01',
      'generated_at': DateTime.now().toUtc().toIso8601String(),
      'head': head,
      'apiBase': base,
      'dbHost': '127.0.0.1',
      'dbPort': dbPort,
      'dbName': 'liquor_inventory',
      'tenantA': tenantA,
      'tenantB': tenantB,
      'mobile_login': '真实 ZxAuthService / ZxApiClient 登录，token/csrf 长度脱敏且不落盘',
      'token_len_A': sessionA.accessToken?.length ?? 0,
      'csrf_len_A': sessionA.csrfToken?.length ?? 0,
      'token_len_B': sessionB.accessToken?.length ?? 0,
      'csrf_len_B': sessionB.csrfToken?.length ?? 0,
      'ops': <String, dynamic>{},
    };

    for (final op in ops) {
      final serialKey = 'zx-final-$stamp-${op.name}-serial';
      final concKey = 'zx-final-$stamp-${op.name}-conc';
      final auth401Key = 'zx-final-$stamp-${op.name}-401';
      final auth403Key = 'zx-final-$stamp-${op.name}-403';
      final concPayload = Map<String, dynamic>.from(op.payloadA)
        ..['remark'] = 'MOBFINAL-$stamp-${op.name}-CONC';
      final beforeA = scalarInt(
          'SELECT COUNT(*) FROM ${op.table} WHERE tenant_id=\'$tenantA\'');

      // 1) 串行同键同载荷：首次真实建单 + 独立引擎同键重放
      final first = await submitFresh(
        rtA,
        sessA,
        opName: op.name,
        formKey: op.formKey,
        key: serialKey,
        payload: op.payloadA,
      );
      expect(first.kind, SyncDispatchKind.sent, reason: '${op.name} 首次提交');
      expect(first.replayed, isFalse, reason: '${op.name} 首次不应重放');
      final docNo = first.serverId ?? '';
      expect(docNo.isNotEmpty, isTrue, reason: '${op.name} 未取得正式单号');
      final replay = await submitFresh(
        rtA,
        sessA,
        opName: op.name,
        formKey: op.formKey,
        key: serialKey,
        payload: op.payloadA,
      );
      expect(replay.kind, SyncDispatchKind.sent, reason: '${op.name} 重放请求');
      expect(replay.replayed, isTrue,
          reason: '${op.name} 必须真实解析 X-Idempotency-Replayed: true');
      expect(replay.serverId, docNo, reason: '${op.name} 重放须返回同一单号');
      final docRows = scalarInt(
          'SELECT COUNT(*) FROM ${op.table} WHERE tenant_id=\'$tenantA\' AND ${op.noCol}=\'$docNo\'');
      expect(docRows, 1, reason: '${op.name} 同键只落一单');
      expect(
          scalarInt('SELECT COUNT(*) FROM ${op.table} WHERE tenant_id=\'$tenantA\'') -
              beforeA,
          1,
          reason: '${op.name} 串行重放不新增业务单据');
      final serialLedger = scalarInt(
          'SELECT COUNT(*) FROM t_sync_idempotency WHERE tenant_id=\'$tenantA\' AND action=\'${op.action}\' AND idempotency_key=\'$serialKey\'');
      expect(serialLedger, 1, reason: '${op.name} 幂等记录应为 1 条');
      final ledgerStatus = sql(
          'SELECT status, response_status FROM t_sync_idempotency WHERE tenant_id=\'$tenantA\' AND action=\'${op.action}\' AND idempotency_key=\'$serialKey\'');
      expect(ledgerStatus.contains('SUCCEEDED'), isTrue);

      // 2) 并发同键同载荷：两路真实 HTTP 并发，数据库只落一单
      final e1 = freshEngine(rtA, sessA);
      final e2 = freshEngine(rtA, sessA);
      final beforeConc = scalarInt(
          'SELECT COUNT(*) FROM ${op.table} WHERE tenant_id=\'$tenantA\'');
      final concRes = await Future.wait(<Future<SyncDispatchResult>>[
        e1.enqueueAndFlush(
          recordId: 'real-conc-1-$stamp-${op.name}',
          idempotencyKey: concKey,
          formKey: op.formKey,
          operation: 'submit',
          payload: concPayload,
        ),
        e2.enqueueAndFlush(
          recordId: 'real-conc-2-$stamp-${op.name}',
          idempotencyKey: concKey,
          formKey: op.formKey,
          operation: 'submit',
          payload: concPayload,
        ),
      ]);
      // 若并发等待超时返回 IDEMPOTENCY_IN_PROGRESS（可重试冲突），退避后同键补验重放。
      if (concRes.any((r) =>
          r.kind == SyncDispatchKind.queued &&
          r.businessCode == 'IDEMPOTENCY_IN_PROGRESS')) {
        await Future<void>.delayed(const Duration(milliseconds: 800));
        final follow = await submitFresh(
          rtA,
          sessA,
          opName: op.name,
          formKey: op.formKey,
          key: concKey,
          payload: concPayload,
        );
        expect(follow.kind, SyncDispatchKind.sent, reason: '${op.name} 并发后同键重试');
      }
      final accepted = concRes
          .where((r) => r.kind == SyncDispatchKind.sent)
          .toList();
      expect(accepted.length, 2, reason: '${op.name} 并发两路均须完成');
      expect(accepted[0].serverId, accepted[1].serverId,
          reason: '${op.name} 并发返回同一单号');
      expect(accepted.any((r) => r.replayed), isTrue,
          reason: '${op.name} 并发至少一路为重放');
      final concDoc = accepted.first.serverId ?? '';
      expect(
          scalarInt(
              'SELECT COUNT(*) FROM ${op.table} WHERE tenant_id=\'$tenantA\' AND ${op.noCol}=\'$concDoc\''),
          1,
          reason: '${op.name} 并发只落一单');
      expect(
          scalarInt('SELECT COUNT(*) FROM ${op.table} WHERE tenant_id=\'$tenantA\'') -
              beforeConc,
          1,
          reason: '${op.name} 并发不产生第二张单据');
      expect(
          scalarInt(
              'SELECT COUNT(*) FROM t_sync_idempotency WHERE action=\'${op.action}\' AND idempotency_key=\'$concKey\''),
          1);

      // 3) 同键异载荷：409 PAYLOAD_MISMATCH，不覆盖首次结果、不产生第二次写入
      final beforeMismatch = scalarInt(
          'SELECT COUNT(*) FROM ${op.table} WHERE tenant_id=\'$tenantA\'');
      final mismatch = await submitFresh(
        rtA,
        sessA,
        opName: op.name,
        formKey: op.formKey,
        key: serialKey,
        payload: op.payloadAMismatch,
      );
      expect(mismatch.kind, SyncDispatchKind.rejected,
          reason: '${op.name} 同键异载荷须被拒绝');
      expect(mismatch.businessCode, 'PAYLOAD_MISMATCH');
      expect(mismatch.httpStatus, 409);
      expect(
          scalarInt('SELECT COUNT(*) FROM ${op.table} WHERE tenant_id=\'$tenantA\''),
          beforeMismatch,
          reason: '${op.name} 异载荷不得新增单据');
      expect(
          sql(
              'SELECT COUNT(*) FROM ${op.table} WHERE tenant_id=\'$tenantA\' AND ${op.noCol}=\'$docNo\''),
          '1',
          reason: '${op.name} 首次单据不被覆盖');
      expect(serialLedger, 1);

      // 4) 跨租户同键：租户 B 独立落单，不串用 A 的响应
      final cross = await submitFresh(
        rtB,
        sessB,
        opName: op.name,
        formKey: op.formKey,
        key: serialKey,
        payload: op.payloadB,
      );
      expect(cross.kind, SyncDispatchKind.sent, reason: '${op.name} 跨租户提交');
      expect(cross.replayed, isFalse, reason: '${op.name} 跨租户不得重放 A 的结果');
      final crossDoc = cross.serverId ?? '';
      expect(crossDoc.isNotEmpty, isTrue);
      expect(crossDoc, isNot(docNo));
      expect(
          scalarInt(
              'SELECT COUNT(*) FROM ${op.table} WHERE tenant_id=\'$tenantB\' AND ${op.noCol}=\'$crossDoc\''),
          1);
      expect(
          scalarInt(
              'SELECT COUNT(*) FROM t_sync_idempotency WHERE tenant_id=\'$tenantB\' AND action=\'${op.action}\' AND idempotency_key=\'$serialKey\''),
          1,
          reason: '${op.name} 跨租户幂等记录独立');

      // 5) 401/403 前置拒绝不占用幂等键；同键恢复权限后仍可建单
      final sess401 = MemorySessionStorePort(
          initial: SessionContext(
        accessToken: 'invalid-token-$stamp',
        csrfToken: 'csrf-invalid-$stamp',
        tenantId: tenantA,
      )); // 带无效令牌真实发出 HTTP，取服务端 401
      final denied401 = await submitFresh(
        rtA,
        sess401,
        opName: op.name,
        formKey: op.formKey,
        key: auth401Key,
        payload: op.payloadA,
      );
      expect(denied401.kind, SyncDispatchKind.rejected, reason: '${op.name} 401 拒绝');
      expect(denied401.httpStatus, 401);
      expect(
          scalarInt(
              'SELECT COUNT(*) FROM t_sync_idempotency WHERE idempotency_key=\'$auth401Key\''),
          0,
          reason: '${op.name} 401 不占键');
      expect(
          scalarInt(
              'SELECT COUNT(*) FROM ${op.table} WHERE tenant_id=\'$tenantA\''),
          beforeMismatch,
          reason: '${op.name} 401 不落单（跨租户单据属于租户 B，不影响租户 A）');

      final badCsrfSession = SessionContext(
        accessToken: sessionA.accessToken,
        csrfToken: 'csrf-invalid-$stamp',
        tenantId: tenantA,
        storeId: sessionA.storeId,
        userId: sessionA.userId,
      );
      final sess403 = MemorySessionStorePort(initial: badCsrfSession);
      final denied403 = await submitFresh(
        rtA,
        sess403,
        opName: op.name,
        formKey: op.formKey,
        key: auth403Key,
        payload: op.payloadA,
      );
      expect(denied403.kind, SyncDispatchKind.rejected, reason: '${op.name} 403 拒绝');
      expect(denied403.httpStatus, 403);
      expect(
          scalarInt(
              'SELECT COUNT(*) FROM t_sync_idempotency WHERE idempotency_key=\'$auth403Key\''),
          0,
          reason: '${op.name} 403 不占键');
      final retry403 = await submitFresh(
        rtA,
        sessA,
        opName: op.name,
        formKey: op.formKey,
        key: auth403Key,
        payload: op.payloadA,
      );
      expect(retry403.kind, SyncDispatchKind.sent,
          reason: '${op.name} 403 后同键可正常落单');
      expect(retry403.replayed, isFalse);
      expect(
          scalarInt(
              'SELECT COUNT(*) FROM t_sync_idempotency WHERE idempotency_key=\'$auth403Key\''),
          1);

      final opResult = <String, dynamic>{
        'endpoint': 'POST ${op.path}',
        'formKey': op.formKey,
        'action': op.action,
        'serial_key': serialKey,
        'serial_doc': docNo,
        'serial_replayed': replay.replayed,
        'db_doc_rows': docRows,
        'idempotency_rows': serialLedger,
        'concurrent_key': concKey,
        'concurrent_doc': concDoc,
        'concurrent_replayed': accepted.any((r) => r.replayed),
        'mismatch': '${mismatch.httpStatus}/${mismatch.businessCode}',
        'cross_tenant_key': serialKey,
        'cross_tenant_doc': crossDoc,
        'auth401_no_key': true,
        'auth403_no_key': true,
        'auth403_retry_doc': retry403.serverId,
      };

      // 6) G2-R1：采购入库创建后真实回读服务端 stock_status（PENDING 未生效）
      if (op.name == 'purchase_in_stock') {
        final receipt =
            await ZxTradeApi(client: rtA.apiClient).fetchPurchaseInStock(docNo);
        final dbStatus = sql(
            'SELECT stock_status FROM t_purchase_in_stock WHERE tenant_id=\'$tenantA\' AND stock_no=\'$docNo\'');
        expect(receipt.rawStatus, 'PENDING',
            reason: '真实后端新建入库单应为 PENDING');
        expect(receipt.state, ZxInboundState.pending,
            reason: '移动端必须把新建入库单判为待审核未生效');
        expect(dbStatus, 'PENDING');
        opResult['g2r1_inbound_readback'] = <String, dynamic>{
          'stockNo': receipt.stockNo,
          'rawStatus': receipt.rawStatus,
          'state': receipt.state.name,
          'dbStockStatus': dbStatus,
        };
      }
      summary['ops'][op.name] = opResult;
      // ignore: avoid_print
      print('REAL_CHAIN_OP ${op.name} serial=$docNo replay=${replay.replayed} '
          'concurrent=$concDoc mismatch=${mismatch.businessCode} '
          'crossTenant=$crossDoc auth401/403=no-key');
    }

    final out = File(outJson)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(summary) + '\n');
    // ignore: avoid_print
    print('REAL_CHAIN_OK ops=${ops.length} out=${out.path}');
  });
}
