/// ZXForm Engine — Flutter 原生渲染器（对齐 H5 表单标准）
///
/// 一个渲染器递归消费 Schema，按字段类型映射到原生模板集：
///  text / textarea / number / select / date / scan / lineItems /
///  signature / amountPad / amount / checkbox / hidden
///
/// 视觉 / 交互 / 状态 / 动效 对齐 H5 `create-sale.vue` 与主题中心：
///  - 区块 `.form-section`：白底 16 圆角、16 内边距、14 外边距、双层浅阴影
///  - 字段行 `.form-row`：13px #A3A3A3 标签 + 15px #171717 值 + #D4D4D4 箭头，底部分隔线 #F0F0F0
///  - 输入 `.fr-inp`：浅灰底 #F5F5F7、12 圆角、15px 正文；聚焦主色描边；错误红框闪烁
///  - 金额 `.amount-row`：汇总行 + `.amount-row--total` 主金额强调
///  - 明细 `.prod-item`：首字色块 + 名称 + 金额 + 数量
///  - 动效：zxCardIn 入场（280ms easeEnter + 30ms 错峰）、按压缩放 .97、开关 0.2s
///
/// Dart 2.17 兼容。

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/schema.dart';
import '../core/form_model.dart';
import '../core/engine.dart';
import 'zx_theme.dart';

class ZxFormView extends StatefulWidget {
  final ZxFormEngine engine;
  final VoidCallback onChanged;

  const ZxFormView({
    Key? key,
    required this.engine,
    required this.onChanged,
  }) : super(key: key);

  @override
  _ZxFormViewState createState() => _ZxFormViewState();
}

class _ZxFormViewState extends State<ZxFormView> {
  final Map<String, TextEditingController> _controllers = {};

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

  @override
  void dispose() {
    _controllers.forEach((_, c) => c.dispose());
    super.dispose();
  }

