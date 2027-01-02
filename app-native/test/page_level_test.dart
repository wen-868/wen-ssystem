/// 四大开单页 + 商品详情页面级回归断言（对齐 H5 create-sale.vue / product-detail.vue）。

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_shell_api.dart';
import 'package:zxform_engine/src/form/doc_config.dart';
import 'package:zxform_engine/src/form/doc_flow_stage_store.dart';
import 'package:zxform_engine/src/form/form_controller.dart';
import 'package:zxform_engine/src/form/form_templates.dart';
import 'package:zxform_engine/src/form/product_archive_template.dart';
import 'package:zxform_engine/src/pages/zx_main_shell.dart';
import 'package:zxform_engine/src/render/zx_doc_page.dart';
import 'package:zxform_engine/src/render/zx_form_field.dart';
import 'package:zxform_engine/src/render/zx_form_primitives.dart';
import 'package:zxform_engine/src/render/zx_form_view.dart';
import 'package:zxform_engine/src/render/zx_product_detail_page.dart';
import 'package:zxform_engine/src/render/zx_order_detail_page.dart';
import 'package:zxform_engine/src/render/zx_theme.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/sync/sync_service.dart';

import 'support/zx_test_support.dart';
import 'support/zx_master_fixture.dart';
import 'support/zx_order_fixture.dart';
import 'support/zx_trade_fixture.dart';

late ZxTradeHarness _trade;

