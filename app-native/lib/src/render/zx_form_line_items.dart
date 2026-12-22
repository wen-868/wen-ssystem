/// ZXForm 商品明细模板（对齐 H5 `ZxFormLineItems.vue` 销售变体）
///
/// 同 SKU 可多行不合并；单价为手填时切换客户性质不覆盖；0 元行保留赠送标记；
/// 行内数量步进、单位切换、删除、追溯码录入；汇总由模型实时重算。

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../form/form_controller.dart';
import '../form/form_definition.dart';
import 'zx_form_actions.dart';
import 'zx_form_field.dart';
import 'zx_form_primitives.dart';
import 'zx_form_sheets.dart';
import 'zx_theme.dart';

class ZxFormLineItemsView extends StatelessWidget {
  final ZxFormModel model;
  final ZxFieldDef field;
  final bool editable;
  final ZxFormActions actions;

  const ZxFormLineItemsView({
    Key? key,
    required this.model,
    required this.field,
    required this.editable,
    required this.actions,
  }) : super(key: key);

  bool get _isSale => field.variant == 'sale';

  @override
  Widget build(BuildContext context) {
    final rows = model.rows(field.key);
    final errors = model.errorsOf(field.key);
    final title = _isSale ? '商品明细' : '明细行（同商品可多行，不自动合并）';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: ZxColors.textPrimary,
                  ),
                ),
              ),
              if (_isSale)
                Text(
                  '${rows.length} 种',
                  style: const TextStyle(fontSize: 13, color: ZxColors.gray400),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                errors.isNotEmpty ? errors.first : '暂无商品，点击下方「添加商品」或「扫码」快速录入',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: errors.isNotEmpty ? ZxColors.danger : ZxColors.gray400,
                ),
              ),
            )
          else
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: _isSale
                    ? _SaleRowCard(
                        model: model,
                        fieldKey: field.key,
                        row: row,
                        editable: editable,
                        actions: actions,
                      )
                    : _GenericRowCard(
                        model: model,
                        fieldKey: field.key,
                        row: row,
                        editable: editable,
                      ),
              ),
          if (errors.isNotEmpty && rows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                errors.first,
                style: const TextStyle(fontSize: 13, color: ZxColors.danger),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _AddButton(
                  label: field.addLabel ?? (_isSale ? '添加商品' : '添加明细行'),
                  primaryBorder: true,
                  enabled: editable,
                  onTap: () => actions.onAddProduct?.call(),
                ),
              ),
              if (_isSale) ...[
                const SizedBox(width: 6),
                Expanded(
                  child: _AddButton(
                    label: field.scanLabel ?? '扫码',
                    primaryBorder: false,
                    enabled: editable,
                    onTap: () => actions.onScanAdd?.call(),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _AddButton extends StatelessWidget {
  final String label;
  final bool primaryBorder;
  final bool enabled;
  final VoidCallback onTap;

  const _AddButton({
    required this.label,
    required this.primaryBorder,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ZxPressable(
      pressedScale: 0.97,
      enabled: enabled,
      onTap: onTap,
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: Container(
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: ZxColors.surface,
            borderRadius: BorderRadius.circular(ZxRadius.md),
            border: Border.all(
              color: primaryBorder ? ZxColors.primary : ZxColors.border,
            ),
          ),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              color: ZxColors.primary,
            ),
          ),
        ),
      ),
    );
  }
}

class _SaleRowCard extends StatelessWidget {
  final ZxFormModel model;
  final String fieldKey;
  final ZxLineItem row;
  final bool editable;
  final ZxFormActions actions;

  const _SaleRowCard({
    required this.model,
    required this.fieldKey,
    required this.row,
    required this.editable,
    required this.actions,
  });

  String get _displayName =>
      row.productName.isNotEmpty ? row.productName : row.skuName;

