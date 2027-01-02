/// 全局统一标签 / 选项胶囊组件（主题中心驱动）。
///
/// 会员管理、供应商管理等页面的标签按钮统一样式：
/// 选中态主色底白字，未选中态主题中性底灰字；禁用态描边灰字；
/// 按压比例取主题中心 `motion.pressChip`。

import 'package:material_ui/material_ui.dart';

import 'zx_theme.dart';
import 'zx_form_primitives.dart' show ZxPressable;

class ZxGlobalChip extends StatelessWidget {
  final String label;
  final bool selected;
  final bool disabled;
  final VoidCallback? onTap;
  final String? tag;
  final double? fontSize;
  final FontWeight? fontWeight;
  final double? height;
  final bool expand;
  final Widget? trailing;

  const ZxGlobalChip({
    Key? key,
    required this.label,
    this.selected = false,
    this.disabled = false,
    this.onTap,
    this.tag,
    this.fontSize,
    this.fontWeight,
    this.height,
    this.expand = false,
    this.trailing,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final theme = ZxTheme.of(context);
    final surface = theme.surface;
    final spacing = theme.spacing;
    final child = Container(
      height: height ?? spacing.chipHeight,
      width: expand ? double.infinity : null,
      alignment: Alignment.center,
      padding: EdgeInsets.symmetric(
        horizontal: spacing.chipHorizontalPadding,
        vertical: spacing.chipVerticalPadding,
      ),
      decoration: BoxDecoration(
        color: disabled
            ? Colors.transparent
            : (selected ? ZxColors.primary : surface.fieldStrongBackground),
        borderRadius: BorderRadius.circular(spacing.pillRadius),
        border:
            disabled ? Border.all(color: ZxColors.border, width: 0.57) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: fontSize ?? spacing.chipFontSize,
              height: 1.2,
              fontWeight:
                  fontWeight ?? (selected ? FontWeight.w600 : FontWeight.w500),
              color: disabled
                  ? ZxColors.gray400
                  : (selected ? Colors.white : ZxColors.gray500),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 4.16),
            trailing!,
          ],
        ],
      ),
    );
    final Key? chipKey = tag == null ? null : ValueKey('$tag-chip');
    if (disabled || onTap == null) {
      return KeyedSubtree(key: chipKey, child: child);
    }
    return KeyedSubtree(
      key: chipKey,
      child: ZxPressable(
        pressedScale: ZxTheme.of(context).motion.pressChip,
        onTap: onTap,
        child: child,
      ),
    );
  }
}
