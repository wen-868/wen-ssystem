import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_auth_service.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/render/zx_form_entry.dart';
import 'package:zxform_engine/src/render/zx_h5_svg_icon.dart';
import 'package:zxform_engine/src/render/zx_theme.dart';

class _StubAuthService extends ZxAuthService {
  _StubAuthService(this._state)
      : super(
          api: ZxApiClient(
            config: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
          ),
          sessionStore: MemorySessionStorePort(),
        );

  final ZxAuthState _state;

  @override
  ZxAuthState get state => _state;
}

ZxAuthService _signedInWith(List<String> permissions) {
  return _StubAuthService(
    ZxAuthState(
      phase: ZxAuthPhase.signedIn,
      user: ZxAuthUser(permissions: permissions),
    ),
  );
}

Future<void> _pumpPage(
  WidgetTester tester, {
  ZxAuthService? auth,
  void Function(String path)? onNavigate,
  bool settle = true,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ZxTheme.light,
      home: ZxFormEntryPage(
        onNavigate: onNavigate,
        authService: auth ??
            _StubAuthService(
              const ZxAuthState(phase: ZxAuthPhase.idle),
            ),
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

void main() {
  testWidgets('功能页结构与 H5 390×844 实测几何一致，后台管理组不展示', (tester) async {
    await _pumpPage(tester);

    expect(find.text('功能'), findsOneWidget);
    expect(find.text('开单入口'), findsOneWidget);
    expect(find.text('高频功能'), findsOneWidget);
    expect(find.text('数据 · 工具'), findsOneWidget);
    expect(find.text('商品库存'), findsOneWidget);
    expect(find.text('客户会员'), findsOneWidget);
    expect(find.text('营销活动'), findsWidgets);
    expect(find.text('财务对账'), findsOneWidget);
    expect(find.text('其它表单'), findsNothing);
    expect(find.text('供应商'), findsNothing);
    expect(find.text('采购订单'), findsNothing);

    for (final hidden in <String>[
      '门店组织',
      '系统设置',
      '岗位管理',
      '操作日志',
      '报表权限',
      '更多功能',
    ]) {
      expect(find.text(hidden), findsNothing, reason: hidden);
    }

    final quick =
        tester.getRect(find.byKey(const ValueKey('function-entry-销售开单')));
    expect(quick.left, moreOrLessEquals(30.09, epsilon: 3));
    expect(quick.top, moreOrLessEquals(174.36, epsilon: 3));
    expect(quick.width, moreOrLessEquals(79.33, epsilon: 3));
    expect(quick.height, moreOrLessEquals(84.08, epsilon: 3));

    final hot =
        tester.getRect(find.byKey(const ValueKey('function-entry-单据管理')));
    expect(hot.left, moreOrLessEquals(23.86, epsilon: 3));
    expect(hot.top, moreOrLessEquals(326.42, epsilon: 4));
    expect(hot.width, moreOrLessEquals(85.56, epsilon: 3));
    expect(hot.height, moreOrLessEquals(98.63, epsilon: 3));

    final tool =
        tester.getRect(find.byKey(const ValueKey('function-entry-经营报表')));
    expect(tool.width, moreOrLessEquals(85.56, epsilon: 3));
    expect(tool.height, moreOrLessEquals(70.25, epsilon: 3));
    expect(tool.top, greaterThan(hot.bottom + 40));
  });

  testWidgets('供应商管理从功能页进入列表页，不再直达详情，且无“其它表单”', (tester) async {
    final paths = <String>[];
    await _pumpPage(tester, onNavigate: paths.add);
    final tile = find.byKey(const ValueKey('function-entry-供应商管理'));
    expect(tile, findsOneWidget);
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pump();
    expect(paths, <String>['/pages-sub/product/suppliers/suppliers']);
    expect(paths.contains('/pages-sub/product/suppliers/detail'), isFalse);

    final assets = tester
        .widgetList<ZxH5SvgIcon>(find.byType(ZxH5SvgIcon))
        .map((e) => e.asset)
        .toList();
    expect(assets, contains('assets/h5/icons/fn-open.svg'));
    expect(assets, contains('assets/h5/icons/fn-supplier.svg'));
    expect(assets, contains('assets/h5/icons/fn-report.svg'));
  });

  testWidgets('搜索过滤与空态与 H5 一致，不添加 H5 不存在的空态图标', (tester) async {
    await _pumpPage(tester);
    await tester.enterText(
      find.byKey(const ValueKey('function-search-input')),
      '库存',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));

    expect(find.text('库存管理'), findsOneWidget);
    expect(find.text('库存报表'), findsOneWidget);
    expect(find.text('销售开单'), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('function-search-input')),
      '不存在',
    );
    await tester.pump();

    expect(find.text('未找到「不存在」相关功能'), findsOneWidget);
    expect(find.byIcon(Icons.search_off), findsNothing);
  });

  testWidgets('权限门按 H5 quick/entry gates 过滤，未登录时不裁剪', (tester) async {
    await _pumpPage(tester, auth: _signedInWith(const <String>[]));

    expect(find.byKey(const ValueKey('function-quick-card')), findsNothing);
    expect(
      find.byKey(const ValueKey('function-entry-优惠券')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('function-entry-库存管理')),
      findsOneWidget,
    );

    await _pumpPage(
      tester,
      auth: _signedInWith(const <String>['sale:create']),
    );
    final quick = find.byKey(const ValueKey('function-quick-card'));
    expect(quick, findsOneWidget);
    expect(
      find.descendant(of: quick, matching: find.text('销售开单')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: quick, matching: find.text('退货单')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: quick, matching: find.text('采购开单')),
      findsNothing,
    );

    await _pumpPage(
      tester,
      auth: _signedInWith(const <String>['*']),
    );
    for (final visible in <String>['销售开单', '采购开单', '收付款', '退货单']) {
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('function-quick-card')),
          matching: find.text(visible),
        ),
        findsOneWidget,
        reason: visible,
      );
    }
  });

  testWidgets('入场 zxCardIn 与按压缩放/透明度与 H5 对齐', (tester) async {
    await _pumpPage(tester, settle: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));

    final quickCard = find.byKey(const ValueKey('function-entry-销售开单'));
    final enterOpacity = tester.widget<Opacity>(
      find.ancestor(of: quickCard, matching: find.byType(Opacity)).first,
    );
    expect(enterOpacity.opacity, moreOrLessEquals(0.35, epsilon: 0.02));

    await tester.pump(const Duration(milliseconds: 140));
    final midOpacity = tester.widget<Opacity>(
      find.ancestor(of: quickCard, matching: find.byType(Opacity)).first,
    );
    expect(midOpacity.opacity, greaterThan(0.35));
    expect(midOpacity.opacity, lessThan(1));
    await tester.pumpAndSettle();

    final hot = find.byKey(const ValueKey('function-entry-单据管理'));
    final gesture = await tester.startGesture(tester.getCenter(hot));
    await tester.pump(const Duration(milliseconds: 140));
    final pressScale = tester.widget<AnimatedScale>(
      find.descendant(of: hot, matching: find.byType(AnimatedScale)).first,
    );
    expect(pressScale.scale, 0.94);
    await gesture.cancel();
    await tester.pumpAndSettle();
    final releasedScale = tester.widget<AnimatedScale>(
      find.descendant(of: hot, matching: find.byType(AnimatedScale)).first,
    );
    expect(releasedScale.scale, 1);

    final tile = find.byKey(const ValueKey('function-entry-经营报表'));
    final tileGesture = await tester.startGesture(tester.getCenter(tile));
    await tester.pump(const Duration(milliseconds: 140));
    final pressOpacity = tester.widget<AnimatedOpacity>(
      find.descendant(of: tile, matching: find.byType(AnimatedOpacity)).first,
    );
    expect(pressOpacity.opacity, 0.7);
    await tileGesture.cancel();
    await tester.pumpAndSettle();
  });

  testWidgets('功能页 390×844 视觉基线', (tester) async {
    await _pumpPage(tester);
    await expectLater(
      find.byType(ZxFormEntryPage),
      matchesGoldenFile('goldens/functions-page.png'),
    );
  });
}
