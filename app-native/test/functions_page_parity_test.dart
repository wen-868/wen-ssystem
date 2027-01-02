import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_auth_service.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/render/zx_form_entry.dart';
import 'package:zxform_engine/src/render/zx_h5_svg_assets.dart';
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
  test('H5 SVG 紧凑弧线标志位完整解析，全部功能图标不截断不越界', () {
    expect(zxH5SvgAssets.length, greaterThan(100));
    for (final entry in zxH5SvgAssets.entries) {
      final bounds = ZxH5SvgIcon(asset: entry.key).debugAssetBounds();
      expect(bounds, isNotNull, reason: entry.key);
      expect(bounds!.width, greaterThan(2), reason: entry.key);
      expect(bounds.height, greaterThan(2), reason: entry.key);
      expect(bounds.left, greaterThanOrEqualTo(-2), reason: entry.key);
      expect(bounds.top, greaterThanOrEqualTo(-2), reason: entry.key);
      expect(bounds.right, lessThanOrEqualTo(26), reason: entry.key);
      expect(bounds.bottom, lessThanOrEqualTo(26), reason: entry.key);
    }

    final cart =
        ZxH5SvgIcon(asset: 'assets/h5/icons/fn-open.svg').debugAssetBounds()!;
    expect(cart.right, greaterThan(22));
    expect(cart.bottom, greaterThan(21));
  });

  testWidgets('功能页结构与 H5 390×844 实测几何一致，后台管理组不展示', (tester) async {
    await _pumpPage(tester);

    expect(find.text('功能'), findsOneWidget);
    expect(find.text('开单入口'), findsNothing);
    expect(find.text('高频功能'), findsNothing);
    expect(find.text('数据 · 工具'), findsOneWidget);
    expect(find.text('商品库存'), findsOneWidget);
    expect(find.text('客户会员'), findsOneWidget);
    expect(find.text('营销活动'), findsWidgets);
    expect(find.text('财务对账'), findsOneWidget);
    expect(find.text('其它表单'), findsNothing);
    expect(find.text('供应商'), findsNothing);
    expect(find.text('采购订单'), findsNothing);
    final searchDecorator = find.descendant(
      of: find.byKey(const ValueKey('function-search-input')),
      matching: find.byType(InputDecorator),
    );
    expect(searchDecorator, findsOneWidget);
    expect(
      tester.widget<InputDecorator>(searchDecorator).decoration.filled,
      isFalse,
    );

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
    expect(quick.left, moreOrLessEquals(23.45, epsilon: 0.5));
    expect(quick.top, moreOrLessEquals(135.77, epsilon: 0.5));
    expect(quick.width, moreOrLessEquals(85.775, epsilon: 0.5));
    expect(quick.height, moreOrLessEquals(78.32, epsilon: 0.5));

    final hot =
        tester.getRect(find.byKey(const ValueKey('function-entry-单据管理')));
    expect(hot.left, moreOrLessEquals(quick.left, epsilon: 0.05));
    expect(hot.width, moreOrLessEquals(quick.width, epsilon: 0.05));
    expect(hot.top, moreOrLessEquals(252.67, epsilon: 0.5));
    expect(hot.height, moreOrLessEquals(99.12, epsilon: 0.5));
    expect(
      hot.center.dx,
      moreOrLessEquals(quick.center.dx, epsilon: 0.05),
      reason: '开单入口与高频功能四列必须使用同一列中心',
    );

    final tool =
        tester.getRect(find.byKey(const ValueKey('function-entry-经营报表')));
    expect(tool.left, moreOrLessEquals(quick.left, epsilon: 0.05));
    expect(tool.width, moreOrLessEquals(quick.width, epsilon: 0.05));
    expect(tool.height, moreOrLessEquals(70, epsilon: 0.5));
    expect(tool.top, greaterThan(hot.bottom + 40));
  });

  testWidgets('功能页标题为固定通栏，列表滚动时标题不随屏移动', (tester) async {
    await _pumpPage(tester);
    final header = find.byKey(const ValueKey('function-page-header'));
    final quick = find.byKey(const ValueKey('function-entry-销售开单'));
    expect(header, findsOneWidget);
    final headerBefore = tester.getRect(header);
    final quickBefore = tester.getRect(quick);

    await tester.drag(
      find.descendant(
        of: find.byType(ZxFormEntryPage),
        matching: find.byType(SingleChildScrollView),
      ),
      const Offset(0, -420),
    );
    await tester.pumpAndSettle();

    final headerAfter = tester.getRect(header);
    expect(headerAfter.top, closeTo(headerBefore.top, 0.01));
    expect(headerAfter.bottom, closeTo(headerBefore.bottom, 0.01));
    expect(tester.getRect(quick).top, lessThan(quickBefore.top - 100));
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
    for (final visible in <String>['销售开单', '采购开单', '收银台', '退货单']) {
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
