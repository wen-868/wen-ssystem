import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/render/zx_form_entry.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  group('五大主页面完整性与 H5 长尾融合', () {
    test('经营/商品/AI/功能/我的均有真实入口接线，无空占位入口', () {
      final shell = _read('lib/src/pages/zx_main_shell.dart');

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
        expect(shell.contains(route), isTrue, reason: route);
      }
      expect(shell.contains("'/pages/products/product-detail'"), isTrue);

      // AI 页已接原生 AI 客户端，不再用本地假回复冒充。
      expect(shell.contains('ZxAiClient'), isTrue);
      expect(shell.contains('_ai.chat('), isTrue);
      expect(shell.contains('_messages.add(_AiBubble.user'), isTrue);
      expect(shell.contains('确认执行'), isTrue);

      // 我的：账号卡、4 个快捷入口、门店管理 4 项、系统 5 项全部有路由。
      final profile =
          shell.substring(shell.indexOf('class _ZxProfilePageState'));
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

    test('功能主页面搜索真实过滤；全部功能、四大开单与高频 H5/原生入口齐备', () async {
      final src = _read('lib/src/render/zx_form_entry.dart');
      for (final label in <String>[
        '全部功能',
        '销售开单',
        '采购开单',
        '收付款',
        '退货单',
        '订单管理',
        '会员管理',
        '供应商管理',
        '库存管理',
        '库存调整/盘点',
        '采购入库',
        '付款单',
        '采购退货',
        '客户/会员',
        '供应商',
        '商品详情',
      ]) {
        expect(src.contains("'$label'"), isTrue, reason: label);
      }
      expect(src.contains('TextField('), isTrue, reason: '搜索框必须可输入');
      expect(src.contains('function-search-input'), isTrue);
      expect(src.contains('未找到'), isTrue);
      expect(
        src.contains('pushNamed(') &&
            src.contains('/hybrid/route?route=') &&
            src.contains('pages/functions/functions'),
        isTrue,
        reason: '“全部功能”必须直接打开完整 H5 功能中心，不能再切回当前原生页',
      );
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

      expect(find.text('全部功能'), findsOneWidget);
      expect(find.text('销售开单'), findsOneWidget);
      expect(find.text('库存管理'), findsOneWidget);
      expect(find.text('供应商管理'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('function-search-input')),
        '库存',
      );
      await tester.pump();
      expect(find.text('库存管理'), findsOneWidget);
      expect(find.text('库存调整/盘点'), findsOneWidget);
      expect(find.text('销售开单'), findsNothing);
      expect(find.text('全部功能'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('function-search-input')),
        '不存在',
      );
      await tester.pump();
      expect(find.text('未找到「不存在」相关功能'), findsOneWidget);
      expect(find.text('全部功能'), findsOneWidget);
    });
  });
}
