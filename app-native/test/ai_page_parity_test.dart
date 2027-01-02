import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/api/zx_ai_api.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/hybrid/hybrid_ports.dart';
import 'package:zxform_engine/src/render/zx_ai_page.dart';
import 'package:zxform_engine/src/render/zx_h5_svg_icon.dart';
import 'package:zxform_engine/src/render/zx_theme.dart';

import 'support/zx_test_support.dart';

ZxHttpExchangeResponse _sseResponse(List<Map<String, dynamic>> events) {
  final body = events.map((e) => 'data: ${jsonEncode(e)}\n\n').join();
  return ZxHttpExchangeResponse(
    statusCode: 200,
    body: body,
    headers: const <String, String>{'content-type': 'text/event-stream'},
  );
}

class _AiSender {
  final Map<String, dynamic> models = const <String, dynamic>{
    'default': 'glm-4-flash',
    'models': <dynamic>[
      <String, dynamic>{
        'value': 'glm-4-flash',
        'label': 'GLM 4 Flash',
        'type': 'builtin',
      },
    ],
  };
  final List<ZxHttpExchangeRequest> requests = <ZxHttpExchangeRequest>[];
  final List<Map<String, dynamic>> chatBodies = <Map<String, dynamic>>[];
  Completer<ZxHttpExchangeResponse>? chatGate;
  int failChatCount = 0;
  int chatCount = 0;

  ScriptedHttpSender build() {
    return ScriptedHttpSender((request) async {
      requests.add(request);
      if (request.method == 'GET' &&
          request.uri.path.endsWith('/api/chat/models')) {
        return ZxHttpExchangeResponse(
          statusCode: 200,
          body: jsonEncode(models),
        );
      }
      if (request.method == 'POST' && request.uri.path.endsWith('/api/chat')) {
        final body = decodeRequestBody(request);
        chatBodies.add(body);
        chatCount += 1;
        if (chatGate != null) return chatGate!.future;
        if (failChatCount > 0) {
          failChatCount -= 1;
          return const ZxHttpExchangeResponse(
            statusCode: 500,
            body: '{"message":"AI 服务暂时不可用，请稍后重试"}',
          );
        }
        final message = body['message']?.toString() ?? '';
        if (message == '需要确认') {
          return _sseResponse(<Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'tool_start',
              'tool': 'sale.preview',
            },
            <String, dynamic>{
              'type': 'text',
              'content': '已生成销售单预览',
            },
            <String, dynamic>{
              'type': 'tool_result',
              'tool': 'sale.preview',
              'success': true,
              'data': <String, dynamic>{'message': '预览完成'},
              'preview': <String, dynamic>{
                'operation': '创建销售单',
                'summary': '客户张三，商品 2 种',
                'details': <String, dynamic>{
                  'customerName': '张三',
                  'totalAmount': 2400,
                  'items': <dynamic>[
                    <String, dynamic>{
                      'skuName': '飞天茅台',
                      'quantity': 2,
                      'unitPrice': 1200,
                    },
                  ],
                },
              },
              'confirmationId': 'conf-1',
            },
            <String, dynamic>{
              'type': 'done',
              'conversationId': 'conv-1',
            },
          ]);
        }
        if (message == '取消确认') {
          return _sseResponse(<Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'tool_result',
              'tool': 'stock.adjust',
              'success': true,
              'preview': <String, dynamic>{
                'operation': '调整库存',
                'summary': '库存调整为 20',
                'details': <String, dynamic>{},
              },
              'confirmationId': 'conf-2',
            },
            <String, dynamic>{
              'type': 'done',
              'conversationId': 'conv-1',
            },
          ]);
        }
        return _sseResponse(<Map<String, dynamic>>[
          <String, dynamic>{
            'type': 'text',
            'content': '这是真实接口返回的经营建议',
          },
          <String, dynamic>{
            'type': 'done',
            'conversationId': 'conv-1',
          },
        ]);
      }
      if (request.method == 'POST' &&
          request.uri.path.endsWith('/api/chat/confirmations/conf-1/confirm')) {
        return const ZxHttpExchangeResponse(
          statusCode: 200,
          body: '{"success":true,"message":"销售单已创建"}',
        );
      }
      if (request.method == 'POST' &&
          request.uri.path.endsWith('/api/chat/confirmations/conf-2/cancel')) {
        return const ZxHttpExchangeResponse(
          statusCode: 200,
          body: '{"success":true,"message":"已取消该操作"}',
        );
      }
      return const ZxHttpExchangeResponse(statusCode: 404, body: '{}');
    });
  }
}

