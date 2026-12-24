/// 原生「退货单」页面级对齐测试（H5 `pages/sales/returns.vue` +
/// `create-sale.vue` 的 sale_return / pur_return 分支）。
///
/// 已按业主裁定修正 H5 逻辑错误：去掉顶部重复的「关联原单」行；
/// 先选客户/供应商，再在下方关联具体单据（销售退货只列销售单，采购退货只列采购订单），
/// 选中后将该单据商品带入商品明细。

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/render/zx_doc_page.dart';
import 'package:zxform_engine/src/render/zx_form_primitives.dart';
import 'package:zxform_engine/src/render/zx_theme.dart';
import 'package:zxform_engine/src/form/doc_flow_stage_store.dart';
import 'package:zxform_engine/src/sync/sync_service.dart';

import 'support/zx_trade_fixture.dart';


Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 280));
  await tester.pump(const Duration(milliseconds: 280));
}

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpReturns(
  WidgetTester tester, {
  String docKey = 'sale_return',
}) async {
  await tester.pumpWidget(MaterialApp(home: ZxDocPage(docKey: docKey)));
  await tester.pump(const Duration(milliseconds: 700));
}

Future<void> _pickParty(
    WidgetTester tester, String rowLabel, String party) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  await tester.ensureVisible(find.text(rowLabel));
  await tester.pump(const Duration(milliseconds: 150));
  await tester.tap(find.text(rowLabel));
  await tester.pump(const Duration(milliseconds: 260));
  await tester.ensureVisible(find.text(party).last);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(find.text(party).last);
  await _settle(tester);
}

Future<void> _pickSource(
    WidgetTester tester, String rowLabel, String optionText) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  await tester.ensureVisible(find.text(rowLabel));
  await tester.pump(const Duration(milliseconds: 150));
  await tester.tap(find.text(rowLabel));
  await tester.pump(const Duration(milliseconds: 260));
  await tester.ensureVisible(find.text(optionText));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(find.text(optionText));
  await _settle(tester);
}

