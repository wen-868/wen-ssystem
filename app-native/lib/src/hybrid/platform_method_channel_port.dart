/// 平台方法通道端口（Flutter MethodChannel 的集中封装，不把平台调用散落到页面）。
library;

import 'package:flutter/services.dart';

import 'zx_platform_capability_hub.dart';

class PlatformMethodChannelPort implements ZxPlatformMethodPort {
  const PlatformMethodChannelPort();

  @override
  Future<Map<String, dynamic>> invoke(
      String channel, String method, Map<String, dynamic> args) async {
    final result = await MethodChannel(channel).invokeMethod<dynamic>(method, args);
    if (result == null) return <String, dynamic>{};
    if (result is Map) return Map<String, dynamic>.from(result);
    return <String, dynamic>{'result': result};
  }
}
