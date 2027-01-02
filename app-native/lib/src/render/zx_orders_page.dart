/// 原生「订单管理」页（对齐当前主仓 H5 `app-mobile/src/pages/orders/orders.vue`）
///
/// 页头筛选胶囊 / 三大分类与子标签 / 搜索 300ms 防抖 / 筛选面板（多选 OR、组间 AND）/
/// 日期分节卡片 / 统一流转步骤链 / 空态 / 加载更多 / 下拉刷新 / 详情跳转返回刷新。

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/zx_api_client.dart';
import '../api/zx_auth_service.dart';
import '../api/zx_trade_api.dart';
import '../api/zx_order_api.dart';
import '../form/doc_flow_stage_store.dart';
import '../form/form_controller.dart';
import '../form/order_manage_data.dart';
import '../form/sale_fulfillment_state.dart';
import '../sync/sync_service.dart';
import 'zx_doc_page.dart';
import 'zx_form_primitives.dart';
import 'zx_page_header.dart';
import 'zx_theme.dart';

class _OrderCatDef {
  final String key;
  final String name;
  final String mode; // doc | channel
  final List<(String, String)> options;

  const _OrderCatDef(this.key, this.name, this.mode, this.options);
}

class ZxOrdersPage extends StatefulWidget {
  final VoidCallback? onBack;
  final int pageSize;
  final ZxOrderApi? api;
  final ZxAuthService? authService;
  final VoidCallback? onSessionExpired;

  const ZxOrdersPage({
    Key? key,
    this.onBack,
    this.pageSize = 20,
    this.api,
    this.authService,
    this.onSessionExpired,
  }) : super(key: key);

  @override
  State<ZxOrdersPage> createState() => _ZxOrdersPageState();
}

