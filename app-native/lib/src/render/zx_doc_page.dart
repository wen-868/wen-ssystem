/// 四大开单页页面级渲染（对齐 H5 `pages/sales/create-sale.vue` 真源）
///
/// 不是通用 ZXForm 的自动分区：本页按 docKey 条件渲染图标行、商品明细、
/// 待核销、金额汇总、三按钮底栏；字段/文案/按钮/颜色/间距逐字对齐 H5。

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/zx_api_client.dart';
import '../api/zx_auth_service.dart';
import '../api/zx_master_api.dart';
import '../api/zx_order_api.dart';
import '../api/zx_shell_api.dart';
import '../api/zx_trade_api.dart';
import '../foundation/business_settings.dart';
import '../foundation/pay_qr_crop.dart';
import '../foundation/pay_qr_store.dart';
import '../foundation/platform_ports.dart';
import '../form/doc_config.dart';
import '../form/doc_flow_stage_store.dart';
import '../form/form_controller.dart';
import '../form/form_templates.dart';
import '../form/purchase_fulfillment_state.dart';
import '../form/sale_fulfillment_state.dart';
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
import 'zx_h5_svg_icon.dart';
import 'zx_product_detail_page.dart';
import 'zx_products_page.dart';
import 'zx_page_header.dart';
import 'zx_theme.dart';

/// 收银台路由口径：销售收款带源单（来自订单流转、H5 应收账款或开单接续）
/// 一律进入统一收银台；普通「收款单」只读详情仍由 `detailMode` 区分。
bool zxShouldOpenCashierFromRoute({
  required String? doc,
  required String source,
  required String? cashier,
}) {
  final docKey = (doc ?? '').trim();
  final isSaleReceipt = docKey.isEmpty || docKey == 'sale_receipt';
  return isSaleReceipt && (cashier == '1' || source.trim().isNotEmpty);
}

class ZxDocPage extends StatefulWidget {
  final String docKey;
  final VoidCallback? onBack;

  /// 仅回读、禁用一切写动作（与可继续按状态流转的订单详情区分）。
  final bool detailMode;

  /// 按真实单据状态继续流转（订单管理进入的销售单）。
  final bool continueFlow;
  final String? billNo;
  final String? sourceBill;
  final ZxOrderApi? api;
  final ZxAuthService? authService;
  final VoidCallback? onSessionExpired;
  final ZxTradeApi? tradeApi;

  /// 供应商列表/详情「查价/进货」进入采购开单时预选供应商。
  final int? initialSupplierId;
  final String? initialSupplierName;

  /// 从供应商「查价/进货」进入采购开后，直接打开该供应商的商品选择栏。
  final bool autoOpenProductPicker;

  /// 供应商「查价/进货」进入采购单时，供货价由供应商维护，商户只能选品和改数量。
  final bool lockSupplierPrice;

  /// 从订单流转收款环节进入收银台：复用线下收银台界面，但结算同一张已建销售单。
  final bool sourceCashier;

