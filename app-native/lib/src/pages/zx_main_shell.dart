/// 高频应用外壳（对齐 H5 `app-tab-bar.vue` 胶囊底栏 + 五个 Tab）
/// 经营 / 商品 / AI / 功能 / 我的：AI 为中央凸起紫色圆钮。
/// 各页内容按 H5 真源页面级结构还原；交互为原生页面导航。

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../form/form_controller.dart';
import '../render/zx_doc_page.dart';
import '../render/zx_form_entry.dart';
import '../render/zx_form_field.dart';
import '../render/zx_product_detail_page.dart';
import '../render/zx_theme.dart';

enum ZxTab { home, products, ai, functions, profile }

class ZxMainShell extends StatefulWidget {
  final ZxTab initialTab;

  const ZxMainShell({Key? key, this.initialTab = ZxTab.home}) : super(key: key);

  @override
  State<ZxMainShell> createState() => _ZxMainShellState();
}

class _ZxMainShellState extends State<ZxMainShell> {
  late ZxTab _tab;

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
          ZxHomePage(onNavigate: _open),
          ZxProductsPage(onNavigate: _open),
          ZxAiPage(onNavigate: _open),
          const ZxFormEntryPage(),
          ZxProfilePage(onNavigate: _open),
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
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const ZxProductDetailPage(productId: '20001'),
        ),
      );
      return;
    }
    if (path.contains('products')) {
      setState(() => _tab = ZxTab.products);
    }
  }
}

class ZxHomePage extends StatelessWidget {
  final void Function(String path) onNavigate;

