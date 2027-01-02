/// 采购订单真实流转状态（对齐 H5 `app-mobile/src/native/order-flow.ts`
/// `resolveFlowStage` / `nextPurchaseFlowAction` 与后端 purchase.service）。
///
/// 阶段仅由真实订单状态（DRAFT/PENDING/APPROVED/PAID/COMPLETED）与
/// 入库进度（warehouseStatus FULL/PARTIAL，按真实明细 inStockedQty 推导）驱动。

enum ZxPurchaseFlowAction {
  createOrder,
  submitOrder,
  approveOrder,
  inStock,
  goPayment,
}

class ZxPurchaseFlowState {
  final int uiStage;
  final ZxPurchaseFlowAction? nextAction;
  final String actionLabel;
  final String statusText;

  const ZxPurchaseFlowState({
    required this.uiStage,
    required this.nextAction,
    required this.actionLabel,
    required this.statusText,
  });
}

ZxPurchaseFlowState resolveZxPurchaseFlow({
  required bool hasOrder,
  String orderStatus = '',
  String warehouseStatus = '',
  double payableAmount = 0,
  double paidAmount = 0,
  double unpaidAmount = 0,
}) {
  if (!hasOrder) {
    return const ZxPurchaseFlowState(
      uiStage: 0,
      nextAction: ZxPurchaseFlowAction.createOrder,
      actionLabel: '完成开单',
      statusText: '待提交',
    );
  }
  final s = orderStatus.trim().toUpperCase();
  final w = warehouseStatus.trim().toUpperCase();
  final settled =
      unpaidAmount <= 0 || (payableAmount > 0 && paidAmount >= payableAmount);
  if (s == 'CANCELLED' || s == 'REJECTED') {
    return ZxPurchaseFlowState(
      uiStage: 0,
      nextAction: null,
      actionLabel: s == 'CANCELLED' ? '已取消' : '已驳回',
      statusText: s == 'CANCELLED' ? '已取消' : '已驳回',
    );
  }
  if (s == 'DRAFT') {
    return const ZxPurchaseFlowState(
      uiStage: 0,
      nextAction: ZxPurchaseFlowAction.submitOrder,
      actionLabel: '提交验收',
      statusText: '待提交',
    );
  }
  if (s == 'PENDING') {
    return const ZxPurchaseFlowState(
      uiStage: 1,
      nextAction: ZxPurchaseFlowAction.approveOrder,
      actionLabel: '确认验收',
      statusText: '待验收',
    );
  }
  if (s == 'APPROVED') {
    if (w == 'FULL') {
      if (settled) {
        return const ZxPurchaseFlowState(
          uiStage: 3,
          nextAction: null,
          actionLabel: '已完成',
          statusText: '已完成',
        );
      }
      return const ZxPurchaseFlowState(
        uiStage: 3,
        nextAction: ZxPurchaseFlowAction.goPayment,
        actionLabel: '去付款',
        statusText: '待付款',
      );
    }
    return ZxPurchaseFlowState(
      uiStage: 2,
      nextAction: ZxPurchaseFlowAction.inStock,
      actionLabel: '采购入库',
      statusText: w == 'PARTIAL' ? '部分入库' : '待入库',
    );
  }
  if (s == 'PAID' || s == 'COMPLETED' || s == 'CLOSED') {
    return const ZxPurchaseFlowState(
      uiStage: 3,
      nextAction: null,
      actionLabel: '已完成',
      statusText: '已完成',
    );
  }
  if (w == 'FULL') {
    return ZxPurchaseFlowState(
      uiStage: 3,
      nextAction: settled ? null : ZxPurchaseFlowAction.goPayment,
      actionLabel: settled ? '已完成' : '去付款',
      statusText: settled ? '已完成' : '待付款',
    );
  }
  return ZxPurchaseFlowState(
    uiStage: 1,
    nextAction: null,
    actionLabel: '处理中',
    statusText: s.isEmpty ? '待确认' : s,
  );
}

/// 后端采购订单详情不返回 warehouse_status 时，按真实明细 inStockedQty 推导：
/// 全部入库 FULL / 部分入库 PARTIAL / 0 入库为空串（不误报 PARTIAL）。
String derivePurchaseWarehouseStatus(
  List<dynamic> items, {
  String explicit = '',
}) {
  final raw = explicit.trim().toUpperCase();
  if (raw.isNotEmpty) return raw;
  if (items.isEmpty) return '';
  var stockedCount = 0;
  var anyStocked = false;
  for (final rawItem in items) {
    if (rawItem is! Map) continue;
    final it = Map<String, dynamic>.from(rawItem);
    final total = _numOf(
      it['totalBottleQty'] ??
          it['total_bottle_qty'] ??
          it['baseQty'] ??
          it['base_qty'] ??
          it['bottleQty'] ??
          it['bottle_qty'],
    );
    final stocked = _numOf(it['inStockedQty'] ?? it['in_stocked_qty']);
    if (stocked > 0) anyStocked = true;
    if (total > 0 && stocked >= total) stockedCount += 1;
  }
  if (!anyStocked) return '';
  if (stockedCount >= items.length) return 'FULL';
  return 'PARTIAL';
}

double _numOf(dynamic raw) {
  if (raw is num) return raw.toDouble();
  return double.tryParse(raw?.toString() ?? '') ?? 0;
}

/// 采购订单直接入库载荷：仅提交真实剩余量（totalBottleQty - inStockedQty）。
/// 与 H5 `purchaseInStockRemainingFromRealDetail(items, 1)` 同口径。
List<Map<String, dynamic>> purchaseInStockRemainingPayload(
  List<dynamic> items,
) {
  final out = <Map<String, dynamic>>[];
  for (final raw in items) {
    if (raw is! Map) continue;
    final it = Map<String, dynamic>.from(raw);
    final skuId = _intOf(it['skuId'] ?? it['sku_id'] ?? it['productId']);
    if (skuId <= 0) continue;
    final total = _numOf(
      it['totalBottleQty'] ??
          it['total_bottle_qty'] ??
          it['baseQty'] ??
          it['base_qty'] ??
          it['bottleQty'] ??
          it['bottle_qty'],
    );
    final stocked = _numOf(it['inStockedQty'] ?? it['in_stocked_qty']);
    final remaining = total - stocked;
    if (remaining <= 0) continue;
    out.add(<String, dynamic>{
      'skuId': skuId,
      'boxQty': 0,
      'bottleQty': remaining,
      'inputQty': remaining,
    });
  }
  return out;
}

int _intOf(dynamic raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.round();
  return int.tryParse(raw?.toString() ?? '') ?? 0;
}
