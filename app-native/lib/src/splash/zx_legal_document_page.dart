/// 原生协议文档页：展示随包内置的《用户协议》《隐私政策》。
///
/// 文档内容与 H5 `app-mobile/src/assets/legal/*.ts` 同源，原生端直接读取本地
/// HTML 并渲染为可滚动文本，不依赖登录态或网络。
library;

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import '../render/zx_theme.dart';
import 'zx_auth_theme.dart';

enum ZxLegalDocumentType {
  terms('用户协议', 'assets/legal/terms.html'),
  privacy('隐私政策', 'assets/legal/privacy.html');

  const ZxLegalDocumentType(this.title, this.assetPath);

  final String title;
  final String assetPath;
}

enum ZxLegalBlockKind { heading2, heading3, paragraph }

class ZxLegalTextSegment {
  const ZxLegalTextSegment(this.text, {this.bold = false});

  final String text;
  final bool bold;
}

class ZxLegalBlock {
  const ZxLegalBlock({
    required this.kind,
    required this.segments,
    this.indented = false,
  });

  final ZxLegalBlockKind kind;
  final List<ZxLegalTextSegment> segments;
  final bool indented;

  String get plainText => segments.map((e) => e.text).join();
}

/// 轻量解析器：只处理法律文档实际用到的 h1/h2/h3/p/strong 结构。
///
/// 不使用 HTML 渲染引擎，避免 WebView 依赖和远程内容；解析失败时保留纯文本。
class ZxLegalHtmlParser {
  static final RegExp _blockPattern = RegExp(
      r'<(h1|h2|h3|p)(?:\s+([^>]*))?>([\s\S]*?)</\1>',
      caseSensitive: false);
  static final RegExp _strongPattern =
      RegExp(r'<strong>([\s\S]*?)</strong>', caseSensitive: false);
  static final RegExp _tagPattern = RegExp(r'<[^>]+>');
  static final RegExp _spacesPattern = RegExp(r'\s+');

  static List<ZxLegalBlock> parse(String html) {
    final bodyMatch = RegExp(
      r'<div\s+class="page">([\s\S]*?)</div>\s*</body>',
      caseSensitive: false,
    ).firstMatch(html);
    final source = bodyMatch?.group(1) ?? html;
    final blocks = <ZxLegalBlock>[];
    for (final match in _blockPattern.allMatches(source)) {
      final tag = (match.group(1) ?? '').toLowerCase();
      if (tag == 'h1') continue;
      final attrs = match.group(2) ?? '';
      final inner = match.group(3) ?? '';
      final kind = switch (tag) {
        'h2' => ZxLegalBlockKind.heading2,
        'h3' => ZxLegalBlockKind.heading3,
        _ => ZxLegalBlockKind.paragraph,
      };
      final segments = _parseInline(inner);
      if (segments.isEmpty) continue;
      blocks.add(ZxLegalBlock(
        kind: kind,
        segments: segments,
        indented: attrs.contains('class="li"'),
      ));
    }
    return blocks;
  }

  static List<ZxLegalTextSegment> _parseInline(String raw) {
    final segments = <ZxLegalTextSegment>[];
    var cursor = 0;
    for (final match in _strongPattern.allMatches(raw)) {
      _appendSegment(segments, raw.substring(cursor, match.start), false);
      _appendSegment(segments, match.group(1) ?? '', true);
      cursor = match.end;
    }
    _appendSegment(segments, raw.substring(cursor), false);
    return segments;
  }

  static void _appendSegment(
    List<ZxLegalTextSegment> out,
    String raw,
    bool bold,
  ) {
    final text = _normalizeText(raw);
    if (text.isEmpty) return;
    out.add(ZxLegalTextSegment(text, bold: bold));
  }

  static String _normalizeText(String raw) {
    final withoutTags = raw.replaceAll(_tagPattern, '');
    final decoded = withoutTags
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'");
    return decoded.replaceAll(_spacesPattern, ' ').trim();
  }
}

class ZxLegalDocumentPage extends StatelessWidget {
  const ZxLegalDocumentPage({
    super.key,
    required this.document,
  });

  final ZxLegalDocumentType document;

  @override
  Widget build(BuildContext context) {
    final theme = ZxTheme.of(context);
    return Scaffold(
      backgroundColor: theme.pageChrome.pageBackground,
      appBar: AppBar(
        backgroundColor: theme.pageChrome.headerBackground,
        foregroundColor: AuthColors.gray900,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          tooltip: '返回',
          icon: const Icon(Icons.arrow_back_ios_new, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          document.title,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: AuthColors.gray900,
          ),
        ),
      ),
      body: FutureBuilder<String>(
        future: rootBundle.loadString(document.assetPath),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return const Center(
              child: Text(
                '协议内容暂时无法打开',
                key: ValueKey('legal-document-error'),
                style: TextStyle(fontSize: 14, color: AuthColors.gray400),
              ),
            );
          }
          final blocks = ZxLegalHtmlParser.parse(snapshot.data ?? '');
          return ListView(
            key: ValueKey('legal-document-${document.name}'),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 48),
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 780),
                child: Container(
                  width: double.infinity,
                  color: theme.card.background,
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final block in blocks) _buildBlock(block),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildBlock(ZxLegalBlock block) {
    final spans = <InlineSpan>[
      for (final segment in block.segments)
        TextSpan(
          text: segment.text,
          style: segment.bold
              ? const TextStyle(
                  color: Color(0xFF1F2329),
                  fontWeight: FontWeight.w600,
                )
              : null,
        ),
    ];
    if (block.kind == ZxLegalBlockKind.heading2) {
      return Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 10),
        child: Container(
          decoration: const BoxDecoration(
            border: Border(
              left: BorderSide(color: Color(0xFF2563EB), width: 3),
            ),
          ),
          padding: const EdgeInsets.only(left: 10),
          child: Text.rich(
            TextSpan(children: spans),
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              height: 1.5,
              color: Color(0xFF1F2329),
            ),
          ),
        ),
      );
    }
    if (block.kind == ZxLegalBlockKind.heading3) {
      return Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text.rich(
          TextSpan(children: spans),
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            height: 1.6,
            color: Color(0xFF1F2329),
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(
        top: 5,
        bottom: 5,
        left: block.indented ? 14 : 0,
      ),
      child: Text.rich(
        TextSpan(children: spans),
        style: const TextStyle(
          fontSize: 14,
          height: 1.8,
          color: Color(0xFF4B5563),
        ),
      ),
    );
  }
}