  @override
  Widget build(BuildContext context) {
    final isGift = row.isGift || row.unitPrice == 0;
    final mainUnit = row.mainUnit.isNotEmpty
        ? row.mainUnit
        : (row.inputUnit.isNotEmpty ? row.inputUnit : '');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(ZxRadius.md),
        border: Border.all(color: ZxColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _displayName.isEmpty ? '未选择商品' : _displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: ZxColors.textPrimary,
                  ),
                ),
              ),
              if (isGift)
                Container(
                  margin: const EdgeInsets.only(left: 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: ZxColors.primarySoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    '0 元赠送',
                    style: TextStyle(fontSize: 13, color: ZxColors.primary),
                  ),
                ),
              if (row.spec.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Text(
                    row.spec,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(fontSize: 11, color: ZxColors.gray500),
                  ),
                ),
              const SizedBox(width: 6),
              Text(
                zxFormatMoney(row.amount),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: ZxColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Text(
                '单价',
                style: TextStyle(fontSize: 13, color: ZxColors.gray500),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 3,
                child: SizedBox(
                  height: 28,
                  child: ZxBoundTextField(
                    value: row.unitPrice,
                    enabled: editable,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(
                      fontSize: 13,
                      color: ZxColors.textPrimary,
                    ),
                    decoration: _compactDeco('单价'),
                    onChanged: (raw) {
                      final price = raw.trim().isEmpty ? 0.0 : zxToNumber(raw);
                      model.updateRow(fieldKey, row.id, (r) {
                        r.unitPrice = price;
                        r.isGift = price == 0;
                        r.priceManual = true;
                      });
                    },
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '/$mainUnit',
                style: const TextStyle(fontSize: 13, color: ZxColors.gray500),
              ),
              const SizedBox(width: 4),
              _QtyButton(
                symbol: '−',
                enabled: editable,
                onTap: () {
                  model.updateRow(fieldKey, row.id, (r) {
                    r.inputQty = math.max(0, r.inputQty - 1).toDouble();
                  });
                },
              ),
              const SizedBox(width: 2),
              SizedBox(
                width: 42,
                height: 24,
                child: ZxBoundTextField(
                  value: row.inputQty,
                  enabled: editable,
                  textAlign: TextAlign.center,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(
                    fontSize: 13,
                    color: ZxColors.textPrimary,
                  ),
                  decoration: _compactDeco('数量'),
                  onChanged: (raw) {
                    final qty = raw.trim().isEmpty ? 0.0 : zxToNumber(raw);
                    model.updateRow(fieldKey, row.id, (r) {
                      r.inputQty = qty < 0 ? 0 : qty;
                    });
                  },
                ),
              ),
              const SizedBox(width: 2),
              _QtyButton(
                symbol: '+',
                enabled: editable,
                onTap: () {
                  model.updateRow(fieldKey, row.id, (r) {
                    r.inputQty = math.max(0, r.inputQty + 1).toDouble();
                  });
                },
              ),
              const SizedBox(width: 4),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: editable ? () => _pickUnit(context) : null,
                child: Container(
                  height: 28,
                  constraints: const BoxConstraints(minWidth: 38),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ZxColors.surface,
                    borderRadius: BorderRadius.circular(ZxRadius.md),
                    border: Border.all(color: ZxColors.border),
                  ),
                  child: Text(
                    row.inputUnit.isEmpty ? '单位' : row.inputUnit,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      color: ZxColors.textPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap:
                    editable ? () => model.removeRow(fieldKey, row.id) : null,
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    '删除',
                    style: TextStyle(fontSize: 13, color: ZxColors.danger),
                  ),
                ),
              ),
            ],
          ),
          if (row.traceEnabled)
            _TraceRow(model: model, fieldKey: fieldKey, row: row),
        ],
      ),
    );
  }

  Future<void> _pickUnit(BuildContext context) async {
    if (row.units.isEmpty) return;
    final units = row.units;
    final picked = await showZxPickerSheet<String>(
      context: context,
      title: '选择单位',
      options: units
          .map((u) => ZxSheetOption<String>(
                title: u.name,
                subtitle: zxUnitRelationText(
                  u,
                  row.mainUnit.isNotEmpty ? row.mainUnit : row.inputUnit,
                  units,
                ),
                meta: u.name == row.inputUnit ? '当前' : '',
                value: u.name,
              ))
          .toList(),
      emptyText: '暂无可选单位',
      maxHeightFactor: 0.6,
    );
    if (picked != null) {
      model.updateRow(fieldKey, row.id, (r) {
        r.inputUnit = picked;
      });
    }
  }

  InputDecoration _compactDeco(String hint) {
    return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: ZxColors.surface,
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 13, color: ZxColors.gray300),
      contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(ZxRadius.md),
        borderSide: const BorderSide(color: ZxColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(ZxRadius.md),
        borderSide: const BorderSide(color: ZxColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(ZxRadius.md),
        borderSide: const BorderSide(color: ZxColors.primary, width: 1.5),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(ZxRadius.md),
        borderSide: const BorderSide(color: ZxColors.border),
      ),
    );
  }
}

