/// ZXForm 通用表单页（对齐 H5 `ZxFormSetPage.vue` / `ZxSaleCreate.vue`）
///
/// 一份模板 + 一份运行时模型 + 通用渲染层，覆盖：
///  销售开单 / 采购开单 / 采购入库 / 收款单 / 付款单 /
///  销售退货 / 采购退货 / 库存调整盘点 / 往来主档（客户/供应商）
///
/// 结构、字段顺序、按钮文案、选择弹层、状态徽标、底部操作栏均以 H5 真源为准。
/// 业务数据目前为纯原生主数据/草稿内存仓（不伪造服务端写入）。

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../form/form_controller.dart';
import '../form/form_definition.dart';
import '../form/form_templates.dart';
import 'zx_form_actions.dart';
import 'zx_form_field.dart';
import 'zx_form_line_items.dart';
import 'zx_form_primitives.dart';
import 'zx_form_sheets.dart';
import 'zx_theme.dart';

class ZxFormView extends StatefulWidget {
  final String formKey;
  final String? variant;
  final String? titleOverride;
  final VoidCallback? onBack;

  const ZxFormView({
    Key? key,
    required this.formKey,
    this.variant,
    this.titleOverride,
    this.onBack,
  }) : super(key: key);

  @override
  State<ZxFormView> createState() => _ZxFormViewState();
}

class _ZxFormViewState extends State<ZxFormView> {
  late ZxFormDefinition _definition;
  late ZxFormModel _model;
  String _localId = '';
  String _syncState = 'draft';
  String _syncMessage = '';
  String _billNo = '';
  String _errorCode = '';
  bool _offline = false;
  bool _submitting = false;
  int _pendingCount = 0;
  int _tick = 0;

  String get _title => widget.titleOverride ?? _definition.title;

  @override
  void initState() {
    super.initState();
    _initForm();
  }

