import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_auth_service.dart';
import 'package:zxform_engine/src/api/zx_shell_api.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/pages/zx_main_shell.dart';
import 'package:zxform_engine/src/render/zx_h5_svg_icon.dart';
import 'package:zxform_engine/src/render/zx_theme.dart';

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
    final rect = tester.getRect(tabBar);
    expect(rect.left, moreOrLessEquals(12.48, epsilon: 0.1));
    expect(rect.right, moreOrLessEquals(377.52, epsilon: 0.1));
    expect(rect.height, moreOrLessEquals(66.56, epsilon: 0.2));

    final aiButton = find.byKey(const ValueKey('native-ai-button'));
    expect(tester.getSize(aiButton), const Size(54.08, 54.08));
    expect(find.byKey(const ValueKey('native-ai-ring')), findsOneWidget);
    final aiText = tester.widget<Text>(
      find.descendant(of: aiButton, matching: find.text('AI')),
    );
    expect(aiText.style?.fontSize, 17.68);
    expect(aiText.style?.fontWeight, FontWeight.w800);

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
}
