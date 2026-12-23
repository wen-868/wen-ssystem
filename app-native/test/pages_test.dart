/// 启动/登录页结构验证：确认页面能正常 build、关键元素齐全、Hero tag 一致
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/splash/splash_page.dart';
import 'package:zxform_engine/src/splash/login_page.dart';
import 'package:zxform_engine/src/splash/zx_logo_painter.dart';


void _setTestView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('11. 启动页结构', () {
    testWidgets('启动页可正常渲染，logo/标题齐全', (tester) async {
    _setTestView(tester);
      await tester.pumpWidget(
        const MaterialApp(home: SplashPage(onNavigate: _noop)),
      );
      // 推进到 6s 让所有 Future.delayed 定时器触发完（H5 时间线跳转 5424ms），避免 pending timer 断言
      await tester.pump(const Duration(milliseconds: 6000));
      await tester.pump();

      // logo CustomPaint 存在
      expect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is ZxLogoPainter), findsWidgets);
      // 品牌名四字（双层渐变：基础层 + 高光层，各字 2 个 Text）
      expect(find.text('智'), findsWidgets);
      expect(find.text('享'), findsWidgets);
      expect(find.text('全'), findsWidgets);
      expect(find.text('链'), findsWidgets);
      // Hero tag 正确
      final heroes = tester.widgetList<Hero>(find.byType(Hero)).toList();
      expect(heroes.any((h) => h.tag == kLogoHeroTag), isTrue);
    });

    testWidgets('启动页按时长后触发 onNavigate', (tester) async {
    _setTestView(tester);
      var navigated = false;
      await tester.pumpWidget(
        MaterialApp(home: SplashPage(onNavigate: () => navigated = true)),
      );
      // 推进 6 秒（覆盖 H5 时间线 5424ms 跳转）
      await tester.pump(const Duration(milliseconds: 6000));
      await tester.pump();
      expect(navigated, isTrue);
    });
  });

  group('12. 登录页结构', () {
    testWidgets('登录页可正常渲染，输入框/按钮/文案齐全', (tester) async {
    _setTestView(tester);
      await tester.pumpWidget(
        const MaterialApp(home: LoginPage(onLoginSuccess: _noop)),
      );
      await tester.pump(const Duration(milliseconds: 1000));

      expect(find.text('欢迎回来'), findsOneWidget);
      expect(find.text('智享全链 · AI 数字员工平台'), findsOneWidget);
      expect(find.text('进入工作台'), findsOneWidget);
      expect(find.text('还没有账号？'), findsOneWidget);
      expect(find.text('立即注册'), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(2)); // 账号+密码
      // Hero tag 与启动页一致
      final heroes = tester.widgetList<Hero>(find.byType(Hero)).toList();
      expect(heroes.any((h) => h.tag == kLogoHeroTag), isTrue);
    });

    testWidgets('空提交显示校验错误', (tester) async {
    _setTestView(tester);
      await tester.pumpWidget(
        const MaterialApp(home: LoginPage(onLoginSuccess: _noop)),
      );
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.tap(find.text('进入工作台'));
      await tester.pump();
      expect(find.text('请输入账号'), findsWidgets);
      expect(find.text('请输入密码'), findsWidgets);
    });

    testWidgets('切换到注册页', (tester) async {
    _setTestView(tester);
      await tester.pumpWidget(
        const MaterialApp(home: LoginPage(onLoginSuccess: _noop)),
      );
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.tap(find.text('立即注册'));
      await tester.pump();
      expect(find.text('创建账号'), findsOneWidget);
      expect(find.text('开通你的智享全链工作台'), findsOneWidget);
      expect(find.text('提交注册申请'), findsOneWidget);
    });

    testWidgets('密码显隐切换', (tester) async {
    _setTestView(tester);
      await tester.pumpWidget(
        const MaterialApp(home: LoginPage(onLoginSuccess: _noop)),
      );
      await tester.pump(const Duration(milliseconds: 1000));
      final fields = tester.widgetList<TextField>(find.byType(TextField)).toList();
      expect(fields[1].obscureText, isTrue);
      await tester.tap(find.byIcon(Icons.visibility_off_outlined));
      await tester.pump();
      final fields2 = tester.widgetList<TextField>(find.byType(TextField)).toList();
      expect(fields2[1].obscureText, isFalse);
    });
  });
}

void _noop() {}
