/// ZXForm Engine — 启动页 logo 原生描边渲染器（1:1 复刻原 HTML）
///
/// 原文件 logo：viewBox 0 0 556 392，<g transform="translate(0,392) scale(0.1,-0.1)"
///   fill="#22289a" stroke="#6366f1" stroke-width="110" stroke-linejoin/round>
/// 4 条 stroke-path（pathLength=1）：
///   - 描边 stroke-dasharray=1 / stroke-dashoffset 1→0（cubic-bezier(.45,.05,.55,.95)）
///   - 填充 fill-opacity 0→1（错峰 delay）
///   - 流光 flow-svg：stroke-width=860 + blur(13px) + dasharray .52 .48 循环扫过
///
/// 关键修复（杂色斜线根因）：
///   原版用 SVG pathLength=1 的 dashoffset —— 描边是「沿整条路径按比例连续生长」，
///   跨所有子路径只有一进一出的两个端点，且被 stroke-linejoin/linecap=round 收口。
///   之前用 extractPath 分段裁切，每个子路径边界都会生成独立 round 端点 → 溢出成斜线。
///   本实现用 PathMetrics 连续裁切（extractPath 保持单条连续轮廓），等效 SVG dashoffset。
/// Dart 2.17 兼容，零第三方依赖。

import 'dart:ui' as ui show BlurStyle;

import 'package:material_ui/material_ui.dart';

import '../render/zx_theme.dart';
import 'zx_logo_path.dart';

/// 「智」字 logo 绘制器
///
/// [strokeProgress] 0..1：整体描边生长进度（等效 dashoffset 1→0）
/// [fillProgress]    0..1：整体填充渐显进度
/// [strokeOpacity]   0..1：描边透明度（填充时淡出）
/// [flowProgress]    0..1：流光扫过进度（<0 表示不显示）
/// [pathStagger]     每条路径错峰比例（0=同时，1=依次）
class ZxLogoPainter extends CustomPainter {
  ZxLogoPainter({
    required this.strokeProgress,
    required this.fillProgress,
    required this.strokeColor,
    required this.fillColor,
    this.strokeOpacity = 1.0,
    this.flowProgress = -1.0,
    this.pathStagger = 1.0,
    this.showStroke = true,
    this.strokeWidth = 110.0,
    this.flowColor = const Color(0xFF22289A),
    this.elapsedMs,
  });

  final double strokeProgress;
  final double fillProgress;
  final Color strokeColor;
  final Color fillColor;
  final double strokeOpacity;
  final double flowProgress;
  final double pathStagger;
  final bool showStroke;

  /// 描边宽度（原 SVG 坐标系单位，viewBox 556×392 下为 110）
  final double strokeWidth;

  /// 流光色，原文件为深蓝 #22289a 系（非紫）
  final Color flowColor;

  /// H5 逐路径时间线（ms，自描边起点计）。提供时忽略 strokeProgress/fillProgress/flowProgress，
  /// 按 H5 原 JS 的逐路径时长/延迟表驱动描边、填充与流光。
  final double? elapsedMs;

  // ===== H5 时间表（由 4 条路径长度按原 JS 公式算出）=====
  static const List<int> kStrokeDelays = <int>[0, 464, 1016, 1985];
  static const List<int> kStrokeDurs = <int>[434, 542, 1050, 469];
  static const int kStrokeEndMs = 2454;
  static const List<int> kFillDelays = <int>[2714, 2902, 3090, 3278];
  static const int kFillDurMs = 260;
  static const int kAllEndMs = 3538;
  static const int kFlowStartMs = 3618;
  static const int kFlowDurMs = 2200;
  static const int kFlowStaggerMs = 55;
  static final List<Path> _paths = _parseAll();

  /// 调试出口：解析后的 4 条原始路径（仅用于渲染诊断）
  static List<Path> get debugPaths => _paths;
  static final List<double> _pathLen = _paths
      .map((p) => p.computeMetrics().fold<double>(0.0, (s, m) => s + m.length))
      .toList(growable: false);
  static double get _totalLen => _pathLen.fold<double>(0.0, (s, l) => s + l);

