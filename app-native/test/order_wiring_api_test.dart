/// 订单管理 / 只读详情 API 适配层契约测试。
///
/// 全部走 `ZxApiClient → ZxOrderApi → ZxOrderFixtureSender`（后端契约 JSON），
/// 断言端点、查询参数、字段映射与各单据类型详情。

import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_order_api.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';

import 'support/zx_order_fixture.dart';
import 'support/zx_test_support.dart';

class _ApiEnv {
  _ApiEnv({Map<String, Future<ZxHttpExchangeResponse> Function(ZxHttpExchangeRequest)>? overrides})
      : sender = ZxOrderFixtureSender(overrides: overrides) {
    store = MemorySessionStorePort(initial: testSession());
    client = ZxApiClient(
      config: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
      sessionStore: store,
      sender: sender,
    );
    api = ZxOrderApi(client: client);
  }

  final ZxOrderFixtureSender sender;
  late final MemorySessionStorePort store;
  late final ZxApiClient client;
  late final ZxOrderApi api;
}

void main() {
  group('订单管理列表 API（H5 orders.vue 同源端点）', () {
    test('store 全部：bills/history + 门店销售单补 customerType + 退货/收款独立接口', () async {
      final env = _ApiEnv();
      final rows = await env.api.fetchOrderList(category: 'store', pageSize: 20);
      final paths = env.sender.seen;
      expect(paths.any((s) => s.startsWith('GET /api/admin/bills/history')), isTrue);
      expect(paths.any((s) => s.startsWith('GET /api/store/sale-bills')), isTrue);
      expect(paths.any((s) => s.startsWith('GET /api/store/sale-returns')), isTrue);
      expect(paths.any((s) => s.startsWith('GET /api/admin/receipts')), isTrue);
      expect(paths.any((s) => s.startsWith('GET /api/admin/purchase-orders')), isFalse);

      expect(rows.first.billNo, 'XS202612230001');
      expect(rows.first.billType, 'sale_bill');
      expect(rows.first.partyName, '兴盛超市');
      expect(rows.first.amount, 75);
      expect(rows.any((r) => r.billNo == 'XS202612230001' && r.customerType == 'WHOLESALE'),
          isTrue);
      expect(rows.any((r) => r.billNo == 'XS202612230002' && r.customerType == 'RETAIL'),
          isTrue);
      // 收款单、销售退货来自各自独立端点。
      expect(rows.any((r) => r.billNo == 'SK202612230001' && r.billType == 'sale_receipt'),
          isTrue);
      expect(rows.any((r) => r.billNo == 'XT202612230001' && r.billType == 'sale_return'),
          isTrue);
      // 合并结果按 createdAt 倒序。
      final sorted = [...rows]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      expect(rows.map((e) => e.billNo).toList(), sorted.map((e) => e.billNo).toList());
    });

    test('store 子标签：sale_return 走 /store/sale-returns，sale_bill 走 /store/sale-bills 并保留失败态', () async {
      final env = _ApiEnv();
      final returns = await env.api.fetchOrderList(
          category: 'store', billType: 'sale_return', pageSize: 20);
      expect(returns.length, 4);
      expect(returns.first.billNo, 'XT202612230001');
      expect(returns.first.billType, 'sale_return');
      expect(returns.first.partyName, '张先生');
      expect(returns.first.amount, 6);
      expect(returns.first.status, 'PENDING');

      final bills = await env.api.fetchOrderList(
          category: 'store', billType: 'sale_bill', pageSize: 20);
      expect(bills.length, 14);
      expect(bills.first.billNo, 'XS202612230001');
      expect(bills.first.customerType, 'WHOLESALE');
      expect(bills.first.status, 'UNPAID');
      // 拒收失败态保留（businessStatus=REJECTED 覆盖收款态）。
      final rejected = bills.firstWhere((b) => b.billNo == 'XS202612210010');
      expect(rejected.status, 'REJECTED');
      expect(env.sender.seen.any((s) => s.contains('/api/store/sale-bills') && s.contains('page=1')), isTrue);
    });

    test('store 子标签：sale_receipt 走 /admin/receipts', () async {
      final env = _ApiEnv();
      final rows = await env.api.fetchOrderList(
          category: 'store', billType: 'sale_receipt', pageSize: 20);
      expect(rows.length, 4);
      expect(rows.first.billNo, 'SK202612230001');
      expect(rows.first.partyName, '兴盛超市');
      expect(rows.first.amount, 75);
      expect(rows.first.status, 'PAID');
      expect(env.sender.seen.any((s) => s.startsWith('GET /api/admin/receipts?')), isTrue);
    });

    test('instant：/admin/instant-retail/orders，按平台过滤并读取真实 orderStatus/receiverName', () async {
      final env = _ApiEnv();
      final rows = await env.api.fetchOrderList(
          category: 'instant', platform: 'jd', pageSize: 20);
      expect(rows.length, 4);
      expect(rows.every((r) => r.billType == 'instant' && r.platform == 'jd'), isTrue);
      final first = rows.firstWhere((r) => r.billNo == 'JD202612230001');
      expect(first.partyName, '张先生');
      expect(first.amount, 27);
      expect(first.status, 'ACCEPTED');
      expect(env.sender.seen.any((s) => s.contains('/api/admin/instant-retail/orders') && s.contains('platform=jd')),
          isTrue);
    });

    test('purchase 全部：历史聚合 + /admin/purchase-returns（裸数组）+ /admin/payments-new', () async {
      final env = _ApiEnv();
      final rows = await env.api.fetchOrderList(category: 'purchase', pageSize: 20);
      expect(env.sender.seen.any((s) => s.startsWith('GET /api/admin/purchase-returns')), isTrue);
      expect(env.sender.seen.any((s) => s.startsWith('GET /api/admin/payments-new')), isTrue);
      expect(rows.any((r) => r.billNo == 'CG202612230001' && r.billType == 'purchase_order' && r.status == 'PENDING'),
          isTrue);
      expect(rows.any((r) => r.billNo == 'CT202612230001' && r.billType == 'purchase_return' && r.status == 'PENDING'),
          isTrue);
      expect(rows.any((r) => r.billNo == 'FK202612230001' && r.billType == 'purchase_payment' && r.amount == 180),
          isTrue);
    });

    test('关键词只传后端支持的接口：history / store sale-bills', () async {
      final env = _ApiEnv();
      final rows = await env.api.fetchOrderList(
          category: 'store', keyword: 'XS202612230002', pageSize: 20);
      expect(env.sender.seen.any((s) => s.startsWith('GET /api/admin/bills/history?keyword=XS202612230002')), isTrue);
      expect(rows.where((r) => r.billType == 'sale_bill').map((e) => e.billNo).toList(), ['XS202612230002']);
    });

    test('分页：page/pageSize 原样传给后端，空页返回空列表', () async {
      final env = _ApiEnv();
      final page1 = await env.api.fetchOrderList(category: 'store', pageSize: 5);
      expect(page1.length, greaterThan(0));
      expect(env.sender.seen.any((s) => s.contains('/api/admin/bills/history?page=1&pageSize=5')), isTrue);
      final page5 = await env.api.fetchOrderList(category: 'store', page: 5, pageSize: 5);
      expect(page5, isEmpty);
    });
  });

  group('各单据只读详情 API（H5 loadDocumentDetail 同源端点）', () {
    test('sale_ticket：/store/sale-bills/:billNo 主表 + 单位链快照明细', () async {
      final env = _ApiEnv();
      final d = await env.api.fetchOrderDetail('sale_ticket', 'XS202612230001');
      expect(env.sender.seen.last, 'GET /api/store/sale-bills/XS202612230001');
      expect(d.docKey, 'sale_ticket');
      expect(d.billNo, 'XS202612230001');
      expect(d.customerName, '兴盛超市');
      expect(d.status, 'UNPAID');
      expect(d.amount, 75);
      expect(d.orderDate, '2026-12-23');
      expect(d.items.length, 1);
      final it = d.items.single;
      expect(it.skuId, '10001');
      expect(it.skuName, '飞天茅台 53度 2026年 原箱');
      expect(it.spec, '500ml×6瓶/箱');
      expect(it.unitPrice, 12.5);
      expect(it.inputUnit, '箱');
      expect(it.inputQty, 1);
      expect(it.mainUnit, '瓶');
      expect(it.baseQty, 6);
      expect(it.units.length, 2);
      expect(d.flowStage, 1);
    });

    test('sale_order：/admin/orders/:orderNo 主表 + 真实明细行', () async {
      final env = _ApiEnv();
      final d = await env.api.fetchOrderDetail('sale_order', 'ORD202612230001');
      expect(env.sender.seen.last, 'GET /api/admin/orders/ORD202612230001');
      expect(d.customerName, '张先生');
      expect(d.status, 'PENDING');
      expect(d.confirmed, isFalse);
      expect(d.amount, 27);
      expect(d.orderDate, '2026-12-23');
      expect(d.items.length, 2);
      expect(d.items[0].skuId, '10001');
      expect(d.items[0].inputQty, 2);
      expect(d.items[0].unitPrice, 12.5);
      expect(d.items[0].amount, 25);
      expect(d.items[1].skuName, '农夫山泉 550ml×24');
      expect(d.items[1].amount, 2);
    });

    test('sale_return：/store/sale-returns/:returnNo', () async {
      final env = _ApiEnv();
      final d = await env.api.fetchOrderDetail('sale_return', 'XT202612230001');
      expect(env.sender.seen.last, 'GET /api/store/sale-returns/XT202612230001');
      expect(d.customerName, '张先生');
      expect(d.status, 'PENDING');
      expect(d.sourceBillNo, 'XS202612220002');
      expect(d.amount, 6);
      expect(d.items.length, 1);
      expect(d.items.single.skuId, '10002');
      expect(d.items.single.inputUnit, '瓶');
      expect(d.items.single.inputQty, 2);
    });

    test('sale_receipt：/admin/receipts/:receiptNo（含 writeoffs 关联源单）', () async {
      final env = _ApiEnv();
      final d = await env.api.fetchOrderDetail('sale_receipt', 'SK202612230001');
      expect(env.sender.seen.last, 'GET /api/admin/receipts/SK202612230001');
      expect(d.customerName, '兴盛超市');
      expect(d.amount, 75);
      expect(d.paymentMethod, 'CASH');
      expect(d.orderDate, '2026-12-23');
      expect(d.writeoffs.length, 1);
      expect(d.writeoffs.single.no, 'XS202612230001');
      expect(d.writeoffs.single.amount, 75);
    });

    test('pur_order：/admin/purchase-orders/:orderNo（camelCase 详情 + 单位链）', () async {
      final env = _ApiEnv();
      final d = await env.api.fetchOrderDetail('pur_order', 'CG202612230001');
      expect(env.sender.seen.last, 'GET /api/admin/purchase-orders/CG202612230001');
      expect(d.supplierName, '杭州华商供应链有限公司');
      expect(d.status, 'PENDING');
      expect(d.confirmed, isFalse);
      expect(d.deliveryDate, '2026-12-25');
      expect(d.amount, 180);
      expect(d.items.length, 1);
      expect(d.items.single.skuId, '10001');
      expect(d.items.single.inputQty, 1);
      expect(d.items.single.mainUnit, '瓶');
      expect(d.items.single.units.length, 2);
      expect(d.flowStage, 1);
    });

    test('pur_return：/admin/purchase-returns/:returnNo（snake_case）', () async {
      final env = _ApiEnv();
      final d = await env.api.fetchOrderDetail('pur_return', 'CT202612230001');
      expect(env.sender.seen.last, 'GET /api/admin/purchase-returns/CT202612230001');
      expect(d.supplierName, '杭州华商供应链有限公司');
      expect(d.status, 'PENDING');
      expect(d.sourceBillNo, 'CG202612230001');
      expect(d.amount, 12);
      expect(d.items.length, 1);
      expect(d.items.single.skuId, '10001');
    });

    test('pur_payment：/admin/payments-new/:paymentNo（含 writeoffs 关联源单）', () async {
      final env = _ApiEnv();
      final d = await env.api.fetchOrderDetail('pur_payment', 'FK202612230001');
      expect(env.sender.seen.last, 'GET /api/admin/payments-new/FK202612230001');
      expect(d.supplierName, '杭州华商供应链有限公司');
      expect(d.amount, 180);
      expect(d.paymentMethod, 'CASH');
      expect(d.writeoffs.length, 1);
      expect(d.writeoffs.single.no, 'CG202612230001');
      expect(d.writeoffs.single.amount, 180);
    });

    test('404：后端无此单据时抛出可识别的 404（不伪造详情）', () async {
      final env = _ApiEnv();
      await expectLater(
        env.api.fetchOrderDetail('sale_ticket', 'NOPE-001'),
        throwsA(isA<ZxApiException>()
            .having((e) => e.httpStatus, 'httpStatus', 404)
            .having((e) => e.isUnauthorized, 'isUnauthorized', isFalse)),
      );
      await expectLater(
        env.api.fetchOrderDetail('pur_order', 'NOPE-002'),
        throwsA(isA<ZxApiException>().having((e) => e.httpStatus, 'httpStatus', 404)),
      );
    });

    test('空单号与未知单据类型：不发请求、抛业务错误', () async {
      final env = _ApiEnv();
      await expectLater(
        env.api.fetchOrderDetail('sale_ticket', '  '),
        throwsA(isA<ZxApiException>().having((e) => e.code, 'code', 'EMPTY_BILL_NO')),
      );
      expect(env.sender.seen, isEmpty);
      await expectLater(
        env.api.fetchOrderDetail('unknown_doc', 'X1'),
        throwsA(isA<ZxApiException>().having((e) => e.code, 'code', 'UNSUPPORTED_DOC_TYPE')),
      );
      expect(env.sender.seen, isEmpty);
    });
  });
}
