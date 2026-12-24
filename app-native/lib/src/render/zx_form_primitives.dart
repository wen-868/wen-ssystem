/// ZXForm 通用交互原语：按压反馈 / 下拉箭头 / 开关 / Toast。
/// 时长与曲线取自 H5 motion tokens（micro 120ms / base 200ms / easeOut）。

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'zx_theme.dart';

/// 全局记录最近一次点击位置：下拉弹层统一从点击位置向下展开。
Offset zxLastPointerDown = const Offset(194, 300);

class ZxPointerTracker extends StatelessWidget {
  final Widget child;

  const ZxPointerTracker({Key? key, required this.child}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        zxLastPointerDown = e.position;
        // 全局输入框：点击当前输入框以外区域先失焦提交，点空白自动保存已输入内容。
        final focus = FocusManager.instance.primaryFocus;
        if (focus != null &&
            focus is! FocusScopeNode &&
            focus.context != null) {
          var outside = false;
          try {
            outside = !focus.rect.inflate(8).contains(e.position);
          } catch (_) {
            outside = false;
          }
          if (outside) focus.unfocus();
        }
      },
      child: child,
    );
  }
}

/// 按压缩放：H5 `.chip:active scale(.94)` / `.pp-btn:active scale(.96)` / 全局按钮 .97。
class ZxPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;
  final bool enabled;

  const ZxPressable({
    Key? key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.97,
    this.enabled = true,
  }) : super(key: key);

  @override
  State<ZxPressable> createState() => _ZxPressableState();
}

class _ZxPressableState extends State<ZxPressable> {
  bool _pressed = false;

  void _setPressed(bool v) {
    if (_pressed == v) return;
    setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    final canTap = widget.enabled && widget.onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: canTap ? widget.onTap : null,
      onTapDown: canTap ? (_) => _setPressed(true) : null,
      onTapUp: canTap ? (_) => _setPressed(false) : null,
      onTapCancel: canTap ? () => _setPressed(false) : null,
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: const Duration(milliseconds: ZxMotion.micro),
        curve: ZxMotion.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// 下拉箭头：统一使用 Material 标准图标 `Icons.chevron_right`，展开旋转 90° 且变主色。
class ZxChevron extends StatelessWidget {
  final bool open;
  final Color? color;
  final double size;

  const ZxChevron({
    Key? key,
    this.open = false,
    this.color,
    this.size = 18,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = color ?? (open ? ZxColors.primary : ZxColors.gray300);
    return AnimatedRotation(
      turns: open ? 0.25 : 0.0,
      duration: const Duration(milliseconds: ZxMotion.base),
      curve: const Cubic(0.22, 0.61, 0.36, 1.0),
      child: Icon(Icons.chevron_right, size: size, color: c),
    );
  }
}

/// 开关：对齐 H5 表单内 `<switch>`（44×26 胶囊 / 22px 白色滑块 / 0.2s 过渡 / 主色开启）。
class ZxToggleSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;

  const ZxToggleSwitch({Key? key, required this.value, this.onChanged})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? () => onChanged!(!value) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: ZxMotion.base),
        curve: Curves.easeOut,
        width: 44,
        height: 26,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: value ? ZxColors.primary : ZxColors.gray200,
          borderRadius: BorderRadius.circular(999),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: ZxMotion.base),
          curve: Curves.easeOut,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 22,
            height: 22,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Color(0x33000000),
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

/// 全局轻提示：不再弹出黑色 Toast，统一显示在标题栏右上角（1.8s，自动消失，不拦截点击）。
OverlayEntry? _activeToast;

void showZxToast(BuildContext context, String message, {bool success = false}) {
  if (message.isEmpty) return;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  if (_activeToast != null && _activeToast!.mounted) {
    _activeToast!.remove();
    _activeToast = null;
  }
  final entry = OverlayEntry(
    builder: (_) => _ZxToastView(message: message, success: success),
  );
  _activeToast = entry;
  overlay.insert(entry);
  Timer(const Duration(milliseconds: 1800), () {
    if (!identical(_activeToast, entry)) return;
    _activeToast = null;
    if (entry.mounted) entry.remove();
  });
}

class _ZxToastView extends StatefulWidget {
  final String message;
  final bool success;