/// 主壳商品页已改接真实接口：为沿用既有视觉结构断言，注入脚本化 HTTP 边界响应
///（展示真实数据路径；选择模式仍走既有开单页样本数据）。
ZxShellApi _productsFixtureApi() {
  final sender = ScriptedHttpSender((req) async {
    if (req.uri.path == '/api/admin/products/categories') {
      return envelopeResponse(200,
          data: <String, dynamic>{'list': <dynamic>[]});
    }
    if (req.uri.path == '/api/store/products') {
      return envelopeResponse(200, data: <String, dynamic>{
        'records': <dynamic>[
          <String, dynamic>{
            'skuId': 20001,
            'spuId': 20001,
            'productName': '飞天茅台 53度 2026年 原箱',
            'skuName': '500ml×6',
            'categoryId': 1,
            'retailPrice': '12.5',
            'wholesalePrice': '11.5',
            'availableQty': 120,
          },
        ],
      });
    }
    return envelopeResponse(404, code: '404', msg: 'not found');
  });
  final client = ZxApiClient(
    config: const ZxApiConfig(baseUrl: 'https://api.example.test'),
    sessionStore: MemorySessionStorePort(initial: testSession()),
    sender: sender,
  );
  return ZxShellApi(client: client);
}

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    zxDocFlowStages.clear();
    _trade = ZxTradeHarness();
  });
  tearDown(() {
    ZxSyncBootstrap.resetForTest();
  });

  group('四大开单页 docConfig 对齐 H5', () {
    test('按钮文案与字段开关', () {
      final sale = resolveDocConfig('sale_order');
      expect(sale.title, '销售开单');
      expect(sale.actions.map((a) => a.label).toList(), ['保存', '完成开单', '分享']);
      expect(sale.showStore, isTrue);
      expect(sale.showCustomer, isTrue);
      expect(sale.showDelivery, isTrue);
      expect(sale.showTax, isTrue);
      expect(sale.showDeposit, isTrue);

      final purchase = resolveDocConfig('pur_order');
      expect(
          purchase.actions.map((a) => a.label).toList(), ['保存', '转入库单', '分享']);
      expect(purchase.customerLabel, '');
      expect(purchase.showSupplier, isTrue);

      final receipt = resolveDocConfig('sale_receipt');
      expect(
          receipt.actions.map((a) => a.label).toList(), ['保存', '确认收款', '分享']);
      expect(receipt.receiptCustomerLabel, '收款客户');
      expect(receipt.paymentLabel, '收款方式');
      expect(receipt.showVerify, isTrue);
      expect(receipt.showReceiptCustomer, isTrue);

      final ret = resolveDocConfig('sale_return');
      expect(ret.actions.map((a) => a.label).toList(), ['保存', '分享']);
      expect(ret.showReturnHeader, isTrue);
      expect(ret.showReason, isTrue);
      expect(ret.receiptCustomerLabel, '客户');

      final purIn = resolveDocConfig('pur_inbound');
      expect(purIn.title, '采购入库');
      expect(purIn.showBatch, isTrue);
      expect(purIn.actions.map((a) => a.label).toList(), ['保存', '完成入库', '分享']);

      final purPay = resolveDocConfig('pur_payment');
      expect(purPay.title, '付款单');
      expect(purPay.paymentLabel, '付款方式');
      expect(purPay.orderDateLabel, '付款日期');
      expect(purPay.actions.map((a) => a.label).toList(), ['保存', '确认付款', '分享']);

      final purRet = resolveDocConfig('pur_return');
      expect(purRet.title, '采购退货');
      expect(purRet.showSupplier, isTrue);
      expect(purRet.showReason, isTrue);
      expect(purRet.showReturnHeader, isTrue);

      final ticket = resolveDocConfig('sale_ticket');
      expect(ticket.title, '销售单');
      expect(ticket.actions.map((a) => a.label).toList(), ['保存', '去收银台', '分享']);
      // H5 选项文案
      expect(kDeliveryOptions, ['送货上门', '到店自提', '物流配送']);
      expect(kReturnReasons.first, '质量问题');
      expect(kReturnReasons.contains('规格不符'), isTrue);
    });
  });

  group('四大开单页渲染结构', () {
    testWidgets('销售开单：蓝色门店卡 + 图标行 + 三按钮底栏', (tester) async {
      _setView(tester);
      await tester
          .pumpWidget(const MaterialApp(home: ZxDocPage(docKey: 'sale_order')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('销售开单'), findsOneWidget);
      // H5 四步流转条：业务员开单 → 仓管员拣货录入 → 配送员配送 → 财务收款
      expect(find.text('业务员'), findsOneWidget);
      expect(find.text('仓管员'), findsOneWidget);
      expect(find.text('配送员'), findsOneWidget);
      expect(find.text('财务'), findsOneWidget);
      expect(find.text('当前门店'), findsOneWidget);
      expect(find.text('客户'), findsWidgets);
      expect(find.text('配送方式'), findsOneWidget);
      expect(find.text('金额汇总'), findsOneWidget);
      expect(find.text('0 项'), findsOneWidget);
      expect(find.text('保存'), findsOneWidget);
      expect(find.text('完成开单'), findsOneWidget);
      expect(find.text('分享'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward), findsNothing);
      final remarkField = find.byType(ZxRemarkField);
      expect(remarkField, findsOneWidget);
      final remarkFrame = tester.widget<AnimatedContainer>(
        find.descendant(
          of: remarkField,
          matching: find.byType(AnimatedContainer),
        ),
      );
      final remarkDecoration = remarkFrame.decoration! as BoxDecoration;
      final remarkBorder = remarkDecoration.border! as Border;
      expect(remarkBorder.isUniform, isTrue);
      expect(remarkBorder.top.width, 1);
      expect(remarkBorder.top.color, ZxColors.border);
    });

    testWidgets('收银台：线下零售开单复用标准商品选择页并进入收款', (tester) async {
      _setView(tester);
      await tester.pumpWidget(
          const MaterialApp(home: ZxDocPage(docKey: 'sale_receipt')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('收银台'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('settlement-tab-sale_receipt')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('settlement-tab-pur_payment')),
          findsOneWidget);
      // 原稿收银台：客户/收款日期两行，收款方式收进收款弹窗。
      expect(find.text('关联销售单'), findsNothing);
      expect(find.text('收银中'), findsOneWidget);
      expect(find.text('散客'), findsOneWidget);
      expect(find.text('收款方式'), findsNothing);
      expect(find.text('收款日期'), findsOneWidget);
      expect(find.text('商品明细'), findsOneWidget);
      expect(find.text('0 种'), findsOneWidget);
      expect(find.text('添加商品'), findsOneWidget);
      expect(find.text('关联单据'), findsNothing);
      expect(find.text('收款金额'), findsNothing);
      expect(find.text('收款信息'), findsOneWidget);
      expect(find.text('优惠金额'), findsOneWidget);
      expect(find.text('抹零'), findsOneWidget);
      expect(find.text('实收金额'), findsOneWidget);
      expect(find.text('应收金额'), findsOneWidget);
      expect(find.text('收款 ¥0.00'), findsOneWidget);
      expect(find.text('打印'), findsOneWidget);
      expect(find.text('分享'), findsOneWidget);
      expect(find.text('挂单'), findsNothing);
      final cashierPayX = tester.getCenter(find.text('收款 ¥0.00')).dx;
      final cashierPrintX = tester.getCenter(find.text('打印')).dx;
      final cashierShareX = tester.getCenter(find.text('分享')).dx;
      expect(cashierPayX, lessThan(cashierPrintX));
      expect(cashierPrintX, lessThan(cashierShareX));
      expect(find.text('保存'), findsNothing);
      expect(find.text('完成收款'), findsNothing);

      // 添加商品必须进入既有标准商品选择页，不得另造收银台专用选择器。
      await tester.ensureVisible(find.text('添加商品'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('添加商品'));
      await tester.pumpAndSettle();
      expect(find.text('选择商品'), findsOneWidget);
      expect(find.byType(ZxProductsPage), findsOneWidget);
      expect(find.text('搜索商品名/条码/品牌'), findsOneWidget);
      expect(find.text('选好了'), findsOneWidget);
      await tester.tap(find.text('可口可乐 330ml×24').last);
      await tester.pump();
      await tester.tap(find.text('选好了'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('收银台'), findsNWidgets(2));
      expect(find.text('可口可乐 330ml×24'), findsWidgets);
      expect(find.text('1 种'), findsOneWidget);
      expect(
        _trade.sender.requests
            .any((r) => r.method == 'GET' && r.path == '/api/store/products'),
        isTrue,
      );
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('采购开单 / 采购入库 / 付款单 / 采购退货 / 销售单渲染结构', (tester) async {
      _setView(tester);
      await tester
          .pumpWidget(const MaterialApp(home: ZxDocPage(docKey: 'pur_order')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('采购开单'), findsOneWidget);
      expect(find.text('采购员'), findsOneWidget);
      expect(find.text('供应商'), findsOneWidget);
      expect(find.text('到货日期'), findsOneWidget);
      expect(find.text('完成开单'), findsOneWidget);
      expect(find.text('保存'), findsOneWidget);
      expect(find.text('分享'), findsOneWidget);
      expect(find.text('转入库单'), findsNothing);

      await tester.pumpWidget(
          const MaterialApp(home: ZxDocPage(docKey: 'pur_inbound')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('采购入库'), findsOneWidget);
      expect(find.text('批次号'), findsNothing);
      expect(find.text('到票状态'), findsOneWidget);
      expect(find.text('退回'), findsOneWidget);
      expect(find.text('完成入库'), findsOneWidget);
      expect(find.text('转付款单'), findsNothing);

      await tester.pumpWidget(
          const MaterialApp(home: ZxDocPage(docKey: 'pur_payment')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('付款单'), findsWidgets);
      expect(find.text('关联采购订单'), findsNothing);
      expect(find.text('供应商'), findsOneWidget);
      expect(find.text('付款方式'), findsOneWidget);
      expect(find.text('付款日期'), findsOneWidget);
      expect(find.text('预付款抵扣'), findsWidgets);
      expect(find.text('付款金额'), findsOneWidget);
      expect(find.text('收款金额'), findsNothing);
      expect(find.text('确认付款'), findsOneWidget);

      await tester
          .pumpWidget(const MaterialApp(home: ZxDocPage(docKey: 'pur_return')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('采购退货'), findsWidgets);
      expect(find.text('供应商'), findsOneWidget);
      expect(find.text('请选择供应商'), findsOneWidget);
      expect(find.text('关联原单：请选择'), findsNothing);
      expect(find.text('关联采购订单'), findsOneWidget);
      expect(find.text('请选择采购订单'), findsOneWidget);
      expect(find.text('退货原因'), findsOneWidget);
      expect(find.text('应付金额'), findsOneWidget);

      await tester.pumpWidget(
          const MaterialApp(home: ZxDocPage(docKey: 'sale_ticket')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('销售单'), findsOneWidget);
      expect(find.text('退回'), findsOneWidget);
      expect(find.text('完成拣货'), findsOneWidget);
      expect(find.text('去收银台'), findsNothing);
    });

    testWidgets('销售退货：客户 + 关联销售单 + 退货原因 + 退货仓库', (tester) async {
      _setView(tester);
      await tester.pumpWidget(
          const MaterialApp(home: ZxDocPage(docKey: 'sale_return')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('销售退货'), findsWidgets);
      expect(find.text('关联原单：请选择'), findsNothing);
      expect(find.text('客户'), findsOneWidget);
      expect(find.text('关联销售单'), findsOneWidget);
      expect(find.text('请选择销售单'), findsOneWidget);
      expect(find.text('退货原因'), findsOneWidget);
      expect(find.text('退货仓库'), findsOneWidget);
    });
  });

  group('商品详情页面级对齐', () {
    test('模板七段分区顺序与关键字段（对齐 H5 预览页）', () {
      expect(productArchiveDefinition.sections.map((s) => s.title).toList(), [
        '基本信息',
        '单位信息',
        '价格信息',
        '库存信息',
        '销售渠道',
        '扩展信息',
        '标签与标记',
      ]);
      final labels = productArchiveDefinition.sections[0].fields
          .map((f) => f.label)
          .toList();
      expect(labels, contains('商品名称'));
      expect(labels, contains('商品品牌'));
      expect(labels, contains('商品分类'));
      expect(labels, contains('规格/净含量'));
      expect(labels, contains('主单位'));
      expect(labels, contains('商品条码'));
      expect(labels, contains('产地'));
      expect(labels, contains('酒精度'));
      expect(labels, contains('状态'));
      expect(kFormDefinitions.containsKey('product.archive'), isTrue);
    });

    testWidgets('商品详情：页头/状态/七张卡片/悬浮底栏', (tester) async {
      _setView(tester);
      await tester.pumpWidget(MaterialApp(
          home: ZxProductDetailPage(
              productId: '20001', api: fixtureMasterApi())));
      await tester.pump(const Duration(milliseconds: 1200));
      expect(find.text('商品信息'), findsOneWidget);
      expect(find.text('已保存'), findsOneWidget);
      for (final title in [
        '基本信息',
        '单位信息',
        '价格信息',
        '库存信息',
        '销售渠道',
        '扩展信息',
        '标签与标记'
      ]) {
        expect(find.text(title), findsWidgets);
      }
      expect(find.text('内容未变更'), findsOneWidget);
      expect(find.text('修改'), findsOneWidget);
      expect(find.text('暂无商品'), findsNothing);
    });

    testWidgets('商品条码扫码输入框复用全局扫码样式', (tester) async {
      _setView(tester);
      await tester.pumpWidget(MaterialApp(
          home: ZxProductDetailPage(
              productId: '20001', api: fixtureMasterApi())));
      await tester.pump(const Duration(milliseconds: 1200));

      final barcodeField = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == '录入或扫描条码');
      expect(barcodeField, findsOneWidget);
      final scanBox = find
          .ancestor(of: barcodeField, matching: find.byType(Container))
          .first;
      expect(tester.getSize(scanBox).height, 28);
      final frame = tester.widget<Container>(scanBox);
      final decoration = frame.decoration! as BoxDecoration;
      expect(decoration.borderRadius, BorderRadius.circular(6));
      expect(
        (decoration.border! as Border).top.color,
        const Color(0xFFE5E5E5),
      );
      expect(tester.widget<TextField>(barcodeField).style?.fontFamily,
          'monospace');
      expect(tester.widget<TextField>(barcodeField).style?.fontSize, 12);
    });

    testWidgets('商品详情：单位信息 / 五档价格 / 派生值', (tester) async {
      _setView(tester);
      await tester.pumpWidget(MaterialApp(
          home: ZxProductDetailPage(
              productId: '20001', api: fixtureMasterApi())));
      await tester.pump(const Duration(milliseconds: 1200));

      // 单位信息：辅单位换算标题 + 6 瓶 = 1 箱 + 已保存态隐藏操作按钮
      expect(find.text('单位信息'), findsWidgets);
      expect(find.textContaining('辅单位换算'), findsOneWidget);
      expect(find.textContaining('6 瓶 = 1 箱'), findsOneWidget);
      expect(find.textContaining('添加辅单位'), findsNothing);

      // 价格矩阵：H5 SYSTEM_PRICE_TYPES 顺序 成本/批发/零售/门店/小程序
      final costY = tester.getTopLeft(find.text('成本价')).dy;
      final wsY = tester.getTopLeft(find.text('批发价')).dy;
      final rtY = tester.getTopLeft(find.text('零售价')).dy;
      final storeY = tester.getTopLeft(find.text('门店价')).dy;
      final miniY = tester.getTopLeft(find.text('小程序价')).dy;
      expect(
          costY < wsY && wsY < rtY && rtY < storeY && storeY < miniY, isTrue);
      // 12.5 × 6 = 75（辅单位列自动换算；全局小数位自适应去尾零）
      expect(find.text('75'), findsWidgets);
      // 派生毛利 / 库存拆解 / 库存金额
      expect(find.text('¥3.75 · 30.0%'), findsOneWidget);
      expect(find.text('120瓶'), findsOneWidget);
      expect(find.text('¥1050'), findsWidgets);
    });

    testWidgets('商品详情：修改后真实改动计数 + 取消还原', (tester) async {
      _setView(tester);
      await tester.pumpWidget(MaterialApp(
          home: ZxProductDetailPage(
              productId: '20001', api: fixtureMasterApi())));
      await tester.pump(const Duration(milliseconds: 1200));
      expect(find.text('已保存'), findsOneWidget);
      await tester.tap(find.text('修改'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('编辑中'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);
      expect(find.textContaining('添加辅单位'), findsOneWidget);

      final off = find.text('下架');
      await tester.ensureVisible(off);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(off);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('有 1 项改动未保存'), findsOneWidget);
      expect(find.text('未保存'), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('已保存'), findsOneWidget);
      expect(find.text('内容未变更'), findsOneWidget);
      // 清空 Toast 定时器
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('商品详情：锁定态红框引导 + 添加辅单位直接追加一行', (tester) async {
      final original = zxDemoProducts[0];
      addTearDown(() {
        zxDemoProducts[0] = original;
      });
      _setView(tester);
      await tester.pumpWidget(MaterialApp(
          home: ZxProductDetailPage(
              productId: '20001', api: fixtureMasterApi())));
      await tester.pump(const Duration(milliseconds: 1200));
      // 已保存态点击字段 → 底栏「修改」按钮红色闪框引导，不再弹黑色提示
      await tester.tap(find.text('商品品牌'));
      await tester.pump(const Duration(milliseconds: 300));
      final editGuide = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('zx-guide-edit')),
      );
      expect((editGuide.decoration as BoxDecoration).border, isNotNull);
      expect(find.textContaining('已保存状态不可修改'), findsNothing);
      await tester.pump(const Duration(seconds: 2));

      await tester.tap(find.text('修改'));
      await tester.pump(const Duration(milliseconds: 300));
      final addBtn = find.text('添加辅单位');
      await tester.ensureVisible(addBtn);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(addBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      // 直接追加一行内联单位行（含单位名称输入），不出现内容弹窗
      expect(find.textContaining('新辅单位接在当前最后一个单位之后'), findsNothing);
      final nameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '单位',
      );
      expect(nameField, findsOneWidget);
      await tester.enterText(nameField, '提');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('1 箱 = 1 提'), findsOneWidget);
      expect(find.textContaining('有 1 项改动未保存'), findsOneWidget);

      // 1 箱 = 4 提：输入时保持用户输入方向，不被因子归一化翻成 4 箱 = 1 提
      final factorFields = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '1',
      );
      expect(factorFields, findsNWidgets(4));
      await tester.enterText(factorFields.at(3), '4');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('1 箱 = 4 提'), findsOneWidget);
      expect(find.textContaining('4 箱 = 1 提'), findsNothing);

      // 保存后再次编辑并取消：保留上次保存的辅单位与换算，不回退到初始演示数据
      await tester.tap(find.text('保存'));
      await tester.pump(const Duration(milliseconds: 400));
      // 标题栏「已保存」徽标 + 右上角轻提示「已保存」
      expect(find.text('已保存'), findsWidgets);
      expect(find.textContaining('1 箱 = 4 提'), findsOneWidget);
      // 1 箱 = 4 提 → 1 提 = 1.5 瓶；零售价 12.5 × 1.5 = 18.75（不能反向算成 300）
      expect(find.text('18.75'), findsWidgets);
      expect(find.text('300'), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.text('修改'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.ensureVisible(find.text('下架'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('下架'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('取消'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('已保存'), findsOneWidget);
      expect(find.textContaining('1 箱 = 4 提'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('商品详情：主单位关联基础/辅单位并同步开单结算', (tester) async {
      final original = zxDemoProducts[0];
      addTearDown(() {
        zxDemoProducts[0] = original;
      });
      _setView(tester);
      await tester.pumpWidget(MaterialApp(
          home: ZxProductDetailPage(
              productId: '20001', api: fixtureMasterApi())));
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.tap(find.text('修改'));
      await tester.pump(const Duration(milliseconds: 300));

      // 添加辅单位 提：1 箱 = 4 提
      final addBtn = find.text('添加辅单位');
      await tester.ensureVisible(addBtn);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(addBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final nameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '单位',
      );
      await tester.enterText(nameField, '提');
      await tester.pump(const Duration(milliseconds: 300));
      final factorFields = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '1',
      );
      await tester.enterText(factorFields.at(3), '4');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('1 箱 = 4 提'), findsOneWidget);

      // 主单位候选关联基础单位 + 全部辅单位
      final mainUnitRow = find.text('主单位');
      await tester.ensureVisible(mainUnitRow);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(mainUnitRow);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const ValueKey('zx-drop-unit-瓶')), findsOneWidget);
      expect(find.byKey(const ValueKey('zx-drop-unit-箱')), findsOneWidget);
      expect(find.byKey(const ValueKey('zx-drop-unit-提')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('zx-drop-unit-提')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byKey(const ValueKey('zx-drop-unit-提')));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('提'), findsWidgets);

      // 保存后商品主数据同步：主单位=提，SKU 价格按主单位存储 12.5 × 1.5 = 18.75
      await tester.tap(find.text('保存'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(zxDemoProducts[0].mainUnit, '提');
      expect(zxDemoProducts[0].retailPrice, closeTo(18.75, 1e-6));

      // 开单默认按主单位“提”结算，切换基础单位“瓶”自动折算
      final order = ZxFormModel(definition: saleCreateDefinition);
      final row = order.addProduct(zxDemoProducts[0]);
      expect(row.mainUnit, '提');
      expect(row.inputUnit, '提');
      expect(row.unitPrice, closeTo(18.75, 1e-6));
      expect(row.amount, closeTo(18.75, 1e-6));
      order.updateRow('items', row.id, (r) => r.inputUnit = '瓶');
      final switched = order.rows('items').first;
      expect(switched.amount, closeTo(12.5, 1e-6));
      expect(
        zxUnitRelationText(
          switched.units.firstWhere((u) => u.name == '瓶'),
          '提',
          switched.units,
        ),
        '1.5瓶 = 1提',
      );
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('商品详情：点空白关闭下拉 + 添加辅单位无弹窗', (tester) async {
      _setView(tester);
      await tester.pumpWidget(MaterialApp(
          home: ZxProductDetailPage(
              productId: '20001', api: fixtureMasterApi())));
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.tap(find.text('修改'));
      await tester.pump(const Duration(milliseconds: 300));

      // 行内下拉：点空白收起
      await tester.tap(find.text('商品品牌'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('飞天茅台'), findsOneWidget);
      await tester.tapAt(const Offset(5, 300));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('飞天茅台'), findsNothing);

      // 分类下拉：与品牌/规格同款行内展开，点空白收起
      await tester.tap(find.text('商品分类'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('休闲食品'), findsOneWidget);
      await tester.tapAt(const Offset(5, 300));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('休闲食品'), findsNothing);

      // 输入框输入内容后点空白：自动提交保存并收起
      await tester.tap(find.text('商品品牌'));
      await tester.pump(const Duration(milliseconds: 200));
      final customBrand = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '自定义商品品牌',
      );
      expect(customBrand, findsOneWidget);
      await tester.enterText(customBrand, '测试品牌');
      await tester.pump();
      expect(tester.widget<TextField>(customBrand).controller?.text, '测试品牌');
      await tester.tapAt(const Offset(5, 300));
      await tester.pump(const Duration(milliseconds: 250));
      expect(customBrand, findsNothing);
      expect(find.text('测试品牌'), findsOneWidget);

      // 添加辅单位：直接追加一行，不存在弹窗内容
      final addBtn = find.text('添加辅单位');
      await tester.ensureVisible(addBtn);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(addBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.textContaining('新辅单位接在当前最后一个单位之后'), findsNothing);
      expect(
        find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.hintText == '单位'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 2));
    });
  });

  group('商品列表 / 选择商品页面对齐 H5 products.vue', () {
    testWidgets('常规模式：标题/搜索/操作卡/批零双价/库存', (tester) async {
      _setView(tester);
      final paths = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body:
              ZxProductsPage(onNavigate: paths.add, api: _productsFixtureApi()),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.text('商品'), findsOneWidget);
      expect(find.text('搜索商品名/条码/品牌'), findsOneWidget);
      expect(find.text('建议核价'), findsOneWidget);
      expect(find.text('批量调价'), findsOneWidget);
      expect(find.text('价格异常'), findsOneWidget);
      expect(find.text('批 ¥11.5'), findsOneWidget);
      expect(find.text('零 ¥12.5'), findsOneWidget);
      expect(find.text('库 120'), findsOneWidget);
      expect(find.text('选择商品'), findsNothing);

      await tester.tap(find.text('飞天茅台 53度 2026年 原箱'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(paths, ['/pages/products/product-detail?id=20001']);
    });

    testWidgets('选择模式：无操作卡/已选面板/汇总/选好了回传', (tester) async {
      _setView(tester);
      List<int>? pickedQtys;
      int? pickedKinds;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ZxProductsPage(
            onNavigate: (_) {},
            selectionMode: true,
            api: _productsFixtureApi(),
            onConfirm: (products, qtys) {
              pickedKinds = products.length;
              pickedQtys = qtys;
            },
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('选择商品'), findsOneWidget);
      expect(find.text('建议核价'), findsNothing);
      expect(find.text('选好了'), findsOneWidget);

      await tester.tap(find.text('飞天茅台 53度 2026年 原箱'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('1 种 · 1 件'), findsOneWidget);
      expect(find.text('共 ¥12.5'), findsOneWidget);
      expect(find.text('选好了'), findsOneWidget);

      // 展开已选商品面板并 +1
      await tester.tap(find.text('1 种 · 1 件'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('已选商品'), findsOneWidget);
      await tester.tap(find.text('+').first);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('1 种 · 2 件'), findsOneWidget);
      expect(find.text('共 ¥25'), findsOneWidget);

      await tester.tap(find.text('选好了'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(pickedKinds, 1);
      expect(pickedQtys, [2]);
      await tester.pump(const Duration(milliseconds: 2200));
    });

    testWidgets('开单页「添加商品」经真实商品接口选择并回填', (tester) async {
      _setView(tester);
      await tester
          .pumpWidget(const MaterialApp(home: ZxDocPage(docKey: 'sale_order')));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.ensureVisible(find.text('添加商品'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('添加商品'));
      await tester.pumpAndSettle();
      // 真实商品来源：GET /api/store/products + 商品详情单位链，不再走示例商品选择页。
      expect(find.text('选择商品'), findsOneWidget);
      expect(find.text('可口可乐 330ml×24'), findsWidgets);
      await tester.tap(find.text('可口可乐 330ml×24').last);
      await tester.pump();
      await tester.tap(find.text('选好了'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('销售开单'), findsOneWidget);
      expect(find.text('可口可乐 330ml×24'), findsWidgets);
      expect(
        _trade.sender.requests
            .any((r) => r.method == 'GET' && r.path == '/api/store/products'),
        isTrue,
      );
      await tester.pump(const Duration(seconds: 2));
    });
  });

  group('开单状态流转（对齐 H5 create-sale.vue 双状态机）', () {
    testWidgets('销售开单：开单 → 拣货录入 → 配送 → 收款全流转', (tester) async {
      _setView(tester);
      await tester
          .pumpWidget(const MaterialApp(home: ZxDocPage(docKey: 'sale_order')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('待确认 · 编辑中'), findsOneWidget);

      await tester.tap(find.text('保存'));
      await tester.pump(const Duration(milliseconds: 300));
      // 缺项不弹黑色提示：商品明细卡片红框闪烁引导
      final productsFlash = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('zx-doc-flash-products')),
      );
      expect((productsFlash.decoration as BoxDecoration).border, isNotNull);
      expect(find.text('请先添加商品'), findsNothing);
      expect(find.text('待确认 · 编辑中'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 2500));

      // 通过真实选择商品页添加一件商品
      await tester.ensureVisible(find.text('添加商品'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('添加商品'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('农夫山泉 550ml×24').last);
      await tester.pump();
      await tester.tap(find.text('选好了'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('农夫山泉 550ml×24'), findsOneWidget);
      expect(find.text('1 项'), findsOneWidget);

      // 选择真实客户（收款单提交需要真实 customerId，不能以示例客户名代替）
      await tester.ensureVisible(find.text('散客'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('散客').first);
      await tester.pump(const Duration(milliseconds: 260));
      await tester.tap(find.text('兴盛超市').last);
      await tester.pump(const Duration(milliseconds: 300));
      // 数量输入框铺满胶囊中间区域
      final qtyFinder = find
          .byWidgetPredicate((w) =>
              w is EditableText &&
              w.style.fontWeight == FontWeight.w700 &&
              w.style.fontFamily == 'monospace')
          .first;
      final qtyBox =
          find.ancestor(of: qtyFinder, matching: find.byType(ZxBoundTextField));
      expect(tester.getSize(qtyBox), const Size(36, 24));
      expect(tester.getSize(qtyFinder).width, 36);
      expect(
        (tester.getRect(qtyFinder).center.dy - tester.getRect(qtyBox).center.dy)
            .abs(),
        lessThan(0.5),
      );

      double textWidth(String text, TextStyle style) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style.copyWith(height: 1.0)),
          maxLines: 1,
          textDirection: TextDirection.ltr,
        )..layout();
        return painter.width;
      }

      Future<void> verifyNumberInput(
        Finder finder,
        String value,
        double contentWidth,
      ) async {
        await tester.ensureVisible(finder);
        await tester.enterText(finder, value);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
        final field = tester.widget<EditableText>(finder);
        final style = field.style;
        expect(textWidth(value, style) <= contentWidth + 0.01, isTrue);
        expect(style.fontSize! <= 14, isTrue);
        expect(style.fontSize! >= 3, isTrue);
        final liveScroll = tester.state<ScrollableState>(
            find.descendant(of: finder, matching: find.byType(Scrollable)));
        expect(liveScroll.position.pixels, 0);
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        final blurredScroll = tester.state<ScrollableState>(
            find.descendant(of: finder, matching: find.byType(Scrollable)));
        expect(blurredScroll.position.pixels, 0);
      }

      // 单价：输入区铺满内框，5 位数完整显示并垂直居中
      final priceFinder = find
          .byWidgetPredicate((w) =>
              w is EditableText &&
              w.style.fontWeight == FontWeight.w600 &&
              w.style.fontFamily == 'monospace' &&
              w.textAlign == TextAlign.right)
          .first;
      final priceBox = find.ancestor(
          of: priceFinder, matching: find.byType(ZxBoundTextField));
      expect(tester.getSize(priceBox), const Size(54, 27));
      expect(tester.getSize(priceFinder).width, 54);
      expect(
        (tester.getRect(priceFinder).center.dy -
                tester.getRect(priceBox).center.dy)
            .abs(),
        lessThan(0.5),
      );
      await verifyNumberInput(priceFinder, '12345', 52);
      await verifyNumberInput(priceFinder, '123456789', 52);
      await tester.enterText(priceFinder, '2');
      await tester.pump(const Duration(milliseconds: 200));
      // 数量：3 位数完整显示，超长时缩小字号且失焦后仍完整显示
      await verifyNumberInput(qtyFinder, '123', 34);
      await verifyNumberInput(qtyFinder, '123456789', 34);
      await tester.enterText(qtyFinder, '1');
      await tester.pump(const Duration(milliseconds: 200));
      // 商品行单位胶囊：瓶 → 箱 → 瓶，金额随主单位结算价折算（2 × 24 = 48）
      expect(find.text('¥2'), findsWidgets);
      await tester.tap(find.text('瓶'));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('¥48'), findsWidgets);
      await tester.tap(find.text('箱'));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('¥2'), findsWidgets);

      // 完成开单 → 销售单（服务端统一履约：待仓库收单）
      // 与订单管理进入的销售单共用同一状态机和动作接口，不再走本地假阶段。
      await tester.tap(find.text('完成开单'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('销售单'), findsOneWidget);
      expect(find.text('已保存'), findsOneWidget);
      expect(find.text('仓库接单'), findsOneWidget);
      expect(find.text('退回'), findsNothing);
      expect(find.text('1 项'), findsOneWidget);

      // 仓库接单 → 拣货阶段
      await tester.ensureVisible(find.text('仓库接单'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('仓库接单'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('完成拣货'), findsOneWidget);

      // 完成拣货 → 配送派单
      await tester.tap(find.text('完成拣货'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('配送派单'), findsOneWidget);

      // 配送派单（取真实员工列表首名）→ 开始配送
      await tester.tap(find.text('配送派单'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('开始配送'), findsOneWidget);

      // 开始配送 → 完成配送
      await tester.tap(find.text('开始配送'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('完成配送'), findsOneWidget);

      // 完成配送 → 自动进入收银台（与订单管理同一收款环节）
      expect(find.text('销售单'), findsOneWidget);
      await tester.tap(find.text('完成配送'));
      await tester.pumpAndSettle();
      expect(find.text('收银台'), findsOneWidget);
      expect(find.textContaining('收款 ¥'), findsOneWidget);
      expect(find.text('保存'), findsNothing);
      expect(find.textContaining('兴盛超市'), findsWidgets);

      await tester.tap(find.textContaining('收款 ¥'));
      await tester.pumpAndSettle();
      await tester
          .ensureVisible(find.byKey(const ValueKey('cashier-method-CASH')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('cashier-method-CASH')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester
          .ensureVisible(find.byKey(const ValueKey('cashier-confirm-pay')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('cashier-confirm-pay')));
      await tester.pumpAndSettle();
      // 统一收银台直接对同一张销售单执行线下收款，不另建收款单。
      final billNo = _trade.sender.created.last;
      expect(
        _trade.sender.requests.any((r) =>
            r.method == 'POST' &&
            r.path ==
                '/api/store/sale-bills/${Uri.encodeComponent(billNo)}/offline-payment'),
        isTrue,
      );
      expect(
        _trade.sender.requests
            .any((r) => r.method == 'POST' && r.path == '/api/admin/receipts'),
        isFalse,
      );
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('销售开单：散客到店自提跳过仓库流转，直接进入收银台完成收款', (tester) async {
      _setView(tester);
      final h = ZxTradeHarness();
      h.sender.nextSaleCreateReceivableOverride = 3.5;
      await tester
          .pumpWidget(const MaterialApp(home: ZxDocPage(docKey: 'sale_order')));
      await tester.pump(const Duration(milliseconds: 600));

      // 添加真实商品
      await tester.ensureVisible(find.text('添加商品'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('添加商品'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('农夫山泉 550ml×24').last);
      await tester.pump();
      await tester.tap(find.text('选好了'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('1 项'), findsOneWidget);

      // 配送方式选择到店自提（不强制选择客户，散客默认可开单）
      await tester.ensureVisible(find.text('送货上门'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('送货上门'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.text('到店自提').last);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('到店自提'), findsOneWidget);

      await tester.ensureVisible(find.text('完成开单'));
      await tester.tap(find.text('完成开单'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }

      final create = h.sender.requests.lastWhere(
          (r) => r.method == 'POST' && r.path == '/api/store/sale-bills');
      expect(create.body['customerName'], '散客');
      expect(create.body['fulfillmentType'], 'PICKUP');

      // 直接进入收银台：无仓库/拣货/配送流转步骤
      expect(find.text('收银台'), findsOneWidget);
      expect(find.textContaining('收款 ¥'), findsOneWidget);
      expect(find.text('散客'), findsOneWidget);
      expect(find.text('收款信息'), findsOneWidget);
      expect(find.text('应收金额'), findsOneWidget);
      expect(find.text('实收金额'), findsOneWidget);
      expect(find.text('¥3.50'), findsWidgets);
      expect(find.text('完成拣货'), findsNothing);
      expect(find.text('业务员'), findsNothing);

      // 收银台确认真实销售单收款，直接调用 offline-payment，不另建收款单
      await tester.tap(find.textContaining('收款 ¥'));
      await tester.pumpAndSettle();
      await tester
          .ensureVisible(find.byKey(const ValueKey('cashier-method-CASH')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('cashier-method-CASH')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester
          .ensureVisible(find.byKey(const ValueKey('cashier-confirm-pay')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('cashier-confirm-pay')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      final billNo = h.sender.created.last;
      expect(billNo, isNotEmpty);
      final payment = h.sender.requests.lastWhere((r) =>
          r.method == 'POST' &&
          r.path ==
              '/api/store/sale-bills/${Uri.encodeComponent(billNo)}/offline-payment');
      expect(payment.body['amount'], 3.5);
      expect(payment.body['paymentMethod'], 'CASH');
      expect(
        h.sender.requests
            .any((r) => r.method == 'POST' && r.path == '/api/admin/receipts'),
        isFalse,
      );
      expect(
        h.sender.saleBillStates[billNo]?['fulfillmentStatus'],
        'COMPLETED',
      );
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('销售开单：拣货扫码录追溯码并联动校验流转', (tester) async {
      _setView(tester);
      // 追溯码扫码入口先走统一 Hub 的真实相机能力；测试环境模拟相机不可用，
      // 验证其随后回退到手动录入兜底（底部弹层，提示与确认按钮）。
      const scanChannel = MethodChannel('com.zhixiang.zxform_engine/platform');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(scanChannel, (call) async {
        if (call.method == 'scan') {
          throw PlatformException(code: 'CAMERA_FAILED', message: '相机不可用');
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(scanChannel, null));
      await tester
          .pumpWidget(const MaterialApp(home: ZxDocPage(docKey: 'sale_order')));
      await tester.pump(const Duration(milliseconds: 600));

      await tester.ensureVisible(find.text('添加商品'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('添加商品'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('飞天茅台 53度 2026年 原箱').last);
      await tester.pump();
      await tester.tap(find.text('选好了'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      // 开单阶段不展示追溯码入口
      expect(
        find.byWidgetPredicate((w) =>
            w is TextField && (w.decoration?.hintText ?? '') == '录入 / 扫描追溯码'),
        findsNothing,
      );

      // 完成开单先由服务端流转到待仓库收单，仓库接单后进入拣货阶段。
      await tester.tap(find.text('完成开单'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('销售单'), findsOneWidget);
      expect(find.text('仓库接单'), findsOneWidget);
      await tester.ensureVisible(find.text('仓库接单'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('仓库接单'));
      await tester.pump(const Duration(milliseconds: 400));
      // 拣货阶段：同一行展示追溯码录入框与图标+「扫码」，不再出现「连续」入口
      expect(
        find.byWidgetPredicate((w) =>
            w is TextField && (w.decoration?.hintText ?? '') == '录入 / 扫描追溯码'),
        findsOneWidget,
      );
      expect(find.text('连续'), findsNothing);
      expect(find.text('追溯码'), findsNothing, reason: '录入框内不再重复展示前置图标与「追溯码」字样');

      // 未录追溯码：完成拣货被拦截并红框闪烁到追溯码
      await tester.ensureVisible(find.text('完成拣货'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('完成拣货'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('完成配送'), findsNothing);
      expect(
        find.byWidgetPredicate((w) =>
            w is DecoratedBox &&
            w.key.toString().contains('zx-doc-flash-trace:')),
        findsOneWidget,
      );
      await tester.pump(const Duration(milliseconds: 2500));

      Future<void> scanTrace(String code) async {
        await tester.ensureVisible(find.text('扫码'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('扫码'));
        await tester.pump(const Duration(milliseconds: 350));
        // 扫码先走统一 Hub 相机能力（测试环境返回不可用）再弹出底部手动兜底；
        // 多 pump 一次让异步能力结果与底部弹层路由都完成构建。
        await tester.pump(const Duration(milliseconds: 350));
        final field = find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.hintText == '录入 / 扫描条码');
        expect(field, findsOneWidget);
        // 扫码兜底输入框也使用全局 ZxScanInput，边框/圆角/底色不再各页一套。
        final scanInput = find.byType(ZxScanInput).last;
        expect(scanInput, findsOneWidget);
        final inputFrame = tester.widget<Container>(find
            .descendant(
              of: scanInput,
              matching: find.byType(Container),
            )
            .first);
        expect(inputFrame.constraints?.maxHeight, 48);
        final inputDecoration = inputFrame.decoration! as BoxDecoration;
        expect(inputDecoration.borderRadius, BorderRadius.circular(12));
        expect(
          (inputDecoration.border! as Border).top.color,
          const Color(0xFFE5E5E5),
        );
        await tester.enterText(field, code);
        await tester.tap(find.text('确认'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        // 底部弹层退场需要动画结束后再一帧从树中移除，避免残留 TextField 影响断言。
        await tester.pump(const Duration(milliseconds: 50));
      }

      // 扫码录入第一条追溯码，直接显示在框内
      await scanTrace('TR-20261223-001');
      expect(find.text('TR-20261223-001'), findsOneWidget);
      // 追溯码是唯一需要严格去重的场景：重复录入不生成第二个胶囊。
      await scanTrace('TR-20261223-001');
      expect(find.text('TR-20261223-001'), findsOneWidget);

      // 多条追溯码：默认折叠单行，下拉箭头展开全部
      await scanTrace('TR-20261223-002');
      expect(find.text('TR-20261223-002'), findsOneWidget);
      expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
      final arrowRot = find.ancestor(
          of: find.byIcon(Icons.keyboard_arrow_down),
          matching: find.byType(AnimatedRotation));
      expect(tester.widget<AnimatedRotation>(arrowRot).turns, 0);
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.widget<AnimatedRotation>(arrowRot).turns, 0.5);
      await tester.tap(find.text('×').last);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('TR-20261223-002'), findsNothing);

      // 录码后可完成拣货，追溯码随行带入配送阶段
      await tester.tap(find.text('完成拣货'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('配送派单'), findsOneWidget);
      expect(find.text('TR-20261223-001'), findsOneWidget);
      // 配送阶段仅查看已录入追溯码，不可继续编辑/删除或扫码录入。
      expect(
        find.byWidgetPredicate((w) =>
            w is TextField && (w.decoration?.hintText ?? '') == '录入 / 扫描追溯码'),
        findsNothing,
      );
      expect(find.text('×'), findsNothing);

      // 配送派单 → 开始配送 → 完成配送 → 统一收银台。
      await tester.tap(find.text('配送派单'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('开始配送'), findsOneWidget);
      await tester.tap(find.text('开始配送'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('完成配送'), findsOneWidget);
      await tester.tap(find.text('完成配送'));
      await tester.pumpAndSettle();
      expect(find.text('收银台'), findsOneWidget);
      expect(find.textContaining('收款 ¥'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('销售开单：连续扫码选择商品允许重复条码并累加数量', (tester) async {
      _setView(tester);
      final h = ZxTradeHarness();
      final calls = <MethodCall>[];
      const scanChannel = MethodChannel('com.zhixiang.zxform_engine/platform');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(scanChannel, (call) async {
        calls.add(call);
        if (call.method == 'scan') {
          return <String, dynamic>{
            'codes': <String>['6901028075380', '6901028075380'],
          };
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(scanChannel, null));
      await tester
          .pumpWidget(const MaterialApp(home: ZxDocPage(docKey: 'sale_order')));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.ensureVisible(find.text('扫码'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('扫码'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }

      final scanCall = calls.firstWhere((c) => c.method == 'scan');
      final args = Map<String, dynamic>.from(scanCall.arguments as Map);
      expect(args['continuous'], isTrue);
      expect(args['dedupe'], isFalse, reason: '商品条码连续扫码不能沿用追溯码的永久去重');
      expect(find.text('1 项'), findsOneWidget,
          reason: '同一条码重复扫描应累加数量，不生成第二行商品');
      expect(
        find.byWidgetPredicate(
            (w) => w is EditableText && w.controller.text == '2'),
        findsOneWidget,
      );
      expect(
          h.sender.requests
              .where((r) => r.path == '/api/admin/products/by-barcode'),
          hasLength(2));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('销售开单：有效期按商品关联并在商品行录入', (tester) async {
      _setView(tester);
      await tester.pumpWidget(const MaterialApp(
        locale: Locale('zh', 'CN'),
        supportedLocales: [Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ZxDocPage(docKey: 'sale_order'),
      ));
      await tester.pump(const Duration(milliseconds: 600));

      await tester.ensureVisible(find.text('添加商品'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('添加商品'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('飞天茅台 53度 2026年 原箱').last);
      await tester.pump();
      await tester.tap(find.text('选好了'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      // 开单阶段不显示有效期，也不在表单顶部放独立有效期栏
      expect(find.text('有效期至'), findsNothing);

      await tester.tap(find.text('完成开单'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('销售单'), findsOneWidget);
      // 待仓库收单 → 仓库接单进入拣货阶段后，商品行有效期才可编辑。
      await tester.ensureVisible(find.text('仓库接单'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('仓库接单'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('有效期至'), findsOneWidget);
      expect(find.text('请选择'), findsOneWidget);

      await tester.ensureVisible(find.text('有效期至'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('有效期至'));
      await tester.pumpAndSettle();
      expect(find.text('取消'), findsOneWidget);
      expect(find.text('确定'), findsOneWidget);
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();

      final now = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final today = '${now.year}-${two(now.month)}-${two(now.day)}';
      expect(find.text(today), findsNWidgets(2));
      expect(find.text('请选择'), findsNothing);
      // 排空开单成功提示的定时器
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('销售开单：配送方式行内下拉覆盖不顶行 + 物流字段联动', (tester) async {
      _setView(tester);
      await tester
          .pumpWidget(const MaterialApp(home: ZxDocPage(docKey: 'sale_order')));
      await tester.pump(const Duration(milliseconds: 600));
      final dateY = tester.getTopLeft(find.text('单据日期')).dy;
      await tester.tap(find.text('配送方式'));
      await tester.pump(const Duration(milliseconds: 250));
      // 行内下拉覆盖在后续行之上，不把单据日期顶下去
      expect(tester.getTopLeft(find.text('单据日期')).dy, dateY);
      expect(find.text('物流配送'), findsOneWidget);
      await tester.tap(find.text('物流配送'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('到店自提'), findsNothing);
      expect(find.text('配送费'), findsOneWidget);
      expect(find.text('物流单号'), findsOneWidget);
      await tester.tap(find.text('配送方式'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.text('送货上门'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('配送费'), findsNothing);
      expect(find.text('物流单号'), findsNothing);
    });

    testWidgets('销售开单：日期选择使用正规中文日历', (tester) async {
      _setView(tester);
      await tester.pumpWidget(const MaterialApp(
        locale: Locale('zh', 'CN'),
        supportedLocales: [Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ZxDocPage(docKey: 'sale_order'),
      ));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('单据日期'));
      await tester.pumpAndSettle();
      expect(find.text('取消'), findsOneWidget);
      expect(find.text('确定'), findsOneWidget);
      expect(find.text('Cancel'), findsNothing);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
    });

    testWidgets('收银台/付款单/采购入库主操作校验与加载文案', (tester) async {
      _setView(tester);
      await tester.pumpWidget(
          const MaterialApp(home: ZxDocPage(docKey: 'sale_receipt')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('收银中'), findsOneWidget);
      await tester.tap(find.text('收款 ¥0.00'));
      await tester.pump(const Duration(milliseconds: 300));
      final cashierFlash = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('zx-doc-flash-products')),
      );
      expect((cashierFlash.decoration as BoxDecoration).border, isNotNull);
      expect(find.text('请选择收款客户'), findsNothing);
      await tester.pump(const Duration(seconds: 2));

      await tester.pumpWidget(
          const MaterialApp(home: ZxDocPage(docKey: 'pur_payment')));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('确认付款'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('请选择供应商'), findsWidgets);
      await tester.pump(const Duration(seconds: 2));

      await tester.pumpWidget(
          const MaterialApp(home: ZxDocPage(docKey: 'pur_inbound')));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('完成入库'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
          find.byKey(const ValueKey('zx-doc-flash-products')), findsOneWidget);
      expect(find.text('请至少添加一个商品'), findsNothing);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('分享单据弹层：链接/二维码/有效期/提取码/客户确认回执/微信卡片', (tester) async {
      _setView(tester);
      await tester
          .pumpWidget(const MaterialApp(home: ZxDocPage(docKey: 'sale_order')));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('分享'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('分享单据'), findsOneWidget);
      expect(find.text('单据二维码'), findsOneWidget);
      expect(find.text('链接有效期'), findsOneWidget);
      expect(find.text('半年'), findsOneWidget);
      expect(find.text('1年'), findsOneWidget);
      expect(find.text('永久'), findsOneWidget);
      expect(find.text('需要提取码'), findsOneWidget);
      expect(find.text('允许客户确认回执'), findsOneWidget);
      expect(find.text('微信分享卡片'), findsOneWidget);
      expect(find.text('分享到微信 / 系统'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);
      expect(find.text('预览客户页面 ›'), findsOneWidget);
      // 切换有效期 chip
      await tester.tap(find.text('永久'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('分享单据'), findsNothing);
    });

    testWidgets('右上角三点 → 打印下拉菜单', (tester) async {
      const platformChannel =
          MethodChannel('com.zhixiang.zxform_engine/platform');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(platformChannel, (call) async {
        throw PlatformException(code: 'PRINT_FAILED', message: '打印服务不可用');
      });
      addTearDown(
          () => messenger.setMockMethodCallHandler(platformChannel, null));
      _setView(tester);
      await tester
          .pumpWidget(const MaterialApp(home: ZxDocPage(docKey: 'sale_order')));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('蓝牙打印'), findsOneWidget);
      expect(find.text('电脑打印'), findsOneWidget);
      expect(find.text('云打印'), findsOneWidget);
      expect(find.text('云盒打印'), findsOneWidget);
      expect(find.text('打印预览'), findsOneWidget);
      await tester.tap(find.text('打印预览'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      // printer.print 经统一 Hub 异步调用平台通道；等待对话框收起 + 平台调用完成。
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('打印预览'), findsNothing);
      // 第一版打印已接真实 printer.print 平台能力；测试环境无平台通道时展示真实失败原因。
      expect(find.textContaining('打印服务不可用'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('右上角打印弹窗点击空白处自动收起', (tester) async {
      _setView(tester);
      await tester
          .pumpWidget(const MaterialApp(home: ZxDocPage(docKey: 'sale_order')));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('蓝牙打印'), findsOneWidget);
      expect(find.byKey(const ValueKey('quick-print-barrier')), findsOneWidget);

      // 点击菜单外的任意空白区域（页面左侧中部）应立即收起。
      await tester.tapAt(const Offset(80, 320));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('蓝牙打印'), findsNothing);
      expect(find.text('打印预览'), findsNothing);
      expect(find.byKey(const ValueKey('quick-print-barrier')), findsNothing);

      // 再次打开后点击屏幕另一处空白（底部右侧）同样收起。
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('蓝牙打印'), findsOneWidget);
      await tester.tapAt(const Offset(370, 800));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('蓝牙打印'), findsNothing);

      // 点击菜单自身空白边距也不误触打印项，直接收起。
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final menuRect =
          tester.getRect(find.byKey(const ValueKey('quick-print-menu')));
      await tester.tapAt(Offset(menuRect.center.dx, menuRect.top + 1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('蓝牙打印'), findsNothing);
    });
  });

  group('生产文案清理（H5 没有的本地/演示字样不进入页面）', () {
    testWidgets('开单页 / 通用表单页 / 商品详情页无本地字样', (tester) async {
      _setView(tester);
      await tester
          .pumpWidget(const MaterialApp(home: ZxDocPage(docKey: 'sale_order')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.textContaining('本地'), findsNothing);
      expect(find.textContaining('演示'), findsNothing);

      await tester.pumpWidget(
          const MaterialApp(home: ZxFormView(formKey: 'inventory.adjust')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.textContaining('本地'), findsNothing);
      expect(find.textContaining('演示'), findsNothing);

      await tester.pumpWidget(MaterialApp(
          home: ZxProductDetailPage(
              productId: '20001', api: fixtureMasterApi())));
      await tester.pump(const Duration(milliseconds: 1200));
      expect(find.textContaining('本地'), findsNothing);
      expect(find.textContaining('演示'), findsNothing);
    });
  });
  group('订单详情页面级对齐（H5 pages/orders/order-detail.vue）', () {
    testWidgets('订单详情：标题/状态/流程/只读字段/底部动作与返回', (tester) async {
      _setView(tester);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(ctx).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ZxOrderDetailPage(
                      orderNo: 'ORD202612230001',
                      api: fixtureOrderApi(),
                    ),
                  ),
                ),
                child: const Text('打开订单'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('打开订单'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pumpAndSettle();

      expect(find.text('销售开单详情'), findsOneWidget);
      expect(find.text('待确认 · 已保存'), findsOneWidget);
      // 四步流程
      for (final label in [
        '业务员',
        '仓管员',
        '配送员',
        '财务',
        '开单',
        '拣货录入',
        '配送',
        '收款'
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('默认门店'), findsOneWidget);
      expect(find.text('张先生'), findsOneWidget);
      expect(find.text('送货上门'), findsOneWidget);
      expect(find.text('2026-12-23'), findsOneWidget);
      // 真实 /api/admin/orders/:orderNo 不返回 expectedDate：交货日期如实显示占位。
      expect(find.text('请选择'), findsOneWidget);
      expect(find.text('2026-12-24'), findsNothing);
      // 商品明细只读，不显示添加/扫码/追溯码/有效期
      expect(find.text('2 项'), findsOneWidget);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsOneWidget);
      expect(find.text('农夫山泉 550ml×24'), findsOneWidget);
      expect(find.text('¥25'), findsOneWidget);
      expect(find.text('¥27'), findsWidgets);
      expect(find.text('添加商品'), findsNothing);
      expect(find.text('扫码'), findsNothing);
      expect(find.text('有效期至'), findsNothing);
      // 备注、税率、汇总
      expect(find.text('客户要求上午送达'), findsNothing);
      expect(find.text('请输入备注信息（选填）'), findsOneWidget);
      expect(find.text('不含税'), findsOneWidget);
      expect(find.text('商品总额'), findsOneWidget);
      // 锁定态：H5 .fr-arrow / .toggle-switch display:none
      final infoArrows = find.descendant(
          of: find.byType(AnimatedRotation),
          matching: find.byIcon(Icons.chevron_right));
      expect(infoArrows, findsNothing);
      expect(find.byKey(const ValueKey('doc-tax-switch')), findsNothing);
      // 底部动作：修改 / 完成开单 / 分享
      expect(find.text('修改'), findsOneWidget);
      expect(find.text('完成开单'), findsOneWidget);
      expect(find.text('分享'), findsOneWidget);
      expect(find.text('保存'), findsNothing);

      // 修改 / 完成开单：只读详情，不发写请求、不写本地草稿、不自动返回
      await tester.tap(find.text('修改'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('当前为只读详情，不支持修改'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));

      await tester.tap(find.text('完成开单'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('当前为只读详情，不支持修改'), findsOneWidget);
      expect(find.text('销售开单详情'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();
      expect(find.text('销售开单详情'), findsOneWidget);
      expect(find.text('打开订单'), findsNothing);
    });

    testWidgets('订单详情：编辑态仍保留表单箭头与含税开关', (tester) async {
      _setView(tester);
      await tester
          .pumpWidget(const MaterialApp(home: ZxDocPage(docKey: 'sale_order')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('doc-tax-switch')), findsOneWidget);
      final infoArrows = find.descendant(
          of: find.byType(AnimatedRotation),
          matching: find.byIcon(Icons.chevron_right));
      expect(infoArrows, findsNWidgets(2));
    });

    testWidgets('订单详情：已完成订单状态与空单号处理', (tester) async {
      _setView(tester);
      await tester.pumpWidget(MaterialApp(
        home: ZxOrderDetailPage(
          orderNo: 'ORD202612230002',
          api: fixtureOrderApi(),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pumpAndSettle();
      expect(find.text('销售开单详情'), findsOneWidget);
      expect(find.text('已确认 · 已保存'), findsOneWidget);
      expect(find.text('兴盛超市'), findsOneWidget);
      expect(find.text('1 项'), findsOneWidget);
      expect(find.text('可口可乐 330ml×24'), findsOneWidget);

      await tester.pumpWidget(MaterialApp(
        home: ZxOrderDetailPage(
          orderNo: '',
          api: fixtureOrderApi(),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('销售开单详情'), findsOneWidget);
      expect(find.text('缺少单据编号'), findsOneWidget);

      await tester.pumpWidget(MaterialApp(
        home: ZxOrderDetailPage(
          orderNo: 'ORD-NOT-FOUND',
          api: fixtureOrderApi(),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('销售开单详情'), findsOneWidget);
      expect(find.text('单据不存在或已失效'), findsOneWidget);
      expect(find.text('单据详情加载失败'), findsNothing);
    });
  });
}
