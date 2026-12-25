/// 平台方法通道端口（Flutter MethodChannel 的集中封装，不把平台调用散落到页面）。
library;

import 'package:flutter/services.dart';

import 'zx_platform_capability_hub.dart';

class PlatformMethodChannelPort implements ZxPlatformMethodPort {
  const PlatformMethodChannelPort();

  @override
  Future<Map<String, dynamic>> invoke(
      String channel, String method, Map<String, dynamic> args) async {
    try {
      final result =
          await MethodChannel(channel).invokeMethod<dynamic>(method, args);
      if (result == null) return <String, dynamic>{};
      if (result is Map) return Map<String, dynamic>.from(result);
      return <String, dynamic>{'result': result};
    } on MissingPluginException {
      // 通道未注册（例如非 Android 设备）：保留「设备不支持」语义交由页面提示。
      throw const ZxPlatformInvocationException('', code: ZxPlatformErrors.channelMissing);
    } on PlatformException catch (e) {
      // 原始平台错误文案（可能为空）交页面兜底，不改写既有拨号失败提示。
      throw ZxPlatformInvocationException(e.message ?? '');
    }
  }
}
