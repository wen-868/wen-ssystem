/// WebView URL 白名单与危险协议拦截单元测试（纯 Dart，不依赖平台）。
library;

import 'package:flutter_test/flutter_test.dart';

import '../../lib/src/hybrid/webview_policy.dart';

void main() {
  group('ZxWebViewUrlPolicy', () {
    ZxWebViewUrlPolicy policy({
      Set<String>? hosts,
      Set<String>? bundles,
      bool httpsOnly = true,
    }) =>
        ZxWebViewUrlPolicy(
          allowedHosts: hosts ?? const <String>{'app.zhixiang.com', 'shop.zhixiang.com:8443'},
          allowedBundlePrefixes: bundles ?? const <String>{'zx-bundle://'},
          allowHttpsOnly: httpsOnly,
        );

    test('允许 HTTPS 白名单地址', () {
      final p = policy();
      expect(p.validate('https://app.zhixiang.com/page').allowed, isTrue);
      expect(p.validate('https://shop.zhixiang.com:8443/page').allowed, isTrue);
    });

    test('拦截 javascript: / data: / file: / intent: 等危险协议', () {
      final p = policy();
      for (final u in <String>[
        'javascript:alert(1)',
        'data:text/html,<script>alert(1)</script>',
        'file:///etc/passwd',
        'intent://scan#Intent;scheme=zx;end',
        'about:blank',
        'vbscript:msgbox(1)',
        'tel:123456',
        'mailto:test@example.com',
        'blob:https://example.com/x',
      ]) {
        expect(p.validate(u).allowed, isFalse, reason: '禁止 $u');
        expect(p.validate(u).code, 'DANGEROUS_SCHEME');
      }
    });

    test('拦截未登记外部地址（isExternal）', () {
      final p = policy();
      final r = p.validate('https://evil.example.com/x');
      expect(r.allowed, isFalse);
      expect(r.code, 'BLOCKED_URL');
      expect(r.isExternal, isTrue);
    });

    test('拦截空地址与过长地址', () {
      final p = policy();
      expect(p.validate('').allowed, isFalse);
      expect(p.validate('a' * 3000).allowed, isFalse);
    });

    test('拦截含控制字符的地址', () {
      final p = policy();
      expect(
          p.validate('https://app.zhixiang.com${String.fromCharCode(31)}')
              .allowed,
          isFalse);
      expect(
          p.validate('https://app.zhixiang.com${String.fromCharCode(127)}')
              .allowed,
          isFalse);
      expect(p.validate('https://app.zhixiang.com\n').allowed, isFalse);
    });

    test('允许受控资源包前缀', () {
      final p = policy(bundles: const <String>{'zx-bundle://assets/'});
      expect(p.validate('zx-bundle://assets/index.html').allowed, isTrue);
    });

    test('拦截携带凭据查询参数的地址', () {
      final p = policy();
      for (final key in <String>[
        'token',
        'access_token',
        'pass',
        'secret',
        'secret_key',
        'csrf',
        'authorization',
        'apikey',
        'api_key',
        'credential',
        'refresh_token'
      ]) {
        final r = p.validate('https://app.zhixiang.com/page?$key=abc123');
        expect(r.allowed, isFalse, reason: '拦截 $key');
        expect(r.code, 'SENSITIVE_URL');
      }
    });

    test('拦截 userInfo 中的凭据', () {
      final p = policy();
      final r = p.validate('https://user:secret123@app.zhixiang.com/page');
      expect(r.allowed, isFalse);
      expect(r.code, 'SENSITIVE_URL');
    });

    test('拦截 fragment 中的凭据', () {
      final p = policy();
      final r = p.validate('https://app.zhixiang.com/page#token=abc123');
      expect(r.allowed, isFalse);
      expect(r.code, 'SENSITIVE_URL');
    });

    test('允许非敏感查询参数', () {
      final p = policy();
      final r = p.validate('https://app.zhixiang.com/page?docNo=XS123&source=sale');
      expect(r.allowed, isTrue);
    });

    test('允许 http 当 allowHttpsOnly 为 false', () {
      final p = policy(httpsOnly: false);
      final r = p.validate('http://app.zhixiang.com/page');
      expect(r.allowed, isTrue);
    });

    test('拦截 http 当 allowHttpsOnly 为 true（默认）', () {
      final p = policy();
      final r = p.validate('http://app.zhixiang.com/page');
      expect(r.allowed, isFalse);
      expect(r.code, 'UNSUPPORTED_SCHEME');
    });
  });
}