  const ZxHomePage({Key? key, required this.onNavigate}) : super(key: key);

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
            _dataCard(),
            _sectionCard(
              title: '订单进度',
              right: '查看全部 ›',
              child: _progressTiles(),
            ),
            _sectionCard(
              title: '今日待办',
              right: '2项需处理',
              child: Column(
                children: [
                  _todoRow('库存预警', '3 个商品低于预警阈值', ZxColors.warning),
                  _todoRow('待收款订单', '2 张单据等待收款', ZxColors.primary),
                ],
              ),
            ),
            _sectionCard(
              title: '7日趋势',
              right: '日均 ¥1,280',
              child: _trendChart(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dataCard() {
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
                child: _metric('今日营业额', '¥8,640.00', '▲ 实时', ZxColors.success),
              ),
              Expanded(
                child: _metric('今日订单', '28', '▲ 28单', ZxColors.success),
              ),
            ],
          ),
          const Divider(height: 24, color: ZxColors.primarySoft),
          Row(
            children: [
              Expanded(child: _smallMetric('本月营业额', '¥186,420')),
              Expanded(child: _smallMetric('本月订单', '642')),
              Expanded(child: _smallMetric('本月毛利', '¥32,180')),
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
    return Expanded(
      child: Column(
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
      ),
    );
  }

  Widget _progressTiles() {
    final tiles = [
      ('待配送', '3', ZxColors.warning),
      ('待取货', '5', ZxColors.primary),
      ('待收款', '2', ZxColors.gray600),
      ('已完成', '18', ZxColors.success),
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
                  Text(t.$1,
                      style: ZxText.caption.copyWith(color: ZxColors.gray500)),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _todoRow(String title, String desc, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 13, color: ZxColors.textPrimary)),
                Text(desc,
                    style: ZxText.caption.copyWith(color: ZxColors.gray400)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _trendChart() {
    return SizedBox(
      height: 150,
      child:
          CustomPaint(painter: _TrendPainter(), child: const SizedBox.expand()),
    );
  }
}

class _TrendPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = ZxColors.gray100
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final points = <Offset>[
      for (var i = 0; i < 7; i++)
        Offset(size.width * i / 6,
            size.height * (0.7 - 0.45 * ((i * 37 % 7) / 6))),
    ];
    final fill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          ZxColors.primary.withValues(alpha: 0.24),
          ZxColors.primary.withValues(alpha: 0)
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    final path = Path()..moveTo(points.first.dx, size.height);
    for (final p in points) {
      path.lineTo(p.dx, p.dy);
    }
    path
      ..lineTo(points.last.dx, size.height)
      ..close();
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
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class ZxProductsPage extends StatefulWidget {
  final void Function(String path) onNavigate;
  final bool selectionMode;
  final VoidCallback? onBack;
  final void Function(List<ZxProduct> products, List<int> qtys)? onConfirm;

  const ZxProductsPage({
    Key? key,
    required this.onNavigate,
    this.selectionMode = false,
    this.onBack,
    this.onConfirm,
  }) : super(key: key);

  @override
  State<ZxProductsPage> createState() => _ZxProductsPageState();
}

class _ZxProductsPageState extends State<ZxProductsPage> {
  final Map<int, int> _picked = <int, int>{};
  bool _pickedPanelVisible = false;
  int? _successId;
  int _successCount = 0;
  Timer? _successTimer;

  @override
  void dispose() {
    _successTimer?.cancel();
    super.dispose();
  }

  void _markSelectSuccess(int skuId, int count) {
    _successTimer?.cancel();
    setState(() {
      _successId = skuId;
      _successCount = count > 0 ? count : 1;
    });
    _successTimer = Timer(const Duration(milliseconds: 2000), () {
      if (mounted) setState(() => _successId = null);
    });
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
    });
    if (widget.selectionMode && delta > 0) {
      _markSelectSuccess(product.skuId, next);
    }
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
            BoxShadow(
                color: Color(0x08000000), blurRadius: 4, offset: Offset(0, 1)),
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
            padding: EdgeInsets.only(
              right: 12,
              bottom: widget.selectionMode ? 95 : 74,
            ),
            itemCount: zxDemoProducts.length,
            itemBuilder: (_, i) {
              final p = zxDemoProducts[i];
              return _ProductCard(
                product: p,
                selectionMode: widget.selectionMode,
                success: widget.selectionMode && _successId == p.skuId,
                successCount: _successCount,
                onTap: () {
                  if (widget.selectionMode) {
                    _changePick(p, 1);
                  } else {
                    widget.onNavigate(
                        '/pages/products/product-detail?id=${p.spuId}');
                  }
                },
              );
            },
          ),
        ),
      ],
    );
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
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: success ? const Color(0xFFEDF7F0) : ZxColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: success ? const Color(0x443A9D5C) : ZxColors.cardBorder,
          ),
          boxShadow: const [
            BoxShadow(
                color: Color(0x0A000000), blurRadius: 8, offset: Offset(0, 2)),
          ],
        ),
        child: Stack(
          children: [
            Row(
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
                              color:
                                  qty <= 0 ? ZxColors.danger : ZxColors.gray400,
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
            if (success)
              Positioned.fill(
                child: IgnorePointer(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: LayoutBuilder(
                      builder: (ctx, box) {
                        final w = box.maxWidth;
                        return TweenAnimationBuilder<double>(
                          key: ValueKey('sweep-${p.skuId}-$successCount'),
                          tween: Tween<double>(begin: 0, end: 1),
                          duration: const Duration(milliseconds: 700),
                          curve: const Cubic(0.22, 0.61, 0.36, 1.0),
                          builder: (_, t, __) {
                            final opacity = t < 0.28
                                ? (t / 0.28) * 0.9
                                : ((1 - (t - 0.28) / 0.72).clamp(0.0, 1.0)) *
                                    0.9;
                            return Transform.translate(
                              offset: Offset(-w * 1.4 + w * 3.8 * t, 0),
                              child: Transform(
                                alignment: Alignment.center,
                                transform: Matrix4.skewX(-0.24),
                                child: Opacity(
                                  opacity: opacity,
                                  child: Container(
                                    width: w * 0.38,
                                    height: box.maxHeight * 1.4,
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [
                                          Colors.transparent,
                                          Color(0xD9FFFFFF),
                                          Colors.transparent,
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ),
              ),
            if (success)
              Positioned(
                right: 6,
                top: 5,
                child: IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey('tip-${p.skuId}-$successCount'),
                    tween: Tween<double>(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutBack,
                    builder: (_, t, child) {
                      return Opacity(
                        opacity: t.clamp(0.0, 1.0).toDouble(),
                        child: Transform.scale(
                          scale: 0.6 + 0.4 * t,
                          child: child,
                        ),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF3A9D5C),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '+$successCount',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                          height: 1,
                        ),
                      ),
                    ),
                  ),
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
                                    onTap: () {
                                      setState(() => _messages.add(t));
                                    },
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
                for (final m in _messages)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 260),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 9),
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
                              style: const TextStyle(
                                  fontSize: 15,
                                  color: Colors.white,
                                  height: 1.6),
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
                    onSubmitted: (_) => _send(),
                  ),
                ),
                GestureDetector(
                  onTap: _send,
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: const BoxDecoration(
                        color: ZxColors.primary, shape: BoxShape.circle),
                    child:
                        const Icon(Icons.send, size: 15, color: Colors.white),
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

class ZxProfilePage extends StatelessWidget {
  final void Function(String path) onNavigate;

  const ZxProfilePage({Key? key, required this.onNavigate}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 90),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _pageHeader('我的'),
            _accountCard(),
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
            Container(
              margin: const EdgeInsets.fromLTRB(14, 20, 14, 0),
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ZxColors.surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: ZxColors.dangerSoft),
              ),
              child: const Text(
                '退出登录',
                style: TextStyle(fontSize: 17, color: ZxColors.danger),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _accountCard() {
    return Container(
      margin: const EdgeInsets.all(14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
              color: Color(0x08000000), blurRadius: 12, offset: Offset(0, 3))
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
            child: const Text(
              '智',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('智享商户',
                    style:
                        TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                Text('默认门店 · 管理员',
                    style: TextStyle(fontSize: 13, color: ZxColors.gray500)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: const BoxDecoration(
              color: Color(0xFFECFDF5),
              borderRadius: BorderRadius.all(Radius.circular(999)),
            ),
            child: const Text('营业中',
                style: TextStyle(fontSize: 12, color: Color(0xFF059669))),
          ),
        ],
      ),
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
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 12),
                    decoration: BoxDecoration(
                      border: i == items.length - 1
                          ? null
                          : const Border(
                              bottom: BorderSide(color: ZxColors.gray100)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            items[i],
                            style: const TextStyle(
                                fontSize: 15, color: ZxColors.textPrimary),
                          ),
                        ),
                        const Icon(Icons.chevron_right,
                            size: 16, color: ZxColors.gray300),
                      ],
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

Widget _searchBar(String hint) {
  return Container(
    margin: const EdgeInsets.fromLTRB(14, 10, 14, 6),
    height: 40,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: ZxColors.surface,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: ZxColors.gray100),
      boxShadow: const [
        BoxShadow(color: Color(0x08000000), blurRadius: 8, offset: Offset(0, 2))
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
      ],
    ),
  );
}

Widget _sectionCard({
  required String title,
  required String right,
  required Widget child,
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
            Text(right,
                style: ZxText.caption.copyWith(color: ZxColors.gray400)),
          ],
        ),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );
}
