import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../api/zx_ai_api.dart';
import '../api/zx_api_client.dart';
import '../api/zx_auth_service.dart';
import '../foundation/platform_ports.dart';
import '../hybrid/hybrid_ports.dart';
import '../hybrid/platform_capabilities.dart';
import '../sync/sync_service.dart';
import 'zx_form_primitives.dart';
import 'zx_h5_svg_icon.dart';
import 'zx_page_header.dart';
import 'zx_theme.dart';

/// 原生 AI 实时对话页：对齐 H5 1.0.6 `pages/ai-chat/ai-chat.vue`。
///
/// 页面只展示业务对话与工具确认结果，不显示在线/离线、本地/云端或同步状态。
/// 会话记录通过统一键值端口保存在当前设备；请求始终走原生 [ZxAiClient]。
class ZxAiPage extends StatefulWidget {
  final void Function(String path) onNavigate;
  final ZxAiClient? api;
  final ZxAuthService? authService;
  final VoidCallback? onSessionExpired;
  final KeyValueStorePort? conversationStore;
  final ZxPlatformCapabilityPort? capabilities;
  final ClockPort? clock;
  final bool serviceMode;
  final bool active;
  final int Function()? idSeed;

  const ZxAiPage({
    Key? key,
    required this.onNavigate,
    this.api,
    this.authService,
    this.onSessionExpired,
    this.conversationStore,
    this.capabilities,
    this.clock,
    this.serviceMode = false,
    this.active = true,
    this.idSeed,
  }) : super(key: key);

  @override
  State<ZxAiPage> createState() => _ZxAiPageState();
}

class _ZxAiPageState extends State<ZxAiPage> {
  static const double _inputLineHeight = 20.8;
  static const int _inputMaxLines = 6;

  late final ZxAiClient _ai = widget.api ??
      ZxAiClient(sessionStore: ZxSyncBootstrap.runtime.sessionStore);
  late final ZxAuthService _auth = widget.authService ?? ZxSyncBootstrap.auth;
  late final KeyValueStorePort _store =
      widget.conversationStore ?? ZxSyncBootstrap.defaultKv;
  late final ZxPlatformCapabilityPort _capabilities =
      widget.capabilities ?? zxPlatformCapabilities;
  late final ClockPort _clock = widget.clock ?? const SystemClockPort();
  late final TextEditingController _input = TextEditingController();
  late final FocusNode _inputFocus = FocusNode();
  final ScrollController _scroll = ScrollController();
  final LayerLink _inputBoxLink = LayerLink();
  final GlobalKey _inputFieldAnchor = GlobalKey(debugLabel: 'ai-input-anchor');

  final List<_AiMessage> _messages = <_AiMessage>[];
  final List<_AiConversation> _conversations = <_AiConversation>[];
  final List<ZxAiModelOption> _models = <ZxAiModelOption>[];

  int _messageSeq = 0;
  int _conversationSeq = 0;
  int? _activeConversationId;
  String _serverConversationId = '';
  String _selectedModel = '';
  String _attachmentImage = '';
  bool _sending = false;
  bool _inputFocused = false;
  bool _showAttachMenu = false;
  bool _showConversationPanel = false;
  bool _voiceMode = false;
  bool _recording = false;
  bool _stoppedByUser = false;
  bool _persistWarned = false;
  bool _serviceMode = false;
  bool _pinToLatest = true;
  bool _pinScrollScheduled = false;
  int _recordingSeconds = 0;
  Timer? _recordingTimer;
  ZxApiCancelToken? _activeCancel;

  @override
  void initState() {
    super.initState();
    _serviceMode = widget.serviceMode;
    _inputFocus.addListener(_onFocusChanged);
    _input.addListener(_onInputChanged);
    unawaited(_loadConversations());
    unawaited(_fetchModels());
  }

