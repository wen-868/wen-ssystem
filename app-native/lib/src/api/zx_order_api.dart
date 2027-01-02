import 'dart:convert';

import '../form/form_controller.dart';
import '../form/order_manage_data.dart';
import '../form/purchase_fulfillment_state.dart';
import 'zx_api_client.dart';

double _num(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

String _str(dynamic value) => value == null ? '' : value.toString();

String? _strOrNull(dynamic value) {
  if (value == null) return null;
  final s = value.toString();
  return s.isEmpty ? null : s;
}

bool _bool(dynamic value) {
  if (value == true) return true;
  if (value is num) return value.round() == 1;
  final s = value?.toString().toLowerCase() ?? '';
  return s == '1' || s == 'true';
}

int? _positiveIntOrNull(dynamic value) {
  final n = int.tryParse('${value ?? ''}');
  return n != null && n > 0 ? n : null;
}

Map<String, dynamic> _asMap(dynamic data) {
  if (data is Map) {
    final map = Map<String, dynamic>.from(data);
    final inner = map['result'] ?? map['data'];
    if (inner is Map) return Map<String, dynamic>.from(inner);
    return map;
  }
  return <String, dynamic>{};
}

List<dynamic> _records(dynamic data) {
  if (data is List) return data;
  if (data is Map) {
    final raw =
        data['records'] ?? data['list'] ?? data['items'] ?? data['data'];
    if (raw is List) return raw;
  }
  return const <dynamic>[];
}

String _dateOnly(dynamic value) {
  final raw = value == null ? '' : value.toString();
  if (raw.isEmpty) return '';
  final s = raw.replaceFirst('T', ' ');
  return s.length >= 10 ? s.substring(0, 10) : s;
}

double _roundQty(double v) {
  if (!v.isFinite) return 0;
  return (v * 10000).round() / 10000;
}

const Set<String> _failureStatuses = {'DELIVERY_FAILED', 'REJECTED'};

String _firstNonEmpty(List<String> values) {
  for (final v in values) {
    if (v.isNotEmpty) return v;
  }
  return '';
}

/// 对齐 H5 `pickDisplayStatus`：失败态优先；非失败回到各单据原历史语义。
String _pickDisplayStatus(Map<String, dynamic> r, String billType) {
  final biz = _str(r['businessStatus'] ?? r['business_status']);
  final deliv = _str(r['deliveryStatus'] ?? r['delivery_status']);
  final order = _str(r['orderStatus'] ?? r['order_status']);
  final coll = _str(r['collectionStatus'] ?? r['collection_status']);
  final stock = _str(r['stockStatus'] ?? r['stock_status']);
  final raw = _str(r['status']);
  for (final cand in [biz, deliv, order, coll, raw]) {
    if (cand.isNotEmpty && _failureStatuses.contains(cand.toUpperCase())) {
      return cand.toUpperCase();
    }
  }
  if (billType == 'sale_bill') return _firstNonEmpty([coll, biz, order, raw]);
  if (billType == 'sale_order') return _firstNonEmpty([order, deliv, biz, raw]);
  if (billType == 'purchase_in_stock')
    return _firstNonEmpty([stock, order, raw]);
  return _firstNonEmpty([order, stock, biz, raw]);
}

ZxOrderManageItem _mapHistoryRow(Map<String, dynamic> r) {
  final billType = _str(r['billType'] ?? r['bill_type']);
  return ZxOrderManageItem(
    billType: billType,
    billNo: _str(r['billNo'] ?? r['bill_no']),
    partyName: _str(r['partyName'] ?? r['party_name']),
    amount: _num(r['amount']),
    status: _pickDisplayStatus(r, billType),
    createdAt: _str(r['createdAt'] ?? r['created_at']),
    customerType: _strOrNull(r['customerType'] ?? r['customer_type']),
    deliveryStatus: _strOrNull(r['deliveryStatus'] ?? r['delivery_status']),
    statusReason: _strOrNull(r['statusReason'] ?? r['status_reason']),
    retryEntry: _strOrNull(r['retryEntry'] ?? r['retry_entry']),
    fulfillmentStatus: _str(
      r['fulfillmentStatus'] ?? r['fulfillment_status'],
    ),
    warehouseStatus: _str(
      r['warehouseStatus'] ?? r['warehouse_status'],
    ),
  );
}

/// 门店销售单 → 统一列表条目（对齐 H5 `mapStoreSaleBillRow`）。
ZxOrderManageItem _mapStoreSaleBillRow(Map<String, dynamic> r) {
  return _mapHistoryRow(<String, dynamic>{
    ...r,
    'billType': 'sale_bill',
    'partyName': r['customerName'] ?? r['customer_name'],
    'amount': r['receivableAmount'] ?? r['receivable_amount'],
  });
}

ZxOrderManageItem _mapSaleReturnRow(Map<String, dynamic> r) {
  return ZxOrderManageItem(
    billType: 'sale_return',
    billNo: _str(r['return_no'] ?? r['returnNo']),
    partyName: _str(r['customer_name'] ?? r['customerName']),
    amount: _num(r['refund_amount'] ?? r['refundAmount']),
    status: _str(r['return_status'] ?? r['returnStatus']),
    createdAt: _str(r['created_at'] ?? r['createdAt']),
  );
}

ZxOrderManageItem _mapReceiptRow(Map<String, dynamic> r) {
  return ZxOrderManageItem(
    billType: 'sale_receipt',
    billNo: _str(r['receiptNo'] ?? r['receipt_no']),
    partyName: _str(r['customerName'] ?? r['customer_name']),
    amount: _num(r['amount']),
    status: _str(r['status']),
    createdAt: _str(r['createdAt'] ?? r['created_at']),
  );
}

ZxOrderManageItem _mapPurchaseReturnRow(Map<String, dynamic> r) {
  return ZxOrderManageItem(
    billType: 'purchase_return',
    billNo: _str(r['return_no'] ?? r['returnNo']),
    partyName: _str(r['supplier_name'] ?? r['supplierName']),
    amount: _num(r['total_amount'] ?? r['totalAmount']),
    status: _str(r['return_status'] ?? r['returnStatus']),
    createdAt: _str(r['created_at'] ?? r['createdAt']),
  );
}

ZxOrderManageItem _mapPaymentRow(Map<String, dynamic> r) {
  return ZxOrderManageItem(
    billType: 'purchase_payment',
    billNo: _str(r['paymentNo'] ?? r['payment_no']),
    partyName: _str(r['supplierName'] ?? r['supplier_name']),
    amount: _num(r['amount']),
    status: _str(r['status']),
    createdAt: _str(r['createdAt'] ?? r['created_at']),
  );
}

/// 即时零售平台单 → 列表统一条目。
///
/// 管理端 `/api/admin/instant-retail/orders` 返回 `t_retail_order` 行：
/// `orderNo / receiverName / totalAmount / orderStatus / platform / createdAt`。
/// 与 H5 相同做 snake_case / 兼容字段兜底，状态取真实 `orderStatus`。
ZxOrderManageItem _mapInstantRow(Map<String, dynamic> r) {
  final platform = _str(r['platform']).toLowerCase();
  return ZxOrderManageItem(
    billType: 'instant',
    billNo: _str(r['orderNo'] ?? r['order_no'] ?? r['platformOrderId']),
    partyName: _str(r['customerName'] ??
        r['customer_name'] ??
        r['receiverName'] ??
        r['receiver_name'] ??
        r['userName'] ??
        r['user_name']),
    amount: _num(r['totalAmount'] ?? r['total_amount'] ?? r['payAmount']),
    status: _str(r['status'] ?? r['orderStatus'] ?? r['order_status']),
    createdAt: _str(r['createdAt'] ?? r['created_at'] ?? r['createTime']),
    platform: platform,
  );
}

/// 收付款单核销/冲销关联的源单。
class ZxOrderDocWriteoff {
  final String no;
  final double amount;

  const ZxOrderDocWriteoff({required this.no, required this.amount});
}

/// 只读单据详情（统一承接 H5 `create-sale.vue` 各单据详情接口的真实返回）。
class ZxOrderDocDetail {
  final String docKey;
  final String billNo;
  final String customerName;
  final String supplierName;

  /// 详情响应里的真实往来单位 id（销售单详情含 customerId、采购订单详情含 supplierId）。
  final int customerId;
  final int supplierId;
  final String storeName;
  final String deliveryMethod;
  final String orderDate;
  final String deliveryDate;
  final String remark;
  final String returnReason;
  final String sourceBillNo;
  final String paymentMethod;
  final String status;
  final bool confirmed;
  final double amount;
  final double deposit;
  final bool taxIncluded;
  final double taxRate;
  final List<ZxLineItem> items;
  final List<ZxOrderDocWriteoff> writeoffs;

  /// 已完成阶段（供只读流转条展示）；为空时沿用页面既有状态。
  final int? flowStage;

  /// 销售单统一履约状态（`/api/store/sale-bills/:billNo/fulfillment` 真实返回）。
  final String fulfillmentStatus;
  final String businessStatus;
  final String collectionStatus;
  final String deliveryPersonName;
  final double receivableAmount;
  final double unreceivedAmount;

  /// 采购订单入库进度（FULL/PARTIAL；详情接口不直接返回时按明细 inStockedQty 推导）。
  final String warehouseStatus;

  /// 采购订单付款进度（元）。
  final double paidAmount;
  final double unpaidAmount;

  const ZxOrderDocDetail({
    required this.docKey,
    required this.billNo,
    this.customerName = '',
    this.supplierName = '',
    this.customerId = 0,
    this.supplierId = 0,
    this.storeName = '',
    this.deliveryMethod = '',
    this.orderDate = '',
    this.deliveryDate = '',
    this.remark = '',
    this.returnReason = '',
    this.sourceBillNo = '',
    this.paymentMethod = '',
    this.status = '',
    this.confirmed = false,
    this.amount = 0,
    this.deposit = 0,
    this.taxIncluded = false,
    this.taxRate = 0,
    this.items = const <ZxLineItem>[],
    this.writeoffs = const <ZxOrderDocWriteoff>[],
    this.flowStage,
    this.fulfillmentStatus = '',
    this.businessStatus = '',
    this.collectionStatus = '',
    this.deliveryPersonName = '',
    this.receivableAmount = 0,
    this.unreceivedAmount = 0,
    this.warehouseStatus = '',
    this.paidAmount = 0,
    this.unpaidAmount = 0,
  });
}

// ── 明细行映射（对齐 H5 `normalizeDetailItem` / `parseDetailUnits`）──

List<ZxUnit> _parseUnits(dynamic raw) {
  if (raw is String) {
    return const <ZxUnit>[];
  }
  if (raw is! List) return const <ZxUnit>[];
  final out = <ZxUnit>[];
  for (final e in raw) {
    if (e is! Map) continue;
    final m = Map<String, dynamic>.from(e);
    final name = _str(m['name'] ?? m['unitName'] ?? m['unit_name']).trim();
    if (name.isEmpty) continue;
    final factor =
        _num(m['baseFactor'] ?? m['base_factor'] ?? m['factor'] ?? m['ratio']);
    out.add(ZxUnit(
      name: name,
      baseFactor: factor > 0 ? factor : 1,
      isBase: _bool(m['isBase'] ?? m['is_base']),
      isMain: _bool(m['isMain'] ?? m['is_main']),
    ));
  }
  return out;
}

List<String> _parseTraceCodes(dynamic raw) {
  if (raw is List) {
    return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
  }
  if (raw is String && raw.trim().isNotEmpty) {
    final t = raw.trim();
    if (t.startsWith('[')) {
      try {
        final decoded = jsonDecode(t);
        if (decoded is List) {
          return decoded
              .map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .toList();
        }
      } catch (_) {}
    }
    return t
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }
  return const <String>[];
}

ZxLineItem _mapLineItem(Map<String, dynamic> it) {
  final skuName = _str(it['skuName'] ?? it['sku_name']);
  final productName = _str(it['productName'] ?? it['product_name']);
  final skuId =
      _str(it['skuId'] ?? it['sku_id'] ?? it['productId'] ?? it['product_id']);
  final unitPrice = _num(it['unitPrice'] ?? it['unit_price'] ?? it['price']);
  final baseQty = _num(it['baseQty'] ??
      it['base_qty'] ??
      it['totalBottleQty'] ??
      it['total_bottle_qty'] ??
      it['bottleQty'] ??
      it['bottle_qty'] ??
      it['quantity'] ??
      it['qty']);
  final subtotal = _num(it['subtotalAmount'] ??
      it['subtotal_amount'] ??
      it['subtotal'] ??
      it['totalAmount'] ??
      it['total_amount'] ??
      it['total'] ??
      (unitPrice * baseQty));
  final inputQtyRaw = it['inputQty'] ?? it['input_qty'];
  final inputQty = inputQtyRaw != null && inputQtyRaw != ''
      ? _num(inputQtyRaw)
      : (unitPrice > 0 && subtotal > 0
          ? _roundQty(subtotal / unitPrice)
          : baseQty);
  final inputUnit =
      _str(it['inputUnit'] ?? it['input_unit'] ?? it['unit'] ?? '');
  final mainUnit = _str(it['mainUnit'] ?? it['main_unit'] ?? it['unit'] ?? '');
  final traceCodes = _parseTraceCodes(it['traceCodes'] ?? it['trace_codes']);
  final units = _parseUnits(it['units'] ?? it['unitChain'] ?? it['unit_chain']);
  final factorRaw = it['factorSnapshot'] ?? it['factor_snapshot'];
  final mainFactorRaw = it['mainFactor'] ?? it['main_factor'];
  final factor =
      factorRaw != null ? _num(factorRaw) : (mainUnit == inputUnit ? 1.0 : 0.0);
  final mainFactor = mainFactorRaw != null ? _num(mainFactorRaw) : 0.0;
  final hasTrace = it['traceEnabled'] ?? it['trace_enabled'];
  final traceRequired = _bool(it['traceRequired'] ?? it['trace_required']);
  return ZxLineItem(
    id: '',
    backendId: _positiveIntOrNull(it['id'] ?? it['itemId'] ?? it['item_id']),
    skuId: skuId,
    skuName: skuName,
    productName: productName.isNotEmpty ? productName : skuName,
    spec: _str(it['skuSpec'] ?? it['sku_spec'] ?? it['spec']),
    barcode: _str(it['barcode']),
    inputUnit: inputUnit,
    inputQty: inputQty > 0 ? inputQty : baseQty,
    unitPrice: unitPrice,
    mainUnit: mainUnit,
    units: units,
    isGift: unitPrice == 0,
    priceType: 'RETAIL',
    traceEnabled: traceRequired ||
        (hasTrace == null ? traceCodes.isNotEmpty : _bool(hasTrace)),
    traceCodes: traceCodes,
    shelfLifeOn: _bool(it['shelfLifeOn'] ?? it['shelf_life_on']),
    batchOn: _bool(it['batchOn'] ?? it['batch_on']),
    expiryDate: _dateOnly(it['expiryDate'] ?? it['expiry_date']),
    baseUnit: mainUnit,
    inputFactor: factor > 0 ? factor : 1.0,
    baseQty: baseQty,
    mainFactor: mainFactor > 0 ? mainFactor : 1.0,
    amount: subtotal,
  );
}

List<ZxLineItem> _mapLineItems(dynamic raw) {
  if (raw is! List) return const <ZxLineItem>[];
  final out = <ZxLineItem>[];
  for (final e in raw) {
    if (e is Map) out.add(_mapLineItem(Map<String, dynamic>.from(e)));
  }
  return out;
}

/// 供销售履约明细复用同一套明细映射（含 `trace_required` / 明细 id）。
List<ZxLineItem> mapZxOrderLineItems(dynamic raw) => _mapLineItems(raw);

List<ZxOrderDocWriteoff> _mapWriteoffs(dynamic raw) {
  if (raw is! List) return const <ZxOrderDocWriteoff>[];
  final out = <ZxOrderDocWriteoff>[];
  for (final e in raw) {
    if (e is Map) {
      final m = Map<String, dynamic>.from(e);
      out.add(ZxOrderDocWriteoff(
        no: _str(m['sourceNo'] ?? m['source_no']),
        amount: _num(m['writeoffAmount'] ?? m['writeoff_amount']),
      ));
    }
  }
  return out;
}

int _saleTicketFlowStage(String businessStatus, String collectionStatus) {
  final biz = businessStatus.toUpperCase();
  final coll = collectionStatus.toUpperCase();
  if (coll == 'PAID' || biz == 'COMPLETED' || biz == 'PAID') return 4;
  if (coll == 'PARTIAL' || coll == 'OVERDUE' || coll == 'SHARED') return 3;
  return 1;
}

int _purchaseOrderFlowStage(String status) {
  final s = status.toUpperCase();
  if (s == 'COMPLETED' || s == 'PAID') return 4;
  if (s == 'DRAFT' || s == 'CANCELLED' || s == 'VOIDED') return 0;
  if (s == 'PARTIAL') return 3;
  if (s == 'APPROVED' || s == 'CONFIRMED' || s == 'ACCEPTED') return 2;
  if (s == 'PENDING') return 1;
  return 1;
}

/// 真实订单后端 API 适配层（订单管理列表多来源 + 各单据只读详情）。
///
/// 端点与 H5 `api/modules/orders.ts`、`instant-retail.ts`、`returns.ts`、
/// `receipts.ts`、`finance.ts`、`purchase.ts` 同源，全部经 [ZxApiClient]
/// 统一鉴权、超时、错误码与 401 识别。
class ZxOrderApi {
  ZxOrderApi({required ZxApiClient client}) : _client = client;

  final ZxApiClient _client;

  ZxApiClient get client => _client;

  // ── 订单管理列表 ──

  /// 对齐 H5 `orders.vue` 的 `loadPage(pageNo)`。
  ///
  /// [category] 为 `store` / `instant` / `purchase`；
  /// [billType] 为单据类型子标签；[platform] 为即时零售平台；
  /// [page] 从 1 开始，[pageSize] 默认 20。
  Future<List<ZxOrderManageItem>> fetchOrderList({
    required String category,
    String billType = '',
    String platform = '',
    String keyword = '',
    int page = 1,
    int pageSize = 20,
  }) async {
    if (category == 'instant') {
      final res = await _client
          .request('GET', '/api/admin/instant-retail/orders', query: {
        'page': '$page',
        'pageSize': '$pageSize',
        if (platform.isNotEmpty) 'platform': platform,
      });
      return _records(res.data)
          .whereType<Map>()
          .map((e) => _mapInstantRow(Map<String, dynamic>.from(e)))
          .toList();
    }
    if (billType.isNotEmpty) {
      return _enrichOrderFlow(
        await _fetchTypePage(billType, page, pageSize, keyword),
        category: category,
        billType: billType,
      );
    }
    // 全部（未选类型）：统一单据历史 + 当前分类下退货/收付款单合并，按时间倒序。
    final mainRes =
        await _client.request('GET', '/api/admin/bills/history', query: {
      if (keyword.isNotEmpty) 'keyword': keyword,
      'page': '$page',
      'pageSize': '$pageSize',
    });
    var main = _records(mainRes.data)
        .whereType<Map>()
        .map((e) => _mapHistoryRow(Map<String, dynamic>.from(e)))
        .toList();
    if (page > 1) return main;

    // 统一历史里的销售单不含 customerType，用门店销售单接口按单号补齐。
    if (main.any((i) => i.billType == 'sale_bill')) {
      try {
        final sbRes =
            await _client.request('GET', '/api/store/sale-bills', query: {
          'page': '1',
          'pageSize': '100',
          if (keyword.isNotEmpty) 'keyword': keyword,
        });
        final ctMap = <String, String>{};
        for (final raw in _records(sbRes.data).whereType<Map>()) {
          final m = Map<String, dynamic>.from(raw);
          final no = _str(m['billNo'] ?? m['bill_no']);
          final ct = _str(m['customerType'] ?? m['customer_type']);
          if (no.isNotEmpty && ct.isNotEmpty) ctMap[no] = ct;
        }
        main = [
          for (final item in main)
            item.billType == 'sale_bill' && (item.customerType ?? '').isEmpty
                ? item.copyWith(customerType: ctMap[item.billNo])
                : item,
        ];
      } catch (_) {
        // 补齐失败时按列默认 RETAIL 展示门店零售（与 H5 一致）。
      }
    }

    final extraTypes = category == 'purchase'
        ? const <String>['purchase_return', 'purchase_payment']
        : const <String>['sale_return', 'sale_receipt'];
    final extraRows = <ZxOrderManageItem>[];
    for (final type in extraTypes) {
      extraRows.addAll(await _fetchTypePage(type, 1, pageSize, ''));
    }
    final merged = <ZxOrderManageItem>[...main, ...extraRows]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return _enrichOrderFlow(merged, category: category);
  }

  /// 订单卡片真实进度补齐（优先使用真实接口，不伪造阶段）：
  /// - 销售单：`GET /api/store/sale-bills/fulfillment/queue` 返回同一租户纳入履约的单据真实状态；
  /// - 采购单：详情接口不含 warehouseStatus 字段时按真实明细 inStockedQty 推导 FULL/PARTIAL。
  Future<List<ZxOrderManageItem>> _enrichOrderFlow(
    List<ZxOrderManageItem> items, {
    required String category,
    String billType = '',
  }) async {
    if (items.isEmpty) return items;
    final out = List<ZxOrderManageItem>.of(items);
    if (category != 'purchase' &&
        out.any(
            (i) => i.billType == 'sale_bill' && i.fulfillmentStatus.isEmpty)) {
      final saleFlow = await _fetchSaleFulfillmentMap();
      if (saleFlow.isNotEmpty) {
        for (var i = 0; i < out.length; i++) {
          final it = out[i];
          if (it.billType != 'sale_bill' || it.fulfillmentStatus.isNotEmpty) {
            continue;
          }
          final f = saleFlow[it.billNo] ?? '';
          if (f.isNotEmpty) out[i] = it.copyWith(fulfillmentStatus: f);
        }
      }
    }
    final purchaseNos =
        (category == 'purchase' || billType.startsWith('purchase'))
            ? out
                .where((i) =>
                    i.billType == 'purchase_order' &&
                    i.warehouseStatus.isEmpty &&
                    i.status.toUpperCase() == 'APPROVED')
                .map((i) => i.billNo)
                .take(20)
                .toList()
            : const <String>[];
    if (purchaseNos.isNotEmpty) {
      final entries = await Future.wait(purchaseNos.map((no) async {
        try {
          final detail = await fetchOrderDetail('pur_order', no);
          return MapEntry<String, String>(no, detail.warehouseStatus);
        } on ZxApiException catch (e) {
          if (e.isUnauthorized) rethrow;
          return MapEntry<String, String>(no, '');
        } catch (_) {
          return MapEntry<String, String>(no, '');
        }
      }));
      final whMap = <String, String>{
        for (final e in entries)
          if (e.value.isNotEmpty) e.key: e.value,
      };
      if (whMap.isNotEmpty) {
        for (var i = 0; i < out.length; i++) {
          final it = out[i];
          if (it.billType != 'purchase_order' ||
              it.warehouseStatus.isNotEmpty) {
            continue;
          }
          final w = whMap[it.billNo] ?? '';
          if (w.isNotEmpty) out[i] = it.copyWith(warehouseStatus: w);
        }
      }
    }
    return out;
  }

  Future<Map<String, String>> _fetchSaleFulfillmentMap() async {
    try {
      final res = await _client.request(
        'GET',
        '/api/store/sale-bills/fulfillment/queue',
        query: const <String, String>{'page': '1', 'pageSize': '100'},
      );
      final map = <String, String>{};
      for (final raw in _records(res.data).whereType<Map>()) {
        final m = Map<String, dynamic>.from(raw);
        final no = _str(m['billNo'] ?? m['bill_no']);
        final f = _str(m['fulfillmentStatus'] ?? m['fulfillment_status']);
        if (no.isNotEmpty && f.isNotEmpty) map[no] = f;
      }
      return map;
    } on ZxApiException catch (e) {
      if (e.isUnauthorized) rethrow;
      return const <String, String>{};
    } catch (_) {
      return const <String, String>{};
    }
  }

  Future<List<ZxOrderManageItem>> _fetchTypePage(
    String type,
    int page,
    int pageSize,
    String keyword,
  ) async {
    final p = '$page';
    final ps = '$pageSize';
    switch (type) {
      case 'sale_return':
        final res =
            await _client.request('GET', '/api/store/sale-returns', query: {
          'page': p,
          'pageSize': ps,
        });
        return _records(res.data)
            .whereType<Map>()
            .map((e) => _mapSaleReturnRow(Map<String, dynamic>.from(e)))
            .toList();
      case 'sale_receipt':
        final res = await _client.request('GET', '/api/admin/receipts', query: {
          'page': p,
          'pageSize': ps,
        });
        return _records(res.data)
            .whereType<Map>()
            .map((e) => _mapReceiptRow(Map<String, dynamic>.from(e)))
            .toList();
      case 'sale_bill':
        final res =
            await _client.request('GET', '/api/store/sale-bills', query: {
          'page': p,
          'pageSize': ps,
          if (keyword.isNotEmpty) 'keyword': keyword,
        });
        return _records(res.data)
            .whereType<Map>()
            .map((e) => _mapStoreSaleBillRow(Map<String, dynamic>.from(e)))
            .toList();
      case 'purchase_return':
        final res =
            await _client.request('GET', '/api/admin/purchase-returns', query: {
          'page': p,
          'pageSize': ps,
        });
        return _records(res.data)
            .whereType<Map>()
            .map((e) => _mapPurchaseReturnRow(Map<String, dynamic>.from(e)))
            .toList();
      case 'purchase_payment':
        final res =
            await _client.request('GET', '/api/admin/payments-new', query: {
          'page': p,
          'pageSize': ps,
        });
        return _records(res.data)
            .whereType<Map>()
            .map((e) => _mapPaymentRow(Map<String, dynamic>.from(e)))
            .toList();
      default:
        // 主单据（销售单/采购单/等）走统一单据历史。
        final res =
            await _client.request('GET', '/api/admin/bills/history', query: {
          if (keyword.isNotEmpty) 'keyword': keyword,
          'billType': type,
          'page': p,
          'pageSize': ps,
        });
        return _records(res.data)
            .whereType<Map>()
            .map((e) => _mapHistoryRow(Map<String, dynamic>.from(e)))
            .toList();
    }
  }

  // ── 只读详情 ──

  /// 按单据类型与真实单号读取详情；端点与 H5 `loadDocumentDetail` 同源。
  Future<ZxOrderDocDetail> fetchOrderDetail(
      String docKey, String billNo) async {
    final no = billNo.trim();
    if (no.isEmpty) {
      throw const ZxApiException(
        kind: ZxApiErrorKind.business,
        code: 'EMPTY_BILL_NO',
        message: '缺少单据编号',
      );
    }
    final encoded = Uri.encodeComponent(no);
    late final ZxApiResponse res;
    switch (docKey) {
      case 'sale_ticket':
        res = await _client.request('GET', '/api/store/sale-bills/$encoded');
        break;
      case 'sale_order':
        res = await _client.request('GET', '/api/admin/orders/$encoded');
        break;
      case 'sale_return':
        res = await _client.request('GET', '/api/store/sale-returns/$encoded');
        break;
      case 'sale_receipt':
        res = await _client.request('GET', '/api/admin/receipts/$encoded');
        break;
      case 'pur_order':
        res =
            await _client.request('GET', '/api/admin/purchase-orders/$encoded');
        break;
      case 'pur_return':
        res = await _client.request(
            'GET', '/api/admin/purchase-returns/$encoded');
        break;
      case 'pur_payment':
        res = await _client.request('GET', '/api/admin/payments-new/$encoded');
        break;
      case 'pur_inbound':
        res = await _client.request(
            'GET', '/api/admin/purchase-in-stocks/$encoded');
        break;
      default:
        throw ZxApiException(
          kind: ZxApiErrorKind.business,
          code: 'UNSUPPORTED_DOC_TYPE',
          message: '暂不支持该单据类型的详情',
        );
    }
    final data = _asMap(res.data);
    if (data.isEmpty) {
      throw ZxApiException(
        kind: ZxApiErrorKind.business,
        code: '404',
        message: '单据不存在或已失效',
        httpStatus: 404,
      );
    }
    switch (docKey) {
      case 'sale_ticket':
        return _mapSaleBillDetail(data, no);
      case 'sale_order':
        return _mapSaleOrderDetail(data, no);
      case 'sale_return':
        return _mapSaleReturnDetail(data, no);
      case 'sale_receipt':
        return _mapReceiptDetail(data, no);
      case 'pur_order':
        return _mapPurchaseOrderDetail(data, no);
      case 'pur_return':
        return _mapPurchaseReturnDetail(data, no);
      case 'pur_payment':
        return _mapPaymentDetail(data, no);
      case 'pur_inbound':
        return _mapPurchaseInboundDetail(data, no);
    }
    throw const ZxApiException(
      kind: ZxApiErrorKind.business,
      code: 'UNSUPPORTED_DOC_TYPE',
      message: '暂不支持该单据类型的详情',
    );
  }

  ZxOrderDocDetail _mapSaleOrderDetail(
      Map<String, dynamic> d, String fallbackNo) {
    final status = _str(d['orderStatus'] ?? d['order_status'] ?? d['status']);
    final upper = status.toUpperCase();
    return ZxOrderDocDetail(
      docKey: 'sale_order',
      billNo: _str(d['orderNo'] ?? d['order_no'] ?? fallbackNo),
      customerId: _num(d['customerId'] ?? d['customer_id']).toInt(),
      customerName: _str(d['customerName'] ??
          d['customer_name'] ??
          d['receiverName'] ??
          d['receiver_name']),
      orderDate:
          _dateOnly(d['createdAt'] ?? d['created_at'] ?? d['createTime']),
      remark: _str(d['remark']),
      status: status,
      confirmed:
          upper == 'APPROVED' || upper == 'CONFIRMED' || upper == 'COMPLETED',
      amount: _num(d['payableAmount'] ??
          d['payable_amount'] ??
          d['totalAmount'] ??
          d['total_amount']),
      items: _mapLineItems(d['items']),
    );
  }

  ZxOrderDocDetail _mapSaleBillDetail(
      Map<String, dynamic> d, String fallbackNo) {
    final biz = _str(d['businessStatus'] ?? d['business_status']);
    final coll = _str(d['collectionStatus'] ?? d['collection_status']);
    final fulfill = _str(d['fulfillmentStatus'] ?? d['fulfillment_status']);
    final upperBiz = biz.toUpperCase();
    final upperColl = coll.toUpperCase();
    final displayStatus = _pickDisplayStatus(d, 'sale_bill');
    return ZxOrderDocDetail(
      docKey: 'sale_ticket',
      billNo: _str(d['billNo'] ?? d['bill_no'] ?? fallbackNo),
      customerId: _num(d['customerId'] ?? d['customer_id']).toInt(),
      customerName: _str(d['customerName'] ?? d['customer_name']),
      storeName: _str(d['storeName'] ?? d['store_name']),
      orderDate: _dateOnly(d['createdAt'] ?? d['created_at']),
      remark: _str(d['remark']),
      status: displayStatus,
      confirmed:
          upperBiz == 'COMPLETED' || upperBiz == 'PAID' || upperColl == 'PAID',
      amount: _num(d['receivableAmount'] ?? d['receivable_amount']),
      items: _mapLineItems(d['items']),
      flowStage: fulfill.isNotEmpty ? null : _saleTicketFlowStage(biz, coll),
      fulfillmentStatus: fulfill,
      businessStatus: biz,
      collectionStatus: coll,
      deliveryPersonName:
          _str(d['deliveryPersonName'] ?? d['delivery_person_name']),
      receivableAmount: _num(d['receivableAmount'] ?? d['receivable_amount']),
      unreceivedAmount: _num(d['unreceivedAmount'] ?? d['unreceived_amount']),
    );
  }

  ZxOrderDocDetail _mapSaleReturnDetail(
      Map<String, dynamic> d, String fallbackNo) {
    return ZxOrderDocDetail(
      docKey: 'sale_return',
      billNo: _str(d['return_no'] ?? d['returnNo'] ?? fallbackNo),
      customerId: _num(d['customerId'] ?? d['customer_id']).toInt(),
      customerName: _str(d['customer_name'] ?? d['customerName']),
      orderDate: _dateOnly(d['created_at'] ?? d['createdAt']),
      remark: _str(d['remark']),
      returnReason: _str(d['reason'] ?? d['return_reason']),
      sourceBillNo: _str(d['source_bill_no'] ?? d['sourceBillNo']),
      status: _str(d['return_status'] ?? d['returnStatus']),
      amount: _num(d['refund_amount'] ?? d['refundAmount']),
      items: _mapLineItems(d['items']),
    );
  }

  ZxOrderDocDetail _mapReceiptDetail(
      Map<String, dynamic> d, String fallbackNo) {
    return ZxOrderDocDetail(
      docKey: 'sale_receipt',
      billNo: _str(d['receiptNo'] ?? d['receipt_no'] ?? fallbackNo),
      customerId: _num(d['customerId'] ?? d['customer_id']).toInt(),
      customerName: _str(d['customerName'] ?? d['customer_name']),
      storeName: _str(d['storeName'] ?? d['store_name']),
      orderDate: _dateOnly(d['receivedDate'] ??
          d['received_date'] ??
          d['createdAt'] ??
          d['created_at']),
      remark: _str(d['remark']),
      paymentMethod: _str(d['paymentMethod'] ?? d['payment_method']),
      status: _str(d['status']),
      amount: _num(d['amount']),
      writeoffs: _mapWriteoffs(d['writeoffs']),
    );
  }

  ZxOrderDocDetail _mapPurchaseOrderDetail(
      Map<String, dynamic> d, String fallbackNo) {
    final status = _str(d['orderStatus'] ?? d['status']);
    final upper = status.toUpperCase();
    final taxAmount = _num(d['taxAmount'] ?? d['tax_amount']);
    final rawItems =
        d['items'] is List ? d['items'] as List : const <dynamic>[];
    final warehouseStatus = derivePurchaseWarehouseStatus(
      rawItems,
      explicit: _str(d['warehouseStatus'] ?? d['warehouse_status']),
    );
    return ZxOrderDocDetail(
      docKey: 'pur_order',
      billNo: _str(d['orderNo'] ?? d['order_no'] ?? fallbackNo),
      supplierId: _num(d['supplierId'] ?? d['supplier_id']).toInt(),
      supplierName: _str(d['supplierName'] ?? d['supplier_name']),
      storeName: _str(d['storeName'] ?? d['store_name']),
      orderDate: _dateOnly(d['createdDate'] ??
          d['created_date'] ??
          d['createdAt'] ??
          d['created_at']),
      deliveryDate: _dateOnly(d['expectedDate'] ?? d['expected_date']),
      remark: _str(d['remark']),
      status: status,
      confirmed:
          upper == 'APPROVED' || upper == 'COMPLETED' || upper == 'CONFIRMED',
      amount: _num(d['payableAmount'] ?? d['payable_amount']),
      taxIncluded: taxAmount > 0,
      items: _mapLineItems(d['items']),
      flowStage: _purchaseOrderFlowStage(status),
      warehouseStatus: warehouseStatus,
      paidAmount: _num(d['paidAmount'] ?? d['paid_amount']),
      unpaidAmount: _num(d['unpaidAmount'] ?? d['unpaid_amount']),
    );
  }

  ZxOrderDocDetail _mapPurchaseReturnDetail(
      Map<String, dynamic> d, String fallbackNo) {
    final taxAmount = _num(d['tax_amount'] ?? d['taxAmount']);
    return ZxOrderDocDetail(
      docKey: 'pur_return',
      billNo: _str(d['return_no'] ?? d['returnNo'] ?? fallbackNo),
      supplierId: _num(d['supplierId'] ?? d['supplier_id']).toInt(),
      supplierName: _str(d['supplier_name'] ?? d['supplierName']),
      storeName: _str(d['store_name'] ?? d['storeName']),
      orderDate: _dateOnly(d['created_at'] ?? d['createdAt']),
      remark: _str(d['remark']),
      returnReason: _str(d['reason']),
      sourceBillNo: _str(d['order_no'] ?? d['stock_no']),
      status: _str(d['return_status'] ?? d['returnStatus']),
      amount: _num(d['total_amount'] ?? d['refund_amount'] ?? d['totalAmount']),
      taxIncluded: taxAmount > 0,
      items: _mapLineItems(d['items']),
    );
  }

  ZxOrderDocDetail _mapPaymentDetail(
      Map<String, dynamic> d, String fallbackNo) {
    return ZxOrderDocDetail(
      docKey: 'pur_payment',
      billNo: _str(d['paymentNo'] ?? d['payment_no'] ?? fallbackNo),
      supplierId: _num(d['supplierId'] ?? d['supplier_id']).toInt(),
      supplierName: _str(d['supplierName'] ?? d['supplier_name']),
      storeName: _str(d['storeName'] ?? d['store_name']),
      orderDate: _dateOnly(
          d['paidDate'] ?? d['paid_date'] ?? d['createdAt'] ?? d['created_at']),
      remark: _str(d['remark']),
      paymentMethod: _str(d['paymentMethod'] ?? d['payment_method']),
      status: _str(d['status']),
      amount: _num(d['amount']),
      writeoffs: _mapWriteoffs(d['writeoffs']),
    );
  }

  ZxOrderDocDetail _mapPurchaseInboundDetail(
      Map<String, dynamic> d, String fallbackNo) {
    final taxAmount = _num(d['taxAmount'] ?? d['tax_amount']);
    return ZxOrderDocDetail(
      docKey: 'pur_inbound',
      billNo:
          _str(d['inStockNo'] ?? d['stockNo'] ?? d['stock_no'] ?? fallbackNo),
      supplierId: _num(d['supplierId'] ?? d['supplier_id']).toInt(),
      supplierName: _str(d['supplierName'] ?? d['supplier_name']),
      storeName: _str(d['storeName'] ?? d['store_name']),
      orderDate: _dateOnly(d['inStockDate'] ??
          d['stockDate'] ??
          d['createdAt'] ??
          d['created_at']),
      remark: _str(d['remark']),
      sourceBillNo: _str(d['orderNo'] ??
          d['order_no'] ??
          d['purchaseOrderNo'] ??
          d['purchase_order_no']),
      status: _str(d['status']),
      amount: _num(d['totalAmount'] ?? d['total_amount']),
      taxIncluded: taxAmount > 0,
      items: _mapLineItems(d['items']),
    );
  }
}
