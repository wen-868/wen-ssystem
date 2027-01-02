import 'dart:async';
import 'dart:convert';

import 'package:zxform_engine/src/api/http_sync_transport.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_auth_service.dart';
import 'package:zxform_engine/src/api/zx_trade_api.dart';
import 'package:zxform_engine/src/form/doc_config.dart';
import 'package:zxform_engine/src/form/form_controller.dart';
import 'package:zxform_engine/src/form/order_manage_data.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/foundation/platform_ports.dart';
import 'package:zxform_engine/src/sync/outbox_store.dart';
import 'package:zxform_engine/src/sync/sync_models.dart';
import 'package:zxform_engine/src/sync/sync_service.dart';

import 'zx_test_support.dart';

typedef ZxTradeOverride = Future<ZxHttpExchangeResponse> Function(
    ZxHttpExchangeRequest request);

String? _headerOf(Map<String, String> headers, String name) {
  final target = name.toLowerCase();
  for (final e in headers.entries) {
    if (e.key.toLowerCase() == target) return e.value;
  }
  return null;
}

String _canonicalJson(dynamic v) {
  if (v == null) return 'null';
  if (v is num) return v.isFinite ? jsonEncode(v) : 'null';
  if (v is String || v is bool) return jsonEncode(v);
  if (v is List) return '[${v.map(_canonicalJson).join(',')}]';
  if (v is Map) {
    final keys = v.keys.map((k) => k.toString()).toList()..sort();
    return '{${keys.map((k) => '${jsonEncode(k)}:${_canonicalJson(v[k])}').join(',')}}';
  }
  return 'null';
}

class _FixtureIdempotencyRecord {
  const _FixtureIdempotencyRecord({
    required this.payloadHash,
    required this.statusCode,
    required this.body,
    required this.headers,
  });

  final String payloadHash;
  final int statusCode;
  final String body;
  final Map<String, String> headers;
}

/// 交易域测试侧内存后端：以既有示例单据仓库为种子，只经真实契约端点返回 JSON。
///
/// 仅用于测试（不进入 lib）：让主数据选择、创建、核销、退货与静默同步
/// 在 `ZxApiClient → HttpSyncTransport → HTTP` 全链路上运行。
class ZxTradeFixtureSender implements ZxHttpSender {
  ZxTradeFixtureSender({Map<String, ZxTradeOverride>? overrides})
      : overrides = <String, ZxTradeOverride>{...?overrides};

  final Map<String, ZxTradeOverride> overrides;
  final List<ZxTradeRecordedRequest> requests = <ZxTradeRecordedRequest>[];
  final List<Map<String, dynamic>> writeoffs = <Map<String, dynamic>>[];
  int _seq = 0;

  /// 每个 POST 生成的服务端单号序列；测试据此断言服务端返回单号。
  final List<String> created = <String>[];

  /// 采购入库单详情回读状态（GET /api/admin/purchase-in-stocks/:stockNo）：
  /// 真实后端新建为 PENDING（库存未变更），approve 后才是 COMPLETED。
  String inboundStatus = 'PENDING';
  final Map<String, String> inboundOrderNos = <String, String>{};

  /// 采购订单真实状态机（创建 → 提交 → 验收 → 同一操作人直接入库）。
  final Map<String, Map<String, dynamic>> purchaseOrderStates =
      <String, Map<String, dynamic>>{};

  /// 测试侧服务端幂等账本（仅用于验移动端解析/冲突处理；真实服务端证据见证据目录与真实隔离环境报告）：
  /// 作用域与真实后端一致 `(tenant, endpoint, key)`；同键同载荷重放首次响应并带
  /// `X-Idempotency-Replayed: true`；同键异载荷返回 409 `PAYLOAD_MISMATCH`；失败响应不落账。
  final Map<String, _FixtureIdempotencyRecord> idempotencyLedger =
      <String, _FixtureIdempotencyRecord>{};

  /// 新建销售单的履约/收款状态（用于到店自提直入收银台和线下收款回读）。
  final Map<String, Map<String, dynamic>> saleBillStates =
      <String, Map<String, dynamic>>{};

  /// 测试时可模拟服务端按单位链/优惠重算后的应收金额与客户端估算不同。
  double? nextSaleCreateReceivableOverride;

  static const Set<String> idempotentCreatePaths = <String>{
    '/api/store/sale-bills',
    '/api/admin/purchase-orders',
    '/api/admin/purchase-in-stocks',
    '/api/admin/receipts',
    '/api/admin/payments-new',
    '/api/store/sale-returns',
    '/api/admin/purchase-returns',
  };

  static const int idempotencyKeyMaxLength = 128;

