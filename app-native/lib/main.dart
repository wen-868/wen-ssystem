/// ZXForm Engine — App 入口
///
/// 导航链：启动页 → 登录页 → 功能/表单入口页
/// 启动页 logo 通过 Hero 飞到登录页（原生共享元素过渡）。
/// 使用 Navigator 路由推送，保证 Hero 跨页动画生效。

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'src/render/zx_theme.dart';
import 'src/splash/splash_page.dart';
import 'src/splash/login_page.dart';
import 'src/splash/startup_router.dart';
import 'src/pages/zx_main_shell.dart';
import 'src/render/zx_form_primitives.dart';
import 'src/render/zx_doc_page.dart';
import 'src/render/zx_member_list_page.dart';
import 'src/render/zx_member_detail_page.dart';
import 'src/render/zx_page_header.dart';
import 'src/render/zx_product_detail_page.dart';
import 'src/render/zx_supplier_detail_page.dart';
import 'src/render/zx_supplier_list_page.dart';
import 'src/render/zx_order_detail_page.dart';
import 'src/render/zx_orders_page.dart';
import 'src/sync/sync_service.dart';
import 'src/foundation/platform_ports.dart';
import 'src/api/zx_auth_service.dart';
import 'src/api/zx_master_api.dart';
import 'src/api/zx_order_api.dart';
import 'src/hybrid/hybrid_pages.dart';
import 'src/hybrid/hybrid_runtime.dart';
import 'src/foundation/business_settings.dart';