  @override
  void didUpdateWidget(covariant ZxFormView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.formKey != widget.formKey ||
        oldWidget.variant != widget.variant ||
        oldWidget.titleOverride != widget.titleOverride) {
      _initForm();
    }
  }

  void _initForm() {
    _definition = resolveFormDefinition(widget.formKey, variant: widget.variant);
    _model = ZxFormModel(
      definition: _definition,
      tenantId: 'T001',
      localId: zxLocalDocs.newClientId(_definition.formKey),
    );
    _localId = _model.localId;
    _model.addListener(_onModelChanged);
    _resetSync();
  }

  void _resetSync() {
    _syncState = 'draft';
    _syncMessage = '';
    _billNo = '';
    _errorCode = '';
    _offline = false;
    _pendingCount = 0;
  }

  @override
  void dispose() {
    _model.removeListener(_onModelChanged);
    super.dispose();
  }

  void _onModelChanged() {
    if (mounted) setState(() => _tick++);
  }

  String _docTitle() {
    final name = (_model.value('name') ?? '').toString();
    final customer = (_model.value('customerName') ?? '').toString();
    final supplier = (_model.value('supplierName') ?? '').toString();
    final title = (_model.value('title') ?? '').toString();
    for (final v in [name, customer, supplier, title]) {
      if (v.isNotEmpty) return v;
    }
    return _title;
  }

  void _toast(String message, {bool success = false}) {
    if (!mounted) return;
    showZxToast(context, message, success: success);
  }

  ZxFormActions get _actions => ZxFormActions(
        onPicker: _openPicker,
        onAddProduct: _openProductPicker,
        onScanAdd: _openScanAdd,
        onScanField: _openScanField,
        onToast: _toast,
      );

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
              padding: const EdgeInsets.only(top: 8, bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_definition.formKey == 'sale.create') _buildStoreCard(),
                  if (_syncMessage.isNotEmpty) _buildStateBanner(),
                  if (_errorCode.isNotEmpty) _buildConflictSnapshot(),
                  ..._buildSections(context),
                  if (_billNo.isNotEmpty) _buildResultCard(),
                ],
              ),
            ),
          ),
          _buildBottomBar(context, bottom),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return SafeArea(
      top: true,
      bottom: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: const BoxDecoration(
          color: ZxColors.surface,
          border: Border(bottom: BorderSide(color: ZxColors.border, width: 1)),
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
                width: 32,
                height: 32,
                child: Icon(Icons.arrow_back_ios_new, size: 18, color: ZxColors.gray700),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: ZxColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 6),
            _buildStatusPill(),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusPill() {
    Color bg = ZxColors.background;
    String text = '草稿';
    if (_syncState == 'synced') {
      bg = ZxColors.primarySoft;
      text = '已同步';
    } else if (_syncState == 'failed' || _syncState == 'conflict') {
      bg = ZxColors.warningSoft;
      text = _syncState == 'conflict' ? '有冲突' : '同步失败';
    } else if (_syncState == 'queued' || _syncState == 'pending') {
      bg = ZxColors.warningSoft;
      text = '待同步';
    } else if (_model.itemCount > 0 ||
        (_model.value('name') ?? '').toString().isNotEmpty) {
      text = '未保存';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        maxLines: 1,
        style: const TextStyle(
          fontSize: 13,
          color: ZxColors.gray500,
        ),
      ),
    );
  }

  Widget _buildStoreCard() {
    final name = (_model.value('storeName') ?? '').toString();
    if (name.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(ZxRadius.md),
        boxShadow: [
          BoxShadow(
            color: ZxColors.black06.withValues(alpha: 0.6),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          const Text(
            '当前门店',
            style: TextStyle(fontSize: 13, color: ZxColors.gray500),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: ZxColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStateBanner() {
    final tone = _syncState == 'failed' || _syncState == 'conflict'
        ? ZxColors.dangerSoft
        : (_offline ? ZxColors.background : ZxColors.primarySoft);
    final border = _syncState == 'failed' || _syncState == 'conflict'
        ? ZxColors.danger
        : (_offline ? ZxColors.border : ZxColors.primary);
    final label = _syncState == 'synced'
        ? '已同步'
        : (_syncState == 'failed'
            ? '提交失败'
            : (_syncState == 'conflict'
                ? '存在冲突'
                : (_offline ? '离线中' : '待同步')));
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: tone,
        borderRadius: BorderRadius.circular(ZxRadius.md),
        border: Border.all(color: border, width: 1),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: ZxColors.textPrimary,
                  ),
                ),
                if (_syncMessage.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      _syncMessage,
                      style: const TextStyle(
                        fontSize: 13,
                        color: ZxColors.gray600,
                      ),
                    ),
                  ),
                if (_offline)
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Text(
                      '离线中',
                      style: TextStyle(fontSize: 13, color: ZxColors.gray400),
                    ),
                  ),
                if (_pendingCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '待同步 $_pendingCount 条',
                      style: const TextStyle(fontSize: 13, color: ZxColors.gray400),
                    ),
                  ),
              ],
            ),
          ),
          if (_syncState == 'failed' || _syncState == 'conflict' || _offline)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _retrySync,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: ZxColors.primary,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  '重试',
                  style: TextStyle(fontSize: 12, color: Colors.white),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildConflictSnapshot() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: ZxColors.warningSoft,
        borderRadius: BorderRadius.circular(ZxRadius.md),
      ),
      child: Text(
        '服务端快照：$_errorCode',
        style: const TextStyle(fontSize: 13, color: ZxColors.warning),
      ),
    );
  }

  List<Widget> _buildSections(BuildContext context) {
    final rs = _model.ruleState;
    final widgets = <Widget>[];
    for (var i = 0; i < _definition.sections.length; i++) {
      final section = _definition.sections[i];
      final fields = _model.visibleFieldsOf(section, rs);
      if (fields.isEmpty) continue;
      final content = <Widget>[];
      for (var j = 0; j < fields.length; j++) {
        final f = fields[j];
        final isLast = j == fields.length - 1;
        if (f.type == ZxFieldType.lineItems) {
          content.add(ZxFormLineItemsView(
            model: _model,
            field: f,
            editable: true,
            actions: _actions,
          ));
        } else {
          content.add(ZxFormFieldView(
            model: _model,
            field: f,
            editable: true,
            last: isLast,
            required: f.required || (rs.required[f.key] ?? false),
            disabled: rs.disabled[f.key] ?? false,
            actions: _actions,
          ));
        }
      }
      widgets.add(_ZxSectionCard(
        title: section.title,
        index: i,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: content,
        ),
      ));
    }
    return widgets;
  }

  Widget _buildResultCard() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: ZxColors.primarySoft,
        borderRadius: BorderRadius.circular(ZxRadius.md),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '已提交 $_title $_billNo',
              style: const TextStyle(fontSize: 15, color: ZxColors.primary),
            ),
          ),
          const Icon(Icons.check_circle, size: 18, color: ZxColors.primary),
        ],
      ),
    );
  }

  Widget _buildBottomBar(BuildContext context, double bottomInset) {
    final label = _submitting
        ? '提交中...'
        : (_offline ? '离线提交' : submitLabelFor(_definition, titleOverride: widget.titleOverride));
    final canTap = !_submitting;
    return Container(
      padding: EdgeInsets.fromLTRB(12, 8, 12, 8 + bottomInset),
      decoration: const BoxDecoration(
        color: ZxColors.surface,
        border: Border(top: BorderSide(color: ZxColors.border, width: 1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: ZxPressable(
              pressedScale: 0.97,
              enabled: canTap,
              onTap: canTap ? _saveDraft : null,
              child: Container(
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: ZxColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: ZxColors.border),
                ),
                child: const Text(
                  '保存',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: ZxColors.textPrimary,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ZxPressable(
              pressedScale: 0.97,
              enabled: canTap,
              onTap: canTap ? _submit : null,
              child: Opacity(
                opacity: canTap ? 1 : 0.5,
                child: Container(
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ZxColors.primary,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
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

  // ───────────────────────── 选择器 / 扫码 ─────────────────────────

  Future<void> _openProductPicker() async {
    final picked = await showZxPickerSheet<ZxProduct>(
      context: context,
      title: '选择商品',
      searchable: true,
      searchPlaceholder: '搜索商品名/条码/规格',
      emptyText: '没有匹配的商品',
      options: [
        for (final p in zxDemoProducts)
          ZxSheetOption<ZxProduct>(
            title: p.spuName.isNotEmpty ? p.spuName : p.skuName,
            subtitle: [p.spec, p.mainUnit.isNotEmpty ? '主单位 ${p.mainUnit}' : '']
                .where((e) => e.isNotEmpty)
                .join(' '),
            meta: '¥${zxFormatMoney(p.retailPrice)} · 库${zxFormatQty(p.availableQty)}',
            value: p,
          ),
      ],
    );
    if (picked != null) {
      final row = _model.addProduct(picked);
      setState(() {
        _syncState = 'draft';
        _syncMessage = '';
        _billNo = '';
      });
      _toast('已添加 ${row.skuName.isEmpty ? row.skuId : row.skuName}', success: true);
    }
  }

  Future<void> _openScanAdd() async {
    final code = await showZxScanSheet(context);
    if (code == null || code.trim().isEmpty) return;
    final product = _model.findProductByBarcode(code);
    if (product == null) {
      _toast('未找到条码 $code 对应商品');
      return;
    }
    final row = _model.addProduct(product);
    _toast('扫码添加 ${row.skuName.isEmpty ? row.skuId : row.skuName}', success: true);
  }

  Future<void> _openScanField(String key) async {
    final code = await showZxScanSheet(context);
    if (code == null || code.trim().isEmpty) return;
    _model.setValue(key, code.trim());
  }

  Future<void> _openPicker(String action) async {
    switch (action) {
      case 'customer-picker':
      case 'pick-customer':
        await _pickParty(
          title: '选择客户',
          options: zxDemoCustomers,
          apply: (party) {
            _model.setValue('customerId', party.id);
            _model.setValue('customerName', party.name);
          },
        );
        break;
      case 'pick-supplier':
        await _pickParty(
          title: '选择供应商',
          options: zxDemoSuppliers,
          apply: (party) {
            _model.setValue('supplierId', party.id);
            _model.setValue('supplierName', party.name);
          },
        );
        break;
      case 'pick-store':
        await _pickParty(
          title: '选择门店',
          options: zxDemoStores,
          apply: (party) {
            _model.setValue('storeId', party.id);
            _model.setValue('storeName', party.name);
          },
        );
        break;
      case 'pick-return-reason':
        final reason = await showZxPickerSheet<String>(
          context: context,
          title: '退货原因',
          options: [
            for (final r in zxDemoReturnReasons)
              ZxSheetOption<String>(title: r, value: r),
          ],
          emptyText: '暂无退货原因',
          maxHeightFactor: 0.6,
        );
        if (reason != null) _model.setValue('returnReason', reason);
        break;
      default:
        _toast('选择器 $action 待接入');
    }
  }

  Future<void> _pickParty({
    required String title,
    required List<ZxParty> options,
    required void Function(ZxParty) apply,
  }) async {
    final picked = await showZxPickerSheet<ZxParty>(
      context: context,
      title: title,
      searchable: true,
      searchPlaceholder: '搜索$title名称/手机号',
      emptyText: '未加载到$title',
      options: [
        for (final p in options)
          ZxSheetOption<ZxParty>(
            title: p.name,
            subtitle: p.mobile.isNotEmpty ? p.mobile : p.type,
            meta: '选择',
            value: p,
          ),
      ],
    );
    if (picked != null) apply(picked);
  }

  void _saveDraft() {
    final doc = zxLocalDocs.save(
      formKey: _definition.formKey,
      clientId: _localId,
      values: _model.snapshotValues(),
      rows: _model.rows('items'),
      title: _docTitle(),
      status: 'draft',
      billNo: _billNo,
      errorCode: _errorCode,
    );
    _localId = doc.clientId;
    _model.setValue('clientId', doc.clientId);
    setState(() {
      _syncState = 'draft';
      _syncMessage = '';
      _tick++;
    });
    _toast('已保存草稿', success: true);
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final result = _model.validate();
    setState(() => _tick++);
    if (!result.valid) {
      _toast(result.firstError.isEmpty ? '请检查表单填写' : result.firstError);
      return;
    }
    setState(() => _submitting = true);
    await Future<void>.delayed(const Duration(milliseconds: 240));
    if (!mounted) return;
    final billNo = zxLocalDocs.newBillNo(_definition.formKey);
    final doc = zxLocalDocs.save(
      formKey: _definition.formKey,
      clientId: _localId,
      values: _model.snapshotValues(),
      rows: _model.rows('items'),
      title: _docTitle(),
      status: 'synced',
      billNo: billNo,
    );
    _localId = doc.clientId;
    _model.setValue('clientId', doc.clientId);
    setState(() {
      _submitting = false;
      _syncState = 'synced';
      _syncMessage = '已生成正式单号 $billNo';
      _billNo = billNo;
      _errorCode = '';
      _offline = false;
      _tick++;
    });
    _toast('已提交', success: true);
  }

  void _retrySync() {
    setState(() {
      _offline = false;
      _syncState = 'draft';
      _syncMessage = '';
      _errorCode = '';
      _pendingCount = 0;
    });
    _toast('已重置同步状态，可重新提交');
  }
}

/// 分区卡片：对齐 H5 `.zxf-section`（白底圆角描边卡 + 17px 700 标题，无蓝色竖条）。
class _ZxSectionCard extends StatelessWidget {
  final String title;
  final int index;
  final Widget child;

  const _ZxSectionCard({
    required this.title,
    required this.index,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return _ZxCardIn(
      index: index,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: ZxColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: ZxColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: ZxColors.textPrimary,
                  ),
                ),
              ),
            child,
          ],
        ),
      ),
    );
  }
}

/// H5 `zxCardIn`：280ms 上浮 8px + 30ms 错峰；opacity .35→1。
class _ZxCardIn extends StatefulWidget {
  final Widget child;
  final int index;

  const _ZxCardIn({required this.child, this.index = 0});

  @override
  State<_ZxCardIn> createState() => _ZxCardInState();
}

class _ZxCardInState extends State<_ZxCardIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: ZxMotion.enter),
    );
    final delay = math.min(widget.index, 8) * ZxMotion.stagger;
    Future<void>.delayed(Duration(milliseconds: delay), () {
      if (mounted) _ctrl.forward();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: _ctrl, curve: ZxMotion.easeEnter);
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
