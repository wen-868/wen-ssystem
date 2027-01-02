/// 交易域真实接口适配：销售开单、采购开单/入库、收付款、销售/采购退货及主数据选择源。
///
/// 全部经 [ZxApiClient]（真实 HTTP + 当前会话 Bearer/X-Tenant-Id/CSRF），
/// 端点与载荷对齐 H5 `pages/sales/create-sale.vue` 与后端现有路由；
/// 本文件不做任何示例数据回退，也不伪造成功。

import 'dart:math' as math;

import '../form/form_controller.dart';
import 'http_sync_transport.dart';
import 'zx_api_client.dart';
import 'zx_master_api.dart';

/// 把 outbox 记录映射到真实交易端点：未列出的 (formKey, operation) 返回 null（传输层显式失败）。
class ZxTradeEndpointResolver extends SyncEndpointResolver {
  const ZxTradeEndpointResolver();

  static const Map<String, String> _endpoints = <String, String>{
    'sale.create|submit': '/api/store/sale-bills',
    'sale.create|draft': '/api/store/hold-orders',
    'purchase.create|submit': '/api/admin/purchase-orders',
    'purchase.inbound|submit': '/api/admin/purchase-in-stocks',
    'purchase.inbound|draft': '/api/store/hold-orders',
    'sale.return|submit': '/api/store/sale-returns',
    'purchase.return|submit': '/api/admin/purchase-returns',
    'finance.receipt|submit': '/api/admin/receipts',
    'finance.payment|submit': '/api/admin/payments-new',
  };

  String? endpointFor(String formKey, String operation) =>
      _endpoints['$formKey|$operation'];

  @override
  String? resolve(record) => endpointFor(record.formKey, record.operation);
}

int _intOf(dynamic raw, [int fallback = 0]) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw == null) return fallback;
  return int.tryParse(raw.toString()) ??
      double.tryParse(raw.toString())?.toInt() ??
      fallback;
}

double _numOf(dynamic raw, [double fallback = 0]) {
  if (raw is num) return raw.toDouble();
  if (raw == null) return fallback;
  return double.tryParse(raw.toString()) ?? fallback;
}

String _strOf(dynamic raw) => raw == null ? '' : raw.toString();

/// 真实单据候选（销售单 / 采购订单 / 退货原单）。
class ZxTradeSourceBill {
  const ZxTradeSourceBill({
    required this.billNo,
    required this.partyId,
    required this.partyName,
    required this.amount,
    this.status = '',
    this.unreceivedAmount = 0,
    this.collectionStatus = '',
    this.createdAt = '',
  });

  final String billNo;
  final int partyId;
  final String partyName;
  final double amount;
  final String status;
  final double unreceivedAmount;
  final String collectionStatus;
  final String createdAt;
}

/// 应收/应付记录（核销必须使用服务端 `id`，不能拿单号或客户 id 代替）。
class ZxTradeBalance {
  const ZxTradeBalance({
    required this.id,
    required this.partyId,
    required this.partyName,
    required this.sourceNo,
    required this.balance,
    this.status = '',
  });

  final int id;
  final int partyId;
  final String partyName;
  final String sourceNo;
  final double balance;
  final String status;
}

/// 采购入库单的服务端状态（`stock_status`）。
///
/// 后端新建入库单为 `PENDING`（库存未变更），`approve` 后才是 `COMPLETED`；
/// `PARTIAL` 用于部分入库、`VOIDED` 为已作废。不得由本地计数推断。
enum ZxInboundState { pending, partial, completed, voided, unknown }

/// 采购入库单状态回读结果（`GET /api/admin/purchase-in-stocks/:stockNo`）。
class ZxInboundReceipt {
  const ZxInboundReceipt({
    required this.stockNo,
    required this.rawStatus,
    required this.state,
    this.orderNo = '',
  });

  final String stockNo;
  final String rawStatus;
  final ZxInboundState state;
  final String orderNo;

  static ZxInboundState classify(String raw) {
    final s = raw.trim().toUpperCase();
    if (s == 'PENDING' || s == 'WAITING' || s == 'WAIT_AUDIT') {
      return ZxInboundState.pending;
    }
    if (s == 'PARTIAL' ||
        s == 'PARTIAL_INBOUND' ||
        s == 'PARTIALLY_COMPLETED') {
      return ZxInboundState.partial;
    }
    if (s == 'COMPLETED' || s == 'COMPLETE' || s == 'DONE') {
      return ZxInboundState.completed;
    }
    if (s == 'VOIDED' || s == 'VOID' || s == 'CANCELLED' || s == 'CANCELED') {
      return ZxInboundState.voided;
    }
    return ZxInboundState.unknown;
  }

