import 'dart:convert';

import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_order_api.dart';
import 'package:zxform_engine/src/form/order_manage_data.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/foundation/platform_ports.dart';

import 'zx_test_support.dart';

/// 以既有示例单据仓库为种子、按真实后端契约返回 JSON 的订单内存后端。
///
/// 仅用于测试：让订单管理与各单据详情在 `ZxApiClient → ZxOrderApi → HTTP`
/// 全链路上运行；响应字段、分页、排序、筛选与后端服务/控制器同源。
/// - `/api/admin/bills/history`：销售单（business_status=CREATED 的收款态）+
///   采购单（排除 DRAFT/CANCELLED/VOIDED）聚合，按 createdAt 倒序；
/// - `/api/store/sale-bills`：门店销售单（含 customerType / businessStatus / collectionStatus）；
/// - 退货、收付款各自独立端点；即时零售 `t_retail_order` 形态。
class ZxOrderFixtureSender implements ZxHttpSender {
  ZxOrderFixtureSender({this.overrides});

  /// 按 `METHOD path` 注入异常/自定义响应（如 401/403/5xx/超时）。
  final Map<String,
          Future<ZxHttpExchangeResponse> Function(ZxHttpExchangeRequest)>?
      overrides;

  final List<String> seen = <String>[];
  final List<ZxHttpExchangeRequest> requests = <ZxHttpExchangeRequest>[];
  final Map<String, Map<String, dynamic>> saleFulfillment =
      <String, Map<String, dynamic>>{};
  final Map<String, Map<String, dynamic>> purchaseOrderState =
      <String, Map<String, dynamic>>{};
  Future<void> Function(ZxHttpExchangeRequest)? onRequest;

  @override
  Future<ZxHttpExchangeResponse> send(ZxHttpExchangeRequest request) async {
    requests.add(request);
    seen.add(
        '${request.method} ${request.uri.path}${request.uri.hasQuery ? '?${request.uri.query}' : ''}');
    await onRequest?.call(request);
    final key = '${request.method} ${request.uri.path}';
    final custom = overrides?[key];
    if (custom != null) return custom(request);
    return respond(request);
  }

