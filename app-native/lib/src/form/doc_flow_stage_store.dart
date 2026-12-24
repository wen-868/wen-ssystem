/// 单据流转阶段（本机状态，对齐 H5 `utils/doc-flow-stage.ts`）。
///
/// 销售单：1=拣货录入 2=配送 3=收款；采购单：1=验收 2=入库 3=付款。
/// 订单管理列表的进度链对 sale_bill / purchase_order 读取本机阶段；
/// 没有本机记录时按服务端真实状态推导，不把示例阶段当业务数据。
///
/// 本卡只接读取侧；开单页在各阶段完成时写入本机阶段属交易接线卡范围。
class ZxDocFlowStageStore {
  final Map<String, int> _stages = <String, int>{};

  String _key(String family, String docNo) => '$family:$docNo';

  int? get(String family, String docNo) {
    if (docNo.isEmpty) return null;
    final value = _stages[_key(family, docNo)];
    if (value == null || value < 0 || value > 4) return null;
    return value;
  }

  void set(String family, String docNo, int stage) {
    if (docNo.isEmpty) return;
    final normalized = stage.round().clamp(0, 4);
    _stages[_key(family, docNo)] = normalized;
  }

  void clear() => _stages.clear();
}

/// 进程内单例（与 H5 存储键 `zx_doc_flow_stage_v1` 同义；本卡只读）。
final ZxDocFlowStageStore zxDocFlowStages = ZxDocFlowStageStore();