  factory ZxInboundReceipt.fromJson(
    String requestedStockNo,
    Map<String, dynamic> json,
  ) {
    final raw =
        _strOf(json['status'] ?? json['stockStatus'] ?? json['stock_status']);
    final no = _strOf(json['inStockNo'] ?? json['stockNo'] ?? json['stock_no']);
    return ZxInboundReceipt(
      stockNo: no.isNotEmpty ? no : requestedStockNo,
      rawStatus: raw,
      state: classify(raw),
      orderNo:
          _strOf(json['relatedOrderNo'] ?? json['orderNo'] ?? json['order_no']),
    );
  }
}

/// 选品后用商品详情里的真实单位链/价格回填 `ZxProduct`（对齐 H5 `resolveProductUnitChain`）。
class ZxTradeProducts {
  ZxTradeProducts._();

  static ZxProduct enrich(
    ZxProduct base,
    ZxProductDetailData detail, {
    bool wholesale = false,
  }) {
    ZxProductSkuData? sku;
    for (final s in detail.skus) {
      if (s.id == base.skuId) {
        sku = s;
        break;
      }
    }
    if (sku == null) {
      if (detail.skus.isEmpty) return base;
      sku = detail.skus.first;
    }
    final mainName = detail.unit.isNotEmpty ? detail.unit : sku.baseUnit;
    final units = <ZxUnit>[];
    for (final u in sku.units) {
      final retail = u.retailPrice > 0 ? u.retailPrice : u.wholesalePrice;
      final whole = u.wholesalePrice > 0 ? u.wholesalePrice : u.retailPrice;
      units.add(ZxUnit(
        name: u.unitName,
        baseFactor: u.ratio > 0 ? u.ratio : 1,
        isBase: u.isBase || u.unitName == sku.baseUnit,
        isMain: u.unitName == mainName,
        barcode: u.barcode,
        price: wholesale ? whole : retail,
      ));
    }
    if (units.isEmpty) {
      final name = mainName.isNotEmpty
          ? mainName
          : (sku.baseUnit.isNotEmpty ? sku.baseUnit : '件');
      units.add(ZxUnit(
        name: name,
        baseFactor: 1,
        isBase: true,
        isMain: true,
        barcode: sku.barcode,
        price: wholesale ? sku.wholesalePrice : sku.retailPrice,
      ));
    }
    if (!units.any((u) => u.isMain)) units.first.isMain = true;
    final mainUnit =
        units.firstWhere((u) => u.isMain, orElse: () => units.first);
    final unitPrice = mainUnit.price ?? 0;
    double firstPositive(List<num> candidates, double fallback) {
      for (final c in candidates) {
        if (c > 0) return c.toDouble();
      }
      return fallback;
    }

    // 单位表价格只存当前口径（零售或批发）的主单位价；另一口径回退 SKU 真实价格。
    final retailMain = wholesale
        ? firstPositive(<num>[sku.retailPrice, base.retailPrice], 0)
        : firstPositive(<num>[unitPrice, sku.retailPrice, base.retailPrice], 0);
    final wholesaleMain = wholesale
        ? firstPositive(
            <num>[unitPrice, sku.wholesalePrice, base.wholesalePrice], 0)
        : firstPositive(<num>[sku.wholesalePrice, base.wholesalePrice], 0);
    return ZxProduct(
      skuId: base.skuId,
      spuId: base.spuId != 0 ? base.spuId : detail.spuId,
      skuName: base.skuName,
      spuName: detail.name.isNotEmpty ? detail.name : base.spuName,
      spec: detail.specs.isNotEmpty ? detail.specs : base.spec,
      barcode: sku.barcode.isNotEmpty ? sku.barcode : base.barcode,
      mainUnit: mainUnit.name,
      baseUnit: sku.baseUnit.isNotEmpty ? sku.baseUnit : base.baseUnit,
      units: units,
      retailPrice: retailMain,
      wholesalePrice: wholesaleMain,
      availableQty: base.availableQty ?? sku.availableQty,
      traceEnabled: sku.traceEnabled || base.traceEnabled,
      shelfLifeOn: detail.shelfLifeOn,
      batchOn: detail.batchOn,
    );
  }
}

class ZxTradeApi {
  ZxTradeApi({required ZxApiClient client}) : _client = client;

