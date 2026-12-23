import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_auth_service.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/splash/login_page.dart';

import 'support/zx_test_support.dart';

class _Harness {
  _Harness(
    Future<ZxHttpExchangeResponse> Function(ZxHttpExchangeRequest) handler, {
    Duration requestTimeout = const Duration(seconds: 15),
  }) {
    sender = ScriptedHttpSender(handler);
    sessionStore = MemorySessionStorePort();
    api = ZxApiClient(
      config: ZxApiConfig(
        baseUrl: 'https://api.example.test',
        requestTimeout: requestTimeout,
      ),
      sessionStore: sessionStore,
      sender: sender,
      idGenerator: SequenceIdGenerator(),
      clock: FixedClockPort(DateTime.utc(2026, 12, 24)),
    );
    auth = ZxAuthService(api: api, sessionStore: sessionStore);
  }

  late final ScriptedHttpSender sender;
  late final MemorySessionStorePort sessionStore;
  late final ZxApiClient api;
  late final ZxAuthService auth;
}

ZxHttpExchangeResponse _loginResponse() {
  return envelopeResponse(200, data: <String, dynamic>{
    'token': 'tok-widget-1',
    'csrfToken': 'csrf-widget-1',
    'expiresIn': 14400,
    'user': <String, dynamic>{
      'id': 7,
      'username': 'admin',
      'realName': '管理员',
      'roles': <String>['ADMIN'],
      'storeId': 3,
      'tenantId': 't-1',
    },
  });
}

Future<void> _pumpLogin(
  WidgetTester tester,
  _Harness harness, {
  required VoidCallback onLoginSuccess,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    home: LoginPage(
      onLoginSuccess: onLoginSuccess,
      authService: harness.auth,
    ),
  ));
  await tester.pump(const Duration(milliseconds: 1000));
}

Future<void> _fillLogin(
  WidgetTester tester, {
  required String account,
  required String pwd,
}) async {
  await tester.enterText(find.byType(TextField).at(0), account);
  await tester.enterText(find.byType(TextField).at(1), pwd);
}

Future<void> _fillRegister(
  WidgetTester tester, {
  String sms = '',
}) async {
  // 字段顺序：商户名称、联系人、手机号、管理员账号、密码、确认密码、验证码(可选)
  final fields = find.byType(TextField);
  final values = <String>[
    '星河商贸',
    '张三',
    '13800138000',
    'xinghe_admin',
    'Str0ng-Pass!',
    'Str0ng-Pass!',
    if (sms.isNotEmpty) sms,
  ];
  for (var i = 0; i < values.length; i++) {
    await tester.enterText(fields.at(i), values[i]);
  }
  await tester.pump();
}

Future<void> _drainSnackBar(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 300)); // 入场
  await tester.pump(const Duration(seconds: 2)); // 展示到期
  await tester.pump(const Duration(milliseconds: 300)); // 退场
}

