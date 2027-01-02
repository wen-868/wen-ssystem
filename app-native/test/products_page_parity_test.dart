import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_shell_api.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/pages/zx_main_shell.dart';
import 'package:zxform_engine/src/render/zx_theme.dart';

import 'support/zx_test_support.dart';

ZxShellApi _shellApi(ScriptedHttpSender sender) {
  return ZxShellApi(
    client: ZxApiClient(
      config: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
      sessionStore: MemorySessionStorePort(initial: testSession()),
      sender: sender,
      idGenerator: SequenceIdGenerator(),
      clock: FixedClockPort(DateTime.utc(2026, 12, 28)),
    ),
  );
}

Map<String, dynamic> _productRow(
  int skuId,
  int spuId,
  String name,
  int categoryId, {
  required String spec,
  required double retail,
  required double wholesale,
  required double qty,
}) {
  return <String, dynamic>{
    'skuId': skuId,
    'spuId': spuId,
    'productName': name,
    'skuName': spec,
    'categoryId': categoryId,
    'barcode': '69$skuId',
    'retailPrice': '$retail',
    'wholesalePrice': '$wholesale',
    'availableQty': qty,
  };
}

List<Map<String, dynamic>> _productRows() {
  return <Map<String, dynamic>>[
    _productRow(
      101,
      201,
      '飞天茅台 53度 2026年 原箱',
      11,
      spec: '500ml×6瓶/箱',
      retail: 1280,
      wholesale: 1200,
      qty: 120,
    ),
    _productRow(
      102,
      202,
      '低库存商品',
      11,
      spec: '500ml',
      retail: 12.5,
      wholesale: 11.5,
      qty: 5,
    ),
    _productRow(
      103,
      203,
      '缺货商品',
      12,
      spec: '330ml',
      retail: 3,
      wholesale: 2.7,
      qty: 0,
    ),
    _productRow(
      104,
      204,
      '休闲商品甲',
      20,
      spec: '原味',
      retail: 8.5,
      wholesale: 7.5,
      qty: 30,
    ),
  ];
}

List<Map<String, dynamic>> _categories() {
  return <Map<String, dynamic>>[
    <String, dynamic>{'id': 10, 'name': '酒水饮料'},
    <String, dynamic>{'id': 11, 'name': '白酒', 'parentId': 10},
    <String, dynamic>{'id': 12, 'name': '啤酒', 'parentId': 10},
    <String, dynamic>{'id': 20, 'name': '休闲食品'},
  ];
}

ScriptedHttpSender _sender({
  Completer<ZxHttpExchangeResponse>? productsGate,
  bool failCategories = false,
}) {
  final records = _productRows();
  return ScriptedHttpSender((request) async {
    switch (request.uri.path) {
      case '/api/admin/products/categories':
        if (failCategories) {
          return envelopeResponse(500, code: '500', msg: '分类服务暂不可用');
        }
        return envelopeResponse(200, data: <String, dynamic>{
          'list': _categories(),
        });
      case '/api/admin/products/by-barcode':
        return envelopeResponse(200, data: <String, dynamic>{
          'record': _productRow(
            999,
            201,
            '条码命中商品',
            11,
            spec: '500ml',
            retail: 5.5,
            wholesale: 4.5,
            qty: 2,
          ),
        });
      case '/api/store/products':
        if (productsGate != null) return productsGate.future;
        final keyword =
            (request.uri.queryParameters['keyword'] ?? '').trim().toLowerCase();
        final categoryRaw = request.uri.queryParameters['categoryId'];
        final categoryId =
            categoryRaw == null ? null : int.tryParse(categoryRaw);
        final filtered = records.where((row) {
          if (categoryId != null && row['categoryId'] != categoryId) {
            return false;
          }
          if (keyword.isNotEmpty) {
            final hay =
                '${row['productName']} ${row['skuName']} ${row['barcode']}'
                    .toLowerCase();
            if (!hay.contains(keyword)) return false;
          }
          return true;
        }).toList(growable: false);
        return envelopeResponse(200, data: <String, dynamic>{
          'records': filtered,
        });
      default:
        return envelopeResponse(404, code: '404', msg: 'not found');
    }
  });
}