  final ZxApiClient _client;

  // ───────────────────────── 列表解析 ─────────────────────────

  static List<Map<String, dynamic>> _rows(dynamic data) {
    dynamic raw = data;
    if (raw is Map) {
      final m = Map<String, dynamic>.from(raw);
      raw = m['records'] ?? m['list'] ?? m['items'] ?? m['rows'] ?? m['data'];
    }
    if (raw is! List) return const <Map<String, dynamic>>[];
    final out = <Map<String, dynamic>>[];
    for (final e in raw) {
      if (e is Map) out.add(Map<String, dynamic>.from(e));
    }
    return out;
  }

  /// 客户/会员列表（`GET /api/admin/members`，`type` = customerType）。
  Future<List<ZxParty>> fetchCustomers({
    String keyword = '',
    int page = 1,
    int pageSize = 100,
  }) async {
    final res = await _client.request(
      'GET',
      '/api/admin/members',
      query: <String, String>{
        'page': '$page',
        'pageSize': '$pageSize',
        if (keyword.trim().isNotEmpty) 'keyword': keyword.trim(),
      },
    );
    final out = <ZxParty>[];
    for (final r in _rows(res.data)) {
      final id = _intOf(r['id'] ?? r['memberId']);
      final name = _strOf(r['name']);
      if (id <= 0 || name.isEmpty) continue;
      out.add(ZxParty(
        id: id,
        name: name,
        mobile: _strOf(r['phone'] ?? r['mobile']),
        type: _strOf(r['customerType'] ?? r['customer_type'] ?? r['type']),
      ));
    }
    return out;
  }

  /// 供应商列表（`GET /api/admin/suppliers`）。
  Future<List<ZxParty>> fetchSuppliers(
      {int page = 1, int pageSize = 100}) async {
    final res = await _client.request(
      'GET',
      '/api/admin/suppliers',
      query: <String, String>{'page': '$page', 'pageSize': '$pageSize'},
    );
    final out = <ZxParty>[];
    for (final r in _rows(res.data)) {
      final id = _intOf(r['id']);
      final name = _strOf(r['name']);
      if (id <= 0 || name.isEmpty) continue;
      out.add(ZxParty(
        id: id,
        name: name,
        mobile: _strOf(r['contactMobile'] ?? r['contact_mobile'] ?? r['phone']),
        type: _strOf(r['supplyType'] ?? r['supply_type'] ?? r['category']),
      ));
    }
    return out;
  }

  /// 门店列表（`GET /api/admin/system/stores`）——采购入库的入库场所与开单门店。
  Future<List<ZxParty>> fetchStores({int page = 1, int pageSize = 100}) async {
    final res = await _client.request(
      'GET',
      '/api/admin/system/stores',
      query: <String, String>{'page': '$page', 'pageSize': '$pageSize'},
    );
    final out = <ZxParty>[];
    for (final r in _rows(res.data)) {
      final id = _intOf(r['id']);
      final name = _strOf(r['name']);
      if (id <= 0 || name.isEmpty) continue;
      out.add(ZxParty(id: id, name: name, type: '直营门店'));
    }
    return out;
  }

  /// 销售单列表（`GET /api/admin/sale-bills`），用于关联原单与候选。
  Future<List<ZxTradeSourceBill>> fetchSaleBills(
      {int page = 1, int pageSize = 100}) async {
    final res = await _client.request(
      'GET',
      '/api/admin/sale-bills',
      query: <String, String>{'page': '$page', 'pageSize': '$pageSize'},
    );
    final out = <ZxTradeSourceBill>[];
    for (final r in _rows(res.data)) {
      final no = _strOf(r['billNo'] ?? r['bill_no']);
      if (no.isEmpty) continue;
      final amount = _numOf(
          r['totalAmount'] ?? r['total_amount'] ?? r['receivableAmount']);
      final received = _numOf(r['receivedAmount'] ?? r['received_amount']);
      final hasUnreceived = r.containsKey('unreceivedAmount') ||
          r.containsKey('unreceived_amount') ||
          r.containsKey('unpaidAmount') ||
          r.containsKey('unpaid_amount');
      final unreceived = hasUnreceived
          ? _numOf(r['unreceivedAmount'] ??
              r['unreceived_amount'] ??
              r['unpaidAmount'] ??
              r['unpaid_amount'])
          : (amount - received).clamp(0, double.infinity).toDouble();
      out.add(ZxTradeSourceBill(
        billNo: no,
        partyId: _intOf(r['customerId'] ?? r['customer_id']),
        partyName: _strOf(r['customerName'] ?? r['customer_name']),
        amount: amount,
        status: _strOf(r['businessStatus'] ??
            r['business_status'] ??
            r['status'] ??
            r['collectionStatus']),
        unreceivedAmount: unreceived,
        collectionStatus:
            _strOf(r['collectionStatus'] ?? r['collection_status']),
        createdAt: _strOf(r['createdAt'] ??
            r['created_at'] ??
            r['createdDate'] ??
            r['created_date']),
      ));
    }
    return out;
  }

