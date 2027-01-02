import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../api/zx_api_client.dart';
import 'platform_ports.dart';

/// 全局业务设置（与 H5 `src/utils/business-settings.ts` 同源）。
///
/// - 金额/价格小数位：`price_decimal_places`
/// - 数量小数位：`quantity_decimal_places`
///
/// 取值支持 `'auto'`（自适应去尾零）或 `'0'`~`'6'`（固定小数位）。
/// 从 `/api/admin/sys-config` 拉取，并同步在 app-private KV 中缓存；
/// 混合容器内 H5 设置页保存后也会通过受控 Bridge 写入同一缓存键。
abstract final class ZxBusinessSettings {
  static const String priceKey = 'price_decimal_places';
  static const String quantityKey = 'quantity_decimal_places';

  /// 与 H5 设置页共用同一 app-private KV 命名空间。
  static const String cacheKey = 'zx.native.business.settings.v1';
  static const String storageKey = 'zx.hybrid.cache.$cacheKey';

  /// 未配置时保持原生原有展示口径（由各展示入口传入 unsetMode）；
  /// 服务端/缓存一旦有配置值，立即在全局生效。
  static String? _priceMode;
  static String? _quantityMode;

  /// 设置变化时递增，供原生页面重建。
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static String get priceMode => _priceMode ?? 'auto';
  static String get quantityMode => _quantityMode ?? 'auto';

  static bool get hasPriceMode => _priceMode != null;
  static bool get hasQuantityMode => _quantityMode != null;

  static bool get priceAuto => priceMode == 'auto';
  static bool get quantityAuto => quantityMode == 'auto';

  /// 供混合会话上下文使用的数值：自适应以 6 位上限表示。
  static int get priceDecimals => priceAuto ? 6 : _parsePlaces(priceMode, 2);
  static int get quantityDecimals =>
      quantityAuto ? 6 : _parsePlaces(quantityMode, 0);

  static void resetForTest() {
    _priceMode = null;
    _quantityMode = null;
    revision.value++;
  }

  /// 从 app-private KV 读取缓存（启动时先于网络请求执行）。
  static Future<void> loadCache(KeyValueStorePort store) async {
    try {
      final raw = await store.read(storageKey);
      if (raw == null || raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        applyValues(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {
      // 缓存损坏时保持默认值，不阻断启动。
    }
  }

  /// 从服务端 `/api/admin/sys-config` 拉取最新全局设置并写回本机缓存。
  static Future<void> refresh(
    ZxApiClient client, {
    KeyValueStorePort? store,
  }) async {
    try {
      final res = await client.request('GET', '/api/admin/sys-config');
      final data = res.dataAsMap;
      final values = <String, dynamic>{};
      final all = data['all'];
      if (all is List) {
        for (final row in all) {
          if (row is! Map) continue;
          final key = (row['configKey'] ?? row['config_key'] ?? '').toString();
          if (key == priceKey || key == quantityKey) {
            values[key] = (row['configValue'] ?? row['config_value'] ?? '').toString();
          }
        }
      }
      final grouped = data['grouped'];
      if (values.isEmpty && grouped is Map) {
        for (final group in grouped.values) {
          if (group is! List) continue;
          for (final row in group) {
            if (row is! Map) continue;
            final key = (row['configKey'] ?? row['config_key'] ?? '').toString();
            if (key == priceKey || key == quantityKey) {
              values[key] = (row['configValue'] ?? row['config_value'] ?? '').toString();
            }
          }
        }
      }
      if (values.isEmpty) return;
      applyValues(values);
      if (store != null) {
        final cached = <String, String>{
          if (_priceMode != null) priceKey: _priceMode!,
          if (_quantityMode != null) quantityKey: _quantityMode!,
        };
        await store.write(storageKey, jsonEncode(cached));
      }
    } catch (_) {
      // 网络失败保留上次缓存/默认值，不把已生效的小数位清空。
    }
  }

  /// 应用一组原始配置值（支持 `auto` / 中文“自适应” / 0~6）。
  static void applyValues(Map<String, dynamic> values) {
    var changed = false;
    final rawPrice = values[priceKey];
    if (rawPrice != null) {
      final next = _normalizeMode(rawPrice);
      if (next != null && next != _priceMode) {
        _priceMode = next;
        changed = true;
      }
    }
    final rawQty = values[quantityKey];
    if (rawQty != null) {
      final next = _normalizeMode(rawQty);
      if (next != null && next != _quantityMode) {
        _quantityMode = next;
        changed = true;
      }
    }
    if (changed) revision.value++;
  }

  /// 与 H5 `formatMoneyNumber` / `formatPriceNumber` 同口径的金额文本。
  static String formatMoney(
    dynamic value, {
    bool grouping = false,
    String unsetMode = 'auto',
  }) {
    return _format(
      value,
      _priceMode ?? unsetMode,
      fallbackPlaces: 2,
      grouping: grouping,
    );
  }

  /// 与 H5 `formatQuantityNumber` 同口径的数量文本。
  static String formatQuantity(
    dynamic value, {
    bool grouping = false,
    String unsetMode = 'auto',
  }) {
    return _format(
      value,
      _quantityMode ?? unsetMode,
      fallbackPlaces: 0,
      grouping: grouping,
    );
  }

  static String formatMoneyWithSymbol(
    dynamic value, {
    bool grouping = true,
    String unsetMode = 'auto',
  }) {
    return '¥${formatMoney(value, grouping: grouping, unsetMode: unsetMode)}';
  }

  static String _format(
    dynamic value,
    String mode, {
    required int fallbackPlaces,
    required bool grouping,
  }) {
    final number = _toNumber(value);
    if (!number.isFinite) return '0';
    final safe = number == 0 ? 0.0 : number;
    final negative = safe < 0;
    final abs = safe.abs();

    String fixed;
    if (mode == 'auto') {
      final rounded = double.parse(abs.toStringAsFixed(6));
      fixed = rounded.toStringAsFixed(6);
      if (fixed.contains('.')) {
        fixed = fixed.replaceFirst(RegExp(r'0+$'), '');
        fixed = fixed.replaceFirst(RegExp(r'\.$'), '');
      }
    } else {
      final places = _parsePlaces(mode, fallbackPlaces);
      fixed = abs.toStringAsFixed(places);
    }

    final parts = fixed.split('.');
    var digits = parts.first;
    if (grouping) {
      final buffer = StringBuffer();
      for (var i = 0; i < digits.length; i++) {
        if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
        buffer.write(digits[i]);
      }
      digits = buffer.toString();
    }
    final decimal = parts.length > 1 ? '.${parts[1]}' : '';
    final isZero = fixed == '0' || fixed == '0.0';
    return '${negative && !isZero ? '-' : ''}$digits$decimal';
  }

  static String? _normalizeMode(dynamic raw) {
    final text = (raw ?? '').toString().trim().toLowerCase();
    if (text.isEmpty) return null;
    if (text == 'auto' || text == '自适应') return 'auto';
    final parsed = int.tryParse(text);
    if (parsed == null) {
      final numeric = double.tryParse(text);
      if (numeric == null || !numeric.isFinite) return null;
      return numeric.round().clamp(0, 6).toString();
    }
    return parsed.clamp(0, 6).toString();
  }

  static int _parsePlaces(String mode, int fallback) {
    final parsed = int.tryParse(mode);
    if (parsed == null) return fallback;
    return parsed.clamp(0, 6);
  }

  static double _toNumber(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toDouble();
    if (value is String) {
      final t = value.trim();
      if (t.isEmpty) return 0;
      return double.tryParse(t) ?? 0;
    }
    return 0;
  }
}
