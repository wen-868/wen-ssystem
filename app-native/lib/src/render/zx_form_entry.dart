/// ZXForm 功能/表单入口页（对齐 H5 `pages/functions/functions.vue` 的开单入口）
///
/// 登录成功后的工作台入口：四大开单入口（销售开单/采购开单/收付款/退货单）
/// 与扩展表单族（采购入库/付款单/采购退货/库存调整盘点/客户会员/供应商）。
/// 点击均进入同一 `ZxFormView` 渲染器，只是 formKey/variant 不同。

import 'package:material_ui/material_ui.dart';

import '../api/zx_api_client.dart';
import '../api/zx_master_api.dart';
import '../api/zx_shell_api.dart';
import '../sync/sync_service.dart';
import 'zx_form_primitives.dart';
import 'zx_doc_page.dart';
import 'zx_member_detail_page.dart';
import 'zx_product_detail_page.dart';
import 'zx_supplier_detail_page.dart';
import 'zx_form_view.dart';
import 'zx_theme.dart';

class ZxFormEntryPage extends StatefulWidget {
  const ZxFormEntryPage({Key? key, this.onSessionExpired, this.onNavigate})
      : super(key: key);

  /// 商品详情等子页 401 时回到登录页的收口回调（主壳真实入口注入）。
  final VoidCallback? onSessionExpired;

  /// 主壳统一导航（原生路由优先，长尾功能转受控 H5 路由）。
  final void Function(String path)? onNavigate;

  @override
  State<ZxFormEntryPage> createState() => _ZxFormEntryPageState();
}

