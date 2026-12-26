/// 统一平台能力接口的默认装配（全应用共用同一个 Hub / 端口实例）。
///
/// 既有原生页面（会员/供应商详情拨号）与混合容器 Bridge 都从这里取同一个
/// `ZxPlatformCapabilityHub`，不再各自持有 MethodChannel。
library;

import 'platform_method_channel_port.dart';
import 'zx_platform_capability_hub.dart';

export 'zx_platform_capability_hub.dart';

/// 全应用共享的平台能力入口：页面与 Bridge 共用同一实例与同一 MethodChannel 端口。
final ZxPlatformCapabilityHub zxPlatformCapabilities = ZxPlatformCapabilityHub(
  platform: const PlatformMethodChannelPort(),
  unavailableMessages: const <String, String>{
    // 第一版未接入真实推送服务商（JPush/HMS/FCM）：如实不可用，不再以本地演示通知冒充注册成功。
    'push.register': '消息推送服务未配置（未接入推送服务商），暂不可用',
  },
);

/// 拨号失败提示：保持既有会员/供应商详情页文案不变
/// （缺通道 →「当前设备不支持拨号」；其余平台错误优先用平台文案，空则「无法拨打电话」）。
String zxDialFailureMessage(Map<String, dynamic> result) {
  if (result['code']?.toString() == ZxPlatformErrors.channelMissing) {
    return '当前设备不支持拨号';
  }
  final message = result['message']?.toString() ?? '';
  return message.trim().isEmpty ? '无法拨打电话' : message;
}
