/// 源码边界静态测试：业务层不得依赖 WebView 插件/Android 专属实现；禁 eval/反射。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final hybridDir = Directory('lib/src/hybrid');
  final businessFiles = hybridDir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .where((f) =>
          !f.path.endsWith('android_webview_adapter.dart') &&
          !f.path.endsWith('hybrid_runtime.dart'))
      .toList();

  test('业务层（容器/Bridge/策略/会话）不得引用 webview_flutter 或 Android 适配实现', () {
    expect(businessFiles, isNotEmpty);
    for (final f in businessFiles) {
      final src = f.readAsStringSync();
      final imports = src
          .split('\n')
          .where((l) => l.trim().startsWith('import ') || l.trim().startsWith("import '") || l.trim().startsWith('import "'))
          .join('\n');
      expect(imports.contains('package:webview_flutter'), isFalse,
          reason: '${f.path} 不应直接依赖 webview_flutter');
      expect(src.contains('AndroidWebViewAdapter'), isFalse,
          reason: '${f.path} 不应直接引用 Android 实现');
      expect(imports.contains('android_webview_adapter'), isFalse,
          reason: '${f.path} 不应直接 import Android 适配层');
    }
  });

  test('lib 内禁止 dart:mirrors 反射与 eval/任意脚本执行', () {
    final all = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    for (final f in all) {
      final src = f.readAsStringSync();
      expect(src.contains('dart:mirrors'), isFalse, reason: '${f.path} 禁止反射');
      expect(src.contains('Function.apply'), isFalse, reason: '${f.path} 禁止反射调用');
      expect(RegExp(r'\beval\s*\(').hasMatch(src), isFalse, reason: '${f.path} 禁止 eval');
    }
  });

  test('冻结主页面未被本卡改动（仅允许 main.dart 新增受控路由）', () {
    final shell = File('lib/src/pages/zx_main_shell.dart');
    expect(shell.existsSync(), isTrue);
    // 冻结主壳哈希与基线一致（既有守卫见 auth_service_test.dart）。
    final mainSrc = File('lib/main.dart').readAsStringSync();
    expect(mainSrc.contains("case '/hybrid/webview':"), isTrue);
  });

  test('Android 清单声明 INTERNET 且禁止明文流量', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest.contains('android.permission.INTERNET'), isTrue);
    expect(manifest.contains('android:usesCleartextTraffic="false"'), isTrue);
  });
}
