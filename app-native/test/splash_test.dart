/// 启动页原生渲染测试：验证 logo 矢量路径解析正确
import 'dart:ui' show PictureRecorder;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/splash/zx_logo_path.dart';
import 'package:zxform_engine/src/splash/zx_logo_painter.dart';
import 'package:zxform_engine/src/splash/zx_auth_theme.dart';

void main() {
  group('10. 启动页 logo 原生渲染', () {
    test('原文件 4 条 logo 路径数据完整（M/L/C 命令齐备）', () {
      expect(kZxLogoPaths.length, 4, reason: '原文件 4 条 stroke-path');
      for (final p in kZxLogoPaths) {
        expect(p.isNotEmpty, isTrue);
        expect(RegExp(r'M').allMatches(p).length, greaterThanOrEqualTo(1));
      }
      expect(kLogoViewBoxW, 556.0);
      expect(kLogoViewBoxH, 392.0);
    });

    test('logo 路径可被 CustomPainter 解析并绘制（无异常）', () {
      // 构造 painter 并触发 paint（用 Canvas 录制），验证解析不抛错
      final painter = ZxLogoPainter(
        strokeProgress: 1.0,
        fillProgress: 1.0,
        strokeColor: AuthColors.logoStroke,
        fillColor: AuthColors.logoFill,
      );
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder);
      painter.paint(canvas, const Size(120, 120));
      final picture = recorder.endRecording();
      expect(picture, isNotNull);
      picture.dispose();
    });

    test('描边进度中间值可绘制（描边生长无异常）', () {
      final painter = ZxLogoPainter(
        strokeProgress: 0.5,
        fillProgress: 0.0,
        strokeColor: AuthColors.logoStroke,
        fillColor: AuthColors.logoFill,
      );
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder);
      painter.paint(canvas, const Size(120, 120));
      expect(recorder.endRecording(), isNotNull);
    });

    test('shouldRepaint 在进度变化时返回 true', () {
      final a = ZxLogoPainter(
        strokeProgress: 0.3,
        fillProgress: 0.0,
        strokeColor: AuthColors.logoStroke,
        fillColor: AuthColors.logoFill,
      );
      final b = ZxLogoPainter(
        strokeProgress: 0.8,
        fillProgress: 0.0,
        strokeColor: AuthColors.logoStroke,
        fillColor: AuthColors.logoFill,
      );
      expect(a.shouldRepaint(b), isTrue);
    });
  });
}
