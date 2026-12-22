/// 四大开单页页面级渲染（对齐 H5 `pages/sales/create-sale.vue` 真源）
///
/// 不是通用 ZXForm 的自动分区：本页按 docKey 条件渲染图标行、商品明细、
/// 待核销、金额汇总、三按钮底栏；字段/文案/按钮/颜色/间距逐字对齐 H5。

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../form/doc_config.dart';
import '../form/form_controller.dart';
import '../form/form_templates.dart';
import '../pages/zx_main_shell.dart' show ZxProductsPage;
import 'zx_form_field.dart';
import 'zx_form_primitives.dart';
import 'zx_form_sheets.dart';
import 'zx_theme.dart';

class ZxDocPage extends StatefulWidget {
  final String docKey;
  final VoidCallback? onBack;

  const ZxDocPage({
    Key? key,
    required this.docKey,
    this.onBack,
  }) : super(key: key);

  @override
  State<ZxDocPage> createState() => _ZxDocPageState();
}

class _ZxDocPageState extends State<ZxDocPage> {
  late ZxDocConfig _cfg;
  late ZxFormModel _model;
  String _localId = '';
  bool _saved = false;
  String _orderStatus = 'pending';
  String _sourceBill = '';
  String _paymentMethod = 'CASH';
  String _deliveryMethod = '送货上门';
  bool _deliveryOpen = false;
  String _orderDate = '';
  String _deliveryDate = '';
  String _returnReason = '';
  String _receiptAmount = '';
  String _remark = '';
  bool _taxIncluded = false;
  String _taxRate = '';
  String _deposit = '';
  String _shipping = '';
  String _logisticsNo = '';
  String _batchNo = '';
  String _expiryDate = '';
  String _invoiceStatus = 'pending';
  String _prepayDeduct = '';
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void didUpdateWidget(covariant ZxDocPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.docKey != widget.docKey) _init();
  }

  void _init() {
    _cfg = resolveDocConfig(widget.docKey);
    _model = ZxFormModel(
      definition: resolveFormDefinition(_cfg.formKey),
      tenantId: 'T001',
      localId: zxLocalDocs.newClientId(_cfg.formKey),
    );
    _localId = _model.localId;
    _model.addListener(_onModelChanged);
    _saved = false;
    _orderStatus = 'pending';
    _sourceBill = '';
    _paymentMethod = 'CASH';
    _deliveryMethod = '送货上门';
    _deliveryOpen = false;
    _orderDate = _today();
    _deliveryDate = '';
    _returnReason = '';
    _receiptAmount = '';
    _remark = '';
    _taxIncluded = false;
    _taxRate = '';
    _deposit = '';
    _shipping = '';
    _logisticsNo = '';
    _batchNo = '';
    _expiryDate = '';
    _invoiceStatus = 'pending';
    _prepayDeduct = '';
  }

  @override
  void dispose() {
    _model.removeListener(_onModelChanged);
    super.dispose();
  }

  void _onModelChanged() {
    if (mounted) setState(() {});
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
    final bottom = MediaQuery.of(context).padding.bottom;
    return Scaffold(
      backgroundColor: ZxColors.background,
      body: Column(
        children: [
          _buildHeader(context),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 90),
              child: IgnorePointer(
                ignoring: _saved,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_cfg.showStore) _buildStoreCard(),
                    if (_cfg.showReturnHeader) _buildReturnHeader(),
                    if (_cfg.showSourceBill) _buildSourceBillCard(),
                    if (_cfg.showReceiptCustomer) _buildReceiptCustomerCard(),
                    if (_cfg.showPayment) _buildPaymentCard(),
                    if (_cfg.showSupplier ||
                        _cfg.showCustomer ||
                        _cfg.showDelivery ||
                        _cfg.showOrderDate ||
                        _cfg.showDeliveryDate)
                      _buildInfoCard(),
                    if (_cfg.showBatch) _buildBatchCard(),
                    if (_cfg.showProducts) _buildProductsCard(),
                    if (_cfg.showVerify) _buildVerifyCard(),
                    if (_cfg.showAmount) _buildAmountCard(),
                    if (_cfg.showRemark) _buildRemarkCard(),
                    if (_cfg.showTax) _buildTaxCard(),
                    _buildSummaryCard(),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
          ),
          _buildBottomBar(bottom),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return SafeArea(
      top: true,
      bottom: false,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: const BoxDecoration(
          color: ZxColors.surface,
          boxShadow: [
            BoxShadow(
                color: Color(0x0A000000), blurRadius: 4, offset: Offset(0, 1)),
          ],
        ),
        child: Row(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (widget.onBack != null) {
                  widget.onBack!();
                } else if (Navigator.of(context).canPop()) {
                  Navigator.of(context).pop();
                }
              },
              child: const SizedBox(
                width: 34,
                height: 44,
                child: Icon(Icons.arrow_back_ios_new,
                    size: 18, color: ZxColors.gray700),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _cfg.title,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: ZxColors.textPrimary,
                  letterSpacing: -0.3,
                ),
              ),
            ),
            _buildStatusPill(),
            const SizedBox(width: 4),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _openQuickPrint,
              child: const SizedBox(
                width: 34,
                height: 44,
                child: Icon(Icons.more_vert, size: 18, color: ZxColors.gray700),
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
    if (widget.docKey == 'sale_order' || widget.docKey == 'pur_order') {
      docLabel = _orderStatus == 'confirmed' ? '已确认' : '待确认';
    } else if (widget.docKey == 'sale_return' ||
        widget.docKey == 'pur_return') {
      docLabel = '待退款';
    }
    return docLabel.isEmpty ? editLabel : '$docLabel · $editLabel';
  }

  Widget _buildStatusPill() {
    final saved = _saved;
    final fg = saved ? const Color(0xFF059669) : const Color(0xFFEA580C);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: saved ? const Color(0xFFECFDF5) : const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: fg,
            ),
          ),
          const SizedBox(width: 5),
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
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ZxColors.cardBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
          BoxShadow(
            color: Color(0x0D000000),
            blurRadius: 4,
            offset: Offset(0, 1),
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
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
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
            const SizedBox(height: 12),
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
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [ZxColors.primary, ZxColors.primaryActive],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
              color: ZxColors.primary250, blurRadius: 18, offset: Offset(0, 6)),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.storefront, size: 18, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  '当前门店',
                  style: TextStyle(fontSize: 13, color: Colors.white),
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
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          const Text('›', style: TextStyle(fontSize: 19, color: Colors.white)),
        ],
      ),
    );
  }

  Widget _buildReturnHeader() {
    return _card(
      title: null,
      child: Column(
        children: [
          _linkBox('关联原单：${_sourceBill.isEmpty ? '请选择' : _sourceBill}',
              () => _pickSourceBill()),
          _infoRow(
            icon: Icons.description_outlined,
            label: '退货原因',
            value: _returnReason.isEmpty ? '请选择' : _returnReason,
            placeholder: _returnReason.isEmpty,
            onTap: () => _pickReturnReason(),
          ),
          _infoRow(
            icon: Icons.storefront_outlined,
            label: '退货仓库',
            value: (_model.value('storeName') ?? '默认门店').toString(),
            placeholder: false,
            onTap: () => _pickStore(),
          ),
        ],
      ),
    );
  }

  Widget _linkBox(String text, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        margin: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(
          color: ZxColors.primarySoft.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Icon(Icons.insert_drive_file_outlined,
                  size: 18, color: ZxColors.primary),
            ),
            Expanded(
                child: Text(text,
                    style: const TextStyle(
                        fontSize: 15, color: ZxColors.textPrimary))),
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: Text('›',
                  style: TextStyle(fontSize: 19, color: ZxColors.gray300)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSourceBillCard() {
    return _card(
      title: null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _cfg.sourceBillLabel,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: ZxColors.gray700,
            ),
          ),
          const SizedBox(height: 8),
          _qcCell(
            _sourceBill.isEmpty ? '请选择' : _sourceBill,
            placeholder: _sourceBill.isEmpty,
            onTap: _pickSourceBill,
          ),
        ],
      ),
    );
  }

  Widget _buildReceiptCustomerCard() {
    final customer = (_model.value('customerName') ?? '').toString();
    return _card(
      title: null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _cfg.receiptCustomerLabel,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: ZxColors.gray700,
            ),
          ),
          const SizedBox(height: 8),
          _qcCell(
            customer.isEmpty ? '请选择客户' : customer,
            placeholder: customer.isEmpty,
            onTap: _pickCustomer,
          ),
        ],
      ),
    );
  }

  Widget _qcCell(String text,
      {required bool placeholder, required VoidCallback onTap}) {
    return ZxPressable(
      pressedScale: 0.99,
      onTap: onTap,
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: ZxColors.background,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  color: placeholder ? ZxColors.gray300 : ZxColors.textPrimary,
                ),
              ),
            ),
            const Text(
              '▾',
              style: TextStyle(fontSize: 13, color: ZxColors.gray400),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentCard() {
    return _card(
      title: null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _cfg.paymentLabel,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: ZxColors.gray700,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final opt in kPaymentOptions)
                ZxPressable(
                  pressedScale: 0.94,
                  onTap: () => setState(() => _paymentMethod = opt.value),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: ZxMotion.micro),
                    curve: ZxMotion.easeOut,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
                    decoration: BoxDecoration(
                      color: _paymentMethod == opt.value
                          ? ZxColors.primarySoft
                          : ZxColors.gray50,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: _paymentMethod == opt.value
                            ? ZxColors.primary250
                            : ZxColors.gray100,
                      ),
                    ),
                    child: Text(
                      opt.label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: _paymentMethod == opt.value
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: _paymentMethod == opt.value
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
    );
  }

  Widget _buildDeliveryMenu() {
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ZxColors.gray100),
        boxShadow: const [
          BoxShadow(
              color: Color(0x0F000000), blurRadius: 8, offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        children: [
          for (final opt in kDeliveryOptions)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() {
                _deliveryMethod = opt;
                _deliveryOpen = false;
              }),
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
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
                          fontSize: 15,
                          fontWeight: opt == _deliveryMethod
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: opt == _deliveryMethod
                              ? ZxColors.primary
                              : ZxColors.textPrimary,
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
    final received = _invoiceStatus == 'received';
    return _card(
      title: null,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: const BoxDecoration(
              border:
                  Border(bottom: BorderSide(color: ZxColors.gray100, width: 1)),
            ),
            child: Row(
              children: [
                const SizedBox(
                  width: 82,
                  child: Text(
                    '批次号',
                    style: TextStyle(fontSize: 15, color: ZxColors.textPrimary),
                  ),
                ),
                Expanded(
                  child: ZxBoundTextField(
                    value: _batchNo,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 15,
                      fontFamily: 'monospace',
                      color: ZxColors.textPrimary,
                    ),
                    onChanged: (v) => setState(() => _batchNo = v),
                    decoration: const InputDecoration(
                      isDense: true,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      hintText: '录入批次号',
                      hintStyle:
                          TextStyle(fontSize: 15, color: ZxColors.gray300),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
              ],
            ),
          ),
          InkWell(
            onTap: () => _pickDate((v) => setState(() => _expiryDate = v)),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 13),
              decoration: const BoxDecoration(
                border: Border(
                    bottom: BorderSide(color: ZxColors.gray100, width: 1)),
              ),
              child: Row(
                children: [
                  const SizedBox(
                    width: 82,
                    child: Text(
                      '有效期至',
                      style:
                          TextStyle(fontSize: 15, color: ZxColors.textPrimary),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      _expiryDate.isEmpty ? '请选择' : _expiryDate,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 15,
                        color: _expiryDate.isEmpty
                            ? ZxColors.gray300
                            : ZxColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                const SizedBox(
                  width: 82,
                  child: Text(
                    '到票状态',
                    style: TextStyle(fontSize: 15, color: ZxColors.textPrimary),
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(
                    () => _invoiceStatus = received ? 'pending' : 'received',
                  ),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: received
                          ? const Color(0xFFECFDF5)
                          : const Color(0xFFFFF7ED),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      received ? '已到票' : '待到票',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: received
                            ? const Color(0xFF059669)
                            : const Color(0xFFEA580C),
                      ),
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

  Widget _buildInfoCard() {
    final rows = <Widget>[];
    if (_cfg.showSupplier) {
      final supplier = (_model.value('supplierName') ?? '').toString();
      rows.add(_infoRow(
        icon: Icons.people_outline,
        label: '供应商',
        value: supplier.isEmpty ? '请选择供应商' : supplier,
        placeholder: supplier.isEmpty,
        onTap: _pickSupplier,
      ));
    }
    if (_cfg.showCustomer) {
      final customer = (_model.value('customerName') ?? '').toString();
      rows.add(_infoRow(
        icon: Icons.people_outline,
        label: '客户',
        value: customer.isEmpty
            ? (widget.docKey == 'sale_order' || widget.docKey == 'sale_ticket'
                ? '散客'
                : '请选择客户')
            : customer,
        placeholder: customer.isEmpty &&
            widget.docKey != 'sale_order' &&
            widget.docKey != 'sale_ticket',
        onTap: _pickCustomer,
      ));
    }
    if (_cfg.showDelivery) {
      rows.add(_infoRow(
        icon: Icons.local_shipping_outlined,
        label: '配送方式',
        value: _deliveryMethod,
        placeholder: false,
        onTap: () => setState(() => _deliveryOpen = !_deliveryOpen),
      ));
      if (_deliveryOpen) rows.add(_buildDeliveryMenu());
    }
    if (_cfg.showOrderDate) {
      rows.add(_infoRow(
        icon: Icons.calendar_today_outlined,
        label: _cfg.orderDateLabel,
        value: _orderDate,
        placeholder: false,
        onTap: () => _pickDate((v) => setState(() => _orderDate = v)),
      ));
    }
    if (_cfg.showDeliveryDate) {
      rows.add(_infoRow(
        icon: Icons.event_available_outlined,
        label: _cfg.deliveryDateLabel,
        value: _deliveryDate.isEmpty ? '请选择' : _deliveryDate,
        placeholder: _deliveryDate.isEmpty,
        onTap: () => _pickDate((v) => setState(() => _deliveryDate = v)),
      ));
    }
    return _card(title: null, child: Column(children: rows));
  }

  Widget _infoRow({
    required IconData icon,
    required String label,
    required String value,
    required bool placeholder,
    required VoidCallback onTap,
  }) {
    return ZxPressable(
      pressedScale: 0.99,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: ZxColors.gray100, width: 1)),
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ZxColors.primarySoft,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 16, color: ZxColors.primary),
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
                  fontWeight: FontWeight.w500,
                  color: placeholder ? ZxColors.gray300 : ZxColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 4),
            const Text('›',
                style: TextStyle(fontSize: 19, color: ZxColors.gray300)),
          ],
        ),
      ),
    );
  }

  Widget _buildProductsCard() {
    final rows = _model.rows('items');
    return _card(
      title: '商品明细',
      badge: '${rows.length} 种',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Column(
                children: [
                  const Icon(Icons.inventory_2_outlined,
                      size: 46, color: ZxColors.gray300),
                  const SizedBox(height: 6),
                  const Text('暂无商品',
                      style: TextStyle(fontSize: 15, color: ZxColors.gray500)),
                  const SizedBox(height: 3),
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
                onPickUnit: () => _pickRowUnit(row),
              ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _pillButton('添加商品',
                    primary: true, onTap: _openProductPicker),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _pillButton('扫码', primary: false, onTap: _openScanAdd),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pillButton(String label,
      {required bool primary, required VoidCallback onTap}) {
    final fg = primary ? ZxColors.primary : ZxColors.gray600;
    return ZxPressable(
      onTap: onTap,
      child: Container(
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: primary ? ZxColors.primarySoft : ZxColors.gray50,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: primary ? ZxColors.primary250 : ZxColors.border,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (primary)
              Icon(Icons.add, size: 16, color: fg)
            else
              ZxScanIcon(size: 15, color: fg),
            const SizedBox(width: 5),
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
    return _card(
      title: '待核销单据',
      badge: '0/0',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Column(
              children: [
                Icon(Icons.inventory_2_outlined,
                    size: 46, color: ZxColors.gray300),
                SizedBox(height: 6),
                Text(
                  '暂无可核销单据',
                  style: TextStyle(fontSize: 15, color: ZxColors.gray500),
                ),
              ],
            ),
          ),
          if (widget.docKey == 'pur_payment')
            Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: const BoxDecoration(
                border:
                    Border(top: BorderSide(color: ZxColors.gray100, width: 1)),
              ),
              child: Row(
                children: [
                  const SizedBox(
                    width: 82,
                    child: Text(
                      '预付款抵扣',
                      style:
                          TextStyle(fontSize: 15, color: ZxColors.textPrimary),
                    ),
                  ),
                  Expanded(
                    child: ZxBoundTextField(
                      value: _prepayDeduct,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 15,
                        fontFamily: 'monospace',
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
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAmountCard() {
    return _card(
      title: null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _cfg.amountLabel,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: ZxColors.gray700,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Text(
                '¥',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                  color: ZxColors.primary,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SizedBox(
                  height: 38,
                  child: ZxBoundTextField(
                    value: _receiptAmount,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      fontFamily: 'monospace',
                      color: ZxColors.textPrimary,
                    ),
                    onChanged: (v) => setState(() => _receiptAmount = v),
                    decoration: _smallInputDeco('请输入收款金额'),
                  ),
                ),
              ),
            ],
          ),
        ],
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
            height: 80,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: ZxColors.background,
              borderRadius: BorderRadius.circular(8),
            ),
            child: ZxBoundTextField(
              value: _remark,
              maxLines: 4,
              style: const TextStyle(fontSize: 15, color: ZxColors.gray700),
              onChanged: (v) => setState(() => _remark = v),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: '请输入备注信息（选填）',
                hintStyle: TextStyle(fontSize: 15, color: ZxColors.gray300),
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
          Row(
            children: [
              const Text('是否含税',
                  style: TextStyle(fontSize: 13, color: ZxColors.gray500)),
              const Spacer(),
              Text(
                _taxIncluded ? '含税' : '不含税',
                style: TextStyle(
                  fontSize: 13,
                  color: _taxIncluded ? ZxColors.primary : ZxColors.gray500,
                ),
              ),
              const SizedBox(width: 8),
              ZxToggleSwitch(
                value: _taxIncluded,
                onChanged: (v) => setState(() => _taxIncluded = v),
              ),
            ],
          ),
          if (_taxIncluded) ...[
            const Divider(height: 1, color: ZxColors.gray100),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('税率',
                    style: TextStyle(fontSize: 13, color: ZxColors.gray500)),
                const SizedBox(width: 12),
                SizedBox(
                  width: 60,
                  height: 28,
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
                    decoration: _smallInputDeco(''),
                    onChanged: (v) => setState(() => _taxRate = v),
                  ),
                ),
                const SizedBox(width: 6),
                const Text('%',
                    style: TextStyle(fontSize: 13, color: ZxColors.gray500)),
              ],
            ),
          ],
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
        _amountRow('待核销总额', zxFormatMoney(0)),
        _amountRow('本次核销', zxFormatMoney(0)),
        if (widget.docKey == 'pur_payment')
          _amountRow(
            '预付款抵扣',
            '-${zxFormatMoney(zxToNumber(_prepayDeduct))}',
            labelRed: true,
            valueRed: true,
          ),
        _sumDivider(),
        _amountRow(
          widget.docKey == 'sale_receipt' ? '实收金额' : '实付金额',
          zxFormatMoney(zxToNumber(_receiptAmount)),
          total: true,
        ),
      ]);
    } else if (mode == 'sale_order') {
      children.add(_amountRow('商品总额', zxFormatMoney(goods)));
      if (_taxIncluded) {
        children.add(_amountRow('税额', zxFormatMoney(tax)));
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
        children.add(_editableTextRow(
          '物流单号',
          _logisticsNo,
          '录入/扫描物流单号',
          (v) => setState(() => _logisticsNo = v),
        ));
      }
      final total = goods + tax + (isLogistics ? zxToNumber(_shipping) : 0);
      children.add(_amountRow(
        '剩余尾款',
        zxFormatMoney((total - zxToNumber(_deposit)).clamp(0, double.infinity)),
        total: true,
      ));
    } else if (mode == 'pur_order') {
      children.add(_amountRow('商品总额', zxFormatMoney(goods)));
      if (_taxIncluded) {
        children.add(_amountRow('税额', zxFormatMoney(tax)));
      }
      children.add(_sumDivider());
      children.add(_editableAmountRow(
          '定金金额', _deposit, (v) => setState(() => _deposit = v)));
      final total = goods + tax;
      children.add(_amountRow(
        '剩余尾款',
        zxFormatMoney((total - zxToNumber(_deposit)).clamp(0, double.infinity)),
        total: true,
      ));
    } else if (mode == 'sale_ticket') {
      children.add(_amountRow('商品总额', zxFormatMoney(goods)));
      if (_taxIncluded) {
        children.add(_amountRow('税额', zxFormatMoney(tax)));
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
        ));
      }
      children.add(_amountRow(
        '应收金额',
        zxFormatMoney(goods + tax + (isLogistics ? zxToNumber(_shipping) : 0)),
        total: true,
      ));
    } else if (mode == 'pur_inbound') {
      children.add(_amountRow('商品总额', zxFormatMoney(goods)));
      if (_taxIncluded) {
        children.add(_amountRow('税额', zxFormatMoney(tax)));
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
        zxFormatMoney(goods + tax + zxToNumber(_shipping)),
        total: true,
        red: true,
      ));
    } else {
      // return: 销售退货 应收金额 / 采购退货 应付金额
      final isPurchase = _cfg.docMain == 'purchase';
      children.add(_amountRow('商品总额', zxFormatMoney(goods)));
      children.add(_sumDivider());
      children.add(_amountRow(
        isPurchase ? '应付金额' : '应收金额',
        zxFormatMoney(goods),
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: total ? 14 : 15,
              fontWeight: total ? FontWeight.w600 : FontWeight.w400,
              color: labelRed
                  ? ZxColors.danger
                  : (total ? ZxColors.textPrimary : ZxColors.gray500),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: total ? 26 : 15,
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
              fontSize: 15,
              color: labelOrange ? ZxColors.warning : ZxColors.gray500,
            ),
          ),
          SizedBox(
            width: 110,
            height: 30,
            child: ZxBoundTextField(
              value: value,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 15,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w500,
                color: ZxColors.gray700,
              ),
              decoration: _smallInputDeco('0.00'),
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }

  Widget _editableTextRow(
      String label, String value, String hint, ValueChanged<String> onChanged) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 15, color: ZxColors.gray500)),
          SizedBox(
            width: 180,
            height: 30,
            child: ZxBoundTextField(
              value: value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 15, color: ZxColors.gray700),
              decoration: _smallInputDeco(hint),
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _smallInputDeco(String hint) {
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
    final actions = _cfg.actions;
    return Container(
      padding: EdgeInsets.fromLTRB(12, 6, 12, 12 + bottomInset),
      color: Colors.transparent,
      child: Row(
        children: [
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              flex: actions[i].primary ? 2 : 1,
              child: ZxPressable(
                pressedScale: 0.96,
                enabled: !_submitting,
                onTap: () => _onActionTap(actions[i]),
                child: Opacity(
                  opacity: _submitting ? 0.5 : 1,
                  child: Container(
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: actions[i].primary
                          ? ZxColors.primary
                          : (actions[i].share
                              ? const Color(0x1F2563EB)
                              : ZxColors.surface),
                      borderRadius: BorderRadius.circular(16),
                      border: actions[i].primary
                          ? null
                          : Border.all(
                              color: actions[i].share
                                  ? const Color(0x3D2563EB)
                                  : ZxColors.border,
                            ),
                      boxShadow: actions[i].primary
                          ? const [
                              BoxShadow(
                                color: ZxColors.primary250,
                                blurRadius: 12,
                                offset: Offset(0, 4),
                              ),
                            ]
                          : null,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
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
                        if (actions[i].needsSaved) ...[
                          const SizedBox(width: 6),
                          const Icon(Icons.arrow_forward,
                              size: 14, color: Colors.white),
                        ],
                      ],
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

  bool get _isReturnDoc =>
      widget.docKey == 'sale_return' || widget.docKey == 'pur_return';

  void _onActionTap(ZxDocAction action) {
    if (_submitting) return;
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

  void _handleDraft() {
    if ((widget.docKey == 'sale_order' || widget.docKey == 'pur_inbound') &&
        _model.rows('items').isEmpty) {
      _toast('请先添加商品');
      return;
    }
    _saveDraft();
    setState(() => _saved = true);
    if (widget.docKey == 'sale_order' || widget.docKey == 'pur_inbound') {
      final holdNo = 'HD${DateTime.now().millisecondsSinceEpoch % 100000000}';
      _toast('已暂存（$holdNo）', success: true);
    } else {
      _toast('已暂存草稿', success: true);
    }
  }

  String _primaryToast() {
    switch (widget.docKey) {
      case 'sale_order':
        return '已转销售单';
      case 'sale_ticket':
        return '销售单已创建，已转收款单';
      case 'pur_order':
        return '采购订单已创建，已转入库单';
      case 'pur_inbound':
        return '已确认入库，已转付款单';
      case 'sale_receipt':
        return '已确认收款';
      case 'pur_payment':
        return '已确认付款';
      case 'sale_return':
      case 'pur_return':
        return '已提交退货';
    }
    return '提交成功';
  }

  Future<void> _handlePrimary(ZxDocAction action) async {
    final items = _model.rows('items');
    final supplier = (_model.value('supplierName') ?? '').toString();
    final customer = (_model.value('customerName') ?? '').toString();
    switch (widget.docKey) {
      case 'sale_order':
      case 'sale_ticket':
        if (items.isEmpty) {
          _toast('请至少添加一个商品');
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
    setState(() => _submitting = true);
    await Future<void>.delayed(const Duration(milliseconds: 240));
    if (!mounted) return;
    _saveDraft(status: 'synced');
    setState(() {
      _submitting = false;
      _saved = true;
      if (widget.docKey == 'sale_order' || widget.docKey == 'pur_order') {
        _orderStatus = 'confirmed';
      }
    });
    _toast(_primaryToast(), success: true);
    Future<void>.delayed(const Duration(milliseconds: 1500), () {
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    });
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
        ..['expiryDate'] = _expiryDate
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
    // H5 create-sale.vue openProductPicker → 导航到 /pages/products/product-select
    // （即 products.vue 的 selectionMode），选择后一次性回填所选商品与数量。
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => ZxProductsPage(
          onNavigate: (_) {},
          selectionMode: true,
          onConfirm: (products, qtys) {
            for (var i = 0; i < products.length; i++) {
              _model.addProduct(products[i], qty: qtys[i].toDouble());
            }
            Navigator.of(ctx).pop();
            _toast('已添加 ${products.length} 种商品', success: true);
          },
        ),
      ),
    );
  }

  Future<void> _openScanAdd() async {
    final code = await showZxScanSheet(context);
    if (code == null || code.trim().isEmpty) return;
    final product = _model.findProductByBarcode(code.trim());
    if (product == null) {
      _toast('未找到条码 $code 对应商品');
      return;
    }
    _model.addProduct(product);
    _toast('扫码添加 ${product.skuName}', success: true);
  }

  Future<void> _pickCustomer() async {
    final picked = await showZxPickerSheet<ZxParty>(
      context: context,
      title: '选择客户',
      searchable: true,
      searchPlaceholder: '搜索客户名称/手机号',
      options: [
        for (final p in kDocCustomers)
          ZxSheetOption<ZxParty>(
            title: p.name,
            subtitle: p.mobile.isNotEmpty ? p.mobile : p.type,
            meta: p.type == 'WHOLESALE' ? '批发' : '零售',
            value: p,
          ),
      ],
      emptyText: '暂无客户',
    );
    if (picked != null) {
      _model.setValue('customerId', picked.id);
      _model.setValue('customerName', picked.name);
    }
  }

  Future<void> _pickSupplier() async {
    final picked = await showZxPickerSheet<ZxParty>(
      context: context,
      title: '选择供应商',
      searchable: true,
      searchPlaceholder: '搜索供应商名称/手机号',
      options: [
        for (final p in kDocSuppliers)
          ZxSheetOption<ZxParty>(
            title: p.name,
            subtitle: p.mobile.isNotEmpty ? p.mobile : p.type,
            meta: '选择',
            value: p,
          ),
      ],
      emptyText: '未加载到供应商',
    );
    if (picked != null) {
      _model.setValue('supplierId', picked.id);
      _model.setValue('supplierName', picked.name);
    }
  }

  Future<void> _pickStore() async {
    final picked = await showZxPickerSheet<ZxParty>(
      context: context,
      title: '选择门店',
      searchable: false,
      options: [
        for (final p in zxDemoStores)
          ZxSheetOption<ZxParty>(title: p.name, meta: '选择', value: p),
      ],
      emptyText: '未加载到门店',
    );
    if (picked != null) {
      _model.setValue('storeId', picked.id);
      _model.setValue('storeName', picked.name);
    }
  }

  Future<void> _pickSourceBill() async {
    final picked = await showZxPickerSheet<String>(
      context: context,
      title: _cfg.sourceBillLabel,
      options: [
        ZxSheetOption<String>(
            title: 'XS202612220001 ¥1360.00', value: 'XS202612220001'),
        ZxSheetOption<String>(
            title: 'XS202612210008 ¥880.00', value: 'XS202612210008'),
      ],
      maxHeightFactor: 0.6,
    );
    if (picked != null) setState(() => _sourceBill = picked);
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

  Future<void> _pickDate(ValueChanged<String> onPick) async {
    final initial = DateTime.tryParse(_orderDate) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(initial.year - 5),
      lastDate: DateTime(initial.year + 5),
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

  Future<void> _pickRowUnit(ZxLineItem row) async {
    if (row.units.isEmpty) return;
    final picked = await showZxPickerSheet<String>(
      context: context,
      title: '选择单位',
      options: [
        for (final u in row.units)
          ZxSheetOption<String>(
            title: u.name,
            subtitle: zxUnitRelationText(
              u,
              row.mainUnit.isNotEmpty ? row.mainUnit : row.inputUnit,
              row.units,
            ),
            meta: u.name == row.inputUnit ? '当前' : '',
            value: u.name,
          ),
      ],
      maxHeightFactor: 0.6,
    );
    if (picked != null) {
      _model.updateRow('items', row.id, (r) => r.inputUnit = picked);
    }
  }

  Future<void> _openShareSheet() async {
    final items = _model.rows('items');
    final link = items.isNotEmpty
        ? 'https://zxform.zxql.cn/share/${widget.docKey}?amount=${_model.goodsAmount().toStringAsFixed(2)}&items=${items.length}'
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
                                        borderRadius: BorderRadius.circular(10),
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
                                      borderRadius: BorderRadius.circular(10),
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
                                  const SizedBox(height: 4),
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
                                    title: '允许客户在线确认',
                                    desc: '客户确认后单据更新为「客户已确认」',
                                    value: allowConfirm,
                                    onChanged: (v) =>
                                        setSheetState(() => allowConfirm = v),
                                  ),
                                  const SizedBox(height: 4),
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
                                    desc: '设置客户在微信里看到的卡片标题、描述与图标',
                                    onTap: () => _toast('微信分享卡片设置待接入'),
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
                                    desc: '调起微信或系统分享面板，发送客户可直接打开的在线单据',
                                    onTap: () => _toast('系统分享能力待接入'),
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
    required VoidCallback onTap,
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
    _toast('$label能力待接入设备打印服务');
  }
}

class _SaleItemRow extends StatelessWidget {
  final ZxFormModel model;
  final ZxLineItem row;
  final bool last;
  final bool purchase;
  final VoidCallback onPickUnit;

  const _SaleItemRow({
    required this.model,
    required this.row,
    required this.last,
    required this.purchase,
    required this.onPickUnit,
  });

  static const List<Color> _tints = [
    Color(0xFFEEF2FF),
    Color(0xFFE0F2FE),
    Color(0xFFECFDF5),
    Color(0xFFFFF7ED),
    Color(0xFFFDF2F8),
    Color(0xFFF5F3FF),
  ];
  static const List<Color> _tintFg = [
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
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(
                bottom: BorderSide(color: ZxColors.gray100, width: 1)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _tints[idx],
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              letter,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w400,
                color: _tintFg[idx],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        product,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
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
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          '赠送',
                          style:
                              TextStyle(fontSize: 13, color: Color(0xFFB45309)),
                        ),
                      ),
                    const SizedBox(width: 6),
                    Text(
                      zxFormatMoney(row.amount),
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w400,
                        fontFamily: 'monospace',
                        color: purchase ? ZxColors.danger : ZxColors.primary,
                      ),
                    ),
                  ],
                ),
                if (row.spec.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      row.spec,
                      style: const TextStyle(
                          fontSize: 13, color: ZxColors.gray400),
                    ),
                  ),
                const SizedBox(height: 9),
                Row(
                  children: [
                    const Text('单价',
                        style:
                            TextStyle(fontSize: 13, color: ZxColors.gray400)),
                    const SizedBox(width: 3),
                    SizedBox(
                      width: 58,
                      height: 26,
                      child: ZxBoundTextField(
                        value: row.unitPrice,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 15,
                          fontFamily: 'monospace',
                          color: ZxColors.textPrimary,
                        ),
                        decoration: _rowDeco(''),
                        onChanged: (v) {
                          final price = v.trim().isEmpty ? 0.0 : zxToNumber(v);
                          model.updateRow('items', row.id, (r) {
                            r.unitPrice = price;
                            r.priceManual = true;
                            r.isGift = price == 0;
                          });
                        },
                      ),
                    ),
                    Text(
                      '/${row.mainUnit.isNotEmpty ? row.mainUnit : row.inputUnit}',
                      style: const TextStyle(
                          fontSize: 13, color: ZxColors.gray400),
                    ),
                    const Spacer(),
                    _QtyCapsule(model: model, row: row),
                    const SizedBox(width: 7),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onPickUnit,
                      child: Container(
                        height: 26,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: ZxColors.primarySoft,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(color: ZxColors.primary250),
                        ),
                        child: Text(
                          row.inputUnit.isEmpty ? '单位' : row.inputUnit,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: ZxColors.primary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _rowDeco(String hint) {
    return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: ZxColors.background,
      hintText: hint,
      contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: ZxColors.primary, width: 1.2),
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
    return Container(
      height: 26,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: ZxColors.border),
      ),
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
              width: 26,
              height: 24,
              child: Center(
                child: Text(
                  '−',
                  style: TextStyle(
                    fontSize: 17,
                    height: 1,
                    color:
                        row.inputQty <= 1 ? ZxColors.gray300 : ZxColors.gray600,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 32,
            height: 24,
            child: ZxBoundTextField(
              value: row.inputQty,
              textAlign: TextAlign.center,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                fontFamily: 'monospace',
                color: ZxColors.textPrimary,
              ),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
              ),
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
              width: 26,
              height: 24,
              child: Center(
                child: Text('+',
                    style: TextStyle(
                        fontSize: 17, height: 1, color: ZxColors.gray600)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
