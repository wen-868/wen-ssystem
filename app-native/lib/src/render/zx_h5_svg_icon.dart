import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'zx_h5_svg_assets.dart';

/// 直接渲染 H5 真源 SVG，避免用 Material 近似图标造成视觉漂移。
///
/// H5 图标均为 24×24 的线性 SVG（少量为 48×48），只使用 path/line/polyline/
/// polygon/circle/rect/ellipse 与常见路径命令。这里保持在资源层解析一次，
/// 绘制时按 viewBox 等比缩放，确保图标轮廓、线宽和颜色与 H5 一致。
class ZxH5SvgIcon extends StatelessWidget {
  final String asset;
  final double size;
  final Color? color;

  const ZxH5SvgIcon({
    Key? key,
    required this.asset,
    this.size = 24,
    this.color,
  }) : super(key: key);

  /// 仅用于 SVG 解析回归测试，返回资源路径在 viewBox 坐标系中的几何边界。
  Rect? debugAssetBounds() {
    final data = _SvgIconData.cached(asset);
    if (data == null || data.shapes.isEmpty) return null;
    Rect? bounds;
    for (final shape in data.shapes) {
      final current = shape.path.getBounds();
      bounds = bounds == null ? current : bounds.expandToInclude(current);
    }
    return bounds;
  }

  @override
  Widget build(BuildContext context) {
    final data = _SvgIconData.cached(asset);
    return SizedBox(
      width: size,
      height: size,
      child: data == null
          ? const SizedBox.shrink()
          : CustomPaint(
              size: Size.square(size),
              painter: _SvgPainter(data, color),
            ),
    );
  }
}

class _SvgIconData {
  static final Map<String, _SvgIconData> _cache = <String, _SvgIconData>{};

  final double viewBoxWidth;
  final double viewBoxHeight;
  final List<_SvgShape> shapes;

  const _SvgIconData(this.viewBoxWidth, this.viewBoxHeight, this.shapes);

  static _SvgIconData? cached(String asset) {
    final source = zxH5SvgAssets[asset];
    if (source == null || source.isEmpty) return null;
    return _cache.putIfAbsent(asset, () => _SvgIconData.parse(source));
  }

