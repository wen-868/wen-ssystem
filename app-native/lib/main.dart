/// ZXForm Engine — App 入口
///
/// 导航链：启动页 → 登录页 → 功能/表单入口页
/// 启动页 logo 通过 Hero 飞到登录页（原生共享元素过渡）。
/// 使用 Navigator 路由推送，保证 Hero 跨页动画生效。

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'src/render/zx_theme.dart';
import 'src/splash/splash_page.dart';
import 'src/splash/login_page.dart';
import 'src/pages/zx_main_shell.dart';
import 'src/render/zx_form_primitives.dart';
import 'src/render/zx_doc_page.dart';
import 'src/render/zx_member_detail_page.dart';
import 'src/render/zx_supplier_detail_page.dart';
import 'src/render/zx_order_detail_page.dart';
import 'src/render/zx_orders_page.dart';
import 'src/sync/sync_service.dart';
import 'src/foundation/platform_ports.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // 全屏（edge-to-edge）：页面内容延伸到状态栏/导航栏下方，系统栏透明
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.dark,
  ));
  WidgetsBinding.instance.addObserver(_ZxLifecycleBridge());
  runApp(const ZxFormApp());
}

class _ZxLifecycleBridge extends WidgetsBindingObserver {
  _ZxLifecycleBridge();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final signal = switch (state) {
      AppLifecycleState.resumed => AppLifecycleSignal.resumed,
      AppLifecycleState.paused => AppLifecycleSignal.paused,
      AppLifecycleState.inactive => AppLifecycleSignal.inactive,
      AppLifecycleState.detached => AppLifecycleSignal.detached,
      _ => AppLifecycleSignal.inactive,
    };
    ZxSyncBootstrap.defaultLifecycle.emit(signal);
  }
}

class ZxFormApp extends StatelessWidget {
  const ZxFormApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '智享全链',
      theme: ZxTheme.light,
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      navigatorKey: _navigatorKey,
      builder: (context, child) => ZxPointerTracker(
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      home: const SplashPage(
        onNavigate: _gotoLogin,
      ),
      onGenerateRoute: _onGenerateRoute,
    );
  }

  static void _gotoLogin() {
    // 由 SplashPage 回调触发；通过全局 navigatorKey 推送登录页。
    // 原文件 morph：logo + 标题共享元素飞行 860ms（cubic-bezier(.65,0,.35,1)），
    // 背景不变、表单元素 stagger 淡入。这里让 Hero 主导飞行，
    // 不做整页 FadeTransition（会遮掉共享元素），仅给新路由一个透明底板。
    _navigatorKey.currentState?.pushReplacement(
      PageRouteBuilder<void>(
        settings: const RouteSettings(
            name: '/login', arguments: kMorphFlightRouteArg),
        pageBuilder: (_, __, ___) => LoginPage(onLoginSuccess: _gotoWorkbench),
        transitionDuration: const Duration(milliseconds: 860),
        // 整体转场：登录页整页淡入 + 缩放/上浮入场（对应 H5 .login-card-wrap
        // opacity/scale(.92→1)/translateY(16→0) 280ms 入场），与 logo+标题飞行同步
        transitionsBuilder: (_, anim, __, child) {
          // 仅淡入：Transform.scale 会污染 Hero 目标 rect 测量（飞行终点被压缩变形），
          // 整页淡入 + logo/标题 Hero 飞行即与 H5 的 morph + .login-card-wrap opacity 入场一致。
          const curved = Interval(
            0.0,
            0.33,
            curve: Cubic(0.16, 1.0, 0.30, 1.0),
          );
          final t = CurvedAnimation(parent: anim, curve: curved);
          return FadeTransition(opacity: t, child: child);
        },
      ),
    );
  }

  static void _gotoWorkbench() {
    // 登录后刷新会话（占位上下文，不含敏感明文日志）；触发静默补传。
    ZxSyncBootstrap.defaultSessionStore.save(const SessionContext(
      accessToken: 'session-present',
      tenantId: 'local-tenant',
      storeId: 'default-store',
      userId: 'local-user',
    ));
    ZxSyncBootstrap.defaultLifecycle.emit(AppLifecycleSignal.resumed);
    _navigatorKey.currentState?.pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const ZxMainShell()),
    );
  }

  static final GlobalKey<NavigatorState> _navigatorKey =
      GlobalKey<NavigatorState>();

  static Route<dynamic>? _onGenerateRoute(RouteSettings settings) {
    final rawName = settings.name ?? '';
    final uri = Uri.tryParse(rawName);
    switch (uri?.path ?? rawName) {
      case '/login':
        return MaterialPageRoute<void>(
          builder: (_) => LoginPage(onLoginSuccess: _gotoWorkbench),
        );
      case '/workbench':
        return MaterialPageRoute<void>(builder: (_) => const ZxMainShell());
      case '/pages/orders/orders':
        return MaterialPageRoute<void>(
          builder: (_) => const ZxOrdersPage(),
        );
      case '/pages-sub/product/suppliers/detail':
        final query = uri?.queryParameters ?? const <String, String>{};
        final rawId = query['id'] ?? '';
        final isNew = rawId == 'new' || query['new'] == '1';
        final id = int.tryParse(rawId) ?? 0;
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => ZxSupplierDetailPage(
            supplierId: id,
            isNew: isNew,
          ),
        );
      case '/pages-sub/marketing/member/member-detail':
        final query = uri?.queryParameters ?? const <String, String>{};
        final id = int.tryParse(query['id'] ?? '') ?? 0;
        final isNew = query['new'] == '1';
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => ZxMemberDetailPage(memberId: id, isNew: isNew),
        );
      case '/pages/sales/returns':
        final query = uri?.queryParameters ?? const <String, String>{};
        final doc = query['doc'];
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => ZxDocPage(
            docKey: doc == 'pur_return' ? 'pur_return' : 'sale_return',
          ),
        );
      case '/pages/sales/settlement':
        final query = uri?.queryParameters ?? const <String, String>{};
        final doc = query['doc'];
        final source = query['source'] ?? '';
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => ZxDocPage(
            docKey: doc == 'pur_payment' ? 'pur_payment' : 'sale_receipt',
            sourceBill: source,
          ),
        );
      case '/pages/sales/purchase-create':
        final query = uri?.queryParameters ?? const <String, String>{};
        final doc = query['doc'];
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => ZxDocPage(
            docKey: doc == 'pur_inbound' ? 'pur_inbound' : 'pur_order',
          ),
        );
      case '/pages/orders/order-detail':
        final query = uri?.queryParameters ?? const <String, String>{};
        var orderNo = query['orderNo'] ?? query['billNo'] ?? '';
        if (orderNo.isEmpty && settings.arguments is String) {
          orderNo = settings.arguments as String;
        } else if (orderNo.isEmpty && settings.arguments is Map) {
          final args = settings.arguments as Map;
          orderNo = (args['orderNo'] ?? args['billNo'] ?? '').toString();
        }
        return MaterialPageRoute<void>(
          builder: (_) => ZxOrderDetailPage(orderNo: orderNo),
        );
      default:
        return null;
    }
  }
}