class _FakeCapabilities implements ZxPlatformCapabilityPort {
  final List<String> calls = <String>[];
  final Map<String, List<Map<String, dynamic>>> results =
      <String, List<Map<String, dynamic>>>{};

  void addResult(String capability, Map<String, dynamic> result) {
    results.putIfAbsent(capability, () => <Map<String, dynamic>>[]).add(result);
  }

  @override
  Future<Map<String, ZxCapabilityStatus>> capabilityMatrix() async {
    return const <String, ZxCapabilityStatus>{
      'camera.capture': ZxCapabilityStatus.available,
      'filePicker.pick': ZxCapabilityStatus.available,
      'voice.speak': ZxCapabilityStatus.available,
      'voice.recognize': ZxCapabilityStatus.available,
    };
  }

  @override
  Future<Map<String, dynamic>> invoke(
    String capability,
    Map<String, dynamic> args,
  ) async {
    calls.add(capability);
    final queue = results[capability];
    if (queue == null || queue.isEmpty) {
      return <String, dynamic>{
        'available': false,
        'code': 'UNAVAILABLE',
        'message': '当前平台能力不可用',
      };
    }
    return queue.removeAt(0);
  }
}

ZxAiClient _client(_AiSender sender) {
  return ZxAiClient(
    config: const ZxAiConfig(baseUrl: 'https://ai.example.test/ai-api'),
    sessionStore: MemorySessionStorePort(initial: testSession()),
    sender: sender.build(),
  );
}

Future<void> _pumpPage(
  WidgetTester tester, {
  required _AiSender sender,
  MemoryKeyValueStorePort? store,
  _FakeCapabilities? capabilities,
  bool serviceMode = false,
  bool active = true,
  double keyboardHeight = 0,
  void Function(String path)? onNavigate,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ZxTheme.light,
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(390, 844),
          viewInsets: EdgeInsets.only(bottom: keyboardHeight),
        ),
        child: Scaffold(
          body: ZxAiPage(
            onNavigate: onNavigate ?? (_) {},
            api: _client(sender),
            conversationStore: store ?? MemoryKeyValueStorePort(),
            capabilities: capabilities ?? _FakeCapabilities(),
            serviceMode: serviceMode,
            active: active,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 360));
  await tester.pump();
}

Future<void> _sendText(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const ValueKey('ai-input')), text);
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey('ai-voice-send-btn')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 80));
  await tester.pump();
}