  factory _SvgIconData.parse(String source) {
    final root = _parseAttributes(
      RegExp(r'<svg\b([^>]*)>', caseSensitive: false)
              .firstMatch(source)
              ?.group(1) ??
          '',
    );
    final viewBox = (root['viewbox'] ?? '0 0 24 24')
        .trim()
        .split(RegExp(r'\s+'))
        .map((e) => double.tryParse(e) ?? 0)
        .toList(growable: false);
    final vbWidth = viewBox.length >= 4 && viewBox[2] > 0 ? viewBox[2] : 24.0;
    final vbHeight = viewBox.length >= 4 && viewBox[3] > 0 ? viewBox[3] : 24.0;

    final defaultStroke = root['stroke'] ?? 'none';
    final defaultFill = root['fill'] ?? 'none';
    final defaultStrokeWidth =
        double.tryParse(root['stroke-width'] ?? '') ?? 1.5;
    final defaultLineCap = root['stroke-linecap'] ?? 'butt';
    final defaultLineJoin = root['stroke-linejoin'] ?? 'miter';

    final shapes = <_SvgShape>[];
    final elementRe = RegExp(
      r'<(path|line|polyline|polygon|circle|ellipse|rect)\b([^>]*)/?>',
      caseSensitive: false,
    );
    for (final match in elementRe.allMatches(source)) {
      final tag = (match.group(1) ?? '').toLowerCase();
      final attrs = _parseAttributes(match.group(2) ?? '');
      switch (tag) {
        case 'path':
          final d = attrs['d'] ?? '';
          if (d.isNotEmpty) {
            final parsed = _SvgPathParser(d).parse();
            shapes.add(_SvgShape(
              path: parsed,
              fill: attrs['fill'] ?? defaultFill,
              stroke: attrs['stroke'] ?? defaultStroke,
              strokeWidth: double.tryParse(attrs['stroke-width'] ?? '') ??
                  defaultStrokeWidth,
              lineCap: attrs['stroke-linecap'] ?? defaultLineCap,
              lineJoin: attrs['stroke-linejoin'] ?? defaultLineJoin,
            ));
          }
        case 'line':
          final x1 = _num(attrs['x1']);
          final y1 = _num(attrs['y1']);
          final x2 = _num(attrs['x2']);
          final y2 = _num(attrs['y2']);
          final p = Path()
            ..moveTo(x1, y1)
            ..lineTo(x2, y2);
          shapes.add(_SvgShape(
            path: p,
            fill: attrs['fill'] ?? 'none',
            stroke: attrs['stroke'] ?? defaultStroke,
            strokeWidth: double.tryParse(attrs['stroke-width'] ?? '') ??
                defaultStrokeWidth,
            lineCap: attrs['stroke-linecap'] ?? defaultLineCap,
            lineJoin: attrs['stroke-linejoin'] ?? defaultLineJoin,
          ));
        case 'polyline':
        case 'polygon':
          final numbers = _numbers(attrs['points'] ?? '');
          if (numbers.length >= 4) {
            final p = Path()..moveTo(numbers[0], numbers[1]);
            for (var i = 2; i + 1 < numbers.length; i += 2) {
              p.lineTo(numbers[i], numbers[i + 1]);
            }
            if (tag == 'polygon') p.close();
            shapes.add(_SvgShape(
              path: p,
              fill: attrs['fill'] ?? (tag == 'polygon' ? defaultFill : 'none'),
              stroke: attrs['stroke'] ?? defaultStroke,
              strokeWidth: double.tryParse(attrs['stroke-width'] ?? '') ??
                  defaultStrokeWidth,
              lineCap: attrs['stroke-linecap'] ?? defaultLineCap,
              lineJoin: attrs['stroke-linejoin'] ?? defaultLineJoin,
            ));
          }
        case 'circle':
          final cx = _num(attrs['cx']);
          final cy = _num(attrs['cy']);
          final r = _num(attrs['r']);
          final p = Path()
            ..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));
          shapes.add(_SvgShape(
            path: p,
            fill: attrs['fill'] ?? defaultFill,
            stroke: attrs['stroke'] ?? defaultStroke,
            strokeWidth: double.tryParse(attrs['stroke-width'] ?? '') ??
                defaultStrokeWidth,
            lineCap: attrs['stroke-linecap'] ?? defaultLineCap,
            lineJoin: attrs['stroke-linejoin'] ?? defaultLineJoin,
          ));
        case 'ellipse':
          final cx = _num(attrs['cx']);
          final cy = _num(attrs['cy']);
          final rx = _num(attrs['rx']);
          final ry = _num(attrs['ry']);
          final p = Path()
            ..addOval(Rect.fromCenter(
              center: Offset(cx, cy),
              width: rx * 2,
              height: ry * 2,
            ));
          shapes.add(_SvgShape(
            path: p,
            fill: attrs['fill'] ?? defaultFill,
            stroke: attrs['stroke'] ?? defaultStroke,
            strokeWidth: double.tryParse(attrs['stroke-width'] ?? '') ??
                defaultStrokeWidth,
            lineCap: attrs['stroke-linecap'] ?? defaultLineCap,
            lineJoin: attrs['stroke-linejoin'] ?? defaultLineJoin,
          ));
        case 'rect':
          final x = _num(attrs['x']);
          final y = _num(attrs['y']);
          final w = _num(attrs['width']);
          final h = _num(attrs['height']);
          final rx = _num(attrs['rx']);
          final ry = double.tryParse(attrs['ry'] ?? '') ?? rx;
          final p = Path()
            ..addRRect(RRect.fromRectAndRadius(
              Rect.fromLTWH(x, y, w, h),
              Radius.elliptical(rx, ry),
            ));
          shapes.add(_SvgShape(
            path: p,
            fill: attrs['fill'] ?? defaultFill,
            stroke: attrs['stroke'] ?? defaultStroke,
            strokeWidth: double.tryParse(attrs['stroke-width'] ?? '') ??
                defaultStrokeWidth,
            lineCap: attrs['stroke-linecap'] ?? defaultLineCap,
            lineJoin: attrs['stroke-linejoin'] ?? defaultLineJoin,
          ));
      }
    }
    return _SvgIconData(vbWidth, vbHeight, shapes);
  }

  static double _num(String? raw) => double.tryParse(raw ?? '') ?? 0;

  static List<double> _numbers(String raw) {
    return RegExp(r'-?(?:\d+\.?\d*|\.\d+)')
        .allMatches(raw)
        .map((m) => double.tryParse(m.group(0) ?? '') ?? 0)
        .toList(growable: false);
  }

  static Map<String, String> _parseAttributes(String raw) {
    final attrs = <String, String>{};
    final re = RegExp(r'([\w:-]+)\s*=\s*"([^"]*)"');
    for (final match in re.allMatches(raw)) {
      attrs[(match.group(1) ?? '').toLowerCase()] = match.group(2) ?? '';
    }
    return attrs;
  }
}

