/// 原生「收付款开单」页面级对齐测试（H5 `pages/sales/settlement.vue` +
/// `create-sale.vue` 的 sale_receipt / pur_payment 分支）。
///
/// 已按业主裁定修正 H5 逻辑错误：移除「关联销售单 / 关联采购订单」行，
/// 选择客户/供应商后拉取其名下全部应收/应付款进入「待核销单据」。

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/render/zx_doc_page.dart';
import 'package:zxform_engine/src/render/zx_form_primitives.dart';
import 'package:zxform_engine/src/render/zx_theme.dart';
import 'package:zxform_engine/src/form/doc_flow_stage_store.dart';
import 'package:zxform_engine/src/sync/sync_service.dart';

import 'support/zx_trade_fixture.dart';


void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpSettlement(
  WidgetTester tester, {
  String docKey = 'sale_receipt',
  String? sourceBill,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: ZxDocPage(docKey: docKey, sourceBill: sourceBill),
  ));
  await tester.pump(const Duration(milliseconds: 700));
}

Future<void> _pickParty(WidgetTester tester, String label, String party) async {
  await tester.ensureVisible(find.text(label));
  await tester.pump(const Duration(milliseconds: 150));
  await tester.tap(find.text(label));
  await tester.pump(const Duration(milliseconds: 260));
  await tester.ensureVisible(find.text(party).last);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(find.text(party).last);
  await tester.pumpAndSettle();
}

Finder _editableOf(Key key) =>
    find.descendant(of: find.byKey(key), matching: find.byType(EditableText));

