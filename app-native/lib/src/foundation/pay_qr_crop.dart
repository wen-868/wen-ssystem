import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// 收银台固定收款码只展示二维码本体。
///
/// 商户上传的图片经常是整张支付海报/截图（带标题、说明、按钮等），
/// 这里用二维码三个定位角（1:1:3:1:1）自动计算二维码区域并裁切；
/// 识别不到且图片不是方形海报时，回退到中心方形裁剪，避免整张海报铺满收银台。
class ZxQrCropRect {
  final int left;
  final int top;
  final int width;
  final int height;

  const ZxQrCropRect({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });
}

/// 识别 RGBA 图片中的二维码区域（坐标为原图像素）。
///
/// 返回 `null` 表示图片本身已是方形二维码候选，不需要裁剪。
ZxQrCropRect? detectPaymentQrRect(
  Uint8List rgba,
  int width,
  int height,
) {
  if (width < 21 || height < 21 || rgba.length < width * height * 4) {
    return null;
  }

  const maxSide = 480.0;
  final scale = math.max(1.0, math.max(width, height) / maxSide);
  final sw = math.max(1, (width / scale).floor());
  final sh = math.max(1, (height / scale).floor());
  final gray = Uint8List(sw * sh);
  for (var y = 0; y < sh; y++) {
    final sy = math.min(height - 1, (y * scale).floor());
    final rowOffset = sy * width * 4;
    for (var x = 0; x < sw; x++) {
      final sx = math.min(width - 1, (x * scale).floor());
      final i = rowOffset + sx * 4;
      final r = rgba[i];
      final g = rgba[i + 1];
      final b = rgba[i + 2];
      final a = rgba[i + 3] / 255.0;
      final luminance = (r * 299 + g * 587 + b * 114) / 1000.0;
      final composited = 255.0 * (1 - a) + luminance * a;
      gray[y * sw + x] = composited.round().clamp(0, 255);
    }
  }

  final threshold = _otsuThreshold(gray);
  final isDark = Uint8List(sw * sh);
  var darkCount = 0;
  for (var i = 0; i < gray.length; i++) {
    if (gray[i] <= threshold) {
      isDark[i] = 1;
      darkCount++;
    }
  }
  if (darkCount < 40) return _fallbackRect(width, height);

  final clusters = <_FinderCluster>[];
  for (var y = 0; y < sh; y++) {
    final runs = <_Run>[];
    var x = 0;
    while (x < sw) {
      final dark = isDark[y * sw + x] != 0;
      final start = x;
      x++;
      while (x < sw && (isDark[y * sw + x] != 0) == dark) {
        x++;
      }
      runs.add(_Run(dark, x - start, start));
    }

    for (var i = 0; i + 4 < runs.length; i++) {
      final r0 = runs[i];
      final r1 = runs[i + 1];
      final r2 = runs[i + 2];
      final r3 = runs[i + 3];
      final r4 = runs[i + 4];
      if (!r0.dark || r1.dark || !r2.dark || r3.dark || !r4.dark) continue;
      final total = r0.length + r1.length + r2.length + r3.length + r4.length;
      if (total < 7) continue;
      final unit = total / 7.0;
      if (!_ratioOk(r0.length, unit) ||
          !_ratioOk(r1.length, unit) ||
          !_ratioOk(r2.length, unit, center: true) ||
          !_ratioOk(r3.length, unit) ||
          !_ratioOk(r4.length, unit)) {
        continue;
      }
      final cx = (r2.start + r2.length / 2.0).round();
      final vertical = _verticalFinder(isDark, sw, sh, cx, y, unit);
      if (vertical == null) continue;
      _addCandidate(
        clusters,
        cx.toDouble(),
        vertical.centerY,
        (unit + vertical.unit) / 2.0,
      );
    }
  }

  final valid = clusters.where((c) => c.count >= 3).toList()
    ..sort((a, b) => b.count.compareTo(a.count));
  if (valid.length < 3) return _fallbackRect(width, height);

  final candidates = valid.take(8).toList();
  _FinderTriple? best;
  for (var i = 0; i < candidates.length - 2; i++) {
    for (var j = i + 1; j < candidates.length - 1; j++) {
      for (var k = j + 1; k < candidates.length; k++) {
        final triple = _scoreTriple(
          candidates[i],
          candidates[j],
          candidates[k],
        );
        if (triple != null && (best == null || triple.score > best.score)) {
          best = triple;
        }
      }
    }
  }
  if (best == null) return _fallbackRect(width, height);

  final units = <double>[best.a.unit, best.b.unit, best.c.unit]..sort();
  final unit = units[1];
  final cx = <double>[best.a.x, best.b.x, best.c.x];
  final cy = <double>[best.a.y, best.b.y, best.c.y];
  final left = (cx.reduce(math.min) - 5.5 * unit) * scale;
  final top = (cy.reduce(math.min) - 5.5 * unit) * scale;
  final right = (cx.reduce(math.max) + 5.5 * unit) * scale;
  final bottom = (cy.reduce(math.max) + 5.5 * unit) * scale;
  final cropLeft = left.floor().clamp(0, width - 1);
  final cropTop = top.floor().clamp(0, height - 1);
  final cropRight = right.ceil().clamp(cropLeft + 1, width);
  final cropBottom = bottom.ceil().clamp(cropTop + 1, height);
  final rect = ZxQrCropRect(
    left: cropLeft,
    top: cropTop,
    width: cropRight - cropLeft,
    height: cropBottom - cropTop,
  );
  if (rect.width < 21 || rect.height < 21) {
    return _fallbackRect(width, height);
  }
  return rect;
}

