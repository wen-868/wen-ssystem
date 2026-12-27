import 'dart:async';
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
      'scope': 'mgmt',
    });
  });

  test('AI 原生客户端：模型列表、作用域/模型/图片参数与工具详情', () async {
    final sender = _ScriptedSender(<ZxHttpExchangeResponse>[
      const ZxHttpExchangeResponse(
        statusCode: 200,
        body: '{"default":"glm-4-flash","models":['
            '{"value":"glm-4-flash","label":"GLM 4 Flash","type":"builtin"},'
            '{"value":"qwen-max","label":"通义千问","type":"external"}]}',
      ),
      ZxHttpExchangeResponse(
        statusCode: 200,
        body: <String>[
          'data: {"type":"tool_start","tool":"sale.preview"}',
          '',
          'data: {"type":"text","content":"已生成预览"}',
          '',
          'data: {"type":"tool_result","tool":"sale.preview","success":true,'
              '"data":{"message":"预览完成"},"preview":{"operation":"创建销售单",'
              '"summary":"客户张三","details":{"customerName":"张三","items":'
              '[{"skuName":"飞天茅台","quantity":2,"unitPrice":1200}]}},'
              '"confirmationId":"conf-9"}',
          '',
          'data: {"type":"done","conversationId":"conv-9"}',
          '',
        ].join('\n'),
      ),
    ]);
    final client = ZxAiClient(
      config: const ZxAiConfig(baseUrl: 'https://ai.example.test/ai-api'),
      sessionStore: MemorySessionStorePort(initial: _session()),
      sender: sender,
    );

    final models = await client.fetchModels();
    expect(models.defaultModel, 'glm-4-flash');
    expect(
        models.models.map((e) => e.value), <String>['glm-4-flash', 'qwen-max']);
    expect(models.models.last.isExternal, isTrue);
    expect(sender.requests.first.method, 'GET');
    expect(
      sender.requests.first.uri.toString(),
      'https://ai.example.test/ai-api/api/chat/models',
    );

    final reply = await client.chat(
      '开销售单',
      model: 'qwen-max',
      scope: 'platform',
      image: 'data:image/jpeg;base64,AA==',
    );
    expect(reply.text, '已生成预览');
    expect(reply.toolMessages.first, '正在调用工具：sale.preview');
    expect(reply.toolMessage, '预览完成');
    expect(reply.toolSuccess, isTrue);
    expect(reply.preview?.operation, '创建销售单');
    expect(reply.preview?.details['customerName'], '张三');
    expect(reply.preview?.details['items'], isA<List<dynamic>>());
    final body = jsonDecode(sender.requests.last.body!) as Map<String, dynamic>;
    expect(body['model'], 'qwen-max');
    expect(body['scope'], 'platform');
    expect(body['image'], 'data:image/jpeg;base64,AA==');
  });

  test('AI 原生客户端：取消令牌真实中止请求并返回 cancelled', () async {
    final gate = Completer<ZxHttpExchangeResponse>();
    final sender = _GateSender(gate);
    final client = ZxAiClient(
      config: const ZxAiConfig(baseUrl: 'https://ai.example.test/ai-api'),
      sessionStore: MemorySessionStorePort(initial: _session()),
      sender: sender,
    );
    final token = ZxApiCancelToken();
    final future = client.chat('停止这条', cancelToken: token);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    token.cancel();
    await expectLater(
      future,
      throwsA(
        isA<ZxApiException>()
            .having((e) => e.kind, 'kind', ZxApiErrorKind.cancelled),
      ),
    );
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

class _GateSender implements ZxHttpSender {
  _GateSender(this.gate);
  final Completer<ZxHttpExchangeResponse> gate;

  @override
  Future<ZxHttpExchangeResponse> send(ZxHttpExchangeRequest request) =>
      gate.future;
}
