/// 启动页→登录页转场回归（对齐 H5 morph-flight 时序）
///
/// H5 真源：转场总长 860ms；morph-flight 期间隐藏 .auth-view（表单）与 .login-brand-line；
/// 揭示时点 = 860 - 220(lead) = 640ms，之后 stageRows 逐行入场。
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/main.dart' show ZxFormApp;
import 'package:zxform_engine/src/splash/login_page.dart';

/// 取文本所有 Opacity 祖先中的最小不透明度（1 表示无透明祖先）
double _minAncestorOpacity(WidgetTester tester, String text) {
  final finder = find.text(text);
  if (finder.evaluate().isEmpty) return -1;
  final ops = find
      .ancestor(of: finder.first, matching: find.byType(Opacity))
      .evaluate();
  var minOp = 1.0;
  for (final e in ops) {
    final w = e.widget as Opacity;
    if (w.opacity < minOp) minOp = w.opacity;
  }
  return minOp;
}

void main() {
  testWidgets('转场飞行中登录表单不可见，640ms 揭示后可见（对齐 H5 morph-flight）',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2376);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const ZxFormApp());
    // 启动页时间线 5424ms 结束后发起 pushReplacement（860ms 转场）
    await tester.pump(const Duration(milliseconds: 5424));
    await tester.pump();
    expect(find.byType(LoginPage), findsOneWidget);

    // 飞行早期（~100ms）：表单隐藏
    await tester.pump(const Duration(milliseconds: 100));
    expect(_minAncestorOpacity(tester, '欢迎回来'), 0);

    // 飞行中期（~400ms）：仍隐藏
    await tester.pump(const Duration(milliseconds: 300));
    expect(_minAncestorOpacity(tester, '欢迎回来'), 0);

    // 揭示前（~580ms）：仍隐藏
    await tester.pump(const Duration(milliseconds: 180));
    expect(_minAncestorOpacity(tester, '欢迎回来'), 0);

    // 越过 640ms 揭示时点后启动入场，最终完全可见
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 1200));
    expect(_minAncestorOpacity(tester, '欢迎回来'), greaterThan(0.99));
  });

  test('路由转场不使用整页 scale/translate（防止污染 Hero 目标测量）', () {
    final src = File('lib/main.dart').readAsStringSync();
    final start = src.indexOf('transitionsBuilder:');
    expect(start, greaterThan(-1));
    // 截取 transitionsBuilder 到本路由定义结束（下一个 "),\n      );" 之前足够范围）
    final tail = src.substring(start);
    final endIdx = tail.indexOf('pushReplacement') > 0
        ? tail.indexOf('pushReplacement')
        : tail.length;
    final block = tail.substring(0, endIdx);
    expect(block.contains('Transform.scale('), isFalse,
        reason: '整页 scale 会污染 Hero 目标 rect 测量，导致飞行终点压缩变形');
    expect(block.contains('Transform.translate('), isFalse);
    expect(block.contains('FadeTransition'), isTrue);
  });
}