  /// 采购订单列表（`GET /api/admin/purchase-orders`）。
  Future<List<ZxTradeSourceBill>> fetchPurchaseOrders(
      {int page = 1, int pageSize = 100}) async {
    final res = await _client.request(
      'GET',
      '/api/admin/purchase-orders',
      query: <String, String>{'page': '$page', 'pageSize': '$pageSize'},
    );
    final out = <ZxTradeSourceBill>[];
    for (final r in _rows(res.data)) {
      final no = _strOf(r['orderNo'] ?? r['order_no'] ?? r['purchaseNo']);
      if (no.isEmpty) continue;
      out.add(ZxTradeSourceBill(
        billNo: no,
        partyId: _intOf(r['supplierId'] ?? r['supplier_id']),
        partyName: _strOf(r['supplierName'] ?? r['supplier_name']),
        amount:
            _numOf(r['totalAmount'] ?? r['total_amount'] ?? r['payableAmount']),
        // 真实 GET /api/admin/purchase-orders 列表字段：status、createdDate（无 supplierId/createdAt）。
        status: _strOf(r['status'] ?? r['orderStatus'] ?? r['order_status']),
        createdAt: _strOf(r['createdAt'] ??
            r['created_at'] ??
            r['createdDate'] ??
            r['created_date']),
      ));
    }
    return out;
  }

  /// 应收记录（`GET /api/admin/receivables`；真实 `id` 才是核销入参）。
  Future<List<ZxTradeBalance>> fetchReceivables(
      {int page = 1, int pageSize = 100}) async {
    final res = await _client.request(
      'GET',
      '/api/admin/receivables',
      query: <String, String>{'page': '$page', 'pageSize': '$pageSize'},
    );
    final out = <ZxTradeBalance>[];
    for (final r in _rows(res.data)) {
      final id = _intOf(r['id']);
      if (id <= 0) continue;
      out.add(ZxTradeBalance(
        id: id,
        partyId: _intOf(r['customerId'] ?? r['customer_id']),
        partyName: _strOf(r['customerName'] ?? r['customer_name']),
        sourceNo: _strOf(r['sourceNo'] ?? r['source_no']),
        balance: _numOf(r['balance'] ?? r['unpaidAmount']),
        status: _strOf(r['status']),
      ));
    }
    return out;
  }

  /// 应付记录（`GET /api/admin/receivables/payables`）。
  Future<List<ZxTradeBalance>> fetchPayables(
      {int page = 1, int pageSize = 100}) async {
    final res = await _client.request(
      'GET',
      '/api/admin/receivables/payables',
      query: <String, String>{'page': '$page', 'pageSize': '$pageSize'},
    );
    final out = <ZxTradeBalance>[];
    for (final r in _rows(res.data)) {
      final id = _intOf(r['id']);
      if (id <= 0) continue;
      out.add(ZxTradeBalance(
        id: id,
        partyId: _intOf(r['supplierId'] ?? r['supplier_id']),
        partyName: _strOf(r['supplierName'] ?? r['supplier_name']),
        sourceNo: _strOf(r['sourceNo'] ?? r['source_no']),
        balance: _numOf(r['balance'] ?? r['unpaidAmount']),
        status: _strOf(r['status']),
      ));
    }
    return out;
  }

  /// 核销收款（`POST /api/admin/receipts/:receiptNo/writeoff`）。
  Future<Map<String, dynamic>> writeoffReceipt({
    required String receiptNo,
    required int receivableId,
    required double writeoffAmount,
  }) async {
    final res = await _client.request(
      'POST',
      '/api/admin/receipts/${Uri.encodeComponent(receiptNo)}/writeoff',
      body: <String, dynamic>{
        'receivableId': receivableId,
        'writeoffAmount': writeoffAmount,
      },
    );
    return res.dataAsMap;
  }

