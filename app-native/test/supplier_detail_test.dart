/// 原生「供应商表单」页面级对齐测试（H5 `pages-sub/product/suppliers/detail.vue`）。
///
/// 覆盖：查看/编辑/id=new 新增、概览、基本信息、结算信息（含银行卡）、备注、
/// 状态设置、历史单据与单据明细浮层、手机号系统拨号。

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/render/zx_supplier_detail_page.dart';
import 'package:zxform_engine/src/render/zx_theme.dart';

import 'support/zx_master_fixture.dart';

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 280));
  await tester.pump(const Duration(milliseconds: 280));
}

Future<void> _pumpSupplier(
  WidgetTester tester, {
  int supplierId = 1,
  bool isNew = false,
  VoidCallback? onBack,
  VoidCallback? onQueryPurchase,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: ZxSupplierDetailPage(
      supplierId: supplierId,
      isNew: isNew,
      onBack: onBack,
      onQueryPurchase: onQueryPurchase,
      api: fixtureMasterApi(),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump();
}

Finder _editableOf(Key key) =>
    find.descendant(of: find.byKey(key), matching: find.byType(EditableText));

Future<void> _enterField(WidgetTester tester, String field, String text) async {
  final key = ValueKey('supplier-$field-input');
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  await tester.ensureVisible(find.byKey(key));
  await tester.pump(const Duration(milliseconds: 150));
  await tester.enterText(_editableOf(key), text);
  await tester.pump(const Duration(milliseconds: 120));
}

void main() {
  setUp(() {
    zxResetSupplierDemoData();
  });

  group('供应商表单页面级对齐（H5 suppliers/detail.vue）', () {
    testWidgets('查看态：概览/基本信息/结算信息/银行卡/备注/状态/历史与底部修改', (tester) async {
      _setView(tester);
      await _pumpSupplier(tester);

      // 页头与概览
      expect(find.text('供应商详情'), findsOneWidget);
      expect(find.byKey(const ValueKey('supplier-back')), findsOneWidget);
      expect(tester.getCenter(find.text('供应商详情')).dx, closeTo(195, 1.5));
      expect(find.text('贵'), findsOneWidget);
      expect(find.text('贵州茅台酒厂集团电商平台'), findsWidgets);
      expect(find.text('GYS2026090363210'), findsWidgets);
      expect(find.text('酒类批发'), findsNWidgets(2)); // 概览徽标 + 基本信息
      expect(find.text('合作中'), findsNWidgets(3)); // 概览徽标 + 状态标签 + 状态徽标
      expect(find.text('已保存'), findsOneWidget);
      expect(find.text('累计采购'), findsOneWidget);
      expect(find.text('¥83,332.98'), findsWidgets);
      expect(find.text('应付账款'), findsOneWidget);
      expect(find.text('最近采购'), findsOneWidget);
      expect(find.text('2026-09-02'), findsOneWidget,
          reason: '概览最近采购只显示日期，不显示时分');
      // 基本信息
      expect(find.text('基本信息'), findsOneWidget);
      expect(find.text('商户ID'), findsOneWidget);
      expect(find.text('供应商编码'), findsNothing);
      expect(find.text('供应商名称'), findsOneWidget);
      expect(find.text('简称'), findsOneWidget);
      expect(find.text('茅台电商'), findsOneWidget);
      expect(find.text('分类'), findsOneWidget);
      expect(find.text('联系人'), findsOneWidget);
      expect(find.text('未填写'), findsOneWidget);
      expect(find.text('手机号'), findsOneWidget);
      expect(find.text('—'), findsOneWidget);
      expect(find.text('地址'), findsOneWidget);
      expect(find.text('贵州省贵阳市观山湖区金融城T1座'), findsOneWidget);
      expect(find.byKey(const ValueKey('supplier-name-input')), findsNothing);
      // 结算信息
      expect(find.text('结算信息'), findsOneWidget);
      expect(find.text('结算方式'), findsOneWidget);
      expect(find.text('月结'), findsOneWidget);
      expect(find.text('账期（天）'), findsOneWidget);
      expect(find.text('5 天'), findsOneWidget);
      expect(find.text('税率'), findsOneWidget);
      expect(find.text('13%'), findsOneWidget);
      expect(find.text('付款方式'), findsOneWidget);
      expect(find.text('暂未填写'), findsNWidgets(2)); // 付款方式 + 税号
      expect(find.text('结算银行卡'), findsOneWidget);
      expect(find.text('工商银行贵阳分行'), findsOneWidget);
      expect(find.text('**** **** 3445'), findsOneWidget);
      expect(find.text('贵州茅台酒厂集团电商平台'), findsWidgets);
      // 备注 / 状态 / 历史
      expect(find.text('备注'), findsOneWidget);
      expect(find.text('战略合作伙伴，月结45天'), findsOneWidget);
      expect(find.text('状态设置'), findsOneWidget);
      expect(find.text('停用后开单/采购单选不到该供应商，历史单据不受影响'), findsOneWidget);
      expect(find.text('历史单据（2）'), findsOneWidget);
      expect(find.text('CGDD2026090343798'), findsOneWidget);
      expect(find.text('CGDD2026090375698'), findsOneWidget);
      expect(find.text('采购单'), findsNWidgets(2));
      expect(find.text('暂存'), findsNWidgets(2));
      expect(find.text('¥60,979.32'), findsOneWidget);
      expect(find.text('¥22,353.66'), findsOneWidget);
      // 底栏：修改 / 查价进货
      expect(
          find.byKey(const ValueKey('supplier-action-edit')), findsOneWidget);
      expect(find.text('修改'), findsOneWidget);
      expect(
          find.byKey(const ValueKey('supplier-action-query')), findsOneWidget);
      expect(find.text('查价/进货'), findsOneWidget);
      expect(find.byKey(const ValueKey('supplier-action-save')), findsNothing);
      // 几何
      expect(
          tester
              .getSize(find.byKey(const ValueKey('supplier-group-overview')))
              .width,
          closeTo(356.72, 0.5));
      expect(
          tester
              .getSize(find.byKey(const ValueKey('supplier-action-edit')))
              .height,
          closeTo(45.76, 0.05));
      expect(
          tester
              .getSize(find.byKey(const ValueKey('supplier-action-query')))
              .width,
          moreOrLessEquals(
            tester
                .getSize(find.byKey(const ValueKey('supplier-action-edit')))
                .width,
            epsilon: 0.2,
          ));
      final actionBar = find.byKey(const ValueKey('supplier-action-bar'));
      expect(actionBar, findsOneWidget);
      final barRect = tester.getRect(actionBar);
      expect(barRect.left, closeTo(12.48, 0.2));
      expect(barRect.right, closeTo(390 - 12.48, 0.2));
      expect(barRect.bottom, closeTo(844 - 12.48, 0.2));
      expect(barRect.height, closeTo(45.76, 0.2));
      expect(
        find.descendant(of: actionBar, matching: find.byType(Container)),
        findsNWidgets(2),
        reason: '只剩两个独立悬浮按钮，不允许外层底栏背景容器',
      );
      expect(
        (tester
                .widget<Container>(find.descendant(
                  of: find.byKey(const ValueKey('supplier-action-edit')),
                  matching: find.byType(Container),
                ))
                .decoration! as BoxDecoration)
            .borderRadius,
        BorderRadius.circular(ZxThemeCenter.tokens.spacing.buttonRadius),
      );
    });

    testWidgets('底栏“查价/进货”带当前供应商触发采购开单入口', (tester) async {
      _setView(tester);
      var called = false;
      await _pumpSupplier(
        tester,
        onQueryPurchase: () => called = true,
      );

      await tester.ensureVisible(
        find.byKey(const ValueKey('supplier-action-query')),
      );
      await tester.tap(find.byKey(const ValueKey('supplier-action-query')));
      await tester.pump();

      expect(called, isTrue);
    });

    testWidgets('完整供应商：可选联系方式/合并地址/现结/历史单据明细浮层与系统拨号', (tester) async {
      _setView(tester);
      const channel = MethodChannel('com.zhixiang.zxform_engine/phone');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      await _pumpSupplier(tester, supplierId: 2);
      expect(find.text('杭州华商供应链有限公司'), findsWidgets);
      expect(find.text('13800138021'), findsOneWidget);
      expect(find.text('0571-88886666'), findsOneWidget);
      expect(find.text('hzhuashang'), findsOneWidget);
      expect(find.text('sales@huashang.example'), findsOneWidget);
      expect(find.text('浙江省杭州市余杭区仓前街道 1 号'), findsOneWidget);
      expect(find.text('现结'), findsOneWidget);
      expect(find.text('账期（天）'), findsNothing);
      expect(find.text('6%'), findsOneWidget);
      expect(find.text('招商银行杭州分行'), findsOneWidget);
      expect(find.text('历史单据（3）'), findsOneWidget);
      expect(find.text('采购入库'), findsOneWidget);
      expect(find.text('退货单'), findsOneWidget);

      // 手机号真实拨号通道
      final mobile = find.text('13800138021');
      expect(tester.widget<Text>(mobile).style?.color, const Color(0xFF2563EB));
      await tester.ensureVisible(mobile);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(mobile);
      await tester.pump(const Duration(milliseconds: 120));
      expect(calls.length, 1);
      expect(calls.single.method, 'dial');
      expect(calls.single.arguments, {'phoneNumber': '13800138021'});
      expect(find.textContaining('拨打'), findsNothing);

      // 历史单据浮层
      await tester.ensureVisible(
          find.byKey(const ValueKey('supplier-history-CG202612230001')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester
          .tap(find.byKey(const ValueKey('supplier-history-CG202612230001')));
      await _settle(tester);
      expect(find.text('单据明细'), findsOneWidget);
      expect(find.text('3 笔'), findsOneWidget);
      expect(find.text('合计金额'), findsOneWidget);
      expect(find.text('¥342.00'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('supplier-doc-close')));
      await _settle(tester);
      expect(find.text('单据明细'), findsNothing);
    });

    testWidgets('停用供应商：季结/无银行卡空态与历史空态', (tester) async {
      _setView(tester);
      await _pumpSupplier(tester, supplierId: 3);
      expect(find.text('义乌百汇商贸有限公司'), findsWidgets);
      expect(find.text('已停用'), findsNWidgets(2));
      expect(find.text('季结'), findsOneWidget);
      expect(find.text('90 天'), findsOneWidget);
      expect(find.text('暂无银行账户'), findsOneWidget);
      expect(find.text('（可稍后再补充）'), findsOneWidget);
      expect(find.text('暂未添加结算银行卡'), findsOneWidget);
      expect(find.text('暂无历史单据'), findsOneWidget);
      expect(find.text('历史单据'), findsOneWidget);
    });

    testWidgets('编辑：校验、字段修改、结算方式、状态开关、取消还原与保存', (tester) async {
      _setView(tester);
      await _pumpSupplier(tester);
      await tester.tap(find.byKey(const ValueKey('supplier-action-edit')));
      await _settle(tester);
      expect(find.text('编辑中'), findsOneWidget);
      expect(
          find.byKey(const ValueKey('supplier-action-cancel')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('supplier-action-save')), findsOneWidget);

      // 名称空校验
      await _enterField(tester, 'name', '');
      await tester.tap(find.byKey(const ValueKey('supplier-action-save')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
          (tester
                  .widget<Container>(
                      find.byKey(const ValueKey('supplier-name-box')))
                  .decoration as BoxDecoration)
              .border,
          isNotNull);
      expect(find.text('未保存'), findsOneWidget);

      // 修改字段
      await _enterField(tester, 'name', '贵州茅台新名称');
      await _enterField(tester, 'shortName', '茅台新简称');
      await tester.ensureVisible(
          find.byKey(const ValueKey('supplier-category-picker')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('supplier-category-picker')));
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.text('选择分类'), findsOneWidget);
      await tester.tap(find.text('食品饮料').last);
      await _settle(tester);
      expect(find.text('食品饮料'), findsOneWidget);
      await _enterField(tester, 'contactPerson', '李经理');
      await _enterField(tester, 'contactMobile', '13911112222');
      await _enterField(tester, 'province', '贵州省');
      await _enterField(tester, 'city', '贵阳市');
      await _enterField(tester, 'district', '南明区');
      await _enterField(tester, 'address', '中华南路 1 号');

      // 结算方式：月结 -> 现结（隐藏账期）-> 月结（显示账期）；待开放不可选
      expect(find.text('账期（天）'), findsOneWidget);
      await tester.ensureVisible(
          find.byKey(const ValueKey('supplier-settle-DELIVERY')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('supplier-settle-DELIVERY')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('账期（天）'), findsOneWidget);
      await tester
          .ensureVisible(find.byKey(const ValueKey('supplier-settle-CASH')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('supplier-settle-CASH')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('账期（天）'), findsNothing);
      await tester
          .ensureVisible(find.byKey(const ValueKey('supplier-settle-MONTHLY')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('supplier-settle-MONTHLY')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('账期（天）'), findsOneWidget);
      await _enterField(tester, 'settlementDay', '30');
      await tester.enterText(
          _editableOf(const ValueKey('supplier-remark-input')), '新的合作备注');
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('未保存'), findsOneWidget);

      // 状态开关：立即反映到概览
      await tester
          .ensureVisible(find.byKey(const ValueKey('supplier-status-switch')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('supplier-status-switch')));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('已停用'), findsOneWidget);
      // 关闭再开回
      await tester.tap(find.byKey(const ValueKey('supplier-status-switch')));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('合作中'), findsNWidgets(2));

      // 取消还原
      await tester
          .ensureVisible(find.byKey(const ValueKey('supplier-action-cancel')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('supplier-action-cancel')));
      await _settle(tester);
      expect(find.text('已保存'), findsOneWidget);
      expect(find.text('贵州茅台酒厂集团电商平台'), findsWidgets);
      expect(find.text('贵州茅台新名称'), findsNothing);
      expect(find.text('5 天'), findsOneWidget);

      // 再次编辑并保存
      await tester
          .ensureVisible(find.byKey(const ValueKey('supplier-action-edit')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('supplier-action-edit')));
      await _settle(tester);
      await _enterField(tester, 'name', '贵州茅台新名称');
      await _enterField(tester, 'shortName', '茅台新简称');
      await tester.ensureVisible(
          find.byKey(const ValueKey('supplier-category-picker')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('supplier-category-picker')));
      await tester.pump(const Duration(milliseconds: 260));
      await tester.tap(find.text('食品饮料').last);
      await _settle(tester);
      await _enterField(tester, 'contactPerson', '李经理');
      await _enterField(tester, 'contactMobile', '13911112222');
      await _enterField(tester, 'settlementDay', '30');
      await tester.enterText(
          _editableOf(const ValueKey('supplier-remark-input')), '新的合作备注');
      await tester.pump(const Duration(milliseconds: 120));
      await tester
          .ensureVisible(find.byKey(const ValueKey('supplier-action-save')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('supplier-action-save')));
      await _settle(tester);
      expect(find.text('已保存'), findsOneWidget);
      expect(find.text('贵州茅台新名称'), findsWidgets);
      expect(find.text('茅台新简称'), findsOneWidget);
      expect(find.text('食品饮料'), findsNWidgets(2));
      expect(find.text('李经理'), findsOneWidget);
      expect(find.text('13911112222'), findsOneWidget);
      expect(find.text('30 天'), findsOneWidget);
      expect(find.text('新的合作备注'), findsOneWidget);
      expect(
          find.byKey(const ValueKey('supplier-action-edit')), findsOneWidget);
    });

    testWidgets('新增 id=new：空表单、结算默认月结、校验与保存后行为', (tester) async {
      _setView(tester);
      await _pumpSupplier(tester, isNew: true);

      expect(find.text('新增供应商'), findsOneWidget);
      expect(find.text('供'), findsOneWidget);
      expect(find.text('合作中'), findsNWidgets(2));
      expect(find.text('未保存'), findsOneWidget);
      expect(find.text('累计采购'), findsOneWidget);
      expect(find.text('¥0.00'), findsOneWidget);
      expect(find.text('应付账款'), findsOneWidget);
      expect(find.text('—'), findsNWidgets(2)); // 应付账款 + 最近采购
      expect(find.text('自动生成'), findsOneWidget);
      expect(find.text('未分类'), findsOneWidget);
      expect(find.text('月结'), findsOneWidget);
      expect(find.text('现结'), findsOneWidget);
      expect(find.text('货到付款·暂未开放'), findsOneWidget);
      expect(find.text('预付·暂未开放'), findsOneWidget);
      expect(find.text('账期（天）'), findsOneWidget);
      expect(find.text('暂无银行账户'), findsOneWidget);
      expect(find.text('（可稍后再补充）'), findsOneWidget);
      expect(find.text('暂未添加结算银行卡'), findsOneWidget);
      expect(find.text('暂无历史单据'), findsOneWidget);
      expect(
          find.byKey(const ValueKey('supplier-action-cancel')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('supplier-action-save')), findsOneWidget);

      // 名称必填校验
      await tester.tap(find.byKey(const ValueKey('supplier-action-save')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
          (tester
                  .widget<Container>(
                      find.byKey(const ValueKey('supplier-name-box')))
                  .decoration as BoxDecoration)
              .border,
          isNotNull);

      // 取消后退出编辑为查看态（H5：不返回上一页）
      await tester
          .ensureVisible(find.byKey(const ValueKey('supplier-action-cancel')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('supplier-action-cancel')));
      await _settle(tester);
      expect(find.text('新增供应商'), findsOneWidget);
      expect(find.text('已保存'), findsOneWidget);
      expect(
          find.byKey(const ValueKey('supplier-action-edit')), findsOneWidget);
      expect(find.text('自动生成'), findsOneWidget);

      // 再进入编辑并保存
      await tester.tap(find.byKey(const ValueKey('supplier-action-edit')));
      await _settle(tester);
      expect(find.text('未保存'), findsOneWidget);
      await _enterField(tester, 'name', '新供应商甲');
      await _enterField(tester, 'shortName', '新供甲');
      await tester
          .ensureVisible(find.byKey(const ValueKey('supplier-action-save')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('supplier-action-save')));
      // H5 new：保存成功退出编辑态（标题仍为新增供应商），700ms 后返回；无栈停留
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('新增供应商'), findsOneWidget);
      expect(find.text('已保存'), findsOneWidget);
      expect(
          find.byKey(const ValueKey('supplier-action-edit')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('新增供应商'), findsOneWidget);
      expect(find.text('已保存'), findsOneWidget);
      expect(
        zxSupplierStore.any((s) => s.name == '新供应商甲' && s.shortName == '新供甲'),
        isTrue,
      );
    });

    testWidgets('新增保存后 700ms 返回上一页', (tester) async {
      _setView(tester);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(ctx).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ZxSupplierDetailPage(
                      isNew: true,
                      api: fixtureMasterApi(),
                    ),
                  ),
                ),
                child: const Text('打开新增供应商'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('打开新增供应商'));
      await tester.pumpAndSettle();
      expect(find.text('新增供应商'), findsOneWidget);
      await _enterField(tester, 'name', '路由新增供应商');
      await tester
          .ensureVisible(find.byKey(const ValueKey('supplier-action-save')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('supplier-action-save')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('新增供应商'), findsOneWidget);
      expect(find.text('打开新增供应商'), findsNothing);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('打开新增供应商'), findsOneWidget);
      expect(find.text('新增供应商'), findsNothing);
    });

    testWidgets('供应商不存在：空态提示', (tester) async {
      _setView(tester);
      await _pumpSupplier(tester, supplierId: 9999);
      expect(find.text('供应商不存在或已失效'), findsOneWidget);
      expect(find.byKey(const ValueKey('supplier-action-edit')), findsNothing);
    });

    testWidgets('供应商详情视觉基线（查看态 / 新增态）', (tester) async {
      _setView(tester);
      await _pumpSupplier(tester);
      await _settle(tester);
      await expectLater(
        find.byType(ZxSupplierDetailPage),
        matchesGoldenFile('goldens/supplier-detail-view.png'),
      );
      await _pumpSupplier(tester, isNew: true);
      await _settle(tester);
      await expectLater(
        find.byType(ZxSupplierDetailPage),
        matchesGoldenFile('goldens/supplier-detail-new.png'),
      );
    });
  });
}