  /// 默认分发（供 override 在特定调用后回退到正常响应）。
  Future<ZxHttpExchangeResponse> respond(ZxHttpExchangeRequest request) async {
    final path = request.uri.path;
    final method = request.method;
    final q = request.uri.queryParameters;

    if (method == 'GET' && path == '/api/admin/bills/history') {
      return envelopeResponse(200, data: _historyPage(q));
    }
    if (method == 'GET' && path == '/api/store/sale-bills') {
      return envelopeResponse(200, data: _page(_saleBillRecords(q), q));
    }
    if (method == 'GET' && path == '/api/store/sale-bills/fulfillment/queue') {
      final records = <Map<String, dynamic>>[
        for (final e in saleFulfillment.entries)
          <String, dynamic>{
            'billNo': e.key,
            ...e.value,
          },
      ];
      return envelopeResponse(
        200,
        data: <String, dynamic>{
          'total': records.length,
          'page': 1,
          'pageSize': 100,
          'records': records,
        },
      );
    }
    if (method == 'GET' && path.startsWith('/api/store/sale-bills/')) {
      final no =
          Uri.decodeComponent(path.substring('/api/store/sale-bills/'.length));
      if (no.endsWith('/fulfillment')) {
        final billNo = no.substring(0, no.length - '/fulfillment'.length);
        final state = saleFulfillment[billNo];
        if (state == null) {
          return envelopeResponse(404, code: '404', msg: '未纳入履约流程');
        }
        final items = state['items'] is List
            ? List<dynamic>.from(state['items'] as List)
            : const <dynamic>[];
        final bill = Map<String, dynamic>.from(state)..remove('items');
        return envelopeResponse(200, data: <String, dynamic>{
          'bill': <String, dynamic>{...bill, 'billNo': billNo},
          'items': items,
          'events': <dynamic>[],
        });
      }
      final d = _saleBillDetail(no);
      return d == null
          ? envelopeResponse(404, code: '404', msg: '销售单不存在')
          : envelopeResponse(200, data: d);
    }
    if (method == 'POST' && path.startsWith('/api/store/sale-bills/')) {
      final tail = path.substring('/api/store/sale-bills/'.length);
      final parts = tail.split('/');
      if (parts.length == 2 && parts[1] == 'offline-payment') {
        final billNo = Uri.decodeComponent(parts[0]);
        final state = saleFulfillment[billNo];
        if (state == null) {
          return envelopeResponse(409, code: '409', msg: '该销售单未纳入履约流程');
        }
        state['fulfillmentStatus'] = 'COMPLETED';
        state['collectionStatus'] = 'PAID';
        return envelopeResponse(200,
            data: <String, dynamic>{...state, 'billNo': billNo});
      }
      if (parts.length == 3 && parts[1] == 'fulfillment') {
        final billNo = Uri.decodeComponent(parts[0]);
        final state = saleFulfillment[billNo];
        if (state == null) {
          return envelopeResponse(409, code: '409', msg: '该销售单未纳入履约流程');
        }
        const transitions = <String, String>{
          'receive': 'PICKING',
          'picking-complete': 'DELIVERY_PENDING',
          'assign-delivery': 'DELIVERY_ASSIGNED',
          'start-delivery': 'DELIVERING',
          'complete-delivery': 'COLLECTION_PENDING',
        };
        final next = transitions[parts[2]];
        if (next == null) {
          return envelopeResponse(404, code: '404', msg: '未知履约动作');
        }
        if (parts[2] == 'assign-delivery') {
          final rawBody = request.body;
          final body = rawBody == null || rawBody.isEmpty
              ? <String, dynamic>{}
              : (jsonDecode(rawBody) as Map<String, dynamic>);
          final personId = _intOf(body['deliveryPersonId']);
          if (personId <= 0) {
            return envelopeResponse(400, code: '400', msg: '请选择配送员');
          }
        }
        state['fulfillmentStatus'] = next;
        return envelopeResponse(200,
            data: <String, dynamic>{...state, 'billNo': billNo});
      }
    }
    if (method == 'GET' && path == '/api/admin/staff') {
      return envelopeResponse(200, data: <String, dynamic>{
        'records': <dynamic>[
          <String, dynamic>{
            'staffId': 5001,
            'realName': '配送员甲',
            'status': 1,
            'storeId': 1,
          },
        ],
        'total': 1,
      });
    }
    if (method == 'GET' && path == '/api/store/sale-returns') {
      return envelopeResponse(200, data: _page(_saleReturnRecords(q), q));
    }
    if (method == 'GET' && path.startsWith('/api/store/sale-returns/')) {
      final no = Uri.decodeComponent(
          path.substring('/api/store/sale-returns/'.length));
      final d = _saleReturnDetail(no);
      return d == null
          ? envelopeResponse(404, code: '404', msg: '退货单不存在')
          : envelopeResponse(200, data: d);
    }
    if (method == 'GET' && path == '/api/admin/receipts') {
      return envelopeResponse(200, data: _page(_receiptRecords(q), q));
    }
    if (method == 'GET' && path.startsWith('/api/admin/receipts/')) {
      final no =
          Uri.decodeComponent(path.substring('/api/admin/receipts/'.length));
      final d = _receiptDetail(no);
      return d == null
          ? envelopeResponse(404, code: '404', msg: '收款单不存在')
          : envelopeResponse(200, data: d);
    }
    if (method == 'GET' && path == '/api/admin/purchase-orders') {
      return envelopeResponse(200, data: _page(_purchaseOrderRecords(q), q));
    }
    if (method == 'GET' && path.startsWith('/api/admin/purchase-orders/')) {
      final no = Uri.decodeComponent(
          path.substring('/api/admin/purchase-orders/'.length));
      if (purchaseOrderState[no] != null) {
        final base =
            _purchaseOrderDetail(no) ?? <String, dynamic>{'orderNo': no};
        return envelopeResponse(200, data: <String, dynamic>{
          ...base,
          ...purchaseOrderState[no]!,
        });
      }
      final d = _purchaseOrderDetail(no);
      return d == null
          ? envelopeResponse(404, code: '404', msg: '采购订单不存在')
          : envelopeResponse(200, data: d);
    }
    if (method == 'POST' && path.startsWith('/api/admin/purchase-orders/')) {
      final tail = path.substring('/api/admin/purchase-orders/'.length);
      final parts = tail.split('/');
      if (parts.length == 2) {
        final no = Uri.decodeComponent(parts[0]);
        final state = purchaseOrderState.putIfAbsent(
          no,
          () => <String, dynamic>{...?_purchaseOrderDetail(no)},
        );
        if (parts[1] == 'submit') {
          state['status'] = 'PENDING';
          return envelopeResponse(200,
              data: <String, dynamic>{'purchaseNo': no});
        }
        if (parts[1] == 'approve') {
          state['status'] = 'APPROVED';
          return envelopeResponse(200,
              data: <String, dynamic>{'purchaseNo': no});
        }
        if (parts[1] == 'in-stock') {
          if (state['items'] == null) {
            final base = _purchaseOrderDetail(no);
            if (base != null && base['items'] is List) {
              state['items'] = List<dynamic>.from(base['items'] as List);
            }
          }
          final items = state['items'];
          if (items is List) {
            for (final raw in items) {
              if (raw is Map) {
                raw['inStockedQty'] = raw['totalBottleQty'] ?? 0;
              }
            }
          }
          state['warehouseStatus'] = 'FULL';
          return envelopeResponse(200,
              data: <String, dynamic>{'purchaseNo': no});
        }
      }
    }
    if (method == 'GET' && path == '/api/admin/purchase-returns') {
      // 后端该列表端点返回裸数组（`service.list` 直接返回 returns）。
      return envelopeResponse(200, data: _purchaseReturnRecords(q));
    }
    if (method == 'GET' && path.startsWith('/api/admin/purchase-returns/')) {
      final no = Uri.decodeComponent(
          path.substring('/api/admin/purchase-returns/'.length));
      final d = _purchaseReturnDetail(no);
      return d == null
          ? envelopeResponse(404, code: '404', msg: '退货单不存在')
          : envelopeResponse(200, data: d);
    }
    if (method == 'GET' && path == '/api/admin/payments-new') {
      return envelopeResponse(200, data: _page(_paymentRecords(q), q));
    }
    if (method == 'GET' && path.startsWith('/api/admin/payments-new/')) {
      final no = Uri.decodeComponent(
          path.substring('/api/admin/payments-new/'.length));
      final d = _paymentDetail(no);
      return d == null
          ? envelopeResponse(404, code: '404', msg: '付款单不存在')
          : envelopeResponse(200, data: d);
    }
    if (method == 'GET' && path == '/api/admin/instant-retail/orders') {
      return envelopeResponse(200, data: _page(_instantRecords(q), q));
    }
    if (method == 'GET' && path.startsWith('/api/admin/orders/')) {
      final no =
          Uri.decodeComponent(path.substring('/api/admin/orders/'.length));
      final d = _saleOrderDetail(no);
      return d == null
          ? envelopeResponse(404, code: '404', msg: '订单不存在')
          : envelopeResponse(200, data: d);
    }
    return envelopeResponse(404, code: '404', msg: 'fixture: 未实现的端点 $path');
  }

