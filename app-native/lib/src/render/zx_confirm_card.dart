/// ZXForm Engine — 确认卡（人机协同最高频触点）
///
/// 补齐 v2.0 §6.1 的完整交互规格：
///  - 内容：单据摘要投影 + AI 操作依据 + 风险提示（L级原因）
///  - 可编辑字段集：每条迁移声明人可改哪些字段（可全锁/可全开）
///  - 批注：人可对任意字段加批注 → 沉淀商户偏好
///  - 动作：放行 / 修改后放行 / 驳回 / 升级
///  - 来源徽标：人填 / AI填 / 自动计算，一目了然
///
/// Dart 2.17 兼容。

import 'package:material_ui/material_ui.dart';

import '../core/schema.dart';
import '../core/engine.dart';
import 'zx_theme.dart';
import 'zx_form_view.dart';

/// 确认卡决策结果。
enum ZxConfirmAction {
  approve('放行'),
  modify('修改后放行'),
  reject('驳回'),
  escalate('升级');

  final String label;
  const ZxConfirmAction(this.label);
}

class ZxConfirmCard extends StatefulWidget {
  final ZxFormEngine engine;
  final TransitionRule rule;
  final ExecutionOutcome outcome;
  final void Function(ZxConfirmAction action, Map<String, dynamic> edits, String note) onDecide;

  const ZxConfirmCard({
    Key? key,
    required this.engine,
    required this.rule,
    required this.outcome,
    required this.onDecide,
  }) : super(key: key);

  @override
  _ZxConfirmCardState createState() => _ZxConfirmCardState();
}

class _ZxConfirmCardState extends State<ZxConfirmCard> {
  final Map<String, TextEditingController> _editControllers = {};
  final TextEditingController _noteController = TextEditingController();

