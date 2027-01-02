import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_shell_api.dart';
import 'package:zxform_engine/src/form/purchase_fulfillment_state.dart';
import 'package:zxform_engine/src/pages/zx_main_shell.dart';
import 'package:zxform_engine/src/render/zx_doc_page.dart';
import 'package:zxform_engine/src/render/zx_theme.dart';
import 'package:zxform_engine/src/sync/sync_service.dart';

import 'support/zx_test_support.dart';

void main() {
  test('采购订单真实流转解析：DRAFT→PENDING→APPROVED→入库→付款→完成', () {
    var state = resolveZxPurchaseFlow(hasOrder: false);
    expect(state.nextAction, ZxPurchaseFlowAction.createOrder);
    expect(state.actionLabel, '完成开单');

    state = resolveZxPurchaseFlow(hasOrder: true, orderStatus: 'DRAFT');
    expect(state.nextAction, ZxPurchaseFlowAction.submitOrder);
    expect(state.actionLabel, '提交验收');

    state = resolveZxPurchaseFlow(hasOrder: true, orderStatus: 'PENDING');
    expect(state.uiStage, 1);
    expect(state.nextAction, ZxPurchaseFlowAction.approveOrder);
    expect(state.actionLabel, '确认验收');

    state = resolveZxPurchaseFlow(hasOrder: true, orderStatus: 'APPROVED');
    expect(state.uiStage, 2);
    expect(state.nextAction, ZxPurchaseFlowAction.inStock);
    expect(state.actionLabel, '采购入库');

    state = resolveZxPurchaseFlow(
      hasOrder: true,
      orderStatus: 'APPROVED',
      warehouseStatus: 'FULL',
      payableAmount: 180,
      paidAmount: 0,
      unpaidAmount: 180,
    );
    expect(state.uiStage, 3);
    expect(state.nextAction, ZxPurchaseFlowAction.goPayment);
    expect(state.actionLabel, '去付款');

    state = resolveZxPurchaseFlow(
      hasOrder: true,
      orderStatus: 'COMPLETED',
      warehouseStatus: 'FULL',
      payableAmount: 180,
      paidAmount: 180,
      unpaidAmount: 0,
    );
    expect(state.nextAction, isNull);
    expect(state.actionLabel, '已完成');
  });

  test('采购入库仅提交真实剩余量（totalBottleQty - inStockedQty）', () {
    final payload = purchaseInStockRemainingPayload(<dynamic>[
      <String, dynamic>{
        'skuId': 10001,
        'totalBottleQty': 6,
        'inStockedQty': 2,
      },
      <String, dynamic>{
        'skuId': 10002,
        'totalBottleQty': 4,
        'inStockedQty': 4,
      },
    ]);
    expect(payload, hasLength(1));
    expect(payload.first['skuId'], 10001);
    expect(payload.first['bottleQty'], 4);
    expect(payload.first['inputQty'], 4);
    expect(
      derivePurchaseWarehouseStatus(<dynamic>[
        <String, dynamic>{'totalBottleQty': 6, 'inStockedQty': 2},
      ]),
      'PARTIAL',
    );
    expect(
      derivePurchaseWarehouseStatus(<dynamic>[
        <String, dynamic>{'totalBottleQty': 6, 'inStockedQty': 6},
      ]),
      'FULL',
    );
    expect(
      derivePurchaseWarehouseStatus(<dynamic>[
        <String, dynamic>{'totalBottleQty': 6, 'inStockedQty': 0},
      ]),
      '',
    );
  });

  testWidgets('首页销售单「去处理」收款阶段直达统一收银台，不再停在详情', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final sender = ScriptedHttpSender((req) async {
      switch (req.uri.path) {
        case '/api/store/dashboard':
          return envelopeResponse(200, data: <String, dynamic>{
            'todayOrderCount': 1,
            'todaySalesAmount': 75,
            'monthSalesAmount': 75,
            'monthOrderCount': 1,
            'monthProfit': 10,
            'pendingDeliveryCount': 0,
            'pendingPickupCount': 0,
            'pendingPaymentCount': 1,
            'completedTodayCount': 0,
          });
        case '/api/admin/dashboard/todos':
          return envelopeResponse(200, data: <String, dynamic>{
            'total': 0,
            'items': const <dynamic>[],
          });
        case '/api/admin/dashboard/sales-trend-daily':
          return envelopeResponse(200, data: const <dynamic>[]);
        case '/api/admin/orders':
          return envelopeResponse(200, data: const <dynamic>[]);
        case '/api/store/sale-bills':
          return envelopeResponse(200, data: <dynamic>[
            <String, dynamic>{
              'billNo': 'XS202612230001',
              'partyName': '兴盛超市',
              'customerType': 'WHOLESALE',
              'receivableAmount': 75,
              'receivedAmount': 0,
              'unreceivedAmount': 75,
              'businessStatus': 'CREATED',
              'collectionStatus': 'UNPAID',
              'createdAt': '2026-12-23 11:20:00',
            },
          ]);
        case '/api/store/sale-bills/fulfillment/queue':
          return envelopeResponse(200, data: <String, dynamic>{
            'total': 1,
            'page': 1,
            'pageSize': 100,
            'records': <dynamic>[
              <String, dynamic>{
                'billNo': 'XS202612230001',
                'fulfillmentStatus': 'COLLECTION_PENDING',
              },
            ],
          });
        case '/api/store/sale-bills/XS202612230001/fulfillment':
          return envelopeResponse(200, data: <String, dynamic>{
            'bill': <String, dynamic>{
              'billNo': 'XS202612230001',
              'fulfillmentStatus': 'COLLECTION_PENDING',
              'businessStatus': 'CREATED',
              'collectionStatus': 'UNPAID',
              'receivableAmount': 75,
              'unreceivedAmount': 75,
            },
            'items': const <dynamic>[],
            'events': const <dynamic>[],
          });
        case '/api/store/sale-bills/XS202612230001':
          return envelopeResponse(200, data: <String, dynamic>{
            'billNo': 'XS202612230001',
            'customerId': 1,
            'customerName': '兴盛超市',
            'customerType': 'WHOLESALE',
            'storeId': 1,
            'businessStatus': 'CREATED',
            'collectionStatus': 'UNPAID',
            'receivableAmount': 75,
            'receivedAmount': 0,
            'unreceivedAmount': 75,
            'createdAt': '2026-12-23 11:20:00',
            'items': <dynamic>[
              <String, dynamic>{
                'skuId': 10001,
                'skuName': '飞天茅台 53度 2026年 原箱',
                'totalBottleQty': 1,
                'unitPrice': 75,
                'subtotalAmount': 75,
                'inputUnit': '瓶',
                'inputQty': 1,
                'mainUnit': '瓶',
                'mainFactor': 1,
                'baseQty': 1,
              },
            ],
          });
        default:
          return envelopeResponse(404, code: '404', msg: 'not found');
      }
    });
    final runtime = ZxAppRuntime.inMemory(
      apiConfig: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
      sender: sender,
    );
    addTearDown(runtime.dispose);
    addTearDown(ZxSyncBootstrap.resetForTest);
    await runtime.sessionStore.save(testSession(tenantId: 't-1'));
    ZxSyncBootstrap.setRuntimeForTest(runtime);

    await tester.pumpWidget(
      MaterialApp(
        theme: ZxTheme.light,
        home: ZxMainShell(
          shellApi: ZxShellApi(client: runtime.apiClient),
          authService: runtime.auth,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(const Duration(milliseconds: 300));

    final action = find.byKey(
      const ValueKey('home-order-process-XS202612230001'),
    );
    expect(action, findsOneWidget);
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byType(ZxDocPage), findsOneWidget);
    // 首页订单进度当前处于收款阶段：点击「去处理」直接进入收银台。
    expect(find.text('收银台'), findsOneWidget);
    expect(find.textContaining('收款 ¥'), findsOneWidget);
    expect(find.text('完成收款'), findsNothing);
    expect(find.text('销售单'), findsNothing);
    expect(find.byKey(const ValueKey('doc-back')), findsOneWidget);
  });
}