  static int _intOf(dynamic v, [int fallback = 0]) {
    if (v is num) return v.round();
    return int.tryParse(v?.toString() ?? '') ?? fallback;
  }

  static String _str(dynamic v) => v == null ? '' : v.toString();

  Map<String, dynamic> _page(
      List<Map<String, dynamic>> rows, Map<String, String> q) {
    final page = _intOf(q['page'], 1) < 1 ? 1 : _intOf(q['page'], 1);
    final pageSize =
        _intOf(q['pageSize'], 20) < 1 ? 20 : _intOf(q['pageSize'], 20);
    final start = (page - 1) * pageSize;
    final slice = start >= rows.length
        ? <Map<String, dynamic>>[]
        : rows.skip(start).take(pageSize).toList();
    return <String, dynamic>{
      'records': slice,
      'total': rows.length,
      'page': page,
      'pageSize': pageSize,
    };
  }

  static List<Map<String, dynamic>> _sortedDesc(
    List<Map<String, dynamic>> rows,
    String createdAtKey,
  ) {
    final out = [...rows];
    out.sort((a, b) {
      final c = _str(b[createdAtKey]).compareTo(_str(a[createdAtKey]));
      if (c != 0) return c;
      return _str(b['billNo'] ??
              b['orderNo'] ??
              b['return_no'] ??
              b['paymentNo'] ??
              '')
          .compareTo(_str(a['billNo'] ??
              a['orderNo'] ??
              a['return_no'] ??
              a['paymentNo'] ??
              ''));
    });
    return out;
  }

