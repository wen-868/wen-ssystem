/// 原生「订单管理」页面级对齐测试（H5 `app-mobile/src/pages/orders/orders.vue`）。

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/form/order_manage_data.dart';
import 'package:zxform_engine/src/render/zx_orders_page.dart';

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpReady(
  WidgetTester tester, {
  List<ZxOrderManageItem>? items,
  int pageSize = 20,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: ZxOrdersPage(
      items: items,
      pageSize: pageSize,
      loadDelay: Duration.zero,
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 20));
  await tester.pumpAndSettle();
}

class _RouteObserver extends NavigatorObserver {
  final List<String?> names = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    names.add(route.settings.name);
    super.didPush(route, previousRoute);
  }
}

void main() {
  group('订单管理页面级对齐（H5 pages/orders/orders.vue）', () {
    testWidgets('订单管理：页头/三大分类/子标签/搜索/日期分节/卡片字段与统一流转链', (tester) async {
      _setView(tester);
      await _pumpReady(tester);

      // 页头
      expect(find.text('订单管理'), findsOneWidget);
      expect(find.text('筛选'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_left), findsOneWidget);
      // 三大分类
      expect(find.text('门店销售单据'), findsOneWidget);
      expect(find.text('即时零售单据'), findsOneWidget);
      expect(find.text('采购单据'), findsOneWidget);
      expect(find.text('销售单'), findsWidgets);
      expect(find.text('销售退货'), findsWidgets);
      expect(find.text('收款单'), findsWidgets);
      for (final sub in ['sale_bill', 'sale_return', 'sale_receipt']) {
        expect(find.byKey(ValueKey('orders-sub-$sub')), findsOneWidget);
      }
      expect(find.text('搜索订单号 / 客户 / 商品'), findsOneWidget);

      // 日期分节与首卡（UNPAID 销售单 Stage3 待收款）
      expect(find.text('12月23日 · 共 7 笔'), findsOneWidget);
      final firstCard =
          find.byKey(const ValueKey('orders-card-XS202612230001'));
      expect(firstCard, findsOneWidget);
      Finder inFirst(String text) =>
          find.descendant(of: firstCard, matching: find.text(text));
      expect(inFirst('兴盛超市'), findsOneWidget);
      expect(inFirst('门店批发'), findsOneWidget);
      expect(inFirst('待收款'), findsOneWidget);
      expect(inFirst('XS202612230001'), findsOneWidget);
      expect(inFirst('12月23日 11:20'), findsOneWidget);
      expect(inFirst('¥'), findsOneWidget);
      expect(inFirst('75'), findsOneWidget);
      // 销售：开单→拣货录入→配送→收款，stage3 前 3 步完成打勾
      for (final step in ['开单', '拣货录入', '配送', '收款']) {
        expect(inFirst(step), findsOneWidget);
      }
      expect(find.descendant(of: firstCard, matching: find.byIcon(Icons.check)),
          findsNWidgets(3));

      // 即时零售分类
      await tester.tap(find.byKey(const ValueKey('orders-cat-instant')));
      await tester.pumpAndSettle();
      expect(find.text('京东秒送'), findsWidgets);
      expect(find.text('美团'), findsWidgets);
      expect(find.text('饿了么'), findsWidgets);
      for (final channel in ['jd', 'mt', 'ele']) {
        expect(find.byKey(ValueKey('orders-sub-$channel')), findsOneWidget);
      }
      final instantCard =
          find.byKey(const ValueKey('orders-card-JD202612230001'));
      expect(instantCard, findsOneWidget);
      expect(find.descendant(of: instantCard, matching: find.text('京东秒送')),
          findsOneWidget);
      expect(find.descendant(of: instantCard, matching: find.text('待配送')),
          findsOneWidget);
      for (final step in ['接单', '配送', '完成']) {
        expect(find.descendant(of: instantCard, matching: find.text(step)),
            findsOneWidget);
      }

      // 采购分类
      await tester.tap(find.byKey(const ValueKey('orders-cat-purchase')));
      await tester.pumpAndSettle();
      expect(find.text('采购单'), findsWidgets);
      expect(find.text('采购退货'), findsWidgets);
      expect(find.text('付款单'), findsWidgets);
      for (final sub in [
        'purchase_order',
        'purchase_return',
        'purchase_payment'
      ]) {
        expect(find.byKey(ValueKey('orders-sub-$sub')), findsOneWidget);
      }
      final purchaseCard =
          find.byKey(const ValueKey('orders-card-CG202612230001'));
      expect(purchaseCard, findsOneWidget);
      expect(
          find.descendant(of: purchaseCard, matching: find.text('杭州华商供应链有限公司')),
          findsOneWidget);
      expect(find.descendant(of: purchaseCard, matching: find.text('待验收')),
          findsOneWidget);
      for (final step in ['采购单', '验收', '入库', '付款']) {
        // 「采购单」同时出现在渠道胶囊与首流程节点中（对齐 H5）
        expect(find.descendant(of: purchaseCard, matching: find.text(step)),
            findsWidgets);
      }
    });

    testWidgets('订单管理：子标签筛选与再次点击取消回到全部', (tester) async {
      _setView(tester);
      await _pumpReady(tester);

      expect(find.byKey(const ValueKey('orders-card-XS202612230001')),
          findsOneWidget);
      // 选择销售退货
      await tester.tap(find.byKey(const ValueKey('orders-sub-sale_return')));
      await tester.pumpAndSettle();
      final xtCard = find.byKey(const ValueKey('orders-card-XT202612230001'));
      expect(xtCard, findsOneWidget);
      // H5 CHANNEL_LABEL：销售退货渠道胶囊显示「门店零售」而非单据全名
      expect(find.descendant(of: xtCard, matching: find.text('门店零售')),
          findsOneWidget);
      expect(find.descendant(of: xtCard, matching: find.text('销售退货')),
          findsNothing);
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')),
          findsNothing);
      // 再次点击取消，回到该分类全部
      await tester.tap(find.byKey(const ValueKey('orders-sub-sale_return')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-XT202612230001')),
          findsOneWidget);

      // 即时零售按平台细分
      await tester.tap(find.byKey(const ValueKey('orders-cat-instant')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('orders-sub-jd')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('orders-card-JD202612230001')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-MT202612230001')),
          findsNothing);
      await tester.tap(find.byKey(const ValueKey('orders-sub-jd')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('orders-card-MT202612230001')),
          findsOneWidget);

      // 采购按类型筛选
      await tester.tap(find.byKey(const ValueKey('orders-cat-purchase')));
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('orders-sub-purchase_return')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('orders-card-CT202612230001')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-CG202612230001')),
          findsNothing);
    });

    testWidgets('订单管理：搜索 300ms 防抖、商品/客户/单号搜索与清除、空态', (tester) async {
      _setView(tester);
      await _pumpReady(tester);
      final searchField = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == '搜索订单号 / 客户 / 商品');

      // 输入后 250ms 内不触发重载
      await tester.enterText(searchField, 'XS202612230001');
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const ValueKey('orders-card-XS202612230002')),
          findsOneWidget);
      // 300ms 触发重载
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-XS202612230002')),
          findsNothing);

      // 清除后恢复全部
      await tester.tap(find.text('×'));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('orders-card-XS202612230002')),
          findsOneWidget);

      // 按商品搜索
      await tester.enterText(searchField, '飞天茅台');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-XS202612230002')),
          findsNothing);

      // 配送失败/拒收恢复提示（H5 resolveRecoveryEntry：随失败原因）
      await tester.enterText(searchField, 'XS202612210010');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      await tester.pumpAndSettle();
      final rejectedCard =
          find.byKey(const ValueKey('orders-card-XS202612210010'));
      expect(rejectedCard, findsOneWidget);
      expect(
          find.descendant(
              of: rejectedCard, matching: find.text('联系客服重新配送（客户拒收）')),
          findsOneWidget);
      expect(find.descendant(of: rejectedCard, matching: find.text('配送异常')),
          findsOneWidget);

      // 无结果空态
      await tester.enterText(searchField, '不存在订单');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('没有找到匹配的订单'), findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')),
          findsNothing);
    });

    testWidgets('订单管理：筛选面板、组内 OR/组间 AND、重置、角标与点击外部收起', (tester) async {
      _setView(tester);
      await _pumpReady(tester);
      double panelOpacity() => tester
          .widget<Opacity>(find.byKey(const ValueKey('orders-filter-opacity')))
          .opacity;
      expect(panelOpacity(), 0);
      double panelHeightFactor() => tester
          .widget<Align>(find.byKey(const ValueKey('orders-filter-size')))
          .heightFactor!;
      expect(panelHeightFactor(), 0);

      // 展开面板：300ms max-height / 220ms opacity
      await tester.tap(find.byKey(const ValueKey('orders-filter-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(panelOpacity() > 0 && panelOpacity() < 1, isTrue);
      await tester.pump(const Duration(milliseconds: 250));
      expect(panelOpacity(), closeTo(1, 0.01));
      expect(panelHeightFactor(), closeTo(1, 0.001));
      expect(find.text('筛选条件'), findsOneWidget);
      expect(find.text('订单状态'), findsOneWidget);
      expect(find.text('属性'), findsOneWidget);

      // 状态多选 OR：待收款 + 已收款
      await tester.tap(find.byKey(const ValueKey('orders-status-unpaid')));
      await tester.pump(const Duration(milliseconds: 20));
      expect(
          tester
              .widget<Text>(find.descendant(
                  of: find.byKey(const ValueKey('orders-filter-badge')),
                  matching: find.byType(Text)))
              .data,
          '1');
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-XS202612230004')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-XS202612230002')),
          findsNothing);

      await tester.tap(find.byKey(const ValueKey('orders-status-paid')));
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.byKey(const ValueKey('orders-card-XS202612230002')),
          findsOneWidget);

      // 属性组 AND：批发 仅保留批发单
      await tester.tap(find.byKey(const ValueKey('orders-attr-wholesale')));
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-XS202612230002')),
          findsNothing);

      // 重置清空状态/属性标签
      await tester.tap(find.byKey(const ValueKey('orders-filter-reset')));
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.byKey(const ValueKey('orders-filter-badge')), findsNothing);
      expect(find.byKey(const ValueKey('orders-card-XS202612230002')),
          findsOneWidget);

      // 点击面板外收起
      await tester.tap(find.text('订单管理'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(panelOpacity() > 0 && panelOpacity() < 1, isTrue);
      await tester.pump(const Duration(milliseconds: 250));
      expect(panelOpacity(), closeTo(0, 0.01));
      expect(panelHeightFactor(), 0);
    });

    testWidgets('订单管理：首载状态/加载更多/没有更多/下拉刷新/空态', (tester) async {
      _setView(tester);
      await tester.pumpWidget(const MaterialApp(
        home: ZxOrdersPage(loadDelay: Duration(milliseconds: 120)),
      ));
      await tester.pump();
      // 首载中不显示空态
      expect(find.text('没有找到匹配的订单'), findsNothing);
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')),
          findsNothing);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')),
          findsOneWidget);

      // 滚到底触发加载更多（第 2 页 2 条）
      final scrollable = find.descendant(
          of: find.byType(ListView), matching: find.byType(Scrollable));
      final scrollState = tester.state<ScrollableState>(scrollable);
      scrollState.position.jumpTo(scrollState.position.maxScrollExtent);
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('加载中...'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 140));
      await tester.pumpAndSettle();
      // 第 2 页 2 条仍不置 noMore（对齐 H5：按行数 < pageSize 判定），
      // 继续触底拉空页后出现「没有更多了」。
      expect(find.text('没有更多了'), findsNothing);
      scrollState.position.jumpTo(scrollState.position.maxScrollExtent);
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 140));
      await tester.pumpAndSettle();
      expect(find.text('没有更多了'), findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-XS202612180014')),
          findsOneWidget);

      // 下拉刷新回调重新加载
      final refresh =
          tester.widget<RefreshIndicator>(find.byType(RefreshIndicator));
      final future = refresh.onRefresh();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await future;
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')),
          findsOneWidget);

      // 空数据空态
      await tester.pumpWidget(MaterialApp(
        home: ZxOrdersPage(
            key: UniqueKey(), items: const [], loadDelay: Duration.zero),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pumpAndSettle();
      expect(find.text('没有找到匹配的订单'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    });

    testWidgets('订单管理：卡片点击详情导航、返回刷新并保留筛选', (tester) async {
      _setView(tester);
      final observer = _RouteObserver();
      await tester.pumpWidget(MaterialApp(
        navigatorObservers: [observer],
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(ctx).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        const ZxOrdersPage(loadDelay: Duration.zero),
                  ),
                ),
                child: const Text('打开订单管理'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('打开订单管理'));
      await tester.pumpAndSettle();

      // 开启筛选：待收款（角标 1），并收起面板
      await tester.tap(find.byKey(const ValueKey('orders-filter-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.byKey(const ValueKey('orders-status-unpaid')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.tap(find.text('订单管理'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byKey(const ValueKey('orders-filter-badge')), findsOneWidget);

      // 点击销售单卡片进入详情
      await tester
          .tap(find.byKey(const ValueKey('orders-card-XS202612230001')));
      await tester.pumpAndSettle();
      expect(find.text('销售单详情'), findsOneWidget);
      expect(find.text('兴盛超市'), findsOneWidget);
      expect(find.text('XS202612230001'), findsOneWidget);
      expect(
          observer.names.contains(
              '/pages-sub/order/sales/sale-detail?billNo=XS202612230001'),
          isTrue);

      // 返回：刷新列表并保留筛选（待收款角标仍在，已收款卡片仍被过滤）
      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pumpAndSettle();
      expect(find.text('订单管理'), findsOneWidget);
      expect(find.byKey(const ValueKey('orders-filter-badge')), findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-XS202612230001')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('orders-card-XS202612230002')),
          findsNothing);

      // 即时零售卡片点击提示即将开放（H5 行为）
      await tester.tap(find.byKey(const ValueKey('orders-cat-instant')));
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('orders-card-JD202612230001')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('该单据类型详情页即将开放'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('订单管理：页面/卡片入场动效时序与按压缩放', (tester) async {
      _setView(tester);
      await tester.pumpWidget(const MaterialApp(
        home: ZxOrdersPage(loadDelay: Duration.zero),
      ));
      await tester.pump();

      double opacityOf(String key) =>
          tester.widget<Opacity>(find.byKey(ValueKey('$key-opacity'))).opacity;
      double translateYOf(String key) => tester
          .widget<Transform>(find.byKey(ValueKey('$key-translate')))
          .transform
          .storage[13];

      // 页面 zxPageIn 与首卡 zxCardIn 初始态
      expect(opacityOf('page'), closeTo(0.35, 0.001));
      expect(opacityOf('card-XS202612230001'), closeTo(0.35, 0.03));
      expect(translateYOf('card-XS202612230001'), closeTo(8, 0.3));

      // 140ms：页面 opacity 处于过渡中
      await tester.pump(const Duration(milliseconds: 140));
      final mid = opacityOf('page');
      expect(mid > 0.35 && mid < 1, isTrue);

      // 60ms 错峰：首卡已推进，第二卡更靠后
      await tester.pump(const Duration(milliseconds: 60));
      final firstY = translateYOf('card-XS202612230001');
      final secondY = translateYOf('card-XS202612230002');
      expect(firstY < secondY, isTrue);
      expect(secondY > 0, isTrue);

      // 280ms 后页面与卡片均归位
      await tester.pump(const Duration(milliseconds: 100));
      expect(opacityOf('page'), closeTo(1, 0.01));
      await tester.pump(const Duration(milliseconds: 180));
      expect(opacityOf('card-XS202612230001'), closeTo(1, 0.01));
      expect(translateYOf('card-XS202612230001'), closeTo(0, 0.05));

      // 按压缩放：卡片 .985 / 筛选胶囊 .96 / 分类 .96 / 子标签 .96 / 筛选 chip .96
      final card = find.byKey(const ValueKey('orders-card-XS202612230001'));
      final cardScale =
          find.descendant(of: card, matching: find.byType(AnimatedScale));
      var gesture = await tester.startGesture(tester.getCenter(card));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.widget<AnimatedScale>(cardScale).scale, 0.985);
      await gesture.cancel();
      await tester.pump();

      final filterBtn = find.byKey(const ValueKey('orders-filter-button'));
      final filterScale =
          find.descendant(of: filterBtn, matching: find.byType(AnimatedScale));
      gesture = await tester.startGesture(tester.getCenter(filterBtn));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.widget<AnimatedScale>(filterScale).scale, 0.96);
      await gesture.cancel();
      await tester.pump();

      final cat = find.byKey(const ValueKey('orders-cat-store'));
      final catScale =
          find.descendant(of: cat, matching: find.byType(AnimatedScale));
      gesture = await tester.startGesture(tester.getCenter(cat));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.widget<AnimatedScale>(catScale).scale, 0.96);
      await gesture.cancel();
      await tester.pump();

      final sub = find.byKey(const ValueKey('orders-sub-sale_bill'));
      final subScale =
          find.descendant(of: sub, matching: find.byType(AnimatedScale));
      gesture = await tester.startGesture(tester.getCenter(sub));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.widget<AnimatedScale>(subScale).scale, 0.96);
      await gesture.cancel();
      await tester.pump();
    });

    testWidgets('订单管理视觉基线', (tester) async {
      _setView(tester);
      await tester.pumpWidget(const MaterialApp(
        home: ZxOrdersPage(loadDelay: Duration.zero),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(ZxOrdersPage),
        matchesGoldenFile('goldens/orders-manage.png'),
      );
    });
  });
}
