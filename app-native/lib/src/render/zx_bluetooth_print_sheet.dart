/// 蓝牙打印面板（销售单据「蓝牙打印」入口）：真实蓝牙 SPP 扫描/连接/断开/ESC-POS 出票。
///
/// 仅负责展示与调用统一平台能力 Hub（`printer.print` + action），不直接持有任何 MethodChannel；
/// 系统 A4 打印仍作为「打印预览」等其它菜单项的附加能力，不替代本面板的蓝牙验收。
library;

import 'package:material_ui/material_ui.dart';

import '../hybrid/platform_capabilities.dart';
import 'zx_theme.dart';

Future<void> showZxBluetoothPrintSheet(
  BuildContext context, {
  required String docNo,
  required String title,
  required List<Map<String, dynamic>> lines,
  String mode = 'thermal',
}) {
  final theme = ZxTheme.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: theme.surface.sheetBackground,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(theme.spacing.sheetRadius),
      ),
    ),
    builder: (_) => ZxBluetoothPrintSheet(
      docNo: docNo,
      title: title,
      lines: lines,
      mode: mode,
    ),
  );
}

class ZxBluetoothPrintSheet extends StatefulWidget {
  const ZxBluetoothPrintSheet({
    super.key,
    required this.docNo,
    required this.title,
    required this.lines,
    this.mode = 'thermal',
  });

  final String docNo;
  final String title;
  final List<Map<String, dynamic>> lines;
  final String mode;

  @override
  State<ZxBluetoothPrintSheet> createState() => _ZxBluetoothPrintSheetState();
}

class _ZxBluetoothPrintSheetState extends State<ZxBluetoothPrintSheet> {
  Map<String, dynamic> _status = const <String, dynamic>{};
  List<Map<String, dynamic>> _devices = const <Map<String, dynamic>>[];
  Map<String, dynamic>? _preview;
  bool _busy = false;
  bool _connected = false;
  String _connectedMac = '';
  String _message = '';

  @override
  void initState() {
    super.initState();
    _refreshStatus();
  }

  Future<Map<String, dynamic>> _call(
    String action, [
    Map<String, dynamic> extra = const <String, dynamic>{},
  ]) {
    return zxPlatformCapabilities.invoke('printer.print', <String, dynamic>{
      'action': action,
      'docNo': widget.docNo,
      'title': widget.title,
      'mode': widget.mode,
      'lines': widget.lines,
      ...extra,
    });
  }

  String _errorMessage(Map<String, dynamic> res, String fallback) {
    final msg = (res['message']?.toString() ?? '').trim();
    return msg.isNotEmpty ? msg : fallback;
  }

  Future<void> _refreshStatus() async {
    final res = await _call('status');
    if (!mounted) return;
    if (res['available'] == true) {
      setState(() {
        _status = Map<String, dynamic>.from(res);
        _connected = res['connected'] == true;
        _connectedMac = (res['connectedMac']?.toString() ?? '').trim();
      });
    } else {
      setState(() => _message = _errorMessage(res, '读取蓝牙状态失败'));
    }
  }

  Future<void> _run(
    Future<void> Function() action,
  ) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan() => _run(() async {
        final res = await _call('search');
        if (!mounted) return;
        if (res['available'] == true) {
          final raw = res['devices'];
          final list = <Map<String, dynamic>>[];
          if (raw is List) {
            for (final item in raw) {
              if (item is Map) list.add(Map<String, dynamic>.from(item));
            }
          }
          setState(() {
            _devices = list;
            _message = list.isEmpty
                ? '未发现蓝牙打印机（请确认打印机已开机并靠近手机）'
                : '发现 ${list.length} 台设备';
          });
        } else {
          setState(() => _message = _errorMessage(res, '搜索蓝牙打印机失败'));
        }
        await _refreshStatus();
      });

  Future<void> _connect(String mac, String name) => _run(() async {
        final res = await _call('connect', <String, dynamic>{'mac': mac});
        if (!mounted) return;
        if (res['available'] == true && res['connected'] == true) {
          setState(() {
            _connected = true;
            _connectedMac = (res['mac']?.toString() ?? mac);
            _message = '已连接：${name.isEmpty ? mac : name}';
          });
        } else {
          setState(() => _message = _errorMessage(res, '连接打印机失败'));
        }
        await _refreshStatus();
      });

  Future<void> _disconnect() => _run(() async {
        final res = await _call('disconnect');
        if (!mounted) return;
        if (res['available'] == true) {
          setState(() {
            _connected = false;
            _connectedMac = '';
            _message = '已断开蓝牙打印机';
          });
        } else {
          setState(() => _message = _errorMessage(res, '断开打印机失败'));
        }
        await _refreshStatus();
      });