  /// 解析原文件 4 条路径。原始坐标已放大 10 倍且 Y 翻转，
  /// 绘制时统一 scale(0.1,-0.1)+translate(0,392)。
  static List<Path> _parseAll() {
    final result = <Path>[];
    for (final d in kZxLogoPaths) {
      result.add(_parsePath(d));
    }
    return result;
  }

  static Path _parsePath(String d) {
    final path = Path();
    final tokens =
        RegExp(r'[MLCZmlczHVhvSTAQWYstaqwy]|[-+]?\d*\.?\d+(?:e[-+]?\d+)?')
            .allMatches(d)
            .map((m) => m.group(0)!)
            .toList(growable: false);
    var i = 0;
    double num() => double.parse(tokens[i++]);
    bool isCmd(String t) => t.length == 1 && RegExp(r'[A-Za-z]').hasMatch(t);

    double cx = 0, cy = 0;
    double sx = 0, sy = 0;
    String prevCmd = '';

    void apply(String cmd) {
      switch (cmd) {
        case 'M':
          cx = num();
          cy = num();
          sx = cx;
          sy = cy;
          path.moveTo(cx, cy);
          break;
        case 'L':
          cx = num();
          cy = num();
          path.lineTo(cx, cy);
          break;
        case 'C':
          final x1 = num(),
              y1 = num(),
              x2 = num(),
              y2 = num(),
              x = num(),
              y = num();
          path.cubicTo(x1, y1, x2, y2, x, y);
          cx = x;
          cy = y;
          break;
        case 'l':
          cx += num();
          cy += num();
          path.lineTo(cx, cy);
          break;
        case 'c':
          final x1 = cx + num(), y1 = cy + num();
          final x2 = cx + num(), y2 = cy + num();
          final x = cx + num(), y = cy + num();
          path.cubicTo(x1, y1, x2, y2, x, y);
          cx = x;
          cy = y;
          break;
        case 'h':
          cx += num();
          path.lineTo(cx, cy);
          break;
        case 'v':
          cy += num();
          path.lineTo(cx, cy);
          break;
        case 'H':
          cx = num();
          path.lineTo(cx, cy);
          break;
        case 'V':
          cy = num();
          path.lineTo(cx, cy);
          break;
        case 'Z':
        case 'z':
          path.close();
          cx = sx;
          cy = sy;
          break;
      }
    }

    while (i < tokens.length) {
      final t = tokens[i];
      if (isCmd(t)) {
        i++;
        prevCmd = t;
        // 关键：读到命令字母后，M/m 立即消费其首组坐标（moveTo），
        // 并把后续隐式坐标命令改为 L/l；Z/z 立即闭合。其余命令仅记下，
        // 下一轮遇到数字时 apply —— 绝不能在本轮把命令当数字消费。
        if (t == 'M' || t == 'm') {
          apply(t);
          prevCmd = (t == 'M') ? 'L' : 'l';
        } else if (t == 'Z' || t == 'z') {
          apply(t);
          prevCmd = '';
        }
        continue;
      }
      if (prevCmd.isEmpty) {
        i++; // 无命令的孤立数字，跳过
        continue;
      }
      apply(prevCmd); // 数字沿用当前命令（隐式重复）
    }
    return path;
  }

  /// 按 strokeProgress 与 pathStagger 计算每条路径的局部进度。
  double _localProgress(int idx) {
    if (pathStagger <= 0) return strokeProgress;
    final before = _pathLen.sublist(0, idx).fold<double>(0.0, (s, l) => s + l);
    final start = before / _totalLen * pathStagger;
    final span = 1.0 - pathStagger;
    final local = (strokeProgress - start) / (span == 0 ? 1e-6 : span);
    return local.clamp(0.0, 1.0);
  }

