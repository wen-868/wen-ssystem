import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/render/zx_form_entry.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  group('五大主页面完整性与 H5 长尾融合', () {
    test('经营/商品/AI/功能/我的均有真实入口接线，无空占位入口', () {
      final shell = _read('lib/src/pages/zx_main_shell.dart');
      final products = _read('lib/src/render/zx_products_page.dart');
      final aiPage = _read('lib/src/render/zx_ai_page.dart');
      final profile = _read('lib/src/render/zx_profile_page.dart');

      // 经营：搜索/扫码/消息/订单/待办/趋势均已接线。
      expect(shell.contains('fetchHomeOrders()'), isTrue);
      expect(shell.contains("'/pages/orders/orders'"), isTrue);
      expect(shell.contains("'/pages/notifications/notifications'"), isTrue);
      expect(shell.contains('_TrendChart('), isTrue);

      // 商品：建议核价、批量调价、价格异常均进入真实 H5 功能页。
      for (final route in <String>[
        '/pages-sub/product/price-review/price-review',
        '/pages-sub/product/batch-price/batch-price',
        '/pages-sub/product/price-anomaly/price-anomaly',
      ]) {
        expect(products.contains(route), isTrue, reason: route);
      }
      expect(products.contains("'/pages/products/product-detail'"), isTrue);

      // AI 页已接原生 AI 客户端，不再用本地假回复冒充。
      expect(shell.contains('ZxAiPage('), isTrue);
      expect(aiPage.contains('ZxAiClient'), isTrue);
      expect(aiPage.contains('_ai.chat('), isTrue);
      expect(aiPage.contains('_AiMessage.user'), isTrue);
      expect(aiPage.contains('确认执行'), isTrue);

      // 我的：账号卡、4 个快捷入口、门店管理 4 项、系统 5 项全部有路由。
      for (final route in <String>[
        '/pages/profile/edit',
        '/pages/todos/todos',
        '/pages-sub/product/stock-warning/stock-warning',
        '/pages-sub/finance/reconciliation/reconciliation',
        '/pages-sub/admin/print/print-settings',
        '/pages-sub/admin/stores/stores',
        '/pages-sub/admin/admin/employees',
        '/pages-sub/admin/roles/roles',
        '/pages-sub/admin/stores/business-hours',
        '/pages-sub/admin/settings/settings',
        '/pages/notifications/notifications',
        '/pages/ai-chat/ai-chat?scene=service',
        '/pages/ai-chat/ai-chat',
        '/pages-sub/settings/about',
      ]) {
        expect(profile.contains(route), isTrue, reason: route);
      }
      expect(
          profile.contains("_logoutConfirmVisible ? '确认退出' : '退出登录'"), isTrue);
      expect(
          profile.contains("widget.onNavigate('/pages/profile/edit')"), isTrue);
    });

    test('功能主页面与 H5 functions.vue 同源：开单/高频/数据工具/前台分组齐备且无其它表单', () async {
      final src = _read('lib/src/render/zx_form_entry.dart');
      for (final section in <String>[
        '开单入口',
        '高频功能',
        '数据 · 工具',
        '商品库存',
        '客户会员',
        '营销活动',
        '财务对账',
      ]) {
        expect(src.contains("'$section'"), isTrue, reason: section);
      }
      expect(src.contains("'其它表单'"), isFalse);
      expect(src.contains('_nativeEntries'), isFalse);
      for (final label in <String>[
        '销售开单',
        '采购开单',
        '收付款',
        '退货单',
        '单据管理',
        '库存管理',
        '供应商管理',
        '会员管理',
        '经营报表',
        '销售排行',
        '库存报表',
        '采购报表',
        '客户报表',
        '财务报表',
        '溯源查询',
        '商品分类',
        '价格管理',
        '批次管理',
        '盘点调拨',
        '报损报益',
        '会员等级',
        '积分管理',
        '储值卡',
        '收货地址',
        '优惠券',
        '营销活动',
        '秒杀活动',
        '拼团活动',
        '砍价活动',
        '社区营销',
        '收款管理',
        '应收账款',
        '费用支出',
        '对账单',
      ]) {
        expect(src.contains("'$label'"), isTrue, reason: label);
      }
      for (final forbidden in <String>[
        '库存调整/盘点',
        '客户/会员',
        'Icons.storefront_outlined',
      ]) {
        expect(src.contains(forbidden), isFalse, reason: forbidden);
      }
      for (final path in <String>[
        '/pages-sub/product/inventory/inventory',
        '/pages-sub/marketing/member/member-list',
        '/pages-sub/product/suppliers/suppliers',
        '/pages-sub/marketing/marketing/coupons',
        '/pages-sub/finance/reports/reports',
        '/pages-sub/product/trace/trace-query',
        '/pages-sub/finance/reconciliation/reconciliation',
      ]) {
        expect(src.contains(path), isTrue, reason: path);
      }
      expect(src.contains('TextField('), isTrue, reason: '搜索框必须可输入');
      expect(src.contains('function-search-input'), isTrue);
      expect(src.contains('未找到'), isTrue);
      expect(src.contains('onNavigate'), isTrue, reason: 'H5 长尾入口必须交给主壳受控路由');
      expect(src.contains('if (group.admin) continue;'), isTrue,
          reason: 'H5 functions.vue 以 includeAdmin=false 获取分组，后台管理组不得出现在功能页');
    });

    testWidgets('功能页搜索：真实输入过滤与无结果空态', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: ZxFormEntryPage()),
      );
      await tester.pump();

      expect(find.text('开单入口'), findsOneWidget);
      expect(find.text('高频功能'), findsOneWidget);
      expect(find.text('数据 · 工具'), findsOneWidget);
      expect(find.text('销售开单'), findsOneWidget);
      expect(find.text('库存管理'), findsOneWidget);
      expect(find.text('供应商管理'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('function-search-input')),
        '库存',
      );
      await tester.pump();
      expect(find.text('库存管理'), findsOneWidget);
      expect(find.text('库存报表'), findsOneWidget);
      expect(find.text('销售开单'), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('function-search-input')),
        '不存在',
      );
      await tester.pump();
      expect(find.text('未找到「不存在」相关功能'), findsOneWidget);
    });
  });
}
