/// 四大开单页 + 商品详情页面级回归断言（对齐 H5 create-sale.vue / product-detail.vue）。

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/form/doc_config.dart';
import 'package:zxform_engine/src/form/form_controller.dart';
import 'package:zxform_engine/src/form/form_templates.dart';
import 'package:zxform_engine/src/form/product_archive_template.dart';
import 'package:zxform_engine/src/pages/zx_main_shell.dart';
import 'package:zxform_engine/src/render/zx_doc_page.dart';
import 'package:zxform_engine/src/render/zx_form_view.dart';
import 'package:zxform_engine/src/render/zx_product_detail_page.dart';

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('四大开单页 docConfig 对齐 H5', () {
    test('按钮文案与字段开关', () {
      final sale = resolveDocConfig('sale_order');
      expect(sale.title, '销售开单');
      expect(sale.actions.map((a) => a.label).toList(), ['保存', '转销售单', '分享']);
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
      expect(purIn.actions.map((a) => a.label).toList(), ['保存', '转付款单', '分享']);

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
      expect(ticket.actions.map((a) => a.label).toList(), ['保存', '转收款单', '分享']);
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
      expect(find.text('当前门店'), findsOneWidget);
      expect(find.text('客户'), findsWidgets);
      expect(find.text('配送方式'), findsOneWidget);
      expect(find.text('金额汇总'), findsOneWidget);
      expect(find.text('保存'), findsOneWidget);
      expect(find.text('转销售单'), findsOneWidget);
      expect(find.text('分享'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward), findsOneWidget);
    });

    testWidgets('收款单：关联销售单 + 收款客户 + 收款方式 + 确认收款', (tester) async {
      _setView(tester);
      await tester.pumpWidget(
          const MaterialApp(home: ZxDocPage(docKey: 'sale_receipt')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('收款单'), findsOneWidget);
      expect(find.text('关联销售单'), findsOneWidget);
      expect(find.text('收款客户'), findsOneWidget);
      expect(find.text('收款方式'), findsOneWidget);
      expect(find.text('待核销单据'), findsOneWidget);
      expect(find.text('确认收款'), findsOneWidget);
      expect(find.text('完成收款'), findsNothing);
    });

    testWidgets('采购开单 / 采购入库 / 付款单 / 采购退货 / 销售单渲染结构', (tester) async {
      _setView(tester);
      await tester
          .pumpWidget(const MaterialApp(home: ZxDocPage(docKey: 'pur_order')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('采购开单'), findsOneWidget);
      expect(find.text('供应商'), findsOneWidget);
      expect(find.text('到货日期'), findsOneWidget);
      expect(find.text('转入库单'), findsOneWidget);

      await tester.pumpWidget(
          const MaterialApp(home: ZxDocPage(docKey: 'pur_inbound')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('采购入库'), findsOneWidget);
      expect(find.text('批次号'), findsOneWidget);
      expect(find.text('到票状态'), findsOneWidget);
      expect(find.text('转付款单'), findsOneWidget);

      await tester.pumpWidget(
          const MaterialApp(home: ZxDocPage(docKey: 'pur_payment')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('付款单'), findsOneWidget);
      expect(find.text('关联采购订单'), findsOneWidget);
      expect(find.text('付款方式'), findsOneWidget);
      expect(find.text('付款日期'), findsOneWidget);
      expect(find.text('预付款抵扣'), findsWidgets);
      expect(find.text('确认付款'), findsOneWidget);

      await tester
          .pumpWidget(const MaterialApp(home: ZxDocPage(docKey: 'pur_return')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('采购退货'), findsOneWidget);
      expect(find.text('供应商'), findsOneWidget);
      expect(find.text('关联原单：请选择'), findsOneWidget);
      expect(find.text('退货原因'), findsOneWidget);
      expect(find.text('应付金额'), findsOneWidget);

      await tester.pumpWidget(
          const MaterialApp(home: ZxDocPage(docKey: 'sale_ticket')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('销售单'), findsOneWidget);
      expect(find.text('转收款单'), findsOneWidget);
    });

    testWidgets('销售退货：关联原单 + 退货原因 + 退货仓库', (tester) async {
      _setView(tester);
      await tester.pumpWidget(
          const MaterialApp(home: ZxDocPage(docKey: 'sale_return')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('销售退货'), findsOneWidget);
      expect(find.text('关联原单：请选择'), findsOneWidget);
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
      await tester.pumpWidget(
          const MaterialApp(home: ZxProductDetailPage(productId: '20001')));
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

    testWidgets('商品详情：单位信息 / 五档价格 / 派生值', (tester) async {
      _setView(tester);
      await tester.pumpWidget(
          const MaterialApp(home: ZxProductDetailPage(productId: '20001')));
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
      await tester.pumpWidget(
          const MaterialApp(home: ZxProductDetailPage(productId: '20001')));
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
      await tester.pumpWidget(
          const MaterialApp(home: ZxProductDetailPage(productId: '20001')));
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
      await tester.pumpWidget(
          const MaterialApp(home: ZxProductDetailPage(productId: '20001')));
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
      await tester.pumpWidget(
          const MaterialApp(home: ZxProductDetailPage(productId: '20001')));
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
          body: ZxProductsPage(onNavigate: paths.add),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));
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
      expect(find.text('选好了'), findsNothing);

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
    });

    testWidgets('开单页「添加商品」进入选择商品页并回填数量', (tester) async {
      _setView(tester);
      await tester
          .pumpWidget(const MaterialApp(home: ZxDocPage(docKey: 'sale_order')));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.ensureVisible(find.text('添加商品'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('添加商品'));
      await tester.pumpAndSettle();
      expect(find.byType(ZxProductsPage), findsOneWidget);
      expect(find.text('选择商品'), findsOneWidget);
      expect(find.text('添加商品'), findsNothing);

      await tester.tap(find.text('可口可乐 330ml×24'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('选好了'));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('销售开单'), findsOneWidget);
      expect(find.text('可口可乐 330ml×24'), findsWidgets);
      await tester.pump(const Duration(seconds: 2));
    });
  });

  group('开单状态流转（对齐 H5 create-sale.vue 双状态机）', () {
    testWidgets('销售开单：未加商品暂存校验 → 保存锁定 → 修改解锁', (tester) async {
      _setView(tester);
      await tester
          .pumpWidget(const MaterialApp(home: ZxDocPage(docKey: 'sale_order')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('待确认 · 编辑中'), findsOneWidget);

      await tester.tap(find.text('保存'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('请先添加商品'), findsOneWidget);
      expect(find.text('待确认 · 编辑中'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));

      // 通过真实选择商品页添加一件商品
      await tester.ensureVisible(find.text('添加商品'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('添加商品'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('农夫山泉 550ml×24'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('选好了'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('保存'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('待确认 · 已保存'), findsOneWidget);
      expect(find.text('修改'), findsOneWidget);
      expect(find.textContaining('已暂存'), findsOneWidget);

      await tester.tap(find.text('修改'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('待确认 · 编辑中'), findsOneWidget);
      expect(find.text('已进入编辑'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('收款单/付款单/采购入库主操作校验与加载文案', (tester) async {
      _setView(tester);
      await tester.pumpWidget(
          const MaterialApp(home: ZxDocPage(docKey: 'sale_receipt')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('编辑中'), findsOneWidget);
      await tester.tap(find.text('确认收款'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('请选择收款客户'), findsOneWidget);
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
      await tester.tap(find.text('转付款单'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('请至少添加一个商品'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('分享单据弹层：链接/二维码/有效期/提取码/在线确认/微信卡片', (tester) async {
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
      expect(find.text('允许客户在线确认'), findsOneWidget);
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
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('打印预览'), findsNothing);
      expect(find.textContaining('打印预览能力待接入'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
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

      await tester.pumpWidget(
          const MaterialApp(home: ZxProductDetailPage(productId: '20001')));
      await tester.pump(const Duration(milliseconds: 1200));
      expect(find.textContaining('本地'), findsNothing);
      expect(find.textContaining('演示'), findsNothing);
    });
  });
}
