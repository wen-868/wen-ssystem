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
import '../api/zx_api_client.dart';
import '../api/zx_shell_api.dart';
import '../sync/sync_service.dart';
import 'zx_camera_scan.dart';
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
  final SyncService? syncService;

  const ZxFormView({
    Key? key,
    required this.formKey,
    this.variant,
    this.titleOverride,
    this.onBack,
    this.syncService,
  }) : super(key: key);

  @override
  State<ZxFormView> createState() => _ZxFormViewState();
}

class _ZxFormViewState extends State<ZxFormView> {
  late ZxFormDefinition _definition;
  late ZxFormModel _model;
  String _localId = '';
  String _syncState = 'draft'; // 内部状态：draft/pending/synced/failed
  String _billNo = '';
  String _errorCode = '';
  bool _submitting = false;
  int _tick = 0;

  SyncService get _syncService => widget.syncService ?? ZxSyncBootstrap.instance;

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
    _billNo = '';
    _errorCode = '';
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
                  // 同步状态仅内部记录，不向客户页面展示。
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
    if (_syncState == 'submitted' || _syncState == 'synced') {
      bg = ZxColors.primarySoft;
      text = '已提交';
    } else if (_syncState == 'failed' || _syncState == 'conflict') {
      bg = ZxColors.warningSoft;
      text = '提交失败';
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

  // 同步状态/冲突快照不在客户页面展示（内部诊断走日志/队列）。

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
        : submitLabelFor(_definition, titleOverride: widget.titleOverride);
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
          _billNo = '';
      });
      _toast('已添加 ${row.skuName.isEmpty ? row.skuId : row.skuName}', success: true);
    }
  }

  Future<void> _openScanAdd() async {
    // 库存调整/盘点等通用表单：相机预览连续录码；优先用真实 by-barcode 数据，查不到再退回本地商品表。
    final scan = await zxCameraScan(hint: '连续扫码添加商品', continuous: true);
    if (!mounted) return;
    var codes = List<String>.from(scan.codes);
    if (codes.isEmpty) {
      if (scan.cancelled) return;
      final manual = await showZxScanSheet(context);
      if (!mounted || manual == null || manual.trim().isEmpty) return;
      codes = <String>[manual.trim()];
    }
    final api = ZxShellApi(client: ZxSyncBootstrap.runtime.apiClient);
    final added = <String>[];
    final errors = <String>[];
    for (final code in codes) {
      ZxProduct? remote;
      try {
        remote = await api.fetchProductByBarcode(code);
      } on ZxApiException catch (e) {
        errors.add(e.userMessage.isNotEmpty ? e.userMessage : '条码查询失败：$code');
      } catch (_) {
        errors.add('条码查询失败：$code');
      }
      if (!mounted) return;
      final product = remote ?? _model.findProductByBarcode(code);
      if (product == null) {
        errors.add('未找到条码 $code 对应商品');
        continue;
      }
      final row = _model.addProduct(product);
      setState(() {
        _syncState = 'draft';
        _billNo = '';
      });
      added.add(row.skuName.isEmpty ? row.skuId.toString() : row.skuName);
    }
    if (!mounted) return;
    if (added.isNotEmpty && errors.isEmpty) {
      _toast(
        added.length == 1 ? '扫码添加 ${added.first}' : '连续扫码添加 ${added.length} 项：${added.join('、')}',
        success: true,
      );
    } else if (added.isNotEmpty) {
      _toast('已扫码添加 ${added.length} 项；${errors.join('；')}');
    } else if (errors.isNotEmpty) {
      _toast(errors.join('；'));
    }
  }

  Future<void> _openScanField(String key) async {
    final scan = await zxCameraScan(hint: '扫码录入', continuous: false);
    if (!mounted) return;
    var code = scan.codes.isNotEmpty ? scan.codes.first : null;
    if (code == null) {
      if (scan.cancelled) return;
      code = await showZxScanSheet(context);
      if (!mounted || code == null || code.trim().isEmpty) return;
    }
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

    final idem = zxLocalDocs.stableIdempotencyKey(
      formKey: _definition.formKey,
      clientId: _localId,
      operation: 'submit',
    );
    final payload = <String, dynamic>{
      'formKey': _definition.formKey,
      'clientId': _localId,
      'idempotencyKey': idem,
      'title': _docTitle(),
      'values': _model.snapshotValues(),
    };

    try {
      final dispatch = await _syncService.submit(
        recordId: 'outbox-${_definition.formKey}-${_localId}-${DateTime.now().millisecondsSinceEpoch}',
        idempotencyKey: idem,
        formKey: _definition.formKey,
        operation: 'submit',
        payload: payload,
      );

      if (!mounted) return;
      if (dispatch.isRejected) {
        setState(() {
          _submitting = false;
          _syncState = 'failed';
          _errorCode = dispatch.businessCode ?? 'BUSINESS_REJECTED';
          _tick++;
        });
        _toast(dispatch.businessMessage?.isNotEmpty == true
            ? dispatch.businessMessage!
            : '提交未通过，请检查后重试');
        return;
      }

      final billNo = _billNo.isNotEmpty
          ? _billNo
          : (dispatch.serverId?.isNotEmpty == true
              ? dispatch.serverId!
              : zxLocalDocs.newBillNo(_definition.formKey));
      final doc = zxLocalDocs.save(
        formKey: _definition.formKey,
        clientId: _localId,
        values: _model.snapshotValues(),
        rows: _model.rows('items'),
        title: _docTitle(),
        status: 'submitted',
        billNo: billNo,
      );
      _localId = doc.clientId;
      _model.setValue('clientId', doc.clientId);
      _model.setValue('idempotencyKey', idem);
      setState(() {
        _submitting = false;
        _syncState = 'submitted';
        _billNo = billNo;
        _errorCode = '';
        _tick++;
      });
      _toast('已提交', success: true);
    } catch (_) {
      if (!mounted) return;
      // 提交链路异常仅内部记录；不向客户暴露同步/网络状态字样。
      setState(() {
        _submitting = false;
        _syncState = 'failed';
        _errorCode = 'SUBMIT_EXCEPTION';
        _tick++;
      });
      _toast('提交未完成，请稍后重试');
    }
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