  // ── 销售单 ──

  static List<ZxOrderManageItem> get _demoSaleBills =>
      zxDemoOrderManageItems.where((e) => e.billType == 'sale_bill').toList();

  static String _billCollectionStatus(String status) {
    switch (status.toUpperCase()) {
      case 'COMPLETED':
        return 'PAID';
      case 'CONFIRMED':
        return 'UNPAID';
      case 'REJECTED':
      case 'DELIVERY_FAILED':
        return 'UNPAID';
      case 'VOIDED':
        return 'CLOSED';
      default:
        return status.toUpperCase();
    }
  }

  static String _billBusinessStatus(String status) {
    final s = status.toUpperCase();
    if (s == 'REJECTED' || s == 'DELIVERY_FAILED') return 'REJECTED';
    if (s == 'VOIDED') return 'VOIDED';
    return 'CREATED';
  }

  /// 对齐后端 `history-bill.service`：只聚合有效主单据（销售单业务态 CREATED、
  /// 采购单排除 DRAFT/CANCELLED），销售单列出的是收款态。
  Map<String, dynamic> _historyPage(Map<String, String> q) {
    final billType = _str(q['billType']);
    final keyword = _str(q['keyword']).toLowerCase();
    final rows = <Map<String, dynamic>>[];
    if (billType.isEmpty || billType == 'sale_bill') {
      for (final it in _demoSaleBills) {
        if (_billBusinessStatus(it.status) != 'CREATED') continue;
        rows.add(<String, dynamic>{
          'billType': 'sale_bill',
          'billNo': it.billNo,
          'partyName': it.partyName,
          'amount': it.amount,
          'status': _billCollectionStatus(it.status),
          'createdAt': it.createdAt,
        });
      }
    }
    if (billType.isEmpty || billType == 'purchase_order') {
      for (final it in _demoPurchaseOrders) {
        final s = it.status.toUpperCase();
        if (s == 'DRAFT' || s == 'CANCELLED' || s == 'VOIDED') continue;
        rows.add(<String, dynamic>{
          'billType': 'purchase_order',
          'billNo': it.billNo,
          'partyName': it.partyName,
          'amount': it.amount,
          'status': it.status,
          'createdAt': it.createdAt,
        });
      }
    }
    final filtered = rows.where((r) {
      if (keyword.isEmpty) return true;
      return _str(r['billNo']).toLowerCase().contains(keyword) ||
          _str(r['partyName']).toLowerCase().contains(keyword);
    }).toList();
    return _page(_sortedDesc(filtered, 'createdAt'), q);
  }

