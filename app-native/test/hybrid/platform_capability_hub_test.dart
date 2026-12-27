/// 统一平台能力接口（ZxPlatformCapabilityHub）单元测试：第一版 8 项能力全部路由到真实平台通道，
/// storage.secure / cache 仍为 unavailable（不在第一版范围）。
library;

import 'package:flutter_test/flutter_test.dart';

import '../../lib/src/hybrid/hybrid_ports.dart';
import '../../lib/src/hybrid/zx_platform_capability_hub.dart';

class _FakePlatform implements ZxPlatformMethodPort {
  _FakePlatform({this.throwUnauthorized = false, this.throwError = false});
  final bool throwUnauthorized;
  final bool throwError;
  final List<String> calls = <String>[];
  @override
  Future<Map<String, dynamic>> invoke(
      String channel, String method, Map<String, dynamic> args) async {
    calls.add('$channel.$method:${args.keys.join(',')}');
    if (throwUnauthorized) throw const ZxBridgeUnauthorizedException();
    if (throwError) throw StateError('platform error');
    return <String, dynamic>{'ok': true, 'data': args};
  }
}

void main() {
  group('ZxPlatformCapabilityHub', () {
    _FakeHub mk(
        {Map<String, ZxCapabilityStatus>? overrides,
        bool throwUnauthorized = false,
        bool throwError = false}) {
      final platform = _FakePlatform(
          throwUnauthorized: throwUnauthorized, throwError: throwError);
      return _FakeHub(
          hub: ZxPlatformCapabilityHub(
              platform: platform, overrides: overrides ?? const {}),
          platform: platform);
    }

    test(
        '能力矩阵：第一版 9 项 available；push.register 未配置与 storage.secure/cache 均 unavailable',
        () async {
      final d = mk();
      final matrix = await d.hub.capabilityMatrix();
      for (final name in <String>[
        'phone.dial',
        'scanner.scan',
        'printer.print',
        'share.share',
        'filePicker.pick',
        'filePicker.download',
        'camera.capture',
        'voice.speak',
        'voice.recognize',
      ]) {
        expect(matrix[name], ZxCapabilityStatus.available,
            reason: '$name 应已真实接入');
      }
      for (final name in <String>[
        'storage.secure',
        'cache',
        'push.register',
      ]) {
        expect(matrix[name], ZxCapabilityStatus.unavailable,
            reason: '$name 应为 unavailable');
      }
    });

    test('契约能力列表包含 12 项', () {
      expect(ZxPlatformCapabilityHub.contractCapabilities.length, 12);
      expect(
          ZxPlatformCapabilityHub.contractCapabilities, contains('phone.dial'));
      expect(ZxPlatformCapabilityHub.contractCapabilities,
          contains('scanner.scan'));
      expect(ZxPlatformCapabilityHub.contractCapabilities,
          contains('voice.speak'));
      expect(ZxPlatformCapabilityHub.contractCapabilities,
          contains('voice.recognize'));
    });

    test('invoke 已落实能力 phone.dial 成功并透传参数', () async {
      final d = mk();
      final r = await d.hub.invoke(
          'phone.dial', <String, dynamic>{'phoneNumber': '13800000000'});
      expect(r['available'], isTrue);
      expect(r['code'], isNull);
      expect(d.platform.calls,
          contains('com.zhixiang.zxform_engine/phone.dial:phoneNumber'));
    });

    test('invoke 缺少必要参数返回 invalidArgument 而不落单', () async {
      final d = mk();
      final r = await d.hub.invoke('phone.dial', <String, dynamic>{});
      expect(r['available'], isFalse);
      expect(r['code'], ZxBridgeErrors.invalidArgument);
      expect(d.platform.calls, isEmpty);
    });

    test('invoke 不在第一版的能力返回 unavailable，不伪造成功', () async {
      final d = mk();
      final r =
          await d.hub.invoke('storage.secure', <String, dynamic>{'key': 'k'});
      expect(r['available'], isFalse);
      expect(r['code'], ZxBridgeErrors.capabilityUnavailable);
      expect(d.platform.calls, isEmpty);
    });

    test('第一版 6 个非拨号能力全部经统一 Hub 路由到 platform 通道正确方法', () async {
      final d = mk();
      final cases = <String, Map<String, dynamic>>{
        'scanner.scan': <String, dynamic>{'hint': 'scan'},
        'printer.print': <String, dynamic>{'docNo': 'D1'},
        'share.share': <String, dynamic>{
          'title': 't',
          'text': 'https://example.test/x'
        },
        'filePicker.pick': <String, dynamic>{'accept': 'image/*'},
        'filePicker.download': <String, dynamic>{
          'url': 'https://example.test/f'
        },
        'camera.capture': <String, dynamic>{'format': 'jpeg'},
      };
      for (final e in cases.entries) {
        final r = await d.hub.invoke(e.key, e.value);
        expect(r['available'], isTrue, reason: e.key);
      }
      expect(d.platform.calls,
          contains('com.zhixiang.zxform_engine/platform.scan:hint'));
      expect(d.platform.calls,
          contains('com.zhixiang.zxform_engine/platform.print:docNo'));
      expect(d.platform.calls,
          contains('com.zhixiang.zxform_engine/platform.share:title,text'));
      expect(d.platform.calls,
          contains('com.zhixiang.zxform_engine/platform.pickFile:accept'));
      expect(d.platform.calls,
          contains('com.zhixiang.zxform_engine/platform.downloadFile:url'));
      expect(d.platform.calls,
          contains('com.zhixiang.zxform_engine/platform.capture:format'));
    });

    test('push.register 未配置：matrix unavailable、invoke 返回不可用与未配置说明且不调用平台',
        () async {
      final platform = _FakePlatform();
      final hub = ZxPlatformCapabilityHub(
        platform: platform,
        unavailableMessages: const <String, String>{
          'push.register': '消息推送服务未配置（未接入推送服务商），暂不可用',
        },
      );
      final matrix = await hub.capabilityMatrix();
      expect(matrix['push.register'], ZxCapabilityStatus.unavailable);
      final r = await hub.invoke('push.register', <String, dynamic>{});
      expect(r['available'], isFalse);
      expect(r['code'], ZxBridgeErrors.capabilityUnavailable);
      expect(r['message'], '消息推送服务未配置（未接入推送服务商），暂不可用');
      expect(r.containsKey('registered'), isFalse);
      expect(platform.calls, isEmpty);
    });

    test(
        'share.share 缺 title / filePicker.download 缺 url 返回 invalidArgument 且不调用平台',
        () async {
      final d = mk();
      final a =
          await d.hub.invoke('share.share', <String, dynamic>{'text': 'x'});
      expect(a['available'], isFalse);
      expect(a['code'], ZxBridgeErrors.invalidArgument);
      final b = await d.hub.invoke('filePicker.download', <String, dynamic>{});
      expect(b['available'], isFalse);
      expect(b['code'], ZxBridgeErrors.invalidArgument);
      expect(d.platform.calls, isEmpty);
    });

    test('override 可将能力标为 unavailable', () async {
      final d = mk(overrides: <String, ZxCapabilityStatus>{
        'phone.dial': ZxCapabilityStatus.unavailable
      });
      final r = await d.hub.invoke(
          'phone.dial', <String, dynamic>{'phoneNumber': '13800000000'});
      expect(r['available'], isFalse);
      expect(d.platform.calls, isEmpty);
    });

    test('platform 抛 401 映射为 unauthorized，不占键', () async {
      final d = mk(throwUnauthorized: true);
      final r = await d.hub.invoke(
          'phone.dial', <String, dynamic>{'phoneNumber': '13800000000'});
      expect(r['available'], isFalse);
      expect(r['code'], ZxBridgeErrors.unauthorized);
    });

    test('platform 抛其他错误映射为 internalError', () async {
      final d = mk(throwError: true);
      final r = await d.hub.invoke(
          'phone.dial', <String, dynamic>{'phoneNumber': '13800000000'});
      expect(r['available'], isFalse);
      expect(r['code'], ZxBridgeErrors.internalError);
    });

    test('端口抛 ZxPlatformInvocationException 时保留错误码与用户文案（通道缺失）', () async {
      final hub =
          ZxPlatformCapabilityHub(platform: _InvocationFailingPlatform());
      final r = await hub.invoke(
          'phone.dial', <String, dynamic>{'phoneNumber': '13800000000'});
      expect(r['available'], isFalse);
      expect(r['code'], ZxPlatformErrors.channelMissing);
      expect(r['message'], '当前设备不支持拨号');
    });
  });
}

class _InvocationFailingPlatform implements ZxPlatformMethodPort {
  @override
  Future<Map<String, dynamic>> invoke(
      String channel, String method, Map<String, dynamic> args) async {
    throw const ZxPlatformInvocationException('当前设备不支持拨号',
        code: ZxPlatformErrors.channelMissing);
  }
}

class _FakeHub {
  _FakeHub({required this.hub, required this.platform});
  final ZxPlatformCapabilityHub hub;
  final _FakePlatform platform;
}