  TextEditingController _controllerFor(String key, String initial) {
    if (!_controllers.containsKey(key)) {
      _controllers[key] = TextEditingController(text: initial);
    }
    return _controllers[key]!;
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.engine.model;
    final children = <Widget>[];
    var index = 0;
    for (final block in widget.engine.schema.blocks) {
      final w = _buildBlock(context, block, model);
      if (w == null) continue;
      children.add(_ZxEnter(index: index++, child: w));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget? _buildBlock(BuildContext context, BlockSchema block, FormModel model) {
    if (block.key == ZxBlockKey.status) return null;

    final fields = block.fieldKeys
        .map((k) => model.field(k))
        .where((f) => f != null && f.visible)
        .cast<FieldModel>()
        .toList();

    if (fields.isEmpty) return null;

    // 明细表格独立渲染（H5 商品明细卡 + 项数徽标）
    if (block.layout == 'table') {
      var count = 0;
      for (final f in fields) {
        if (f.schema.type == ZxFieldType.lineItems && f.value is List) {
          count = (f.value as List).length;
        }
      }
      return _section(
        context,
        block.title,
        _buildLineItems(context, fields, model),
        badge: '$count 项',
      );
    }

    // 汇总区块：统一按 H5 `.amount-row` 金额行渲染（只读）
    if (block.key == ZxBlockKey.summary) {
      return _section(
        context,
        block.title,
        Column(
          children: fields.map((f) => _buildSummaryRow(f)).toList(),
        ),
      );
    }

    // 确认 / 其它：纵向字段
    return _section(
      context,
      block.title,
      Column(children: fields.map((f) => _buildField(context, f)).toList()),
    );
  }

  /// 表单区块：对齐 H5 `.form-section`（白底 / 32rpx 圆角 / 32rpx 内边距 / 双层浅阴影）
  Widget _section(BuildContext context, String title, Widget child,
      {String? badge}) {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(ZxRadius.md),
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(title, style: ZxText.section),
              const Spacer(),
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
          child,
        ],
      ),
    );
  }

  Widget _buildField(BuildContext context, FieldModel f) {
    switch (f.schema.type) {
      case ZxFieldType.select:
        return _buildSelectRow(context, f);
      case ZxFieldType.date:
        return _buildDateRow(context, f);
      case ZxFieldType.textarea:
        return _buildTextarea(context, f);
      case ZxFieldType.signature:
        return _buildSignature(context, f);
      case ZxFieldType.amount:
        return _buildAmountRow(context, f);
      case ZxFieldType.checkbox:
        return _buildCheckRow(context, f);
      case ZxFieldType.scan:
        return _buildScanField(context, f);
      case ZxFieldType.number:
        return _buildNumber(context, f);
      case ZxFieldType.text:
        return _buildText(context, f);
      case ZxFieldType.amountPad:
        return _buildNumber(context, f);
      case ZxFieldType.lineItems:
      case ZxFieldType.hidden:
        return const SizedBox.shrink();
    }
  }

  Widget _label(FieldModel f) {
    return Padding(
      padding: const EdgeInsets.only(bottom: ZxSpacing.xs),
      child: Row(
        children: [
          Text(f.schema.label,
              style: ZxText.label.copyWith(color: ZxColors.gray400)),
          if (f.required)
            const Text(' *',
                style: TextStyle(color: ZxColors.danger, fontSize: 13)),
          if (f.value != null && f.value.toString().isNotEmpty)
            _sourceChip(f.source),
        ],
      ),
    );
  }

  Widget _sourceChip(ZxValueSource src) {
    if (src != ZxValueSource.ai && src != ZxValueSource.computed) {
      return const SizedBox.shrink();
    }
    final isAI = src == ZxValueSource.ai;
    return Container(
      margin: const EdgeInsets.only(left: ZxSpacing.sm),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: isAI ? ZxColors.aiTint : ZxColors.primaryLight,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        isAI ? 'AI填' : '自动',
        style: TextStyle(
          fontSize: 10,
          color: isAI ? const Color(0xFF722ED1) : ZxColors.primary,
        ),
      ),
    );
  }

  /// 表单输入框：对齐 H5 `.fr-inp`（浅灰底 / 12px 圆角 / 15px 正文 / 无边框）
  InputDecoration _fieldDeco(FieldModel f, {String? suffixText}) {
    return InputDecoration(
      hintText: f.schema.placeholder ?? '',
      hintStyle: ZxText.body.copyWith(color: ZxColors.gray300),
      errorText: f.error,
      errorStyle: const TextStyle(fontSize: 12, color: ZxColors.danger),
      isDense: true,
      filled: true,
      fillColor: ZxColors.background,
      suffixText: suffixText,
      suffixStyle: ZxText.body.copyWith(color: ZxColors.textSecondary),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: ZxSpacing.md,
        vertical: ZxSpacing.sm,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(ZxRadius.fieldInput),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(ZxRadius.fieldInput),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(ZxRadius.fieldInput),
        borderSide: const BorderSide(color: ZxColors.primary, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(ZxRadius.fieldInput),
        borderSide: const BorderSide(color: ZxColors.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(ZxRadius.fieldInput),
        borderSide: const BorderSide(color: ZxColors.danger, width: 1.5),
      ),
    );
  }

  Widget _buildText(BuildContext context, FieldModel f) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label(f),
        TextField(
          controller: _controllerFor(f.key, f.value?.toString() ?? ''),
          enabled: f.schema.widget != 'readonly',
          style: ZxText.body,
          textAlign: TextAlign.right,
          decoration: _fieldDeco(f),
          onChanged: (v) {
            widget.engine.fillHuman(f.key, v);
            widget.onChanged();
          },
        ),
      ],
    );
  }

  Widget _buildNumber(BuildContext context, FieldModel f) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label(f),
        TextField(
          controller: _controllerFor(f.key, f.value?.toString() ?? ''),
          enabled: f.schema.widget != 'readonly',
          keyboardType: TextInputType.number,
          style: ZxText.body,
          textAlign: TextAlign.right,
          decoration: _fieldDeco(f, suffixText: f.schema.unit),
          onChanged: (v) {
            widget.engine.fillHuman(f.key, num.tryParse(v) ?? 0);
            widget.onChanged();
          },
        ),
      ],
    );
  }

  Widget _buildTextarea(BuildContext context, FieldModel f) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label(f),
        TextField(
          controller: _controllerFor(f.key, f.value?.toString() ?? ''),
          maxLines: f.schema.maxLines ?? 3,
          style: ZxText.body.copyWith(color: ZxColors.gray700),
          decoration: _fieldDeco(f).copyWith(
            hintText: f.schema.placeholder ?? 'AI 批注会沉淀为商户偏好',
          ),
          onChanged: (v) {
            widget.engine.fillHuman(f.key, v);
            widget.onChanged();
          },
        ),
      ],
    );
  }

  /// H5 `.form-row`：标签(13 #A3A3A3) + 值(15 #171717) + 箭头(#D4D4D4)，底部分隔线 #F0F0F0
  Widget _formRow({
    required String label,
    required Widget value,
    bool requiredFlag = false,
    bool showArrow = true,
    VoidCallback? onTap,
    bool last = false,
    bool error = false,
    Widget? trailingChip,
    IconData? icon,
  }) {
    final row = Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(
                bottom: BorderSide(color: ZxColors.borderLight, width: 1),
              ),
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: ZxColors.primarySoft,
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 16, color: ZxColors.primary),
            ),
            const SizedBox(width: 12),
          ],
          Text(label,
              style: ZxText.label.copyWith(color: ZxColors.gray400)),
          if (requiredFlag)
            const Text(' *',
                style: TextStyle(color: ZxColors.danger, fontSize: 13)),
          if (trailingChip != null) trailingChip,
          const SizedBox(width: ZxSpacing.base),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: value,
            ),
          ),
          if (showArrow) ...[
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right,
                size: 18, color: ZxColors.gray300),
          ],
        ],
      ),
    );
    final pressable = _ZxPressable(
      onTap: onTap,
      pressedScale: 0.995,
      child: row,
    );
    return error ? _ZxErrorFlash(active: true, child: pressable) : pressable;
  }

  String? _optionLabel(FieldModel f) {
    final v = f.value?.toString();
    if (v == null) return null;
    for (final o in f.schema.options) {
      if (o.value == v) return o.label;
    }
    return v;
  }

  /// H5 `.form-row` 左侧图标（`.fr-ico` 32×32 浅主色圆角块）
  IconData _fieldIcon(FieldModel f) {
    switch (f.key) {
      case 'customer':
        return Icons.person_outline;
      case 'customerType':
        return Icons.badge_outlined;
      case 'pricePlan':
        return Icons.sell_outlined;
      case 'warehouse':
        return Icons.warehouse_outlined;
      case 'orderDate':
        return Icons.event_outlined;
      default:
        return f.schema.type == ZxFieldType.date
            ? Icons.event_outlined
            : Icons.tune_outlined;
    }
  }

  Widget _buildSelectRow(BuildContext context, FieldModel f) {
    final readonly = f.schema.widget == 'readonly';
    final hasValue = f.value != null && f.value.toString().isNotEmpty;
    final label = _optionLabel(f);
    return _formRow(
      label: f.schema.label,
      icon: _fieldIcon(f),
      requiredFlag: f.required,
      trailingChip: hasValue ? _sourceChip(f.source) : null,
      showArrow: !readonly,
      error: f.error != null,
      onTap: readonly ? null : () => _openSelectSheet(context, f),
      value: Text(
        hasValue
            ? (label ?? f.value.toString())
            : (f.schema.placeholder ?? '请选择'),
        style: hasValue
            ? ZxText.body
            : ZxText.body.copyWith(color: ZxColors.gray300),
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  /// 选择器：对齐 H5 底部选择弹层（白底 + 顶部圆角 + 选中态主色浅底 + 勾）
  Future<void> _openSelectSheet(BuildContext context, FieldModel f) async {
    final options = f.schema.options;
    if (options.isEmpty) return;
    final current = f.value?.toString();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetCtx).size.height * 0.6,
          ),
          decoration: const BoxDecoration(
            color: ZxColors.surface,
            borderRadius:
                BorderRadius.vertical(top: Radius.circular(ZxRadius.sm)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Text(f.schema.label, style: ZxText.section),
                ),
                const Divider(height: 1, color: ZxColors.borderLight),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      children: options.map((o) {
                        final active = o.value == current;
                        return InkWell(
                          onTap: () {
                            Navigator.of(sheetCtx).pop();
                            widget.engine.fillHuman(f.key, o.value);
                            if (f.key == 'customer') {
                              _applyCustomerOptions(f, o.value);
                            }
                            widget.onChanged();
                          },
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            decoration: BoxDecoration(
                              color: active
                                  ? ZxColors.primarySoft
                                  : Colors.transparent,
                              border: const Border(
                                bottom: BorderSide(
                                  color: ZxColors.borderLight,
                                  width: 1,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    o.label,
                                    style: active
                                        ? ZxText.body.copyWith(
                                            color: ZxColors.primary,
                                            fontWeight: FontWeight.w600,
                                          )
                                        : ZxText.body
                                            .copyWith(color: ZxColors.gray700),
                                  ),
                                ),
                                if (active)
                                  const Icon(Icons.check,
                                      size: 18, color: ZxColors.primary),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _applyCustomerOptions(FieldModel customer, String? value) {
    // 客户带出身份 + 价格方案：真实环境由服务端下发联动规则，
    // 这里演示"由客户带出"——走 fillHuman 保证人可见可改。
    OptionSchema? matched;
    for (var i = 0; i < customer.schema.options.length; i++) {
      if (customer.schema.options[i].value == value) {
        matched = customer.schema.options[i];
        break;
      }
    }
    final extra = matched?.extra;
    if (extra == null) return;
    final type = extra['type'];
    final plan = extra['pricePlan'];
    if (type != null) widget.engine.fillHuman('customerType', type);
    if (plan != null) widget.engine.fillHuman('pricePlan', plan);
  }

  Widget _buildDateRow(BuildContext context, FieldModel f) {
    final display = f.value?.toString() ??
        DateTime.now().toIso8601String().substring(0, 10);
    return _formRow(
      label: f.schema.label,
      icon: _fieldIcon(f),
      requiredFlag: f.required,
      error: f.error != null,
      value: Text(display, style: ZxText.body),
      onTap: () async {
        var initial = DateTime.now();
        try {
          if (f.value != null) initial = DateTime.parse(f.value.toString());
        } catch (_) {}
        final picked = await showDatePicker(
          context: context,
          initialDate: initial,
          firstDate: DateTime.now().subtract(const Duration(days: 365)),
          lastDate: DateTime.now().add(const Duration(days: 365)),
        );
        if (picked != null) {
          widget.engine.fillHuman(
            f.key,
            picked.toIso8601String().substring(0, 10),
          );
          widget.onChanged();
        }
      },
    );
  }

  /// 金额汇总行：对齐 H5 `.amount-row` / `.amount-row--total`
  Widget _buildSummaryRow(FieldModel f) {
    final isTotal = f.key == 'receivable' || f.key == 'totalAmount';
    final raw = f.value;
    final isMoney = f.schema.type == ZxFieldType.amount;
    final display = isMoney ? '¥${_fmtAmount(raw)}' : _fmtQty(raw);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      margin: isTotal ? const EdgeInsets.only(top: 2) : null,
      decoration: BoxDecoration(
        border: isTotal
            ? const Border(
                top: BorderSide(color: ZxColors.background, width: 1),
              )
            : null,
      ),
      child: Row(
        children: [
          Text(
            f.schema.label,
            style: isTotal
                ? ZxText.body.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: ZxColors.textPrimary,
                  )
                : ZxText.body.copyWith(color: ZxColors.gray500),
          ),
          const Spacer(),
          if (f.source == ZxValueSource.computed)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Icon(Icons.auto_awesome,
                  size: 12, color: ZxColors.primary.withValues(alpha: 0.6)),
            ),
          Text(
            display,
            style: isTotal
                ? ZxText.display.copyWith(
                    fontWeight: FontWeight.w800,
                    color: ZxColors.primary,
                  )
                : ZxText.body.copyWith(
                    color: ZxColors.gray700,
                    fontWeight: FontWeight.w500,
                  ),
          ),
        ],
      ),
    );
  }

  /// 单字段金额行（非汇总区块时）
  Widget _buildAmountRow(BuildContext context, FieldModel f) {
    return _buildSummaryRow(f);
  }

  Widget _buildCheckRow(BuildContext context, FieldModel f) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: ZxColors.borderLight, width: 1),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              f.schema.label,
              style: ZxText.body.copyWith(color: ZxColors.gray500),
            ),
          ),
          ZxSwitch(
            value: f.value == true,
            onChanged: (v) {
              widget.engine.fillHuman(f.key, v);
              widget.onChanged();
            },
          ),
        ],
      ),
    );
  }

  /// 扫码字段：对齐 H5 `.trace-input` + 扫码按钮
  Widget _buildScanField(BuildContext context, FieldModel f) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label(f),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 36,
                child: TextField(
                  controller:
                      _controllerFor(f.key, f.value?.toString() ?? ''),
                  style: ZxText.label.copyWith(
                    color: ZxColors.gray700,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    hintText: f.schema.placeholder ?? '录入 / 扫描条码',
                    hintStyle:
                        ZxText.label.copyWith(color: ZxColors.gray300),
                    isDense: true,
                    filled: true,
                    fillColor: ZxColors.surface,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide:
                          const BorderSide(color: ZxColors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide:
                          const BorderSide(color: ZxColors.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide: const BorderSide(
                          color: ZxColors.primary, width: 1.5),
                    ),
                  ),
                  onChanged: (v) {
                    widget.engine.fillHuman(f.key, v);
                    widget.onChanged();
                  },
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '扫码',
              style: ZxText.label.copyWith(
                color: ZxColors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSignature(BuildContext context, FieldModel f) {
    final signed = f.value == true;
    return _ZxPressable(
      onTap: () {
        widget.engine.fillHuman(f.key, !signed);
        widget.onChanged();
      },
      pressedScale: 0.98,
      child: Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: signed ? ZxColors.humanTint : ZxColors.background,
          borderRadius: BorderRadius.circular(ZxRadius.fieldInput),
          border: Border.all(
            color: signed ? ZxColors.success : ZxColors.border,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              signed ? Icons.check_circle : Icons.draw,
              size: 18,
              color: signed ? ZxColors.success : ZxColors.textSecondary,
            ),
            const SizedBox(width: ZxSpacing.sm),
            Text(
              signed ? '已签名（点击撤销）' : '点击签名',
              style: TextStyle(
                color: signed ? ZxColors.success : ZxColors.textSecondary,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 明细表格模板——对齐 H5 `.prod-item`（首字色块 + 名称 + 金额 + 数量，底部分隔线）
  Widget _buildLineItems(
    BuildContext context,
    List<FieldModel> fields,
    FormModel model,
  ) {
    for (var i = 0; i < fields.length; i++) {
      final f = fields[i];
      if (f.schema.type != ZxFieldType.lineItems) continue;
      final raw = f.value;
      final rows =
          raw is List ? raw.cast<Map<String, dynamic>>() : <Map<String, dynamic>>[];

      if (rows.isEmpty) {
        return _emptyItems(f);
      }

      return Column(
        children: [
          for (var r = 0; r < rows.length; r++)
            _itemRow(rows[r], r == rows.length - 1),
          const SizedBox(height: ZxSpacing.sm),
          _scanHint(),
        ],
      );
    }
    return const SizedBox.shrink();
  }

  /// H5 `.empty-prod`：图标 + 主文案 + 引导
  Widget _emptyItems(FieldModel f) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 16),
      child: Column(
        children: [
          const Icon(Icons.inventory_2_outlined,
              size: 46, color: ZxColors.gray300),
          const SizedBox(height: 12),
          Text(
            '暂无商品',
            style: ZxText.body.copyWith(
              fontWeight: FontWeight.w600,
              color: ZxColors.gray500,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            f.error ?? '点击下方「添加商品」或「扫码」快速录入',
            textAlign: TextAlign.center,
            style: ZxText.label.copyWith(color: ZxColors.gray400),
          ),
        ],
      ),
    );
  }

  Widget _itemRow(Map<String, dynamic> row, bool last) {
    final product = row['product']?.toString() ?? '';
    final qty = row['qty']?.toString() ?? '0';
    final price = row['price']?.toString() ?? '0';
    final subtotal = row['subtotal']?.toString() ?? '0';
    final priceLevel = row['priceLevel']?.toString() ?? '';
    final expiry = row['expiry']?.toString() ?? 'normal';

    final expiryColor = expiry == 'critical'
        ? ZxColors.danger
        : expiry == 'warning'
            ? ZxColors.warning
            : expiry == 'notice'
                ? ZxColors.primary
                : ZxColors.textHint;
    final expiryText = expiry == 'critical'
        ? '临期≤7天'
        : expiry == 'warning'
            ? '临期≤15天'
            : expiry == 'notice'
                ? '效期≤30天'
                : '效期正常';

    final idx = _tintIndex(product);
    final letter = product.isEmpty ? '?' : product.substring(0, 1);

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(
                bottom: BorderSide(color: ZxColors.borderLight, width: 1),
              ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 首字色块（H5 .prod-thumb 88rpx=44px / 圆角 16rpx=8px）
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: _tints[idx],
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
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
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        product,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ZxText.body,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '¥${_fmtAmount(subtotal)}',
                      style: ZxText.subtitle.copyWith(
                        color: ZxColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(
                      '×$qty',
                      style: ZxText.label.copyWith(color: ZxColors.gray400),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '¥${_fmtAmount(price)}',
                      style: ZxText.label.copyWith(color: ZxColors.gray400),
                    ),
                    if (priceLevel.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(
                        priceLevel,
                        style: ZxText.label.copyWith(color: ZxColors.gray400),
                      ),
                    ],
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: expiryColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        expiryText,
                        style: TextStyle(fontSize: 11, color: expiryColor),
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

  int _tintIndex(String name) {
    var h = 0;
    for (final c in name.runes) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return h % _tints.length;
  }

  String _fmtQty(dynamic v) {
    if (v == null) return '0';
    if (v is num) {
      if (v == v.roundToDouble()) return v.toInt().toString();
      return v.toString();
    }
    return v.toString();
  }

  String _fmtAmount(dynamic v) {
    if (v == null) return '0.00';
    if (v is num) return v.toStringAsFixed(2);
    final n = num.tryParse(v.toString());
    return n != null ? n.toStringAsFixed(2) : v.toString();
  }

  Widget _scanHint() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.info_outline, size: 14, color: ZxColors.textHint),
          const SizedBox(width: ZxSpacing.xs),
          Text(
            '扫码行由插件写入 · 取价链四级自动算价 · 效期三档标色',
            style: ZxText.micro,
          ),
        ],
      ),
    );
  }
}

/// 入场动效：对应 H5 `zxCardIn`（opacity .35→1 + translateY 8px→0 / 280ms easeEnter）+ 30ms 错峰
class _ZxEnter extends StatefulWidget {
  final Widget child;
  final int index;

  const _ZxEnter({Key? key, required this.child, this.index = 0})
      : super(key: key);

  @override
  _ZxEnterState createState() => _ZxEnterState();
}

class _ZxEnterState extends State<_ZxEnter>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: ZxMotion.enter),
    );
    final delay = ZxMotion.stagger * widget.index;
    _timer = Timer(Duration(milliseconds: delay), () {
      if (mounted) _ctrl.forward();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: _ctrl, curve: ZxMotion.easeEnter);
    return AnimatedBuilder(
      animation: curved,
      builder: (context, child) {
        final v = curved.value;
        return Opacity(
          opacity: 0.35 + 0.65 * v,
          child: Transform.translate(
            offset: Offset(0, (1 - v) * 8),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// 按压反馈：对应 H5 `:active` 缩放 .97（120ms easeOut）
class _ZxPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;

  const _ZxPressable({
    Key? key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.97,
  }) : super(key: key);

  @override
  _ZxPressableState createState() => _ZxPressableState();
}

class _ZxPressableState extends State<_ZxPressable> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: const Duration(milliseconds: ZxMotion.micro),
        curve: ZxMotion.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// 错误闪烁：对应 H5 全局 `.field-invalid`（红框 0.55s 缓动闪烁 4 次）
class _ZxErrorFlash extends StatefulWidget {
  final bool active;
  final Widget child;

  const _ZxErrorFlash({Key? key, required this.active, required this.child})
      : super(key: key);

  @override
  _ZxErrorFlashState createState() => _ZxErrorFlashState();
}

class _ZxErrorFlashState extends State<_ZxErrorFlash>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    );
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(covariant _ZxErrorFlash oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _start();
    if (!widget.active) _stop();
  }

  void _start() {
    _timer?.cancel();
    _ctrl.reset();
    _ctrl.repeat(reverse: true, min: 0.15, max: 1.0);
    _timer = Timer(const Duration(milliseconds: 2200), _stop);
  }

  void _stop() {
    _timer?.cancel();
    if (_ctrl.isAnimating) _ctrl.stop();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) return widget.child;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final a = 0.15 + 0.85 * _ctrl.value;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: ZxColors.danger.withValues(alpha: a),
              width: 1.5,
            ),
          ),
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

/// 开关：对齐 H5 `.toggle-switch`（40×22 胶囊 / 18px 白色滑块 / 0.2s 过渡 / 主色开启）
class ZxSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;

  const ZxSwitch({Key? key, required this.value, this.onChanged})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: ZxMotion.base),
        curve: Curves.easeOut,
        width: 40,
        height: 22,
        decoration: BoxDecoration(
          color: value ? ZxColors.primary : ZxColors.gray300,
          borderRadius: BorderRadius.circular(999),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: ZxMotion.base),
          curve: Curves.easeOut,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.all(2),
            width: 18,
            height: 18,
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

/// 来源徽标：AI 填 vs 人填 vs 自动计算——确认卡"可追"的视觉落点。
class ZxSourceBadge extends StatelessWidget {
  final ZxValueSource source;

  const ZxSourceBadge({Key? key, required this.source}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    switch (source) {
      case ZxValueSource.ai:
        return _chip('AI', ZxColors.aiTint, const Color(0xFF722ED1));
      case ZxValueSource.human:
        return _chip('人工', ZxColors.humanTint, ZxColors.success);
      case ZxValueSource.computed:
        return _chip('自动', ZxColors.primaryLight, ZxColors.primary);
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _chip(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: TextStyle(fontSize: 10, color: fg)),
    );
  }
}