  /// 销售单统一履约详情 + 事件轨迹（H5 `salesApi.getFulfillment` 同源）。
  Future<Map<String, dynamic>> fetchSaleFulfillment(String billNo) async {
    final res = await _client.request(
      'GET',
      '/api/store/sale-bills/${Uri.encodeComponent(billNo)}/fulfillment',
    );
    return res.dataAsMap;
  }

  /// 销售单统一履约写动作（`/api/store/sale-bills/:billNo/fulfillment/*`）。
  Future<Map<String, dynamic>> saleFulfillmentAction(
    String action,
    String billNo, {
    Map<String, dynamic>? body,
  }) async {
    const paths = <String, String>{
      'receiveOrder': 'receive',
      'completePicking': 'picking-complete',
      'assignDelivery': 'assign-delivery',
      'startDelivery': 'start-delivery',
      'completeDelivery': 'complete-delivery',
    };
    final suffix = paths[action];
    if (suffix == null) {
      throw ArgumentError('Unsupported sale fulfillment action: $action');
    }
    final res = await _client.request(
      'POST',
      '/api/store/sale-bills/${Uri.encodeComponent(billNo)}/fulfillment/$suffix',
      body: body,
    );
    return res.dataAsMap;
  }

  /// 销售单线下收款（`POST /api/store/sale-bills/:billNo/offline-payment`）。
  Future<Map<String, dynamic>> saleOfflinePayment(
    String billNo, {
    required double amount,
    required String paymentMethod,
  }) async {
    final res = await _client.request(
      'POST',
      '/api/store/sale-bills/${Uri.encodeComponent(billNo)}/offline-payment',
      body: <String, dynamic>{
        'amount': amount,
        'paymentMethod': paymentMethod,
      },
    );
    return res.dataAsMap;
  }

  /// 在职员工列表（配送派单的真实人员来源，H5 `employeeApi.getEmployees` 同源）。
  Future<List<ZxParty>> fetchStaff({int page = 1, int pageSize = 50}) async {
    final res = await _client.request(
      'GET',
      '/api/admin/staff',
      query: <String, String>{
        'page': '$page',
        'pageSize': '$pageSize',
      },
    );
    final data = res.dataAsMap;
    final rows = data['records'] ?? data['list'];
    if (rows is! List) return const <ZxParty>[];
    final out = <ZxParty>[];
    for (final e in rows) {
      if (e is! Map) continue;
      final m = Map<String, dynamic>.from(e);
      final id = _intOf(m['staffId'] ?? m['id']);
      final name = _strOf(m['realName'] ?? m['real_name'] ?? m['name']).trim();
      if (id > 0 && name.isNotEmpty) {
        out.add(ZxParty(
          id: id,
          name: name,
          type: _strOf(m['roleCodes'] ?? m['role_codes']),
        ));
      }
    }
    return out;
  }

  /// 提交采购单（`POST /api/admin/purchase-orders/:orderNo/submit`，DRAFT → PENDING）。
  Future<void> submitPurchaseOrder(String orderNo) async {
    await _client.request(
      'POST',
      '/api/admin/purchase-orders/${Uri.encodeComponent(orderNo)}/submit',
    );
  }

  /// 审核采购单（`POST /api/admin/purchase-orders/:orderNo/approve`，PENDING → APPROVED）。
  Future<void> approvePurchaseOrder(String orderNo) async {
    await _client.request(
      'POST',
      '/api/admin/purchase-orders/${Uri.encodeComponent(orderNo)}/approve',
    );
  }

  /// 采购订单直接入库（`POST /api/admin/purchase-orders/:orderNo/in-stock`）。
  ///
  /// [items] 必须按真实明细剩余量提交（totalBottleQty - inStockedQty），避免部分入库后重复超收。
  Future<void> purchaseOrderInStock(
    String orderNo, {
    required String remark,
    required List<Map<String, dynamic>> items,
  }) async {
    await _client.request(
      'POST',
      '/api/admin/purchase-orders/${Uri.encodeComponent(orderNo)}/in-stock',
      body: <String, dynamic>{
        if (remark.trim().isNotEmpty) 'remark': remark.trim(),
        'items': items,
      },
    );
  }

  /// 采购订单详情原始返回（`GET /api/admin/purchase-orders/:orderNo`）；
  /// 用于读取真实状态、付款金额与明细 inStockedQty。
  Future<Map<String, dynamic>> fetchPurchaseOrderDetail(String orderNo) async {
    final res = await _client.request(
      'GET',
      '/api/admin/purchase-orders/${Uri.encodeComponent(orderNo)}',
    );
    return res.dataAsMap;
  }

