import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// 直接渲染 H5 真源 SVG，避免用 Material 近似图标造成视觉漂移。
///
/// H5 图标均为 24×24 的线性 SVG（少量为 48×48），只使用 path/line/polyline/
/// polygon/circle/rect/ellipse 与常见路径命令。这里保持在资源层解析一次，
/// 绘制时按 viewBox 等比缩放，确保图标轮廓、线宽和颜色与 H5 一致。
class ZxH5SvgIcon extends StatefulWidget {
  final String asset;
  final double size;
  final Color? color;

  const ZxH5SvgIcon({
    Key? key,
    required this.asset,
    this.size = 24,
    this.color,
  }) : super(key: key);

  @override
  State<ZxH5SvgIcon> createState() => _ZxH5SvgIconState();
}

class _ZxH5SvgIconState extends State<ZxH5SvgIcon> {
  static final Map<String, Future<_SvgIconData>> _cache =
      <String, Future<_SvgIconData>>{};

  late Future<_SvgIconData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load(widget.asset);
  }

  @override
  void didUpdateWidget(covariant ZxH5SvgIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset != widget.asset) {
      _future = _load(widget.asset);
    }
  }

  static Future<_SvgIconData> _load(String asset) {
    return _cache.putIfAbsent(asset, () async {
      final source = await rootBundle.loadString(asset);
      return _SvgIconData.parse(source);
    });
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: FutureBuilder<_SvgIconData>(
        future: _future,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) return const SizedBox.shrink();
          return CustomPaint(
            size: Size.square(widget.size),
            painter: _SvgPainter(data, widget.color),
          );
        },
      ),
    );
  }
}

class _SvgIconData {
  final double viewBoxWidth;
  final double viewBoxHeight;
  final List<_SvgShape> shapes;

  const _SvgIconData(this.viewBoxWidth, this.viewBoxHeight, this.shapes);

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
          final p = Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));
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
    if (value == 'currentcolor') return overrideColor ?? const Color(0xFF1A1A1A);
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
    return oldDelegate.data != data || oldDelegate.overrideColor != overrideColor;
  }
}

/// 小型 SVG path 解析器，覆盖 H5 静态图标实际使用的全部命令。
class _SvgPathParser {
  final List<String> _tokens;
  final Path _path = Path();
  int _index = 0;
  Offset _current = Offset.zero;
  Offset _start = Offset.zero;
  Offset? _lastCubicControl;
  Offset? _lastQuadControl;
  String _lastCommand = '';

  _SvgPathParser(String source)
      : _tokens = RegExp(r'[a-zA-Z]|-?(?:\d+\.?\d*|\.\d+)')
            .allMatches(source)
            .map((m) => m.group(0) ?? '')
            .where((e) => e.isNotEmpty)
            .toList(growable: false);