  static Map<String, dynamic> _saleBillRecord(ZxOrderManageItem it) {
    final s = it.status.toUpperCase();
    final amount = it.amount;
    final paid = s == 'PAID' || s == 'COMPLETED'
        ? amount
        : (s == 'PARTIAL' ? amount / 2 : 0.0);
    return <String, dynamic>{
      'billNo': it.billNo,
      'storeId': 1,
      'customerId': 1,
      'customerName': it.partyName,
      'customerType': it.customerType ?? 'RETAIL',
      'saleType': 'CASH',
      'businessStatus': _billBusinessStatus(s),
      'collectionStatus': _billCollectionStatus(s),
      'receivableAmount': amount,
      'receivedAmount': paid,
      'unreceivedAmount': amount - paid,
      'dueDate': null,
      'createdAt': it.createdAt,
    };
  }

  List<Map<String, dynamic>> _saleBillRecords(Map<String, String> q) {
    final keyword = _str(q['keyword']).toLowerCase();
    final rows = _demoSaleBills
        .where((it) {
          if (keyword.isEmpty) return true;
          return it.billNo.toLowerCase().contains(keyword) ||
              it.partyName.toLowerCase().contains(keyword);
        })
        .map(_saleBillRecord)
        .toList();
    return _sortedDesc(rows, 'createdAt');
  }

  Map<String, dynamic>? _saleBillDetail(String no) {
    final hit = _demoSaleBills.where((e) => e.billNo == no);
    if (hit.isEmpty) return null;
    final it = hit.first;
    final rec = _saleBillRecord(it);
    final lines = _saleBillItems(it);
    final goods = lines.fold<double>(
        0, (s, e) => s + (e['subtotalAmount'] as num).toDouble());
    return <String, dynamic>{
      ...rec,
      'goodsAmount': goods,
      'discountAmount': 0,
      'roundingAmount': 0,
      'receivedAmount': rec['receivedAmount'],
      'unreceivedAmount': rec['unreceivedAmount'],
      'remark': it.status == 'REJECTED' ? '客户拒收' : '',
      'createdAt': it.createdAt,
      'operatorName': '业务员',
      'items': lines,
    };
  }

  static List<Map<String, dynamic>> _saleBillItems(ZxOrderManageItem it) {
    // 确定性明细：一瓶 6 瓶/箱，单价按单据金额折算，明细小计与主表一致。
    final unitPrice = it.amount / 6;
    return <Map<String, dynamic>>[
      <String, dynamic>{
        'skuId': 10001,
        'skuName': '飞天茅台 53度 2026年 原箱',
        'skuSpec': '500ml×6瓶/箱',
        'unit': '瓶',
        'barcode': '6901028075380',
        'boxQty': 1,
        'bottleQty': 0,
        'totalBottleQty': 6,
        'unitPrice': unitPrice,
        'subtotalAmount': it.amount,
        'inputUnit': '箱',
        'inputQty': 1,
        'factorSnapshot': 6,
        'mainUnit': '瓶',
        'mainFactor': 1,
        'baseQty': 6,
        'units': _unitChain(6),
        'traceCodes': <String>[],
      },
    ];
  }

  static List<Map<String, dynamic>> _unitChain(num boxFactor) =>
      <Map<String, dynamic>>[
        <String, dynamic>{
          'name': '箱',
          'baseFactor': boxFactor,
          'isBase': false,
          'isMain': false,
        },
        <String, dynamic>{
          'name': '瓶',
          'baseFactor': 1,
          'isBase': true,
          'isMain': true,
        },
      ];

  // ── 销售退货 ──

  static List<ZxOrderManageItem> get _demoSaleReturns =>
      zxDemoOrderManageItems.where((e) => e.billType == 'sale_return').toList();

  static Map<String, dynamic> _saleReturnRecord(ZxOrderManageItem it) =>
      <String, dynamic>{
        'return_no': it.billNo,
        'source_bill_no': 'XS202612220002',
        'store_id': 1,
        'customer_id': 1,
        'customer_name': it.partyName,
        'customer_mobile': '13700137003',
        'return_status': it.status,
        'goods_amount': it.amount,
        'discount_amount': 0,
        'refund_amount': it.amount,
        'refunded_amount': it.status == 'COMPLETED' ? it.amount : 0,
        'remark': it.status == 'REJECTED' ? '不符合退货条件' : '',
        'created_at': it.createdAt,
      };

