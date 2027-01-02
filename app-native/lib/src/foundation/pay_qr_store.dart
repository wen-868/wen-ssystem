import 'dart:convert';

import '../sync/sync_service.dart';
import 'platform_ports.dart';

/// 固定个人收款码（微信 / 支付宝）在本机的持久化。
///
/// 企业信息（H5 长尾页）经受控 Bridge `cache.put` 写入同一个 app-private KV；
/// 原生收银台读取同一键展示收款码。固定收款码只做展示与人工确认，不伪造支付回调。
abstract final class ZxPayQrStore {
  static const String cachePrefix = 'zx.hybrid.cache.';
  static const String logicalKey = 'pay.qr.codes.v1';
  static const String storageKey = '$cachePrefix$logicalKey';

  static Future<Map<String, String>> read({KeyValueStorePort? store}) async {
    final target = store ?? ZxSyncBootstrap.defaultKv;
    final raw = await target.read(storageKey);
    if (raw == null || raw.trim().isEmpty) return const <String, String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const <String, String>{};
      final out = <String, String>{};
      for (final entry in decoded.entries) {
        final key = entry.key.toString();
        final value = entry.value;
        if (value is String && value.trim().isNotEmpty) out[key] = value;
      }
      return out;
    } catch (_) {
      return const <String, String>{};
    }
  }

  static Future<void> write(
    Map<String, String> codes, {
    KeyValueStorePort? store,
  }) async {
    final target = store ?? ZxSyncBootstrap.defaultKv;
    await target.write(storageKey, jsonEncode(codes));
  }
}
