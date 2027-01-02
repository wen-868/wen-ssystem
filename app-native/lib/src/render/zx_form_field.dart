/// ZXForm 字段模板集（对齐 H5 `zxform/renderer/ZxFormField.vue` + `zxform-archive-fields.scss`）
///
/// 非富字段（text/textarea/number/amount/date/select/switch/readonly）走 `.zxf-field`
/// 纵向布局；富字段（selectCustom/chips/scanInput/tags/priceMatrix/derived/image）
/// 走 `.f-row` / 专用样式层。字段只消费 `ZxFormModel` 与 `ZxFormActions`。

import 'package:material_ui/material_ui.dart';

import '../form/form_controller.dart';
import '../form/form_definition.dart';
import 'zx_form_actions.dart';
import 'zx_form_primitives.dart';
import 'zx_form_sheets.dart';
import 'zx_camera_scan.dart';
import 'zx_theme.dart';

class ZxFormFieldView extends StatelessWidget {
  final ZxFormModel model;
  final ZxFieldDef field;
  final bool editable;
  final bool last;
  final bool required;
  final bool disabled;
  final ZxFormActions actions;
  final bool compactLabel;

  const ZxFormFieldView({
    Key? key,
    required this.model,
    required this.field,
    required this.editable,
    required this.actions,
    this.last = false,
    this.required = false,
    this.disabled = false,
    this.compactLabel = false,
  }) : super(key: key);

  bool get _canEdit => editable && !disabled && !field.readonly;

  @override
  Widget build(BuildContext context) {
    final errors = model.errorsOf(field.key);
    switch (field.type) {
      case ZxFieldType.text:
      case ZxFieldType.number:
      case ZxFieldType.amount:
      case ZxFieldType.textarea:
        return _buildTextLike(context, errors);
      case ZxFieldType.date:
        return _buildDate(context, errors);
      case ZxFieldType.toggle:
        return _buildSwitch(errors);
      case ZxFieldType.readonly:
        return _buildReadonly();
      case ZxFieldType.select:
        return _buildSelect(context, errors);
      case ZxFieldType.selectCustom:
        return _SelectCustomField(
          model: model,
          field: field,
          editable: _canEdit,
          last: last,
          actions: actions,
          compactLabel: compactLabel,
        );
      case ZxFieldType.chips:
        return _buildChips();
      case ZxFieldType.scanInput:
        return _buildScanInput(context);
      case ZxFieldType.tags:
        return _TagsField(
          model: model,
          field: field,
          editable: _canEdit,
          last: last,
        );
      case ZxFieldType.image:
        return _ImageField(
          model: model,
          field: field,
          editable: _canEdit,
          actions: actions,
        );
      case ZxFieldType.priceMatrix:
        return _PriceMatrixField(
          model: model,
          field: field,
          editable: _canEdit,
          last: last,
        );
      case ZxFieldType.derived:
        return _buildDerived();
      case ZxFieldType.unitChain:
        return _UnitChainField(
          model: model,
          field: field,
          editable: _canEdit,
          last: last,
        );
      case ZxFieldType.lineItems:
        return const SizedBox.shrink();
    }
  }

  String _labelText() {
    final suffix = field.suffix;
    return suffix == null || suffix.isEmpty
        ? field.label
        : '${field.label}($suffix)';
  }

  // ───────────────────────── 标准纵向字段 ─────────────────────────