  /// 模拟「服务端已受理并落账，但响应在回程丢失」：命中的下一次 POST 落账后抛超时。
  String? dropNextResponsePath;

  /// 模拟认证/权限前置拒绝（先于幂等中间件）：401/403 直接返回且不占用幂等键、不落单。
  int? rejectNextPostStatus;

  static const Set<String> nonVerifiable = <String>{
    'PAID',
    'COMPLETED',
    'VOIDED',
    'CANCELLED',
    'CANCELED',
    'REJECTED',
    'DRAFT',
    'REFUNDED',
    'REFUNDING',
    'CLOSED',
    'SUCCESS',
  };

  int _customerId(String name) {
    for (final c in kDocCustomers) {
      if (c.name == name) return c.id;
    }
    return 0;
  }

  int _supplierId(String name) {
    for (final s in zxDemoSuppliers) {
      if (s.name == name) return s.id;
    }
    return 0;
  }

  List<Map<String, dynamic>> _saleBills() {
    final out = <Map<String, dynamic>>[];
    for (final it
        in zxDemoOrderManageItems.where((e) => e.billType == 'sale_bill')) {
      // 真实 GET /api/admin/sale-bills 列表字段（无 customerId、无 totalAmount）：
      out.add(<String, dynamic>{
        'storeId': 1001,
        'billNo': it.billNo,
        'customerName': it.partyName,
        'customerMobile': '',
        'itemCount': 1,
        'paymentMethod': null,
        'receivableAmount': it.amount,
        'receivedAmount': 0,
        'unreceivedAmount': it.amount,
        'businessStatus': it.status,
        'collectionStatus': it.status == 'PAID' ? 'PAID' : 'UNPAID',
        'createdAt': it.createdAt,
      });
    }
    return out;
  }

  List<Map<String, dynamic>> _purchaseOrders() {
    final out = <Map<String, dynamic>>[];
    var id = 5000;
    for (final it in zxDemoOrderManageItems
        .where((e) => e.billType == 'purchase_order')) {
      id++;
      // 真实 GET /api/admin/purchase-orders 列表字段：status、createdDate（无 supplierId/createdAt/orderStatus）。
      out.add(<String, dynamic>{
        'id': id,
        'orderNo': it.billNo,
        'supplierName': it.partyName,
        'status': it.status,
        'goodsAmount': it.amount,
        'payableAmount': it.amount,
        'paidAmount': 0,
        'unpaidAmount': it.amount,
        'expectedDate': '',
        'createdDate': it.createdAt,
      });
    }
    return out;
  }

  List<Map<String, dynamic>> _receivables() {
    var id = 7000;
    final out = <Map<String, dynamic>>[];
    for (final it in zxDemoOrderManageItems.where((e) =>
        e.billType == 'sale_bill' &&
        !nonVerifiable.contains(e.status.trim().toUpperCase()))) {
      id++;
      out.add(<String, dynamic>{
        'id': id,
        'customerId': _customerId(it.partyName),
        'customerName': it.partyName,
        'sourceNo': it.billNo,
        'balance': it.amount,
        'status': it.status,
      });
    }
    return out;
  }

  List<Map<String, dynamic>> _payables() {
    var id = 7100;
    final out = <Map<String, dynamic>>[];
    for (final it in zxDemoOrderManageItems.where((e) =>
        e.billType == 'purchase_order' &&
        !nonVerifiable.contains(e.status.trim().toUpperCase()))) {
      id++;
      out.add(<String, dynamic>{
        'id': id,
        'supplierId': _supplierId(it.partyName),
        'supplierName': it.partyName,
        'sourceNo': it.billNo,
        'balance': it.amount,
        'status': it.status,
      });
    }
    return out;
  }

  Map<String, dynamic>? _detailItem(ZxOrderManageItem it) => <String, dynamic>{
        'skuId': 10001,
        'skuName': it.goodsName,
        'productName': it.goodsName,
        'inputUnit': '瓶',
        'inputQty': 1,
        'unitPrice': it.amount,
        'mainUnit': '瓶',
        'mainFactor': 1,
        'quantity': 1,
        'subtotalAmount': it.amount,
      };

