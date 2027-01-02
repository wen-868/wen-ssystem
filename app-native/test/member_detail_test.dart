/// 原生「会员表单」页面级对齐测试（H5 `pages-sub/marketing/member/member-detail.vue`）。
///
/// 覆盖：概览、基本信息、会员等级、标签与备注、状态设置、历史单据、
/// 查看/编辑/new=1 新增、充值/调整积分弹窗、历史单据明细浮层。

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/render/zx_member_detail_page.dart';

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

Future<void> _pumpMember(
  WidgetTester tester, {
  int memberId = 1,
  bool isNew = false,
  VoidCallback? onBack,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: ZxMemberDetailPage(
      memberId: memberId,
      isNew: isNew,
      onBack: onBack,
      api: fixtureMasterApi(),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump();
}

Finder _editableOf(Key key) =>
    find.descendant(of: find.byKey(key), matching: find.byType(EditableText));

Future<void> _enterField(WidgetTester tester, String field, String text) async {
  final key = ValueKey('member-$field-input');
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  await tester.ensureVisible(find.byKey(key));
  await tester.pump(const Duration(milliseconds: 150));
  await tester.enterText(_editableOf(key), text);
  await tester.pump(const Duration(milliseconds: 120));
}

void main() {
  setUp(() {
    zxResetMemberDemoData();
  });

  group('会员表单页面级对齐（H5 member-detail.vue）', () {
    testWidgets('查看态：概览/基本信息/会员等级/标签备注/状态/历史与底部动作', (tester) async {
      _setView(tester);
      await _pumpMember(tester);

      // 页头（标题居中，返回热区 45）
      expect(find.text('客户详情'), findsOneWidget);
      expect(find.byKey(const ValueKey('member-back')), findsOneWidget);
      expect(tester.getCenter(find.text('客户详情')).dx, closeTo(195, 1.5));
      // 共享几何：卡片宽 390 - 2*16.64 = 356.72；底栏按钮 45.76
      expect(
          tester
              .getSize(find.byKey(const ValueKey('member-group-overview')))
              .width,
          closeTo(356.72, 0.5));
      expect(
          tester
              .getSize(find.byKey(const ValueKey('member-action-edit')))
              .height,
          closeTo(45.76, 0.05));
      // 概览
      expect(find.text('默'), findsOneWidget);
      expect(find.text('默认零售客户'), findsWidgets);
      expect(find.text('普通会员'), findsNWidgets(2)); // 概览徽标 + 等级卡
      expect(find.text('零售客户'), findsOneWidget);
      expect(find.text('正常'), findsNWidgets(2)); // 概览徽标 + 状态设置
      expect(find.text('已保存'), findsOneWidget);
      expect(find.text('可用积分'), findsOneWidget);
      expect(find.text('120'), findsOneWidget);
      expect(find.text('储值余额'), findsOneWidget);
      expect(find.text('累计消费'), findsOneWidget);
      expect(find.text('注册：—'), findsOneWidget);
      expect(find.text('最近消费：暂无'), findsOneWidget);
      expect(find.text('消费次数：0 次'), findsOneWidget);
      expect(find.text('客单价：¥0.00'), findsOneWidget);
      // 基本信息（查看态）
      expect(find.text('基本信息'), findsOneWidget);
      expect(find.text('会员卡号'), findsOneWidget);
      expect(find.text('如 8801 2345 6789'), findsOneWidget);
      expect(find.text('客户名称'), findsOneWidget);
      expect(find.text('联系人'), findsOneWidget);
      expect(find.text('对接人姓名'), findsOneWidget);
      expect(find.text('手机号'), findsOneWidget);
      expect(find.text('13900000000'), findsOneWidget);
      expect(find.text('性别'), findsOneWidget);
      expect(find.text('生日'), findsOneWidget);
      expect(find.text('未填写'), findsNWidgets(2));
      expect(find.text('地址'), findsOneWidget);
      expect(find.text('未填写地址'), findsOneWidget);
      // 编辑专属控件不应出现在查看态
      expect(find.text('客户类型'), findsNothing);
      expect(find.byKey(const ValueKey('member-name-input')), findsNothing);
      // 会员等级
      expect(find.text('会员等级'), findsOneWidget);
      expect(find.text('积分自动提升'), findsOneWidget);
      expect(
          find.text('升级规则（累计积分）：普通会员 0+　银牌会员 200+　金牌会员 1000+'), findsOneWidget);
      // 标签与备注
      expect(find.text('标签与备注'), findsOneWidget);
      expect(find.text('标签'), findsOneWidget);
      expect(find.text('暂未添加标签'), findsOneWidget);
      expect(find.text('暂未填写备注'), findsOneWidget);
      // 状态设置
      expect(find.text('状态设置'), findsOneWidget);
      expect(find.text('账户正常'), findsOneWidget);
      expect(find.text('关闭后该客户无法享受积分与储值消费'), findsOneWidget);
      // 历史单据
      expect(find.text('历史单据'), findsOneWidget);
      expect(find.text('暂无历史单据'), findsOneWidget);
      // 查看态底部动作
      expect(
          find.byKey(const ValueKey('member-action-recharge')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('member-action-points')), findsOneWidget);
      expect(find.byKey(const ValueKey('member-action-edit')), findsOneWidget);
      expect(find.text('充值'), findsOneWidget);
      expect(find.text('调整积分'), findsOneWidget);
      expect(find.text('修改'), findsOneWidget);
      expect(find.byKey(const ValueKey('member-action-save')), findsNothing);
    });

    testWidgets('编辑：校验红框、字段修改、性别/标签/状态、取消还原与保存', (tester) async {
      _setView(tester);
      await _pumpMember(tester);

      await tester.tap(find.byKey(const ValueKey('member-action-edit')));
      await _settle(tester);
      expect(find.text('编辑中'), findsOneWidget);
      expect(
          find.byKey(const ValueKey('member-action-cancel')), findsOneWidget);
      expect(find.byKey(const ValueKey('member-action-save')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('member-action-recharge')), findsNothing);
      expect(find.text('客户类型'), findsOneWidget);
      expect(find.text('批发客户'), findsOneWidget);

      // 必填校验：客户名称空 -> 红框
      await _enterField(tester, 'name', '');
      await tester.tap(find.byKey(const ValueKey('member-action-save')));
      await tester.pump(const Duration(milliseconds: 100));
      final nameBox = tester
          .widget<Container>(find.byKey(const ValueKey('member-name-box')));
      expect((nameBox.decoration as BoxDecoration).border, isNotNull);
      expect(find.text('未保存'), findsOneWidget);

      // 手机号空 -> 红框
      await _enterField(tester, 'name', '新客户名称');
      await _enterField(tester, 'mobile', '');
      await tester.tap(find.byKey(const ValueKey('member-action-save')));
      await tester.pump(const Duration(milliseconds: 100));
      final mobileBox = tester
          .widget<Container>(find.byKey(const ValueKey('member-mobile-box')));
      expect((mobileBox.decoration as BoxDecoration).border, isNotNull);

      // 补齐并修改各项字段
      await _enterField(tester, 'mobile', '13800138000');
      await _enterField(tester, 'cardNo', '8801 0000 1111');
      await _enterField(tester, 'contact', '张经理');
      await tester
          .ensureVisible(find.byKey(const ValueKey('member-gender-picker')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('member-gender-picker')));
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.text('选择性别'), findsOneWidget);
      await tester.tap(find.text('女').last);
      await _settle(tester);
      expect(find.text('女'), findsOneWidget);
      await _enterField(tester, 'birthday', '1992-05-06');
      await _enterField(tester, 'province', '广东省');
      await _enterField(tester, 'city', '广州市');
      await _enterField(tester, 'district', '天河区');
      await _enterField(tester, 'address', '体育西路 1 号');

      // 标签：手动添加 + 常用标签 + 重复提示 + 删除
      await tester
          .ensureVisible(find.byKey(const ValueKey('member-tag-input')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.enterText(
          _editableOf(const ValueKey('member-tag-input')), 'VIP');
      await tester.tap(find.byKey(const ValueKey('member-tag-add')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('VIP'), findsOneWidget);
      await tester
          .ensureVisible(find.byKey(const ValueKey('member-tag-suggest-重点客户')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('member-tag-suggest-重点客户')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('重点客户'), findsOneWidget);
      await tester.enterText(
          _editableOf(const ValueKey('member-tag-input')), 'VIP');
      await tester.tap(find.byKey(const ValueKey('member-tag-add')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('标签已存在'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.tap(find.byKey(const ValueKey('member-tag-remove-1')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('重点客户'), findsNothing);

      // 备注
      await tester.enterText(
          _editableOf(const ValueKey('member-remark-input')), '客户要求周末配送');
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('未保存'), findsOneWidget);

      // 状态开关：关闭 -> 已冻结；再开启 -> 恢复正常
      await tester
          .ensureVisible(find.byKey(const ValueKey('member-status-switch')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('member-status-switch')));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('账户已冻结'), findsOneWidget);
      expect(find.text('已冻结'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.tap(find.byKey(const ValueKey('member-status-switch')));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('账户已恢复正常'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));

      // 取消：恢复原值
      await tester
          .ensureVisible(find.byKey(const ValueKey('member-action-cancel')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('member-action-cancel')));
      await _settle(tester);
      expect(find.text('已保存'), findsOneWidget);
      expect(find.text('默认零售客户'), findsWidgets);
      expect(find.text('新客户名称'), findsNothing);
      expect(find.text('VIP'), findsNothing);

      // 再次修改并保存
      await tester
          .ensureVisible(find.byKey(const ValueKey('member-action-edit')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('member-action-edit')));
      await _settle(tester);
      await _enterField(tester, 'name', '新客户名称');
      await _enterField(tester, 'mobile', '13800138000');
      await _enterField(tester, 'cardNo', '8801 0000 1111');
      await _enterField(tester, 'contact', '张经理');
      await tester
          .ensureVisible(find.byKey(const ValueKey('member-gender-picker')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('member-gender-picker')));
      await tester.pump(const Duration(milliseconds: 260));
      await tester.tap(find.text('女').last);
      await _settle(tester);
      await _enterField(tester, 'birthday', '1992-05-06');
      await _enterField(tester, 'province', '广东省');
      await _enterField(tester, 'city', '广州市');
      await _enterField(tester, 'district', '天河区');
      await _enterField(tester, 'address', '体育西路 1 号');
      await tester
          .ensureVisible(find.byKey(const ValueKey('member-tag-input')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.enterText(
          _editableOf(const ValueKey('member-tag-input')), 'VIP');
      await tester.tap(find.byKey(const ValueKey('member-tag-add')));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.enterText(
          _editableOf(const ValueKey('member-remark-input')), '客户要求周末配送');
      await tester.pump(const Duration(milliseconds: 120));
      await tester
          .ensureVisible(find.byKey(const ValueKey('member-action-save')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('member-action-save')));
      await _settle(tester);

      expect(find.text('已保存'), findsOneWidget);
      expect(find.text('新客户名称'), findsWidgets);
      expect(find.text('13800138000'), findsOneWidget);
      expect(find.text('8801 0000 1111'), findsWidgets);
      expect(find.text('张经理'), findsOneWidget);
      expect(find.text('女'), findsOneWidget);
      expect(find.text('1992-05-06'), findsOneWidget);
      expect(find.text('广东省广州市天河区体育西路 1 号'), findsOneWidget);
      expect(find.text('VIP'), findsOneWidget);
      expect(find.text('客户要求周末配送'), findsOneWidget);
      expect(find.byKey(const ValueKey('member-action-edit')), findsOneWidget);
    });

    testWidgets('新增模式 new=1：空表单、切换客户类型、校验与保存', (tester) async {
      _setView(tester);
      await _pumpMember(tester, isNew: true);

      expect(find.text('新增客户'), findsOneWidget);
      expect(find.text('未保存'), findsOneWidget);
      expect(find.text('会'), findsOneWidget);
      expect(find.text('会员'), findsOneWidget);
      expect(find.text('零售客户'), findsNWidgets(2)); // 概览徽标 + chip
      expect(
          find.byKey(const ValueKey('member-action-cancel')), findsOneWidget);
      expect(find.byKey(const ValueKey('member-action-save')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('member-action-recharge')), findsNothing);
      expect(find.text('客户类型'), findsOneWidget);
      expect(find.byKey(const ValueKey('member-name-input')), findsOneWidget);
      // 空保存：名称红框
      await tester.tap(find.byKey(const ValueKey('member-action-save')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
          (tester
                  .widget<Container>(
                      find.byKey(const ValueKey('member-name-box')))
                  .decoration as BoxDecoration)
              .border,
          isNotNull);
      // 切换批发客户：等级卡/概览联动
      await tester.tap(find.byKey(const ValueKey('member-type-wholesale')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('批发客户'), findsWidgets);
      expect(find.text('不分级'), findsOneWidget);
      expect(find.textContaining('批发客户统一为「批发客户」'), findsOneWidget);
      expect(find.text('积分自动提升'), findsNothing);
      // 填名称、手机号，保存为新会员
      await _enterField(tester, 'name', '新会员甲');
      await tester.tap(find.byKey(const ValueKey('member-action-save')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
          (tester
                  .widget<Container>(
                      find.byKey(const ValueKey('member-mobile-box')))
                  .decoration as BoxDecoration)
              .border,
          isNotNull);
      await _enterField(tester, 'mobile', '13800001111');
      await tester
          .ensureVisible(find.byKey(const ValueKey('member-action-save')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('member-action-save')));
      // H5 new 保存成功：仍停留在新增编辑态（不切查看态/已保存）
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('新增客户'), findsOneWidget);
      expect(find.text('未保存'), findsOneWidget);
      expect(find.byKey(const ValueKey('member-action-save')), findsOneWidget);
      expect(find.text('客户详情'), findsNothing);
      // 无上一页：600ms 后也保持新增编辑态（不返回、不切详情）
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('新增客户'), findsOneWidget);
      expect(find.text('未保存'), findsOneWidget);
      expect(
          find.byKey(const ValueKey('member-action-cancel')), findsOneWidget);
      expect(find.text('客户详情'), findsNothing);
      // 新会员已落库（示例主数据）
      expect(
        zxMemberStore.any((m) =>
            m.name == '新会员甲' &&
            m.mobile == '13800001111' &&
            m.customerType == 'WHOLESALE'),
        isTrue,
      );
    });

    testWidgets('查看态手机号点击调用真实系统拨号通道（非提示框冒充）', (tester) async {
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

      await _pumpMember(tester);
      final mobileText = find.text('13900000000');
      expect(mobileText, findsOneWidget);
      expect(tester.widget<Text>(mobileText).style?.color,
          const Color(0xFF2563EB));
      await tester.ensureVisible(mobileText);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(mobileText);
      await tester.pump(const Duration(milliseconds: 120));
      expect(calls.length, 1);
      expect(calls.single.method, 'dial');
      expect(calls.single.arguments, {'phoneNumber': '13900000000'});
      expect(find.textContaining('拨打'), findsNothing);
    });

    testWidgets('新增保存后 600ms 返回上一页', (tester) async {
      _setView(tester);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(ctx).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ZxMemberDetailPage(
                      isNew: true,
                      api: fixtureMasterApi(),
                    ),
                  ),
                ),
                child: const Text('打开新增会员'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('打开新增会员'));
      await tester.pumpAndSettle();
      expect(find.text('新增客户'), findsOneWidget);
      await _enterField(tester, 'name', '路由新增会员');
      await _enterField(tester, 'mobile', '13800002222');
      await tester
          .ensureVisible(find.byKey(const ValueKey('member-action-save')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const ValueKey('member-action-save')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('新增客户'), findsOneWidget);
      expect(find.text('打开新增会员'), findsNothing);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('打开新增会员'), findsOneWidget);
      expect(find.text('新增客户'), findsNothing);
    });

    testWidgets('充值 / 调整积分弹窗：校验、余额与积分/等级实时更新', (tester) async {
      _setView(tester);
      await _pumpMember(tester);

      // 充值弹窗
      await tester.tap(find.byKey(const ValueKey('member-action-recharge')));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('客户充值'), findsOneWidget);
      expect(find.text('默认零售客户 · 当前余额 ¥0.00'), findsOneWidget);
      expect(find.text('输入充值金额，保存后余额实时更新'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('member-dialog-cancel')));
      await tester.pump(const Duration(milliseconds: 160));
      expect(find.text('客户充值'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('member-action-recharge')));
      await tester.pump(const Duration(milliseconds: 220));
      await tester.enterText(
          _editableOf(const ValueKey('member-dialog-input')), 'abc');
      await tester.tap(find.byKey(const ValueKey('member-dialog-confirm')));
      await tester.pump(const Duration(milliseconds: 160));
      expect(find.text('请输入有效数值'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.enterText(
          _editableOf(const ValueKey('member-dialog-input')), '0');
      await tester.tap(find.byKey(const ValueKey('member-dialog-confirm')));
      await tester.pump(const Duration(milliseconds: 160));
      expect(find.text('充值金额需大于 0'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.enterText(
          _editableOf(const ValueKey('member-dialog-input')), '88.5');
      await tester.tap(find.byKey(const ValueKey('member-dialog-confirm')));
      await tester.pump(const Duration(milliseconds: 160));
      expect(find.text('客户充值'), findsNothing);
      expect(find.text('¥88.50'), findsOneWidget);

      // 调整积分弹窗
      await tester.tap(find.byKey(const ValueKey('member-action-points')));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('调整积分'), findsNWidgets(2)); // 弹窗标题 + 背景按钮
      expect(find.text('默认零售客户 · 当前可用积分 120'), findsOneWidget);
      expect(find.text('正数增加积分，负数扣减积分'), findsOneWidget);
      await tester.enterText(
          _editableOf(const ValueKey('member-dialog-input')), '-999');
      await tester.tap(find.byKey(const ValueKey('member-dialog-confirm')));
      await tester.pump(const Duration(milliseconds: 160));
      expect(find.text('积分不能为负数'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.enterText(
          _editableOf(const ValueKey('member-dialog-input')), '80');
      await tester.tap(find.byKey(const ValueKey('member-dialog-confirm')));
      await tester.pump(const Duration(milliseconds: 160));
      expect(find.byKey(const ValueKey('member-dialog')), findsNothing);
      // 120 + 80 = 200 -> 可用积分 200，累计积分达到银牌门槛
      expect(find.text('200'), findsOneWidget);
      expect(find.text('银牌会员'), findsWidgets);
    });

    testWidgets('完整会员数据：地址/标签/备注/历史单据与单据明细浮层', (tester) async {
      _setView(tester);
      await _pumpMember(tester, memberId: 3);

      expect(find.text('张先生'), findsWidgets);
      expect(find.text('银牌会员'), findsNWidgets(2));
      expect(find.text('8801 2345 6789'), findsWidgets);
      expect(find.text('张伟'), findsOneWidget);
      expect(find.text('男'), findsOneWidget);
      expect(find.text('1990-01-01'), findsOneWidget);
      expect(find.text('广东省广州市白云区机场路 88 号'), findsOneWidget);
      expect(find.text('260'), findsOneWidget);
      expect(find.text('¥150.50'), findsOneWidget);
      expect(find.text('¥1,280.00'), findsOneWidget);
      expect(find.text('注册：2025-06-18 10:20'), findsOneWidget);
      expect(find.text('最近消费：2026-12-20 16:45'), findsOneWidget);
      expect(find.text('消费次数：2 次'), findsOneWidget);
      expect(find.text('客单价：¥640.00'), findsOneWidget);
      expect(find.text('重点客户'), findsOneWidget);
      expect(find.text('高频复购'), findsOneWidget);
      expect(find.text('月结客户'), findsOneWidget);
      expect(find.text('送货前电话联系，优先上午配送'), findsOneWidget);
      expect(find.text('历史单据（2）'), findsOneWidget);
      expect(find.text('XS202612200011'), findsOneWidget);
      expect(find.text('XS202612180014'), findsOneWidget);
      expect(find.text('销售单'), findsNWidgets(2));
      expect(find.text('¥780.00'), findsOneWidget);
      expect(find.text('¥500.00'), findsOneWidget);

      await tester.ensureVisible(
          find.byKey(const ValueKey('member-history-XS202612200011')));
      await tester.pump(const Duration(milliseconds: 150));
      await tester
          .tap(find.byKey(const ValueKey('member-history-XS202612200011')));
      await _settle(tester);
      expect(find.text('单据明细'), findsOneWidget);
      expect(find.text('2 笔'), findsOneWidget);
      expect(find.text('合计金额'), findsOneWidget);
      expect(find.text('¥1,280.00'), findsWidgets);
      expect(find.text('已收款'), findsOneWidget);
      expect(find.text('部分收款'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('member-doc-close')));
      await _settle(tester);
      expect(find.text('单据明细'), findsNothing);
    });

    testWidgets('会员不存在：空态提示', (tester) async {
      _setView(tester);
      await _pumpMember(tester, memberId: 9999);
      expect(find.text('会员不存在或已失效'), findsOneWidget);
      expect(find.byKey(const ValueKey('member-action-edit')), findsNothing);
    });

    testWidgets('批发客户概览不再重复显示两个「批发客户」标签', (tester) async {
      _setView(tester);
      await _pumpMember(tester, memberId: 2);
      final overview = find.byKey(const ValueKey('member-group-overview'));
      expect(overview, findsOneWidget);
      expect(
        find.descendant(of: overview, matching: find.text('批发客户')),
        findsOneWidget,
      );
      // 会员等级卡仍保留「批发客户统一…」的业务说明，与概览标签不是同一个位置。
      expect(find.textContaining('批发客户统一为「批发客户」'), findsOneWidget);
    });

    testWidgets('会员详情视觉基线（查看态 / 新增态）', (tester) async {
      _setView(tester);
      await _pumpMember(tester);
      await _settle(tester);
      await expectLater(
        find.byType(ZxMemberDetailPage),
        matchesGoldenFile('goldens/member-detail-view.png'),
      );
      await _pumpMember(tester, isNew: true);
      await _settle(tester);
      await expectLater(
        find.byType(ZxMemberDetailPage),
        matchesGoldenFile('goldens/member-detail-new.png'),
      );
    });
  });
}