  /// 等效 SVG dashoffset：沿路径连续裁切 0..progress 一段。
  /// 用 PathMetrics.extractPath 逐段拼接，但不给每段单独加 round 端点，
  /// 只在整条结果的首尾由 StrokeCap.round 收口 —— 无子路径边界溢出。
  static Path _dashSlice(Path source, double progress) {
    if (progress >= 1) return source;
    if (progress <= 0) return Path();
    final metrics = source.computeMetrics().toList(growable: false);
    double total = 0.0;
    for (final m in metrics) {
      total += m.length;
    }
    double target = total * progress;
    final out = Path();
    for (final m in metrics) {
      if (target <= 0) break;
      final take = target < m.length ? target : m.length;
      // extractPath(0, take) 是该 contour 从起点起的一段，保持原始几何，
      // 轮廓形状与 SVG dash 一致；端点由外层 StrokeCap 统一收口。
      out.addPath(m.extractPath(0, take), Offset.zero);
      target -= take;
    }
    return out;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / kLogoViewBoxW;
    final sy = size.height / kLogoViewBoxH;
    final s = sx < sy ? sx : sy;

    canvas.save();
    canvas.translate(
      (size.width - kLogoViewBoxW * s) / 2,
      (size.height - kLogoViewBoxH * s) / 2,
    );
    canvas.scale(s);
    // 原 <g transform="translate(0,392) scale(0.1,-0.1)">
    canvas.translate(0, kLogoViewBoxH);
    canvas.scale(0.1, -0.1);

    if (elapsedMs != null) {
      _paintTimeline(canvas, s, elapsedMs!);
      canvas.restore();
      return;
    }

    // 描边层：先画（在填充下层），沿路径连续生长
    if (showStroke && strokeOpacity > 0) {
      final strokePaint = Paint()
        ..style = PaintingStyle.stroke
        ..color = strokeColor.withValues(alpha: strokeOpacity)
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true;
      for (var i = 0; i < _paths.length; i++) {
        final lp = _localProgress(i);
        if (lp <= 0) continue;
        canvas.drawPath(_dashSlice(_paths[i], lp), strokePaint);
      }
    }

    // 填充层：fill-opacity 渐显。注意原版填充色 #22289a 与描边色不同，
    // 且 fill 是整条闭合路径，不裁切（fill-opacity 控制显隐）。
    for (var i = 0; i < _paths.length; i++) {
      final before = _pathLen.sublist(0, i).fold<double>(0.0, (s, l) => s + l);
      final fillStart = before / _totalLen;
      final fillSpan = _pathLen[i] / _totalLen;
      final localFill = ((fillProgress - fillStart) / fillSpan).clamp(0.0, 1.0);
      if (localFill > 0) {
        canvas.drawPath(
          _paths[i],
          Paint()
            ..style = PaintingStyle.fill
            ..color = fillColor.withValues(alpha: localFill)
            ..isAntiAlias = true,
        );
      }
    }

    // 流光层：原 flow-svg 是 stroke-width=860 + blur(13px) 的深蓝渐变光带。
    // 用 dasharray .52/.48 循环，配合渐变沿对角线扫过；blur 由 MaskFilter 实现。
    if (flowProgress >= 0 && flowProgress <= 1) {
      _drawFlow(canvas, s);
    }

    canvas.restore();
  }

  /// H5 逐路径时间线渲染：描边逐路径错峰生长 → 描边随填充淡出 → 填充逐路径渐显 → 流光逐路径扫过
  void _paintTimeline(Canvas canvas, double s, double t) {
    final motion = ZxThemeCenter.tokens.motion;
    for (var i = 0; i < _paths.length; i++) {
      final delay = kStrokeDelays[i].toDouble();
      final raw = ((t - delay) / kStrokeDurs[i]).clamp(0.0, 1.0).toDouble();
      if (raw <= 0) continue;
      final p = motion.easeStroke.transform(raw).toDouble();
      final fadeRaw =
          ((t - kFillDelays[i]) / kFillDurMs).clamp(0.0, 1.0).toDouble();
      final opacity = 1.0 - motion.easeExpo.transform(fadeRaw).toDouble();
      if (opacity <= 0) continue;
      canvas.drawPath(
        _dashSlice(_paths[i], p),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = strokeColor.withValues(alpha: opacity)
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..isAntiAlias = true,
      );
    }

    for (var i = 0; i < _paths.length; i++) {
      final raw =
          ((t - kFillDelays[i]) / kFillDurMs).clamp(0.0, 1.0).toDouble();
      if (raw <= 0) continue;
      final localFill = motion.easeExpo.transform(raw).toDouble();
      canvas.drawPath(
        _paths[i],
        Paint()
          ..style = PaintingStyle.fill
          ..color = fillColor.withValues(alpha: localFill)
          ..isAntiAlias = true,
      );
    }

    if (t >= kFlowStartMs) {
      final progresses = <double>[];
      for (var i = 0; i < _paths.length; i++) {
        final e = t - kFlowStartMs - kFlowStaggerMs * i;
        progresses.add(e < 0 ? -1.0 : ((e % kFlowDurMs) / kFlowDurMs));
      }
      _drawFlowWithProgress(canvas, s, progresses);
    }
  }

