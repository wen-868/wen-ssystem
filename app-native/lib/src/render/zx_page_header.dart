/// 全站统一页面骨架：通栏页头 / 统一底布 / 标准卡片 / 主题化页面转场。
///
/// 所有页面只消费主题中心令牌（[ZxTheme.of]），不得再在页面内私写页头高度、
/// 标题字号、底布颜色、卡片圆角/阴影或页面转场时长。
library;

import 'package:material_ui/material_ui.dart';

import 'zx_form_primitives.dart';
import 'zx_h5_svg_icon.dart';
import 'zx_theme.dart';

/// 全站唯一通栏页头（对齐 H5 `components/page-header/page-header.vue`）。
///
/// - 通栏：背景与底边横向铺满，顶部 SafeArea 同色延伸，覆盖状态栏。
/// - 无右侧操作时标题保持整栏居中；有右侧状态/按钮时按真实槽位避让，
///   标题在剩余空间居中，绝不与状态胶囊或右侧按钮重叠。
/// - 返回键默认使用 H5 唯一 `chevron-left.svg`，热区/图标尺寸来自主题中心。
class ZxPageHeader extends StatelessWidget {
  final String title;
  final Widget? titleWidget;
  final String? subtitle;
  final bool showBack;
  final VoidCallback? onBack;
  final Key? backKey;
  final Widget? leading;
  final Widget? trailing;
  final Color? backgroundColor;
  final Color? borderColor;
  final double? height;
  final bool applySafeArea;

  const ZxPageHeader({
    super.key,
    this.title = '',
    this.titleWidget,
    this.subtitle,
    this.showBack = true,
    this.onBack,
    this.backKey,
    this.leading,
    this.trailing,
    this.backgroundColor,
    this.borderColor,
    this.height,
    this.applySafeArea = true,
  });

  @override
  Widget build(BuildContext context) {
    final chrome = ZxTheme.of(context).pageChrome;
    final bar = _buildBar(context, chrome);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: backgroundColor ?? chrome.headerBackground,
        border: Border(
          bottom: BorderSide(
            color: borderColor ?? chrome.headerBorderColor,
            width: chrome.headerBorderWidth,
          ),
        ),
      ),
      child:
          applySafeArea ? SafeArea(top: true, bottom: false, child: bar) : bar,
    );
  }

  Widget _buildBar(BuildContext context, ZxPageChromeTheme chrome) {
    final theme = ZxTheme.of(context);
    final leadingWidget = leading ??
        (showBack
            ? ZxHeaderBackButton(
                key: backKey,
                onTap: onBack,
              )
            : null);
    final titleContent = titleWidget ??
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: theme.typography.headerTitle,
        );
    final effectiveTitle = subtitle == null
        ? titleContent
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              titleContent,
              const SizedBox(height: 1),
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.typography.caption,
              ),
            ],
          );
    return SizedBox(
      // H5 page-header 使用 border-box，底边 1rpx 包含在 88rpx 总高内。
      height: (height ?? chrome.headerHeight) - chrome.headerBorderWidth,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final titleMaxWidth = constraints.maxWidth * chrome.titleWidthFactor;
          final leadingInset = showBack
              ? chrome.headerLeadingInset
              : chrome.headerHorizontalPadding;
          final leadingSlotWidth = leadingInset + chrome.backHitSize;
          final trailingMinSlotWidth =
              chrome.headerTrailingInset + chrome.backHitSize;
          final title = Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: titleMaxWidth),
              child: effectiveTitle,
            ),
          );
          final leadingSlot = SizedBox(
            width: leadingSlotWidth,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.only(left: leadingInset),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: chrome.backHitSize,
                    minHeight: chrome.backHitSize,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: leadingWidget,
                  ),
                ),
              ),
            ),
          );
          final trailingSlot = trailing == null
              ? null
              : Padding(
                  padding: EdgeInsets.only(right: chrome.headerTrailingInset),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: chrome.backHitSize,
                      minHeight: chrome.backHitSize,
                    ),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: trailing,
                    ),
                  ),
                );
          final children = <Widget>[];
          if (leadingWidget != null) {
            children.add(leadingSlot);
          } else if (trailing != null) {
            children.add(SizedBox(width: trailingMinSlotWidth));
          }
          children.add(Expanded(child: title));
          if (trailing != null) {
            children.add(trailingSlot!);
          } else if (leadingWidget != null) {
            children.add(SizedBox(width: leadingSlotWidth));
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          );
        },
      ),
    );
  }
}

