/// 统一平台能力接口实现（Dart 侧集中定义，不绑定 Android；HarmonyOS 实现同一契约）。
///
/// 已能落地的 Android 能力走真实平台通道；其余能力统一返回 UNAVAILABLE，
/// 不伪造完成，也不在页面内散落平台调用。
library;

import 'hybrid_ports.dart';

/// 平台方法端口（由 Android / HarmonyOS 适配层实现；业务层只依赖本接口）。
abstract class ZxPlatformMethodPort {
  Future<Map<String, dynamic>> invoke(
    String channel,
    String method,
    Map<String, dynamic> args,
  );
}

/// 平台能力调用结果码（不绑定 Android；页面按码决定提示文案）。
abstract final class ZxPlatformErrors {
  /// 平台通道未注册（如非 Android 设备），需与普通调用失败区分。
  static const channelMissing = 'CHANNEL_MISSING';
}

/// 平台方法调用失败（由端口适配层抛出，Hub 转为 available=false 结果，不伪造成功）。
class ZxPlatformInvocationException implements Exception {
  const ZxPlatformInvocationException(this.message, {this.code});

  /// 用户可读信息（不含敏感数据）。
  final String message;

  /// 可选结果码；缺省由 Hub 归入 INTERNAL_ERROR。
  final String? code;
}

/// 统一能力目录（能力名 → 通道与方法；未在表中即不可用）。
class ZxCapabilityRoute {
  const ZxCapabilityRoute({
    required this.capability,
    required this.channel,
    required this.method,
    this.requiresArgs = const <String>{},
  });

  final String capability;
  final String channel;
  final String method;
  final Set<String> requiresArgs;
}

class ZxPlatformCapabilityHub implements ZxPlatformCapabilityPort {
  ZxPlatformCapabilityHub({
    required ZxPlatformMethodPort platform,
    List<ZxCapabilityRoute> routes = const <ZxCapabilityRoute>[
      ZxCapabilityRoute(
        capability: 'phone.dial',
        channel: 'com.zhixiang.zxform_engine/phone',
        method: 'dial',
        requiresArgs: <String>{'phoneNumber'},
      ),
      // 第一版范围：全部经统一 Hub → 单一 Android 平台通道（不散落到页面）。
      ZxCapabilityRoute(
        capability: 'scanner.scan',
        channel: 'com.zhixiang.zxform_engine/platform',
        method: 'scan',
      ),
      ZxCapabilityRoute(
        capability: 'printer.print',
        channel: 'com.zhixiang.zxform_engine/platform',
        method: 'print',
      ),
      ZxCapabilityRoute(
        capability: 'share.share',
        channel: 'com.zhixiang.zxform_engine/platform',
        method: 'share',
        requiresArgs: <String>{'title'},
      ),
      ZxCapabilityRoute(
        capability: 'filePicker.pick',
        channel: 'com.zhixiang.zxform_engine/platform',
        method: 'pickFile',
      ),
      ZxCapabilityRoute(
        capability: 'filePicker.download',
        channel: 'com.zhixiang.zxform_engine/platform',
        method: 'downloadFile',
        requiresArgs: <String>{'url'},
      ),
      ZxCapabilityRoute(
        capability: 'camera.capture',
        channel: 'com.zhixiang.zxform_engine/platform',
        method: 'capture',
      ),
      ZxCapabilityRoute(
        capability: 'voice.speak',
        channel: 'com.zhixiang.zxform_engine/platform',
        method: 'speak',
        requiresArgs: <String>{'text'},
      ),
      ZxCapabilityRoute(
        capability: 'voice.recognize',
        channel: 'com.zhixiang.zxform_engine/platform',
        method: 'recognizeSpeech',
      ),
    ],
    Map<String, ZxCapabilityStatus>? overrides,
    Map<String, String> unavailableMessages = const <String, String>{},
  })  : _platform = platform,
        _routes = <String, ZxCapabilityRoute>{
          for (final r in routes) r.capability: r,
        },
        _overrides = overrides ?? const <String, ZxCapabilityStatus>{},
        _unavailableMessages = unavailableMessages;

  final ZxPlatformMethodPort _platform;
  final Map<String, ZxCapabilityRoute> _routes;
  final Map<String, ZxCapabilityStatus> _overrides;
  final Map<String, String> _unavailableMessages;

  /// 卡面要求覆盖的全部能力契约（未落地即 UNAVAILABLE / UNVERIFIED）。
  static const List<String> contractCapabilities = <String>[
    'phone.dial',
    'scanner.scan',
    'printer.print',
    'share.share',
    'filePicker.pick',
    'filePicker.download',
    'camera.capture',
    'voice.speak',
    'voice.recognize',
    'push.register',
    'storage.secure',
    'cache',
  ];

  @override
  Future<Map<String, ZxCapabilityStatus>> capabilityMatrix() async {
    final out = <String, ZxCapabilityStatus>{};
    for (final name in contractCapabilities) {
      out[name] = _overrides[name] ??
          (_routes.containsKey(name)
              ? ZxCapabilityStatus.available
              : ZxCapabilityStatus.unavailable);
    }
    return out;
  }

  @override
  Future<Map<String, dynamic>> invoke(
    String capability,
    Map<String, dynamic> args,
  ) async {
    final matrix = await capabilityMatrix();
    final status = matrix[capability] ?? ZxCapabilityStatus.unavailable;
    if (status != ZxCapabilityStatus.available) {
      return <String, dynamic>{
        'available': false,
        'status': status.name,
        'code': ZxBridgeErrors.capabilityUnavailable,
        'message': _unavailableMessages[capability] ?? '当前平台能力不可用',
      };
    }
    final route = _routes[capability];
    if (route == null) {
      return <String, dynamic>{
        'available': false,
        'code': ZxBridgeErrors.capabilityUnavailable,
        'message': '当前平台能力不可用',
      };
    }
    for (final key in route.requiresArgs) {
      final v = args[key];
      if (v == null || v.toString().trim().isEmpty) {
        return <String, dynamic>{
          'available': false,
          'code': ZxBridgeErrors.invalidArgument,
          'message': '缺少必要参数：$key',
        };
      }
    }
    try {
      final data = await _platform.invoke(route.channel, route.method, args);
      return <String, dynamic>{'available': true, ...data};
    } on ZxBridgeUnauthorizedException {
      return <String, dynamic>{
        'available': false,
        'code': ZxBridgeErrors.unauthorized,
        'message': '登录已失效，请重新登录',
      };
    } on ZxPlatformInvocationException catch (e) {
      return <String, dynamic>{
        'available': false,
        'code': e.code ?? ZxBridgeErrors.internalError,
        'message': e.message,
      };
    } catch (_) {
      return <String, dynamic>{
        'available': false,
        'code': ZxBridgeErrors.internalError,
        'message': '能力调用失败',
      };
    }
  }
}
