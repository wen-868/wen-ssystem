/// 四大开单页页面级渲染（对齐 H5 `pages/sales/create-sale.vue` 真源）
///
/// 不是通用 ZXForm 的自动分区：本页按 docKey 条件渲染图标行、商品明细、
/// 待核销、金额汇总、三按钮底栏；字段/文案/按钮/颜色/间距逐字对齐 H5。

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/zx_api_client.dart';
import '../api/zx_auth_service.dart';
import '../api/zx_master_api.dart';
import '../api/zx_order_api.dart';
import '../api/zx_shell_api.dart';
import '../api/zx_trade_api.dart';
import '../foundation/platform_ports.dart';
import '../form/doc_config.dart';
import '../form/doc_flow_stage_store.dart';
import '../form/form_controller.dart';
import '../form/form_templates.dart';
import '../hybrid/platform_capabilities.dart';
import '../pages/zx_main_shell.dart' show ZxMainShell;
import '../splash/login_page.dart';
import '../sync/sync_service.dart';
import '../sync/sync_models.dart';
import 'zx_form_field.dart';
import 'zx_form_primitives.dart';
import 'zx_form_sheets.dart';
import 'zx_camera_scan.dart';
import 'zx_bluetooth_print_sheet.dart';
import 'zx_product_detail_page.dart';
import 'zx_products_page.dart';
import 'zx_theme.dart';

class ZxDocPage extends StatefulWidget {
  final String docKey;
  final VoidCallback? onBack;
  final bool detailMode;
  final String? billNo;
  final String? sourceBill;
  final ZxOrderApi? api;
  final ZxAuthService? authService;
  final VoidCallback? onSessionExpired;
  final ZxTradeApi? tradeApi;

  const ZxDocPage({
    Key? key,
    required this.docKey,
    this.onBack,
    this.detailMode = false,
    this.billNo,
    this.sourceBill,
    this.api,
    this.authService,
    this.onSessionExpired,
    this.tradeApi,
  }) : super(key: key);

  @override
  State<ZxDocPage> createState() => _ZxDocPageState();
}

class _ZxDocPageState extends State<ZxDocPage> with TickerProviderStateMixin {
  late ZxDocConfig _cfg;
  late ZxFormModel _model;
  String _localId = '';
  bool _saved = false;
  String _orderStatus = 'pending';
  String _sourceBill = '';
  String _settlementDoc = '';
  String _returnsDoc = '';
  String _paymentMethod = 'CASH';
  String _deliveryMethod = '送货上门';
  bool _deliveryOpen = false;
  bool _paymentOpen = false;
  final List<_VerifiedDoc> _verifiedDocs = <_VerifiedDoc>[];
  final OverlayPortalController _paymentOverlay = OverlayPortalController();
  final LayerLink _paymentLink = LayerLink();
  final Object _paymentTapGroup = Object();
  String _orderDate = '';
  String _deliveryDate = '';
  String _returnReason = '';
  String _receiptAmount = '';
  String _remark = '';
  bool _taxIncluded = false;
  String _taxRate = '0';
  String _deposit = '0';
  String _shipping = '0';
  String _logisticsNo = '';
  String _batchNo = '';
  String _invoiceStatus = 'pending';
  String _prepayDeduct = '';
  bool _submitting = false;
  int _saleStage = 0;
  int _purchaseStage = 0;
  bool _detailLoading = false;
  bool _detailNotFound = false;
  String? _detailError;
  int _detailSeq = 0;
  bool _sessionHandling = false;
  String _flowBillNo = '';
  String _purchaseOrderNo = '';
  late final ZxOrderApi _orderApi =
      widget.api ?? ZxOrderApi(client: ZxSyncBootstrap.runtime.apiClient);
  late final ZxAuthService _auth = widget.authService ?? ZxSyncBootstrap.auth;
  late final ZxTradeApi _tradeApi =
      widget.tradeApi ?? ZxTradeApi(client: ZxSyncBootstrap.runtime.apiClient);
  late final ZxShellApi _shellApi =
      ZxShellApi(client: ZxSyncBootstrap.runtime.apiClient);
  late final ZxMasterApi _masterApi =
      ZxMasterApi(client: ZxSyncBootstrap.runtime.apiClient);
  SyncService get _syncService => ZxSyncBootstrap.instance;

  // 真实主数据（选择器数据源）；加载失败只影响对应选择器，不回退示例数据。
  List<ZxParty> _customers = <ZxParty>[];
  List<ZxParty> _suppliers = <ZxParty>[];
  List<ZxParty> _stores = <ZxParty>[];
  List<ZxTradeSourceBill> _saleBills = <ZxTradeSourceBill>[];
  List<ZxTradeSourceBill> _purchaseOrders = <ZxTradeSourceBill>[];
  List<ZxTradeBalance> _receivables = <ZxTradeBalance>[];
  List<ZxTradeBalance> _payables = <ZxTradeBalance>[];
  bool _mastersLoading = false;
  bool _mastersLoaded = false;
  String _mastersError = '';
  Future<void>? _mastersFuture;
  int _submitAttempt = 0;
  int _selectedStoreId = 0;
  bool get _isSaleFlow =>
      widget.docKey == 'sale_order' || widget.docKey == 'sale_ticket';
  bool get _isPurchaseFlow =>
      widget.docKey == 'pur_order' || widget.docKey == 'pur_inbound';
  bool get _isSettlementWidget =>
      !widget.detailMode &&
      (widget.docKey == 'sale_receipt' || widget.docKey == 'pur_payment');
  bool get _isReturnsWidget =>
      !widget.detailMode &&
      (widget.docKey == 'sale_return' || widget.docKey == 'pur_return');
  bool get _hasSourceFlow =>
      _isSettlementWidget && (widget.sourceBill ?? '').trim().isNotEmpty;
  String get _docKey {
    if (widget.detailMode) return widget.docKey;
    if (_isSaleFlow) {
      if (_saleStage == 0) return 'sale_order';
      if (_saleStage == 1 || _saleStage == 2) return 'sale_ticket';
      return 'sale_receipt';
    }
    if (_isPurchaseFlow) {
      if (widget.detailMode) return widget.docKey;
      return _purchaseStage <= 1 ? 'pur_order' : 'pur_inbound';
    }
    if (_settlementDoc.isNotEmpty) return _settlementDoc;
    if (_returnsDoc.isNotEmpty) return _returnsDoc;
    return widget.docKey;
  }

  bool get _isSettlementDoc =>
      _docKey == 'sale_receipt' || _docKey == 'pur_payment';

  String get _paymentLabel {
    for (final opt in kPaymentOptions) {
      if (opt.value == _paymentMethod) return opt.label;
    }
    return '现金';
  }

  double get _pendingTotal =>
      _verifiedDocs.fold<double>(0, (sum, d) => sum + d.amount);
  double get _verifiedTotal => _verifiedDocs
      .where((d) => d.checked)
      .fold<double>(0, (sum, d) => sum + d.verifyAmount);
  double get _prepayDeductAmount {
    final n = zxToNumber(_prepayDeduct);
    return n < 0 ? 0 : n;
  }

  double get _moneyDocTotal {
    final v = _verifiedTotal - _prepayDeductAmount;
    return v < 0 ? 0 : v;
  }

  late final AnimationController _flashCtrl;
  late final AnimationController _enterCtrl;
  late final Animation<double> _enterAnim;
  String? _flashTarget;
  final GlobalKey _storeKey = GlobalKey();
  final GlobalKey _supplierKey = GlobalKey();
  final GlobalKey _productsKey = GlobalKey();
  final GlobalKey _logisticsKey = GlobalKey();
  final GlobalKey _receiptCustomerKey = GlobalKey();
  final GlobalKey _amountKey = GlobalKey();
  final GlobalKey _primaryActionKey = GlobalKey();
  final Map<String, GlobalKey> _traceKeys = <String, GlobalKey>{};
  final OverlayPortalController _deliveryOverlay = OverlayPortalController();
  final LayerLink _deliveryLink = LayerLink();

  void _setDeliveryOpen(bool open) {
    setState(() => _deliveryOpen = open);
    if (open) {
      _deliveryOverlay.show();
    } else {
      _deliveryOverlay.hide();
    }
  }

  void _selectDelivery(String opt) {
    setState(() {
      _deliveryMethod = opt;
      _deliveryOpen = false;
    });
    _deliveryOverlay.hide();
  }

