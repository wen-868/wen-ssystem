import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../sync/sync_models.dart';
import 'platform_ports.dart';

/// 持久诊断日志：把队列/重试/请求 ID 等诊断事件按行写入 app-private 日志文件。
///
/// 只写 [SyncLogEvent] 的字段（事件名、记录 ID、请求 ID、状态码等），
/// 不写请求头、令牌、密码、验证码或手机号。写入按顺序串行、best-effort。
class FileSyncLogger implements SyncLogger {
  FileSyncLogger(
    this.filePath, {
    ClockPort? clock,
    this.maxBytes = 512 * 1024,
  }) : _clock = clock ?? const SystemClockPort();

  final String filePath;
  final int maxBytes;
  final ClockPort _clock;
  Future<void> _pending = Future<void>.value();

  @override
  void log(SyncLogEvent event) {
    final payload = jsonEncode(<String, dynamic>{
      'at': (event.at.millisecondsSinceEpoch > 0 ? event.at : _clock.now())
          .toUtc()
          .toIso8601String(),
      'level': event.level,
      'event': event.event,
      'fields': event.fields,
    });
    _pending = _pending.then((_) => _writeLine('$payload\n'),
        onError: (_) => _writeLine('$payload\n'));
  }

  Future<void> _writeLine(String line) async {
    try {
      final file = File(filePath);
      if (!await file.parent.exists()) {
        await file.parent.create(recursive: true);
      }
      if (await file.exists() && await file.length() > maxBytes) {
        final rotated = File('$filePath.1');
        if (await rotated.exists()) await rotated.delete();
        await file.rename(rotated.path);
      }
      await file.writeAsString(line, mode: FileMode.append, flush: true);
    } catch (_) {
      // 诊断日志 best-effort：写失败不影响业务。
    }
  }

  /// 等待已排队日志落盘（测试与退出前可调用）。
  Future<void> flush() => _pending;
}
