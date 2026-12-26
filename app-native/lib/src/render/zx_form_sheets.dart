/// ZXForm 底部弹层：商品/门店/供应商/客户/退货原因选择器 + 扫码录入。
/// 视觉对齐 H5 `.fs-mask` / `.fs-popup` / `.fs-option` / `.sale-popup` 样式。

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'zx_form_primitives.dart';
import 'zx_theme.dart';

class ZxSheetOption<T> {
  final String title;
  final String subtitle;
  final String meta;
  final T value;

  const ZxSheetOption({
    required this.title,
    this.subtitle = '',
    this.meta = '',
    required this.value,
  });
}

/// 全局统一锚定下拉弹层：以点击位置向下展开（不做底部弹起）。
Future<T?> showZxAnchoredPanel<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Rect? anchorRect,
  double panelWidth = 300,
  double maxHeight = 420,
  double barrierOpacity = 0.45,
  bool barrierDismissible = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: 'popup',
    barrierColor: Colors.black.withValues(alpha: barrierOpacity),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (ctx, _, __) {
      final media = MediaQuery.of(ctx);
      final screenW = media.size.width;
      final screenH = media.size.height;
      final pointer = zxLastPointerDown;
      final bottomLimit = screenH - media.viewInsets.bottom - 12;
      final desiredWidth = anchorRect != null ? anchorRect.width : panelWidth;
      final width = math.min(desiredWidth, screenW - 24);
      final rawLeft = anchorRect != null ? anchorRect.left : pointer.dx - width / 2;
      final left = rawLeft.clamp(12.0, screenW - 12 - width);
      var top = anchorRect != null ? anchorRect.bottom + 4 : pointer.dy + 8;
      final desiredMax = math.min(maxHeight, screenH * 0.55);
      if (top + 120 > bottomLimit) {
        top = math.max(12.0, bottomLimit - desiredMax);
      }
      final availableHeight = math.max(120.0, math.min(desiredMax, bottomLimit - top));
      return Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            width: width,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: availableHeight),
              child: Material(
                color: Colors.transparent,
                child: builder(ctx),
              ),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (_, anim, __, child) {
      final curved = CurvedAnimation(
        parent: anim,
        curve: const Cubic(0.22, 1.0, 0.36, 1.0),
        reverseCurve: Curves.easeIn,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
          alignment: Alignment.topCenter,
          child: child,
        ),
      );
    },
  );
}

Future<T?> showZxPickerSheet<T>({
  required BuildContext context,
  required String title,
  required List<ZxSheetOption<T>> options,
  bool searchable = false,
  String searchPlaceholder = '',
  String emptyText = '暂无数据',
  double maxHeightFactor = 0.72,
}) {
  return showZxAnchoredPanel<T>(
    context: context,
    maxHeight: 420 * maxHeightFactor / 0.72,
    builder: (_) => _ZxPickerSheetBody<T>(
      title: title,
      options: options,
      searchable: searchable,
      searchPlaceholder: searchPlaceholder,
      emptyText: emptyText,
      maxHeightFactor: maxHeightFactor,
    ),
  );
}

class _ZxPickerSheetBody<T> extends StatefulWidget {
  final String title;
  final List<ZxSheetOption<T>> options;
  final bool searchable;
  final String searchPlaceholder;
  final String emptyText;
  final double maxHeightFactor;

  const _ZxPickerSheetBody({
    required this.title,
    required this.options,
    required this.searchable,
    required this.searchPlaceholder,
    required this.emptyText,
    required this.maxHeightFactor,
  });

  @override
  State<_ZxPickerSheetBody<T>> createState() => _ZxPickerSheetBodyState<T>();
}

class _ZxPickerSheetBodyState<T> extends State<_ZxPickerSheetBody<T>> {
  String _keyword = '';