Future<void> main() async {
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
  try {
    // 解析 app-private 目录并装配持久会话/队列/诊断日志与真实 HTTP 传输。
    await ZxSyncBootstrap.initialize();
    await ZxBusinessSettings.loadCache(ZxSyncBootstrap.defaultKv);
  } catch (_) {
    // 私有目录不可得时降级到内存运行时；不回退到系统临时目录。
    // 认证与同步请求仍受服务地址配置约束（未配置时失败关闭）。
  }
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
    return ValueListenableBuilder<ZxAppTheme>(
      valueListenable: ZxThemeCenter.notifier,
      builder: (_, tokens, __) => MaterialApp(
        title: '智享全链',
        theme: ZxTheme.build(tokens),
        debugShowCheckedModeBanner: false,
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        navigatorKey: _navigatorKey,
        builder: (context, child) {
          Widget content = ZxPointerTracker(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              child: child ?? const SizedBox.shrink(),
            ),
          );
          final scale = tokens.typography.textScale;
          if ((scale - 1.0).abs() > 0.0001) {
            content = MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scale),
              ),
              child: content,
            );
          }
          return content;
        },
        home: SplashPage(
          onNavigate: _onSplashFinished,
        ),
        onGenerateRoute: _onGenerateRoute,
      ),
    );
  }

  /// 启动页时间线结束：读取持久会话并调用 /admin/auth/me 校验。
  /// 有效会话直接进入工作台；失效/401 清除会话回登录页。
  /// 离线或服务端暂不可用时保留会话并使用本地用户缓存进入工作台。
  static Future<void> _onSplashFinished() async {
    final auth = ZxSyncBootstrap.auth;
    final outcome = await auth.restoreSession();
    if (destinationForRestore(outcome) == ZxStartupDestination.workbench) {
      _gotoWorkbench();
      return;
    }
    final notice =
        outcome == ZxAuthRestoreOutcome.unavailable ? '暂时无法校验登录状态，请稍后重试' : null;
    _gotoLogin(notice: notice);
  }

  static void _gotoLogin({String? notice}) {
    // 由 SplashPage 回调触发；通过全局 navigatorKey 推送登录页。
    // 原文件 morph：logo + 标题共享元素飞行 860ms（cubic-bezier(.65,0,.35,1)），
    // 背景不变、表单元素 stagger 淡入。这里让 Hero 主导飞行，
    // 不做整页 FadeTransition（会遮掉共享元素），仅给新路由一个透明底板。
    _navigatorKey.currentState?.pushReplacement(
      PageRouteBuilder<void>(
        settings: const RouteSettings(
            name: '/login', arguments: kMorphFlightRouteArg),
        pageBuilder: (_, __, ___) => LoginPage(
          onLoginSuccess: _gotoWorkbench,
          initialNotice: notice,
        ),
        transitionDuration: ZxThemeCenter.tokens.motion.loginMorph,
        // 整体转场：登录页整页淡入 + 缩放/上浮入场（对应 H5 .login-card-wrap
        // opacity/scale(.92→1)/translateY(16→0) 280ms 入场），与 logo+标题飞行同步
        transitionsBuilder: (_, anim, __, child) {
          // 仅淡入：Transform.scale 会污染 Hero 目标 rect 测量（飞行终点被压缩变形），
          // 整页淡入 + logo/标题 Hero 飞行即与 H5 的 morph + .login-card-wrap opacity 入场一致。
          final curved = Interval(
            0.0,
            0.33,
            curve: ZxThemeCenter.tokens.motion.easeExpo,
          );
          final t = CurvedAnimation(parent: anim, curve: curved);
          return FadeTransition(opacity: t, child: child);
        },
      ),
    );
  }

  static void _gotoWorkbench() {
    // 会话已由 ZxAuthService 写入持久化存储（或启动恢复校验通过）；
    // 这里只触发前台恢复事件并刷新待补传队列，不再写入任何占位会话。
    ZxSyncBootstrap.defaultLifecycle.emit(AppLifecycleSignal.resumed);
    unawaited(ZxBusinessSettings.refresh(
      ZxSyncBootstrap.runtime.apiClient,
      store: ZxSyncBootstrap.defaultKv,
    ));
    unawaited(ZxSyncBootstrap.instance.flush(reason: 'session_ready'));
    _navigatorKey.currentState?.pushReplacement(
      ZxPageRoute<void>(builder: (_) => const ZxMainShell()),
    );
  }

  /// 详情路由（会员/供应商）401：会话已由页面经 expireSession 清除，这里清空路由栈回登录页。
  static void _handleSessionExpiredFromRoute() {
    final navigator = _navigatorKey.currentState;
    if (navigator == null) return;
    navigator.pushAndRemoveUntil(
      ZxPageRoute<void>(
        settings: const RouteSettings(name: '/login'),
        builder: (_) => LoginPage(
          onLoginSuccess: _gotoWorkbench,
          initialNotice: '登录已失效，请重新登录',
        ),
      ),
      (route) => false,
    );
  }

  static final GlobalKey<NavigatorState> _navigatorKey =
      GlobalKey<NavigatorState>();

  static Route<dynamic>? _onGenerateRoute(RouteSettings settings) {
    final rawName = settings.name ?? '';
    final uri = Uri.tryParse(rawName);
    switch (uri?.path ?? rawName) {
      case '/login':
        return ZxPageRoute<void>(
          builder: (_) => LoginPage(onLoginSuccess: () => _gotoWorkbench()),
        );
      case '/workbench':
        return ZxPageRoute<void>(builder: (_) => const ZxMainShell());
      case '/pages/orders/orders':
        return ZxPageRoute<void>(
          settings: settings,
          builder: (_) => ZxOrdersPage(
            api: ZxOrderApi(client: ZxSyncBootstrap.runtime.apiClient),
            authService: ZxSyncBootstrap.auth,
            onSessionExpired: _handleSessionExpiredFromRoute,
          ),
        );
      case '/pages-sub/product/suppliers/detail':
        final query = uri?.queryParameters ?? const <String, String>{};
        final rawId = query['id'] ?? '';
        final isNew = rawId == 'new' || query['new'] == '1';
        final id = int.tryParse(rawId) ?? 0;
        return ZxPageRoute<void>(
          settings: settings,
          builder: (_) => ZxSupplierDetailPage(
            supplierId: id,
            isNew: isNew,
            api: ZxMasterApi(client: ZxSyncBootstrap.runtime.apiClient),
            authService: ZxSyncBootstrap.auth,
            onSessionExpired: _handleSessionExpiredFromRoute,
          ),
        );
      case '/pages-sub/product/suppliers/suppliers':
        return ZxPageRoute<void>(
          settings: settings,
          builder: (_) => ZxSupplierListPage(
            api: ZxMasterApi(client: ZxSyncBootstrap.runtime.apiClient),
            authService: ZxSyncBootstrap.auth,
            onSessionExpired: _handleSessionExpiredFromRoute,
            onQueryPurchase: (row) {
              _navigatorKey.currentState?.push(
                ZxPageRoute<void>(
                  builder: (_) => ZxDocPage(
                    docKey: 'pur_order',
                    initialSupplierId: row.id,
                    initialSupplierName: row.name,
                    autoOpenProductPicker: true,
                    lockSupplierPrice: true,
                  ),
                ),
              );
            },
          ),
        );
      case '/pages-sub/marketing/member/member-detail':
        final query = uri?.queryParameters ?? const <String, String>{};
        final id = int.tryParse(query['id'] ?? '') ?? 0;
        final isNew = query['new'] == '1';
        return ZxPageRoute<void>(
          settings: settings,
          builder: (_) => ZxMemberDetailPage(
            memberId: id,
            isNew: isNew,
            api: ZxMasterApi(client: ZxSyncBootstrap.runtime.apiClient),
            authService: ZxSyncBootstrap.auth,
            onSessionExpired: _handleSessionExpiredFromRoute,
          ),
        );
      case '/pages-sub/marketing/member/member-list':
        return ZxPageRoute<void>(
          settings: settings,
          builder: (_) => ZxMemberListPage(
            api: ZxMasterApi(client: ZxSyncBootstrap.runtime.apiClient),
            authService: ZxSyncBootstrap.auth,
            onSessionExpired: _handleSessionExpiredFromRoute,
          ),
        );
      case '/pages/sales/returns':
        final query = uri?.queryParameters ?? const <String, String>{};
        final doc = query['doc'];
        return ZxPageRoute<void>(
          settings: settings,
          builder: (_) => ZxDocPage(
            docKey: doc == 'pur_return' ? 'pur_return' : 'sale_return',
          ),
        );
      case '/pages/sales/sales-create':
        return ZxPageRoute<void>(
          settings: settings,
          builder: (_) => const ZxDocPage(docKey: 'sale_order'),
        );
      case '/pages/products/product-detail':
        final query = uri?.queryParameters ?? const <String, String>{};
        return ZxPageRoute<void>(
          settings: settings,
          builder: (_) => ZxProductDetailPage(
            productId: query['id'] ?? '',
            api: ZxMasterApi(client: ZxSyncBootstrap.runtime.apiClient),
            authService: ZxSyncBootstrap.auth,
            onSessionExpired: _handleSessionExpiredFromRoute,
          ),
        );
      case '/pages/sales/settlement':
        final query = uri?.queryParameters ?? const <String, String>{};
        final doc = query['doc'];
        final source = query['source'] ?? '';
        return ZxPageRoute<void>(
          settings: settings,
          builder: (_) => ZxDocPage(
            docKey: doc == 'pur_payment' ? 'pur_payment' : 'sale_receipt',
            sourceBill: source,
            // 订单/H5 的「去收款」都进入统一收银台；只有收款单详情才保持只读。
            sourceCashier: zxShouldOpenCashierFromRoute(
              doc: doc,
              source: source,
              cashier: query['cashier'],
            ),
          ),
        );
      case '/pages/sales/purchase-create':
        final query = uri?.queryParameters ?? const <String, String>{};
        final doc = query['doc'];
        return ZxPageRoute<void>(
          settings: settings,
          builder: (_) => ZxDocPage(
            docKey: doc == 'pur_inbound' ? 'pur_inbound' : 'pur_order',
          ),
        );
      case '/hybrid/page':
        // 受控 H5 页面入口（路由表 + 编译期 H5 基址 fail-closed + 原生受控业务网关）。
        final hybridPageQuery =
            uri?.queryParameters ?? const <String, String>{};
        return ZxPageRoute<void>(
          settings: settings,
          builder: (_) => buildAndroidHybridPage(
            pageKey: hybridPageQuery['key'] ?? '',
            sessionStore: ZxSyncBootstrap.runtime.sessionStore,
            apiClient: ZxSyncBootstrap.runtime.apiClient,
            onSessionExpired: _handleSessionExpiredFromRoute,
            // 真实权限码来自原生认证态（登录响应 / /admin/auth/me）；H5 仅用于既有权限门显隐。
            permissions: ZxSyncBootstrap.auth.state.user?.permissions ??
                const <String>[],
            realName: ZxSyncBootstrap.auth.state.user?.realName ?? '',
            roles: ZxSyncBootstrap.auth.state.user?.roles ?? const <String>[],
            onNavigateNative: _openNativeHybridRoute,
          ),
        );
      case '/hybrid/route':
        final routeQuery = uri?.queryParameters ?? const <String, String>{};
        return ZxPageRoute<void>(
          settings: settings,
          builder: (_) => buildAndroidHybridRoutePage(
            h5Route: routeQuery['route'] ?? '',
            sessionStore: ZxSyncBootstrap.runtime.sessionStore,
            apiClient: ZxSyncBootstrap.runtime.apiClient,
            onSessionExpired: _handleSessionExpiredFromRoute,
            permissions: ZxSyncBootstrap.auth.state.user?.permissions ??
                const <String>[],
            realName: ZxSyncBootstrap.auth.state.user?.realName ?? '',
            roles: ZxSyncBootstrap.auth.state.user?.roles ?? const <String>[],
            onNavigateNative: _openNativeHybridRoute,
          ),
        );
      case '/hybrid/webview':
        final hybridQuery = uri?.queryParameters ?? const <String, String>{};
        return ZxPageRoute<void>(
          settings: settings,
          builder: (_) => buildAndroidHybridContainer(
            url: hybridQuery['url'] ?? '',
            sessionStore: ZxSyncBootstrap.runtime.sessionStore,
            onSessionExpired: _handleSessionExpiredFromRoute,
            title: hybridQuery['title'],
            permissions: ZxSyncBootstrap.auth.state.user?.permissions ??
                const <String>[],
            realName: ZxSyncBootstrap.auth.state.user?.realName ?? '',
            roles: ZxSyncBootstrap.auth.state.user?.roles ?? const <String>[],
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
        return ZxPageRoute<void>(
          settings: settings,
          builder: (_) => ZxOrderDetailPage(
            orderNo: orderNo,
            api: ZxOrderApi(client: ZxSyncBootstrap.runtime.apiClient),
            authService: ZxSyncBootstrap.auth,
            onSessionExpired: _handleSessionExpiredFromRoute,
          ),
        );
      case '/pages-sub/order/sales/sale-detail':
        final query = uri?.queryParameters ?? const <String, String>{};
        final billNo = (query['billNo'] ?? query['orderNo'] ?? '').trim();
        return ZxPageRoute<void>(
          settings: settings,
          builder: (_) => ZxDocPage(
            docKey: 'sale_ticket',
            detailMode: true,
            continueFlow: true,
            billNo: billNo,
            api: ZxOrderApi(client: ZxSyncBootstrap.runtime.apiClient),
            authService: ZxSyncBootstrap.auth,
            onSessionExpired: _handleSessionExpiredFromRoute,
          ),
        );
      case '/pages-sub/order/document-detail':
        final query = uri?.queryParameters ?? const <String, String>{};
        const detailKeys = <String, String>{
          'sale_return': 'sale_return',
          'sale_receipt': 'sale_receipt',
          'purchase_order': 'pur_order',
          'purchase_return': 'pur_return',
          'purchase_payment': 'pur_payment',
        };
        final detailKey = detailKeys[(query['type'] ?? '').trim()];
        final billNo = (query['billNo'] ?? '').trim();
        if (detailKey == null) return null;
        return ZxPageRoute<void>(
          settings: settings,
          builder: (_) => ZxDocPage(
            docKey: detailKey,
            detailMode: true,
            continueFlow: detailKey == 'pur_order',
            billNo: billNo,
            api: ZxOrderApi(client: ZxSyncBootstrap.runtime.apiClient),
            authService: ZxSyncBootstrap.auth,
            onSessionExpired: _handleSessionExpiredFromRoute,
          ),
        );
      default:
        return null;
    }
  }

  /// H5 长尾页请求进入原生承接的业务页：只允许静态白名单路径，并推入根导航栈。
  static Future<bool> _openNativeHybridRoute(String path) async {
    final route = ZxHybridPageRegistry.normalizeNativeOwnedH5Path(path);
    final navigator = _navigatorKey.currentState;
    if (route == null || navigator == null) return false;
    unawaited(navigator.pushNamed(route));
    return true;
  }
}
