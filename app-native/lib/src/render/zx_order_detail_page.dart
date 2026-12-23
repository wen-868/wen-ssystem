/// 原生订单详情页（对齐 H5 `pages/orders/order-detail.vue`）
///
/// H5 订单详情统一复用销售开单表单的只读详情态（`doc="sale_order"` + `detail-mode`）。
/// 原生同样直接复用 `ZxDocPage` 的详情模式，不重复实现页面结构。

import 'package:material_ui/material_ui.dart';

import 'zx_doc_page.dart';
import 'zx_theme.dart';

class ZxOrderDetailPage extends StatelessWidget {
  final String orderNo;
  final VoidCallback? onBack;

  const ZxOrderDetailPage({
    Key? key,
    required this.orderNo,
    this.onBack,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final no = orderNo.trim();
    if (no.isEmpty) {
      return const Scaffold(backgroundColor: ZxColors.background);
    }
    return ZxDocPage(
      docKey: 'sale_order',
      detailMode: true,
      billNo: no,
      onBack: onBack,
    );
  }
}