  List<Map<String, dynamic>> _saleReturnRecords(Map<String, String> q) {
    final rows = _demoSaleReturns.map(_saleReturnRecord).toList();
    return _sortedDesc(rows, 'created_at');
  }

  Map<String, dynamic>? _saleReturnDetail(String no) {
    final hit = _demoSaleReturns.where((e) => e.billNo == no);
    if (hit.isEmpty) return null;
    final it = hit.first;
    return <String, dynamic>{
      ..._saleReturnRecord(it),
      'items': <Map<String, dynamic>>[
        <String, dynamic>{
          'sku_id': 10002,
          'sku_name': '可口可乐 330ml×24',
          'box_qty': 0,
          'bottle_qty': 2,
          'total_bottle_qty': 2,
          'unit_price': 3.0,
          'subtotal_amount': 6.0,
          'reason': '临期',
          'inputUnit': '瓶',
          'inputQty': 2,
          'factorSnapshot': 1,
          'mainUnit': '瓶',
          'mainFactor': 1,
          'baseQty': 2,
          'units': _unitChain(24),
        },
      ],
    };
  }

  // ── 收款单 ──

  static List<ZxOrderManageItem> get _demoReceipts => zxDemoOrderManageItems
      .where((e) => e.billType == 'sale_receipt')
      .toList();

  static Map<String, dynamic> _receiptRecord(ZxOrderManageItem it) =>
      <String, dynamic>{
        'receiptNo': it.billNo,
        'customerId': 1,
        'customerName': it.partyName,
        'receiptType': 'SALE',
        'amount': it.amount,
        'paymentMethod': 'CASH',
        'receivedDate': '${it.createdAt.substring(0, 10)} 00:00:00',
        'status': it.status == 'COMPLETED' ? 'PAID' : it.status,
        'remark': '',
        'operatorId': 1,
        'createdAt': it.createdAt,
      };

  List<Map<String, dynamic>> _receiptRecords(Map<String, String> q) {
    final rows = _demoReceipts.map(_receiptRecord).toList();
    return _sortedDesc(rows, 'createdAt');
  }

