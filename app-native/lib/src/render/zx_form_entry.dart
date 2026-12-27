/// ZXForm 功能中心页（对齐 H5 `pages/functions/functions.vue`）
///
/// 原生页面：开单入口、高频功能、数据·工具、全部功能分组与 H5 同源；
/// 开单/订单/客户/供应商/商品详情等原生核心页走原生页面，其余入口走受控 H5 路由。

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/zx_auth_service.dart';
import '../api/zx_api_client.dart';
import '../api/zx_master_api.dart';
import '../api/zx_shell_api.dart';
import '../sync/sync_service.dart';
import 'zx_doc_page.dart';
import 'zx_member_detail_page.dart';
import 'zx_product_detail_page.dart';
import 'zx_supplier_detail_page.dart';
import 'zx_theme.dart';

class ZxFormEntryPage extends StatefulWidget {
  const ZxFormEntryPage({
    Key? key,
    this.onSessionExpired,
    this.onNavigate,
    this.authService,
  }) : super(key: key);

  /// 401 时回到登录页的收口回调（主壳真实入口注入）。
  final VoidCallback? onSessionExpired;

  /// 主壳统一导航（原生路由优先，长尾功能转受控 H5 路由）。
  final void Function(String path)? onNavigate;

  /// 权限门来源；缺省时读取全局会话。
  final ZxAuthService? authService;

  @override
  State<ZxFormEntryPage> createState() => _ZxFormEntryPageState();
}

class _FnItem {
  final String label;
  final IconData icon;
  final String path;
  final String? sub;
  final bool hot;
  final bool tool;
  final bool inProfile;
  final String? formKey;
  final String? variant;
  final Color? tint;
  final List<String>? anyPermCodes;
  final List<String>? allPermCodes;

  const _FnItem(
    this.label,
    this.icon,
    this.path, {
    this.sub,
    this.hot = false,
    this.tool = false,
    this.inProfile = false,
    this.formKey,
    this.variant,
    this.tint,
    this.anyPermCodes,
    this.allPermCodes,
  });
}

class _FnGroup {
  final String title;
  final List<_FnItem> items;
  final bool admin;

  const _FnGroup(this.title, this.items, {this.admin = false});
}

