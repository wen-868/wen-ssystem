/// 销售单统一履约状态与下一动作（对齐 H5 `app-mobile/src/native/order-flow.ts`
/// 与后端 `backend/src/shared/sale-fulfillment.ts`）。
///
/// 阶段和动作完全由服务端 `fulfillmentStatus` / `collectionStatus` 驱动，
/// 禁止点击流转卡片或本地计数伪造已推进阶段。

enum ZxSaleFulfillmentAction {
  createSale,
  receiveOrder,
  completePicking,
  assignDelivery,
  startDelivery,
  completeDelivery,
  confirmReceipt,
}

class ZxSaleFulfillmentState {
  final String stage;
  final int uiStage;
  final ZxSaleFulfillmentAction? nextAction;
  final String actionLabel;

  const ZxSaleFulfillmentState({
    required this.stage,
    required this.uiStage,
    required this.nextAction,
    required this.actionLabel,
  });
}

const Map<String, String> kZxSaleActionLabels = <String, String>{
  'createSale': '完成开单',
  'receiveOrder': '仓库接单',
  'completePicking': '完成拣货',
  'assignDelivery': '配送派单',
  'startDelivery': '开始配送',
  'completeDelivery': '完成配送',
  'confirmReceipt': '完成收款',
};

ZxSaleFulfillmentState resolveZxSaleFulfillment({
  required bool hasBill,
  String fulfillmentStatus = '',
  String businessStatus = '',
  String collectionStatus = '',
}) {
  if (!hasBill) {
    return const ZxSaleFulfillmentState(
      stage: 'draft',
      uiStage: 0,
      nextAction: ZxSaleFulfillmentAction.createSale,
      actionLabel: '完成开单',
    );
  }
  final f = fulfillmentStatus.trim().toUpperCase();
  final coll = collectionStatus.trim().toUpperCase();
  final biz = businessStatus.trim().toUpperCase();
  if (f.isNotEmpty && f != 'NOT_TRACKED') {
    switch (f) {
      case 'WAREHOUSE_PENDING':
        return const ZxSaleFulfillmentState(
          stage: 'accepted',
          uiStage: 1,
          nextAction: ZxSaleFulfillmentAction.receiveOrder,
          actionLabel: '仓库接单',
        );
      case 'PICKING':
        return const ZxSaleFulfillmentState(
          stage: 'picking',
          uiStage: 1,
          nextAction: ZxSaleFulfillmentAction.completePicking,
          actionLabel: '完成拣货',
        );
      case 'DELIVERY_PENDING':
        return const ZxSaleFulfillmentState(
          stage: 'deliveryDispatch',
          uiStage: 2,
          nextAction: ZxSaleFulfillmentAction.assignDelivery,
          actionLabel: '配送派单',
        );
      case 'DELIVERY_ASSIGNED':
        return const ZxSaleFulfillmentState(
          stage: 'deliveryDispatch',
          uiStage: 2,
          nextAction: ZxSaleFulfillmentAction.startDelivery,
          actionLabel: '开始配送',
        );
      case 'DELIVERING':
        return const ZxSaleFulfillmentState(
          stage: 'delivering',
          uiStage: 2,
          nextAction: ZxSaleFulfillmentAction.completeDelivery,
          actionLabel: '完成配送',
        );
      case 'COLLECTION_PENDING':
        return const ZxSaleFulfillmentState(
          stage: 'payment',
          uiStage: 3,
          nextAction: ZxSaleFulfillmentAction.confirmReceipt,
          actionLabel: '完成收款',
        );
      case 'COMPLETED':
        return const ZxSaleFulfillmentState(
          stage: 'completed',
          uiStage: 3,
          nextAction: null,
          actionLabel: '已完成',
        );
      case 'VOIDED':
        return const ZxSaleFulfillmentState(
          stage: 'voided',
          uiStage: 0,
          nextAction: null,
          actionLabel: '已作废',
        );
    }
  }
  if (coll == 'PAID' ||
      biz == 'COMPLETED' ||
      biz == 'PAID' ||
      biz == 'VOIDED' ||
      biz == 'RETURNED') {
    return const ZxSaleFulfillmentState(
      stage: 'completed',
      uiStage: 3,
      nextAction: null,
      actionLabel: '已完成',
    );
  }
  if (coll.isEmpty && biz.isEmpty) {
    return const ZxSaleFulfillmentState(
      stage: 'submitted',
      uiStage: 0,
      nextAction: null,
      actionLabel: '完成开单',
    );
  }
  return const ZxSaleFulfillmentState(
    stage: 'payment',
    uiStage: 3,
    nextAction: ZxSaleFulfillmentAction.confirmReceipt,
    actionLabel: '完成收款',
  );
}

/// 订单卡片/首页进度条使用的销售单真实进度（与详情页同一真实状态口径）。
class ZxSaleCardFlow {
  final int stage;
  final String label;

  const ZxSaleCardFlow(this.stage, this.label);
}

ZxSaleCardFlow resolveZxSaleCardFlow({
  String fulfillmentStatus = '',
  String businessStatus = '',
  String collectionStatus = '',
  String displayStatus = '',
}) {
  final f = fulfillmentStatus.trim().toUpperCase();
  final biz = businessStatus.trim().toUpperCase();
  final coll = collectionStatus.trim().toUpperCase();
  final s = displayStatus.trim().toUpperCase();
  if (s == 'REJECTED' || s == 'DELIVERY_FAILED') {
    return const ZxSaleCardFlow(2, '配送异常');
  }
  if (f.isNotEmpty && f != 'NOT_TRACKED') {
    switch (f) {
      case 'VOIDED':
        return const ZxSaleCardFlow(0, '已作废');
      case 'WAREHOUSE_PENDING':
        return const ZxSaleCardFlow(1, '待拣货');
      case 'PICKING':
        return const ZxSaleCardFlow(1, '拣货中');
      case 'DELIVERY_PENDING':
      case 'DELIVERY_ASSIGNED':
        return const ZxSaleCardFlow(2, '待配送');
      case 'DELIVERING':
        return const ZxSaleCardFlow(2, '配送中');
      case 'COLLECTION_PENDING':
        return const ZxSaleCardFlow(3, '待收款');
      case 'COMPLETED':
        return const ZxSaleCardFlow(4, '已完成');
    }
  }
  if (s == 'PAID' ||
      s == 'COMPLETED' ||
      coll == 'PAID' ||
      biz == 'COMPLETED' ||
      biz == 'PAID') {
    return const ZxSaleCardFlow(4, '已完成');
  }
  if (s == 'VOIDED' || s == 'CANCELLED') {
    return const ZxSaleCardFlow(0, '已作废');
  }
  if (s == 'PARTIAL' || coll == 'PARTIAL') {
    return const ZxSaleCardFlow(3, '部分收款');
  }
  if (s == 'OVERDUE' || coll == 'OVERDUE') {
    return const ZxSaleCardFlow(3, '已逾期');
  }
  if (s == 'SHARED' || coll == 'SHARED') {
    return const ZxSaleCardFlow(3, '待收款');
  }
  return const ZxSaleCardFlow(1, '待拣货');
}