/// 裁切二维码并输出 PNG；无法识别、无裁剪必要时返回原图。
Future<Uint8List?> cropPaymentQrImage(Uint8List source) async {
  if (source.isEmpty) return null;
  ui.Codec? codec;
  ui.Image? image;
  ui.Image? cropped;
  try {
    codec = await ui.instantiateImageCodec(source);
    final frame = await codec.getNextFrame();
    image = frame.image;
    final width = image.width;
    final height = image.height;
    final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (byteData == null) return source;
    final rect = detectPaymentQrRect(
      byteData.buffer.asUint8List(),
      width,
      height,
    );
    if (rect == null) return source;
    if (rect.width >= width * 0.97 && rect.height >= height * 0.97) {
      return source;
    }

    const maxSide = 512.0;
    final ratio = math.min(
      1.0,
      maxSide / math.max(rect.width, rect.height),
    );
    final destW = math.max(1, (rect.width * ratio).round());
    final destH = math.max(1, (rect.height * ratio).round());
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawImageRect(
      image,
      ui.Rect.fromLTWH(
        rect.left.toDouble(),
        rect.top.toDouble(),
        rect.width.toDouble(),
        rect.height.toDouble(),
      ),
      ui.Rect.fromLTWH(0, 0, destW.toDouble(), destH.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    cropped = await picture.toImage(destW, destH);
    final output = await cropped.toByteData(format: ui.ImageByteFormat.png);
    return output?.buffer.asUint8List() ?? source;
  } catch (_) {
    return source;
  } finally {
    cropped?.dispose();
    image?.dispose();
    codec?.dispose();
  }
}

int _otsuThreshold(Uint8List gray) {
  final histogram = List<int>.filled(256, 0);
  var total = 0;
  var sum = 0.0;
  for (final value in gray) {
    histogram[value]++;
    total++;
    sum += value;
  }
  var weightBackground = 0;
  var sumBackground = 0.0;
  var bestVariance = -1.0;
  var threshold = 128;
  for (var i = 0; i < 256; i++) {
    weightBackground += histogram[i];
    if (weightBackground == 0) continue;
    final weightForeground = total - weightBackground;
    if (weightForeground == 0) break;
    sumBackground += i * histogram[i];
    final meanBackground = sumBackground / weightBackground;
    final meanForeground = (sum - sumBackground) / weightForeground;
    final diff = meanBackground - meanForeground;
    final variance = weightBackground * weightForeground * diff * diff;
    if (variance > bestVariance) {
      bestVariance = variance;
      threshold = i;
    }
  }
  return threshold;
}

bool _ratioOk(int length, double unit, {bool center = false}) {
  final expected = (center ? 3.0 : 1.0) * unit;
  final tolerance =
      math.max(center ? 2.0 : 1.2, unit * (center ? 0.72 : 0.55));
  return (length - expected).abs() <= tolerance;
}

({double centerY, double unit})? _verticalFinder(
  Uint8List isDark,
  int width,
  int height,
  int x,
  int yHint,
  double expectedUnit,
) {
  final cx = x.clamp(0, width - 1);
  final margin = (expectedUnit * 5.5).ceil();
  final startY = math.max(0, yHint - margin);
  final endY = math.min(height - 1, yHint + margin);
  final runs = <_Run>[];
  var y = startY;
  while (y <= endY) {
    final dark = isDark[y * width + cx] != 0;
    final start = y;
    y++;
    while (y <= endY && (isDark[y * width + cx] != 0) == dark) {
      y++;
    }
    runs.add(_Run(dark, y - start, start));
  }
  for (var i = 0; i + 4 < runs.length; i++) {
    final r0 = runs[i];
    final r1 = runs[i + 1];
    final r2 = runs[i + 2];
    final r3 = runs[i + 3];
    final r4 = runs[i + 4];
    if (!r0.dark || r1.dark || !r2.dark || r3.dark || !r4.dark) continue;
    final total = r0.length + r1.length + r2.length + r3.length + r4.length;
    if (total < 7) continue;
    final unit = total / 7.0;
    if ((unit - expectedUnit).abs() >
        math.max(1.8, expectedUnit * 0.6)) {
      continue;
    }
    if (!_ratioOk(r0.length, unit) ||
        !_ratioOk(r1.length, unit) ||
        !_ratioOk(r2.length, unit, center: true) ||
        !_ratioOk(r3.length, unit) ||
        !_ratioOk(r4.length, unit)) {
      continue;
    }
    final centerY = r2.start + r2.length / 2.0;
    if ((centerY - yHint).abs() > math.max(4.0, expectedUnit * 3.5)) {
      continue;
    }
    return (centerY: centerY, unit: unit);
  }
  return null;
}

void _addCandidate(
  List<_FinderCluster> clusters,
  double x,
  double y,
  double unit,
) {
  for (final cluster in clusters) {
    final dx = cluster.x - x;
    final dy = cluster.y - y;
    final maxDistance = math.max(6.0, cluster.unit * 3.0);
    if (dx * dx + dy * dy > maxDistance * maxDistance) continue;
    final ratio = unit / cluster.unit;
    if (ratio < 0.6 || ratio > 1.6) continue;
    final count = cluster.count + 1;
    cluster.x = (cluster.x * cluster.count + x) / count;
    cluster.y = (cluster.y * cluster.count + y) / count;
    cluster.unit = (cluster.unit * cluster.count + unit) / count;
    cluster.count = count;
    return;
  }
  clusters.add(_FinderCluster(x, y, unit));
}

_FinderTriple? _scoreTriple(
  _FinderCluster a,
  _FinderCluster b,
  _FinderCluster c,
) {
  final sorted = <_FinderCluster>[a, b, c]
    ..sort((p, q) => (p.x + p.y).compareTo(q.x + q.y));
  final tl = sorted[0];
  final remaining = <_FinderCluster>[sorted[1], sorted[2]]
    ..sort((p, q) => (p.x - p.y).compareTo(q.x - q.y));
  final bl = remaining[0];
  final tr = remaining[1];
  final ux = tr.x - tl.x;
  final uy = tr.y - tl.y;
  final vx = bl.x - tl.x;
  final vy = bl.y - tl.y;
  final d1 = math.sqrt(ux * ux + uy * uy);
  final d2 = math.sqrt(vx * vx + vy * vy);
  if (d1 < 8 || d2 < 8) return null;
  if ((d1 - d2).abs() / math.max(d1, d2) > 0.28) return null;
  if ((ux * vx + uy * vy).abs() / (d1 * d2) > 0.28) return null;
  final units = <double>[tl.unit, tr.unit, bl.unit]..sort();
  if (units.last / units.first > 1.8) return null;
  return _FinderTriple(tl, tr, bl, d1 + d2);
}

ZxQrCropRect? _fallbackRect(int width, int height) {
  final minSide = math.min(width, height);
  final maxSide = math.max(width, height);
  if (maxSide / minSide <= 1.12) return null;
  final side = (minSide * 0.82).round().clamp(21, minSide);
  return ZxQrCropRect(
    left: ((width - side) / 2).round(),
    top: ((height - side) / 2).round(),
    width: side,
    height: side,
  );
}

class _Run {
  final bool dark;
  final int length;
  final int start;

  const _Run(this.dark, this.length, this.start);
}

class _FinderCluster {
  double x;
  double y;
  double unit;
  int count;

  _FinderCluster(this.x, this.y, this.unit) : count = 1;
}

class _FinderTriple {
  final _FinderCluster a;
  final _FinderCluster b;
  final _FinderCluster c;
  final double score;

  const _FinderTriple(this.a, this.b, this.c, this.score);
}