  @override
  void initState() {
    super.initState();
    _flashCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && _flashTarget != null) {
          setState(() => _flashTarget = null);
        }
      });
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    _enterAnim = CurvedAnimation(
      parent: _enterCtrl,
      curve: const Cubic(0.22, 0.61, 0.36, 1.0),
    );
    _enterCtrl.forward();
    _init();
  }

  @override
  void didUpdateWidget(covariant ZxDocPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.docKey != widget.docKey ||
        oldWidget.detailMode != widget.detailMode ||
        oldWidget.billNo != widget.billNo ||
        oldWidget.sourceBill != widget.sourceBill) {
      _init();
    }
  }

  void _init() {
    if (_deliveryOverlay.isShowing) _deliveryOverlay.hide();
    if (_paymentOverlay.isShowing) _paymentOverlay.hide();
    _traceKeys.clear();
    _cfg = resolveDocConfig(widget.docKey);
    _saleStage = (!widget.detailMode && widget.docKey == 'sale_ticket') ? 1 : 0;
    _purchaseStage = widget.docKey == 'pur_inbound' ? 2 : 0;
    _settlementDoc = (!widget.detailMode &&
            (widget.docKey == 'sale_receipt' || widget.docKey == 'pur_payment'))
        ? widget.docKey
        : '';
    _returnsDoc = (!widget.detailMode &&
            (widget.docKey == 'sale_return' || widget.docKey == 'pur_return'))
        ? widget.docKey
        : '';
    _flowBillNo = widget.detailMode ? (widget.billNo ?? '') : '';
    _purchaseOrderNo = '';
    _model = ZxFormModel(
      definition: resolveFormDefinition(_cfg.formKey),
      tenantId: 'T001',
      localId: zxLocalDocs.newClientId(_cfg.formKey),
    );
    if (!widget.detailMode &&
        ((_model.value('storeName') ?? '').toString()).isEmpty) {
      // H5 门店卡默认展示首门店；原生默认为「默认门店」，避免首屏显示已选却无值。
      _model.setValue('storeName', zxDefaultStoreName);
    }
    _localId = _model.localId;
    _saved = widget.docKey == 'sale_ticket';
    _orderStatus = 'pending';
    _sourceBill = widget.detailMode ? '' : (widget.sourceBill ?? '').trim();
    _paymentMethod = 'CASH';
    _deliveryMethod = '送货上门';
    _deliveryOpen = false;
    _paymentOpen = false;
    _verifiedDocs.clear();
    _orderDate = _today();
    _deliveryDate = '';
    _returnReason = '';
    _receiptAmount = _isSettlementWidget ? '0' : '';
    _remark = '';
    _taxIncluded = false;
    _taxRate = '0';
    _deposit = '0';
    _shipping = '0';
    _logisticsNo = '';
    _batchNo = '';
    _invoiceStatus = 'pending';
    _prepayDeduct =
        _isSettlementWidget && widget.docKey == 'pur_payment' ? '0' : '';
    _detailLoading = false;
    _detailError = null;
    _detailNotFound = false;
    _sessionHandling = false;
    if (widget.detailMode) {
      _detailLoading = true;
      final seq = ++_detailSeq;
      unawaited(_loadDetail(seq));
    } else if (_hasSourceFlow) {
      _hydrateSourceBill(widget.sourceBill!.trim(), notify: false);
    }
    _model.addListener(_onModelChanged);
    if (!widget.detailMode) {
      _mastersFuture = _loadTradeMasters();
    }
  }

  // ───────────────────────── 真实主数据 / 会话收口 ─────────────────────────

  Future<T> _guardMaster<T>(Future<T> f, T fallback, String label) async {
    try {
      return await f;
    } on ZxApiException catch (e) {
      if (e.isUnauthorized) rethrow;
      _mastersError =
          e.userMessage.isNotEmpty ? e.userMessage : '$label加载失败，请稍后重试';
      return fallback;
    }
  }

  /// 真实选择源：客户/供应商/门店/关联原单/应收应付全部经 `ZxTradeApi` 读取。
  Future<void> _loadTradeMasters() async {
    if (_mastersLoading || widget.detailMode) return;
    _mastersLoading = true;
    _mastersError = '';
    final key = widget.docKey;
    // 收付款/退货页可在同一页面内切换销售/采购分组，两方主数据都要加载。
    final tabbedSettlement = key == 'sale_receipt' || key == 'pur_payment';
    final tabbedReturn = key == 'sale_return' || key == 'pur_return';
    final isSale = key == 'sale_order' ||
        key == 'sale_ticket' ||
        tabbedSettlement ||
        tabbedReturn;
    final isPurchase = key == 'pur_order' ||
        key == 'pur_inbound' ||
        tabbedSettlement ||
        tabbedReturn;
    try {
      if (isSale) {
        _customers = await _guardMaster(_tradeApi.fetchCustomers(), const <ZxParty>[], '客户');
      }
      if (isPurchase) {
        _suppliers = await _guardMaster(_tradeApi.fetchSuppliers(), const <ZxParty>[], '供应商');
      }
      _stores = await _guardMaster(_tradeApi.fetchStores(), const <ZxParty>[], '门店');
      if (key == 'sale_order' || key == 'sale_ticket' || tabbedSettlement) {
        _receivables = await _guardMaster(_tradeApi.fetchReceivables(), const <ZxTradeBalance>[], '应收');
      }
      if (tabbedSettlement) {
        _payables = await _guardMaster(_tradeApi.fetchPayables(), const <ZxTradeBalance>[], '应付');
      }
      if (tabbedReturn || tabbedSettlement) {
        _saleBills = await _guardMaster(_tradeApi.fetchSaleBills(), const <ZxTradeSourceBill>[], '销售单');
      }
      if (tabbedReturn || tabbedSettlement) {
        _purchaseOrders = await _guardMaster(_tradeApi.fetchPurchaseOrders(), const <ZxTradeSourceBill>[], '采购订单');
      }
    } on ZxApiException catch (e) {
      _mastersLoading = false;
      if (e.isUnauthorized) {
        await _onUnauthorized();
        return;
      }
      _mastersError = e.userMessage.isNotEmpty ? e.userMessage : '加载失败，请稍后重试';
    } catch (_) {
      _mastersLoading = false;
      _mastersError = '加载失败，请稍后重试';
    }
    _mastersLoaded = true;
    _mastersLoading = false;
    if (!mounted) return;
    if (widget.detailMode) return;
    if (_hasSourceFlow) {
      _hydrateSourceBill(_sourceBill, notify: false);
    }
    setState(() {});
  }

  Future<void> _awaitMasters() async {
    if (_mastersLoaded) return;
    await (_mastersFuture ?? Future<void>.value());
  }

  /// 401 统一收口：清会话 / 租户运行态，回登录页（并发 401 只处理一次）。
  Future<void> _onUnauthorized() async {
    if (_sessionHandling) return;
    _sessionHandling = true;
    try {
      await _auth.expireSession();
    } catch (_) {
      // 清理失败仍进入登录页收口。
    }
    if (!mounted) return;
    final cb = widget.onSessionExpired;
    if (cb != null) {
      cb();
      return;
    }
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/login'),
        builder: (loginContext) => LoginPage(
          onLoginSuccess: () {
            ZxSyncBootstrap.defaultLifecycle.emit(AppLifecycleSignal.resumed);
            Navigator.of(loginContext).pushReplacement(
              MaterialPageRoute<void>(builder: (_) => const ZxMainShell()),
            );
          },
          initialNotice: '登录已失效，请重新登录',
        ),
      ),
      (route) => false,
    );
  }

  int _intValue(String key) => int.tryParse('${_model.value(key) ?? ''}') ?? 0;

  /// 真实门店 id：用户从真实门店列表选择；未选择时取真实列表首项，不以示例门店 id 提交。
  int _resolveStoreId() {
    if (_stores.isEmpty) return 0;
    if (_selectedStoreId > 0 && _stores.any((s) => s.id == _selectedStoreId)) {
      return _selectedStoreId;
    }
    return _stores.first.id;
  }

  /// 往来单位 id 兜底真源：列表可能不带 id，按已加载的真实客户/供应商名称匹配。
  int _partyIdFromMasters(bool isPurchase, String name) {
    final pool = isPurchase ? _suppliers : _customers;
    final target = name.trim();
    if (target.isEmpty) return 0;
    for (final p in pool) {
      if (p.name.trim() == target) return p.id;
    }
    return 0;
  }

  /// 真实客户类型（批发/零售）——按已加载的真实客户列表名称匹配；未命中返回空串（不猜）。
  String _customerTypeFromMasters(String name) {
    final target = name.trim();
    if (target.isEmpty) return '';
    for (final c in _customers) {
      if (c.name.trim() == target) return c.type;
    }
    return '';
  }

  String _dispatchErrorText(SyncDispatchResult r, String fallback) {
    if (r.businessCode == 'PAYLOAD_MISMATCH') {
      // 同键异载荷：服务端保留首次成功结果并拒绝本次；不得引导用户换键重下，避免重复建单。
      return '提交内容与已受理的请求不一致，请核对单据是否已生成，勿重复提交';
    }
    final msg = (r.businessMessage ?? '').trim();
    return msg.isNotEmpty ? msg : fallback;
  }

  /// 待处理/处理中提示：同键请求仍在服务端处理时不得显示为成功或引导换键重发。
  void _toastQueued(SyncDispatchResult dispatch) {
    if (dispatch.businessCode == 'IDEMPOTENCY_IN_PROGRESS') {
      _toast('服务端正在处理同一请求，请稍后核对（勿重复提交）');
      return;
    }
    _toast('已保存，稍后继续处理', success: true);
  }

  String _idemFor(String operation) {
    final suffix = _submitAttempt == 0 ? '' : '-r$_submitAttempt';
    return zxLocalDocs.stableIdempotencyKey(
      formKey: _cfg.formKey,
      clientId: _localId,
      operation: '$operation$suffix',
    );
  }

  /// 经统一 outbox 提交（离线可靠入队、恢复自动补传、重复点击按同一幂等键去重）。
  Future<SyncDispatchResult?> _dispatch({
    required String operation,
    required Map<String, dynamic> payload,
  }) async {
    try {
      final idem = _idemFor(operation);
      final result = await _syncService.submit(
        recordId: 'outbox-${_cfg.formKey}-$_localId-$operation-${DateTime.now().millisecondsSinceEpoch}',
        idempotencyKey: idem,
        formKey: _cfg.formKey,
        operation: operation,
        payload: payload,
      );
      if (result.isRejected) {
        final unauthorized = result.httpStatus == 401 ||
            result.businessCode == 'UNAUTHORIZED' ||
            result.businessCode == 'AUTH_REQUIRED';
        if (unauthorized) {
          await _onUnauthorized();
          return result;
        }
        // 业务拒绝（服务端已回滚、未保留幂等记录）：下一次用户主动重试换新尝试键。
        // 同键异载荷 409（PAYLOAD_MISMATCH）说明该键已有成功记录：绝不可换键重下造成重复单据，
        // 必须保留原键并让用户先核对是否已生成单据。
        if (result.businessCode != 'PAYLOAD_MISMATCH') {
          _submitAttempt++;
        }
      }
      return result;
    } on ZxApiException catch (e) {
      if (e.isUnauthorized) {
        await _onUnauthorized();
        return null;
      }
      rethrow;
    }
  }

  Future<void> _loadDetail(int seq) async {
    final no = (widget.billNo ?? '').trim();
    if (no.isEmpty) {
      if (!mounted || seq != _detailSeq) return;
      setState(() {
        _detailLoading = false;
        _detailNotFound = true;
      });
      return;
    }
    try {
      final detail = await _orderApi.fetchOrderDetail(widget.docKey, no);
      if (!mounted || seq != _detailSeq) return;
      _detailLoading = false;
      _detailNotFound = false;
      _detailError = null;
      _applyDetailData(detail);
      if (mounted) setState(() {});
    } on ZxApiException catch (e) {
      if (!mounted || seq != _detailSeq) return;
      if (e.isUnauthorized) {
        setState(() {
          _detailLoading = false;
          _detailError = '登录已失效，请重新登录';
        });
        if (!_sessionHandling) {
          await _onUnauthorized();
        }
        return;
      }
      setState(() {
        _detailLoading = false;
        final notFound = e.httpStatus == 404 || e.code == '404';
        _detailNotFound = notFound;
        if (notFound) {
          _detailError = null;
        } else if (e.httpStatus == 403 || e.code == '403') {
          _detailError = '无权限查看该单据';
        } else {
          _detailError =
              e.userMessage.isNotEmpty ? e.userMessage : '加载失败，请稍后重试';
        }
      });
    } catch (_) {
      if (!mounted || seq != _detailSeq) return;
      setState(() {
        _detailLoading = false;
        _detailNotFound = false;
        _detailError = '加载失败，请稍后重试';
      });
    }
  }

  void _retryDetail() {
    final seq = ++_detailSeq;
    setState(() {
      _detailLoading = true;
      _detailError = null;
      _detailNotFound = false;
    });
    unawaited(_loadDetail(seq));
  }

  void _applyDetailData(ZxOrderDocDetail detail) {
    _saved = true;
    _orderStatus = detail.confirmed ? 'confirmed' : 'pending';
    _sourceBill =
        detail.sourceBillNo.isNotEmpty ? detail.sourceBillNo : detail.billNo;
    _deliveryMethod =
        detail.deliveryMethod.isNotEmpty ? detail.deliveryMethod : '送货上门';
    _orderDate = detail.orderDate.isNotEmpty ? detail.orderDate : _today();
    _deliveryDate = detail.deliveryDate;
    _remark = detail.remark;
    _taxIncluded = detail.taxIncluded;
    _taxRate = zxFormatEditable(detail.taxRate);
    _deposit = zxFormatEditable(detail.deposit);
    _returnReason = detail.returnReason;
    _paymentMethod =
        detail.paymentMethod.isNotEmpty ? detail.paymentMethod : 'CASH';
    _receiptAmount = detail.docKey == 'sale_receipt' ||
            detail.docKey == 'pur_payment'
        ? zxFormatEditable(detail.amount)
        : '';
    _shipping = '0';
    _logisticsNo = '';
    _batchNo = '';
    _prepayDeduct = detail.docKey == 'pur_payment' ? '0' : '';
    _verifiedDocs
      ..clear()
      ..addAll([
        for (final w in detail.writeoffs)
          _VerifiedDoc(
            no: w.no,
            amount: w.amount,
            checked: true,
            verifyAmount: w.amount,
          ),
      ]);
    if (detail.docKey == 'sale_ticket') {
      final local = zxDocFlowStages.get('sale', detail.billNo);
      _saleStage = (local ?? detail.flowStage ?? 1).clamp(0, 4);
    } else if (detail.docKey == 'pur_order') {
      final local = zxDocFlowStages.get('purchase', detail.billNo);
      _purchaseStage = (local ?? detail.flowStage ?? 0).clamp(0, 4);
    }
    _model.setRows('items', []);
    _model.setValue('customerName', detail.customerName);
    _model.setValue('supplierName', detail.supplierName);
    _model.setValue(
      'storeName',
      detail.storeName.isNotEmpty ? detail.storeName : zxDefaultStoreName,
    );
    for (final item in detail.items) {
      _model.addRow('items', item.copy());
    }
    _model.recalculateAll(silent: true);
  }

  @override
  void dispose() {
    _model.removeListener(_onModelChanged);
    _flashCtrl.dispose();
    _enterCtrl.dispose();
    super.dispose();
  }

  /// H5 `useFieldFlash`：缺项不弹提示，滚动定位并红框闪烁目标区域。
  void _flashInvalid(String target) {
    setState(() => _flashTarget = target);
    _flashCtrl.forward(from: 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      BuildContext? ctx;
      if (target.startsWith('trace:')) {
        ctx = _traceKeys[target.substring(6)]?.currentContext;
      } else {
        ctx = switch (target) {
          'store' => _storeKey.currentContext,
          'supplier' => _supplierKey.currentContext,
          'products' => _productsKey.currentContext,
          'logistics' => _logisticsKey.currentContext,
          'receiptCustomer' => _receiptCustomerKey.currentContext,
          'amount' => _amountKey.currentContext,
          'primary' => _primaryActionKey.currentContext,
          _ => null,
        };
      }
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
          alignment: 0.25,
        );
      }
    });
  }

  Widget _flashWrap(String target, Widget child, {double radius = 12}) {
    if (_flashTarget != target) return child;
    return AnimatedBuilder(
      animation: _flashCtrl,
      builder: (_, inner) {
        final t = _flashCtrl.value;
        final v = 0.15 + 0.85 * (0.5 + 0.5 * math.cos(t * math.pi * 8));
        return DecoratedBox(
          key: ValueKey('zx-doc-flash-$target'),
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: const Color(0xFFEF4444).withValues(alpha: v),
              width: 2,
            ),
          ),
          child: inner,
        );
      },
      child: child,
    );
  }

  void _onModelChanged() {
    if (mounted) setState(() {});
  }

  void _setSaleStage(int stage) {
    if (_deliveryOverlay.isShowing) _deliveryOverlay.hide();
    setState(() {
      _saleStage = stage;
      _deliveryOpen = false;
      if (stage == 0) {
        _cfg = resolveDocConfig('sale_order');
        _saved = false;
      } else if (stage == 1 || stage == 2) {
        _cfg = resolveDocConfig('sale_ticket');
        _saved = true;
      } else {
        _cfg = resolveDocConfig('sale_receipt');
        _saved = false;
      }
    });
  }

  Future<void> _handoffToWarehouse() async {
    if (_submitting) return;
    if (_model.rows('items').isEmpty) {
      _flashInvalid('products');
      return;
    }
    if (_flowBillNo.isNotEmpty) {
      _setSaleStage(1);
      return;
    }
    setState(() => _submitting = true);
    try {
      final payload = ZxTradePayload.saleCreate(
        model: _model,
        remark: _remark,
        storeId: _resolveStoreId(),
      );
      final dispatch = await _dispatch(operation: 'submit', payload: payload);
      if (!mounted) return;
      setState(() => _submitting = false);
      if (dispatch == null) return;
      if (dispatch.isRejected) {
        _toast(_dispatchErrorText(dispatch, '提交失败，请稍后重试'));
        return;
      }
      if (dispatch.isQueued) {
        _toastQueued(dispatch);
        return;
      }
      final billNo = (dispatch.serverId ?? '').trim();
      if (billNo.isEmpty) {
        _toast('提交已完成，但未取得单据编号，请稍后核对');
        return;
      }
      _flowBillNo = billNo;
      zxDocFlowStages.set('sale', billNo, 1);
      _toast('已完成开单', success: true);
      _setSaleStage(1);
    } on ZxApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      if (e.isUnauthorized) {
        await _onUnauthorized();
        return;
      }
      _toast(e.userMessage.isNotEmpty ? e.userMessage : '提交失败，请稍后重试');
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _toast('提交失败，请稍后重试');
    }
  }

  void _returnToPrevSaleStage() {
    if (_saleStage == 2) {
      _setSaleStage(1);
      return;
    }
    _flowBillNo = '';
    _setSaleStage(0);
  }

  bool _ensureTraceComplete() {
    for (final row in _model.rows('items')) {
      if (row.traceEnabled && row.traceCodes.isEmpty) {
        _flashInvalid('trace:${row.id}');
        return false;
      }
    }
    return true;
  }

  void _finishPicking() {
    if (_model.rows('items').isEmpty) {
      _flashInvalid('products');
      return;
    }
    if (!_ensureTraceComplete()) return;
    if (_flowBillNo.isNotEmpty) {
      zxDocFlowStages.set('sale', _flowBillNo, 2);
    }
    _setSaleStage(2);
  }

  void _arrangeDelivery() {
    if (_model.rows('items').isEmpty) {
      _flashInvalid('products');
      return;
    }
    if (!_ensureTraceComplete()) return;
    if (_deliveryMethod == '物流配送' && _logisticsNo.trim().isEmpty) {
      _flashInvalid('logistics');
      return;
    }
    var customer = (_model.value('customerName') ?? '').toString();
    if (customer.isEmpty) {
      customer = '散客';
      _model.setValue('customerName', customer);
    }
    final amount = _model.goodsAmount();
    _sourceBill = _flowBillNo;
    if (_flowBillNo.isNotEmpty) {
      zxDocFlowStages.set('sale', _flowBillNo, 3);
    }
    _setSaleStage(3);
    setState(() {
      _receiptAmount = amount > 0 ? zxFormatEditable(amount) : '0';
      _prepayDeduct = '';
      _verifiedDocs.clear();
      _verifiedDocs.addAll(_buildVerifiedDocsForParty(customer));
      if (_sourceBill.isNotEmpty) {
        final existing =
            _verifiedDocs.where((d) => d.no == _sourceBill).toList();
        if (existing.isNotEmpty) {
          existing.first.checked = true;
          existing.first.verifyAmount = amount;
        } else {
          _verifiedDocs.insert(
            0,
            _VerifiedDoc(
              no: _sourceBill,
              amount: amount,
              checked: true,
              verifyAmount: amount,
            ),
          );
        }
      }
    });
  }

  void _setPurchaseStage(int stage) {
    if (_deliveryOverlay.isShowing) _deliveryOverlay.hide();
    setState(() {
      _purchaseStage = stage;
      _deliveryOpen = false;
      if (stage == 0) {
        _cfg = resolveDocConfig('pur_order');
        _saved = false;
      } else if (stage == 1) {
        _cfg = resolveDocConfig('pur_order');
        _saved = true;
      } else {
        _cfg = resolveDocConfig('pur_inbound');
        _saved = false;
      }
    });
  }

  Future<void> _handoffPurchaseToReview() async {
    if (_submitting) return;
    if (_model.rows('items').isEmpty) {
      _flashInvalid('products');
      return;
    }
    final supplier = (_model.value('supplierName') ?? '').toString().trim();
    if (supplier.isEmpty) {
      _flashInvalid('supplier');
      return;
    }
    if (_intValue('supplierId') <= 0) {
      _flashInvalid('supplier');
      _toast('请选择供应商');
      return;
    }
    final storeId = _resolveStoreId();
    if (storeId <= 0) {
      _toast('未加载到门店，请稍后重试');
      return;
    }
    setState(() => _submitting = true);
    try {
      if (_purchaseOrderNo.isEmpty) {
        final payload = ZxTradePayload.purchaseCreate(
          model: _model,
          remark: _remark,
          storeId: storeId,
          taxRate: _taxIncluded ? zxToNumber(_taxRate) / 100 : 0,
        );
        final dispatch = await _dispatch(operation: 'submit', payload: payload);
        if (!mounted) return;
        if (dispatch == null) {
          setState(() => _submitting = false);
          return;
        }
        if (dispatch.isRejected) {
          setState(() => _submitting = false);
          _toast(_dispatchErrorText(dispatch, '采购开单提交失败'));
          return;
        }
        if (dispatch.isQueued) {
          setState(() => _submitting = false);
          _toastQueued(dispatch);
          return;
        }
        final orderNo = (dispatch.serverId ?? '').trim();
        if (orderNo.isEmpty) {
          setState(() => _submitting = false);
          _toast('采购单已提交，但未取得单号，请稍后核对');
          return;
        }
        _purchaseOrderNo = orderNo;
      }
      // DRAFT → PENDING：真实提交采购单进入验收流转（重复调用为幂等提交）。
      await _tradeApi.submitPurchaseOrder(_purchaseOrderNo);
      if (!mounted) return;
      zxDocFlowStages.set('purchase', _purchaseOrderNo, 1);
      setState(() {
        _submitting = false;
        _orderStatus = 'pending';
      });
      _setPurchaseStage(1);
    } on ZxApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      if (e.isUnauthorized) {
        await _onUnauthorized();
        return;
      }
      final detail = e.userMessage.isNotEmpty ? e.userMessage : '请稍后重试';
      _toast(_purchaseOrderNo.isNotEmpty
          ? '采购单已创建，提交验收未成功：$detail'
          : (e.userMessage.isNotEmpty ? e.userMessage : '采购开单提交失败'));
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _toast(_purchaseOrderNo.isNotEmpty
          ? '采购单已创建，提交验收未成功，请稍后重试'
          : '采购开单提交失败');
    }
  }

  void _completePurchaseReview() {
    if (_model.rows('items').isEmpty) {
      _flashInvalid('products');
      return;
    }
    // 对齐 H5 completePurchaseReview → switchToDoc('purchase','采购入库',true)：
    // 保留商品/供应商/门店/备注/税率/日期，清理入库阶段独立字段。
    if (_deliveryOverlay.isShowing) _deliveryOverlay.hide();
    setState(() {
      _purchaseStage = 2;
      _deliveryOpen = false;
      _cfg = resolveDocConfig('pur_inbound');
      _saved = false;
      _deposit = '0';
      _shipping = '0';
      _deliveryDate = '';
      _batchNo = '';
      _invoiceStatus = 'pending';
      _orderStatus = 'pending';
    });
    if (_purchaseOrderNo.isNotEmpty) {
      zxDocFlowStages.set('purchase', _purchaseOrderNo, 2);
    }
  }

  void _returnToPrevPurchaseStage() {
    if (_purchaseStage == 2) {
      _setPurchaseStage(1);
      return;
    }
    _purchaseOrderNo = '';
    _setPurchaseStage(0);
  }

  Future<void> _completePurchaseInbound() async {
    if (_submitting) return;
    if (_model.rows('items').isEmpty) {
      _flashInvalid('products');
      return;
    }
    final supplier = (_model.value('supplierName') ?? '').toString().trim();
    if (supplier.isEmpty) {
      _flashInvalid('supplier');
      return;
    }
    final store = (_model.value('storeName') ?? '').toString().trim();
    if (store.isEmpty) {
      _flashInvalid('store');
      return;
    }
    if (_intValue('supplierId') <= 0) {
      _flashInvalid('supplier');
      _toast('请选择供应商');
      return;
    }
    final storeId = _resolveStoreId();
    if (storeId <= 0) {
      _toast('未加载到门店，请稍后重试');
      return;
    }
    setState(() => _submitting = true);
    try {
      final payload = ZxTradePayload.purchaseInbound(
        model: _model,
        remark: _remark,
        storeId: storeId,
        orderNo: _purchaseOrderNo,
      );
      final dispatch = await _dispatch(operation: 'submit', payload: payload);
      if (!mounted) return;
      if (dispatch == null) {
        setState(() => _submitting = false);
        return;
      }
      if (dispatch.isRejected) {
        setState(() => _submitting = false);
        _toast(_dispatchErrorText(dispatch, '入库失败，请稍后重试'));
        return;
      }
      if (dispatch.isQueued) {
        setState(() => _submitting = false);
        _toastQueued(dispatch);
        return;
      }
      final stockNo = (dispatch.serverId ?? '').trim();
      if (stockNo.isEmpty) {
        setState(() => _submitting = false);
        _toast('提交已完成，但未取得入库单号，请稍后核对');
        return;
      }
      // 创建成功只代表入库单已提交：真实后端新建 stock_status=PENDING（库存未变更），
      // approve 后才 COMPLETED。必须按服务端 stockNo 回读真实状态，不能把 PENDING 当已完成。
      final ZxInboundReceipt receipt;
      try {
        receipt = await _tradeApi.fetchPurchaseInStock(stockNo);
      } on ZxApiException catch (e) {
        if (!mounted) return;
        setState(() => _submitting = false);
        if (e.isUnauthorized) {
          await _onUnauthorized();
          return;
        }
        _toast('入库单已创建，但状态回读失败，请稍后核对');
        return;
      } catch (_) {
        if (!mounted) return;
        setState(() => _submitting = false);
        _toast('入库单已创建，但状态回读失败，请稍后核对');
        return;
      }
      if (receipt.state != ZxInboundState.completed) {
        if (!mounted) return;
        setState(() => _submitting = false);
        _toast(_inboundPendingMessage(receipt.state));
        return;
      }
      if (_purchaseOrderNo.isNotEmpty) {
        zxDocFlowStages.set('purchase', _purchaseOrderNo, 3);
      }
      _saveDraft(status: 'synced');
      setState(() {
        _submitting = false;
        _saved = true;
      });
      _toast('已完成入库', success: true);
      // H5 convertDoc('pur_payment')：跨组后跳转收付款页「付款单」
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          settings: const RouteSettings(
              name: '/pages/sales/settlement?doc=pur_payment'),
          builder: (_) => const ZxDocPage(docKey: 'pur_payment'),
        ),
      );
    } on ZxApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      if (e.isUnauthorized) {
        await _onUnauthorized();
        return;
      }
      _toast(e.userMessage.isNotEmpty ? e.userMessage : '入库失败，请稍后重试');
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _toast('入库失败，请稍后重试');
    }
  }

  /// 入库单尚未（全部）生效时给用户的真实状态文案；不出现「已完成入库」。
  String _inboundPendingMessage(ZxInboundState state) {
    switch (state) {
      case ZxInboundState.pending:
        return '入库单已提交，待审核（库存尚未变更）';
      case ZxInboundState.partial:
        return '部分入库，尚未全部入库';
      case ZxInboundState.voided:
        return '入库单已作废，未入库';
      case ZxInboundState.unknown:
      case ZxInboundState.completed:
        return '入库单状态待确认，请稍后核对';
    }
  }

  void _onPurchaseFlowAction(ZxDocAction action) {
    if (_submitting) return;
    if (action.share || action.label == '分享') {
      _openShareSheet();
      return;
    }
    switch (_purchaseStage) {
      case 0:
        _handoffPurchaseToReview();
        break;
      case 1:
        if (action.label == '退回') {
          _returnToPrevPurchaseStage();
        } else {
          _completePurchaseReview();
        }
        break;
      default:
        if (action.label == '退回') {
          _returnToPrevPurchaseStage();
        } else {
          _completePurchaseInbound();
        }
    }
  }

  Future<void> _submitFlowReceipt() async {
    if (_submitting) return;
    final customer = (_model.value('customerName') ?? '').toString();
    if (customer.isEmpty) {
      _flashInvalid('receiptCustomer');
      return;
    }
    final amount = zxToNumber(_receiptAmount);
    if (amount <= 0) {
      _flashInvalid('amount');
      return;
    }
    final customerId = _intValue('customerId');
    if (customerId <= 0) {
      _toast('请选择收款客户');
      return;
    }
    setState(() => _submitting = true);
    try {
      final payload = ZxTradePayload.receiptCreate(
        customerId: customerId,
        customerName: customer,
        amount: amount,
        paymentMethod: _paymentMethod,
        orderDate: _orderDate,
        remark: _remark,
      );
      final dispatch = await _dispatch(operation: 'submit', payload: payload);
      if (!mounted) return;
      if (dispatch == null) {
        setState(() => _submitting = false);
        return;
      }
      if (dispatch.isRejected) {
        setState(() => _submitting = false);
        _toast(_dispatchErrorText(dispatch, '收款失败，请稍后重试'));
        return;
      }
      if (dispatch.isQueued) {
        setState(() => _submitting = false);
        _toastQueued(dispatch);
        return;
      }
      final receiptNo = (dispatch.serverId ?? '').trim();
      final checked = _verifiedDocs
          .where((d) => d.checked && d.verifyAmount > 0)
          .toList();
      final refs = checked.where((d) => d.refId > 0).toList();
      var writeoffOk = 0;
      String? writeoffError;
      for (final d in refs) {
        try {
          await _tradeApi.writeoffReceipt(
            receiptNo: receiptNo,
            receivableId: d.refId,
            writeoffAmount: d.verifyAmount,
          );
          writeoffOk++;
        } on ZxApiException catch (e) {
          if (e.isUnauthorized) {
            if (mounted) setState(() => _submitting = false);
            await _onUnauthorized();
            return;
          }
          writeoffError = e.userMessage.isNotEmpty ? e.userMessage : '核销失败，请稍后重试';
          break;
        } catch (_) {
          writeoffError = '核销失败，请稍后重试';
          break;
        }
      }
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _saved = true;
      });
      if (writeoffError != null) {
        _toast('收款已登记；核销未完成：$writeoffError');
      } else if (checked.isNotEmpty && refs.isEmpty) {
        _toast('收款已登记；未匹配到可核销的应收记录');
      } else if (refs.isNotEmpty && writeoffOk == refs.length) {
        _toast('已完成收款，已核销 $writeoffOk 笔', success: true);
      } else {
        _toast('已完成收款', success: true);
      }
      Future<void>.delayed(const Duration(milliseconds: 1200), () {
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
    } on ZxApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      if (e.isUnauthorized) {
        await _onUnauthorized();
        return;
      }
      _toast(e.userMessage.isNotEmpty ? e.userMessage : '收款失败，请稍后重试');
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _toast('收款失败，请稍后重试');
    }
  }

  List<ZxDocAction> get _activeActions {
    if (widget.detailMode) {
      return [
        ZxDocAction(label: _saved ? '修改' : '保存'),
        const ZxDocAction(label: '完成开单', primary: true),
        const ZxDocAction(label: '分享', share: true),
      ];
    }
    if (_isPurchaseFlow) {
      switch (_purchaseStage) {
        case 0:
          return const [
            ZxDocAction(label: '保存'),
            ZxDocAction(label: '完成开单', primary: true),
            ZxDocAction(label: '分享', share: true),
          ];
        case 1:
          return const [
            ZxDocAction(label: '退回'),
            ZxDocAction(label: '完成验收', primary: true),
            ZxDocAction(label: '分享', share: true),
          ];
        default:
          return const [
            ZxDocAction(label: '退回'),
            ZxDocAction(label: '完成入库', primary: true, needsSaved: true),
            ZxDocAction(label: '分享', share: true),
          ];
      }
    }
    if (!_isSaleFlow) return _cfg.actions;
    switch (_saleStage) {
      case 0:
        return const [
          ZxDocAction(label: '保存'),
          ZxDocAction(label: '完成开单', primary: true),
          ZxDocAction(label: '分享', share: true),
        ];
      case 1:
        return const [
          ZxDocAction(label: '退回'),
          ZxDocAction(label: '完成拣货', primary: true),
          ZxDocAction(label: '分享', share: true),
        ];
      case 2:
        return const [
          ZxDocAction(label: '退回'),
          ZxDocAction(label: '完成配送', primary: true, needsSaved: true),
          ZxDocAction(label: '分享', share: true),
        ];
      default:
        return const [
          ZxDocAction(label: '保存'),
          ZxDocAction(label: '完成收款', primary: true),
          ZxDocAction(label: '分享', share: true),
        ];
    }
  }


  List<_VerifiedDoc> _buildVerifiedDocsForParty(String party) {
    final name = party.trim();
    if (name.isEmpty) return <_VerifiedDoc>[];
    final isReceipt = _docKey == 'sale_receipt';
    final balances = isReceipt ? _receivables : _payables;
    final partyId = _intValue(isReceipt ? 'customerId' : 'supplierId');
    final out = <_VerifiedDoc>[];
    for (final b in balances) {
      final matched = partyId > 0
          ? b.partyId == partyId
          : b.partyName.trim() == name;
      if (!matched) continue;
      if (b.balance <= 0) continue;
      final st = b.status.trim().toUpperCase();
      if (st == 'CLOSED' || st == 'SETTLED' || st == 'PAID' || st == 'VOIDED') {
        continue;
      }
      out.add(_VerifiedDoc(
        no: b.sourceNo.isNotEmpty ? b.sourceNo : 'YS-${b.id}',
        amount: b.balance,
        refId: b.id,
      ));
    }
    return out;
  }

  void _refreshVerifiedDocsForParty() {
    final party = _docKey == 'sale_receipt'
        ? (_model.value('customerName') ?? '').toString()
        : (_model.value('supplierName') ?? '').toString();
    _verifiedDocs
      ..clear()
      ..addAll(_buildVerifiedDocsForParty(party));
  }

  /// 源单直达（/pages/sales/settlement?doc=...&source=...）：
  /// 自动带出源单客户/供应商并核销该往来单位名下全部单据；源单本身预勾选。
  void _hydrateSourceBill(String no, {bool notify = true}) {
    final id = no.trim();
    if (id.isEmpty) return;
    _sourceBill = id;
    final isPurchase = _docKey == 'pur_payment' || _docKey == 'pur_return';
    final pool = isPurchase ? _purchaseOrders : _saleBills;
    ZxTradeSourceBill? item;
    for (final m in pool) {
      if (m.billNo == id) {
        item = m;
        break;
      }
    }
    if (item != null) {
      final isReceipt = _docKey == 'sale_receipt';
      // 真实列表无往来单位 id（/admin/sale-bills、/admin/purchase-orders）：
      // 列表没带 id 时按已加载的真实客户/供应商名称匹配；id<=0 不覆盖已选值。
      final resolvedId = item.partyId > 0
          ? item.partyId
          : _partyIdFromMasters(isPurchase, item.partyName);
      if (isReceipt || _docKey == 'sale_return') {
        final ctype = _customerTypeFromMasters(item.partyName);
        if (ctype.isNotEmpty) _model.setValue('customerType', ctype);
        if (resolvedId > 0) _model.setValue('customerId', resolvedId);
        _model.setValue('customerName', item.partyName);
      } else {
        if (resolvedId > 0) _model.setValue('supplierId', resolvedId);
        _model.setValue('supplierName', item.partyName);
      }
      _verifiedDocs
        ..clear()
        ..addAll(_buildVerifiedDocsForParty(item.partyName));
      if (!_verifiedDocs.any((d) => d.no == id)) {
        _verifiedDocs.insert(0, _VerifiedDoc(no: id, amount: item.amount));
      }
      final hit = _verifiedDocs.firstWhere((d) => d.no == id);
      hit.checked = true;
      if (hit.verifyAmount <= 0) {
        hit.verifyAmount = hit.amount > 0 ? hit.amount : item.amount;
      }
      _receiptAmount = zxFormatEditable(item.amount);
      _prepayDeduct = _docKey == 'pur_payment' ? '0' : '';
    }
    if (notify && mounted) setState(() {});
  }

  void _switchSettlementDoc(String key) {
    if (_settlementDoc == key || !_isSettlementWidget || _hasSourceFlow) return;
    if (_paymentOverlay.isShowing) _paymentOverlay.hide();
    _model.setValue('customerId', null);
    _model.setValue('customerName', '');
    _model.setValue('supplierId', null);
    _model.setValue('supplierName', '');
    _model.setValue('storeName', zxDefaultStoreName);
    setState(() {
      _settlementDoc = key;
      _cfg = resolveDocConfig(key);
      _saved = false;
      _sourceBill = '';
      _paymentMethod = 'CASH';
      _deliveryMethod = '送货上门';
      _orderDate = _today();
      _receiptAmount = '0';
      _prepayDeduct = key == 'pur_payment' ? '0' : '';
      _remark = '';
      _verifiedDocs.clear();
      _paymentOpen = false;
      _orderStatus = 'pending';
    });
  }

  void _switchReturnsDoc(String key) {
    if (_returnsDoc == key || !_isReturnsWidget) return;
    if (_paymentOverlay.isShowing) _paymentOverlay.hide();
    _model.setValue('customerId', null);
    _model.setValue('customerName', '');
    _model.setValue('supplierId', null);
    _model.setValue('supplierName', '');
    _model.setValue('storeName', zxDefaultStoreName);
    _model.setRows('items', []);
    setState(() {
      _returnsDoc = key;
      _cfg = resolveDocConfig(key);
      _saved = false;
      _sourceBill = '';
      _returnReason = '';
      _remark = '';
      _orderDate = _today();
      _receiptAmount = '';
      _prepayDeduct = '';
      _verifiedDocs.clear();
      _paymentOpen = false;
    });
  }

  void _syncReturnSourceWithParty() {
    if (!_isReturnDoc || _sourceBill.isEmpty) return;
    final party = _docKey == 'pur_return'
        ? (_model.value('supplierName') ?? '').toString()
        : (_model.value('customerName') ?? '').toString();
    final pool = _docKey == 'pur_return' ? _purchaseOrders : _saleBills;
    ZxTradeSourceBill? src;
    for (final r in pool) {
      if (r.billNo == _sourceBill) {
        src = r;
        break;
      }
    }
    if (src == null || src.partyName != party) {
      _sourceBill = '';
      _model.setRows('items', []);
    }
  }

  void _closePaymentMenu() {
    if (_paymentOverlay.isShowing) _paymentOverlay.hide();
    if (mounted && _paymentOpen) setState(() => _paymentOpen = false);
  }

  void _togglePaymentOpen() {
    if (_saved) return;
    if (_paymentOpen) {
      _closePaymentMenu();
      return;
    }
    setState(() => _paymentOpen = true);
    _paymentOverlay.show();
  }

  void _selectPayment(String value) {
    if (_paymentOverlay.isShowing) _paymentOverlay.hide();
    setState(() {
      _paymentMethod = value;
      _paymentOpen = false;
    });
  }

  void _syncReceiptAmountFromVerified() {
    if (_docKey == 'sale_receipt') {
      _receiptAmount = zxFormatEditable(_verifiedTotal);
    }
  }

  void _toggleVerify(int index) {
    if (index < 0 || index >= _verifiedDocs.length) return;
    setState(() {
      final d = _verifiedDocs[index];
      d.checked = !d.checked;
      if (d.checked && d.verifyAmount <= 0) d.verifyAmount = d.amount;
      _syncReceiptAmountFromVerified();
    });
  }

  void _onVerifyAmountChanged(int index, String raw) {
    if (index < 0 || index >= _verifiedDocs.length) return;
    setState(() {
      final n = zxToNumber(raw);
      _verifiedDocs[index].verifyAmount = n < 0 ? 0 : n;
      _syncReceiptAmountFromVerified();
    });
  }

  String _today() {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${now.year}-${two(now.month)}-${two(now.day)}';
  }

  void _toast(String message, {bool success = false}) {
    if (!mounted) return;
    showZxToast(context, message, success: success);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.detailMode &&
        (_detailLoading || _detailError != null || _detailNotFound)) {
      return Scaffold(
        backgroundColor: ZxColors.background,
        body: Column(
          children: [
            _buildHeader(context),
            Expanded(child: _buildDetailState()),
          ],
        ),
      );
    }
    final bottom = MediaQuery.of(context).padding.bottom;
    final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;
    return Scaffold(
      backgroundColor: ZxColors.background,
      body: Stack(
        children: [
          Column(
            children: [
              _buildHeader(context),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 90),
                  child: AnimatedBuilder(
                    animation: _enterAnim,
                    builder: (_, child) {
                      final v = _enterAnim.value;
                      return Opacity(
                        opacity: v,
                        child: Transform.translate(
                          offset: Offset(0, 12 * (1 - v)),
                          child: child,
                        ),
                      );
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_isSaleFlow || _isPurchaseFlow || _hasSourceFlow)
                          _buildFlowBar(),
                        if (_isSettlementWidget && !_hasSourceFlow)
                          _buildSettlementTabs(),
                        if (_isReturnsWidget) _buildReturnsTabs(),
                        IgnorePointer(
                          ignoring: _saved,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_isSettlementDoc) ...[
                                if (_cfg.showStore) _buildStoreCard(),
                                _flashWrap(
                                  'receiptCustomer',
                                  KeyedSubtree(
                                    key: _receiptCustomerKey,
                                    child: _flashWrap(
                                      'supplier',
                                      KeyedSubtree(
                                        key: _supplierKey,
                                        child: _buildSettlementInfoCard(),
                                      ),
                                      radius: 16,
                                    ),
                                  ),
                                  radius: 16,
                                ),
                              ] else ...[
                                if (_cfg.showStore) _buildStoreCard(),
                                if (_cfg.showReturnHeader) _buildReturnHeader(),
                                if (_isReturnDoc)
                                  _buildReturnInfoCard()
                                else if (_cfg.showSupplier ||
                                    _cfg.showCustomer ||
                                    _cfg.showDelivery ||
                                    _cfg.showOrderDate ||
                                    _cfg.showDeliveryDate)
                                  _flashWrap(
                                    'supplier',
                                    KeyedSubtree(
                                      key: _supplierKey,
                                      child: _buildInfoCard(),
                                    ),
                                    radius: 16,
                                  ),
                                if (_cfg.showBatch) _buildBatchCard(),
                              ],
                            ],
                          ),
                        ),
                        if (_cfg.showProducts)
                          _flashWrap(
                            'products',
                            KeyedSubtree(
                              key: _productsKey,
                              child: _buildProductsCard(),
                            ),
                            radius: 16,
                          ),
                        IgnorePointer(
                          ignoring: _saved,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_cfg.showVerify) _buildVerifyCard(),
                              if (_cfg.showAmount)
                                _flashWrap(
                                  'amount',
                                  KeyedSubtree(
                                    key: _amountKey,
                                    child: _buildAmountCard(),
                                  ),
                                  radius: 16,
                                ),
                              if (_cfg.showRemark) _buildRemarkCard(),
                              if (_cfg.showTax) _buildTaxCard(),
                              _buildSummaryCard(),
                              const SizedBox(height: 20),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (!keyboardOpen)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _buildBottomBar(bottom),
            ),
        ],
      ),
    );
  }

  Widget _buildDetailState() {
    if (_detailLoading) {
      return const Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: ZxColors.primary,
          ),
        ),
      );
    }
    final error = _detailError;
    if (error != null && error.isNotEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20.8, vertical: 60),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 36, color: ZxColors.gray300),
              const SizedBox(height: 10),
              const Text(
                '单据详情加载失败',
                key: ValueKey('order-detail-error'),
                style: TextStyle(fontSize: 15, color: ZxColors.textPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                error,
                key: ValueKey('order-detail-error-message'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: ZxColors.gray500),
              ),
              const SizedBox(height: 14),
              GestureDetector(
                key: const ValueKey('order-detail-retry'),
                behavior: HitTestBehavior.opaque,
                onTap: _retryDetail,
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
        ),
      );
    }
    final no = (widget.billNo ?? '').trim();
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20.8, vertical: 80),
        child: Text(
          no.isEmpty ? '缺少单据编号' : '单据不存在或已失效',
          key: const ValueKey('order-detail-empty'),
          style: const TextStyle(fontSize: 15, color: ZxColors.gray400),
        ),
      ),
    );
  }

  Widget _buildFlowBar() {
    if (_hasSourceFlow) {
      return _DocFlowBar(
        kind: _docKey == 'pur_payment' ? 'purchase' : 'sale',
        stage: 3,
        onStepTap: _onFlowStepTap,
      );
    }
    if (_isPurchaseFlow) {
      return _DocFlowBar(
        kind: 'purchase',
        stage: _purchaseStage,
        onStepTap: _onFlowStepTap,
      );
    }
    return _DocFlowBar(
      kind: 'sale',
      stage: _saleStage,
      onStepTap: _onFlowStepTap,
    );
  }

  void _onFlowStepTap(int index) {
    if (widget.detailMode) return;
    if (_hasSourceFlow) return;
    if (_isPurchaseFlow) {
      if (index <= 1) {
        _setPurchaseStage(index);
        return;
      }
      if (index == 2) {
        _setPurchaseStage(2);
        return;
      }
      _toast('请先完成入库并转付款单');
      return;
    }
    if (!_isSaleFlow) return;
    if (index == 0) {
      _setSaleStage(0);
      return;
    }
    if (index <= 2) {
      if (index > _saleStage && _saleStage == 1 && !_ensureTraceComplete()) {
        return;
      }
      _setSaleStage(index);
      return;
    }
    _flashInvalid('primary');
  }

  Widget _buildHeader(BuildContext context) {
    return SafeArea(
      top: true,
      bottom: false,
      child: Container(
        height: 45.76,
        // H5 page-hd：左右 32rpx(16.64)，返回按钮 88rpx 带 margin-left -28rpx
        // 视觉起点 x=2.08、宽 45、与标题相距 24rpx(12.48)。
        padding: const EdgeInsets.only(left: 2.08, right: 16.64),
        decoration: const BoxDecoration(
          color: ZxColors.surface,
          boxShadow: [
            BoxShadow(
                color: Color(0x0A000000),
                blurRadius: 4.16,
                offset: Offset(0, 1.04)),
          ],
        ),
        child: Row(
          children: [
            ZxPressable(
              pressedScale: 0.88,
              onTap: () {
                if (widget.onBack != null) {
                  widget.onBack!();
                } else if (Navigator.of(context).canPop()) {
                  Navigator.of(context).pop();
                }
              },
              child: const SizedBox(
                width: 45,
                height: 45,
                child: Center(
                  child: Icon(Icons.arrow_back_ios_new,
                      size: 18, color: ZxColors.gray700),
                ),
              ),
            ),
            const SizedBox(width: 12.48),
            Expanded(
              child: Text(
                widget.detailMode ? '${_cfg.title}详情' : _cfg.title,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: ZxColors.textPrimary,
                  letterSpacing: -0.31,
                ),
              ),
            ),
            const SizedBox(width: 12.48),
            _buildStatusPill(),
            const SizedBox(width: 12.48),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _openQuickPrint,
              child: const SizedBox(
                width: 35.36,
                height: 35.36,
                child: Center(
                  child:
                      Icon(Icons.more_vert, size: 19, color: ZxColors.gray600),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String get _headerStatusText {
    final editLabel = _saved ? '已保存' : '编辑中';
    var docLabel = '';
    if (_docKey == 'sale_order' || _docKey == 'pur_order') {
      docLabel = _orderStatus == 'confirmed' ? '已确认' : '待确认';
    } else if (_docKey == 'sale_return' || _docKey == 'pur_return') {
      docLabel = '待退款';
    }
    return docLabel.isEmpty ? editLabel : '$docLabel · $editLabel';
  }

  Widget _buildStatusPill() {
    final saved = _saved;
    final fg = saved ? const Color(0xFF059669) : const Color(0xFFEA580C);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10.4, vertical: 3.12),
      decoration: BoxDecoration(
        color: saved ? const Color(0xFFECFDF5) : const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6.24,
            height: 6.24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: fg,
            ),
          ),
          const SizedBox(width: 5.2),
          Text(
            _headerStatusText,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  Widget _card({required String? title, required Widget child, String? badge}) {
    return Container(
      margin: const EdgeInsets.fromLTRB(14.56, 0, 14.56, 12.48),
      padding: const EdgeInsets.all(16.64),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(16.64),
        border: Border.all(color: const Color(0x08000000), width: 0.57),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 8.32,
            offset: Offset(0, 2.08),
          ),
          BoxShadow(
            color: Color(0x0D000000),
            blurRadius: 4.16,
            offset: Offset(0, 1.04),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null && title.isNotEmpty) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: ZxColors.textPrimary,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
                if (badge != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8.32, vertical: 2.08),
                    decoration: BoxDecoration(
                      color: ZxColors.primarySoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: ZxColors.primary,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12.48),
          ],
          child,
        ],
      ),
    );
  }

  Widget _buildStoreCard() {
    final name = (_model.value('storeName') ?? '').toString().isEmpty
        ? '默认门店'
        : _model.value('storeName').toString();
    final card = KeyedSubtree(
      key: _storeKey,
      child: ZxPressable(
        pressedScale: 0.99,
        onTap: _pickStore,
        child: Container(
          margin: const EdgeInsets.fromLTRB(14.56, 12.48, 14.56, 12.48),
          padding: const EdgeInsets.all(16.64),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [ZxColors.primary, ZxColors.primaryActive],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16.64),
            boxShadow: const [
              BoxShadow(
                color: Color(0x382563EB),
                blurRadius: 18.72,
                offset: Offset(0, 6.24),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              Container(
                width: 33,
                height: 33,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child:
                    const Icon(Icons.storefront, size: 17, color: Colors.white),
              ),
              const SizedBox(width: 12.48),
              Expanded(
                child: Row(
                  children: [
                    Text(
                      '当前门店',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        color: Colors.white.withValues(alpha: 0.8),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        name,
                        textAlign: TextAlign.right,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w400,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '›',
                style: TextStyle(
                  fontSize: 17,
                  height: 1,
                  color: Colors.white.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return _flashWrap('store', card, radius: 16);
  }

  Widget _buildReturnsTabs() {
    const tabs = [
      ('sale_return', '销售退货'),
      ('pur_return', '采购退货'),
    ];
    return Container(
      decoration: const BoxDecoration(
        color: ZxColors.surface,
        border: Border(
          bottom: BorderSide(color: Color(0x0D000000), width: 0.5),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12.48, vertical: 6.24),
      child: Row(
        children: [
          for (var i = 0; i < tabs.length; i++) ...[
            if (i > 0) const SizedBox(width: 8.32),
            Expanded(
              child: Builder(builder: (context) {
                final active = _docKey == tabs[i].$1;
                return ZxPressable(
                  key: ValueKey('returns-tab-${tabs[i].$1}'),
                  pressedScale: 0.96,
                  onTap: () => _switchReturnsDoc(tabs[i].$1),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        vertical: 6.24, horizontal: 4.16),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: active ? ZxColors.primarySoft : ZxColors.gray50,
                      borderRadius: BorderRadius.circular(12.48),
                      border: Border.all(
                        color: active
                            ? const Color(0x262563EB)
                            : Colors.transparent,
                        width: 0.57,
                      ),
                    ),
                    child: Text(
                      tabs[i].$2,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                        color: active ? ZxColors.primary : ZxColors.gray500,
                      ),
                    ),
                  ),
                );
              }),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSettlementTabs() {
    const tabs = [
      ('sale_receipt', '收款单'),
      ('pur_payment', '付款单'),
    ];
    return Container(
      decoration: const BoxDecoration(
        color: ZxColors.surface,
        border: Border(
          bottom: BorderSide(color: Color(0x0D000000), width: 0.5),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12.48, vertical: 6.24),
      child: Row(
        children: [
          for (var i = 0; i < tabs.length; i++) ...[
            if (i > 0) const SizedBox(width: 8.32),
            Expanded(
              child: Builder(builder: (context) {
                final active = _docKey == tabs[i].$1;
                return ZxPressable(
                  key: ValueKey('settlement-tab-${tabs[i].$1}'),
                  pressedScale: 0.96,
                  onTap: () => _switchSettlementDoc(tabs[i].$1),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        vertical: 6.24, horizontal: 4.16),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: active ? ZxColors.primarySoft : ZxColors.gray50,
                      borderRadius: BorderRadius.circular(12.48),
                      border: Border.all(
                        color: active
                            ? const Color(0x262563EB)
                            : Colors.transparent,
                        width: 0.57,
                      ),
                    ),
                    child: Text(
                      tabs[i].$2,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                        color: active ? ZxColors.primary : ZxColors.gray500,
                      ),
                    ),
                  ),
                );
              }),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSettlementInfoCard() {
    final isPayment = _docKey == 'pur_payment';
    final rows = <Widget>[];
    if (isPayment) {
      final supplier = (_model.value('supplierName') ?? '').toString();
      rows.add(_infoRow(
        icon: Icons.people_outline,
        label: '供应商',
        value: supplier.isEmpty ? '请选择供应商' : supplier,
        placeholder: supplier.isEmpty,
        onTap: _pickSupplier,
        last: false,
      ));
    } else {
      final customer = (_model.value('customerName') ?? '').toString();
      rows.add(_infoRow(
        icon: Icons.people_outline,
        label: _cfg.receiptCustomerLabel,
        value: customer.isEmpty ? '请选择客户' : customer,
        placeholder: customer.isEmpty,
        onTap: _pickCustomer,
        last: false,
      ));
    }
    rows.add(CompositedTransformTarget(
      link: _paymentLink,
      child: _infoRow(
        icon: Icons.account_balance_wallet_outlined,
        label: _cfg.paymentLabel,
        value: _paymentLabel,
        placeholder: false,
        onTap: _togglePaymentOpen,
        last: false,
        dropdownOpen: _paymentOpen,
      ),
    ));
    rows.add(_infoRow(
      icon: Icons.calendar_today_outlined,
      label: _cfg.orderDateLabel,
      value: _orderDate,
      placeholder: false,
      onTap: () => _pickDate(_orderDate, (v) => setState(() => _orderDate = v)),
      last: true,
      showArrow: false,
    ));
    return _card(
      title: null,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return OverlayPortal(
            controller: _paymentOverlay,
            overlayChildBuilder: (overlayContext) {
              return CompositedTransformFollower(
                link: _paymentLink,
                showWhenUnlinked: false,
                targetAnchor: Alignment.bottomLeft,
                followerAnchor: Alignment.topLeft,
                offset: const Offset(0, -1),
                child: Align(
                  alignment: Alignment.topLeft,
                  widthFactor: 1,
                  heightFactor: 1,
                  child: SizedBox(
                    width: constraints.maxWidth,
                    child: TapRegion(
                      groupId: _paymentTapGroup,
                      onTapOutside: (_) => _closePaymentMenu(),
                      child: _buildPaymentMenu(),
                    ),
                  ),
                ),
              );
            },
            child: TapRegion(
              groupId: _paymentTapGroup,
              child: Column(children: rows),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPaymentMenu() {
    return Container(
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(8.32),
        border: Border.all(color: const Color(0xFFE5E5E5), width: 0.57),
        boxShadow: const [
          BoxShadow(
            color: Color(0x26000000),
            blurRadius: 16.64,
            offset: Offset(0, 6.24),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final opt in kPaymentOptions)
            GestureDetector(
              key: ValueKey('payment-option-${opt.value}'),
              behavior: HitTestBehavior.opaque,
              onTap: () => _selectPayment(opt.value),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                padding: const EdgeInsets.symmetric(
                    horizontal: 12.48, vertical: 11.44),
                decoration: BoxDecoration(
                  color: _paymentMethod == opt.value
                      ? ZxColors.primarySoft
                      : Colors.transparent,
                  border: opt == kPaymentOptions.last
                      ? null
                      : const Border(
                          bottom: BorderSide(color: ZxColors.gray100, width: 1),
                        ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        opt.label,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: _paymentMethod == opt.value
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: _paymentMethod == opt.value
                              ? ZxColors.primary
                              : ZxColors.gray700,
                        ),
                      ),
                    ),
                    if (_paymentMethod == opt.value)
                      const Icon(Icons.check,
                          size: 16, color: ZxColors.primary),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildReturnHeader() {
    return _card(
      title: null,
      child: Column(
        children: [
          _returnFormRow(
            label: '退货原因',
            value: _returnReason.isEmpty ? '请选择' : _returnReason,
            placeholder: _returnReason.isEmpty,
            onTap: _pickReturnReason,
            last: false,
          ),
          _returnFormRow(
            label: '退货仓库',
            value: (_model.value('storeName') ?? zxDefaultStoreName).toString(),
            placeholder: false,
            onTap: _pickStore,
            last: true,
          ),
        ],
      ),
    );
  }

  Widget _returnFormRow({
    required String label,
    required String value,
    required bool placeholder,
    required VoidCallback onTap,
    required bool last,
  }) {
    return ZxPressable(
      pressedScale: 0.99,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11.44),
        decoration: last
            ? null
            : const BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: ZxColors.gray100, width: 1),
                ),
              ),
        child: Row(
          children: [
            Text(label,
                style: const TextStyle(fontSize: 13, color: ZxColors.gray400)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 15,
                  color: placeholder ? ZxColors.gray300 : ZxColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 4),
            const Text('›',
                style: TextStyle(
                    fontSize: 17, height: 1, color: ZxColors.gray300)),
          ],
        ),
      ),
    );
  }

  Widget _buildReturnInfoCard() {
    final isPurchase = _docKey == 'pur_return';
    final sourceLabel = isPurchase ? '关联采购订单' : '关联销售单';
    final sourceHint = isPurchase ? '请选择采购订单' : '请选择销售单';
    final partyLabel = isPurchase ? '供应商' : _cfg.receiptCustomerLabel;
    final partyHint = isPurchase ? '请选择供应商' : '请选择客户';
    final party = isPurchase
        ? (_model.value('supplierName') ?? '').toString()
        : (_model.value('customerName') ?? '').toString();
    return _card(
      title: null,
      child: Column(
        children: [
          // 先选客户/供应商，再在下方关联具体单据（支持只退某一张单的某个商品）
          _infoRow(
            icon: Icons.people_outline,
            label: partyLabel,
            value: party.isEmpty ? partyHint : party,
            placeholder: party.isEmpty,
            onTap: isPurchase ? _pickSupplier : _pickCustomer,
            last: false,
          ),
          _infoRow(
            icon: Icons.insert_drive_file_outlined,
            label: sourceLabel,
            value: _sourceBill.isEmpty ? sourceHint : _sourceBill,
            placeholder: _sourceBill.isEmpty,
            onTap: _pickSourceBill,
            last: true,
          ),
        ],
      ),
    );
  }

  Widget _buildDeliveryMenu() {
    return Container(
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: ZxColors.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x26000000),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final opt in kDeliveryOptions)
            ZxPressable(
              pressedScale: 1.0,
              onTap: () => _selectDelivery(opt),
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 13),
                decoration: BoxDecoration(
                  color: opt == _deliveryMethod
                      ? ZxColors.primarySoft
                      : Colors.transparent,
                  border: Border(
                    bottom: opt == kDeliveryOptions.last
                        ? BorderSide.none
                        : const BorderSide(color: ZxColors.gray100, width: 1),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        opt,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: opt == _deliveryMethod
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: opt == _deliveryMethod
                              ? ZxColors.primary
                              : ZxColors.gray700,
                        ),
                      ),
                    ),
                    if (opt == _deliveryMethod)
                      const Icon(Icons.check,
                          size: 16, color: ZxColors.primary),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBatchCard() {
    final showBatchNo = _model.rows('items').any((r) => r.batchOn);
    final received = _invoiceStatus == 'received';
    final rows = <Widget>[];
    if (showBatchNo) {
      rows.add(Row(
        children: [
          const Text('批次号',
              style: TextStyle(fontSize: 13, color: ZxColors.gray500)),
          const SizedBox(width: 12),
          Expanded(
            child: ZxBoundTextField(
              value: _batchNo,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 13,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w600,
                color: ZxColors.primary,
              ),
              onChanged: (v) => setState(() => _batchNo = v),
              decoration: const InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                hintText: '录入批次号',
                hintStyle: TextStyle(fontSize: 13, color: ZxColors.gray300),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
        ],
      ));
    }
    if (_cfg.showBatch) {
      rows.add(Row(
        children: [
          const Text('到票状态',
              style: TextStyle(fontSize: 13, color: ZxColors.gray500)),
          const Spacer(),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(
              () => _invoiceStatus = received ? 'pending' : 'received',
            ),
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 8.32, vertical: 2.08),
              decoration: BoxDecoration(
                color: received
                    ? const Color(0xFFECFDF5)
                    : const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                received ? '已到票' : '待到票',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: received
                      ? const Color(0xFF059669)
                      : const Color(0xFFD97706),
                ),
              ),
            ),
          ),
        ],
      ));
    }
    return _card(
      title: null,
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 10.4),
              decoration: i == rows.length - 1
                  ? null
                  : const BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: ZxColors.gray100, width: 1),
                      ),
                    ),
              child: rows[i],
            ),
        ],
      ),
    );
  }

  Widget _buildInfoCard() {
    final rows = <Widget>[];
    var totalRows = 0;
    if (_cfg.showSupplier) totalRows++;
    if (_cfg.showCustomer) totalRows++;
    if (_cfg.showDelivery) totalRows++;
    if (_cfg.showOrderDate) totalRows++;
    if (_cfg.showDeliveryDate) totalRows++;

    void addRow(Widget row) => rows.add(row);

    if (_cfg.showSupplier) {
      final supplier = (_model.value('supplierName') ?? '').toString();
      addRow(_infoRow(
        icon: Icons.people_outline,
        label: '供应商',
        value: supplier.isEmpty ? '请选择供应商' : supplier,
        placeholder: supplier.isEmpty,
        onTap: _pickSupplier,
        last: rows.length == totalRows - 1,
      ));
    }
    if (_cfg.showCustomer) {
      final customer = (_model.value('customerName') ?? '').toString();
      final isOrder = _docKey == 'sale_order' || _docKey == 'sale_ticket';
      addRow(_infoRow(
        icon: Icons.people_outline,
        label: '客户',
        value: customer.isEmpty ? (isOrder ? '散客' : '请选择客户') : customer,
        placeholder: customer.isEmpty,
        onTap: _pickCustomer,
        last: rows.length == totalRows - 1,
      ));
    }
    if (_cfg.showDelivery) {
      addRow(CompositedTransformTarget(
        link: _deliveryLink,
        child: _infoRow(
          icon: Icons.local_shipping_outlined,
          label: '配送方式',
          value: _deliveryMethod,
          placeholder: false,
          onTap: () => _setDeliveryOpen(!_deliveryOpen),
          last: rows.length == totalRows - 1,
          dropdownOpen: _deliveryOpen,
        ),
      ));
    }
    if (_cfg.showOrderDate) {
      addRow(_infoRow(
        icon: Icons.calendar_today_outlined,
        label: _cfg.orderDateLabel,
        value: _orderDate,
        placeholder: false,
        onTap: () =>
            _pickDate(_orderDate, (v) => setState(() => _orderDate = v)),
        last: rows.length == totalRows - 1,
        showArrow: false,
      ));
    }
    if (_cfg.showDeliveryDate) {
      addRow(_infoRow(
        icon: Icons.event_available_outlined,
        label: _cfg.deliveryDateLabel,
        value: _deliveryDate.isEmpty ? '请选择' : _deliveryDate,
        placeholder: _deliveryDate.isEmpty,
        onTap: () =>
            _pickDate(_deliveryDate, (v) => setState(() => _deliveryDate = v)),
        last: rows.length == totalRows - 1,
        showArrow: false,
      ));
    }
    return _card(
      title: null,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return OverlayPortal(
            controller: _deliveryOverlay,
            overlayChildBuilder: (overlayContext) {
              return CompositedTransformFollower(
                link: _deliveryLink,
                showWhenUnlinked: false,
                targetAnchor: Alignment.bottomLeft,
                followerAnchor: Alignment.topLeft,
                offset: const Offset(0, -1),
                child: Align(
                  alignment: Alignment.topLeft,
                  widthFactor: 1,
                  heightFactor: 1,
                  child: SizedBox(
                    width: constraints.maxWidth,
                    child: _buildDeliveryMenu(),
                  ),
                ),
              );
            },
            child: Column(children: rows),
          );
        },
      ),
    );
  }

  Widget _infoRow({
    required IconData icon,
    required String label,
    required String value,
    required bool placeholder,
    required VoidCallback onTap,
    bool last = false,
    bool showArrow = true,
    bool dropdownOpen = false,
  }) {
    return ZxPressable(
      pressedScale: 0.99,
      onTap: onTap,
      child: Container(
        height: 56.45,
        decoration: BoxDecoration(
          border: last
              ? null
              : const Border(
                  bottom: BorderSide(color: ZxColors.gray100, width: 1)),
        ),
        child: Row(
          children: [
            Container(
              width: 33,
              height: 33,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ZxColors.primarySoft,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 17, color: ZxColors.primary),
            ),
            const SizedBox(width: 12),
            Text(label,
                style: const TextStyle(fontSize: 13, color: ZxColors.gray400)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 15,
                  color: placeholder ? ZxColors.gray300 : ZxColors.textPrimary,
                ),
              ),
            ),
            if (showArrow && !_saved) ...[
              const SizedBox(width: 4),
              AnimatedRotation(
                turns: dropdownOpen ? 0.25 : 0,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                child: const Icon(Icons.chevron_right,
                    size: 16, color: ZxColors.gray300),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildProductsCard() {
    final rows = _model.rows('items');
    return _card(
      title: '商品明细',
      badge: '${rows.length} 项',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                  vertical: 35.36, horizontal: 16.64),
              child: Column(
                children: [
                  const ZxEsBoxIcon(size: 47.84),
                  const SizedBox(height: 12.48),
                  const Text(
                    '暂无商品',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: ZxColors.gray500,
                    ),
                  ),
                  const SizedBox(height: 5.2),
                  const Text(
                    '点击下方「添加商品」或「扫码」快速录入',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: ZxColors.gray400),
                  ),
                ],
              ),
            )
          else
            for (final row in rows)
              _SaleItemRow(
                model: _model,
                row: row,
                last: identical(row, rows.last),
                purchase: _cfg.docMain == 'purchase',
                locked: _saved,
                showTrace: _docKey != 'sale_order' && _docKey != 'pur_order',
                traceEditable: !_saved ||
                    (_isSaleFlow && (_saleStage == 1 || _saleStage == 2)),
                traceKey: _traceKeys.putIfAbsent(row.id, GlobalKey.new),
                traceWrapper: (child) =>
                    _flashWrap('trace:${row.id}', child, radius: 8),
                onPickExpiry: () => _pickDate(
                  row.expiryDate,
                  (v) => _model.updateRow(
                      'items', row.id, (r) => r.expiryDate = v),
                ),
              ),
          if (!_saved) ...[
            const SizedBox(height: 12.48),
            Row(
              children: [
                Expanded(
                  child: _pillButton('添加商品',
                      primary: true, onTap: _openProductPicker),
                ),
                const SizedBox(width: 10.4),
                Expanded(
                  child: _pillButton('扫码', primary: false, onTap: _openScanAdd),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _pillButton(String label,
      {required bool primary, required VoidCallback onTap}) {
    final fg = primary ? ZxColors.primary : ZxColors.gray600;
    return ZxPressable(
      pressedScale: 0.97,
      onTap: onTap,
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: primary ? ZxColors.primarySoft : ZxColors.gray50,
          borderRadius: BorderRadius.circular(12.48),
          border: Border.all(
            color: primary ? const Color(0x262563EB) : ZxColors.border,
            width: 0.57,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (primary)
              Icon(Icons.add, size: 18, color: fg)
            else
              ZxScanIcon(size: 18, color: fg),
            const SizedBox(width: 6.24),
            Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVerifyCard() {
    final checkedCount = _verifiedDocs.where((d) => d.checked).length;
    return _card(
      title: '待核销单据',
      badge: '$checkedCount/${_verifiedDocs.length}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_verifiedDocs.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 35.36, horizontal: 16.64),
              child: Column(
                children: [
                  ZxEsBoxIcon(size: 47.84),
                  SizedBox(height: 12.48),
                  Text(
                    '暂无可核销单据',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: ZxColors.gray500,
                    ),
                  ),
                ],
              ),
            )
          else
            for (var i = 0; i < _verifiedDocs.length; i++)
              _buildVerifyRow(
                _verifiedDocs[i],
                i,
                last: i == _verifiedDocs.length - 1 && _docKey != 'pur_payment',
              ),
          if (_docKey == 'pur_payment') _buildPrepayRow(),
        ],
      ),
    );
  }

  Widget _buildVerifyRow(_VerifiedDoc d, int index, {required bool last}) {
    final prefix = _docKey == 'sale_receipt' ? '销售单' : '采购订单';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10.4),
      decoration: last
          ? null
          : const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: ZxColors.gray100, width: 1),
              ),
            ),
      child: Row(
        children: [
          GestureDetector(
            key: ValueKey('verify-check-${d.no}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _toggleVerify(index),
            child: Container(
              width: 20.8,
              height: 20.8,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: d.checked ? ZxColors.primary : Colors.transparent,
                border: Border.all(
                  color: d.checked ? ZxColors.primary : ZxColors.gray300,
                  width: 2.08,
                ),
              ),
              child: d.checked
                  ? const Icon(Icons.check, size: 12.5, color: Colors.white)
                  : null,
            ),
          ),
          const SizedBox(width: 10.4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$prefix ${d.no}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      const TextStyle(fontSize: 12.48, color: ZxColors.gray400),
                ),
                const SizedBox(height: 2.08),
                Text(
                  '¥${zxFormatMoney(d.amount)}',
                  style: const TextStyle(
                    fontSize: 14.56,
                    fontWeight: FontWeight.w700,
                    fontFamily: 'monospace',
                    color: ZxColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10.4),
          SizedBox(
            width: 83.2,
            height: 33.28,
            child: ZxBoundTextField(
              key: ValueKey('verify-input-${d.no}'),
              value: d.verifyAmount > 0 ? zxFormatEditable(d.verifyAmount) : '',
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 13.52,
                fontFamily: 'monospace',
                color: ZxColors.textPrimary,
              ),
              onChanged: (v) => _onVerifyAmountChanged(index, v),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                hintText: '核销额',
                hintStyle:
                    const TextStyle(fontSize: 13.52, color: ZxColors.gray300),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 8.32, vertical: 0),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8.32),
                  borderSide:
                      const BorderSide(color: Color(0xFFE5E5E5), width: 0.57),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8.32),
                  borderSide:
                      const BorderSide(color: Color(0xFFE5E5E5), width: 0.57),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8.32),
                  borderSide:
                      const BorderSide(color: ZxColors.primary, width: 1.2),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPrepayRow() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11.44),
      child: Row(
        children: [
          Container(
            width: 33,
            height: 33,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: ZxColors.primarySoft,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.account_balance_wallet_outlined,
                size: 17, color: ZxColors.primary),
          ),
          const SizedBox(width: 12),
          const Text('预付款抵扣',
              style: TextStyle(fontSize: 13, color: ZxColors.gray400)),
          const Spacer(),
          SizedBox(
            width: 114.4,
            height: 31.2,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10.4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFF5F5F7),
                borderRadius: BorderRadius.circular(12.48),
              ),
              child: ZxBoundTextField(
                key: const ValueKey('settlement-prepay-input'),
                value: _prepayDeduct,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 15,
                  color: ZxColors.textPrimary,
                ),
                onChanged: (v) => setState(() => _prepayDeduct = v),
                decoration: const InputDecoration(
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAmountCard() {
    final isPayment = _docKey == 'pur_payment';
    final label = isPayment ? '付款金额' : '收款金额';
    return _card(
      title: null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11.44),
        child: Row(
          children: [
            Container(
              width: 33,
              height: 33,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ZxColors.primarySoft,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.account_balance_wallet_outlined,
                  size: 17, color: ZxColors.primary),
            ),
            const SizedBox(width: 12),
            Text(label,
                style: const TextStyle(fontSize: 13, color: ZxColors.gray400)),
            const Spacer(),
            const Text(
              '¥',
              style: TextStyle(
                fontSize: 15,
                color: ZxColors.primary,
              ),
            ),
            const SizedBox(width: 3.12),
            SizedBox(
              width: 114.4,
              height: 31.2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10.4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFFF5F5F7),
                  borderRadius: BorderRadius.circular(12.48),
                ),
                child: ZxBoundTextField(
                  key: const ValueKey('settlement-amount-input'),
                  value: _receiptAmount,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 15,
                    color: ZxColors.textPrimary,
                  ),
                  onChanged: (v) => setState(() => _receiptAmount = v),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                    hintText: isPayment ? '请输入付款金额' : '请输入收款金额',
                    hintStyle:
                        const TextStyle(fontSize: 15, color: ZxColors.gray300),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRemarkCard() {
    return _card(
      title: null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '备注',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: ZxColors.gray700,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 84,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: _saved ? Colors.transparent : ZxColors.background,
              borderRadius: BorderRadius.circular(8),
            ),
            child: ZxBoundTextField(
              value: _remark,
              maxLines: 4,
              style: const TextStyle(fontSize: 14, color: ZxColors.gray700),
              onChanged: (v) => setState(() => _remark = v),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: '请输入备注信息（选填）',
                hintStyle: TextStyle(fontSize: 14, color: ZxColors.gray300),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTaxCard() {
    return _card(
      title: null,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Container(
              decoration: _taxIncluded
                  ? const BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: ZxColors.gray100, width: 1),
                      ),
                    )
                  : null,
              padding: EdgeInsets.only(bottom: _taxIncluded ? 10 : 0),
              child: Row(
                children: [
                  const Text('是否含税',
                      style: TextStyle(fontSize: 13, color: ZxColors.gray500)),
                  const Spacer(),
                  Text(
                    _taxIncluded ? '含税' : '不含税',
                    style: TextStyle(
                      fontSize: 12,
                      color: _taxIncluded ? ZxColors.primary : ZxColors.gray400,
                    ),
                  ),
                  if (!_saved) ...[
                    const SizedBox(width: 8),
                    KeyedSubtree(
                      key: const ValueKey('doc-tax-switch'),
                      child: _DocSwitch(
                        value: _taxIncluded,
                        onChanged: (v) => setState(() => _taxIncluded = v),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_taxIncluded)
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 10),
              child: Row(
                children: [
                  const Text('税率',
                      style: TextStyle(fontSize: 13, color: ZxColors.gray500)),
                  const Spacer(),
                  SizedBox(
                    width: 62,
                    height: 29,
                    child: ZxBoundTextField(
                      value: _taxRate,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w600,
                        color: ZxColors.textPrimary,
                      ),
                      decoration: _smallInputDeco('0', locked: _saved),
                      onChanged: (v) => setState(() => _taxRate = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text('%',
                      style: TextStyle(fontSize: 13, color: ZxColors.gray500)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSummaryCard() {
    final mode = _cfg.summaryMode;
    final children = <Widget>[];
    final goods = _model.goodsAmount();
    final tax = _taxIncluded ? zxToNumber(_taxRate) / 100 * goods : 0.0;
    final isLogistics = _cfg.showLogistics && _deliveryMethod == '物流配送';
    if (mode == 'money') {
      children.addAll([
        _amountRow('待核销总额', '¥${zxFormatMoney(_pendingTotal)}'),
        _amountRow('本次核销', '¥${zxFormatMoney(_verifiedTotal)}'),
        if (_docKey == 'pur_payment')
          _amountRow(
            '预付款抵扣',
            '-¥${zxFormatMoney(_prepayDeductAmount)}',
            labelRed: true,
            valueRed: true,
          ),
        _sumDivider(),
        _amountRow(
          _docKey == 'sale_receipt' ? '实收金额' : '实付金额',
          '¥${zxFormatMoney(_moneyDocTotal)}',
          total: true,
        ),
      ]);
    } else if (mode == 'sale_order') {
      children.add(_amountRow('商品总额', '¥${zxFormatMoney(goods)}'));
      if (_taxIncluded) {
        children.add(_amountRow('税额', '¥${zxFormatMoney(tax)}'));
      }
      children.add(_sumDivider());
      children.add(_editableAmountRow(
          '定金金额', _deposit, (v) => setState(() => _deposit = v)));
      if (isLogistics) {
        children.add(_editableAmountRow(
          '配送费',
          _shipping,
          (v) => setState(() => _shipping = v),
          labelOrange: true,
        ));
        children.add(_flashWrap(
          'logistics',
          KeyedSubtree(
            key: _logisticsKey,
            child: _editableTextRow(
              '物流单号',
              _logisticsNo,
              '录入/扫描物流单号',
              (v) => setState(() => _logisticsNo = v),
              onScan: _scanLogistics,
            ),
          ),
          radius: 8,
        ));
      }
      final total = goods + tax + (isLogistics ? zxToNumber(_shipping) : 0);
      children.add(_amountRow(
        '剩余尾款',
        '¥${zxFormatMoney((total - zxToNumber(_deposit)).clamp(0, double.infinity))}',
        total: true,
      ));
    } else if (mode == 'pur_order') {
      children.add(_amountRow('商品总额', '¥${zxFormatMoney(goods)}'));
      if (_taxIncluded) {
        children.add(_amountRow('税额', '¥${zxFormatMoney(tax)}'));
      }
      children.add(_sumDivider());
      children.add(_editableAmountRow(
          '定金金额', _deposit, (v) => setState(() => _deposit = v)));
      final total = goods + tax;
      children.add(_amountRow(
        '剩余尾款',
        '¥${zxFormatMoney((total - zxToNumber(_deposit)).clamp(0, double.infinity))}',
        total: true,
      ));
    } else if (mode == 'sale_ticket') {
      children.add(_amountRow('商品总额', '¥${zxFormatMoney(goods)}'));
      if (_taxIncluded) {
        children.add(_amountRow('税额', '¥${zxFormatMoney(tax)}'));
      }
      if (isLogistics) {
        children.add(_editableAmountRow(
          '配送费',
          _shipping,
          (v) => setState(() => _shipping = v),
          labelOrange: true,
        ));
      }
      children.add(_sumDivider());
      if (isLogistics) {
        children.add(_editableTextRow(
          '物流单号',
          _logisticsNo,
          '录入/扫描物流单号',
          (v) => setState(() => _logisticsNo = v),
          onScan: _scanLogistics,
        ));
      }
      children.add(_amountRow(
        '应收金额',
        '¥${zxFormatMoney(goods + tax + (isLogistics ? zxToNumber(_shipping) : 0))}',
        total: true,
      ));
    } else if (mode == 'pur_inbound') {
      children.add(_amountRow('商品总额', '¥${zxFormatMoney(goods)}'));
      if (_taxIncluded) {
        children.add(_amountRow('税额', '¥${zxFormatMoney(tax)}'));
      }
      children.add(_editableAmountRow(
        '运费分摊',
        _shipping,
        (v) => setState(() => _shipping = v),
        labelOrange: true,
      ));
      children.add(_sumDivider());
      children.add(_amountRow(
        '应付金额',
        '¥${zxFormatMoney(goods + tax + zxToNumber(_shipping))}',
        total: true,
        red: true,
      ));
    } else {
      // return: 销售退货 应收金额 / 采购退货 应付金额
      final isPurchase = _cfg.docMain == 'purchase';
      children.add(_amountRow('商品总额', '¥${zxFormatMoney(goods)}'));
      children.add(_sumDivider());
      children.add(_amountRow(
        isPurchase ? '应付金额' : '应收金额',
        '¥${zxFormatMoney(goods)}',
        total: true,
        red: isPurchase,
      ));
    }
    return _card(title: '金额汇总', child: Column(children: children));
  }

  Widget _amountRow(
    String label,
    String value, {
    bool total = false,
    bool labelRed = false,
    bool valueRed = false,
    bool red = false,
  }) {
    return Container(
      margin: EdgeInsets.only(top: total ? 2 : 0),
      padding: EdgeInsets.only(top: total ? 10 : 8, bottom: 8),
      decoration: total
          ? const BoxDecoration(
              border: Border(
                top: BorderSide(color: ZxColors.gray100, width: 1),
              ),
            )
          : null,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: total ? FontWeight.w600 : FontWeight.w400,
              color: labelRed
                  ? ZxColors.danger
                  : (total ? ZxColors.textPrimary : ZxColors.gray500),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: total ? 24 : 14,
              fontWeight: total ? FontWeight.w800 : FontWeight.w500,
              fontFamily: 'monospace',
              color: red || valueRed
                  ? ZxColors.danger
                  : (total ? ZxColors.primary : ZxColors.gray700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _editableAmountRow(
    String label,
    String value,
    ValueChanged<String> onChanged, {
    bool labelOrange = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              color: labelOrange ? ZxColors.danger : ZxColors.gray500,
            ),
          ),
          SizedBox(
            width: 104,
            height: 33,
            child: ZxBoundTextField(
              value: value,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 13,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w600,
                color: ZxColors.textPrimary,
              ),
              decoration: _smallInputDeco('0', locked: _saved),
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }

  Widget _editableTextRow(
    String label,
    String value,
    String hint,
    ValueChanged<String> onChanged, {
    VoidCallback? onScan,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 14, color: ZxColors.gray500)),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Expanded(
                  child: SizedBox(
                    height: 30,
                    child: ZxBoundTextField(
                      value: value,
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 13,
                        fontFamily: 'monospace',
                        color: ZxColors.gray700,
                      ),
                      decoration: _smallInputDeco(hint, locked: _saved),
                      onChanged: onChanged,
                    ),
                  ),
                ),
                if (onScan != null && !_saved) ...[
                  const SizedBox(width: 6),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onScan,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ZxScanIcon(size: 14, color: ZxColors.primary),
                        SizedBox(width: 3),
                        Text('扫码',
                            style: TextStyle(
                                fontSize: 13, color: ZxColors.primary)),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _scanLogistics() async {
    final scan = await zxCameraScan(hint: '物流单号扫码', continuous: false);
    if (!mounted) return;
    var code = scan.codes.isNotEmpty ? scan.codes.first : null;
    if (code == null) {
      if (scan.cancelled) return;
      if (scan.message.isNotEmpty) _toast(scan.message);
      code = await showZxScanSheet(context);
      if (!mounted || code == null || code.trim().isEmpty) return;
    }
    final value = code.trim();
    setState(() => _logisticsNo = value);
  }

  InputDecoration _smallInputDeco(String hint, {bool locked = false}) {
    if (locked) {
      return InputDecoration(
        isDense: true,
        filled: false,
        hintText: hint,
        hintStyle: const TextStyle(fontSize: 13, color: ZxColors.gray300),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
      );
    }
    return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: ZxColors.surface,
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 13, color: ZxColors.gray300),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: ZxColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: ZxColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: ZxColors.primary, width: 1.5),
      ),
    );
  }

  Widget _sumDivider() => const Padding(
      padding: EdgeInsets.symmetric(vertical: 8),
      child: Divider(height: 1, color: ZxColors.gray100));

  String _actionLabel(ZxDocAction action) {
    if (!action.primary && !action.share && action.label == '保存') {
      return _saved ? '修改' : '保存';
    }
    if (_submitting) {
      switch (action.label) {
        case '转销售单':
          return '转销售单中...';
        case '转收款单':
          return '转收款单中...';
        case '转入库单':
          return '转入库单中...';
        case '转付款单':
          return '转付款单中...';
        case '完成入库':
          return '入库中...';
        case '完成收款':
        case '确认收款':
          return '收款中...';
        case '确认付款':
          return '付款中...';
        case '保存':
          return '提交中...';
      }
    }
    return action.label;
  }

  Widget _buildBottomBar(double bottomInset) {
    final actions = _activeActions;
    return Padding(
      padding: EdgeInsets.fromLTRB(12.48, 0, 12.48, 12.48 + bottomInset),
      child: Row(
        children: [
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(width: 8.32),
            Expanded(
              child: _flashWrap(
                actions[i].primary ? 'primary' : 'btn-$i',
                KeyedSubtree(
                  key: actions[i].primary ? _primaryActionKey : null,
                  child: ZxPressable(
                    pressedScale: 0.97,
                    enabled: !_submitting,
                    onTap: () => _onActionTap(actions[i]),
                    child: Container(
                      height: 45,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 6.24),
                      decoration: BoxDecoration(
                        color: actions[i].primary
                            ? ZxColors.primary
                            : (actions[i].share
                                ? const Color(0xFFE6ECFD)
                                : ZxColors.surface),
                        borderRadius: BorderRadius.circular(22),
                        border: actions[i].primary
                            ? null
                            : Border.all(
                                color: actions[i].share
                                    ? const Color(0xFFCAD9FA)
                                    : const Color(0xFFE5E5E5),
                                width: 0.57,
                              ),
                        boxShadow: actions[i].primary
                            ? const [
                                BoxShadow(
                                  color: ZxColors.primary250,
                                  blurRadius: 12.48,
                                  offset: Offset(0, 4.16),
                                ),
                              ]
                            : null,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              _actionLabel(actions[i]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: actions[i].primary
                                    ? Colors.white
                                    : (actions[i].share
                                        ? ZxColors.primary
                                        : ZxColors.textPrimary),
                              ),
                            ),
                          ),
                          if (actions[i].needsSaved) ...[
                            const SizedBox(width: 6.24),
                            const Icon(Icons.arrow_forward,
                                size: 14.4, color: Colors.white),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                radius: 22,
              ),
            ),
          ],
        ],
      ),
    );
  }

  bool get _isReturnDoc => _docKey == 'sale_return' || _docKey == 'pur_return';

  void _onSaleFlowAction(ZxDocAction action) {
    if (_submitting) return;
    if (action.share || action.label == '分享') {
      _openShareSheet();
      return;
    }
    switch (_saleStage) {
      case 0:
        if (action.label == '保存') {
          _handleDraft();
        } else {
          _handoffToWarehouse();
        }
        break;
      case 1:
        if (action.label == '退回') {
          _returnToPrevSaleStage();
        } else {
          _finishPicking();
        }
        break;
      case 2:
        if (action.label == '退回') {
          _returnToPrevSaleStage();
        } else {
          _arrangeDelivery();
        }
        break;
      default:
        _submitFlowReceipt();
        break;
    }
  }

  void _onActionTap(ZxDocAction action) {
    if (_submitting) return;
    if (widget.detailMode) {
      // 只读详情：不写本地草稿、不调用任何写接口；仅保留分享。
      if (action.share || action.label == '分享') {
        _openShareSheet();
      } else {
        _toast('当前为只读详情，不支持修改');
      }
      return;
    }
    if (_isSaleFlow) {
      _onSaleFlowAction(action);
      return;
    }
    if (_isPurchaseFlow) {
      _onPurchaseFlowAction(action);
      return;
    }
    if (action.label == '分享') {
      _openShareSheet();
      return;
    }
    final isGhostSave =
        !action.primary && !action.share && action.label == '保存';
    if (isGhostSave) {
      if (_saved) {
        setState(() => _saved = false);
        _toast('已进入编辑');
        return;
      }
      if (_isReturnDoc) {
        _handlePrimary(action);
      } else {
        _handleDraft();
      }
      return;
    }
    _handlePrimary(action);
  }

  Future<void> _handleDraft() async {
    if (_submitting) return;
    if ((widget.docKey == 'sale_order' || widget.docKey == 'pur_inbound') &&
        _model.rows('items').isEmpty) {
      _flashInvalid('products');
      return;
    }
    if ((widget.docKey == 'sale_order' || widget.docKey == 'pur_inbound')) {
      // 暂存/挂单走真实 `POST /api/store/hold-orders`，以服务端挂单号为准。
      setState(() => _submitting = true);
      try {
        final payload = ZxTradePayload.holdOrder(model: _model, remark: _remark);
        final dispatch = await _dispatch(operation: 'draft', payload: payload);
        if (!mounted) return;
        setState(() => _submitting = false);
        if (dispatch == null) return;
        if (dispatch.isRejected) {
          _toast(_dispatchErrorText(dispatch, '暂存失败，请稍后重试'));
          return;
        }
        if (dispatch.isQueued) {
          _toastQueued(dispatch);
          return;
        }
        _saveDraft();
        setState(() => _saved = true);
        final holdNo = (dispatch.serverId ?? '').trim();
        _toast(holdNo.isEmpty ? '已暂存' : '已暂存（$holdNo）', success: true);
      } on ZxApiException catch (e) {
        if (!mounted) return;
        setState(() => _submitting = false);
        if (e.isUnauthorized) {
          await _onUnauthorized();
          return;
        }
        _toast(e.userMessage.isNotEmpty ? e.userMessage : '暂存失败，请稍后重试');
      } catch (_) {
        if (!mounted) return;
        setState(() => _submitting = false);
        _toast('暂存失败，请稍后重试');
      }
      return;
    }
    _saveDraft();
    setState(() => _saved = true);
    _toast('已暂存草稿', success: true);
  }

  Future<void> _handlePrimary(ZxDocAction action) async {
    if (_submitting) return;
    final items = _model.rows('items');
    final supplier = (_model.value('supplierName') ?? '').toString();
    final customer = (_model.value('customerName') ?? '').toString();
    switch (_docKey) {
      case 'sale_order':
      case 'sale_ticket':
        if (items.isEmpty) {
          _flashInvalid('products');
          return;
        }
        break;
      case 'pur_order':
      case 'pur_inbound':
        if (items.isEmpty) {
          _toast('请至少添加一个商品');
          return;
        }
        if (supplier.isEmpty) {
          _toast('请选择供应商');
          return;
        }
        break;
      case 'sale_receipt':
        if (customer.isEmpty) {
          _toast('请选择收款客户');
          return;
        }
        if (zxToNumber(_receiptAmount) <= 0) {
          _toast('请输入收款金额');
          return;
        }
        break;
      case 'pur_payment':
        if (supplier.isEmpty) {
          _toast('请选择供应商');
          return;
        }
        if (zxToNumber(_receiptAmount) <= 0) {
          _toast('请输入付款金额');
          return;
        }
        break;
      case 'sale_return':
      case 'pur_return':
        if (items.isEmpty) {
          _toast('请至少添加一个商品');
          return;
        }
        break;
    }
    if (_docKey == 'sale_receipt') {
      await _submitFlowReceipt();
      return;
    }
    if (_docKey == 'pur_payment') {
      await _submitPaymentDoc();
      return;
    }
    if (_docKey == 'sale_return') {
      await _submitSaleReturnDoc();
      return;
    }
    if (_docKey == 'pur_return') {
      await _submitPurchaseReturnDoc();
      return;
    }
  }

  void _popAfterDone() {
    Future<void>.delayed(const Duration(milliseconds: 1200), () {
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    });
  }

  /// 采购付款：`POST /api/admin/payments-new`，核销调用真实 `writeoff` 并以其返回为准。
  Future<void> _submitPaymentDoc() async {
    final supplier = (_model.value('supplierName') ?? '').toString();
    final supplierId = _intValue('supplierId');
    if (supplierId <= 0) {
      _toast('请选择供应商');
      return;
    }
    final amount = zxToNumber(_receiptAmount);
    if (amount <= 0) {
      _toast('请输入付款金额');
      return;
    }
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final payload = ZxTradePayload.paymentCreate(
        supplierId: supplierId,
        supplierName: supplier,
        amount: amount,
        paymentMethod: _paymentMethod,
        orderDate: _orderDate,
        remark: _remark,
      );
      final dispatch = await _dispatch(operation: 'submit', payload: payload);
      if (!mounted) return;
      if (dispatch == null) {
        setState(() => _submitting = false);
        return;
      }
      if (dispatch.isRejected) {
        setState(() => _submitting = false);
        _toast(_dispatchErrorText(dispatch, '付款失败，请稍后重试'));
        return;
      }
      if (dispatch.isQueued) {
        setState(() => _submitting = false);
        _toastQueued(dispatch);
        return;
      }
      final paymentNo = (dispatch.serverId ?? '').trim();
      final checked =
          _verifiedDocs.where((d) => d.checked && d.verifyAmount > 0).toList();
      final refs = checked.where((d) => d.refId > 0).toList();
      var writeoffOk = 0;
      String? writeoffError;
      for (final d in refs) {
        try {
          await _tradeApi.writeoffPayment(
            paymentNo: paymentNo,
            payableId: d.refId,
            writeoffAmount: d.verifyAmount,
          );
          writeoffOk++;
        } on ZxApiException catch (e) {
          if (e.isUnauthorized) {
            if (mounted) setState(() => _submitting = false);
            await _onUnauthorized();
            return;
          }
          writeoffError = e.userMessage.isNotEmpty ? e.userMessage : '核销失败，请稍后重试';
          break;
        } catch (_) {
          writeoffError = '核销失败，请稍后重试';
          break;
        }
      }
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _saved = true;
      });
      if (writeoffError != null) {
        _toast('付款已登记；核销未完成：$writeoffError');
      } else if (checked.isNotEmpty && refs.isEmpty) {
        _toast('付款已登记；未匹配到可核销的应付记录，不能视为已结清');
      } else if (refs.isNotEmpty && writeoffOk == refs.length) {
        _toast('已确认付款，已核销 $writeoffOk 笔', success: true);
      } else {
        _toast('已确认付款', success: true);
      }
      _popAfterDone();
    } on ZxApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      if (e.isUnauthorized) {
        await _onUnauthorized();
        return;
      }
      _toast(e.userMessage.isNotEmpty ? e.userMessage : '付款失败，请稍后重试');
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _toast('付款失败，请稍后重试');
    }
  }

  /// 销售退货：`POST /api/store/sale-returns`（camelCase）。
  Future<void> _submitSaleReturnDoc() async {
    final storeId = _resolveStoreId();
    if (storeId <= 0) {
      _toast('未加载到门店，请稍后重试');
      return;
    }
    setState(() => _submitting = true);
    try {
      final payload = ZxTradePayload.saleReturn(
        model: _model,
        storeId: storeId,
        sourceBillNo: _sourceBill,
        remark: _remark,
      );
      final dispatch = await _dispatch(operation: 'submit', payload: payload);
      if (!mounted) return;
      if (dispatch == null) {
        setState(() => _submitting = false);
        return;
      }
      if (dispatch.isRejected) {
        setState(() => _submitting = false);
        _toast(_dispatchErrorText(dispatch, '提交失败，请稍后重试'));
        return;
      }
      if (dispatch.isQueued) {
        setState(() => _submitting = false);
        _toastQueued(dispatch);
        return;
      }
      _saveDraft(status: 'synced');
      setState(() {
        _submitting = false;
        _saved = true;
      });
      _toast('已提交退货', success: true);
      _popAfterDone();
    } on ZxApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      if (e.isUnauthorized) {
        await _onUnauthorized();
        return;
      }
      _toast(e.userMessage.isNotEmpty ? e.userMessage : '提交失败，请稍后重试');
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _toast('提交失败，请稍后重试');
    }
  }

  /// 采购退货：`POST /api/admin/purchase-returns`（snake_case）。
  Future<void> _submitPurchaseReturnDoc() async {
    if (_intValue('supplierId') <= 0) {
      _toast('请选择供应商');
      return;
    }
    final storeId = _resolveStoreId();
    if (storeId <= 0) {
      _toast('未加载到门店，请稍后重试');
      return;
    }
    setState(() => _submitting = true);
    try {
      final payload = ZxTradePayload.purchaseReturn(
        model: _model,
        storeId: storeId,
        remark: _remark,
      );
      final dispatch = await _dispatch(operation: 'submit', payload: payload);
      if (!mounted) return;
      if (dispatch == null) {
        setState(() => _submitting = false);
        return;
      }
      if (dispatch.isRejected) {
        setState(() => _submitting = false);
        _toast(_dispatchErrorText(dispatch, '提交失败，请稍后重试'));
        return;
      }
      if (dispatch.isQueued) {
        setState(() => _submitting = false);
        _toastQueued(dispatch);
        return;
      }
      _saveDraft(status: 'synced');
      setState(() {
        _submitting = false;
        _saved = true;
      });
      _toast('已提交退货', success: true);
      _popAfterDone();
    } on ZxApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      if (e.isUnauthorized) {
        await _onUnauthorized();
        return;
      }
      _toast(e.userMessage.isNotEmpty ? e.userMessage : '提交失败，请稍后重试');
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _toast('提交失败，请稍后重试');
    }
  }

  void _saveDraft({String status = 'draft'}) {
    final doc = zxLocalDocs.save(
      formKey: _cfg.formKey,
      clientId: _localId,
      values: _model.snapshotValues()
        ..['customerName'] = _model.value('customerName') ?? ''
        ..['sourceBill'] = _sourceBill
        ..['paymentMethod'] = _paymentMethod
        ..['deliveryMethod'] = _deliveryMethod
        ..['orderDate'] = _orderDate
        ..['deliveryDate'] = _deliveryDate
        ..['returnReason'] = _returnReason
        ..['receiptAmount'] = _receiptAmount
        ..['remark'] = _remark
        ..['taxIncluded'] = _taxIncluded
        ..['taxRate'] = _taxRate
        ..['deposit'] = _deposit
        ..['shipping'] = _shipping
        ..['logisticsNo'] = _logisticsNo
        ..['batchNo'] = _batchNo
        ..['invoiceStatus'] = _invoiceStatus
        ..['prepayDeduct'] = _prepayDeduct,
      rows: _model.rows('items'),
      title: (_model.value('customerName') ?? '').toString().isEmpty
          ? _cfg.title
          : _model.value('customerName').toString(),
      status: status,
    );
    _localId = doc.clientId;
  }

  Future<void> _openProductPicker() async {
    if (_submitting) return;
    final rawType = (_model.value('customerType') ?? '').toString();
    final selectionCustomerType = _isPurchaseFlow
        ? 'RETAIL'
        : (rawType.toUpperCase().contains('WHOLESALE') || rawType.contains('批发')
            ? 'WHOLESALE'
            : 'RETAIL');
    final picked = await Navigator.of(context)
        .push<(List<ZxProduct>, List<int>)>(
      MaterialPageRoute<(List<ZxProduct>, List<int>)>(
        builder: (pickerContext) => ZxProductsPage(
          selectionMode: true,
          customerType: selectionCustomerType,
          api: _shellApi,
          authService: _auth,
          onBack: () => Navigator.of(pickerContext).pop(),
          onSessionExpired: _onUnauthorized,
          onConfirm: (products, qtys) =>
              Navigator.of(pickerContext).pop((products, qtys)),
          onNavigate: (path) {
            final uri = Uri.tryParse(path);
            if (uri?.path == '/pages/products/product-detail') {
              final id = uri?.queryParameters['id'] ?? '';
              Navigator.of(pickerContext).push(
                MaterialPageRoute<void>(
                  builder: (_) => ZxProductDetailPage(
                    productId: id,
                    api: _masterApi,
                    authService: _auth,
                    onSessionExpired: widget.onSessionExpired,
                  ),
                ),
              );
            }
          },
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final products = picked.$1;
    final qtys = picked.$2;
    final added = <String>[];
    for (var i = 0; i < products.length; i++) {
      var product = products[i];
      try {
        // 真实单位链来自商品详情（sku.units）；详情不可用时按列表字段退化，不伪造单位。
        final detail = await _masterApi.fetchProductDetail(product.spuId);
        product = ZxTradeProducts.enrich(product, detail);
      } on ZxApiException catch (e) {
        if (e.isUnauthorized) {
          await _onUnauthorized();
          return;
        }
      } catch (_) {
        // 保留列表字段（无动态单位链），提交仍按行单位与原值交给服务端。
      }
      if (!mounted) return;
      final qty = i < qtys.length ? qtys[i] : 1;
      final row = _model.addProduct(
        product,
        qty: qty > 0 ? qty.toDouble() : 1,
      );
      added.add(row.skuName.isEmpty ? row.skuId : row.skuName);
    }
    if (!mounted || added.isEmpty) return;
    _toast(
      added.length == 1 ? '已添加 ${added.first}' : '已添加 ${added.length} 项商品',
      success: true,
    );
  }

  Future<void> _openScanAdd() async {
    final scan = await zxCameraScan(hint: '开单连续录码', continuous: true);
    if (!mounted) return;
    List<String> codes = List<String>.from(scan.codes);
    if (codes.isEmpty) {
      // 用户主动取消不强制弹手动录入；真实失败/相机不可用则提示并回退手动录入兜底。
      if (scan.cancelled) return;
      if (scan.message.isNotEmpty) _toast(scan.message);
      final manual = await showZxScanSheet(context);
      if (!mounted || manual == null || manual.trim().isEmpty) return;
      codes = <String>[manual.trim()];
    }
    final added = <String>[];
    final errors = <String>[];
    for (final code in codes) {
      try {
        final matched = await _shellApi.fetchProductByBarcode(code);
        if (!mounted) return;
        if (matched == null) {
          errors.add('未找到条码 $code 对应商品');
          continue;
        }
        var product = matched;
        try {
          final detail = await _masterApi.fetchProductDetail(matched.spuId);
          product = ZxTradeProducts.enrich(matched, detail);
        } on ZxApiException catch (e) {
          if (e.isUnauthorized) {
            await _onUnauthorized();
            return;
          }
        } catch (_) {}
        if (!mounted) return;
        final row = _model.addProduct(product);
        added.add(row.skuName.isEmpty ? row.skuId : row.skuName);
      } on ZxApiException catch (e) {
        if (e.isUnauthorized) {
          await _onUnauthorized();
          return;
        }
        errors.add(e.userMessage.isNotEmpty ? e.userMessage : '未找到条码 $code 对应商品');
      } catch (_) {
        errors.add('未找到条码 $code 对应商品');
      }
    }
    if (!mounted) return;
    if (added.isNotEmpty && errors.isEmpty) {
      _toast(
        added.length == 1
            ? '扫码添加 ${added.first}'
            : '连续扫码添加 ${added.length} 项：${added.join('、')}',
        success: true,
      );
    } else if (added.isNotEmpty) {
      _toast('已扫码添加 ${added.length} 项；${errors.join('；')}');
    } else if (errors.isNotEmpty) {
      _toast(errors.join('；'));
    }
  }

  Future<void> _pickCustomer() async {
    await _awaitMasters();
    if (!mounted) return;
    final picked = await showZxPickerSheet<ZxParty>(
      context: context,
      title: '选择客户',
      searchable: true,
      searchPlaceholder: '搜索客户名称/手机号',
      options: [
        for (final p in _customers)
          ZxSheetOption<ZxParty>(
            title: p.name,
            subtitle: p.mobile.isNotEmpty ? p.mobile : p.type,
            meta: p.type == 'WHOLESALE' ? '批发' : '零售',
            value: p,
          ),
      ],
      emptyText: _mastersError.isNotEmpty ? _mastersError : '暂无客户',
    );
    if (picked != null) {
      _model.setValue('customerType', picked.type);
      _model.setValue('customerId', picked.id);
      _model.setValue('customerName', picked.name);
      if (_docKey == 'sale_receipt') {
        setState(() {
          _refreshVerifiedDocsForParty();
          _receiptAmount = '0';
          _prepayDeduct = '';
        });
      } else if (_docKey == 'sale_return') {
        setState(_syncReturnSourceWithParty);
      }
    }
  }

  Future<void> _pickSupplier() async {
    await _awaitMasters();
    if (!mounted) return;
    final picked = await showZxPickerSheet<ZxParty>(
      context: context,
      title: '选择供应商',
      searchable: true,
      searchPlaceholder: '搜索供应商名称/手机号',
      options: [
        for (final p in _suppliers)
          ZxSheetOption<ZxParty>(
            title: p.name,
            subtitle: p.mobile.isNotEmpty ? p.mobile : p.type,
            meta: '选择',
            value: p,
          ),
      ],
      emptyText: _mastersError.isNotEmpty ? _mastersError : '未加载到供应商',
    );
    if (picked != null) {
      _model.setValue('supplierId', picked.id);
      _model.setValue('supplierName', picked.name);
      if (_docKey == 'pur_payment') {
        setState(() {
          _refreshVerifiedDocsForParty();
          _receiptAmount = '0';
          _prepayDeduct = '0';
        });
      } else if (_docKey == 'pur_return') {
        setState(_syncReturnSourceWithParty);
      }
    }
  }

  Future<void> _pickStore() async {
    await _awaitMasters();
    if (!mounted) return;
    final picked = await showZxPickerSheet<ZxParty>(
      context: context,
      title: '选择门店',
      searchable: false,
      options: [
        for (final p in _stores)
          ZxSheetOption<ZxParty>(title: p.name, meta: '选择', value: p),
      ],
      emptyText: _mastersError.isNotEmpty ? _mastersError : '未加载到门店',
    );
    if (picked != null) {
      _selectedStoreId = picked.id;
      _model.setValue('storeId', picked.id);
      _model.setValue('storeName', picked.name);
    }
  }

  Future<void> _pickSourceBill() async {
    await _awaitMasters();
    if (!mounted) return;
    final isPurchase = _docKey == 'pur_return' || _docKey == 'pur_payment';
    final pool = isPurchase ? _purchaseOrders : _saleBills;
    final party = _docKey == 'pur_return'
        ? (_model.value('supplierName') ?? '').toString()
        : (_docKey == 'sale_return'
            ? (_model.value('customerName') ?? '').toString()
            : '');
    final rows = pool
        .where((e) =>
            (party.isEmpty || e.partyName == party) &&
            ZxTradePayload.returnSourceAllowed(_docKey, e.status))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final picked = await showZxPickerSheet<String>(
      context: context,
      title: isPurchase ? '选择采购订单' : '选择销售单',
      options: [
        for (final r in rows)
          ZxSheetOption<String>(
            title: '${r.billNo} ¥${zxFormatMoney(r.amount)}',
            value: r.billNo,
          ),
      ],
      emptyText: _mastersError.isNotEmpty
          ? _mastersError
          : party.isEmpty
          ? (isPurchase ? '暂无采购订单' : '暂无销售单')
          : (isPurchase ? '该供应商暂无可关联采购订单' : '该客户暂无可关联销售单'),
      maxHeightFactor: 0.6,
    );
    if (picked == null) return;
    ZxTradeSourceBill? hit;
    for (final r in rows) {
      if (r.billNo == picked) {
        hit = r;
        break;
      }
    }
    if (hit != null) {
      // 真实列表不带往来单位 id：优先用详情响应的 customerId/supplierId，
      // 其次按已加载的真实客户/供应商列表名称匹配；id<=0 绝不覆盖已选值。
      var resolvedPartyId = hit.partyId > 0
          ? hit.partyId
          : _partyIdFromMasters(isPurchase, hit.partyName);
      var resolvedName = hit.partyName;
      List<ZxLineItem>? detailItems;
      if (_isReturnDoc) {
        // 原单带出的商品/金额/单位以服务端详情为准。
        try {
          final detail = await _orderApi.fetchOrderDetail(
            isPurchase ? 'pur_order' : 'sale_ticket',
            hit.billNo,
          );
          if (!mounted) return;
          final detailPartyId =
              isPurchase ? detail.supplierId : detail.customerId;
          if (detailPartyId > 0) resolvedPartyId = detailPartyId;
          final detailName =
              isPurchase ? detail.supplierName : detail.customerName;
          if (detailName.isNotEmpty) resolvedName = detailName;
          detailItems = detail.items.map((it) => it.copy()).toList();
        } on ZxApiException catch (e) {
          if (e.isUnauthorized) {
            await _onUnauthorized();
            return;
          }
          _toast(e.userMessage.isNotEmpty ? e.userMessage : '原单详情加载失败，请稍后重试');
          return;
        } catch (_) {
          _toast('原单详情加载失败，请稍后重试');
          return;
        }
      }
      if (!isPurchase) {
        // 选原单时若已加载真实客户列表，同时带出真实客户性质，避免价格档/重定价误判。
        final ctype = _customerTypeFromMasters(resolvedName);
        if (ctype.isNotEmpty) _model.setValue('customerType', ctype);
      }
      if (resolvedPartyId > 0) {
        _model.setValue(
            isPurchase ? 'supplierId' : 'customerId', resolvedPartyId);
      }
      _model.setValue(
          isPurchase ? 'supplierName' : 'customerName', resolvedName);
      if (detailItems != null) {
        _model.setRows('items', detailItems);
        _model.recalculateAll(silent: true);
      }
    }
    setState(() => _sourceBill = picked);
  }

  Future<void> _pickReturnReason() async {
    final picked = await showZxPickerSheet<String>(
      context: context,
      title: '退货原因',
      options: [
        for (final r in kReturnReasons)
          ZxSheetOption<String>(title: r, value: r),
      ],
      maxHeightFactor: 0.6,
    );
    if (picked != null) setState(() => _returnReason = picked);
  }

  Future<void> _pickDate(String? current, ValueChanged<String> onPick) async {
    final initial = DateTime.tryParse(current ?? '') ??
        DateTime.tryParse(_orderDate) ??
        DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      locale: const Locale('zh', 'CN'),
      helpText: '选择日期',
      cancelText: '取消',
      confirmText: '确定',
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: const ColorScheme.light(
            primary: ZxColors.primary,
            onPrimary: Colors.white,
            surface: Colors.white,
            onSurface: ZxColors.textPrimary,
          ),
        ),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (picked != null) {
      String two(int v) => v.toString().padLeft(2, '0');
      onPick('${picked.year}-${two(picked.month)}-${two(picked.day)}');
    }
  }

  Future<void> _openShareSheet() async {
    final items = _model.rows('items');
    final link = items.isNotEmpty
        ? 'https://zxform.zxql.cn/share/${_docKey}?amount=${_model.goodsAmount().toStringAsFixed(2)}&items=${items.length}'
        : '';
    final docNo = _sourceBill.isNotEmpty ? _sourceBill : '保存后生成';
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '分享单据',
      barrierColor: ZxColors.black45,
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (ctx, _, __) {
        var days = 182;
        var needCode = false;
        var allowConfirm = true;
        return Material(
          color: Colors.transparent,
          child: StatefulBuilder(
            builder: (sheetCtx, setSheetState) {
              return AnimatedPadding(
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOut,
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(sheetCtx).viewInsets.bottom,
                ),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: double.infinity,
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.of(sheetCtx).size.height * 0.85,
                    ),
                    decoration: const BoxDecoration(
                      color: ZxColors.surface,
                      borderRadius:
                          BorderRadius.vertical(top: Radius.circular(20)),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  '分享单据',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: ZxColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${_cfg.title} · $docNo',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: ZxColors.gray400,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Flexible(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () async {
                                      if (link.isEmpty) {
                                        _toast('添加商品后生成分享链接');
                                        return;
                                      }
                                      await Clipboard.setData(
                                          ClipboardData(text: link));
                                      _toast('已复制链接', success: true);
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: ZxColors.gray50,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(
                                            Icons.link,
                                            size: 18,
                                            color: ZxColors.primary,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              link.isEmpty
                                                  ? '添加商品后生成分享链接'
                                                  : link,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 13,
                                                color: ZxColors.gray600,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          const Text(
                                            '复制',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: ZxColors.primary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: ZxColors.gray50,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 76,
                                          height: 76,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: ZxColors.surface,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                                color: ZxColors.gray100),
                                          ),
                                          child: link.isEmpty
                                              ? const Column(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  children: [
                                                    Text(
                                                      '链接较长',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        color: ZxColors.gray400,
                                                      ),
                                                    ),
                                                    Text(
                                                      '请复制链接分享',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        color: ZxColors.gray400,
                                                      ),
                                                    ),
                                                  ],
                                                )
                                              : const Icon(
                                                  Icons.qr_code_2,
                                                  size: 62,
                                                  color: ZxColors.textPrimary,
                                                ),
                                        ),
                                        const SizedBox(width: 10),
                                        const Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '单据二维码',
                                                style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w600,
                                                  color: ZxColors.textPrimary,
                                                ),
                                              ),
                                              SizedBox(height: 4),
                                              Text(
                                                '客户扫码或打开链接即可查看单据，也可发送到微信。',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  color: ZxColors.gray400,
                                                  height: 1.5,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 10),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '链接有效期',
                                                style: TextStyle(
                                                  fontSize: 15,
                                                  color: ZxColors.textPrimary,
                                                ),
                                              ),
                                              SizedBox(height: 2),
                                              Text(
                                                '到期后客户打开将提示已失效',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  color: ZxColors.gray400,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Wrap(
                                          spacing: 6,
                                          children: [
                                            for (final opt in const [
                                              (182, '半年'),
                                              (365, '1年'),
                                              (0, '永久'),
                                            ])
                                              GestureDetector(
                                                behavior:
                                                    HitTestBehavior.opaque,
                                                onTap: () => setSheetState(
                                                  () => days = opt.$1,
                                                ),
                                                child: Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 10,
                                                    vertical: 5,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: days == opt.$1
                                                        ? ZxColors.primarySoft
                                                        : ZxColors.gray50,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            999),
                                                    border: Border.all(
                                                      color: days == opt.$1
                                                          ? ZxColors.primary250
                                                          : ZxColors.gray100,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    opt.$2,
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      fontWeight: days == opt.$1
                                                          ? FontWeight.w700
                                                          : FontWeight.w500,
                                                      color: days == opt.$1
                                                          ? ZxColors.primary
                                                          : ZxColors.gray500,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  _shareSwitchRow(
                                    title: '需要提取码',
                                    desc: '客户需输入 4 位提取码后查看',
                                    value: needCode,
                                    onChanged: (v) =>
                                        setSheetState(() => needCode = v),
                                  ),
                                  _shareSwitchRow(
                                    title: '允许客户确认回执',
                                    desc: '客户确认后单据更新为「客户已确认」',
                                    value: allowConfirm,
                                    onChanged: (v) =>
                                        setSheetState(() => allowConfirm = v),
                                  ),
                                  const SizedBox(height: 2),
                                  _shareEntryRow(
                                    leading: Container(
                                      width: 36,
                                      height: 36,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(
                                          colors: [
                                            Color(0xFF7C3AED),
                                            Color(0xFF4F46E5)
                                          ],
                                        ),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Text(
                                        '智',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                    title: '微信分享卡片',
                                    desc: '发版后提供（不接入 OpenSDK）',
                                    onTap: null,
                                  ),
                                  const SizedBox(height: 8),
                                  _shareEntryRow(
                                    leading: Container(
                                      width: 36,
                                      height: 36,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: ZxColors.primarySoft,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Icon(
                                        Icons.ios_share,
                                        size: 18,
                                        color: ZxColors.primary,
                                      ),
                                    ),
                                    title: '分享到微信 / 系统',
                                    desc: '调起微信或系统分享面板，发送客户可直接打开的单据链接',
                                    onTap: () async {
                                      if (link.isEmpty) {
                                        _toast('添加商品后生成分享链接');
                                        return;
                                      }
                                      Navigator.of(ctx).pop();
                                      final result =
                                          await zxPlatformCapabilities.invoke(
                                        'share.share',
                                        <String, dynamic>{
                                          'title': '${_cfg.title} 单据分享',
                                          'text': link,
                                        },
                                      );
                                      if (!mounted) return;
                                      if (result['available'] == true) return;
                                      final msg = (result['message']?.toString() ??
                                              '')
                                          .trim();
                                      _toast(
                                          msg.isNotEmpty ? msg : '系统分享失败');
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                            decoration: const BoxDecoration(
                              border: Border(
                                top: BorderSide(
                                    color: ZxColors.gray100, width: 1),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => Navigator.of(ctx).pop(),
                                    child: Container(
                                      height: 44,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: ZxColors.gray50,
                                        borderRadius: BorderRadius.circular(16),
                                        border:
                                            Border.all(color: ZxColors.border),
                                      ),
                                      child: const Text(
                                        '取消',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: ZxColors.gray500,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  flex: 2,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      Navigator.of(ctx).pop();
                                      _toast('客户预览页待接入');
                                    },
                                    child: Container(
                                      height: 44,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: ZxColors.primary,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: const Text(
                                        '预览客户页面 ›',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
      transitionBuilder: (_, anim, __, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: const Cubic(0.22, 0.61, 0.36, 1.0),
          reverseCurve: Curves.easeIn,
        );
        return SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
              .animate(curved),
          child: child,
        );
      },
    );
  }

  Widget _shareSwitchRow({
    required String title,
    required String desc,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                      fontSize: 15, color: ZxColors.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  desc,
                  style: const TextStyle(fontSize: 13, color: ZxColors.gray400),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ZxToggleSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }

  Widget _shareEntryRow({
    required Widget leading,
    required String title,
    required String desc,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: ZxColors.gray50,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: ZxColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    desc,
                    style: const TextStyle(
                      fontSize: 13,
                      color: ZxColors.gray400,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            const Text('›',
                style: TextStyle(fontSize: 19, color: ZxColors.gray300)),
          ],
        ),
      ),
    );
  }

  Future<void> _openQuickPrint() async {
    // H5 create-sale.vue onMoreMenu → quickPrintItems（右上角下拉菜单：蓝牙/电脑/云/云盒打印 + 打印预览）
    const items = [
      ('bluetooth', '蓝牙打印'),
      ('computer', '电脑打印'),
      ('cloud', '云打印'),
      ('cloudBox', '云盒打印'),
      ('preview', '打印预览'),
    ];
    final safeTop = MediaQuery.of(context).padding.top;
    final picked = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '打印',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, _, __) {
        return Material(
          color: Colors.transparent,
          child: Stack(
            children: [
              Positioned(
                top: safeTop + 46,
                right: 10,
                child: Container(
                  width: 156,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  decoration: BoxDecoration(
                    color: ZxColors.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: ZxColors.black06),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x24000000),
                        blurRadius: 20,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < items.length; i++)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => Navigator.of(ctx).pop(items[i].$1),
                          child: Container(
                            height: 42,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            alignment: Alignment.centerLeft,
                            decoration: BoxDecoration(
                              border: i == 0
                                  ? null
                                  : const Border(
                                      top: BorderSide(
                                          color: ZxColors.gray50, width: 1),
                                    ),
                            ),
                            child: Text(
                              items[i].$2,
                              style: const TextStyle(
                                fontSize: 15,
                                color: ZxColors.textPrimary,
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
      },
      transitionBuilder: (_, anim, __, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: const Cubic(0.22, 1.0, 0.36, 1.0),
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
            alignment: Alignment.topRight,
            child: child,
          ),
        );
      },
    );
    if (picked == null || !mounted) return;
    final label = items.firstWhere((e) => e.$1 == picked).$2;
    final printRows = _model.rows('items');
    final billNo = _sourceBill.isNotEmpty
        ? _sourceBill
        : (_flowBillNo.isNotEmpty ? _flowBillNo : '打印预览');
    final customer = (_model.value('customerName') ?? '').toString().trim();
    if (picked == 'bluetooth') {
      // 第一版蓝牙打印：ESC/POS（58mm 热敏）真实指令，经统一 Hub 调 Android 蓝牙 SPP 通道。
      final lines = <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'text',
          'content': _cfg.title,
          'align': 'center',
          'bold': true,
          'size': 'double',
        },
        <String, dynamic>{
          'type': 'text',
          'content': '单号：$billNo',
          'align': 'center',
        },
        <String, dynamic>{
          'type': 'text',
          'content': '客户：${customer.isEmpty ? '散客' : customer}',
        },
        <String, dynamic>{'type': 'divider'},
        if (printRows.isEmpty)
          <String, dynamic>{'type': 'text', 'content': '（暂无商品明细）'}
        else
          for (final row in printRows)
            <String, dynamic>{
              'type': 'text',
              'content':
                  '${row.skuName.isEmpty ? row.productName : row.skuName}  '
                  '${row.inputQty}${row.inputUnit.isNotEmpty ? row.inputUnit : row.mainUnit}  '
                  '¥${zxFormatMoney(row.amount)}',
            },
        <String, dynamic>{'type': 'divider'},
        <String, dynamic>{
          'type': 'text',
          'content': '合计：¥${zxFormatMoney(_model.goodsAmount())}',
          'align': 'right',
          'bold': true,
        },
        <String, dynamic>{
          'type': 'text',
          'content': '商品 ${printRows.length} 项',
        },
        <String, dynamic>{'type': 'feed', 'lines': 2},
      ];
      await showZxBluetoothPrintSheet(
        context,
        docNo: billNo,
        title: '${_cfg.title} · 蓝牙打印',
        lines: lines,
      );
      return;
    }
    final content = StringBuffer()
      ..writeln('打印方式：$label')
      ..writeln('单号：$billNo')
      ..writeln('客户：${customer.isEmpty ? '散客' : customer}')
      ..writeln('商品：${printRows.length} 项')
      ..writeln('商品金额：¥${_model.goodsAmount().toStringAsFixed(2)}');
    final result = await zxPlatformCapabilities.invoke(
      'printer.print',
      <String, dynamic>{
        'docNo': billNo,
        'title': '${_cfg.title} · $label',
        'content': content.toString(),
      },
    );
    if (!mounted) return;
    if (result['available'] == true) return;
    final msg = (result['message']?.toString() ?? '').trim();
    _toast(msg.isNotEmpty ? msg : '打印服务不可用');
  }
}

double _zxFitFontSize(
  String text,
  double maxWidth, {
  double maxSize = 14,
  double minSize = 3,
  FontWeight weight = FontWeight.w600,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontSize: maxSize,
        height: 1.0,
        fontFamily: 'monospace',
        fontWeight: weight,
      ),
    ),
    maxLines: 1,
    textDirection: TextDirection.ltr,
  )..layout();
  if (painter.width <= maxWidth || painter.width <= 0) return maxSize;
  return (maxSize * maxWidth / painter.width)
      .clamp(minSize, maxSize)
      .toDouble();
}

class _SaleItemRow extends StatelessWidget {
  final ZxFormModel model;
  final ZxLineItem row;
  final bool last;
  final bool purchase;
  final bool locked;
  final bool showTrace;
  final bool traceEditable;
  final GlobalKey? traceKey;
  final Widget Function(Widget child) traceWrapper;
  final VoidCallback? onPickExpiry;

  const _SaleItemRow({
    required this.model,
    required this.row,
    required this.last,
    required this.purchase,
    this.locked = false,
    this.showTrace = false,
    this.traceEditable = false,
    this.traceKey,
    required this.traceWrapper,
    this.onPickExpiry,
  });

  static const List<Color> _tints = [
    Color(0x24EAB308),
    Color(0xFFEEF2FF),
    Color(0xFFE0F2FE),
    Color(0xFFECFDF5),
    Color(0xFFFFF7ED),
    Color(0xFFFDF2F8),
    Color(0xFFF5F3FF),
  ];
  static const List<Color> _tintFg = [
    Color(0xFFEAB308),
    Color(0xFF4F46E5),
    Color(0xFF0369A1),
    Color(0xFF059669),
    Color(0xFFC2410C),
    Color(0xFFBE185D),
    Color(0xFF7C3AED),
  ];

  int _tintIndex(String name) {
    var h = 0;
    for (final c in name.runes) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return h % _tints.length;
  }

  @override
  Widget build(BuildContext context) {
    final product = row.productName.isNotEmpty ? row.productName : row.skuName;
    final letter = product.isEmpty ? '商' : product.substring(0, 1);
    final idx = _tintIndex(product);
    final gift = row.unitPrice == 0 || row.isGift;
    final priceFont = _zxFitFontSize(
      zxFormatEditable(row.unitPrice),
      52,
      weight: FontWeight.w600,
    );
    final content = Container(
      color: ZxColors.surface,
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 54,
                child: Center(
                  child: Container(
                    width: 46,
                    height: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _tints[idx],
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      letter,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w400,
                        color: _tintFg[idx],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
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
                                      product,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w400,
                                        color: ZxColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (gift)
                                    Container(
                                      margin: const EdgeInsets.only(left: 4),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: const Color(0x24F59E0B),
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: const Text(
                                        '赠送',
                                        style: TextStyle(
                                          fontSize: 12,
                                          height: 1.2,
                                          fontWeight: FontWeight.w500,
                                          color: Color(0xFFB45309),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              if (row.spec.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    row.spec,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: ZxColors.gray400,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '¥${zxFormatMoney(row.amount)}',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w400,
                            fontFamily: 'monospace',
                            letterSpacing: -0.3,
                            color:
                                purchase ? ZxColors.danger : ZxColors.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('单价',
                                  style: TextStyle(
                                      fontSize: 12, color: ZxColors.gray400)),
                              const SizedBox(width: 3),
                              Container(
                                width: 56,
                                height: 29,
                                decoration: locked
                                    ? null
                                    : BoxDecoration(
                                        color: ZxColors.surface,
                                        borderRadius: BorderRadius.circular(8),
                                        border:
                                            Border.all(color: ZxColors.border),
                                      ),
                                clipBehavior:
                                    locked ? Clip.none : Clip.antiAlias,
                                child: ZxBoundTextField(
                                  value: row.unitPrice,
                                  enabled: !locked,
                                  resetScrollOnChange: true,
                                  boxFill: true,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    fontSize: priceFont,
                                    height: 1.0,
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.w600,
                                    color: ZxColors.textPrimary,
                                  ),
                                  decoration: const InputDecoration(),
                                  onChanged: (v) {
                                    final price =
                                        v.trim().isEmpty ? 0.0 : zxToNumber(v);
                                    model.updateRow('items', row.id, (r) {
                                      r.unitPrice = price;
                                      r.priceManual = true;
                                      r.isGift = price == 0;
                                    });
                                  },
                                ),
                              ),
                              const SizedBox(width: 3),
                              Flexible(
                                child: Text(
                                  '/${row.mainUnit.isNotEmpty ? row.mainUnit : row.inputUnit}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 12, color: ZxColors.gray400),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (locked) ...[
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 42),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.center,
                              child: Text(
                                zxFormatQty(row.inputQty),
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  fontFamily: 'monospace',
                                  color: ZxColors.textPrimary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 7),
                        ] else ...[
                          _QtyCapsule(model: model, row: row),
                          const SizedBox(width: 7),
                        ],
                        _UnitCapsule(model: model, row: row, enabled: !locked),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (showTrace && row.shelfLifeOn) ...[
            const SizedBox(height: 6),
            _ExpiryBox(
              date: row.expiryDate,
              enabled: traceEditable,
              onTap: onPickExpiry,
            ),
          ],
          if (showTrace && row.traceEnabled) ...[
            const SizedBox(height: 6),
            traceWrapper(
              _TraceBox(
                key: traceKey,
                model: model,
                row: row,
                enabled: traceEditable,
              ),
            ),
          ],
        ],
      ),
    );
    return Container(
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(
                bottom: BorderSide(color: ZxColors.gray100, width: 1)),
      ),
      child: Dismissible(
        key: ValueKey('sale-row-${row.id}'),
        direction: locked ? DismissDirection.none : DismissDirection.endToStart,
        resizeDuration: null,
        movementDuration: const Duration(milliseconds: 250),
        background: Container(
          color: ZxColors.danger,
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 14),
          child: const Text(
            '删除',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
        onDismissed: locked ? null : (_) => model.removeRow('items', row.id),
        child: content,
      ),
    );
  }
}

class _ExpiryBox extends StatelessWidget {
  final String date;
  final bool enabled;
  final VoidCallback? onTap;

  const _ExpiryBox({required this.date, required this.enabled, this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onTap : null,
      child: Container(
        height: 39,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: ZxColors.surface,
          border: Border.all(color: const Color(0xFFE5E5E5)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Opacity(
          opacity: enabled ? 1 : 0.45,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Text(
                '有效期至',
                style: TextStyle(
                    fontSize: 12, height: 1.2, color: ZxColors.gray400),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  date.isEmpty ? '请选择' : date,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.2,
                    fontFamily: date.isEmpty ? null : 'monospace',
                    fontWeight: FontWeight.w600,
                    color: date.isEmpty ? ZxColors.gray300 : ZxColors.gray700,
                  ),
                ),
              ),
              const SizedBox(width: 5),
              const Icon(Icons.calendar_today_outlined,
                  size: 13, color: ZxColors.gray400),
            ],
          ),
        ),
      ),
    );
  }
}

class _TraceBox extends StatefulWidget {
  final ZxFormModel model;
  final ZxLineItem row;
  final bool enabled;

  const _TraceBox({
    Key? key,
    required this.model,
    required this.row,
    required this.enabled,
  }) : super(key: key);

  @override
  State<_TraceBox> createState() => _TraceBoxState();
}

class _TraceBoxState extends State<_TraceBox> {
  bool _expanded = false;

  void _append(String raw) {
    final code = raw.trim();
    if (code.isEmpty) return;
    widget.model.updateRow('items', widget.row.id, (r) {
      if (!r.traceCodes.contains(code)) r.traceCodes.add(code);
    });
  }

  Future<void> _scan() async {
    // 追溯码逐件扫描：直接打开相机连续录码，点「完成（N）」回传全部追溯码；
    // 相机不可用/失败时保留手动录入兜底（用于无相机或测试环境）。
    final scan = await zxCameraScan(hint: '追溯码连续扫码', continuous: true);
    if (!mounted) return;
    var codes = List<String>.from(scan.codes);
    if (codes.isEmpty) {
      if (scan.cancelled) return;
      final manual = await showZxScanSheet(context);
      if (!mounted || manual == null) return;
      final code = manual.trim();
      if (code.isEmpty) return;
      codes = <String>[code];
    }
    for (final code in codes) {
      _append(code);
    }
  }

  void _remove(int idx) {
    widget.model.updateRow('items', widget.row.id, (r) {
      if (idx >= 0 && idx < r.traceCodes.length) r.traceCodes.removeAt(idx);
    });
  }

  Widget _chip(String code, int idx) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 220),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: ZxColors.primarySoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              code,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                height: 1.2,
                fontWeight: FontWeight.w600,
                fontFamily: 'monospace',
                color: ZxColors.primary,
              ),
            ),
          ),
          if (widget.enabled)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _remove(idx),
              child: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(
                  '×',
                  style: TextStyle(
                    fontSize: 14,
                    height: 1,
                    color: ZxColors.primary.withValues(alpha: 0.65),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _scanButton() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.enabled ? _scan : null,
      child: SizedBox(
        height: 29,
        child: Opacity(
          opacity: widget.enabled ? 1 : 0.45,
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ZxScanIcon(size: 13, color: ZxColors.primary),
              SizedBox(width: 3),
              Text(
                '扫码',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  color: ZxColors.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final codes = widget.row.traceCodes;
    final expanded = _expanded && codes.length > 1;
    return Container(
      margin: const EdgeInsets.only(top: 2),
      constraints: const BoxConstraints(minHeight: 34),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        border: Border.all(color: const Color(0xFFE5E5E5)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: codes.isEmpty
                ? const Text(
                    '扫描追溯码',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.2,
                      color: ZxColors.gray300,
                    ),
                  )
                : expanded
                    ? Wrap(
                        spacing: 5,
                        runSpacing: 5,
                        children: [
                          for (var i = 0; i < codes.length; i++)
                            _chip(codes[i], i),
                        ],
                      )
                    : SizedBox(
                        height: 21,
                        child: ClipRect(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            physics: const NeverScrollableScrollPhysics(),
                            child: Row(
                              children: [
                                for (var i = 0; i < codes.length; i++)
                                  Padding(
                                    padding: EdgeInsets.only(
                                        right: i == codes.length - 1 ? 0 : 5),
                                    child: _chip(codes[i], i),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
          ),
          if (codes.length > 1) ...[
            const SizedBox(width: 2),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _expanded = !_expanded),
              child: SizedBox(
                width: 24,
                height: 27,
                child: Center(
                  child: AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: const Icon(
                      Icons.keyboard_arrow_down,
                      size: 16,
                      color: ZxColors.gray500,
                    ),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: 6),
          _scanButton(),
        ],
      ),
    );
  }
}

class _QtyCapsule extends StatelessWidget {
  final ZxFormModel model;
  final ZxLineItem row;

  const _QtyCapsule({required this.model, required this.row});

  @override
  Widget build(BuildContext context) {
    final qtyFont = _zxFitFontSize(
      zxFormatEditable(row.inputQty),
      34,
      weight: FontWeight.w700,
    );
    return Container(
      height: 26,
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: ZxColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (row.inputQty <= 1) return;
              model.updateRow('items', row.id, (r) => r.inputQty -= 1);
            },
            child: SizedBox(
              width: 25,
              height: 24,
              child: Center(
                child: Opacity(
                  opacity: row.inputQty <= 1 ? 0.35 : 1,
                  child: const Icon(Icons.remove,
                      size: 14, color: ZxColors.gray600),
                ),
              ),
            ),
          ),
          Container(
            width: 36,
            height: 24,
            child: ZxBoundTextField(
              value: row.inputQty,
              resetScrollOnChange: true,
              boxFill: true,
              textAlign: TextAlign.center,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: TextStyle(
                fontSize: qtyFont,
                height: 1.0,
                fontWeight: FontWeight.w700,
                fontFamily: 'monospace',
                color: ZxColors.textPrimary,
              ),
              decoration: const InputDecoration(),
              onChanged: (v) {
                final q = v.trim().isEmpty ? 0.0 : zxToNumber(v);
                model.updateRow(
                    'items', row.id, (r) => r.inputQty = q < 0 ? 0 : q);
              },
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () =>
                model.updateRow('items', row.id, (r) => r.inputQty += 1),
            child: const SizedBox(
              width: 25,
              height: 24,
              child: Center(
                child: Icon(Icons.add, size: 14, color: ZxColors.gray600),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 单位胶囊：点击沿单位链循环切换（主单位 → 基础/辅单位…），带弹跳切换与环绕动效。
class _UnitCapsule extends StatefulWidget {
  final ZxFormModel model;
  final ZxLineItem row;
  final bool enabled;

  const _UnitCapsule({
    required this.model,
    required this.row,
    this.enabled = true,
  });

  @override
  State<_UnitCapsule> createState() => _UnitCapsuleState();
}

class _UnitCapsuleState extends State<_UnitCapsule>
    with SingleTickerProviderStateMixin {
  late final AnimationController _orbit;

  @override
  void initState() {
    super.initState();
    _orbit = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    );
    if (_hasToggle) _orbit.repeat();
  }

  @override
  void didUpdateWidget(covariant _UnitCapsule oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_hasToggle && !_orbit.isAnimating) {
      _orbit.repeat();
    } else if (!_hasToggle && _orbit.isAnimating) {
      _orbit.stop();
      _orbit.value = 0;
    }
  }

  @override
  void dispose() {
    _orbit.dispose();
    super.dispose();
  }

  bool get _hasToggle =>
      widget.enabled &&
      widget.row.units.length > 1 &&
      widget.row.units.any((u) => u.name.isNotEmpty);

  void _cycle() {
    final units = widget.row.units;
    if (units.length <= 1) return;
    var idx = units.indexWhere((u) => u.name == widget.row.inputUnit);
    if (idx < 0) idx = 0;
    final next = units[(idx + 1) % units.length];
    widget.model
        .updateRow('items', widget.row.id, (r) => r.inputUnit = next.name);
  }

  @override
  Widget build(BuildContext context) {
    final unit = widget.row.inputUnit.isEmpty ? '单位' : widget.row.inputUnit;
    final isSub = unit != widget.row.mainUnit;
    final colors = isSub
        ? const [Color(0xFFE0F2FE), Color(0xFFEDE9FE)]
        : const [Color(0xFFEEF2FF), Color(0xFFE0E7FF)];
    final border = isSub ? const Color(0x472563EB) : const Color(0x384F46E5);
    final orbitColor =
        isSub ? const Color(0xFF2563EB) : const Color(0xFF6366F1);
    final capsule = SizedBox(
      width: 26,
      height: 26,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          if (_hasToggle)
            Positioned(
              left: -3,
              top: -3,
              right: -3,
              bottom: -3,
              child: IgnorePointer(
                child: RotationTransition(
                  turns: _orbit,
                  child: CustomPaint(
                    painter: _OrbitPainter(orbitColor),
                  ),
                ),
              ),
            ),
          ZxPressable(
            pressedScale: 0.9,
            enabled: _hasToggle,
            onTap: _cycle,
            child: Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: colors,
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border.all(color: border),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x1A4F46E5),
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                switchInCurve: Curves.easeOutBack,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.7, end: 1.0).animate(anim),
                    child: child,
                  ),
                ),
                child: Text(
                  unit,
                  key: ValueKey<String>(unit),
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    height: 1,
                    color: ZxColors.primary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return widget.enabled ? capsule : Opacity(opacity: 0.45, child: capsule);
  }
}

class _OrbitPainter extends CustomPainter {
  final Color color;

  const _OrbitPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = color.withValues(alpha: 0.22);
    canvas.drawCircle(center, r, ring);
    final head = Paint()
      ..color = color.withValues(alpha: 0.75)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (final angle in [0.0, 3.14159]) {
      final pos = Offset(
        center.dx + r * math.sin(angle),
        center.dy - r * math.cos(angle),
      );
      canvas.drawCircle(
          pos, 1.2, Paint()..color = color.withValues(alpha: 0.72));
      canvas.drawLine(pos, pos + Offset(2.2, 0), head);
    }
  }

  @override
  bool shouldRepaint(covariant _OrbitPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// H5 含税开关（80rpx×44rpx 蓝色胶囊，200ms 过渡）。
class _DocSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const _DocSwitch({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        width: 42,
        height: 23,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: value ? ZxColors.primary : ZxColors.gray300,
          borderRadius: BorderRadius.circular(999),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 19,
            height: 19,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Color(0x26000000),
                  blurRadius: 3,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// H5 四步流转条（销售/采购同构）：当前步骤蓝渐变放大，步骤切换走 280ms 动效。
class _DocFlowBar extends StatefulWidget {
  final String kind;
  final int stage;
  final ValueChanged<int> onStepTap;

  const _DocFlowBar({
    required this.kind,
    required this.stage,
    required this.onStepTap,
  });

  @override
  State<_DocFlowBar> createState() => _DocFlowBarState();
}

class _DocFlowBarState extends State<_DocFlowBar>
    with SingleTickerProviderStateMixin {
  static const List<(String, String)> _saleSteps = [
    ('开单', '业务员'),
    ('拣货录入', '仓管员'),
    ('配送', '配送员'),
    ('收款', '财务'),
  ];
  static const List<(String, String)> _purchaseSteps = [
    ('采购单', '采购员'),
    ('验收', '仓管员'),
    ('入库', '仓管员'),
    ('付款', '财务'),
  ];
  List<(String, String)> get _steps =>
      widget.kind == 'purchase' ? _purchaseSteps : _saleSteps;
  static const Color _doneColor = Color(0xFF059669);

  late final AnimationController _ctrl;
  int _fromStage = 0;

  @override
  void initState() {
    super.initState();
    _fromStage = widget.stage;
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: 1,
    );
  }

  @override
  void didUpdateWidget(covariant _DocFlowBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.kind != widget.kind) {
      _fromStage = widget.stage;
      _ctrl.value = 1;
    } else if (oldWidget.stage != widget.stage) {
      _fromStage = oldWidget.stage;
      _ctrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  double _weight(int i, double t) {
    final from = i == _fromStage ? 1.65 : 1.0;
    final to = i == widget.stage ? 1.65 : 1.0;
    return from + (to - from) * t;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(14.56, 8.32, 14.56, 0),
      padding: const EdgeInsets.all(5.2),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(13.52),
        border: Border.all(color: const Color(0x0A000000), width: 0.57),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 8.32,
            offset: Offset(0, 2.08),
          ),
          BoxShadow(
            color: Color(0x0D000000),
            blurRadius: 4.16,
            offset: Offset(0, 1.04),
          ),
        ],
      ),
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final t = const Cubic(0.22, 1.0, 0.36, 1.0).transform(_ctrl.value);
          return LayoutBuilder(
            builder: (context, box) {
              const gap = 14.56;
              final avail = box.maxWidth - gap * (_steps.length - 1);
              final weights = [
                for (var i = 0; i < _steps.length; i++) _weight(i, t),
              ];
              final total = weights.fold<double>(0, (a, b) => a + b);
              return Row(
                children: [
                  for (var i = 0; i < _steps.length; i++) ...[
                    if (i > 0)
                      SizedBox(
                        width: gap,
                        height: 12.48,
                        child: Icon(
                          Icons.chevron_right,
                          size: 12.48,
                          color:
                              i <= widget.stage ? _doneColor : ZxColors.gray300,
                        ),
                      ),
                    SizedBox(
                      width: avail * weights[i] / total,
                      child: ZxPressable(
                        pressedScale: i == widget.stage ? 0.98 : 0.97,
                        onTap: () => widget.onStepTap(i),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOut,
                          height: i == widget.stage ? 49.92 : 38.48,
                          padding: const EdgeInsets.symmetric(horizontal: 2.08),
                          decoration: BoxDecoration(
                            gradient: i == widget.stage
                                ? const LinearGradient(
                                    colors: [
                                      ZxColors.primary,
                                      ZxColors.primaryActive,
                                    ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  )
                                : null,
                            color: i == widget.stage
                                ? null
                                : (i < widget.stage
                                    ? const Color(0xFFECFDF5)
                                    : Colors.transparent),
                            borderRadius: BorderRadius.circular(10.4),
                            boxShadow: i == widget.stage
                                ? const [
                                    BoxShadow(
                                      color: ZxColors.primary250,
                                      blurRadius: 12.48,
                                      offset: Offset(0, 5.2),
                                    ),
                                  ]
                                : null,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: i == widget.stage ? 14.56 : 12.48,
                                    height: i == widget.stage ? 14.56 : 12.48,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: i < widget.stage
                                          ? _doneColor
                                          : (i == widget.stage
                                              ? Colors.white
                                                  .withValues(alpha: 0.18)
                                              : Colors.transparent),
                                      border: Border.all(
                                        color: i < widget.stage
                                            ? _doneColor
                                            : (i == widget.stage
                                                ? Colors.white
                                                    .withValues(alpha: 0.75)
                                                : ZxColors.gray300),
                                      ),
                                    ),
                                    child: i < widget.stage
                                        ? const Icon(Icons.check,
                                            size: 9, color: Colors.white)
                                        : Text(
                                            '${i + 1}',
                                            style: TextStyle(
                                              fontSize: 10.4,
                                              fontWeight: FontWeight.w600,
                                              height: 1,
                                              color: i == widget.stage
                                                  ? Colors.white
                                                  : ZxColors.gray500,
                                            ),
                                          ),
                                  ),
                                  const SizedBox(width: 3.12),
                                  Text(
                                    _steps[i].$2,
                                    style: TextStyle(
                                      fontSize: 10.4,
                                      fontWeight: i == widget.stage
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      height: 1,
                                      color: i < widget.stage
                                          ? _doneColor
                                          : (i == widget.stage
                                              ? Colors.white
                                                  .withValues(alpha: 0.88)
                                              : ZxColors.gray400),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3.12),
                              Text(
                                _steps[i].$1,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: i == widget.stage ? 13.52 : 11.44,
                                  fontWeight: i == widget.stage
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  height: 1.2,
                                  color: i < widget.stage
                                      ? _doneColor
                                      : (i == widget.stage
                                          ? Colors.white
                                          : ZxColors.gray500),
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
            },
          );
        },
      ),
    );
  }
}

class _VerifiedDoc {
  final String no;
  final double amount;
  final int refId;
  bool checked;
  double verifyAmount;

  _VerifiedDoc({
    required this.no,
    required this.amount,
    this.refId = 0,
    this.checked = false,
    this.verifyAmount = 0,
  });
}
