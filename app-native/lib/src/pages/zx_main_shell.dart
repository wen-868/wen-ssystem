/// 高频应用外壳（对齐 H5 `app-tab-bar.vue` 胶囊底栏 + 五个 Tab）
/// 经营 / 商品 / AI / 功能 / 我的：AI 为中央凸起紫色圆钮。
/// 各页内容按 H5 真源页面级结构还原；交互为原生页面导航。

import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../api/zx_auth_service.dart';
import '../api/zx_ai_api.dart';
import '../api/zx_api_client.dart';
import '../api/zx_master_api.dart';
import '../api/zx_shell_api.dart';
import '../foundation/platform_ports.dart';
import '../form/form_controller.dart';
import '../render/zx_doc_page.dart';
import '../render/zx_camera_scan.dart';
import '../render/zx_form_entry.dart';
import '../render/zx_form_field.dart';
import '../render/zx_form_primitives.dart';
import '../render/zx_product_detail_page.dart';
import '../render/zx_theme.dart';
import '../splash/login_page.dart';
import '../sync/sync_service.dart';

enum ZxTab { home, products, ai, functions, profile }

/// 与 H5 profile.vue 同源：营业时间只有在服务端成功返回后才展示，
/// 未读取时显示“状态未知”，避免把未知状态硬编码成“营业中”。
String zxBusinessStatusLabel({
  required bool known,
  required bool loading,
  required String hours,
  DateTime? now,
}) {
  if (!known) return loading ? '加载中' : '状态未知';
  final raw = hours.trim();
  if (raw.isEmpty) return '休息中';
  final match = RegExp(
    r'(\d{1,2})\s*[:：]\s*(\d{2})\s*[-~—至到]\s*(\d{1,2})\s*[:：]\s*(\d{2})',
  ).firstMatch(raw);
  if (match == null) return '休息中';
  final start =
      int.parse(match.group(1)!) * 60 + int.parse(match.group(2)!);
  final end = int.parse(match.group(3)!) * 60 + int.parse(match.group(4)!);
  final current = now ?? DateTime.now();
  final minute = current.hour * 60 + current.minute;
  final open =
      end > start ? minute >= start && minute < end : minute >= start || minute < end;
  return open ? '营业中' : '休息中';
}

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
  bool _handlingSessionExpired = false;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return Scaffold(
      backgroundColor: ZxColors.background,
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
            onNavigate: _open,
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
    return Container(
      margin: EdgeInsets.fromLTRB(12, 0, 12, 10 + bottomInset),
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: ZxColors.black06),
        boxShadow: const [
          BoxShadow(
              color: Color(0x24000000), blurRadius: 16, offset: Offset(0, 6)),
        ],
      ),
      child: Row(
        children: [
          _tabItem(ZxTab.home, Icons.bar_chart, '经营'),
          _tabItem(ZxTab.products, Icons.inventory_2_outlined, '商品'),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _tab = ZxTab.ai),
              child: Center(
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFF7C3AED), Color(0xFF4F46E5)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    boxShadow: const [
                      BoxShadow(
                          color: Color(0x407C3AED),
                          blurRadius: 14,
                          offset: Offset(0, 4)),
                    ],
                  ),
                  child: const Icon(Icons.auto_awesome,
                      size: 22, color: Colors.white),
                ),
              ),
            ),
          ),
          _tabItem(ZxTab.functions, Icons.apps_outlined, '功能'),
          _tabItem(ZxTab.profile, Icons.person_outline, '我的'),
        ],
      ),
    );
  }

  Widget _tabItem(ZxTab tab, IconData icon, String label) {
    final active = _tab == tab;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _tab = tab),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 20,
              color: active ? ZxColors.primary : ZxColors.gray500,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                color: active ? ZxColors.primary : ZxColors.gray500,
              ),
            ),
          ],
        ),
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
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ZxDocPage(docKey: resolvedDocKey),
        ),
      );
      return;
    }
    if (cleanPath == '/pages/orders/orders' ||
        cleanPath == '/pages/orders/order-detail') {
      Navigator.of(context).pushNamed(path);
      return;
    }
    if (cleanPath.contains('product-detail') &&
        (query['id'] ?? '').trim().isNotEmpty) {
      final id = query['id'] ?? '';
      Navigator.of(context).push(
        MaterialPageRoute<void>(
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
      setState(() => _tab = ZxTab.ai);
      return;
    }
    final route = path.startsWith('/') ? path.substring(1) : path;
    Navigator.of(context).pushNamed(
      '/hybrid/route?route=${Uri.encodeQueryComponent(route)}',
    );
  }

  /// 退出成功后回到登录页；重新登录后进入新的主壳。
  void _openLoginAfterLogout() {
    final navigator = Navigator.of(context);
    navigator.pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (loginContext) => LoginPage(
          onLoginSuccess: () {
            ZxSyncBootstrap.defaultLifecycle.emit(AppLifecycleSignal.resumed);
            Navigator.of(loginContext).pushReplacement(
              MaterialPageRoute<void>(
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
  List<ZxShellTodo> _todos = const <ZxShellTodo>[];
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
        _api.fetchTodos(),
        _api.fetchSalesTrend(days: 7),
        _api.fetchHomeOrders(),
      ]);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _dashboard = results[0] as ZxShellDashboard;
        _todos = results[1] as List<ZxShellTodo>;
        _trend = results[2] as List<ZxShellTrendPoint>;
        _recentOrders = results[3] as List<ZxHomeOrder>;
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
                      '搜索商品/订单/客户',
                      onTap: () =>
                          widget.onNavigate('/pages/products/products'),
                      onScan: _scanProduct,
                      onNotifications: () => widget.onNavigate(
                          '/pages/notifications/notifications'),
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
    return Container(
      key: const ValueKey('home-page-header'),
      height: 45.76,
      padding: const EdgeInsets.symmetric(horizontal: 16.64),
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: ZxColors.surface,
        border: Border(bottom: BorderSide(color: Color(0x0F000000), width: 0.52)),
      ),
      child: const Text(
        '首页',
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          height: 1.25,
          color: Color(0xFF1A1A1A),
        ),
      ),
    );
  }

  Widget _homeStateBar({required String text, VoidCallback? onRetry}) {
    return Container(
      key: const ValueKey('home-state-bar'),
      margin: const EdgeInsets.fromLTRB(12.48, 0, 12.48, 8.32),
      padding: const EdgeInsets.symmetric(horizontal: 12.48, vertical: 8.32),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(16.64),
        border: Border.all(color: const Color(0x08000000), width: 0.52),
      ),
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
    final todoCount = _todos.length;
    final visibleTodos = _todos.take(10).toList(growable: false);
    final avg = _trend.isEmpty
        ? 0.0
        : _trend.fold<double>(0, (sum, p) => sum + p.amount) / _trend.length;
    return <Widget>[
      _HomeCardIn(index: 0, child: _dataCard(d)),
      _sectionCard(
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
        key: const ValueKey('home-todos-card'),
        animationIndex: 2,
        title: '今日待办',
        right: '$todoCount项需处理',
        rightColor: ZxColors.gray500,
        child: _todos.isEmpty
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
                  if (_todos.length > visibleTodos.length)
                    _todoMore(_todos.length - visibleTodos.length),
                ],
              ),
      ),
      _sectionCard(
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(12.48, 16.64, 12.48, 0),
      child: Container(
        key: const ValueKey('home-data-card'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFF0F5FF),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: const Color(0x142563EB), width: 0.52),
          boxShadow: const [
            BoxShadow(
                color: Color(0x0F2563EB),
                blurRadius: 16.64,
                offset: Offset(0, 4.16)),
            BoxShadow(
                color: Color(0x0A000000),
                blurRadius: 3.12,
                offset: Offset(0, 1.04)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: _metric(
                    '今日营业额',
                    _formatMoney(d.todaySales),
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
                    _formatMoney(d.monthSales, decimals: 0),
                  ),
                ),
                _smallMetricDivider(),
                Expanded(child: _smallMetric('本月订单', '${d.monthOrders}')),
                _smallMetricDivider(),
                Expanded(
                  child: _smallMetric(
                    '本月毛利',
                    _formatMoney(d.monthProfit, decimals: 0),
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
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 14.56,
              height: 1.04,
              decoration: BoxDecoration(
                color: const Color(0x332563EB),
                borderRadius: BorderRadius.circular(1.04),
              ),
            ),
            const SizedBox(width: 8.32),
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
              pressedScale: 0.95,
              onTap: () => widget.onNavigate('/pages/orders/orders'),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 4.16, vertical: 8.32),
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
    final steps = order.isSaleBill
        ? const <String>['开单', '拣货录入', '配送', '收款']
        : const <String>['付款', '接单', '配送', '完成'];
    final stage = _homeOrderStage(order);
    return _HomeOrderPress(
      key: ValueKey('home-order-card-${order.orderNo}'),
      onTap: () => widget.onNavigate(order.actionPath),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9.36, vertical: 8.32),
        decoration: BoxDecoration(
          color: ZxColors.background,
          borderRadius: BorderRadius.circular(16.64),
          border: Border.all(color: const Color(0x08000000), width: 0.52),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0A000000),
              blurRadius: 12,
              offset: Offset(0, 2),
            ),
          ],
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
                                  horizontal: 3.12, vertical: 0.52),
                              decoration: BoxDecoration(
                                color: ZxColors.background,
                                borderRadius: BorderRadius.circular(3.12),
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
                    const SizedBox(width: 5.2),
                    Text(
                      '货 ${order.goodsText}',
                      style: const TextStyle(
                        fontSize: 13.52,
                        color: ZxColors.gray500,
                      ),
                    ),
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
                        key: ValueKey(
                            'home-order-process-${order.orderNo}'),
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
        final lineWidth =
            (constraints.maxWidth - 16.64)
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
    if (order.isSaleBill) return 3;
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

  Widget _todoRow(
    ZxShellTodo todo, {
    required int index,
    required bool divider,
  }) {
    final meta = _todoBadgeMeta(todo);
    final desc = todo.subtitle.isNotEmpty ? todo.subtitle : '${todo.count} 项';
    final path = switch (todo.type.toLowerCase()) {
      'stock_warning' ||
      'inventory' =>
        '/pages-sub/product/stock-warning/stock-warning',
      'finance' ||
      'receivable' =>
        '/pages-sub/finance/reconciliation/reconciliation',
      'pending_payment' ||
      'pending_delivery' ||
      'delivering' ||
      'order' ||
      'order_pending' =>
        '/pages/orders/orders',
      _ => '/pages/todos/todos',
    };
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
        decoration: BoxDecoration(
          color: ZxColors.surface,
          borderRadius: BorderRadius.circular(16.64),
          border: Border.all(color: const Color(0x08000000), width: 0.52),
        ),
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

  _HomeTodoMeta _todoBadgeMeta(ZxShellTodo todo) {
    switch (todo.type.toLowerCase()) {
      case 'pending_payment':
        return const _HomeTodoMeta('待付款', ZxColors.warning, Color(0x1AD97706));
      case 'pending_delivery':
        return const _HomeTodoMeta('待配送', ZxColors.warning, Color(0x1AD97706));
      case 'delivering':
        return const _HomeTodoMeta('配送中', ZxColors.primary, Color(0x1A2563EB));
      case 'stock_warning':
      case 'inventory':
        return const _HomeTodoMeta('低库存', ZxColors.danger, Color(0x1AC45050));
      case 'finance':
      case 'receivable':
        return const _HomeTodoMeta('待收款', ZxColors.primary, Color(0x1A2563EB));
      case 'marketing':
        return const _HomeTodoMeta('营销', ZxColors.warning, Color(0x1AD97706));
      default:
        return switch (todo.priority.toLowerCase()) {
          'urgent' => const _HomeTodoMeta('紧急', ZxColors.danger, Color(0x1AC45050)),
          'warning' =>
            const _HomeTodoMeta('待处理', ZxColors.warning, Color(0x1AD97706)),
          'finance' =>
            const _HomeTodoMeta('待收款', ZxColors.primary, Color(0x1A2563EB)),
          _ => const _HomeTodoMeta('待处理', ZxColors.primary, Color(0x1A2563EB)),
        };
    }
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
  String hint, {
  VoidCallback? onTap,
  VoidCallback? onScan,
  VoidCallback? onNotifications,
}) {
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
          color: ZxColors.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: const Color(0x0F000000), width: 0.52),
          boxShadow: const [
            BoxShadow(
              color: Color(0x08000000),
              blurRadius: 4.16,
              offset: Offset(0, 1.04),
            ),
          ],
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
                pressedScale: 0.88,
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
                pressedScale: 0.88,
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

String _formatMoney(double value, {int decimals = 2}) {
  final negative = value < 0;
  final fixed = value.abs().toStringAsFixed(decimals);
  final parts = fixed.split('.');
  final intPart = parts.first;
  final buffer = StringBuffer();
  for (var i = 0; i < intPart.length; i++) {
    if (i > 0 && (intPart.length - i) % 3 == 0) buffer.write(',');
    buffer.write(intPart[i]);
  }
  final dec = parts.length > 1 ? '.${parts[1]}' : '';
  return '${negative ? '-' : ''}¥$buffer$dec';
}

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
    duration: const Duration(milliseconds: 2500),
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
        final eased = Curves.easeInOut.transform(_pulse.value);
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
      Paint()
        ..color = ZxColors.primary.withValues(alpha: 0.06 + 0.08 * pulse),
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

class ZxProductsPage extends StatefulWidget {
  final void Function(String path) onNavigate;
  final bool selectionMode;
  final VoidCallback? onBack;
  final void Function(List<ZxProduct> products, List<int> qtys)? onConfirm;
  final ZxShellApi? api;
  final ZxAuthService? authService;
  final VoidCallback? onSessionExpired;
  final int pageSize;

  const ZxProductsPage({
    Key? key,
    required this.onNavigate,
    this.selectionMode = false,
    this.onBack,
    this.onConfirm,
    this.api,
    this.authService,
    this.onSessionExpired,
    this.pageSize = 20,
  }) : super(key: key);

  @override
  State<ZxProductsPage> createState() => _ZxProductsPageState();
}

class _ZxProductsPageState extends State<ZxProductsPage> {
  final Map<int, int> _picked = <int, int>{};
  bool _pickedPanelVisible = false;
  int? _successId;
  int _successCount = 0;

  late final ZxShellApi _api =
      widget.api ?? ZxShellApi(client: ZxSyncBootstrap.runtime.apiClient);
  late final ZxAuthService _auth = widget.authService ?? ZxSyncBootstrap.auth;
  final TextEditingController _searchCtrl = TextEditingController();

  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  List<ZxProduct> _products = const <ZxProduct>[];
  List<ZxShellCategory> _categories = const <ZxShellCategory>[];
  int _page = 1;
  int _pageSize = 20;
  String _keyword = '';
  int? _categoryId;
  bool _hasMore = false;
  bool _barcodeResult = false;

  @override
  void initState() {
    super.initState();
    _pageSize = widget.pageSize;
    if (!widget.selectionMode) unawaited(_loadInitial());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
      _barcodeResult = false;
      _page = 1;
    });
    try {
      final results = await Future.wait<Object>([
        _api.fetchProducts(
          page: 1,
          pageSize: _pageSize,
          keyword: _keyword,
          categoryId: _categoryId,
        ),
        _api.fetchCategories(),
      ]);
      if (!mounted) return;
      final pageResult = results[0] as ZxShellProductPage;
      setState(() {
        _loading = false;
        _products = pageResult.items;
        _categories = results[1] as List<ZxShellCategory>;
        _page = pageResult.page;
        _pageSize = pageResult.pageSize;
        _hasMore = pageResult.hasMore;
      });
    } on ZxApiException catch (e) {
      if (!mounted) return;
      await _handleApiError(e);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '加载失败，请稍后重试';
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _loading || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final next = await _api.fetchProducts(
        page: _page + 1,
        pageSize: _pageSize,
        keyword: _keyword,
        categoryId: _categoryId,
      );
      if (!mounted) return;
      setState(() {
        _loadingMore = false;
        final existing = _products.map((p) => p.skuId).toSet();
        _products = <ZxProduct>[
          ..._products,
          ...next.items.where((p) => existing.add(p.skuId)),
        ];
        _page = next.page;
        _pageSize = next.pageSize;
        _hasMore = next.hasMore;
      });
    } on ZxApiException catch (e) {
      if (!mounted) return;
      await _handleApiError(e);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingMore = false;
        _error = '加载失败，请稍后重试';
      });
    }
  }

  void _onSearch([String? value]) {
    _keyword = (value ?? _searchCtrl.text).trim();
    unawaited(_loadInitial());
  }

  Future<void> _handleApiError(ZxApiException e) async {
    if (e.isUnauthorized) {
      await _auth.expireSession();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = e.userMessage;
      });
      widget.onSessionExpired?.call();
      return;
    }
    setState(() {
      _loading = false;
      _loadingMore = false;
      _error = e.userMessage;
    });
  }

  void _clearSearch() {
    _searchCtrl.clear();
    _keyword = '';
    unawaited(_loadInitial());
  }

  void _selectCategory(int? id) {
    if (_categoryId == id) return;
    _categoryId = id;
    unawaited(_loadInitial());
  }

  Future<void> _showBarcodeQuery() async {
    // 商品 Tab 的扫码查询：直接经统一 Hub 打开真实相机预览（单次），
    // 不弹手动输入框；取消/失败仅提示，不伪造查询结果。
    final scan = await zxCameraScan(hint: '商品条码查询', continuous: false);
    if (!mounted) return;
    if (!scan.hasCodes) {
      if (!scan.cancelled && scan.message.isNotEmpty) _toast(scan.message);
      return;
    }
    final code = scan.codes.first;
    setState(() {
      _loading = true;
      _error = null;
      _barcodeResult = true;
    });
    try {
      final product = await _api.fetchProductByBarcode(code);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _products =
            product == null ? const <ZxProduct>[] : <ZxProduct>[product];
        _hasMore = false;
        _error = null;
      });
      if (product == null) _toast('未找到该条码对应的商品');
    } on ZxApiException catch (e) {
      if (!mounted) return;
      await _handleApiError(e);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '查询失败，请稍后重试';
      });
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(SnackBar(
      content: Text(msg),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(milliseconds: 1600),
    ));
  }

  int get _pickedKinds => _picked.length;

  int get _pickedQty => _picked.values.fold<int>(0, (sum, qty) => sum + qty);

  double get _pickedAmount {
    var total = 0.0;
    _picked.forEach((skuId, qty) {
      for (final p in zxDemoProducts) {
        if (p.skuId == skuId) {
          total += p.retailPrice * qty;
          break;
        }
      }
    });
    return total;
  }

  void _changePick(ZxProduct product, int delta) {
    final next = (_picked[product.skuId] ?? 0) + delta;
    setState(() {
      if (next <= 0) {
        _picked.remove(product.skuId);
        if (_picked.isEmpty) {
          _pickedPanelVisible = false;
        }
      } else {
        _picked[product.skuId] = next;
      }
      if (delta > 0) {
        _successId = product.skuId;
        _successCount = next > 1 ? next : 1;
      }
    });
  }

  void _confirmSelect() {
    if (_pickedKinds == 0) return;
    final products = <ZxProduct>[];
    final qtys = <int>[];
    _picked.forEach((skuId, qty) {
      for (final p in zxDemoProducts) {
        if (p.skuId == skuId) {
          products.add(p);
          qtys.add(qty);
          break;
        }
      }
    });
    widget.onConfirm?.call(products, qtys);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    if (!widget.selectionMode) {
      return SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            _buildSearchBar(),
            _buildActionRow(),
            Expanded(child: _buildBody()),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: ZxColors.background,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            Column(
              children: [
                _buildHeader(),
                _buildSearchBar(),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: _buildBody(),
                  ),
                ),
              ],
            ),
            if (_pickedKinds > 0)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _buildSelectFooter(bottom),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      height: 44,
      color: ZxColors.surface,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Text(
            widget.selectionMode ? '选择商品' : '商品',
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: ZxColors.textPrimary,
            ),
          ),
          if (widget.selectionMode)
            Align(
              alignment: Alignment.centerLeft,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onBack ??
                    () {
                      if (Navigator.of(context).canPop()) {
                        Navigator.of(context).pop();
                      }
                    },
                child: const SizedBox(
                  width: 40,
                  height: 40,
                  child: Icon(
                    Icons.arrow_back_ios_new,
                    size: 18,
                    color: ZxColors.gray700,
                  ),
                ),
              ),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onNavigate('/pages/products/product-detail'),
              child: const SizedBox(
                width: 36,
                height: 36,
                child: Icon(Icons.add, size: 24, color: ZxColors.primary),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    if (widget.selectionMode) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: ZxColors.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: ZxColors.black06),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x08000000),
                  blurRadius: 4,
                  offset: Offset(0, 1)),
            ],
          ),
          child: Row(
            children: [
              const Icon(Icons.search, size: 16, color: ZxColors.gray400),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  '搜索商品名/条码/品牌',
                  style: TextStyle(fontSize: 15, color: ZxColors.gray300),
                ),
              ),
              const ZxScanIcon(size: 16),
            ],
          ),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: ZxColors.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: ZxColors.black06),
          boxShadow: const [
            BoxShadow(
                color: Color(0x08000000), blurRadius: 4, offset: Offset(0, 1)),
          ],
        ),
        child: Row(
          children: [
            const Icon(Icons.search, size: 16, color: ZxColors.gray400),
            const SizedBox(width: 6),
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                textInputAction: TextInputAction.search,
                onSubmitted: _onSearch,
                style:
                    const TextStyle(fontSize: 15, color: ZxColors.textPrimary),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: '搜索商品名/条码/品牌',
                  hintStyle: TextStyle(fontSize: 15, color: ZxColors.gray300),
                ),
              ),
            ),
            if (_keyword.isNotEmpty || _barcodeResult)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _clearSearch,
                child: const Padding(
                  padding: EdgeInsets.only(left: 6),
                  child: Icon(Icons.close, size: 16, color: ZxColors.gray400),
                ),
              ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _showBarcodeQuery,
              child: const Padding(
                padding: EdgeInsets.only(left: 8),
                child: ZxScanIcon(size: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionRow() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: Row(
        children: [
          _actionChip(
            '建议核价',
            onTap: () => widget
                .onNavigate('/pages-sub/product/price-review/price-review'),
          ),
          const SizedBox(width: 8),
          _actionChip(
            '批量调价',
            onTap: () =>
                widget.onNavigate('/pages-sub/product/batch-price/batch-price'),
          ),
          const SizedBox(width: 8),
          _actionChip(
            '价格异常',
            danger: true,
            onTap: () => widget
                .onNavigate('/pages-sub/product/price-anomaly/price-anomaly'),
          ),
        ],
      ),
    );
  }

  Widget _actionChip(String label, {bool danger = false, VoidCallback? onTap}) {
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: danger ? const Color(0xFFFBF0F0) : ZxColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: ZxColors.cardBorder),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x08000000),
                  blurRadius: 4,
                  offset: Offset(0, 1)),
            ],
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: danger ? ZxColors.danger : ZxColors.gray700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (widget.selectionMode) return _legacySelectionBody();
    return _liveBody();
  }

  /// 既有开单页“选择商品”模式保持已验收行为（沿用其样本数据），不改开单业务页面。
  Widget _legacySelectionBody() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 76,
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              _category('全部', selected: true),
              _category('酒水饮料'),
              _category('休闲食品'),
              _category('日用百货'),
              _category('粮油调味'),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(right: 12, bottom: 95),
            itemCount: zxDemoProducts.length,
            itemBuilder: (_, i) {
              final p = zxDemoProducts[i];
              return _ProductCard(
                product: p,
                selectionMode: true,
                success: _successId == p.skuId,
                successCount: _successCount,
                onTap: () => _changePick(p, 1),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _liveBody() {
    final categories = <ZxShellCategory>[
      const ZxShellCategory(id: 0, name: '全部'),
      ..._categories,
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 76,
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              for (final c in categories)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _selectCategory(c.id == 0 ? null : c.id),
                  child: _category(
                    c.name,
                    selected: _categoryId == (c.id == 0 ? null : c.id),
                  ),
                ),
            ],
          ),
        ),
        Expanded(child: _livePanel()),
      ],
    );
  }

  Widget _livePanel() {
    if (_loading) return const _ZxLoadingBlock(label: '正在加载商品');
    if (_error != null) {
      return _ZxStatePanel(
        icon: Icons.error_outline,
        title: '商品加载失败',
        message: _error,
        onRetry: _loadInitial,
      );
    }
    if (_products.isEmpty) {
      return _ZxStatePanel(
        icon: Icons.inventory_2_outlined,
        title: _keyword.isEmpty && !_barcodeResult ? '暂无商品' : '未找到匹配商品',
        message: _keyword.isNotEmpty || _barcodeResult ? '换个关键词或条码再试' : null,
        onRetry: _loadInitial,
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(right: 12, bottom: 74),
      itemCount: _products.length + 1,
      itemBuilder: (_, i) {
        if (i == _products.length) return _listFooter();
        final p = _products[i];
        return _ProductCard(
          product: p,
          selectionMode: false,
          success: false,
          successCount: 0,
          onTap: () =>
              widget.onNavigate('/pages/products/product-detail?id=${p.spuId}'),
        );
      },
    );
  }

  Widget _listFooter() {
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 14),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
        ),
      );
    }
    if (_hasMore) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 18, top: 4),
        child: Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _loadMore,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ZxColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: ZxColors.cardBorder),
              ),
              child: Text(
                '加载更多',
                style: TextStyle(fontSize: 13, color: ZxColors.primary),
              ),
            ),
          ),
        ),
      );
    }
    return const SizedBox(height: 8);
  }

  Widget _category(String label, {bool selected = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: selected ? ZxColors.surface : Colors.transparent,
        border: selected
            ? const Border(left: BorderSide(color: ZxColors.primary, width: 3))
            : null,
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? ZxColors.primary : ZxColors.gray500,
        ),
      ),
    );
  }

  Widget _buildSelectFooter(double bottom) {
    final pickedRows = <Widget>[];
    _picked.forEach((skuId, qty) {
      for (final p in zxDemoProducts) {
        if (p.skuId != skuId) continue;
        pickedRows.add(
          Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: ZxColors.gray100, width: 1),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.spuName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: ZxColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '¥${zxFormatMoney(p.retailPrice)}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: ZxColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                _qtyStepper(p, qty),
              ],
            ),
          ),
        );
        break;
      }
    });

    return Container(
      padding: EdgeInsets.fromLTRB(12, 0, 12, 10 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_pickedPanelVisible && _pickedKinds > 0)
            Container(
              constraints: const BoxConstraints(maxHeight: 320),
              decoration: BoxDecoration(
                color: ZxColors.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: ZxColors.cardBorder),
                boxShadow: const [
                  BoxShadow(
                      color: Color(0x0F000000),
                      blurRadius: 12,
                      offset: Offset(0, 4)),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '已选商品',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: ZxColors.textPrimary,
                            ),
                          ),
                        ),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () =>
                              setState(() => _pickedPanelVisible = false),
                          child: const SizedBox(
                            width: 24,
                            height: 24,
                            child: Center(
                              child: Text(
                                '×',
                                style: TextStyle(
                                  fontSize: 19,
                                  height: 1,
                                  color: ZxColors.gray400,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(children: pickedRows),
                    ),
                  ),
                ],
              ),
            ),
          if (_pickedPanelVisible && _pickedKinds > 0)
            const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(
                    () => _pickedPanelVisible = !_pickedPanelVisible,
                  ),
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: ZxColors.surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: ZxColors.cardBorder),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x0F000000),
                          blurRadius: 12,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Text(
                                '$_pickedKinds 种 · ${zxFormatQty(_pickedQty)} 件',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: ZxColors.textPrimary,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  '共 ¥${zxFormatMoney(_pickedAmount)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: ZxColors.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        AnimatedRotation(
                          turns: _pickedPanelVisible ? 0.5 : 0,
                          duration: const Duration(milliseconds: ZxMotion.base),
                          curve: ZxMotion.easeOut,
                          child: const Icon(
                            Icons.keyboard_arrow_down,
                            size: 20,
                            color: ZxColors.gray400,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _pickedKinds > 0 ? _confirmSelect : null,
                child: Opacity(
                  opacity: _pickedKinds > 0 ? 1 : 0.45,
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: ZxColors.primary,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: const Text(
                      '选好了',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _qtyStepper(ZxProduct product, int qty) {
    return Container(
      height: 28,
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: ZxColors.gray100),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _changePick(product, -1),
            child: const SizedBox(
              width: 28,
              height: 28,
              child: Center(
                child: Text(
                  '−',
                  style: TextStyle(
                    fontSize: 17,
                    color: ZxColors.primary,
                  ),
                ),
              ),
            ),
          ),
          Container(
            constraints: const BoxConstraints(minWidth: 28),
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              border: Border(
                left: BorderSide(color: ZxColors.gray100, width: 1),
                right: BorderSide(color: ZxColors.gray100, width: 1),
              ),
            ),
            child: Text(
              zxFormatQty(qty),
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: ZxColors.textPrimary,
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _changePick(product, 1),
            child: const SizedBox(
              width: 28,
              height: 28,
              child: Center(
                child: Text(
                  '+',
                  style: TextStyle(
                    fontSize: 17,
                    color: ZxColors.primary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  final ZxProduct product;
  final bool selectionMode;
  final bool success;
  final int successCount;
  final VoidCallback onTap;

  const _ProductCard({
    required this.product,
    required this.selectionMode,
    required this.success,
    required this.successCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = product;
    final name = p.spuName.isNotEmpty ? p.spuName : p.skuName;
    final letter = name.isEmpty ? '商' : name.substring(0, 1);
    final qty = p.availableQty ?? 0;
    final stockColor = qty <= 0 ? ZxColors.danger : ZxColors.gray500;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: success ? const Color(0xFFEDF7F0) : ZxColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: ZxColors.cardBorder),
          boxShadow: const [
            BoxShadow(
                color: Color(0x0A000000), blurRadius: 8, offset: Offset(0, 2)),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 56,
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ZxColors.background,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                letter,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: ZxColors.gray400,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                      color: ZxColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    p.spec.isEmpty ? '标准规格' : p.spec,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: ZxColors.gray500,
                      fontFamily: 'monospace',
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      if (selectionMode)
                        Expanded(
                          child: Text(
                            '零 ¥${zxFormatMoney(p.retailPrice)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              fontFamily: 'monospace',
                              color: ZxColors.gray400,
                              decoration: TextDecoration.lineThrough,
                            ),
                          ),
                        )
                      else ...[
                        Expanded(
                          child: Text(
                            '批 ¥${zxFormatMoney(p.wholesalePrice)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              fontFamily: 'monospace',
                              color: ZxColors.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            '零 ¥${zxFormatMoney(p.retailPrice)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              fontFamily: 'monospace',
                              color: ZxColors.gray400,
                              decoration: TextDecoration.lineThrough,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 6),
                      Container(
                        width: 4,
                        height: 4,
                        decoration: BoxDecoration(
                          color: qty <= 0 ? ZxColors.danger : ZxColors.gray400,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '库 ${zxFormatQty(qty)}',
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                          color: stockColor,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ZxAiPage extends StatefulWidget {
  final void Function(String path) onNavigate;
  final ZxAiClient? api;
  final ZxAuthService? authService;
  final VoidCallback? onSessionExpired;

  const ZxAiPage({
    Key? key,
    required this.onNavigate,
    this.api,
    this.authService,
    this.onSessionExpired,
  }) : super(key: key);

  @override
  State<ZxAiPage> createState() => _ZxAiPageState();
}

class _ZxAiPageState extends State<ZxAiPage> {
  late final ZxAiClient _ai = widget.api ??
      ZxAiClient(sessionStore: ZxSyncBootstrap.runtime.sessionStore);
  late final ZxAuthService _auth = widget.authService ?? ZxSyncBootstrap.auth;
  final TextEditingController _ctrl = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_AiBubble> _messages = <_AiBubble>[];
  bool _sending = false;
  bool _confirming = false;
  String? _sendError;
  String? _lastPrompt;
  String? _conversationId;

  static const List<String> _tips = [
    '今日经营分析',
    '库存异常诊断',
    '利润优化建议',
    '快速开单',
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return SafeArea(
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.8),
              border: const Border(bottom: BorderSide(color: ZxColors.gray100)),
            ),
            child: Row(
              children: [
                const Icon(Icons.menu, size: 20, color: ZxColors.gray700),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'AI · 实时对话',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: ZxColors.textPrimary,
                    ),
                  ),
                ),
                Container(
                  width: 28,
                  height: 28,
                  decoration: const BoxDecoration(
                      color: Color(0x0F000000), shape: BoxShape.circle),
                  child: const Icon(Icons.close,
                      size: 16, color: ZxColors.gray600),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 100),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        gradient: const LinearGradient(
                          colors: [Color(0xFF7C3AED), Color(0xFF2563EB)],
                        ),
                      ),
                      alignment: Alignment.center,
                      child: const Text(
                        'AI',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: ZxColors.surface,
                          borderRadius: const BorderRadius.only(
                            topRight: Radius.circular(18),
                            bottomLeft: Radius.circular(6),
                            bottomRight: Radius.circular(18),
                          ),
                          border: Border.all(color: ZxColors.gray100),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '你好，我是智享全链 AI 助手。今天想了解什么？',
                              style: TextStyle(
                                  fontSize: 15,
                                  color: ZxColors.gray700,
                                  height: 1.7),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final t in _tips)
                                  GestureDetector(
                                    key: ValueKey('ai-tip-$t'),
                                    onTap: _sending ? null : () => _submit(t),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(16),
                                        border:
                                            Border.all(color: ZxColors.gray200),
                                      ),
                                      child: Text(
                                        t,
                                        style: const TextStyle(
                                            fontSize: 13,
                                            color: ZxColors.primary),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                for (final message in _messages) _messageBubble(message),
                if (_sending)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Row(
                      children: [
                        _AiAvatar(),
                        SizedBox(width: 8),
                        _AiTypingBubble(),
                      ],
                    ),
                  ),
                if (_sendError != null) _sendErrorBubble(_sendError!),
                if (_messages.isEmpty) const SizedBox(height: 8),
              ],
            ),
          ),
          Container(
            margin: EdgeInsets.fromLTRB(8, 0, 8, 8 + bottom),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(20),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x14000000),
                    blurRadius: 12,
                    offset: Offset(0, 4))
              ],
            ),
            child: Row(
              children: [
                const Icon(Icons.add_circle_outline,
                    size: 22, color: ZxColors.gray500),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      hintText: '输入问题，回车发送',
                      hintStyle:
                          TextStyle(fontSize: 15, color: ZxColors.gray300),
                    ),
                    onSubmitted: (_) => _submit(_ctrl.text),
                  ),
                ),
                GestureDetector(
                  onTap: _sending ? null : () => _submit(_ctrl.text),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: _sending ? ZxColors.gray300 : ZxColors.primary,
                      shape: BoxShape.circle,
                    ),
                    child: _sending
                        ? const Padding(
                            padding: EdgeInsets.all(8),
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.send, size: 15, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _messageBubble(_AiBubble message) {
    if (message.isUser) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: const BoxDecoration(
                  color: ZxColors.primary,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(18),
                    topRight: Radius.circular(18),
                    bottomLeft: Radius.circular(18),
                    bottomRight: Radius.circular(6),
                  ),
                ),
                child: Text(
                  message.text,
                  style: const TextStyle(
                    fontSize: 15,
                    color: Colors.white,
                    height: 1.6,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _AiAvatar(),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: ZxColors.surface,
                    borderRadius: const BorderRadius.only(
                      topRight: Radius.circular(18),
                      bottomLeft: Radius.circular(6),
                      bottomRight: Radius.circular(18),
                    ),
                    border: Border.all(color: ZxColors.gray100),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        message.text,
                        style: const TextStyle(
                          fontSize: 15,
                          color: ZxColors.gray700,
                          height: 1.7,
                        ),
                      ),
                      if (message.toolMessages.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        for (final line in message.toolMessages)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              line,
                              style: const TextStyle(
                                fontSize: 12,
                                color: ZxColors.gray500,
                              ),
                            ),
                          ),
                      ],
                      if (message.preview != null) ...[
                        const SizedBox(height: 10),
                        _aiPreviewCard(message),
                      ],
                    ],
                  ),
                ),
                if (message.confirmationId != null && !message.resolved) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      _aiActionButton(
                        '取消',
                        () => _confirm(
                          message,
                          confirm: false,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _aiActionButton(
                        _confirming ? '处理中…' : '确认执行',
                        () => _confirm(
                          message,
                          confirm: true,
                        ),
                        primary: true,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _aiPreviewCard(_AiBubble message) {
    final preview = message.preview!;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '待确认 · ${preview.operation}',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFFB45309),
            ),
          ),
          if (preview.summary.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              preview.summary,
              style: const TextStyle(
                fontSize: 13,
                color: ZxColors.gray700,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _aiActionButton(
    String label,
    VoidCallback? onTap, {
    bool primary = false,
  }) {
    return GestureDetector(
      onTap: _confirming ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: primary ? ZxColors.primary : ZxColors.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: primary ? ZxColors.primary : ZxColors.gray200,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: primary ? Colors.white : ZxColors.gray700,
          ),
        ),
      ),
    );
  }

  Widget _sendErrorBubble(String message) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _AiAvatar(),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    message,
                    style: const TextStyle(
                      fontSize: 14,
                      color: ZxColors.danger,
                      height: 1.5,
                    ),
                  ),
                  if (_lastPrompt != null)
                    GestureDetector(
                      onTap: _sending
                          ? null
                          : () => _submit(_lastPrompt!, addUser: false),
                      child: const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          '重试',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: ZxColors.primary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _submit(String raw, {bool addUser = true}) async {
    if (_sending) return;
    final text = raw.trim();
    if (text.isEmpty) return;
    _ctrl.clear();
    setState(() {
      if (addUser) _messages.add(_AiBubble.user(text));
      _sending = true;
      _sendError = null;
      _lastPrompt = text;
    });
    _scrollToBottom();
    try {
      final reply = await _ai.chat(text, conversationId: _conversationId);
      if (!mounted) return;
      setState(() {
        _sending = false;
        if (reply.conversationId != null) {
          _conversationId = reply.conversationId;
        }
        final body = reply.text.isNotEmpty
            ? reply.text
            : (reply.toolMessages.isNotEmpty
                ? reply.toolMessages.join('\n')
                : '已完成，请查看操作结果。');
        _messages.add(_AiBubble.assistant(
          body,
          toolMessages: reply.toolMessages,
          preview: reply.preview,
          confirmationId: reply.confirmationId,
        ));
      });
      _scrollToBottom();
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        widget.onSessionExpired?.call();
        return;
      }
      setState(() {
        _sending = false;
        _sendError = e.userMessage;
      });
      _scrollToBottom();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _sendError = 'AI 暂时无法回答，请稍后重试';
      });
      _scrollToBottom();
    }
  }

  Future<void> _confirm(_AiBubble message, {required bool confirm}) async {
    final id = message.confirmationId;
    if (id == null || _confirming) return;
    setState(() => _confirming = true);
    try {
      final result = await _ai.confirm(id, confirm: confirm);
      if (!mounted) return;
      setState(() {
        _confirming = false;
        message.resolved = true;
        message.toolMessages.add(result.message);
      });
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        widget.onSessionExpired?.call();
        return;
      }
      setState(() {
        _confirming = false;
        _sendError = e.userMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _confirming = false;
        _sendError = '操作失败，请稍后重试';
      });
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }
}

