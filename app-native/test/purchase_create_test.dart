/// 原生「采购开单」页面级对齐测试（H5 `pages/sales/purchase-create.vue` + `create-sale.vue`）。
///
/// 覆盖 pur_order（采购开单）→ 验收锁定 → pur_inbound（采购入库）→ 付款单跳转。
/// 有效期字段沿用已验收销售开单的原生交互：按商品行录入。

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/render/zx_doc_page.dart';
import 'package:zxform_engine/src/render/zx_form_primitives.dart';
import 'package:zxform_engine/src/form/doc_flow_stage_store.dart';
import 'package:zxform_engine/src/sync/sync_service.dart';

import 'support/zx_trade_fixture.dart';


void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpPurchase(
  WidgetTester tester, {
  String docKey = 'pur_order',
}) async {
  await tester.pumpWidget(MaterialApp(home: ZxDocPage(docKey: docKey)));
  await tester.pump(const Duration(milliseconds: 700));
}

Future<void> _addProduct(WidgetTester tester, String name) async {
  await tester.ensureVisible(find.text('添加商品'));
  await tester.pump(const Duration(milliseconds: 150));
  await tester.tap(find.text('添加商品'));
  await tester.pumpAndSettle();
  expect(find.text('选择商品'), findsOneWidget);
  await tester.ensureVisible(find.text(name).last);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(find.text(name).last);
  await tester.pump();
  await tester.tap(find.text('选好了'));
  await tester.pump();
  // 商品行带入可编辑数量输入框后光标闪烁会持续调度帧，改用定长 pump 收敛。
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _selectSupplier(WidgetTester tester) async {
  await tester.ensureVisible(find.text('请选择供应商'));
  await tester.pump(const Duration(milliseconds: 150));
  await tester.tap(find.text('请选择供应商'));
  await tester.pump(const Duration(milliseconds: 260));
  expect(find.text('选择供应商'), findsOneWidget);
  await tester.tap(find.text('杭州华商供应链有限公司').last);
  await tester.pump(const Duration(milliseconds: 260));
  expect(find.text('杭州华商供应链有限公司'), findsOneWidget);
}

void main() {
  setUp(() {
    zxDocFlowStages.clear();
    ZxTradeHarness();
  });
  tearDown(() {
    ZxSyncBootstrap.resetForTest();
  });

  group('采购开单页面级对齐（H5 pages/sales/purchase-create）', () {
    testWidgets('采购开单：四步流转、页头状态、字段与底部动作', (tester) async {
      _setView(tester);
      await _pumpPurchase(tester);

      // 页头
      expect(find.text('采购开单'), findsOneWidget);
      expect(find.text('待确认 · 编辑中'), findsOneWidget);
      expect(find.byIcon(Icons.more_vert), findsOneWidget);
      // 四步流转：采购员采购单 → 仓管员验收 → 仓管员入库 → 财务付款
      expect(find.text('采购员'), findsOneWidget);
      expect(find.text('仓管员'), findsNWidgets(2));
      expect(find.text('财务'), findsOneWidget);
      for (final step in ['采购单', '验收', '入库', '付款']) {
        expect(find.text(step), findsOneWidget);
      }
      // 门店卡默认选中
      expect(find.text('当前门店'), findsOneWidget);
      expect(find.text('默认门店'), findsOneWidget);
      // 图标行：供应商/单据日期/到货日期
      expect(find.text('供应商'), findsOneWidget);
      expect(find.text('请选择供应商'), findsOneWidget);
      expect(find.text('单据日期'), findsOneWidget);
      expect(find.text('到货日期'), findsOneWidget);
      expect(find.text('配送方式'), findsNothing);
      // 商品与备注/含税/汇总
      expect(find.text('商品明细'), findsOneWidget);
      expect(find.text('0 项'), findsOneWidget);
      expect(find.text('暂无商品'), findsOneWidget);
      // 空态图标：H5 es-box.svg 纯立方体线框，禁止回退为带四角扫描框的 view_in_ar_outlined
      expect(find.byType(ZxEsBoxIcon), findsOneWidget);
      expect(find.byIcon(Icons.view_in_ar_outlined), findsNothing);
      expect(
          tester.getSize(find.byType(ZxEsBoxIcon)), const Size(47.84, 47.84));
      expect(find.text('备注'), findsOneWidget);
      expect(find.text('是否含税'), findsOneWidget);
      expect(find.text('不含税'), findsOneWidget);
      expect(find.text('金额汇总'), findsOneWidget);
      expect(find.text('商品总额'), findsOneWidget);
      expect(find.text('定金金额'), findsOneWidget);
      expect(find.text('剩余尾款'), findsOneWidget);
      // H5 当前采购开单阶段按钮：保存/完成开单/分享（旧的转入库单不再出现）
      expect(find.text('保存'), findsOneWidget);
      expect(find.text('完成开单'), findsOneWidget);
      expect(find.text('分享'), findsOneWidget);
      expect(find.text('转入库单'), findsNothing);
      expect(find.text('转付款单'), findsNothing);
      // 开单阶段尚无批次卡
      expect(find.text('批次号'), findsNothing);
      expect(find.text('到票状态'), findsNothing);
    });

    testWidgets('采购开单：校验、验收锁定、退回与完成验收进入采购入库', (tester) async {
      _setView(tester);
      await _pumpPurchase(tester);

      // 1) 无商品点完成开单：商品卡红框闪烁，不弹黑色提示
      await tester.tap(find.text('完成开单'));
      await tester.pump(const Duration(milliseconds: 300));
      final productsFlash = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('zx-doc-flash-products')),
      );
      expect((productsFlash.decoration as BoxDecoration).border, isNotNull);
      expect(find.text('请至少添加一个商品'), findsNothing);
      expect(find.text('待确认 · 编辑中'), findsOneWidget);
      expect(find.text('完成验收'), findsNothing);
      await tester.pump(const Duration(milliseconds: 2600));

      // 添加商品（飞天茅台：启用追溯码 + 保质期）
      await _addProduct(tester, '飞天茅台 53度 2026年 原箱');
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsWidgets);
      expect(find.text('1 项'), findsOneWidget);

      // 2) 无供应商点完成开单：供应商信息卡红框闪烁
      await tester.tap(find.text('完成开单'));
      await tester.pump(const Duration(milliseconds: 300));
      final supplierFlash = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('zx-doc-flash-supplier')),
      );
      expect((supplierFlash.decoration as BoxDecoration).border, isNotNull);
      expect(find.text('待确认 · 编辑中'), findsOneWidget);
      expect(find.text('完成验收'), findsNothing);
      await tester.pump(const Duration(milliseconds: 2600));

      // 选择供应商后完成开单 → 阶段1 验收锁定态
      await _selectSupplier(tester);
      await tester.tap(find.text('完成开单'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('采购开单'), findsOneWidget);
      expect(find.text('待确认 · 已保存'), findsOneWidget);
      expect(find.text('退回'), findsOneWidget);
      expect(find.text('完成验收'), findsOneWidget);
      expect(find.text('完成开单'), findsNothing);
      expect(find.text('添加商品'), findsNothing);
      expect(find.text('杭州华商供应链有限公司'), findsOneWidget);
      expect(find.text('1 项'), findsOneWidget);

      // 退回上一级 → 采购开单可编辑，商品/供应商保留
      await tester.ensureVisible(find.text('退回'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('退回'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('采购开单'), findsOneWidget);
      expect(find.text('待确认 · 编辑中'), findsOneWidget);
      expect(find.text('完成开单'), findsOneWidget);
      expect(find.text('添加商品'), findsOneWidget);
      expect(find.text('1 项'), findsOneWidget);
      expect(find.text('杭州华商供应链有限公司'), findsOneWidget);

      // 再次完成开单 → 完成验收 → 阶段2 采购入库
      await tester.tap(find.text('完成开单'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.ensureVisible(find.text('完成验收'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('完成验收'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('采购入库'), findsOneWidget);
      expect(find.text('编辑中'), findsOneWidget);
      expect(find.text('待确认'), findsNothing);
      expect(find.text('退回'), findsOneWidget);
      expect(find.text('完成入库'), findsOneWidget);
      expect(find.text('完成验收'), findsNothing);
      expect(find.text('分享'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward), findsOneWidget);
      // 保留商品/供应商/门店；隐藏到货日期；显示批次卡与应付汇总
      expect(find.text('飞天茅台 53度 2026年 原箱'), findsWidgets);
      expect(find.text('1 项'), findsOneWidget);
      expect(find.text('杭州华商供应链有限公司'), findsOneWidget);
      expect(find.text('默认门店'), findsOneWidget);
      expect(find.text('到货日期'), findsNothing);
      expect(find.text('批次号'), findsOneWidget);
      expect(find.text('到票状态'), findsOneWidget);
      expect(find.text('待到票'), findsOneWidget);
      expect(find.text('应付金额'), findsOneWidget);
      expect(find.text('运费分摊'), findsOneWidget);
      expect(find.text('定金金额'), findsNothing);
      // 已验收状态：销售页逐商品有效期交互保留
      expect(find.text('有效期至'), findsOneWidget);
      expect(find.text('扫描追溯码'), findsOneWidget);
    });

    testWidgets('采购入库直达：阶段2初始态、校验与提交入库（PENDING 待审核，不跳转付款单）',
        (tester) async {
      _setView(tester);
      await _pumpPurchase(tester, docKey: 'pur_inbound');

      expect(find.text('采购入库'), findsOneWidget);
      expect(find.text('编辑中'), findsOneWidget);
      expect(find.text('待确认 · 编辑中'), findsNothing);
      // 阶段2：前两步已完成，当前入库，下一步付款
      expect(find.text('采购员'), findsOneWidget);
      expect(find.text('仓管员'), findsNWidgets(2));
      expect(find.text('财务'), findsOneWidget);
      expect(find.text('退回'), findsOneWidget);
      expect(find.text('完成入库'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward), findsOneWidget);
      expect(find.text('保存'), findsNothing);
      expect(find.text('完成验收'), findsNothing);
      // 采购入库字段与初始态
      expect(find.text('当前门店'), findsOneWidget);
      expect(find.text('默认门店'), findsOneWidget);
      expect(find.text('供应商'), findsOneWidget);
      expect(find.text('请选择供应商'), findsOneWidget);
      expect(find.text('单据日期'), findsOneWidget);
      expect(find.text('到货日期'), findsNothing);
      // 空态未选批次商品：批次号不显示（H5 按商品批次能力联动）
      expect(find.text('批次号'), findsNothing);
      expect(find.text('到票状态'), findsOneWidget);
      expect(find.text('商品明细'), findsOneWidget);
      expect(find.text('0 项'), findsOneWidget);
      expect(find.text('备注'), findsOneWidget);
      expect(find.text('是否含税'), findsOneWidget);
      expect(find.text('不含税'), findsOneWidget);
      expect(find.text('金额汇总'), findsOneWidget);
      expect(find.text('商品总额'), findsOneWidget);
      expect(find.text('运费分摊'), findsOneWidget);
      expect(find.text('应付金额'), findsOneWidget);
      expect(find.text('定金金额'), findsNothing);
      expect(find.text('剩余尾款'), findsNothing);

      // 缺商品：拦截并红框闪烁商品卡
      await tester.tap(find.text('完成入库'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        (tester
                .widget<DecoratedBox>(
                    find.byKey(const ValueKey('zx-doc-flash-products')))
                .decoration as BoxDecoration)
            .border,
        isNotNull,
      );
      expect(find.text('付款单'), findsNothing);
      await tester.pump(const Duration(milliseconds: 2600));

      // 缺供应商：拦截并红框闪烁供应商卡
      await _addProduct(tester, '农夫山泉 550ml×24');
      expect(find.text('1 项'), findsOneWidget);
      // 农夫山泉未启用批次：批次号仍不显示
      expect(find.text('批次号'), findsNothing);
      await tester.tap(find.text('完成入库'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        (tester
                .widget<DecoratedBox>(
                    find.byKey(const ValueKey('zx-doc-flash-supplier')))
                .decoration as BoxDecoration)
            .border,
        isNotNull,
      );
      expect(find.text('付款单'), findsNothing);
      await tester.pump(const Duration(milliseconds: 2600));

      // 补齐后完成入库：创建成功仅为真实后端 PENDING 待审核状态，不得称已完成或跳转付款单
      await _selectSupplier(tester);
      await tester.ensureVisible(find.text('完成入库'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('完成入库'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('待审核'), findsOneWidget);
      expect(find.textContaining('已完成入库'), findsNothing);
      expect(find.text('付款单'), findsNothing);
      expect(find.text('采购入库'), findsOneWidget);
      // 排空提交成功提示的定时器
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('共享开单壳层尺寸对齐 H5 销售单：页头/流转条/门店卡/信息卡/商品卡/底栏', (tester) async {
      _setView(tester);
      await _pumpPurchase(tester);

      // 页头：19px 标题，x=59.55（返回按钮 45 + 24rpx 间距 + 2.08 起点）
      final title = tester.widget<Text>(find.text('采购开单'));
      expect(title.style?.fontSize, 19);
      expect(tester.getRect(find.text('采购开单')).left, closeTo(59.55, 0.6));
      expect(tester.widget<Text>(find.text('待确认 · 编辑中')).style?.fontSize, 13);

      // 四步流转条：当前卡片 49.92 高、未激活 38.48 高
      final activeFlow = find.ancestor(
          of: find.text('采购单'), matching: find.byType(AnimatedContainer));
      final inactiveFlow = find.ancestor(
          of: find.text('验收'), matching: find.byType(AnimatedContainer));
      expect(tester.getSize(activeFlow).height, closeTo(49.92, 0.05));
      expect(tester.getSize(inactiveFlow).height, closeTo(38.48, 0.05));

      // 门店卡：33 图标 + 16.64 内边距 + 12.48 上下外边距 = 91.24 含外边距
      expect(tester.widget<Text>(find.text('当前门店')).style?.fontSize, 13);
      expect(tester.widget<Text>(find.text('默认门店')).style?.fontSize, 15);
      final storeCard = find.ancestor(
          of: find.text('当前门店'), matching: find.byType(ZxPressable));
      expect(tester.getSize(storeCard).height, closeTo(91.24, 0.6));

      // 信息卡：行高 56.45，标签 13、值 15
      expect(tester.widget<Text>(find.text('供应商')).style?.fontSize, 13);
      expect(tester.widget<Text>(find.text('请选择供应商')).style?.fontSize, 15);
      final infoRow = find.ancestor(
          of: find.text('供应商'), matching: find.byType(ZxPressable));
      expect(tester.getSize(infoRow.first).height, closeTo(56.45, 0.05));

      // 商品卡：标题 15、空态标题 15、添加按钮高 44
      expect(tester.widget<Text>(find.text('商品明细')).style?.fontSize, 15);
      expect(tester.widget<Text>(find.text('暂无商品')).style?.fontSize, 15);
      final addBtn = find.ancestor(
          of: find.text('添加商品'), matching: find.byType(ZxPressable));
      expect(tester.getSize(addBtn).height, closeTo(44, 0.05));

      // 底栏：按钮高 45 / 字号 15 / 圆角 22，不做透明度按压，保留原生 0.97 缩放
      final primaryText = find.text('完成开单');
      expect(tester.widget<Text>(primaryText).style?.fontSize, 15);
      final primaryBtn =
          find.ancestor(of: primaryText, matching: find.byType(ZxPressable));
      expect(tester.getSize(primaryBtn).height, closeTo(45, 0.05));
      final faded = find.ancestor(
          of: primaryText,
          matching:
              find.byWidgetPredicate((w) => w is Opacity && w.opacity < 0.999));
      expect(faded, findsNothing);
      final scale =
          find.descendant(of: primaryBtn, matching: find.byType(AnimatedScale));
      final gesture = await tester.startGesture(tester.getCenter(primaryText));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.widget<AnimatedScale>(scale).scale, 0.97);
      await gesture.cancel();
      await tester.pump();
      expect(tester.widget<AnimatedScale>(scale).scale, 1.0);
    });

    testWidgets('采购开单：流转条点击步进/回退及付款步骤拦截', (tester) async {
      _setView(tester);
      await _pumpPurchase(tester);

      // 直接点击步骤3「入库」→ 采购入库，保留空数据可编辑
      await tester.tap(find.text('入库'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('采购入库'), findsOneWidget);
      expect(find.text('完成入库'), findsOneWidget);
      expect(find.text('退回'), findsOneWidget);

      // 点击步骤1「采购单」→ 回到采购开单
      await tester.tap(find.text('采购单'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('采购开单'), findsOneWidget);
      expect(find.text('待确认 · 编辑中'), findsOneWidget);
      expect(find.text('完成开单'), findsOneWidget);
      expect(find.text('保存'), findsOneWidget);

      // 点击步骤2「验收」→ 采购开单锁定验收态
      await tester.tap(find.text('验收'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('采购开单'), findsOneWidget);
      expect(find.text('待确认 · 已保存'), findsOneWidget);
      expect(find.text('退回'), findsOneWidget);
      expect(find.text('完成验收'), findsOneWidget);

      // 点击步骤4「付款」→ 提示先完成入库并转付款单
      await tester.tap(find.text('付款'));
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.text('请先完成入库并转付款单'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });
  });
}
