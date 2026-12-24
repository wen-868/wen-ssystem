import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_trade_api.dart';
import 'package:zxform_engine/src/form/doc_config.dart';
import 'package:zxform_engine/src/form/form_controller.dart';
import 'package:zxform_engine/src/form/order_manage_data.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/sync/sync_service.dart';

import 'zx_test_support.dart';

typedef ZxTradeOverride = Future<ZxHttpExchangeResponse> Function(
    ZxHttpExchangeRequest request);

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
    for (final it in zxDemoOrderManageItems.where((e) => e.billType == 'sale_bill')) {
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
    for (final it in zxDemoOrderManageItems.where((e) => e.billType == 'purchase_order')) {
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
    requests.add(ZxTradeRecordedRequest(
      method: request.method,
      path: request.uri.path,
      query: Map<String, String>.from(request.uri.queryParameters),
      body: body,
    ));
    final key = '${request.method} ${request.uri.path}';
    final custom = overrides[key];
    if (custom != null) return custom(request);
    return respond(request, body);
  }

  Future<ZxHttpExchangeResponse> respond(
    ZxHttpExchangeRequest request, [Map<String, dynamic>? decodedBody]) async {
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
        final id = int.tryParse(p.substring('/api/admin/products/'.length)) ?? 0;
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
        final no = Uri.decodeComponent(p.substring('/api/store/sale-bills/'.length));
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
      if (p.startsWith('/api/admin/purchase-orders/')) {
        final no = Uri.decodeComponent(p.substring('/api/admin/purchase-orders/'.length));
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
      return _notFound('not found: $m $p');
    }

    if (m == 'POST') {
      if (p == '/api/store/sale-bills') {
        _seq++;
        final no = 'XS20261225${_seq.toString().padLeft(4, '0')}';
        created.add(no);
        final items = (body['items'] as List?) ?? const <dynamic>[];
        double total = 0;
        for (final it in items) {
          if (it is Map) total += (it['subtotalAmount'] as num?)?.toDouble() ?? 0;
        }
        return _ok(<String, dynamic>{
          'billNo': no,
          'storeId': body['storeId'] ?? 1001,
          'businessStatus': 'CREATED',
          'collectionStatus': 'UNPAID',
          'receivableAmount': total,
          'receivedAmount': 0,
          'items': items,
        });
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
        // 真实后端 POST /api/admin/purchase-orders 返回 { purchaseNo }（无 orderNo）。
        return _ok(<String, dynamic>{'purchaseNo': no});
      }
      if (p.startsWith('/api/admin/purchase-orders/') && p.endsWith('/submit')) {
        final no = Uri.decodeComponent(p.substring(
            '/api/admin/purchase-orders/'.length, p.length - '/submit'.length));
        return _ok(<String, dynamic>{'orderNo': no, 'orderStatus': 'PENDING'});
      }
      if (p == '/api/admin/purchase-in-stocks') {
        _seq++;
        final no = 'RK20261225${_seq.toString().padLeft(4, '0')}';
        created.add(no);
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
  });

  final String method;
  final String path;
  final Map<String, String> query;
  final Map<String, dynamic> body;
}

/// 运行时装配：真实 `ZxAppRuntime.inMemory` + 交易端点解析器 + 脚本化 HTTP。
class ZxTradeHarness {
  ZxTradeHarness({ZxTradeFixtureSender? sender})
      : sender = sender ?? ZxTradeFixtureSender() {
    runtime = ZxAppRuntime.inMemory(
      apiConfig: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
      sender: this.sender,
      sessionStore: MemorySessionStorePort(initial: testSession()),
    );
    ZxSyncBootstrap.setRuntimeForTest(runtime);
  }

  final ZxTradeFixtureSender sender;
  late final ZxAppRuntime runtime;

  ZxTradeApi get api => ZxTradeApi(client: runtime.apiClient);

  static void disposeHarness(ZxTradeHarness h) {
    ZxSyncBootstrap.resetForTest();
  }
}
