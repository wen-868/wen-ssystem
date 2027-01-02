/// 原生「会员管理」列表页测试：真实接口、汇总、筛选/搜索、重复标签消除与导航。

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/render/zx_global_chip.dart';
import 'package:zxform_engine/src/render/zx_member_detail_page.dart';
import 'package:zxform_engine/src/render/zx_member_list_page.dart';
import 'package:zxform_engine/src/render/zx_page_header.dart';

import 'support/zx_master_fixture.dart';
import 'support/zx_test_support.dart';

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpPage(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: ZxMemberListPage(api: fixtureMasterApi()),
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
  setUp(zxResetMemberDemoData);

  testWidgets('真实列表：统一标签/真实汇总/卡片只显示一个客户类型徽标/无数据来源文案',
      (tester) async {
    _setView(tester);
    await _pumpPage(tester);

    expect(find.text('会员管理'), findsOneWidget);
    expect(find.byType(ZxPageHeader), findsOneWidget);
    expect(find.text('搜索客户名称 / 联系人 / 手机号 / 卡号'), findsOneWidget);
    expect(find.text('会员总数'), findsOneWidget);
    expect(find.text('3 人'), findsOneWidget);
    expect(find.text('批发客户'), findsWidgets);
    expect(find.text('1 家'), findsOneWidget);
    expect(find.text('零售客户'), findsWidgets);
    expect(find.text('2 人'), findsOneWidget);
    expect(find.text('储值余额合计'), findsOneWidget);
    expect(find.text('¥150.5'), findsWidgets);
    expect(find.text('会员列表'), findsOneWidget);
    expect(find.text('共 3 条'), findsOneWidget);
    expect(find.text('数据来源：真实在线数据'), findsNothing);
    expect(find.textContaining('在线'), findsNothing);
    expect(find.textContaining('本地'), findsNothing);

    final tabChips = find.byType(ZxGlobalChip);
    expect(tabChips, findsNWidgets(3));
    // 顶部筛选胶囊不覆写尺寸/字号，必须直接继承主题中心的全局胶囊规格。
    for (final chip in tester.widgetList<ZxGlobalChip>(tabChips)) {
      expect(chip.height, isNull);
      expect(chip.fontSize, isNull);
    }
    final widths = <double>[
      for (var i = 0; i < 3; i++) tester.getSize(tabChips.at(i)).width,
    ];
    expect(widths[1], moreOrLessEquals(widths[0], epsilon: 0.2));
    expect(widths[2], moreOrLessEquals(widths[0], epsilon: 0.2));

    // 批发客户卡片：只保留标题右侧一个「批发客户」徽标，底部不再重复客户类型标签。
    final wholesaleCard =
        find.byKey(const ValueKey('member-card-2'));
    expect(wholesaleCard, findsOneWidget);
    expect(
      find.descendant(of: wholesaleCard, matching: find.text('批发客户')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: wholesaleCard, matching: find.text('零售客户')),
      findsNothing,
    );
    // 其余可见标签只允许真实业务状态：余额、冻结；不含重复客户类型。
    expect(
      find.descendant(of: wholesaleCard, matching: find.text('余额 ¥0.00')),
      findsNothing,
    );

    final retailCard = find.byKey(const ValueKey('member-card-3'));
    expect(
      find.descendant(of: retailCard, matching: find.text('银牌会员')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: retailCard, matching: find.text('余额 ¥150.5')),
      findsOneWidget,
    );

    await tester.tap(retailCard);
    await tester.pumpAndSettle();
    expect(
      find.text('route:/pages-sub/marketing/member/member-detail?id=3'),
      findsOneWidget,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('member-list-add')));
    await tester.pumpAndSettle();
    expect(
      find.text('route:/pages-sub/marketing/member/member-detail?new=1'),
      findsOneWidget,
    );
  });

  testWidgets('关键词 300ms 防抖且由服务端筛选，清除后恢复全量', (tester) async {
    _setView(tester);
    await _pumpPage(tester);

    await tester.enterText(
      find.byKey(const ValueKey('member-list-search')),
      '张',
    );
    await tester.pump(const Duration(milliseconds: 299));
    expect(find.text('共 3 条'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(find.text('共 1 条'), findsOneWidget);
    expect(find.text('张先生'), findsOneWidget);
    expect(find.text('默认批发客户'), findsNothing);
    expect(find.text('默认零售客户'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('member-list-clear')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('共 3 条'), findsOneWidget);
    expect(find.text('默认批发客户'), findsOneWidget);
  });

  testWidgets('全部/批发客户/零售客户按 H5 同口径筛选已加载记录', (tester) async {
    _setView(tester);
    await _pumpPage(tester);

    await tester.tap(find.byKey(const ValueKey('member-list-tab-WHOLESALE')));
    await tester.pump();
    expect(find.text('默认批发客户'), findsOneWidget);
    expect(find.text('张先生'), findsNothing);
    expect(find.text('默认零售客户'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('member-list-tab-RETAIL')));
    await tester.pump();
    expect(find.text('默认批发客户'), findsNothing);
    expect(find.text('张先生'), findsOneWidget);
    expect(find.text('默认零售客户'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('member-list-tab-all')));
    await tester.pump();
    expect(find.text('张先生'), findsOneWidget);
    expect(find.text('默认批发客户'), findsOneWidget);
    expect(find.text('默认零售客户'), findsOneWidget);
  });

  testWidgets('403 显示无权限且不误展示空列表', (tester) async {
    _setView(tester);
    final api = fixtureMasterApi(override: {
      'GET /api/store/members/manage': (_) async =>
          envelopeResponse(403, code: 'FORBIDDEN', msg: '无权限'),
    });
    await tester.pumpWidget(
      MaterialApp(home: ZxMemberListPage(api: api)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('当前账号无权限查看会员列表'), findsOneWidget);
    expect(find.text('暂无会员数据'), findsNothing);
  });
}