class _SvgShape {
  final Path path;
  final String fill;
  final String stroke;
  final double strokeWidth;
  final String lineCap;
  final String lineJoin;

  const _SvgShape({
    required this.path,
    required this.fill,
    required this.stroke,
    required this.strokeWidth,
    required this.lineCap,
    required this.lineJoin,
  });
}

class _SvgPainter extends CustomPainter {
  final _SvgIconData data;
  final Color? overrideColor;

  const _SvgPainter(this.data, this.overrideColor);

  @override
  void paint(Canvas canvas, Size size) {
    final scaleX = size.width / data.viewBoxWidth;
    final scaleY = size.height / data.viewBoxHeight;
    canvas.save();
    canvas.scale(scaleX, scaleY);
    for (final shape in data.shapes) {
      final fill = _color(shape.fill);
      if (fill != null) {
        canvas.drawPath(
          shape.path,
          Paint()
            ..style = PaintingStyle.fill
            ..color = fill,
        );
      }
      final stroke = _color(shape.stroke);
      if (stroke != null) {
        canvas.drawPath(
          shape.path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = shape.strokeWidth
            ..strokeCap = _cap(shape.lineCap)
            ..strokeJoin = _join(shape.lineJoin)
            ..color = stroke,
        );
      }
    }
    canvas.restore();
  }

  Color? _color(String raw) {
    final value = raw.trim().toLowerCase();
    if (value == 'none' || value.isEmpty) return null;
    if (value == 'currentcolor')
      return overrideColor ?? const Color(0xFF1A1A1A);
    if (value == '#fff' || value == '#ffffff') return Colors.white;
    if (value == '#000' || value == '#000000') return Colors.black;
    if (value.startsWith('#') && value.length == 7) {
      return Color(int.parse('FF${value.substring(1)}', radix: 16));
    }
    if (value.startsWith('#') && value.length == 4) {
      final r = value[1];
      final g = value[2];
      final b = value[3];
      return Color(int.parse('FF$r$r$g$g$b$b', radix: 16));
    }
    return null;
  }

  StrokeCap _cap(String raw) {
    return switch (raw) {
      'round' => StrokeCap.round,
      'square' => StrokeCap.square,
      _ => StrokeCap.butt,
    };
  }

  StrokeJoin _join(String raw) {
    return switch (raw) {
      'round' => StrokeJoin.round,
      'bevel' => StrokeJoin.bevel,
      _ => StrokeJoin.miter,
    };
  }

  @override
  bool shouldRepaint(covariant _SvgPainter oldDelegate) {
    return oldDelegate.data != data ||
        oldDelegate.overrideColor != overrideColor;
  }
}

/// 小型 SVG path 解析器，覆盖 H5 静态图标实际使用的全部命令。
///
/// SVG 的弧线标志位允许与后续坐标紧凑书写（例如 `a2 2 0 002 1.61`），
/// 其中 `0`、`0` 是两个独立的 large-arc/sweep 标志位，`2` 才是 dx。
/// 不能先按普通数字把所有 token 切开，否则 `002` 会被误当成一个数字，
/// 导致整段路径被错误解析或提前截断。
class _SvgPathParser {
  final String _source;
  final Path _path = Path();
  int _index = 0;
  Offset _current = Offset.zero;
  Offset _start = Offset.zero;
  Offset? _lastCubicControl;
  Offset? _lastQuadControl;
  String _lastCommand = '';

  _SvgPathParser(this._source);