void main() {
  testWidgets('真实登录：服务端响应前保持加载且不跳转，成功后才进入工作台', (tester) async {
    final pending = Completer<ZxHttpExchangeResponse>();
    final harness = _Harness((_) => pending.future);
    var navigated = false;
    await _pumpLogin(tester, harness, onLoginSuccess: () => navigated = true);
    await _fillLogin(tester, account: 'admin', pwd: 'Str0ng-Pass!');
    await tester.tap(find.text('进入工作台'));
    await tester.pump();

    expect(harness.sender.requests.length, 1);
    expect(harness.sender.requests.single.uri.path, '/api/store/auth/login');
    expect(navigated, isFalse);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // 超过旧伪登录 700ms 延时仍不得成功/跳转（响应未回）。
    await tester.pump(const Duration(milliseconds: 800));
    expect(navigated, isFalse);
    expect((await harness.sessionStore.read()).isSignedIn, isFalse);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    pending.complete(_loginResponse());
    await tester.pump();
    await tester.pump();
    expect(find.byIcon(Icons.check), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    expect(navigated, isTrue);
    expect((await harness.sessionStore.read()).isSignedIn, isTrue);
    expect((await harness.sessionStore.read()).tenantId, 't-1');
  });

  testWidgets('登录业务拒绝：显示服务端文案，不出现实现状态词且不跳转', (tester) async {
    final harness = _Harness(
      (_) async => envelopeResponse(400, code: '400', msg: '账号或密码错误'),
    );
    var navigated = false;
    await _pumpLogin(tester, harness, onLoginSuccess: () => navigated = true);
    await _fillLogin(tester, account: 'admin', pwd: 'wrong');
    await tester.tap(find.text('进入工作台'));
    await tester.pump();
    await tester.pump();

    expect(find.text('账号或密码错误'), findsOneWidget);
    expect(navigated, isFalse);
    expect((await harness.sessionStore.read()).isSignedIn, isFalse);
    for (final word in <String>['离线', '在线', '待同步', '同步中', '已同步', '本地', '云端']) {
      expect(find.textContaining(word), findsNothing);
    }
  });

  testWidgets('登录超时：显示重试提示且不跳转', (tester) async {
    final never = Completer<ZxHttpExchangeResponse>();
    final harness = _Harness(
      (_) => never.future,
      requestTimeout: const Duration(milliseconds: 100),
    );
    var navigated = false;
    await _pumpLogin(tester, harness, onLoginSuccess: () => navigated = true);
    await _fillLogin(tester, account: 'admin', pwd: 'pw');
    await tester.tap(find.text('进入工作台'));
    await tester.pump();
    expect(navigated, isFalse);

    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    expect(find.text('请求超时，请检查网络后重试'), findsOneWidget);
    expect(navigated, isFalse);
    expect((await harness.sessionStore.read()).isSignedIn, isFalse);
  });

  testWidgets('MFA 挑战 → 错误码保留挑战 → 正确动态码进入工作台', (tester) async {
    var verifyCalls = 0;
    final harness = _Harness((req) async {
      if (req.uri.path == '/api/store/auth/login') {
        return envelopeResponse(200, data: <String, dynamic>{
          'mfaRequired': true,
          'mfaToken': 'mfa-tok-widget',
        });
      }
      if (req.uri.path == '/api/admin/auth/mfa/verify') {
        verifyCalls++;
        if (verifyCalls == 1) {
          return envelopeResponse(400, code: '400', msg: '验证码错误或已过期，请重试');
        }
        final body = decodeRequestBody(req);
        expect(body['mfaToken'], 'mfa-tok-widget');
        expect(body['code'], '123456');
        return _loginResponse();
      }
      return envelopeResponse(404, code: '404', msg: 'not found');
    });
    var navigated = false;
    await _pumpLogin(tester, harness, onLoginSuccess: () => navigated = true);
    await _fillLogin(tester, account: 'admin', pwd: 'pw');
    await tester.tap(find.text('进入工作台'));
    await tester.pump();
    await tester.pump();

    expect(find.text('请输入 6 位动态验证码'), findsWidgets);
    expect(find.text('验证并进入'), findsOneWidget);
    expect(navigated, isFalse);
    expect((await harness.sessionStore.read()).isSignedIn, isFalse);

    // 动态码格式本地校验
    await tester.enterText(find.byType(TextField).at(2), '12');
    await tester.ensureVisible(find.text('验证并进入'));
    await tester.tap(find.text('验证并进入'));
    await tester.pump();
    expect(verifyCalls, 0);
    expect(find.text('请输入 6 位动态验证码'), findsWidgets);

    // 错误验证码：保留挑战可重试
    await tester.enterText(find.byType(TextField).at(2), '000000');
    await tester.tap(find.text('验证并进入'));
    await tester.pump();
    await tester.pump();
    expect(verifyCalls, 1);
    expect(find.text('验证码错误或已过期，请重试'), findsOneWidget);
    expect(find.text('验证并进入'), findsOneWidget);
    expect(navigated, isFalse);
    expect(harness.auth.state.phase, ZxAuthPhase.mfaRequired);

    // 正确验证码
    await tester.enterText(find.byType(TextField).at(2), '123456');
    await tester.tap(find.text('验证并进入'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(verifyCalls, 2);
    expect(navigated, isTrue);
    expect((await harness.sessionStore.read()).isSignedIn, isTrue);
  });

  testWidgets('注册配置开启短信验证：显示验证码并必填，提交后展示服务端受理提示', (tester) async {
    final registerBodies = <Map<String, dynamic>>[];
    final smsBodies = <Map<String, dynamic>>[];
    final harness = _Harness((req) async {
      switch (req.uri.path) {
        case '/api/tenant/register/config':
          return envelopeResponse(
            200,
            data: <String, dynamic>{'smsVerifyEnabled': true},
          );
        case '/api/tenant/register/sms-code':
          smsBodies.add(decodeRequestBody(req));
          return envelopeResponse(200, data: <String, dynamic>{'message': '验证码已发送'});
        case '/api/tenant/register':
          registerBodies.add(decodeRequestBody(req));
          return envelopeResponse(200, data: <String, dynamic>{
            'applicationId': 5,
            'message': '申请已提交，等待平台管理员审核',
          });
        default:
          return envelopeResponse(404, code: '404', msg: 'not found');
      }
    });
    var navigated = false;
    await _pumpLogin(tester, harness, onLoginSuccess: () => navigated = true);
    await tester.tap(find.text('立即注册'));
    await tester.pump();
    await tester.pump();

    expect(find.text('创建账号'), findsOneWidget);
    expect(find.text('获取验证码'), findsOneWidget);
    expect(find.text('提交注册申请'), findsOneWidget);
    expect(harness.sender.requests.first.uri.path, '/api/tenant/register/config');

    // 请求短信验证码
    await tester.enterText(find.byType(TextField).at(2), '13800138000');
    await tester.ensureVisible(find.text('获取验证码'));
    await tester.tap(find.text('获取验证码'));
    await tester.pump();
    await tester.pump();
    expect(find.text('验证码已发送'), findsOneWidget);
    expect(smsBodies.single['mobile'], '13800138000');
    await _drainSnackBar(tester);

    await _fillRegister(tester);
    // 未填验证码：本地必填拦截，不发注册请求
    await tester.ensureVisible(find.text('提交注册申请'));
    await tester.tap(find.text('提交注册申请'));
    await tester.pump();
    expect(
      harness.sender.requests.where((r) => r.uri.path == '/api/tenant/register').length,
      0,
    );
    expect(find.text('请输入验证码'), findsWidgets);

    await tester.enterText(find.byType(TextField).at(6), '654321');
    await tester.tap(find.text('提交注册申请'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      harness.sender.requests.where((r) => r.uri.path == '/api/tenant/register').length,
      1,
    );
    expect(registerBodies.length, 1);
    final body = registerBodies.single;
    expect(body['companyName'], '星河商贸');
    expect(body['contactPerson'], '张三');
    expect(body['contactMobile'], '13800138000');
    expect(body['adminUsername'], 'xinghe_admin');
    expect(body['adminPassword'], 'Str0ng-Pass!');
    expect(body['sms_code'], '654321');
    expect(find.text('申请已提交，等待平台管理员审核'), findsOneWidget);
    expect(navigated, isFalse);
    expect(find.text('欢迎回来'), findsOneWidget); // 已切回登录视图，不是直接登录
    expect((await harness.sessionStore.read()).isSignedIn, isFalse);
    await _drainSnackBar(tester);
  });

  testWidgets('注册配置关闭短信验证：不显示验证码字段，提交不携带 sms_code', (tester) async {
    final harness = _Harness((req) async {
      switch (req.uri.path) {
        case '/api/tenant/register/config':
          return envelopeResponse(
            200,
            data: <String, dynamic>{'smsVerifyEnabled': false},
          );
        case '/api/tenant/register':
          final body = decodeRequestBody(req);
          expect(body.containsKey('sms_code'), isFalse);
          expect(body['companyName'], '星河商贸');
          return envelopeResponse(200, data: <String, dynamic>{
            'applicationId': 6,
            'message': '申请已提交，等待平台管理员审核',
          });
        default:
          return envelopeResponse(404, code: '404', msg: 'not found');
      }
    });
    var navigated = false;
    await _pumpLogin(tester, harness, onLoginSuccess: () => navigated = true);
    await tester.tap(find.text('立即注册'));
    await tester.pump();
    await tester.pump();

    expect(find.text('获取验证码'), findsNothing);
    await _fillRegister(tester);
    await tester.ensureVisible(find.text('提交注册申请'));
    await tester.tap(find.text('提交注册申请'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      harness.sender.requests.where((r) => r.uri.path == '/api/tenant/register').length,
      1,
    );
    expect(find.text('申请已提交，等待平台管理员审核'), findsOneWidget);
    expect(navigated, isFalse);
    expect((await harness.sessionStore.read()).isSignedIn, isFalse);
    await _drainSnackBar(tester);
  });

  testWidgets('注册被服务端拒绝（重复账号/弱密码）：显示业务文案，不显示伪成功', (tester) async {
    var registerCalls = 0;
    final messages = <String>['该管理员账号已被使用', '密码不符合要求：长度至少 8 位'];
    final harness = _Harness((req) async {
      switch (req.uri.path) {
        case '/api/tenant/register/config':
          return envelopeResponse(
            200,
            data: <String, dynamic>{'smsVerifyEnabled': false},
          );
        case '/api/tenant/register':
          final msg = messages[registerCalls++];
          return envelopeResponse(400, code: '400', msg: msg);
        default:
          return envelopeResponse(404, code: '404', msg: 'not found');
      }
    });
    var navigated = false;
    await _pumpLogin(tester, harness, onLoginSuccess: () => navigated = true);
    await tester.tap(find.text('立即注册'));
    await tester.pump();
    await tester.pump();
    await _fillRegister(tester);
    await tester.ensureVisible(find.text('提交注册申请'));

    await tester.tap(find.text('提交注册申请'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('该管理员账号已被使用'), findsOneWidget);
    expect(find.textContaining('申请已提交'), findsNothing);
    expect(find.text('创建账号'), findsOneWidget);
    expect(navigated, isFalse);

    await tester.tap(find.text('提交注册申请'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('密码不符合要求：长度至少 8 位'), findsOneWidget);
    expect(find.text('创建账号'), findsOneWidget);
    expect(registerCalls, 2);
    expect((await harness.sessionStore.read()).isSignedIn, isFalse);
  });
}
