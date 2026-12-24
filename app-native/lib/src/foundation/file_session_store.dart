import 'dart:async';
import 'dart:convert';

import 'platform_ports.dart';

/// 会话持久化：写入 app-private 的 [KeyValueStorePort]（原子/串行写入语义沿用
/// JsonFileKeyValueStore）。会话里含令牌，只落应用私有目录，不进入日志。
class FileSessionStore implements SessionStorePort {
  FileSessionStore({
    required KeyValueStorePort storage,
    this.storageKey = 'zx.session.v1',
  }) : _storage = storage;

  final KeyValueStorePort _storage;
  final String storageKey;
  final StreamController<SessionContext> _controller =
      StreamController<SessionContext>.broadcast();

  SessionContext? _cached;

  @override
  Stream<SessionContext> get changes => _controller.stream;

  @override
  Future<SessionContext> read() async {
    final cached = _cached;
    if (cached != null) return cached;
    final raw = await _storage.read(storageKey);
    if (raw == null || raw.isEmpty) {
      _cached = SessionContext.empty;
      return _cached!;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        _cached = SessionContext.fromJson(Map<String, dynamic>.from(decoded));
        return _cached!;
      }
    } catch (_) {
      // 损坏的会话文件按未登录处理，不阻断启动。
    }
    _cached = SessionContext.empty;
    return _cached!;
  }

  @override
  Future<void> save(SessionContext context) async {
    _cached = context;
    await _storage.write(storageKey, jsonEncode(context.toJson()));
    if (!_controller.isClosed) _controller.add(context);
  }

  @override
  Future<void> clear() async {
    _cached = SessionContext.empty;
    await _storage.delete(storageKey);
    if (!_controller.isClosed) _controller.add(SessionContext.empty);
  }

  Future<void> dispose() => _controller.close();
}
