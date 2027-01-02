/// 原生「会员管理」列表页（对齐 H5 `pages-sub/marketing/member/member-list.vue`
/// 与共享 `ZxRecordList`）。
///
/// 列表、关键词搜索与分页走真实 `/api/store/members/manage`；
/// 「全部 / 批发客户 / 零售客户」按 H5 同口径在已加载记录上筛选；
/// 卡片只在标题右侧展示一次客户等级/客户类型徽标，不再重复客户类型标签。
/// App 端不展示任何在线/离线/数据来源字样。

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/zx_api_client.dart';
import '../api/zx_auth_service.dart';
import '../api/zx_master_api.dart';
import '../form/form_controller.dart';
import '../sync/sync_service.dart';
import 'zx_form_primitives.dart';
import 'zx_global_chip.dart';
import 'zx_h5_svg_icon.dart';
import 'zx_page_header.dart';
import 'zx_theme.dart';

class ZxMemberListPage extends StatefulWidget {
  final ZxMasterApi? api;
  final ZxAuthService? authService;
  final VoidCallback? onSessionExpired;
  final VoidCallback? onBack;
  final int pageSize;

  const ZxMemberListPage({
    Key? key,
    this.api,
    this.authService,
    this.onSessionExpired,
    this.onBack,
    this.pageSize = 20,
  }) : super(key: key);

  @override
  State<ZxMemberListPage> createState() => _ZxMemberListPageState();
}

class _ZxMemberListPageState extends State<ZxMemberListPage> {
  late final ZxMasterApi _api =
      widget.api ?? ZxMasterApi(client: ZxSyncBootstrap.runtime.apiClient);
  late final ZxAuthService _auth = widget.authService ?? ZxSyncBootstrap.auth;

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  Timer? _searchDebounce;

  List<ZxMasterMemberListRow> _rows = const <ZxMasterMemberListRow>[];
  List<ZxMasterMemberLevel> _levels = const <ZxMasterMemberLevel>[];
  ZxMasterMemberListStats? _stats;
  String _filter = 'all';
  String _keyword = '';
  int _page = 1;
  int? _total;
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

