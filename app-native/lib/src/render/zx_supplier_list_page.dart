/// 原生「供应商管理」列表页（对齐 H5 `pages-sub/product/suppliers/suppliers.vue`
/// 与共享 `ZxRecordList`）。
///
/// 列表、搜索、合作状态筛选和分页均走真实 `/api/admin/suppliers`；
/// 点击供应商卡片进入表单详情，右上角「+」进入新增供应商。

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/zx_api_client.dart';
import '../api/zx_auth_service.dart';
import '../api/zx_master_api.dart';
import '../form/form_controller.dart';
import '../sync/sync_service.dart';
import 'zx_doc_page.dart';
import 'zx_form_primitives.dart';
import 'zx_global_chip.dart';
import 'zx_h5_svg_icon.dart';
import 'zx_page_header.dart';
import 'zx_theme.dart';

class ZxSupplierListPage extends StatefulWidget {
  final ZxMasterApi? api;
  final ZxAuthService? authService;
  final VoidCallback? onSessionExpired;
  final VoidCallback? onBack;
  final int pageSize;
  final ValueChanged<ZxSupplierListRow>? onQueryPurchase;

  const ZxSupplierListPage({
    Key? key,
    this.api,
    this.authService,
    this.onSessionExpired,
    this.onBack,
    this.pageSize = 20,
    this.onQueryPurchase,
  }) : super(key: key);

  @override
  State<ZxSupplierListPage> createState() => _ZxSupplierListPageState();
}

class _ZxSupplierListPageState extends State<ZxSupplierListPage> {
  late final ZxMasterApi _api =
      widget.api ?? ZxMasterApi(client: ZxSyncBootstrap.runtime.apiClient);
  late final ZxAuthService _auth = widget.authService ?? ZxSyncBootstrap.auth;

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  Timer? _searchDebounce;

