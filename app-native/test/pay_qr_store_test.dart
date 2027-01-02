import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/foundation/pay_qr_store.dart';
import 'package:zxform_engine/src/foundation/platform_ports.dart';
import 'package:zxform_engine/src/hybrid/android_webview_adapter.dart';

class _MemoryKv implements KeyValueStorePort {
  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Future<Map<String, String>> readAll({String? prefix}) async => {
        for (final entry in values.entries)
          if (prefix == null || entry.key.startsWith(prefix))
            entry.key: entry.value,
      };
}

void main() {
  group('ZxPayQrStore', () {
    test('固定收款码通过 app-private KV 往返，官方键名与 H5 cache 前缀一致', () async {
      final kv = _MemoryKv();
      await ZxPayQrStore.write(
        <String, String>{
          'wechat': 'data:image/png;base64,AAA',
          'alipay': 'data:image/png;base64,BBB',
        },
        store: kv,
      );

      expect(kv.values.keys, contains('zx.hybrid.cache.pay.qr.codes.v1'));
      final read = await ZxPayQrStore.read(store: kv);
      expect(read['wechat'], 'data:image/png;base64,AAA');
      expect(read['alipay'], 'data:image/png;base64,BBB');
    });

    test('损坏或空内容按未配置处理，不抛出伪造收款码', () async {
      final kv = _MemoryKv();
      await kv.write(ZxPayQrStore.storageKey, '{not-json');
      expect(await ZxPayQrStore.read(store: kv), isEmpty);

      await kv.write(ZxPayQrStore.storageKey, '{"wechat":"  ","alipay":123}');
      expect(await ZxPayQrStore.read(store: kv), isEmpty);
    });
  });

  test('WebView 文件选择：平台能力返回 content URI 时回填，不可用/空 URI 视为取消',
      () {
    expect(
      AndroidWebViewAdapter.mapFileSelectorUris(<String, dynamic>{
        'available': true,
        'uri': 'content://com.android.providers.media.documents/document/image%3A1',
      }),
      <String>[
        'content://com.android.providers.media.documents/document/image%3A1',
      ],
    );
    expect(
      AndroidWebViewAdapter.mapFileSelectorUris(<String, dynamic>{
        'available': false,
        'uri': 'content://x',
      }),
      isEmpty,
    );
    expect(
      AndroidWebViewAdapter.mapFileSelectorUris(<String, dynamic>{
        'available': true,
        'uri': ' ',
      }),
      isEmpty,
    );
  });
}
