/// 平台方法通道端口 → 统一能力 Hub 的集成测试（mock MethodChannel）。
///
/// 覆盖既有拨号页面改走统一接口后的真实通道语义：
/// 成功透传、PlatformException 文案保留、MissingPluginException → CHANNEL_MISSING。
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../lib/src/hybrid/hybrid_ports.dart';
import '../../lib/src/hybrid/platform_capabilities.dart';
import '../../lib/src/hybrid/platform_method_channel_port.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zhixiang.zxform_engine/phone');
  const platformChannel = MethodChannel('com.zhixiang.zxform_engine/platform');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(platformChannel, null);
  });

  test('phone.dial 经统一 Hub → 端口透传到既有 phone 通道', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    final hub = ZxPlatformCapabilityHub(platform: const PlatformMethodChannelPort());
    final r = await hub.invoke('phone.dial', <String, dynamic>{'phoneNumber': '13900000000'});
    expect(r['available'], isTrue);
    expect(calls.length, 1);
    expect(calls.single.method, 'dial');
    expect(calls.single.arguments, <String, dynamic>{'phoneNumber': '13900000000'});
  });

  test('平台 PlatformException 文案保留为拨号失败提示', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'DIAL_DENIED', message: '没有拨号权限');
    });
    final hub = ZxPlatformCapabilityHub(platform: const PlatformMethodChannelPort());
    final r = await hub.invoke('phone.dial', <String, dynamic>{'phoneNumber': '13900000000'});
    expect(r['available'], isFalse);
    expect(r['code'], 'DIAL_DENIED');
    expect(zxDialFailureMessage(r), '没有拨号权限');
  });

  test('第一版平台能力经统一 Hub → platform 通道真实方法（scan/print/share/pick/download/capture/pushRegister）', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(platformChannel, (call) async {
      calls.add(call);
      return <String, dynamic>{'ok': true};
    });
    final hub = ZxPlatformCapabilityHub(platform: const PlatformMethodChannelPort());
    await hub.invoke('scanner.scan', <String, dynamic>{'hint': 's'});
    await hub.invoke('printer.print', <String, dynamic>{'docNo': 'D1'});
    await hub.invoke('share.share', <String, dynamic>{'title': 't', 'text': 'x'});
    await hub.invoke('filePicker.pick', <String, dynamic>{'accept': 'image/*'});
    await hub.invoke('filePicker.download', <String, dynamic>{'url': 'https://example.test/f'});
    await hub.invoke('camera.capture', <String, dynamic>{'format': 'jpeg'});
    await hub.invoke('push.register', <String, dynamic>{});
    expect(calls.map((c) => c.method).toList(), <String>[
      'scan', 'print', 'share', 'pickFile', 'downloadFile', 'capture', 'pushRegister',
    ]);
    expect(calls[0].arguments, <String, dynamic>{'hint': 's'});
    expect(calls[3].arguments, <String, dynamic>{'accept': 'image/*'});
  });

  test('平台错误码保留：CANCELLED / PERMISSION_DENIED / NOT_FOUND 不被吞成 internalError', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(platformChannel, (call) async {
      throw PlatformException(code: 'CANCELLED', message: '已取消');
    });
    final hub = ZxPlatformCapabilityHub(platform: const PlatformMethodChannelPort());
    final r = await hub.invoke('camera.capture', <String, dynamic>{});
    expect(r['available'], isFalse);
    expect(r['code'], 'CANCELLED');
    expect(r['message'], '已取消');
  });

  test('缺少平台通道 → CHANNEL_MISSING，页面提示「当前设备不支持拨号」', () async {
    // 未注册 mock handler：MockMethodChannel 返回 null → MissingPluginException。
    final hub = ZxPlatformCapabilityHub(platform: const PlatformMethodChannelPort());
    final r = await hub.invoke('phone.dial', <String, dynamic>{'phoneNumber': '13900000000'});
    expect(r['available'], isFalse);
    expect(r['code'], ZxPlatformErrors.channelMissing);
    expect(zxDialFailureMessage(r), '当前设备不支持拨号');
  });

  test('拨号失败文案映射与既有行为一致', () {
    expect(
      zxDialFailureMessage(<String, dynamic>{
        'available': false,
        'code': ZxPlatformErrors.channelMissing,
      }),
      '当前设备不支持拨号',
    );
    expect(
      zxDialFailureMessage(<String, dynamic>{
        'available': false,
        'code': ZxBridgeErrors.internalError,
        'message': '  ',
      }),
      '无法拨打电话',
    );
    expect(
      zxDialFailureMessage(<String, dynamic>{
        'available': false,
        'code': ZxBridgeErrors.internalError,
        'message': '系统拒绝拨号',
      }),
      '系统拒绝拨号',
    );
  });
}
