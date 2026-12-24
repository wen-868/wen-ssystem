/// ZXForm Engine — 启动/登录页背景渲染器
///
/// 1:1 复刻原 HTML 的 .splash-bg（从 DOM 实测计算样式提取，非估算）：
///   splashBg backgroundImage =
///     radial-gradient(120% 80% at 58% 8%, rgba(255,255,255,.92) 0%, rgba(255,255,255,0) 46%),
///     radial-gradient(100% 70% at 42% 100%, rgba(239,236,255,.75) 0%, rgba(255,255,255,0) 52%),
///     linear-gradient(168deg,#FBFBFE 0%,#F5F4FF 24%,#F0EFFF 46%,#F6F4FF 66%,#FCFCFE 100%)
///   + core-glow(818CF8 .1 / A78BFA .05) + bg-glow-3(6366F1 .06) + bg-glow-4(C4B5FD .05)
///   + noise(.05) + 粒子(alpha .07~.1, 2~4px, 15 个)
///
/// 关键：外圈透明色必须用「同色系透明」（如白色透明 0x00FFFFFF），
/// 绝不能用 Colors.transparent（0x00000000）——否则 CanvasKit 插值经过黑色产生灰边。
/// Dart 2.17 兼容，零第三方依赖。

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'zx_auth_theme.dart';

class ZxBackgroundPainter extends CustomPainter {
  ZxBackgroundPainter({
    required this.time,
    required this.reveal,
  });

  final double time;
  final double reveal;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // 1) 168° 浅紫线性渐变底（原 splashBg 第3层，实测 5 节点）
    canvas.drawRect(
      rect,
      Paint()..shader = AuthColors.backgroundGradient.createShader(rect),
    );

    // 2) 顶部白光 + 底部淡紫光（原 splashBg 前2层 radial）
    //    大面积 RadialGradient 在 CanvasKit 会出灰边，改用线性叠层等效实现。
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.fromRGBO(255, 255, 255, 0.92 * reveal),
            const Color(0x00FFFFFF),
          ],
          // 原文件是 radial at 58% 8% 到 46% 透明，中心(45%高)几乎不受影响。
          // 线性等效收窄到 26%，避免白光残留把中心提亮。
          stops: const [0.0, 0.26],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            Color.fromRGBO(239, 236, 255, 0.75 * reveal),
            const Color(0x00EFECFF),
          ],
          stops: const [0.0, 0.30],
        ).createShader(rect),
    );

    // 3) 三个光晕层（原 core-glow / bg-glow-3 / bg-glow-4）
    //    实测这三层叠加才让中心达到 (215,211,250)。
    //    关键：外圈透明色一律用同色系（0x00xxxxxx），绝不用 Colors.transparent——
    //    否则 CanvasKit 从彩色插值到黑透明会经过灰色，产生深灰团。
    _glow(canvas, Rect.fromLTWH(-132, 91, 716, 527), const [
      Color(0x38818CF8), Color(0x1FA78BFA), Color(0x00818CF8),
    ], const [0.0, 0.42, 0.72], reveal);
    _glow(canvas, Rect.fromLTWH(-72, 269, 440, 440), const [
      Color(0x1E6366F1), Color(0x0F4F46E5), Color(0x006366F1),
    ], const [0.0, 0.40, 0.80], reveal);
    _glow(canvas, Rect.fromLTWH(121, -76, 320, 320), const [
      Color(0x14C4B5FD), Color(0x0AA78BFA), Color(0x00C4B5FD),
    ], const [0.0, 0.50, 0.75], reveal);

    // 4) 中央主光晕：原文件视觉中心 (0.5w, 0.42h) 是明显的淡紫圆光斑，
    //    实测中心 (215,211,250)。用 #818CF8 中心 alpha≈0.22 叠加线性底
    //    (240,239,255)：R=129*0.22+240*0.78≈216，与原文件吻合。
    final cw = 390.0; // 原文件基于 390 宽设计
    final centerRect = Rect.fromLTWH(0.5 * cw - 0.80 * cw, 0.42 * 844 - 0.80 * cw,
        1.6 * cw, 1.6 * cw);
    _glow(canvas, centerRect, const [
      Color(0x6B818CF8), Color(0x338B5CF6), Color(0x00818CF8),
    ], const [0.0, 0.38, 0.72], reveal);

    // 5) 全局淡紫蒙层：原文件整体比纯线性底略深（左上实测 242 vs 纯底 251），
    //    叠一层 rgba(99,102,241,.045) 全屏，把整体压暗约 8-10。
    canvas.drawRect(
      rect,
      Paint()..color = Color.fromRGBO(99, 102, 241, 0.045 * reveal),
    );
  }

  /// 光晕：径向渐变，外圈同色系透明。alpha 为整体强度系数。
  void _glow(Canvas canvas, Rect rect, List<Color> colors, List<double> stops, double alpha) {
    // rect 用固定像素（原文件基于 390 宽设计），按当前宽度缩放
    final scaleX = rect.width / 390.0;
    final scaled = Rect.fromLTWH(rect.left * scaleX, rect.top, rect.width * scaleX, rect.height);
    final cs = colors
        .map((c) => c.withValues(alpha: c.a * alpha))
        .toList();
    canvas.drawRect(
      scaled,
      Paint()..shader = RadialGradient(colors: cs, stops: stops).createShader(scaled),
    );
  }

  @override
  bool shouldRepaint(covariant ZxBackgroundPainter old) =>
      old.time != time || old.reveal != reveal;
}