  /// 核销付款（`POST /api/admin/payments-new/:paymentNo/writeoff`）。
  Future<Map<String, dynamic>> writeoffPayment({
    required String paymentNo,
    required int payableId,
    required double writeoffAmount,
  }) async {
    final res = await _client.request(
      'POST',
      '/api/admin/payments-new/${Uri.encodeComponent(paymentNo)}/writeoff',
      body: <String, dynamic>{
        'payableId': payableId,
        'writeoffAmount': writeoffAmount,
      },
    );
    return res.dataAsMap;
  }

  /// 采购入库单详情（`GET /api/admin/purchase-in-stocks/:stockNo`）。
  ///
  /// 创建成功（`POST /api/admin/purchase-in-stocks`）只代表入库单已提交；
  /// 真实状态须按返回的 `stock_no` 回读：`PENDING` 表示待审核、库存未变更。
  Future<ZxInboundReceipt> fetchPurchaseInStock(String stockNo) async {
    final res = await _client.request(
      'GET',
      '/api/admin/purchase-in-stocks/${Uri.encodeComponent(stockNo)}',
    );
    final data = res.dataAsMap;
    if (data.isEmpty) {
      return ZxInboundReceipt(
        stockNo: stockNo,
        rawStatus: '',
        state: ZxInboundState.unknown,
      );
    }
    return ZxInboundReceipt.fromJson(stockNo, data);
  }

  /// 真实挂单列表（`GET /api/store/hold-orders`）。
  Future<List<Map<String, dynamic>>> fetchHoldOrders(
      {int page = 1, int pageSize = 50}) async {
    final res = await _client.request(
      'GET',
      '/api/store/hold-orders',
      query: <String, String>{'page': '$page', 'pageSize': '$pageSize'},
    );
    return _rows(res.data);
  }

  /// 取回真实挂单（`POST /api/store/hold-orders/:holdNo/restore`）。
  Future<Map<String, dynamic>> restoreHoldOrder(String holdNo) async {
    final res = await _client.request(
      'POST',
      '/api/store/hold-orders/${Uri.encodeComponent(holdNo)}/restore',
    );
    return res.dataAsMap;
  }
}

/// 交易提交载荷构造（纯函数，便于单测与 mutation 反测）。
///
/// 对齐 H5 `saleSubmitItem` / `submitPurchaseIn` / `submitReceipt` 等提交口径：
/// 同 SKU 多行逐行提交、0 元赠品行保留、动态单位链按输入单位数量与换算因子提交，
/// 金额小计由行输入计算；最终金额/库存/状态以服务端回读为准。
class ZxTradePayload {
  ZxTradePayload._();

  static Map<String, dynamic> _itemBase(ZxLineItem row) {
    final baseQty = row.baseQty > 0
        ? row.baseQty
        : row.inputQty * (row.inputFactor > 0 ? row.inputFactor : 1);
    final factor = row.mainFactor > 0 ? row.mainFactor : 1;
    // 行金额已按 `单价 × 基准数量 ÷ 主单位换算因子` 重算（0 元赠与行保留为 0）。
    final subtotal = row.amount;
    return <String, dynamic>{
      'skuId': int.tryParse(row.skuId) ?? 0,
      'boxQty': 0,
      'bottleQty': baseQty,
      'quantity': _round4(baseQty),
      'totalBottleQty': _round4(baseQty),
      'inputUnit': row.inputUnit,
      'inputQty': row.inputQty,
      'inputFactor': row.inputFactor > 0 ? row.inputFactor : 1,
      'unitPrice': row.unitPrice,
      'unit': row.inputUnit,
      'mainUnit': row.mainUnit,
      'mainFactor': factor,
      'subtotalAmount': _round2(subtotal),
      if (row.traceCodes.isNotEmpty) 'traceCodes': row.traceCodes,
    };
  }

  static double _round2(double v) => (v * 100).roundToDouble() / 100;
  static double _round4(double v) => (v * 10000).roundToDouble() / 10000;

  static String _partyName(
      ZxFormModel model, String partyKey, String fallback) {
    final v = (model.value(partyKey) ?? '').toString().trim();
    return v.isEmpty ? fallback : v;
  }