void main() {
  setUp(() {
    zxDocFlowStages.clear();
    ZxTradeHarness();
  });
  tearDown(() {
    ZxSyncBootstrap.resetForTest();
  });

  group('收付款开单页面级对齐（H5 pages/sales/settlement）', () {
    testWidgets('收款单：分组 tabs、字段、核销空态纯立方体图标与汇总底栏', (tester) async {
      _setView(tester);
      await _pumpSettlement(tester);

      // 页头 + 收款单/付款单分组
      expect(find.text('收款单'), findsNWidgets(2)); // 标题 + 当前 tab
      expect(find.byKey(const ValueKey('settlement-tab-sale_receipt')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('settlement-tab-pur_payment')),
          findsOneWidget);
      expect(find.text('付款单'), findsOneWidget);
      final activeTabText = tester.widget<Text>(find.descendant(
          of: find.byKey(const ValueKey('settlement-tab-sale_receipt')),
          matching: find.byType(Text)));
      expect(activeTabText.style?.color, ZxColors.primary);
      expect(activeTabText.style?.fontWeight, FontWeight.w600);
      // 共享壳层：门店卡、无关联原单行、三行信息卡
      expect(find.text('当前门店'), findsOneWidget);
      expect(find.text('默认门店'), findsOneWidget);
      expect(find.text('关联销售单'), findsNothing);
      expect(find.text('关联采购订单'), findsNothing);
      expect(find.text('收款客户'), findsOneWidget);
      expect(find.text('请选择客户'), findsOneWidget);
      expect(find.text('收款方式'), findsOneWidget);
      expect(find.text('现金'), findsOneWidget);
      expect(find.text('收款日期'), findsOneWidget);
      // 待核销空态：纯立方体线框图标（禁止旧 Material 图标）
      expect(find.text('待核销单据'), findsOneWidget);
      expect(find.text('0/0'), findsOneWidget);
      expect(find.text('暂无可核销单据'), findsOneWidget);
      expect(find.byType(ZxEsBoxIcon), findsOneWidget);
      expect(find.byIcon(Icons.inventory_2_outlined), findsNothing);
      expect(
          tester.getSize(find.byType(ZxEsBoxIcon)), const Size(47.84, 47.84));
      // 金额卡 / 备注 / 汇总 / 底栏
      expect(find.text('收款金额'), findsOneWidget);
      expect(find.text('付款金额'), findsNothing);
      expect(find.text('0'), findsOneWidget); // 初始金额 0
      expect(find.text('备注'), findsOneWidget);
      expect(find.text('金额汇总'), findsOneWidget);
      expect(find.text('待核销总额'), findsOneWidget);
      expect(find.text('本次核销'), findsOneWidget);
      expect(find.text('实收金额'), findsOneWidget);
      expect(find.text('实付金额'), findsNothing);
      expect(find.text('保存'), findsOneWidget);
      expect(find.text('确认收款'), findsOneWidget);
      expect(find.text('分享'), findsOneWidget);
    });

    testWidgets('收款单：选择客户拉取全部应收，核销同步金额，切换收款方式', (tester) async {
      _setView(tester);
      await _pumpSettlement(tester);

      await _pickParty(tester, '请选择客户', '兴盛超市');
      expect(find.text('兴盛超市'), findsOneWidget);
      // 兴盛超市名下 3 张真实应收销售单进入待核销（已完成单过滤）
      expect(find.text('0/3'), findsOneWidget);
      expect(find.text('销售单 XS202612230001'), findsOneWidget);
      expect(find.text('销售单 XS202612230004'), findsOneWidget);
      expect(find.text('销售单 XS202612220008'), findsOneWidget);
      expect(find.text('销售单 XS202612200011'), findsNothing); // 已完成
      expect(find.text('销售单 XS202612180014'), findsNothing); // 已完成
      expect(find.text('¥315'), findsOneWidget); // 待核销总额 75+150+90
      expect(find.text('采购订单'), findsNothing);

      // 勾选首张 75 → 本次核销/实收金额/收款金额联动
      await tester.ensureVisible(
          find.byKey(const ValueKey('verify-check-XS202612230001')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester
          .tap(find.byKey(const ValueKey('verify-check-XS202612230001')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('1/3'), findsOneWidget);
      // 汇总区与收款金额显示 75（可能同时出现于输入框）
      expect(find.text('¥75'), findsWidgets);
      final amountInput = tester.widget<EditableText>(
          _editableOf(const ValueKey('settlement-amount-input')));
      expect(amountInput.controller.text, '75');

      // 再次取消勾选 → 核销合计与金额归 0
      await tester
          .tap(find.byKey(const ValueKey('verify-check-XS202612230001')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('0/3'), findsOneWidget);
      expect(
          tester
              .widget<EditableText>(
                  _editableOf(const ValueKey('settlement-amount-input')))
              .controller
              .text,
          '0');

      // 重新勾选并修改核销额为 50 → 收款金额/汇总同步为 50
      await tester
          .tap(find.byKey(const ValueKey('verify-check-XS202612230001')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('1/3'), findsOneWidget);
      await tester.enterText(
          _editableOf(const ValueKey('verify-input-XS202612230001')), '50');
      await tester.pump(const Duration(milliseconds: 200));
      expect(
          tester
              .widget<EditableText>(
                  _editableOf(const ValueKey('settlement-amount-input')))
              .controller
              .text,
          '50');
      expect(find.text('¥50'), findsWidgets);

      // 收款方式行内下拉：选择微信支付
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.ensureVisible(find.text('收款方式'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('收款方式'));
      await tester.pump(const Duration(milliseconds: 220));
      expect(
          find.byKey(const ValueKey('payment-option-WECHAT')), findsOneWidget);
      expect(find.text('银行转账'), findsOneWidget);
      expect(find.text('微信支付'), findsOneWidget);
      expect(find.text('支付宝'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('payment-option-WECHAT')));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('微信支付'), findsOneWidget);
      expect(find.byKey(const ValueKey('payment-option-WECHAT')), findsNothing);
    });

    testWidgets('付款单：字段/金额标签/预付款抵扣/供应商联动全部应付', (tester) async {
      _setView(tester);
      await _pumpSettlement(tester, docKey: 'pur_payment');

      expect(find.text('付款单'), findsNWidgets(2));
      expect(find.text('关联采购订单'), findsNothing);
      expect(find.text('销售单'), findsNothing);
      expect(find.text('供应商'), findsOneWidget);
      expect(find.text('请选择供应商'), findsOneWidget);
      expect(find.text('付款方式'), findsOneWidget);
      expect(find.text('付款日期'), findsOneWidget);
      // 付款金额标签修正（不得再出现收款金额）
      expect(find.text('付款金额'), findsOneWidget);
      expect(find.text('收款金额'), findsNothing);
      // 核销空态纯立方体图标 + 预付款抵扣行 + 汇总字段
      expect(find.text('待核销单据'), findsOneWidget);
      expect(find.text('0/0'), findsOneWidget);
      expect(find.text('暂无可核销单据'), findsOneWidget);
      expect(find.byType(ZxEsBoxIcon), findsOneWidget);
      expect(find.byIcon(Icons.inventory_2_outlined), findsNothing);
      expect(find.text('预付款抵扣'), findsNWidgets(2)); // 行内 + 汇总
      expect(find.text('待核销总额'), findsOneWidget);
      expect(find.text('本次核销'), findsOneWidget);
      expect(find.text('实付金额'), findsOneWidget);
      expect(find.text('实收金额'), findsNothing);
      expect(find.text('保存'), findsOneWidget);
      expect(find.text('确认付款'), findsOneWidget);
      expect(find.text('分享'), findsOneWidget);

      // 选择供应商 → 该供应商名下 3 张真实应付采购订单进入待核销（草稿过滤）
      await _pickParty(tester, '请选择供应商', '杭州华商供应链有限公司');
      expect(find.text('杭州华商供应链有限公司'), findsOneWidget);
      expect(find.text('0/3'), findsOneWidget);
      expect(find.text('采购订单 CG202612230001'), findsOneWidget);
      expect(find.text('采购订单 CG202612220003'), findsOneWidget);
      expect(find.text('采购订单 CG202612200007'), findsOneWidget);
      expect(find.text('采购订单 CG202612210005'), findsNothing); // 草稿
      expect(find.text('销售单'), findsNothing);
      expect(find.text('¥405'), findsOneWidget); // 180+150+75

      // 勾选首张 180 → 本次核销 180 / 实付 180
      await tester.ensureVisible(
          find.byKey(const ValueKey('verify-check-CG202612230001')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester
          .tap(find.byKey(const ValueKey('verify-check-CG202612230001')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('1/3'), findsOneWidget);
      expect(find.text('¥180'), findsWidgets);

      // 预付款抵扣 50 → 汇总抵扣 -¥50、实付 130
      await tester
          .ensureVisible(find.byKey(const ValueKey('settlement-prepay-input')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.enterText(
          _editableOf(const ValueKey('settlement-prepay-input')), '50');
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('-¥50'), findsOneWidget);
      expect(find.text('¥130'), findsWidgets);

      // 付款方式行内下拉
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.ensureVisible(find.text('付款方式'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('付款方式'));
      await tester.pump(const Duration(milliseconds: 220));
      await tester.tap(find.byKey(const ValueKey('payment-option-ALIPAY')));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('支付宝'), findsOneWidget);
    });

    testWidgets('收款单/付款单分组切换重置数据并保留共享壳层', (tester) async {
      _setView(tester);
      await _pumpSettlement(tester);

      await _pickParty(tester, '请选择客户', '便民小店');
      expect(find.text('0/2'), findsOneWidget);
      expect(find.text('销售单 XS202612220006'), findsOneWidget);

      await tester.ensureVisible(
          find.byKey(const ValueKey('settlement-tab-pur_payment')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester
          .tap(find.byKey(const ValueKey('settlement-tab-pur_payment')));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byKey(const ValueKey('settlement-tab-pur_payment')),
          findsOneWidget);
      expect(find.text('付款单'), findsNWidgets(2));
      expect(find.text('供应商'), findsOneWidget);
      expect(find.text('请选择供应商'), findsOneWidget);
      expect(find.text('付款金额'), findsOneWidget);
      expect(find.text('0/0'), findsOneWidget);
      expect(find.text('便民小店'), findsNothing);
      expect(find.text('销售单 XS202612220006'), findsNothing);

      await tester.ensureVisible(
          find.byKey(const ValueKey('settlement-tab-sale_receipt')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester
          .tap(find.byKey(const ValueKey('settlement-tab-sale_receipt')));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('收款单'), findsNWidgets(2));
      expect(find.text('收款客户'), findsOneWidget);
      expect(find.text('0/0'), findsOneWidget);
      expect(find.text('收款金额'), findsOneWidget);
    });

    testWidgets('核销清单过滤已付款/已完成/已作废/已取消/已驳回/草稿状态', (tester) async {
      _setView(tester);
      await _pumpSettlement(tester);

      // 张先生：仅 PARTIAL 销售单可核销，REJECTED 已驳回被过滤
      await _pickParty(tester, '请选择客户', '张先生');
      expect(find.text('0/1'), findsOneWidget);
      expect(find.text('销售单 XS202612230003'), findsOneWidget);
      expect(find.text('销售单 XS202612210010'), findsNothing); // REJECTED

      // 便民小店：PAID 已付款 002 排除，CONFIRMED 006/012 保留
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.ensureVisible(find.text('收款客户'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('收款客户'));
      await tester.pump(const Duration(milliseconds: 260));
      await tester.tap(find.text('便民小店').last);
      await tester.pumpAndSettle();
      expect(find.text('0/2'), findsOneWidget);
      expect(find.text('销售单 XS202612230002'), findsNothing); // PAID
      expect(find.text('销售单 XS202612220006'), findsOneWidget);
      expect(find.text('销售单 XS202612200012'), findsOneWidget);

      // 付款单：杭州华商仅 PENDING/PARTIAL/CONFIRMED 保留（DRAFT 005 排除）
      await tester.ensureVisible(
          find.byKey(const ValueKey('settlement-tab-pur_payment')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester
          .tap(find.byKey(const ValueKey('settlement-tab-pur_payment')));
      await tester.pump(const Duration(milliseconds: 300));
      await _pickParty(tester, '请选择供应商', '杭州华商供应链有限公司');
      expect(find.text('0/3'), findsOneWidget);
      expect(find.text('采购订单 CG202612210005'), findsNothing); // DRAFT

      // 义乌百汇：COMPLETED/CANCELLED/VOIDED 全部排除，仅 APPROVED 0002 保留
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.ensureVisible(find.text('供应商'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('供应商'));
      await tester.pump(const Duration(milliseconds: 260));
      await tester.tap(find.text('义乌百汇商贸有限公司').last);
      await tester.pumpAndSettle();
      expect(find.text('0/1'), findsOneWidget);
      expect(find.text('采购订单 CG202612230002'), findsOneWidget);
      expect(find.text('采购订单 CG202612220004'), findsNothing); // COMPLETED
      expect(find.text('采购订单 CG202612210006'), findsNothing); // CANCELLED
      expect(find.text('采购订单 CG202612190008'), findsNothing); // VOIDED
    });

    testWidgets('source 路由：自动带出往来单位与源单核销，并显示对应流转条', (tester) async {
      _setView(tester);
      await _pumpSettlement(tester,
          docKey: 'sale_receipt', sourceBill: 'XS202612230001');
      // 源单流向：销售四步流转条，不显示分组 tabs
      expect(find.text('业务员'), findsOneWidget);
      expect(find.text('仓管员'), findsOneWidget);
      expect(find.text('配送员'), findsOneWidget);
      expect(find.text('财务'), findsOneWidget);
      expect(find.byKey(const ValueKey('settlement-tab-sale_receipt')),
          findsNothing);
      expect(find.text('兴盛超市'), findsOneWidget);
      expect(find.text('1/3'), findsOneWidget);
      expect(find.text('销售单 XS202612230001'), findsOneWidget);
      expect(
          tester
              .widget<EditableText>(
                  _editableOf(const ValueKey('settlement-amount-input')))
              .controller
              .text,
          '75');

      await tester.pumpWidget(MaterialApp(
        home: ZxDocPage(docKey: 'pur_payment', sourceBill: 'CG202612230001'),
      ));
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.text('采购员'), findsOneWidget);
      expect(find.text('验收'), findsOneWidget);
      expect(find.text('入库'), findsOneWidget);
      expect(find.text('付款'), findsOneWidget);
      expect(find.byKey(const ValueKey('settlement-tab-pur_payment')),
          findsNothing);
      expect(find.text('杭州华商供应链有限公司'), findsOneWidget);
      expect(find.text('1/3'), findsOneWidget);
      expect(find.text('采购订单 CG202612230001'), findsOneWidget);
      expect(find.text('付款金额'), findsOneWidget);
    });
  });
}
