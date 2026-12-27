import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_auth_service.dart';
import 'package:zxform_engine/src/api/zx_shell_api.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/render/zx_profile_page.dart';
import 'package:zxform_engine/src/render/zx_theme.dart';

import 'support/zx_test_support.dart';

class _StubAuthService extends ZxAuthService {
  _StubAuthService(this._state)
      : super(
          api: ZxApiClient(
            config: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
          ),
          sessionStore: MemorySessionStorePort(),
        );

  final ZxAuthState _state;
  int logoutCalls = 0;

  @override
  ZxAuthState get state => _state;

  @override
  Future<void> logout() async {
    logoutCalls += 1;
  }
}

class _ProfileSender {
  _ProfileSender({
    this.superAdmin = true,
    this.permissions = const <String>['*'],
    this.shopFailures = 0,
    this.tenantFailures = 0,
    this.hours = '00:00-00:00',
    this.companyName = '13781871762发布候选B商户',
  });

  final bool superAdmin;
  final List<String> permissions;
  int shopFailures;
  int tenantFailures;
  final String hours;
  final String companyName;
  int shopCalls = 0;
  int tenantCalls = 0;
  late final _StubAuthService auth = _StubAuthService(
    ZxAuthState(
      phase: ZxAuthPhase.signedIn,
      user: ZxAuthUser(
        id: '7',
        tenantId: 't-1',
        storeId: '5',
        roles: <String>[superAdmin ? 'SUPER_ADMIN' : 'ADMIN'],
        permissions: permissions,
      ),
    ),
  );

  late final ScriptedHttpSender sender = ScriptedHttpSender((request) async {
    switch (request.uri.path) {
      case '/api/store/me':
        return envelopeResponse(200, data: <String, dynamic>{
          'realName': superAdmin ? '13781871762' : '张三',
          'role': superAdmin ? 'SUPER_ADMIN' : 'ADMIN',
          'roles': <String>[superAdmin ? 'SUPER_ADMIN' : 'ADMIN'],
          'permissions': permissions,
          'storeId': 5,
        });
      case '/api/store/info':
        return envelopeResponse(200, data: <String, dynamic>{
          'storeName': '总部旗舰店',
        });
      case '/api/admin/instant-retail/shop-config':
        shopCalls += 1;
        if (shopFailures > 0) {
          shopFailures -= 1;
          return envelopeResponse(500, code: '500', msg: '服务器内部错误');
        }
        return envelopeResponse(200, data: <String, dynamic>{
          'businessHours': hours,
        });
      case '/api/admin/sys-config/tenant-info':
        tenantCalls += 1;
        if (tenantFailures > 0) {
          tenantFailures -= 1;
          return envelopeResponse(500, code: '500', msg: '服务器内部错误');
        }
        return envelopeResponse(200, data: <String, dynamic>{
          'companyName': companyName,
        });
      default:
        return envelopeResponse(404, code: '404', msg: 'not found');
    }
  });
}

ZxShellApi _api(_ProfileSender source) {
  final client = ZxApiClient(
    config: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
    sessionStore: MemorySessionStorePort(initial: testSession()),
    sender: source.sender,
    idGenerator: SequenceIdGenerator(),
    clock: FixedClockPort(DateTime.utc(2026, 12, 28)),
  );
  return ZxShellApi(client: client);
}

ZxAuthService _auth(_ProfileSender source) => source.auth;

