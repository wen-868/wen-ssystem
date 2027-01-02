import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/foundation/business_settings.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';

import 'support/zx_test_support.dart';

void main() {
  tearDown(ZxBusinessSettings.resetForTest);

  test('全局小数位支持 auto / 固定 0~6 位并作用到金额与数量', () {
    ZxBusinessSettings.applyValues(<String, dynamic>{
      'price_decimal_places': '3',
      'quantity_decimal_places': '2',
    });
    expect(ZxBusinessSettings.priceMode, '3');
    expect(ZxBusinessSettings.quantityMode, '2');
    expect(ZxBusinessSettings.formatMoney(12.3), '12.300');
    expect(ZxBusinessSettings.formatMoney(12.3, grouping: true), '12.300');
    expect(ZxBusinessSettings.formatQuantity(5), '5.00');

    ZxBusinessSettings.applyValues(<String, dynamic>{
      'price_decimal_places': 'auto',
      'quantity_decimal_places': '自适应',
    });
    expect(ZxBusinessSettings.priceAuto, isTrue);
    expect(ZxBusinessSettings.quantityAuto, isTrue);
    expect(ZxBusinessSettings.formatMoney(1200.5, grouping: true), '1,200.5');
    expect(ZxBusinessSettings.formatQuantity(2.50), '2.5');
  });

  test('从 app-private KV 恢复上次生效的小数位设置', () async {
    final kv = MemoryKeyValueStorePort();
    await kv.write(
      ZxBusinessSettings.storageKey,
      jsonEncode(<String, String>{
        'price_decimal_places': '0',
        'quantity_decimal_places': '3',
      }),
    );
    await ZxBusinessSettings.loadCache(kv);
    expect(ZxBusinessSettings.formatMoney(12.6), '13');
    expect(ZxBusinessSettings.formatQuantity(2.5), '2.500');
  });

  test('从 /api/admin/sys-config 拉取并缓存 price/quantity 小数位', () async {
    final kv = MemoryKeyValueStorePort();
    final sender = ScriptedHttpSender((request) async {
      expect(request.method, 'GET');
      expect(request.uri.path, '/api/admin/sys-config');
      return envelopeResponse(200, data: <String, dynamic>{
        'all': <Map<String, dynamic>>[
          <String, dynamic>{
            'configKey': 'price_decimal_places',
            'configValue': '2',
          },
          <String, dynamic>{
            'configKey': 'quantity_decimal_places',
            'configValue': '0',
          },
        ],
      });
    });
    final client = ZxApiClient(
      config: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
      sessionStore: MemorySessionStorePort(initial: testSession()),
      sender: sender,
      idGenerator: SequenceIdGenerator(),
      clock: FixedClockPort(DateTime.utc(2026, 12, 28)),
    );
    await ZxBusinessSettings.refresh(client, store: kv);
    expect(ZxBusinessSettings.formatMoney(12.3), '12.30');
    expect(ZxBusinessSettings.formatQuantity(2), '2');
    expect(await kv.read(ZxBusinessSettings.storageKey), contains('"price_decimal_places":"2"'));
  });
}