  Widget _standardShell({
    required Widget control,
    required List<String> errors,
  }) {
    return Container(
      padding: compactLabel
          ? const EdgeInsets.symmetric(horizontal: 0, vertical: 6)
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(
                bottom: BorderSide(
                  color: compactLabel ? ZxColors.gray100 : ZxColors.gray50,
                  width: 1,
                ),
              ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  _labelText(),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w400,
                    color: ZxColors.gray700,
                  ),
                ),
              ),
              if (required)
                const Padding(
                  padding: EdgeInsets.only(left: 3),
                  child: Text(
                    '*',
                    style: TextStyle(fontSize: 13, color: ZxColors.danger),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          control,
          if (field.hint != null && field.hint!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              field.hint!,
              style: const TextStyle(fontSize: 13, color: ZxColors.gray400),
            ),
          ],
          ..._errorWidgets(errors),
        ],
      ),
    );
  }

  List<Widget> _errorWidgets(List<String> errors) {
    return errors
        .map((e) => Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                e,
                style: const TextStyle(fontSize: 13, color: ZxColors.danger),
              ),
            ))
        .toList();
  }

  InputDecoration _fieldDeco(String? hint, bool hasError) {
    final tokens = ZxThemeCenter.tokens;
    final radius = BorderRadius.circular(tokens.spacing.panelRadius);
    return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: tokens.surface.controlBackground,
      hintText: hint ?? '',
      hintStyle: const TextStyle(fontSize: 15, color: ZxColors.gray300),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(
          color: hasError ? ZxColors.danger : ZxColors.border,
          width: 1,
        ),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: ZxColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(
          color: hasError ? ZxColors.danger : ZxColors.primary,
          width: 1.5,
        ),
      ),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(
          color: hasError ? ZxColors.danger : ZxColors.border,
        ),
      ),
    );
  }

  Widget _buildTextLike(BuildContext context, List<String> errors) {
    final isTextarea = field.type == ZxFieldType.textarea;
    final isNumber =
        field.type == ZxFieldType.number || field.type == ZxFieldType.amount;
    final value = model.value(field.key);
    if (isTextarea) {
      return _standardShell(
        errors: errors,
        control: ZxRemarkField(
          value: value?.toString() ?? '',
          enabled: _canEdit,
          hintText: field.placeholder ?? '',
          onChanged: (raw) => model.setValue(field.key, raw),
        ),
      );
    }
    return _standardShell(
      errors: errors,
      control: ZxBoundTextField(
        value: value,
        enabled: _canEdit,
        keyboardType: isNumber
            ? const TextInputType.numberWithOptions(decimal: true)
            : null,
        textInputAction: TextInputAction.done,
        minLines: 1,
        maxLines: 1,
        style: const TextStyle(fontSize: 15, color: ZxColors.textPrimary),
        decoration: _fieldDeco(field.placeholder, errors.isNotEmpty),
        onChanged: (raw) {
          if (isNumber) {
            if (raw.trim().isEmpty) {
              model.setValue(field.key, '');
            } else {
              final parsed = num.tryParse(raw.trim());
              model.setValue(field.key, parsed ?? raw);
            }
          } else {
            model.setValue(field.key, raw);
          }
        },
      ),
    );
  }

  Widget _buildDate(BuildContext context, List<String> errors) {
    final value = (model.value(field.key) ?? '').toString();
    final placeholder = field.placeholder ?? '请选择日期';
    return _standardShell(
      errors: errors,
      control: ZxBoundTapBox(
        height: 36,
        hasError: errors.isNotEmpty,
        enabled: _canEdit,
        onTap: () => _pickDate(context),
        child: Text(
          value.isEmpty ? placeholder : value,
          style: TextStyle(
            fontSize: 15,
            color: value.isEmpty ? ZxColors.gray300 : ZxColors.textPrimary,
          ),
        ),
      ),
    );
  }

  Future<void> _pickDate(BuildContext context) async {
    if (!_canEdit) return;
    var initial = DateTime.now();
    final current = (model.value(field.key) ?? '').toString();
    if (current.isNotEmpty) {
      initial = DateTime.tryParse(current) ?? initial;
    }
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(initial.year - 5),
      lastDate: DateTime(initial.year + 5),
      builder: (ctx, child) {
        final materialTheme = Theme.of(ctx);
        final zxTheme = ZxTheme.of(ctx);
        return Theme(
          data: materialTheme.copyWith(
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
      final y = picked.year.toString().padLeft(4, '0');
      final m = picked.month.toString().padLeft(2, '0');
      final d = picked.day.toString().padLeft(2, '0');
      model.setValue(field.key, '$y-$m-$d');
    }
  }

  Widget _buildSwitch(List<String> errors) {
    // H5 `.f-row`：标签 164rpx + 可选 hint（26rpx 灰） + 开关右对齐
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            border: last
                ? null
                : const Border(
                    bottom: BorderSide(color: ZxColors.borderLight, width: 1)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 82,
                child: Text(
                  field.label,
                  style: const TextStyle(fontSize: 13, color: ZxColors.gray500),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: field.hint == null || field.hint!.isEmpty
                    ? const SizedBox.shrink()
                    : Text(
                        field.hint!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13, color: ZxColors.gray400),
                      ),
              ),
              const SizedBox(width: 8),
              ZxToggleSwitch(
                value: model.value(field.key) == true,
                onChanged:
                    _canEdit ? (v) => model.setValue(field.key, v) : null,
              ),
            ],
          ),
        ),
        ..._errorWidgets(errors),
      ],
    );
  }

  Widget _buildReadonly() {
    final value = (model.value(field.key) ?? '').toString();
    return _standardShell(
      errors: const [],
      control: Text(
        value.isEmpty ? '-' : value,
        style: const TextStyle(fontSize: 15, color: ZxColors.gray500),
      ),
    );
  }

  Widget _buildSelect(BuildContext context, List<String> errors) {
    final value = (model.value(field.key) ?? '').toString();
    final label = model.optionLabel(field);
    final hasValue = value.isNotEmpty;
    return _standardShell(
      errors: errors,
      control: ZxBoundTapBox(
        height: 36,
        hasError: errors.isNotEmpty,
        enabled: _canEdit,
        onTap: () async {
          final picked = await showZxPickerSheet<String>(
            context: context,
            title: field.label,
            options: field.effectiveOptions
                .map((o) =>
                    ZxSheetOption<String>(title: o.label, value: o.value))
                .toList(),
            emptyText: '暂无可选项',
            maxHeightFactor: 0.6,
          );
          if (picked != null) model.setValue(field.key, picked);
        },
        child: Row(
          children: [
            Expanded(
              child: Text(
                hasValue ? label : (field.placeholder ?? '请选择'),
                style: TextStyle(
                  fontSize: 15,
                  color: hasValue ? ZxColors.textPrimary : ZxColors.gray300,
                ),
              ),
            ),
            const ZxChevron(),
          ],
        ),
      ),
    );
  }

  // ───────────────────────── 富字段 ─────────────────────────

  Widget _richRow({
    required Widget value,
    bool active = false,
    bool showChevron = true,
    bool chevronOpen = false,
    VoidCallback? onTap,
  }) {
    final row = Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: active ? ZxColors.gray50 : Colors.transparent,
        border: last
            ? null
            : const Border(
                bottom: BorderSide(color: ZxColors.borderLight, width: 1)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 82,
            child: Text(
              field.label,
              style: const TextStyle(fontSize: 13, color: ZxColors.gray500),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: value,
            ),
          ),
          if (showChevron) ...[
            const SizedBox(width: 10),
            ZxChevron(open: chevronOpen),
          ],
        ],
      ),
    );
    if (onTap == null) return row;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: row,
    );
  }

  Widget _buildChips() {
    final options = field.effectiveOptions;
    final marks = field.widget['marks'] == true;
    final current = model.value(field.key);
    final labelText = field.widgetLabelText;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(
                bottom: BorderSide(color: ZxColors.borderLight, width: 1)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (labelText != null && labelText.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Text(
                labelText,
                style: const TextStyle(fontSize: 13, color: ZxColors.gray400),
              ),
            ),
          for (final opt in options)
            Builder(builder: (_) {
              bool selected;
              if (marks) {
                selected = model.value(opt.value) == true;
              } else if (current is List) {
                selected = current.map((e) => e.toString()).contains(opt.value);
              } else {
                selected = current.toString() == opt.value;
              }
              return ZxPressable(
                pressedScale: ZxThemeCenter.tokens.motion.pressCompact,
                enabled: _canEdit,
                onTap: () {
                  if (!_canEdit) return;
                  if (marks) {
                    model.setValue(opt.value, !selected);
                  } else if (current is List) {
                    final list = current.map((e) => e.toString()).toList();
                    if (selected) {
                      list.remove(opt.value);
                    } else {
                      list.add(opt.value);
                    }
                    model.setValue(field.key, list);
                  } else {
                    model.setValue(field.key, opt.value);
                  }
                },
                child: AnimatedContainer(
                  duration: ZxThemeCenter.tokens.motion.micro,
                  curve: ZxThemeCenter.tokens.motion.easeOut,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
                  decoration: BoxDecoration(
                    color: selected ? ZxColors.primarySoft : ZxColors.gray50,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: selected ? ZxColors.primary250 : ZxColors.gray100,
                    ),
                  ),
                  child: Text(
                    opt.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? ZxColors.primary : ZxColors.gray500,
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildScanInput(BuildContext context) {
    final value = (model.value(field.key) ?? '').toString();
    return _richRow(
      showChevron: false,
      value: Row(
        children: [
          Expanded(
            child: Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.centerLeft,
              decoration: zxScanInputDecoration(context, radius: 6),
              child: ZxBoundTextField(
                value: value,
                enabled: _canEdit,
                textAlign: TextAlign.left,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  color: _canEdit ? ZxColors.gray700 : ZxColors.gray400,
                  fontFamily: 'monospace',
                ),
                decoration: const InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: '录入或扫描条码',
                  hintStyle: TextStyle(
                    fontSize: 12,
                    height: 1.2,
                    fontWeight: FontWeight.w400,
                    color: ZxColors.gray300,
                    fontFamily: 'monospace',
                  ),
                ),
                onChanged: (v) => model.setValue(field.key, v),
              ),
            ),
          ),
          if (_canEdit) ...[
            const SizedBox(width: 4),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => actions.onScanField?.call(field.key),
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: ZxScanIcon(size: 16),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDerived() {
    final display = model.derivedText(field);
    if (field.widget['badge'] == true) {
      return _richRow(
        showChevron: false,
        value: Text(
          display.isEmpty ? '—' : display,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: ZxColors.textPrimary,
            fontFamily: 'monospace',
          ),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(
        color: ZxColors.gray50,
        border: last
            ? null
            : const Border(
                bottom: BorderSide(color: ZxColors.borderLight, width: 1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              field.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, color: ZxColors.gray400),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            display,
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: ZxColors.textPrimary,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// 可复用的受控输入框：随模型外部变化同步文本，聚焦输入期间不打断光标。
class ZxBoundTextField extends StatefulWidget {
  final dynamic value;
  final ValueChanged<String> onChanged;
  final TextStyle? style;
  final InputDecoration decoration;
  final TextAlign textAlign;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final int? maxLines;
  final int? minLines;
  final bool enabled;
  final FocusNode? focusNode;
  final bool resetScrollOnChange;
  final bool boxFill;

  const ZxBoundTextField({
    Key? key,
    required this.value,
    required this.onChanged,
    this.style,
    required this.decoration,
    this.textAlign = TextAlign.start,
    this.keyboardType,
    this.textInputAction,
    this.maxLines = 1,
    this.minLines,
    this.enabled = true,
    this.focusNode,
    this.resetScrollOnChange = false,
    this.boxFill = false,
  }) : super(key: key);

  @override
  State<ZxBoundTextField> createState() => _ZxBoundTextFieldState();
}

class _ZxBoundTextFieldState extends State<ZxBoundTextField> {
  late final TextEditingController _ctrl;
  final ScrollController _scrollCtrl = ScrollController();
  FocusNode? _ownedFocus;

  FocusNode get _focus => widget.focusNode ?? _ownedFocus!;

  void _resetScroll() {
    if (!widget.resetScrollOnChange || widget.maxLines != 1) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
    });
  }

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: _format(widget.value));
    if (widget.focusNode == null) _ownedFocus = FocusNode();
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(covariant ZxBoundTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      final old = oldWidget.focusNode ?? _ownedFocus;
      old?.removeListener(_onFocus);
      if (oldWidget.focusNode == null) old?.dispose();
      if (widget.focusNode == null) _ownedFocus = FocusNode();
      _focus.addListener(_onFocus);
    }
    if (oldWidget.value != widget.value) {
      final next = _format(widget.value);
      if (!_focus.hasFocus && _ctrl.text != next) {
        _ctrl.text = next;
      }
      _resetScroll();
    }
  }

  void _onFocus() {
    if (!_focus.hasFocus) {
      final next = _format(widget.value);
      if (_ctrl.text != next) _ctrl.text = next;
      _resetScroll();
    }
  }

  String _format(dynamic v) {
    if (v == null) return '';
    if (v is num) return zxFormatEditable(v);
    return v.toString();
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    if (widget.focusNode == null) _ownedFocus?.dispose();
    _scrollCtrl.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.boxFill) {
      final style = widget.style ??
          const TextStyle(fontSize: 15, color: ZxColors.textPrimary);
      final lineHeight = (style.fontSize ?? 15) * (style.height ?? 1.0);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled
            ? () {
                _focus.requestFocus();
                _ctrl.selection =
                    TextSelection.collapsed(offset: _ctrl.text.length);
              }
            : null,
        child: SizedBox.expand(
          child: Align(
            alignment: Alignment.center,
            child: SizedBox(
              width: double.infinity,
              height: lineHeight,
              child: EditableText(
                controller: _ctrl,
                focusNode: _focus,
                readOnly: !widget.enabled,
                showCursor: widget.enabled,
                style: style,
                textAlign: widget.textAlign,
                keyboardType: widget.keyboardType ?? TextInputType.text,
                textInputAction: widget.textInputAction,
                maxLines: widget.maxLines ?? 1,
                minLines: widget.minLines,
                onChanged: widget.onChanged,
                cursorColor: ZxColors.primary,
                backgroundCursorColor: Colors.transparent,
                selectionColor: ZxColors.primary.withValues(alpha: 0.25),
                scrollController: _scrollCtrl,
                textDirection: TextDirection.ltr,
              ),
            ),
          ),
        ),
      );
    }
    return TextField(
      controller: _ctrl,
      scrollController: _scrollCtrl,
      focusNode: _focus,
      enabled: widget.enabled,
      style: widget.style ??
          const TextStyle(fontSize: 15, color: ZxColors.textPrimary),
      textAlign: widget.textAlign,
      textAlignVertical: widget.maxLines == 1
          ? TextAlignVertical.center
          : TextAlignVertical.top,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      maxLines: widget.maxLines,
      minLines: widget.minLines,
      onChanged: widget.onChanged,
      decoration: widget.decoration,
    );
  }
}

/// 全局统一备注输入框：四边完整描边、统一圆角/底色/内边距/字号。
/// 开单、会员、供应商及通用表单均复用本组件，避免页面各自实现一套样式。
class ZxRemarkField extends StatefulWidget {
  final Key? inputKey;
  final String value;
  final ValueChanged<String> onChanged;
  final String hintText;
  final bool enabled;
  final int minLines;
  final int maxLines;
  final int? maxLength;

  const ZxRemarkField({
    Key? key,
    this.inputKey,
    required this.value,
    required this.onChanged,
    this.hintText = '',
    this.enabled = true,
    this.minLines = 3,
    this.maxLines = 4,
    this.maxLength,
  }) : super(key: key);

  @override
  State<ZxRemarkField> createState() => _ZxRemarkFieldState();
}

class _ZxRemarkFieldState extends State<ZxRemarkField> {
  late final FocusNode _focusNode;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode()..addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!mounted || _focused == _focusNode.hasFocus) return;
    setState(() => _focused = _focusNode.hasFocus);
  }

  @override
  Widget build(BuildContext context) {
    final theme = ZxTheme.of(context);
    final active = widget.enabled && _focused;
    return AnimatedContainer(
      duration: theme.motion.micro,
      curve: theme.motion.easeOut,
      constraints: const BoxConstraints(minHeight: 62.4),
      padding: const EdgeInsets.symmetric(horizontal: 9.36, vertical: 7.28),
      decoration: BoxDecoration(
        color: theme.surface.fieldBackground,
        borderRadius: BorderRadius.circular(theme.spacing.panelRadius),
        border: Border.all(
          color: active ? ZxColors.primary : ZxColors.border,
          width: active ? 1.5 : 1,
        ),
      ),
      child: ZxBoundTextField(
        key: widget.inputKey,
        value: widget.value,
        enabled: widget.enabled,
        focusNode: _focusNode,
        minLines: widget.minLines,
        maxLines: widget.maxLines,
        textInputAction: TextInputAction.newline,
        style: TextStyle(
          fontSize: 13,
          height: 1.5,
          color: widget.enabled ? ZxColors.textPrimary : ZxColors.gray600,
        ),
        decoration: InputDecoration(
          isDense: true,
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: EdgeInsets.zero,
          hintText: widget.hintText,
          hintStyle: const TextStyle(fontSize: 13, color: ZxColors.gray400),
        ),
        onChanged: (value) {
          if (widget.maxLength != null && value.length > widget.maxLength!) {
            return;
          }
          widget.onChanged(value);
        },
      ),
    );
  }
}

/// 点击型输入框外壳（日期 / select）：样式与 `.zxf-field__input` 一致。
class ZxBoundTapBox extends StatelessWidget {
  final double height;
  final bool hasError;
  final bool enabled;
  final VoidCallback? onTap;
  final Widget child;

  const ZxBoundTapBox({
    Key? key,
    required this.height,
    this.hasError = false,
    this.enabled = true,
    this.onTap,
    required this.child,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final theme = ZxTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onTap : null,
      child: Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: theme.surface.controlBackground,
          borderRadius: BorderRadius.circular(theme.spacing.panelRadius),
          border: Border.all(
            color: hasError ? ZxColors.danger : ZxColors.border,
            width: hasError ? 1 : 1,
          ),
        ),
        child: child,
      ),
    );
  }
}

class _SelectCustomField extends StatefulWidget {
  final ZxFormModel model;
  final ZxFieldDef field;
  final bool editable;
  final bool last;
  final ZxFormActions actions;
  final bool compactLabel;

  const _SelectCustomField({
    required this.model,
    required this.field,
    required this.editable,
    required this.last,
    required this.actions,
    this.compactLabel = false,
  });

  @override
  State<_SelectCustomField> createState() => _SelectCustomFieldState();
}

class _SelectCustomFieldState extends State<_SelectCustomField> {
  bool _open = false;
  final TextEditingController _customCtrl = TextEditingController();

  @override
  void didUpdateWidget(covariant _SelectCustomField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.field.key != widget.field.key) {
      _open = false;
      _customCtrl.clear();
    }
  }

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final field = widget.field;
    final model = widget.model;
    final raw = (model.value(field.key) ?? '').toString();
    final label = raw.isEmpty ? '' : model.optionLabel(field);
    final hasValue = raw.isNotEmpty;
    final hasOptions = field.effectiveOptions.isNotEmpty;
    final pickerOnly = field.isPicker;
    final active = _open && !pickerOnly;

    final row = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: !widget.editable
          ? null
          : () {
              if (pickerOnly) {
                widget.actions.onPicker
                    ?.call(field.pickerAction ?? 'category-picker');
                return;
              }
              if (hasOptions || !pickerOnly) {
                setState(() => _open = !_open);
              }
            },
      child: Container(
        padding: widget.compactLabel
            ? const EdgeInsets.symmetric(horizontal: 0, vertical: 6)
            : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: active ? ZxColors.gray50 : Colors.transparent,
          border: widget.last || widget.compactLabel || active
              ? null
              : const Border(
                  bottom: BorderSide(color: ZxColors.borderLight, width: 1)),
        ),
        child: Row(
          children: [
            if (widget.compactLabel)
              Text(
                field.label,
                style: const TextStyle(fontSize: 13, color: ZxColors.gray500),
              )
            else
              SizedBox(
                width: 82,
                child: Text(
                  field.label,
                  style: const TextStyle(fontSize: 13, color: ZxColors.gray500),
                ),
              ),
            SizedBox(width: widget.compactLabel ? 6 : 10),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  hasValue
                      ? (label.isEmpty ? raw : label)
                      : (field.placeholder ?? '请选择'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: hasValue ? FontWeight.w500 : FontWeight.w400,
                    color: active
                        ? ZxColors.primary
                        : (hasValue ? ZxColors.textPrimary : ZxColors.gray300),
                  ),
                ),
              ),
            ),
            if (widget.editable) ...[
              const SizedBox(width: 6),
              ZxChevron(open: active),
            ],
          ],
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        AnimatedSize(
          duration: ZxTheme.of(context).motion.tiny,
          curve: ZxTheme.of(context).motion.easeOut,
          alignment: Alignment.topCenter,
          child: (active)
              ? Container(
                  decoration: BoxDecoration(
                    color: ZxTheme.of(context).surface.controlBackground,
                    border: const Border(
                      top: BorderSide(color: ZxColors.borderLight, width: 1),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (hasOptions)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 236),
                          child: SingleChildScrollView(
                            child: Column(
                              children: field.effectiveOptions.map((opt) {
                                final sel = opt.value == raw;
                                return InkWell(
                                  onTap: () {
                                    model.setValue(field.key, opt.value);
                                    setState(() => _open = false);
                                  },
                                  child: Container(
                                    height: 40,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 18),
                                    decoration: const BoxDecoration(
                                      border: Border(
                                        bottom: BorderSide(
                                          color: ZxColors.gray50,
                                          width: 1,
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            opt.label,
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: sel
                                                  ? FontWeight.w700
                                                  : FontWeight.w400,
                                              color: sel
                                                  ? ZxColors.primary
                                                  : ZxColors.textPrimary,
                                            ),
                                          ),
                                        ),
                                        if (sel)
                                          const Text(
                                            '✓',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              color: ZxColors.primary,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 14),
                          child: Text(
                            '暂无库数据，可直接输入自定义${field.label}',
                            style: const TextStyle(
                                fontSize: 13, color: ZxColors.gray400),
                          ),
                        ),
                      Container(
                        padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                        color: ZxColors.gray50,
                        child: Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 36,
                                child: TextField(
                                  controller: _customCtrl,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    color: ZxColors.textPrimary,
                                  ),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    filled: true,
                                    fillColor: ZxTheme.of(context)
                                        .surface
                                        .controlBackground,
                                    hintText: '自定义${field.label}',
                                    hintStyle: const TextStyle(
                                      fontSize: 15,
                                      color: ZxColors.gray300,
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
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
                                      borderSide: const BorderSide(
                                        color: ZxColors.primary,
                                        width: 1.5,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ZxPressable(
                              pressedScale:
                                  ZxTheme.of(context).motion.pressSubtle,
                              onTap: () {
                                final v = _customCtrl.text.trim();
                                if (v.isEmpty) return;
                                model.setValue(field.key, v);
                                _customCtrl.clear();
                                setState(() => _open = false);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 15,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: ZxColors.primary,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Text(
                                  '确定',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _TagsField extends StatefulWidget {
  final ZxFormModel model;
  final ZxFieldDef field;
  final bool editable;
  final bool last;

  const _TagsField({
    required this.model,
    required this.field,
    required this.editable,
    required this.last,
  });

  @override
  State<_TagsField> createState() => _TagsFieldState();
}

class _TagsFieldState extends State<_TagsField> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  List<String> get _tags {
    final v = widget.model.value(widget.field.key);
    if (v is List) return v.map((e) => e.toString()).toList();
    return const [];
  }

  void _add() {
    if (!widget.editable) return;
    final v = _ctrl.text.trim();
    if (v.isEmpty) return;
    final next = _tags;
    if (!next.contains(v)) next.add(v);
    widget.model.setValue(widget.field.key, next);
    _ctrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final tags = _tags;
    return Container(
      decoration: BoxDecoration(
        border: widget.last
            ? null
            : const Border(
                bottom: BorderSide(color: ZxColors.borderLight, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                SizedBox(
                  width: 82,
                  child: Text(
                    widget.field.label,
                    style:
                        const TextStyle(fontSize: 13, color: ZxColors.gray500),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (tags.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < tags.length; i++)
                          GestureDetector(
                            onTap: () {
                              if (!widget.editable) return;
                              final next = List<String>.from(tags)..removeAt(i);
                              widget.model.setValue(widget.field.key, next);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: ZxColors.primarySoft,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    tags[i],
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: ZxColors.primary,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Text(
                                    '×',
                                    style: TextStyle(
                                      fontSize: 15,
                                      height: 1,
                                      color: ZxColors.primary600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                SizedBox(
                  height: 34,
                  child: TextField(
                    controller: _ctrl,
                    enabled: widget.editable,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _add(),
                    style: const TextStyle(
                        fontSize: 15, color: ZxColors.textPrimary),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor:
                          ZxTheme.of(context).surface.fieldMutedBackground,
                      hintText: '输入标签，回车添加',
                      hintStyle: const TextStyle(
                          fontSize: 15, color: ZxColors.gray300),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: const BorderSide(
                            color: ZxColors.primary, width: 1.5),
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
}

class _ImageField extends StatefulWidget {
  final ZxFormModel model;
  final ZxFieldDef field;
  final bool editable;
  final ZxFormActions actions;

  const _ImageField({
    required this.model,
    required this.field,
    required this.editable,
    required this.actions,
  });

  @override
  State<_ImageField> createState() => _ImageFieldState();
}

class _ImageFieldState extends State<_ImageField> {
  bool _panelOpen = false;
  bool _linkOpen = false;
  final TextEditingController _linkCtrl = TextEditingController();

  @override
  void dispose() {
    _linkCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final url = (widget.model.value(widget.field.key) ?? '').toString();
    final name = (widget.model.value('spuName') ?? '').toString();
    final initial = name.isNotEmpty ? name.substring(0, 1) : '商';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.editable
                ? () => setState(() => _panelOpen = !_panelOpen)
                : null,
            child: Container(
              width: 82,
              height: 82,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ZxColors.gray50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: ZxColors.gray100),
              ),
              child: Text(
                url.isNotEmpty ? '图' : initial,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: ZxColors.primary,
                ),
              ),
            ),
          ),
          if (_panelOpen)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _action(
                      '拍照',
                      () =>
                          widget.actions.onToast?.call('请在「商品详情」编辑态使用主图拍摄上传')),
                  _action('从相册选择',
                      () => widget.actions.onToast?.call('请在「商品详情」编辑态从相册选择上传')),
                  _action('输入图片链接', () {
                    _linkCtrl.text = url;
                    setState(() => _linkOpen = true);
                  }),
                  if (url.isNotEmpty)
                    _action('删除主图', () {
                      widget.model.setValue(widget.field.key, '');
                      setState(() => _panelOpen = false);
                    }, danger: true),
                ],
              ),
            ),
          if (_linkOpen)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 34,
                      child: TextField(
                        controller: _linkCtrl,
                        style: const TextStyle(
                            fontSize: 15, color: ZxColors.textPrimary),
                        decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor:
                              ZxTheme.of(context).surface.fieldMutedBackground,
                          hintText: '请输入图片链接',
                          hintStyle: const TextStyle(
                              fontSize: 15, color: ZxColors.gray300),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: () {
                      final v = _linkCtrl.text.trim();
                      if (v.isEmpty) {
                        widget.actions.onToast?.call('请输入图片链接');
                        return;
                      }
                      widget.model.setValue(widget.field.key, v);
                      setState(() {
                        _linkOpen = false;
                        _panelOpen = false;
                      });
                    },
                    child: Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: ZxColors.primary,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        '确定',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: () => setState(() => _linkOpen = false),
                    child: Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: ZxColors.gray50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: ZxColors.border),
                      ),
                      child: const Text(
                        '取消',
                        style: TextStyle(fontSize: 13, color: ZxColors.gray500),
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

  Widget _action(String label, VoidCallback onTap, {bool danger = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: danger
              ? ZxColors.dangerSoft
              : ZxTheme.of(context).surface.fieldBackground,
          borderRadius: BorderRadius.circular(15),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: danger ? ZxColors.danger : ZxColors.gray600,
          ),
        ),
      ),
    );
  }
}

class _PriceMatrixField extends StatelessWidget {
  final ZxFormModel model;
  final ZxFieldDef field;
  final bool editable;
  final bool last;

  const _PriceMatrixField({
    required this.model,
    required this.field,
    required this.editable,
    required this.last,
  });

  /// H5 `SYSTEM_PRICE_TYPES` 顺序：成本/批发/零售/门店/小程序。
  static const List<List<String>> _rows = [
    ['成本价', 'costPrice'],
    ['批发价', 'wholesalePrice'],
    ['零售价', 'retailPrice'],
    ['门店价', 'storePrice'],
    ['小程序价', 'miniappPrice'],
  ];

  List<ZxUnit> _units() {
    final raw = model.value('units');
    final units = raw is List ? raw.whereType<ZxUnit>().toList() : <ZxUnit>[];
    if (units.isNotEmpty) return units;
    final mainUnit = (model.value('mainUnit') ?? '').toString();
    return [
      ZxUnit(
        name: mainUnit.isEmpty ? '单位' : mainUnit,
        baseFactor: 1,
        isBase: true,
        isMain: true,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final units = _units();
    final baseFactor =
        units.first.baseFactor <= 0 ? 1.0 : units.first.baseFactor;
    return Container(
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(
                bottom: BorderSide(color: ZxColors.borderLight, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (_, constraints) {
              const minTableWidth = 82.0 + 3 * 76.0;
              final width = constraints.maxWidth > minTableWidth
                  ? constraints.maxWidth
                  : minTableWidth;
              final colWidth = (width - 82.0) / units.length;
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: width,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          _cell('', width: 82, header: true),
                          for (var i = 0; i < units.length; i++)
                            _unitHeader(units[i],
                                isBase: i == 0, width: colWidth),
                        ],
                      ),
                      for (var r = 0; r < _rows.length; r++)
                        Container(
                          decoration: const BoxDecoration(
                            border: Border(
                              top:
                                  BorderSide(color: ZxColors.gray100, width: 1),
                            ),
                          ),
                          child: Row(
                            children: [
                              _cell(_rows[r][0],
                                  width: 82, header: true, alignLeft: true),
                              for (var i = 0; i < units.length; i++)
                                _priceCell(
                                  key: _rows[r][1],
                                  ratio: units[i].baseFactor / baseFactor,
                                  width: colWidth,
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Text(
              '主辅单位价格双向自动换算填充：修改任一单位价格，其余单位价格按换算率联动重算',
              style:
                  TextStyle(fontSize: 13, color: ZxColors.gray400, height: 1.6),
            ),
          ),
        ],
      ),
    );
  }

  Widget _unitHeader(ZxUnit unit,
      {required bool isBase, required double width}) {
    return Container(
      width: width,
      height: 44,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: ZxColors.gray50,
        border: Border(
          left: BorderSide(color: ZxColors.gray100, width: 1),
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            isBase ? '基础单位' : '辅单位',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: isBase ? ZxColors.primary : ZxColors.gray500,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            unit.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: ZxColors.gray400,
            ),
          ),
        ],
      ),
    );
  }

  Widget _cell(String text,
      {required double width,
      bool header = false,
      bool primary = false,
      bool alignLeft = false}) {
    return Container(
      width: width,
      height: 44,
      alignment: alignLeft ? Alignment.centerLeft : Alignment.center,
      padding: EdgeInsets.only(left: alignLeft ? 16 : 0, right: 4),
      decoration: const BoxDecoration(
        color: ZxColors.gray50,
        border: Border(left: BorderSide(color: ZxColors.gray100, width: 1)),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 13,
          fontWeight: header ? FontWeight.w600 : FontWeight.w400,
          color: primary ? ZxColors.primary : ZxColors.gray500,
        ),
      ),
    );
  }

  Widget _priceCell({
    required String key,
    required double ratio,
    required double width,
  }) {
    final baseValue = zxToNumber(model.value(key));
    final shown = baseValue * ratio;
    return Container(
      width: width,
      height: 44,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      decoration: const BoxDecoration(
        border: Border(left: BorderSide(color: ZxColors.gray100, width: 1)),
      ),
      child: editable
          ? ZxBoundTextField(
              value: _fmtPrice(shown),
              enabled: true,
              textAlign: TextAlign.center,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                fontFamily: 'monospace',
                color: ZxColors.textPrimary,
              ),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: ZxThemeCenter.tokens.surface.fieldBackground,
                hintText: '0.00',
                hintStyle:
                    const TextStyle(fontSize: 13, color: ZxColors.gray300),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide:
                      const BorderSide(color: ZxColors.primary, width: 1.2),
                ),
              ),
              onChanged: (raw) {
                final parsed = double.tryParse(raw.trim());
                if (parsed == null) return;
                final nextBase = ratio <= 0 ? parsed : parsed / ratio;
                model.setValue(key, nextBase);
              },
            )
          : Text(
              shown == 0 ? '—' : zxFormatAdaptive(shown),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: ZxColors.gray400,
                fontFamily: 'monospace',
              ),
            ),
    );
  }

  static String _fmtPrice(double v) => zxFormatAdaptive(v);
}

class _UnitChainField extends StatelessWidget {
  final ZxFormModel model;
  final ZxFieldDef field;
  final bool editable;
  final bool last;

  const _UnitChainField({
    required this.model,
    required this.field,
    required this.editable,
    required this.last,
  });

  List<ZxUnit> _units() {
    final raw = model.value(field.key);
    return raw is List ? raw.whereType<ZxUnit>().toList() : <ZxUnit>[];
  }

  static double _gcd(double a, double b) {
    var x = a.abs();
    var y = b.abs();
    if (x == 0 || y == 0) return 1;
    while (y > 1e-9) {
      final t = x % y;
      x = y;
      y = t;
    }
    return x < 1e-9 ? 1 : x;
  }

  static String _fmtFactor(double v) => zxFormatAdaptive(v);

  void _update(ZxUnit unit,
      {String? name, double? baseFactor, String? barcode}) {
    if (name != null) unit.name = name;
    if (baseFactor != null && baseFactor > 0) unit.baseFactor = baseFactor;
    if (barcode != null) unit.barcode = barcode;
    model.setValue(field.key, _units());
  }

  void _removeUnit(int index) {
    final units = _units();
    if (units.length <= 1) return;
    units.removeAt(index);
    model.setValue(field.key, units);
  }

  void _toast(BuildContext context, String msg) {
    showZxToast(context, msg);
  }

  Future<void> _openAddUnit(BuildContext context) async {
    final ctrl = TextEditingController();
    final name = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '添加辅单位',
      barrierColor: ZxColors.black45,
      transitionDuration: ZxThemeCenter.tokens.motion.modal,
      pageBuilder: (ctx, _, __) {
        return Material(
          color: Colors.transparent,
          child: AnimatedPadding(
            duration: ZxThemeCenter.tokens.motion.micro,
            curve: ZxThemeCenter.tokens.motion.easeOut,
            padding:
                EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: ZxTheme.of(ctx).surface.sheetBackground,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(
                      ZxTheme.of(ctx).spacing.sheetRadius,
                    ),
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                '添加辅单位',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                  color: ZxColors.textPrimary,
                                ),
                              ),
                            ),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => Navigator.of(ctx).pop(),
                              child: const SizedBox(
                                width: 36,
                                height: 36,
                                child: Center(
                                  child: Text(
                                    '×',
                                    style: TextStyle(
                                        fontSize: 22, color: ZxColors.gray400),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          '从单位库中选择，或直接输入自定义单位。新辅单位接在当前最后一个单位之后，价格按换算率自动填充。',
                          style: TextStyle(
                            fontSize: 13,
                            color: ZxColors.gray400,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: ctrl,
                          autofocus: true,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
                          style: const TextStyle(
                              fontSize: 15, color: ZxColors.textPrimary),
                          decoration: InputDecoration(
                            isDense: true,
                            filled: true,
                            fillColor: ZxTheme.of(context)
                                .surface
                                .fieldMutedBackground,
                            hintText: '搜索单位库 / 输入自定义单位',
                            hintStyle: const TextStyle(
                                fontSize: 15, color: ZxColors.gray300),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 12),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide:
                                  const BorderSide(color: ZxColors.border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide:
                                  const BorderSide(color: ZxColors.border),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(
                                  color: ZxColors.primary, width: 1.5),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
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
                                    border: Border.all(color: ZxColors.border),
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
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () =>
                                    Navigator.of(ctx).pop(ctrl.text.trim()),
                                child: Container(
                                  height: 44,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: ZxColors.primary,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: const Text(
                                    '添加',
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
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (_, anim, __, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: ZxThemeCenter.tokens.motion.easeOut,
          reverseCurve: ZxThemeCenter.tokens.motion.easeIn,
        );
        return SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
              .animate(curved),
          child: child,
        );
      },
    );
    // 弹层退场动画期间 TextField 仍引用控制器，待动画结束后再释放。
    Future<void>.delayed(
        ZxThemeCenter.tokens.motion.searchDebounce, ctrl.dispose);
    if (name == null) return;
    final units = _units();
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      _toast(context, '请输入单位名称');
      return;
    }
    if (units.any((u) => u.name == trimmed)) {
      _toast(context, '单位「$trimmed」已存在');
      return;
    }
    final prev = units.isNotEmpty ? units.last : null;
    units.add(
      ZxUnit(
        name: trimmed,
        baseFactor: prev != null && prev.baseFactor > 0 ? prev.baseFactor : 1,
        isBase: units.isEmpty,
        isMain: units.isEmpty,
      ),
    );
    model.setValue(field.key, units);
    _toast(context, '已添加辅单位「$trimmed」，价格已按换算率自动填充');
  }

  Future<void> _scanUnit(BuildContext context, ZxUnit unit) async {
    final scan =
        await zxCameraScan(hint: '录入「${unit.name}」条码', continuous: false);
    if (!context.mounted) return;
    var code = scan.codes.isNotEmpty ? scan.codes.first : null;
    if (code == null) {
      if (scan.cancelled) return;
      code = await showZxScanSheet(context);
      if (!context.mounted || code == null || code.trim().isEmpty) return;
    }
    _update(unit, barcode: code.trim());
    if (context.mounted) {
      _toast(context, '已录入「${unit.name}」条码 ${code.trim()}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final units = _units();
    final rows = <Widget>[];
    for (var i = 1; i < units.length; i++) {
      rows.add(_buildRow(context, units, i));
    }
    final chainText = <String>[];
    for (var i = 1; i < units.length; i++) {
      final prev = units[i - 1];
      final cur = units[i];
      final g = _gcd(cur.baseFactor, prev.baseFactor);
      final a = cur.baseFactor / g;
      final b = prev.baseFactor / g;
      chainText
          .add('${_fmtFactor(a)} ${prev.name} = ${_fmtFactor(b)} ${cur.name}');
    }

    return Container(
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(
                bottom: BorderSide(color: ZxColors.borderLight, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (units.length > 1)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 5),
              color: ZxColors.gray50,
              child: const Text(
                '辅单位换算（逐级折算，主单位在前）',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: ZxColors.gray400,
                ),
              ),
            )
          else
            Container(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 13),
              color: ZxColors.gray50,
              child: const Text(
                '当前只有基础单位，无需换算。添加辅单位后可逐级设置换算。',
                style: TextStyle(
                    fontSize: 13, color: ZxColors.gray400, height: 1.7),
              ),
            ),
          ...rows,
          if (chainText.isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 9, 16, 12),
              decoration: const BoxDecoration(
                color: ZxColors.gray50,
                border: Border(
                  top: BorderSide(color: ZxColors.borderLight, width: 1),
                ),
              ),
              child: Text(
                chainText.join('，'),
                style: const TextStyle(
                  fontSize: 13,
                  color: ZxColors.gray400,
                  height: 1.6,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          if (editable)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openAddUnit(context),
                child: Container(
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ZxTheme.of(context).surface.controlBackground,
                    borderRadius: BorderRadius.circular(
                      ZxTheme.of(context).spacing.inputRadius,
                    ),
                    border: Border.all(color: ZxColors.border, width: 1.5),
                  ),
                  child: const Text(
                    '＋ 添加辅单位',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: ZxColors.gray600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRow(BuildContext context, List<ZxUnit> units, int i) {
    final prev = units[i - 1];
    final cur = units[i];
    final g = _gcd(cur.baseFactor, prev.baseFactor);
    final a = cur.baseFactor / g;
    final b = prev.baseFactor / g;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: const BoxDecoration(
        border:
            Border(bottom: BorderSide(color: ZxColors.borderLight, width: 1)),
      ),
      child: Row(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 28),
            child: Text(
              cur.name,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: ZxColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 6),
          _factorInput(
            value: _fmtFactor(a),
            enabled: editable,
            onChanged: (raw) {
              final next = double.tryParse(raw.trim());
              if (next == null || next <= 0) return;
              _update(cur, baseFactor: prev.baseFactor * next / b);
            },
          ),
          const SizedBox(width: 3),
          _unitName(prev.name),
          const SizedBox(width: 3),
          const Text(
            '=',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: ZxColors.gray500,
            ),
          ),
          const SizedBox(width: 3),
          _factorInput(
            value: _fmtFactor(b),
            enabled: editable,
            onChanged: (raw) {
              final next = double.tryParse(raw.trim());
              if (next == null || next <= 0) return;
              _update(cur, baseFactor: prev.baseFactor * a / next);
            },
          ),
          const SizedBox(width: 3),
          _unitName(cur.name),
          const SizedBox(width: 6),
          Expanded(
            child: Container(
              height: 34,
              decoration: BoxDecoration(
                color: ZxColors.gray50,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  if (editable)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _scanUnit(context, cur),
                      child: const Padding(
                        padding: EdgeInsets.only(left: 7, right: 3),
                        child: ZxScanIcon(size: 14, color: ZxColors.gray400),
                      ),
                    ),
                  Expanded(
                    child: ZxBoundTextField(
                      value: cur.barcode,
                      enabled: editable,
                      style: const TextStyle(
                        fontSize: 13,
                        fontFamily: 'monospace',
                        color: ZxColors.textPrimary,
                      ),
                      onChanged: (v) => _update(cur, barcode: v),
                      decoration: const InputDecoration(
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        hintText: '条码',
                        hintStyle:
                            TextStyle(fontSize: 13, color: ZxColors.gray300),
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (editable) ...[
            const SizedBox(width: 3),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _removeUnit(i),
              child: Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: ZxColors.gray100,
                  shape: BoxShape.circle,
                ),
                child: const Text(
                  '×',
                  style: TextStyle(
                    fontSize: 15,
                    height: 1,
                    color: ZxColors.gray500,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _factorInput({
    required String value,
    required bool enabled,
    required ValueChanged<String> onChanged,
  }) {
    return SizedBox(
      width: 36,
      height: 28,
      child: ZxBoundTextField(
        value: value,
        enabled: enabled,
        textAlign: TextAlign.center,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          fontFamily: 'monospace',
          color: ZxColors.textPrimary,
        ),
        onChanged: onChanged,
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: ZxThemeCenter.tokens.surface.fieldBackground,
          hintText: '1',
          hintStyle: const TextStyle(fontSize: 13, color: ZxColors.gray300),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: ZxColors.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: ZxColors.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: ZxColors.primary, width: 1.2),
          ),
        ),
      ),
    );
  }

  Widget _unitName(String name) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 30),
      child: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13, color: ZxColors.gray500),
      ),
    );
  }
}

/// H5 `.scan-ic`：四角框 + 扫描线（主色）。
class ZxScanIcon extends StatelessWidget {
  final double size;
  final Color color;

  const ZxScanIcon({this.size = 16, this.color = ZxColors.primary});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size),
      painter: _ScanIconPainter(color: color),
    );
  }
}

class _ScanIconPainter extends CustomPainter {
  final Color color;

  const _ScanIconPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final s = size.width;
    const c = 4.2;
    // tl
    canvas.drawPath(
      Path()
        ..moveTo(0, c)
        ..lineTo(0, 0)
        ..lineTo(c, 0),
      paint,
    );
    // tr
    canvas.drawPath(
      Path()
        ..moveTo(s - c, 0)
        ..lineTo(s, 0)
        ..lineTo(s, c),
      paint,
    );
    // bl
    canvas.drawPath(
      Path()
        ..moveTo(0, s - c)
        ..lineTo(0, s)
        ..lineTo(c, s),
      paint,
    );
    // br
    canvas.drawPath(
      Path()
        ..moveTo(s - c, s)
        ..lineTo(s, s)
        ..lineTo(s, s - c),
      paint,
    );
    // scan line
    canvas.drawLine(
      Offset(1.5, s * 0.5),
      Offset(s - 1.5, s * 0.5),
      paint..strokeWidth = 1.4,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
