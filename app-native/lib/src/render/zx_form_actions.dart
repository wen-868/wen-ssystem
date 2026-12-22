/// ZXForm 渲染层回调协议：字段/明细不直接依赖页面，由宿主注入选择器与提示能力。
/// 对应 H5 `ZxFieldBridge` 的 `call(op, ...args)` 分派。

import 'package:material_ui/material_ui.dart';

class ZxFormActions {
  /// 打开发起选择器：`customer-picker` / `pick-store` / `pick-supplier` /
  /// `pick-customer` / `pick-return-reason` 等。
  final void Function(String action)? onPicker;

  /// 打开商品选择弹层（添加商品）
  final VoidCallback? onAddProduct;

  /// 打开扫码录入
  final VoidCallback? onScanAdd;

  /// 扫码字段（scanInput）触发
  final void Function(String fieldKey)? onScanField;

  /// Toast 提示
  final void Function(String message)? onToast;

  const ZxFormActions({
    this.onPicker,
    this.onAddProduct,
    this.onScanAdd,
    this.onScanField,
    this.onToast,
  });
}
