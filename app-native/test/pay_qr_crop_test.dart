import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/foundation/pay_qr_crop.dart';

Uint8List _posterWithQr({
  int width = 600,
  int height = 800,
  int qrLeft = 150,
  int qrTop = 250,
  int qrSize = 300,
}) {
  final rgba = Uint8List(width * height * 4);
  for (var i = 0; i < rgba.length; i += 4) {
    rgba[i] = 255;
    rgba[i + 1] = 255;
    rgba[i + 2] = 255;
    rgba[i + 3] = 255;
  }

  void fillRect(int left, int top, int w, int h, int r, int g, int b) {
    for (var y = top; y < top + h && y < height; y++) {
      for (var x = left; x < left + w && x < width; x++) {
        if (x < 0 || y < 0) continue;
        final i = (y * width + x) * 4;
        rgba[i] = r;
        rgba[i + 1] = g;
        rgba[i + 2] = b;
        rgba[i + 3] = 255;
      }
    }
  }

  // 模拟支付海报：顶部品牌色、底部说明条，二维码位于中上部。
  fillRect(0, 0, width, 120, 7, 193, 96);
  fillRect(90, 660, 420, 16, 120, 120, 120);
  fillRect(140, 700, 320, 12, 170, 170, 170);

  const modules = 25;
  final moduleSize = qrSize / modules;
  bool finderDark(int row, int col) {
    const origins = <List<int>>[
      [0, 0],
      [18, 0],
      [0, 18],
    ];
    for (final origin in origins) {
      final r = row - origin[0];
      final c = col - origin[1];
      if (r < 0 || r >= 7 || c < 0 || c >= 7) continue;
      final ring = r == 0 || r == 6 || c == 0 || c == 6;
      final center = r >= 2 && r <= 4 && c >= 2 && c <= 4;
      return ring || center;
    }
    return ((row * 7 + col * 11) % 3) == 0;
  }

  for (var row = 0; row < modules; row++) {
    for (var col = 0; col < modules; col++) {
      if (!finderDark(row, col)) continue;
      final left = (qrLeft + col * moduleSize).round();
      final top = (qrTop + row * moduleSize).round();
      final right = (qrLeft + (col + 1) * moduleSize).round();
      final bottom = (qrTop + (row + 1) * moduleSize).round();
      fillRect(left, top, right - left, bottom - top, 18, 18, 18);
    }
  }
  return rgba;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('从支付海报中自动识别二维码定位角并裁出二维码区域', () {
    const width = 600;
    const height = 800;
    final rect = detectPaymentQrRect(
      _posterWithQr(width: width, height: height),
      width,
      height,
    );
    expect(rect, isNotNull);
    expect(rect!.left, inInclusiveRange(90, 160));
    expect(rect.top, inInclusiveRange(180, 280));
    expect(rect.width, inInclusiveRange(280, 410));
    expect(rect.height, inInclusiveRange(280, 410));
    expect(rect.width, lessThan(width * 0.8));
    expect(rect.height, lessThan(height * 0.8));
  });

  test('非二维码长海报回退到中心方形裁剪，方形图不强行裁剪', () {
    const width = 400;
    const height = 800;
    final plain = Uint8List(width * height * 4);
    for (var i = 0; i < plain.length; i += 4) {
      plain[i] = 245;
      plain[i + 1] = 245;
      plain[i + 2] = 245;
      plain[i + 3] = 255;
    }
    final rect = detectPaymentQrRect(plain, width, height);
    expect(rect, isNotNull);
    expect(rect!.width, rect.height);
    expect(rect.width, lessThan(width));

    final square = Uint8List(width * width * 4);
    for (var i = 0; i < square.length; i += 4) {
      square[i] = 245;
      square[i + 1] = 245;
      square[i + 2] = 245;
      square[i + 3] = 255;
    }
    expect(detectPaymentQrRect(square, width, width), isNull);
  });

  test('图片级裁切输出只保留二维码区域而不是整张海报', () async {
    const width = 600;
    const height = 800;
    final rgba = _posterWithQr(width: width, height: height);
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      width,
      height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    final sourceImage = await completer.future;
    final sourcePng = await sourceImage.toByteData(
      format: ui.ImageByteFormat.png,
    );
    expect(sourcePng, isNotNull);

    final cropped = await cropPaymentQrImage(
      sourcePng!.buffer.asUint8List(),
    );
    expect(cropped, isNotNull);
    final codec = await ui.instantiateImageCodec(cropped!);
    final frame = await codec.getNextFrame();
    expect(frame.image.width, lessThan(width * 0.8));
    expect(frame.image.height, lessThan(height * 0.8));
    expect(frame.image.width, inInclusiveRange(260, 420));
    expect(frame.image.height, inInclusiveRange(260, 420));
    frame.image.dispose();
    codec.dispose();
    sourceImage.dispose();
  });
}