class _QtyButton extends StatelessWidget {
  final String symbol;
  final bool enabled;
  final VoidCallback onTap;

  const _QtyButton({
    required this.symbol,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ZxPressable(
      pressedScale: 0.92,
      enabled: enabled,
      onTap: onTap,
      child: Container(
        width: 24,
        height: 24,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: ZxColors.surface,
          borderRadius: BorderRadius.circular(ZxRadius.md),
          border: Border.all(color: ZxColors.border),
        ),
        child: Text(
          symbol,
          style: const TextStyle(
            fontSize: 15,
            height: 1,
            color: ZxColors.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _TraceRow extends StatefulWidget {
  final ZxFormModel model;
  final String fieldKey;
  final ZxLineItem row;

  const _TraceRow({
    required this.model,
    required this.fieldKey,
    required this.row,
  });

  @override
  State<_TraceRow> createState() => _TraceRowState();
}

class _TraceRowState extends State<_TraceRow> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _commit() {
    final raw = _ctrl.text.trim();
    if (raw.isEmpty) return;
    widget.model.updateRow(widget.fieldKey, widget.row.id, (r) {
      if (!r.traceCodes.contains(raw)) r.traceCodes.add(raw);
    });
    _ctrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final codes = widget.row.traceCodes;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          const Text(
            '追溯码',
            style: TextStyle(fontSize: 13, color: ZxColors.gray500),
          ),
          if (codes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Wrap(
                spacing: 3,
                children: codes
                    .map((c) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          margin: const EdgeInsets.only(right: 3),
                          decoration: BoxDecoration(
                            color: ZxColors.background,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            c,
                            style: const TextStyle(
                              fontSize: 11,
                              color: ZxColors.gray500,
                            ),
                          ),
                        ))
                    .toList(),
              ),
            ),
          const SizedBox(width: 4),
          Expanded(
            child: SizedBox(
              height: 28,
              child: TextField(
                controller: _ctrl,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _commit(),
                style:
                    const TextStyle(fontSize: 13, color: ZxColors.textPrimary),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: ZxColors.surface,
                  hintText: '录入 / 扫描追溯码，回车确认',
                  hintStyle:
                      const TextStyle(fontSize: 13, color: ZxColors.gray300),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(ZxRadius.md),
                    borderSide: const BorderSide(color: ZxColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(ZxRadius.md),
                    borderSide: const BorderSide(color: ZxColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(ZxRadius.md),
                    borderSide:
                        const BorderSide(color: ZxColors.primary, width: 1.5),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          const Text(
            '扫码',
            style: TextStyle(fontSize: 13, color: ZxColors.primary),
          ),
        ],
      ),
    );
  }
}

class _GenericRowCard extends StatelessWidget {
  final ZxFormModel model;
  final String fieldKey;
  final ZxLineItem row;
  final bool editable;

  const _GenericRowCard({
    required this.model,
    required this.fieldKey,
    required this.row,
    required this.editable,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(ZxRadius.md),
        border: Border.all(color: ZxColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  row.skuName.isEmpty ? '未选择商品' : row.skuName,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: ZxColors.textPrimary,
                  ),
                ),
              ),
              Text(
                '#${model.rows(fieldKey).indexOf(row) + 1}',
                style: const TextStyle(fontSize: 13, color: ZxColors.gray400),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                row.inputUnit,
                style:
                    const TextStyle(fontSize: 13, color: ZxColors.textPrimary),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  zxFormatQty(row.inputQty),
                  style: const TextStyle(
                      fontSize: 13, color: ZxColors.textPrimary),
                ),
              ),
              Expanded(
                child: Text(
                  zxFormatMoney(row.unitPrice),
                  style: const TextStyle(
                      fontSize: 13, color: ZxColors.textPrimary),
                ),
              ),
              GestureDetector(
                onTap:
                    editable ? () => model.removeRow(fieldKey, row.id) : null,
                child: const Text(
                  '删除',
                  style: TextStyle(fontSize: 13, color: ZxColors.danger),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
