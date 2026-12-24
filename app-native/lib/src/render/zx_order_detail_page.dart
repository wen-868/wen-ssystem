/// 原生订单详情页（对齐 H5 `pages/orders/order-detail.vue`）
///
/// H5 订单详情统一复用销售开单表单的只读详情态（`doc="sale_order"` + `detail-mode`）。
/// 原生同样直接复用 `ZxDocPage` 的详情模式，按真实单号读取 `/api/admin/orders/:orderNo`；
/// 只读展示，不发起任何写操作。

import 'package:material_ui/material_ui.dart';

import '../api/zx_auth_service.dart';
import '../api/zx_order_api.dart';
import 'zx_doc_page.dart';

class ZxOrderDetailPage extends StatelessWidget {
  final String orderNo;
  final VoidCallback? onBack;
  final ZxOrderApi? api;
  final ZxAuthService? authService;
  final VoidCallback? onSessionExpired;

  const ZxOrderDetailPage({
    Key? key,
    required this.orderNo,
    this.onBack,
    this.api,
    this.authService,
    this.onSessionExpired,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return ZxDocPage(
      docKey: 'sale_order',
      detailMode: true,
      billNo: orderNo.trim(),
      onBack: onBack,
      api: api,
      authService: authService,
      onSessionExpired: onSessionExpired,
    );
  }
}