  @override
  void didUpdateWidget(covariant ZxAiPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.serviceMode != widget.serviceMode) {
      setState(() => _serviceMode = widget.serviceMode);
    }
    if (!oldWidget.active && widget.active) {
      _scrollToBottom(immediate: true);
    }
  }

  @override
  void dispose() {
    _activeCancel?.cancel();
    _recordingTimer?.cancel();
    _inputFocus.removeListener(_onFocusChanged);
    _input.removeListener(_onInputChanged);
    _inputFocus.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _isInputExpanded => _inputFocused || _input.text.trim().isNotEmpty;

  String get _welcomeText => _serviceMode
      ? '你好！我是智享全链 AI 客服，可以帮你处理开单、打印、库存、账号和功能使用问题。请直接描述遇到的情况。'
      : '你好！我是你的 AI 经营助手 ✨ 你可以问我任何经营相关的问题，比如库存分析、销售预测、利润优化等。';

  String get _placeholder => _serviceMode ? '描述你遇到的问题...' : '输入你的问题...';

  List<String> get _welcomeTips => _serviceMode
      ? const <String>[
          '如何快速开单？',
          '打印设置在哪里？',
          '库存怎么盘点？',
          '怎么联系人工客服？',
        ]
      : const <String>[
          '今日经营分析',
          '库存异常诊断',
          '利润优化建议',
          '快速开单',
        ];

  int _nextId() {
    final override = widget.idSeed?.call();
    if (override != null) {
      if (override > _messageSeq) _messageSeq = override;
      return override;
    }
    _messageSeq += 1;
    return _messageSeq;
  }

  void _onFocusChanged() {
    if (!mounted || _inputFocused == _inputFocus.hasFocus) return;
    setState(() => _inputFocused = _inputFocus.hasFocus);
  }

  void _onInputChanged() {
    if (!mounted) return;
    setState(() {});
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null) {
      _pinToLatest =
          notification.metrics.maxScrollExtent - notification.metrics.pixels <=
              24;
    }
    return false;
  }

  bool _onScrollMetricsChanged(ScrollMetricsNotification notification) {
    if (_pinToLatest && notification.metrics.axis == Axis.vertical) {
      _schedulePinToLatest();
    }
    return false;
  }

  void _schedulePinToLatest() {
    if (_pinScrollScheduled) return;
    _pinScrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pinScrollScheduled = false;
      if (!mounted || !_scroll.hasClients || !_pinToLatest) return;
      final target = _scroll.position.maxScrollExtent;
      if ((_scroll.position.pixels - target).abs() > 0.5) {
        _scroll.jumpTo(target);
      }
    });
  }

  Future<void> _loadConversations() async {
    List<_AiConversation> saved = const <_AiConversation>[];
    try {
      final raw = await _store.read('ai_conversations');
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          saved = decoded
              .whereType<Map>()
              .map(
                  (e) => _AiConversation.fromJson(Map<String, dynamic>.from(e)))
              .where((e) => e.id > 0)
              .toList(growable: false);
        }
      }
    } catch (_) {
      _toast('会话读取失败，本次按新会话开始');
    }
    if (!mounted) return;
    if (saved.isNotEmpty) {
      final ordered = <_AiConversation>[...saved]
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      final active = ordered.first;
      setState(() {
        _conversations
          ..clear()
          ..addAll(ordered);
        _conversationSeq = ordered.fold<int>(
          0,
          (max, c) => c.id > max ? c.id : max,
        );
        _activeConversationId = active.id;
        _messages
          ..clear()
          ..addAll(active.messages.map((m) => m.copy()));
        _serverConversationId = active.serverConversationId;
        _messageSeq = _messages.fold<int>(
          0,
          (max, m) => m.id > max ? m.id : max,
        );
      });
      _scrollToBottom(immediate: true);
      return;
    }
    final fresh = _createConversation();
    setState(() {
      _conversations
        ..clear()
        ..add(fresh);
      _activeConversationId = fresh.id;
      _messages.clear();
      _serverConversationId = '';
    });
  }

  Future<void> _fetchModels() async {
    try {
      final result = await _ai.fetchModels();
      if (!mounted) return;
      setState(() {
        _models
          ..clear()
          ..addAll(result.models);
        _selectedModel = result.defaultModel;
      });
    } catch (_) {
      // H5 同样不阻断对话：模型列表不可用时发送请求不带 model，由服务端使用默认模型。
      if (!mounted) return;
      setState(() {
        _models.clear();
        _selectedModel = '';
      });
    }
  }

  _AiConversation _createConversation() {
    _conversationSeq += 1;
    return _AiConversation(
      id: _conversationSeq,
      title: '新对话',
      messages: const <_AiMessage>[],
      serverConversationId: '',
      updatedAt: _clock.now().millisecondsSinceEpoch,
    );
  }

  void _snapshotActiveConversation() {
    final index =
        _conversations.indexWhere((c) => c.id == _activeConversationId);
    if (index < 0) return;
    final current = _conversations[index];
    current.messages = _messages.map((m) => m.copy()).toList(growable: false);
    current.serverConversationId = _serverConversationId;
    final firstUser =
        _messages.where((m) => m.isUser).cast<_AiMessage?>().firstWhere(
              (m) => m != null,
              orElse: () => null,
            );
    if (firstUser != null) {
      final source = firstUser.content;
      current.title = source.length > 20 ? source.substring(0, 20) : source;
    }
    current.updatedAt = _clock.now().millisecondsSinceEpoch;
  }

  void _persistConversations() {
    _snapshotActiveConversation();
    final ordered = <_AiConversation>[..._conversations]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final trimmed = ordered.take(50).map((c) {
      return c.copyWith(
        messages: c.messages.length > 100
            ? c.messages.sublist(c.messages.length - 100)
            : c.messages,
      );
    }).toList(growable: false);
    unawaited(_writeConversations(trimmed));
  }

  Future<void> _writeConversations(List<_AiConversation> rows) async {
    try {
      await _store.write(
        'ai_conversations',
        jsonEncode(rows.map((e) => e.toJson()).toList(growable: false)),
      );
    } catch (_) {
      if (_persistWarned) return;
      _persistWarned = true;
      if (mounted) _toast('会话保存失败，历史记录可能无法保留');
    }
  }

  void _openConversationPanel() {
    _persistConversations();
    setState(() => _showConversationPanel = true);
  }

  void _closeConversationPanel() {
    if (!_showConversationPanel) return;
    setState(() => _showConversationPanel = false);
  }

  void _switchConversation(int id) {
    if (id == _activeConversationId) {
      _closeConversationPanel();
      return;
    }
    _persistConversations();
    final target = _conversations
        .where((c) => c.id == id)
        .cast<_AiConversation?>()
        .firstWhere(
          (c) => c != null,
          orElse: () => null,
        );
    if (target != null) {
      setState(() {
        _activeConversationId = target.id;
        _messages
          ..clear()
          ..addAll(target.messages.map((m) => m.copy()));
        _serverConversationId = target.serverConversationId;
        _showConversationPanel = false;
      });
      _scrollToBottom(immediate: true);
    }
  }

  void _newConversation() {
    _persistConversations();
    final fresh = _createConversation();
    setState(() {
      _conversations.insert(0, fresh);
      _activeConversationId = fresh.id;
      _messages.clear();
      _serverConversationId = '';
      _input.clear();
      _showConversationPanel = false;
    });
  }

  void _quickSend(String text) {
    _input.text = text;
    _input.selection = TextSelection.collapsed(offset: _input.text.length);
    unawaited(_sendMessage());
  }

  void _toggleAttachMenu() {
    if (_sending) return;
    setState(() => _showAttachMenu = !_showAttachMenu);
  }

  void _closeAttachMenu() {
    if (!_showAttachMenu) return;
    setState(() => _showAttachMenu = false);
  }

  void _handlePageTap() {
    _closeAttachMenu();
    if (_inputFocus.hasFocus) _inputFocus.unfocus();
  }

  Future<void> _pickAttachment(String source) async {
    _closeAttachMenu();
    if (_sending) return;
    final isCamera = source == 'camera';
    final capability = isCamera ? 'camera.capture' : 'filePicker.pick';
    final args = isCamera
        ? <String, dynamic>{'format': 'jpeg'}
        : <String, dynamic>{
            'accept': source == 'file' ? '*/*' : 'image/*',
          };
    final result = await _capabilities.invoke(capability, args);
    if (!mounted) return;
    if (result['available'] != true) {
      final code = result['code']?.toString() ?? '';
      if (code == 'CANCELLED') return;
      final message = result['message']?.toString().trim() ?? '';
      _toast(message.isNotEmpty ? message : '无法获取图片');
      return;
    }
    final path = result['path']?.toString().trim() ?? '';
    if (path.isEmpty) {
      _toast('未获取到图片文件');
      return;
    }
    final name = result['name']?.toString() ?? path;
    final mime = result['mime']?.toString() ?? _mimeFromPath(name);
    if (source == 'file' &&
        !mime.toLowerCase().startsWith('image/') &&
        !RegExp(r'\.(png|jpe?g|gif|webp|bmp)$', caseSensitive: false)
            .hasMatch(name)) {
      _toast('AI 对话暂仅支持图片附件');
      return;
    }
    try {
      final dataUrl = await _fileToDataUrl(path, mime);
      if (!mounted) return;
      setState(() {
        _attachmentImage = dataUrl;
      });
      _toast('已添加图片');
    } catch (_) {
      if (!mounted) return;
      _toast(source == 'file' ? '文件读取失败' : '图片读取失败');
    }
  }

  String _mimeFromPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.gif')) return 'image/gif';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.bmp')) return 'image/bmp';
    return 'image/jpeg';
  }

  Future<String> _fileToDataUrl(String path, String mime) async {
    final file = File(path);
    final bytes = file.readAsBytesSync();
    if (bytes.isEmpty) throw const FormatException('empty image');
    final safeMime = mime.startsWith('image/') ? mime : _mimeFromPath(path);
    return 'data:$safeMime;base64,${base64Encode(bytes)}';
  }

  void _removeAttachment() {
    setState(() {
      _attachmentImage = '';
    });
  }

  Future<void> _voiceOrSend() async {
    if (_input.text.trim().isNotEmpty) {
      await _sendMessage();
      return;
    }
    if (_sending || _recording) return;
    setState(() {
      _recording = true;
      _recordingSeconds = 0;
    });
    _recordingTimer?.cancel();
    _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_recording) return;
      setState(() => _recordingSeconds += 1);
    });
    final result = await _capabilities.invoke(
      'voice.recognize',
      <String, dynamic>{'locale': 'zh-CN'},
    );
    if (!mounted) return;
    _recordingTimer?.cancel();
    _recordingTimer = null;
    setState(() => _recording = false);
    if (result['available'] != true) {
      final code = result['code']?.toString() ?? '';
      if (code == 'CANCELLED') return;
      final message = result['message']?.toString().trim() ?? '';
      _toast(message.isNotEmpty ? message : '当前设备暂不支持语音输入');
      return;
    }
    final text = result['text']?.toString().trim() ?? '';
    if (text.isEmpty) {
      _toast('未识别到语音，请重试');
      return;
    }
    _input.text = text;
    _input.selection = TextSelection.collapsed(offset: text.length);
    _inputFocus.requestFocus();
    _toast('已识别语音', success: true);
  }

  Future<void> _speak(String raw) async {
    final clean =
        raw.replaceAll(RegExp(r'\[CHART\][\s\S]*?\[/CHART\]'), '').trim();
    if (clean.isEmpty) return;
    final result = await _capabilities.invoke(
      'voice.speak',
      <String, dynamic>{
        'text': clean.length > 500 ? clean.substring(0, 500) : clean,
        'locale': 'zh-CN',
      },
    );
    if (!mounted) return;
    if (result['available'] != true) {
      final message = result['message']?.toString().trim() ?? '';
      _toast(message.isNotEmpty ? message : '当前设备暂不支持语音播报');
    }
  }

  void _stopGeneration() {
    final token = _activeCancel;
    if (token == null) return;
    _stoppedByUser = true;
    token.cancel();
  }

  Future<void> _retry(_AiMessage message) async {
    if (_sending) return;
    final index = _messages.indexWhere((m) => identical(m, message));
    if (index < 0) return;
    String previous = '';
    for (var i = index - 1; i >= 0; i--) {
      if (_messages[i].isUser) {
        previous = _messages[i].content;
        break;
      }
    }
    if (previous.trim().isEmpty) {
      _toast('请重新输入问题后重试');
      return;
    }
    _input.text = previous;
    _input.selection = TextSelection.collapsed(offset: previous.length);
    await _sendMessage();
  }

  Future<void> _sendMessage() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    _activeCancel?.cancel();
    _stoppedByUser = false;
    final imagePayload = _attachmentImage;
    final user = _AiMessage.user(_nextId(), text);
    final ai = _AiMessage.assistant(_nextId())..streaming = true;
    final token = ZxApiCancelToken();
    setState(() {
      _input.clear();
      _attachmentImage = '';
      _messages
        ..add(user)
        ..add(ai);
      _sending = true;
      _activeCancel = token;
      _showAttachMenu = false;
    });
    _persistConversations();
    _scrollToBottom();
    try {
      final reply = await _ai.chat(
        text,
        conversationId:
            _serverConversationId.isEmpty ? null : _serverConversationId,
        model: _selectedModel.isEmpty ? null : _selectedModel,
        scope: 'mgmt',
        image: imagePayload.isEmpty ? null : imagePayload,
        cancelToken: token,
      );
      if (!mounted) return;
      setState(() {
        if (reply.conversationId != null) {
          _serverConversationId = reply.conversationId!;
        }
        final body = reply.text.isNotEmpty
            ? reply.text
            : (reply.toolMessages.isNotEmpty
                ? reply.toolMessages.join('\n')
                : '已完成，请查看操作结果。');
        ai.content = body;
        ai.toolMessages = List<String>.from(reply.toolMessages);
        ai.toolMessage = reply.toolMessage;
        ai.toolSuccess = reply.toolSuccess;
        ai.preview = reply.preview;
        ai.confirmationId = reply.confirmationId ?? '';
      });
      if (_voiceMode && ai.content.trim().isNotEmpty) {
        unawaited(_speak(ai.content));
      }
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isCancelled) {
        if (ai.content.trim().isEmpty) ai.content = '已停止生成';
      } else if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        widget.onSessionExpired?.call();
        return;
      } else {
        if (ai.content.trim().isEmpty) ai.content = '抱歉，请求出错了';
        ai.toolMessage = e.userMessage;
        ai.toolSuccess = false;
      }
    } catch (_) {
      if (!mounted) return;
      if (ai.content.trim().isEmpty) ai.content = '抱歉，请求出错了';
      ai.toolMessage = '请求失败，请稍后重试';
      ai.toolSuccess = false;
    } finally {
      if (mounted) {
        setState(() {
          if (_stoppedByUser && ai.content.trim().isEmpty) {
            ai.content = '已停止生成';
          }
          ai.streaming = false;
          ai.currentTool = '';
          _sending = false;
          _activeCancel = null;
        });
        _stoppedByUser = false;
        _persistConversations();
        _scrollToBottom();
      }
    }
  }

  Future<void> _confirm(_AiMessage message, {required bool confirm}) async {
    final id = message.confirmationId;
    if (id.isEmpty || message.pending) return;
    setState(() => message.pending = true);
    try {
      final result = await _ai.confirm(id, confirm: confirm);
      if (!mounted) return;
      setState(() {
        message.pending = false;
        message.preview = null;
        message.confirmationId = '';
        message.toolMessage = confirm
            ? result.message
            : (result.message.isEmpty ? '已取消该操作' : result.message);
        message.toolSuccess = confirm && result.success;
      });
      if (confirm) {
        _toast('操作已执行', success: true);
      }
      _persistConversations();
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        widget.onSessionExpired?.call();
        return;
      }
      setState(() {
        message.pending = false;
        message.toolMessage = e.userMessage;
        message.toolSuccess = false;
      });
      _toast(e.userMessage);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        message.pending = false;
        message.toolMessage = confirm ? '操作执行失败' : '取消失败';
        message.toolSuccess = false;
      });
      _toast(confirm ? '操作执行失败' : '取消失败');
    }
  }

  void _closeAi() {
    _persistConversations();
    final navigator = Navigator.maybeOf(context);
    if (navigator != null && navigator.canPop()) {
      navigator.pop();
      return;
    }
    widget.onNavigate('/pages/home/home');
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity > 350) {
      if (!_showConversationPanel) _openConversationPanel();
    } else if (velocity < -350 && _showConversationPanel) {
      _closeConversationPanel();
    }
  }

  void _scrollToBottom({bool immediate = false}) {
    _pinToLatest = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final target = _scroll.position.maxScrollExtent;
      if (immediate) {
        _scroll.jumpTo(target);
      } else {
        unawaited(
          _scroll
              .animateTo(
            target,
            duration: ZxThemeCenter.tokens.motion.scroll,
            curve: ZxThemeCenter.tokens.motion.easeOut,
          )
              .then((_) {
            if (!mounted || !_scroll.hasClients || !_pinToLatest) return;
            // 回复内容/输入栏高度可能在动画期间继续变化，动画结束后再校正一次，
            // 防止停在动画开始时的旧 maxScrollExtent。
            final latest = _scroll.position.maxScrollExtent;
            if ((_scroll.position.pixels - latest).abs() > 0.5) {
              _scroll.jumpTo(latest);
            }
          }),
        );
      }
    });
  }

  void _toast(String message, {bool success = false}) {
    if (!mounted || message.trim().isEmpty) return;
    showZxToast(context, message, success: success);
  }

  @override
  Widget build(BuildContext context) {
    // Scaffold.extendBody=true 时，MediaQuery.padding.bottom 会带上悬浮底栏高度；
    // 主壳以稳定 viewPadding 计算底栏高度，因此键盘展开/收起期间该值与 body
    // 高度联动保持连续，输入栏只跟随键盘上移，不再反复弹跳。
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return _AiPageIn(
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: _onHorizontalDragEnd,
        onTap: _handlePageTap,
        child: ColoredBox(
          color: ZxTheme.of(context).pageChrome.pageBackground,
          child: SafeArea(
            top: false,
            bottom: false,
            child: Stack(
              children: <Widget>[
                Column(
                  children: <Widget>[
                    _buildTopBar(),
                    Expanded(child: _buildMessageList()),
                    Padding(
                      padding: EdgeInsets.only(bottom: bottomInset),
                      child: _buildFooter(),
                    ),
                  ],
                ),
                if (_showAttachMenu)
                  CompositedTransformFollower(
                    link: _inputBoxLink,
                    showWhenUnlinked: false,
                    targetAnchor: Alignment.topLeft,
                    followerAnchor: Alignment.bottomLeft,
                    offset: const Offset(0, -6.24),
                    child: _buildAttachMenu(),
                  ),
                if (_showConversationPanel)
                  _AiConversationDrawer(
                    conversations: _conversations,
                    activeId: _activeConversationId,
                    onClose: _closeConversationPanel,
                    onNew: _newConversation,
                    onSelect: _switchConversation,
                    formatTime: _formatConversationTime,
                    preview: _conversationPreview,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final theme = ZxTheme.of(context);
    return ZxPageHeader(
      key: const ValueKey('ai-top-bar'),
      showBack: false,
      leading: ZxHeaderIconButton(
        key: const ValueKey('ai-menu-btn'),
        size: 33.28,
        pressedScale: theme.motion.pressNav,
        onTap: _openConversationPanel,
        icon: const Text(
          '☰',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: ZxColors.textPrimary,
            height: 1,
          ),
        ),
      ),
      titleWidget: RichText(
        key: const ValueKey('ai-title'),
        textAlign: TextAlign.center,
        text: TextSpan(
          style: theme.typography.headerTitle,
          children: <InlineSpan>[
            const TextSpan(text: 'AI'),
            const TextSpan(
              text: '·',
              style: TextStyle(
                color: ZxColors.primary,
                fontWeight: FontWeight.w800,
                letterSpacing: 0,
              ),
            ),
            TextSpan(text: _serviceMode ? '客服助手' : '实时对话'),
          ],
        ),
      ),
      trailing: ZxHeaderIconButton(
        key: const ValueKey('ai-close-btn'),
        size: 33.28,
        pressedScale: theme.motion.pressNav,
        onTap: _closeAi,
        icon: Container(
          width: 33.28,
          height: 33.28,
          decoration: const BoxDecoration(
            color: Color(0x0F000000),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: const Text(
            '✕',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: ZxColors.gray600,
              height: 1,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMessageList() {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: _handlePageTap,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: _onScrollMetricsChanged,
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScrollNotification,
          child: ListView(
            key: const ValueKey('ai-chat-list'),
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(12.48, 18.72, 12.48, 18.72),
            children: <Widget>[
              if (_messages.isEmpty) _buildWelcome(),
              for (final message in _messages)
                KeyedSubtree(
                  key: ValueKey('ai-message-${message.id}'),
                  child: _messageRow(message),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWelcome() {
    final card = ZxTheme.of(context).card;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14.56),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const _AiAvatar(key: ValueKey('ai-welcome-avatar')),
          const SizedBox(width: 8.32),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  key: const ValueKey('ai-welcome-bubble'),
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16.64,
                    vertical: 12.48,
                  ),
                  decoration: BoxDecoration(
                    color: card.background,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(18.72),
                      topRight: Radius.circular(18.72),
                      bottomRight: Radius.circular(18.72),
                      bottomLeft: Radius.circular(6.24),
                    ),
                    border: Border.all(
                      color: const Color(0x08000000),
                      width: 0.52,
                    ),
                    boxShadow: card.compactShadow,
                  ),
                  child: Text(
                    _welcomeText,
                    style: const TextStyle(
                      fontSize: 15.6,
                      height: 1.75,
                      letterSpacing: -0.104,
                      color: Color(0xFF334155),
                    ),
                  ),
                ),
                const SizedBox(height: 8.32),
                Wrap(
                  spacing: 8.32,
                  runSpacing: 8.32,
                  children: <Widget>[
                    for (var i = 0; i < _welcomeTips.length; i++)
                      ZxPressable(
                        key: ValueKey('ai-tip-$i'),
                        pressedScale: ZxTheme.of(context).motion.pressCard,
                        onTap:
                            _sending ? null : () => _quickSend(_welcomeTips[i]),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12.48,
                            vertical: 6.24,
                          ),
                          decoration: BoxDecoration(
                            color: card.background,
                            borderRadius: BorderRadius.circular(16.64),
                            border: Border.all(
                              color: ZxColors.gray200,
                              width: 1.04,
                            ),
                          ),
                          child: Text(
                            _welcomeTips[i],
                            style: const TextStyle(
                              fontSize: 13.52,
                              height: 1.05,
                              color: ZxColors.primary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _messageRow(_AiMessage message) {
    if (message.isUser) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14.56),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 276),
              child: Container(
                key: ValueKey('ai-user-bubble-${message.id}'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16.64,
                  vertical: 12.48,
                ),
                decoration: const BoxDecoration(
                  color: ZxColors.primary,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(18.72),
                    topRight: Radius.circular(18.72),
                    bottomLeft: Radius.circular(18.72),
                    bottomRight: Radius.circular(6.24),
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Color(0x1F2563EB),
                      blurRadius: 8.32,
                      offset: Offset(0, 2.08),
                    ),
                  ],
                ),
                child: Text(
                  message.content,
                  style: const TextStyle(
                    fontSize: 15.6,
                    height: 1.75,
                    letterSpacing: -0.104,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 14.56),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const _AiAvatar(),
          const SizedBox(width: 8.32),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  key: ValueKey('ai-ai-bubble-${message.id}'),
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16.64,
                    vertical: 12.48,
                  ),
                  decoration: BoxDecoration(
                    color: ZxTheme.of(context).card.background,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(18.72),
                      topRight: Radius.circular(18.72),
                      bottomRight: Radius.circular(18.72),
                      bottomLeft: Radius.circular(6.24),
                    ),
                    border: Border.all(
                      color: const Color(0x08000000),
                      width: 0.52,
                    ),
                    boxShadow: ZxTheme.of(context).card.compactShadow,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (message.content.isNotEmpty || !message.streaming)
                        Text(
                          message.content,
                          style: const TextStyle(
                            fontSize: 15.6,
                            height: 1.75,
                            letterSpacing: -0.104,
                            color: Color(0xFF334155),
                          ),
                        ),
                      if (message.streaming && message.content.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 4.16, bottom: 2.08),
                          child: _AiTypingDots(),
                        ),
                      if (message.streaming)
                        Padding(
                          padding: const EdgeInsets.only(top: 6.24),
                          child: ZxPressable(
                            key: ValueKey('ai-stop-${message.id}'),
                            pressedScale:
                                ZxTheme.of(context).motion.pressButton,
                            onTap: _stopGeneration,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8.32,
                                vertical: 3.12,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0x0F000000),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Text(
                                '■ 停止生成',
                                style: TextStyle(
                                  fontSize: 13.52,
                                  color: ZxColors.gray600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (!message.streaming &&
                          message.content.isNotEmpty &&
                          message.preview == null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6.24),
                          child: ZxPressable(
                            key: ValueKey('ai-speak-${message.id}'),
                            pressedScale:
                                ZxTheme.of(context).motion.pressButton,
                            onTap: () => unawaited(_speak(message.content)),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8.32,
                                vertical: 3.12,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0x142563EB),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Text(
                                '🔊 播报',
                                style: TextStyle(
                                  fontSize: 13.52,
                                  color: ZxColors.primary,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (!message.streaming &&
                    message.toolSuccess == false &&
                    (message.toolMessage ?? '').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3.64),
                    child: ZxPressable(
                      key: ValueKey('ai-retry-${message.id}'),
                      pressedScale: ZxTheme.of(context).motion.pressButton,
                      onTap: _sending ? null : () => unawaited(_retry(message)),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12.48,
                          vertical: 4.16,
                        ),
                        decoration: BoxDecoration(
                          color: ZxTheme.of(context).surface.controlBackground,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: const Color(0x4D000000),
                            width: 0.52,
                          ),
                        ),
                        child: const Text(
                          '重试',
                          style: TextStyle(
                            fontSize: 13.52,
                            fontWeight: FontWeight.w600,
                            color: ZxColors.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (message.currentTool.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 7.28),
                    child: Container(
                      key: ValueKey('ai-tool-tag-${message.id}'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10.4,
                        vertical: 6.24,
                      ),
                      decoration: BoxDecoration(
                        color: ZxTheme.of(context).surface.fieldBackground,
                        borderRadius: BorderRadius.circular(6.24),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const _AiSpinner(size: 10.4),
                          const SizedBox(width: 5.2),
                          Text(
                            '正在调用工具：${message.currentTool}',
                            style: const TextStyle(
                              fontSize: 13.52,
                              color: Color(0xFF475569),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if ((message.toolMessage ?? '').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 7.28),
                    child: Container(
                      key: ValueKey('ai-tool-result-${message.id}'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10.4,
                        vertical: 6.24,
                      ),
                      decoration: BoxDecoration(
                        color: message.toolSuccess == true
                            ? const Color(0xFFECFDF5)
                            : const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(6.24),
                      ),
                      child: Text(
                        message.toolMessage!,
                        style: TextStyle(
                          fontSize: 13.52,
                          color: message.toolSuccess == true
                              ? const Color(0xFF059669)
                              : const Color(0xFFDC2626),
                        ),
                      ),
                    ),
                  ),
                if (message.preview != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8.32),
                    child: _buildPreviewCard(message),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewCard(_AiMessage message) {
    final card = ZxTheme.of(context).card;
    final preview = message.preview!;
    final details = preview.details;
    return Container(
      key: const ValueKey('ai-preview-card'),
      width: double.infinity,
      padding: const EdgeInsets.all(12.48),
      decoration: BoxDecoration(
        color: card.background,
        borderRadius: BorderRadius.circular(10.4),
        border: Border.all(color: ZxColors.gray200, width: 1.04),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6.24,
                  vertical: 2.08,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(4.16),
                ),
                child: const Text(
                  '待确认',
                  style: TextStyle(
                    fontSize: 11.44,
                    color: Color(0xFFD97706),
                  ),
                ),
              ),
              const SizedBox(width: 6.24),
              Expanded(
                child: Text(
                  preview.operation,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF334155),
                  ),
                ),
              ),
            ],
          ),
          if (preview.summary.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8.32),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: 10.4,
                vertical: 8.32,
              ),
              decoration: BoxDecoration(
                color: ZxTheme.of(context).surface.fieldBackground,
                borderRadius: BorderRadius.circular(6.24),
              ),
              child: Text(
                preview.summary,
                style: const TextStyle(
                  fontSize: 13.52,
                  height: 1.5,
                  color: ZxColors.gray600,
                ),
              ),
            ),
          ],
          if (details.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8.32),
            for (final entry in details.entries)
              if (entry.value is List)
                _buildDetailList(entry.key, entry.value as List)
              else
                _buildDetailRow(entry.key, entry.value),
          ],
          const SizedBox(height: 10.4),
          Row(
            children: <Widget>[
              Expanded(
                child: ZxPressable(
                  key: const ValueKey('ai-preview-cancel'),
                  pressedScale: ZxTheme.of(context).motion.pressButton,
                  enabled: !message.pending,
                  onTap: message.pending
                      ? null
                      : () => unawaited(_confirm(message, confirm: false)),
                  child: Container(
                    height: 37.44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: ZxTheme.of(context).surface.fieldBackground,
                      borderRadius: BorderRadius.circular(8.32),
                    ),
                    child: const Text(
                      '取消',
                      style: TextStyle(
                        fontSize: 15.6,
                        color: ZxColors.gray600,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8.32),
              Expanded(
                child: ZxPressable(
                  key: const ValueKey('ai-preview-confirm'),
                  pressedScale: ZxTheme.of(context).motion.pressButton,
                  enabled: !message.pending,
                  onTap: message.pending
                      ? null
                      : () => unawaited(_confirm(message, confirm: true)),
                  child: Opacity(
                    opacity: message.pending ? 0.6 : 1,
                    child: Container(
                      height: 37.44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: <Color>[ZxColors.primary, ZxColors.primary],
                        ),
                        borderRadius: BorderRadius.circular(8.32),
                      ),
                      child: Text(
                        message.pending ? '处理中…' : '确认执行',
                        style: const TextStyle(
                          fontSize: 15.6,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(String key, Object? value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5.2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 12.48),
            child: Text(
              _formatDetailKey(key),
              style: const TextStyle(
                fontSize: 13.52,
                color: ZxColors.gray400,
              ),
            ),
          ),
          Expanded(
            child: Text(
              _formatDetailValue(value),
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 13.52,
                color: ZxColors.gray900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailList(String key, List<dynamic> items) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6.24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            _formatDetailKey(key),
            style: const TextStyle(
              fontSize: 13.52,
              color: ZxColors.gray400,
            ),
          ),
          const SizedBox(height: 4.16),
          for (final item in items)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 4.16),
              padding: const EdgeInsets.symmetric(
                horizontal: 8.32,
                vertical: 5.2,
              ),
              decoration: BoxDecoration(
                color: ZxColors.gray50,
                borderRadius: BorderRadius.circular(5.2),
              ),
              child: Text(
                _formatDetailItem(item),
                style: const TextStyle(
                  fontSize: 13.52,
                  height: 1.5,
                  color: ZxColors.gray600,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    final hasText = _input.text.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8.32, 0, 8.32, 8.32),
      child: Container(
        key: const ValueKey('ai-footer'),
        padding: const EdgeInsets.symmetric(
          horizontal: 9.36,
          vertical: 8.32,
        ),
        decoration: BoxDecoration(
          // 实体不透明底，避免白底页面下输入栏看起来消失；不使用透明/毛玻璃。
          color: ZxTheme.of(context).surface.controlBackground,
          borderRadius: BorderRadius.circular(20.8),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x14000000),
              blurRadius: 10.4,
              offset: Offset(0, 2.08),
            ),
          ],
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20.8),
          border: Border.all(color: ZxColors.gray200, width: 0.57),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (_attachmentImage.isNotEmpty) _buildAttachmentPreview(),
            CompositedTransformTarget(
              link: _inputBoxLink,
              child: Padding(
                key: const ValueKey('ai-input-box'),
                padding: const EdgeInsets.only(top: 4.16, bottom: 3.12),
                child: _buildInputBox(hasText),
              ),
            ),
            if (_recording)
              Padding(
                padding: const EdgeInsets.only(top: 7.28, left: 4.16),
                child: Row(
                  children: <Widget>[
                    const _AiRecordingDot(),
                    const SizedBox(width: 5.2),
                    Text(
                      '录音中 ${_recordingSeconds}s，再点一次结束',
                      style: const TextStyle(
                        fontSize: 13.52,
                        color: Color(0xFFC45050),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputBox(bool hasText) {
    if (_isInputExpanded) {
      return Column(
        key: const ValueKey('ai-input-box-expanded'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _buildAnimatedTextField(),
          const SizedBox(height: 4.16),
          Row(
            children: <Widget>[
              _buildAttachButton(),
              const Spacer(),
              _buildVoiceSendButton(hasText),
            ],
          ),
        ],
      );
    }
    return Row(
      key: const ValueKey('ai-input-box-collapsed'),
      children: <Widget>[
        _buildAttachButton(),
        const SizedBox(width: 8.32),
        Expanded(child: _buildAnimatedTextField()),
        const SizedBox(width: 8.32),
        _buildVoiceSendButton(hasText),
      ],
    );
  }

  Widget _buildAnimatedTextField() {
    final motion = ZxTheme.of(context).motion;
    return LayoutBuilder(
      key: _inputFieldAnchor,
      builder: (context, constraints) {
        final width = math.max(0.0, constraints.maxWidth);
        final height = _inputHeightForWidth(width);
        return AnimatedContainer(
          key: const ValueKey('ai-input-size'),
          duration: motion.fade,
          curve: motion.easeOut,
          height: height,
          alignment: Alignment.topCenter,
          child: _buildTextField(),
        );
      },
    );
  }

  double _inputHeightForWidth(double width) {
    final raw = _input.text;
    if (raw.trim().isEmpty || width <= 0) {
      return _inputLineHeight.roundToDouble();
    }
    final painter = TextPainter(
      text: TextSpan(
        text: raw,
        style: const TextStyle(
          fontSize: 15.6,
          height: 1.3333333333,
        ),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: _inputMaxLines,
    )..layout(maxWidth: width);
    final lines = painter.computeLineMetrics().length;
    painter.dispose();
    return (math.min(_inputMaxLines, math.max(1, lines)) * _inputLineHeight)
        .roundToDouble();
  }

  Widget _buildAttachmentPreview() {
    final bytes = _decodeAttachment();
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        key: const ValueKey('ai-attachment-preview'),
        width: 87.36,
        height: 87.36,
        margin: const EdgeInsets.only(bottom: 7.28),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10.4),
          border: Border.all(color: const Color(0x0F000000), width: 0.52),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (bytes != null)
              Image.memory(bytes, fit: BoxFit.cover)
            else
              const ColoredBox(
                color: ZxColors.gray100,
                child: Center(
                  child: ZxH5SvgIcon(
                    asset: 'assets/h5/icons/ic/image.svg',
                    size: 31.2,
                  ),
                ),
              ),
            Positioned(
              right: 3.12,
              top: 3.12,
              child: ZxPressable(
                key: const ValueKey('ai-attachment-remove'),
                pressedScale: ZxTheme.of(context).motion.pressNav,
                onTap: _removeAttachment,
                child: Container(
                  width: 20.8,
                  height: 20.8,
                  decoration: const BoxDecoration(
                    color: Color(0x8C000000),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    '✕',
                    style: TextStyle(
                      fontSize: 13.52,
                      color: Colors.white,
                      height: 1,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Uint8List? _decodeAttachment() {
    final raw = _attachmentImage;
    final comma = raw.indexOf(',');
    if (comma < 0 || comma == raw.length - 1) return null;
    try {
      return base64Decode(raw.substring(comma + 1));
    } catch (_) {
      return null;
    }
  }

  Widget _buildAttachButton() {
    return ZxPressable(
      key: const ValueKey('ai-attach-btn'),
      pressedScale: ZxTheme.of(context).motion.pressNav,
      enabled: !_sending,
      onTap: _sending ? null : _toggleAttachMenu,
      child: const SizedBox(
        width: 29.12,
        height: 29.12,
        child: Center(
          child: ZxH5SvgIcon(
            asset: 'assets/h5/icons/ic/plus.svg',
            size: 15.6,
          ),
        ),
      ),
    );
  }

  Widget _buildTextField() {
    return TextField(
      key: const ValueKey('ai-input'),
      controller: _input,
      focusNode: _inputFocus,
      enabled: !_sending,
      minLines: null,
      maxLines: null,
      expands: true,
      keyboardType: TextInputType.multiline,
      maxLength: 1000,
      textInputAction: TextInputAction.send,
      onSubmitted: (_) => unawaited(_sendMessage()),
      style: const TextStyle(
        fontSize: 15.6,
        height: 1.3333333333,
        color: ZxColors.gray900,
      ),
      decoration: InputDecoration(
        isDense: true,
        filled: false,
        fillColor: Colors.transparent,
        counterText: '',
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        contentPadding: EdgeInsets.zero,
        hintText: _placeholder,
        hintStyle: const TextStyle(
          fontSize: 15.6,
          height: 1.3333333333,
          color: ZxColors.gray400,
        ),
      ),
    );
  }

  Widget _buildVoiceSendButton(bool hasText) {
    final disabled = _sending && !hasText;
    Widget button = Container(
      width: 29.12,
      height: 29.12,
      decoration: BoxDecoration(
        color: _recording
            ? const Color(0xFFC45050)
            : hasText
                ? ZxColors.primary
                : const Color(0x0F000000),
        shape: BoxShape.circle,
        boxShadow: _recording
            ? const <BoxShadow>[
                BoxShadow(
                  color: Color(0x4DF56C6C),
                  blurRadius: 12.48,
                  offset: Offset(0, 3.12),
                ),
              ]
            : hasText
                ? const <BoxShadow>[
                    BoxShadow(
                      color: Color(0x332563EB),
                      blurRadius: 12.48,
                      offset: Offset(0, 3.12),
                    ),
                  ]
                : null,
      ),
      alignment: Alignment.center,
      child: ZxH5SvgIcon(
        asset: hasText
            ? 'assets/h5/icons/ic/send.svg'
            : 'assets/h5/icons/ic/mic.svg',
        size: 15.6,
      ),
    );
    if (_recording) {
      button = _AiRecordingPulse(child: button);
    }
    return Opacity(
      opacity: disabled ? 0.5 : 1,
      child: ZxPressable(
        key: const ValueKey('ai-voice-send-btn'),
        pressedScale: ZxTheme.of(context).motion.pressIcon,
        enabled: !disabled,
        onTap: disabled ? null : () => unawaited(_voiceOrSend()),
        child: button,
      ),
    );
  }

  Widget _buildAttachMenu() {
    final card = ZxTheme.of(context).card;
    return Container(
      key: const ValueKey('ai-attach-menu'),
      padding: const EdgeInsets.all(4.16),
      decoration: BoxDecoration(
        color: card.background,
        borderRadius: BorderRadius.circular(10.4),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 0.52),
        boxShadow: ZxTheme.of(context).surface.popoverShadow,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _attachItem(
            'ai-attach-camera',
            'assets/h5/icons/ic/camera.svg',
            '拍照',
            () => unawaited(_pickAttachment('camera')),
          ),
          _attachItem(
            'ai-attach-album',
            'assets/h5/icons/ic/image-blue.svg',
            '照片',
            () => unawaited(_pickAttachment('album')),
          ),
          _attachItem(
            'ai-attach-file',
            'assets/h5/icons/ic/file.svg',
            '文件',
            () => unawaited(_pickAttachment('file')),
          ),
        ],
      ),
    );
  }

  Widget _attachItem(
    String key,
    String asset,
    String label,
    VoidCallback onTap,
  ) {
    return _AiAttachMenuButton(
      key: ValueKey(key),
      asset: asset,
      label: label,
      onTap: onTap,
    );
  }

  String _formatConversationTime(int ts) {
    if (ts <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ts);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.month}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  String _conversationPreview(_AiConversation conversation) {
    for (var i = conversation.messages.length - 1; i >= 0; i--) {
      final text = conversation.messages[i].content
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (text.isNotEmpty) {
        return text.length > 42 ? '${text.substring(0, 42)}…' : text;
      }
    }
    return '暂无消息，点击开始对话';
  }
}

class _AiConversationDrawer extends StatefulWidget {
  final List<_AiConversation> conversations;
  final int? activeId;
  final VoidCallback onClose;
  final VoidCallback onNew;
  final ValueChanged<int> onSelect;
  final String Function(int) formatTime;
  final String Function(_AiConversation) preview;

  const _AiConversationDrawer({
    required this.conversations,
    required this.activeId,
    required this.onClose,
    required this.onNew,
    required this.onSelect,
    required this.formatTime,
    required this.preview,
  });

  @override
  State<_AiConversationDrawer> createState() => _AiConversationDrawerState();
}

class _AiConversationDrawerState extends State<_AiConversationDrawer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: ZxThemeCenter.tokens.motion.panel,
  )..forward();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = ZxTheme.of(context).motion;
    final width = MediaQuery.of(context).size.width;
    final panelWidth = width * 0.78 > 322.4 ? 322.4 : width * 0.78;
    final curved = CurvedAnimation(
      parent: _ctrl,
      curve: motion.easeSpringSoft,
    );
    return Positioned.fill(
      child: GestureDetector(
        key: const ValueKey('ai-conversation-mask'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onClose,
        child: ColoredBox(
          color: const Color(0x66000000),
          child: Align(
            alignment: Alignment.centerLeft,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(-1, 0),
                end: Offset.zero,
              ).animate(curved),
              child: FadeTransition(
                opacity: Tween<double>(begin: 0.6, end: 1).animate(curved),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {},
                  child: Container(
                    key: const ValueKey('ai-conversation-panel'),
                    width: panelWidth,
                    height: double.infinity,
                    padding:
                        const EdgeInsets.fromLTRB(12.48, 45.76, 12.48, 12.48),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: <double>[0, 0.26, 1],
                        colors: <Color>[
                          Color(0xFFF3F0FF),
                          Color(0xFFF8F9FC),
                          Color(0xFFF8F9FC),
                        ],
                      ),
                      borderRadius: BorderRadius.only(
                        topRight: Radius.circular(20.8),
                        bottomRight: Radius.circular(20.8),
                      ),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: Color(0x1F000000),
                          blurRadius: 29.12,
                          offset: Offset(8.32, 0),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 2.08),
                          child: Text(
                            'AI 对话',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                              letterSpacing: -0.4,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4.16),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2.08),
                          child: Text(
                            '${widget.conversations.length} 个会话',
                            style: const TextStyle(
                              fontSize: 13.52,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12.48),
                        ZxPressable(
                          key: const ValueKey('ai-conversation-new'),
                          pressedScale: ZxTheme.of(context).motion.pressSoft,
                          onTap: widget.onNew,
                          child: Container(
                            height: 45.76,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: <Color>[
                                  ZxColors.primary,
                                  Color(0xFF6366F1),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(12.48),
                              boxShadow: const <BoxShadow>[
                                BoxShadow(
                                  color: Color(0x332563EB),
                                  blurRadius: 14.56,
                                  offset: Offset(0, 5.2),
                                ),
                              ],
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  '＋',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                                SizedBox(width: 4.16),
                                Text(
                                  '新建对话',
                                  style: TextStyle(
                                    fontSize: 15.6,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14.56),
                        if (widget.conversations.isNotEmpty)
                          const Padding(
                            padding: EdgeInsets.fromLTRB(4.16, 0, 4.16, 6.24),
                            child: Text(
                              '最近对话',
                              style: TextStyle(
                                fontSize: 13.52,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ),
                        Expanded(
                          child: ListView.builder(
                            padding: EdgeInsets.zero,
                            itemCount: widget.conversations.length,
                            itemBuilder: (context, index) {
                              final item = widget.conversations[index];
                              final active = item.id == widget.activeId;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 6.24),
                                child: ZxPressable(
                                  key: ValueKey('ai-conversation-${item.id}'),
                                  pressedScale:
                                      ZxTheme.of(context).motion.pressCard,
                                  onTap: () => widget.onSelect(item.id),
                                  child: Container(
                                    padding: const EdgeInsets.fromLTRB(
                                      8.32,
                                      10.4,
                                      10.4,
                                      10.4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: active
                                          ? const Color(0xFFF1F5FF)
                                          : ZxTheme.of(context).card.background,
                                      borderRadius:
                                          BorderRadius.circular(12.48),
                                      border: Border.all(
                                        color: active
                                            ? const Color(0x402563EB)
                                            : const Color(0xFFE9EDF3),
                                        width: 0.52,
                                      ),
                                      boxShadow: active
                                          ? null
                                          : ZxTheme.of(context)
                                              .card
                                              .compactShadow,
                                    ),
                                    child: Row(
                                      children: <Widget>[
                                        Container(
                                          width: 4.16,
                                          height: 29.12,
                                          decoration: BoxDecoration(
                                            color: active
                                                ? ZxColors.primary
                                                : const Color(0x0F000000),
                                            borderRadius:
                                                BorderRadius.circular(4.16),
                                          ),
                                        ),
                                        const SizedBox(width: 8.32),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: <Widget>[
                                              Row(
                                                children: <Widget>[
                                                  Expanded(
                                                    child: Text(
                                                      item.title.isEmpty
                                                          ? '新对话'
                                                          : item.title,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 15.6,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: active
                                                            ? ZxColors.primary
                                                            : const Color(
                                                                0xFF334155,
                                                              ),
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 6.24),
                                                  Text(
                                                    widget.formatTime(
                                                        item.updatedAt),
                                                    style: const TextStyle(
                                                      fontSize: 11.44,
                                                      color: Color(0xFF64748B),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 3.12),
                                              Text(
                                                widget.preview(item),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 13.52,
                                                  color: Color(0xFF64748B),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 8.32),
                        Container(
                          padding: const EdgeInsets.only(top: 10.4),
                          decoration: const BoxDecoration(
                            border: Border(
                              top: BorderSide(
                                color: Color(0x0F000000),
                                width: 0.52,
                              ),
                            ),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              SizedBox(
                                width: 4.16,
                                height: 4.16,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: ZxColors.success,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                              SizedBox(width: 5.2),
                              Text(
                                '会话记录仅保存在当前设备',
                                style: TextStyle(
                                  fontSize: 11.44,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AiPageIn extends StatefulWidget {
  final Widget child;

  const _AiPageIn({required this.child});

  @override
  State<_AiPageIn> createState() => _AiPageInState();
}

class _AiPageInState extends State<_AiPageIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: ZxThemeCenter.tokens.motion.enter,
  )..forward();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final opacity = Tween<double>(begin: 0.35, end: 1).animate(
      CurvedAnimation(
        parent: _ctrl,
        curve: ZxThemeCenter.tokens.motion.easeEnter,
      ),
    );
    return FadeTransition(opacity: opacity, child: widget.child);
  }
}

class _AiAvatar extends StatelessWidget {
  const _AiAvatar({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 37.44,
      height: 37.44,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12.48),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF7C3AED), ZxColors.primary],
        ),
      ),
      alignment: Alignment.center,
      child: const Text(
        'AI',
        style: TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _AiTypingDots extends StatefulWidget {
  const _AiTypingDots();

  @override
  State<_AiTypingDots> createState() => _AiTypingDotsState();
}

class _AiTypingDotsState extends State<_AiTypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: ZxThemeCenter.tokens.motion.typing,
  )..repeat();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (var i = 0; i < 3; i++) ...<Widget>[
              _dot(i),
              if (i < 2) const SizedBox(width: 4.16),
            ],
          ],
        );
      },
    );
  }

  Widget _dot(int index) {
    final phase = (_ctrl.value - index * 0.2) % 1.0;
    final wave = phase < 0.3 ? phase / 0.3 : (phase < 0.6 ? 1 : 0);
    final opacity = 0.4 + 0.6 * wave;
    return Transform.translate(
      offset: Offset(0, -4.16 * wave),
      child: Opacity(
        opacity: opacity,
        child: const SizedBox(
          width: 6.24,
          height: 6.24,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: ZxColors.gray300,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }
}

class _AiSpinner extends StatefulWidget {
  final double size;

  const _AiSpinner({required this.size});

  @override
  State<_AiSpinner> createState() => _AiSpinnerState();
}

class _AiSpinnerState extends State<_AiSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: ZxThemeCenter.tokens.motion.spinner,
  )..repeat();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ZxTheme.of(context);
    return RotationTransition(
      turns: _ctrl,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: CircularProgressIndicator(
          strokeWidth: 1.8,
          color: ZxColors.primary,
          backgroundColor: theme.surface.trackBackground,
        ),
      ),
    );
  }
}

class _AiAttachMenuButton extends StatefulWidget {
  final String asset;
  final String label;
  final VoidCallback onTap;

  const _AiAttachMenuButton({
    Key? key,
    required this.asset,
    required this.label,
    required this.onTap,
  }) : super(key: key);

  @override
  State<_AiAttachMenuButton> createState() => _AiAttachMenuButtonState();
}

class _AiAttachMenuButtonState extends State<_AiAttachMenuButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final motion = ZxTheme.of(context).motion;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _setPressed(true),
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: motion.blink,
        padding: const EdgeInsets.symmetric(horizontal: 11.44, vertical: 6.24),
        decoration: BoxDecoration(
          color: _pressed ? const Color(0xFFEFF6FF) : Colors.transparent,
          borderRadius: BorderRadius.circular(7.28),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ZxH5SvgIcon(asset: widget.asset, size: 20.8),
            const SizedBox(height: 3.12),
            Text(
              widget.label,
              style: const TextStyle(
                fontSize: 13.52,
                color: Color(0xFF334155),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AiRecordingPulse extends StatefulWidget {
  final Widget child;

  const _AiRecordingPulse({required this.child});

  @override
  State<_AiRecordingPulse> createState() => _AiRecordingPulseState();
}

class _AiRecordingPulseState extends State<_AiRecordingPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: ZxThemeCenter.tokens.motion.typing,
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = ZxTheme.of(context).motion;
    return ScaleTransition(
      scale: Tween<double>(begin: 1, end: 1.08).animate(
        CurvedAnimation(parent: _ctrl, curve: motion.easeInOut),
      ),
      child: widget.child,
    );
  }
}

class _AiRecordingDot extends StatefulWidget {
  const _AiRecordingDot();

  @override
  State<_AiRecordingDot> createState() => _AiRecordingDotState();
}

class _AiRecordingDotState extends State<_AiRecordingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.3, end: 1).animate(_ctrl),
      child: const SizedBox(
        width: 8.32,
        height: 8.32,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Color(0xFFC45050),
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

class _AiMessage {
  _AiMessage({
    required this.id,
    required this.isUser,
    this.content = '',
    this.streaming = false,
    this.currentTool = '',
    this.toolMessage,
    this.toolSuccess,
    this.preview,
    this.confirmationId = '',
    this.pending = false,
  });

  factory _AiMessage.user(int id, String content) =>
      _AiMessage(id: id, isUser: true, content: content);

  factory _AiMessage.assistant(int id) => _AiMessage(id: id, isUser: false);

  final int id;
  final bool isUser;
  String content;
  bool streaming;
  String currentTool;
  List<String> toolMessages = <String>[];
  String? toolMessage;
  bool? toolSuccess;
  ZxAiToolPreview? preview;
  String confirmationId;
  bool pending;

  _AiMessage copy() {
    return _AiMessage(
      id: id,
      isUser: isUser,
      content: content,
      streaming: false,
      currentTool: currentTool,
      toolMessage: toolMessage,
      toolSuccess: toolSuccess,
      preview: preview == null
          ? null
          : ZxAiToolPreview(
              operation: preview!.operation,
              summary: preview!.summary,
              details: Map<String, dynamic>.from(preview!.details),
            ),
      confirmationId: confirmationId,
      pending: false,
    )..toolMessages = List<String>.from(toolMessages);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'isUser': isUser,
        'content': content,
        'toolMessage': toolMessage,
        'toolSuccess': toolSuccess,
        'preview': preview == null
            ? null
            : <String, dynamic>{
                'operation': preview!.operation,
                'summary': preview!.summary,
                'details': preview!.details,
              },
        'confirmationId': confirmationId,
      };

  static _AiMessage fromJson(Map<String, dynamic> json) {
    final rawPreview = json['preview'];
    ZxAiToolPreview? preview;
    if (rawPreview is Map) {
      preview = ZxAiToolPreview(
        operation: (rawPreview['operation'] ?? '待确认操作').toString(),
        summary: (rawPreview['summary'] ?? '').toString(),
        details: rawPreview['details'] is Map
            ? Map<String, dynamic>.from(rawPreview['details'] as Map)
            : const <String, dynamic>{},
      );
    }
    return _AiMessage(
      id: int.tryParse('${json['id'] ?? ''}') ?? 0,
      isUser: json['isUser'] == true,
      content: (json['content'] ?? '').toString(),
      toolMessage: json['toolMessage']?.toString(),
      toolSuccess:
          json['toolSuccess'] is bool ? json['toolSuccess'] as bool : null,
      preview: preview,
      confirmationId: (json['confirmationId'] ?? '').toString(),
    );
  }
}

class _AiConversation {
  _AiConversation({
    required this.id,
    required this.title,
    required this.messages,
    required this.serverConversationId,
    required this.updatedAt,
  });

  final int id;
  String title;
  List<_AiMessage> messages;
  String serverConversationId;
  int updatedAt;

  _AiConversation copyWith({List<_AiMessage>? messages}) {
    return _AiConversation(
      id: id,
      title: title,
      messages: messages ?? this.messages,
      serverConversationId: serverConversationId,
      updatedAt: updatedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'messages': messages.map((m) => m.toJson()).toList(growable: false),
        'serverConversationId': serverConversationId,
        'updatedAt': updatedAt,
      };

  static _AiConversation fromJson(Map<String, dynamic> json) {
    final rawMessages = json['messages'];
    final messages = <_AiMessage>[];
    if (rawMessages is List) {
      for (final raw in rawMessages) {
        if (raw is Map) {
          messages.add(_AiMessage.fromJson(Map<String, dynamic>.from(raw)));
        }
      }
    }
    return _AiConversation(
      id: int.tryParse('${json['id'] ?? ''}') ?? 0,
      title: (json['title'] ?? '新对话').toString(),
      messages: messages,
      serverConversationId: (json['serverConversationId'] ?? '').toString(),
      updatedAt: int.tryParse('${json['updatedAt'] ?? ''}') ?? 0,
    );
  }
}

const Map<String, String> _detailKeyMap = <String, String>{
  'customerId': '客户编号',
  'customerName': '客户',
  'customerType': '客户类型',
  'saleType': '销售类型',
  'items': '商品明细',
  'totalAmount': '合计金额',
  'warnings': '警告',
  'skuId': '商品编号',
  'skuName': '商品',
  'boxQty': '箱数',
  'bottleQty': '瓶数',
  'totalBottleQty': '总瓶数',
  'unitPrice': '单价(元)',
  'priceSource': '价格来源',
  'totalPrice': '小计(元)',
  'supplierName': '供应商',
  'storeName': '仓库',
  'fromStoreName': '调出仓库',
  'toStoreName': '调入仓库',
  'remark': '备注',
};

String _formatDetailKey(String key) => _detailKeyMap[key] ?? key;

String _formatDetailValue(Object? value) {
  if (value == null) return '暂无';
  if (value is bool) return value ? '是' : '否';
  if (value is List) return '${value.length} 项';
  if (value is Map) {
    return value.entries
        .map((e) => '${_formatDetailKey(e.key.toString())}：'
            '${_formatDetailValue(e.value)}')
        .join('；');
  }
  return value.toString();
}

String _formatDetailItem(Object? item) {
  if (item == null) return '暂无';
  if (item is! Map) return item.toString();
  final map = Map<String, dynamic>.from(item);
  final name = map['skuName'] ??
      map['productName'] ??
      map['name'] ??
      map['customerName'] ??
      '';
  final qty = map['totalBottleQty'] ??
      map['bottleQty'] ??
      map['boxQty'] ??
      map['quantity'];
  final price = map['unitPrice'] ?? map['price'] ?? map['totalPrice'];
  final parts = <String>[];
  if (name.toString().isNotEmpty) parts.add(name.toString());
  if (qty != null) parts.add('数量 $qty');
  if (price != null) parts.add('¥$price');
  return parts.isEmpty ? '商品明细' : parts.join(' · ');
}
