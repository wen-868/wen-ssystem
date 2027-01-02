import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/splash/zx_legal_document_page.dart';

void main() {
  test('协议 HTML 轻量解析保留标题、段落、加粗和缩进', () {
    final blocks = ZxLegalHtmlParser.parse(
      '<html><body><div class="page">'
      '<h1>用户协议</h1>'
      '<p><strong>版本号：v1.0</strong></p>'
      '<h2>一、定义</h2>'
      '<p class="li">1. 甲 &amp; 乙</p>'
      '</div></body></html>',
    );

    expect(blocks.length, 3);
    expect(blocks[0].kind, ZxLegalBlockKind.paragraph);
    expect(blocks[0].segments.single.bold, isTrue);
    expect(blocks[0].plainText, '版本号：v1.0');
    expect(blocks[1].kind, ZxLegalBlockKind.heading2);
    expect(blocks[1].plainText, '一、定义');
    expect(blocks[2].indented, isTrue);
    expect(blocks[2].plainText, '1. 甲 & 乙');
  });

  testWidgets('原生用户协议页从本地资源加载完整条款', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ZxLegalDocumentPage(document: ZxLegalDocumentType.terms),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(ZxLegalDocumentPage), findsOneWidget);
    expect(find.text('用户协议'), findsOneWidget);
    expect(find.textContaining('一、定义与适用范围'), findsOneWidget);
    expect(find.textContaining('二、账号注册与使用'), findsOneWidget);
    expect(find.textContaining('十五、联系方式'), findsOneWidget);
  });

  testWidgets('原生隐私政策页从本地资源加载完整条款', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ZxLegalDocumentPage(document: ZxLegalDocumentType.privacy),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('隐私政策'), findsOneWidget);
    expect(find.textContaining('一、我们收集哪些信息'), findsOneWidget);
    expect(find.textContaining('九、联系方式'), findsOneWidget);
  });
}