void main() {
  testWidgets('AI 页 390×844：顶部栏、欢迎气泡、快捷胶囊与底部输入栏对齐 H5', (tester) async {
    final sender = _AiSender();
    await _pumpPage(tester, sender: sender);

    final top = tester.getRect(find.byKey(const ValueKey('ai-top-bar')));
    expect(top.left, 0);
    expect(top.top, 0);
    expect(top.width, 390);
    expect(top.height, moreOrLessEquals(45.76, epsilon: 0.05));

    final menu = tester.getRect(find.byKey(const ValueKey('ai-menu-btn')));
    final close = tester.getRect(find.byKey(const ValueKey('ai-close-btn')));
    expect(menu.width, moreOrLessEquals(33.28, epsilon: 0.05));
    expect(menu.height, moreOrLessEquals(33.28, epsilon: 0.05));
    expect(close.width, moreOrLessEquals(33.28, epsilon: 0.05));
    expect(close.height, moreOrLessEquals(33.28, epsilon: 0.05));

    final avatar =
        tester.getRect(find.byKey(const ValueKey('ai-welcome-avatar')));
    expect(avatar.width, moreOrLessEquals(37.44, epsilon: 0.05));
    expect(avatar.height, moreOrLessEquals(37.44, epsilon: 0.05));
    expect(avatar.left, moreOrLessEquals(12.48, epsilon: 0.05));
    expect(avatar.top, moreOrLessEquals(64.48, epsilon: 0.1));

    final bubble =
        tester.getRect(find.byKey(const ValueKey('ai-welcome-bubble')));
    expect(bubble.left, moreOrLessEquals(58.24, epsilon: 0.1));
    expect(bubble.width, moreOrLessEquals(319.28, epsilon: 0.2));
    final decoration = tester
        .widget<Container>(
          find.byKey(const ValueKey('ai-welcome-bubble')),
        )
        .decoration! as BoxDecoration;
    expect(decoration.color, Colors.white);
    expect(
      (decoration.borderRadius! as BorderRadius).topLeft.x,
      moreOrLessEquals(18.72, epsilon: 0.01),
    );
    expect(
      (decoration.borderRadius! as BorderRadius).bottomLeft.x,
      moreOrLessEquals(6.24, epsilon: 0.01),
    );

    final tip = tester.getRect(find.byKey(const ValueKey('ai-tip-0')));
    expect(tip.height, moreOrLessEquals(29, epsilon: 0.8));

    final footer = tester.getRect(find.byKey(const ValueKey('ai-footer')));
    expect(footer.left, moreOrLessEquals(8.32, epsilon: 0.05));
    expect(footer.width, moreOrLessEquals(373.36, epsilon: 0.1));
    expect(footer.bottom, moreOrLessEquals(835.68, epsilon: 0.1));
    expect(footer.height, moreOrLessEquals(53, epsilon: 1.5));
    final footerContainer = tester.widget<Container>(find.byKey(
      const ValueKey('ai-footer'),
    ));
    final footerDecoration = footerContainer.decoration as BoxDecoration;
    expect(
      footerDecoration.color,
      ZxThemeCenter.tokens.surface.controlBackground,
    );
    expect(footerDecoration.color!.a, 1.0);
    final footerForeground =
        footerContainer.foregroundDecoration as BoxDecoration;
    expect(footerForeground.border, isNotNull);
    expect(
      find.ancestor(
          of: find.byKey(const ValueKey('ai-footer')),
          matching: find.byType(BackdropFilter)),
      findsNothing,
    );

    expect(find.text('AI·实时对话', findRichText: true), findsOneWidget);
    expect(find.textContaining('AI 经营助手'), findsOneWidget);
    expect(find.text('今日经营分析'), findsOneWidget);
    expect(find.text('输入你的问题...'), findsOneWidget);
    expect(find.textContaining('本地'), findsNothing);
    expect(find.textContaining('云端'), findsNothing);
    expect(find.textContaining('离线'), findsNothing);
    expect(find.textContaining('在线'), findsNothing);
    expect(find.textContaining('同步'), findsNothing);
  });

  testWidgets('快捷问题走真实 AI 请求并携带模型、作用域和会话号', (tester) async {
    final sender = _AiSender();
    await _pumpPage(tester, sender: sender);
    await tester.tap(find.byKey(const ValueKey('ai-tip-0')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump();

    expect(sender.chatBodies, hasLength(1));
    expect(sender.chatBodies.single['message'], '今日经营分析');
    expect(sender.chatBodies.single['model'], 'glm-4-flash');
    expect(sender.chatBodies.single['scope'], 'mgmt');
    expect(sender.chatBodies.single.containsKey('conversationId'), isFalse);
    expect(find.text('这是真实接口返回的经营建议'), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-speak-2')), findsOneWidget);
  });

  testWidgets('写操作预览展示完整详情，确认执行与取消走真实端点', (tester) async {
    final sender = _AiSender();
    await _pumpPage(tester, sender: sender);

    await _sendText(tester, '需要确认');
    expect(find.byKey(const ValueKey('ai-preview-card')), findsOneWidget);
    expect(find.text('待确认'), findsOneWidget);
    expect(find.text('创建销售单'), findsOneWidget);
    expect(find.text('客户张三，商品 2 种'), findsOneWidget);
    expect(find.text('客户'), findsOneWidget);
    expect(find.text('张三'), findsOneWidget);
    expect(find.text('合计金额'), findsOneWidget);
    expect(find.text('2400'), findsOneWidget);
    expect(find.text('商品明细'), findsOneWidget);
    expect(find.textContaining('飞天茅台 · 数量 2 · ¥1200'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ai-preview-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pump();
    expect(
      sender.requests.any((r) =>
          r.method == 'POST' &&
          r.uri.path.endsWith('/api/chat/confirmations/conf-1/confirm')),
      isTrue,
    );
    expect(find.text('销售单已创建'), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-preview-card')), findsNothing);

    await _sendText(tester, '取消确认');
    expect(find.text('调整库存'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai-preview-cancel')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pump();
    expect(
      sender.requests.any((r) =>
          r.method == 'POST' &&
          r.uri.path.endsWith('/api/chat/confirmations/conf-2/cancel')),
      isTrue,
    );
    expect(find.text('已取消该操作'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('发送失败显示真实错误并可重试成功', (tester) async {
    final sender = _AiSender()..failChatCount = 1;
    await _pumpPage(tester, sender: sender);
    await _sendText(tester, '查询经营数据');

    expect(find.text('AI 服务暂时不可用，请稍后重试'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump();
    expect(sender.chatBodies, hasLength(2));
    expect(sender.chatBodies[1]['message'], '查询经营数据');
    expect(find.text('这是真实接口返回的经营建议'), findsOneWidget);
  });

  testWidgets('停止生成真实取消请求，空回答留下已停止生成', (tester) async {
    final sender = _AiSender()..chatGate = Completer<ZxHttpExchangeResponse>();
    await _pumpPage(tester, sender: sender);
    await _sendText(tester, '生成一份长分析');

    expect(find.text('■ 停止生成'), findsOneWidget);
    await tester.tap(find.text('■ 停止生成'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pump();
    expect(find.text('已停止生成'), findsOneWidget);
    expect(find.text('■ 停止生成'), findsNothing);
  });

  testWidgets('多会话抽屉、新建、切换与持久化恢复', (tester) async {
    final sender = _AiSender();
    final store = MemoryKeyValueStorePort();
    await _pumpPage(tester, sender: sender, store: store);

    await _sendText(tester, '第一条会话问题');
    await tester.tap(find.byKey(const ValueKey('ai-menu-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    final panel =
        tester.getRect(find.byKey(const ValueKey('ai-conversation-panel')));
    expect(panel.width, moreOrLessEquals(304.2, epsilon: 0.2));
    expect(find.text('AI 对话'), findsOneWidget);
    expect(find.text('1 个会话'), findsOneWidget);
    expect(find.text('会话记录仅保存在当前设备'), findsOneWidget);
    expect(find.text('第一条会话问题'), findsWidgets);
    await tester.pump(const Duration(milliseconds: 280));

    await tester.tap(find.byKey(const ValueKey('ai-conversation-new')));
    await tester.pump();
    expect(find.text('你好！我是你的 AI 经营助手 ✨ 你可以问我任何经营相关的问题，比如库存分析、销售预测、利润优化等。'),
        findsOneWidget);

    await _sendText(tester, '第二条会话问题');
    await tester.tap(find.byKey(const ValueKey('ai-menu-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('2 个会话'), findsOneWidget);
    await tester.tap(find.text('第一条会话问题').first);
    await tester.pump();
    expect(find.text('第一条会话问题'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 50));
    expect(store.snapshot().containsKey('ai_conversations'), isTrue);
    final persisted = store.snapshot()['ai_conversations']!;
    expect(persisted.contains('第二条会话问题'), isTrue);
  });

  testWidgets('AI 对话始终定位最新内容：加载、键盘变化、重进与发送后', (tester) async {
    final sender = _AiSender();
    final store = MemoryKeyValueStorePort();
    final messages = <Map<String, dynamic>>[
      for (var i = 0; i < 18; i++)
        <String, dynamic>{
          'id': i + 1,
          'isUser': i.isEven,
          'content': '第 ${i + 1} 条消息：'
              '这是一段用于验证会话加载后自动滚动到最新内容的较长文本。',
        },
    ];
    await store.write(
      'ai_conversations',
      jsonEncode(<Map<String, dynamic>>[
        <String, dynamic>{
          'id': 7,
          'title': '长会话',
          'messages': messages,
          'serverConversationId': 'conv-long',
          'updatedAt': 1,
        },
      ]),
    );
    ScrollPosition position() => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const ValueKey('ai-chat-list')),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;

    await _pumpPage(tester, sender: sender, store: store);
    await tester.pump();
    expect(position().maxScrollExtent, greaterThan(100));
    expect(
      position().pixels,
      moreOrLessEquals(position().maxScrollExtent, epsilon: 0.5),
    );

    // 键盘/输入栏改变视口高度后仍保持在最新消息。
    await _pumpPage(
      tester,
      sender: sender,
      store: store,
      keyboardHeight: 260,
    );
    await tester.pump();
    expect(
      position().pixels,
      moreOrLessEquals(position().maxScrollExtent, epsilon: 0.5),
    );

    // 用户上滑查看历史后，切走再回到 AI 页应重新定位到最新。
    await tester.drag(
      find.byKey(const ValueKey('ai-chat-list')),
      const Offset(0, 280),
    );
    await tester.pump();
    expect(position().pixels, lessThan(position().maxScrollExtent - 20));
    await _pumpPage(tester, sender: sender, store: store, active: false);
    await _pumpPage(tester, sender: sender, store: store, active: true);
    await tester.pump();
    expect(
      position().pixels,
      moreOrLessEquals(position().maxScrollExtent, epsilon: 0.5),
    );

    // 上滑后主动发送消息，也必须回到最新消息。
    await tester.drag(
      find.byKey(const ValueKey('ai-chat-list')),
      const Offset(0, 280),
    );
    await tester.pump();
    await _sendText(tester, '发送后必须看到最新回复');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      position().pixels,
      moreOrLessEquals(position().maxScrollExtent, epsilon: 0.5),
    );
  });

  testWidgets('输入聚焦展开两行，附件菜单真实读取图片并随消息发送', (tester) async {
    final sender = _AiSender();
    final capabilities = _FakeCapabilities();
    final temp = Directory.systemTemp.createTempSync('zx-ai-page-');
    addTearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });
    final image = File('${temp.path}${Platform.pathSeparator}product.png');
    image.writeAsBytesSync(base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    ));
    capabilities.addResult('filePicker.pick', <String, dynamic>{
      'available': true,
      'path': image.path,
      'name': 'product.png',
      'mime': 'image/png',
    });
    await _pumpPage(
      tester,
      sender: sender,
      capabilities: capabilities,
    );

    await tester.tap(find.byKey(const ValueKey('ai-input')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final input = tester.getRect(find.byKey(const ValueKey('ai-input')));
    final plus = tester.getRect(find.byKey(const ValueKey('ai-attach-btn')));
    expect(plus.top, greaterThan(input.bottom - 0.5));

    await tester.tap(find.byKey(const ValueKey('ai-attach-btn')));
    await tester.pump();
    expect(find.byKey(const ValueKey('ai-attach-menu')), findsOneWidget);
    final menuIcons = tester
        .widgetList<ZxH5SvgIcon>(
          find.descendant(
            of: find.byKey(const ValueKey('ai-attach-menu')),
            matching: find.byType(ZxH5SvgIcon),
          ),
        )
        .map((icon) => icon.asset)
        .toList(growable: false);
    expect(
      menuIcons,
      containsAll(<String>[
        'assets/h5/icons/ic/camera.svg',
        'assets/h5/icons/ic/image-blue.svg',
        'assets/h5/icons/ic/file.svg',
      ]),
    );
    expect(find.text('拍照'), findsOneWidget);
    expect(find.text('照片'), findsOneWidget);
    expect(find.text('文件'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ai-attach-album')));
    await tester.pump();
    expect(capabilities.calls, contains('filePicker.pick'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('ai-attachment-preview')), findsOneWidget);
    expect(find.text('已添加图片'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('ai-input')), '识别图片');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ai-voice-send-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(
        sender.chatBodies.last['image'], startsWith('data:image/png;base64,'));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('AI 输入框：H5 SVG 图标、180ms 高度过渡、多行上限与失焦收起', (tester) async {
    final sender = _AiSender();
    await _pumpPage(tester, sender: sender);

    expect(
        find.byKey(const ValueKey('ai-input-box-collapsed')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-input-box-expanded')), findsNothing);
    final inputDecorator = find.descendant(
      of: find.byKey(const ValueKey('ai-input')),
      matching: find.byType(InputDecorator),
    );
    expect(inputDecorator, findsOneWidget);
    expect(
      tester.widget<InputDecorator>(inputDecorator).decoration.filled,
      isFalse,
    );
    expect(
      tester
          .widget<ZxH5SvgIcon>(
            find.descendant(
              of: find.byKey(const ValueKey('ai-attach-btn')),
              matching: find.byType(ZxH5SvgIcon),
            ),
          )
          .asset,
      'assets/h5/icons/ic/plus.svg',
    );
    expect(
      tester
          .widget<ZxH5SvgIcon>(
            find.descendant(
              of: find.byKey(const ValueKey('ai-voice-send-btn')),
              matching: find.byType(ZxH5SvgIcon),
            ),
          )
          .asset,
      'assets/h5/icons/ic/mic.svg',
    );

    await tester.tap(find.byKey(const ValueKey('ai-input')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('ai-input-box-expanded')), findsOneWidget);
    final input = tester.getRect(find.byKey(const ValueKey('ai-input')));
    final plus = tester.getRect(find.byKey(const ValueKey('ai-attach-btn')));
    final send =
        tester.getRect(find.byKey(const ValueKey('ai-voice-send-btn')));
    expect(plus.top, greaterThan(input.bottom - 0.5));
    expect(send.top, moreOrLessEquals(plus.top, epsilon: 0.05));
    expect(input.width, moreOrLessEquals(354.6, epsilon: 0.2));

    final animated = tester.widget<AnimatedContainer>(
      find.byKey(const ValueKey('ai-input-size')),
    );
    expect(animated.duration, const Duration(milliseconds: 180));
    final startHeight =
        tester.getSize(find.byKey(const ValueKey('ai-input-size'))).height;
    await tester.enterText(
      find.byKey(const ValueKey('ai-input')),
      '第一行\n第二行\n第三行',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final midHeight =
        tester.getSize(find.byKey(const ValueKey('ai-input-size'))).height;
    await tester.pump(const Duration(milliseconds: 120));
    final threeLineHeight =
        tester.getSize(find.byKey(const ValueKey('ai-input-size'))).height;
    expect(midHeight, greaterThan(startHeight));
    expect(midHeight, lessThan(threeLineHeight));
    expect(threeLineHeight, 62);

    await tester.enterText(
      find.byKey(const ValueKey('ai-input')),
      '1\n2\n3\n4\n5\n6\n7\n8',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(
      tester.getSize(find.byKey(const ValueKey('ai-input-size'))).height,
      125,
    );
    expect(
      tester
          .widget<ZxH5SvgIcon>(
            find.descendant(
              of: find.byKey(const ValueKey('ai-voice-send-btn')),
              matching: find.byType(ZxH5SvgIcon),
            ),
          )
          .asset,
      'assets/h5/icons/ic/send.svg',
    );

    await tester.enterText(find.byKey(const ValueKey('ai-input')), '');
    await tester.pump();
    await tester.tapAt(const Offset(195, 260));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(
        find.byKey(const ValueKey('ai-input-box-collapsed')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('ai-input-size'))).height,
      21,
    );

    await tester.tap(find.byKey(const ValueKey('ai-attach-btn')));
    await tester.pump();
    expect(find.byKey(const ValueKey('ai-attach-menu')), findsOneWidget);
    final follower = tester.widget<CompositedTransformFollower>(
      find.ancestor(
        of: find.byKey(const ValueKey('ai-attach-menu')),
        matching: find.byType(CompositedTransformFollower),
      ),
    );
    expect(follower.targetAnchor, Alignment.topLeft);
    expect(follower.followerAnchor, Alignment.bottomLeft);
    expect(follower.offset, const Offset(0, -6.24));
    await tester.tapAt(const Offset(195, 260));
    await tester.pump();
    expect(find.byKey(const ValueKey('ai-attach-menu')), findsNothing);
  });

  testWidgets('语音识别填充输入，AI 回复可触发系统语音播报', (tester) async {
    final sender = _AiSender();
    final capabilities = _FakeCapabilities();
    capabilities.addResult('voice.recognize', <String, dynamic>{
      'available': true,
      'text': '今天卖了多少',
    });
    capabilities.addResult('voice.speak', <String, dynamic>{
      'available': true,
      'started': true,
    });
    await _pumpPage(
      tester,
      sender: sender,
      capabilities: capabilities,
    );

    await tester.tap(find.byKey(const ValueKey('ai-voice-send-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('今天卖了多少'), findsOneWidget);
    expect(capabilities.calls, contains('voice.recognize'));

    await tester.tap(find.byKey(const ValueKey('ai-voice-send-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.text('这是真实接口返回的经营建议'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai-speak-2')));
    await tester.pump();
    expect(capabilities.calls, contains('voice.speak'));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('客服模式显示对应标题、欢迎语和快捷问题', (tester) async {
    final sender = _AiSender();
    await _pumpPage(tester, sender: sender, serviceMode: true);
    expect(find.text('AI·客服助手', findRichText: true), findsOneWidget);
    expect(find.textContaining('智享全链 AI 客服'), findsOneWidget);
    expect(find.text('如何快速开单？'), findsOneWidget);
    expect(find.text('打印设置在哪里？'), findsOneWidget);
    expect(find.text('描述你遇到的问题...'), findsOneWidget);
  });

  testWidgets('入场淡入、按压缩放与抽屉滑入动效对齐 H5', (tester) async {
    final sender = _AiSender();
    await _pumpPage(tester, sender: sender);
    final gestures = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('ai-menu-btn'))),
    );
    await tester.pump(const Duration(milliseconds: 130));
    final scale = tester
        .widget<AnimatedScale>(
          find
              .descendant(
                of: find.byKey(const ValueKey('ai-menu-btn')),
                matching: find.byType(AnimatedScale),
              )
              .first,
        )
        .scale;
    expect(scale, 0.88);
    await gestures.cancel();
    await tester.pump(const Duration(milliseconds: 130));

    await tester.tap(find.byKey(const ValueKey('ai-menu-btn')));
    await tester.pump();
    final early =
        tester.getRect(find.byKey(const ValueKey('ai-conversation-panel')));
    expect(early.left, lessThan(0));
    await tester.pump(const Duration(milliseconds: 300));
    final settled =
        tester.getRect(find.byKey(const ValueKey('ai-conversation-panel')));
    expect(settled.left, moreOrLessEquals(0, epsilon: 0.1));
  });

  testWidgets('AI 页 390×844 视觉基线', (tester) async {
    final sender = _AiSender();
    await _pumpPage(tester, sender: sender);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(ZxAiPage),
      matchesGoldenFile('goldens/ai-page.png'),
    );
  });
}