  Future<void> _previewPayload() => _run(() async {
        final res = await _call('preview');
        if (!mounted) return;
        if (res['available'] == true && res['preview'] == true) {
          setState(() {
            _preview = Map<String, dynamic>.from(res);
            _message = '已生成 ${res['encoding']} 指令';
          });
        } else {
          setState(() => _message = _errorMessage(res, '打印指令生成失败'));
        }
      });

  Future<void> _print() => _run(() async {
        if (!_connected) {
          setState(() => _message = '蓝牙打印机未连接，请先扫描并连接打印机');
          return;
        }
        final res = await _call('print');
        if (!mounted) return;
        if (res['available'] == true && res['printed'] == true) {
          setState(() {
            _message =
                '已发送到蓝牙打印机：${res['bytesLength'] ?? 0} 字节（${res['encoding'] ?? ''}）';
          });
        } else {
          setState(() => _message = _errorMessage(res, '打印失败'));
        }
      });

  String get _statusLine {
    if (_status.isEmpty) return '正在读取蓝牙状态…';
    if (_status['adapterAvailable'] == false) return '设备不支持蓝牙';
    if (_status['bluetoothEnabled'] != true) return '蓝牙未开启，请先开启系统蓝牙';
    final missing = _status['missingPermissions'];
    if (missing is List && missing.isNotEmpty) {
      return '需要蓝牙权限：${missing.join(' / ')}';
    }
    if (_connected) {
      return '已连接：${_connectedMac.isEmpty ? '蓝牙打印机' : _connectedMac}';
    }
    return '蓝牙已开启，未连接打印机';
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.78;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '蓝牙打印',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: ZxColors.textPrimary,
                      ),
                    ),
                  ),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.of(context).maybePop(),
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child:
                          Icon(Icons.close, size: 20, color: ZxColors.gray400),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '单号：${widget.docNo} · 内容 ${widget.lines.length} 行 · '
                '${widget.mode == 'dot' ? 'ESC/P 80mm 针式' : 'ESC/POS 58mm 热敏'}',
                style: const TextStyle(fontSize: 12, color: ZxColors.gray500),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: ZxColors.gray50,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _statusLine,
                  style: const TextStyle(
                      fontSize: 13, color: ZxColors.textPrimary),
                ),
              ),
              if (_message.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  _message,
                  style: const TextStyle(
                      fontSize: 13, color: ZxColors.textPrimary),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _actionButton(
                    _busy ? '处理中…' : '扫描打印机',
                    onTap: _busy ? null : _scan,
                    primary: true,
                  ),
                  if (_connected)
                    _actionButton('断开', onTap: _busy ? null : _disconnect),
                  _actionButton('指令预览', onTap: _busy ? null : _previewPayload),
                  _actionButton('打印本单', onTap: _busy ? null : _print),
                ],
              ),
              if (_preview != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: ZxColors.gray50,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${_preview!['encoding']} · ${_preview!['bytesLength']} 字节 · '
                    '${_preview!['paperColumns']} 列\n'
                    'SHA-256：${_preview!['sha256']}\n'
                    '指令头：0x${_preview!['initBytesHex']}（ESC @ 初始化）',
                    style: const TextStyle(
                      fontSize: 11,
                      height: 1.5,
                      color: ZxColors.gray500,
                    ),
                  ),
                ),
              ],
              if (_devices.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final d in _devices)
                  _deviceTile(
                    name: (d['name']?.toString() ?? '').trim(),
                    mac: (d['mac']?.toString() ?? '').trim(),
                    bonded: d['bonded'] == true,
                    rssi: d['rssi'],
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _actionButton(
    String label, {
    VoidCallback? onTap,
    bool primary = false,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: primary ? ZxColors.primary : ZxColors.gray50,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: primary ? Colors.white : ZxColors.textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _deviceTile({
    required String name,
    required String mac,
    required bool bonded,
    Object? rssi,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _busy ? null : () => _connect(mac, name),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: ZxColors.gray50,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name.isEmpty ? '未知设备' : name,
                    style: const TextStyle(
                        fontSize: 14, color: ZxColors.textPrimary),
                  ),
                  Text(
                    '$mac${bonded ? ' · 已配对' : ''}${rssi != null ? ' · RSSI $rssi' : ''}',
                    style:
                        const TextStyle(fontSize: 11, color: ZxColors.gray400),
                  ),
                ],
              ),
            ),
            const Text('连接',
                style: TextStyle(fontSize: 13, color: ZxColors.primary)),
          ],
        ),
      ),
    );
  }
}