  Path parse() {
    String? command;
    while (true) {
      _skipSeparators();
      if (_index >= _source.length) break;
      final token = _source[_index];
      if (_isCommand(token)) {
        command = token;
        _index++;
        if (token == 'z' || token == 'Z') {
          _path.close();
          _current = _start;
          _resetControls();
          _lastCommand = token;
          command = null;
        }
        continue;
      }
      if (command == null) {
        _index++;
        continue;
      }
      if (!_isNumberStart(token)) {
        // 非法字符不应吞掉后续命令；跳过单个字符后继续。
        _index++;
        continue;
      }

      final applied = command;
      final lower = applied.toLowerCase();
      final relative = applied == lower;
      switch (lower) {
        case 'm':
          final x = _readX(relative);
          final y = _readY(relative);
          _current = Offset(x, y);
          _start = _current;
          _path.moveTo(x, y);
          _lastCubicControl = null;
          _lastQuadControl = null;
          _lastCommand = applied;
          command = relative ? 'l' : 'L';
        case 'l':
          final x = _readX(relative);
          final y = _readY(relative);
          _path.lineTo(x, y);
          _current = Offset(x, y);
          _resetControls();
          _lastCommand = applied;
        case 'h':
          final raw = _readNumber();
          final x = relative ? _current.dx + raw : raw;
          _path.lineTo(x, _current.dy);
          _current = Offset(x, _current.dy);
          _resetControls();
          _lastCommand = applied;
        case 'v':
          final raw = _readNumber();
          final y = relative ? _current.dy + raw : raw;
          _path.lineTo(_current.dx, y);
          _current = Offset(_current.dx, y);
          _resetControls();
          _lastCommand = applied;
        case 'c':
          final x1 = _readX(relative);
          final y1 = _readY(relative);
          final x2 = _readX(relative);
          final y2 = _readY(relative);
          final x = _readX(relative);
          final y = _readY(relative);
          _path.cubicTo(x1, y1, x2, y2, x, y);
          _current = Offset(x, y);
          _lastCubicControl = Offset(x2, y2);
          _lastQuadControl = null;
          _lastCommand = applied;
        case 's':
          final previous = _lastCommand.toLowerCase();
          final reflected =
              (previous == 'c' || previous == 's') && _lastCubicControl != null
                  ? _current * 2 - _lastCubicControl!
                  : _current;
          final x2 = _readX(relative);
          final y2 = _readY(relative);
          final x = _readX(relative);
          final y = _readY(relative);
          _path.cubicTo(reflected.dx, reflected.dy, x2, y2, x, y);
          _current = Offset(x, y);
          _lastCubicControl = Offset(x2, y2);
          _lastQuadControl = null;
          _lastCommand = applied;
        case 'q':
          final x1 = _readX(relative);
          final y1 = _readY(relative);
          final x = _readX(relative);
          final y = _readY(relative);
          _path.quadraticBezierTo(x1, y1, x, y);
          _current = Offset(x, y);
          _lastQuadControl = Offset(x1, y1);
          _lastCubicControl = null;
          _lastCommand = applied;
        case 't':
          final previous = _lastCommand.toLowerCase();
          final reflected =
              (previous == 'q' || previous == 't') && _lastQuadControl != null
                  ? _current * 2 - _lastQuadControl!
                  : _current;
          final x = _readX(relative);
          final y = _readY(relative);
          _path.quadraticBezierTo(reflected.dx, reflected.dy, x, y);
          _current = Offset(x, y);
          _lastQuadControl = reflected;
          _lastCubicControl = null;
          _lastCommand = applied;
        case 'a':
          final rx = _readNumber();
          final ry = _readNumber();
          final rotationDegrees = _readNumber();
          final largeArc = _readFlag();
          final sweep = _readFlag();
          final x = _readX(relative);
          final y = _readY(relative);
          _appendArc(
            end: Offset(x, y),
            rxInput: rx,
            ryInput: ry,
            rotationDegrees: rotationDegrees,
            largeArc: largeArc,
            sweep: sweep,
          );
          _current = Offset(x, y);
          _resetControls();
          _lastCommand = applied;
        default:
          command = null;
      }
    }
    return _path;
  }

  /// 按 SVG 1.1 中心参数化公式追加椭圆弧。
  ///
  /// Flutter `Path.arcToPoint` 对紧凑标志位对应的 `largeArc + sweep`
  /// 组合在部分端点几何上会给出与浏览器不一致的椭圆尺寸，因此这里直接
  /// 按 SVG 规范求中心和起止角，再交给 `Path.arcTo` 绘制。
  void _appendArc({
    required Offset end,
    required double rxInput,
    required double ryInput,
    required double rotationDegrees,
    required bool largeArc,
    required bool sweep,
  }) {
    final start = _current;
    if ((start - end).distanceSquared < 1e-12) return;
    var rx = rxInput.abs();
    var ry = ryInput.abs();
    if (rx == 0 || ry == 0) {
      _path.lineTo(end.dx, end.dy);
      return;
    }

    final phi = rotationDegrees * math.pi / 180;
    final cosPhi = math.cos(phi);
    final sinPhi = math.sin(phi);
    final dx2 = (start.dx - end.dx) / 2;
    final dy2 = (start.dy - end.dy) / 2;
    final x1p = cosPhi * dx2 + sinPhi * dy2;
    final y1p = -sinPhi * dx2 + cosPhi * dy2;

    final lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry);
    if (lambda > 1) {
      final scale = math.sqrt(lambda);
      rx *= scale;
      ry *= scale;
    }