class _ZxFormEntryPageState extends State<ZxFormEntryPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _keyword = '';

  static const List<_Entry> _quickEntries = [
    _Entry('销售开单', Icons.point_of_sale, 'sale.create', null,
        docKey: 'sale_order'),
    _Entry('采购开单', Icons.shopping_cart, 'purchase.create', null,
        docKey: 'pur_order'),
    _Entry('收付款', Icons.payments, 'finance.receipt', null,
        docKey: 'sale_receipt'),
    _Entry('退货单', Icons.assignment_return, 'sale.return', null,
        docKey: 'sale_return'),
  ];

  static const List<_Entry> _hotEntries = [
    _Entry('订单管理', Icons.receipt_long, 'native.orders', null,
        route: '/pages/orders/orders'),
    _Entry('会员管理', Icons.people_alt, 'h5.member-list', null,
        route: '/pages-sub/marketing/member/member-list'),
    _Entry('供应商管理', Icons.storefront, 'h5.suppliers', null,
        route: '/pages-sub/product/suppliers/suppliers'),
    _Entry('库存管理', Icons.warehouse, 'h5.inventory', null,
        route: '/pages-sub/product/inventory/inventory'),
  ];

  static const List<_Entry> _moreEntries = [
    _Entry('采购入库', Icons.inventory, 'purchase.inbound', null,
        docKey: 'pur_inbound'),
    _Entry('付款单', Icons.payment, 'finance.payment', null,
        docKey: 'pur_payment'),
    _Entry('销售退货', Icons.undo, 'sale.return', null, docKey: 'sale_return'),
    _Entry('采购退货', Icons.replay, 'purchase.return', null, docKey: 'pur_return'),
    _Entry('库存调整/盘点', Icons.fact_check, 'h5.stock-check', null,
        route: '/pages-sub/product/stock-check/stock-checks'),
    _Entry('客户/会员', Icons.person_add, 'party.master', 'customer'),
    _Entry('供应商', Icons.business, 'party.master', 'supplier'),
    _Entry('商品详情', Icons.inventory_2, 'product.archive', null),
  ];

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<_Entry> _filtered(List<_Entry> entries) {
    final keyword = _keyword.trim().toLowerCase();
    if (keyword.isEmpty) return entries;
    return entries
        .where((entry) =>
            entry.label.toLowerCase().contains(keyword) ||
            entry.formKey.toLowerCase().contains(keyword) ||
            (entry.docKey ?? '').toLowerCase().contains(keyword))
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    final quick = _filtered(_quickEntries);
    final hot = _filtered(_hotEntries);
    final more = _filtered(_moreEntries);
    final noMatch = _keyword.trim().isNotEmpty &&
        quick.isEmpty &&
        hot.isEmpty &&
        more.isEmpty;
    return Scaffold(
      backgroundColor: ZxColors.background,
      appBar: AppBar(
        backgroundColor: ZxColors.surface,
        foregroundColor: ZxColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: const Text(
          '功能',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: ZxColors.textPrimary,
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(12, 10, 12, 20 + bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildSearchBar(),
              const SizedBox(height: 10),
              _buildAllFunctionsEntry(context),
              if (noMatch)
                Padding(
                  padding: const EdgeInsets.only(top: 48),
                  child: Column(
                    children: [
                      const Icon(Icons.search_off,
                          size: 48, color: ZxColors.gray300),
                      const SizedBox(height: 10),
                      Text(
                        '未找到「${_keyword.trim()}」相关功能',
                        style: ZxText.caption.copyWith(color: ZxColors.gray500),
                      ),
                    ],
                  ),
                ),
              if (quick.isNotEmpty) ...[
                const SizedBox(height: 10),
                _buildCard(
                  title: '开单入口',
                  entries: quick,
                  onTap: (entry) => _openForm(context, entry),
                ),
              ],
              if (hot.isNotEmpty) ...[
                const SizedBox(height: 10),
                _buildCard(
                  title: '高频功能',
                  entries: hot,
                  onTap: (entry) => _openForm(context, entry),
                ),
              ],
              if (more.isNotEmpty) ...[
                const SizedBox(height: 10),
                _buildCard(
                  title: '其它表单',
                  entries: more,
                  onTap: (entry) => _openForm(context, entry),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAllFunctionsEntry(BuildContext context) {
    return ZxPressable(
      key: const ValueKey('function-entry-全部功能'),
      pressedScale: 0.985,
      onTap: () => Navigator.of(context).pushNamed(
        '/hybrid/route?route=${Uri.encodeQueryComponent('pages/functions/functions')}',
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 13, 12, 13),
        decoration: BoxDecoration(
          color: ZxColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: ZxColors.primary.withValues(alpha: 0.16)),
          boxShadow: const [
            BoxShadow(
                color: Color(0x08000000), blurRadius: 6, offset: Offset(0, 2)),
          ],
        ),
        child: const Row(
          children: [
            SizedBox(
              width: 42,
              height: 42,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: ZxColors.primarySoft,
                  borderRadius: BorderRadius.all(Radius.circular(12)),
                ),
                child: Icon(Icons.apps, size: 22, color: ZxColors.primary),
              ),
            ),
            SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '全部功能',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: ZxColors.textPrimary,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    '会员 · 库存 · 营销 · 财务 · 报表 · 系统设置',
                    style: TextStyle(fontSize: 12, color: ZxColors.gray500),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 20, color: ZxColors.gray400),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchBar() {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(999),
        boxShadow: const [
          BoxShadow(
            color: Color(0x08000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          const Icon(Icons.search, size: 18, color: ZxColors.gray400),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              key: const ValueKey('function-search-input'),
              controller: _searchCtrl,
              onChanged: (value) => setState(() => _keyword = value),
              style: ZxText.caption.copyWith(color: ZxColors.textPrimary),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: '搜索功能、订单、客户',
                hintStyle: ZxText.caption.copyWith(color: ZxColors.gray300),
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
    );
  }

  Widget _buildCard({
    required String title,
    required List<_Entry> entries,
    required void Function(_Entry) onTap,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
            color: Color(0x08000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 3,
                height: 12,
                decoration: BoxDecoration(
                  color: ZxColors.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 7),
              Text(
                title,
                style: ZxText.section.copyWith(color: ZxColors.gray500),
              ),
            ],
          ),
          const SizedBox(height: 8),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 4,
            mainAxisSpacing: 8,
            crossAxisSpacing: 4,
            childAspectRatio: 0.82,
            children: [
              for (final entry in entries)
                ZxPressable(
                  key: ValueKey('function-entry-${entry.label}'),
                  pressedScale: 0.97,
                  onTap: () => onTap(entry),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: ZxColors.primarySoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          entry.icon,
                          size: 22,
                          color: ZxColors.primary,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        entry.label,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: ZxColors.textPrimary,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openForm(BuildContext context, _Entry entry) async {
    final route = entry.route;
    if (route != null) {
      await _openRoute(context, route);
      return;
    }
    final docKey = entry.docKey;
    final isProduct = entry.formKey == 'product.archive';
    final api = ZxMasterApi(client: ZxSyncBootstrap.runtime.apiClient);
    if (docKey != null) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => ZxDocPage(docKey: docKey)),
      );
      return;
    }
    if (entry.formKey == 'party.master' && entry.variant == 'customer') {
      var id = 0;
      try {
        id = await api.fetchFirstMemberId();
      } on ZxApiException catch (e) {
        if (e.isUnauthorized) {
          // 真实入口收到 401：必须清原生会话（与其它页面一致），再回登录页；
          // 只跳登录页而不清会话会让重启后仍被会话恢复带回已失效状态。
          await ZxSyncBootstrap.auth.expireSession();
          widget.onSessionExpired?.call();
          return;
        }
      }
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ZxMemberDetailPage(
            memberId: id,
            isNew: id <= 0,
            api: api,
            authService: ZxSyncBootstrap.auth,
            onSessionExpired: widget.onSessionExpired,
          ),
        ),
      );
      return;
    }
    if (entry.formKey == 'party.master' && entry.variant == 'supplier') {
      var id = 0;
      try {
        id = await api.fetchFirstSupplierId();
      } on ZxApiException catch (e) {
        if (e.isUnauthorized) {
          // 真实入口收到 401：必须清原生会话（与其它页面一致），再回登录页；
          // 只跳登录页而不清会话会让重启后仍被会话恢复带回已失效状态。
          await ZxSyncBootstrap.auth.expireSession();
          widget.onSessionExpired?.call();
          return;
        }
      }
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ZxSupplierDetailPage(
            supplierId: id,
            isNew: id <= 0,
            api: api,
            authService: ZxSyncBootstrap.auth,
            onSessionExpired: widget.onSessionExpired,
          ),
        ),
      );
      return;
    }
    if (isProduct) {
      var productId = 0;
      try {
        final page = await ZxShellApi(client: ZxSyncBootstrap.runtime.apiClient)
            .fetchProducts(pageSize: 1);
        if (page.items.isNotEmpty) productId = page.items.first.spuId;
      } on ZxApiException catch (e) {
        if (e.isUnauthorized) {
          // 真实入口收到 401：必须清原生会话（与其它页面一致），再回登录页；
          // 只跳登录页而不清会话会让重启后仍被会话恢复带回已失效状态。
          await ZxSyncBootstrap.auth.expireSession();
          widget.onSessionExpired?.call();
          return;
        }
      }
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ZxProductDetailPage(
            productId: '$productId',
            api: api,
            authService: ZxSyncBootstrap.auth,
            onSessionExpired: widget.onSessionExpired,
          ),
        ),
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ZxFormView(
          formKey: entry.formKey,
          variant: entry.variant,
          titleOverride: entry.label,
        ),
      ),
    );
  }

  Future<void> _openRoute(BuildContext context, String path) async {
    final callback = widget.onNavigate;
    if (callback != null) {
      callback(path);
      return;
    }
    if (path == '/pages/orders/orders') {
      await Navigator.of(context).pushNamed(path);
      return;
    }
    final route = path.startsWith('/') ? path.substring(1) : path;
    await Navigator.of(context).pushNamed(
      '/hybrid/route?route=${Uri.encodeQueryComponent(route)}',
    );
  }
}

class _Entry {
  final String label;
  final IconData icon;
  final String formKey;
  final String? variant;
  final String? docKey;
  final String? route;

  const _Entry(this.label, this.icon, this.formKey, this.variant,
      {this.docKey, this.route});
}
