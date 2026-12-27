/// 高频应用外壳（对齐 H5 `app-tab-bar.vue` 胶囊底栏 + 五个 Tab）
/// 经营 / 商品 / AI / 功能 / 我的：AI 为中央凸起紫色圆钮。
/// 各页内容按 H5 真源页面级结构还原；交互为原生页面导航。

import 'dart:async';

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

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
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
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 90),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _pageHeader('首页'),
            _searchBar(
              '搜索商品/订单/客户',
              onTap: () => widget.onNavigate('/pages/products/products'),
              onScan: _scanProduct,
              onNotifications: () =>
                  widget.onNavigate('/pages/notifications/notifications'),
            ),
            if (_loading)
              const _ZxLoadingBlock(label: '正在加载首页数据')
            else if (_error != null)
              _ZxStatePanel(
                icon: Icons.error_outline,
                title: '首页数据加载失败',
                message: _error,
                onRetry: _load,
              )
            else
              ..._content(),
          ],
        ),
      ),
    );
  }

  List<Widget> _content() {
    final d = _dashboard!;
    final todoCount = _todos.length;
    final avg = _trend.isEmpty
        ? 0.0
        : _trend.fold<double>(0, (sum, p) => sum + p.amount) / _trend.length;
    return <Widget>[
      _dataCard(d),
      _sectionCard(
        title: '订单进度',
        right: '查看全部 ›',
        onRightTap: () => widget.onNavigate('/pages/orders/orders'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _progressTiles(d),
            const SizedBox(height: 10),
            _recentOrderCards(),
          ],
        ),
      ),
      _sectionCard(
        title: '今日待办',
        right: '$todoCount项需处理',
        child: _todos.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  '暂无待办',
                  style: ZxText.caption.copyWith(color: ZxColors.gray400),
                ),
              )
            : Column(children: [for (final t in _todos) _todoRow(t)]),
      ),
      _sectionCard(
        title: '7日趋势',
        right: '日均 ${_formatMoney(avg, decimals: 0)}',
        child: _trend.isEmpty
            ? SizedBox(
                height: 150,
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
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F5FF),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: ZxColors.primary250),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _metric(
                  '今日营业额',
                  _formatMoney(d.todaySales),
                  '▲ 实时',
                  ZxColors.success,
                ),
              ),
              Expanded(
                child: _metric(
                  '今日订单',
                  '${d.todayOrders}',
                  '▲ ${d.todayOrders}单',
                  ZxColors.success,
                ),
              ),
            ],
          ),
          const Divider(height: 24, color: ZxColors.primarySoft),
          Row(
            children: [
              Expanded(
                child: _smallMetric(
                  '本月营业额',
                  _formatMoney(d.monthSales, decimals: 0),
                ),
              ),
              Expanded(child: _smallMetric('本月订单', '${d.monthOrders}')),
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
    );
  }

  Widget _metric(String label, String value, String trend, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: ZxText.caption.copyWith(color: ZxColors.gray500)),
        const SizedBox(height: 4),
        SizedBox(
          height: 34,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                fontFamily: 'monospace',
                color: ZxColors.primary,
              ),
            ),
          ),
        ),
        Text(trend, style: TextStyle(fontSize: 13, color: color)),
      ],
    );
  }

  Widget _smallMetric(String label, String value) {
    return Column(
      children: [
        Text(label, style: ZxText.caption.copyWith(color: ZxColors.gray500)),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: ZxColors.primary,
          ),
        ),
      ],
    );
  }

  Widget _progressTiles(ZxShellDashboard d) {
    final tiles = <(String, String, Color)>[
      ('待配送', '${d.pendingDelivery}', ZxColors.warning),
      ('待取货', '${d.pendingPickup}', ZxColors.primary),
      ('待收款', '${d.pendingPayment}', ZxColors.gray600),
      ('已完成', '${d.completedToday}', ZxColors.success),
    ];
    return Row(
      children: [
        for (final t in tiles)
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onNavigate('/pages/orders/orders'),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                margin: const EdgeInsets.only(right: 4),
                decoration: BoxDecoration(
                  color: ZxColors.gray50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: ZxColors.gray100),
                ),
                child: Column(
                  children: [
                    Text(
                      t.$2,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        fontFamily: 'monospace',
                        color: t.$3,
                      ),
                    ),
                    Text(t.$1,
                        style:
                            ZxText.caption.copyWith(color: ZxColors.gray500)),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _recentOrderCards() {
    if (_recentOrders.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          children: [
            Text('暂无未完成订单',
                style: ZxText.caption.copyWith(color: ZxColors.gray400)),
            const SizedBox(height: 6),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onNavigate('/pages/orders/orders'),
              child: Text(
                '去单据管理 ›',
                style: ZxText.caption.copyWith(
                    color: ZxColors.primary, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
    }
    return Column(
      children: [
        for (final order in _recentOrders)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onNavigate(order.actionPath),
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(11, 10, 10, 10),
              decoration: BoxDecoration(
                color: ZxColors.gray50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: ZxColors.gray100),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    order.customerName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: ZxColors.textPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: ZxColors.primarySoft,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    order.channel,
                                    style: const TextStyle(
                                        fontSize: 10, color: ZxColors.primary),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${order.orderNo} · ${_shortOrderTime(order.createdAt)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 11, color: ZxColors.gray500),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            _formatMoney(order.amount),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: ZxColors.textPrimary,
                            ),
                          ),
                          Text(
                            '货 ${order.goodsText}',
                            style: const TextStyle(
                                fontSize: 11, color: ZxColors.gray500),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(
                        _homeOrderStatus(order),
                        style: const TextStyle(
                            fontSize: 12, color: ZxColors.gray600),
                      ),
                      const Spacer(),
                      const Text(
                        '去处理 ›',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: ZxColors.primary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  String _homeOrderStatus(ZxHomeOrder order) {
    if (order.isSaleBill) return '待收款';
    final s = order.status.toUpperCase();
    if (s == 'PENDING_PAYMENT') return '待付款';
    if (s == 'PENDING') return '待处理';
    if (s == 'ACCEPTED') return '待配送';
    if (s == 'DELIVERING') return '配送中';
    return order.status.isEmpty ? '进行中' : order.status;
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

  Widget _todoRow(ZxShellTodo todo) {
    final color = switch (todo.priority) {
      'urgent' => ZxColors.danger,
      'warning' => ZxColors.warning,
      'finance' => ZxColors.primary,
      _ => ZxColors.primary,
    };
    final desc = todo.subtitle.isNotEmpty ? todo.subtitle : '${todo.count} 项';
    final path = switch (todo.type) {
      'stock_warning' ||
      'inventory' =>
        '/pages-sub/product/stock-warning/stock-warning',
      'finance' ||
      'receivable' =>
        '/pages-sub/finance/reconciliation/reconciliation',
      'order' || 'order_pending' => '/pages/orders/orders',
      _ => '/pages/todos/todos',
    };
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => widget.onNavigate(path),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Container(
                width: 6,
                height: 6,
                decoration:
                    BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(todo.title,
                      style: const TextStyle(
                          fontSize: 13, color: ZxColors.textPrimary)),
                  Text(desc,
                      style: ZxText.caption.copyWith(color: ZxColors.gray400)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 16, color: ZxColors.gray300),
          ],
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
          height: 150,
          child: _TrendChart(
            points: points.map((p) => p.amount).toList(growable: false),
            average: avg,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            for (final p in points)
              Expanded(
                child: Text(
                  _formatTrendDate(p.date),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: const TextStyle(
                    fontSize: 11,
                    color: ZxColors.gray500,
                  ),
                ),
              ),
          ],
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
  return GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Container(
      margin: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: ZxColors.gray100),
        boxShadow: const [
          BoxShadow(
              color: Color(0x08000000), blurRadius: 8, offset: Offset(0, 2))
        ],
      ),
      child: Row(
        children: [
          const Icon(Icons.search, size: 18, color: ZxColors.gray400),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              hint,
              style: ZxText.body.copyWith(color: ZxColors.gray400),
            ),
          ),
          if (onScan != null)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onScan,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: ZxScanIcon(size: 18),
              ),
            ),
          if (onNotifications != null)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onNotifications,
              child: const Padding(
                padding: EdgeInsets.only(left: 4),
                child: Icon(Icons.notifications_none,
                    size: 20, color: ZxColors.gray600),
              ),
            ),
        ],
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
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (_, __) => CustomPaint(
        painter: _TrendPainter(
          widget.points,
          average: widget.average,
          pulse: Curves.easeInOut.transform(_pulse.value),
        ),
        child: const SizedBox.expand(),
      ),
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
      ..color = const Color(0x14000000)
      ..strokeWidth = 1;
    for (var g = 0; g < 3; g++) {
      final y = _top + plotHeight * g / 2;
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
        stops: <double>[0, 0.55, 1],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(areaPath, areaPaint);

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
    final pulseRadius = 7.0 + 6.0 * pulse;
    canvas.drawCircle(
      last,
      pulseRadius,
      Paint()
        ..color = ZxColors.primary.withValues(alpha: 0.06 * (1 - pulse * 0.7)),
    );
    canvas.drawCircle(last, 3, Paint()..color = Colors.white);
    canvas.drawCircle(
      last,
      3,
      Paint()
        ..color = ZxColors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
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
    return '¥${text}万';
  }
  final text = value
      .toStringAsFixed(value >= 100 ? 0 : 2)
      .replaceFirst(RegExp(r'\.00$'), '');
  return '¥$text';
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
  required String title,
  required String right,
  required Widget child,
  VoidCallback? onRightTap,
}) {
  return Container(
    margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: ZxColors.surface,
      borderRadius: BorderRadius.circular(15),
      border: Border.all(color: ZxColors.cardBorder),
      boxShadow: const [
        BoxShadow(
            color: Color(0x0A000000), blurRadius: 10, offset: Offset(0, 3)),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 4,
              height: 16,
              decoration: BoxDecoration(
                color: ZxColors.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 7),
            Text(
              title,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: ZxColors.textPrimary,
              ),
            ),
            const Spacer(),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onRightTap,
              child: Text(right,
                  style: ZxText.caption.copyWith(color: ZxColors.gray400)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );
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