  const _ZxToastView({required this.message, required this.success});

  @override
  State<_ZxToastView> createState() => _ZxToastViewState();
}

class _ZxToastViewState extends State<_ZxToastView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
    )..forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fade = CurvedAnimation(parent: _ctrl, curve: Curves.easeOut);
    final topInset = MediaQuery.of(context).padding.top;
    final fg = widget.success ? const Color(0xFF059669) : ZxColors.textPrimary;
    return IgnorePointer(
      child: Material(
        color: Colors.transparent,
        child: Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: EdgeInsets.only(top: topInset + 9, right: 14),
            child: FadeTransition(
              opacity: fade,
              child: ScaleTransition(
                alignment: Alignment.topRight,
                scale: Tween<double>(begin: 0.96, end: 1.0).animate(fade),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 220),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xF2FFFFFF),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: widget.success
                          ? const Color(0xFFA7F3D0)
                          : ZxColors.black06,
                    ),
                    boxShadow: const [
                      BoxShadow(
                          color: Color(0x12000000),
                          blurRadius: 8,
                          offset: Offset(0, 2)),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        widget.success
                            ? Icons.check_circle
                            : Icons.info_outline,
                        size: 14,
                        color: widget.success
                            ? const Color(0xFF059669)
                            : ZxColors.primary,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          widget.message,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: fg,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// H5 `/static/icons/es-box.svg` 空态纯立方体线框图标（无四角扫描框）。
class ZxEsBoxIcon extends StatelessWidget {
  final double size;
  final Color color;

  const ZxEsBoxIcon({
    Key? key,
    this.size = 47.84,
    this.color = const Color(0xFFD4D4D4),
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _ZxEsBoxPainter(color)),
    );
  }
}

class _ZxEsBoxPainter extends CustomPainter {
  final Color color;

  const _ZxEsBoxPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 24;
    canvas.save();
    canvas.scale(scale);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    // SVG: M21 16V8a2 2 0 00-1-1.73l-7-4a2 2 0 00-2 0l-7 4A2 2 0 003 8v8a2 2 0 001 1.73l7 4a2 2 0 002 0l7-4A2 2 0 0021 16z
    final outer = Path()
      ..moveTo(21, 16)
      ..lineTo(21, 8)
      ..arcToPoint(const Offset(20, 6.27),
          radius: const Radius.circular(2), clockwise: false)
      ..lineTo(13, 2.27)
      ..arcToPoint(const Offset(11, 2.27),
          radius: const Radius.circular(2), clockwise: false)
      ..lineTo(4, 6.27)
      ..arcToPoint(const Offset(3, 8),
          radius: const Radius.circular(2), clockwise: false)
      ..lineTo(3, 16)
      ..arcToPoint(const Offset(4, 17.73),
          radius: const Radius.circular(2), clockwise: false)
      ..lineTo(11, 21.73)
      ..arcToPoint(const Offset(13, 21.73),
          radius: const Radius.circular(2), clockwise: false)
      ..lineTo(20, 17.73)
      ..arcToPoint(const Offset(21, 16),
          radius: const Radius.circular(2), clockwise: false)
      ..close();
    canvas.drawPath(outer, paint);

    // polyline points="3.27 6.96 12 12.01 20.73 6.96"
    canvas.drawPath(
      Path()
        ..moveTo(3.27, 6.96)
        ..lineTo(12, 12.01)
        ..lineTo(20.73, 6.96),
      paint,
    );

    // line x1="12" y1="22.08" x2="12" y2="12"
    canvas.drawPath(
      Path()
        ..moveTo(12, 22.08)
        ..lineTo(12, 12),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ZxEsBoxPainter oldDelegate) =>
      oldDelegate.color != color;
}