Future<void> _pumpProducts(
  WidgetTester tester, {
  required ScriptedHttpSender sender,
  List<String>? paths,
  int pageSize = 20,
  bool settle = true,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ZxTheme.light,
      home: Scaffold(
        body: ZxProductsPage(
          onNavigate: paths == null ? (_) {} : paths.add,
          api: _shellApi(sender),
          pageSize: pageSize,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  if (settle) {
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
  }
}

void main() {
  testWidgets('商品页 390×844：页头/搜索/分类/右侧操作行/商品卡几何与样式对齐 H5', (tester) async {
    final paths = <String>[];
    await _pumpProducts(tester, sender: _sender(), paths: paths);

    final header =
        tester.getRect(find.byKey(const ValueKey('products-page-header')));
    expect(header.left, 0);
    expect(header.top, 0);
    expect(header.width, 390);
    expect(header.height, moreOrLessEquals(45.76, epsilon: 0.05));

    final search =
        tester.getRect(find.byKey(const ValueKey('products-search-bar')));
    expect(search.left, moreOrLessEquals(14.56, epsilon: 0.05));
    expect(search.top, moreOrLessEquals(56.16, epsilon: 0.05));
    expect(search.width, moreOrLessEquals(360.88, epsilon: 0.1));
    expect(search.height, moreOrLessEquals(43.68, epsilon: 0.05));

    final scan =
        tester.getRect(find.byKey(const ValueKey('products-search-scan')));
    expect(scan.width, moreOrLessEquals(37.44, epsilon: 0.05));
    expect(scan.height, moreOrLessEquals(37.44, epsilon: 0.05));

    final side =
        tester.getRect(find.byKey(const ValueKey('products-category-all')));
    expect(side.left, 0);
    expect(side.width, moreOrLessEquals(79.04, epsilon: 0.05));

    final action =
        tester.getRect(find.byKey(const ValueKey('products-action-card-0')));
    expect(action.left, moreOrLessEquals(91.52, epsilon: 0.1));
    expect(action.top, moreOrLessEquals(110.24, epsilon: 0.1));
    expect(action.width, moreOrLessEquals(89.79, epsilon: 0.2));
    expect(action.height, moreOrLessEquals(45.76, epsilon: 0.05));

    final card =
        tester.getRect(find.byKey(const ValueKey('products-card-101')));
    expect(card.left, moreOrLessEquals(91.52, epsilon: 0.1));
    expect(card.width, moreOrLessEquals(286.0, epsilon: 0.2));
    expect(card.height, moreOrLessEquals(95, epsilon: 0.05));
    expect(card.top, moreOrLessEquals(168.48, epsilon: 0.9));

    final image =
        tester.getRect(find.byKey(const ValueKey('products-card-image-101')));
    expect(image.width, moreOrLessEquals(58.24, epsilon: 0.05));
    expect(image.height, moreOrLessEquals(58.24, epsilon: 0.05));

    final surface = tester.widget<Container>(
      find.byKey(const ValueKey('products-card-surface-101')),
    );
    final decoration = surface.decoration! as BoxDecoration;
    expect(decoration.color, Colors.white);
    expect(
      (decoration.borderRadius! as BorderRadius).topLeft.x,
      moreOrLessEquals(16.64, epsilon: 0.01),
    );
    expect(decoration.boxShadow, hasLength(2));
    expect(decoration.boxShadow![0].offset.dy,
        moreOrLessEquals(4.16, epsilon: 0.01));
    expect(
      decoration.boxShadow![0].blurRadius,
      moreOrLessEquals(12.48, epsilon: 0.01),
    );

    expect(find.text('500ml×6瓶/箱'), findsOneWidget);
    expect(find.text('批 ¥1200'), findsOneWidget);
    expect(find.text('零 ¥1280'), findsOneWidget);
    final retailText = tester.widget<Text>(find.text('零 ¥1280'));
    expect(retailText.style?.decoration, isNot(TextDecoration.lineThrough));

    final stockOk = tester.widget<Text>(find.text('库 120'));
    final stockLow = tester.widget<Text>(find.text('库 5'));
    final stockOut = tester.widget<Text>(find.text('库 0'));
    expect(stockOk.style?.color, ZxColors.gray500);
    expect(stockOk.style?.fontWeight, FontWeight.w400);
    expect(stockLow.style?.color, ZxColors.warning);
    expect(stockLow.style?.fontWeight, FontWeight.w700);
    expect(stockOut.style?.color, ZxColors.danger);
    expect(stockOut.style?.fontWeight, FontWeight.w700);

    await tester.tap(find.byKey(const ValueKey('products-card-101')));
    await tester.pump();
    expect(paths, <String>['/pages/products/product-detail?id=201']);
  });

  testWidgets('分类父子树：箭头展开不改筛选、父/子项按真实 categoryId 请求并更新选中态', (tester) async {
    final sender = _sender();
    await _pumpProducts(tester, sender: sender);

    expect(find.text('白酒'), findsNothing);
    expect(find.text('啤酒'), findsNothing);
    final before = sender.requests
        .where((r) => r.uri.path == '/api/store/products')
        .length;

    await tester.tap(
      find.byKey(const ValueKey('products-category-toggle-10')),
    );
    await tester.pump(const Duration(milliseconds: 260));
    expect(find.text('白酒'), findsOneWidget);
    expect(find.text('啤酒'), findsOneWidget);
    expect(
      sender.requests.where((r) => r.uri.path == '/api/store/products').length,
      before,
    );
    final rotation = tester.widget<AnimatedRotation>(
      find.descendant(
        of: find.byKey(const ValueKey('products-category-toggle-10')),
        matching: find.byType(AnimatedRotation),
      ),
    );
    expect(rotation.turns, 0.25);

    await tester.tap(find.byKey(const ValueKey('products-category-10')));
    await tester.pump();
    await tester.pump();
    var request =
        sender.requests.where((r) => r.uri.path == '/api/store/products').last;
    expect(request.uri.queryParameters['categoryId'], '10');
    expect(find.text('飞天茅台 53度 2026年 原箱'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('products-category-11')));
    await tester.pump();
    await tester.pump();
    request =
        sender.requests.where((r) => r.uri.path == '/api/store/products').last;
    expect(request.uri.queryParameters['categoryId'], '11');
    expect(find.text('飞天茅台 53度 2026年 原箱'), findsOneWidget);
    expect(find.text('缺货商品'), findsNothing);

    final activeLabel = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('products-category-11')),
        matching: find.text('白酒'),
      ),
    );
    expect(activeLabel.style?.color, ZxColors.primary);
    expect(activeLabel.style?.fontWeight, FontWeight.w700);

    Color bg(String label) => tester
        .widget<Container>(
          find.byKey(ValueKey('products-category-bg-$label')),
        )
        .color!;
    expect(bg('全部'), Colors.transparent);
    expect(bg('酒水饮料'), Colors.transparent);
    expect(bg('白酒'), Colors.white);
    expect(bg('啤酒'), Colors.transparent);
    expect(bg('休闲食品'), Colors.transparent);
  });

  testWidgets('加载态延迟 220ms 出现；空列表显示 H5 空态与 39.52 图标', (tester) async {
    final gate = Completer<ZxHttpExchangeResponse>();
    await _pumpProducts(
      tester,
      sender: _sender(productsGate: gate),
      settle: false,
    );
    expect(find.text('加载中...'), findsNothing);

    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump();
    expect(find.text('加载中...'), findsOneWidget);

    gate.complete(envelopeResponse(200, data: const <String, dynamic>{
      'records': <dynamic>[],
    }));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('加载中...'), findsNothing);
    expect(find.text('暂无商品数据'), findsOneWidget);
    final icon = find.byKey(const ValueKey('products-empty-icon'));
    expect(icon, findsOneWidget);
    expect(tester.getSize(icon), const Size(39.52, 39.52));
  });

  testWidgets('403 映射无权限文案并可重试恢复', (tester) async {
    var calls = 0;
    final sender = ScriptedHttpSender((request) async {
      if (request.uri.path == '/api/admin/products/categories') {
        return envelopeResponse(200, data: <String, dynamic>{
          'list': _categories(),
        });
      }
      if (request.uri.path == '/api/store/products') {
        calls++;
        if (calls == 1) {
          return envelopeResponse(403, code: '403', msg: '权限不足');
        }
        return envelopeResponse(200, data: <String, dynamic>{
          'records': <dynamic>[_productRows().first],
        });
      }
      return envelopeResponse(404, code: '404', msg: 'not found');
    });
    await _pumpProducts(tester, sender: sender);
    expect(find.text('无权限查看商品数据，请联系管理员授权'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('products-error-retry')));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    expect(find.text('飞天茅台 53度 2026年 原箱'), findsOneWidget);
    expect(find.text('无权限查看商品数据，请联系管理员授权'), findsNothing);
  });

  testWidgets('超时映射 H5 文案', (tester) async {
    final timeoutSender = ScriptedHttpSender((request) async {
      if (request.uri.path == '/api/admin/products/categories') {
        return envelopeResponse(200, data: const <String, dynamic>{
          'list': <dynamic>[],
        });
      }
      if (request.uri.path == '/api/store/products') {
        return envelopeResponse(504, code: '504', msg: '请求超时');
      }
      return envelopeResponse(404, code: '404', msg: 'not found');
    });
    await _pumpProducts(tester, sender: timeoutSender);
    expect(find.text('加载超时，请检查网络后重试'), findsOneWidget);
  });

  testWidgets('分类接口失败不阻断真实商品列表', (tester) async {
    await _pumpProducts(tester, sender: _sender(failCategories: true));
    expect(find.text('飞天茅台 53度 2026年 原箱'), findsOneWidget);
    expect(find.text('商品加载失败，请重试'), findsNothing);
    expect(find.text('全部'), findsOneWidget);
  });

  testWidgets('搜索输入/清除走真实 keyword 请求，清除后恢复全量', (tester) async {
    final sender = _sender();
    await _pumpProducts(tester, sender: sender);
    final input = find.byKey(const ValueKey('products-search-input'));
    final before = sender.requests
        .where((r) => r.uri.path == '/api/store/products')
        .length;

    await tester.enterText(input, '休闲');
    await tester.pump();
    expect(find.byKey(const ValueKey('products-search-clear')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      sender.requests.where((r) => r.uri.path == '/api/store/products').length,
      before,
    );
    // 无需按键盘搜索键，停止输入 300ms 后自动按 keyword 请求并展示结果。
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    var request =
        sender.requests.where((r) => r.uri.path == '/api/store/products').last;
    expect(request.uri.queryParameters['keyword'], '休闲');
    expect(find.text('休闲商品甲'), findsOneWidget);
    expect(find.text('飞天茅台 53度 2026年 原箱'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('products-search-clear')));
    await tester.pump();
    await tester.pump();
    request =
        sender.requests.where((r) => r.uri.path == '/api/store/products').last;
    expect(request.uri.queryParameters.containsKey('keyword'), isFalse);
    expect(find.text('休闲商品甲'), findsOneWidget);
    expect(find.text('飞天茅台 53度 2026年 原箱'), findsOneWidget);
    expect(find.byKey(const ValueKey('products-search-clear')), findsNothing);
  });

  testWidgets('扫码命中直接进详情；未命中提示「未找到该条码商品」且保留列表', (tester) async {
    final paths = <String>[];
    const channel = MethodChannel('com.zhixiang.zxform_engine/platform');
    var barcodeHit = true;
    final base = _sender();
    final sender = ScriptedHttpSender((request) async {
      if (request.uri.path == '/api/admin/products/by-barcode') {
        if (barcodeHit) return base.send(request);
        return envelopeResponse(200, data: const <String, dynamic>{
          'record': null,
        });
      }
      return base.send(request);
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'scan') {
        return <String, dynamic>{
          'codes': <String>['690123'],
          'code': '690123',
          'format': 'CODE_128',
          'formats': <String>['CODE_128'],
          'source': 'preview',
        };
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    await _pumpProducts(tester, sender: sender, paths: paths);
    await tester.tap(find.byKey(const ValueKey('products-search-scan')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
    expect(paths, <String>['/pages/products/product-detail?id=201']);
    expect(find.byType(AlertDialog), findsNothing);

    barcodeHit = false;
    await tester.tap(find.byKey(const ValueKey('products-search-scan')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
    expect(find.text('未找到该条码商品'), findsOneWidget);
    expect(find.text('飞天茅台 53度 2026年 原箱'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('zxCardIn 入场与卡片/操作/分类/扫码/新增按压反馈对齐 H5', (tester) async {
    await _pumpProducts(tester, sender: _sender(), settle: false);
    await tester.pump(const Duration(milliseconds: 1));

    final card = find.byKey(const ValueKey('products-card-101'));
    final opacity = tester.widget<Opacity>(
      find.ancestor(of: card, matching: find.byType(Opacity)).first,
    );
    expect(opacity.opacity, lessThan(0.7));
    await tester.pump(const Duration(milliseconds: 650));

    Future<void> expectPressScale(Finder finder, double expected) async {
      final gesture = await tester.startGesture(tester.getCenter(finder));
      await tester.pump(const Duration(milliseconds: 140));
      final scale = tester
          .widget<AnimatedScale>(
            find
                .descendant(of: finder, matching: find.byType(AnimatedScale))
                .first,
          )
          .scale;
      expect(scale, expected);
      await gesture.cancel();
      await tester.pump(const Duration(milliseconds: 140));
    }

    await expectPressScale(
      find.byKey(const ValueKey('products-card-101')),
      0.985,
    );
    await expectPressScale(
      find.byKey(const ValueKey('products-action-card-0')),
      0.985,
    );
    await expectPressScale(
      find.byKey(const ValueKey('products-category-all')),
      0.985,
    );
    await expectPressScale(
      find.byKey(const ValueKey('products-search-scan')),
      0.88,
    );
    await expectPressScale(
      find.byKey(const ValueKey('products-header-add')),
      0.9,
    );
  });

  testWidgets('选择商品模式保留原回传行为并补 H5 选择成功提示/扫光', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final sender = _sender();
    List<int>? pickedQtys;
    await tester.pumpWidget(
      MaterialApp(
        theme: ZxTheme.light,
        home: Scaffold(
          body: ZxProductsPage(
            onNavigate: (_) {},
            selectionMode: true,
            api: _shellApi(sender),
            onConfirm: (_, qtys) => pickedQtys = qtys,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    expect(find.text('建议核价'), findsNothing);
    expect(find.text('选好了'), findsOneWidget);

    // H5 选择模式完整复用搜索与分类，而不是只展示旧 demo 清单。
    await tester.enterText(
      find.byKey(const ValueKey('products-search-input')),
      '低库存',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('低库存商品'), findsOneWidget);
    expect(find.text('飞天茅台 53度 2026年 原箱'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('products-search-clear')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('飞天茅台 53度 2026年 原箱'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('products-category-toggle-10')),
    );
    await tester.pump(const Duration(milliseconds: 180));
    await tester.tap(find.byKey(const ValueKey('products-category-11')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('飞天茅台 53度 2026年 原箱'), findsOneWidget);
    expect(find.text('休闲商品甲'), findsNothing);

    await tester.tap(find.text('飞天茅台 53度 2026年 原箱'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('+1'), findsOneWidget);
    expect(find.byKey(const ValueKey('products-sweep-101-1')), findsOneWidget);
    expect(find.text('1 种 · 1 件'), findsOneWidget);

    await tester.tap(find.text('选好了'));
    await tester.pump();
    expect(pickedQtys, <int>[1]);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('商品页 390×844 视觉基线', (tester) async {
    await _pumpProducts(tester, sender: _sender());
    await expectLater(
      find.byType(ZxProductsPage),
      matchesGoldenFile('goldens/products-page.png'),
    );
  });
}
