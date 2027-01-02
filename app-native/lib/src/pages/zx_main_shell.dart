/// 高频应用外壳（对齐 H5 `app-tab-bar.vue` 胶囊底栏 + 五个 Tab）
/// 经营 / 商品 / AI / 功能 / 我的：AI 为中央凸起紫色圆钮。
/// 各页内容按 H5 真源页面级结构还原；交互为原生页面导航。

import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../api/zx_auth_service.dart';
import '../api/zx_api_client.dart';
import '../api/zx_master_api.dart';
import '../api/zx_order_api.dart';
import '../api/zx_shell_api.dart';
import '../form/sale_fulfillment_state.dart';
import '../foundation/business_settings.dart';
import '../foundation/platform_ports.dart';
import '../render/zx_ai_page.dart';
import '../render/zx_doc_page.dart';
import '../render/zx_camera_scan.dart';
import '../render/zx_form_entry.dart';
import '../render/zx_form_field.dart';
import '../render/zx_form_primitives.dart';
import '../render/zx_h5_svg_icon.dart';
import '../render/zx_page_header.dart';
import '../render/zx_product_detail_page.dart';
import '../render/zx_products_page.dart';
import '../render/zx_profile_page.dart';
import '../render/zx_theme.dart';
import '../splash/login_page.dart';
import '../sync/sync_service.dart';

export '../render/zx_ai_page.dart';
export '../render/zx_products_page.dart';
export '../render/zx_profile_page.dart';

enum ZxTab { home, products, ai, functions, profile }

class ZxMainShell extends StatefulWidget {
  final ZxTab initialTab;
  final ZxShellApi? shellApi;
  final ZxAuthService? authService;

  const ZxMainShell({
    Key? key,
    this.initialTab = ZxTab.home,
    this.shellApi,
    this.authService,
  }) : super(key: key);

  @override
  State<ZxMainShell> createState() => _ZxMainShellState();
}