/// 统一返回按钮：H5 `chevron-left.svg`，热区与按压缩放来自主题中心。
class ZxHeaderBackButton extends StatelessWidget {
  final VoidCallback? onTap;
  final String asset;

  const ZxHeaderBackButton({
    super.key,
    this.onTap,
    this.asset = 'assets/h5/icons/ic/chevron-left.svg',
  });

  @override
  Widget build(BuildContext context) {
    final theme = ZxTheme.of(context);
    final chrome = theme.pageChrome;
    return ZxPressable(
      pressedScale: theme.motion.pressNav,
      onTap: onTap ??
          () {
            final navigator = Navigator.of(context);
            if (navigator.canPop()) navigator.pop();
          },
      child: SizedBox(
        width: chrome.backHitSize,
        height: chrome.backHitSize,
        child: Center(
          child: ZxH5SvgIcon(
            asset: asset,
            size: chrome.backIconSize,
          ),
        ),
      ),
    );
  }
}

/// 统一页头右侧图标按钮（加号 / 关闭 / 更多），热区与按压缩放走主题中心。
class ZxHeaderIconButton extends StatelessWidget {
  final Widget icon;
  final VoidCallback? onTap;
  final double? size;
  final double? pressedScale;
  final String? tooltip;

  const ZxHeaderIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.size,
    this.pressedScale,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final theme = ZxTheme.of(context);
    final hit = size ?? theme.pageChrome.backHitSize;
    final child = ZxPressable(
      pressedScale: pressedScale ?? theme.motion.pressIcon,
      onTap: onTap,
      child: SizedBox(
        width: hit,
        height: hit,
        child: Center(child: icon),
      ),
    );
    if (tooltip == null) return child;
    return Tooltip(message: tooltip!, child: child);
  }
}

/// 标准卡片：背景 / 描边 / 圆角 / 内边距 / 阴影全部由主题中心控制。
class ZxSurfaceCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry? padding;
  final double? radius;
  final Color? color;
  final bool bordered;
  final bool shadowed;
  final Clip clipBehavior;

  const ZxSurfaceCard({
    super.key,
    required this.child,
    this.margin,
    this.padding,
    this.radius,
    this.color,
    this.bordered = true,
    this.shadowed = true,
    this.clipBehavior = Clip.none,
  });

  @override
  Widget build(BuildContext context) {
    final card = ZxTheme.of(context).card;
    return Container(
      margin: margin,
      padding: padding ?? EdgeInsets.all(card.padding),
      clipBehavior: clipBehavior,
      decoration: BoxDecoration(
        color: color ?? card.background,
        borderRadius: BorderRadius.circular(radius ?? card.radius),
        border: bordered
            ? Border.all(color: card.borderColor, width: card.borderWidth)
            : null,
        boxShadow: shadowed ? card.shadow : null,
      ),
      child: child,
    );
  }
}

/// 供既有 `Container(decoration: ...)` 收口到主题中心卡片令牌。
BoxDecoration zxCardDecoration(
  BuildContext context, {
  double? radius,
  Color? color,
  bool bordered = true,
  bool shadowed = true,
  Color? borderColor,
  double? borderWidth,
  List<BoxShadow>? shadow,
}) {
  final card = ZxTheme.of(context).card;
  return BoxDecoration(
    color: color ?? card.background,
    borderRadius: BorderRadius.circular(radius ?? card.radius),
    border: bordered
        ? Border.all(
            color: borderColor ?? card.borderColor,
            width: borderWidth ?? card.borderWidth,
          )
        : null,
    boxShadow: shadowed ? (shadow ?? card.shadow) : null,
  );
}

/// 统一页面转场：时长/曲线/反向时长全部来自主题中心动效令牌。
class ZxPageRoute<T> extends PageRouteBuilder<T> {
  ZxPageRoute({
    required WidgetBuilder builder,
    RouteSettings? settings,
    bool fullscreenDialog = false,
  }) : super(
          settings: settings,
          fullscreenDialog: fullscreenDialog,
          transitionDuration: ZxThemeCenter.tokens.motion.pageRoute,
          reverseTransitionDuration: ZxThemeCenter.tokens.motion.leave,
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final motion = ZxTheme.of(context).motion;
            final curved = CurvedAnimation(
              parent: animation,
              curve: motion.easePage,
              reverseCurve: motion.easeOut,
            );
            return FadeTransition(
              opacity: curved,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0.035, 0),
                  end: Offset.zero,
                ).animate(curved),
                child: child,
              ),
            );
          },
        );
}