class _AiAvatar extends StatelessWidget {
  const _AiAvatar();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: const LinearGradient(
          colors: [Color(0xFF7C3AED), Color(0xFF2563EB)],
        ),
      ),
      alignment: Alignment.center,
      child: const Text(
        'AI',
        style: TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _AiTypingBubble extends StatelessWidget {
  const _AiTypingBubble();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ZxColors.gray100),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 8),
          Text(
            '正在思考…',
            style: TextStyle(fontSize: 13, color: ZxColors.gray500),
          ),
        ],
      ),
    );
  }
}

class _AiBubble {
  _AiBubble._({
    required this.isUser,
    required this.text,
    this.toolMessages = const <String>[],
    this.preview,
    this.confirmationId,
  });

  factory _AiBubble.user(String text) => _AiBubble._(isUser: true, text: text);

  factory _AiBubble.assistant(
    String text, {
    List<String> toolMessages = const <String>[],
    ZxAiToolPreview? preview,
    String? confirmationId,
  }) =>
      _AiBubble._(
        isUser: false,
        text: text,
        toolMessages: List<String>.from(toolMessages),
        preview: preview,
        confirmationId: confirmationId,
      );

  final bool isUser;
  final String text;
  final List<String> toolMessages;
  final ZxAiToolPreview? preview;
  final String? confirmationId;
  bool resolved = false;
}