class _ZxFormEntryPageState extends State<ZxFormEntryPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  ZxAuthService get _auth => widget.authService ?? ZxSyncBootstrap.auth;
  String _keyword = '';

  /// 与 H5 functions.vue quickEntries 同源：4 个开单分组页。
  static const List<_FnItem> _quickEntries = [
    _FnItem(
      '销售开单',
      Icons.shopping_cart_outlined,
      '/pages/sales/sales-create',
      anyPermCodes: ['sale-create-hold', 'sale-receipt-sub'],
    ),
    _FnItem(
      '采购开单',
      Icons.assignment_outlined,
      '/pages/sales/purchase-create',
      anyPermCodes: ['purchase-sub-order', 'purchase-sub-inbound'],
    ),
    _FnItem(
      '收付款',
      Icons.attach_money,
      '/pages/sales/settlement',
      tint: Color(0xFFDC2626),
      anyPermCodes: ['sale-receipt-sub', 'purchase-sub-payment'],
    ),
    _FnItem(
      '退货单',
      Icons.description_outlined,
      '/pages/sales/returns',
      anyPermCodes: ['purchase-sub-return', 'sale-create-hold'],
    ),
  ];

  /// 与 H5 config/function-menu.ts 同源（label/path/分组一致）。
  static const List<_FnGroup> _menuGroups = [
    _FnGroup('开单收银', [
      _FnItem(
          '销售开单', Icons.shopping_cart_outlined, '/pages/sales/sales-create'),
      _FnItem('单据管理', Icons.description_outlined, '/pages/orders/orders',
          hot: true),
    ]),
    _FnGroup('商品库存', [
      _FnItem('商品分类', Icons.grid_view_outlined,
          '/pages-sub/product/categories/categories'),
      _FnItem('价格管理', Icons.local_offer_outlined,
          '/pages-sub/product/price/price-manage'),
      _FnItem('批次管理', Icons.layers_outlined,
          '/pages-sub/product/batches/batch-list'),
      _FnItem('库存管理', Icons.view_in_ar_outlined,
          '/pages-sub/product/inventory/inventory',
          hot: true),
      _FnItem('库存预警', Icons.warning_amber_outlined,
          '/pages-sub/product/stock-warning/stock-warning',
          inProfile: true, allPermCodes: ['inventory:adjust']),
      _FnItem('盘点调拨', Icons.fact_check_outlined,
          '/pages-sub/product/stock-check/stock-checks',
          allPermCodes: ['inventory:create', 'inventory:adjust']),
      _FnItem('报损报益', Icons.description_outlined,
          '/pages-sub/finance/loss-gain/loss-gain-report',
          allPermCodes: ['inventory:adjust']),
    ]),
    _FnGroup('采购供应商', [
      _FnItem('采购订单', Icons.assignment_outlined,
          '/pages-sub/finance/purchase/orders',
          allPermCodes: ['purchase:create']),
      _FnItem('进货入库', Icons.inventory_outlined,
          '/pages-sub/finance/purchase/in-stock',
          allPermCodes: ['inventory:inbound']),
      _FnItem(
        '供应商管理',
        Icons.storefront_outlined,
        '/pages-sub/product/suppliers/suppliers',
        hot: true,
        tint: Color(0xFFDC2626),
      ),
    ]),
    _FnGroup('客户会员', [
      _FnItem('会员管理', Icons.group_outlined,
          '/pages-sub/marketing/member/member-list',
          hot: true),
      _FnItem('会员等级', Icons.workspace_premium_outlined,
          '/pages-sub/marketing/member-levels/member-levels'),
      _FnItem('积分管理', Icons.stars_outlined,
          '/pages-sub/marketing/points/points-detail'),
      _FnItem('储值卡', Icons.credit_card_outlined,
          '/pages-sub/marketing/stored-cards/stored-cards'),
      _FnItem('收货地址', Icons.location_on_outlined,
          '/pages-sub/marketing/member/address'),
    ]),
    _FnGroup('营销活动', [
      _FnItem('优惠券', Icons.confirmation_number_outlined,
          '/pages-sub/marketing/marketing/coupons',
          allPermCodes: ['marketing:create']),
      _FnItem('营销活动', Icons.campaign_outlined,
          '/pages-sub/marketing/marketing/activities',
          allPermCodes: ['marketing:create']),
      _FnItem('秒杀活动', Icons.flash_on_outlined,
          '/pages-sub/marketing/marketing/seckill-list'),
      _FnItem('拼团活动', Icons.group_work_outlined,
          '/pages-sub/marketing/marketing/group-buy-list'),
      _FnItem('砍价活动', Icons.gavel_outlined,
          '/pages-sub/marketing/marketing/bargain-list'),
      _FnItem('社区营销', Icons.diversity_3_outlined,
          '/pages-sub/marketing/marketing/community-activities'),
    ]),
    _FnGroup('财务对账', [
      _FnItem('收款管理', Icons.payments_outlined,
          '/pages-sub/finance/receipts/receipts'),
      _FnItem('应收账款', Icons.request_quote_outlined,
          '/pages-sub/finance/receivable/receivable'),
      _FnItem('收银对账', Icons.fact_check_outlined,
          '/pages-sub/finance/reconciliation/reconciliation',
          hot: true, inProfile: true, allPermCodes: ['report:finance']),
      _FnItem('费用支出', Icons.money_off_outlined,
          '/pages-sub/finance/finance/expenses'),
      _FnItem('对账单', Icons.receipt_outlined,
          '/pages-sub/finance/statements/statements'),
    ]),
    _FnGroup('数据分析 · 工具', [
      _FnItem('经营报表', Icons.bar_chart_outlined,
          '/pages-sub/finance/reports/reports',
          sub: '营业额、利润、趋势分析', tool: true),
      _FnItem('销售排行', Icons.signal_cellular_alt_outlined,
          '/pages-sub/finance/reports/sales-reports',
          sub: '商品销量TOP排行', tool: true, tint: Color(0xFF16A34A)),
      _FnItem('库存报表', Icons.inventory_outlined,
          '/pages-sub/finance/reports/inventory-reports',
          sub: '库存进销存分析', tool: true),
      _FnItem('采购报表', Icons.bar_chart_outlined,
          '/pages-sub/finance/reports/purchase-reports',
          sub: '采购进货分析', tool: true),
      _FnItem('客户报表', Icons.groups_outlined,
          '/pages-sub/finance/reports/customer-reports',
          sub: '客户消费分析', tool: true),
      _FnItem('财务报表', Icons.account_balance_wallet_outlined,
          '/pages-sub/finance/reports/finance-reports',
          sub: '收支利润分析', tool: true),
      _FnItem('溯源查询', Icons.access_time_outlined,
          '/pages-sub/product/trace/trace-query',
          sub: '商品来源与批次追踪', tool: true, tint: Color(0xFFD97706)),
    ]),
    _FnGroup(
        '门店组织',
        [
          _FnItem(
              '门店管理', Icons.store_outlined, '/pages-sub/admin/stores/stores',
              inProfile: true, hot: true),
          _FnItem(
              '员工管理', Icons.badge_outlined, '/pages-sub/admin/admin/employees',
              inProfile: true,
              allPermCodes: ['system:user:create', 'system:user:edit']),
          _FnItem('岗位管理', Icons.shield_outlined, '/pages-sub/admin/roles/roles',
              allPermCodes: ['system:role:create', 'system:role:edit']),
        ],
        admin: true),
    _FnGroup(
        '系统设置',
        [
          _FnItem('单据打印', Icons.print_outlined,
              '/pages-sub/admin/print/print-records',
              hot: true, inProfile: true),
          _FnItem('系统设置', Icons.settings_outlined,
              '/pages-sub/admin/settings/settings',
              inProfile: true),
          _FnItem(
              '操作日志', Icons.history, '/pages-sub/admin/system/operation-logs'),
          _FnItem('报表权限', Icons.verified_user_outlined,
              '/pages-sub/admin/report-permission/index'),
          _FnItem('更多功能', Icons.more_horiz_outlined,
              '/pages-sub/admin/more/more-functions'),
        ],
        admin: true),
  ];

  /// 原生核心入口（保留开单/客户/供应商/商品详情直达）。
  static const List<_FnItem> _nativeEntries = [
    _FnItem('采购入库', Icons.inventory_outlined,
        '/pages/sales/purchase-create?doc=pur_inbound'),
    _FnItem('付款单', Icons.payment_outlined,
        '/pages/sales/settlement?doc=pur_payment'),
    _FnItem(
        '销售退货', Icons.undo_outlined, '/pages/sales/returns?doc=sale_return'),
    _FnItem(
        '采购退货', Icons.replay_outlined, '/pages/sales/returns?doc=pur_return'),
    _FnItem('库存调整/盘点', Icons.fact_check_outlined,
        '/pages-sub/product/stock-check/stock-checks'),
    _FnItem('客户/会员', Icons.person_add_alt_1_outlined,
        '/pages-sub/marketing/member/member-detail',
        formKey: 'party.master', variant: 'customer'),
    _FnItem(
        '供应商', Icons.business_outlined, '/pages-sub/product/suppliers/detail',
        formKey: 'party.master', variant: 'supplier'),
    _FnItem(
        '商品详情', Icons.inventory_2_outlined, '/pages/products/product-detail',
        formKey: 'product.archive'),
  ];

  /// H5 homeGroups：剔除 inProfile 项，空分组去掉。
  static final List<_FnGroup> _homeGroups = _menuGroups
      .map((g) => _FnGroup(
            g.title,
            g.items.where((it) => !it.inProfile).toList(growable: false),
            admin: g.admin,
          ))
      .where((g) => g.items.isNotEmpty)
      .toList(growable: false);

  /// H5 hotActions：homeGroups 中的 hot 项，取前 8。
  static final List<_FnItem> _hotEntries = [
    for (final g in _homeGroups)
      for (final it in g.items)
        if (it.hot) it,
  ].take(8).toList(growable: false);

  /// H5 dataTools：homeGroups 中的 tool 项。
  static final List<_FnItem> _toolEntries = [
    for (final g in _homeGroups)
      for (final it in g.items)
        if (it.tool) it,
  ];

  /// H5 filteredGroups：剔除 tool / 高频 / 快捷入口已展示项后的完整分组。
  static final List<_FnGroup> _allGroups = () {
    final hotCodes = _hotEntries.map((e) => e.path).toSet();
    final quickPaths = _quickEntries.map((e) => e.path).toSet();
    const quickCoveredPaths = {
      '/pages-sub/finance/purchase/orders',
      '/pages-sub/finance/purchase/in-stock',
    };
    final result = <_FnGroup>[];
    for (final g in _homeGroups) {
      if (g.admin) continue;
      final items = g.items
          .where((it) =>
              !it.tool &&
              !hotCodes.contains(it.path) &&
              !quickPaths.contains(it.path) &&
              !quickCoveredPaths.contains(it.path))
          .toList(growable: false);
      if (items.isNotEmpty) result.add(_FnGroup(g.title, items));
    }
    return result;
  }();

  List<_FnItem> _permissionAllowed(List<_FnItem> items) {
    final user = _auth.state.user;
    if (user == null) return items;
    final held = user.permissions.toSet();
    return items.where((item) {
      final any = item.anyPermCodes;
      if (any != null && any.isNotEmpty && !any.any(held.contains)) {
        return false;
      }
      final all = item.allPermCodes;
      if (all != null && all.isNotEmpty && !all.every(held.contains)) {
        return false;
      }
      return true;
    }).toList(growable: false);
  }

  List<_FnGroup> _permissionAllowedGroups(List<_FnGroup> groups) {
    final result = <_FnGroup>[];
    for (final group in groups) {
      final items = _permissionAllowed(group.items);
      if (items.isNotEmpty) {
        result.add(_FnGroup(group.title, items, admin: group.admin));
      }
    }
    return result;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<_FnItem> _filterItems(List<_FnItem> items) {
    final key = _keyword.trim().toLowerCase();
    if (key.isEmpty) return items;
    return items
        .where((it) =>
            it.label.toLowerCase().contains(key) ||
            (it.sub ?? '').toLowerCase().contains(key))
        .toList(growable: false);
  }

  List<_FnGroup> _filterGroups(List<_FnGroup> groups) {
    final key = _keyword.trim().toLowerCase();
    if (key.isEmpty) return groups;
    final result = <_FnGroup>[];
    for (final g in groups) {
      final items = g.items
          .where((it) =>
              it.label.toLowerCase().contains(key) ||
              (it.sub ?? '').toLowerCase().contains(key))
          .toList(growable: false);
      if (items.isNotEmpty) result.add(_FnGroup(g.title, items));
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    final quick = _filterItems(_permissionAllowed(_quickEntries));
    final hot = _filterItems(_permissionAllowed(_hotEntries));
    final tools = _filterItems(_permissionAllowed(_toolEntries));
    final groups = _filterGroups(_permissionAllowedGroups(_allGroups));
    final natives = _filterItems(_nativeEntries);
    final noMatch = _keyword.trim().isNotEmpty &&
        quick.isEmpty &&
        hot.isEmpty &&
        tools.isEmpty &&
        groups.isEmpty &&
        natives.isEmpty;
    return Scaffold(
      backgroundColor: ZxColors.background,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.only(bottom: 20 + bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildPageHeader(),
              _buildSearchBar(),
              if (noMatch)
                _buildEmptyState()
              else ...[
                if (quick.isNotEmpty) _buildQuickCard(quick),
                if (hot.isNotEmpty) _buildGridCard(title: '高频功能', items: hot),
                if (tools.isNotEmpty)
                  _buildSection(title: '数据 · 工具', items: tools),
                for (final g in groups)
                  _buildSection(title: g.title, items: g.items),
                if (natives.isNotEmpty)
                  _buildSection(title: '其它表单', items: natives),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPageHeader() {
    return Container(
      height: 45.76,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: ZxColors.surface,
        border: Border(bottom: BorderSide(color: ZxColors.black06, width: 1)),
      ),
      child: const Text(
        '功能',
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: ZxColors.textPrimary,
        ),
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14.56, 12.48, 14.56, 10.4),
      child: Container(
        height: 41.6,
        padding: const EdgeInsets.symmetric(horizontal: 14.56),
        decoration: BoxDecoration(
          color: ZxColors.surface,
          borderRadius: BorderRadius.circular(20.8),
          border: Border.all(color: ZxColors.gray100, width: 0.52),
          boxShadow: const [
            BoxShadow(
                color: Color(0x08000000), blurRadius: 4, offset: Offset(0, 1)),
          ],
        ),
        child: Row(
          children: [
            const Icon(Icons.search, size: 16.64, color: ZxColors.gray400),
            const SizedBox(width: 8.32),
            Expanded(
              child: TextField(
                key: const ValueKey('function-search-input'),
                controller: _searchCtrl,
                onChanged: (value) => setState(() => _keyword = value),
                style: const TextStyle(
                    fontSize: 15.6, color: ZxColors.textPrimary),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: '搜索功能、订单、客户',
                  hintStyle: TextStyle(fontSize: 15.6, color: ZxColors.gray300),
                ),
              ),
            ),
            if (_keyword.isNotEmpty)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  _searchCtrl.clear();
                  setState(() => _keyword = '');
                },
                child: const Padding(
                  padding: EdgeInsets.only(left: 6),
                  child: Icon(Icons.close, size: 16, color: ZxColors.gray400),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12.48, 20.8, 12.48, 0),
      padding: const EdgeInsets.symmetric(horizontal: 8.32, vertical: 41.6),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(16.64),
        border: Border.all(color: ZxColors.black06, width: 0.52),
        boxShadow: const [
          BoxShadow(
              color: Color(0x0A000000),
              blurRadius: 12.48,
              offset: Offset(0, 4.16)),
          BoxShadow(
              color: Color(0x08000000),
              blurRadius: 3.12,
              offset: Offset(0, 1.04)),
        ],
      ),
      child: Text(
        '未找到「${_keyword.trim()}」相关功能',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 15.6, color: ZxColors.gray500),
      ),
    );
  }

  Widget _buildSectionHead(String title) {
    return Row(
      children: [
        Container(
          width: 4.16,
          height: 14.56,
          decoration: BoxDecoration(
            color: ZxColors.primary,
            borderRadius: BorderRadius.circular(2.08),
          ),
        ),
        const SizedBox(width: 7.28),
        Text(
          title,
          style: const TextStyle(
            fontSize: 15.6,
            fontWeight: FontWeight.w600,
            color: ZxColors.textPrimary,
          ),
        ),
      ],
    );
  }

  BoxDecoration _cardDecoration() {
    return BoxDecoration(
      color: ZxColors.surface,
      borderRadius: BorderRadius.circular(20.8),
      border: Border.all(color: ZxColors.black06, width: 0.52),
      boxShadow: const [
        BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 12.48,
            offset: Offset(0, 4.16)),
        BoxShadow(
            color: Color(0x08000000),
            blurRadius: 3.12,
            offset: Offset(0, 1.04)),
      ],
    );
  }

  Widget _buildQuickCard(List<_FnItem> items) {
    final rows = <Widget>[];
    for (var i = 0; i < items.length; i += 4) {
      final chunk =
          items.sublist(i, i + 4 > items.length ? items.length : i + 4);
      final cells = <Widget>[];
      for (var j = 0; j < 4; j++) {
        if (j > 0) cells.add(const SizedBox(width: 4.16));
        cells.add(Expanded(
          child: j < chunk.length
              ? _FnCardIn(child: _quickItem(chunk[j]), index: j)
              : const SizedBox(),
        ));
      }
      rows.add(Row(children: cells));
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(12.48, 12.48, 12.48, 0),
      padding: const EdgeInsets.fromLTRB(16.64, 18.72, 16.64, 8.32),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSectionHead('开单入口'),
          const SizedBox(height: 12.48),
          ...rows,
        ],
      ),
    );
  }

  Widget _quickItem(_FnItem item) {
    return _FnPressable(
      key: ValueKey('function-entry-${item.label}'),
      pressedScale: 1,
      pressedBackground: const Color(0x08000000),
      borderRadius: BorderRadius.circular(12.48),
      onTap: () => _openItem(item),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4.16, 8.32, 4.16, 10.4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 39.52,
              height: 39.52,
              child: Icon(item.icon, size: 22.88, color: _quickColor(item)),
            ),
            const SizedBox(height: 8.32),
            Text(
              item.label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.52,
                fontWeight: FontWeight.w500,
                color: ZxColors.textPrimary,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _quickColor(_FnItem item) {
    return item.tint ?? ZxColors.primary;
  }

  Widget _buildGridCard({required String title, required List<_FnItem> items}) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12.48, 12.48, 12.48, 0),
      padding: const EdgeInsets.fromLTRB(10.4, 20.8, 10.4, 20.8),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8.32),
            child: _buildSectionHead(title),
          ),
          const SizedBox(height: 4.16),
          _tileGrid(
            items,
            iconBoxSize: 45.76,
            iconSize: 20.8,
            radius: 12.48,
            rowPadding: 0,
            itemVerticalPadding: 12.48,
            labelGap: 10.4,
            animate: true,
          ),
        ],
      ),
    );
  }

  Widget _buildSection({required String title, required List<_FnItem> items}) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12.48, 12.48, 12.48, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4.16, 0, 4.16, 10.4),
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 15.6,
                fontWeight: FontWeight.w600,
                color: ZxColors.textPrimary,
              ),
            ),
          ),
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 10.4, vertical: 14.56),
            decoration: _cardDecoration(),
            child: _tileGrid(
              items,
              iconBoxSize: 39.52,
              iconSize: 21.84,
              radius: 16.64,
              rowPadding: 7.28,
              itemVerticalPadding: 3.12,
              labelGap: 6.24,
              animate: true,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tileGrid(
    List<_FnItem> items, {
    required double iconBoxSize,
    required double iconSize,
    required double radius,
    required double rowPadding,
    required double itemVerticalPadding,
    required double labelGap,
    required bool animate,
  }) {
    final rows = <Widget>[];
    for (var i = 0; i < items.length; i += 4) {
      final chunk =
          items.sublist(i, i + 4 > items.length ? items.length : i + 4);
      rows.add(Padding(
        padding: EdgeInsets.symmetric(vertical: rowPadding),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var index = 0; index < chunk.length; index++)
              Expanded(
                child: _maybeCardIn(
                  animate,
                  index: i + index,
                  child: _tile(
                    chunk[index],
                    iconBoxSize: iconBoxSize,
                    iconSize: iconSize,
                    radius: radius,
                    verticalPadding: itemVerticalPadding,
                    labelGap: labelGap,
                  ),
                ),
              ),
            for (var j = chunk.length; j < 4; j++)
              const Expanded(child: SizedBox()),
          ],
        ),
      ));
    }
    return Column(children: rows);
  }

  Widget _tile(
    _FnItem item, {
    required double iconBoxSize,
    required double iconSize,
    required double radius,
    required double verticalPadding,
    required double labelGap,
  }) {
    return _FnPressable(
      key: ValueKey('function-entry-${item.label}'),
      pressedScale: radius >= 16 ? 1 : 0.94,
      pressedOpacity: radius >= 16 ? 0.7 : 1,
      onTap: () => _openItem(item),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: 2,
          vertical: verticalPadding,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: iconBoxSize,
              height: iconBoxSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ZxColors.primarySoft,
                borderRadius: BorderRadius.circular(radius),
              ),
              child: Icon(
                item.icon,
                size: iconSize,
                color: item.tint ?? ZxColors.primary,
              ),
            ),
            SizedBox(height: labelGap),
            Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13.52,
                fontWeight: FontWeight.w500,
                color: ZxColors.textPrimary,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _maybeCardIn(
    bool enabled, {
    required int index,
    required Widget child,
  }) {
    if (!enabled) return child;
    return _FnCardIn(index: index, child: child);
  }

  Future<void> _openItem(_FnItem item) async {
    final api = ZxMasterApi(client: ZxSyncBootstrap.runtime.apiClient);
    if (item.formKey == 'party.master' && item.variant == 'customer') {
      var id = 0;
      try {
        id = await api.fetchFirstMemberId();
      } on ZxApiException catch (e) {
        if (e.isUnauthorized) {
          await ZxSyncBootstrap.auth.expireSession();
          widget.onSessionExpired?.call();
          return;
        }
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ZxMemberDetailPage(
            memberId: id,
            isNew: id <= 0,
            api: api,
            authService: _auth,
            onSessionExpired: widget.onSessionExpired,
          ),
        ),
      );
      return;
    }
    if (item.formKey == 'party.master' && item.variant == 'supplier') {
      var id = 0;
      try {
        id = await api.fetchFirstSupplierId();
      } on ZxApiException catch (e) {
        if (e.isUnauthorized) {
          await ZxSyncBootstrap.auth.expireSession();
          widget.onSessionExpired?.call();
          return;
        }
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ZxSupplierDetailPage(
            supplierId: id,
            isNew: id <= 0,
            api: api,
            authService: _auth,
            onSessionExpired: widget.onSessionExpired,
          ),
        ),
      );
      return;
    }
    if (item.formKey == 'product.archive') {
      var productId = 0;
      try {
        final page = await ZxShellApi(client: ZxSyncBootstrap.runtime.apiClient)
            .fetchProducts(pageSize: 1);
        if (page.items.isNotEmpty) productId = page.items.first.spuId;
      } on ZxApiException catch (e) {
        if (e.isUnauthorized) {
          await ZxSyncBootstrap.auth.expireSession();
          widget.onSessionExpired?.call();
          return;
        }
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ZxProductDetailPage(
            productId: '$productId',
            api: api,
            authService: _auth,
            onSessionExpired: widget.onSessionExpired,
          ),
        ),
      );
      return;
    }
    final callback = widget.onNavigate;
    if (callback != null) {
      callback(item.path);
      return;
    }
    await _openFallback(item.path);
  }

  Future<void> _openFallback(String path) async {
    final uri = Uri.tryParse(path);
    final clean = uri?.path ?? path;
    final query = uri?.queryParameters ?? const <String, String>{};
    final docKeys = <String, String>{
      '/pages/sales/sales-create': 'sale_order',
      '/pages/sales/purchase-create': 'pur_order',
      '/pages/sales/settlement': 'sale_receipt',
      '/pages/sales/returns': 'sale_return',
    };
    var docKey = docKeys[clean];
    if (clean == '/pages/sales/settlement' && query['doc'] == 'pur_payment') {
      docKey = 'pur_payment';
    } else if (clean == '/pages/sales/purchase-create' &&
        query['doc'] == 'pur_inbound') {
      docKey = 'pur_inbound';
    } else if (clean == '/pages/sales/returns' &&
        query['doc'] == 'pur_return') {
      docKey = 'pur_return';
    }
    if (docKey != null) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => ZxDocPage(docKey: docKey!)),
      );
      return;
    }
    if (clean == '/pages/orders/orders') {
      await Navigator.of(context).pushNamed(clean);
      return;
    }
    final route = path.startsWith('/') ? path.substring(1) : path;
    await Navigator.of(context).pushNamed(
      '/hybrid/route?route=${Uri.encodeQueryComponent(route)}',
    );
  }
}

