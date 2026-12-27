/// 原生「供应商管理」列表页测试：真实列表接口、筛选/搜索、列表→详情与新增。

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/render/zx_supplier_list_page.dart';
import 'package:zxform_engine/src/render/zx_supplier_detail_page.dart';

import 'support/zx_master_fixture.dart';

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpPage(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: ZxSupplierListPage(api: fixtureMasterApi()),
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

  testWidgets('真实列表：标题/搜索/状态筛选/汇总/卡片，点击进入详情，+进入新增',
      (tester) async {
    _setView(tester);
    await _pumpPage(tester);

    expect(find.text('供应商管理'), findsOneWidget);
    expect(find.text('搜索供应商名称 / 编码 / 联系人'), findsOneWidget);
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

  testWidgets('状态筛选走服务端真实 status；搜索 300ms 防抖并支持清除',
      (tester) async {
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
}