class ZxProfilePage extends StatefulWidget {
  final void Function(String path) onNavigate;
  final ZxShellApi? api;
  final ZxAuthService? authService;
  final VoidCallback? onLoggedOut;
  final VoidCallback? onSessionExpired;

  const ZxProfilePage({
    Key? key,
    required this.onNavigate,
    this.api,
    this.authService,
    this.onLoggedOut,
    this.onSessionExpired,
  }) : super(key: key);

  @override
  State<ZxProfilePage> createState() => _ZxProfilePageState();
}

class _ZxProfilePageState extends State<ZxProfilePage> {
  late final ZxShellApi _api =
      widget.api ?? ZxShellApi(client: ZxSyncBootstrap.runtime.apiClient);
  late final ZxAuthService _auth = widget.authService ?? ZxSyncBootstrap.auth;

  bool _loading = true;
  String? _error;
  ZxShellProfile? _profile;
  bool _loggingOut = false;
  String? _logoutError;
  bool _logoutConfirmVisible = false;
  bool _businessHoursLoading = true;
  bool _businessHoursKnown = false;
  String _businessHours = '';

  static const Map<String, String> _menuRoutes = <String, String>{
    '企业信息': '/pages-sub/admin/stores/stores',
    '员工管理': '/pages-sub/admin/admin/employees',
    '岗位管理': '/pages-sub/admin/roles/roles',
    '营业时间': '/pages-sub/admin/stores/business-hours',
    '系统设置': '/pages-sub/admin/settings/settings',
    '消息推送': '/pages/notifications/notifications',
    '客服帮助': '/pages/ai-chat/ai-chat?scene=service',
    'AI 设置': '/pages/ai-chat/ai-chat',
    '关于': '/pages-sub/settings/about',
  };