void main() {
  setUp(() {
    zxDocFlowStages.clear();
    ZxTradeHarness();
  });
  tearDown(() {
    ZxSyncBootstrap.resetForTest();
  });

  group('退货单页面级对齐（H5 pages/sales/returns）', () {
    testWidgets('销售退货：分组 tabs、客户在上/关联销售单在下、字段与应收汇总', (tester) async {
      _setView(tester);
      await _pumpReturns(tester);

      expect(find.text('销售退货'), findsNWidgets(2)); // 标题 + 当前 tab
      expect(find.text('采购退货'), findsOneWidget);
      expect(find.text('待退款 · 编辑中'), findsOneWidget);
      expect(find.byKey(const ValueKey('returns-tab-sale_return')),
          findsOneWidget);
      expect(
          find.byKey(const ValueKey('returns-tab-pur_return')), findsOneWidget);
      final activeTabText = tester.widget<Text>(find.descendant(
          of: find.byKey(const ValueKey('returns-tab-sale_return')),
          matching: find.byType(Text)));
      expect(activeTabText.style?.color, ZxColors.primary);
      expect(activeTabText.style?.fontWeight, FontWeight.w600);

      // 共享壳层：门店卡 + 已去掉顶部「关联原单」
      expect(find.text('当前门店'), findsOneWidget);
      expect(find.text('默认门店'), findsNWidgets(2)); // 门店卡 + 退货仓库
      expect(find.textContaining('关联原单'), findsNothing);
      // 客户在上，关联销售单在下
      expect(find.text('客户'), findsOneWidget);
      expect(find.text('关联销售单'), findsOneWidget);
      expect(
        tester.getRect(find.text('客户')).top <
            tester.getRect(find.text('关联销售单')).top,
        isTrue,
      );
      expect(find.text('请选择客户'), findsOneWidget);
      expect(find.text('请选择销售单'), findsOneWidget);
      expect(find.text('关联采购订单'), findsNothing);
      expect(find.text('供应商'), findsNothing);
      // 退货原因 / 退货仓库
      expect(find.text('退货原因'), findsOneWidget);
      expect(find.text('请选择'), findsOneWidget);
      expect(find.text('退货仓库'), findsOneWidget);
      // 商品明细空态
      expect(find.text('商品明细'), findsOneWidget);
      expect(find.text('0 项'), findsOneWidget);
      expect(find.text('暂无商品'), findsOneWidget);
      expect(find.byType(ZxEsBoxIcon), findsOneWidget);
      // 备注、应收金额、底栏
      expect(find.text('备注'), findsOneWidget);
      expect(find.text('金额汇总'), findsOneWidget);
      expect(find.text('商品总额'), findsOneWidget);
      expect(find.text('应收金额'), findsOneWidget);
      expect(find.text('应付金额'), findsNothing);
      expect(find.text('保存'), findsOneWidget);
      expect(find.text('分享'), findsOneWidget);
      expect(find.text('完成开单'), findsNothing);
    });

    testWidgets('销售退货：关联销售单只列销售单，选中带出客户与商品明细并随客户切换清理', (tester) async {
      _setView(tester);
      await _pumpReturns(tester);

      // 先选客户（供应商/客户放在上面）
      await _pickParty(tester, '客户', '兴盛超市');
      expect(find.text('兴盛超市'), findsOneWidget);

      // 关联销售单：只列该客户名下的销售单
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.ensureVisible(find.text('关联销售单'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('关联销售单'));
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.text('选择销售单'), findsOneWidget);
      expect(find.text('XS202612230001 ¥75'), findsOneWidget);
      expect(find.text('XS202612230004 ¥150'), findsOneWidget);
      expect(find.textContaining('CG2026'), findsNothing);
      expect(find.textContaining('XS202612230002'), findsNothing);
      await tester.tap(find.text('XS202612230001 ¥75'));
      await _settle(tester);

      expect(find.text('XS202612230001'), findsOneWidget);
      // 选中销售单后：商品明细带入该单商品并展示，应收金额联动
      expect(find.text('1 项'), findsOneWidget);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsWidgets);
      expect(find.text('¥75'), findsWidgets);
      expect(find.text('兴盛超市'), findsOneWidget);

      // 退货原因 + 退货仓库
      await tester.ensureVisible(find.text('退货原因'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('退货原因'));
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.text('质量问题'), findsOneWidget);
      await tester.tap(find.text('质量问题'));
      await _settle(tester);
      expect(find.text('质量问题'), findsOneWidget);

      await tester.ensureVisible(find.text('退货仓库'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('退货仓库'));
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.text('城南分店'), findsOneWidget);
      await tester.tap(find.text('城南分店').last);
      await _settle(tester);
      expect(find.text('城南分店'), findsWidgets);

      // 换成另一张销售单：商品明细替换为对应单据商品，金额联动
      await _pickSource(tester, '关联销售单', 'XS202612230004 ¥150');
      expect(find.text('XS202612230004'), findsOneWidget);
      expect(find.text('1 项'), findsOneWidget);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsWidgets);
      expect(find.text('¥150'), findsWidgets);

      // 切换客户：原关联单据不属于新客户，自动清理关联单据与商品，避免错退
      await _pickParty(tester, '客户', '便民小店');
      expect(find.text('便民小店'), findsOneWidget);
      expect(find.text('请选择销售单'), findsOneWidget);
      expect(find.text('0 项'), findsOneWidget);
      expect(find.text('暂无商品'), findsOneWidget);
      expect(find.text('XS202612230004'), findsNothing);
    });

    testWidgets('采购退货：供应商在上/关联采购订单在下，只列采购订单并带出商品与应付金额', (tester) async {
      _setView(tester);
      await _pumpReturns(tester, docKey: 'pur_return');

      expect(find.text('采购退货'), findsNWidgets(2));
      expect(find.text('销售退货'), findsOneWidget);
      expect(find.text('待退款 · 编辑中'), findsOneWidget);
      expect(find.textContaining('关联原单'), findsNothing);
      expect(find.text('供应商'), findsOneWidget);
      expect(find.text('关联采购订单'), findsOneWidget);
      expect(
        tester.getRect(find.text('供应商')).top <
            tester.getRect(find.text('关联采购订单')).top,
        isTrue,
      );
      expect(find.text('请选择供应商'), findsOneWidget);
      expect(find.text('请选择采购订单'), findsOneWidget);
      expect(find.text('关联销售单'), findsNothing);
      expect(find.text('客户'), findsNothing);
      expect(find.text('退货原因'), findsOneWidget);
      expect(find.text('退货仓库'), findsOneWidget);
      expect(find.text('0 项'), findsOneWidget);
      expect(find.text('应收金额'), findsNothing);
      expect(find.text('金额汇总'), findsOneWidget);
      expect(find.text('商品总额'), findsOneWidget);
      expect(find.text('应付金额'), findsOneWidget);
      final payableText = tester.widget<Text>(find.text('应付金额'));
      expect(payableText.data, '应付金额');

      // 先选供应商
      await _pickParty(tester, '供应商', '杭州华商供应链有限公司');
      expect(find.text('杭州华商供应链有限公司'), findsOneWidget);

      // 关联采购订单只列采购订单，不含销售单
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.ensureVisible(find.text('关联采购订单'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('关联采购订单'));
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.text('选择采购订单'), findsOneWidget);
      expect(find.text('CG202612230001 ¥180'), findsOneWidget);
      expect(find.text('CG202612220003 ¥150'), findsOneWidget);
      expect(find.text('CG202612200007 ¥75'), findsOneWidget);
      expect(find.text('CG202612210005 ¥30'), findsNothing); // DRAFT 排除
      expect(find.textContaining('XS2026'), findsNothing);
      expect(find.textContaining('CG202612230002'), findsNothing);
      await tester.tap(find.text('CG202612230001 ¥180'));
      await _settle(tester);

      expect(find.text('CG202612230001'), findsOneWidget);
      expect(find.text('1 项'), findsOneWidget);
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsWidgets);
      expect(find.text('¥180'), findsWidgets);
      expect(find.text('杭州华商供应链有限公司'), findsOneWidget);

      // 切换供应商：清理旧关联单据与商品
      await _pickParty(tester, '供应商', '义乌百汇商贸有限公司');
      expect(find.text('义乌百汇商贸有限公司'), findsOneWidget);
      expect(find.text('请选择采购订单'), findsOneWidget);
      expect(find.text('0 项'), findsOneWidget);
      expect(find.text('CG202612230001'), findsNothing);
    });

    testWidgets('退货单关联原单候选过滤不可退状态并保留有效原单', (tester) async {
      _setView(tester);
      await _pumpReturns(tester);

      // 销售退货：张先生 REJECTED 驳回单不进候选，PARTIAL 可退
      await _pickParty(tester, '客户', '张先生');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.ensureVisible(find.text('关联销售单'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('关联销售单'));
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.text('选择销售单'), findsOneWidget);
      expect(find.text('XS202612230003 ¥50'), findsOneWidget);
      expect(find.text('XS202612210010 ¥9'), findsNothing); // REJECTED
      await tester.tap(find.text('XS202612230003 ¥50'));
      await _settle(tester);

      // 销售退货：赵女士 VOIDED 作废单不进候选，候选为空
      await _pickParty(tester, '客户', '赵女士');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.ensureVisible(find.text('关联销售单'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('关联销售单'));
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.text('该客户暂无可关联销售单'), findsOneWidget);
      expect(find.textContaining('XS202612210009'), findsNothing); // VOIDED
      await tester.tapAt(const Offset(5, 5));
      await _settle(tester);

      // 切到采购退货：杭州华商 DRAFT 草稿单排除，PENDING/PARTIAL/CONFIRMED 保留
      await tester
          .ensureVisible(find.byKey(const ValueKey('returns-tab-pur_return')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('returns-tab-pur_return')));
      await tester.pump(const Duration(milliseconds: 350));
      await _pickParty(tester, '供应商', '杭州华商供应链有限公司');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.ensureVisible(find.text('关联采购订单'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('关联采购订单'));
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.text('CG202612230001 ¥180'), findsOneWidget);
      expect(find.text('CG202612220003 ¥150'), findsOneWidget);
      expect(find.text('CG202612200007 ¥75'), findsOneWidget);
      expect(find.text('CG202612210005 ¥30'), findsNothing); // DRAFT
      await tester.tap(find.text('CG202612230001 ¥180'));
      await _settle(tester);

      // 义乌百汇：CANCELLED/VOIDED 排除，APPROVED/COMPLETED 保留
      await _pickParty(tester, '供应商', '义乌百汇商贸有限公司');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.ensureVisible(find.text('关联采购订单'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('关联采购订单'));
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.text('CG202612230002 ¥90'), findsOneWidget);
      expect(find.text('CG202612220004 ¥60'), findsOneWidget);
      expect(find.text('CG202612210006 ¥45'), findsNothing); // CANCELLED
      expect(find.text('CG202612190008 ¥120'), findsNothing); // VOIDED
    });

    testWidgets('销售退货/采购退货分组切换重置数据', (tester) async {
      _setView(tester);
      await _pumpReturns(tester);

      await _pickParty(tester, '客户', '便民小店');
      await _pickSource(tester, '关联销售单', 'XS202612230002 ¥27');
      expect(find.text('1 项'), findsOneWidget);
      expect(find.text('XS202612230002'), findsOneWidget);

      await tester
          .ensureVisible(find.byKey(const ValueKey('returns-tab-pur_return')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('returns-tab-pur_return')));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('采购退货'), findsNWidgets(2));
      expect(find.text('供应商'), findsOneWidget);
      expect(find.text('请选择供应商'), findsOneWidget);
      expect(find.text('关联采购订单'), findsOneWidget);
      expect(find.text('请选择采购订单'), findsOneWidget);
      expect(find.text('0 项'), findsOneWidget);
      expect(find.text('便民小店'), findsNothing);
      expect(find.text('XS202612230002'), findsNothing);

      await tester
          .ensureVisible(find.byKey(const ValueKey('returns-tab-sale_return')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('returns-tab-sale_return')));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('销售退货'), findsNWidgets(2));
      expect(find.text('客户'), findsOneWidget);
      expect(find.text('请选择客户'), findsOneWidget);
      expect(find.text('请选择销售单'), findsOneWidget);
      expect(find.text('0 项'), findsOneWidget);
    });
  });
}