/// H5 functions.vue 的按压反馈：快捷项背景、宫格缩放 .94、工具项透明度 .7。
class _FnPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;
  final double pressedOpacity;
  final Color? pressedBackground;
  final BorderRadius? borderRadius;

  const _FnPressable({
    Key? key,
    required this.child,
    this.onTap,
    this.pressedScale = 1,
    this.pressedOpacity = 1,
    this.pressedBackground,
    this.borderRadius,
  }) : super(key: key);

  @override
  State<_FnPressable> createState() => _FnPressableState();
}

class _FnPressableState extends State<_FnPressable> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? widget.onTap : null,
      onTapDown: enabled ? (_) => _setPressed(true) : null,
      onTapUp: enabled ? (_) => _setPressed(false) : null,
      onTapCancel: enabled ? () => _setPressed(false) : null,
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1,
        duration: const Duration(milliseconds: ZxMotion.micro),
        curve: ZxMotion.easeOut,
        child: AnimatedOpacity(
          opacity: _pressed ? widget.pressedOpacity : 1,
          duration: const Duration(milliseconds: ZxMotion.micro),
          curve: ZxMotion.easeOut,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: ZxMotion.micro),
            curve: ZxMotion.easeOut,
            decoration: BoxDecoration(
              color: _pressed && widget.pressedBackground != null
                  ? widget.pressedBackground
                  : Colors.transparent,
              borderRadius: widget.borderRadius,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// H5 zxCardIn：280ms 上浮 8px + 淡入，列表项 30ms 错峰。
class _FnCardIn extends StatefulWidget {
  final Widget child;
  final int index;

  const _FnCardIn({Key? key, required this.child, this.index = 0})
      : super(key: key);

  @override
  State<_FnCardIn> createState() => _FnCardInState();
}

class _FnCardInState extends State<_FnCardIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  Timer? _delay;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    final delayMs = widget.index.clamp(0, 8) * 30;
    _delay = Timer(Duration(milliseconds: delayMs), () {
      if (mounted) _ctrl.forward();
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final anim = CurvedAnimation(
      parent: _ctrl,
      curve: const Cubic(0.22, 1.0, 0.36, 1.0),
    );
    return AnimatedBuilder(
      animation: anim,
      child: widget.child,
      builder: (_, child) => Opacity(
        opacity: 0.35 + 0.65 * anim.value,
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - anim.value)),
          child: child,
        ),
      ),
    );
  }
}
