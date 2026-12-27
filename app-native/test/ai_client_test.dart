import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/api/zx_ai_api.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/foundation/platform_ports.dart';

class _ScriptedSender implements ZxHttpSender {
  _ScriptedSender(this.responses);
  final List<ZxHttpExchangeResponse> responses;
  final List<ZxHttpExchangeRequest> requests = <ZxHttpExchangeRequest>[];

  @override
  Future<ZxHttpExchangeResponse> send(ZxHttpExchangeRequest request) async {
    requests.add(request);
    return responses.removeAt(0);
  }
}

SessionContext _session() => const SessionContext(
      accessToken: 'access-fixture',
      refreshToken: 'refresh-fixture',
      csrfToken: 'csrf-fixture',
      tenantId: 'tenant-a',
      storeId: '7',
      userId: 'user-1',
    );

ZxHttpExchangeResponse _sseResponse() => ZxHttpExchangeResponse(
      statusCode: 200,
      body: <String>[
        'data: {"type":"text","content":"你好，"}',
        '',
        'data: {"type":"text","content":"已找到 3 条库存异常"}',
        '',
        'data: {"type":"tool_result","tool":"inventory.query","success":true,"preview":{"operation":"调整库存","summary":"将 SKU 12 库存调整为 20"},"confirmationId":"conf-1"}',
        '',
        'data: {"type":"done","conversationId":"conv-1"}',
        '',
      ].join('\n'),
      headers: const <String, String>{'content-type': 'text/event-stream'},
    );

void main() {
  test('AI 原生客户端：真实 POST、原生会话头、SSE 解析与确认信息', () async {
    final sender = _ScriptedSender(<ZxHttpExchangeResponse>[_sseResponse()]);
    final client = ZxAiClient(
      config: const ZxAiConfig(baseUrl: 'https://ai.example.test/ai-api'),
      sessionStore: MemorySessionStorePort(initial: _session()),
      sender: sender,
    );
    final reply = await client.chat('查看库存异常', conversationId: 'conv-0');
    expect(reply.text, '你好，已找到 3 条库存异常');
    expect(reply.conversationId, 'conv-1');
    expect(reply.toolMessages, isNotEmpty);
    expect(reply.preview?.operation, '调整库存');
    expect(reply.confirmationId, 'conf-1');
    final request = sender.requests.single;
    expect(request.method, 'POST');
    expect(
      request.uri.toString(),
      'https://ai.example.test/ai-api/api/chat',
    );
    expect(request.headers['Authorization'], 'Bearer access-fixture');
    expect(request.headers['X-Tenant-Id'], 'tenant-a');
    expect(request.headers['x-csrf-token'], 'csrf-fixture');
    expect(jsonDecode(request.body!), <String, dynamic>{
      'message': '查看库存异常',
      'conversationId': 'conv-0',
    });
  });

  test('确认/取消操作走真实端点并保留服务端结果', () async {
    final sender = _ScriptedSender(<ZxHttpExchangeResponse>[
      const ZxHttpExchangeResponse(
        statusCode: 200,
        body: '{"success":true,"message":"库存已调整"}',
      ),
      const ZxHttpExchangeResponse(
        statusCode: 200,
        body: '{"success":true,"message":"已取消操作"}',
      ),
    ]);
    final client = ZxAiClient(
      config: const ZxAiConfig(baseUrl: 'https://ai.example.test/ai-api'),
      sessionStore: MemorySessionStorePort(initial: _session()),
      sender: sender,
    );
    final confirmed = await client.confirm('conf-1', confirm: true);
    final cancelled = await client.confirm('conf-1', confirm: false);
    expect(confirmed.message, '库存已调整');
    expect(cancelled.message, '已取消操作');
    expect(
      sender.requests[0].uri.toString(),
      'https://ai.example.test/ai-api/api/chat/confirmations/conf-1/confirm',
    );
    expect(
      sender.requests[1].uri.toString(),
      'https://ai.example.test/ai-api/api/chat/confirmations/conf-1/cancel',
    );
    await expectLater(
      client.confirm('../escape', confirm: true),
      throwsA(
        isA<ZxApiException>().having(
          (e) => e.code,
          'code',
          'INVALID_CONFIRMATION',
        ),
      ),
    );
    expect(sender.requests, hasLength(2));
  });

  test('未配置、未登录、401、网络失败均 fail-closed，不伪造回答', () async {
    final unconfigured = ZxAiClient(
      config: const ZxAiConfig(),
      sessionStore: MemorySessionStorePort(initial: _session()),
      sender: _ScriptedSender(<ZxHttpExchangeResponse>[]),
    );
    await expectLater(
      unconfigured.chat('你好'),
      throwsA(
        isA<ZxApiException>().having(
          (e) => e.code,
          'code',
          'AI_BASE_NOT_CONFIGURED',
        ),
      ),
    );

    final signedOut = ZxAiClient(
      config: const ZxAiConfig(baseUrl: 'https://ai.example.test/ai-api'),
      sessionStore: MemorySessionStorePort(),
      sender: _ScriptedSender(<ZxHttpExchangeResponse>[]),
    );
    await expectLater(
      signedOut.chat('你好'),
      throwsA(isA<ZxApiException>()
          .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue)),
    );

    final unauthorized = ZxAiClient(
      config: const ZxAiConfig(baseUrl: 'https://ai.example.test/ai-api'),
      sessionStore: MemorySessionStorePort(initial: _session()),
      sender: _ScriptedSender(<ZxHttpExchangeResponse>[
        const ZxHttpExchangeResponse(statusCode: 401, body: '{}'),
      ]),
    );
    await expectLater(
      unauthorized.chat('你好'),
      throwsA(isA<ZxApiException>()
          .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue)),
    );

    final offline = ZxAiClient(
      config: const ZxAiConfig(baseUrl: 'https://ai.example.test/ai-api'),
      sessionStore: MemorySessionStorePort(initial: _session()),
      sender: _ThrowingSender(),
    );
    await expectLater(
      offline.chat('你好'),
      throwsA(
        isA<ZxApiException>().having(
          (e) => e.kind,
          'kind',
          ZxApiErrorKind.network,
        ),
      ),
    );
  });
}

class _ThrowingSender implements ZxHttpSender {
  @override
  Future<ZxHttpExchangeResponse> send(ZxHttpExchangeRequest request) {
    throw const SocketException('offline');
  }
}
