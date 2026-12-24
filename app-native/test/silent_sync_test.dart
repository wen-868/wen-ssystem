import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/foundation/file_kv_store.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/foundation/platform_ports.dart';
import 'package:zxform_engine/src/render/zx_form_view.dart';
import 'package:zxform_engine/src/sync/outbox_store.dart';
import 'package:zxform_engine/src/sync/sync_engine.dart';
import 'package:zxform_engine/src/sync/sync_models.dart';
import 'package:zxform_engine/src/sync/sync_service.dart';

void main() {
  group('silent sync foundation', () {
    test('在线直接提交：立即发送并标记成功', () async {
      final transport = _CountingTransport();
      final kv = MemoryKeyValueStorePort();
      final service = SyncService(
        outbox: OutboxStore(storage: kv),
        network: MemoryNetworkStatusPort(initial: NetworkReachability.reachable),
        sessionStore: MemorySessionStorePort(),
        lifecycle: MemoryAppLifecyclePort(),
        transport: transport,
        logger: MemorySyncLogger(),
      );

      final result = await service.submit(
        recordId: 'r1',
        idempotencyKey: 'idem-1',
        formKey: 'sale.create',
        operation: 'submit',
        payload: const {'hello': 'world'},
      );

      expect(result.kind, SyncDispatchKind.sent);
      expect(transport.sentKeys, ['idem-1']);
      final records = await OutboxStore(storage: kv).loadAll();
      expect(records.length, 1);
      expect(records.single.status, OutboxRecordStatus.succeeded);
    });

    test('离线本地保存且不丢：不发送，持久化到队列', () async {
      final transport = _CountingTransport();
      final kv = MemoryKeyValueStorePort();
      final service = SyncService(
        outbox: OutboxStore(storage: kv),
        network: MemoryNetworkStatusPort(initial: NetworkReachability.unreachable),
        sessionStore: MemorySessionStorePort(),
        lifecycle: MemoryAppLifecyclePort(),
        transport: transport,
        logger: MemorySyncLogger(),
      );

      final result = await service.submit(
        recordId: 'r2',
        idempotencyKey: 'idem-2',
        formKey: 'sale.create',
        operation: 'submit',
        payload: const {'a': 1},
      );

      expect(result.kind, SyncDispatchKind.queued);
      expect(transport.sentKeys, isEmpty);
      final records = await OutboxStore(storage: kv).loadAll();
      expect(records.length, 1);
      expect(records.single.status, OutboxRecordStatus.pending);
      expect(records.single.payload['a'], 1);
    });

    test('网络恢复自动补传', () async {
      final transport = _CountingTransport();
      final network = MemoryNetworkStatusPort(initial: NetworkReachability.unreachable);
      final kv = MemoryKeyValueStorePort();
      final service = SyncService(
        outbox: OutboxStore(storage: kv),
        network: network,
        sessionStore: MemorySessionStorePort(),
        lifecycle: MemoryAppLifecyclePort(),
        transport: transport,
        logger: MemorySyncLogger(),
      );

      final queued = await service.submit(
        recordId: 'r3',
        idempotencyKey: 'idem-3',
        formKey: 'purchase.create',
        operation: 'submit',
        payload: const {'x': true},
      );
      expect(queued.kind, SyncDispatchKind.queued);
      expect(transport.sentKeys, isEmpty);

      network.setReachability(NetworkReachability.reachable);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await service.flush(reason: 'test-network-recovered');

      expect(transport.sentKeys, ['idem-3']);
      final records = await OutboxStore(storage: kv).loadAll();
      expect(records.single.status, OutboxRecordStatus.succeeded);
    });

    test('队列在重建控制器/应用恢复后仍可继续（文件持久化）', () async {
      final dir = await Directory.systemTemp.createTemp('zx-sync-');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final file = '${dir.path}${Platform.pathSeparator}outbox.json';
      final transport1 = _CountingTransport();
      final network1 = MemoryNetworkStatusPort(initial: NetworkReachability.unreachable);
      final service1 = SyncService(
        outbox: OutboxStore(storage: JsonFileKeyValueStore(file)),
        network: network1,
        sessionStore: MemorySessionStorePort(),
        lifecycle: MemoryAppLifecyclePort(),
        transport: transport1,
        logger: MemorySyncLogger(),
      );

      final queued = await service1.submit(
        recordId: 'r4',
        idempotencyKey: 'idem-4',
        formKey: 'finance.receipt',
        operation: 'submit',
        payload: const {'amount': 99},
      );
      expect(queued.kind, SyncDispatchKind.queued);
      expect(transport1.sentKeys, isEmpty);

      // 模拟应用重启：新建 store/engine/service，复用同一文件。
      final transport2 = _CountingTransport();
      final network2 = MemoryNetworkStatusPort(initial: NetworkReachability.reachable);
      final service2 = SyncService(
        outbox: OutboxStore(storage: JsonFileKeyValueStore(file)),
        network: network2,
        sessionStore: MemorySessionStorePort(),
        lifecycle: MemoryAppLifecyclePort(),
        transport: transport2,
        logger: MemorySyncLogger(),
      );

      await service2.flush(reason: 'app_restart');
      expect(transport2.sentKeys, ['idem-4']);
      final records = await OutboxStore(storage: JsonFileKeyValueStore(file)).loadAll();
      expect(records.single.status, OutboxRecordStatus.succeeded);
      expect(records.single.payload['amount'], 99);
    });

    test('同一幂等键重试只提交一次', () async {
      final transport = _CountingTransport();
      final kv = MemoryKeyValueStorePort();
      final service = SyncService(
        outbox: OutboxStore(storage: kv),
        network: MemoryNetworkStatusPort(initial: NetworkReachability.reachable),
        sessionStore: MemorySessionStorePort(),
        lifecycle: MemoryAppLifecyclePort(),
        transport: transport,
        logger: MemorySyncLogger(),
      );

      final first = await service.submit(
        recordId: 'r5a',
        idempotencyKey: 'idem-dup',
        formKey: 'sale.create',
        operation: 'submit',
        payload: const {'n': 1},
      );
      final second = await service.submit(
        recordId: 'r5b',
        idempotencyKey: 'idem-dup',
        formKey: 'sale.create',
        operation: 'submit',
        payload: const {'n': 1},
      );

      expect(first.kind, SyncDispatchKind.sent);
      expect(second.kind, SyncDispatchKind.duplicate);
      expect(transport.sentKeys, ['idem-dup']);
      final records = await OutboxStore(storage: kv).loadAll();
      expect(records.length, 1);
    });

    test('并发 flush 不重复落单', () async {
      final transport = _CountingTransport(delay: const Duration(milliseconds: 30));
      final network = MemoryNetworkStatusPort(initial: NetworkReachability.unreachable);
      final kv = MemoryKeyValueStorePort();
      final service = SyncService(
        outbox: OutboxStore(storage: kv),
        network: network,
        sessionStore: MemorySessionStorePort(),
        lifecycle: MemoryAppLifecyclePort(),
        transport: transport,
        logger: MemorySyncLogger(),
      );

      await service.submit(
        recordId: 'r6',
        idempotencyKey: 'idem-concurrent',
        formKey: 'inventory.adjust',
        operation: 'submit',
        payload: const {'k': 'v'},
      );
      network.setReachability(NetworkReachability.reachable);

      await Future.wait([
        service.flush(reason: 'concurrent-1'),
        service.flush(reason: 'concurrent-2'),
        service.flush(reason: 'concurrent-3'),
      ]);

      expect(transport.sentKeys.where((k) => k == 'idem-concurrent').length, 1);
      final records = await OutboxStore(storage: kv).loadAll();
      expect(records.single.status, OutboxRecordStatus.succeeded);
    });

    test('业务拒绝不会以离线/本地/云端提示', () async {
      final transport = _CountingTransport(
        rejectBusiness: const SyncPushResponse(
          accepted: false,
          businessCode: 'PRICE_CHANGED',
          businessMessage: '价格已变更，请重新确认',
          retryable: false,
          httpStatus: 409,
        ),
      );
      final kv = MemoryKeyValueStorePort();
      final service = SyncService(
        outbox: OutboxStore(storage: kv),
        network: MemoryNetworkStatusPort(initial: NetworkReachability.reachable),
        sessionStore: MemorySessionStorePort(),
        lifecycle: MemoryAppLifecyclePort(),
        transport: transport,
        logger: MemorySyncLogger(),
      );

      final result = await service.submit(
        recordId: 'r7',
        idempotencyKey: 'idem-biz',
        formKey: 'sale.create',
        operation: 'submit',
        payload: const {'p': 1},
      );

      expect(result.kind, SyncDispatchKind.rejected);
      expect(result.businessMessage, '价格已变更，请重新确认');
      expect(result.businessMessage, isNot(contains('离线')));
      expect(result.businessMessage, isNot(contains('本地')));
      expect(result.businessMessage, isNot(contains('云端')));
    });

    test('可重试失败会退避并记录诊断日志', () async {
      final transport = _CountingTransport(throwRetryable: true);
      final kv = MemoryKeyValueStorePort();
      final logger = MemorySyncLogger();
      final service = SyncService(
        outbox: OutboxStore(storage: kv),
        network: MemoryNetworkStatusPort(initial: NetworkReachability.reachable),
        sessionStore: MemorySessionStorePort(),
        lifecycle: MemoryAppLifecyclePort(),
        transport: transport,
        logger: logger,
      );

      final result = await service.submit(
        recordId: 'r8',
        idempotencyKey: 'idem-retry',
        formKey: 'sale.create',
        operation: 'submit',
        payload: const {'p': 1},
      );

      expect(result.kind, SyncDispatchKind.queued);
      final records = await OutboxStore(storage: kv).loadAll();
      expect(records.single.status, OutboxRecordStatus.pending);
      expect(records.single.lastErrorCode, 'NETWORK_TIMEOUT');
      expect(records.single.nextAttemptAt, isNotNull);
      expect(logger.events.any((e) => e.event == 'sync.send.retry_later'), isTrue);
    });
  });

  group('静默同步 UI', () {
    testWidgets('业务拒绝提示为业务文案，不出现同步/离线/本地/云端字样', (tester) async {
      final transport = _CountingTransport(
        rejectBusiness: const SyncPushResponse(
          accepted: false,
          businessCode: 'QTY_LIMIT',
          businessMessage: '库存不足，请调整数量',
          retryable: false,
          httpStatus: 409,
        ),
      );
      final service = SyncService(
        outbox: OutboxStore(storage: MemoryKeyValueStorePort()),
        network: MemoryNetworkStatusPort(initial: NetworkReachability.reachable),
        sessionStore: MemorySessionStorePort(),
        lifecycle: MemoryAppLifecyclePort(),
        transport: transport,
        logger: MemorySyncLogger(),
      );

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(MaterialApp(
        home: ZxFormView(formKey: 'inventory.adjust', syncService: service),
      ));
      await tester.pumpAndSettle();

      // 盘点模式默认无需明细；填写标题即可通过校验。
      final titleField = find.byType(TextField).first;
      await tester.ensureVisible(titleField);
      await tester.enterText(titleField, '盘点单A');
      await tester.pump();

      final submit = find.text('提交库存调整/盘点');
      expect(submit, findsOneWidget);
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('库存不足，请调整数量'), findsOneWidget);
      expect(find.textContaining('离线'), findsNothing);
      expect(find.textContaining('待同步'), findsNothing);
      expect(find.textContaining('已同步'), findsNothing);
      expect(find.textContaining('同步中'), findsNothing);
      expect(find.textContaining('本地'), findsNothing);
      expect(find.textContaining('云端'), findsNothing);
      await tester.pump(const Duration(seconds: 2)); // drain toast timer
    });
  });

  group('可见文案扫描', () {
    test('App 可见源码中不得出现禁用状态文案', () async {
      final root = Directory('lib/src');
      final forbidden = <String>[
        '离线',
        '待同步',
        '同步中',
        '已同步',
        '本地',
        '云端',
        '在线',
      ];
      final hits = <String>[];
      await for (final entity in root.list(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final lines = await entity.readAsLines();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          final trimmed = line.trimLeft();
          if (trimmed.startsWith('//')) continue;
          final isUiString = trimmed.contains("'") || trimmed.contains('"');
          if (!isUiString) continue;
          for (final word in forbidden) {
            if (line.contains(word)) {
              hits.add('${entity.path}:${i + 1}: $trimmed');
            }
          }
        }
      }
      expect(hits, isEmpty, reason: '发现禁用状态文案:\n${hits.join('\n')}');
    });
  });
}

class _CountingTransport implements SyncTransport {
  _CountingTransport({
    this.rejectBusiness,
    this.delay = Duration.zero,
    this.throwRetryable = false,
  });

  final SyncPushResponse? rejectBusiness;
  final Duration delay;
  final bool throwRetryable;
  final List<String> sentKeys = [];

  @override
  Future<SyncPushResponse> send(OutboxRecord record, SessionContext session) async {
    if (delay != Duration.zero) await Future<void>.delayed(delay);
    if (throwRetryable) {
      throw const SyncPushException(
        code: 'NETWORK_TIMEOUT',
        message: 'timeout',
        retryable: true,
        isNetwork: true,
      );
    }
    if (rejectBusiness != null) return rejectBusiness!;
    sentKeys.add(record.idempotencyKey);
    return SyncPushResponse(
      accepted: true,
      duplicate: false,
      serverId: 'srv-${record.recordId}',
      httpStatus: 200,
    );
  }
}
