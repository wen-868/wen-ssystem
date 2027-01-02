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
          .where((l) =>
              l.trim().startsWith('import ') ||
              l.trim().startsWith("import '") ||
              l.trim().startsWith('import "'))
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
      expect(src.contains('Function.apply'), isFalse,
          reason: '${f.path} 禁止反射调用');
      expect(RegExp(r'\beval\s*\(').hasMatch(src), isFalse,
          reason: '${f.path} 禁止 eval');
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
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest.contains('android.permission.INTERNET'), isTrue);
    expect(manifest.contains('android:usesCleartextTraffic="false"'), isTrue);
  });

  test('Android 适配层注册真实加载回调并映射为端口事件', () {
    final src =
        File('lib/src/hybrid/android_webview_adapter.dart').readAsStringSync();
    expect(src.contains('onPageStarted:'), isTrue, reason: '需注册 onPageStarted');
    expect(src.contains('onPageFinished:'), isTrue,
        reason: '需注册 onPageFinished');
    expect(src.contains('onWebResourceError:'), isTrue,
        reason: '需注册 onWebResourceError');
    expect(src.contains('ZxWebViewLoadEventType.started'), isTrue);
    expect(src.contains('ZxWebViewLoadEventType.finished'), isTrue);
    expect(src.contains('ZxWebViewLoadEventType.error'), isTrue);
  });

  test('既有会员/供应商详情页拨号统一走平台能力接口，不再直接持有 phone MethodChannel', () {
    const pages = <String>[
      'lib/src/render/zx_member_detail_page.dart',
      'lib/src/render/zx_supplier_detail_page.dart',
    ];
    for (final path in pages) {
      final src = File(path).readAsStringSync();
      expect(src.contains('com.zhixiang.zxform_engine/phone'), isFalse,
          reason: '$path 不应再直接引用 phone 通道');
      expect(src.contains('MethodChannel('), isFalse,
          reason: '$path 不应直接创建 MethodChannel');
      expect(src.contains('invokeMethod'), isFalse,
          reason: '$path 不应直接 invokeMethod');
      expect(src.contains('zxPlatformCapabilities'), isTrue,
          reason: '$path 应经共享平台能力入口调用');
      expect(src.contains("'phone.dial'"), isTrue,
          reason: '$path 应使用统一能力名 phone.dial');
    }

    // 全 lib 中 phone 通道名只允许出现在统一能力路由表（Hub）里。
    final allLib = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    var hubSeen = 0;
    for (final f in allLib) {
      final normalized = f.path.replaceAll('\\', '/');
      final src = f.readAsStringSync();
      if (normalized
          .endsWith('lib/src/hybrid/zx_platform_capability_hub.dart')) {
        expect(src.contains('com.zhixiang.zxform_engine/phone'), isTrue);
        hubSeen++;
        continue;
      }
      expect(src.contains('com.zhixiang.zxform_engine/phone'), isFalse,
          reason: '${f.path} 不应散落 phone 平台通道调用');
    }
    expect(hubSeen, 1);
  });

  test('混合容器装配与既有页面共用同一个共享能力入口', () {
    final runtime =
        File('lib/src/hybrid/hybrid_runtime.dart').readAsStringSync();
    expect(runtime.contains('platform_capabilities.dart'), isTrue);
    expect(runtime.contains('capabilities: zxPlatformCapabilities'), isTrue);
    expect(runtime.contains('PlatformMethodChannelPort()'), isFalse,
        reason: '装配不得再新建第二套端口实例');
    final shared =
        File('lib/src/hybrid/platform_capabilities.dart').readAsStringSync();
    expect(shared.contains('ZxPlatformCapabilityHub('), isTrue);
    expect(shared.contains('PlatformMethodChannelPort()'), isTrue);
  });

  test('唯一 WebView 容器：lib/src/hybrid 只有一个 StatefulWidget 容器定义', () {
    final files = Directory('lib/src/hybrid')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    final hits = <String>[];
    final pattern = RegExp(r'class\s+(\w+)\s+extends\s+StatefulWidget');
    for (final f in files) {
      for (final m in pattern.allMatches(f.readAsStringSync())) {
        hits.add('${f.path.replaceAll('\\', '/')}#${m.group(1)}');
      }
    }
    expect(hits.length, 1, reason: '不得新增第二个 WebView 容器：$hits');
    expect(hits.single.endsWith('#ZxHybridWebViewContainer'), isTrue);
  });

  test('库存预警与财务对账入口复用唯一容器、不传原生标题（无双标题栏）且经受控路由进入', () {
    final runtime =
        File('lib/src/hybrid/hybrid_runtime.dart').readAsStringSync();
    final start = runtime.indexOf('Widget buildAndroidHybridPage(');
    expect(start, greaterThan(0));
    final end = runtime.indexOf('/// 基址未配置', start);
    final pageFn =
        end > start ? runtime.substring(start, end) : runtime.substring(start);
    expect(pageFn.contains('ZxHybridWebViewContainer('), isTrue,
        reason: '受控 H5 页面必须复用唯一容器');
    expect(pageFn.contains('title: null'), isTrue,
        reason: 'H5 自带页头，原生容器不得再传标题（避免双标题栏）');
    expect(pageFn.contains('AndroidWebViewAdapter()'), isTrue);
    expect(pageFn.contains('buildHybridBusinessHandlers('), isTrue,
        reason: '业务处理器必须按页面登记，经受控网关而非任意转发');

    // 按页面登记的业务处理器：库存预警 3 个 + 财务对账 6 个（语义化方法名逐一接线）。
    for (final m in <String>[
      'stockWarningList',
      'stockWarningConfigs',
      'stockWarningSaveConfig',
      'reconciliationCustomerList',
      'reconciliationCustomerDetail',
      'reconciliationConfirmCustomer',
      'reconciliationSupplierList',
      'reconciliationSupplierDetail',
      'reconciliationConfirmSupplier',
    ]) {
      expect(runtime.contains('ZxBridgeMethodRegistry.$m'), isTrue,
          reason: '$m 必须在受控业务处理器中接线');
    }

    final mainSrc = File('lib/main.dart').readAsStringSync();
    expect(mainSrc.contains("case '/hybrid/page':"), isTrue);
    expect(mainSrc.contains('buildAndroidHybridPage('), isTrue);
    // 真实权限码来自原生认证态（服务端下发），仅用于 H5 既有权限门显隐，不是凭据。
    expect(mainSrc.contains('ZxSyncBootstrap.auth.state.user?.permissions'),
        isTrue);
    final shell = File('lib/src/pages/zx_main_shell.dart').readAsStringSync();
    final profile =
        File('lib/src/render/zx_profile_page.dart').readAsStringSync();
    expect(
      profile.contains('/pages-sub/product/stock-warning/stock-warning'),
      isTrue,
      reason: '「我的 → 库存预警」快捷入口必须接到受控 H5 路由',
    );
    expect(
      profile.contains('/pages-sub/finance/reconciliation/reconciliation'),
      isTrue,
      reason: '「我的 → 对账」快捷入口必须接到受控 H5 路由',
    );
    expect(
      shell.contains(
          r"'/hybrid/route?route=${Uri.encodeQueryComponent(route)}'"),
      isTrue,
      reason: '未由原生承接的 H5 长尾路由必须统一进入受控动态容器',
    );
  });

  test('真机隔离调试明文仅限 debug 构建 loopback：main 仍禁明文、debug 配置只放行 127.0.0.1/localhost',
      () {
    final mainManifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(
        mainManifest.contains('android:usesCleartextTraffic="false"'), isTrue,
        reason: 'release/main 必须保持禁明文');
    expect(mainManifest.contains('networkSecurityConfig'), isFalse,
        reason: 'main 不得引入调试明文配置');

    final debugManifest =
        File('android/app/src/debug/AndroidManifest.xml').readAsStringSync();
    expect(
        debugManifest.contains(
            'android:networkSecurityConfig="@xml/network_security_config"'),
        isTrue);
    expect(debugManifest.contains('android:usesCleartextTraffic='), isFalse,
        reason: '不得用 usesCleartextTraffic=true 全局放开明文');

    final cfg =
        File('android/app/src/debug/res/xml/network_security_config.xml')
            .readAsStringSync();
    expect(
        cfg.contains('<base-config cleartextTrafficPermitted="false"'), isTrue,
        reason: 'debug 默认仍禁明文，只对 loopback domain 放行');
    expect(
        RegExp(r'<domain-config cleartextTrafficPermitted="true">')
            .allMatches(cfg)
            .length,
        1);
    final domains = RegExp(r'<domain[^>]*>([^<]+)</domain>')
        .allMatches(cfg)
        .map((m) => m.group(1)!.trim())
        .toList();
    expect(domains, <String>['127.0.0.1', 'localhost']);
  });
}
