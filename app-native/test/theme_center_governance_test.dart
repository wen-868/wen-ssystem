import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 主题中心治理守卫：页面只消费主题令牌，不得重新私写表面色、时长与曲线。
///
/// - 表面色统一走 `ZxTheme.of(context).pageChrome/card/surface`；
/// - 动效时长/曲线统一走 `ZxMotionTokens`；
/// - 页面底色与导航/弹层/输入底不在页面内出现硬编码值。
void main() {
  final roots = <String>[
    'lib/src/render',
    'lib/src/pages',
    'lib/src/splash',
  ];

  List<File> sourceFiles() {
    final files = <File>[];
    for (final root in roots) {
      final dir = Directory(root);
      if (!dir.existsSync()) continue;
      for (final entity in dir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final normalized = entity.path.replaceAll('\\', '/');
        if (normalized.endsWith('/render/zx_theme.dart')) continue;
        files.add(entity);
      }
    }
    files.sort((a, b) => a.path.compareTo(b.path));
    return files;
  }

  test('页面不直接写死表面颜色', () {
    final pattern = RegExp(
      r'ZxColors\.(?:surface|background)|'
      r'Color\(0xFF(?:FFFFFF|F5F5F7|F0F0F0|F8F8F8)\)|'
      r'\b(?:backgroundColor|surface):\s*Colors\.white\b',
    );
    final violations = <String>[];
    for (final file in sourceFiles()) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        if (pattern.hasMatch(line)) {
          violations.add('${file.path}:${i + 1}: ${line.trim()}');
        }
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('页面不直接写死动效时长和曲线', () {
    final durationPattern = RegExp(r'Duration\(milliseconds:\s*\d+');
    final curvePattern = RegExp(r'\bCubic\(|\bCurves\.');
    final violations = <String>[];
    for (final file in sourceFiles()) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        if (durationPattern.hasMatch(line) || curvePattern.hasMatch(line)) {
          violations.add('${file.path}:${i + 1}: ${line.trim()}');
        }
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('全部主要页面使用统一通栏页头', () {
    const pages = <String>[
      'lib/src/pages/zx_main_shell.dart',
      'lib/src/render/zx_ai_page.dart',
      'lib/src/render/zx_doc_page.dart',
      'lib/src/render/zx_form_entry.dart',
      'lib/src/render/zx_orders_page.dart',
      'lib/src/render/zx_products_page.dart',
      'lib/src/render/zx_profile_page.dart',
      'lib/src/render/zx_product_detail_page.dart',
      'lib/src/render/zx_member_list_page.dart',
      'lib/src/render/zx_member_detail_page.dart',
      'lib/src/render/zx_supplier_list_page.dart',
      'lib/src/render/zx_supplier_detail_page.dart',
    ];
    for (final page in pages) {
      final source = File(page).readAsStringSync();
      expect(
        source.contains('ZxPageHeader('),
        isTrue,
        reason: '$page 必须通过 ZxPageHeader 统一渲染页头',
      );
    }
  });

  test('管理列表与表单的选项胶囊统一使用 ZxGlobalChip', () {
    const pages = <String>[
      'lib/src/render/zx_member_list_page.dart',
      'lib/src/render/zx_member_detail_page.dart',
      'lib/src/render/zx_supplier_list_page.dart',
      'lib/src/render/zx_supplier_detail_page.dart',
    ];
    for (final page in pages) {
      final source = File(page).readAsStringSync();
      expect(
        source.contains('ZxGlobalChip('),
        isTrue,
        reason: '$page 的标签/选项胶囊必须使用全局统一组件',
      );
    }
  });

  test('关键数值指标采用等比缩小而非省略号截断', () {
    const pages = <String>[
      'lib/src/pages/zx_main_shell.dart',
      'lib/src/render/zx_member_list_page.dart',
      'lib/src/render/zx_member_detail_page.dart',
      'lib/src/render/zx_supplier_list_page.dart',
      'lib/src/render/zx_supplier_detail_page.dart',
    ];
    for (final page in pages) {
      final source = File(page).readAsStringSync();
      expect(
        source.contains('BoxFit.scaleDown'),
        isTrue,
        reason: '$page 的关键数值指标必须使用 FittedBox(scaleDown)，不得截断',
      );
    }
  });

  test('悬浮底栏几何与表面样式统一消费主题中心令牌', () {
    final shell = File('lib/src/pages/zx_main_shell.dart').readAsStringSync();
    expect(shell, contains('chrome.navigationBackground'));
    expect(shell, contains('chrome.navigationBorderColor'));
    expect(shell, contains('chrome.navigationBorderWidth'));
    expect(shell, contains('chrome.navigationMarginHorizontal'));
    expect(shell, contains('chrome.navigationMarginBottom'));
    expect(shell, contains('chrome.navigationPaddingVertical'));
    expect(shell, contains('chrome.navigationContentHeight'));
    expect(shell, contains('chrome.navigationRadius'));
    expect(shell, contains('chrome.navigationShadow'));
    expect(
      shell,
      isNot(contains('color: theme.surface.barBackground')),
      reason: '底栏表面必须走 pageChrome.navigationBackground，不能在页面内另取表面色',
    );
    expect(
      shell,
      isNot(contains('BorderRadius.circular(theme.card.heroRadius)')),
      reason: '底栏圆角必须走 pageChrome.navigationRadius，不能复用卡片令牌',
    );
  });

  test('悬浮操作底栏复用主题中心布局令牌，且不得再叠整行背景条', () {
    final primitives =
        File('lib/src/render/zx_form_primitives.dart').readAsStringSync();
    for (final token in <String>[
      'chrome.navigationMarginHorizontal',
      'theme.spacing.sectionGap',
      'theme.spacing.cardGap',
    ]) {
      expect(
        primitives,
        contains(token),
        reason: '全局悬浮操作底栏必须复用主题中心布局令牌 $token',
      );
    }
    expect(
      primitives,
      isNot(contains('theme.surface.barBackground')),
      reason: '悬浮操作底栏不允许再画整行背景条',
    );
    expect(
      primitives,
      isNot(contains('chrome.navigationBackground')),
      reason: '悬浮操作底栏不允许再画整行背景条',
    );
    final detail =
        File('lib/src/render/zx_supplier_detail_page.dart').readAsStringSync();
    expect(detail, contains('ZxFloatingActionBar'));
    expect(detail, isNot(contains('surface.barBackground')));
  });
}