class _ZxMainShellState extends State<ZxMainShell> {
  late ZxTab _tab;
  bool _aiServiceMode = false;
  bool _handlingSessionExpired = false;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    ZxBusinessSettings.revision.addListener(_onBusinessSettingsChanged);
    unawaited(_refreshBusinessSettings());
  }

  @override
  void dispose() {
    ZxBusinessSettings.revision.removeListener(_onBusinessSettingsChanged);
    super.dispose();
  }

  void _onBusinessSettingsChanged() {
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _refreshBusinessSettings() async {
    try {
      await ZxBusinessSettings.refresh(
        ZxSyncBootstrap.runtime.apiClient,
        store: ZxSyncBootstrap.defaultKv,
      );
    } catch (_) {
      // 业务设置刷新失败不阻断主壳，保留上次生效值。
    }
  }

  @override
  Widget build(BuildContext context) {
    // 底栏高度必须取稳定的系统安全区：padding.bottom 会在键盘升起时被扣除，
    // 导致底栏与 extendBody 的 body 高度联动抖动（AI 输入栏随之上下弹跳）。
    final bottom = MediaQuery.of(context).viewPadding.bottom;
    final pageBackground = ZxTheme.of(context).pageChrome.pageBackground;
    return Scaffold(
      backgroundColor: pageBackground,
      // 底栏为悬浮胶囊：页面内容可延伸到胶囊下方，胶囊本身保持不透明。
      extendBody: true,
      body: IndexedStack(
        index: _tab.index,
        children: [
          ZxHomePage(
            onNavigate: _open,
            api: widget.shellApi,
            authService: widget.authService,
            onSessionExpired: _handleSessionExpired,
          ),
          ZxProductsPage(
            onNavigate: _open,
            api: widget.shellApi,
            authService: widget.authService,
            onSessionExpired: _handleSessionExpired,
          ),
          ZxAiPage(
            active: _tab == ZxTab.ai,
            onNavigate: _open,
            serviceMode: _aiServiceMode,
            authService: widget.authService,
            onSessionExpired: _handleSessionExpired,
          ),
          ZxFormEntryPage(
            onSessionExpired: _handleSessionExpired,
            onNavigate: _open,
          ),
          ZxProfilePage(
            onNavigate: _open,
            api: widget.shellApi,
            authService: widget.authService,
            onLoggedOut: _openLoginAfterLogout,
            onSessionExpired: _handleSessionExpired,
          ),
        ],
      ),
      bottomNavigationBar: _buildTabBar(bottom),
    );
  }

  Widget _buildTabBar(double bottomInset) {
    final theme = ZxTheme.of(context);
    final chrome = theme.pageChrome;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        chrome.navigationMarginHorizontal,
        0,
        chrome.navigationMarginHorizontal,
        chrome.navigationMarginBottom + bottomInset,
      ),
      child: Container(
        key: const ValueKey('native-tabbar'),
        decoration: BoxDecoration(
          color: chrome.navigationBackground,
          borderRadius: BorderRadius.circular(chrome.navigationRadius),
          border: Border.all(
            color: chrome.navigationBorderColor,
            width: chrome.navigationBorderWidth,
          ),
          boxShadow: chrome.navigationShadow,
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding:
              EdgeInsets.symmetric(vertical: chrome.navigationPaddingVertical),
          child: SizedBox(
            height: chrome.navigationContentHeight,
            child: Row(
              children: [
                _tabItem(
                  ZxTab.home,
                  '经营',
                  activeAsset: 'assets/h5/tabbar/home-active.svg',
                  inactiveAsset: 'assets/h5/tabbar/home.svg',
                ),
                _tabItem(
                  ZxTab.products,
                  '商品',
                  activeAsset: 'assets/h5/tabbar/product-active.svg',
                  inactiveAsset: 'assets/h5/tabbar/product.svg',
                ),
                Expanded(
                  child: Center(
                    child: _ZxAiTabButton(
                      active: _tab == ZxTab.ai,
                      onTap: () => setState(() {
                        _tab = ZxTab.ai;
                        _aiServiceMode = false;
                      }),
                    ),
                  ),
                ),
                _tabItem(
                  ZxTab.functions,
                  '功能',
                  activeAsset: 'assets/h5/tabbar/functions-active.png',
                  inactiveAsset: 'assets/h5/tabbar/functions.png',
                  raster: true,
                ),
                _tabItem(
                  ZxTab.profile,
                  '我的',
                  activeAsset: 'assets/h5/tabbar/user-active.png',
                  inactiveAsset: 'assets/h5/tabbar/user.png',
                  raster: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tabItem(
    ZxTab tab,
    String label, {
    required String activeAsset,
    required String inactiveAsset,
    bool raster = false,
  }) {
    final active = _tab == tab;
    return Expanded(
      child: _ZxTabButton(
        key: ValueKey('native-tab-${tab.name}'),
        label: label,
        active: active,
        activeAsset: activeAsset,
        inactiveAsset: inactiveAsset,
        raster: raster,
        onTap: () => setState(() {
          _tab = tab;
          if (tab == ZxTab.ai) _aiServiceMode = false;
        }),
      ),
    );
  }

  void _open(String path) {
    final uri = Uri.tryParse(path);
    final cleanPath = uri?.path ?? path;
    final docKeys = {
      '/pages/sales/sales-create': 'sale_order',
      '/pages/sales/purchase-create': 'pur_order',
      '/pages/sales/settlement': 'sale_receipt',
      '/pages/sales/returns': 'sale_return',
    };
    final query = uri?.queryParameters ?? const <String, String>{};
    var docKey = docKeys[cleanPath];
    if (cleanPath == '/pages/sales/settlement' &&
        query['doc'] == 'pur_payment') {
      docKey = 'pur_payment';
    } else if (cleanPath == '/pages/sales/purchase-create' &&
        query['doc'] == 'pur_inbound') {
      docKey = 'pur_inbound';
    } else if (cleanPath == '/pages/sales/returns' &&
        query['doc'] == 'pur_return') {
      docKey = 'pur_return';
    }
    final resolvedDocKey = docKey;
    if (resolvedDocKey != null) {
      final source = (query['source'] ?? '').trim();
      Navigator.of(context).push(
        ZxPageRoute<void>(
          builder: (_) => ZxDocPage(
            docKey: resolvedDocKey,
            sourceBill: source,
            sourceCashier: zxShouldOpenCashierFromRoute(
              doc: query['doc'] ?? resolvedDocKey,
              source: source,
              cashier: query['cashier'],
            ),
          ),
        ),
      );
      return;
    }
    if (cleanPath == '/pages-sub/order/sales/sale-detail') {
      final billNo = (query['billNo'] ?? query['orderNo'] ?? '').trim();
      if (billNo.isNotEmpty) {
        Navigator.of(context).push(
          ZxPageRoute<void>(
            settings: RouteSettings(name: path),
            builder: (_) => ZxDocPage(
              docKey: 'sale_ticket',
              detailMode: true,
              continueFlow: true,
              billNo: billNo,
              api: ZxOrderApi(client: ZxSyncBootstrap.runtime.apiClient),
              authService: ZxSyncBootstrap.auth,
              onSessionExpired: _handleSessionExpired,
            ),
          ),
        );
        return;
      }
    }
    if (cleanPath == '/pages-sub/order/document-detail') {
      const detailKeys = <String, String>{
        'sale_return': 'sale_return',
        'sale_receipt': 'sale_receipt',
        'purchase_order': 'pur_order',
        'purchase_return': 'pur_return',
        'purchase_payment': 'pur_payment',
      };
      final detailKey = detailKeys[(query['type'] ?? '').trim()];
      final billNo = (query['billNo'] ?? '').trim();
      if (detailKey != null && billNo.isNotEmpty) {
        Navigator.of(context).push(
          ZxPageRoute<void>(
            settings: RouteSettings(name: path),
            builder: (_) => ZxDocPage(
              docKey: detailKey,
              detailMode: true,
              continueFlow: detailKey == 'pur_order',
              billNo: billNo,
              api: ZxOrderApi(client: ZxSyncBootstrap.runtime.apiClient),
              authService: ZxSyncBootstrap.auth,
              onSessionExpired: _handleSessionExpired,
            ),
          ),
        );
        return;
      }
    }
    if (cleanPath == '/pages/orders/orders' ||
        cleanPath == '/pages/orders/order-detail') {
      Navigator.of(context).pushNamed(path);
      return;
    }
    if (cleanPath == '/pages-sub/product/suppliers/suppliers') {
      Navigator.of(context).pushNamed(path);
      return;
    }
    if (cleanPath == '/pages-sub/marketing/member/member-list') {
      Navigator.of(context).pushNamed(path);
      return;
    }
    if (cleanPath.contains('product-detail') &&
        (query['id'] ?? '').trim().isNotEmpty) {
      final id = query['id'] ?? '';
      Navigator.of(context).push(
        ZxPageRoute<void>(
          builder: (_) => ZxProductDetailPage(
            productId: id,
            api: ZxMasterApi(client: ZxSyncBootstrap.runtime.apiClient),
            authService: ZxSyncBootstrap.auth,
            onSessionExpired: _handleSessionExpired,
          ),
        ),
      );
      return;
    }
    if (cleanPath == '/pages/products/products') {
      setState(() => _tab = ZxTab.products);
      return;
    }
    if (cleanPath == '/pages/functions/functions') {
      setState(() => _tab = ZxTab.functions);
      return;
    }
    if (cleanPath == '/pages/profile/profile') {
      setState(() => _tab = ZxTab.profile);
      return;
    }
    if (cleanPath == '/pages/home/home') {
      setState(() => _tab = ZxTab.home);
      return;
    }
    if (cleanPath == '/pages/ai-chat/ai-chat') {
      setState(() {
        _tab = ZxTab.ai;
        _aiServiceMode = query['scene'] == 'service';
      });
      return;
    }
    final route = path.startsWith('/') ? path.substring(1) : path;
    Navigator.of(context)
        .pushNamed(
      '/hybrid/route?route=${Uri.encodeQueryComponent(route)}',
    )
        .then((_) {
      if (!mounted) return;
      unawaited(_refreshBusinessSettings());
    });
  }

  /// 退出成功后回到登录页；重新登录后进入新的主壳。
  void _openLoginAfterLogout() {
    final navigator = Navigator.of(context);
    navigator.pushAndRemoveUntil(
      ZxPageRoute<void>(
        builder: (loginContext) => LoginPage(
          onLoginSuccess: () {
            ZxSyncBootstrap.defaultLifecycle.emit(AppLifecycleSignal.resumed);
            Navigator.of(loginContext).pushReplacement(
              ZxPageRoute<void>(
                builder: (_) => const ZxMainShell(),
              ),
            );
          },
        ),
      ),
      (route) => false,
    );
  }

  /// 主壳数据请求 401 统一去重：多个并发请求同时 401 时只导航一次登录页。
  void _handleSessionExpired() {
    if (_handlingSessionExpired) return;
    _handlingSessionExpired = true;
    _openLoginAfterLogout();
  }
}

class _ZxTabButton extends StatefulWidget {
  final String label;
  final bool active;
  final String activeAsset;
  final String inactiveAsset;
  final bool raster;
  final VoidCallback onTap;

  const _ZxTabButton({
    Key? key,
    required this.label,
    required this.active,
    required this.activeAsset,
    required this.inactiveAsset,
    required this.raster,
    required this.onTap,
  }) : super(key: key);

  @override
  State<_ZxTabButton> createState() => _ZxTabButtonState();
}

class _ZxTabButtonState extends State<_ZxTabButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _tabOn = AnimationController(
    vsync: this,
    duration: ZxThemeCenter.tokens.motion.enter,
  );
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    if (widget.active) _tabOn.value = 1;
  }

  @override
  void didUpdateWidget(covariant _ZxTabButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active && widget.active) {
      _tabOn.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _tabOn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = ZxTheme.of(context).motion;
    final color = widget.active ? ZxColors.primary : ZxColors.gray500;
    final icon = widget.raster
        ? Image.asset(
            widget.active ? widget.activeAsset : widget.inactiveAsset,
            width: 22.88,
            height: 22.88,
            fit: BoxFit.contain,
          )
        : ZxH5SvgIcon(
            asset: widget.active ? widget.activeAsset : widget.inactiveAsset,
            size: 22.88,
          );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedBuilder(
        animation: _tabOn,
        builder: (context, child) {
          final enter = motion.easeSpringSoft
              .transform(widget.active ? _tabOn.value : 1.0);
          return Opacity(
            opacity: widget.active ? 0.7 + 0.3 * enter : 1,
            child: Transform.translate(
              offset: Offset(0, widget.active ? 1 * (1 - enter) : 0),
              child: Transform.scale(
                scale: widget.active ? 0.96 + 0.04 * enter : 1,
                child: child,
              ),
            ),
          );
        },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            AnimatedScale(
              scale: _pressed ? motion.pressNav : (widget.active ? 1.04 : 1),
              duration: motion.enter,
              curve: motion.easeSpringSoft,
              child: SizedBox(
                key: ValueKey('native-tab-icon-${widget.label}'),
                width: 22.88,
                height: 22.88,
                child: Center(child: icon),
              ),
            ),
            const SizedBox(height: 2.08),
            Text(
              widget.label,
              key: ValueKey('native-tab-label-${widget.label}'),
              maxLines: 1,
              style: TextStyle(
                fontSize: 13.52,
                height: 1,
                fontWeight: widget.active ? FontWeight.w600 : FontWeight.w400,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ZxAiTabButton extends StatefulWidget {
  final bool active;
  final VoidCallback onTap;

  const _ZxAiTabButton({
    Key? key,
    required this.active,
    required this.onTap,
  }) : super(key: key);

  @override
  State<_ZxAiTabButton> createState() => _ZxAiTabButtonState();
}

class _ZxAiTabButtonState extends State<_ZxAiTabButton>
    with TickerProviderStateMixin {
  late final AnimationController _breathe = AnimationController(
    vsync: this,
    duration: ZxThemeCenter.tokens.motion.aiRing,
  )..repeat();
  late final AnimationController _tabOn = AnimationController(
    vsync: this,
    duration: ZxThemeCenter.tokens.motion.enter,
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _tabOn.value = 1;
  }

  @override
  void didUpdateWidget(covariant _ZxAiTabButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active && widget.active) {
      _tabOn.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _breathe.dispose();
    _tabOn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = ZxTheme.of(context).motion;
    return GestureDetector(
      key: const ValueKey('native-tab-ai'),
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: SizedBox(
        width: 54.08,
        height: 54.08,
        child: AnimatedBuilder(
          animation: Listenable.merge(<Listenable>[_breathe, _tabOn]),
          builder: (context, child) {
            final phase = 2 * math.pi * _breathe.value;
            final pulse = 0.5 * (1 - math.cos(phase));
            final ringProgress = (_breathe.value / 0.7).clamp(0.0, 1.0);
            final easedRing = motion.easeOut.transform(ringProgress);
            final ringScale = 0.88 + 0.5 * easedRing;
            final ringOpacity = 0.85 * (1 - easedRing);
            final enter = motion.easeSpringSoft
                .transform(widget.active ? _tabOn.value : 1.0);
            final activeScale = widget.active ? 1.05 : 1.0;
            final breatheAlpha = 0.32 + 0.28 * pulse;
            final blur = 16.64 + 12.48 * pulse;
            return Opacity(
              opacity: widget.active ? 0.7 + 0.3 * enter : 1,
              child: Transform.translate(
                offset: Offset(0, widget.active ? 1 * (1 - enter) : 0),
                child: Transform.scale(
                  scale:
                      (widget.active ? 0.96 + 0.04 * enter : 1.0) * activeScale,
                  child: Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      Transform.scale(
                        scale: ringScale,
                        child: Opacity(
                          opacity: ringOpacity,
                          child: Container(
                            key: const ValueKey('native-ai-ring'),
                            width: 54.08,
                            height: 54.08,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: const Color(0x8CA855F7),
                                width: 2.08,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Container(
                        key: const ValueKey('native-ai-button'),
                        width: 54.08,
                        height: 54.08,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            stops: <double>[0, 0.55, 1],
                            colors: <Color>[
                              Color(0xFF7C3AED),
                              Color(0xFF9333EA),
                              Color(0xFFA855F7),
                            ],
                          ),
                          boxShadow: widget.active
                              ? const <BoxShadow>[
                                  BoxShadow(
                                    color: Color(0xA6A855F7),
                                    blurRadius: 22.88,
                                    offset: Offset(0, 4.16),
                                  ),
                                  BoxShadow(
                                    color: Color(0x2EA855F7),
                                    blurRadius: 0,
                                    spreadRadius: 2.08,
                                  ),
                                ]
                              : <BoxShadow>[
                                  BoxShadow(
                                    color: Color.fromRGBO(
                                      124,
                                      58,
                                      237,
                                      breatheAlpha,
                                    ),
                                    blurRadius: blur,
                                    offset: const Offset(0, 4.16),
                                  ),
                                ],
                        ),
                        alignment: Alignment.center,
                        child: const Text(
                          'AI',
                          style: TextStyle(
                            fontSize: 17.68,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: 0.26,
                            height: 1,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class ZxHomePage extends StatefulWidget {
  final void Function(String path) onNavigate;
  final ZxShellApi? api;
  final ZxAuthService? authService;
  final VoidCallback? onSessionExpired;

  const ZxHomePage({
    Key? key,
    required this.onNavigate,
    this.api,
    this.authService,
    this.onSessionExpired,
  }) : super(key: key);

  @override
  State<ZxHomePage> createState() => _ZxHomePageState();
}

class _ZxHomePageState extends State<ZxHomePage> {
  late final ZxShellApi _api =
      widget.api ?? ZxShellApi(client: ZxSyncBootstrap.runtime.apiClient);
  late final ZxAuthService _auth = widget.authService ?? ZxSyncBootstrap.auth;

  bool _loading = true;
  String? _error;
  ZxShellDashboard? _dashboard;
  List<ZxHomeAlert> _alerts = const <ZxHomeAlert>[];
  List<ZxHomeNotice> _notices = const <ZxHomeNotice>[];
  List<ZxShellTrendPoint> _trend = const <ZxShellTrendPoint>[];
  List<ZxHomeOrder> _recentOrders = const <ZxHomeOrder>[];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load({bool showLoading = true}) async {
    if (!mounted) return;
    setState(() {
      if (showLoading) _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<Object>([
        _api.fetchDashboard(),
        _api.fetchSalesTrend(days: 7),
        _api.fetchHomeOrders(),
        _api.fetchHomeAlerts(),
        _api.fetchHomeNotifications(),
      ]);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _dashboard = results[0] as ZxShellDashboard;
        _trend = results[1] as List<ZxShellTrendPoint>;
        _recentOrders = results[2] as List<ZxHomeOrder>;
        _alerts = results[3] as List<ZxHomeAlert>;
        _notices = results[4] as List<ZxHomeNotice>;
      });
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
      }
      setState(() {
        _loading = false;
        _error = e.userMessage;
      });
      if (e.isUnauthorized) widget.onSessionExpired?.call();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '加载失败，请稍后重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _homePageHeader(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _load(showLoading: false),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 91.52),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_loading)
                      _homeStateBar(text: '加载中…')
                    else if (_error != null)
                      _homeStateBar(
                        text: _homeErrorText,
                        onRetry: () => _load(),
                      ),
                    _searchBar(
                      context,
                      '搜索商品/订单/客户',
                      onTap: () =>
                          widget.onNavigate('/pages/products/products'),
                      onScan: _scanProduct,
                      onNotifications: () => widget
                          .onNavigate('/pages/notifications/notifications'),
                    ),
                    if (!_loading && _error == null) ..._content(),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String get _homeErrorText {
    final message = _error ?? '';
    if (RegExp(r'403|无权限|无权|权限不足').hasMatch(message)) {
      return '无权限查看经营数据，请联系管理员授权';
    }
    if (RegExp(r'超时|timeout', caseSensitive: false).hasMatch(message)) {
      return '加载超时，请检查网络后重试';
    }
    return message.isNotEmpty ? message : '加载失败，请重试';
  }

  Widget _homePageHeader() {
    return const ZxPageHeader(
      key: ValueKey('home-page-header'),
      title: '首页',
      showBack: false,
    );
  }

  Widget _homeStateBar({required String text, VoidCallback? onRetry}) {
    return Container(
      key: const ValueKey('home-state-bar'),
      margin: const EdgeInsets.fromLTRB(12.48, 0, 12.48, 8.32),
      padding: const EdgeInsets.symmetric(horizontal: 12.48, vertical: 8.32),
      decoration: zxCardDecoration(context, radius: 16.64, shadowed: false),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 13,
                height: 1.4,
                color: ZxColors.gray500,
              ),
            ),
          ),
          if (onRetry != null)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onRetry,
              child: const Text(
                '重试',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: ZxColors.primary,
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _content() {
    final d = _dashboard!;
    final todos = _homeTodos();
    final todoCount = todos.length;
    final visibleTodos = todos.take(10).toList(growable: false);
    final avg = _trend.isEmpty
        ? 0.0
        : _trend.fold<double>(0, (sum, p) => sum + p.amount) / _trend.length;
    return <Widget>[
      _HomeCardIn(index: 0, child: _dataCard(d)),
      _sectionCard(
        context,
        key: const ValueKey('home-progress-card'),
        animationIndex: 1,
        title: '订单进度',
        right: '查看全部 ›',
        rightColor: ZxColors.primary,
        onRightTap: () => widget.onNavigate('/pages/orders/orders'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _progressTiles(d),
            _recentOrderCards(),
          ],
        ),
      ),
      _sectionCard(
        context,
        key: const ValueKey('home-todos-card'),
        animationIndex: 2,
        title: '今日待办',
        right: '$todoCount项需处理',
        rightColor: ZxColors.gray500,
        child: todos.isEmpty
            ? Padding(
                padding: const EdgeInsets.fromLTRB(0, 22.88, 0, 14.56),
                child: Text(
                  '今日暂无待办事项',
                  textAlign: TextAlign.center,
                  style: ZxText.caption.copyWith(color: ZxColors.gray400),
                ),
              )
            : Column(
                children: [
                  for (var i = 0; i < visibleTodos.length; i++)
                    _todoRow(
                      visibleTodos[i],
                      index: i,
                      divider: i < visibleTodos.length - 1,
                    ),
                  if (todos.length > visibleTodos.length)
                    _todoMore(todos.length - visibleTodos.length),
                ],
              ),
      ),
      _sectionCard(
        context,
        key: const ValueKey('home-chart-card'),
        animationIndex: 3,
        title: '7日趋势',
        right: _trend.isEmpty ? '' : '日均 ${_formatMoney(avg)}',
        rightColor: ZxColors.gray400,
        child: _trend.isEmpty
            ? SizedBox(
                height: 114.4,
                child: Center(
                  child: Text(
                    '暂无趋势数据',
                    style: ZxText.caption.copyWith(color: ZxColors.gray400),
                  ),
                ),
              )
            : _trendChart(_trend),
      ),
    ];
  }

  Widget _dataCard(ZxShellDashboard d) {
    final card = ZxTheme.of(context).card;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12.48, 16.64, 12.48, 0),
      child: Container(
        key: const ValueKey('home-data-card'),
        padding: EdgeInsets.all(card.homePadding),
        decoration: zxCardDecoration(
          context,
          color: card.homeDataBackground,
          borderColor: card.homeDataBorderColor,
          radius: card.homeRadius,
          shadow: card.homeDataShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: _metric(
                    '今日营业额',
                    _formatAdaptiveMoney(d.todaySales),
                    d.todaySales > 0 ? '实时' : '—',
                    ZxColors.success,
                  ),
                ),
                Expanded(
                  child: _metric(
                    '今日订单',
                    '${d.todayOrders}',
                    '${d.todayOrders}单',
                    ZxColors.success,
                  ),
                ),
              ],
            ),
            Container(
              height: 0.52,
              margin: const EdgeInsets.only(top: 12.48, bottom: 8.32),
              color: ZxColors.primarySoft,
            ),
            Row(
              children: [
                Expanded(
                  child: _smallMetric(
                    '本月营业额',
                    _formatAdaptiveMoney(d.monthSales),
                  ),
                ),
                _smallMetricDivider(),
                Expanded(child: _smallMetric('本月订单', '${d.monthOrders}')),
                _smallMetricDivider(),
                Expanded(
                  child: _smallMetric(
                    '本月毛利',
                    _formatAdaptiveMoney(d.monthProfit),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _metric(String label, String value, String trend, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Row(
          key: ValueKey('home-metric-label-$label'),
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 13.52,
                fontWeight: FontWeight.w500,
                color: ZxColors.gray500,
                letterSpacing: 0.52,
              ),
            ),
          ],
        ),
        const SizedBox(height: 3.12),
        SizedBox(
          height: 28.6,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.center,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                fontFamily: 'monospace',
                color: ZxColors.primary,
                height: 1.1,
                letterSpacing: -0.52,
              ),
            ),
          ),
        ),
        const SizedBox(height: 2.08),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('▲', style: TextStyle(fontSize: 11, color: color)),
            const SizedBox(width: 4.16),
            Text(trend, style: TextStyle(fontSize: 13.52, color: color)),
          ],
        ),
      ],
    );
  }

  Widget _smallMetric(String label, String value) {
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 13.52, color: ZxColors.gray500),
        ),
        const SizedBox(height: 3.12),
        SizedBox(
          height: 24,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.center,
            child: Text(
              value,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: ZxColors.primary,
                fontFamily: 'monospace',
                letterSpacing: -0.31,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _smallMetricDivider() {
    return Container(
      width: 0.52,
      height: 32,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Colors.transparent,
            Color(0x142563EB),
            Colors.transparent,
          ],
        ),
      ),
    );
  }

  Widget _progressTiles(ZxShellDashboard d) {
    final tiles = <(String, String, Color, Color, Color)>[
      (
        '待配送',
        '${d.pendingDelivery}',
        ZxColors.warning,
        const Color(0x0AC8803A),
        const Color(0x14C8803A),
      ),
      (
        '待取货',
        '${d.pendingPickup}',
        ZxColors.primary,
        const Color(0x082563EB),
        const Color(0x0F2563EB),
      ),
      (
        '待收款',
        '${d.pendingPayment}',
        const Color(0xFF7C3AED),
        const Color(0x087C3AED),
        const Color(0x0F7C3AED),
      ),
      (
        '已完成',
        '${d.completedToday}',
        ZxColors.success,
        const Color(0x083A9D5C),
        const Color(0x0F3A9D5C),
      ),
    ];
    return Row(
      children: [
        for (var i = 0; i < tiles.length; i++) ...[
          if (i > 0) const SizedBox(width: 5.2),
          Expanded(
            child: ZxPressable(
              key: ValueKey('home-progress-tile-${tiles[i].$1}'),
              pressedScale: ZxTheme.of(context).motion.pressSubtle,
              onTap: () => widget.onNavigate('/pages/orders/orders'),
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 4.16, vertical: 8.32),
                decoration: BoxDecoration(
                  color: tiles[i].$4,
                  borderRadius: BorderRadius.circular(16.64),
                  border: Border.all(color: tiles[i].$5, width: 0.52),
                ),
                child: Column(
                  children: [
                    Text(
                      tiles[i].$2,
                      style: TextStyle(
                        fontSize: 19.76,
                        fontWeight: FontWeight.w400,
                        height: 1,
                        letterSpacing: -0.31,
                        fontFamily: 'monospace',
                        color: tiles[i].$3,
                      ),
                    ),
                    const SizedBox(height: 3.12),
                    Text(
                      tiles[i].$1,
                      style: const TextStyle(
                        fontSize: 13.52,
                        fontWeight: FontWeight.w400,
                        height: 1.2,
                        color: ZxColors.gray500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _recentOrderCards() {
    final empty = _recentOrders.isEmpty;
    final content = empty
        ? Padding(
            padding: const EdgeInsets.symmetric(vertical: 8.32),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    '暂无未完成订单',
                    style: TextStyle(
                      fontSize: 13,
                      color: ZxColors.gray400,
                    ),
                  ),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => widget.onNavigate('/pages/orders/orders'),
                  child: const Text(
                    '去单据管理 ›',
                    style: TextStyle(
                      fontSize: 13,
                      color: ZxColors.primary,
                    ),
                  ),
                ),
              ],
            ),
          )
        : Column(
            children: [
              for (var i = 0; i < _recentOrders.length; i++) ...[
                if (i > 0) const SizedBox(height: 6.24),
                _buildHomeOrderCard(_recentOrders[i]),
              ],
            ],
          );
    return Container(
      key: const ValueKey('home-recent-orders'),
      margin: const EdgeInsets.only(top: 9.36),
      padding: const EdgeInsets.only(top: 8.32),
      decoration: const BoxDecoration(
        border: Border(
          top: BorderSide(color: ZxColors.gray50, width: 0.52),
        ),
      ),
      child: empty
          ? content
          : LayoutBuilder(
              builder: (context, constraints) {
                return _HomeExpandedWidth(
                  extra: 18.72,
                  child: content,
                );
              },
            ),
    );
  }

  Widget _buildHomeOrderCard(ZxHomeOrder order) {
    final theme = ZxTheme.of(context);
    final steps = order.isSaleBill
        ? const <String>['开单', '拣货录入', '配送', '收款']
        : const <String>['付款', '接单', '配送', '完成'];
    final stage = _homeOrderStage(order);
    return _HomeOrderPress(
      key: ValueKey('home-order-card-${order.orderNo}'),
      onTap: () => widget.onNavigate(order.actionPath),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9.36, vertical: 8.32),
        decoration: zxCardDecoration(
          context,
          color: ZxTheme.of(context).surface.fieldBackground,
          radius: ZxTheme.of(context).card.radius,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 2.08,
                          runSpacing: 2.08,
                          children: [
                            Text(
                              order.customerName,
                              style: const TextStyle(
                                fontSize: 15.6,
                                fontWeight: FontWeight.w400,
                                height: 1.35,
                                color: ZxColors.textPrimary,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6.24, vertical: 1.04),
                              decoration: BoxDecoration(
                                // H5 `.ho-channel` 使用页面灰底标签，白卡上必须可见；
                                // 颜色统一消费主题中心表面令牌，不在此硬编码。
                                color: theme.surface.fieldMutedBackground,
                                borderRadius: BorderRadius.circular(6.24),
                              ),
                              child: Text(
                                order.channel,
                                style: const TextStyle(
                                  fontSize: 11.44,
                                  fontWeight: FontWeight.w400,
                                  color: ZxColors.gray600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3.12),
                        Text(
                          '${order.orderNo} · ${_shortOrderTime(order.createdAt)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.44,
                            color: ZxColors.gray400,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8.32),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _formatMoney(order.amount),
                      style: const TextStyle(
                        fontSize: 13.52,
                        fontWeight: FontWeight.w400,
                        fontFamily: 'monospace',
                        letterSpacing: -0.208,
                        color: ZxColors.textPrimary,
                      ),
                    ),
                    if (order.goodsText.trim().isNotEmpty &&
                        order.goodsText.trim() != '—' &&
                        order.goodsText.trim() != '-') ...[
                      const SizedBox(width: 5.2),
                      Text(
                        '货 ${order.goodsText.trim()}',
                        style: const TextStyle(
                          fontSize: 13.52,
                          color: ZxColors.gray500,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
            const SizedBox(height: 5.2),
            Container(
              padding: const EdgeInsets.only(top: 5.2),
              decoration: const BoxDecoration(
                border: Border(
                  top: BorderSide(color: ZxColors.gray50, width: 0.52),
                ),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return Row(
                    children: [
                      SizedBox(
                        width: constraints.maxWidth * 0.58,
                        child: Row(
                          children: [
                            for (var i = 0; i < steps.length; i++)
                              Expanded(
                                child: _homeOrderStep(
                                  label: steps[i],
                                  done: i < stage,
                                  current: i == stage,
                                  last: i == steps.length - 1,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      GestureDetector(
                        key: ValueKey('home-order-process-${order.orderNo}'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => widget.onNavigate(order.actionPath),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8.32, vertical: 2.6),
                          decoration: BoxDecoration(
                            color: ZxColors.primary,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            '去处理 ›',
                            style: TextStyle(
                              fontSize: 13.52,
                              fontWeight: FontWeight.w400,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _homeOrderStep({
    required String label,
    required bool done,
    required bool current,
    required bool last,
  }) {
    final dot = Container(
      width: 14.56,
      height: 14.56,
      decoration: BoxDecoration(
        color: done
            ? ZxColors.success
            : current
                ? ZxColors.primary
                : Colors.white,
        shape: BoxShape.circle,
        border: Border.all(
          color: done
              ? ZxColors.success
              : current
                  ? ZxColors.primary
                  : ZxColors.gray200,
          width: 1.56,
        ),
      ),
      child: done
          ? const Icon(Icons.check, size: 10.4, color: Colors.white)
          : null,
    );
    final decoratedDot = current ? _HomeBreatheDot(child: dot) : dot;
    return LayoutBuilder(
      builder: (context, constraints) {
        final lineTop = 6.76;
        final lineWidth = (constraints.maxWidth - 16.64)
            .clamp(0.0, double.infinity)
            .toDouble();
        return Column(
          key: ValueKey('home-order-step-$label'),
          children: [
            SizedBox(
              height: 14.56,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  if (!last)
                    Positioned(
                      left: constraints.maxWidth / 2 + 8.32,
                      top: lineTop,
                      width: lineWidth,
                      child: Container(
                        height: 1.56,
                        color: done ? ZxColors.success : ZxColors.gray200,
                      ),
                    ),
                  Center(child: decoratedDot),
                ],
              ),
            ),
            const SizedBox(height: 3.12),
            current
                ? _HomeBreatheLabel(
                    child: Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 11.44,
                        fontWeight: FontWeight.w400,
                        height: 1.2,
                        color: ZxColors.primary,
                      ),
                    ),
                  )
                : Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.44,
                      fontWeight: FontWeight.w400,
                      height: 1.2,
                      color: done ? ZxColors.success : ZxColors.gray500,
                    ),
                  ),
          ],
        );
      },
    );
  }

  int _homeOrderStage(ZxHomeOrder order) {
    if (order.isSaleBill) {
      final f = order.fulfillmentStatus.trim().toUpperCase();
      if (f.isNotEmpty && f != 'NOT_TRACKED') {
        return resolveZxSaleCardFlow(
          fulfillmentStatus: f,
          displayStatus: order.status,
        ).stage;
      }
      final s = order.status.toUpperCase();
      if (s == 'PAID' || s == 'COMPLETED') return 4;
      if (s == 'PARTIAL' || s == 'OVERDUE' || s == 'SHARED') return 3;
      return 3;
    }
    final status = order.status.toUpperCase();
    if (status == 'PENDING_PAYMENT' || status == 'UNPAID') return 0;
    if (status == 'PENDING' || status == 'ACCEPTED') return 1;
    if (status == 'DELIVERING') return 2;
    return 3;
  }

  String _shortOrderTime(String raw) {
    final d = DateTime.tryParse(raw);
    if (d == null) return raw;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.month}月${d.day}日 ${two(d.hour)}:${two(d.minute)}';
  }

  Future<void> _scanProduct() async {
    final scan = await zxCameraScan(hint: '商品条码查询', continuous: false);
    if (!mounted) return;
    if (!scan.hasCodes) {
      if (!scan.cancelled && scan.message.isNotEmpty) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
              content: Text(scan.message), behavior: SnackBarBehavior.floating),
        );
      }
      return;
    }
    try {
      final product = await _api.fetchProductByBarcode(scan.codes.first);
      if (!mounted) return;
      if (product == null) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
              content: Text('未找到该条码对应的商品'),
              behavior: SnackBarBehavior.floating),
        );
        return;
      }
      widget.onNavigate('/pages/products/product-detail?id=${product.spuId}');
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        widget.onSessionExpired?.call();
        return;
      }
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
            content: Text(e.userMessage), behavior: SnackBarBehavior.floating),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
            content: Text('查询失败，请稍后重试'), behavior: SnackBarBehavior.floating),
      );
    }
  }

  /// 与 H5 `buildTodoRows` 同口径：订单逐单、库存逐 SKU、业务消息逐条。
  List<_HomeTodoItem> _homeTodos() {
    final rows = <_HomeTodoItem>[];
    final seenOrders = <String>{};
    for (final order in _recentOrders) {
      if (order.orderNo.isEmpty || !seenOrders.add(order.orderNo)) continue;
      _HomeTodoMeta meta;
      if (order.isSaleBill) {
        final f = order.fulfillmentStatus.trim().toUpperCase();
        if (f.isNotEmpty && f != 'NOT_TRACKED') {
          final flow = resolveZxSaleCardFlow(
            fulfillmentStatus: f,
            displayStatus: order.status,
          );
          if (flow.stage >= 4 || flow.label == '已作废') continue;
          meta = _HomeTodoMeta(
            flow.label,
            flow.stage >= 3 ? ZxColors.primary : ZxColors.warning,
            flow.stage >= 3 ? const Color(0x1A2563EB) : const Color(0x1AD97706),
          );
        } else {
          meta =
              const _HomeTodoMeta('待收款', ZxColors.primary, Color(0x1A2563EB));
        }
      } else {
        final status = order.status.trim().toUpperCase();
        if (status == 'PENDING_PAYMENT' || status == 'UNPAID') {
          meta =
              const _HomeTodoMeta('待付款', ZxColors.warning, Color(0x1AD97706));
        } else if (status == 'PENDING' ||
            status == 'ACCEPTED' ||
            status == 'WAIT_DELIVERY') {
          meta =
              const _HomeTodoMeta('待配送', ZxColors.warning, Color(0x1AD97706));
        } else if (status == 'DELIVERING') {
          meta =
              const _HomeTodoMeta('配送中', ZxColors.primary, Color(0x1A2563EB));
        } else {
          continue;
        }
      }
      final goods = order.goodsText.trim();
      final desc = <String>[
        order.orderNo,
        if (goods.isNotEmpty && goods != '—' && goods != '-') goods,
        _formatMoney(order.amount),
      ].join(' · ');
      rows.add(_HomeTodoItem(
        key: 'order-${order.orderNo}',
        title: '${order.customerName} · ${meta.label}',
        desc: desc,
        meta: meta,
        path: order.actionPath,
      ));
    }

    // 同 SKU 线上线下库存合并一条，优先门店实库；非预警库存不入列。
    final stockBySku = <String, ZxHomeAlert>{};
    for (final item in _alerts) {
      final level = item.warningLevel.trim().toUpperCase();
      final isWarning = level == 'LOW' ||
          level == 'HIGH' ||
          item.shortage > 0 ||
          (item.safetyStock > 0 && item.stock <= item.safetyStock) ||
          item.stock <= 5;
      if (!isWarning) continue;
      final key = item.skuId.isNotEmpty
          ? item.skuId
          : (item.productId > 0 ? '${item.productId}' : item.productName);
      if (key.isEmpty) continue;
      final prev = stockBySku[key];
      if (prev == null ||
          (prev.stockType.toUpperCase() == 'ONLINE' &&
              item.stockType.toUpperCase() != 'ONLINE')) {
        stockBySku[key] = item;
      }
    }
    for (final entry in stockBySku.entries) {
      final item = entry.value;
      final short =
          item.shortage > 0 ? '缺 ${_formatTodoNumber(item.shortage)}' : '低库存';
      final stockScope = item.stockType.toUpperCase() == 'ONLINE' ? '线上' : '门店';
      final targetId =
          item.productId > 0 ? '${item.productId}' : '${item.skuId}';
      rows.add(_HomeTodoItem(
        key: 'stock-${entry.key}',
        title: item.productName.isEmpty ? '库存预警商品' : item.productName,
        desc: '当前库存 ${_formatTodoNumber(item.stock)} · '
            '${item.storeName.isEmpty ? stockScope : item.storeName}',
        meta: _HomeTodoMeta(
          short,
          ZxColors.danger,
          const Color(0x1AC45050),
        ),
        path: targetId.trim().isEmpty || targetId.trim() == '0'
            ? '/pages-sub/product/stock-warning/stock-warning'
            : '/pages/products/product-detail?id=${Uri.encodeQueryComponent(targetId.trim())}',
      ));
    }

    for (final notice in _notices) {
      _HomeTodoMeta meta;
      String path;
      switch (notice.type) {
        case 'order':
          meta = const _HomeTodoMeta('订单', ZxColors.primary, Color(0x1A2563EB));
          path = '/pages/orders/orders';
          break;
        case 'inventory':
          meta = const _HomeTodoMeta('库存', ZxColors.danger, Color(0x1AC45050));
          path = '/pages-sub/product/stock-warning/stock-warning';
          break;
        case 'marketing':
          meta = const _HomeTodoMeta('营销', ZxColors.warning, Color(0x1AD97706));
          path = '/pages-sub/marketing/marketing/activities';
          break;
        default:
          continue;
      }
      rows.add(_HomeTodoItem(
        key: 'notice-${notice.id}',
        title: notice.title.isEmpty ? meta.label : notice.title,
        desc: notice.summary.isEmpty ? '待处理' : notice.summary,
        meta: meta,
        path: path,
      ));
    }
    return rows;
  }

  String _formatTodoNumber(double value) {
    if (!value.isFinite) return '0';
    return value == value.roundToDouble()
        ? value.round().toString()
        : value.toString();
  }

  Widget _todoRow(
    _HomeTodoItem todo, {
    required int index,
    required bool divider,
  }) {
    final meta = todo.meta;
    final desc = todo.desc;
    final path = todo.path;
    return Column(
      key: ValueKey('home-todo-row-$index'),
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onNavigate(path),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 11.44),
            child: Row(
              children: [
                Container(
                  width: 6.24,
                  height: 6.24,
                  decoration: BoxDecoration(
                    color: meta.color,
                    shape: BoxShape.circle,
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x080F172A),
                        blurRadius: 0,
                        spreadRadius: 3.12,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6.24),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        todo.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.52,
                          fontWeight: FontWeight.w400,
                          height: 1.35,
                          color: ZxColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2.08),
                      Text(
                        desc,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.44,
                          fontWeight: FontWeight.w400,
                          height: 1.35,
                          color: ZxColors.gray400,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6.24),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 6.24, vertical: 2.08),
                  decoration: BoxDecoration(
                    color: meta.soft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    meta.label,
                    style: TextStyle(
                      fontSize: 11.44,
                      fontWeight: FontWeight.w400,
                      color: meta.color,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (divider)
          const SizedBox(
            height: 0.52,
            width: double.infinity,
            child: CustomPaint(painter: _HomeDashedBorderPainter()),
          ),
      ],
    );
  }

  Widget _todoMore(int remaining) {
    return GestureDetector(
      key: const ValueKey('home-todo-more'),
      behavior: HitTestBehavior.opaque,
      onTap: () => widget.onNavigate('/pages/todos/todos'),
      child: Container(
        margin: const EdgeInsets.only(top: 8.32),
        padding: const EdgeInsets.all(9.36),
        alignment: Alignment.center,
        decoration: zxCardDecoration(context, radius: 16.64, shadowed: false),
        child: Text(
          '查看剩余 $remaining 项待办 ›',
          style: const TextStyle(
            fontSize: 13,
            color: ZxColors.primary,
          ),
        ),
      ),
    );
  }

  Widget _trendChart(List<ZxShellTrendPoint> points) {
    final avg = points.isEmpty
        ? 0.0
        : points.fold<double>(0, (sum, p) => sum + p.amount) / points.length;
    return Column(
      children: [
        SizedBox(
          key: const ValueKey('home-chart-wrap'),
          height: 156,
          child: _TrendChart(
            points: points.map((p) => p.amount).toList(growable: false),
            average: avg,
          ),
        ),
        const SizedBox(height: 10.4),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2.08),
          child: Row(
            children: [
              for (final p in points)
                Expanded(
                  child: Text(
                    _formatTrendDate(p.date),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: const TextStyle(
                      fontSize: 13.52,
                      fontWeight: FontWeight.w500,
                      color: ZxColors.gray500,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

String _formatTrendDate(String raw) {
  final match = RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(raw);
  if (match == null) return raw;
  return '${int.parse(match.group(2)!)}/${int.parse(match.group(3)!)}';
}

Widget _searchBar(
  BuildContext context,
  String hint, {
  VoidCallback? onTap,
  VoidCallback? onScan,
  VoidCallback? onNotifications,
}) {
  final card = ZxTheme.of(context).card;
  return Padding(
    padding: const EdgeInsets.fromLTRB(14.56, 10.4, 14.56, 0),
    child: GestureDetector(
      key: const ValueKey('home-search-bar'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 43.68,
        padding: const EdgeInsets.symmetric(horizontal: 16.64),
        decoration: BoxDecoration(
          color: card.background,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: card.borderColor, width: card.borderWidth),
          boxShadow: card.compactShadow,
        ),
        child: Row(
          children: [
            const Icon(Icons.search, size: 17.68, color: ZxColors.gray500),
            const SizedBox(width: 10.4),
            Expanded(
              child: Text(
                hint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15.6,
                  color: ZxColors.gray500,
                ),
              ),
            ),
            if (onScan != null)
              ZxPressable(
                key: const ValueKey('home-search-scan'),
                pressedScale: ZxTheme.of(context).motion.pressNav,
                onTap: onScan,
                child: const SizedBox(
                  width: 41.59,
                  height: 41.59,
                  child: Center(
                    child: ZxScanIcon(size: 18.72, color: ZxColors.gray500),
                  ),
                ),
              ),
            if (onScan != null && onNotifications != null)
              const SizedBox(width: 2.08),
            if (onNotifications != null)
              ZxPressable(
                key: const ValueKey('home-search-notifications'),
                pressedScale: ZxTheme.of(context).motion.pressNav,
                onTap: onNotifications,
                child: const SizedBox(
                  width: 41.59,
                  height: 41.59,
                  child: Center(
                    child: Icon(
                      Icons.notifications_none,
                      size: 18.72,
                      color: ZxColors.gray500,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

String _formatMoney(double value) => ZxBusinessSettings.formatMoneyWithSymbol(
      value,
      grouping: true,
      unsetMode: '2',
    );

/// 经营看板金额统一遵循全局小数位设置（auto 时自动去尾零）。
String _formatAdaptiveMoney(double value) =>
    ZxBusinessSettings.formatMoneyWithSymbol(
      value,
      grouping: true,
      unsetMode: 'auto',
    );

class _TrendChart extends StatefulWidget {
  const _TrendChart({required this.points, required this.average});

  final List<double> points;
  final double average;

  @override
  State<_TrendChart> createState() => _TrendChartState();
}

class _TrendChartState extends State<_TrendChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: ZxThemeCenter.tokens.motion.chartPulse,
  )..repeat();

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (_, __) {
        final eased =
            ZxTheme.of(context).motion.easeInOut.transform(_pulse.value);
        final wave = 1 - (2 * eased - 1).abs();
        return CustomPaint(
          painter: _TrendPainter(
            widget.points,
            average: widget.average,
            pulse: wave,
          ),
          child: const SizedBox.expand(),
        );
      },
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(
    List<double> values, {
    required this.average,
    required this.pulse,
  }) : values = List<double>.unmodifiable(values);

  final List<double> values;
  final double average;
  final double pulse;

  static const double _left = 10;
  static const double _right = 10;
  static const double _top = 20;
  static const double _bottom = 20;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.width <= 0 || size.height <= 0) return;
    final plotWidth =
        (size.width - _left - _right).clamp(0.0, size.width).toDouble();
    final plotHeight =
        (size.height - _top - _bottom).clamp(0.0, size.height).toDouble();
    final baseY = size.height - _bottom;

    final grid = Paint()
      ..color = const Color(0x08000000)
      ..strokeWidth = 1;
    for (var g = 0; g < 3; g++) {
      final y = _top + plotHeight * g / 3;
      canvas.drawLine(
        Offset(_left, y),
        Offset(size.width - _right, y),
        grid,
      );
    }
    if (values.length < 2) return;

    final minRaw =
        values.fold<double>(double.infinity, (m, v) => v < m ? v : m);
    final maxRaw =
        values.fold<double>(double.negativeInfinity, (m, v) => v > m ? v : m);
    final minValue = minRaw * 0.88;
    final maxValue = maxRaw * 1.06;
    final range =
        (maxValue - minValue).abs() < 1e-9 ? 1.0 : maxValue - minValue;
    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = _left + plotWidth * i / (values.length - 1);
      final y =
          _top + plotHeight - ((values[i] - minValue) / range) * plotHeight;
      points.add(Offset(x, y));
    }

    Path buildSmoothLine() {
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (var i = 0; i < points.length - 1; i++) {
        final p0 = points[i == 0 ? 0 : i - 1];
        final p1 = points[i];
        final p2 = points[i + 1];
        final p3 = points[i + 2 >= points.length ? points.length - 1 : i + 2];
        final c1 = Offset(
          p1.dx + (p2.dx - p0.dx) / 6,
          p1.dy + (p2.dy - p0.dy) / 6,
        );
        final c2 = Offset(
          p2.dx - (p3.dx - p1.dx) / 6,
          p2.dy - (p3.dy - p1.dy) / 6,
        );
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
      }
      return path;
    }

    final linePath = buildSmoothLine();
    final areaPath = Path.from(linePath)
      ..lineTo(points.last.dx, baseY)
      ..lineTo(points.first.dx, baseY)
      ..close();
    final areaPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          Color(0x262563EB),
          Color(0x0D2563EB),
          Color(0x002563EB),
        ],
        stops: <double>[0, 0.5, 1],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    final avgRatio = ((average - minValue) / range).clamp(0.0, 1.0).toDouble();
    final avgY = _top + plotHeight - avgRatio * plotHeight;
    final avgPaint = Paint()
      ..color = ZxColors.primary.withValues(alpha: 0.15)
      ..strokeWidth = 0.8;
    _drawDashedLine(
      canvas,
      Offset(_left, avgY),
      Offset(size.width - _right, avgY),
      avgPaint,
      dash: 4,
      gap: 4,
    );
    _drawLabel(
      canvas,
      '均 ${_trendCompactMoney(average)}',
      Offset(size.width - _right, avgY - 5),
      color: ZxColors.primary.withValues(alpha: 0.55),
      fontSize: 11,
      fontWeight: FontWeight.w600,
      alignRight: true,
      verticalCenter: true,
    );

    canvas.drawPath(areaPath, areaPaint);

    final linePaint = Paint()
      ..color = ZxColors.primary
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(linePath, linePaint);

    for (var i = 0; i < points.length - 1; i++) {
      final point = points[i];
      canvas.drawCircle(point, 3, Paint()..color = Colors.white);
      canvas.drawCircle(
        point,
        3,
        Paint()
          ..color = ZxColors.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }

    final last = points.last;
    canvas.drawCircle(
      last,
      10,
      Paint()..color = ZxColors.primary.withValues(alpha: 0.06 + 0.08 * pulse),
    );
    _drawLabel(
      canvas,
      _trendCompactMoney(values.last),
      Offset(last.dx, (last.dy - 12).clamp(10.0, size.height).toDouble()),
      color: ZxColors.primary,
      fontSize: 10,
      fontWeight: FontWeight.w700,
      verticalCenter: true,
    );
  }

  static void _drawDashedLine(
    Canvas canvas,
    Offset start,
    Offset end,
    Paint paint, {
    required double dash,
    required double gap,
  }) {
    var x = start.dx;
    while (x < end.dx) {
      canvas.drawLine(
        Offset(x, start.dy),
        Offset((x + dash).clamp(0.0, end.dx).toDouble(), end.dy),
        paint,
      );
      x += dash + gap;
    }
  }

  static void _drawLabel(
    Canvas canvas,
    String text,
    Offset anchor, {
    required Color color,
    required double fontSize,
    required FontWeight fontWeight,
    bool alignRight = false,
    bool verticalCenter = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    var dx = anchor.dx;
    var dy = anchor.dy;
    if (alignRight) {
      dx -= painter.width;
    } else {
      dx -= painter.width / 2;
    }
    if (verticalCenter) dy -= painter.height / 2;
    painter.paint(canvas, Offset(dx, dy));
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) =>
      oldDelegate.values.toString() != values.toString() ||
      oldDelegate.average != average ||
      oldDelegate.pulse != pulse;
}

String _trendCompactMoney(double amount) {
  final value = amount.abs() < 0.005 ? 0.0 : amount;
  if (value >= 10000) {
    final wan = value / 10000;
    final text = wan >= 100
        ? wan.toStringAsFixed(0)
        : wan.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    return '${text}万';
  }
  final text = value
      .toStringAsFixed(value >= 100 ? 0 : 2)
      .replaceFirst(RegExp(r'\.00$'), '');
  return text;
}

Widget _sectionCard(
  BuildContext context, {
  Key? key,
  int animationIndex = 0,
  required String title,
  required String right,
  required Widget child,
  VoidCallback? onRightTap,
  Color rightColor = ZxColors.gray500,
}) {
  return _HomeCardIn(
    index: animationIndex,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12.48, 16.64, 12.48, 0),
      child: Container(
        key: key,
        constraints: const BoxConstraints(minHeight: 145.6),
        padding: EdgeInsets.all(ZxTheme.of(context).card.homePadding),
        decoration: zxCardDecoration(
          context,
          radius: ZxTheme.of(context).card.homeRadius,
          borderColor: ZxTheme.of(context).card.homeSectionBorderColor,
          shadow: ZxTheme.of(context).card.homeShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 4.16,
                  height: 16.64,
                  decoration: BoxDecoration(
                    color: ZxColors.primary,
                    borderRadius: BorderRadius.circular(2.08),
                  ),
                ),
                const SizedBox(width: 8.32),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                    letterSpacing: -0.26,
                    color: ZxColors.textPrimary,
                  ),
                ),
                const Spacer(),
                if (right.isNotEmpty)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onRightTap,
                    child: Text(
                      right,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        color: rightColor,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12.48),
            child,
          ],
        ),
      ),
    ),
  );
}

class _HomeCardIn extends StatefulWidget {
  final Widget child;
  final int index;

  const _HomeCardIn({
    Key? key,
    required this.child,
    this.index = 0,
  }) : super(key: key);

  @override
  State<_HomeCardIn> createState() => _HomeCardInState();
}

class _HomeCardInState extends State<_HomeCardIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    final delayIndex = widget.index < 0
        ? 0
        : widget.index > 8
            ? 8
            : widget.index;
    final delay = ZxThemeCenter.tokens.motion.stagger * delayIndex;
    _ctrl = AnimationController(
      vsync: this,
      duration: delay + ZxThemeCenter.tokens.motion.enter,
    )..forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = _ctrl.duration?.inMilliseconds ??
        ZxThemeCenter.tokens.motion.enter.inMilliseconds;
    final delayIndex = widget.index < 0
        ? 0
        : widget.index > 8
            ? 8
            : widget.index;
    final delay =
        delayIndex * ZxTheme.of(context).motion.stagger.inMilliseconds;
    final start = total <= 0 ? 0.0 : delay / total;
    final curved = CurvedAnimation(
      parent: _ctrl,
      curve: Interval(
        start,
        1,
        curve: ZxTheme.of(context).motion.easeEnter,
      ),
    );
    return AnimatedBuilder(
      animation: curved,
      child: widget.child,
      builder: (context, child) {
        final t = curved.value;
        return Opacity(
          opacity: 0.35 + 0.65 * t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * 8),
            child: child,
          ),
        );
      },
    );
  }
}

class _HomeOrderPress extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const _HomeOrderPress({
    Key? key,
    required this.child,
    required this.onTap,
  }) : super(key: key);

  @override
  State<_HomeOrderPress> createState() => _HomeOrderPressState();
}

class _HomeOrderPressState extends State<_HomeOrderPress> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onTapDown: (_) => _setPressed(true),
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      child: AnimatedOpacity(
        opacity: _pressed ? 0.8 : 1,
        duration: ZxTheme.of(context).motion.micro,
        curve: ZxTheme.of(context).motion.easeOut,
        child: widget.child,
      ),
    );
  }
}

class _HomeBreatheDot extends StatefulWidget {
  final Widget child;

  const _HomeBreatheDot({required this.child});

  @override
  State<_HomeBreatheDot> createState() => _HomeBreatheDotState();
}

class _HomeBreatheDotState extends State<_HomeBreatheDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: ZxThemeCenter.tokens.motion.progress,
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(
      parent: _ctrl,
      curve: ZxTheme.of(context).motion.easeInOut,
    );
    return AnimatedBuilder(
      animation: curved,
      child: widget.child,
      builder: (context, child) {
        final t = curved.value;
        return Transform.scale(
          scale: 1 + 0.08 * t,
          child: Opacity(
            opacity: 1 - 0.28 * t,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Color.lerp(
                      const Color(0x402563EB),
                      const Color(0x082563EB),
                      t,
                    )!,
                    spreadRadius: 4.16 * t,
                  ),
                ],
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

class _HomeBreatheLabel extends StatefulWidget {
  final Widget child;

  const _HomeBreatheLabel({required this.child});

  @override
  State<_HomeBreatheLabel> createState() => _HomeBreatheLabelState();
}

class _HomeBreatheLabelState extends State<_HomeBreatheLabel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: ZxThemeCenter.tokens.motion.progress,
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(
      parent: _ctrl,
      curve: ZxTheme.of(context).motion.easeInOut,
    );
    return FadeTransition(
      opacity: Tween<double>(begin: 1, end: 0.62).animate(curved),
      child: widget.child,
    );
  }
}

class _HomeDashedBorderPainter extends CustomPainter {
  const _HomeDashedBorderPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = ZxColors.gray100
      ..strokeWidth = size.height;
    const dash = 3.12;
    const gap = 3.12;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset(
          (x + dash).clamp(0.0, size.width).toDouble(),
          size.height / 2,
        ),
        paint,
      );
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _HomeDashedBorderPainter oldDelegate) => false;
}

class _HomeExpandedWidth extends SingleChildRenderObjectWidget {
  final double extra;

  const _HomeExpandedWidth({
    required Widget child,
    required this.extra,
  }) : super(child: child);

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderHomeExpandedWidth(extra);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderHomeExpandedWidth renderObject,
  ) {
    renderObject.extra = extra;
  }
}

class _RenderHomeExpandedWidth extends RenderShiftedBox {
  _RenderHomeExpandedWidth(this._extra) : super(null);

  double _extra;

  set extra(double value) {
    if (_extra == value) return;
    _extra = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    final width = constraints.maxWidth + _extra;
    child.layout(
      BoxConstraints(
        minWidth: width,
        maxWidth: width,
        minHeight: constraints.minHeight,
        maxHeight: constraints.maxHeight,
      ),
      parentUsesSize: true,
    );
    size = constraints.constrain(Size(constraints.maxWidth, child.size.height));
    (child.parentData as BoxParentData).offset = Offset(-_extra / 2, 0);
  }
}

class _HomeTodoMeta {
  final String label;
  final Color color;
  final Color soft;

  const _HomeTodoMeta(this.label, this.color, this.soft);
}

class _HomeTodoItem {
  final String key;
  final String title;
  final String desc;
  final _HomeTodoMeta meta;
  final String path;

  const _HomeTodoItem({
    required this.key,
    required this.title,
    required this.desc,
    required this.meta,
    required this.path,
  });
}