  Path parse() {
    String? command;
    while (_index < _tokens.length) {
      final token = _tokens[_index];
      final isCommand = RegExp(r'^[a-zA-Z]$').hasMatch(token);
      if (isCommand) {
        command = token;
        _index++;
      } else if (command == null) {
        _index++;
        continue;
      }
      final lower = command.toLowerCase();
      final relative = command == lower;
      switch (lower) {
        case 'm':
          if (_index + 1 >= _tokens.length) return _path;
          var x = _numToken(_index++);
          var y = _numToken(_index++);
          if (relative) {
            x += _current.dx;
            y += _current.dy;
          }
          _current = Offset(x, y);
          _start = _current;
          _path.moveTo(x, y);
          _lastCubicControl = null;
          _lastQuadControl = null;
          _lastCommand = command;
          command = relative ? 'l' : 'L';
        case 'l':
          if (_index + 1 >= _tokens.length) return _path;
          var x = _numToken(_index++);
          var y = _numToken(_index++);
          if (relative) {
            x += _current.dx;
            y += _current.dy;
          }
          _path.lineTo(x, y);
          _current = Offset(x, y);
          _resetControls();
          _lastCommand = command;
        case 'h':
          if (_index >= _tokens.length) return _path;
          final raw = _numToken(_index++);
          final x = relative ? _current.dx + raw : raw;
          _path.lineTo(x, _current.dy);
          _current = Offset(x, _current.dy);
          _resetControls();
          _lastCommand = command;
        case 'v':
          if (_index >= _tokens.length) return _path;
          final raw = _numToken(_index++);
          final y = relative ? _current.dy + raw : raw;
          _path.lineTo(_current.dx, y);
          _current = Offset(_current.dx, y);
          _resetControls();
          _lastCommand = command;
        case 'c':
          if (_index + 5 >= _tokens.length) return _path;
          final x1 = _coord(_index++, relative, horizontal: true);
          final y1 = _coord(_index++, relative, horizontal: false);
          final x2 = _coord(_index++, relative, horizontal: true);
          final y2 = _coord(_index++, relative, horizontal: false);
          final x = _coord(_index++, relative, horizontal: true);
          final y = _coord(_index++, relative, horizontal: false);
          _path.cubicTo(x1, y1, x2, y2, x, y);
          _current = Offset(x, y);
          _lastCubicControl = Offset(x2, y2);
          _lastQuadControl = null;
          _lastCommand = command;
        case 's':
          if (_index + 3 >= _tokens.length) return _path;
          final previous = _lastCommand.toLowerCase();
          final reflected =
              (previous == 'c' || previous == 's') && _lastCubicControl != null
                  ? _current * 2 - _lastCubicControl!
                  : _current;
          final x2 = _coord(_index++, relative, horizontal: true);
          final y2 = _coord(_index++, relative, horizontal: false);
          final x = _coord(_index++, relative, horizontal: true);
          final y = _coord(_index++, relative, horizontal: false);
          _path.cubicTo(
              reflected.dx, reflected.dy, x2, y2, x, y);
          _current = Offset(x, y);
          _lastCubicControl = Offset(x2, y2);
          _lastQuadControl = null;
          _lastCommand = command;
        case 'q':
          if (_index + 3 >= _tokens.length) return _path;
          final x1 = _coord(_index++, relative, horizontal: true);
          final y1 = _coord(_index++, relative, horizontal: false);
          final x = _coord(_index++, relative, horizontal: true);
          final y = _coord(_index++, relative, horizontal: false);
          _path.quadraticBezierTo(x1, y1, x, y);
          _current = Offset(x, y);
          _lastQuadControl = Offset(x1, y1);
          _lastCubicControl = null;
          _lastCommand = command;
        case 't':
          if (_index + 1 >= _tokens.length) return _path;
          final previous = _lastCommand.toLowerCase();
          final reflected =
              (previous == 'q' || previous == 't') && _lastQuadControl != null
                  ? _current * 2 - _lastQuadControl!
                  : _current;
          final x = _coord(_index++, relative, horizontal: true);
          final y = _coord(_index++, relative, horizontal: false);
          _path.quadraticBezierTo(reflected.dx, reflected.dy, x, y);
          _current = Offset(x, y);
          _lastQuadControl = reflected;
          _lastCubicControl = null;
          _lastCommand = command;
        case 'a':
          if (_index + 6 >= _tokens.length) return _path;
          final rx = _numToken(_index++).abs();
          final ry = _numToken(_index++).abs();
          final rotation = _numToken(_index++);
          final largeArc = _numToken(_index++) != 0;
          final sweep = _numToken(_index++) != 0;
          var x = _numToken(_index++);
          var y = _numToken(_index++);
          if (relative) {
            x += _current.dx;
            y += _current.dy;
          }
          if (rx == 0 || ry == 0) {
            _path.lineTo(x, y);
          } else {
            _path.arcToPoint(
              Offset(x, y),
              radius: Radius.elliptical(rx, ry),
              rotation: rotation,
              largeArc: largeArc,
              clockwise: sweep,
            );
          }
          _current = Offset(x, y);
          _resetControls();
          _lastCommand = command;
        case 'z':
          _path.close();
          _current = _start;
          _resetControls();
          _lastCommand = command;
          command = null;
        default:
          _index++;
      }
    }
    return _path;
  }

  double _numToken(int index) => double.tryParse(_tokens[index]) ?? 0;

  double _coord(int index, bool relative, {required bool horizontal}) {
    final raw = _numToken(index);
    if (!relative) return raw;
    return raw + (horizontal ? _current.dx : _current.dy);
  }

  void _resetControls() {
    _lastCubicControl = null;
    _lastQuadControl = null;
  }
}