  Map<String, dynamic>? _receiptDetail(String no) {
    final hit = _demoReceipts.where((e) => e.billNo == no);
    if (hit.isEmpty) return null;
    final it = hit.first;
    final rec = _receiptRecord(it);
    return <String, dynamic>{
      ...rec,
      'writeoffs': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 1,
          'receivableId': 1,
          'sourceNo': 'XS202612230001',
          'writeoffAmount': it.amount,
          'createdAt': it.createdAt,
        },
      ],
    };
  }

  // ── 采购单 ──

  static List<ZxOrderManageItem> get _demoPurchaseOrders =>
      zxDemoOrderManageItems
          .where((e) => e.billType == 'purchase_order')
          .toList();

  static Map<String, dynamic> _purchaseOrderRecord(ZxOrderManageItem it) =>
      <String, dynamic>{
        'orderNo': it.billNo,
        'supplierId': 1,
        'supplierName': it.partyName,
        'status': it.status,
        'goodsAmount': it.amount,
        'payableAmount': it.amount,
        'paidAmount': 0,
        'unpaidAmount': it.amount,
        'expectedDate': null,
        'createdDate': it.createdAt,
      };

  List<Map<String, dynamic>> _purchaseOrderRecords(Map<String, String> q) {
    final rows = _demoPurchaseOrders.map(_purchaseOrderRecord).toList();
    return _sortedDesc(rows, 'createdDate');
  }

  Map<String, dynamic>? _purchaseOrderDetail(String no) {
    final hit = _demoPurchaseOrders.where((e) => e.billNo == no);
    if (hit.isEmpty) return null;
    final it = hit.first;
    return <String, dynamic>{
      ..._purchaseOrderRecord(it),
      'storeId': 1,
      'taxAmount': 0,
      'discountAmount': 0,
      'expectedDate': '2026-12-25',
      'remark': '',
      'updatedDate': it.createdAt,
      'items': <Map<String, dynamic>>[
        <String, dynamic>{
          'skuId': 10001,
          'skuName': '飞天茅台 53度 2026年 原箱',
          'barcode': '6901028075380',
          'boxQty': 1,
          'bottleQty': 0,
          'totalBottleQty': 6,
          'unitPrice': it.amount / 6,
          'taxRate': 0,
          'subtotalAmount': it.amount,
          'taxAmount': 0,
          'totalAmount': it.amount,
          'inStockedQty': 0,
          'inputUnit': '箱',
          'inputQty': 1,
          'factorSnapshot': 6,
          'mainUnit': '瓶',
          'mainFactor': 1,
          'baseQty': 6,
          'units': _unitChain(6),
          'remark': '',
        },
      ],
    };
  }

  // ── 采购退货 ──

  static List<ZxOrderManageItem> get _demoPurchaseReturns =>
      zxDemoOrderManageItems
          .where((e) => e.billType == 'purchase_return')
          .toList();

  static Map<String, dynamic> _purchaseReturnRecord(ZxOrderManageItem it) =>
      <String, dynamic>{
        'return_no': it.billNo,
        'order_no': 'CG202612230001',
        'stock_no': '',
        'supplier_id': 1,
        'supplier_name': it.partyName,
        'return_status': it.status,
        'goods_amount': it.amount,
        'tax_amount': 0,
        'total_amount': it.amount,
        'refund_amount': it.amount,
        'refunded_amount': 0,
        'remark': '',
        'created_at': it.createdAt,
      };

  List<Map<String, dynamic>> _purchaseReturnRecords(Map<String, String> q) {
    final rows = _demoPurchaseReturns.map(_purchaseReturnRecord).toList();
    return _sortedDesc(rows, 'created_at');
  }

  Map<String, dynamic>? _purchaseReturnDetail(String no) {
    final hit = _demoPurchaseReturns.where((e) => e.billNo == no);
    if (hit.isEmpty) return null;
    final it = hit.first;
    return <String, dynamic>{
      ..._purchaseReturnRecord(it),
      'items': <Map<String, dynamic>>[
        <String, dynamic>{
          'sku_id': 10001,
          'sku_name': '飞天茅台 53度 2026年 原箱',
          'box_qty': 0,
          'bottle_qty': 1,
          'total_bottle_qty': 1,
          'unit_price': it.amount,
          'tax_rate': 0,
          'subtotal_amount': it.amount,
          'tax_amount': 0,
          'total_amount': it.amount,
          'reason': '包装破损',
          'inputUnit': '瓶',
          'inputQty': 1,
          'factorSnapshot': 1,
          'mainUnit': '瓶',
          'mainFactor': 1,
          'baseQty': 1,
          'units': _unitChain(6),
        },
      ],
    };
  }

  // ── 付款单 ──

  static List<ZxOrderManageItem> get _demoPayments => zxDemoOrderManageItems
      .where((e) => e.billType == 'purchase_payment')
      .toList();

  static Map<String, dynamic> _paymentRecord(ZxOrderManageItem it) =>
      <String, dynamic>{
        'paymentNo': it.billNo,
        'supplierId': 1,
        'supplierName': it.partyName,
        'paymentType': 'PURCHASE',
        'amount': it.amount,
        'paymentMethod': 'CASH',
        'paidDate': '${it.createdAt.substring(0, 10)} 00:00:00',
        'status': it.status,
        'remark': '',
        'operatorId': 1,
        'createdAt': it.createdAt,
      };

  List<Map<String, dynamic>> _paymentRecords(Map<String, String> q) {
    final rows = _demoPayments.map(_paymentRecord).toList();
    return _sortedDesc(rows, 'createdAt');
  }

  Map<String, dynamic>? _paymentDetail(String no) {
    final hit = _demoPayments.where((e) => e.billNo == no);
    if (hit.isEmpty) return null;
    final it = hit.first;
    return <String, dynamic>{
      ..._paymentRecord(it),
      'writeoffs': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 1,
          'payableId': 1,
          'sourceNo': 'CG202612230001',
          'writeoffAmount': it.amount,
          'createdAt': it.createdAt,
        },
      ],
    };
  }

  // ── 即时零售 ──

  static List<ZxOrderManageItem> get _demoInstant =>
      zxDemoOrderManageItems.where((e) => e.billType == 'instant').toList();

  List<Map<String, dynamic>> _instantRecords(Map<String, String> q) {
    final platform = _str(q['platform']).toLowerCase();
    final rows = _demoInstant
        .where((it) => platform.isEmpty || it.platform == platform)
        .map((it) => <String, dynamic>{
              'id': 1,
              'orderNo': it.billNo,
              'platform': it.platform ?? '',
              'receiverName': it.partyName,
              'receiverPhone': '13700137003',
              'totalAmount': it.amount,
              'payAmount': it.amount,
              'orderStatus': it.status,
              'status': it.status,
              'platformOrderId': it.billNo,
              'createdAt': it.createdAt,
            })
        .toList();
    return _sortedDesc(rows, 'createdAt');
  }

  // ── 销售订单（小程序订单，/api/admin/orders/:orderNo）──

  Map<String, dynamic>? _saleOrderDetail(String no) {
    if (no == 'ORD202612230001') {
      return <String, dynamic>{
        'orderNo': 'ORD202612230001',
        'storeId': 1,
        'customerType': 'RETAIL',
        'fulfillmentType': 'DELIVERY',
        'orderStatus': 'PENDING',
        'payStatus': 'UNPAID',
        'goodsAmount': 27,
        'discountAmount': 0,
        'payableAmount': 27,
        'paidAmount': 0,
        'receiverName': '张先生',
        'receiverMobile': '13700137003',
        'receiverAddress': '测试地址',
        'createdAt': '2026-12-23 09:00:00',
        'items': <Map<String, dynamic>>[
          <String, dynamic>{
            'skuId': 10001,
            'skuName': '飞天茅台 53度 2026年 原箱',
            'quantity': 2,
            'unitPrice': 12.5,
            'subtotalAmount': 25,
          },
          <String, dynamic>{
            'skuId': 10003,
            'skuName': '农夫山泉 550ml×24',
            'quantity': 1,
            'unitPrice': 2.0,
            'subtotalAmount': 2,
          },
        ],
      };
    }
    if (no == 'ORD202612230002') {
      return <String, dynamic>{
        'orderNo': 'ORD202612230002',
        'storeId': 1,
        'customerType': 'WHOLESALE',
        'fulfillmentType': 'DELIVERY',
        'orderStatus': 'COMPLETED',
        'payStatus': 'PAID',
        'goodsAmount': 30,
        'discountAmount': 0,
        'payableAmount': 30,
        'paidAmount': 30,
        'receiverName': '兴盛超市',
        'receiverMobile': '13800138001',
        'receiverAddress': '测试地址2',
        'createdAt': '2026-12-22 15:00:00',
        'items': <Map<String, dynamic>>[
          <String, dynamic>{
            'skuId': 10002,
            'skuName': '可口可乐 330ml×24',
            'quantity': 10,
            'unitPrice': 3.0,
            'subtotalAmount': 30,
          },
        ],
      };
    }
    return null;
  }
}

ZxOrderApi fixtureOrderApi({
  SessionStorePort? sessionStore,
  Map<String, Future<ZxHttpExchangeResponse> Function(ZxHttpExchangeRequest)>?
      override,
  ZxHttpSender? sender,
}) {
  return ZxOrderApi(
    client: ZxApiClient(
      config: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
      sessionStore:
          sessionStore ?? MemorySessionStorePort(initial: testSession()),
      sender: sender ?? ZxOrderFixtureSender(overrides: override),
    ),
  );
}

/// 便于测试直接拼装 JSON 字符串（与真实 HTTP 响应一致）。
String orderFixtureJson(Map<String, dynamic> data) => jsonEncode(data);
