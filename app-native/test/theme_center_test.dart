import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/render/zx_form_primitives.dart';
import 'package:zxform_engine/src/render/zx_page_header.dart';
import 'package:zxform_engine/src/render/zx_theme.dart';

class _ThemeHarness extends StatelessWidget {
  const _ThemeHarness();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ZxAppTheme>(
      valueListenable: ZxThemeCenter.notifier,
      builder: (_, tokens, __) {
        return MaterialApp(
          theme: ZxTheme.build(tokens),
          home: Builder(
            builder: (context) {
              final theme = ZxTheme.of(context);
              return Scaffold(
                key: const ValueKey('theme-scaffold'),
                backgroundColor: theme.pageChrome.pageBackground,
                body: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const ZxPageHeader(
                      key: ValueKey('theme-header'),
                      title: '主题测试',
                      showBack: false,
                    ),
                    Container(
                      key: const ValueKey('theme-sheet'),
                      height: 16,
                      color: theme.surface.sheetBackground,
                    ),
                    Container(
                      key: const ValueKey('theme-field'),
                      height: 16,
                      color: theme.surface.fieldBackground,
                    ),
                    Container(
                      key: const ValueKey('theme-nav'),
                      height: 16,
                      color: theme.pageChrome.navigationBackground,
                    ),
                    ZxSurfaceCard(
                      key: const ValueKey('theme-card'),
                      margin: const EdgeInsets.all(12),
                      child: ZxPressable(
                        key: const ValueKey('theme-press'),
                        onTap: () {},
                        child: const Text('按钮'),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}

void main() {
  tearDown(ZxThemeCenter.reset);

  testWidgets('主题中心统一控制底布、页头、卡片、字号、动效与按压', (tester) async {
    final base = ZxAppTheme.light;
    ZxThemeCenter.apply(
      base.copyWith(
        pageChrome: base.pageChrome.copyWith(
          pageBackground: const Color(0xFF101820),
          headerBackground: const Color(0xFF1B2634),
          headerBorderColor: const Color(0x00000000),
          headerHeight: 64,
          navigationBackground: const Color(0xFF20252F),
        ),
        card: base.card.copyWith(
          background: const Color(0xFFF7F9FC),
          radius: 24,
        ),
        surface: base.surface.copyWith(
          sheetBackground: const Color(0xFFF1F4F8),
          controlBackground: const Color(0xFFFAFCFF),
          fieldBackground: const Color(0xFFEBF0F7),
        ),
        typography: base.typography.copyWith(
          textScale: 1.1,
          headerTitle: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: Color(0xFFFFFFFF),
          ),
        ),
        motion: base.motion.copyWith(
          enter: const Duration(milliseconds: 420),
          pageRoute: const Duration(milliseconds: 360),
          pressButton: 0.8,
          easeOut: Curves.linear,
        ),
      ),
    );

    await tester.pumpWidget(const _ThemeHarness());
    await tester.pump();

    final scaffold = tester.widget<Scaffold>(
      find.byKey(const ValueKey('theme-scaffold')),
    );
    expect(scaffold.backgroundColor, const Color(0xFF101820));

    final header = find.byKey(const ValueKey('theme-header'));
    expect(tester.getSize(header).height, moreOrLessEquals(64, epsilon: 0.05));
    final headerContainer = tester.widget<Container>(
      find.descendant(of: header, matching: find.byType(Container)).first,
    );
    expect(
      (headerContainer.decoration! as BoxDecoration).color,
      const Color(0xFF1B2634),
    );
    final title = tester.widget<Text>(find.text('主题测试'));
    expect(title.style?.fontSize, 22);
    final headerRect = tester.getRect(header);
    expect(
      tester.getRect(find.text('主题测试')).center.dx,
      closeTo(headerRect.center.dx, 0.6),
    );

    final sheet = tester.widget<Container>(
      find.byKey(const ValueKey('theme-sheet')),
    );
    expect(sheet.color, const Color(0xFFF1F4F8));
    final field = tester.widget<Container>(
      find.byKey(const ValueKey('theme-field')),
    );
    expect(field.color, const Color(0xFFEBF0F7));
    final materialTheme = Theme.of(
      tester.element(find.byKey(const ValueKey('theme-field'))),
    );
    expect(
      materialTheme.inputDecorationTheme.fillColor,
      const Color(0xFFEBF0F7),
    );
    final nav = tester.widget<Container>(
      find.byKey(const ValueKey('theme-nav')),
    );
    expect(nav.color, const Color(0xFF20252F));

    final cardContainer = tester.widget<Container>(
      find
          .descendant(
            of: find.byKey(const ValueKey('theme-card')),
            matching: find.byType(Container),
          )
          .first,
    );
    final cardDecoration = cardContainer.decoration! as BoxDecoration;
    expect(cardDecoration.color, const Color(0xFFF7F9FC));
    expect(
      (cardDecoration.borderRadius! as BorderRadius).topLeft.x,
      24,
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('theme-press'))),
    );
    await tester.pump();
    final scale = tester.widget<AnimatedScale>(
      find
          .descendant(
            of: find.byKey(const ValueKey('theme-press')),
            matching: find.byType(AnimatedScale),
          )
          .first,
    );
    expect(scale.scale, 0.8);
    expect(scale.duration, const Duration(milliseconds: 120));
    await gesture.up();
    await tester.pump();

    ZxThemeCenter.update(
      pageChrome: base.pageChrome.copyWith(
        pageBackground: const Color(0xFF223344),
        navigationBackground: const Color(0xFF303845),
      ),
      surface: base.surface.copyWith(
        sheetBackground: const Color(0xFFEEF2F6),
      ),
    );
    await tester.pumpAndSettle();
    final updated = tester.widget<Scaffold>(
      find.byKey(const ValueKey('theme-scaffold')),
    );
    expect(updated.backgroundColor, const Color(0xFF223344));
    final updatedSheet = tester.widget<Container>(
      find.byKey(const ValueKey('theme-sheet')),
    );
    expect(updatedSheet.color, const Color(0xFFEEF2F6));
    final updatedNav = tester.widget<Container>(
      find.byKey(const ValueKey('theme-nav')),
    );
    expect(updatedNav.color, const Color(0xFF303845));

    final route = ZxPageRoute<void>(
      builder: (_) => const SizedBox.shrink(),
    );
    expect(route.transitionDuration, const Duration(milliseconds: 360));
  });
}