  Map<String, dynamic> _productDetail(ZxProduct p) {
    final units = <Map<String, dynamic>>[];
    for (var i = 0; i < p.units.length; i++) {
      final u = p.units[i];
      units.add(<String, dynamic>{
        'id': i + 1,
        'unitName': u.name,
        'ratio': u.baseFactor,
        'isBase': u.isBase ? 1 : 0,
        'barcode': u.barcode,
        'retailPrice': u.name == p.mainUnit ? p.retailPrice : 0,
        'wholesalePrice': u.name == p.mainUnit ? p.wholesalePrice : 0,
      });
    }
    return <String, dynamic>{
      'id': p.spuId,
      'name': p.spuName,
      'unit': p.mainUnit,
      'specs': p.spec,
      'status': 'ON_SALE',
      'enabled': 1,
      'shelfLifeOn': p.shelfLifeOn ? 1 : 0,
      'batchOn': p.batchOn ? 1 : 0,
      'skus': <dynamic>[
        <String, dynamic>{
          'id': p.skuId,
          'skuCode': 'SKU-${p.skuId}',
          'barcode': p.barcode,
          'baseUnit': p.baseUnit,
          'boxUnit': '',
          'boxRatio': 1,
          'traceEnabled': p.traceEnabled ? 1 : 0,
          'retailPrice': p.retailPrice,
          'wholesalePrice': p.wholesalePrice,
          'availableQty': p.availableQty,
          'units': units,
        },
      ],
    };
  }

  ZxHttpExchangeResponse _ok(dynamic data) => envelopeResponse(200, data: data);

  ZxHttpExchangeResponse _notFound(String msg) =>
      envelopeResponse(404, code: '404', msg: msg);

  @override
  Future<ZxHttpExchangeResponse> send(ZxHttpExchangeRequest request) async {
    final body = decodeRequestBody(request);
    final headers = Map<String, String>.from(request.headers);
    requests.add(ZxTradeRecordedRequest(
      method: request.method,
      path: request.uri.path,
      query: Map<String, String>.from(request.uri.queryParameters),
      body: body,
      headers: headers,
    ));
    final key = '${request.method} ${request.uri.path}';
    final custom = overrides[key];
    if (custom != null) return custom(request);
    final p = request.uri.path;
    if (request.method == 'POST' && rejectNextPostStatus != null) {
      final status = rejectNextPostStatus!;
      rejectNextPostStatus = null;
      return envelopeResponse(
        status,
        code: '$status',
        msg: status == 401 ? '登录已失效，请重新登录' : '无权限执行该操作',
      );
    }
    if (request.method == 'POST' && idempotentCreatePaths.contains(p)) {
      final rawKey = _headerOf(headers, 'X-Idempotency-Key');
      if (rawKey != null && rawKey.isNotEmpty) {
        final trimmed = rawKey.trim();
        final invalid = trimmed.isEmpty ||
            trimmed.length > idempotencyKeyMaxLength ||
            RegExp(r'[\x00-\x1F\x7F]').hasMatch(trimmed);
        if (invalid) {
          return envelopeResponse(
            400,
            code: 'IDEMPOTENCY_KEY_INVALID',
            msg: 'X-Idempotency-Key 非法：去除首尾空白后须为 1-128 个字符且不含控制字符',
          );
        }
        final tenant = _headerOf(headers, 'X-Tenant-Id') ?? '';
        final scope = '$tenant|$p|$rawKey';
        final payloadHash = _canonicalJson(body);
        final existing = idempotencyLedger[scope];
        if (existing != null) {
          if (existing.payloadHash != payloadHash) {
            return envelopeResponse(
              409,
              code: 'PAYLOAD_MISMATCH',
              msg: '幂等键已被不同的请求内容使用，请核对请求体后重试',
            );
          }
          return ZxHttpExchangeResponse(
            statusCode: existing.statusCode,
            body: existing.body,
            headers: <String, String>{
              ...existing.headers,
              'X-Idempotency-Replayed': 'true',
            },
          );
        }
        final res = await respond(request, body);
        if (_isOkEnvelope(res)) {
          idempotencyLedger[scope] = _FixtureIdempotencyRecord(
            payloadHash: payloadHash,
            statusCode: res.statusCode,
            body: res.body,
            headers: res.headers,
          );
        }
        return _maybeDropResponse(p, res);
      }
    }
    final res = await respond(request, body);
    return _maybeDropResponse(p, res);
  }

  bool _isOkEnvelope(ZxHttpExchangeResponse res) {
    if (res.statusCode < 200 || res.statusCode >= 300) return false;
    try {
      final decoded = jsonDecode(res.body);
      return decoded is Map && decoded['code']?.toString() == '0';
    } catch (_) {
      return false;
    }
  }

  ZxHttpExchangeResponse _maybeDropResponse(
      String path, ZxHttpExchangeResponse res) {
    if (dropNextResponsePath == path) {
      dropNextResponsePath = null;
      throw TimeoutException('simulated lost response for $path');
    }
    return res;
  }

