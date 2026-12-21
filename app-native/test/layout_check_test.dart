import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/splash/splash_page.dart';
import 'package:zxform_engine/src/splash/login_page.dart';
import 'package:zxform_engine/main.dart' show ZxFormApp;


void _setTestView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main(){

  testWidgets('启动页 390x844 无布局异常', (tester) async {
    _setTestView(tester);
    await tester.pumpWidget(MaterialApp(home: SplashPage(onNavigate: (){})));
    final exs = <String>[];
    for (final d in [200,400,600,800,600,400,300,300,200,200,200,600,600,600]) {
      await tester.pump(Duration(milliseconds: d));
      final e = tester.takeException();
      if (e != null) exs.add('$e');
    }
    expect(exs, isEmpty, reason: '启动页异常: ${exs.join(' | ')}');
  });

  testWidgets('登录页 390x844 无布局异常', (tester) async {
    _setTestView(tester);
    await tester.pumpWidget(MaterialApp(home: LoginPage(onLoginSuccess: (){})));
    final exs = <String>[];
    for (final d in [100,200,300,400,600,600,600,500,500]) {
      await tester.pump(Duration(milliseconds: d));
      final e = tester.takeException();
      if (e != null) {
        exs.add('$e');
      }
    }
    expect(exs, isEmpty, reason: '登录页异常: ${exs.join(' | ')}');
  });

  testWidgets('启动→登录真实转场全程无异常', (tester) async {
    _setTestView(tester);
    await tester.pumpWidget(ZxFormApp());
    final exs = <String>[];
    // H5 时间线 5424ms 启动 + 860ms 转场 + 登录入场
    for (final d in List.filled(26, 250)) {
      await tester.pump(Duration(milliseconds: d));
      final e = tester.takeException();
      if (e != null) {
        print('FULL_EX_START');
        print(e.toString());
        print('FULL_EX_END');
        exs.add('caught');
      }
    }
    expect(exs, isEmpty, reason: '转场异常发生 ${exs.length} 次');
    // 转场结束后应已在登录页
    expect(find.byType(LoginPage), findsOneWidget);
  });
}