  /// 销售开单：`POST /api/store/sale-bills`（camelCase，`sale:create`）。
  static Map<String, dynamic> saleCreate({
    required ZxFormModel model,
    required String remark,
    int? storeId,
    String? fulfillmentType,
    String saleType = 'CASH',
    double discountAmount = 0,
    double roundingAmount = 0,
  }) {
    final rows = model.rows('items');
    final customerId = int.tryParse('${model.value('customerId') ?? ''}') ?? 0;
    return <String, dynamic>{
      if (storeId != null && storeId > 0) 'storeId': storeId,
      'customerId': customerId > 0 ? customerId : null,
      'customerName': _partyName(model, 'customerName', '散客'),
      'customerMobile': '',
      if (remark.trim().isNotEmpty) 'remark': remark.trim(),
      'saleType': saleType,
      'discountAmount': _round2(discountAmount < 0 ? 0 : discountAmount),
      'roundingAmount': _round2(roundingAmount < 0 ? 0 : roundingAmount),
      if (fulfillmentType != null && fulfillmentType.isNotEmpty)
        'fulfillmentType': fulfillmentType,
      'items': <Map<String, dynamic>>[for (final r in rows) _itemBase(r)],
    }..removeWhere((k, v) => v == null);
  }

  /// 采购开单：`POST /api/admin/purchase-orders`（camelCase，`purchase:create`）。
  static Map<String, dynamic> purchaseCreate({
    required ZxFormModel model,
    required String remark,
    required int storeId,
    double taxRate = 0,
  }) {
    final rows = model.rows('items');
    final supplierId = int.tryParse('${model.value('supplierId') ?? ''}') ?? 0;
    return <String, dynamic>{
      'supplierId': supplierId,
      'supplierName': _partyName(model, 'supplierName', ''),
      'storeId': storeId,
      'remark': remark,
      'items': <Map<String, dynamic>>[
        for (final r in rows)
          <String, dynamic>{
            'skuId': int.tryParse(r.skuId) ?? 0,
            'skuName': r.productName.isNotEmpty ? r.productName : r.skuName,
            'boxQty': 0,
            'bottleQty': r.baseQty > 0 ? r.baseQty : r.inputQty,
            'inputUnit': r.inputUnit,
            'inputQty': r.inputQty,
            'mainUnit': r.mainUnit,
            'unitPrice': r.unitPrice,
            'taxRate': taxRate,
          },
      ],
    };
  }

  /// 采购入库：`POST /api/admin/purchase-in-stocks`（snake_case，`inventory:inbound`）。
  static Map<String, dynamic> purchaseInbound({
    required ZxFormModel model,
    required String remark,
    required int storeId,
    String orderNo = '',
  }) {
    final rows = model.rows('items');
    final supplierId = int.tryParse('${model.value('supplierId') ?? ''}') ?? 0;
    return <String, dynamic>{
      'supplier_id': supplierId,
      'supplier_name': _partyName(model, 'supplierName', ''),
      'store_id': storeId,
      if (orderNo.trim().isNotEmpty) 'order_no': orderNo.trim(),
      'remark': remark,
      'items': <Map<String, dynamic>>[
        for (final r in rows)
          <String, dynamic>{
            'sku_id': int.tryParse(r.skuId) ?? 0,
            'sku_name': r.productName.isNotEmpty ? r.productName : r.skuName,
            'box_qty': 0,
            'bottle_qty': r.baseQty > 0 ? r.baseQty : r.inputQty,
            'input_unit': r.inputUnit,
            'input_qty': r.inputQty,
            'unit_price': r.unitPrice,
            'main_unit': r.mainUnit,
          },
      ],
    };
  }

  /// 收款单：`POST /api/admin/receipts`（camelCase，`sale:create`）。
  static Map<String, dynamic> receiptCreate({
    required int customerId,
    required String customerName,
    required double amount,
    required String paymentMethod,
    required String orderDate,
    required String remark,
  }) =>
      <String, dynamic>{
        'customerId': customerId,
        'customerName': customerName,
        'receiptType': 'SALE',
        'amount': amount,
        'paymentMethod': paymentMethod,
        'receivedDate': orderDate,
        'remark': remark,
      };

  /// 付款单：`POST /api/admin/payments-new`（camelCase）。
  static Map<String, dynamic> paymentCreate({
    required int supplierId,
    required String supplierName,
    required double amount,
    required String paymentMethod,
    required String orderDate,
    required String remark,
  }) =>
      <String, dynamic>{
        'supplierId': supplierId,
        'supplierName': supplierName,
        'paymentType': 'PURCHASE',
        'amount': amount,
        'paymentMethod': paymentMethod,
        'paidDate': orderDate,
        'remark': remark,
      };