    final rx2 = rx * rx;
    final ry2 = ry * ry;
    final x1p2 = x1p * x1p;
    final y1p2 = y1p * y1p;
    final numerator = rx2 * ry2 - rx2 * y1p2 - ry2 * x1p2;
    final denominator = rx2 * y1p2 + ry2 * x1p2;
    final sign = largeArc == sweep ? -1.0 : 1.0;
    final coefficient = denominator == 0
        ? 0.0
        : sign * math.sqrt(math.max(0.0, numerator / denominator));
    final cxp = coefficient * (rx * y1p / ry);
    final cyp = coefficient * (-ry * x1p / rx);
    final cx = cosPhi * cxp - sinPhi * cyp + (start.dx + end.dx) / 2;
    final cy = sinPhi * cxp + cosPhi * cyp + (start.dy + end.dy) / 2;

    final ux = (x1p - cxp) / rx;
    final uy = (y1p - cyp) / ry;
    final vx = (-x1p - cxp) / rx;
    final vy = (-y1p - cyp) / ry;
    final startAngle = math.atan2(uy, ux);
    var sweepAngle = math.atan2(ux * vy - uy * vx, ux * vx + uy * vy);
    if (!sweep && sweepAngle > 0) sweepAngle -= math.pi * 2;
    if (sweep && sweepAngle < 0) sweepAngle += math.pi * 2;

    if (phi.abs() < 1e-9) {
      _path.arcTo(
        Rect.fromCenter(
          center: Offset(cx, cy),
          width: rx * 2,
          height: ry * 2,
        ),
        startAngle,
        sweepAngle,
        false,
      );
      return;
    }

    final source = Path()
      ..arcTo(
        Rect.fromCenter(
          center: Offset.zero,
          width: rx * 2,
          height: ry * 2,
        ),
        startAngle,
        sweepAngle,
        true,
      );
    final transform = Matrix4.identity()
      ..setEntry(0, 0, cosPhi)
      ..setEntry(0, 1, -sinPhi)
      ..setEntry(0, 3, cx)
      ..setEntry(1, 0, sinPhi)
      ..setEntry(1, 1, cosPhi)
      ..setEntry(1, 3, cy);
    _path.addPath(source, Offset.zero, matrix4: transform.storage);
  }

  bool _isCommand(String char) {
    final code = char.codeUnitAt(0);
    return (code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A);
  }

  bool _isNumberStart(String char) {
    final code = char.codeUnitAt(0);
    return (code >= 0x30 && code <= 0x39) ||
        char == '+' ||
        char == '-' ||
        char == '.';
  }

  bool _isDigit(String char) {
    final code = char.codeUnitAt(0);
    return code >= 0x30 && code <= 0x39;
  }

  void _skipSeparators() {
    while (_index < _source.length) {
      final code = _source.codeUnitAt(_index);
      if (code == 0x20 ||
          code == 0x09 ||
          code == 0x0A ||
          code == 0x0D ||
          code == 0x2C) {
        _index++;
      } else {
        break;
      }
    }
  }

  double _readNumber() {
    _skipSeparators();
    final start = _index;
    if (_index < _source.length) {
      final char = _source[_index];
      if (char == '+' || char == '-') _index++;
    }
    var hasDigits = false;
    while (_index < _source.length && _isDigit(_source[_index])) {
      hasDigits = true;
      _index++;
    }
    if (_index < _source.length && _source[_index] == '.') {
      _index++;
      while (_index < _source.length && _isDigit(_source[_index])) {
        hasDigits = true;
        _index++;
      }
    }
    if (!hasDigits) {
      _index = start;
      return 0;
    }
    if (_index < _source.length &&
        (_source[_index] == 'e' || _source[_index] == 'E')) {
      final exponentStart = _index;
      _index++;
      if (_index < _source.length &&
          (_source[_index] == '+' || _source[_index] == '-')) {
        _index++;
      }
      final digitsStart = _index;
      while (_index < _source.length && _isDigit(_source[_index])) {
        _index++;
      }
      if (_index == digitsStart) _index = exponentStart;
    }
    return double.tryParse(_source.substring(start, _index)) ?? 0;
  }

  bool _readFlag() {
    _skipSeparators();
    if (_index < _source.length) {
      final char = _source[_index];
      if (char == '0' || char == '1') {
        _index++;
        return char == '1';
      }
    }
    return _readNumber() != 0;
  }

  double _readX(bool relative) {
    final value = _readNumber();
    return relative ? _current.dx + value : value;
  }

  double _readY(bool relative) {
    final value = _readNumber();
    return relative ? _current.dy + value : value;
  }

  void _resetControls() {
    _lastCubicControl = null;
    _lastQuadControl = null;
  }
}
