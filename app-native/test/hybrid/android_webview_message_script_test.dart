import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../../lib/src/hybrid/android_webview_adapter.dart';

String _unescapeJsSingleQuoted(String literal) {
  final re = RegExp(r'\\(u[0-9a-fA-F]{4}|.)');
  return literal.replaceAllMapped(re, (m) {
    final g = m.group(1)!;
    switch (g) {
      case 'n':
        return '\n';
      case 'r':
        return '\r';
      case '\\':
        return '\\';
      case "'":
        return "'";
      case 'u2028':
        return '\u2028';
      case 'u2029':
        return '\u2029';
      default:
        return g;
    }
  });
}

void main() {
  test('AndroidWebViewAdapter.postMessage 的 payload 是 JSON 字符串字面量，而非对象字面量（真机失配回归）', () {
    const channel = 'ZX_NATIVE_BRIDGE';
    final payload = jsonEncode(<String, dynamic>{
      'ok': true,
      'code': 'OK',
      'requestId': 'h5-1-1798233248016',
      'message': "成功 'x' \\\\ y\n第二行",
      'data': <String, dynamic>{
        'rows': <int>[1, 2],
        'text': '中文',
      },
    });

    final script =
        AndroidWebViewAdapter.buildReceiveMessageScript(channel, payload);

    // 结构：window.ZX_NATIVE_BRIDGE?.receiveMessage('ZX_NATIVE_BRIDGE', '<escaped JSON string>');
    const prefix =
        "window.ZX_NATIVE_BRIDGE?.receiveMessage('ZX_NATIVE_BRIDGE', '";
    expect(script.startsWith(prefix), isTrue, reason: script);
    expect(script.endsWith("');"), isTrue, reason: script);
    final literal = script.substring(prefix.length, script.length - 3);
    // 字符串字面量内部不能有裸换行/裸单引号，否则真机 runJavaScript 语法错误。
    expect(literal.contains('\n'), isFalse);
    expect(literal.contains('\r'), isFalse);
    expect(RegExp(r"(?<!\\)'").hasMatch(literal), isFalse);
    // 反转义后就是 H5 receiveMessage 第二个参数（JSON.parse 可还原响应对象）。
    final received = _unescapeJsSingleQuoted(literal);
    expect(received, payload);
    final decoded = jsonDecode(received) as Map<String, dynamic>;
    expect(decoded['requestId'], 'h5-1-1798233248016');
    expect(decoded['message'], "成功 'x' \\\\ y\n第二行");
    expect((decoded['data'] as Map<String, dynamic>)['text'], '中文');
  });

  test('固定脚本模板只接收受控 channel：channel 同样被转义为字符串字面量', () {
    final script = AndroidWebViewAdapter.buildReceiveMessageScript(
        "ZX_NATIVE_BRIDGE'evil", '{"ok":true}');
    expect(script.startsWith("window.ZX_NATIVE_BRIDGE?.receiveMessage('ZX_NATIVE_BRIDGE\\'evil', '"), isTrue,
        reason: script);
    expect(script.endsWith("'{\"ok\":true}');"), isTrue, reason: script);
  });
}