  static const Map<String, List<String>> _menuPermissions =
      <String, List<String>>{
    '员工管理': <String>['system:user:create', 'system:user:edit'],
    '岗位管理': <String>['system:role:create', 'system:role:edit'],
  };

  static const Map<String, List<String>> _shortcutPermissions =
      <String, List<String>>{
    '库存预警': <String>['inventory:adjust'],
    '对账': <String>['report:finance'],
  };

  bool _canEntry(List<String>? codes) {
    if (codes == null || codes.isEmpty) return true;
    final held = _auth.state.user?.permissions;
    if (held == null) return false;
    bool matches(String required) {
      if (held.contains('*')) return true;
      final colon = required.indexOf(':');
      if (colon > 0 && held.contains('${required.substring(0, colon)}:*')) {
        return true;
      }
      final start = required.lastIndexOf(':') + 1;
      if (start > 0 && held.contains('*:${required.substring(start)}')) {
        return true;
      }
      return held.contains(required);
    }

    return codes.every(matches);
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final profile = await _api.fetchProfile();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _profile = profile;
      });
      unawaited(_loadBusinessHours());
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

  Future<void> _loadBusinessHours() async {
    if (!mounted) return;
    setState(() {
      _businessHoursLoading = true;
    });
    try {
      final result = await _api.fetchBusinessHours();
      if (!mounted) return;
      setState(() {
        _businessHoursLoading = false;
        _businessHoursKnown = result.known;
        _businessHours = result.hours;
      });
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        widget.onSessionExpired?.call();
        return;
      }
      setState(() {
        _businessHoursLoading = false;
        _businessHoursKnown = false;
        _businessHours = '';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _businessHoursLoading = false;
        _businessHoursKnown = false;
        _businessHours = '';
      });
    }
  }

  Future<void> _logout() async {
    if (_loggingOut) return;
    setState(() {
      _loggingOut = true;
      _logoutError = null;
    });
    try {
      await _auth.logout();
      if (!mounted) return;
      setState(() => _loggingOut = false);
      widget.onLoggedOut?.call();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loggingOut = false;
        _logoutError = '退出失败，请稍后重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 90),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _pageHeader('我的'),
            if (_loading)
              const _ZxLoadingBlock(label: '正在加载账号信息')
            else if (_error != null) ...[
              _ZxStatePanel(
                icon: Icons.error_outline,
                title: '账号信息加载失败',
                message: _error,
                onRetry: _load,
              ),
              _logoutButton(),
            ] else ...[
              _accountCard(_profile!),
              _shortcuts(),
              _menuSection('门店管理', const [
                '企业信息',
                '员工管理',
                '岗位管理',
                '营业时间',
              ]),
              _menuSection('系统', const [
                '系统设置',
                '消息推送',
                '客服帮助',
                'AI 设置',
                '关于',
              ]),
              _logoutButton(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _logoutButton() {
    return Column(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _loggingOut
              ? null
              : () {
                  if (!_logoutConfirmVisible) {
                    setState(() => _logoutConfirmVisible = true);
                    return;
                  }
                  setState(() => _logoutConfirmVisible = false);
                  unawaited(_logout());
                },
          child: Container(
            margin: const EdgeInsets.fromLTRB(14, 20, 14, 0),
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: ZxColors.surface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: ZxColors.dangerSoft),
            ),
            child: Text(
              _loggingOut ? '正在退出' : (_logoutConfirmVisible ? '确认退出' : '退出登录'),
              style: const TextStyle(fontSize: 17, color: ZxColors.danger),
            ),
          ),
        ),
        if (_logoutConfirmVisible)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Text(
              '将同时清除本机记住的账号密码，下次需重新输入。再点一次确认退出。',
              textAlign: TextAlign.center,
              style: ZxText.caption.copyWith(color: ZxColors.gray500),
            ),
          ),
        if (_logoutError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _logoutError!,
              textAlign: TextAlign.center,
              style: ZxText.caption.copyWith(color: ZxColors.danger),
            ),
          ),
      ],
    );
  }

  Widget _accountCard(ZxShellProfile profile) {
    final name = profile.realName.isEmpty ? '未获取到账号' : profile.realName;
    final storeName = profile.storeName.isEmpty ? '未获取到门店' : profile.storeName;
    final role = profile.role.isEmpty ? '未获取到角色' : profile.role;
    final businessStatus = zxBusinessStatusLabel(
      known: _businessHoursKnown,
      loading: _businessHoursLoading,
      hours: _businessHours,
    );
    final businessOpen = businessStatus == '营业中';
    final avatar =
        profile.realName.isEmpty ? '智' : profile.realName.substring(0, 1);
    return Container(
      margin: const EdgeInsets.all(14),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onNavigate('/pages/profile/edit'),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: ZxColors.surface,
            borderRadius: BorderRadius.circular(24),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x08000000),
                  blurRadius: 12,
                  offset: Offset(0, 3))
            ],
            border: Border.all(color: ZxColors.cardBorder),
          ),
          child: Row(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                      colors: [Color(0xFF60A5FA), Color(0xFF2563EB)]),
                ),
                alignment: Alignment.center,
                child: Text(
                  avatar,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        style: const TextStyle(
                            fontSize: 19, fontWeight: FontWeight.w700)),
                    Text('$storeName · $role',
                        style: const TextStyle(
                            fontSize: 13, color: ZxColors.gray500)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: businessOpen
                      ? const Color(0xFFECFDF5)
                      : const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  businessStatus,
                  style: TextStyle(
                    fontSize: 12,
                    color: businessOpen
                        ? const Color(0xFF059669)
                        : ZxColors.gray500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showMessage(String text) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }

  Widget _shortcuts() {
    final allItems = <(String, IconData)>[
      ('工作记录', Icons.description_outlined),
      ('库存预警', Icons.warning_amber_outlined),
      ('对账', Icons.receipt_long),
      ('打印设置', Icons.print_outlined),
    ];
    final items = allItems
        .where((item) => _canEntry(_shortcutPermissions[item.$1]))
        .toList(growable: false);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: ZxColors.cardBorder),
      ),
      child: Row(
        children: [
          for (final item in items)
            Expanded(
              // 仅接线既有静态入口的 onTap：不改变视觉/布局/文案/顺序/动效。
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: switch (item.$1) {
                  '工作记录' => () => widget.onNavigate('/pages/todos/todos'),
                  '库存预警' => () => widget.onNavigate(
                      '/pages-sub/product/stock-warning/stock-warning'),
                  '对账' => () => widget.onNavigate(
                      '/pages-sub/finance/reconciliation/reconciliation'),
                  '打印设置' => () => widget
                      .onNavigate('/pages-sub/admin/print/print-settings'),
                  _ => null,
                },
                child: Column(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(item.$2, size: 20, color: ZxColors.primary),
                    ),
                    const SizedBox(height: 4),
                    Text(item.$1,
                        style: const TextStyle(
                            fontSize: 12, color: ZxColors.gray600)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _menuSection(String title, List<String> items) {
    final visibleItems = items
        .where((item) => _canEntry(_menuPermissions[item]))
        .toList(growable: false);
    if (visibleItems.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 18, 14, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 6),
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: ZxColors.gray500,
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: ZxColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: ZxColors.cardBorder),
            ),
            child: Column(
              children: [
                for (var i = 0; i < visibleItems.length; i++)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      final route = _menuRoutes[visibleItems[i]];
                      if (route != null) {
                        widget.onNavigate(route);
                      } else {
                        _showMessage('该功能暂不可用');
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        border: i == visibleItems.length - 1
                            ? null
                            : const Border(
                                bottom: BorderSide(color: ZxColors.gray100)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              visibleItems[i],
                              style: const TextStyle(
                                  fontSize: 15, color: ZxColors.textPrimary),
                            ),
                          ),
                          const Icon(Icons.chevron_right,
                              size: 16, color: ZxColors.gray300),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Widget _pageHeader(String title, {Widget? right}) {
  return Container(
    height: 44,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    alignment: Alignment.center,
    decoration: const BoxDecoration(
      color: ZxColors.surface,
      border: Border(bottom: BorderSide(color: ZxColors.gray100, width: 1)),
    ),
    child: Stack(
      alignment: Alignment.center,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: ZxColors.textPrimary,
          ),
        ),
        if (right != null)
          Align(alignment: Alignment.centerRight, child: right),
      ],
    ),
  );
}

Widget _sectionCard({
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
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: ZxColors.surface,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: const Color(0x090F172A), width: 0.52),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0D0F172A),
              blurRadius: 10.4,
              offset: Offset(0, 3.12),
            ),
            BoxShadow(
              color: Color(0x060F172A),
              blurRadius: 2.08,
              offset: Offset(0, 0.52),
            ),
          ],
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
    final delay = delayIndex * ZxMotion.stagger;
    _ctrl = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: delay + ZxMotion.enter),
    )..forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = _ctrl.duration?.inMilliseconds ?? ZxMotion.enter;
    final delayIndex = widget.index < 0
        ? 0
        : widget.index > 8
            ? 8
            : widget.index;
    final delay = delayIndex * ZxMotion.stagger;
    final start = total <= 0 ? 0.0 : delay / total;
    final curved = CurvedAnimation(
      parent: _ctrl,
      curve: Interval(start, 1, curve: ZxMotion.easeEnter),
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
        duration: const Duration(milliseconds: ZxMotion.micro),
        curve: ZxMotion.easeOut,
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
    duration: const Duration(milliseconds: 800),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut);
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
    duration: const Duration(milliseconds: 800),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut);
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

class _ZxLoadingBlock extends StatelessWidget {
  final String label;

  const _ZxLoadingBlock({required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
      child: Column(
        children: [
          const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
          const SizedBox(height: 12),
          Text(label, style: ZxText.caption.copyWith(color: ZxColors.gray500)),
        ],
      ),
    );
  }
}

class _ZxStatePanel extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final VoidCallback? onRetry;

  const _ZxStatePanel({
    required this.icon,
    required this.title,
    this.message,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
      child: Column(
        children: [
          Icon(icon, size: 40, color: ZxColors.gray300),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: ZxColors.textPrimary,
            ),
          ),
          if (message != null && message!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: ZxText.caption.copyWith(color: ZxColors.gray500),
            ),
          ],
          if (onRetry != null) ...[
            const SizedBox(height: 14),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onRetry,
              child: Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 22),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: ZxColors.primary,
                  borderRadius: BorderRadius.circular(19),
                ),
                child: const Text(
                  '重试',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