  List<ZxSheetOption<T>> get _filtered {
    final kw = _keyword.trim().toLowerCase();
    if (kw.isEmpty) return widget.options;
    return widget.options.where((o) {
      return [o.title, o.subtitle, o.meta]
          .join(' ')
          .toLowerCase()
          .contains(kw);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ZxColors.black06),
        boxShadow: const [
          BoxShadow(color: Color(0x1F000000), blurRadius: 16, offset: Offset(0, 6)),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: ZxColors.textPrimary,
                      ),
                    ),
                  ),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.of(context).pop(),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      child: Icon(Icons.close, size: 18, color: ZxColors.gray500),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (widget.searchable)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: SizedBox(
                    height: 36,
                    child: TextField(
                      onChanged: (v) => setState(() => _keyword = v),
                      style: const TextStyle(
                        fontSize: 15,
                        color: ZxColors.textPrimary,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: ZxColors.surface,
                        hintText: widget.searchPlaceholder,
                        hintStyle: const TextStyle(
                          fontSize: 15,
                          color: ZxColors.gray300,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(ZxRadius.md),
                          borderSide:
                              const BorderSide(color: ZxColors.border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(ZxRadius.md),
                          borderSide: const BorderSide(
                            color: ZxColors.primary,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Flexible(
                child: _filtered.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: SizedBox(
                          width: double.infinity,
                          child: Text(
                            widget.emptyText,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13,
                              color: ZxColors.gray400,
                            ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        itemCount: _filtered.length,
                        separatorBuilder: (_, __) => const Divider(
                          height: 1,
                          thickness: 1,
                          color: ZxColors.gray50,
                        ),
                        itemBuilder: (_, index) {
                          final opt = _filtered[index];
                          return InkWell(
                            onTap: () => Navigator.of(context).pop(opt.value),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          opt.title,
                                          style: const TextStyle(
                                            fontSize: 15,
                                            color: ZxColors.textPrimary,
                                          ),
                                        ),
                                        if (opt.subtitle.isNotEmpty)
                                          Padding(
                                            padding: const EdgeInsets.only(top: 2),
                                            child: Text(
                                              opt.subtitle,
                                              style: const TextStyle(
                                                fontSize: 13,
                                                color: ZxColors.gray500,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (opt.meta.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(left: 6),
                                      child: Text(
                                        opt.meta,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: ZxColors.primary,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
    );
  }
}

/// 手动录入条码底部弹层：扫码未识别/相机不可用/用户取消时的兜底入口。
/// 使用独立 bottom sheet（不再是锚在点击位置的窄下拉），键盘弹起时自动上移且内容可滚动。
Future<String?> showZxScanSheet(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: ZxColors.black45,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: SingleChildScrollView(child: _ZxScanSheetBody()),
    ),
  );
}

class _ZxScanSheetBody extends StatefulWidget {
  @override
  State<_ZxScanSheetBody> createState() => _ZxScanSheetBodyState();
}

class _ZxScanSheetBodyState extends State<_ZxScanSheetBody> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final code = _ctrl.text.trim();
    Navigator.of(context).pop(code.isEmpty ? null : code);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 顶部拖动条：明确这是从底部弹出的手动兜底录入面板。
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: ZxColors.gray200,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: ZxColors.primarySoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.qr_code_2,
                      size: 24,
                      color: ZxColors.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '手动录入条码',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: ZxColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          '扫码未识别或相机不可用时，可在此手动输入条码',
                          style: TextStyle(fontSize: 13, color: ZxColors.gray500),
                        ),
                      ],
                    ),
                  ),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.of(context).pop(),
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(Icons.close, size: 20, color: ZxColors.gray400),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _ctrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                style: const TextStyle(fontSize: 16, color: ZxColors.textPrimary),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: ZxColors.gray50,
                  hintText: '录入 / 扫描条码',
                  hintStyle: const TextStyle(fontSize: 15, color: ZxColors.gray400),
                  prefixIcon: const Icon(
                    Icons.qr_code_2,
                    size: 21,
                    color: ZxColors.gray400,
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(ZxRadius.md),
                    borderSide: const BorderSide(color: ZxColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(ZxRadius.md),
                    borderSide: const BorderSide(
                      color: ZxColors.primary,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => Navigator.of(context).pop(),
                      child: Container(
                        height: 46,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: ZxColors.gray50,
                          borderRadius: BorderRadius.circular(ZxRadius.md),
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
                  const SizedBox(width: 12),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _submit,
                      child: Container(
                        height: 46,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: ZxColors.primary,
                          borderRadius: BorderRadius.circular(ZxRadius.md),
                        ),
                        child: const Text(
                          '确认',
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
    );
  }
}