class _ZxOrdersPageState extends State<ZxOrdersPage>
    with TickerProviderStateMixin {
  static const List<_OrderCatDef> _cats = [
    _OrderCatDef('store', '门店销售单据', 'doc', [
      ('sale_bill', '销售单'),
      ('sale_return', '销售退货'),
      ('sale_receipt', '收款单'),
    ]),
    _OrderCatDef('instant', '即时零售单据', 'channel', [
      ('jd', '京东秒送'),
      ('mt', '美团'),
      ('ele', '饿了么'),
    ]),
    _OrderCatDef('purchase', '采购单据', 'doc', [
      ('purchase_order', '采购单'),
      ('purchase_return', '采购退货'),
      ('purchase_payment', '付款单'),
    ]),
  ];

  static const List<(String, String, List<String>)> _statusTags = [
    ('unpaid', '待收款', ['UNPAID', 'PENDING_PAYMENT']),
    ('paid', '已收款', ['PAID']),
    ('pending', '待确认', ['PENDING']),
    ('confirmed', '已确认', ['CONFIRMED', 'ACCEPTED', 'APPROVED']),
    ('completed', '已完成', ['COMPLETED']),
  ];

  static const List<(String, String)> _attrTags = [
    ('retail', '零售'),
    ('wholesale', '批发'),
    ('store', '门店'),
  ];

  static const List<(String, String)> _instantPlatforms = [
    ('jd', '京东秒送'),
    ('mt', '美团'),
    ('ele', '饿了么'),
  ];

  static const Map<String, String> _docFull = {
    'sale_bill': '销售单',
    'sale_return': '销售退货',
    'sale_receipt': '收款单',
    'purchase_order': '采购单',
    'purchase_return': '采购退货',
    'purchase_payment': '付款单',
  };

  static const Map<String, String> _docDetailType = {
    'sale_return': 'sale_return',
    'sale_receipt': 'sale_receipt',
    'purchase_order': 'purchase_order',
    'purchase_return': 'purchase_return',
    'purchase_payment': 'purchase_payment',
  };

  static const Map<String, String> _docDetailKey = {
    'sale_return': 'sale_return',
    'sale_receipt': 'sale_receipt',
    'purchase_order': 'pur_order',
    'purchase_return': 'pur_return',
    'purchase_payment': 'pur_payment',
  };

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final GlobalKey _filterContentKey = GlobalKey();
  final Object _filterTapGroup = Object();
  double _filterContentHeight = 0;
  late final AnimationController _filterCtrl;
  Timer? _searchTimer;

  String _activeCat = 'store';
  String _activeType = '';
  String _activeChannel = '';
  final List<String> _activeStatusTags = [];
  final List<String> _activeAttrTags = [];
  String _keyword = '';
  bool _filterOpen = false;
  List<ZxOrderManageItem> _orderList = [];
  bool _loading = false;
  bool _loadingMore = false;
  bool _noMore = false;
  int _page = 1;
  int _requestSeq = 0;
  String? _errorMessage;
  bool _loadMoreFailed = false;
  bool _sessionHandling = false;

  late final ZxOrderApi _api =
      widget.api ?? ZxOrderApi(client: ZxSyncBootstrap.runtime.apiClient);
  late final ZxAuthService _auth = widget.authService ?? ZxSyncBootstrap.auth;
  late final ZxTradeApi _tradeApi = ZxTradeApi(client: _api.client);

  _OrderCatDef get _activeCatDef =>
      _cats.firstWhere((c) => c.key == _activeCat);

  List<(String, String)> get _activeCatTypes => _activeCatDef.mode == 'channel'
      ? _instantPlatforms
      : _activeCatDef.options;

  int get _activeFilterCount =>
      _activeStatusTags.length + _activeAttrTags.length;

  @override
  void initState() {
    super.initState();
    _filterCtrl = AnimationController(
      vsync: this,
      duration: ZxThemeCenter.tokens.motion.enter,
    );
    _scrollCtrl.addListener(_onScroll);
    _loading = true;
    _loadOrders(replace: true);
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _measureFilterContent());
  }

  void _measureFilterContent() {
    if (!mounted) return;
    final box =
        _filterContentKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final height = box.size.height;
    if ((height - _filterContentHeight).abs() > 0.5) {
      setState(() => _filterContentHeight = height);
    }
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    _filterCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 24) {
      _onLoadMore();
    }
  }

  String _errorText(ZxApiException e) {
    if (e.httpStatus == 403 || e.code == '403') return '无权限查看订单';
    final message = e.userMessage;
    if (message.isNotEmpty) return message;
    if (e.kind == ZxApiErrorKind.timeout) return '请求超时，请稍后重试';
    return '加载失败，请稍后重试';
  }

  Future<void> _handleSessionExpired() async {
    if (_sessionHandling) {
      // 并发/重复 401 去重：已收口过会话失效，只把当前加载态落到错误展示，不再清会话或回调。
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
          _errorMessage = '登录已失效，请重新登录';
        });
      }
      return;
    }
    _sessionHandling = true;
    try {
      await _auth.expireSession();
    } catch (_) {
      // expireSession 自身容错；这里兜底保证仍进入登录页收口。
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _loadingMore = false;
      _errorMessage = '登录已失效，请重新登录';
    });
    widget.onSessionExpired?.call();
  }

  Future<List<ZxOrderManageItem>> _loadPageData(int pageNo) {
    return _api.fetchOrderList(
      category: _activeCat,
      billType: _activeType,
      platform: _activeChannel,
      keyword: _keyword.trim(),
      page: pageNo,
      pageSize: widget.pageSize,
    );
  }

  Future<void> _loadOrders({required bool replace}) async {
    final seq = ++_requestSeq;
    setState(() {
      _loading = true;
      _errorMessage = null;
      _loadMoreFailed = false;
      if (replace) {
        _orderList = [];
        _page = 1;
        _noMore = false;
      }
    });
    try {
      final rows = await _loadPageData(_page);
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        if (replace) {
          _orderList = rows;
        } else {
          _orderList = [..._orderList, ...rows];
        }
        _noMore = rows.length < widget.pageSize;
        _loading = false;
        _errorMessage = null;
      });
    } on ZxApiException catch (e) {
      if (!mounted || seq != _requestSeq) return;
      if (e.isUnauthorized) {
        await _handleSessionExpired();
        return;
      }
      setState(() {
        _loading = false;
        _errorMessage = _errorText(e);
      });
    } catch (_) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _loading = false;
        _errorMessage = '加载失败，请稍后重试';
      });
    }
  }

  void _reload() {
    _page = 1;
    _noMore = false;
    _orderList = [];
    _loadOrders(replace: true);
  }

  Future<void> _onLoadMore() async {
    if (_loadingMore || _noMore || _loading || _loadMoreFailed) return;
    setState(() {
      _loadingMore = true;
      _loadMoreFailed = false;
    });
    final nextPage = _page + 1;
    try {
      final rows = await _loadPageData(nextPage);
      if (!mounted) return;
      setState(() {
        if (rows.isEmpty) {
          _noMore = true;
        } else {
          _page = nextPage;
          _orderList = [..._orderList, ...rows];
        }
        _loadingMore = false;
      });
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _handleSessionExpired();
        return;
      }
      setState(() {
        _loadingMore = false;
        _loadMoreFailed = true;
      });
      showZxToast(context, _errorText(e));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingMore = false;
        _loadMoreFailed = true;
      });
      showZxToast(context, '加载失败，请稍后重试');
    }
  }

  Future<void> _onPullDownRefresh() async {
    _page = 1;
    _noMore = false;
    await _loadOrders(replace: true);
  }

  void _onSearchInput(String value) {
    setState(() => _keyword = value);
    _searchTimer?.cancel();
    _searchTimer = Timer(ZxThemeCenter.tokens.motion.searchDebounce, _reload);
  }

  void _clearSearch() {
    _searchTimer?.cancel();
    _searchCtrl.clear();
    setState(() => _keyword = '');
    _reload();
  }

  void _switchCat(String key) {
    if (_activeCat == key) return;
    setState(() {
      _activeCat = key;
      _activeType = '';
      _activeChannel = '';
      _activeStatusTags.clear();
      _activeAttrTags.clear();
    });
    _reload();
  }

  void _switchType(String key) {
    setState(() {
      if (_activeCatDef.mode == 'doc') {
        _activeType = _activeType == key ? '' : key;
        _activeChannel = '';
      } else {
        _activeChannel = _activeChannel == key ? '' : key;
        _activeType = '';
      }
    });
    _reload();
  }

  void _toggleFilter() {
    setState(() => _filterOpen = !_filterOpen);
    if (_filterOpen) {
      _filterCtrl.forward();
    } else {
      _filterCtrl.reverse();
    }
  }

  void _closeFilterIfOpen() {
    if (!_filterOpen) return;
    setState(() => _filterOpen = false);
    _filterCtrl.reverse();
  }

  void _toggleStatus(String key) {
    setState(() {
      if (_activeStatusTags.contains(key)) {
        _activeStatusTags.remove(key);
      } else {
        _activeStatusTags.add(key);
      }
    });
  }

  void _toggleAttr(String key) {
    setState(() {
      if (_activeAttrTags.contains(key)) {
        _activeAttrTags.remove(key);
      } else {
        _activeAttrTags.add(key);
      }
    });
  }

  void _resetFilter() {
    setState(() {
      _activeStatusTags.clear();
      _activeAttrTags.clear();
    });
  }

  bool _matchAttr(ZxOrderManageItem item, String key) {
    if (key == 'retail') {
      if (item.billType.startsWith('purchase')) return false;
      return item.billType != 'sale_bill' ||
          (item.customerType ?? '').toUpperCase() != 'WHOLESALE';
    }
    if (key == 'wholesale') {
      if (item.billType.startsWith('purchase')) return true;
      return item.billType == 'sale_bill' &&
          (item.customerType ?? '').toUpperCase() == 'WHOLESALE';
    }
    if (key == 'store') {
      return item.billType == 'sale_bill' ||
          item.billType == 'sale_return' ||
          item.billType == 'sale_receipt';
    }
    return false;
  }

  List<ZxOrderManageItem> get _displayedOrders {
    var list = List<ZxOrderManageItem>.from(_orderList);
    final cat = _activeCatDef;
    if (cat.mode == 'doc') {
      final typeKeys = cat.options.map((e) => e.$1).toList();
      if (_activeType.isNotEmpty) {
        list = list.where((o) => o.billType == _activeType).toList();
      } else {
        list = list.where((o) => typeKeys.contains(o.billType)).toList();
      }
    } else {
      if (_activeChannel.isNotEmpty) {
        list = list.where((o) => o.platform == _activeChannel).toList();
      } else {
        list = list.where((o) => o.billType == 'instant').toList();
      }
    }
    if (_activeStatusTags.isNotEmpty) {
      final statuses = <String>{};
      for (final key in _activeStatusTags) {
        for (final tag in _statusTags) {
          if (tag.$1 == key) statuses.addAll(tag.$3);
        }
      }
      list = list
          .where((o) => statuses.contains((o.status).toUpperCase()))
          .toList();
    }
    if (_activeAttrTags.isNotEmpty) {
      list = list
          .where((o) => _activeAttrTags.any((k) => _matchAttr(o, k)))
          .toList();
    }
    return list;
  }

  List<(String, List<ZxOrderManageItem>)> _groupByDate(
      List<ZxOrderManageItem> orders) {
    final groups = <String, List<ZxOrderManageItem>>{};
    for (final o in orders) {
      final date = DateTime.tryParse(o.createdAt);
      final key = date == null ? '其他' : '${date.month}月${date.day}日';
      groups.putIfAbsent(key, () => []).add(o);
    }
    return groups.entries.map((e) => (e.key, e.value)).toList();
  }

  /// H5 `getDocFlowStage`：本机单据流转阶段（没有本地记录时返回 null）。
  int? _localStageOf(ZxOrderManageItem item) {
    if (item.billType == 'sale_bill') {
      return zxDocFlowStages.get('sale', item.billNo);
    }
    if (item.billType == 'purchase_order' ||
        item.billType == 'purchase_in_stock') {
      return zxDocFlowStages.get('purchase', item.billNo);
    }
    return null;
  }

  ZxOrderFlowInfo _flowInfo(ZxOrderManageItem item) {
    final s = item.status.toUpperCase();
    if (item.platform != null || item.billType == 'instant') {
      const steps = ['接单', '配送', '完成'];
      if (s == 'COMPLETED') {
        return const ZxOrderFlowInfo(steps, 3, '已完成');
      }
      if (s == 'DELIVERING') {
        return const ZxOrderFlowInfo(steps, 1, '配送中');
      }
      if (s == 'ACCEPTED') {
        return const ZxOrderFlowInfo(steps, 1, '待配送');
      }
      if (s == 'CANCELLED' || s == 'REFUNDING') {
        return ZxOrderFlowInfo(steps, 0, _statusText(s));
      }
      final text = _statusText(s);
      return ZxOrderFlowInfo(steps, 0, text.isEmpty ? '待接单' : text);
    }
    if (item.billType == 'sale_bill') {
      const steps = ['开单', '拣货录入', '配送', '收款'];
      final fulfillment = item.fulfillmentStatus.trim().toUpperCase();
      if (fulfillment.isNotEmpty && fulfillment != 'NOT_TRACKED') {
        final card = resolveZxSaleCardFlow(
          fulfillmentStatus: fulfillment,
          displayStatus: s,
        );
        return ZxOrderFlowInfo(steps, card.stage, card.label);
      }
      if (s == 'PAID' || s == 'COMPLETED') {
        return const ZxOrderFlowInfo(steps, 4, '已完成');
      }
      if (s == 'REJECTED' || s == 'DELIVERY_FAILED') {
        return const ZxOrderFlowInfo(steps, 2, '配送异常');
      }
      if (s == 'VOIDED' || s == 'CANCELLED') {
        return const ZxOrderFlowInfo(steps, 0, '已作废');
      }
      final local = _localStageOf(item);
      if (local != null && local < 4) {
        if (local == 0) return const ZxOrderFlowInfo(steps, 0, '待开单');
        if (local == 1) return const ZxOrderFlowInfo(steps, 1, '待拣货');
        if (local == 2) return const ZxOrderFlowInfo(steps, 2, '待配送');
        if (s == 'PARTIAL') return const ZxOrderFlowInfo(steps, 3, '部分收款');
        if (s == 'OVERDUE') return const ZxOrderFlowInfo(steps, 3, '已逾期');
        return const ZxOrderFlowInfo(steps, 3, '待收款');
      }
      if (s == 'PARTIAL') return const ZxOrderFlowInfo(steps, 3, '部分收款');
      if (s == 'OVERDUE') return const ZxOrderFlowInfo(steps, 3, '已逾期');
      if (s == 'SHARED') return const ZxOrderFlowInfo(steps, 3, '待收款');
      return const ZxOrderFlowInfo(steps, 1, '待拣货');
    }
    if (item.billType == 'sale_receipt') {
      const steps = ['提交收款', '收款完成'];
      final done = ['PAID', 'COMPLETED', 'SUCCESS', 'CONFIRMED'].contains(s);
      return ZxOrderFlowInfo(steps, done ? 2 : 0,
          done ? '已完成' : _statusText(s.isEmpty ? '待收款' : s));
    }
    if (item.billType == 'sale_return') {
      const steps = ['申请退货', '审核', '退款完成'];
      if (['COMPLETED', 'PAID', 'REFUNDED'].contains(s)) {
        return const ZxOrderFlowInfo(steps, 3, '已完成');
      }
      if (['REJECTED', 'VOIDED', 'CANCELLED'].contains(s)) {
        return ZxOrderFlowInfo(steps, 0, _statusText(s));
      }
      if (['APPROVED', 'CONFIRMED'].contains(s)) {
        return const ZxOrderFlowInfo(steps, 2, '待退款');
      }
      return ZxOrderFlowInfo(steps, 1, _statusText(s.isEmpty ? '待审核' : s));
    }
    if (item.billType == 'purchase_order' ||
        item.billType == 'purchase_in_stock') {
      const steps = ['采购单', '验收', '入库', '付款'];
      final warehouse = item.warehouseStatus.trim().toUpperCase();
      if (s == 'COMPLETED' || s == 'PAID') {
        return const ZxOrderFlowInfo(steps, 4, '已完成');
      }
      if (s == 'DRAFT') return const ZxOrderFlowInfo(steps, 0, '待提交');
      if (s == 'CANCELLED' || s == 'VOIDED') {
        return const ZxOrderFlowInfo(steps, 0, '已取消');
      }
      if (s == 'PENDING') return const ZxOrderFlowInfo(steps, 1, '待验收');
      if (['APPROVED', 'CONFIRMED', 'ACCEPTED'].contains(s)) {
        if (warehouse == 'FULL') {
          return const ZxOrderFlowInfo(steps, 3, '待付款');
        }
        if (warehouse == 'PARTIAL') {
          return const ZxOrderFlowInfo(steps, 2, '部分入库');
        }
        return const ZxOrderFlowInfo(steps, 2, '待入库');
      }
      final local = _localStageOf(item);
      if (local != null && local < 4) {
        if (local == 1) return const ZxOrderFlowInfo(steps, 1, '待验收');
        if (local == 2) return const ZxOrderFlowInfo(steps, 2, '待入库');
        return const ZxOrderFlowInfo(steps, 3, '待付款');
      }
      if (s == 'PARTIAL') return const ZxOrderFlowInfo(steps, 3, '部分入库');
      return ZxOrderFlowInfo(steps, 1, _statusText(s));
    }
    if (item.billType == 'purchase_return') {
      const steps = ['申请退货', '审核', '退款完成'];
      if (['COMPLETED', 'PAID', 'REFUNDED'].contains(s)) {
        return const ZxOrderFlowInfo(steps, 3, '已完成');
      }
      if (['REJECTED', 'VOIDED', 'CANCELLED'].contains(s)) {
        return ZxOrderFlowInfo(steps, 0, _statusText(s));
      }
      if (['APPROVED', 'CONFIRMED'].contains(s)) {
        return const ZxOrderFlowInfo(steps, 2, '待退款');
      }
      return ZxOrderFlowInfo(steps, 1, _statusText(s.isEmpty ? '待审核' : s));
    }
    if (item.billType == 'purchase_payment') {
      const steps = ['提交付款', '付款完成'];
      final done = ['PAID', 'COMPLETED', 'SUCCESS', 'CONFIRMED'].contains(s);
      return ZxOrderFlowInfo(steps, done ? 2 : 0,
          done ? '已完成' : _statusText(s.isEmpty ? '待付款' : s));
    }
    return ZxOrderFlowInfo(const ['处理中'], 0, _statusText(s));
  }

  String _statusText(String status) {
    final s = status.toUpperCase();
    switch (s) {
      case 'UNPAID':
      case 'PENDING_PAYMENT':
        return '待收款';
      case 'PAID':
        return '已收款';
      case 'PARTIAL':
        return '部分收款';
      case 'PENDING':
        return '待确认';
      case 'CONFIRMED':
      case 'APPROVED':
        return '已确认';
      case 'COMPLETED':
        return '已完成';
      case 'REJECTED':
        return '已驳回';
      case 'DELIVERY_FAILED':
        return '配送失败';
      case 'VOIDED':
        return '已作废';
      case 'ACCEPTED':
        return '待配送';
      case 'DELIVERING':
        return '配送中';
      case 'CANCELLED':
        return '已取消';
      case 'REFUNDING':
        return '退款中';
      default:
        return status.isEmpty ? '—' : status;
    }
  }

  String _statusBadgeClass(String status) {
    final s = status.toUpperCase();
    if ([
      'UNPAID',
      'PENDING_PAYMENT',
      'REFUNDING',
      'REJECTED',
      'DELIVERY_FAILED'
    ].contains(s)) {
      return 'danger';
    }
    if (['PAID', 'COMPLETED'].contains(s)) return 'paid';
    if (s == 'CONFIRMED') return 'confirmed';
    return 'pending';
  }

  String _displayStatusText(ZxOrderManageItem item) {
    final text = _flowInfo(item).text;
    return text.isEmpty ? _statusText(item.status) : text;
  }

  String _displayStatusClass(ZxOrderManageItem item) {
    final info = _flowInfo(item);
    if (item.billType == 'sale_bill' ||
        item.billType == 'purchase_order' ||
        item.billType == 'purchase_in_stock') {
      if (info.stage == 1 || info.stage == 2) return 'pending';
      if (info.stage == 4) return 'paid';
    }
    return _statusBadgeClass(item.status);
  }

  bool _isRedAmount(ZxOrderManageItem item) {
    final s = item.status.toUpperCase();
    return s == 'UNPAID' || s == 'PENDING_PAYMENT' || item.amount < 0;
  }

  String _chanText(ZxOrderManageItem item) {
    if ((item.platform ?? '').isNotEmpty) {
      for (final p in _instantPlatforms) {
        if (p.$1 == item.platform) return p.$2;
      }
      return '即时零售';
    }
    if (item.billType.startsWith('purchase')) {
      return _docFull[item.billType] ?? item.billType;
    }
    if (item.billType == 'sale_bill') {
      return (item.customerType ?? '').toUpperCase() == 'WHOLESALE'
          ? '门店批发'
          : '门店零售';
    }
    // H5 CHANNEL_LABEL：销售退货 / 收款单在列表渠道胶囊统一显示「门店零售」
    return '门店零售';
  }

  String _chanClass(ZxOrderManageItem item) {
    if ((item.platform ?? '').isNotEmpty) return 'instant';
    if (item.billType.startsWith('purchase')) return 'purchase';
    return 'store';
  }

  String _formatTime(String dateStr) {
    if (dateStr.isEmpty) return '';
    final d = DateTime.tryParse(dateStr);
    if (d == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.month}月${d.day}日 ${two(d.hour)}:${two(d.minute)}';
  }

  String? _recoveryHint(ZxOrderManageItem item) {
    final s = (item.status).toUpperCase();
    final ds = (item.deliveryStatus ?? '').toUpperCase();
    const failures = {'DELIVERY_FAILED', 'REJECTED'};
    if (!failures.contains(s) && !failures.contains(ds)) return null;
    if (item.retryEntry == 'store:manual-redeliver') {
      final reason = item.statusReason;
      return reason == null || reason.isEmpty
          ? '联系客服重新配送'
          : '联系客服重新配送（$reason）';
    }
    return '联系客服重新配送';
  }

  Future<void> _openDetail(ZxOrderManageItem item) async {
    if (item.billType == 'instant') {
      showZxToast(context, '该单据类型详情页即将开放');
      return;
    }
    final detailType = _docDetailType[item.billType];
    final detailKey = _docDetailKey[item.billType];
    if (item.billType != 'sale_bill' &&
        (detailType == null || detailKey == null)) {
      showZxToast(context, '该单据类型详情页即将开放');
      return;
    }
    final routeName = item.billType == 'sale_bill'
        ? '/pages-sub/order/sales/sale-detail?billNo=${Uri.encodeComponent(item.billNo)}'
        : '/pages-sub/order/document-detail?type=$detailType&billNo=${Uri.encodeComponent(item.billNo)}';
    await Navigator.of(context).push(
      ZxPageRoute<void>(
        settings: RouteSettings(name: routeName),
        builder: (_) => ZxDocPage(
          docKey: item.billType == 'sale_bill' ? 'sale_ticket' : detailKey!,
          detailMode: true,
          continueFlow:
              item.billType == 'sale_bill' || item.billType == 'purchase_order',
          billNo: item.billNo,
          api: _api,
          authService: _auth,
          tradeApi: _tradeApi,
          onSessionExpired: widget.onSessionExpired,
        ),
      ),
    );
    if (!mounted) return;
    _reload();
  }

  void _goBack() {
    if (widget.onBack != null) {
      widget.onBack!();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    final displayed = _displayedOrders;
    final groups = _groupByDate(displayed);
    final theme = ZxTheme.of(context);
    final card = theme.card;
    final motion = theme.motion;
    return Scaffold(
      backgroundColor: ZxTheme.of(context).pageChrome.pageBackground,
      body: SafeArea(
        top: false,
        bottom: false,
        child: _OrdersEnter(
          motionKey: 'page',
          duration: motion.enter,
          fromOpacity: 0.35,
          fromTranslateY: 0,
          child: Column(
            children: [
              _buildHeader(),
              _buildTopTabs(),
              _buildSubTabs(),
              _buildSearchBar(),
              _buildFilterPanel(),
              Expanded(
                child: RefreshIndicator(
                  color: ZxColors.primary,
                  backgroundColor: card.background,
                  onRefresh: _onPullDownRefresh,
                  child: ListView(
                    controller: _scrollCtrl,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding:
                        const EdgeInsets.fromLTRB(16.64, 4.16, 16.64, 24.96),
                    children: [
                      if (_loading && _orderList.isEmpty)
                        const SizedBox(height: 200)
                      else if (_errorMessage != null && _orderList.isEmpty)
                        _buildError(_errorMessage!)
                      else if (displayed.isEmpty)
                        _OrdersEnter(
                          motionKey: 'empty',
                          duration: motion.enter,
                          fromOpacity: 0.35,
                          fromTranslateY: 8,
                          child: _buildEmpty(),
                        )
                      else ...[
                        for (final group in groups) ...[
                          _OrdersEnter(
                            motionKey: 'section-${group.$1}',
                            duration: motion.enter,
                            fromOpacity: 0.35,
                            fromTranslateY: 8,
                            child: Container(
                              margin: const EdgeInsets.fromLTRB(
                                  4.16, 14.56, 4.16, 8.32),
                              child: Text(
                                '${group.$1} · 共 ${group.$2.length} 笔',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: ZxColors.gray400,
                                  letterSpacing: 0.52,
                                ),
                              ),
                            ),
                          ),
                          for (var i = 0; i < group.$2.length; i++)
                            _OrdersEnter(
                              motionKey: 'card-${group.$2[i].billNo}',
                              delay:
                                  i < 12 ? motion.stagger * i : Duration.zero,
                              duration: motion.enter,
                              fromOpacity: 0.35,
                              fromTranslateY: 8,
                              child: _buildCard(group.$2[i]),
                            ),
                        ],
                      ],
                      if (_orderList.isNotEmpty && _errorMessage == null)
                        _buildLoadMore(),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 20.8 + bottom),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final active = _filterOpen || _activeFilterCount > 0;
    final fg = active ? ZxColors.primary : ZxColors.gray600;
    return ZxPageHeader(
      key: const ValueKey('orders-header'),
      title: '订单管理',
      showBack: true,
      backKey: const ValueKey('orders-back'),
      onBack: _goBack,
      trailing: TapRegion(
        groupId: _filterTapGroup,
        onTapOutside: (_) => _closeFilterIfOpen(),
        child: ZxPressable(
          key: const ValueKey('orders-filter-button'),
          pressedScale: ZxTheme.of(context).motion.pressChip,
          onTap: _toggleFilter,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 13.52, vertical: 7.28),
                decoration: BoxDecoration(
                  color: active ? ZxColors.primarySoft : ZxColors.gray50,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: active ? const Color(0x382563EB) : ZxColors.gray100,
                    width: 0.5,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.filter_alt_outlined, size: 15.6, color: fg),
                    const SizedBox(width: 5.2),
                    Text(
                      '筛选',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ],
                ),
              ),
              if (_activeFilterCount > 0)
                Positioned(
                  top: -4.16,
                  right: -4.16,
                  child: _OrdersEnter(
                    motionKey: 'filter-badge',
                    duration: ZxTheme.of(context).motion.base,
                    fromOpacity: 0.5,
                    fromScale: 0.6,
                    fromTranslateY: 0,
                    child: Container(
                      key: const ValueKey('orders-filter-badge'),
                      constraints:
                          const BoxConstraints(minWidth: 15.6, minHeight: 15.6),
                      padding: const EdgeInsets.symmetric(horizontal: 4.16),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: ZxColors.danger,
                        borderRadius: BorderRadius.circular(8.32),
                      ),
                      child: Text(
                        '$_activeFilterCount',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          height: 1,
                        ),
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

  Widget _buildTopTabs() {
    final card = ZxTheme.of(context).card;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: card.background,
        border: Border(
          bottom: BorderSide(color: ZxColors.black04, width: 0.5),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12.48, vertical: 6.24),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const gap = 6.24;
          final maxTotal = 3 * 187.2 + 2 * gap;
          final totalWidth =
              constraints.maxWidth < maxTotal ? constraints.maxWidth : maxTotal;
          final itemWidth = (totalWidth - gap * 2) / 3;
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < _cats.length; i++) ...[
                if (i > 0) const SizedBox(width: gap),
                ZxPressable(
                  key: ValueKey('orders-cat-${_cats[i].key}'),
                  pressedScale: ZxTheme.of(context).motion.pressChip,
                  onTap: () => _switchCat(_cats[i].key),
                  child: Container(
                    width: itemWidth,
                    padding: const EdgeInsets.symmetric(vertical: 6.24),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _activeCat == _cats[i].key
                          ? ZxColors.primary
                          : ZxColors.gray50,
                      borderRadius: BorderRadius.circular(12.48),
                      border: Border.all(
                        color: _activeCat == _cats[i].key
                            ? ZxColors.primary
                            : Colors.transparent,
                        width: 0.5,
                      ),
                      boxShadow: _activeCat == _cats[i].key
                          ? const [
                              BoxShadow(
                                color: ZxColors.primary250,
                                blurRadius: 12.48,
                                offset: Offset(0, 4.16),
                              ),
                            ]
                          : null,
                    ),
                    child: Text(
                      _cats[i].name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: _activeCat == _cats[i].key
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: _activeCat == _cats[i].key
                            ? Colors.white
                            : ZxColors.gray400,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildSubTabs() {
    final types = _activeCatTypes;
    final current = _activeCatDef.mode == 'doc' ? _activeType : _activeChannel;
    final card = ZxTheme.of(context).card;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: card.background,
        border: Border(
          bottom: BorderSide(color: Color(0x0D000000), width: 0.5),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(12.48, 6.24, 12.48, 6.24),
      child: Row(
        children: [
          for (var i = 0; i < types.length; i++) ...[
            if (i > 0) const SizedBox(width: 8.32),
            Expanded(
              child: ZxPressable(
                key: ValueKey('orders-sub-${types[i].$1}'),
                pressedScale: ZxTheme.of(context).motion.pressChip,
                onTap: () => _switchType(types[i].$1),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 8.32, vertical: 6.24),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: current == types[i].$1
                        ? ZxColors.primarySoft
                        : ZxColors.gray50,
                    borderRadius: BorderRadius.circular(12.48),
                    border: Border.all(
                      color: current == types[i].$1
                          ? const Color(0x262563EB)
                          : Colors.transparent,
                      width: 0.5,
                    ),
                  ),
                  child: Text(
                    types[i].$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: current == types[i].$1
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: current == types[i].$1
                          ? ZxColors.primary
                          : ZxColors.gray500,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    final card = ZxTheme.of(context).card;
    return Container(
      color: card.background,
      padding: const EdgeInsets.fromLTRB(16.64, 10.4, 16.64, 4.16),
      child: Container(
        height: 39.52,
        padding: const EdgeInsets.symmetric(horizontal: 14.56),
        decoration: BoxDecoration(
          color: ZxColors.gray50,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          children: [
            Icon(Icons.search,
                size: 17.68, color: ZxColors.gray400.withValues(alpha: 0.5)),
            const SizedBox(width: 8.32),
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                textInputAction: TextInputAction.search,
                onChanged: _onSearchInput,
                onSubmitted: (_) {
                  _searchTimer?.cancel();
                  _reload();
                },
                style:
                    const TextStyle(fontSize: 15, color: ZxColors.textPrimary),
                decoration: const InputDecoration(
                  isCollapsed: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: '搜索订单号 / 客户 / 商品',
                  hintStyle: TextStyle(fontSize: 15, color: ZxColors.gray400),
                ),
              ),
            ),
            if (_keyword.isNotEmpty)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _clearSearch,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4.16),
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
          ],
        ),
      ),
    );
  }

  Widget _buildFilterPanel() {
    return AnimatedBuilder(
      animation: _filterCtrl,
      builder: (context, child) {
        // 对齐 H5：max-height 0→640rpx(332.8) 0.3s ease；实际高度为
        // min(内容高度, max-height)，opacity 0.22s ease 同步推进。
        final ease = ZxTheme.of(context).motion.easeCss;
        final maxHeight = ease.transform(_filterCtrl.value) * 332.8;
        final heightFactor = _filterContentHeight > 0
            ? (maxHeight / _filterContentHeight).clamp(0.0, 1.0)
            : ease.transform(_filterCtrl.value);
        final opacityT =
            Interval(0.0, 0.733, curve: ease).transform(_filterCtrl.value);
        return ClipRect(
          child: Align(
            key: const ValueKey('orders-filter-size'),
            alignment: Alignment.topCenter,
            heightFactor: heightFactor,
            child: Opacity(
              key: const ValueKey('orders-filter-opacity'),
              opacity: opacityT.clamp(0.0, 1.0),
              child: IgnorePointer(
                ignoring: !_filterOpen,
                child: child,
              ),
            ),
          ),
        );
      },
      child: TapRegion(
        groupId: _filterTapGroup,
        onTapOutside: (_) => _closeFilterIfOpen(),
        child: Container(
          key: _filterContentKey,
          decoration: BoxDecoration(
            color: ZxTheme.of(context).surface.popoverBackground,
            boxShadow: ZxTheme.of(context).card.compactShadow,
          ),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16.64, 14.56, 16.64, 16.64),
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: Color(0x0D000000), width: 0.5),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '筛选条件',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: ZxColors.textPrimary,
                        ),
                      ),
                    ),
                    GestureDetector(
                      key: const ValueKey('orders-filter-reset'),
                      behavior: HitTestBehavior.opaque,
                      onTap: _resetFilter,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                            vertical: 4.16, horizontal: 2.08),
                        child: Text(
                          '重置',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: ZxColors.primary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12.48),
                const Text(
                  '订单状态',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: ZxColors.gray400,
                    letterSpacing: 0.52,
                  ),
                ),
                const SizedBox(height: 8.32),
                Row(
                  children: [
                    for (var i = 0; i < _statusTags.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8.32),
                      Expanded(child: _statusChip(_statusTags[i])),
                    ],
                  ],
                ),
                const SizedBox(height: 12.48),
                const Text(
                  '属性',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: ZxColors.gray400,
                    letterSpacing: 0.52,
                  ),
                ),
                const SizedBox(height: 8.32),
                Wrap(
                  spacing: 8.32,
                  runSpacing: 8.32,
                  children: [
                    for (final tag in _attrTags) _attrChip(tag.$1, tag.$2),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statusChip((String, String, List<String>) tag) {
    final active = _activeStatusTags.contains(tag.$1);
    return ZxPressable(
      key: ValueKey('orders-status-${tag.$1}'),
      pressedScale: ZxTheme.of(context).motion.pressChip,
      onTap: () => _toggleStatus(tag.$1),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8.32),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? ZxColors.primarySoft : ZxColors.gray50,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? const Color(0x382563EB) : ZxColors.gray100,
            width: 0.5,
          ),
          boxShadow: active
              ? const [
                  BoxShadow(
                    color: ZxColors.primarySoft,
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? ZxColors.primary : ZxColors.gray400,
              ),
            ),
            const SizedBox(width: 6.24),
            Text(
              tag.$2,
              style: TextStyle(
                fontSize: 13,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? ZxColors.primary : ZxColors.gray500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _attrChip(String key, String label) {
    final active = _activeAttrTags.contains(key);
    return ZxPressable(
      key: ValueKey('orders-attr-$key'),
      pressedScale: ZxTheme.of(context).motion.pressChip,
      onTap: () => _toggleAttr(key),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 15.6, vertical: 8.32),
        decoration: BoxDecoration(
          color: active ? ZxColors.primarySoft : ZxColors.gray50,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? const Color(0x382563EB) : ZxColors.gray100,
            width: 0.5,
          ),
          boxShadow: active
              ? const [
                  BoxShadow(
                    color: ZxColors.primarySoft,
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 15,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? ZxColors.primary : ZxColors.gray500,
          ),
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20.8, vertical: 62.4),
      child: Column(
        children: [
          const Icon(
            Icons.check_circle_outline,
            size: 66.56,
            color: ZxColors.gray400,
          ),
          const SizedBox(height: 12.48),
          const Text(
            '没有找到匹配的订单',
            style: TextStyle(fontSize: 15, color: ZxColors.gray400),
          ),
        ],
      ),
    );
  }

  Widget _buildError(String message) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20.8, vertical: 54),
      child: Column(
        children: [
          const Icon(
            Icons.error_outline,
            size: 46,
            color: ZxColors.gray300,
          ),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, color: ZxColors.gray500),
          ),
          const SizedBox(height: 14),
          GestureDetector(
            key: const ValueKey('orders-retry'),
            behavior: HitTestBehavior.opaque,
            onTap: _reload,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 22),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ZxColors.primary,
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Text(
                '重试',
                style: TextStyle(fontSize: 14, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(ZxOrderManageItem item) {
    final card = ZxTheme.of(context).card;
    final flow = _flowInfo(item);
    final badgeClass = _displayStatusClass(item);
    final hint = _recoveryHint(item);
    final statusColors = _statusColors(badgeClass);
    final chanClass = _chanClass(item);
    final chanLabel = _chanText(item);
    final anchor = chanClass == 'instant'
        ? const Color(0xFFEA580C)
        : chanClass == 'purchase'
            ? const Color(0xFF16A34A)
            : const Color(0xFFD97706);
    return ZxPressable(
      key: ValueKey('orders-card-${item.billNo}'),
      pressedScale: ZxTheme.of(context).motion.pressCard,
      onTap: () => _openDetail(item),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8.32),
        padding: const EdgeInsets.fromLTRB(12.48, 11.44, 12.48, 10.4),
        decoration: zxCardDecoration(
          context,
          radius: card.compactRadius,
          bordered: false,
          shadow: card.compactShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.partyName.isEmpty ? '—' : item.partyName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: ZxColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6.24),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 7.28, vertical: 2.08),
                  decoration: BoxDecoration(
                    color: ZxColors.gray50,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 12.48,
                        height: 12.48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: anchor,
                          borderRadius: BorderRadius.circular(3.12),
                        ),
                        child: Text(
                          chanLabel.isEmpty ? '单' : chanLabel.substring(0, 1),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            height: 1,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4.16),
                      Text(
                        chanLabel,
                        style: const TextStyle(
                          fontSize: 13,
                          color: ZxColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6.24),
                Container(
                  margin: const EdgeInsets.only(left: 0),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 8.32, vertical: 2.08),
                  decoration: BoxDecoration(
                    color: statusColors.$1,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    _displayStatusText(item),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: statusColors.$2,
                    ),
                  ),
                ),
                if (hint != null) ...[
                  const SizedBox(width: 6.24),
                  Flexible(
                    child: Text(
                      hint,
                      style: const TextStyle(
                        fontSize: 13,
                        color: ZxColors.warning,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 5.2),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          item.billNo,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            color: ZxColors.gray400,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6.24),
                      Text(
                        _formatTime(item.createdAt),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w400,
                          color: ZxColors.gray400,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8.32),
                Text(
                  '¥',
                  style: TextStyle(
                    fontSize: 13.52,
                    fontWeight: FontWeight.w400,
                    color: _isRedAmount(item)
                        ? const Color(0xFFDC2626)
                        : ZxColors.textPrimary,
                  ),
                ),
                const SizedBox(width: 1.04),
                Text(
                  zxFormatMoney(item.amount),
                  style: TextStyle(
                    fontSize: 19.5,
                    fontWeight: FontWeight.w600,
                    color: _isRedAmount(item)
                        ? const Color(0xFFDC2626)
                        : ZxColors.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7.28),
            _FlowChain(
              steps: flow.steps,
              stage: flow.stage,
            ),
          ],
        ),
      ),
    );
  }

  (Color, Color) _statusColors(String badgeClass) {
    switch (badgeClass) {
      case 'paid':
        return (const Color(0xFFECFDF5), const Color(0xFF059669));
      case 'confirmed':
        return (ZxColors.primarySoft, ZxColors.primary);
      case 'danger':
        return (const Color(0xFFFEF2F2), const Color(0xFFDC2626));
      case 'pending':
      default:
        return (const Color(0xFFFFFBEB), const Color(0xFFD97706));
    }
  }

  Widget _buildLoadMore() {
    if (_loadingMore) {
      final theme = ZxTheme.of(context);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12.48),
        child: Column(
          children: [
            SizedBox(
              width: 16.64,
              height: 16.64,
              child: CircularProgressIndicator(
                strokeWidth: 1.56,
                color: ZxColors.primary,
                backgroundColor: theme.surface.trackBackground,
              ),
            ),
            const SizedBox(height: 4.16),
            const Text(
              '加载中...',
              style: TextStyle(fontSize: 13, color: ZxColors.gray300),
            ),
          ],
        ),
      );
    }
    if (_noMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12.48),
        child: Center(
          child: Text(
            '没有更多了',
            style: TextStyle(fontSize: 13, color: ZxColors.gray300),
          ),
        ),
      );
    }
    if (_loadMoreFailed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12.48),
        child: Center(
          child: GestureDetector(
            key: const ValueKey('orders-load-more-retry'),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              setState(() => _loadMoreFailed = false);
              _onLoadMore();
            },
            child: const Text(
              '加载失败，点击重试',
              style: TextStyle(fontSize: 13, color: ZxColors.primary),
            ),
          ),
        ),
      );
    }
    return const SizedBox(height: 24.96);
  }
}

class ZxOrderFlowInfo {
  final List<String> steps;
  final int stage;
  final String text;

  const ZxOrderFlowInfo(this.steps, this.stage, this.text);
}

class _FlowChain extends StatelessWidget {
  final List<String> steps;
  final int stage;

  const _FlowChain({required this.steps, required this.stage});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 7.28),
      padding: const EdgeInsets.fromLTRB(8.32, 6.24, 8.32, 5.2),
      decoration: BoxDecoration(
        color: ZxColors.gray50,
        borderRadius: BorderRadius.circular(9.36),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < steps.length; i++)
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final done = i < stage;
                  final current = i == stage;
                  return Stack(
                    alignment: Alignment.topCenter,
                    clipBehavior: Clip.none,
                    children: [
                      if (i < steps.length - 1)
                        Positioned(
                          top: 4.68,
                          left: constraints.maxWidth / 2,
                          width: constraints.maxWidth,
                          height: 1.04,
                          child: Container(
                            key: ValueKey('order-flow-line-$i'),
                            color: done
                                ? const Color(0xFF16A34A)
                                : ZxColors.gray200,
                          ),
                        ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            key: ValueKey('order-flow-node-$i'),
                            width: 10.4,
                            height: 10.4,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: done
                                  ? const Color(0xFF16A34A)
                                  : current
                                      ? ZxColors.primary
                                      : Colors.white,
                              border: Border.all(
                                color: done
                                    ? const Color(0xFF16A34A)
                                    : current
                                        ? ZxColors.primary
                                        : ZxColors.gray300,
                                width: 1.04,
                              ),
                            ),
                            child: done
                                ? const Icon(Icons.check,
                                    size: 6.24, color: Colors.white)
                                : null,
                          ),
                          const SizedBox(height: 3.12),
                          Text(
                            steps[i],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.2,
                              fontWeight:
                                  current ? FontWeight.w600 : FontWeight.w400,
                              color:
                                  current ? ZxColors.primary : ZxColors.gray400,
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _OrdersEnter extends StatefulWidget {
  final Widget child;
  final Duration duration;
  final Duration delay;
  final double fromOpacity;
  final double fromTranslateY;
  final double fromScale;
  final String? motionKey;

  _OrdersEnter({
    Key? key,
    required this.child,
    this.duration = const Duration(milliseconds: ZxMotion.enter),
    this.delay = Duration.zero,
    this.fromOpacity = 0.35,
    this.fromTranslateY = 8,
    this.fromScale = 1,
    this.motionKey,
  }) : super(
            key: key ??
                (motionKey == null
                    ? null
                    : ValueKey('orders-enter-$motionKey')));

  @override
  State<_OrdersEnter> createState() => _OrdersEnterState();
}

class _OrdersEnterState extends State<_OrdersEnter>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: widget.delay + widget.duration,
    )..forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = ZxTheme.of(context).motion.easeSpringSoft;
    final total = (widget.delay + widget.duration).inMilliseconds;
    final delayFraction =
        total == 0 ? 0.0 : widget.delay.inMilliseconds / total;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final raw = _ctrl.value <= delayFraction
            ? 0.0
            : ((_ctrl.value - delayFraction) / (1 - delayFraction))
                .clamp(0.0, 1.0);
        final t = curve.transform(raw);
        final opacity = widget.fromOpacity + (1 - widget.fromOpacity) * t;
        final dy = widget.fromTranslateY * (1 - t);
        final scale = widget.fromScale + (1 - widget.fromScale) * t;
        return Opacity(
          key: widget.motionKey == null
              ? null
              : ValueKey('${widget.motionKey}-opacity'),
          opacity: opacity,
          child: Transform.translate(
            key: widget.motionKey == null
                ? null
                : ValueKey('${widget.motionKey}-translate'),
            offset: Offset(0, dy),
            child: Transform.scale(
              key: widget.motionKey == null
                  ? null
                  : ValueKey('${widget.motionKey}-scale'),
              scale: scale,
              child: child,
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}