  /// 销售退货：`POST /api/store/sale-returns`（camelCase）。
  static Map<String, dynamic> saleReturn({
    required ZxFormModel model,
    required int storeId,
    required String sourceBillNo,
    required String remark,
  }) {
    final rows = model.rows('items');
    final customerId = int.tryParse('${model.value('customerId') ?? ''}') ?? 0;
    final payload = <String, dynamic>{
      if (sourceBillNo.trim().isNotEmpty) 'sourceBillNo': sourceBillNo.trim(),
      'storeId': storeId,
      if (customerId > 0) 'customerId': customerId,
      'customerName': _partyName(model, 'customerName', '散客'),
      'remark': remark,
      'items': <Map<String, dynamic>>[
        for (final r in rows)
          <String, dynamic>{
            'skuId': int.tryParse(r.skuId) ?? 0,
            'skuName': r.productName.isNotEmpty ? r.productName : r.skuName,
            'boxQty': 0,
            'bottleQty': r.baseQty > 0 ? r.baseQty : r.inputQty,
            'inputUnit': r.inputUnit,
            'inputQty': r.inputQty,
            'unitPrice': r.unitPrice,
          },
      ],
    };
    return payload;
  }

  /// 采购退货：`POST /api/admin/purchase-returns`（snake_case）。
  static Map<String, dynamic> purchaseReturn({
    required ZxFormModel model,
    required int storeId,
    required String remark,
  }) {
    final rows = model.rows('items');
    final supplierId = int.tryParse('${model.value('supplierId') ?? ''}') ?? 0;
    return <String, dynamic>{
      'supplier_id': supplierId,
      'supplier_name': _partyName(model, 'supplierName', ''),
      'store_id': storeId,
      'remark': remark,
      'items': <Map<String, dynamic>>[
        for (final r in rows)
          <String, dynamic>{
            'sku_id': int.tryParse(r.skuId) ?? 0,
            'sku_name': r.productName.isNotEmpty ? r.productName : r.skuName,
            'box_qty': 0,
            'bottle_qty': r.baseQty > 0 ? r.baseQty : r.inputQty,
            'input_unit': r.inputUnit,
            'input_qty': r.inputQty,
            'unit_price': r.unitPrice,
          },
      ],
    };
  }

  /// 暂存单：`POST /api/store/hold-orders`（`sale:create`）。
  static Map<String, dynamic> holdOrder({
    required ZxFormModel model,
    required String remark,
  }) {
    final rows = model.rows('items');
    double amount = 0;
    final items = <Map<String, dynamic>>[];
    for (final r in rows) {
      final sub = r.amount > 0 ? r.amount : r.unitPrice * r.inputQty;
      amount += sub;
      items.add(<String, dynamic>{
        'skuId': int.tryParse(r.skuId) ?? 0,
        'skuName': r.productName.isNotEmpty ? r.productName : r.skuName,
        'quantity': r.inputQty > 0 ? r.inputQty : 1,
        'unitPrice': r.unitPrice,
        'subtotalAmount': _round2(sub),
      });
    }
    return <String, dynamic>{
      'customerName': _partyName(model, 'customerName', '散户'),
      'customerMobile': '',
      'amount': _round2(amount),
      'remark': remark.trim().isEmpty ? '移动端开单暂存' : remark.trim(),
      'items': items,
    };
  }

  /// 退货原单是否允许关联：过滤作废/取消/驳回（采购退货另过滤草稿）。
  static bool returnSourceAllowed(String docKey, String status) {
    final s = status.trim().toUpperCase();
    const blocked = <String>{'VOIDED', 'CANCELLED', 'CANCELED', 'REJECTED'};
    if (blocked.contains(s)) return false;
    if (docKey == 'pur_return' && s == 'DRAFT') return false;
    return true;
  }

  /// 库存是否足以按主单位卖 |qty|（同 SKU 多行按基准数量汇总）。
  static bool stockEnough(
      double availableBase, double usedBase, double qty, double factor) {
    final need = qty * (factor > 0 ? factor : 1);
    return usedBase + need <= availableBase + 1e-9;
  }

  /// 金额为 0 的赠品行不得被过滤（返回保留的行数）。
  static int keepZeroAmountRows(List<ZxLineItem> rows) =>
      rows.where((r) => r.unitPrice == 0 || r.unitPrice > 0).length;

  static double round2(double v) => _round2(v);
  static double maxOf(double a, double b) => math.max(a, b);
}
