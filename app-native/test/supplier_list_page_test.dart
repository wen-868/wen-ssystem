/// 原生「供应商管理」列表页测试：真实列表接口、筛选/搜索、列表→详情与新增。

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/api/zx_master_api.dart';
import 'package:zxform_engine/src/render/zx_global_chip.dart';
import 'package:zxform_engine/src/render/zx_h5_svg_icon.dart';
import 'package:zxform_engine/src/render/zx_page_header.dart';
import 'package:zxform_engine/src/render/zx_supplier_list_page.dart';
import 'package:zxform_engine/src/render/zx_supplier_detail_page.dart';

import 'support/zx_master_fixture.dart';

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpPage(
  WidgetTester tester, {
  ValueChanged<ZxSupplierListRow>? onQueryPurchase,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: ZxSupplierListPage(
        api: fixtureMasterApi(),
        onQueryPurchase: onQueryPurchase,
      ),
      onGenerateRoute: (settings) {
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => Scaffold(
            body: Center(child: Text('route:${settings.name}')),
          ),
        );
      },
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
}

void main() {
  setUp(zxResetSupplierDemoData);

  testWidgets('真实列表：标题/搜索/状态筛选/汇总/卡片，点击进入详情，+进入新增', (tester) async {
    _setView(tester);
    await _pumpPage(tester);

    expect(find.text('供应商管理'), findsOneWidget);
    expect(find.byType(ZxPageHeader), findsOneWidget);
    expect(find.text('搜索供应商名称 / 商户ID / 联系人'), findsOneWidget);
    expect(find.text('全部'), findsOneWidget);
    expect(find.text('合作中'), findsWidgets);
    expect(find.text('已停用'), findsWidgets);
    expect(find.text('合作中供应商'), findsOneWidget);
    expect(find.text('2 家'), findsOneWidget);
    expect(find.text('当前筛选总数'), findsOneWidget);
    expect(find.text('3 条'), findsOneWidget);
    expect(find.text('供应商列表'), findsOneWidget);

    expect(find.text('贵州茅台酒厂集团电商平台'), findsOneWidget);
    expect(find.text('杭州华商供应链有限公司'), findsOneWidget);
    expect(find.text('义乌百汇商贸有限公司'), findsOneWidget);
    expect(find.text('月结5天'), findsWidgets);
    expect(find.text('累计采购'), findsNWidgets(3));
    expect(find.text('结算方式'), findsNWidgets(3));
    expect(find.text('最近采购'), findsNWidgets(3));
    expect(find.text('查价/进货'), findsNWidgets(3));

    final tabChips = find.byType(ZxGlobalChip);
    expect(tabChips, findsNWidgets(3));
    final widths = <double>[
      for (var i = 0; i < 3; i++) tester.getSize(tabChips.at(i)).width,
    ];
    expect(widths[1], moreOrLessEquals(widths[0], epsilon: 0.2));
    expect(widths[2], moreOrLessEquals(widths[0], epsilon: 0.2));

    // 「查价/进货」必须放在供应商信息主栏右侧，作为按钮而不是卡片底部小标签。
    final cardRect =
        tester.getRect(find.byKey(const ValueKey('supplier-card-2')));
    final queryRect =
        tester.getRect(find.byKey(const ValueKey('supplier-query-2')));
    expect(queryRect.left, greaterThan(cardRect.left + 50));
    expect(queryRect.right, closeTo(cardRect.right - 12.48, 1.2));
    expect(queryRect.center.dy, lessThan(cardRect.center.dy));
    expect(queryRect.width, closeTo(64, 0.2));
    expect(queryRect.height, closeTo(52, 0.2));
    expect(
      queryRect.width / queryRect.height,
      lessThan(1.5),
      reason: '查价/进货应为方形圆角操作块，不得退化为细长胶囊',
    );
    final queryDecoration = tester
        .widget<Container>(find
            .descendant(
              of: find.byKey(const ValueKey('supplier-query-2')),
              matching: find.byType(Container),
            )
            .first)
        .decoration as BoxDecoration;
    expect(queryDecoration.borderRadius, BorderRadius.circular(12.48));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('supplier-query-2')),
        matching: find.byWidgetPredicate((widget) =>
            widget is ZxH5SvgIcon &&
            widget.asset == 'assets/h5/icons/es-cart.svg'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('supplier-card-2')));
    await tester.pumpAndSettle();
    expect(
      find.text('route:/pages-sub/product/suppliers/detail?id=2'),
      findsOneWidget,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('supplier-list-add')));
    await tester.pumpAndSettle();
    expect(
      find.text('route:/pages-sub/product/suppliers/detail?id=new'),
      findsOneWidget,
    );
  });

  testWidgets('状态筛选走服务端真实 status；搜索 300ms 防抖并支持清除', (tester) async {
    _setView(tester);
    await _pumpPage(tester);

    await tester.tap(find.byKey(const ValueKey('supplier-list-tab-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('2 条'), findsOneWidget);
    expect(find.text('义乌百汇商贸有限公司'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('supplier-list-tab-0')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('1 条'), findsOneWidget);
    expect(find.text('义乌百汇商贸有限公司'), findsOneWidget);
    expect(find.text('贵州茅台酒厂集团电商平台'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('supplier-list-tab-all')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    await tester.enterText(
      find.byKey(const ValueKey('supplier-list-search')),
      '杭州',
    );
    await tester.pump(const Duration(milliseconds: 299));
    expect(find.text('3 条'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(find.text('1 条'), findsOneWidget);
    expect(find.text('杭州华商供应链有限公司'), findsOneWidget);
    expect(find.text('贵州茅台酒厂集团电商平台'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('supplier-list-clear')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('3 条'), findsOneWidget);
    expect(find.text('贵州茅台酒厂集团电商平台'), findsOneWidget);
  });

  testWidgets('供应商卡片“查价/进货”带当前供应商进入采购开单', (tester) async {
    _setView(tester);
    int? selectedId;
    String? selectedName;
    await _pumpPage(
      tester,
      onQueryPurchase: (row) {
        selectedId = row.id;
        selectedName = row.name;
      },
    );

    await tester.tap(find.byKey(const ValueKey('supplier-query-2')));
    await tester.pump();

    expect(selectedId, 2);
    expect(selectedName, isNotEmpty);
  });
}