  @override
  void dispose() {
    _editControllers.forEach((_, c) => c.dispose());
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gate = widget.rule.gate;
    final gateColor = gate == ZxGateLevel.l3
        ? ZxColors.danger
        : gate == ZxGateLevel.l2
            ? ZxColors.warning
            : ZxColors.primary;

    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ZxRadius.lg),
      ),
      child: Container(
        constraints: const BoxConstraints(maxHeight: 620),
        padding: const EdgeInsets.all(ZxSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 标题 + 门禁级别
            Row(
              children: [
                Icon(Icons.fact_check, color: gateColor, size: 22),
                const SizedBox(width: ZxSpacing.sm),
                Expanded(
                  child: Text(
                    '${widget.rule.label} · 确认卡',
                    style: ZxText.title,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: gateColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    gate.wire,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: gateColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: ZxSpacing.sm),
            Text(
              gate == ZxGateLevel.l3
                  ? '强确认：资金/改价/作废类动作，需老板本人二次确认'
                  : '确认卡：请核对 AI 填写内容，可改字段后放行',
              style: ZxText.caption,
            ),
            const Divider(height: ZxSpacing.xl),

            // 单据摘要投影
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _summarySection(context),
                    if (widget.rule.editableFields.isNotEmpty) ...[
                      const SizedBox(height: ZxSpacing.md),
                      _editableSection(context),
                    ],
                    const SizedBox(height: ZxSpacing.md),
                    _basisSection(context),
                    const SizedBox(height: ZxSpacing.md),
                    _noteField(context),
                  ],
                ),
              ),
            ),

            const SizedBox(height: ZxSpacing.md),
            _actionBar(context, gate),
          ],
        ),
      ),
    );
  }

  /// 单据摘要投影——关键字段 + 来源徽标。
  Widget _summarySection(BuildContext context) {
    final model = widget.engine.model;
    final keys = <String>['customer', 'warehouse', 'items', 'totalQty', 'totalAmount', 'receivable'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('单据摘要', style: ZxText.section),
        const SizedBox(height: ZxSpacing.sm),
        Container(
          padding: const EdgeInsets.all(ZxSpacing.md),
          decoration: BoxDecoration(
            color: ZxColors.background,
            borderRadius: BorderRadius.circular(ZxRadius.sm),
          ),
          child: Column(
            children: keys.map((key) {
              final f = model.field(key);
              if (f == null) return const SizedBox.shrink();
              final val = f.value is List
                  ? '${(f.value as List).length} 条明细'
                  : (f.value?.toString() ?? '—');
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    SizedBox(
                      width: 76,
                      child: Text(f.schema.label, style: ZxText.caption),
                    ),
                    Expanded(child: Text(val, style: ZxText.body)),
                    ZxSourceBadge(source: f.source),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  /// 可编辑字段集——每条迁移声明"确认时人可改哪些字段"。
  Widget _editableSection(BuildContext context) {
    final model = widget.engine.model;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('核对并修改', style: ZxText.section),
            const SizedBox(width: ZxSpacing.sm),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: ZxColors.humanTint,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                '${widget.rule.editableFields.length} 个字段可改',
                style: const TextStyle(fontSize: 11, color: ZxColors.success),
              ),
            ),
          ],
        ),
        const SizedBox(height: ZxSpacing.sm),
        ...widget.rule.editableFields.map((key) {
          final f = model.field(key);
          if (f == null) return const SizedBox.shrink();
          if (!_editControllers.containsKey(key)) {
            _editControllers[key] = TextEditingController(
              text: f.value?.toString() ?? '',
            );
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: ZxSpacing.sm),
            child: Row(
              children: [
                SizedBox(width: 76, child: Text(f.schema.label, style: ZxText.label)),
                Expanded(
                  child: TextField(
                    controller: _editControllers[key],
                    style: ZxText.body,
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: ZxColors.background,
                      hintText: '原值：${f.value ?? '空'}',
                      hintStyle: ZxText.body.copyWith(color: ZxColors.gray300),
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
                    ),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ],
    );
  }

  /// 操作依据——"为什么这么填"，来自联动轨迹。
  Widget _basisSection(BuildContext context) {
    final traces = widget.outcome.traces;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.auto_awesome, size: 15, color: ZxColors.primary),
            const SizedBox(width: ZxSpacing.xs),
            Text('AI 操作依据', style: ZxText.section),
          ],
        ),
        const SizedBox(height: ZxSpacing.xs),
        if (traces.isEmpty)
          Text('本次无自动填写', style: ZxText.caption)
        else
          ...traces.take(4).map((t) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.chevron_right, size: 14, color: ZxColors.textHint),
                  Expanded(
                    child: Text(
                      '${t.explain} → ${t.target}=${t.result}',
                      style: ZxText.caption,
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
      ],
    );
  }

  /// 批注输入——沉淀为商户偏好。
  Widget _noteField(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('批注（沉淀为商户偏好，下次同类不再问）', style: ZxText.label),
        const SizedBox(height: ZxSpacing.xs),
        TextField(
          controller: _noteController,
          maxLines: 2,
          style: ZxText.body.copyWith(color: ZxColors.gray700),
          decoration: InputDecoration(
            hintText: '例如：先发8箱，补货到了自动发',
            hintStyle: ZxText.body.copyWith(color: ZxColors.gray300),
            isDense: true,
            filled: true,
            fillColor: ZxColors.background,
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
          ),
        ),
      ],
    );
  }

  /// 四个动作：放行 / 修改后放行 / 驳回 / 升级（按钮圆角 / 字号对齐 H5 胶囊按钮）。
  Widget _actionBar(BuildContext context, ZxGateLevel gate) {
    final hasEdits = widget.rule.editableFields.isNotEmpty;
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        TextButton(
          onPressed: () => _decide(ZxConfirmAction.escalate),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            minimumSize: Size.zero,
          ),
          child: Text(
            '升级',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: ZxColors.gray500),
          ),
        ),
        const SizedBox(width: ZxSpacing.xs),
        TextButton(
          onPressed: () => _decide(ZxConfirmAction.reject),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            minimumSize: Size.zero,
          ),
          child: Text(
            '驳回',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: ZxColors.danger),
          ),
        ),
        const SizedBox(width: ZxSpacing.xs),
        if (hasEdits)
          TextButton(
            onPressed: () => _decide(ZxConfirmAction.modify),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              minimumSize: Size.zero,
            ),
            child: Text(
              '修改后放行',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: ZxColors.primary),
            ),
          ),
        const SizedBox(width: ZxSpacing.xs),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: gate == ZxGateLevel.l3 ? ZxColors.danger : ZxColors.primary,
            foregroundColor: Colors.white,
            elevation: 0,
            shadowColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(ZxRadius.button),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          ),
          onPressed: () => _decide(ZxConfirmAction.approve),
          child: Text(
            gate == ZxGateLevel.l3 ? '二次确认放行' : '放行',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  void _decide(ZxConfirmAction action) {
    final edits = <String, dynamic>{};
    if (action == ZxConfirmAction.modify) {
      _editControllers.forEach((key, c) {
        final f = widget.engine.model.field(key);
        if (f == null) return;
        // 数字字段转 num
        if (f.schema.type == ZxFieldType.number || f.schema.type == ZxFieldType.amount) {
          edits[key] = num.tryParse(c.text) ?? 0;
        } else {
          edits[key] = c.text;
        }
      });
    }
    widget.onDecide(action, edits, _noteController.text);
    Navigator.of(context).pop();
  }
}