  void _drawFlow(Canvas canvas, double s) {
    _drawFlowWithProgress(
      canvas,
      s,
      List<double>.filled(_paths.length, flowProgress),
    );
  }

  void _drawFlowWithProgress(Canvas canvas, double s, List<double> progresses) {
    // 原版流光是「字形内部」的柔和光泽流动，不会在字形外产生阴影。
    // 先把绘制裁剪到 4 条填充路径内（等效原 SVG 的 clip），再画光带。
    final clip = Path();
    for (final p in _paths) {
      clip.addPath(p, Offset.zero);
    }
    canvas.save();
    canvas.clipPath(clip);

    for (var i = 0; i < _paths.length; i++) {
      final fp = progresses[i];
      if (fp < 0) continue;
      // 原渐变 x1=0,y1=0 → x2=1,y2=1（对角），深蓝 #22289a 系，首尾透明。
      final shift = fp * 2.0 - 0.5;
      final shader = LinearGradient(
        begin: Alignment(shift - 0.9, shift - 0.9),
        end: Alignment(shift + 0.9, shift + 0.9),
        colors: [
          flowColor.withValues(alpha: 0.0),
          flowColor.withValues(alpha: 0.45),
          flowColor.withValues(alpha: 0.90),
          flowColor.withValues(alpha: 0.70),
          flowColor.withValues(alpha: 1.0),
          flowColor.withValues(alpha: 0.75),
          flowColor.withValues(alpha: 0.95),
          flowColor.withValues(alpha: 0.70),
          flowColor.withValues(alpha: 0.90),
          flowColor.withValues(alpha: 0.45),
          flowColor.withValues(alpha: 0.0),
        ],
        stops: const [
          0.0,
          0.07,
          0.15,
          0.24,
          0.33,
          0.42,
          0.50,
          0.67,
          0.85,
          0.93,
          1.0,
        ],
      ).createShader(Rect.fromLTWH(0, 0, 5560, 3920));

      // 原 flow-path dasharray .52 .48：只显示路径约一半长度的亮带并循环。
      final flowPaint = Paint()
        ..style = PaintingStyle.stroke
        ..shader = shader
        ..strokeWidth = 860
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true
        // 原文件 filter:blur(13px) 是屏幕像素。paint 时 canvas 已 scale(s) 再 scale(0.1)，
        // 故 sigma 需除回这两级缩放：sigma = 13 / (s * 0.1)。柔化硬边，消除杂色块。
        ..maskFilter = MaskFilter.blur(ui.BlurStyle.normal, 13.0 / (s * 0.1));

      canvas.drawPath(_flowWindow(_paths[i], fp), flowPaint);
    }
    canvas.restore(); // 配对字形 clip
  }

  /// 取路径上 [0.52 窗口] 的一段用于流光，窗口起点随 flowProgress 循环移动。
  static Path _flowWindow(Path source, double progress) {
    final metrics = source.computeMetrics().toList(growable: false);
    double total = 0.0;
    for (final m in metrics) {
      total += m.length;
    }
    // 窗口长度 0.52*total，起点 = (progress % 1) 在整个路径上循环
    final winLen = 0.52 * total;
    double start = (progress % 1.0) * (total + winLen) - winLen;
    final out = Path();
    for (final m in metrics) {
      final len = m.length;
      final segStart = start.clamp(0.0, len);
      final segEnd = (start + winLen).clamp(0.0, len);
      if (segEnd > segStart) {
        out.addPath(m.extractPath(segStart, segEnd), Offset.zero);
      }
      start -= len;
    }
    return out;
  }

  @override
  bool shouldRepaint(covariant ZxLogoPainter old) =>
      old.strokeProgress != strokeProgress ||
      old.fillProgress != fillProgress ||
      old.strokeOpacity != strokeOpacity ||
      old.flowProgress != flowProgress ||
      old.pathStagger != pathStagger ||
      old.fillColor != fillColor ||
      old.strokeColor != strokeColor ||
      old.showStroke != showStroke ||
      old.elapsedMs != elapsedMs;
}