  Future<ZxHttpExchangeResponse> respond(ZxHttpExchangeRequest request,
      [Map<String, dynamic>? decodedBody]) async {
    final body = decodedBody ?? <String, dynamic>{};
    final p = request.uri.path;
    final m = request.method;
    if (m == 'GET') {
      if (p == '/api/admin/members') {
        return _ok(<String, dynamic>{
          'records': <dynamic>[
            for (final c in kDocCustomers)
              <String, dynamic>{
                'id': c.id,
                'name': c.name,
                'phone': c.mobile,
                'customerType': c.type,
              },
          ],
          'total': kDocCustomers.length,
        });
      }
      if (p == '/api/admin/suppliers') {
        return _ok(<String, dynamic>{
          'records': <dynamic>[
            for (final s in zxDemoSuppliers)
              <String, dynamic>{
                'id': s.id,
                'name': s.name,
                'contactMobile': s.mobile,
                'supplyType': s.type,
              },
          ],
          'total': zxDemoSuppliers.length,
        });
      }
      if (p == '/api/admin/system/stores') {
        return _ok(<String, dynamic>{
          'list': <dynamic>[
            for (final s in zxDemoStores)
              <String, dynamic>{'id': s.id, 'name': s.name},
          ],
          'total': zxDemoStores.length,
        });
      }
      if (p == '/api/admin/receivables') {
        final rows = _receivables();
        return _ok(<String, dynamic>{'records': rows, 'total': rows.length});
      }
      if (p == '/api/admin/receivables/payables') {
        final rows = _payables();
        return _ok(<String, dynamic>{'records': rows, 'total': rows.length});
      }
      if (p == '/api/admin/sale-bills') {
        final rows = _saleBills();
        return _ok(<String, dynamic>{'records': rows, 'total': rows.length});
      }
      if (p == '/api/admin/purchase-orders') {
        final rows = _purchaseOrders();
        return _ok(<String, dynamic>{'records': rows, 'total': rows.length});
      }
      if (p == '/api/store/products') {
        return _ok(<String, dynamic>{
          'records': <dynamic>[
            for (final prod in zxDemoProducts)
              <String, dynamic>{
                'skuId': prod.skuId,
                'spuId': prod.spuId,
                'name': prod.spuName.isNotEmpty ? prod.spuName : prod.skuName,
                'specs': prod.spec,
                'barcode': prod.barcode,
                'baseUnit': prod.baseUnit,
                'retailPrice': prod.retailPrice,
                'wholesalePrice': prod.wholesalePrice,
                'availableQty': prod.availableQty,
                'traceEnabled': prod.traceEnabled ? 1 : 0,
                'shelfLifeOn': prod.shelfLifeOn ? 1 : 0,
                'batchOn': prod.batchOn ? 1 : 0,
              },
          ],
        });
      }
      if (p == '/api/admin/products/by-barcode') {
        final code = request.uri.queryParameters['barcode'] ?? '';
        ZxProduct? hit;
        for (final prod in zxDemoProducts) {
          if (prod.barcode == code) {
            hit = prod;
            break;
          }
        }
        if (hit == null) return _notFound('商品不存在');
        return _ok(<String, dynamic>{
          'skuId': hit.skuId,
          'spuId': hit.spuId,
          'name': hit.spuName.isNotEmpty ? hit.spuName : hit.skuName,
          'specs': hit.spec,
          'barcode': hit.barcode,
          'baseUnit': hit.baseUnit,
          'retailPrice': hit.retailPrice,
          'wholesalePrice': hit.wholesalePrice,
          'availableQty': hit.availableQty,
        });
      }
      if (p.startsWith('/api/admin/products/')) {
        final id =
            int.tryParse(p.substring('/api/admin/products/'.length)) ?? 0;
        ZxProduct? hit;
        for (final prod in zxDemoProducts) {
          if (prod.spuId == id) {
            hit = prod;
            break;
          }
        }
        if (hit == null) return _notFound('商品不存在');
        return _ok(_productDetail(hit));
      }
      if (p.startsWith('/api/store/sale-bills/')) {
        final rawNo =
            Uri.decodeComponent(p.substring('/api/store/sale-bills/'.length));
        final fulfillment = rawNo.endsWith('/fulfillment');
        final no = fulfillment
            ? rawNo.substring(0, rawNo.length - '/fulfillment'.length)
            : rawNo;
        final createdState = saleBillStates[no];
        if (createdState != null) {
          if (fulfillment) {
            return _ok(<String, dynamic>{
              'bill': createdState,
              'items': createdState['items'] ?? const <dynamic>[],
              'events': const <dynamic>[],
            });
          }
          return _ok(createdState);
        }
        ZxOrderManageItem? hit;
        for (final it in zxDemoOrderManageItems) {
          if (it.billType == 'sale_bill' && it.billNo == no) {
            hit = it;
            break;
          }
        }
        if (hit == null) return _notFound('销售单不存在');
        return _ok(<String, dynamic>{
          'billNo': hit.billNo,
          'customerId': _customerId(hit.partyName),
          'customerName': hit.partyName,
          'businessStatus': hit.status,
          'collectionStatus': hit.status == 'PAID' ? 'PAID' : 'UNPAID',
          'receivableAmount': hit.amount,
          'remark': '',
          'createdAt': hit.createdAt,
          'items': <dynamic>[_detailItem(hit)],
        });
      }
      if (p == '/api/admin/staff') {
        return _ok(<String, dynamic>{
          'records': <dynamic>[
            <String, dynamic>{
              'staffId': 5001,
              'realName': '配送员甲',
              'status': 1,
              'storeId': 1001,
            },
          ],
          'total': 1,
        });
      }
      if (p.startsWith('/api/admin/purchase-orders/')) {
        final no = Uri.decodeComponent(
            p.substring('/api/admin/purchase-orders/'.length));
        final created = purchaseOrderStates[no];
        if (created != null) {
          return _ok(<String, dynamic>{...created, 'orderNo': no});
        }
        ZxOrderManageItem? hit;
        for (final it in zxDemoOrderManageItems) {
          if (it.billType == 'purchase_order' && it.billNo == no) {
            hit = it;
            break;
          }
        }
        if (hit == null) return _notFound('采购订单不存在');
        return _ok(<String, dynamic>{
          'orderNo': hit.billNo,
          'supplierId': _supplierId(hit.partyName),
          'supplierName': hit.partyName,
          'orderStatus': hit.status,
          'status': hit.status,
          'payableAmount': hit.amount,
          'remark': '',
          'createdDate': hit.createdAt,
          'items': <dynamic>[_detailItem(hit)],
        });
      }
      if (p.startsWith('/api/admin/purchase-in-stocks/')) {
        final no = Uri.decodeComponent(
            p.substring('/api/admin/purchase-in-stocks/'.length));
        return _ok(<String, dynamic>{
          'id': 1,
          'inStockNo': no,
          'relatedOrderNo': inboundOrderNos[no] ?? '',
          'status': inboundStatus,
          'items': <dynamic>[],
        });
      }
      return _notFound('not found: $m $p');
    }

    if (m == 'POST') {
      if (p == '/api/store/sale-bills') {
        _seq++;
        final no = 'XS20261225${_seq.toString().padLeft(4, '0')}';
        created.add(no);
        final items = (body['items'] as List?) ?? const <dynamic>[];
        // 真实销售单履约详情会返回商品能力（trace_required / shelf_life_on / batch_on）；
        // fixture 依据同源商品库补齐，避免流转回读后追溯码/有效期能力丢失。
        final stateItems = <Map<String, dynamic>>[];
        for (final raw in items) {
          final item =
              raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
          final skuId = (item['skuId'] as num?)?.toInt() ?? 0;
          ZxProduct? product;
          for (final prod in zxDemoProducts) {
            if (prod.skuId == skuId) {
              product = prod;
              break;
            }
          }
          if (product != null) {
            item['traceEnabled'] = product.traceEnabled ? 1 : 0;
            item['traceRequired'] = product.traceEnabled ? 1 : 0;
            item['shelfLifeOn'] = product.shelfLifeOn ? 1 : 0;
            item['batchOn'] = product.batchOn ? 1 : 0;
          }
          stateItems.add(item);
        }
        double total = 0;
        for (final it in stateItems) {
          total += (it['subtotalAmount'] as num?)?.toDouble() ?? 0;
        }
        final goodsAmount = total;
        final discountAmount =
            (body['discountAmount'] as num?)?.toDouble() ?? 0;
        final roundingAmount =
            (body['roundingAmount'] as num?)?.toDouble() ?? 0;
        total = (goodsAmount - discountAmount - roundingAmount)
            .clamp(0, double.infinity)
            .toDouble();
        total = double.parse(total.toStringAsFixed(2));
        if (nextSaleCreateReceivableOverride != null) {
          total = nextSaleCreateReceivableOverride!;
          nextSaleCreateReceivableOverride = null;
        }
        final pickup = body['fulfillmentType'] == 'PICKUP';
        final state = <String, dynamic>{
          'billNo': no,
          'storeId': body['storeId'] ?? 1001,
          'customerName': body['customerName'] ?? '散客',
          'saleType': body['saleType'] ?? 'CASH',
          'businessStatus': 'CREATED',
          'collectionStatus': 'UNPAID',
          'fulfillmentStatus':
              pickup ? 'COLLECTION_PENDING' : 'WAREHOUSE_PENDING',
          'goodsAmount': goodsAmount,
          'discountAmount': discountAmount,
          'roundingAmount': roundingAmount,
          'receivableAmount': total,
          'receivedAmount': 0,
          'unreceivedAmount': total,
          'items': stateItems,
        };
        saleBillStates[no] = state;
        return _ok(state);
      }
      if (p.startsWith('/api/store/sale-bills/') &&
          p.endsWith('/offline-payment')) {
        final no = Uri.decodeComponent(p.substring(
            '/api/store/sale-bills/'.length,
            p.length - '/offline-payment'.length));
        final state = saleBillStates[no];
        if (state == null) return _notFound('销售单不存在');
        final amount = (body['amount'] as num?)?.toDouble() ?? 0;
        final receivable = (state['receivableAmount'] as num?)?.toDouble() ?? 0;
        final received = (state['receivedAmount'] as num?)?.toDouble() ?? 0;
        final next = received + amount;
        final paid = next >= receivable;
        state['receivedAmount'] = next;
        state['unreceivedAmount'] =
            (receivable - next).clamp(0, double.infinity);
        state['collectionStatus'] = paid ? 'PAID' : 'PARTIAL';
        if (paid && state['fulfillmentStatus'] == 'COLLECTION_PENDING') {
          state['fulfillmentStatus'] = 'COMPLETED';
          state['businessStatus'] = 'COMPLETED';
        }
        return _ok(<String, dynamic>{
          'billNo': no,
          'receivedAmount': next,
          'collectionStatus': paid ? 'PAID' : 'PARTIAL',
          'fulfillmentStatus': state['fulfillmentStatus'],
        });
      }
      // 销售单统一履约动作（与真实后端 `/fulfillment/*` 路径一致）：
      // 让开单页与订单管理共用同一服务端状态机时可在 fixture 上完整流转。
      if (p.startsWith('/api/store/sale-bills/') &&
          p.contains('/fulfillment/')) {
        final tail = p.substring('/api/store/sale-bills/'.length);
        final parts = tail.split('/');
        if (parts.length == 3 && parts[1] == 'fulfillment') {
          final no = Uri.decodeComponent(parts[0]);
          final state = saleBillStates[no];
          if (state == null) return _notFound('销售单不存在');
          const transitions = <String, String>{
            'receive': 'PICKING',
            'picking-complete': 'DELIVERY_PENDING',
            'assign-delivery': 'DELIVERY_ASSIGNED',
            'start-delivery': 'DELIVERING',
            'complete-delivery': 'COLLECTION_PENDING',
          };
          final next = transitions[parts[2]];
          if (next == null) return _notFound('未知履约动作');
          if (parts[2] == 'assign-delivery' &&
              ((body['deliveryPersonId'] as num?)?.toInt() ?? 0) <= 0) {
            return envelopeResponse(400, code: '400', msg: '请选择配送员');
          }
          if (parts[2] == 'picking-complete') {
            final groups = body['traceCodes'];
            if (groups is List) {
              final items = state['items'];
              if (items is List) {
                final stored = items
                    .map((e) => e is Map
                        ? Map<String, dynamic>.from(e)
                        : <String, dynamic>{})
                    .toList();
                for (final group in groups) {
                  if (group is! Map) continue;
                  final gm = Map<String, dynamic>.from(group);
                  final itemId = (gm['itemId'] as num?)?.toInt() ?? 0;
                  final skuId = (gm['skuId'] as num?)?.toInt() ?? 0;
                  final codes = gm['codes'];
                  if (codes is! List) continue;
                  for (final item in stored) {
                    final match = (itemId > 0 &&
                            (item['itemId'] as num?)?.toInt() == itemId) ||
                        (skuId > 0 &&
                            (item['skuId'] as num?)?.toInt() == skuId);
                    if (!match) continue;
                    item['traceCodes'] =
                        codes.map((e) => e.toString()).toList();
                    item['traceRequired'] = 1;
                    break;
                  }
                }
                state['items'] = stored;
              }
            }
          }
          state['fulfillmentStatus'] = next;
          return _ok(<String, dynamic>{...state, 'billNo': no});
        }
      }
      if (p == '/api/store/hold-orders') {
        _seq++;
        final no = 'HD20261225${_seq.toString().padLeft(4, '0')}';
        created.add(no);
        return _ok(<String, dynamic>{'holdNo': no});
      }
      if (p == '/api/admin/purchase-orders') {
        _seq++;
        final no = 'CG20261225${_seq.toString().padLeft(4, '0')}';
        created.add(no);
        final rawItems =
            body['items'] is List ? body['items'] as List : const <dynamic>[];
        var payable = 0.0;
        final stateItems = <Map<String, dynamic>>[];
        for (final raw in rawItems) {
          if (raw is! Map) continue;
          final item = Map<String, dynamic>.from(raw);
          final qty = (item['inputQty'] as num?)?.toDouble() ??
              (item['bottleQty'] as num?)?.toDouble() ??
              0;
          final unitPrice = (item['unitPrice'] as num?)?.toDouble() ?? 0;
          payable += qty * unitPrice;
          stateItems.add(<String, dynamic>{
            ...item,
            'skuId': item['skuId'],
            'skuName': item['skuName'] ?? '',
            'totalBottleQty': qty,
            'inStockedQty': 0,
            'unitPrice': unitPrice,
          });
        }
        purchaseOrderStates[no] = <String, dynamic>{
          'supplierId': body['supplierId'],
          'supplierName': body['supplierName'] ?? '',
          'storeId': body['storeId'] ?? 1001,
          'status': 'DRAFT',
          'warehouseStatus': '',
          'payableAmount': payable,
          'paidAmount': 0,
          'unpaidAmount': payable,
          'remark': body['remark'] ?? '',
          'items': stateItems,
        };
        // 真实后端 POST /api/admin/purchase-orders 返回 { purchaseNo }（无 orderNo）。
        return _ok(<String, dynamic>{'purchaseNo': no});
      }
      if (p.startsWith('/api/admin/purchase-orders/') &&
          p.endsWith('/submit')) {
        final no = Uri.decodeComponent(p.substring(
            '/api/admin/purchase-orders/'.length, p.length - '/submit'.length));
        purchaseOrderStates.putIfAbsent(
          no,
          () => <String, dynamic>{
            'orderStatus': 'PENDING',
            'items': const <dynamic>[],
          },
        )['status'] = 'PENDING';
        return _ok(<String, dynamic>{'orderNo': no, 'orderStatus': 'PENDING'});
      }
      if (p.startsWith('/api/admin/purchase-orders/') &&
          p.endsWith('/approve')) {
        final no = Uri.decodeComponent(p.substring(
            '/api/admin/purchase-orders/'.length,
            p.length - '/approve'.length));
        final state = purchaseOrderStates[no];
        if (state == null || state['status'] != 'PENDING') {
          return envelopeResponse(400, code: '400', msg: '只有待审核状态的订单可以审核');
        }
        state['status'] = 'APPROVED';
        return _ok(<String, dynamic>{'purchaseNo': no});
      }
      if (p.startsWith('/api/admin/purchase-orders/') &&
          p.endsWith('/in-stock')) {
        final no = Uri.decodeComponent(p.substring(
            '/api/admin/purchase-orders/'.length,
            p.length - '/in-stock'.length));
        final state = purchaseOrderStates[no];
        if (state == null || state['status'] != 'APPROVED') {
          return envelopeResponse(400, code: '400', msg: '只有已审核的订单可以入库');
        }
        final submitted =
            body['items'] is List ? body['items'] as List : const <dynamic>[];
        final bySku = <int, num>{};
        for (final raw in submitted) {
          if (raw is! Map) continue;
          final skuId = (raw['skuId'] as num?)?.toInt() ?? 0;
          final qty =
              (raw['bottleQty'] as num?) ?? (raw['inputQty'] as num?) ?? 0;
          if (skuId > 0 && qty > 0) bySku[skuId] = qty;
        }
        var allStocked = true;
        final items =
            state['items'] is List ? state['items'] as List : const <dynamic>[];
        for (final raw in items) {
          if (raw is! Map) continue;
          final item = raw;
          final skuId = (item['skuId'] as num?)?.toInt() ?? 0;
          final current = (item['inStockedQty'] as num?)?.toDouble() ?? 0;
          final total = (item['totalBottleQty'] as num?)?.toDouble() ?? 0;
          final next = current + (bySku[skuId]?.toDouble() ?? 0);
          item['inStockedQty'] = next;
          if (next < total) allStocked = false;
        }
        state['warehouseStatus'] = allStocked ? 'FULL' : 'PARTIAL';
        return _ok(<String, dynamic>{'purchaseNo': no});
      }
      if (p == '/api/admin/purchase-in-stocks') {
        _seq++;
        final no = 'RK20261225${_seq.toString().padLeft(4, '0')}';
        created.add(no);
        inboundOrderNos[no] = (body['order_no'] ?? '').toString();
        return _ok(<String, dynamic>{'stock_no': no});
      }
      if (p == '/api/admin/receipts') {
        _seq++;
        final no = 'SK20261225${_seq.toString().padLeft(4, '0')}';
        created.add(no);
        return _ok(<String, dynamic>{
          'receiptNo': no,
          'customerId': body['customerId'],
          'amount': body['amount'],
          'status': 'CONFIRMED',
        });
      }
      if (p == '/api/admin/payments-new') {
        _seq++;
        final no = 'FK20261225${_seq.toString().padLeft(4, '0')}';
        created.add(no);
        return _ok(<String, dynamic>{
          'paymentNo': no,
          'supplierId': body['supplierId'],
          'amount': body['amount'],
          'status': 'CONFIRMED',
        });
      }
      if (p == '/api/store/sale-returns') {
        _seq++;
        final no = 'TH20261225${_seq.toString().padLeft(4, '0')}';
        created.add(no);
        return _ok(<String, dynamic>{'returnNo': no});
      }
      if (p == '/api/admin/purchase-returns') {
        _seq++;
        final no = 'CT20261225${_seq.toString().padLeft(4, '0')}';
        created.add(no);
        return _ok(<String, dynamic>{'return_no': no});
      }
      if (p.startsWith('/api/admin/receipts/') && p.endsWith('/writeoff')) {
        final no = Uri.decodeComponent(p.substring(
            '/api/admin/receipts/'.length, p.length - '/writeoff'.length));
        writeoffs.add(<String, dynamic>{
          'kind': 'receipt',
          'no': no,
          'refId': body['receivableId'],
          'amount': body['writeoffAmount'],
        });
        return _ok(<String, dynamic>{
          'receiptNo': no,
          'receivableId': body['receivableId'],
          'writeoffAmount': body['writeoffAmount'],
          'balanceAfter': 0,
        });
      }
      if (p.startsWith('/api/admin/payments-new/') && p.endsWith('/writeoff')) {
        final no = Uri.decodeComponent(p.substring(
            '/api/admin/payments-new/'.length, p.length - '/writeoff'.length));
        writeoffs.add(<String, dynamic>{
          'kind': 'payment',
          'no': no,
          'refId': body['payableId'],
          'amount': body['writeoffAmount'],
        });
        return _ok(<String, dynamic>{
          'paymentNo': no,
          'payableId': body['payableId'],
          'writeoffAmount': body['writeoffAmount'],
          'balanceAfter': 0,
        });
      }
    }
    return _notFound('not found: $m $p');
  }
}

