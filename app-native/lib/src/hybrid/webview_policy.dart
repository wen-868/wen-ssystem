/// WebView URL 白名单、危险协议拦截与会话上下文白名单（fail-closed）。
///
/// 所有判定都在纯 Dart 层完成，可在单元测试中直接验证；不依赖任何平台实现。
library;

import 'hybrid_ports.dart';

/// 受控 WebView 导航策略。
class ZxWebViewUrlPolicy {
  const ZxWebViewUrlPolicy({
    this.allowedHosts = const <String>{},
    this.allowedBundlePrefixes = const <String>{},
    this.allowHttpsOnly = true,
    this.maxUrlLength = 2048,
  });

  /// 允许的 HTTPS 服务主机（精确匹配小写 host，可带端口如 `app.example.com:8443`）。
  final Set<String> allowedHosts;

  /// 受控本地资源包前缀（如 `zx-bundle://`）；不接受任意 `file:`。
  final Set<String> allowedBundlePrefixes;

  final bool allowHttpsOnly;
  final int maxUrlLength;

  static const Set<String> dangerousSchemes = <String>{
    'javascript',
    'data',
    'file',
    'intent',
    'content',
    'blob',
    'about',
    'vbscript',
    'tel',
    'mailto',
  };

  /// 校验 URL 是否允许在当前容器内加载/导航。
  ZxUrlVerdict validate(String raw) {
    // 控制字符必须在 trim 之前检查：末尾换行/回车等不得被 trim 静默吞掉。
    if (containsControlCharacters(raw)) {
      return const ZxUrlVerdict(
          allowed: false, code: 'INVALID_URL', reason: '地址含非法字符');
    }
    final url = raw.trim();
    if (url.isEmpty) {
      return const ZxUrlVerdict(
          allowed: false, code: 'EMPTY_URL', reason: '地址为空');
    }
    if (url.length > maxUrlLength) {
      return const ZxUrlVerdict(
          allowed: false, code: 'URL_TOO_LONG', reason: '地址过长');
    }
    if (containsControlCharacters(url)) {
      return const ZxUrlVerdict(
          allowed: false, code: 'INVALID_URL', reason: '地址含非法字符');
    }
    final lower = url.toLowerCase();
    for (final scheme in dangerousSchemes) {
      if (lower.startsWith('$scheme:')) {
        return ZxUrlVerdict(
          allowed: false,
          code: 'DANGEROUS_SCHEME',
          reason: '禁止协议 $scheme:',
        );
      }
    }
    for (final prefix in allowedBundlePrefixes) {
      if (lower.startsWith(prefix.toLowerCase())) {
        return ZxUrlVerdict.ok;
      }
    }
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return const ZxUrlVerdict(
          allowed: false, code: 'INVALID_URL', reason: '地址格式无效');
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'https' && (allowHttpsOnly || scheme != 'http')) {
      return ZxUrlVerdict(
        allowed: false,
        code: 'UNSUPPORTED_SCHEME',
        reason: '仅允许 HTTPS 或受控资源包',
      );
    }
    if (hasSensitiveCredentialsInUrl(uri)) {
      return const ZxUrlVerdict(
        allowed: false,
        code: 'SENSITIVE_URL',
        reason: '地址不得携带凭据',
      );
    }
    final host =
        '${uri.host.toLowerCase()}${uri.hasPort ? ':${uri.port}' : ''}';
    if (!allowedHosts.any((h) => h.toLowerCase() == host)) {
      return ZxUrlVerdict(
        allowed: false,
        code: 'BLOCKED_URL',
        reason: '未登记的外部地址',
        isExternal: true,
      );
    }
    return ZxUrlVerdict.ok;
  }

  static bool containsControlCharacters(String raw) {
    for (final unit in raw.codeUnits) {
      if (unit < 0x20 || unit == 0x7f) return true;
    }
    return false;
  }

  /// 禁止把 token / 密码 / 密钥等敏感值放入 URL（query / fragment / userInfo）。
  static bool hasSensitiveCredentialsInUrl(Uri uri) {
    if (uri.userInfo.isNotEmpty) return true;
    for (final part in <Iterable<String>>[
      uri.queryParameters.keys,
      uri.fragment.split('&').map((e) => e.split('=').first),
    ]) {
      for (final key in part) {
        final k = key.toLowerCase();
        if (k.contains('token') ||
            k.contains('pass') ||
            k.contains('secret') ||
            k.contains('csrf') ||
            k.contains('authorization') ||
            k.contains('apikey') ||
            k.contains('api_key') ||
            k.contains('credential')) {
          return true;
        }
      }
    }
    return false;
  }
}

/// 注入 H5 的会话上下文白名单（严格过滤，不接受任意字段透传）。
abstract final class ZxHybridContextWhitelist {
  static const Set<String> allowedKeys = <String>{
    'theme',
    'priceDecimals',
    'qtyDecimals',
    'tenantId',
    'storeId',
    'userId',
    'locale',
    'shortTicket',
    // 真实登录用户的权限码（服务端下发）——只用于 H5 既有入口/按钮权限门显隐，
    // 不是凭据；写操作仍由后端 requirePermission 真校验。
    'permissions',
    // 非敏感用户展示/角色信息，供 H5 长尾页复用既有角色判断与账号展示；不含凭据。
    'realName',
    'roles',
  };

  static const Set<String> forbiddenKeyFragments = <String>{
    'token',
    'pass',
    'secret',
    'csrf',
    'authorization',
    'apikey',
    'api_key',
    'credential',
    'refresh',
    'cookie',
  };

  /// 只保留白名单键与标量值；SHORT TICKET 可保留，长期凭据一律丢弃。
  static Map<String, dynamic> filter(Map<String, dynamic> raw) {
    final out = <String, dynamic>{};
    for (final entry in raw.entries) {
      final key = entry.key.trim();
      if (!allowedKeys.contains(key)) continue;
      if (forbiddenKeyFragments.any((f) => key.toLowerCase().contains(f)) &&
          key != 'shortTicket') {
        continue;
      }
      final v = entry.value;
      if ((key == 'permissions' || key == 'roles') && v is List) {
        // 只保留字符串权限码/角色码（上限 512 条，防异常放大），其余类型一律丢弃。
        out[key] = v.whereType<String>().take(512).toList(growable: false);
      } else if (v is String || v is num || v is bool) {
        out[key] = v;
      }
    }
    return out;
  }
}
