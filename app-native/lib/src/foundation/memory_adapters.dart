import 'dart:async';

import 'platform_ports.dart';

class MemoryNetworkStatusPort implements NetworkStatusPort {
  MemoryNetworkStatusPort({
    NetworkReachability initial = NetworkReachability.reachable,
    ClockPort? clock,
  })  : _clock = clock ?? const SystemClockPort(),
        _current = NetworkStatus(
          reachability: initial,
          checkedAt: (clock ?? const SystemClockPort()).now(),
        );

  final ClockPort _clock;
  final _controller = StreamController<NetworkStatus>.broadcast();
  NetworkStatus _current;

  @override
  NetworkStatus get current => _current;

  @override
  Stream<NetworkStatus> get changes => _controller.stream;

  void setReachability(NetworkReachability reachability) {
    _current = NetworkStatus(reachability: reachability, checkedAt: _clock.now());
    _controller.add(_current);
  }

  @override
  Future<NetworkStatus> refresh() async => _current;

  Future<void> dispose() => _controller.close();
}

class MemoryKeyValueStorePort implements KeyValueStorePort {
  final Map<String, String> _data = {};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async {
    _data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _data.remove(key);
  }

  @override
  Future<Map<String, String>> readAll({String? prefix}) async {
    if (prefix == null) return Map<String, String>.from(_data);
    final out = <String, String>{};
    _data.forEach((k, v) {
      if (k.startsWith(prefix)) out[k] = v;
    });
    return out;
  }

  /// 测试辅助：快照当前存储（模拟重启后读取同一持久化介质）。
  Map<String, String> snapshot() => Map<String, String>.from(_data);

  /// 测试辅助：从快照恢复（模拟进程重启后挂载同一持久化介质）。
  void restore(Map<String, String> snapshot) {
    _data
      ..clear()
      ..addAll(snapshot);
  }
}

class MemorySessionStorePort implements SessionStorePort {
  MemorySessionStorePort({SessionContext initial = SessionContext.empty})
      : _current = initial;

  final _controller = StreamController<SessionContext>.broadcast();
  SessionContext _current;

  @override
  Stream<SessionContext> get changes => _controller.stream;

  @override
  Future<SessionContext> read() async => _current;

  @override
  Future<void> save(SessionContext context) async {
    _current = context;
    _controller.add(_current);
  }

  @override
  Future<void> clear() async {
    _current = SessionContext.empty;
    _controller.add(_current);
  }

  Future<void> dispose() => _controller.close();
}

class MemoryAppLifecyclePort implements AppLifecyclePort {
  final _controller = StreamController<AppLifecycleSignal>.broadcast();
  AppLifecycleSignal? _last;

  @override
  AppLifecycleSignal? get lastSignal => _last;

  @override
  Stream<AppLifecycleSignal> get signals => _controller.stream;

  void emit(AppLifecycleSignal signal) {
    _last = signal;
    _controller.add(signal);
  }

  Future<void> dispose() => _controller.close();
}

class FixedClockPort implements ClockPort {
  FixedClockPort(this._now);
  DateTime _now;
  @override
  DateTime now() => _now;
  void set(DateTime value) => _now = value;
  void advance(Duration delta) => _now = _now.add(delta);
}

class SequenceIdGenerator implements IdGeneratorPort {
  int _n = 0;
  @override
  String newId(String prefix) {
    _n++;
    return '$prefix-$_n';
  }
}