  const ZxDocPage({
    Key? key,
    required this.docKey,
    this.onBack,
    this.detailMode = false,
    this.continueFlow = false,
    this.billNo,
    this.sourceBill,
    this.api,
    this.authService,
    this.onSessionExpired,
    this.tradeApi,
    this.initialSupplierId,
    this.initialSupplierName,
    this.autoOpenProductPicker = false,
    this.lockSupplierPrice = false,
    this.sourceCashier = false,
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
  String _detailStatus = '';
  String _returnReason = '';
  String _receiptAmount = '';
  String _discountAmount = '0';
  String _cashierRoundMode = 'none';
  String _cashierReceived = '';
  bool _cashierCredit = false;
  String _payQrWechat = '';
  String _payQrAlipay = '';
  Uint8List? _payQrWechatDisplay;
  Uint8List? _payQrAlipayDisplay;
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
  String _fulfillmentStatus = '';
  String _businessStatus = '';
  String _collectionStatus = '';
  String _deliveryPersonName = '';
  double _receivableAmount = 0;
  double _unreceivedAmount = 0;
  List<ZxParty> _deliveryStaff = <ZxParty>[];
  ZxParty? _selectedDeliveryStaff;
  bool _detailLoading = false;
  bool _detailNotFound = false;
  String? _detailError;
  int _detailSeq = 0;
  bool _autoCashierOpened = false;
  bool _sessionHandling = false;
  String _cashierSourceLoadedFor = '';
  String _flowBillNo = '';

  /// 销售开单创建成功后即切换为服务端履约状态驱动，
  /// 与订单管理进入的销售单共用同一套状态机、动作接口和收银台。
  bool _saleFlowServerDriven = false;
  String _purchaseOrderNo = '';
  String _purchaseStatus = '';
  String _purchaseWarehouseStatus = '';
  String _inboundStockNo = '';
  double _purchasePayableAmount = 0;
  double _purchasePaidAmount = 0;
  double _purchaseUnpaidAmount = 0;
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
  bool get _isOrderFlow =>
      _isSaleFlow &&
      _flowBillNo.isNotEmpty &&
      (widget.continueFlow || _saleFlowServerDriven);

  /// 销售开单选择「到店自提」后直接进入收银台，不进入仓库/拣货/配送。
  bool get _isPickupCashier =>
      _isSaleFlow &&
      !widget.detailMode &&
      !_saleFlowServerDriven &&
      _saleStage >= 3 &&
      _deliveryMethod == '到店自提';

  /// 销售开单完成配送后也进入统一收银台；商品行来自已创建的销售单，只读。
  bool get _isSaleCashierFlow =>
      _isSaleFlow &&
      !widget.detailMode &&
      !_saleFlowServerDriven &&
      _saleStage >= 3;

  /// 直接进入「收银台」（无关联销售单）时为线下零售开单收银。
  bool get _isRetailCashier =>
      _docKey == 'sale_receipt' && !widget.detailMode && !_hasSourceFlow;

  /// 订单流转「完成收款」进入收银台：针对已有销售单收款，不另建单。
  bool get _isSourceCashier =>
      _docKey == 'sale_receipt' &&
      !widget.detailMode &&
      widget.sourceCashier &&
      _sourceBill.trim().isNotEmpty;

  bool get _isCashierMode =>
      _isSaleCashierFlow || _isRetailCashier || _isSourceCashier;

  /// 原稿 `roundOff` 规则：抹分只抹掉分位；抹角/抹角分按原稿抹掉小数部分。
  double _cashierRoundOff(double base) {
    if (_isSaleCashierFlow || _cashierRoundMode == 'none') return 0;
    final yuan = base.floorToDouble();
    final frac = double.parse((base - yuan).toStringAsFixed(2));
    if (_cashierRoundMode == 'fen') {
      final removed = (frac * 10).floor() / 10;
      return double.parse((frac - removed).toStringAsFixed(2));
    }
    if (_cashierRoundMode == 'jiao' || _cashierRoundMode == 'both') {
      return frac;
    }
    return 0;
  }

  double get _cashierGoodsAmount => _model.goodsAmount();

  double get _cashierDiscountAmount {
    if (_isSaleCashierFlow) {
      final serverTotal =
          _receivableAmount > 0 ? _receivableAmount : _unreceivedAmount;
      if (serverTotal <= 0) return 0;
      return (_cashierGoodsAmount - serverTotal)
          .clamp(0, double.infinity)
          .toDouble();
    }
    return zxToNumber(_discountAmount).clamp(0, double.infinity).toDouble();
  }

  double get _cashierRoundAmount {
    if (_isSaleCashierFlow) return 0;
    final base = (_cashierGoodsAmount - _cashierDiscountAmount)
        .clamp(0, double.infinity)
        .toDouble();
    return _cashierRoundOff(base);
  }

  double get _cashierTotal {
    if (_isSaleCashierFlow || _isSourceCashier) {
      if (_unreceivedAmount > 0) return _unreceivedAmount;
      if (_receivableAmount > 0) return _receivableAmount;
      return _cashierGoodsAmount;
    }
    if (_flowBillNo.isNotEmpty && _receivableAmount > 0) {
      return _receivableAmount;
    }
    final raw =
        _cashierGoodsAmount - _cashierDiscountAmount - _cashierRoundAmount;
    return double.parse(
        raw.clamp(0, double.infinity).toDouble().toStringAsFixed(2));
  }

  bool get _cashierLocked =>
      _saved || _isBillLockedCashier || _isSaleCashierFlow;

  String _backendPaymentMethod(String method) {
    if (method == 'BANK_TRANSFER' || method == 'TRANSFER') return 'TRANSFER';
    return method;
  }

  /// 收银台原稿 `fmt()` 口径：固定两位小数并带千分位。
  ///
  /// 其它单据仍沿用全局小数位自适应；只有收银台按精调原稿展示金额。
  String _cashierMoney(dynamic value) => zxFormatCashierMoney(value);

  String get _cashierCustomerText {
    final name = (_model.value('customerName') ?? '').toString().trim();
    final effective = name.isEmpty ? '散客' : name;
    final id = _intValue('customerId');
    if (id > 0) {
      for (final c in _customers) {
        if (c.id == id && c.mobile.trim().isNotEmpty) {
          return '$effective · ${c.mobile.trim()}';
        }
      }
    }
    return effective;
  }

  double get _cashierChange {
    if (_paymentMethod != 'CASH') return 0;
    final received =
        zxToNumber(_cashierReceived.isEmpty ? _cashierTotal : _cashierReceived);
    return (received - _cashierTotal).clamp(0, double.infinity).toDouble();
  }

  /// 收银台已建单或已收款后，商品与客户不能再改，避免收款金额与单据不一致。
  bool get _isBillLockedCashier =>
      _isSaleCashierFlow ||
      _isSourceCashier ||
      (_isRetailCashier && _flowBillNo.isNotEmpty);
  bool get _productsLocked => _saved || _isBillLockedCashier;
  bool get _isPurchaseOrderFlow =>
      _isPurchaseFlow &&
      widget.detailMode &&
      widget.continueFlow &&
      _purchaseOrderNo.isNotEmpty;

  /// 采购单一旦生成，后续验收/入库/付款均由服务端真实状态驱动；
  /// 「入库」是验收的直接结果，不再提供可编辑的中间入库表单。
  bool get _isServerDrivenPurchaseFlow =>
      _isPurchaseFlow && _purchaseOrderNo.isNotEmpty;
  bool get _isReadOnlyDetail =>
      widget.detailMode && !_isOrderFlow && !_isPurchaseOrderFlow;

  /// H5 `showTraceEntry`：开单阶段不录追溯码；真实销售单拣货、采购验收/入库阶段开放。
  bool get _showTraceEntry {
    if (_docKey == 'sale_order') return false;
    if (_docKey == 'sale_ticket') return _flowBillNo.isNotEmpty;
    if (_docKey == 'pur_order') return _purchaseStage >= 1;
    if (_docKey == 'pur_inbound') return true;
    return _docKey != 'sale_order' && _docKey != 'pur_order';
  }

  /// 扫码录入只在销售拣货、采购验收两个现场作业阶段可编辑。
  /// 配送/入库等后续阶段仅查看已关联内容，避免已核对实物被二次改动。
  bool get _traceEntryEditable {
    if (_isSaleFlow) {
      if (_isOrderFlow) return _orderFlowState.stage == 'picking';
      return _saleStage == 1;
    }
    if (_isPurchaseFlow) {
      return _purchaseStage == 1;
    }
    return !_saved && !_isBillLockedCashier;
  }

  ZxSaleFulfillmentState get _orderFlowState => resolveZxSaleFulfillment(
        hasBill: _flowBillNo.isNotEmpty,
        fulfillmentStatus: _fulfillmentStatus,
        businessStatus: _businessStatus,
        collectionStatus: _collectionStatus,
      );
  ZxPurchaseFlowState get _purchaseFlowState => resolveZxPurchaseFlow(
        hasOrder: _purchaseOrderNo.isNotEmpty,
        orderStatus: _purchaseStatus,
        warehouseStatus: _purchaseWarehouseStatus,
        payableAmount: _purchasePayableAmount,
        paidAmount: _purchasePaidAmount,
        unpaidAmount: _purchaseUnpaidAmount,
      );
  bool get _hasSourceFlow =>
      _isSettlementWidget && (widget.sourceBill ?? '').trim().isNotEmpty;
  String get _docKey {
    if (_isReadOnlyDetail) return widget.docKey;
    if (_isSaleFlow) {
      // 服务端履约驱动/订单管理进入的销售单始终保持「销售单」单据形态；
      // 需要收款时统一跳转独立「收银台」路由，不再在同一页面伪造第三段表单。
      if (_isOrderFlow) return 'sale_ticket';
      if (_saleStage == 0) return 'sale_order';
      if (_saleStage == 1 || _saleStage == 2) return 'sale_ticket';
      return 'sale_receipt';
    }
    if (_isPurchaseFlow) {
      if (_isReadOnlyDetail) return widget.docKey;
      return _purchaseStage <= 1 ? 'pur_order' : 'pur_inbound';
    }
    if (_settlementDoc.isNotEmpty) return _settlementDoc;
    if (_returnsDoc.isNotEmpty) return _returnsDoc;
    return widget.docKey;
  }

  bool get _isSettlementDoc =>
      _docKey == 'sale_receipt' || _docKey == 'pur_payment';
  bool get _isSettlementDetail => _isReadOnlyDetail && _isSettlementDoc;

  String get _settlementStatusLabel {
    switch (_detailStatus.trim().toUpperCase()) {
      case 'VOIDED':
      case 'CANCELLED':
      case 'CANCELED':
        return '单据已作废';
      case 'CONFIRMED':
      case 'COMPLETED':
      case 'PAID':
      default:
        return '订单已完成';
    }
  }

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
      duration: ZxThemeCenter.tokens.motion.flash,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && _flashTarget != null) {
          setState(() => _flashTarget = null);
        }
      });
    _enterCtrl = AnimationController(
      vsync: this,
      duration: ZxThemeCenter.tokens.motion.slow,
    );
    _enterAnim = CurvedAnimation(
      parent: _enterCtrl,
      curve: ZxThemeCenter.tokens.motion.easeEnter,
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
    _fulfillmentStatus = '';
    _businessStatus = '';
    _collectionStatus = '';
    _deliveryPersonName = '';
    _receivableAmount = 0;
    _unreceivedAmount = 0;
    _deliveryStaff = <ZxParty>[];
    _selectedDeliveryStaff = null;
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
    _saleFlowServerDriven = false;
    _purchaseOrderNo = '';
    _purchaseStatus = '';
    _purchaseWarehouseStatus = '';
    _inboundStockNo = '';
    _purchasePayableAmount = 0;
    _purchasePaidAmount = 0;
    _purchaseUnpaidAmount = 0;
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
    final presetSupplierId = widget.initialSupplierId ?? 0;
    final presetSupplierName = (widget.initialSupplierName ?? '').trim();
    if (presetSupplierId > 0 && presetSupplierName.isNotEmpty) {
      _model.setValue('supplierId', presetSupplierId);
      _model.setValue('supplierName', presetSupplierName);
    }
    _localId = _model.localId;
    _saved = widget.docKey == 'sale_ticket';
    _orderStatus = 'pending';
    _sourceBill = widget.detailMode ? '' : (widget.sourceBill ?? '').trim();
    _paymentMethod = (_settlementDoc == 'sale_receipt' &&
            (widget.sourceBill ?? '').trim().isEmpty)
        ? 'WECHAT'
        : 'CASH';
    _deliveryMethod = '送货上门';
    _deliveryOpen = false;
    _paymentOpen = false;
    _verifiedDocs.clear();
    _orderDate = _today();
    _deliveryDate = '';
    _returnReason = '';
    _receiptAmount = _isSettlementWidget ? '0' : '';
    _discountAmount = '0';
    _cashierRoundMode = 'none';
    _cashierReceived = '';
    _cashierCredit = false;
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
      if (widget.continueFlow && widget.docKey == 'pur_order') {
        _purchaseOrderNo = (widget.billNo ?? '').trim();
        unawaited(_loadPurchaseOrderFlow(_purchaseOrderNo));
      }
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
    unawaited(_loadPayQrCodes());
    if (!widget.detailMode &&
        widget.autoOpenProductPicker &&
        widget.docKey == 'pur_order') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openProductPicker());
      });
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
    if (_mastersLoading || _isReadOnlyDetail) return;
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
        _customers = await _guardMaster(
            _tradeApi.fetchCustomers(), const <ZxParty>[], '客户');
      }
      if (isPurchase) {
        _suppliers = await _guardMaster(
            _tradeApi.fetchSuppliers(), const <ZxParty>[], '供应商');
      }
      _stores =
          await _guardMaster(_tradeApi.fetchStores(), const <ZxParty>[], '门店');
      if (key == 'sale_order' || key == 'sale_ticket' || tabbedSettlement) {
        _receivables = await _guardMaster(
            _tradeApi.fetchReceivables(), const <ZxTradeBalance>[], '应收');
      }
      if (tabbedSettlement) {
        _payables = await _guardMaster(
            _tradeApi.fetchPayables(), const <ZxTradeBalance>[], '应付');
      }
      if (tabbedReturn || tabbedSettlement) {
        _saleBills = await _guardMaster(
            _tradeApi.fetchSaleBills(), const <ZxTradeSourceBill>[], '销售单');
      }
      if (tabbedReturn || tabbedSettlement) {
        _purchaseOrders = await _guardMaster(_tradeApi.fetchPurchaseOrders(),
            const <ZxTradeSourceBill>[], '采购订单');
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
    if (_isReadOnlyDetail) return;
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
      ZxPageRoute<void>(
        settings: const RouteSettings(name: '/login'),
        builder: (loginContext) => LoginPage(
          onLoginSuccess: () {
            ZxSyncBootstrap.defaultLifecycle.emit(AppLifecycleSignal.resumed);
            Navigator.of(loginContext).pushReplacement(
              ZxPageRoute<void>(builder: (_) => const ZxMainShell()),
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

  String _idemFor(String operation, {String? formKey}) {
    final suffix = _submitAttempt == 0 ? '' : '-r$_submitAttempt';
    return zxLocalDocs.stableIdempotencyKey(
      formKey: formKey ?? _cfg.formKey,
      clientId: _localId,
      operation: '$operation$suffix',
    );
  }

  /// 经统一 outbox 提交（离线可靠入队、恢复自动补传、重复点击按同一幂等键去重）。
  Future<SyncDispatchResult?> _dispatch({
    required String operation,
    required Map<String, dynamic> payload,
    String? formKey,
  }) async {
    try {
      final targetFormKey = formKey ?? _cfg.formKey;
      final idem = _idemFor(operation, formKey: targetFormKey);
      final result = await _syncService.submit(
        recordId:
            'outbox-$targetFormKey-$_localId-$operation-${DateTime.now().millisecondsSinceEpoch}',
        idempotencyKey: idem,
        formKey: targetFormKey,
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
      List<ZxLineItem>? flowItems;
      if (widget.continueFlow && widget.docKey == 'sale_ticket') {
        flowItems = await _loadSaleOrderFlow(no);
        if (!mounted || seq != _detailSeq) return;
      }
      _applyDetailData(detail, flowItems: flowItems);
      // 订单已流转到收款环节时直接进入收银台，不再先停在销售单详情等待
      // 用户点击「完成收款」；与销售开单完成配送后的自动收款保持一致。
      if (mounted &&
          widget.continueFlow &&
          widget.docKey == 'sale_ticket' &&
          _orderFlowState.nextAction ==
              ZxSaleFulfillmentAction.confirmReceipt &&
          !_autoCashierOpened) {
        _autoCashierOpened = true;
        _detailLoading = false;
        await _openOrderFlowCashier(no);
        if (!mounted) return;
        setState(() {});
        return;
      }
      if (mounted) setState(() {});
      if (_isSettlementDetail) {
        unawaited(_loadPendingDocItems());
      }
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

  /// 统一履约详情读回：与 H5 `loadSaleFlowState` 同源，作为流转阶段与动作的真源。
  Future<List<ZxLineItem>> _loadSaleOrderFlow(String billNo) async {
    if (billNo.trim().isEmpty) return const <ZxLineItem>[];
    try {
      final data = await _tradeApi.fetchSaleFulfillment(billNo);
      if (!mounted) return const <ZxLineItem>[];
      _applySaleFlowPayload(data);
      setState(() {});
      return mapZxOrderLineItems(data['items']);
    } on ZxApiException catch (e) {
      if (!mounted) return const <ZxLineItem>[];
      if (e.isUnauthorized) {
        await _onUnauthorized();
      }
    } catch (_) {
      // 履约详情不可用时，回退销售单详情字段的真实状态，不伪造阶段。
    }
    return const <ZxLineItem>[];
  }

  /// 把统一履约响应的阶段/金额状态写入页面（不含商品行合并）。
  void _applySaleFlowPayload(Map<String, dynamic> data) {
    final bill = data['bill'];
    final m = bill is Map
        ? Map<String, dynamic>.from(bill)
        : Map<String, dynamic>.from(data);
    String pick(List<String> keys) {
      for (final key in keys) {
        if (m[key] != null && m[key].toString().isNotEmpty) {
          return m[key].toString();
        }
      }
      return '';
    }

    _fulfillmentStatus =
        pick(const ['fulfillmentStatus', 'fulfillment_status']);
    _businessStatus = pick(const ['businessStatus', 'business_status']);
    _collectionStatus = pick(const ['collectionStatus', 'collection_status']);
    _deliveryPersonName =
        pick(const ['deliveryPersonName', 'delivery_person_name']);
    _receivableAmount =
        _numFromAny(m['receivableAmount'] ?? m['receivable_amount']);
    _unreceivedAmount =
        _numFromAny(m['unreceivedAmount'] ?? m['unreceived_amount']);
    if (_isSaleCashierFlow) {
      _receiptAmount = zxFormatEditable(
        _unreceivedAmount > 0 ? _unreceivedAmount : _receivableAmount,
      );
      if (_unreceivedAmount <= 0 && _receivableAmount > 0) {
        _saved = true;
      }
    }
    _saleStage = _orderFlowState.uiStage;
  }

  Future<void> _reloadSaleAfterAction(String billNo) async {
    // 统一按销售单详情读取；销售开单创建后仍以 sale_order 进入页面，
    // 但后续流转与订单管理共用同一张销售单契约，不能用 /admin/orders 代替。
    final detailFuture = _orderApi.fetchOrderDetail('sale_ticket', billNo);
    final flowFuture = _tradeApi.fetchSaleFulfillment(billNo);
    final flow = await flowFuture;
    final detail = await detailFuture;
    if (!mounted) return;
    _applySaleFlowPayload(flow);
    _applyDetailData(
      detail,
      flowItems: mapZxOrderLineItems(flow['items']),
    );
    _cfg = resolveDocConfig('sale_ticket');
    _saved = true;
    if (mounted) setState(() {});
  }

  double _numFromAny(dynamic raw) {
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw?.toString() ?? '') ?? 0;
  }

  String _strFromAny(dynamic raw) => raw == null ? '' : raw.toString().trim();

  Map<String, dynamic> _unwrapOrderMap(Map<String, dynamic> raw) {
    final result = raw['result'];
    if (result is Map) return Map<String, dynamic>.from(result);
    final order = raw['order'];
    if (order is Map) return Map<String, dynamic>.from(order);
    return raw;
  }

  /// 统一履约详情读回：与 H5 `loadSaleFlowState` 同源，作为流转阶段与动作的真源。
  Future<void> _loadPurchaseOrderFlow(String orderNo) async {
    final no = orderNo.trim();
    if (no.isEmpty) return;
    try {
      final raw = await _tradeApi.fetchPurchaseOrderDetail(no);
      final m = _unwrapOrderMap(raw);
      final status = _strFromAny(
        m['status'] ?? m['orderStatus'] ?? m['order_status'],
      );
      final itemsRaw =
          m['items'] is List ? m['items'] as List : const <dynamic>[];
      final warehouse = derivePurchaseWarehouseStatus(
        itemsRaw,
        explicit: _strFromAny(m['warehouseStatus'] ?? m['warehouse_status']),
      );
      final payable = _numFromAny(
        m['payableAmount'] ??
            m['payable_amount'] ??
            m['totalAmount'] ??
            m['total_amount'],
      );
      final paid = _numFromAny(m['paidAmount'] ?? m['paid_amount']);
      final unpaid = _numFromAny(m['unpaidAmount'] ?? m['unpaid_amount']);
      if (!mounted) return;
      setState(() {
        _purchaseOrderNo = no;
        _purchaseStatus = status;
        _purchaseWarehouseStatus = warehouse;
        _purchasePayableAmount = payable;
        _purchasePaidAmount = paid;
        _purchaseUnpaidAmount = unpaid;
        _purchaseStage = _purchaseFlowState.uiStage;
        final upper = status.toUpperCase();
        // 采购单由真实状态机驱动；验收通过后自动入库，入库结果页只读。
        _cfg = resolveDocConfig(
          _purchaseStage >= 2 ? 'pur_inbound' : 'pur_order',
        );
        _saved = upper != 'DRAFT';
        _orderStatus = (upper == 'APPROVED' ||
                upper == 'PAID' ||
                upper == 'COMPLETED' ||
                warehouse == 'FULL')
            ? 'confirmed'
            : 'pending';
      });
    } on ZxApiException catch (e) {
      if (mounted && e.isUnauthorized) await _onUnauthorized();
    } catch (_) {
      // 读回失败保持原真实状态，不伪造推进。
    }
  }

  /// 同一登录操作人串行完成「验收 → 入库」：先 approval，再按真实剩余量入库。
  /// 若入库失败，调用方会重新读取服务端状态，界面停在 APPROVED + 未全部入库，
  /// 后续只允许重试入库，不会重复验收，也不会回到可编辑采购单。
  Future<bool> _approveAndInStockPurchase(String orderNo) async {
    await _tradeApi.approvePurchaseOrder(orderNo);
    final raw = await _tradeApi.fetchPurchaseOrderDetail(orderNo);
    final m = _unwrapOrderMap(raw);
    final itemsRaw =
        m['items'] is List ? m['items'] as List : const <dynamic>[];
    final remaining = purchaseInStockRemainingPayload(itemsRaw);
    if (remaining.isEmpty) return false;
    await _tradeApi.purchaseOrderInStock(
      orderNo,
      remark: _remark,
      items: remaining,
    );
    return true;
  }

  Future<void> _runPurchaseFlowAction(ZxPurchaseFlowAction action) async {
    if (_submitting) return;
    if (action == ZxPurchaseFlowAction.createOrder) {
      await _handoffPurchaseToReview();
      return;
    }
    final orderNo = _purchaseOrderNo.trim();
    if (orderNo.isEmpty) {
      _toast('请先提交采购单');
      return;
    }
    if (action == ZxPurchaseFlowAction.goPayment) {
      Navigator.of(context).pushReplacement(
        ZxPageRoute<void>(
          settings: const RouteSettings(
            name: '/pages/sales/settlement?doc=pur_payment',
          ),
          builder: (_) => ZxDocPage(
            docKey: 'pur_payment',
            sourceBill: orderNo,
          ),
        ),
      );
      return;
    }
    setState(() => _submitting = true);
    try {
      if (action == ZxPurchaseFlowAction.submitOrder) {
        await _tradeApi.submitPurchaseOrder(orderNo);
      } else if (action == ZxPurchaseFlowAction.approveOrder) {
        final stocked = await _approveAndInStockPurchase(orderNo);
        await _loadPurchaseOrderFlow(orderNo);
        if (!mounted) return;
        setState(() => _submitting = false);
        _toast(
          stocked ? '验收并入库成功' : '该采购单无可入库明细（全部已入库），无需再次提交',
          success: stocked,
        );
        return;
      } else if (action == ZxPurchaseFlowAction.inStock) {
        // 按真实明细剩余量提交入库（totalBottleQty - inStockedQty），避免部分入库后重复超收。
        final raw = await _tradeApi.fetchPurchaseOrderDetail(orderNo);
        final m = _unwrapOrderMap(raw);
        final itemsRaw =
            m['items'] is List ? m['items'] as List : const <dynamic>[];
        final remaining = purchaseInStockRemainingPayload(itemsRaw);
        if (remaining.isEmpty) {
          if (!mounted) return;
          setState(() => _submitting = false);
          _toast('该采购单无可入库明细（全部已入库），无需再次提交');
          return;
        }
        await _tradeApi.purchaseOrderInStock(
          orderNo,
          remark: _remark,
          items: remaining,
        );
      }
      if (!mounted) return;
      final label = _purchaseFlowState.actionLabel;
      await _loadPurchaseOrderFlow(orderNo);
      if (!mounted) return;
      setState(() => _submitting = false);
      _toast('$label成功', success: true);
    } on ZxApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      if (action == ZxPurchaseFlowAction.approveOrder) {
        await _loadPurchaseOrderFlow(orderNo);
      }
      if (e.isUnauthorized) {
        await _onUnauthorized();
        return;
      }
      _toast(e.userMessage.isNotEmpty ? e.userMessage : '操作失败，请稍后重试');
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      if (action == ZxPurchaseFlowAction.approveOrder) {
        await _loadPurchaseOrderFlow(orderNo);
      }
      _toast('操作失败，请稍后重试');
    }
  }

  Future<void> _loadDeliveryStaff() async {
    try {
      final staff = await _tradeApi.fetchStaff();
      if (!mounted || staff.isEmpty) return;
      setState(() {
        _deliveryStaff = staff;
        _selectedDeliveryStaff ??= staff.first;
      });
    } on ZxApiException catch (e) {
      if (e.isUnauthorized && mounted) await _onUnauthorized();
    } catch (_) {
      // 加载失败不伪造配送员，派单时给出如实提示。
    }
  }

  Future<void> _runOrderFlowAction(ZxSaleFulfillmentAction action) async {
    if (_submitting || !_isOrderFlow) return;
    if (action == ZxSaleFulfillmentAction.createSale) {
      await _handoffToWarehouse();
      return;
    }
    final billNo = _flowBillNo.trim();
    if (billNo.isEmpty) {
      _toast('缺少单据编号');
      return;
    }
    if (action == ZxSaleFulfillmentAction.confirmReceipt) {
      await _openOrderFlowCashier(billNo);
      return;
    }
    if (action == ZxSaleFulfillmentAction.completePicking &&
        !_ensureTraceComplete()) {
      return;
    }
    if (action == ZxSaleFulfillmentAction.assignDelivery) {
      if (_deliveryStaff.isEmpty) await _loadDeliveryStaff();
      if (!mounted) return;
      if (_deliveryStaff.isEmpty || _selectedDeliveryStaff == null) {
        // 尚未选择配送员：弹出真实员工列表让用户选择，不把「未选择」误报成加载失败。
        await _pickDeliveryStaff();
        if (!mounted ||
            _deliveryStaff.isEmpty ||
            _selectedDeliveryStaff == null) {
          return;
        }
      }
    }
    setState(() => _submitting = true);
    try {
      final actionName = switch (action) {
        ZxSaleFulfillmentAction.receiveOrder => 'receiveOrder',
        ZxSaleFulfillmentAction.completePicking => 'completePicking',
        ZxSaleFulfillmentAction.assignDelivery => 'assignDelivery',
        ZxSaleFulfillmentAction.startDelivery => 'startDelivery',
        ZxSaleFulfillmentAction.completeDelivery => 'completeDelivery',
        ZxSaleFulfillmentAction.confirmReceipt => 'confirmReceipt',
        ZxSaleFulfillmentAction.createSale => 'createSale',
      };
      if (action == ZxSaleFulfillmentAction.completePicking) {
        final groups = <Map<String, dynamic>>[];
        for (final row in _model.rows('items')) {
          final skuId = int.tryParse(row.skuId);
          if (skuId == null || skuId <= 0 || row.traceCodes.isEmpty) continue;
          groups.add(<String, dynamic>{
            if (row.backendId != null && row.backendId! > 0)
              'itemId': row.backendId,
            'skuId': skuId,
            'codes': row.traceCodes,
          });
        }
        await _tradeApi.saleFulfillmentAction(
          actionName,
          billNo,
          body: groups.isEmpty ? null : <String, dynamic>{'traceCodes': groups},
        );
      } else if (action == ZxSaleFulfillmentAction.assignDelivery) {
        await _tradeApi.saleFulfillmentAction(
          actionName,
          billNo,
          body: <String, dynamic>{
            'deliveryPersonId': _selectedDeliveryStaff!.id,
          },
        );
      } else {
        await _tradeApi.saleFulfillmentAction(actionName, billNo);
      }
      if (!mounted) return;
      final label = _orderFlowState.actionLabel;
      // 动作成功后并发回读单据详情与统一履约详情，再一次性合并：
      // 不再用两个先后到达的请求分别覆盖商品行，避免已录追溯码/必录标记被清空。
      await _reloadSaleAfterAction(billNo);
      if (!mounted) return;
      setState(() => _submitting = false);
      _toast('$label成功', success: true);
      if (_orderFlowState.nextAction ==
          ZxSaleFulfillmentAction.confirmReceipt) {
        await _openOrderFlowCashier(billNo);
      }
    } on ZxApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      if (e.isUnauthorized) {
        await _onUnauthorized();
        return;
      }
      _toast(e.userMessage.isNotEmpty ? e.userMessage : '操作失败，请稍后重试');
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _toast('操作失败，请稍后重试');
    }
  }

  /// 订单流转收款环节统一进入收银台，与开单完成后的收款界面一致。
  /// 收银台直接对同一张销售单执行线下收款，不另建收款单。
  Future<void> _openOrderFlowCashier(String billNo) async {
    final paid = await Navigator.of(context).push<bool>(
      ZxPageRoute<bool>(
        settings: RouteSettings(
          name:
              '/pages/sales/settlement?doc=sale_receipt&source=${Uri.encodeComponent(billNo)}',
        ),
        builder: (_) => ZxDocPage(
          docKey: 'sale_receipt',
          sourceBill: billNo,
          sourceCashier: true,
          api: _orderApi,
          authService: _auth,
          tradeApi: _tradeApi,
          onSessionExpired: widget.onSessionExpired,
        ),
      ),
    );
    if (!mounted || paid != true) return;
    try {
      await _reloadSaleAfterAction(billNo);
    } catch (_) {
      // 收款成功已由收银台回读确认；订单详情刷新失败时保留原页面，用户可继续查看。
    }
  }

  Widget? _buildDeliveryStaffRow({required bool last}) {
    if (!_isOrderFlow ||
        _orderFlowState.nextAction != ZxSaleFulfillmentAction.assignDelivery) {
      return null;
    }
    return _infoRow(
      icon: Icons.delivery_dining_outlined,
      label: '配送员',
      value: _deliveryPersonName.isNotEmpty
          ? _deliveryPersonName
          : (_selectedDeliveryStaff?.name ?? '请选择配送员'),
      placeholder:
          _deliveryPersonName.isEmpty && _selectedDeliveryStaff == null,
      onTap: _pickDeliveryStaff,
      last: last,
    );
  }

  Future<void> _pickDeliveryStaff() async {
    if (_deliveryStaff.isEmpty) await _loadDeliveryStaff();
    if (!mounted || _deliveryStaff.isEmpty) {
      _toast('未加载到可选配送员，请稍后重试');
      return;
    }
    final picked = await showZxPickerSheet<ZxParty>(
      context: context,
      title: '选择配送员',
      options: [
        for (final s in _deliveryStaff)
          ZxSheetOption<ZxParty>(title: s.name, value: s),
      ],
      emptyText: '未加载到可选配送员',
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDeliveryStaff = picked;
        _deliveryPersonName = picked.name;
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

  void _applyDetailData(
    ZxOrderDocDetail detail, {
    List<ZxLineItem>? flowItems,
  }) {
    _saved = true;
    _detailStatus = detail.status;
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
    _receiptAmount =
        detail.docKey == 'sale_receipt' || detail.docKey == 'pur_payment'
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
      if (!_isOrderFlow) {
        _saleStage = (local ?? detail.flowStage ?? 1).clamp(0, 4);
      }
    } else if (detail.docKey == 'pur_order') {
      _purchaseStatus = detail.status;
      _purchaseWarehouseStatus = detail.warehouseStatus;
      _purchasePayableAmount = detail.amount;
      _purchasePaidAmount = detail.paidAmount;
      _purchaseUnpaidAmount = detail.unpaidAmount;
      if (widget.continueFlow) {
        _purchaseOrderNo = detail.billNo;
        _purchaseStage = _purchaseFlowState.uiStage;
        _cfg = resolveDocConfig(
          _purchaseStage >= 2 ? 'pur_inbound' : 'pur_order',
        );
      } else {
        final local = zxDocFlowStages.get('purchase', detail.billNo);
        _purchaseStage = (local ?? detail.flowStage ?? 0).clamp(0, 4);
        _cfg = resolveDocConfig(
          _purchaseStage >= 2 ? 'pur_inbound' : 'pur_order',
        );
      }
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
    _mergeSaleFlowItems(flowItems ?? const <ZxLineItem>[]);
    _model.recalculateAll(silent: true);
  }

  /// 将销售履约明细中的真实明细 id、追溯必录标记与已录追溯码合并回当前商品行。
  ///
  /// 销售单详情接口不返回 `trace_required`，只有统一履约接口返回；
  /// 因此不能只保留详情行，否则首页进入拣货后会丢失扫码入口/必录校验。
  /// 本地刚扫码但尚未提交的码保留，服务端已保存的码补齐。
  void _mergeSaleFlowItems(List<ZxLineItem> flowItems) {
    if (flowItems.isEmpty) return;
    final rows = _model.rows('items');
    final used = <ZxLineItem>{};
    for (var i = 0; i < flowItems.length; i++) {
      final remote = flowItems[i];
      ZxLineItem? target;
      if (remote.backendId != null) {
        for (final row in rows) {
          if (row.backendId == remote.backendId && !used.contains(row)) {
            target = row;
            break;
          }
        }
      }
      if (target == null && i < rows.length) {
        final candidate = rows[i];
        if (candidate.skuId == remote.skuId && !used.contains(candidate)) {
          target = candidate;
        }
      }
      if (target == null) {
        for (final row in rows) {
          if (row.skuId == remote.skuId && !used.contains(row)) {
            target = row;
            break;
          }
        }
      }
      if (target == null) continue;
      used.add(target);
      if (remote.backendId != null && remote.backendId! > 0) {
        target.backendId = remote.backendId;
      }
      target.traceEnabled = target.traceEnabled || remote.traceEnabled;
      for (final code in remote.traceCodes) {
        if (code.trim().isNotEmpty && !target.traceCodes.contains(code)) {
          target.traceCodes.add(code);
        }
      }
    }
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
          duration: ZxThemeCenter.tokens.motion.enter,
          curve: ZxThemeCenter.tokens.motion.easeOut,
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
    if (!mounted) return;
    // 零售收银台未建单前，应收总额随商品行/优惠/抹零同步；建单后以服务端应收为准。
    if (_isRetailCashier && _flowBillNo.isEmpty) {
      _receiptAmount = zxFormatEditable(_cashierTotal);
    }
    setState(() {});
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
        fulfillmentType: _deliveryMethod == '到店自提' ? 'PICKUP' : 'DELIVERY',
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
      // 建单成功后立即接入与订单管理相同的服务端履约状态机。
      // 不再用本地 _saleStage 推进仓库接单/拣货/配送，避免两套流程漂移。
      setState(() {
        _flowBillNo = billNo;
        _saleFlowServerDriven = true;
        _saved = true;
        _cfg = resolveDocConfig('sale_ticket');
      });
      var flowLoaded = false;
      try {
        final flow = await _tradeApi.fetchSaleFulfillment(billNo);
        if (!mounted) return;
        _applySaleFlowPayload(flow);
        flowLoaded = true;
      } on ZxApiException catch (e) {
        if (!mounted) return;
        if (e.isUnauthorized) {
          setState(() => _submitting = false);
          await _onUnauthorized();
          return;
        }
        // 建单已成功：回读暂时失败时只使用建单接口既定的下一阶段兜底，
        // 后续动作仍须由真实履约接口校验，不伪造完成。
      } catch (_) {
        // 同上。
      }
      if (!mounted) return;
      if (!flowLoaded) {
        _fulfillmentStatus = _deliveryMethod == '到店自提'
            ? 'COLLECTION_PENDING'
            : 'WAREHOUSE_PENDING';
        _businessStatus = 'CREATED';
        _collectionStatus = 'UNPAID';
        if (_receivableAmount <= 0) {
          _receivableAmount = _model.goodsAmount();
          _unreceivedAmount = _receivableAmount;
        }
      }
      if (_unreceivedAmount <= 0 && _receivableAmount > 0) {
        _unreceivedAmount = _receivableAmount;
      }
      _receiptAmount = zxFormatEditable(
        _unreceivedAmount > 0 ? _unreceivedAmount : _receivableAmount,
      );
      _sourceBill = billNo;
      final stage = _orderFlowState.uiStage;
      zxDocFlowStages.set('sale', billNo, stage);
      setState(() {});
      if (_deliveryMethod == '到店自提') {
        _toast('已开单，请确认收款', success: true);
        await _openOrderFlowCashier(billNo);
      } else {
        _toast('已完成开单', success: true);
      }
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
    unawaited(_loadPendingDocItems());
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
        // 入库是验收的直接结果，不允许在入库状态继续编辑。
        _saved = true;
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
        _purchaseStatus = 'PENDING';
        _purchaseWarehouseStatus = '';
        _purchaseStage = 1;
        _cfg = resolveDocConfig('pur_order');
        _saved = true;
      });
      _toast('采购单 $_purchaseOrderNo 已提交供应商，等待验收', success: true);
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
      _toast(_purchaseOrderNo.isNotEmpty ? '采购单已创建，提交验收未成功，请稍后重试' : '采购开单提交失败');
    }
  }

  Future<void> _completePurchaseReview() async {
    if (_submitting) return;
    if (_model.rows('items').isEmpty) {
      _flashInvalid('products');
      return;
    }
    final orderNo = _purchaseOrderNo.trim();
    if (orderNo.isEmpty) {
      _toast('请先完成采购开单并提交供应商');
      return;
    }
    setState(() => _submitting = true);
    try {
      final stocked = await _approveAndInStockPurchase(orderNo);
      await _loadPurchaseOrderFlow(orderNo);
      if (!mounted) return;
      if (_deliveryOverlay.isShowing) _deliveryOverlay.hide();
      setState(() {
        _submitting = false;
        _deliveryOpen = false;
        _cfg = resolveDocConfig('pur_inbound');
        _saved = true;
      });
      zxDocFlowStages.set('purchase', orderNo, 3);
      _toast(
        stocked ? '验收并入库成功' : '该采购单无可入库明细（全部已入库），无需再次提交',
        success: stocked,
      );
    } on ZxApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      // 若验收已成功而入库失败，读回真实 APPROVED 状态，界面只保留「采购入库」重试。
      await _loadPurchaseOrderFlow(orderNo);
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _onUnauthorized();
        return;
      }
      _toast(e.userMessage.isNotEmpty ? e.userMessage : '验收入库失败，请稍后重试');
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      await _loadPurchaseOrderFlow(orderNo);
      if (!mounted) return;
      _toast('验收入库失败，请稍后重试');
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

  Future<void> _applyPurchaseInboundReceipt(ZxInboundReceipt receipt) async {
    if (!mounted) return;
    if (receipt.state != ZxInboundState.completed) {
      // 入库单一旦提交，表单与内容只读；再次点击只允许回读状态，不得编辑或重建。
      _saveDraft(status: 'synced');
      setState(() {
        _submitting = false;
        _saved = true;
      });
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
      ZxPageRoute<void>(
        settings: const RouteSettings(
            name: '/pages/sales/settlement?doc=pur_payment'),
        builder: (_) => const ZxDocPage(docKey: 'pur_payment'),
      ),
    );
  }

  Future<void> _completePurchaseInbound() async {
    if (_submitting) return;
    final existingStockNo = _inboundStockNo.trim();
    if (existingStockNo.isNotEmpty) {
      setState(() => _submitting = true);
      try {
        final receipt = await _tradeApi.fetchPurchaseInStock(existingStockNo);
        await _applyPurchaseInboundReceipt(receipt);
      } on ZxApiException catch (e) {
        if (!mounted) return;
        setState(() => _submitting = false);
        if (e.isUnauthorized) {
          await _onUnauthorized();
          return;
        }
        _toast('状态回读失败，请稍后重试');
      } catch (_) {
        if (!mounted) return;
        setState(() => _submitting = false);
        _toast('状态回读失败，请稍后重试');
      }
      return;
    }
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
      _inboundStockNo = stockNo;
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
      await _applyPurchaseInboundReceipt(receipt);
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
    if (_isServerDrivenPurchaseFlow) {
      final next = _purchaseFlowState.nextAction;
      if (next == null) {
        _toast('当前为只读详情，不支持修改');
        return;
      }
      if (action.label == '退回' && next == ZxPurchaseFlowAction.approveOrder) {
        _returnToPrevPurchaseStage();
        return;
      }
      if (next == ZxPurchaseFlowAction.approveOrder) {
        unawaited(_completePurchaseReview());
        return;
      }
      unawaited(_runPurchaseFlowAction(next));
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
          unawaited(_completePurchaseReview());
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
    if (_isRetailCashier) {
      await _submitRetailCashier();
      return;
    }
    if (_isSaleCashierFlow) {
      await _submitPickupCashierPayment();
      return;
    }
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
      final checked =
          _verifiedDocs.where((d) => d.checked && d.verifyAmount > 0).toList();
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
          writeoffError =
              e.userMessage.isNotEmpty ? e.userMessage : '核销失败，请稍后重试';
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
      Future<void>.delayed(ZxThemeCenter.tokens.motion.autoPop, () {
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

  /// 到店自提直接收银：对刚建好的销售单执行真实线下收款，
  /// 后端 offlinePayment 会同步扣库存并将 COLLECTION_PENDING 推进至 COMPLETED。
  Future<void> _submitPickupCashierPayment() async {
    if (_saved) {
      _toast('当前销售单已完成收款');
      return;
    }
    final amount =
        _cashierTotal > 0 ? _cashierTotal : zxToNumber(_receiptAmount);
    if (amount <= 0) {
      _toast('当前单据无可收金额');
      return;
    }
    if (_unreceivedAmount > 0 && amount > _unreceivedAmount + 1e-9) {
      _toast('收款金额不能超过待收金额');
      return;
    }
    final billNo = (_flowBillNo.isNotEmpty
            ? _flowBillNo
            : (_isSourceCashier ? _sourceBill : ''))
        .trim();
    if (billNo.isEmpty) {
      _toast('缺少销售单号');
      return;
    }
    setState(() => _submitting = true);
    try {
      await _tradeApi.saleOfflinePayment(
        billNo,
        amount: amount,
        paymentMethod: _backendPaymentMethod(_paymentMethod),
      );
      if (!mounted) return;
      try {
        final flow = await _tradeApi.fetchSaleFulfillment(billNo);
        if (!mounted) return;
        _applySaleFlowPayload(flow);
      } on ZxApiException catch (e) {
        if (e.isUnauthorized) {
          if (mounted) setState(() => _submitting = false);
          await _onUnauthorized();
          return;
        }
        // 支付已被后端确认；回读失败时不伪造完成状态，保留在收银台供再次核对。
        if (mounted) setState(() => _submitting = false);
        _toast('收款已提交，请稍后核对单据状态');
        return;
      }
      if (!mounted) return;
      final completed = resolveZxSaleFulfillment(
            hasBill: true,
            fulfillmentStatus: _fulfillmentStatus,
            businessStatus: _businessStatus,
            collectionStatus: _collectionStatus,
          ).nextAction ==
          null;
      setState(() {
        _submitting = false;
        _saved = completed;
        if (_paymentMethod != 'CASH' && _paymentMethod != 'CREDIT') {
          _cashierReceived = zxFormatEditable(amount);
        }
        if (!completed) {
          _receiptAmount = zxFormatEditable(
            _unreceivedAmount > 0 ? _unreceivedAmount : 0,
          );
        }
      });
      _toast(completed ? '收款完成' : '已收款，尚有余款', success: true);
      if (completed && _isSourceCashier && mounted) {
        Navigator.of(context).pop(true);
      }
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

  /// 零售收银台：先按到店自提创建真实销售单，再对同一张单执行线下收款。
  ///
  /// 商品选择已在 `_openProductPicker` 中统一复用标准 `ZxProductsPage`；
  /// 这里仅负责把已选商品提交到真实销售单链路，不另建收款单。
  Future<void> _submitRetailCashier({bool credit = false}) async {
    if (_submitting) return;
    if (_model.rows('items').isEmpty) {
      _flashInvalid('products');
      return;
    }
    // 建单成功但收款失败时保留同一单号，重试只补收款，不重复建单。
    if (_flowBillNo.isNotEmpty) {
      await _submitPickupCashierPayment();
      return;
    }
    final expectedTotal = _cashierTotal;
    setState(() => _submitting = true);
    try {
      final payload = ZxTradePayload.saleCreate(
        model: _model,
        remark: _remark,
        storeId: _resolveStoreId(),
        fulfillmentType: 'PICKUP',
        saleType: credit ? 'CREDIT' : 'CASH',
        discountAmount: _cashierDiscountAmount,
        roundingAmount: _cashierRoundAmount,
      );
      final dispatch = await _dispatch(
        operation: 'submit',
        payload: payload,
        formKey: 'sale.create',
      );
      if (!mounted) return;
      setState(() => _submitting = false);
      if (dispatch == null) return;
      if (dispatch.isRejected) {
        _toast(_dispatchErrorText(dispatch, '提交失败，请稍后重试'));
        return;
      }
      if (dispatch.isQueued) {
        // 离线只保存销售单，不伪造已收款；网络恢复后由静默同步补传建单。
        _toastQueued(dispatch);
        return;
      }
      final billNo = (dispatch.serverId ?? '').trim();
      if (billNo.isEmpty) {
        _toast('提交已完成，但未取得单据编号，请稍后核对');
        return;
      }
      _flowBillNo = billNo;
      _sourceBill = billNo;

      var amount = expectedTotal;
      try {
        final flow = await _tradeApi.fetchSaleFulfillment(billNo);
        if (!mounted) return;
        _applySaleFlowPayload(flow);
        if (_receivableAmount > 0) amount = _receivableAmount;
        if (_unreceivedAmount > 0) amount = _unreceivedAmount;
      } on ZxApiException catch (e) {
        if (!mounted) return;
        if (e.isUnauthorized) {
          await _onUnauthorized();
          return;
        }
        // 建单已成功：回读失败时保留服务端可确认的单号继续收款。
      } catch (_) {
        // 同上：不把已建成的单据误报为创建失败。
      }
      if (!mounted) return;
      _fulfillmentStatus = _fulfillmentStatus.isNotEmpty
          ? _fulfillmentStatus
          : 'COLLECTION_PENDING';
      _businessStatus =
          _businessStatus.isNotEmpty ? _businessStatus : 'CREATED';
      _collectionStatus =
          _collectionStatus.isNotEmpty ? _collectionStatus : 'UNPAID';
      _receivableAmount = amount;
      _unreceivedAmount = credit ? amount : amount;
      _receiptAmount = zxFormatEditable(amount);
      if (credit) {
        setState(() {
          _submitting = false;
          _saved = true;
          _cashierCredit = true;
          _cashierReceived = '';
        });
        _toast('挂账成功 · 欠款待结', success: true);
        return;
      }
      if (amount <= 0) {
        setState(() {
          _submitting = false;
          _saved = true;
          _cashierReceived = '0';
        });
        _toast('销售单应收金额为 0，无需收款');
        return;
      }
      await _submitPickupCashierPayment();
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

  List<ZxDocAction> get _activeActions {
    if (_isCashierMode) {
      if (_saved) {
        return const [
          ZxDocAction(label: '下一单'),
          ZxDocAction(label: '打印小票', soft: true),
          ZxDocAction(label: '分享', share: true),
        ];
      }
      return [
        ZxDocAction(
          label: '收款 ${_cashierMoney(_cashierTotal)}',
          primary: true,
        ),
        const ZxDocAction(label: '打印', soft: true),
        const ZxDocAction(label: '分享', share: true),
      ];
    }
    if (_isOrderFlow) {
      final next = _orderFlowState.nextAction;
      if (next == null) {
        return const [
          ZxDocAction(label: '修改'),
          ZxDocAction(label: '分享', share: true)
        ];
      }
      return [
        const ZxDocAction(label: '分享', share: true),
        ZxDocAction(label: _orderFlowState.actionLabel, primary: true),
      ];
    }
    if (_isPurchaseOrderFlow) {
      final next = _purchaseFlowState.nextAction;
      if (next == null) {
        return const [ZxDocAction(label: '分享', share: true)];
      }
      return [
        ZxDocAction(label: _purchaseFlowState.actionLabel, primary: true),
        const ZxDocAction(label: '分享', share: true),
      ];
    }
    if (_isSettlementDetail) {
      return [
        ZxDocAction(
          label: _settlementStatusLabel,
          primary: true,
          soft: true,
        ),
      ];
    }
    if (_isReadOnlyDetail) {
      return [
        ZxDocAction(label: _saved ? '修改' : '保存'),
        const ZxDocAction(label: '完成开单', primary: true),
        const ZxDocAction(label: '分享', share: true),
      ];
    }
    if (_isPurchaseFlow) {
      if (_isServerDrivenPurchaseFlow) {
        final next = _purchaseFlowState.nextAction;
        if (next == null) {
          return const [ZxDocAction(label: '分享', share: true)];
        }
        final label = next == ZxPurchaseFlowAction.approveOrder
            ? '完成验收'
            : _purchaseFlowState.actionLabel;
        if (next == ZxPurchaseFlowAction.approveOrder) {
          return [
            const ZxDocAction(label: '退回'),
            ZxDocAction(label: label, primary: true),
            const ZxDocAction(label: '分享', share: true),
          ];
        }
        return [
          ZxDocAction(label: label, primary: true),
          const ZxDocAction(label: '分享', share: true),
        ];
      }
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
          if (_saved) {
            if (_inboundStockNo.isNotEmpty) {
              return const [
                ZxDocAction(label: '刷新状态', primary: true),
                ZxDocAction(label: '分享', share: true),
              ];
            }
            return const [ZxDocAction(label: '分享', share: true)];
          }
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
      // 客户选择源是 /api/admin/members（id 为会员 id），应收表 customerId 是
      // 客户表 id，两个来源的 id 命名空间不同；必须允许按名称匹配，否则
      // 收银台切换客户后永远带不出该客户的未结款单据。
      final matched =
          b.partyName.trim() == name || (partyId > 0 && b.partyId == partyId);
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

  /// 收银台未结款单据：以真实销售单的未收金额为主数据。
  ///
  /// 后端 `/api/admin/receivables` 可能为空（应收台账尚未生成），但销售单列表
  /// 已提供 `unreceivedAmount + collectionStatus`；切换客户时必须直接使用这份
  /// 真实未结事实，再合并可核销应收记录（按单号去重）。
  List<_VerifiedDoc> _buildCashierPendingBillsForParty(String party) {
    final name = party.trim();
    if (name.isEmpty) return <_VerifiedDoc>[];
    final partyId = _intValue('customerId');
    const blockedBusiness = <String>{
      'VOIDED',
      'CANCELLED',
      'CANCELED',
      'REJECTED',
      'DRAFT',
      'REFUNDED',
      'REFUNDING',
    };
    const settledCollection = <String>{
      'PAID',
      'CLOSED',
      'SETTLED',
      'VOIDED',
    };
    final out = <_VerifiedDoc>[];
    final seen = <String>{};
    for (final b in _saleBills) {
      final matched =
          b.partyName.trim() == name || (partyId > 0 && b.partyId == partyId);
      if (!matched || b.unreceivedAmount <= 0) continue;
      if (blockedBusiness.contains(b.status.trim().toUpperCase())) continue;
      if (settledCollection.contains(b.collectionStatus.trim().toUpperCase())) {
        continue;
      }
      if (seen.add(b.billNo)) {
        out.add(_VerifiedDoc(no: b.billNo, amount: b.unreceivedAmount));
      }
    }
    for (final d in _buildVerifiedDocsForParty(party)) {
      if (seen.add(d.no)) out.add(d);
    }
    return out;
  }

  void _refreshVerifiedDocsForParty() {
    if (_isSourceCashier) return;
    final party = _docKey == 'sale_receipt'
        ? (_model.value('customerName') ?? '').toString()
        : (_model.value('supplierName') ?? '').toString();
    final ready = _isRetailCashier
        ? _buildCashierPendingBillsForParty(party)
        : _buildVerifiedDocsForParty(party);
    _verifiedDocs
      ..clear()
      ..addAll(ready);
  }

  /// 关联单据/来源单据的真实商品明细。
  ///
  /// 收款单的来源是销售单，付款单的来源是采购订单；详情页只展示商品明细，
  /// 只有收银台创建态才展示关联未结单据。查询失败保留可理解的错误，不伪造商品。
  Future<void> _loadPendingDocItems({bool force = false}) async {
    if (_docKey != 'sale_receipt' && _docKey != 'pur_payment') return;
    final sourceKey = _docKey == 'pur_payment' ? 'pur_order' : 'sale_ticket';
    final targets = _verifiedDocs.where((d) {
      final no = d.no.trim();
      if (no.isEmpty || no.startsWith('YS-') || no.startsWith('AP-')) {
        return false;
      }
      return force || (!d.itemsLoaded && !d.itemsLoading);
    }).toList();
    if (targets.isEmpty) return;
    for (final d in targets) {
      d.itemsLoading = true;
      d.itemsError = '';
      if (force) {
        d.itemsLoaded = false;
        d.items.clear();
      }
    }
    if (mounted) setState(() {});
    for (final d in targets) {
      if (!mounted || !_verifiedDocs.contains(d)) continue;
      try {
        final detail = await _orderApi.fetchOrderDetail(sourceKey, d.no.trim());
        if (!mounted || !_verifiedDocs.contains(d)) continue;
        d.items
          ..clear()
          ..addAll(detail.items.map((item) => item.copy()));
        if (_isSourceCashier &&
            d.no == _sourceBill &&
            _model.rows('items').isEmpty) {
          _model.setRows(
            'items',
            detail.items.map((item) => item.copy()).toList(),
          );
        }
        d.itemsLoading = false;
        d.itemsLoaded = true;
        d.itemsError = '';
      } on ZxApiException catch (e) {
        if (!mounted || !_verifiedDocs.contains(d)) continue;
        d.itemsLoading = false;
        if (e.isUnauthorized) {
          await _onUnauthorized();
          return;
        }
        d.itemsLoaded = true;
        d.itemsError = (e.httpStatus == 404 || e.code == '404')
            ? '来源单据不存在或已失效'
            : '商品明细加载失败';
      } catch (_) {
        if (!mounted || !_verifiedDocs.contains(d)) continue;
        d.itemsLoading = false;
        d.itemsLoaded = true;
        d.itemsError = '商品明细加载失败';
      }
      if (mounted) setState(() {});
    }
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
      final outstanding =
          item.unreceivedAmount > 0 ? item.unreceivedAmount : item.amount;
      _receiptAmount = zxFormatEditable(outstanding);
      if (_isSourceCashier) {
        // 订单流转进入收银台的收款对象就是当前源单，
        // 不再把同一客户名下其他未结单据带出来形成重复/干扰卡片。
        final current = _verifiedDocs.firstWhere((d) => d.no == id);
        _verifiedDocs
          ..clear()
          ..add(current);
        _receivableAmount = outstanding;
        _unreceivedAmount = outstanding;
      }
      _prepayDeduct = _docKey == 'pur_payment' ? '0' : '';
    }
    if (notify && mounted) setState(() {});
    if (_isSourceCashier && _cashierSourceLoadedFor != id) {
      _cashierSourceLoadedFor = id;
      unawaited(_loadSourceCashierBill(id));
    }
    unawaited(_loadPendingDocItems());
  }

  /// 订单流转进入收银台时直接按销售单详情装载商品与待收金额，
  /// 不依赖列表接口是否已加载到同一单，避免收款入口出现空商品/零金额。
  Future<void> _loadSourceCashierBill(String billNo) async {
    try {
      final detail =
          await _orderApi.fetchOrderDetail('sale_ticket', billNo.trim());
      if (!mounted || !_isSourceCashier || _sourceBill != billNo.trim()) {
        return;
      }
      if (_model.rows('items').isEmpty && detail.items.isNotEmpty) {
        _model.setRows(
          'items',
          detail.items.map((item) => item.copy()).toList(),
        );
      }
      if (detail.customerId > 0) {
        _model.setValue('customerId', detail.customerId);
      }
      if (detail.customerName.isNotEmpty) {
        _model.setValue('customerName', detail.customerName);
      }
      final outstanding = detail.unreceivedAmount > 0
          ? detail.unreceivedAmount
          : (detail.receivableAmount > 0
              ? detail.receivableAmount
              : detail.amount);
      if (outstanding > 0) {
        _receivableAmount = outstanding;
        _unreceivedAmount = outstanding;
        _receiptAmount = zxFormatEditable(outstanding);
        final index = _verifiedDocs.indexWhere((d) => d.no == billNo.trim());
        if (index >= 0) {
          _verifiedDocs[index]
            ..amount = outstanding
            ..verifyAmount = outstanding;
        }
      }
      if (mounted) setState(() {});
    } on ZxApiException catch (e) {
      if (e.isUnauthorized && mounted) await _onUnauthorized();
    } catch (_) {
      // 详情失败时保留可重试的收银台；不伪造商品或待收金额。
    }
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
        backgroundColor: ZxTheme.of(context).pageChrome.pageBackground,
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
      backgroundColor: ZxTheme.of(context).pageChrome.pageBackground,
      body: Stack(
        children: [
          Column(
            children: [
              _buildHeader(context),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.only(bottom: _isCashierMode ? 112 : 90),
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
                        if ((_isSaleFlow ||
                                _isPurchaseFlow ||
                                _hasSourceFlow) &&
                            !_isPickupCashier &&
                            !_isCashierMode)
                          _buildFlowBar(),
                        if (_isSettlementWidget &&
                            !_hasSourceFlow &&
                            !_isReadOnlyDetail)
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
                        if (_cfg.showProducts || _isCashierMode)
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
                              if (_isSettlementDetail)
                                _buildSettlementProductsCard()
                              else if (_cfg.showVerify && !_isCashierMode)
                                _buildVerifyCard(),
                              if (_isCashierMode) ...[
                                if (_verifiedDocs.isNotEmpty &&
                                    !_isSourceCashier)
                                  _buildCashierPendingBillsCard(),
                                _buildCashierSummaryCard(),
                                _buildRemarkCard(),
                              ] else ...[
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
                              ],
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
        stage: _isServerDrivenPurchaseFlow
            ? _purchaseFlowState.uiStage
            : _purchaseStage,
        onStepTap: _onFlowStepTap,
      );
    }
    return _DocFlowBar(
      kind: 'sale',
      stage: _isOrderFlow ? _orderFlowState.uiStage : _saleStage,
      onStepTap: _onFlowStepTap,
    );
  }

  void _onFlowStepTap(int index) {
    if (_isReadOnlyDetail || _isOrderFlow || _isPurchaseOrderFlow) return;
    if (_hasSourceFlow) return;
    if (_isPurchaseFlow) {
      if (_isServerDrivenPurchaseFlow) {
        if (index >= 2) {
          if (_purchaseWarehouseStatus.trim().toUpperCase() != 'FULL') {
            _toast('请先完成验收，验收后将直接入库');
            return;
          }
          _setPurchaseStage(2);
        } else if (index > _purchaseStage) {
          _toast('请按当前单据状态继续操作');
        }
        return;
      }
      if (index <= 1) {
        _setPurchaseStage(index);
        return;
      }
      if (index == 2) {
        _toast('请先完成开单并提交验收，验收后将直接入库');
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
    return ZxPageHeader(
      key: const ValueKey('doc-header'),
      title: _isReadOnlyDetail
          ? (_cfg.detailTitle ?? '${_cfg.title}详情')
          : _cfg.title,
      showBack: true,
      backKey: const ValueKey('doc-back'),
      onBack: () {
        if (widget.onBack != null) {
          widget.onBack!();
        } else if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      },
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildStatusPill(),
          const SizedBox(width: 4),
          ZxHeaderIconButton(
            key: const ValueKey('doc-more'),
            onTap: _openQuickPrint,
            icon: const Icon(
              Icons.more_vert,
              size: 19,
              color: ZxColors.gray600,
            ),
          ),
        ],
      ),
    );
  }

  String get _headerStatusText {
    if (_isSettlementDetail) return _settlementStatusLabel;
    final editLabel = _saved ? '已保存' : '编辑中';
    if (_isCashierMode) {
      if (!_saved) return '收银中';
      return _cashierCredit ? '已挂账 · 欠款' : '已收款';
    }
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
    final credit = saved && _isCashierMode && _cashierCredit;
    final settled = _isSettlementDetail;
    final fg = credit
        ? const Color(0xFFDC2626)
        : ((saved || settled)
            ? const Color(0xFF059669)
            : const Color(0xFFEA580C));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10.4, vertical: 3.12),
      decoration: BoxDecoration(
        color: credit
            ? const Color(0xFFFEF2F2)
            : (saved ? const Color(0xFFECFDF5) : const Color(0xFFFFF7ED)),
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
    final theme = ZxTheme.of(context);
    final card = theme.card;
    return Container(
      margin: EdgeInsets.fromLTRB(
        _isCashierMode ? 14 : card.pageGutter,
        0,
        _isCashierMode ? 14 : card.pageGutter,
        card.sectionGap,
      ),
      padding: EdgeInsets.all(_isCashierMode ? 16 : card.padding),
      decoration: zxCardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null && title.isNotEmpty) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: _isCashierMode
                        ? theme.typography.cardTitle.copyWith(fontSize: 14)
                        : theme.typography.cardTitle,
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
                      style: TextStyle(
                        fontSize: _isCashierMode ? 11 : 13,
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
    final cashier = _isCashierMode;
    final card = KeyedSubtree(
      key: _storeKey,
      child: ZxPressable(
        pressedScale: ZxTheme.of(context).motion.pressListItem,
        onTap: _isBillLockedCashier ? null : _pickStore,
        child: Container(
          margin: cashier
              ? const EdgeInsets.fromLTRB(14, 12, 14, 12)
              : const EdgeInsets.fromLTRB(14.56, 12.48, 14.56, 12.48),
          padding: EdgeInsets.all(cashier ? 16 : 16.64),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [ZxColors.primary, ZxColors.primaryActive],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(cashier ? 16 : 16.64),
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
                width: cashier ? 40 : 33,
                height: cashier ? 40 : 33,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(cashier ? 12 : 8),
                ),
                child: cashier
                    ? const ZxH5SvgIcon(
                        asset: 'assets/h5/icons/store-white.svg',
                        size: 20,
                        color: Colors.white,
                      )
                    : const Icon(Icons.storefront,
                        size: 17, color: Colors.white),
              ),
              const SizedBox(width: 12.48),
              Expanded(
                child: Row(
                  children: [
                    Text(
                      '当前门店',
                      style: TextStyle(
                        fontSize: cashier ? 13.5 : 13,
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
                        style: TextStyle(
                          fontSize: cashier ? 18 : 15,
                          fontWeight:
                              cashier ? FontWeight.w700 : FontWeight.w400,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (!_isBillLockedCashier) ...[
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
      decoration: BoxDecoration(
        color: ZxTheme.of(context).surface.barBackground,
        border: const Border(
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
                  pressedScale: ZxTheme.of(context).motion.pressChip,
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
      ('sale_receipt', '收银台'),
      ('pur_payment', '付款单'),
    ];
    return Container(
      decoration: BoxDecoration(
        color: ZxTheme.of(context).surface.barBackground,
        border: const Border(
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
                  pressedScale: ZxTheme.of(context).motion.pressChip,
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
    if (_isCashierMode) {
      final locked = _isBillLockedCashier || _saved;
      return _card(
        title: null,
        child: Column(
          children: [
            _infoRow(
              icon: Icons.people_outline,
              leading: const ZxH5SvgIcon(
                asset: 'assets/h5/icons/ic/users-blue.svg',
                size: 16,
                color: ZxColors.primary,
              ),
              compactCashier: true,
              label: '客户',
              value: _cashierCustomerText,
              placeholder: false,
              onTap: locked ? null : _pickCustomer,
              last: false,
              showArrow: !locked,
            ),
            _infoRow(
              icon: Icons.calendar_today_outlined,
              leading: const ZxH5SvgIcon(
                asset: 'assets/h5/icons/ic/calendar-blue.svg',
                size: 16,
                color: ZxColors.primary,
              ),
              compactCashier: true,
              label: '收款日期',
              value: _orderDate,
              placeholder: false,
              onTap: locked
                  ? null
                  : () => _pickDate(
                        _orderDate,
                        (v) => setState(() => _orderDate = v),
                      ),
              last: true,
              showArrow: false,
            ),
          ],
        ),
      );
    }
    final isPayment = _docKey == 'pur_payment';
    final rows = <Widget>[];
    if (_isSettlementDetail) {
      rows.add(_infoRow(
        icon: Icons.receipt_long_outlined,
        label: '单据编号',
        value: (widget.billNo ?? '').trim().isEmpty
            ? '—'
            : (widget.billNo ?? '').trim(),
        placeholder: false,
        last: false,
        showArrow: false,
      ));
    }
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
      onTap: _isBillLockedCashier
          ? null
          : () => _pickDate(_orderDate, (v) => setState(() => _orderDate = v)),
      last: !_isSettlementDetail,
      showArrow: false,
    ));
    if (_isSettlementDetail) {
      rows.add(_infoRow(
        icon: Icons.check_circle_outline,
        label: '单据状态',
        value: _settlementStatusLabel,
        placeholder: false,
        last: true,
        showArrow: false,
      ));
    }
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
    final theme = ZxTheme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.surface.popoverBackground,
        borderRadius: BorderRadius.circular(theme.spacing.compactControlRadius),
        border: Border.all(color: const Color(0xFFE5E5E5), width: 0.57),
        boxShadow: theme.surface.popoverShadow,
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
      pressedScale: ZxTheme.of(context).motion.pressListItem,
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
    final theme = ZxTheme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.surface.popoverBackground,
        borderRadius: BorderRadius.circular(theme.spacing.compactControlRadius),
        border: Border.all(color: ZxColors.border),
        boxShadow: theme.surface.popoverShadow,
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
              enabled: !_saved,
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
            onTap: _saved
                ? null
                : () => setState(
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
    if (_buildDeliveryStaffRow(last: false) != null) totalRows++;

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
    final staffRow = _buildDeliveryStaffRow(last: rows.length == totalRows - 1);
    if (staffRow != null) addRow(staffRow);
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
    Widget? leading,
    bool compactCashier = false,
    required String label,
    required String value,
    required bool placeholder,
    VoidCallback? onTap,
    bool last = false,
    bool showArrow = true,
    bool dropdownOpen = false,
  }) {
    return ZxPressable(
      pressedScale: ZxTheme.of(context).motion.pressListItem,
      onTap: _saved ? null : onTap,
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
              width: compactCashier ? 32 : 33,
              height: compactCashier ? 32 : 33,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ZxColors.primarySoft,
                borderRadius: BorderRadius.circular(8),
              ),
              child: leading ?? Icon(icon, size: 17, color: ZxColors.primary),
            ),
            const SizedBox(width: 12),
            Text(
              label,
              style: TextStyle(
                fontSize: compactCashier ? 13.5 : 13,
                color: ZxColors.gray400,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: compactCashier ? 16 : 15,
                  fontWeight: compactCashier ? FontWeight.w600 : null,
                  color: placeholder ? ZxColors.gray300 : ZxColors.textPrimary,
                ),
              ),
            ),
            if (showArrow && !_saved) ...[
              const SizedBox(width: 4),
              AnimatedRotation(
                turns: dropdownOpen ? 0.25 : 0,
                duration: ZxTheme.of(context).motion.base,
                curve: ZxTheme.of(context).motion.easeOut,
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
    final locked = _productsLocked;
    final purchaseAcceptance = _isPurchaseFlow && _purchaseStage == 1;
    return _card(
      title: '商品明细',
      badge: _isCashierMode ? '${rows.length} 种' : '${rows.length} 项',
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
                  Text(
                    '暂无商品',
                    style: TextStyle(
                      fontSize: _isCashierMode ? 14 : 15,
                      fontWeight: FontWeight.w600,
                      color: ZxColors.gray500,
                    ),
                  ),
                  const SizedBox(height: 5.2),
                  Text(
                    '点击下方「添加商品」或「扫码」快速录入',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: _isCashierMode ? 12 : 13,
                      color: ZxColors.gray400,
                    ),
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
                cashier: _isCashierMode,
                locked: locked,
                priceLocked: widget.lockSupplierPrice && _isPurchaseFlow,
                // 拣货/采购验收阶段即使订单未标记 traceEnabled，也保留扫码入口，
                // 避免历史单据因详情 DTO 缺少能力字段而整块扫码入口消失。
                showTrace: _showTraceEntry &&
                    (row.traceEnabled ||
                        (!_isReadOnlyDetail &&
                            ((_isOrderFlow &&
                                    (_saleStage == 1 || _saleStage == 2)) ||
                                (_isPurchaseFlow && _purchaseStage == 1)))),
                traceEditable: _traceEntryEditable,
                traceKey: _traceKeys.putIfAbsent(row.id, GlobalKey.new),
                traceWrapper: (child) =>
                    _flashWrap('trace:${row.id}', child, radius: 8),
                onPickExpiry: () => _pickDate(
                  row.expiryDate,
                  (v) => _model.updateRow(
                      'items', row.id, (r) => r.expiryDate = v),
                ),
              ),
          if (purchaseAcceptance) ...[
            const SizedBox(height: 12.48),
            Row(
              children: [
                Expanded(
                  child: _pillButton('扫码核对',
                      primary: false, onTap: _openScanVerify),
                ),
                const SizedBox(width: 10.4),
                Expanded(
                  child:
                      _pillButton('扫码录入', primary: true, onTap: _openScanAdd),
                ),
              ],
            ),
          ] else if (!locked) ...[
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
      pressedScale: ZxTheme.of(context).motion.pressButton,
      onTap: onTap,
      child: Container(
        height: _isCashierMode ? 42 : 44,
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
                fontSize: _isCashierMode ? 13 : 15,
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
    final isReceipt = _docKey == 'sale_receipt';
    final party = isReceipt
        ? (_model.value('customerName') ?? '').toString().trim()
        : (_model.value('supplierName') ?? '').toString().trim();
    final emptyText = party.isEmpty
        ? (isReceipt ? '选择客户后显示未结款单据与商品明细' : '选择供应商后显示未结款单据与商品明细')
        : '该往来单位暂无未结款单据';
    return _card(
      title: '关联单据',
      badge: '$checkedCount/${_verifiedDocs.length}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_verifiedDocs.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 35.36, horizontal: 16.64),
              child: Column(
                children: [
                  const ZxEsBoxIcon(size: 47.84),
                  const SizedBox(height: 12.48),
                  Text(
                    emptyText,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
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

  /// 收款单/付款单详情的商品明细来自其结算来源单据，不再显示“核销关联单据”。
  Widget _buildSettlementProductsCard() {
    final totalItems =
        _verifiedDocs.fold<int>(0, (sum, d) => sum + d.items.length);
    return _card(
      title: '商品明细',
      badge: '$totalItems 项',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_verifiedDocs.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12.48),
              child: Text(
                '该凭证未关联来源单据，暂无商品明细',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: ZxColors.gray500,
                ),
              ),
            )
          else
            for (var i = 0; i < _verifiedDocs.length; i++)
              Container(
                key: ValueKey('settlement-source-${_verifiedDocs[i].no}'),
                padding: const EdgeInsets.symmetric(vertical: 9.36),
                decoration: i == _verifiedDocs.length - 1
                    ? null
                    : const BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: ZxColors.gray100, width: 1),
                        ),
                      ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '来源单据 ${_verifiedDocs[i].no}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: ZxColors.gray600,
                            ),
                          ),
                        ),
                        Text(
                          _verifiedDocs[i].itemsLoaded
                              ? '${_verifiedDocs[i].items.length} 项'
                              : '加载中',
                          style: const TextStyle(
                            fontSize: 12,
                            color: ZxColors.gray400,
                          ),
                        ),
                      ],
                    ),
                    _buildVerifiedDocItems(_verifiedDocs[i]),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildVerifiedDocItems(_VerifiedDoc d) {
    if (d.itemsLoading || (!d.itemsLoaded && d.itemsError.isEmpty)) {
      return const Padding(
        padding: EdgeInsets.only(top: 8, bottom: 4),
        child: Text(
          '正在加载商品明细...',
          style: TextStyle(fontSize: 13, color: ZxColors.gray400),
        ),
      );
    }
    if (d.itemsError.isNotEmpty && d.items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: Text(
          d.itemsError,
          style: const TextStyle(fontSize: 13, color: ZxColors.gray500),
        ),
      );
    }
    if (d.items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 8, bottom: 4),
        child: Text(
          '该单据暂无商品明细',
          style: TextStyle(fontSize: 13, color: ZxColors.gray400),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        for (var i = 0; i < d.items.length; i++)
          _buildLinkedProductRow(d.items[i], last: i == d.items.length - 1),
      ],
    );
  }

  Widget _buildLinkedProductRow(ZxLineItem item, {required bool last}) {
    final name = item.productName.isNotEmpty
        ? item.productName
        : (item.skuName.isNotEmpty ? item.skuName : '未命名商品');
    final qty = zxFormatQty(
      item.inputQty > 0 ? item.inputQty : item.baseQty,
    );
    final unit = item.inputUnit.isNotEmpty
        ? item.inputUnit
        : (item.mainUnit.isNotEmpty ? item.mainUnit : item.baseUnit);
    final priceText =
        item.unitPrice > 0 ? '单价 ¥${zxFormatMoney(item.unitPrice)}' : '赠送';
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: EdgeInsets.only(
        left: 10.4,
        top: 2,
        bottom: last ? 2 : 7.28,
      ),
      decoration: const BoxDecoration(
        border: Border(
          left: BorderSide(color: Color(0xFFD7E2FA), width: 2),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: ZxColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (item.spec.trim().isNotEmpty) item.spec.trim(),
                    '$qty${unit.isEmpty ? '' : ' $unit'}',
                    priceText,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: ZxColors.gray400,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '¥${zxFormatMoney(item.amount)}',
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              fontFamily: 'monospace',
              color: ZxColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  /// 收银台选择客户后，自动带出其名下未结清单据。
  ///
  /// 收银台仍以当前零售商品为收款主体，这里只展示未结款单据事实，
  /// 不勾选、不混入本单金额，避免把历史应收误当成当前零售单收款。
  Widget _buildCashierPendingBillsCard() {
    return _card(
      title: '未结款单据',
      badge: '${_verifiedDocs.length} 笔',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < _verifiedDocs.length; i++)
            Container(
              key: ValueKey('cashier-pending-${_verifiedDocs[i].no}'),
              padding: const EdgeInsets.symmetric(vertical: 10.4),
              decoration: i == _verifiedDocs.length - 1
                  ? null
                  : const BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: ZxColors.gray100, width: 1),
                      ),
                    ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '销售单 ${_verifiedDocs[i].no}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.48,
                                color: ZxColors.gray400,
                              ),
                            ),
                            const SizedBox(height: 2.08),
                            const Text(
                              '未结清',
                              style: TextStyle(
                                fontSize: 12,
                                color: ZxColors.gray500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10.4),
                      Text(
                        _cashierMoney(_verifiedDocs[i].amount),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          fontFamily: 'monospace',
                          color: ZxColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  _buildVerifiedDocItems(_verifiedDocs[i]),
                ],
              ),
            ),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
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
                      style: const TextStyle(
                          fontSize: 12.48, color: ZxColors.gray400),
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
                  value: d.verifyAmount > 0
                      ? zxFormatEditable(d.verifyAmount)
                      : '',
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
                    hintStyle: const TextStyle(
                        fontSize: 13.52, color: ZxColors.gray300),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8.32, vertical: 0),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8.32),
                      borderSide: const BorderSide(
                          color: Color(0xFFE5E5E5), width: 0.57),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8.32),
                      borderSide: const BorderSide(
                          color: Color(0xFFE5E5E5), width: 0.57),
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
          _buildVerifiedDocItems(d),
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
                color: ZxTheme.of(context).surface.fieldBackground,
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
              child: _isSettlementDetail
                  ? Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        zxFormatMoney(zxToNumber(_receiptAmount)),
                        key: const ValueKey('settlement-amount-readonly'),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          fontFamily: 'monospace',
                          color: ZxColors.textPrimary,
                        ),
                      ),
                    )
                  : Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10.4),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: ZxTheme.of(context).surface.fieldBackground,
                        borderRadius: BorderRadius.circular(12.48),
                      ),
                      child: ZxBoundTextField(
                        key: const ValueKey('settlement-amount-input'),
                        value: _receiptAmount,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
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
                          hintStyle: const TextStyle(
                              fontSize: 15, color: ZxColors.gray300),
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
          if (_isSettlementDetail)
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _remark.trim().isEmpty ? '无备注' : _remark.trim(),
                key: const ValueKey('settlement-remark-readonly'),
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: _remark.trim().isEmpty
                      ? ZxColors.gray400
                      : ZxColors.textPrimary,
                ),
              ),
            )
          else
            ZxRemarkField(
              inputKey: const ValueKey('doc-remark-input'),
              value: _remark,
              enabled: !_saved && !_isBillLockedCashier,
              hintText: _isCashierMode ? '选填，可输入备注信息...' : '请输入备注信息（选填）',
              onChanged: (v) => setState(() => _remark = v),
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
                      enabled: !_saved,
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

  Widget _buildCashierSummaryCard() {
    final goods = _cashierGoodsAmount;
    final discount = _cashierDiscountAmount;
    final rounding = _cashierRoundAmount;
    final total = _cashierTotal;
    final locked = _cashierLocked;
    final mono = const TextStyle(
      fontSize: 13,
      fontFamily: 'monospace',
      fontWeight: FontWeight.w500,
      color: ZxColors.gray700,
    );
    Widget row(String label, Widget value, {bool topPadding = false}) {
      return Padding(
        padding: EdgeInsets.only(top: topPadding ? 6 : 7, bottom: 7),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 13, color: ZxColors.gray500),
            ),
            value,
          ],
        ),
      );
    }

    Widget compactInput({
      required Key key,
      required String value,
      required double width,
      required double height,
      required String hint,
      required ValueChanged<String> onChanged,
      bool blueBold = false,
    }) {
      final hintStyle = TextStyle(
        fontSize: blueBold ? 14 : 12,
        height: 1.0,
        fontFamily: 'monospace',
        fontWeight: blueBold ? FontWeight.w700 : FontWeight.w500,
        color: ZxColors.gray400,
      );
      return Container(
        width: width,
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: ZxTheme.of(context).surface.controlBackground,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: ZxColors.border),
        ),
        child: Stack(
          alignment: Alignment.centerRight,
          children: [
            if (value.isEmpty)
              IgnorePointer(
                child: Text(
                  hint,
                  maxLines: 1,
                  style: hintStyle,
                ),
              ),
            ZxBoundTextField(
              key: key,
              value: value,
              enabled: !locked,
              boxFill: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: blueBold ? 14 : 12,
                height: 1.0,
                fontFamily: 'monospace',
                fontWeight: blueBold ? FontWeight.w700 : FontWeight.w500,
                color: blueBold ? ZxColors.primary : ZxColors.textPrimary,
              ),
              decoration: const InputDecoration(),
              resetScrollOnChange: true,
              onChanged: onChanged,
            ),
          ],
        ),
      );
    }

    const roundModes = <(String, String)>[
      ('none', '不抹'),
      ('fen', '抹分'),
      ('jiao', '抹角'),
      ('both', '抹角分'),
    ];

    return _card(
      title: '收款信息',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row(
            '商品总额',
            Text(_cashierMoney(goods), style: mono),
          ),
          row(
            '优惠金额',
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '-${_cashierMoney(discount)}',
                  style: mono.copyWith(
                    color: ZxColors.danger,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 6),
                compactInput(
                  key: const ValueKey('cashier-discount-input'),
                  value: _discountAmount,
                  width: 64,
                  height: 28,
                  hint: '0',
                  onChanged: (v) => setState(() {
                    _discountAmount = v;
                    if (_isRetailCashier && _flowBillNo.isEmpty) {
                      _receiptAmount = zxFormatEditable(_cashierTotal);
                    }
                  }),
                ),
              ],
            ),
          ),
          row(
            '抹零',
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '-${_cashierMoney(rounding)}',
                  style: mono.copyWith(
                    color: ZxColors.danger,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 8),
                for (final m in roundModes) ...[
                  ZxPressable(
                    key: ValueKey('cashier-round-${m.$1}'),
                    pressedScale: ZxTheme.of(context).motion.pressChip,
                    onTap: locked
                        ? null
                        : () => setState(() {
                              _cashierRoundMode = m.$1;
                              if (_isRetailCashier && _flowBillNo.isEmpty) {
                                _receiptAmount =
                                    zxFormatEditable(_cashierTotal);
                              }
                            }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: _cashierRoundMode == m.$1
                            ? ZxColors.primarySoft
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: _cashierRoundMode == m.$1
                              ? const Color(0x332563EB)
                              : ZxColors.border,
                          width: 0.57,
                        ),
                      ),
                      child: Text(
                        m.$2,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: _cashierRoundMode == m.$1
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: _cashierRoundMode == m.$1
                              ? ZxColors.primary
                              : ZxColors.gray500,
                        ),
                      ),
                    ),
                  ),
                  if (m != roundModes.last) const SizedBox(width: 4),
                ],
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 4),
            child: Divider(height: 1, color: ZxColors.gray100),
          ),
          row(
            '实收金额',
            compactInput(
              key: const ValueKey('cashier-received-input'),
              value: _cashierReceived,
              width: 90,
              height: 32,
              hint: '0.00',
              blueBold: true,
              onChanged: (v) => setState(() => _cashierReceived = v),
            ),
          ),
          if (_paymentMethod == 'CASH')
            row(
              '找零',
              Text(
                _cashierMoney(_cashierChange),
                style: mono.copyWith(
                  color: const Color(0xFF059669),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  '应收金额',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: ZxColors.textPrimary,
                  ),
                ),
                Text(
                  _cashierMoney(total),
                  style: const TextStyle(
                    fontSize: 24,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    fontFamily: 'monospace',
                    color: ZxColors.primary,
                    letterSpacing: -0.5,
                  ),
                ),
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
      if (_isCashierMode) {
        final payable = _receivableAmount > 0
            ? _receivableAmount
            : (_model.goodsAmount() + tax);
        final paying = zxToNumber(_receiptAmount);
        final remaining =
            (payable - paying).clamp(0, double.infinity).toDouble();
        children.addAll([
          _amountRow('商品总额', '¥${zxFormatMoney(goods)}'),
          _amountRow('应收金额', '¥${zxFormatMoney(payable)}'),
          _amountRow('本次收款', '¥${zxFormatMoney(paying)}'),
          _sumDivider(),
          _amountRow(
            '待收金额',
            '¥${zxFormatMoney(remaining)}',
            total: true,
          ),
        ]);
      } else {
        final documentAmount =
            _isSettlementDetail ? zxToNumber(_receiptAmount) : _moneyDocTotal;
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
            '¥${zxFormatMoney(documentAmount)}',
            total: true,
          ),
        ]);
      }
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
              enabled: !_saved,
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
                      enabled: !_saved,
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
      fillColor: ZxTheme.of(context).surface.controlBackground,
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
    if (_submitting && _isCashierMode && action.primary) {
      return _paymentMethod == 'CREDIT' ? '挂账中...' : '收款中...';
    }
    if (!action.primary && !action.share && action.label == '保存') {
      return _saved ? '修改' : '保存';
    }
    if (_submitting) {
      switch (action.label) {
        case '仓库接单':
          return '接单中...';
        case '完成拣货':
          return '拣货中...';
        case '配送派单':
          return '派单中...';
        case '开始配送':
          return '配送中...';
        case '完成配送':
          return '送达中...';
        case '完成收款':
          return '收款中...';
        case '转销售单':
          return '转销售单中...';
        case '去收银台':
          return '正在前往收银台...';
        case '转入库单':
          return '转入库单中...';
        case '转付款单':
          return '转付款单中...';
        case '完成入库':
          return '入库中...';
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
    if (_isSettlementDetail) {
      return Padding(
        key: const ValueKey('settlement-detail-status-bar'),
        padding: EdgeInsets.fromLTRB(12.48, 0, 12.48, 12.48 + bottomInset),
        child: IgnorePointer(
          child: Container(
            height: 45,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(
                ZxTheme.of(context).spacing.buttonRadius,
              ),
              border: Border.all(color: const Color(0xFFA7F3D0), width: 0.57),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.check_circle,
                  size: 18,
                  color: Color(0xFF059669),
                ),
                const SizedBox(width: 6.24),
                Text(
                  _settlementStatusLabel,
                  key: const ValueKey('settlement-detail-status-text'),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF059669),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final actions = _activeActions;
    return Padding(
      padding: EdgeInsets.fromLTRB(12.48, 0, 12.48, 12.48 + bottomInset),
      child: Row(
        children: [
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(width: 8.32),
            Expanded(
              flex: _isCashierMode && actions[i].primary ? 2 : 1,
              child: _flashWrap(
                actions[i].primary ? 'primary' : 'btn-$i',
                KeyedSubtree(
                  key: actions[i].primary ? _primaryActionKey : null,
                  child: ZxPressable(
                    pressedScale: ZxTheme.of(context).motion.pressButton,
                    enabled: !_submitting,
                    onTap: () => _onActionTap(actions[i]),
                    child: Container(
                      height: 45,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 6.24),
                      decoration: BoxDecoration(
                        color: actions[i].primary
                            ? ZxColors.primary
                            : ((actions[i].share || actions[i].soft)
                                ? const Color(0xFFE6ECFD)
                                : ZxTheme.of(context)
                                    .surface
                                    .controlBackground),
                        borderRadius: BorderRadius.circular(
                          ZxTheme.of(context).spacing.buttonRadius,
                        ),
                        border: actions[i].primary
                            ? null
                            : Border.all(
                                color: (actions[i].share || actions[i].soft)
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
                                    : ((actions[i].share || actions[i].soft)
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
    if (_isReadOnlyDetail && _isSettlementDoc) return;
    if (_isCashierMode && _handleCashierAction(action)) return;
    if (_isOrderFlow) {
      if (action.share || action.label == '分享') {
        _openShareSheet();
        return;
      }
      final next = _orderFlowState.nextAction;
      if (next == null) {
        _toast('当前为只读详情，不支持修改');
        return;
      }
      unawaited(_runOrderFlowAction(next));
      return;
    }
    if (_isPurchaseOrderFlow) {
      if (action.share || action.label == '分享') {
        _openShareSheet();
        return;
      }
      final next = _purchaseFlowState.nextAction;
      if (next == null) {
        _toast('当前为只读详情，不支持修改');
        return;
      }
      unawaited(_runPurchaseFlowAction(next));
      return;
    }
    if (_isReadOnlyDetail) {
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
        final payload =
            ZxTradePayload.holdOrder(model: _model, remark: _remark);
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

  bool _handleCashierAction(ZxDocAction action) {
    if (action.share || action.label == '分享') {
      unawaited(_openShareSheet());
      return true;
    }
    switch (action.label) {
      case '下一单':
        unawaited(_cashierNextOrder());
        return true;
      case '挂单':
        unawaited(_cashierHoldOrder());
        return true;
      case '打印':
      case '打印小票':
        unawaited(_cashierPrint());
        return true;
    }
    if (action.primary) {
      unawaited(_openCashierPaymentDialog());
      return true;
    }
    return false;
  }

  Future<void> _cashierPrint() async {
    if (!_saved) {
      _toast('收款完成后可打印小票');
      return;
    }
    await _openQuickPrint();
  }

  Future<void> _cashierNextOrder() async {
    if (_submitting) return;
    if (_isSaleCashierFlow) {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        ZxPageRoute<void>(
          builder: (_) => const ZxDocPage(docKey: 'sale_receipt'),
        ),
      );
      return;
    }
    _resetCashierForNextOrder();
    final scroll = Scrollable.maybeOf(context);
    if (scroll != null) scroll.position.jumpTo(0);
  }

  void _resetCashierForNextOrder() {
    final storeName = (_model.value('storeName') ?? '').toString();
    final storeId = _selectedStoreId;
    _model.setRows('items', <ZxLineItem>[]);
    final nextLocalId = zxLocalDocs.newClientId(_cfg.formKey);
    _model.localId = nextLocalId;
    _model.setValue('clientId', nextLocalId);
    _model.setValue('customerId', '');
    _model.setValue('customerName', '');
    if (storeName.isNotEmpty) _model.setValue('storeName', storeName);
    setState(() {
      _localId = nextLocalId;
      _selectedStoreId = storeId;
      _orderDate = _today();
      _remark = '';
      _discountAmount = '0';
      _cashierRoundMode = 'none';
      _paymentMethod = 'WECHAT';
      _cashierReceived = '';
      _cashierCredit = false;
      _receiptAmount = '0';
      _flowBillNo = '';
      _sourceBill = '';
      _receivableAmount = 0;
      _unreceivedAmount = 0;
      _saved = false;
      _submitting = false;
      _submitAttempt = 0;
    });
    _toast('新的一单，开始收银');
  }

  Future<void> _cashierHoldOrder() async {
    if (_submitting) return;
    if (_saved) {
      _toast(
          _cashierCredit ? '已挂账单据不可修改，点底部「下一单」开始新单' : '已收款单据不可修改，点底部「下一单」开始新单');
      return;
    }
    if (_isSaleCashierFlow || _flowBillNo.isNotEmpty) {
      _toast('当前单据已建单，不能挂单');
      return;
    }
    if (_model.rows('items').isNotEmpty) {
      setState(() => _submitting = true);
      try {
        final payload =
            ZxTradePayload.holdOrder(model: _model, remark: _remark);
        final dispatch = await _dispatch(
          operation: 'draft',
          payload: payload,
          formKey: 'sale.create',
        );
        if (!mounted) return;
        setState(() => _submitting = false);
        if (dispatch == null) return;
        if (dispatch.isRejected) {
          _toast(_dispatchErrorText(dispatch, '挂单失败，请稍后重试'));
          return;
        }
        if (dispatch.isQueued) {
          _toastQueued(dispatch);
          return;
        }
        final holdNo = (dispatch.serverId ?? '').trim();
        _resetCashierForNextOrder();
        _toast(
          holdNo.isEmpty ? '已挂单，可接待下一位' : '已挂单（$holdNo），可接待下一位',
          success: true,
        );
      } on ZxApiException catch (e) {
        if (!mounted) return;
        setState(() => _submitting = false);
        if (e.isUnauthorized) {
          await _onUnauthorized();
          return;
        }
        _toast(e.userMessage.isNotEmpty ? e.userMessage : '挂单失败，请稍后重试');
      } catch (_) {
        if (!mounted) return;
        setState(() => _submitting = false);
        _toast('挂单失败，请稍后重试');
      }
      return;
    }

    List<Map<String, dynamic>> holds;
    try {
      holds = await _tradeApi.fetchHoldOrders();
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _onUnauthorized();
        return;
      }
      _toast(e.userMessage.isNotEmpty ? e.userMessage : '挂单加载失败，请稍后重试');
      return;
    } catch (_) {
      if (mounted) _toast('挂单加载失败，请稍后重试');
      return;
    }
    if (!mounted) return;
    if (holds.isEmpty) {
      _toast('没有可挂起的商品');
      return;
    }
    final picked = await showZxPickerSheet<Map<String, dynamic>>(
      context: context,
      title: '取回挂单',
      options: [
        for (final h in holds)
          ZxSheetOption<Map<String, dynamic>>(
            title: '${h['customerName'] ?? h['customer_name'] ?? '散客'} · '
                '${zxFormatCashierMoney(zxToNumber(h['amount']))}',
            subtitle:
                '${h['holdNo'] ?? h['hold_no'] ?? ''}  ${h['createdAt'] ?? h['created_at'] ?? ''}',
            value: h,
          ),
      ],
      emptyText: '暂无挂单',
    );
    if (picked == null || !mounted) return;
    final holdNo = (picked['holdNo'] ?? picked['hold_no'] ?? '').toString();
    if (holdNo.isEmpty) {
      _toast('挂单编号缺失');
      return;
    }
    try {
      final detail = await _tradeApi.restoreHoldOrder(holdNo);
      if (!mounted) return;
      final embedded = detail['payload'];
      final source =
          embedded is Map ? Map<String, dynamic>.from(embedded) : detail;
      final itemsRaw = (source['items'] is List
          ? source['items'] as List
          : (picked['items'] is List ? picked['items'] as List : const []));
      if (itemsRaw.isEmpty) {
        _toast('该挂单没有商品明细');
        return;
      }
      _model.setRows('items', <ZxLineItem>[]);
      for (final raw in itemsRaw) {
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw);
        final qty = zxToNumber(m['quantity'] ?? m['inputQty'] ?? 1);
        final price = zxToNumber(m['unitPrice'] ?? m['unit_price']);
        final name = (m['skuName'] ?? m['sku_name'] ?? '').toString();
        final row = ZxLineItem(
          id: '',
          skuId: (m['skuId'] ?? m['sku_id'] ?? '').toString(),
          skuName: name,
          productName: name,
          inputQty: qty > 0 ? qty : 1,
          unitPrice: price,
          amount: (m['subtotalAmount'] ?? m['subtotal_amount']) != null
              ? zxToNumber(m['subtotalAmount'] ?? m['subtotal_amount'])
              : price * (qty > 0 ? qty : 1),
        );
        _model.addRow('items', row);
      }
      setState(() {
        _model.setValue(
          'customerName',
          (source['customerName'] ?? source['customer_name'] ?? '').toString(),
        );
        _remark = (source['remark'] ?? '').toString();
        _paymentMethod = 'WECHAT';
      });
      _model.recalculateAll(silent: true);
      _toast('挂单已取回，继续收款', success: true);
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _onUnauthorized();
        return;
      }
      _toast(e.userMessage.isNotEmpty ? e.userMessage : '取回挂单失败，请稍后重试');
    } catch (_) {
      if (mounted) _toast('取回挂单失败，请稍后重试');
    }
  }

  Future<void> _loadPayQrCodes({VoidCallback? onChanged}) async {
    try {
      final codes = await ZxPayQrStore.read();
      if (!mounted) return;
      final nextWechat = codes['wechat'] ?? '';
      final nextAlipay = codes['alipay'] ?? '';
      final wechatChanged = nextWechat != _payQrWechat;
      final alipayChanged = nextAlipay != _payQrAlipay;
      if (wechatChanged || alipayChanged) {
        setState(() {
          _payQrWechat = nextWechat;
          _payQrAlipay = nextAlipay;
          if (wechatChanged) _payQrWechatDisplay = null;
          if (alipayChanged) _payQrAlipayDisplay = null;
        });
        onChanged?.call();
      }
      if (nextWechat.isNotEmpty &&
          (wechatChanged || _payQrWechatDisplay == null)) {
        unawaited(_decodePayQrDisplay(nextWechat).then((display) {
          if (!mounted || _payQrWechat != nextWechat) return;
          setState(() => _payQrWechatDisplay = display ?? Uint8List(0));
          onChanged?.call();
        }));
      }
      if (nextAlipay.isNotEmpty &&
          (alipayChanged || _payQrAlipayDisplay == null)) {
        unawaited(_decodePayQrDisplay(nextAlipay).then((display) {
          if (!mounted || _payQrAlipay != nextAlipay) return;
          setState(() => _payQrAlipayDisplay = display ?? Uint8List(0));
          onChanged?.call();
        }));
      }
    } catch (_) {
      // 收款码读取失败不阻断现金/银行卡/挂账收款；电子收款会在弹窗内提示先配置。
    }
  }

  Future<Uint8List?> _decodePayQrDisplay(String dataUrl) async {
    final raw = dataUrl.trim();
    if (raw.isEmpty) return null;
    try {
      final comma = raw.indexOf(',');
      final bytes = base64Decode(comma >= 0 ? raw.substring(comma + 1) : raw);
      if (bytes.isEmpty) return null;
      return await cropPaymentQrImage(bytes) ?? bytes;
    } catch (_) {
      return null;
    }
  }

  Widget? _buildPayQrPreview(String method) {
    final raw = method == 'WECHAT'
        ? _payQrWechat
        : method == 'ALIPAY'
            ? _payQrAlipay
            : '';
    final bytes = method == 'WECHAT'
        ? _payQrWechatDisplay
        : method == 'ALIPAY'
            ? _payQrAlipayDisplay
            : null;
    if (raw.isEmpty && (bytes == null || bytes.isEmpty)) return null;
    return Container(
      key: const ValueKey('cashier-payment-qr'),
      width: 220,
      height: 220,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ZxColors.border, width: 0.57),
        boxShadow: const [
          BoxShadow(
            color: Color(0x140F172A),
            blurRadius: 16,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: bytes == null
          ? const Center(
              child: Icon(
                Icons.qr_code_2,
                size: 64,
                color: ZxColors.gray300,
              ),
            )
          : bytes.isEmpty
              ? const Center(
                  child: Text(
                    '收款码图片无法显示，请重新上传',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: ZxColors.gray400),
                  ),
                )
              : Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  errorBuilder: (_, __, ___) => const Center(
                    child: Text(
                      '收款码图片无法显示，请重新上传',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: ZxColors.gray400),
                    ),
                  ),
                ),
    );
  }

  Future<void> _openCashierPaymentDialog() async {
    if (_submitting || _saved) return;
    final rows = _model.rows('items');
    if (rows.isEmpty) {
      _flashInvalid('products');
      _toast('请先添加商品');
      return;
    }
    final total = _cashierTotal;
    if (total <= 0) {
      _toast('应收金额为 0，无需收款');
      return;
    }
    StateSetter? refreshSheet;
    var sheetOpen = false;
    await _loadPayQrCodes(onChanged: () {
      if (sheetOpen && mounted) refreshSheet?.call(() {});
    });
    if (!mounted) return;
    final goods = _cashierGoodsAmount;
    final discount = _cashierDiscountAmount;
    final rounding = _cashierRoundAmount;
    final itemQty = rows.fold<double>(
      0,
      (sum, r) => sum + (r.inputQty > 0 ? r.inputQty : 1),
    );
    var method = _paymentMethod;
    // 对齐收银台原型：点「收款」先展示商户收款二维码，默认微信，
    // 现金/银行/挂账在码下方切换后再进入对应确认弹窗。
    if (method != 'WECHAT' && method != 'ALIPAY') {
      method = 'WECHAT';
    }
    var receivedText = _cashierReceived.trim().isEmpty
        ? zxFormatEditable(total)
        : _cashierReceived;
    sheetOpen = true;
    final choice = await showModalBottomSheet<_CashierPaymentChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.96,
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            refreshSheet = setSheetState;
            final isCash = method == 'CASH';
            final isCredit = method == 'CREDIT';
            final isQrMethod = method == 'WECHAT' || method == 'ALIPAY';
            final qrPreview = _buildPayQrPreview(method);
            final change = isCash
                ? (zxToNumber(receivedText) - total)
                    .clamp(0, double.infinity)
                    .toDouble()
                : 0.0;
            Widget infoRow(String label, Widget value, {bool strong = false}) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 13,
                        color: ZxColors.gray500,
                      ),
                    ),
                    const Spacer(),
                    value,
                  ],
                ),
              );
            }

            Widget valueText(String text,
                    {bool strong = false, Color? color}) =>
                Text(
                  text,
                  style: TextStyle(
                    fontSize: strong ? 17 : 13,
                    fontWeight: strong ? FontWeight.w700 : FontWeight.w600,
                    fontFamily: 'monospace',
                    color: color ?? ZxColors.textPrimary,
                  ),
                );

            const methods = <(String, String, IconData)>[
              ('CASH', '现金', Icons.payments_outlined),
              ('WECHAT', '微信支付', Icons.chat_bubble_outline),
              ('ALIPAY', '支付宝', Icons.account_balance_wallet_outlined),
              ('BANK_TRANSFER', '银行转账', Icons.account_balance_outlined),
              ('CREDIT', '挂账', Icons.receipt_long_outlined),
            ];
            final theme = ZxTheme.of(context);
            final customerLabel = _cashierCustomerText;

            Widget methodsRow() => Row(
                  children: [
                    for (var i = 0; i < methods.length; i++) ...[
                      Expanded(
                        child: GestureDetector(
                          key: ValueKey('cashier-method-${methods[i].$1}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            if (methods[i].$1 == 'CREDIT' &&
                                !_isRetailCashier) {
                              showZxToast(context, '当前单据已建单，不能改为挂账');
                              return;
                            }
                            setSheetState(() => method = methods[i].$1);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                vertical: 8, horizontal: 2),
                            decoration: BoxDecoration(
                              color: method == methods[i].$1
                                  ? ZxColors.primarySoft
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: method == methods[i].$1
                                    ? const Color(0x332563EB)
                                    : ZxColors.border,
                                width: 0.57,
                              ),
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  methods[i].$3,
                                  size: 18,
                                  color: method == methods[i].$1
                                      ? ZxColors.primary
                                      : ZxColors.gray500,
                                ),
                                const SizedBox(height: 4),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    methods[i].$2,
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: method == methods[i].$1
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: method == methods[i].$1
                                          ? ZxColors.primary
                                          : ZxColors.gray500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (i < methods.length - 1) const SizedBox(width: 6),
                    ],
                  ],
                );
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.96,
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: theme.card.background,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(20),
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Center(
                            child: Container(
                              width: 36,
                              height: 4,
                              decoration: BoxDecoration(
                                color: ZxColors.gray200,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Stack(
                            alignment: Alignment.center,
                            children: [
                              Text(
                                isCredit
                                    ? '挂账确认'
                                    : (isCash || method == 'BANK_TRANSFER'
                                        ? '收款确认'
                                        : '收款二维码'),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: ZxColors.textPrimary,
                                ),
                              ),
                              Align(
                                alignment: Alignment.centerRight,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => Navigator.of(context).pop(),
                                  child: const Padding(
                                    padding: EdgeInsets.all(6),
                                    child: Icon(Icons.close,
                                        size: 20, color: ZxColors.gray500),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (isQrMethod) ...[
                            Text(
                              zxFormatCashierMoney(total),
                              key: const ValueKey('cashier-qr-amount'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 38,
                                fontWeight: FontWeight.w800,
                                fontFamily: 'monospace',
                                color: ZxColors.textPrimary,
                                letterSpacing: 0.5,
                                height: 1.1,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Center(
                              child: qrPreview ??
                                  Container(
                                    key: const ValueKey(
                                        'cashier-payment-qr-empty'),
                                    width: 220,
                                    height: 220,
                                    padding: const EdgeInsets.all(16),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                          color: ZxColors.border, width: 0.57),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Color(0x140F172A),
                                          blurRadius: 16,
                                          offset: Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const Icon(Icons.qr_code_2,
                                            size: 64, color: ZxColors.gray200),
                                        const SizedBox(height: 12),
                                        Text(
                                          '尚未上传${_methodLabelOf(method)}收款码',
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: ZxColors.gray500,
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        GestureDetector(
                                          key: const ValueKey(
                                              'cashier-upload-qr-link'),
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () {
                                            Navigator.of(context).pop();
                                            unawaited(
                                              Navigator.of(this.context)
                                                  .pushNamed(
                                                '/hybrid/route?route=${Uri.encodeQueryComponent('pages-sub/admin/stores/stores')}',
                                              ),
                                            );
                                          },
                                          child: const Text(
                                            '去上传收款码 ›',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: ZxColors.primary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              '$customerLabel · ${_methodLabelOf(method)}收款码',
                              key: const ValueKey('cashier-qr-method-label'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: ZxColors.textSecondary,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: const BoxDecoration(
                                    color: ZxColors.primary,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    qrPreview != null
                                        ? '等待客户扫码支付 · 确认到账后完成收款'
                                        : '请先上传收款码再展示给客户扫码',
                                    key: const ValueKey('cashier-qr-tip'),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: ZxColors.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            methodsRow(),
                            const SizedBox(height: 14),
                            const Text(
                              '商户自有收款码 · 资金直接结算至商户账户\n请确认到账后再完成本单',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: ZxColors.gray400,
                                height: 1.9,
                              ),
                            ),
                          ] else ...[
                            Container(
                              key: const ValueKey('cashier-detail-view'),
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                              decoration: BoxDecoration(
                                color: ZxColors.gray50,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                children: [
                                  infoRow(
                                    '客户',
                                    valueText(customerLabel),
                                  ),
                                  infoRow(
                                    '商品',
                                    valueText(
                                      '${rows.length} 种 / ${zxFormatQty(itemQty)} 件',
                                    ),
                                  ),
                                  infoRow(
                                    '商品总额',
                                    valueText(zxFormatCashierMoney(goods)),
                                  ),
                                  infoRow(
                                    '优惠 + 抹零',
                                    valueText(
                                      '-${zxFormatCashierMoney(discount + rounding)}',
                                    ),
                                  ),
                                  infoRow(
                                    '收款方式',
                                    valueText(_methodLabelOf(method)),
                                  ),
                                  infoRow(
                                    '应收金额',
                                    valueText(
                                      zxFormatCashierMoney(total),
                                      strong: true,
                                      color: ZxColors.primary,
                                    ),
                                  ),
                                  if (isCash) ...[
                                    infoRow(
                                      '实收金额',
                                      SizedBox(
                                        width: 110,
                                        height: 34,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10),
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color:
                                                theme.surface.controlBackground,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                                color: ZxColors.border),
                                          ),
                                          child: ZxBoundTextField(
                                            key: const ValueKey(
                                                'cashier-dialog-received'),
                                            value: receivedText,
                                            boxFill: true,
                                            keyboardType: const TextInputType
                                                .numberWithOptions(
                                                decimal: true),
                                            textAlign: TextAlign.right,
                                            style: const TextStyle(
                                              fontSize: 15,
                                              height: 1.0,
                                              fontFamily: 'monospace',
                                              fontWeight: FontWeight.w700,
                                              color: ZxColors.textPrimary,
                                            ),
                                            decoration: const InputDecoration(),
                                            resetScrollOnChange: true,
                                            onChanged: (v) => setSheetState(
                                                () => receivedText = v),
                                          ),
                                        ),
                                      ),
                                    ),
                                    infoRow(
                                      '找零',
                                      valueText(
                                        zxFormatCashierMoney(change),
                                        color: const Color(0xFF059669),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            methodsRow(),
                            const SizedBox(height: 10),
                            Text(
                              isCredit ? '确认后将生成本单欠款，暂不登记收款。' : '请核对实收金额后确认收款。',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12,
                                color: ZxColors.gray400,
                                height: 1.5,
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: ZxPressable(
                                  onTap: () => Navigator.of(context).pop(),
                                  child: Container(
                                    height: 44,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: ZxColors.gray50,
                                      borderRadius: BorderRadius.circular(13),
                                      border:
                                          Border.all(color: ZxColors.border),
                                    ),
                                    child: const Text(
                                      '取消',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w500,
                                        color: ZxColors.gray600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 2,
                                child: ZxPressable(
                                  key: const ValueKey('cashier-confirm-pay'),
                                  onTap: () {
                                    if (isQrMethod && qrPreview == null) {
                                      showZxToast(context, '请先上传收款码');
                                      return;
                                    }
                                    if (isCash &&
                                        zxToNumber(receivedText) <
                                            total - 0.001) {
                                      showZxToast(context, '实收金额小于应收金额');
                                      return;
                                    }
                                    Navigator.of(context).pop(
                                      _CashierPaymentChoice(
                                        method: method,
                                        received: receivedText,
                                      ),
                                    );
                                  },
                                  child: Container(
                                    height: 44,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: ZxColors.primary,
                                      borderRadius: BorderRadius.circular(13),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Color(0x472563EB),
                                          blurRadius: 12,
                                          offset: Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: Text(
                                      isCredit
                                          ? '确认挂账'
                                          : (isQrMethod ? '确认已收款' : '确认收款'),
                                      style: const TextStyle(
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
    );
    sheetOpen = false;
    refreshSheet = null;
    if (choice == null || !mounted) return;
    setState(() {
      _paymentMethod = choice.method;
      _cashierReceived =
          choice.method == 'CREDIT' ? '' : choice.received.trim();
      _receiptAmount = zxFormatEditable(_cashierTotal);
    });
    if (_isRetailCashier) {
      await _submitRetailCashier(credit: choice.method == 'CREDIT');
    } else {
      await _submitPickupCashierPayment();
    }
  }

  String _methodLabelOf(String method) {
    switch (method) {
      case 'CASH':
        return '现金';
      case 'WECHAT':
        return '微信支付';
      case 'ALIPAY':
        return '支付宝';
      case 'BANK_TRANSFER':
      case 'TRANSFER':
        return '银行转账';
      case 'CREDIT':
        return '挂账';
      default:
        return '微信支付';
    }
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
        if (_isRetailCashier) {
          if (items.isEmpty) {
            _flashInvalid('products');
            return;
          }
          break;
        }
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
    if (_isReadOnlyDetail && _isSettlementDoc) return;
    Future<void>.delayed(ZxThemeCenter.tokens.motion.autoPop, () {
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
          writeoffError =
              e.userMessage.isNotEmpty ? e.userMessage : '核销失败，请稍后重试';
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
    // 供应商「查价/进货」与采购开单一律使用供应商批发价口径，不再展示/带入零售价。
    final selectionCustomerType = _isPurchaseFlow
        ? 'WHOLESALE'
        : (rawType.toUpperCase().contains('WHOLESALE') || rawType.contains('批发')
            ? 'WHOLESALE'
            : 'RETAIL');
    final picked =
        await Navigator.of(context).push<(List<ZxProduct>, List<int>)>(
      ZxPageRoute<(List<ZxProduct>, List<int>)>(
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
                ZxPageRoute<void>(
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
        product = ZxTradeProducts.enrich(
          product,
          detail,
          wholesale: _isPurchaseFlow,
        );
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
        preferWholesale: _isPurchaseFlow ? true : null,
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
    // 商品条码允许重复扫描：同一 SKU 再次扫到累加数量；仅追溯码保持严格去重。
    final scan = await zxCameraScan(
      hint: '开单连续录码',
      continuous: true,
      dedupe: false,
    );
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
          product = ZxTradeProducts.enrich(
            matched,
            detail,
            wholesale: _isPurchaseFlow,
          );
        } on ZxApiException catch (e) {
          if (e.isUnauthorized) {
            await _onUnauthorized();
            return;
          }
        } catch (_) {}
        if (!mounted) return;
        final row = _model.addScannedProduct(
          product,
          scannedCode: code,
          preferWholesale: _isPurchaseFlow ? true : null,
        );
        added.add(row.skuName.isEmpty ? row.skuId : row.skuName);
      } on ZxApiException catch (e) {
        if (e.isUnauthorized) {
          await _onUnauthorized();
          return;
        }
        errors
            .add(e.userMessage.isNotEmpty ? e.userMessage : '未找到条码 $code 对应商品');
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

  /// 采购验收「扫码核对」：只读匹配采购单已有明细，不修改商品与数量。
  Future<void> _openScanVerify() async {
    final scan = await zxCameraScan(
      hint: '采购验收扫码核对',
      continuous: true,
      dedupe: false,
    );
    if (!mounted) return;
    var codes = List<String>.from(scan.codes);
    if (codes.isEmpty) {
      if (scan.cancelled) return;
      if (scan.message.isNotEmpty) _toast(scan.message);
      final manual = await showZxScanSheet(context);
      if (!mounted || manual == null || manual.trim().isEmpty) return;
      codes = <String>[manual.trim()];
    }
    final checked = <String, int>{};
    final missing = <String>[];
    for (final code in codes) {
      try {
        final matched = await _shellApi.fetchProductByBarcode(code);
        if (!mounted) return;
        if (matched == null) {
          missing.add('采购单中未找到条码 $code');
          continue;
        }
        ZxLineItem? row;
        for (final item in _model.rows('items')) {
          if (item.skuId == matched.skuId.toString() ||
              item.barcode.trim() == code) {
            row = item;
            break;
          }
        }
        if (row == null) {
          missing.add(
              '「${matched.spuName.isNotEmpty ? matched.spuName : matched.skuName}」不在采购单中');
          continue;
        }
        checked[row.id] = (checked[row.id] ?? 0) + 1;
      } on ZxApiException catch (e) {
        if (e.isUnauthorized) {
          await _onUnauthorized();
          return;
        }
        missing.add(e.userMessage.isNotEmpty ? e.userMessage : '核对失败：$code');
      } catch (_) {
        missing.add('核对失败：$code');
      }
    }
    if (!mounted) return;
    final parts = <String>[];
    for (final entry in checked.entries) {
      final row = _model.rowById('items', entry.key);
      if (row == null) continue;
      final name = row.skuName.isNotEmpty ? row.skuName : row.productName;
      parts.add(
          '$name 已扫 ${entry.value} 次（单据 ${zxFormatQty(row.inputQty)}${row.inputUnit}）');
    }
    if (parts.isNotEmpty && missing.isEmpty) {
      _toast('采购验收核对：${parts.join('；')}', success: true);
    } else if (parts.isNotEmpty) {
      _toast('${parts.join('；')}；${missing.join('；')}');
    } else if (missing.isNotEmpty) {
      _toast(missing.join('；'));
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
        if (_isRetailCashier)
          const ZxSheetOption<ZxParty>(
            title: '散客',
            subtitle: '零售',
            meta: '默认',
            value: ZxParty(id: 0, name: '', type: 'RETAIL'),
          ),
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
      if (_isRetailCashier && picked.name.trim().isEmpty) {
        _model.setValue('customerType', 'RETAIL');
        _model.setValue('customerId', null);
        _model.setValue('customerName', '');
        setState(() {
          _verifiedDocs.clear();
          _receiptAmount = zxFormatEditable(_model.goodsAmount());
          _prepayDeduct = '';
        });
        return;
      }
      _model.setValue('customerType', picked.type);
      _model.setValue('customerId', picked.id);
      _model.setValue('customerName', picked.name);
      if (_docKey == 'sale_receipt') {
        setState(() {
          // 收银台和收款核销共用同一客户应收：切换客户即刷新其未结清单据。
          _refreshVerifiedDocsForParty();
          if (_isRetailCashier) {
            _receiptAmount = zxFormatEditable(_model.goodsAmount());
          } else {
            _receiptAmount = '0';
            _prepayDeduct = '';
          }
        });
        unawaited(_loadPendingDocItems());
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
        unawaited(_loadPendingDocItems());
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
      builder: (ctx, child) {
        final zxTheme = ZxTheme.of(ctx);
        return Theme(
          data: Theme.of(ctx).copyWith(
            colorScheme: ColorScheme.light(
              primary: ZxColors.primary,
              onPrimary: Colors.white,
              surface: zxTheme.surface.popoverBackground,
              onSurface: ZxColors.textPrimary,
            ),
            datePickerTheme: DatePickerThemeData(
              backgroundColor: zxTheme.surface.popoverBackground,
              surfaceTintColor: Colors.transparent,
            ),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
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
      transitionDuration: ZxThemeCenter.tokens.motion.modal,
      pageBuilder: (ctx, _, __) {
        var days = 182;
        var needCode = false;
        var allowConfirm = true;
        return Material(
          color: Colors.transparent,
          child: StatefulBuilder(
            builder: (sheetCtx, setSheetState) {
              return AnimatedPadding(
                duration: ZxThemeCenter.tokens.motion.micro,
                curve: ZxThemeCenter.tokens.motion.easeOut,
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
                    decoration: BoxDecoration(
                      color: ZxTheme.of(sheetCtx).surface.sheetBackground,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(
                          ZxTheme.of(sheetCtx).spacing.sheetRadius,
                        ),
                      ),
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
                                            color: ZxTheme.of(context)
                                                .surface
                                                .controlBackground,
                                            borderRadius: BorderRadius.circular(
                                              ZxTheme.of(context)
                                                  .spacing
                                                  .compactControlRadius,
                                            ),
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
                                      final msg =
                                          (result['message']?.toString() ?? '')
                                              .trim();
                                      _toast(msg.isNotEmpty ? msg : '系统分享失败');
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
      transitionBuilder: (context, anim, __, child) {
        final motion = ZxTheme.of(context).motion;
        final curved = CurvedAnimation(
          parent: anim,
          curve: motion.easeEnter,
          reverseCurve: motion.easeIn,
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
    final picked = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '打印',
      barrierColor: Colors.transparent,
      transitionDuration: ZxThemeCenter.tokens.motion.scroll,
      pageBuilder: (ctx, _, __) {
        final safeTop = MediaQuery.of(ctx).padding.top;
        void dismiss() {
          final route = ModalRoute.of(ctx);
          if (route?.isCurrent ?? false) Navigator.of(ctx).pop();
        }

        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                key: const ValueKey('quick-print-barrier'),
                behavior: HitTestBehavior.opaque,
                onTap: dismiss,
                child: const ColoredBox(color: Colors.transparent),
              ),
            ),
            Positioned(
              top: safeTop + 46,
              right: 10,
              child: Material(
                color: Colors.transparent,
                child: GestureDetector(
                  key: const ValueKey('quick-print-menu'),
                  behavior: HitTestBehavior.opaque,
                  // 点击菜单内外的空白区域均自动收起；菜单项由子手势优先处理。
                  onTap: dismiss,
                  child: Container(
                    width: 156,
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    decoration: BoxDecoration(
                      color: ZxTheme.of(context).surface.popoverBackground,
                      borderRadius: BorderRadius.circular(
                        ZxTheme.of(context).spacing.menuRadius,
                      ),
                      border: Border.all(color: ZxColors.black06),
                      boxShadow: ZxTheme.of(context).surface.popoverShadow,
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
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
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
              ),
            ),
          ],
        );
      },
      transitionBuilder: (context, anim, __, child) {
        final motion = ZxTheme.of(context).motion;
        final curved = CurvedAnimation(
          parent: anim,
          curve: motion.easeSpringSoft,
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
              'content': '${row.skuName.isEmpty ? row.productName : row.skuName}  '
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
      ..writeln(
          '商品金额：${ZxBusinessSettings.formatMoneyWithSymbol(_model.goodsAmount(), grouping: true, unsetMode: '2')}');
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

/// 收银台金额展示：带千分位与 ¥，小数位统一遵循全局业务设置。
String zxFormatCashierMoney(dynamic value) {
  return ZxBusinessSettings.formatMoneyWithSymbol(
    value,
    grouping: true,
    unsetMode: '2',
  );
}

class _SaleItemRow extends StatelessWidget {
  final ZxFormModel model;
  final ZxLineItem row;
  final bool last;
  final bool purchase;
  final bool cashier;
  final bool locked;
  final bool priceLocked;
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
    this.cashier = false,
    this.locked = false,
    this.priceLocked = false,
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
    final priceReadOnly = locked || priceLocked;
    final stockQty = row.availableQty;
    final stockUnit = row.mainUnit.isNotEmpty
        ? row.mainUnit
        : (row.baseUnit.isNotEmpty ? row.baseUnit : row.inputUnit);
    final specText = <String>[
      if (row.spec.trim().isNotEmpty) row.spec.trim(),
      if (cashier && stockQty != null)
        '库存${zxFormatQty(stockQty)}${stockUnit.isEmpty ? '' : stockUnit}',
    ].join(' · ');
    final priceFont = _zxFitFontSize(
      zxFormatEditable(row.unitPrice),
      52,
      weight: FontWeight.w600,
    );
    final content = Container(
      color: ZxTheme.of(context).surface.popoverBackground,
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
                              if (specText.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    specText,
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
                          cashier
                              ? zxFormatCashierMoney(row.amount)
                              : '¥${zxFormatMoney(row.amount)}',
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
                                key: ValueKey('sale-item-price-${row.id}'),
                                width: 56,
                                height: 29,
                                decoration: priceReadOnly
                                    ? null
                                    : BoxDecoration(
                                        color: ZxTheme.of(context)
                                            .surface
                                            .controlBackground,
                                        borderRadius: BorderRadius.circular(
                                          ZxTheme.of(context)
                                              .spacing
                                              .compactControlRadius,
                                        ),
                                        border:
                                            Border.all(color: ZxColors.border),
                                      ),
                                clipBehavior:
                                    priceReadOnly ? Clip.none : Clip.antiAlias,
                                child: ZxBoundTextField(
                                  key: ValueKey(
                                      'sale-item-price-input-${row.id}'),
                                  value: row.unitPrice,
                                  enabled: !priceReadOnly,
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
                                    if (priceReadOnly) return;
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
          // 进入真实拣货/采购验收/入库阶段时，即使服务端详情未携带商品能力标记，
          // 也必须保留追溯码录入与扫码入口；是否强制必录由 _ensureTraceComplete 按
          // trace_required 校验，不能因为可录入口消失而无法关联录入码。
          if (showTrace && (traceEditable || row.traceCodes.isNotEmpty)) ...[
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
        movementDuration: ZxTheme.of(context).motion.dismiss,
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
          color: ZxTheme.of(context).surface.controlBackground,
          border: Border.all(color: const Color(0xFFE5E5E5)),
          borderRadius: BorderRadius.circular(
            ZxTheme.of(context).spacing.compactControlRadius,
          ),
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
  final TextEditingController _draftCtrl = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    _draftCtrl.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (!_focusNode.hasFocus) _commitDraft();
  }

  bool _usedByOtherRow(String code) {
    for (final row in widget.model.rows('items')) {
      if (row.id != widget.row.id && row.traceCodes.contains(code)) {
        return true;
      }
    }
    return false;
  }

  bool _append(String raw, {bool notify = false}) {
    final code = raw.trim();
    if (code.isEmpty) return false;
    if (_usedByOtherRow(code)) {
      if (notify && mounted) {
        showZxToast(context, '追溯码已在其他商品中使用');
      }
      return false;
    }
    if (widget.row.traceCodes.contains(code)) {
      if (notify && mounted) {
        showZxToast(context, '追溯码已存在，已完成核对');
      }
      return false;
    }
    widget.model.updateRow('items', widget.row.id, (r) {
      if (!r.traceCodes.contains(code)) r.traceCodes.add(code);
    });
    return true;
  }

  void _commitDraft() {
    if (!widget.enabled) return;
    final code = _draftCtrl.text.trim();
    if (code.isEmpty) return;
    final added = _append(code, notify: true);
    _draftCtrl.clear();
    if (added && mounted) setState(() {});
  }

  Future<void> _scanEntry({required bool continuous}) async {
    final scan = await zxCameraScan(
      hint: continuous ? '追溯码连续扫码' : '扫码追溯码',
      continuous: continuous,
      // 追溯码一码一件，同一扫码会话内必须严格去重。
      dedupe: true,
    );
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
    var added = 0;
    for (final code in codes) {
      if (_append(code, notify: true)) added += 1;
    }
    if (!mounted || added == 0) return;
    setState(() {});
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

  Widget _traceAction({
    required Key key,
    required String label,
    required VoidCallback? onTap,
    bool showIcon = false,
  }) {
    final color = widget.enabled ? ZxColors.primary : ZxColors.gray400;
    return GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        height: 20,
        child: Opacity(
          opacity: widget.enabled ? 1 : 0.45,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (showIcon) ...[
                ZxScanIcon(size: 13, color: color),
                const SizedBox(width: 3),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  color: color,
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
    final input = ZxTraceInput(
      fieldKey: ValueKey('trace-input-${widget.row.id}'),
      controller: _draftCtrl,
      focusNode: _focusNode,
      hintText: codes.isNotEmpty ? '继续录入 / 扫码' : '录入 / 扫描追溯码',
      onSubmitted: (_) => _commitDraft(),
      onTapOutside: (_) => _commitDraft(),
    );
    final chipStrip = expanded
        ? Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (var i = 0; i < codes.length; i++) _chip(codes[i], i),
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
          );
    final scanAction = _traceAction(
      key: ValueKey('trace-scan-${widget.row.id}'),
      label: '扫码',
      showIcon: true,
      onTap: () => unawaited(_scanEntry(continuous: false)),
    );
    final expandArrow = codes.length > 1
        ? GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _expanded = !_expanded),
            child: SizedBox(
              width: 24,
              height: 27,
              child: Center(
                child: AnimatedRotation(
                  turns: expanded ? 0.5 : 0,
                  duration: ZxTheme.of(context).motion.base,
                  child: const Icon(
                    Icons.keyboard_arrow_down,
                    size: 16,
                    color: ZxColors.gray500,
                  ),
                ),
              ),
            ),
          )
        : const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 2),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F7F7),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: ZxColors.gray100, width: 1),
      ),
      child: codes.isEmpty
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: widget.enabled ? input : const SizedBox.shrink(),
                ),
                if (widget.enabled) ...[
                  const SizedBox(width: 8),
                  scanAction,
                ],
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: chipStrip),
                    if (codes.length > 1) ...[
                      const SizedBox(width: 2),
                      expandArrow,
                    ],
                  ],
                ),
                // 仅销售拣货、采购验收阶段展示可编辑录入框与扫码按钮。
                if (widget.enabled) ...[
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: input),
                      const SizedBox(width: 8),
                      scanAction,
                    ],
                  ),
                ],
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
        color: ZxTheme.of(context).surface.controlBackground,
        borderRadius: BorderRadius.circular(
          ZxTheme.of(context).spacing.pillRadius,
        ),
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
      duration: ZxThemeCenter.tokens.motion.orbit,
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
            pressedScale: ZxTheme.of(context).motion.pressIcon,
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
                duration: ZxTheme.of(context).motion.panel,
                switchInCurve: ZxTheme.of(context).motion.easeSpring,
                switchOutCurve: ZxTheme.of(context).motion.easeIn,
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
        duration: ZxTheme.of(context).motion.base,
        curve: ZxTheme.of(context).motion.easeOut,
        width: 42,
        height: 23,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: value ? ZxColors.primary : ZxColors.gray300,
          borderRadius: BorderRadius.circular(999),
        ),
        child: AnimatedAlign(
          duration: ZxTheme.of(context).motion.base,
          curve: ZxTheme.of(context).motion.easeOut,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 19,
            height: 19,
            decoration: BoxDecoration(
              color: ZxTheme.of(context).surface.knobBackground,
              shape: BoxShape.circle,
              boxShadow: ZxTheme.of(context).surface.controlShadow,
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
      duration: ZxThemeCenter.tokens.motion.enter,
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
    final theme = ZxTheme.of(context);
    final motion = theme.motion;
    return Container(
      margin: const EdgeInsets.fromLTRB(14.56, 8.32, 14.56, 0),
      padding: const EdgeInsets.all(5.2),
      decoration: BoxDecoration(
        color: theme.card.background,
        borderRadius: BorderRadius.circular(13.52),
        border: Border.all(color: const Color(0x0A000000), width: 0.57),
        boxShadow: theme.card.shadow,
      ),
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final t = motion.easeSpringSoft.transform(_ctrl.value);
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
                        pressedScale: i == widget.stage
                            ? ZxTheme.of(context).motion.pressSoft
                            : ZxTheme.of(context).motion.pressButton,
                        onTap: () => widget.onStepTap(i),
                        child: AnimatedContainer(
                          duration: motion.modal,
                          curve: motion.easeOut,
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
  double amount;
  final int refId;
  bool checked;
  double verifyAmount;
  List<ZxLineItem> items = <ZxLineItem>[];
  bool itemsLoaded = false;
  bool itemsLoading = false;
  String itemsError = '';

  _VerifiedDoc({
    required this.no,
    required this.amount,
    this.refId = 0,
    this.checked = false,
    this.verifyAmount = 0,
  });
}

class _CashierPaymentChoice {
  final String method;
  final String received;

  const _CashierPaymentChoice({
    required this.method,
    required this.received,
  });
}
