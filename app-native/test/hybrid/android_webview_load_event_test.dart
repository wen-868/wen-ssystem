/// Android 适配层加载生命周期映射测试（纯逻辑，不启动 WebView 运行时）。
///
/// 验证 webview_flutter 的 WebResourceError（真实类型）映射为纯 Dart 加载事件：
/// 主框架错误 → error 事件；子资源错误 → 忽略；isForMainFrame 未知按主框架处理。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../lib/src/hybrid/android_webview_adapter.dart';
import '../../lib/src/hybrid/hybrid_ports.dart';

void main() {
  test('WebResourceError 映射：主框架错误转 error 事件，子资源错误被忽略', () {
    const main = WebResourceError(
      errorCode: -2,
      description: 'net::ERR_NAME_NOT_RESOLVED',
      isForMainFrame: true,
      url: 'https://app.zhixiang.com/page',
    );
    final e = AndroidWebViewAdapter.mapWebResourceError(main);
    expect(e, isNotNull);
    expect(e!.type, ZxWebViewLoadEventType.error);
    expect(e.isMainFrame, isTrue);
    expect(e.url, 'https://app.zhixiang.com/page');
    expect(e.errorCode, -2);
    expect(e.errorDescription, 'net::ERR_NAME_NOT_RESOLVED');

    const sub = WebResourceError(
      errorCode: -6,
      description: 'net::ERR_CONNECTION_REFUSED',
      isForMainFrame: false,
      url: 'https://app.zhixiang.com/static/logo.png',
    );
    expect(AndroidWebViewAdapter.mapWebResourceError(sub), isNull);

    // isForMainFrame 未知时按主框架错误处理，避免真实主文档错误被吞掉。
    const unknown = WebResourceError(errorCode: -1, description: 'unknown');
    final u = AndroidWebViewAdapter.mapWebResourceError(unknown);
    expect(u, isNotNull);
    expect(u!.type, ZxWebViewLoadEventType.error);
    expect(u.isMainFrame, isTrue);
    expect(u.url, '');
  });
}
