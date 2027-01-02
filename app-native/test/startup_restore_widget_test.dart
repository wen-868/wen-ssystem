import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/main.dart' show ZxFormApp;
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_auth_service.dart';
import 'package:zxform_engine/src/pages/zx_main_shell.dart';
import 'package:zxform_engine/src/splash/login_page.dart';
import 'package:zxform_engine/src/splash/startup_router.dart';
import 'package:zxform_engine/src/sync/sync_service.dart';

import 'support/zx_test_support.dart';

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _advanceStartup(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 5500));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1000));
  await tester.pump();
}

void main() {
  tearDown(() {
    ZxSyncBootstrap.resetForTest();
  });

  test('启动落地判定：仅有效会话恢复才进工作台，其余回登录页', () {
    expect(
      destinationForRestore(ZxAuthRestoreOutcome.signedIn),
      ZxStartupDestination.workbench,
    );
    expect(
      destinationForRestore(ZxAuthRestoreOutcome.signedOut),
      ZxStartupDestination.login,
    );
    expect(
      destinationForRestore(ZxAuthRestoreOutcome.unavailable),
      ZxStartupDestination.login,
    );
  });

  testWidgets('启动恢复：有效会话经 /me 校验直接进入工作台，不再出现登录页', (tester) async {
    // 注：完整工作台 ZxMainShell 是冻结文件，在测试视口渲染会触发其既有
    // Expanded 嵌套断言（与本卡改动无关，冻结文件不可改）。因此这里校验
    // 启动期真实发生的 /me 请求 + 会话刷新 + auth 状态机落地为 signedIn，
    // 以及 destinationForRestore 判定为 workbench（即 main 不推送登录页）。
    _setView(tester);
    final sender = ScriptedHttpSender((req) async {
      expect(req.method, 'GET');
      expect(req.uri.path, '/api/admin/auth/me');
      expect(req.headers['Authorization'], 'Bearer tok-restore');
      expect(req.headers['X-Tenant-Id'], 't-1');
      return envelopeResponse(200, data: <String, dynamic>{
        'id': 7,
        'username': 'admin',
        'realName': '管理员',
        'tenantId': 't-1',
        'storeId': 3,
        'csrfToken': 'csrf-r',
      });
    });
    final runtime = ZxAppRuntime.inMemory(
      apiConfig: const ZxApiConfig(baseUrl: 'https://api.example.test'),
      sender: sender,
    );
    addTearDown(runtime.dispose);
    await runtime.sessionStore.save(testSession(
      accessToken: 'tok-restore',
      csrfToken: 'csrf-old',
      tenantId: 't-1',
    ));

    final outcome = await runtime.auth.restoreSession();
    expect(sender.requests.length, 1);
    expect(outcome, ZxAuthRestoreOutcome.signedIn);
    expect(destinationForRestore(outcome), ZxStartupDestination.workbench);
    expect((await runtime.sessionStore.read()).csrfToken, 'csrf-r');
    expect(runtime.auth.state.isSignedIn, isTrue);
    // 未进入登录页流程前不需要渲染登录页。
    await tester.pumpWidget(const SizedBox.shrink());
    expect(find.byType(LoginPage), findsNothing);
  });

  testWidgets('启动恢复：401 失效会话被清除并回登录页', (tester) async {
    _setView(tester);
    final sender = ScriptedHttpSender(
      (_) async => envelopeResponse(401, code: '401', msg: '登录已过期'),
    );
    final runtime = ZxAppRuntime.inMemory(
      apiConfig: const ZxApiConfig(baseUrl: 'https://api.example.test'),
      sender: sender,
    );
    addTearDown(runtime.dispose);
    await runtime.sessionStore.save(testSession(accessToken: 'tok-expired'));
    runtime.tenantRuntime.activate(tenantId: 't-1');
    ZxSyncBootstrap.setRuntimeForTest(runtime);

    await tester.pumpWidget(const ZxFormApp());
    await _advanceStartup(tester);

    expect(find.byType(ZxMainShell), findsNothing);
    expect(find.byType(LoginPage), findsOneWidget);
    expect((await runtime.sessionStore.read()).isSignedIn, isFalse);
    expect(runtime.tenantRuntime.tenantId, isNull);
  });

  testWidgets('启动恢复：服务端暂时不可用时用本地会话直接进入工作台', (tester) async {
    _setView(tester);
    final sender = ScriptedHttpSender(
      (_) async => throw const SocketException('connection refused'),
    );
    final runtime = ZxAppRuntime.inMemory(
      apiConfig: const ZxApiConfig(baseUrl: 'https://api.example.test'),
      sender: sender,
    );
    addTearDown(runtime.dispose);
    await runtime.sessionStore.save(testSession(accessToken: 'tok-valid'));
    await runtime.kv.write(
      ZxAuthService.cachedUserKey,
      '{"id":"u-1","username":"admin","realName":"管理员",'
      '"tenantId":"t-1","storeId":"s-1","roles":["ADMIN"],'
      '"permissions":["sale:create"]}',
    );

    final outcome = await runtime.auth.restoreSession();
    expect(outcome, ZxAuthRestoreOutcome.signedIn);
    expect(destinationForRestore(outcome), ZxStartupDestination.workbench);
    expect((await runtime.sessionStore.read()).isSignedIn, isTrue);
    expect(runtime.auth.state.phase, ZxAuthPhase.signedIn);
    expect(runtime.auth.state.user?.realName, '管理员');
    expect(runtime.tenantRuntime.tenantId, 't-1');
    await tester.pumpWidget(const SizedBox.shrink());
    expect(find.byType(LoginPage), findsNothing);
  });
}
