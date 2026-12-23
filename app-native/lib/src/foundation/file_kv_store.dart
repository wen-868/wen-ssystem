import 'dart:convert';
import 'dart:io';

import 'platform_ports.dart';

/// 基于单个 JSON 文件的持久化 KV 存储（无平台插件依赖）。
///
/// 用于 outbox/会话等小体量关键数据；写入采用 tmp+rename 降低半写风险。
class JsonFileKeyValueStore implements KeyValueStorePort {
  JsonFileKeyValueStore(this.filePath);

  final String filePath;
  Future<void> _pending = Future<void>.value();

  Future<T> _serial<T>(Future<T> Function() action) {
    final next = _pending.then((_) => action(), onError: (_) => action());
    _pending = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<Map<String, String>> _readMap() async {
    final file = File(filePath);
    if (!await file.exists()) return <String, String>{};
    try {
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return <String, String>{};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, String>{};
      final out = <String, String>{};
      decoded.forEach((k, v) {
        if (k is String && v is String) out[k] = v;
      });
      return out;
    } catch (_) {
      // 损坏文件不阻断应用启动；调用方可按空存储继续并由上层记录诊断。
      return <String, String>{};
    }
  }

  Future<void> _writeMap(Map<String, String> map) async {
    final file = File(filePath);
    final dir = file.parent;
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final tmp = File('$filePath.tmp');
    final payload = jsonEncode(map);
    await tmp.writeAsString(payload, flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await tmp.rename(filePath);
  }

  @override
  Future<String?> read(String key) {
    return _serial(() async {
      final map = await _readMap();
      return map[key];
    });
  }

  @override
  Future<void> write(String key, String value) {
    return _serial(() async {
      final map = await _readMap();
      map[key] = value;
      await _writeMap(map);
    });
  }

  @override
  Future<void> delete(String key) {
    return _serial(() async {
      final map = await _readMap();
      if (map.remove(key) != null) {
        await _writeMap(map);
      }
    });
  }

  @override
  Future<Map<String, String>> readAll({String? prefix}) {
    return _serial(() async {
      final map = await _readMap();
      if (prefix == null) return map;
      final out = <String, String>{};
      map.forEach((k, v) {
        if (k.startsWith(prefix)) out[k] = v;
      });
      return out;
    });
  }
}