  List<ZxMasterMemberListRow> get _visibleRows {
    if (_filter == 'all') return _rows;
    return _rows
        .where((row) => row.customerType.toUpperCase() == _filter)
        .toList(growable: false);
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
        _rows = const <ZxMasterMemberListRow>[];
        _page = 1;
        _hasMore = true;
      }
    });
    try {
      final levelsFuture = _api
          .fetchMemberLevels()
          .catchError((_) => const <ZxMasterMemberLevel>[]);
      final results = await Future.wait<dynamic>([
        _api.fetchMemberList(
          page: 1,
          pageSize: widget.pageSize,
          keyword: _keyword,
        ),
        levelsFuture,
      ]);
      if (!mounted || seq != _loadSeq) return;
      final data = results[0] as ZxMasterMemberListPageData;
      final levels = results[1] as List<ZxMasterMemberLevel>;
      setState(() {
        _loading = false;
        _rows = data.records;
        _levels = levels;
        _stats = data.stats;
        _total = data.total;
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
        _rows = const <ZxMasterMemberListRow>[];
        _stats = null;
        _total = null;
        _forbidden = e.httpStatus == 403;
        _error = _errorMessage(e);
      });
    } catch (_) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _loading = false;
        _rows = const <ZxMasterMemberListRow>[];
        _stats = null;
        _total = null;
        _error = '会员列表加载失败，请重试';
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
      final data = await _api.fetchMemberList(
        page: nextPage,
        pageSize: widget.pageSize,
        keyword: _keyword,
      );
      if (!mounted || seq != _loadSeq) return;
      final merged = <ZxMasterMemberListRow>[..._rows, ...data.records];
      setState(() {
        _loadingMore = false;
        _page = nextPage;
        _rows = merged;
        _total = data.total ?? _total;
        _stats = data.stats ?? _stats;
        _hasMore = data.total != null
            ? merged.length < data.total!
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
    if (e.httpStatus == 403) return '当前账号无权限查看会员列表';
    if (e.kind == ZxApiErrorKind.timeout) {
      return '会员列表加载超时，请重试';
    }
    if (e.userMessage.trim().isNotEmpty) return e.userMessage;
    return '会员列表加载失败，请重试';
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
  }

  Future<void> _openDetail(ZxMasterMemberListRow row) async {
    await Navigator.of(context).pushNamed(
      '/pages-sub/marketing/member/member-detail?id=${row.id}',
    );
    if (mounted) unawaited(_reload(keepRows: true));
  }

  Future<void> _openCreate() async {
    await Navigator.of(context).pushNamed(
      '/pages-sub/marketing/member/member-detail?new=1',
    );
    if (mounted) unawaited(_reload(keepRows: true));
  }

  String _levelLabel(ZxMasterMemberListRow row) {
    if (row.wholesale) return '批发客户';
    if (row.levelName.trim().isNotEmpty) return row.levelName.trim();
    ZxMasterMemberLevel? current;
    final sorted = _levels.where((level) => level.active).toList()
      ..sort((a, b) => a.minPoints.compareTo(b.minPoints));
    for (final level in sorted) {
      if (row.points >= level.minPoints) current = level;
    }
    if (current != null && current.levelName.trim().isNotEmpty) {
      return current.levelName.trim();
    }
    return '零售普通';
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    final theme = ZxTheme.of(context);
    return Scaffold(
      key: const ValueKey('member-list-page'),
      backgroundColor: theme.pageChrome.pageBackground,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(),
          _buildSearch(),
          _buildTabs(),
          if (_stats != null) _buildSummary(),
          _buildSectionTitle(),
          Expanded(child: _buildBody(bottom)),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return ZxPageHeader(
      key: const ValueKey('member-list-header'),
      title: '会员管理',
      backKey: const ValueKey('member-list-back'),
      onBack: widget.onBack ??
          () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          },
      trailing: ZxHeaderIconButton(
        key: const ValueKey('member-list-add'),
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
                key: const ValueKey('member-list-search'),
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
                  hintText: '搜索客户名称 / 联系人 / 手机号 / 卡号',
                  hintStyle: TextStyle(
                    fontSize: 15.6,
                    color: ZxColors.gray400,
                  ),
                ),
              ),
            ),
            if (_keyword.isNotEmpty)
              GestureDetector(
                key: const ValueKey('member-list-clear'),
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
      ('WHOLESALE', '批发客户'),
      ('RETAIL', '零售客户'),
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
                key: ValueKey('member-list-tab-${tabs[i].$1}'),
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
    final stats = _stats!;
    final items = <Widget>[
      _summaryCard('会员总数', '${stats.totalMembers} 人', ZxColors.primary),
      _summaryCard(
        '30日活跃率',
        '${_trimNumber(stats.activeRate)}%',
        const Color(0xFF059669),
      ),
      _summaryCard('批发客户', '${stats.wholesaleCount} 家', ZxColors.primary),
      _summaryCard('零售客户', '${stats.retailCount} 人', const Color(0xFFD97706)),
      _summaryCard(
        '储值余额合计',
        stats.balanceSum == null
            ? '暂无数据'
            : '¥${zxFormatMoney(stats.balanceSum ?? 0)}',
        ZxColors.textPrimary,
      ),
    ];
    final firstRow = items.take(3).toList(growable: false);
    final secondRow = items.skip(3).toList(growable: false);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12.48, 3.12, 12.48, 7.28),
      child: Column(
        children: [
          _summaryRow(firstRow),
          if (secondRow.isNotEmpty) ...[
            const SizedBox(height: 8.32),
            _summaryRow(secondRow),
          ],
        ],
      ),
    );
  }

  Widget _summaryRow(List<Widget> items) {
    return Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 8.32),
          Expanded(child: items[i]),
        ],
      ],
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
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text(
            '会员列表',
            style: TextStyle(
              fontSize: 13.52,
              fontWeight: FontWeight.w600,
              color: ZxColors.gray500,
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
      return const _MemberListSkeleton();
    }
    if (_error != null && _rows.isEmpty) {
      return _buildError();
    }
    if (_rows.isEmpty) return _buildEmpty();
    final visible = _visibleRows;
    return RefreshIndicator(
      color: ZxColors.primary,
      onRefresh: () => _reload(keepRows: true),
      child: ListView.builder(
        key: const ValueKey('member-list-view'),
        controller: _scrollCtrl,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(12.48, 0, 12.48, 20.8 + bottom),
        itemCount: visible.length + 1,
        itemBuilder: (context, index) {
          if (index == visible.length) {
            if (visible.isEmpty && _hasMore) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 12.48),
                child: Column(
                  children: [
                    Text(
                      '已加载 ${_rows.length} 条中暂无符合筛选条件的记录，可继续加载更多',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13.52,
                        color: ZxColors.gray400,
                      ),
                    ),
                    TextButton(
                      onPressed: _loadMore,
                      child: const Text('继续加载更多'),
                    ),
                  ],
                ),
              );
            }
            return _buildFooter();
          }
          final row = visible[index];
          return Padding(
            padding: const EdgeInsets.only(bottom: 10.4),
            child: _MemberCard(
              key: ValueKey('member-card-${row.id}'),
              row: row,
              levelLabel: _levelLabel(row),
              onTap: () => _openDetail(row),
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
            '暂无会员数据',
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
            _forbidden ? '当前账号无权限查看会员列表' : '会员列表加载失败，请重试',
            textAlign: TextAlign.center,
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

class _MemberCard extends StatelessWidget {
  final ZxMasterMemberListRow row;
  final String levelLabel;
  final VoidCallback onTap;

  const _MemberCard({
    Key? key,
    required this.row,
    required this.levelLabel,
    required this.onTap,
  }) : super(key: key);

  String _subtitle() {
    final parts = <String>[
      if (row.contact.trim().isNotEmpty) row.contact.trim(),
      if (row.mobile.trim().isNotEmpty)
        row.mobile.trim()
      else if (row.contact.trim().isEmpty)
        '—',
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = ZxTheme.of(context);
    final avatar = row.name.trim().isEmpty
        ? '会'
        : String.fromCharCode(row.name.trim().runes.first);
    final badgeColor =
        row.wholesale ? ZxColors.primary : const Color(0xFF3A9D5C);
    final tags = <Widget>[
      if ((row.balance ?? 0) > 0)
        _tag(
          '余额 ¥${zxFormatMoney(row.balance ?? 0)}',
          ZxColors.warningSoft,
          const Color(0xFFD97706),
        ),
      if (row.status == 0)
        _tag(
          '已冻结',
          const Color(0xFFFEF2F2),
          const Color(0xFFDC2626),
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 41.6,
                  height: 41.6,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: row.wholesale
                        ? ZxColors.primary
                        : const Color(0xFFD97706),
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
                              row.name,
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
                              color: badgeColor,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              levelLabel,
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
                        _subtitle(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.52,
                          color: ZxColors.gray500,
                        ),
                      ),
                      const SizedBox(height: 3.12),
                      Text(
                        row.addressText.isEmpty ? '未填写地址' : row.addressText,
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
              ],
            ),
            const SizedBox(height: 8.32),
            Container(
              padding: const EdgeInsets.only(top: 8.32),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: theme.pageChrome.headerBorderColor,
                    width: 0.52,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _metric(
                      '积分',
                      '${row.points}',
                      const Color(0xFFD97706),
                    ),
                  ),
                  Expanded(
                    child: _metric(
                      '储值余额',
                      row.balance == null
                          ? '暂无数据'
                          : '¥${zxFormatMoney(row.balance ?? 0)}',
                      ZxColors.textPrimary,
                    ),
                  ),
                  Expanded(
                    child: _metric(
                      '累计消费',
                      '¥${zxFormatMoney(row.totalConsume)}',
                      ZxColors.textPrimary,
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

  Widget _metric(String label, String value, Color color) {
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
              style: TextStyle(
                fontSize: 15.6,
                fontWeight: FontWeight.w700,
                color: color,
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

class _MemberListSkeleton extends StatefulWidget {
  const _MemberListSkeleton();

  @override
  State<_MemberListSkeleton> createState() => _MemberListSkeletonState();
}

class _MemberListSkeletonState extends State<_MemberListSkeleton>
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
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12.48, 0, 12.48, 20.8),
      children: [
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10.4),
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final alpha = 0.045 + (_controller.value * 0.045);
                return Container(
                  height: 132,
                  decoration: zxCardDecoration(
                    context,
                    radius: 8.32,
                    shadow: ZxTheme.of(context).card.compactShadow,
                  ),
                  padding: const EdgeInsets.all(12.48),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 41.6,
                            height: 41.6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.black.withValues(alpha: alpha),
                            ),
                          ),
                          const SizedBox(width: 9.36),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _bar(120, 14, alpha),
                                const SizedBox(height: 8),
                                _bar(160, 11, alpha),
                                const SizedBox(height: 8),
                                _bar(190, 11, alpha),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      Row(
                        children: [
                          Expanded(child: _bar(64, 12, alpha)),
                          Expanded(child: _bar(64, 12, alpha)),
                          Expanded(child: _bar(64, 12, alpha)),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _bar(double width, double height, double alpha) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: alpha),
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }
}

String _trimNumber(double value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value.toStringAsFixed(1);
}
