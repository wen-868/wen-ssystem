/// 统一相机扫码调用入口：所有业务页面只经这里调用统一能力 Hub 的 `scanner.scan`，
/// 由原生 `ZxScannerActivity` 打开真实相机预览并自动识别（无需拍照确认）。
///
/// 不同业务入口自行决定：
/// - `continuous: true`（开单连续录码、追溯码等）：原生相机不关闭，累计多个条码后点「完成」一次性回传；
/// - `continuous: false`（商品查询、物流单号、商品条码字段等）：识别到第一个确认条码后自动回传并关闭相机；
/// - `dedupe: true`（追溯码）：同一扫码会话内同码只接收一次；
/// - `dedupe: false`（扫码选商品）：同一条码移开取景框后再次扫描会再次回传，由业务累加数量；
/// - 取消返回 `errorCode == 'CANCELLED'`；失败返回真实错误码/文案，由页面决定是否给出提示或回退手动录入。
library;

import '../hybrid/platform_capabilities.dart';

class ZxCameraScanResult {
  const ZxCameraScanResult({
    this.codes = const <String>[],
    this.errorCode = '',
    this.message = '',
  });

  /// 原生实际解码并确认的条码（保持扫描顺序）。空列表表示未取得条码。
  final List<String> codes;

  /// 原生错误码：CANCELLED / PERMISSION_DENIED / CAMERA_FAILED / NOT_FOUND / UNAVAILABLE...
  final String errorCode;

  /// 原生返回的用户文案（可能为空）。
  final String message;

  bool get hasCodes => codes.isNotEmpty;

  bool get cancelled => errorCode == 'CANCELLED';
}

Future<ZxCameraScanResult> zxCameraScan({
  required String hint,
  required bool continuous,
  bool dedupe = true,
}) async {
  final scan = await zxPlatformCapabilities.invoke(
    'scanner.scan',
    <String, dynamic>{
      'hint': hint,
      'continuous': continuous,
      'dedupe': dedupe,
    },
  );
  if (scan['available'] == true) {
    final codes = <String>[];
    final raw = scan['codes'];
    if (raw is List) {
      for (final e in raw) {
        final s = e.toString().trim();
        if (s.isNotEmpty) codes.add(s);
      }
    }
    if (codes.isEmpty) {
      final single = (scan['code']?.toString() ?? '').trim();
      if (single.isNotEmpty) codes.add(single);
    }
    return ZxCameraScanResult(codes: codes);
  }
  return ZxCameraScanResult(
    errorCode: scan['code']?.toString() ?? 'UNAVAILABLE',
    message: (scan['message']?.toString() ?? '').trim(),
  );
}