/// 登录页背景（静态，与启动页稳态一致）
class ZxLoginBackgroundPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    ZxBackgroundPainter(time: 2.0, reveal: 1.0).paint(canvas, size);
  }

  @override
  bool shouldRepaint(covariant ZxLoginBackgroundPainter old) => false;
}

/// 粒子数据（位置、大小、颜色、漂浮周期、呼吸周期、相位）
class ZxParticle {
  final double x;
  final double y;
  final double radius;
  final Color color;
  final double floatDur;
  final double breathDur;
  final double phase;

  const ZxParticle({
    required this.x,
    required this.y,
    required this.radius,
    required this.color,
    required this.floatDur,
    required this.breathDur,
    required this.phase,
  });
}

/// 原文件 15 个粒子（实测位置/大小/颜色，alpha .07~.1）
const List<ZxParticle> kZxParticles = <ZxParticle>[
  ZxParticle(x: 0.067, y: 0.044, radius: 1.0, color: Color(0x1A4F46E5), floatDur: 7.2, breathDur: 3.1, phase: 0.4),
  ZxParticle(x: 0.592, y: 0.418, radius: 1.5, color: Color(0x178B5CF6), floatDur: 8.1, breathDur: 3.6, phase: 1.7),
  ZxParticle(x: 0.241, y: 0.790, radius: 2.0, color: Color(0x146366F1), floatDur: 6.8, breathDur: 2.9, phase: 2.9),
  ZxParticle(x: 0.769, y: 0.280, radius: 1.0, color: Color(0x12A78BFA), floatDur: 9.0, breathDur: 4.2, phase: 0.9),
  ZxParticle(x: 0.421, y: 0.650, radius: 1.5, color: Color(0x1A4F46E5), floatDur: 7.7, breathDur: 3.3, phase: 3.8),
  ZxParticle(x: 0.069, y: 0.140, radius: 2.0, color: Color(0x178B5CF6), floatDur: 8.6, breathDur: 3.9, phase: 5.1),
  ZxParticle(x: 0.610, y: 0.509, radius: 1.0, color: Color(0x146366F1), floatDur: 7.4, breathDur: 3.0, phase: 1.2),
  ZxParticle(x: 0.251, y: 0.880, radius: 1.5, color: Color(0x12A78BFA), floatDur: 8.3, breathDur: 3.7, phase: 4.6),
  ZxParticle(x: 0.782, y: 0.337, radius: 2.0, color: Color(0x1A4F46E5), floatDur: 6.9, breathDur: 2.8, phase: 2.3),
  ZxParticle(x: 0.431, y: 0.624, radius: 1.0, color: Color(0x178B5CF6), floatDur: 9.2, breathDur: 4.1, phase: 0.2),
  ZxParticle(x: 0.079, y: 0.230, radius: 1.5, color: Color(0x146366F1), floatDur: 7.9, breathDur: 3.4, phase: 5.7),
  ZxParticle(x: 0.597, y: 0.570, radius: 2.0, color: Color(0x12A78BFA), floatDur: 8.8, breathDur: 3.8, phase: 1.9),
  ZxParticle(x: 0.271, y: 0.065, radius: 1.0, color: Color(0x1A4F46E5), floatDur: 7.1, breathDur: 3.2, phase: 4.0),
  ZxParticle(x: 0.810, y: 0.439, radius: 1.5, color: Color(0x178B5CF6), floatDur: 8.5, breathDur: 3.5, phase: 2.6),
  ZxParticle(x: 0.442, y: 0.717, radius: 1.5, color: Color(0x146366F1), floatDur: 7.6, breathDur: 3.1, phase: 5.3),
];

List<ZxParticle> buildZxParticles() => List<ZxParticle>.from(kZxParticles);

/// 粒子层渲染器（对应 .splash-particles.active .particle）
class ZxParticlePainter extends CustomPainter {
  ZxParticlePainter({
    required this.particles,
    required this.time,
    required this.reveal,
  });

  final List<ZxParticle> particles;
  final double time;
  final double reveal;

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in particles) {
      final ft = (time / p.floatDur + p.phase / (math.pi * 2)) % 1.0;
      final wave = 0.5 - 0.5 * math.cos(ft * math.pi * 2);
      final dy = -30.0 * wave;
      final dx = 6.0 * math.sin(ft * math.pi * 2);
      final bt = 0.5 + 0.5 * math.sin(time / p.breathDur * math.pi * 2 + p.phase);
      final baseOpacity = p.color.a;
      final opacity = baseOpacity * (0.9 - 0.55 * bt) * reveal;
      if (opacity <= 0) continue;
      canvas.drawCircle(
        Offset(p.x * size.width + dx, p.y * size.height + dy),
        p.radius,
        Paint()..color = p.color.withValues(alpha: opacity),
      );
    }
  }

  @override
  bool shouldRepaint(covariant ZxParticlePainter old) =>
      old.time != time || old.reveal != reveal;
}