Future<void> _pumpProfile(
  WidgetTester tester,
  _ProfileSender source, {
  required void Function(String path) onNavigate,
  bool settle = false,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ZxTheme.light,
      home: Scaffold(
        body: ZxProfilePage(
          onNavigate: onNavigate,
          api: _api(source),
          authService: _auth(source),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  if (settle) {
    await tester.pump(const Duration(milliseconds: 700));
  }
}

void main() {
  testWidgets('我的页 390×844 结构与 H5 真源一致，配置失败为非阻断提示', (tester) async {
    final paths = <String>[];
    final source = _ProfileSender(
      shopFailures: 1,
      tenantFailures: 0,
      hours: '00:00-00:00',
      companyName: '13781871762发布候选B商户',
    );
    await _pumpProfile(tester, source, onNavigate: paths.add, settle: true);

    expect(find.text('我的'), findsOneWidget);
    expect(find.text('门店营业配置暂时无法读取，不影响账号信息与退出登录'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('13781871762'), findsOneWidget);
    expect(find.text('13781871762发布候选B商户'), findsOneWidget);
    expect(find.text('状态未知'), findsOneWidget);
    expect(find.text('工作记录'), findsOneWidget);
    expect(find.text('库存预警'), findsOneWidget);
    expect(find.text('对账'), findsOneWidget);
    expect(find.text('打印设置'), findsOneWidget);
    expect(find.text('门店管理'), findsOneWidget);
    expect(find.text('系统'), findsOneWidget);
    expect(find.text('退出登录'), findsOneWidget);
    expect(find.byType(Icon), findsNothing);
    for (final icon in <String>[
      'prf-work',
      'prf-todo',
      'prf-recon',
      'prf-print',
      'prf-store',
      'prf-clock',
      'prf-setting',
      'prf-consume',
      'prf-service',
      'prf-close',
    ]) {
      expect(find.byKey(ValueKey('profile-svg-$icon')), findsOneWidget);
    }
    expect(
      find.byKey(const ValueKey('profile-svg-prf-staff')),
      findsNWidgets(2),
    );
    expect(source.shopCalls, 1);
    expect(source.tenantCalls, 1);

    final header = tester.getRect(find.byKey(const ValueKey('profile-header')));
    expect(header.height, moreOrLessEquals(45.76, epsilon: 0.05));

    final card =
        tester.getRect(find.byKey(const ValueKey('profile-account-card')));
    expect(card.left, moreOrLessEquals(12.48, epsilon: 0.1));
    expect(card.width, moreOrLessEquals(365.04, epsilon: 0.3));
    expect(card.top, moreOrLessEquals(111.28, epsilon: 2.5));
    expect(card.height, moreOrLessEquals(98.0, epsilon: 3));

    final shortcuts =
        tester.getRect(find.byKey(const ValueKey('profile-shortcuts')));
    expect(shortcuts.left, moreOrLessEquals(12.48, epsilon: 0.1));
    expect(shortcuts.top, moreOrLessEquals(card.bottom + 12.48, epsilon: 0.2));
    expect(shortcuts.height, moreOrLessEquals(105.27, epsilon: 3));

    await expectLater(
      find.byType(ZxProfilePage),
      matchesGoldenFile('goldens/profile-page.png'),
    );
  });

  testWidgets('重试读取营业配置后提示消失，营业中状态与角色文案随真实数据更新', (tester) async {
    final paths = <String>[];
    final source = _ProfileSender(
      shopFailures: 1,
      tenantFailures: 1,
      superAdmin: false,
      hours: '00:00-00:00',
      companyName: '测试企业',
    );
    await _pumpProfile(tester, source, onNavigate: paths.add, settle: true);

    expect(find.text('门店营业配置暂时无法读取，不影响账号信息与退出登录'), findsOneWidget);
    expect(find.text('管理员'), findsOneWidget);
    expect(find.text('张三'), findsOneWidget);
    expect(find.text('状态未知'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('profile-config-retry')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(source.shopCalls, 2);
    expect(source.tenantCalls, 2);
    expect(find.byKey(const ValueKey('profile-config-notice')), findsNothing);
    expect(find.text('营业中'), findsOneWidget);
    expect(find.text('管理员'), findsOneWidget);
    expect(find.text('张三'), findsOneWidget);
  });

  testWidgets('权限门与全部路由接线：无权项隐藏，可见项逐一点击进入真实路由', (tester) async {
    final paths = <String>[];
    final source = _ProfileSender(permissions: const <String>[]);
    await _pumpProfile(tester, source, onNavigate: paths.add, settle: true);

    for (final hidden in <String>['库存预警', '对账', '员工管理', '岗位管理']) {
      expect(find.text(hidden), findsNothing, reason: hidden);
    }

    for (final visible in <String>['工作记录', '打印设置', '企业信息', '营业时间']) {
      expect(find.text(visible), findsOneWidget, reason: visible);
    }

    await tester.ensureVisible(find.text('工作记录'));
    await tester.tap(find.text('工作记录'));
    await tester.pump();
    expect(paths.last, '/pages/todos/todos');

    await tester.ensureVisible(find.text('打印设置'));
    await tester.tap(find.text('打印设置'));
    await tester.pump();
    expect(paths.last, '/pages-sub/admin/print/print-settings');

    for (final entry in <String, String>{
      '企业信息': '/pages-sub/admin/stores/stores',
      '营业时间': '/pages-sub/admin/stores/business-hours',
      '系统设置': '/pages-sub/admin/settings/settings',
      '消息推送': '/pages/notifications/notifications',
      '客服帮助': '/pages/ai-chat/ai-chat?scene=service',
      'AI 设置': '/pages/ai-chat/ai-chat',
      '关于': '/pages-sub/settings/about',
    }.entries) {
      await tester.ensureVisible(find.text(entry.key));
      await tester.tap(find.text(entry.key));
      await tester.pump();
      expect(paths.last, entry.value, reason: entry.key);
    }
  });

  testWidgets('无权限用户不显示员工和岗位管理，账号卡整卡进入编辑', (tester) async {
    final paths = <String>[];
    final source = _ProfileSender(
      superAdmin: false,
      permissions: const <String>['inventory:adjust', 'report:finance'],
    );
    await _pumpProfile(tester, source, onNavigate: paths.add, settle: true);

    expect(find.text('库存预警'), findsOneWidget);
    expect(find.text('对账'), findsOneWidget);
    expect(find.text('员工管理'), findsNothing);
    expect(find.text('岗位管理'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('profile-account-card')));
    await tester.pump();
    expect(paths, <String>['/pages/profile/edit']);
  });

  testWidgets('按压缩放与状态点呼吸动效对齐 H5', (tester) async {
    final paths = <String>[];
    final source = _ProfileSender();
    await _pumpProfile(tester, source, onNavigate: paths.add, settle: true);

    final shortcut = find.byKey(const ValueKey('profile-shortcut-库存预警'));
    final gesture = await tester.startGesture(tester.getCenter(shortcut));
    await tester.pump(const Duration(milliseconds: 140));
    final shortcutScale = tester
        .widget<AnimatedScale>(
          find
              .descendant(of: shortcut, matching: find.byType(AnimatedScale))
              .first,
        )
        .scale;
    expect(shortcutScale, 0.94);
    await gesture.cancel();
    await tester.pump(const Duration(milliseconds: 140));

    final dot = find.byKey(const ValueKey('profile-status-dot'));
    final before = tester
        .widget<Opacity>(
          find.descendant(of: dot, matching: find.byType(Opacity)).first,
        )
        .opacity;
    await tester.pump(const Duration(seconds: 1));
    final after = tester
        .widget<Opacity>(
          find.descendant(of: dot, matching: find.byType(Opacity)).first,
        )
        .opacity;
    expect((after - before).abs(), greaterThan(0.1));
  });

  testWidgets('退出登录两段确认；第一次展开、第二次才调用退出', (tester) async {
    final paths = <String>[];
    final source = _ProfileSender();
    await _pumpProfile(tester, source, onNavigate: paths.add, settle: true);

    await tester.ensureVisible(find.text('退出登录'));
    await tester.tap(find.text('退出登录'));
    await tester.pump();
    expect(find.text('确认退出'), findsOneWidget);
    expect(
        find.byKey(const ValueKey('profile-logout-confirm')), findsOneWidget);
    expect(
      find.text('将同时清除本机记住的账号密码，下次需重新输入。再点一次确认退出。'),
      findsOneWidget,
    );
    expect(source.auth.logoutCalls, 0);

    await tester.tap(find.text('确认退出'));
    await tester.pump();
    expect(source.auth.logoutCalls, 1);
    expect(find.byKey(const ValueKey('profile-logout-confirm')), findsNothing);
  });
}