class ZxTradeRecordedRequest {
  const ZxTradeRecordedRequest({
    required this.method,
    required this.path,
    this.query = const <String, String>{},
    this.body = const <String, dynamic>{},
    this.headers = const <String, String>{},
  });

  final String method;
  final String path;
  final Map<String, String> query;
  final Map<String, dynamic> body;
  final Map<String, String> headers;

  String? header(String name) => _headerOf(headers, name);
}

/// 运行时装配：真实 `ZxAppRuntime.inMemory` + 交易端点解析器 + 脚本化 HTTP。
class ZxTradeHarness {
  ZxTradeHarness({
    ZxTradeFixtureSender? sender,
    String? tenantId,
    ClockPort? clock,
    SyncLogger? logger,
  })  : sender = sender ?? ZxTradeFixtureSender(),
        logger = logger ?? MemorySyncLogger() {
    if (clock == null) {
      runtime = ZxAppRuntime.inMemory(
        apiConfig: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
        sender: this.sender,
        sessionStore: MemorySessionStorePort(
            initial: testSession(tenantId: tenantId ?? 't-1')),
      );
    } else {
      final net = MemoryNetworkStatusPort();
      final life = MemoryAppLifecyclePort();
      final kv = MemoryKeyValueStorePort();
      final sess = MemorySessionStorePort(
          initial: testSession(tenantId: tenantId ?? 't-1'));
      final tenant = ZxTenantRuntime();
      final client = ZxApiClient(
        config: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
        sessionStore: sess,
        sender: this.sender,
        clock: clock,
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
          clock: clock,
        ),
        clock: clock,
        logger: this.logger,
      );
      runtime = ZxAppRuntime(
        network: net,
        sessionStore: sess,
        lifecycle: life,
        logger: this.logger,
        kv: kv,
        apiClient: client,
        auth: auth,
        sync: service,
        tenantRuntime: tenant,
      );
    }
    ZxSyncBootstrap.setRuntimeForTest(runtime);
  }

  final ZxTradeFixtureSender sender;
  final SyncLogger logger;
  late final ZxAppRuntime runtime;

  ZxTradeApi get api => ZxTradeApi(client: runtime.apiClient);

  static void disposeHarness(ZxTradeHarness h) {
    ZxSyncBootstrap.resetForTest();
  }
}