  List<ZxSupplierListRow> _rows = const <ZxSupplierListRow>[];
  String _filter = 'all';
  String _keyword = '';
  int _page = 1;
  int? _total;
  int? _onTotal;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _forbidden = false;
  String? _error;
  String? _moreError;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    unawaited(_reload());
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _scrollCtrl
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 120) {
      unawaited(_loadMore());
    }
  }

  Future<void> _reload({bool keepRows = false}) async {
    final seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _error = null;
      _moreError = null;
      _forbidden = false;
      if (!keepRows) {
        _rows = const <ZxSupplierListRow>[];
        _page = 1;
        _hasMore = true;
      }
    });
    try {
      final data = await _api.fetchSupplierList(
        page: 1,
        pageSize: widget.pageSize,
        keyword: _keyword,
        status: _filter,
      );
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _loading = false;
        _rows = data.records;
        _total = data.total;
        _onTotal = data.onTotal;
        _page = 1;
        _hasMore = data.total != null
            ? data.records.length < data.total!
            : data.records.length >= widget.pageSize;
      });
    } on ZxApiException catch (e) {
      if (!mounted || seq != _loadSeq) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        setState(() => _loading = false);
        widget.onSessionExpired?.call();
        return;
      }
      setState(() {
        _loading = false;
        _rows = const <ZxSupplierListRow>[];
        _total = null;
        _onTotal = null;
        _forbidden = e.httpStatus == 403;
        _error = _errorMessage(e);
      });
    } catch (_) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _loading = false;
        _rows = const <ZxSupplierListRow>[];
        _error = '供应商列表加载失败，请重试';
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    final seq = _loadSeq;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final nextPage = _page + 1;
      final data = await _api.fetchSupplierList(
        page: nextPage,
        pageSize: widget.pageSize,
        keyword: _keyword,
        status: _filter,
      );
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _loadingMore = false;
        _page = nextPage;
        _rows = <ZxSupplierListRow>[..._rows, ...data.records];
        _total = data.total ?? _total;
        _onTotal = data.onTotal ?? _onTotal;
        _hasMore = data.total != null
            ? _rows.length < data.total!
            : data.records.length >= widget.pageSize;
      });
    } on ZxApiException catch (e) {
      if (!mounted || seq != _loadSeq) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        widget.onSessionExpired?.call();
        return;
      }
      setState(() {
        _loadingMore = false;
        _moreError = _errorMessage(e);
      });
    } catch (_) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _loadingMore = false;
        _moreError = '加载更多失败，请重试';
      });
    }
  }

  String _errorMessage(ZxApiException e) {
    if (e.httpStatus == 403) return '当前账号无权限查看供应商列表';
    if (e.kind == ZxApiErrorKind.timeout) {
      return '供应商列表加载超时，请重试';
    }
    if (e.userMessage.trim().isNotEmpty) return e.userMessage;
    return '供应商列表加载失败，请重试';
  }

  void _onKeywordChanged(String value) {
    setState(() => _keyword = value);
    _searchDebounce?.cancel();
    _searchDebounce = Timer(ZxThemeCenter.tokens.motion.searchDebounce, () {
      if (mounted) unawaited(_reload());
    });
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchCtrl.clear();
    setState(() => _keyword = '');
    unawaited(_reload());
  }

  void _selectFilter(String value) {
    if (_filter == value) return;
    setState(() => _filter = value);
    unawaited(_reload());
  }

  void _openDetail(ZxSupplierListRow row) {
    Navigator.of(context).pushNamed(
      '/pages-sub/product/suppliers/detail?id=${row.id}',
    );
  }

  void _openCreate() {
    Navigator.of(context).pushNamed(
      '/pages-sub/product/suppliers/detail?id=new',
    );
  }

  void _openPurchase(ZxSupplierListRow row) {
    final callback = widget.onQueryPurchase;
    if (callback != null) {
      callback(row);
      return;
    }
    Navigator.of(context).push(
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
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    final theme = ZxTheme.of(context);
    return Scaffold(
      key: const ValueKey('supplier-list-page'),
      backgroundColor: theme.pageChrome.pageBackground,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(),
          _buildSearch(),
          _buildTabs(),
          if (_hasSummary) _buildSummary(),
          _buildSectionTitle(),
          Expanded(child: _buildBody(bottom)),
        ],
      ),
    );
  }

  bool get _hasSummary => _onTotal != null || _total != null;

  double get _loadedUnpaid {
    var sum = 0.0;
    for (final row in _rows) {
      sum += row.unpaidTotal ?? 0;
    }
    return sum;
  }

  bool get _hasUnpaidAggregate => _rows.any((row) => row.unpaidTotal != null);

  Widget _buildHeader() {
    return ZxPageHeader(
      key: const ValueKey('supplier-list-header'),
      title: '供应商管理',
      backKey: const ValueKey('supplier-list-back'),
      onBack: widget.onBack ??
          () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          },
      trailing: ZxHeaderIconButton(
        key: const ValueKey('supplier-list-add'),
        size: 33.28,
        onTap: _openCreate,
        icon: const ZxH5SvgIcon(
          asset: 'assets/h5/icons/ic/plus.svg',
          size: 18.72,
        ),
      ),
    );
  }

  Widget _buildSearch() {
    final surface = ZxTheme.of(context).surface;
    return Container(
      color: surface.barBackground,
      padding: const EdgeInsets.fromLTRB(12.48, 8.32, 12.48, 6.24),
      child: Container(
        height: 37.44,
        padding: const EdgeInsets.symmetric(horizontal: 12.48),
        decoration: BoxDecoration(
          color: surface.fieldBackground,
          borderRadius: BorderRadius.circular(18.72),
        ),
        child: Row(
          children: [
            const ZxH5SvgIcon(
              asset: 'assets/h5/icons/ic/search.svg',
              size: 16.64,
            ),
            const SizedBox(width: 6.24),
            Expanded(
              child: TextField(
                key: const ValueKey('supplier-list-search'),
                controller: _searchCtrl,
                textInputAction: TextInputAction.search,
                onChanged: _onKeywordChanged,
                onSubmitted: (_) {
                  _searchDebounce?.cancel();
                  unawaited(_reload());
                },
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 15.6,
                  color: Color(0xFF404040),
                ),
                decoration: const InputDecoration(
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: '搜索供应商名称 / 商户ID / 联系人',
                  hintStyle: TextStyle(
                    fontSize: 15.6,
                    color: ZxColors.gray400,
                  ),
                ),
              ),
            ),
            if (_keyword.isNotEmpty)
              GestureDetector(
                key: const ValueKey('supplier-list-clear'),
                behavior: HitTestBehavior.opaque,
                onTap: _clearSearch,
                child: const Padding(
                  padding: EdgeInsets.only(left: 6.24),
                  child: ZxH5SvgIcon(
                    asset: 'assets/h5/icons/ic/clear.svg',
                    size: 16.64,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabs() {
    final surface = ZxTheme.of(context).surface;
    final spacing = ZxTheme.of(context).spacing;
    const tabs = <(String, String)>[
      ('all', '全部'),
      ('1', '合作中'),
      ('0', '已停用'),
    ];
    return Container(
      color: surface.barBackground,
      padding: const EdgeInsets.fromLTRB(12.48, 4.16, 12.48, 7.28),
      child: Row(
        children: [
          for (var i = 0; i < tabs.length; i++) ...[
            if (i > 0) SizedBox(width: spacing.controlGap),
            Expanded(
              child: ZxGlobalChip(
                key: ValueKey('supplier-list-tab-${tabs[i].$1}'),
                label: tabs[i].$2,
                selected: _filter == tabs[i].$1,
                onTap: () => _selectFilter(tabs[i].$1),
                expand: true,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSummary() {
    final items = <Widget>[
      if (_onTotal != null)
        _summaryCard('合作中供应商', '$_onTotal 家', ZxColors.primary),
      if (_total != null)
        _summaryCard('当前筛选总数', '$_total 条', ZxColors.textPrimary),
      if (_hasUnpaidAggregate)
        _summaryCard(
          '已加载待付款合计',
          '¥${zxFormatMoney(_loadedUnpaid)}',
          const Color(0xFFD97706),
        ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12.48, 3.12, 12.48, 7.28),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 8.32),
            Expanded(child: items[i]),
          ],
        ],
      ),
    );
  }

  Widget _summaryCard(String label, String value, Color color) {
    final card = ZxTheme.of(context).card;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8.32, vertical: 9.36),
      decoration: zxCardDecoration(
        context,
        radius: 8.32,
        shadow: card.compactShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 16,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: const TextStyle(
                  fontSize: 11.44,
                  color: ZxColors.gray400,
                ),
              ),
            ),
          ),
          const SizedBox(height: 4.16),
          SizedBox(
            height: 20,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 15.6,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12.48, 5.2, 12.48, 4.16),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              '供应商列表',
              style: TextStyle(
                fontSize: 13.52,
                fontWeight: FontWeight.w600,
                color: ZxColors.gray500,
              ),
            ),
          ),
          Text(
            _total == null ? '' : '共 $_total 条',
            style: const TextStyle(
              fontSize: 11.44,
              color: ZxColors.gray400,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(double bottom) {
    if (_loading && _rows.isEmpty) {
      return const _SupplierListSkeleton();
    }
    if (_error != null && _rows.isEmpty) {
      return _buildError();
    }
    if (_rows.isEmpty) return _buildEmpty();
    return RefreshIndicator(
      color: ZxColors.primary,
      onRefresh: () => _reload(keepRows: true),
      child: ListView.builder(
        key: const ValueKey('supplier-list-view'),
        controller: _scrollCtrl,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(12.48, 0, 12.48, 20.8 + bottom),
        itemCount: _rows.length + 1,
        itemBuilder: (context, index) {
          if (index == _rows.length) return _buildFooter();
          final row = _rows[index];
          return Padding(
            padding: const EdgeInsets.only(bottom: 10.4),
            child: _SupplierCard(
              key: ValueKey('supplier-card-${row.id}'),
              row: row,
              onTap: () => _openDetail(row),
              onQueryPurchase: () => _openPurchase(row),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFooter() {
    if (_moreError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8.32),
        child: Column(
          children: [
            Text(
              '加载更多失败：$_moreError',
              style: const TextStyle(
                fontSize: 13.52,
                color: Color(0xFFC45050),
              ),
            ),
            const SizedBox(height: 5.2),
            TextButton(
              onPressed: _loadMore,
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8.32),
        child: Center(
          child: Text(
            '加载中...',
            style: TextStyle(fontSize: 13.52, color: ZxColors.gray400),
          ),
        ),
      );
    }
    if (!_hasMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8.32),
        child: Center(
          child: Text(
            '没有更多了',
            style: TextStyle(fontSize: 13.52, color: ZxColors.gray400),
          ),
        ),
      );
    }
    return Center(
      child: TextButton(
        onPressed: _loadMore,
        child: const Text(
          '上拉或点击加载更多',
          style: TextStyle(
            fontSize: 13.52,
            fontWeight: FontWeight.w600,
            color: ZxColors.primary,
          ),
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: const [
        SizedBox(height: 62.4),
        Center(
          child: ZxH5SvgIcon(
            asset: 'assets/h5/icons/od-empty.svg',
            size: 49.92,
          ),
        ),
        SizedBox(height: 8.32),
        Center(
          child: Text(
            '暂无供应商数据',
            style: TextStyle(fontSize: 15.6, color: ZxColors.gray300),
          ),
        ),
      ],
    );
  }

  Widget _buildError() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16.64, vertical: 52),
      children: [
        Center(
          child: Text(
            _forbidden ? '无权限查看供应商列表' : '供应商列表加载失败，请重试',
            style: const TextStyle(
              fontSize: 15.6,
              fontWeight: FontWeight.w600,
              color: Color(0xFFC45050),
            ),
          ),
        ),
        if (!_forbidden && _error != null) ...[
          const SizedBox(height: 6.24),
          Center(
            child: Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13.52, color: ZxColors.gray500),
            ),
          ),
        ],
        const SizedBox(height: 12.48),
        Center(
          child: ZxPressable(
            pressedScale: 0.97,
            onTap: () => unawaited(_reload()),
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 29.12, vertical: 7.28),
              decoration: BoxDecoration(
                color: ZxColors.primary,
                borderRadius: BorderRadius.circular(12.48),
              ),
              child: const Text(
                '重试',
                style: TextStyle(
                  fontSize: 15.6,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SupplierCard extends StatelessWidget {
  final ZxSupplierListRow row;
  final VoidCallback onTap;
  final VoidCallback onQueryPurchase;

  const _SupplierCard({
    Key? key,
    required this.row,
    required this.onTap,
    required this.onQueryPurchase,
  }) : super(key: key);

  String _settlementLabel() {
    final base = switch (row.settlementType) {
      'CASH' => '现结',
      'MONTHLY' => '月结',
      'QUARTERLY' => '季结',
      '' => '—',
      final value => value,
    };
    if (row.settlementDay != null && row.settlementDay! > 0) {
      return '$base${row.settlementDay}天';
    }
    return base;
  }

  String _contactLine() {
    final parts = <String>[
      if (row.contactPerson.trim().isNotEmpty) row.contactPerson.trim(),
      if (row.contactMobile.trim().isNotEmpty) row.contactMobile.trim(),
    ];
    return parts.isEmpty ? '—' : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = ZxTheme.of(context);
    final surface = theme.surface;
    final avatar = row.name.trim().isEmpty
        ? '供'
        : String.fromCharCode(row.name.trim().runes.first);
    final tags = <Widget>[
      if (row.settlementType.isNotEmpty && row.settlementType != 'CASH')
        _tag(
          row.settlementDay != null
              ? '账期${row.settlementDay}天'
              : _settlementLabel(),
          const Color(0x1FC8803A),
          const Color(0xFFD97706),
        ),
      if (row.creditLevel.isNotEmpty)
        _tag(
          '信用 ${row.creditLevel}',
          surface.fieldBackground,
          ZxColors.gray500,
        ),
      if ((row.unpaidTotal ?? 0) > 0)
        _tag(
          '应付 ¥${zxFormatMoney(row.unpaidTotal ?? 0)}',
          const Color(0x1FC8803A),
          const Color(0xFFD97706),
        ),
    ];
    return ZxPressable(
      pressedScale: 0.985,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12.48, vertical: 11.44),
        decoration: zxCardDecoration(
          context,
          radius: 8.32,
          shadow: theme.card.compactShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 41.6,
                  height: 41.6,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color:
                        row.active ? const Color(0xFF0891B2) : ZxColors.gray400,
                  ),
                  child: Text(
                    avatar,
                    style: const TextStyle(
                      fontSize: 17.68,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 9.36),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              row.name.isEmpty ? '未命名供应商' : row.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15.6,
                                fontWeight: FontWeight.w600,
                                color: ZxColors.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 5.2),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7.28, vertical: 1.04),
                            decoration: BoxDecoration(
                              color: row.active
                                  ? const Color(0xFF3A9D5C)
                                  : ZxColors.gray400,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              row.active ? '合作中' : '已停用',
                              style: const TextStyle(
                                fontSize: 11.44,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3.12),
                      Text(
                        _contactLine(),
                        style: const TextStyle(
                          fontSize: 13.52,
                          color: ZxColors.gray500,
                        ),
                      ),
                      const SizedBox(height: 3.12),
                      Text(
                        '${row.supplierCode.isEmpty ? '—' : row.supplierCode} · ${row.supplyType.isEmpty ? '未分类' : row.supplyType}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.52,
                          color: ZxColors.gray400,
                        ),
                      ),
                      if (tags.isNotEmpty) ...[
                        const SizedBox(height: 6.24),
                        Wrap(
                          spacing: 5.2,
                          runSpacing: 5.2,
                          children: tags,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8.32),
                ZxPressable(
                  key: ValueKey('supplier-query-${row.id}'),
                  pressedScale: ZxTheme.of(context).motion.pressChip,
                  onTap: onQueryPurchase,
                  child: Container(
                    width: 64,
                    height: 52,
                    decoration: BoxDecoration(
                      color: ZxColors.primary,
                      borderRadius:
                          BorderRadius.circular(theme.spacing.inputRadius),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const ZxH5SvgIcon(
                          asset: 'assets/h5/icons/es-cart.svg',
                          size: 17,
                          color: Colors.white,
                        ),
                        const SizedBox(height: 3.12),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4.16),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '查价/进货',
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                fontSize: 11.44,
                                height: 1,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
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
            const SizedBox(height: 8.32),
            Container(
              padding: const EdgeInsets.only(top: 8.32),
              decoration: const BoxDecoration(
                border: Border(
                  top: BorderSide(color: Color(0x0F000000), width: 0.52),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _metric(
                      '累计采购',
                      row.totalPurchase == null
                          ? '暂无数据'
                          : '¥${zxFormatMoney(row.totalPurchase ?? 0)}',
                    ),
                  ),
                  Expanded(
                    child: _metric('结算方式', _settlementLabel()),
                  ),
                  Expanded(
                    child: _metric(
                      '最近采购',
                      row.lastPurchase == null
                          ? '暂无数据'
                          : (row.lastPurchase!.isEmpty
                              ? '—'
                              : row.lastPurchase!.substring(
                                  0,
                                  row.lastPurchase!.length > 10
                                      ? 10
                                      : row.lastPurchase!.length,
                                )),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _metric(String label, String value) {
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.44,
            color: ZxColors.gray400,
          ),
        ),
        const SizedBox(height: 2.08),
        SizedBox(
          height: 20,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.center,
            child: Text(
              value,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                fontSize: 15.6,
                fontWeight: FontWeight.w700,
                color: ZxColors.textPrimary,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _tag(String text, Color background, Color foreground) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7.28, vertical: 1.04),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.44,
          fontWeight: FontWeight.w600,
          color: foreground,
        ),
      ),
    );
  }
}

class _SupplierListSkeleton extends StatefulWidget {
  const _SupplierListSkeleton();

  @override
  State<_SupplierListSkeleton> createState() => _SupplierListSkeletonState();
}

class _SupplierListSkeletonState extends State<_SupplierListSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: ZxThemeCenter.tokens.motion.shimmer,
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12.48, 6.24, 12.48, 20.8),
      child: Column(
        children: [
          for (var i = 0; i < 3; i++)
            AnimatedBuilder(
              animation: _controller,
              builder: (_, __) => Container(
                height: 76.96,
                margin: const EdgeInsets.only(bottom: 10.4),
                decoration: BoxDecoration(
                  color: Color.lerp(
                    const Color(0xFFF1F1F3),
                    const Color(0xFFFAFAFB),
                    _controller.value,
                  ),
                  borderRadius: BorderRadius.circular(8.32),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
