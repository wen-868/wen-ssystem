import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_auth_service.dart';
import 'package:zxform_engine/src/api/zx_shell_api.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/pages/zx_main_shell.dart';
import 'package:zxform_engine/src/render/zx_h5_svg_icon.dart';
import 'package:zxform_engine/src/render/zx_theme.dart';
import 'package:zxform_engine/src/sync/sync_service.dart';

import 'support/zx_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('底栏与 H5 app-tab-bar 同一套图标、尺寸与 AI 呼吸环', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = MemorySessionStorePort(initial: testSession());
    final client = ZxApiClient(
      config: const ZxApiConfig(baseUrl: 'https://api.example.test'),
      sessionStore: store,
      sender: ScriptedHttpSender((req) async {
        return envelopeResponse(404, code: '404', msg: 'not found');
      }),
      idGenerator: SequenceIdGenerator(),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ZxTheme.light,
        home: ZxMainShell(
          initialTab: ZxTab.functions,
          shellApi: ZxShellApi(client: client),
          authService: ZxAuthService(api: client, sessionStore: store),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    final tabBar = find.byKey(const ValueKey('native-tabbar'));
    expect(tabBar, findsOneWidget);
    // 底栏为不透明悬浮胶囊：内容延伸到下方，不使用透明/毛玻璃效果。
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.extendBody, isTrue);
    expect(
      find.ancestor(of: tabBar, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
    final tabBarWidget = tester.widget<Container>(tabBar);
    final decoration = tabBarWidget.decoration as BoxDecoration?;
    expect(decoration, isNotNull);
    final chrome = ZxThemeCenter.tokens.pageChrome;
    expect(decoration!.color, chrome.navigationBackground);
    expect(decoration.color!.a, 1.0);
    expect(
      (decoration.borderRadius! as BorderRadius).topLeft.x,
      moreOrLessEquals(chrome.navigationRadius, epsilon: 0.01),
    );
    expect(
        (decoration.border! as Border).top.width, chrome.navigationBorderWidth);
    expect(
        (decoration.border! as Border).top.color, chrome.navigationBorderColor);
    expect(decoration.boxShadow, isNotEmpty);
    expect(tabBarWidget.clipBehavior, Clip.antiAlias);
    final rect = tester.getRect(tabBar);
    expect(
      rect.left,
      moreOrLessEquals(chrome.navigationMarginHorizontal, epsilon: 0.1),
    );
    expect(
      rect.right,
      moreOrLessEquals(
        390 - chrome.navigationMarginHorizontal,
        epsilon: 0.1,
      ),
    );
    // 胶囊含 1.04 边框与 3.12 上下内边距，总高 66.56；内容区仍为 58.24。
    expect(
      rect.height,
      moreOrLessEquals(
        chrome.navigationContentHeight +
            chrome.navigationPaddingVertical * 2 +
            chrome.navigationBorderWidth * 2,
        epsilon: 0.2,
      ),
    );

    final aiButton = find.byKey(const ValueKey('native-ai-button'));
    expect(tester.getSize(aiButton), const Size(54.08, 54.08));
    expect(find.byKey(const ValueKey('native-ai-ring')), findsOneWidget);
    final aiText = tester.widget<Text>(
      find.descendant(of: aiButton, matching: find.text('AI')),
    );
    expect(aiText.style?.fontSize, 17.68);
    expect(aiText.style?.fontWeight, FontWeight.w800);
    expect(
      tester.getCenter(aiButton).dx,
      moreOrLessEquals(rect.center.dx, epsilon: 0.5),
    );
    expect(
      tester.getCenter(aiButton).dy,
      moreOrLessEquals(rect.center.dy, epsilon: 0.5),
    );

    final functionTab =
        tester.getRect(find.byKey(const ValueKey('native-tab-functions')));
    final functionIcon = tester.getRect(
      find.byKey(const ValueKey('native-tab-icon-功能')),
    );
    final functionLabel = tester.getRect(
      find.byKey(const ValueKey('native-tab-label-功能')),
    );
    expect(
      functionIcon.center.dx,
      moreOrLessEquals(functionTab.center.dx, epsilon: 0.5),
    );
    expect(
      functionLabel.center.dx,
      moreOrLessEquals(functionTab.center.dx, epsilon: 0.5),
    );
    expect(
      (functionIcon.top + functionLabel.bottom) / 2,
      moreOrLessEquals(functionTab.center.dy, epsilon: 0.5),
    );

    expect(
      find.descendant(
        of: tabBar,
        matching: find.byIcon(Icons.auto_awesome),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: tabBar,
        matching: find.byIcon(Icons.bar_chart),
      ),
      findsNothing,
    );

    final svgIcons = tester
        .widgetList<ZxH5SvgIcon>(
          find.descendant(of: tabBar, matching: find.byType(ZxH5SvgIcon)),
        )
        .map((e) => e.asset)
        .toList();
    expect(svgIcons, contains('assets/h5/tabbar/home.svg'));
    expect(svgIcons, contains('assets/h5/tabbar/product.svg'));

    final images = tester
        .widgetList<Image>(
          find.descendant(of: tabBar, matching: find.byType(Image)),
        )
        .map((e) => (e.image as AssetImage).assetName)
        .toList();
    expect(images, contains('assets/h5/tabbar/functions-active.png'));
    expect(images, contains('assets/h5/tabbar/user.png'));

    await tester.tap(find.byKey(const ValueKey('native-tab-products')));
    await tester.pump();
    final switched = tester
        .widgetList<ZxH5SvgIcon>(
          find.descendant(of: tabBar, matching: find.byType(ZxH5SvgIcon)),
        )
        .map((e) => e.asset)
        .toList();
    expect(switched, contains('assets/h5/tabbar/product-active.svg'));
    expect(switched, contains('assets/h5/tabbar/home.svg'));

    final pressed = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('native-tab-products'))),
    );
    await tester.pump(const Duration(milliseconds: 120));
    final scales = tester
        .widgetList<AnimatedScale>(
          find.descendant(
            of: find.byKey(const ValueKey('native-tab-products')),
            matching: find.byType(AnimatedScale),
          ),
        )
        .map((e) => e.scale)
        .toList();
    expect(scales, contains(0.88));
    await pressed.cancel();
    await tester.pump();
  });

  testWidgets('AI 输入框悬浮在底栏上方，不被底栏遮挡', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final sender = ScriptedHttpSender((req) async {
      return envelopeResponse(404, code: '404', msg: 'not found');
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
          initialTab: ZxTab.ai,
          shellApi: ZxShellApi(client: runtime.apiClient),
          authService: runtime.auth,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));
    await tester.pump(const Duration(milliseconds: 360));

    final input = find.byKey(const ValueKey('ai-input-box'));
    final footer = find.byKey(const ValueKey('ai-footer'));
    final tabBar = find.byKey(const ValueKey('native-tabbar'));
    expect(input, findsOneWidget);
    expect(footer, findsOneWidget);
    expect(tabBar, findsOneWidget);

    final inputRect = tester.getRect(input);
    final footerRect = tester.getRect(footer);
    final tabRect = tester.getRect(tabBar);
    expect(inputRect.top, greaterThanOrEqualTo(0));
    expect(footerRect.bottom, lessThanOrEqualTo(tabRect.top));
  });

  testWidgets('AI 输入栏在键盘升起过程中连续上移，不因底栏安全区切换而弹跳', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final sender = ScriptedHttpSender((req) async {
      return envelopeResponse(404, code: '404', msg: 'not found');
    });
    final runtime = ZxAppRuntime.inMemory(
      apiConfig: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
      sender: sender,
    );
    addTearDown(runtime.dispose);
    addTearDown(ZxSyncBootstrap.resetForTest);
    await runtime.sessionStore.save(testSession(tenantId: 't-1'));
    ZxSyncBootstrap.setRuntimeForTest(runtime);

    final keyboardHeights = <double>[0, 12, 24, 50, 80, 120, 240];
    final footerBottoms = <double>[];
    final tabTops = <double>[];
    for (final keyboard in keyboardHeights) {
      final safeBottom = 24.0;
      final visibleBottomSafe =
          (safeBottom - keyboard).clamp(0.0, safeBottom).toDouble();
      await tester.pumpWidget(
        MaterialApp(
          theme: ZxTheme.light,
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(390, 844),
              padding: EdgeInsets.only(bottom: visibleBottomSafe),
              viewPadding: EdgeInsets.only(bottom: safeBottom),
              viewInsets: EdgeInsets.only(bottom: keyboard),
            ),
            child: ZxMainShell(
              initialTab: ZxTab.ai,
              shellApi: ZxShellApi(client: runtime.apiClient),
              authService: runtime.auth,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 360));
      await tester.pump(const Duration(milliseconds: 360));

      final footer = tester.getRect(find.byKey(const ValueKey('ai-footer')));
      final tabBar =
          tester.getRect(find.byKey(const ValueKey('native-tabbar')));
      footerBottoms.add(footer.bottom);
      tabTops.add(tabBar.top);
      expect(
        footer.bottom,
        lessThan(844 - keyboard),
        reason: '键盘 $keyboard 时输入栏必须位于键盘顶部之上',
      );
    }

    // 底栏安全区高度不随键盘变化，底栏胶囊不应整体下沉。
    for (final top in tabTops) {
      expect(top, moreOrLessEquals(tabTops.first, epsilon: 0.1));
    }
    // 键盘尚未越过悬浮底栏时，输入栏保持在底栏上方同一位置。
    for (var i = 0; i <= 4; i++) {
      expect(
        footerBottoms[i],
        moreOrLessEquals(footerBottoms.first, epsilon: 0.2),
        reason: '键盘 ${keyboardHeights[i]} 时输入栏不应提前下移或上跳',
      );
    }
    // 越过底栏后只随键盘连续上移，任何一步都不能反向弹回。
    for (var i = 1; i < footerBottoms.length; i++) {
      expect(
        footerBottoms[i],
        lessThanOrEqualTo(footerBottoms[i - 1] + 0.2),
        reason: '键盘 ${keyboardHeights[i]} 时出现向下弹跳',
      );
    }
    expect(footerBottoms.last, lessThan(footerBottoms[4]));
  });
}
