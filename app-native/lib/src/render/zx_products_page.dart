import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../api/zx_api_client.dart';
import '../api/zx_auth_service.dart';
import '../api/zx_shell_api.dart';
import '../form/form_controller.dart';
import '../sync/sync_service.dart';
import 'zx_camera_scan.dart';
import 'zx_form_field.dart';
import 'zx_form_primitives.dart';
import 'zx_theme.dart';

/// 商品主页面：对齐 H5 1.0.6 `pages/products/products.vue` 与
/// `ZxProductArchiveCard.vue` 的结构、尺寸、状态与交互。
///
/// App 端不展示在线/离线/本地/云端/同步状态；列表始终使用后端真实返回。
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
  late final ZxShellApi _api =
      widget.api ?? ZxShellApi(client: ZxSyncBootstrap.runtime.apiClient);
  late final ZxAuthService _auth = widget.authService ?? ZxSyncBootstrap.auth;

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _listCtrl = ScrollController();
  final Map<int, int> _picked = <int, int>{};
  final Set<int> _expandedCategories = <int>{};

  bool _pickedPanelVisible = false;
  int? _successId;
  int _successCount = 0;
  Timer? _successTimer;
  Timer? _loadingDelayTimer;

  bool _loading = true;
  bool _loadingVisible = false;
  bool _loadingMore = false;
  bool _loadingCategories = false;
  bool _hasMore = false;
  bool _autoLoadArmed = true;
  String? _error;
  List<ZxProduct> _products = const <ZxProduct>[];
  List<ZxShellCategory> _categories = const <ZxShellCategory>[];
  int _page = 1;
  int _pageSize = 20;
  int _loadSeq = 0;
  String _keyword = '';
  int? _categoryId;

  @override
  void initState() {
    super.initState();
    _pageSize = widget.pageSize;
    if (!widget.selectionMode) {
      unawaited(_reload());
      unawaited(_loadCategories());
    }
  }

  @override
  void dispose() {
    _successTimer?.cancel();
    _loadingDelayTimer?.cancel();
    _searchCtrl.dispose();
    _listCtrl.dispose();
    super.dispose();
  }

  List<_ProductCategoryNode> get _categoryTree {
    final nodes = <int, _ProductCategoryNode>{};
    for (final category in _categories) {
      nodes[category.id] = _ProductCategoryNode(category);
    }
    final roots = <_ProductCategoryNode>[];
    for (final category in _categories) {
      final node = nodes[category.id];
      if (node == null) continue;
      final parent =
          category.parentId == null ? null : nodes[category.parentId];
      if (parent != null && !identical(parent, node)) {
        parent.children.add(node);
      } else {
        roots.add(node);
      }
    }
    return roots;
  }

  String get _errorText {
    final message = _error ?? '';
    if (RegExp(r'403|无权限|无权|权限不足').hasMatch(message)) {
      return '无权限查看商品数据，请联系管理员授权';
    }
    if (RegExp(r'超时|timeout', caseSensitive: false).hasMatch(message)) {
      return '加载超时，请检查网络后重试';
    }
    return message.isNotEmpty ? message : '商品加载失败，请重试';
  }

  void _cancelLoadingDelay() {
    _loadingDelayTimer?.cancel();
    _loadingDelayTimer = null;
  }

  void _scheduleLoadingIndicator(int seq) {
    _cancelLoadingDelay();
    _loadingDelayTimer = Timer(const Duration(milliseconds: 220), () {
      if (!mounted || seq != _loadSeq || !_loading || _products.isNotEmpty) {
        return;
      }
      setState(() => _loadingVisible = true);
    });
  }

  Future<void> _reload({bool keepRows = false}) async {
    final seq = ++_loadSeq;
    _cancelLoadingDelay();
    if (mounted) {
      setState(() {
        _loading = true;
        _loadingVisible = false;
        _error = null;
        _autoLoadArmed = true;
        if (!keepRows) {
          _products = const <ZxProduct>[];
          _page = 1;
          _hasMore = false;
          _loadingMore = false;
        }
      });
    }
    if (_products.isEmpty) _scheduleLoadingIndicator(seq);
    if (widget.api != null && _categories.isEmpty && !_loadingCategories) {
      unawaited(_loadCategories());
    }
    try {
      final result = await _api.fetchProducts(
        page: 1,
        pageSize: _pageSize,
        keyword: _keyword,
        categoryId: _categoryId,
      );
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _loading = false;
        _loadingVisible = false;
        _products = result.items;
        _page = result.page;
        _pageSize = result.pageSize;
        _hasMore = result.hasMore;
        _error = null;
      });
      _scrollToTop();
    } on ZxApiException catch (e) {
      if (!mounted || seq != _loadSeq) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        setState(() {
          _loading = false;
          _loadingVisible = false;
        });
        widget.onSessionExpired?.call();
        return;
      }
      final message = _errorTextFor(e.userMessage);
      if (keepRows && _products.isNotEmpty) {
        setState(() {
          _loading = false;
          _loadingVisible = false;
        });
        _toast(message);
      } else {
        setState(() {
          _loading = false;
          _loadingVisible = false;
          _error = message;
        });
      }
    } catch (_) {
      if (!mounted || seq != _loadSeq) return;
      const message = '商品加载失败，请重试';
      if (keepRows && _products.isNotEmpty) {
        setState(() {
          _loading = false;
          _loadingVisible = false;
        });
        _toast(message);
      } else {
        setState(() {
          _loading = false;
          _loadingVisible = false;
          _error = message;
        });
      }
    } finally {
      if (seq == _loadSeq && mounted) {
        _cancelLoadingDelay();
        if (_loading || _loadingVisible) {
          setState(() {
            _loading = false;
            _loadingVisible = false;
          });
        }
      }
    }
  }

  String _errorTextFor(String message) {
    if (RegExp(r'403|无权限|无权|权限不足').hasMatch(message)) {
      return '无权限查看商品数据，请联系管理员授权';
    }
    if (RegExp(r'超时|timeout', caseSensitive: false).hasMatch(message)) {
      return '加载超时，请检查网络后重试';
    }
    return message.isNotEmpty ? message : '商品加载失败，请重试';
  }

  Future<void> _loadCategories() async {
    if (_loadingCategories) return;
    _loadingCategories = true;
    try {
      final rows = await _api.fetchCategories();
      if (!mounted) return;
      setState(() => _categories = rows);
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        widget.onSessionExpired?.call();
      }
    } catch (_) {
      // H5 同样把分类加载失败与商品列表解耦，不阻断商品展示。
    } finally {
      _loadingCategories = false;
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _loading || !_hasMore || widget.selectionMode) return;
    final seq = _loadSeq;
    setState(() => _loadingMore = true);
    try {
      final next = await _api.fetchProducts(
        page: _page + 1,
        pageSize: _pageSize,
        keyword: _keyword,
        categoryId: _categoryId,
      );
      if (!mounted || seq != _loadSeq) return;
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
      if (!mounted || seq != _loadSeq) return;
      setState(() => _loadingMore = false);
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        widget.onSessionExpired?.call();
      } else {
        _toast(_errorTextFor(e.userMessage));
      }
    } catch (_) {
      if (!mounted || seq != _loadSeq) return;
      setState(() => _loadingMore = false);
      _toast('商品加载失败，请重试');
    }
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is ScrollStartNotification) {
      _autoLoadArmed = true;
    }
    final reachedBottom = notification is OverscrollNotification
        ? notification.overscroll > 0
        : notification is ScrollUpdateNotification &&
            (notification.scrollDelta ?? 0) > 0 &&
            notification.metrics.extentAfter < 80;
    if (reachedBottom &&
        _autoLoadArmed &&
        _hasMore &&
        !_loadingMore &&
        !_loading) {
      _autoLoadArmed = false;
      unawaited(_loadMore());
    }
    return false;
  }

  void _scrollToTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_listCtrl.hasClients) return;
      _listCtrl.jumpTo(0);
    });
  }

  void _onSearch([String? value]) {
    if (widget.selectionMode) return;
    _keyword = (value ?? _searchCtrl.text).trim();
    _scrollToTop();
    unawaited(_reload());
  }

  void _clearSearch() {
    _searchCtrl.clear();
    _keyword = '';
    setState(() {});
    if (!widget.selectionMode) {
      _scrollToTop();
      unawaited(_reload());
    }
  }

  void _selectCategory(int? id) {
    if (widget.selectionMode) return;
    _categoryId = id;
    _scrollToTop();
    unawaited(_reload());
  }

  void _toggleCategory(int id) {
    setState(() {
      if (!_expandedCategories.add(id)) _expandedCategories.remove(id);
    });
  }

  Future<void> _scanProduct() async {
    final scan = await zxCameraScan(hint: '商品条码查询', continuous: false);
    if (!mounted) return;
    if (!scan.hasCodes) {
      if (!scan.cancelled && scan.message.isNotEmpty) _toast(scan.message);
      return;
    }
    final code = scan.codes.first;
    try {
      final product = await _api.fetchProductByBarcode(code);
      if (!mounted) return;
      if (product == null) {
        _toast('未找到该条码商品');
        return;
      }
      if (product.spuId <= 0) {
        _toast('该商品信息不完整，暂时无法打开详情');
        return;
      }
      widget.onNavigate('/pages/products/product-detail?id=${product.spuId}');
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        widget.onSessionExpired?.call();
      } else {
        _toast(_errorTextFor(e.userMessage));
      }
    } catch (_) {
      if (!mounted) return;
      _toast('扫码失败');
    }
  }

  void _openProduct(ZxProduct product) {
    if (product.spuId <= 0) {
      _toast('该商品信息不完整，暂时无法打开详情');
      return;
    }
    widget.onNavigate('/pages/products/product-detail?id=${product.spuId}');
  }

  void _toast(String message) {
    if (!mounted || message.trim().isEmpty) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1600),
      ),
    );
  }

  int get _pickedKinds => _picked.length;

  int get _pickedQty => _picked.values.fold<int>(0, (sum, qty) => sum + qty);

  double get _pickedAmount {
    var total = 0.0;
    _picked.forEach((skuId, qty) {
      for (final product in zxDemoProducts) {
        if (product.skuId == skuId) {
          total += product.retailPrice * qty;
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
        if (_picked.isEmpty) _pickedPanelVisible = false;
      } else {
        _picked[product.skuId] = next;
      }
      if (delta > 0) {
        _successId = product.skuId;
        _successCount = next > 1 ? next : 1;
        _successTimer?.cancel();
        _successTimer = Timer(const Duration(seconds: 2), () {
          if (!mounted) return;
          setState(() => _successId = null);
        });
      }
    });
  }

  void _confirmSelect() {
    if (_pickedKinds == 0) return;
    final products = <ZxProduct>[];
    final qtys = <int>[];
    _picked.forEach((skuId, qty) {
      for (final product in zxDemoProducts) {
        if (product.skuId == skuId) {
          products.add(product);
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
      return _ProductPageIn(
        child: ColoredBox(
          color: Colors.white,
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(),
                _buildSearchBar(),
                Expanded(child: _buildBody()),
              ],
            ),
          ),
        ),
      );
    }
    return _ProductPageIn(
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          bottom: false,
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(),
                  _buildSearchBar(),
                  Expanded(child: _buildBody()),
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
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      key: const ValueKey('products-page-header'),
      height: 45.76,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: Color(0x0F000000), width: 0.52),
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Text(
            widget.selectionMode ? '选择商品' : '商品',
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              height: 1.25,
              color: Color(0xFF1A1A1A),
            ),
          ),
          if (widget.selectionMode)
            Positioned(
              left: 2.08,
              top: 0,
              bottom: 0,
              child: Center(
                child: ZxPressable(
                  key: const ValueKey('products-header-back'),
                  pressedScale: 0.88,
                  onTap: widget.onBack ??
                      () {
                        if (Navigator.of(context).canPop()) {
                          Navigator.of(context).pop();
                        }
                      },
                  child: const SizedBox(
                    width: 45.76,
                    height: 45.76,
                    child: Center(
                      child: Icon(
                        Icons.chevron_left,
                        size: 18.72,
                        color: ZxColors.gray500,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            right: 16.64,
            top: 0,
            bottom: 0,
            child: Center(
              child: ZxPressable(
                key: const ValueKey('products-header-add'),
                pressedScale: 0.9,
                onTap: () =>
                    widget.onNavigate('/pages/products/product-detail'),
                child: const SizedBox(
                  width: 33.28,
                  height: 33.28,
                  child: Center(
                    child: Icon(
                      Icons.add,
                      size: 18.72,
                      color: ZxColors.primary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    final controller = _searchCtrl;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14.56, vertical: 10.4),
      child: Container(
        key: const ValueKey('products-search-bar'),
        height: 43.68,
        padding: const EdgeInsets.symmetric(horizontal: 16.64),
        decoration: BoxDecoration(
          color: Colors.white,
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
            const _ProductSearchIcon(size: 16.64),
            const SizedBox(width: 14.56),
            Expanded(
              child: widget.selectionMode
                  ? const Text(
                      '搜索商品名/条码/品牌',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.6,
                        color: ZxColors.gray300,
                      ),
                    )
                  : TextField(
                      key: const ValueKey('products-search-input'),
                      controller: controller,
                      textInputAction: TextInputAction.search,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: _onSearch,
                      maxLines: 1,
                      textAlignVertical: TextAlignVertical.center,
                      style: const TextStyle(
                        fontSize: 15.6,
                        color: ZxColors.gray700,
                      ),
                      decoration: const InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                        filled: false,
                        hintText: '搜索商品名/条码/品牌',
                        hintStyle: TextStyle(
                          fontSize: 15.6,
                          color: ZxColors.gray300,
                        ),
                      ),
                    ),
            ),
            if (!widget.selectionMode && controller.text.isNotEmpty) ...[
              const SizedBox(width: 8.32),
              GestureDetector(
                key: const ValueKey('products-search-clear'),
                behavior: HitTestBehavior.opaque,
                onTap: _clearSearch,
                child: const SizedBox(
                  width: 17.68,
                  height: 37.44,
                  child: Center(child: _ProductClearIcon(size: 17.68)),
                ),
              ),
            ],
            const SizedBox(width: 8.32),
            Transform.translate(
              offset: const Offset(12.48, 0),
              child: widget.selectionMode
                  ? const SizedBox(
                      width: 37.44,
                      height: 37.44,
                      child: Center(
                        child: ZxScanIcon(
                          size: 18.72,
                          color: ZxColors.gray500,
                        ),
                      ),
                    )
                  : ZxPressable(
                      key: const ValueKey('products-search-scan'),
                      pressedScale: 0.88,
                      onTap: _scanProduct,
                      child: const SizedBox(
                        width: 37.44,
                        height: 37.44,
                        child: Center(
                          child: ZxScanIcon(
                            size: 18.72,
                            color: ZxColors.gray500,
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

  Widget _buildBody() {
    if (widget.selectionMode) return _legacySelectionBody();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: 79.04, child: _buildCategorySide()),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12.48),
            child: _buildLivePanel(),
          ),
        ),
      ],
    );
  }

  Widget _buildCategorySide() {
    final tree = _categoryTree;
    return ListView(
      padding: EdgeInsets.zero,
      physics: const ClampingScrollPhysics(),
      children: [
        _categoryItem(
          key: const ValueKey('products-category-all'),
          label: '全部',
          selected: _categoryId == null,
          onTap: () => _selectCategory(null),
        ),
        for (final node in tree) ..._categoryNodeWidgets(node),
      ],
    );
  }

  List<Widget> _categoryNodeWidgets(_ProductCategoryNode node) {
    final hasChildren = node.children.isNotEmpty;
    final expanded = _expandedCategories.contains(node.category.id);
    return <Widget>[
      _categoryItem(
        key: ValueKey('products-category-${node.category.id}'),
        label: node.category.name,
        selected: _categoryId == node.category.id,
        hasChildren: hasChildren,
        expanded: expanded,
        toggleKey: ValueKey('products-category-toggle-${node.category.id}'),
        onToggle: hasChildren ? () => _toggleCategory(node.category.id) : null,
        onTap: () => _selectCategory(node.category.id),
      ),
      if (hasChildren && expanded)
        for (final child in node.children)
          _categoryItem(
            key: ValueKey('products-category-${child.category.id}'),
            label: child.category.name,
            selected: _categoryId == child.category.id,
            child: true,
            onTap: () => _selectCategory(child.category.id),
          ),
    ];
  }

  Widget _categoryItem({
    Key? key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    bool child = false,
    bool hasChildren = false,
    bool expanded = false,
    Key? toggleKey,
    VoidCallback? onToggle,
  }) {
    return ZxPressable(
      key: key,
      pressedScale: 0.985,
      onTap: onTap,
      child: AnimatedContainer(
        duration: Duration(milliseconds: child ? 150 : 250),
        curve: Curves.easeOut,
        color: selected ? Colors.white : Colors.transparent,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (selected)
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  width: 3.12,
                  height: 20.8,
                  decoration: const BoxDecoration(
                    color: ZxColors.primary,
                    borderRadius: BorderRadius.only(
                      topRight: Radius.circular(3.12),
                      bottomRight: Radius.circular(3.12),
                    ),
                  ),
                ),
              ),
            Padding(
              padding:
                  const EdgeInsets.symmetric(vertical: 16.64, horizontal: 8.32),
              child: Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.52,
                  height: child ? 1.35 : null,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? ZxColors.primary : ZxColors.gray500,
                ),
              ),
            ),
            if (hasChildren)
              Positioned(
                right: 3.12,
                top: 0,
                bottom: 0,
                child: GestureDetector(
                  key: toggleKey,
                  behavior: HitTestBehavior.opaque,
                  onTap: onToggle,
                  child: SizedBox(
                    width: 21.0,
                    child: Center(
                      child: AnimatedRotation(
                        turns: expanded ? 0.25 : 0,
                        duration: const Duration(milliseconds: ZxMotion.base),
                        curve: ZxMotion.easeOut,
                        child: Icon(
                          Icons.chevron_right,
                          size: 14.56,
                          color: ZxColors.gray500.withValues(alpha: 0.55),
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

  Widget _buildLivePanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildActionRow(),
        Expanded(child: _buildListArea()),
      ],
    );
  }

  Widget _buildActionRow() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.48),
      child: Row(
        children: [
          Expanded(
            child: _actionCard(
              index: 0,
              label: '建议核价',
              onTap: () => widget
                  .onNavigate('/pages-sub/product/price-review/price-review'),
            ),
          ),
          const SizedBox(width: 8.32),
          Expanded(
            child: _actionCard(
              index: 1,
              label: '批量调价',
              onTap: () => widget
                  .onNavigate('/pages-sub/product/batch-price/batch-price'),
            ),
          ),
          const SizedBox(width: 8.32),
          Expanded(
            child: _actionCard(
              index: 2,
              label: '价格异常',
              danger: true,
              onTap: () => widget
                  .onNavigate('/pages-sub/product/price-anomaly/price-anomaly'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionCard({
    required int index,
    required String label,
    required VoidCallback onTap,
    bool danger = false,
  }) {
    return _ProductCardIn(
      key: ValueKey('products-action-entry-$index'),
      index: index,
      child: ZxPressable(
        key: ValueKey('products-action-card-$index'),
        pressedScale: 0.985,
        onTap: onTap,
        child: Container(
          height: 45.76,
          padding: const EdgeInsets.symmetric(horizontal: 8.32),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: danger ? const Color(0xFFFBF0F0) : Colors.white,
            borderRadius: BorderRadius.circular(12.48),
            border: Border.all(color: const Color(0x08000000), width: 0.52),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0A000000),
                blurRadius: 4.16,
                offset: Offset(0, 1.04),
              ),
            ],
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.52,
              fontWeight: FontWeight.w400,
              color: danger ? ZxColors.danger : const Color(0xFF404040),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildListArea() {
    if (_products.isEmpty) {
      if (_error != null) {
        return _refreshableState(
          _ProductErrorState(
            message: _errorText,
            onRetry: () => unawaited(_reload()),
          ),
        );
      }
      if (_loading) {
        return _refreshableState(
          _loadingVisible
              ? const _ProductLoadingState()
              : const SizedBox.expand(),
        );
      }
      return _refreshableState(const _ProductEmptyState());
    }

    return RefreshIndicator(
      color: ZxColors.primary,
      onRefresh: () => _reload(keepRows: true),
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScrollNotification,
        child: ListView.builder(
          key: const ValueKey('products-list'),
          controller: _listCtrl,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 12.48),
          itemCount: _products.length + (_loadingMore ? 1 : 0),
          itemBuilder: (_, index) {
            if (index >= _products.length) {
              return const _ProductLoadMoreFooter();
            }
            final product = _products[index];
            return _ProductCard(
              key: ValueKey('products-product-${product.skuId}'),
              product: product,
              selectionMode: false,
              success: false,
              successCount: 0,
              index: index,
              onTap: () => _openProduct(product),
            );
          },
        ),
      ),
    );
  }

  Widget _refreshableState(Widget child) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return RefreshIndicator(
          color: ZxColors.primary,
          onRefresh: () => _reload(),
          child: ListView(
            controller: _listCtrl,
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              SizedBox(
                height: constraints.maxHeight,
                child: Center(child: child),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 既有开单页“选择商品”模式保持已验收行为（沿用其样本数据）。
  Widget _legacySelectionBody() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 79.04,
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              _categoryItem(
                label: '全部',
                selected: true,
                onTap: () {},
              ),
              _categoryItem(label: '酒水饮料', selected: false, onTap: () {}),
              _categoryItem(label: '休闲食品', selected: false, onTap: () {}),
              _categoryItem(label: '日用百货', selected: false, onTap: () {}),
              _categoryItem(label: '粮油调味', selected: false, onTap: () {}),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding:
                const EdgeInsets.only(left: 12.48, right: 12.48, top: 12.48),
            child: ListView.builder(
              padding: const EdgeInsets.only(bottom: 95),
              itemCount: zxDemoProducts.length,
              itemBuilder: (_, index) {
                final product = zxDemoProducts[index];
                return _ProductCard(
                  key: ValueKey('products-select-${product.skuId}'),
                  product: product,
                  selectionMode: true,
                  success: _successId == product.skuId,
                  successCount: _successCount,
                  index: index,
                  onTap: () => _changePick(product, 1),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSelectFooter(double bottom) {
    final pickedRows = <Widget>[];
    _picked.forEach((skuId, qty) {
      for (final product in zxDemoProducts) {
        if (product.skuId != skuId) continue;
        pickedRows.add(
          Container(
            constraints: const BoxConstraints(minHeight: 58.24),
            padding:
                const EdgeInsets.symmetric(horizontal: 12.48, vertical: 10.4),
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
                        product.spuName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15.6,
                          fontWeight: FontWeight.w600,
                          color: ZxColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4.16),
                      Text(
                        '¥${zxFormatMoney(product.retailPrice)}',
                        style: const TextStyle(
                          fontSize: 13.52,
                          color: ZxColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                _qtyStepper(product, qty),
              ],
            ),
          ),
        );
        break;
      }
    });

    return Container(
      padding: EdgeInsets.fromLTRB(12.48, 0, 12.48, 10.4 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_pickedPanelVisible && _pickedKinds > 0)
            Container(
              constraints: const BoxConstraints(maxHeight: 320),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20.8),
                border: Border.all(color: ZxColors.cardBorder),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0A000000),
                    blurRadius: 12.48,
                    offset: Offset(0, 4.16),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12.48, vertical: 9.36),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '已选商品',
                            style: TextStyle(
                              fontSize: 15.6,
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
            const SizedBox(height: 6.24),
          Row(
            children: [
              Expanded(
                child: ZxPressable(
                  pressedScale: 0.985,
                  onTap: _pickedKinds == 0
                      ? null
                      : () => setState(
                            () => _pickedPanelVisible = !_pickedPanelVisible,
                          ),
                  child: Container(
                    height: 45.76,
                    padding: const EdgeInsets.symmetric(horizontal: 12.48),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20.8),
                      border: Border.all(color: ZxColors.cardBorder),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x0A000000),
                          blurRadius: 12.48,
                          offset: Offset(0, 4.16),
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
                                  fontSize: 15.6,
                                  fontWeight: FontWeight.w700,
                                  color: ZxColors.textPrimary,
                                ),
                              ),
                              const SizedBox(width: 7.28),
                              Flexible(
                                child: Text(
                                  '共 ¥${zxFormatMoney(_pickedAmount)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13.52,
                                    fontWeight: FontWeight.w600,
                                    color: ZxColors.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        AnimatedRotation(
                          turns: _pickedPanelVisible ? 0 : 0.5,
                          duration: const Duration(milliseconds: ZxMotion.base),
                          curve: ZxMotion.easeOut,
                          child: const Icon(
                            Icons.keyboard_arrow_down,
                            size: 14.56,
                            color: ZxColors.gray400,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12.48),
              ZxPressable(
                pressedScale: 0.97,
                enabled: _pickedKinds > 0,
                onTap: _pickedKinds > 0 ? _confirmSelect : null,
                child: Opacity(
                  opacity: _pickedKinds > 0 ? 1 : 0.45,
                  child: Container(
                    height: 45.76,
                    padding: const EdgeInsets.symmetric(horizontal: 22.88),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: ZxColors.primary,
                      borderRadius: BorderRadius.circular(22.88),
                    ),
                    child: const Text(
                      '选好了',
                      style: TextStyle(
                        fontSize: 15.6,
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
      height: 29.12,
      decoration: BoxDecoration(
        color: Colors.white,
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
              width: 29.12,
              height: 29.12,
              child: Center(
                child: Text(
                  '−',
                  style: TextStyle(fontSize: 17, color: ZxColors.primary),
                ),
              ),
            ),
          ),
          Container(
            constraints: const BoxConstraints(minWidth: 29.12),
            height: 29.12,
            padding: const EdgeInsets.symmetric(horizontal: 4.16),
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
                fontSize: 15.6,
                fontWeight: FontWeight.w700,
                color: ZxColors.textPrimary,
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _changePick(product, 1),
            child: const SizedBox(
              width: 29.12,
              height: 29.12,
              child: Center(
                child: Text(
                  '+',
                  style: TextStyle(fontSize: 17, color: ZxColors.primary),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductCategoryNode {
  final ZxShellCategory category;
  final List<_ProductCategoryNode> children = <_ProductCategoryNode>[];

  _ProductCategoryNode(this.category);
}

class _ProductCard extends StatelessWidget {
  final ZxProduct product;
  final bool selectionMode;
  final bool success;
  final int successCount;
  final int index;
  final VoidCallback onTap;

  const _ProductCard({
    Key? key,
    required this.product,
    required this.selectionMode,
    required this.success,
    required this.successCount,
    required this.onTap,
    this.index = 0,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final p = product;
    final name = p.spuName.isNotEmpty ? p.spuName : p.skuName;
    final letter = name.isEmpty ? '商' : String.fromCharCode(name.runes.first);
    final qty = p.availableQty ?? 0.0;
    final stockColor = qty <= 0
        ? ZxColors.danger
        : qty <= 10
            ? ZxColors.warning
            : ZxColors.gray500;
    final stockWeight = qty <= 10 ? FontWeight.w700 : FontWeight.w400;
    final stockDot = qty <= 10 ? ZxColors.danger : ZxColors.gray400;

    final priceWidgets = selectionMode
        ? <Widget>[
            Expanded(
              child: Text(
                '零 ¥${zxFormatMoney(p.retailPrice)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.44,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'monospace',
                  color: ZxColors.gray400,
                  decoration: TextDecoration.lineThrough,
                ),
              ),
            ),
          ]
        : <Widget>[
            Expanded(
              child: Text(
                '批 ¥${zxFormatMoney(p.wholesalePrice)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.44,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'monospace',
                  color: ZxColors.primary,
                ),
              ),
            ),
            const SizedBox(width: 4.16),
            Expanded(
              child: Text(
                '零 ¥${zxFormatMoney(p.retailPrice)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.44,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'monospace',
                  color: ZxColors.gray400,
                  decoration: TextDecoration.lineThrough,
                ),
              ),
            ),
          ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 10.4),
      child: _ProductCardIn(
        key: ValueKey('products-card-entry-${p.skuId}'),
        index: index,
        child: ZxPressable(
          key: ValueKey('products-card-${p.skuId}'),
          pressedScale: 0.985,
          onTap: onTap,
          child: Container(
            key: ValueKey('products-card-surface-${p.skuId}'),
            height: 95,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: success ? const Color(0xFFEDF7F0) : Colors.white,
              borderRadius: BorderRadius.circular(16.64),
              border: Border.all(color: const Color(0x08000000), width: 0.52),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0A000000),
                  blurRadius: 12.48,
                  offset: Offset(0, 4.16),
                ),
                BoxShadow(
                  color: Color(0x08000000),
                  blurRadius: 3.12,
                  offset: Offset(0, 1.04),
                ),
              ],
            ),
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.all(8.32),
                  child: Row(
                    children: [
                      Container(
                        key: ValueKey('products-card-image-${p.skuId}'),
                        width: 58.24,
                        height: 58.24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: ZxColors.background,
                          borderRadius: BorderRadius.circular(12.48),
                        ),
                        child: Text(
                          letter,
                          style: const TextStyle(
                            fontSize: 17.68,
                            fontWeight: FontWeight.w800,
                            color: ZxColors.gray400,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8.32),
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
                                fontSize: 13.52,
                                height: 1.4,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.104,
                                color: ZxColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2.08),
                            Text(
                              p.spec.isEmpty ? '标准规格' : p.spec,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.44,
                                fontFamily: 'monospace',
                                color: ZxColors.gray500,
                              ),
                            ),
                            const SizedBox(height: 5.2),
                            Row(
                              children: [
                                ...priceWidgets,
                                const SizedBox(width: 4.16),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 62),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 4.16,
                                        height: 4.16,
                                        decoration: BoxDecoration(
                                          color: stockDot,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 3.12),
                                      Flexible(
                                        child: Text(
                                          '库 ${zxFormatQty(qty)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          softWrap: false,
                                          style: TextStyle(
                                            fontSize: 11.44,
                                            height: 1.2,
                                            fontFamily: 'monospace',
                                            fontWeight: stockWeight,
                                            color: stockColor,
                                          ),
                                        ),
                                      ),
                                    ],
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
                if (selectionMode && success)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: _ProductSelectSweep(
                        key:
                            ValueKey('products-sweep-${p.skuId}-$successCount'),
                      ),
                    ),
                  ),
                if (selectionMode && success)
                  Positioned(
                    right: 6.24,
                    top: 5.2,
                    child: _ProductSelectTip(
                      key: ValueKey('products-tip-${p.skuId}-$successCount'),
                      text: '+${math.max(1, successCount)}',
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductPageIn extends StatefulWidget {
  final Widget child;

  const _ProductPageIn({required this.child});

  @override
  State<_ProductPageIn> createState() => _ProductPageInState();
}

class _ProductPageInState extends State<_ProductPageIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: ZxMotion.enter),
  )..forward();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final opacity = Tween<double>(begin: 0.35, end: 1).animate(
      CurvedAnimation(parent: _ctrl, curve: ZxMotion.easeEnter),
    );
    return FadeTransition(opacity: opacity, child: widget.child);
  }
}

class _ProductCardIn extends StatefulWidget {
  final Widget child;
  final int index;

  const _ProductCardIn({
    Key? key,
    required this.child,
    this.index = 0,
  }) : super(key: key);

  @override
  State<_ProductCardIn> createState() => _ProductCardInState();
}

class _ProductCardInState extends State<_ProductCardIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    final delayIndex = widget.index.clamp(0, 11);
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
    final delayIndex = widget.index.clamp(0, 11);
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

class _ProductSelectSweep extends StatefulWidget {
  const _ProductSelectSweep({Key? key}) : super(key: key);

  @override
  State<_ProductSelectSweep> createState() => _ProductSelectSweepState();
}

class _ProductSelectSweepState extends State<_ProductSelectSweep>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..forward();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        final t = ZxMotion.easeOut.transform(_ctrl.value);
        return FractionalTranslation(
          translation: Offset(-1.8 + 5.2 * t, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: 0.38,
              heightFactor: 1.4,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.white.withValues(alpha: 0),
                      Colors.white.withValues(alpha: 0.85),
                      Colors.white.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ProductSelectTip extends StatefulWidget {
  final String text;

  const _ProductSelectTip({Key? key, required this.text}) : super(key: key);

  @override
  State<_ProductSelectTip> createState() => _ProductSelectTipState();
}

class _ProductSelectTipState extends State<_ProductSelectTip>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: ZxMotion.base),
  )..forward();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: _ctrl, curve: ZxMotion.easeSpring);
    return FadeTransition(
      opacity: Tween<double>(begin: 0.5, end: 1).animate(curved),
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.6, end: 1).animate(curved),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7.28, vertical: 2.08),
          decoration: BoxDecoration(
            color: ZxColors.success,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            widget.text,
            style: const TextStyle(
              fontSize: 11.44,
              fontWeight: FontWeight.w600,
              color: Colors.white,
              height: 1,
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductLoadingState extends StatelessWidget {
  const _ProductLoadingState();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      key: ValueKey('products-loading-state'),
      padding: EdgeInsets.symmetric(vertical: 93.6),
      child: Text(
        '加载中...',
        style: TextStyle(fontSize: 13.52, color: ZxColors.gray500),
      ),
    );
  }
}

class _ProductErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ProductErrorState({
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const ValueKey('products-error-state'),
      padding: const EdgeInsets.symmetric(vertical: 93.6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15.6, color: ZxColors.gray300),
          ),
          const SizedBox(height: 6.24),
          GestureDetector(
            key: const ValueKey('products-error-retry'),
            behavior: HitTestBehavior.opaque,
            onTap: onRetry,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(
                '重试',
                style: TextStyle(
                  fontSize: 15.6,
                  fontWeight: FontWeight.w600,
                  color: ZxColors.primary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductEmptyState extends StatelessWidget {
  const _ProductEmptyState();

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const ValueKey('products-empty-state'),
      padding: const EdgeInsets.symmetric(vertical: 93.6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _ProductEmptyIcon(size: 39.52),
          const SizedBox(height: 10.4),
          const Text(
            '暂无商品数据',
            style: TextStyle(fontSize: 15.6, color: ZxColors.gray300),
          ),
        ],
      ),
    );
  }
}

class _ProductLoadMoreFooter extends StatelessWidget {
  const _ProductLoadMoreFooter();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 12.48),
      child: Center(
        child: Text(
          '加载中...',
          style: TextStyle(fontSize: 13.52, color: ZxColors.gray300),
        ),
      ),
    );
  }
}

class _ProductSearchIcon extends StatelessWidget {
  final double size;

  const _ProductSearchIcon({required this.size});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: const _ProductSearchIconPainter(),
    );
  }
}

class _ProductSearchIconPainter extends CustomPainter {
  const _ProductSearchIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    final paint = Paint()
      ..color = ZxColors.gray500
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawCircle(Offset(11 * s, 11 * s), 7.5 * s, paint);
    canvas.drawLine(
        Offset(20.5 * s, 20.5 * s), Offset(16.5 * s, 16.5 * s), paint);
  }

  @override
  bool shouldRepaint(covariant _ProductSearchIconPainter oldDelegate) => false;
}

class _ProductClearIcon extends StatelessWidget {
  final double size;

  const _ProductClearIcon({required this.size});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: const _ProductClearIconPainter(),
    );
  }
}

class _ProductClearIconPainter extends CustomPainter {
  const _ProductClearIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    final paint = Paint()
      ..color = ZxColors.gray500
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawCircle(Offset(12 * s, 12 * s), 9 * s, paint);
    canvas.drawLine(Offset(9 * s, 9 * s), Offset(15 * s, 15 * s), paint);
    canvas.drawLine(Offset(15 * s, 9 * s), Offset(9 * s, 15 * s), paint);
  }

  @override
  bool shouldRepaint(covariant _ProductClearIconPainter oldDelegate) => false;
}

class _ProductEmptyIcon extends StatelessWidget {
  final double size;

  const _ProductEmptyIcon({required this.size});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      key: const ValueKey('products-empty-icon'),
      size: Size.square(size),
      painter: const _ProductEmptyIconPainter(),
    );
  }
}

class _ProductEmptyIconPainter extends CustomPainter {
  const _ProductEmptyIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    final paint = Paint()
      ..color = ZxColors.gray400
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final rect =
        Rect.fromCircle(center: Offset(12 * s, 12 * s), radius: 10 * s);
    canvas.drawArc(rect, 0, 5.6, false, paint);
    canvas.drawPath(
      Path()
        ..moveTo(22 * s, 4 * s)
        ..lineTo(12 * s, 14.01 * s)
        ..lineTo(9 * s, 11.01 * s),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _ProductEmptyIconPainter oldDelegate) => false;
}
