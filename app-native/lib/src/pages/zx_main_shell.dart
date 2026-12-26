/// 高频应用外壳（对齐 H5 `app-tab-bar.vue` 胶囊底栏 + 五个 Tab）
/// 经营 / 商品 / AI / 功能 / 我的：AI 为中央凸起紫色圆钮。
/// 各页内容按 H5 真源页面级结构还原；交互为原生页面导航。

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/zx_auth_service.dart';
import '../api/zx_api_client.dart';
import '../api/zx_master_api.dart';
import '../api/zx_shell_api.dart';
import '../foundation/platform_ports.dart';
import '../form/form_controller.dart';
import '../hybrid/platform_capabilities.dart';
import '../render/zx_doc_page.dart';
import '../render/zx_form_entry.dart';
import '../render/zx_form_field.dart';
import '../render/zx_product_detail_page.dart';
import '../render/zx_theme.dart';
import '../splash/login_page.dart';
import '../sync/sync_service.dart';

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
          ZxAiPage(onNavigate: _open),
          ZxFormEntryPage(onSessionExpired: _handleSessionExpired),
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
          BoxShadow(color: Color(0x24000000), blurRadius: 16, offset: Offset(0, 6)),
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
                      BoxShadow(color: Color(0x407C3AED), blurRadius: 14, offset: Offset(0, 4)),
                    ],
                  ),
                  child: const Icon(Icons.auto_awesome, size: 22, color: Colors.white),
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
    final docKeys = {
      '/pages/sales/sales-create': 'sale_order',
      '/pages/sales/purchase-create': 'pur_order',
      '/pages/sales/settlement': 'sale_receipt',
      '/pages/sales/returns': 'sale_return',
    };
    final docKey = docKeys[path];
    if (docKey != null) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => ZxDocPage(docKey: docKey)),
      );
      return;
    }
    if (path.contains('product-detail')) {
      final uri = Uri.tryParse(path);
      final id = uri?.queryParameters['id'] ?? '';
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
    if (path.contains('products')) {
      setState(() => _tab = ZxTab.products);
    }
  }

  /// 退出成功后回到登录页；重新登录后进入新的主壳。
  void _openLoginAfterLogout() {
    final navigator = Navigator.of(context);
    navigator.pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (loginContext) => LoginPage(
          onLoginSuccess: () {
            ZxSyncBootstrap.defaultLifecycle
                .emit(AppLifecycleSignal.resumed);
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
      ]);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _dashboard = results[0] as ZxShellDashboard;
        _todos = results[1] as List<ZxShellTodo>;
        _trend = results[2] as List<ZxShellTrendPoint>;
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
            _searchBar('搜索商品/订单/客户'),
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
        onRightTap: () =>
            Navigator.of(context).pushNamed('/pages/orders/orders'),
        child: _progressTiles(d),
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
                  Text(t.$1, style: ZxText.caption.copyWith(color: ZxColors.gray500)),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _todoRow(ZxShellTodo todo) {
    final color = switch (todo.priority) {
      'urgent' => ZxColors.danger,
      'warning' => ZxColors.warning,
      'finance' => ZxColors.primary,
      _ => ZxColors.primary,
    };
    final desc = todo.subtitle.isNotEmpty ? todo.subtitle : '${todo.count} 项';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(todo.title, style: const TextStyle(fontSize: 13, color: ZxColors.textPrimary)),
                Text(desc, style: ZxText.caption.copyWith(color: ZxColors.gray400)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _trendChart(List<ZxShellTrendPoint> points) {
    return SizedBox(
      height: 150,
      child: CustomPaint(
        painter: _TrendPainter(points.map((p) => p.amount).toList()),
        child: const SizedBox.expand(),
      ),
    );
  }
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

class _TrendPainter extends CustomPainter {
  _TrendPainter(List<double> values) : values = List<double>.unmodifiable(values);

  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()..color = ZxColors.gray100..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    if (values.isEmpty) return;
    final maxValue = values.fold<double>(0, (m, v) => v > m ? v : m);
    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1
          ? size.width / 2
          : size.width * i / (values.length - 1);
      final ratio = maxValue <= 0 ? 0.0 : (values[i] / maxValue).clamp(0.0, 1.0);
      final y = size.height * (0.82 - 0.62 * ratio);
      points.add(Offset(x, y));
    }
    final fill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [ZxColors.primary.withValues(alpha: 0.24), ZxColors.primary.withValues(alpha: 0)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    final path = Path()..moveTo(points.first.dx, size.height);
    for (final p in points) {
      path.lineTo(p.dx, p.dy);
    }
    path..lineTo(points.last.dx, size.height)..close();
    canvas.drawPath(path, fill);
    final line = Paint()
      ..color = ZxColors.primary
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    final linePath = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      linePath.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(linePath, line);
    for (final p in points) {
      canvas.drawCircle(p, 2, Paint()..color = ZxColors.primary);
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) =>
      oldDelegate.values.toString() != values.toString();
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
  final TextEditingController _barcodeCtrl = TextEditingController();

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
    _barcodeCtrl.dispose();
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
    _barcodeCtrl.clear();
    final submitted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('条码查询'),
        content: TextField(
          controller: _barcodeCtrl,
          autofocus: true,
          keyboardType: TextInputType.text,
          decoration: const InputDecoration(hintText: '请输入商品条码'),
          onSubmitted: (_) => Navigator.of(ctx).pop(true),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('查询'),
          ),
        ],
      ),
    );
    final code = _barcodeCtrl.text.trim();
    if (submitted != true || code.isEmpty || !mounted) return;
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
        _products = product == null ? const <ZxProduct>[] : <ZxProduct>[product];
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

  int get _pickedQty =>
      _picked.values.fold<int>(0, (sum, qty) => sum + qty);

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
              BoxShadow(color: Color(0x08000000), blurRadius: 4, offset: Offset(0, 1)),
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
            BoxShadow(color: Color(0x08000000), blurRadius: 4, offset: Offset(0, 1)),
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
                style: const TextStyle(fontSize: 15, color: ZxColors.textPrimary),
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
          _actionChip('建议核价'),
          const SizedBox(width: 8),
          _actionChip('批量调价'),
          const SizedBox(width: 8),
          _actionChip('价格异常', danger: true),
        ],
      ),
    );
  }

  Widget _actionChip(String label, {bool danger = false}) {
    return Expanded(
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: danger ? const Color(0xFFFBF0F0) : ZxColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: ZxColors.cardBorder),
          boxShadow: const [
            BoxShadow(color: Color(0x08000000), blurRadius: 4, offset: Offset(0, 1)),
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
          onTap: () => widget.onNavigate('/pages/products/product-detail?id=${p.spuId}'),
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
                  BoxShadow(color: Color(0x0F000000), blurRadius: 12, offset: Offset(0, 4)),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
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
            BoxShadow(color: Color(0x0A000000), blurRadius: 8, offset: Offset(0, 2)),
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

  const ZxAiPage({Key? key, required this.onNavigate}) : super(key: key);

  @override
  State<ZxAiPage> createState() => _ZxAiPageState();
}

class _ZxAiPageState extends State<ZxAiPage> {
  final TextEditingController _ctrl = TextEditingController();
  final List<String> _messages = [];

  static const List<String> _tips = [
    '今日经营分析',
    '库存异常诊断',
    '利润优化建议',
    '快速开单',
  ];

  @override
  void dispose() {
    _ctrl.dispose();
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
                  decoration: const BoxDecoration(color: Color(0x0F000000), shape: BoxShape.circle),
                  child: const Icon(Icons.close, size: 16, color: ZxColors.gray600),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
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
                              style: TextStyle(fontSize: 15, color: ZxColors.gray700, height: 1.7),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final t in _tips)
                                  GestureDetector(
                                    onTap: () {
                                      setState(() => _messages.add(t));
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(color: ZxColors.gray200),
                                      ),
                                      child: Text(
                                        t,
                                        style: const TextStyle(fontSize: 13, color: ZxColors.primary),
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
                for (final m in _messages)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 260),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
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
                              m,
                              style: const TextStyle(fontSize: 15, color: Colors.white, height: 1.6),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Container(
            margin: EdgeInsets.fromLTRB(8, 0, 8, 8 + bottom),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(20),
              boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, 4))],
            ),
            child: Row(
              children: [
                const Icon(Icons.add_circle_outline, size: 22, color: ZxColors.gray500),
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
                      hintStyle: TextStyle(fontSize: 15, color: ZxColors.gray300),
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                GestureDetector(
                  onTap: _send,
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: const BoxDecoration(color: ZxColors.primary, shape: BoxShape.circle),
                    child: const Icon(Icons.send, size: 15, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _send() {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _messages.add(text);
      _ctrl.clear();
    });
  }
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
          onTap: _loggingOut ? null : _logout,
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
              _loggingOut ? '正在退出' : '退出登录',
              style: const TextStyle(fontSize: 17, color: ZxColors.danger),
            ),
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
    final avatar = profile.realName.isEmpty ? '智' : profile.realName.substring(0, 1);
    return Container(
      margin: const EdgeInsets.all(14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [BoxShadow(color: Color(0x08000000), blurRadius: 12, offset: Offset(0, 3))],
        border: Border.all(color: ZxColors.cardBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: [Color(0xFF60A5FA), Color(0xFF2563EB)]),
            ),
            alignment: Alignment.center,
            child: Text(
              avatar,
              style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                Text('$storeName · $role', style: const TextStyle(fontSize: 13, color: ZxColors.gray500)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: const BoxDecoration(
              color: Color(0xFFECFDF5),
              borderRadius: BorderRadius.all(Radius.circular(999)),
            ),
            child: const Text('营业中', style: TextStyle(fontSize: 12, color: Color(0xFF059669))),
          ),
        ],
      ),
    );
  }

  Future<void> _invokeCapability(
      String capability, Map<String, dynamic> args) async {
    final result = await zxPlatformCapabilities.invoke(capability, args);
    if (!mounted) return;
    if (result['available'] == true) {
      if (capability == 'push.register') _showMessage('消息通知已开启');
      return;
    }
    final message = (result['message']?.toString() ?? '').trim();
    _showMessage(message.isNotEmpty ? message : '能力调用失败');
  }

  void _showMessage(String text) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }

  Widget _shortcuts() {
    final items = [
      ('工作记录', Icons.description_outlined),
      ('库存预警', Icons.warning_amber_outlined),
      ('对账', Icons.receipt_long),
      ('打印设置', Icons.print_outlined),
    ];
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
                  '工作记录' => () =>
                      Navigator.of(context).pushNamed('/pages/orders/orders'),
                  '库存预警' => () => Navigator.of(context)
                      .pushNamed('/hybrid/page?key=stock-warning'),
                  '对账' => () => Navigator.of(context)
                      .pushNamed('/hybrid/page?key=reconciliation'),
                  '打印设置' => () => unawaited(_invokeCapability(
                        'printer.print',
                        const <String, dynamic>{
                          'docNo': '打印设置',
                          'title': '打印设置',
                          'settingsOnly': true,
                        },
                      )),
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
                    Text(item.$1, style: const TextStyle(fontSize: 12, color: ZxColors.gray600)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _menuSection(String title, List<String> items) {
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
                for (var i = 0; i < items.length; i++)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: items[i] == '消息推送'
                        ? () => unawaited(_invokeCapability(
                              'push.register',
                              const <String, dynamic>{},
                            ))
                        : null,
                    child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    decoration: BoxDecoration(
                      border: i == items.length - 1
                          ? null
                          : const Border(bottom: BorderSide(color: ZxColors.gray100)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            items[i],
                            style: const TextStyle(fontSize: 15, color: ZxColors.textPrimary),
                          ),
                        ),
                        const Icon(Icons.chevron_right, size: 16, color: ZxColors.gray300),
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
        if (right != null) Align(alignment: Alignment.centerRight, child: right),
      ],
    ),
  );
}

Widget _searchBar(String hint) {
  return Container(
    margin: const EdgeInsets.fromLTRB(14, 10, 14, 6),
    height: 40,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: ZxColors.surface,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: ZxColors.gray100),
      boxShadow: const [BoxShadow(color: Color(0x08000000), blurRadius: 8, offset: Offset(0, 2))],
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
        BoxShadow(color: Color(0x0A000000), blurRadius: 10, offset: Offset(0, 3)),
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
