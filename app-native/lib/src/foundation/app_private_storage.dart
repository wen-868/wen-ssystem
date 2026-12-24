import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel;

/// 解析应用私有数据目录（不是系统临时目录）。
///
/// 解析顺序：
/// 1. 显式注入/编译期 `--dart-define=ZX_APP_DATA_DIR=...`（测试或桌面开发）；
/// 2. Android：MethodChannel 读取 `context.filesDir`（应用私有持久目录）；
/// 3. 桌面开发环境：LOCALAPPDATA（Windows）/ HOME（macOS、Linux）。
///
/// 无法解析时抛错（调用方决定降级）；Android 上绝不回退到系统临时目录。
class AppPrivatePaths {
  AppPrivatePaths(this.rootDir);

  final String rootDir;

  String get _sep => Platform.pathSeparator;
  String get stateDir => '$rootDir${_sep}state';
  String get diagnosticsDir => '$rootDir${_sep}diagnostics';
  String get kvFile => '$stateDir${_sep}app_state.json';
  String get syncLogFile => '$diagnosticsDir${_sep}sync.log';

  static const MethodChannel _storageChannel =
      MethodChannel('com.zhixiang.zxform_engine/storage');
  static const String _definedDir = String.fromEnvironment('ZX_APP_DATA_DIR');

  static Future<AppPrivatePaths> resolve({String? overrideDir}) async {
    final explicit = (overrideDir ?? _definedDir).trim();
    if (explicit.isNotEmpty) return AppPrivatePaths(explicit);

    if (Platform.isAndroid) {
      String? dir;
      try {
        dir = await _storageChannel
            .invokeMethod<String>('getFilesDir')
            .timeout(const Duration(seconds: 3));
      } catch (_) {
        dir = null;
      }
      if (dir == null || dir.isEmpty) {
        throw StateError('APP_PRIVATE_DIR_UNAVAILABLE');
      }
      return AppPrivatePaths('$dir${Platform.pathSeparator}zxapp');
    }

    final env = Platform.environment;
    if (Platform.isWindows) {
      final base = env['LOCALAPPDATA'];
      if (base != null && base.isNotEmpty) {
        return AppPrivatePaths('$base${Platform.pathSeparator}zhixiang_zxform');
      }
    }
    if (Platform.isMacOS || Platform.isLinux) {
      final home = env['HOME'];
      if (home != null && home.isNotEmpty) {
        return AppPrivatePaths('$home/.zhixiang_zxform');
      }
    }
    throw StateError('APP_PRIVATE_DIR_UNAVAILABLE');
  }
}
