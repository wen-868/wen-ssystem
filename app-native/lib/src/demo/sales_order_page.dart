/// ZXForm Engine — 销售开单 Demo 页
///
/// 串起完整链路（对应 v2.0 §9.1 正常链路 + §9.2 异常链路）：
///  一句话开单 → AI 填入 → 联动算价 → 校验 → 状态机 → 确认卡 → 放行 → 留痕
///
/// Dart 2.17 兼容。

import 'package:material_ui/material_ui.dart';

import '../core/schema.dart';
import '../core/engine.dart';
import '../data/sales_order_schema.dart';
import '../render/zx_form_view.dart';
import '../render/zx_confirm_card.dart';
import '../render/zx_theme.dart';

enum _BtnKind { ghost, primary, share }

class SalesOrderPage extends StatefulWidget {
  const SalesOrderPage({Key? key}) : super(key: key);

  @override
  _SalesOrderPageState createState() => _SalesOrderPageState();
}

class _SalesOrderPageState extends State<SalesOrderPage> {
  late ZxFormEngine _engine;
  final List<String> _log = [];
  bool _aiFilled = false;

  @override
  void initState() {
    super.initState();
    _engine = ZxFormEngine(
      SalesOrderSchema.build(),
      tenantId: 'T001',
    );
    _log.add('引擎初始化：销售单 Schema + 联动规则已加载');
  }

  void _logAdd(String s) {
    setState(() {
      _log.add(s);
    });
  }

  /// AI 填入——演示"老板说一句话"：兴盛超市 20 箱可乐。
  void _aiFill() {
    // 1) AI 填表头（fill-if-empty，绝不覆盖人填字段）
    final n = _engine.fillAI({
      'customer': 'C001',
      'warehouse': 'W01',
      'orderDate': DateTime.now().toIso8601String().substring(0, 10),
    });

    // 客户带出身份与价格方案（AI 依据客户库直查）
    _engine.fillHuman('customerType', 'wholesale');
    _engine.fillHuman('pricePlan', 'B');

    // 2) 扫码插件写入明细（真实环境由扫码插件推送）
    // 取价链四级：客户专属价 → 价格方案B → 基准价 → 默认价
    final items = <Map<String, dynamic>>[
      {
        'product': '可口可乐 330ml×24',
        'barcode': '6921168509256',
        'qty': 20,
        'price': 68.0,
        'subtotal': 1360.0,
        'priceLevel': '价格方案B',
        'expiry': 'notice',
        'daysRemaining': 28,
      },
    ];

    // 明细字段直接通过 fillHuman 写入（computed 字段由联动重算）
    _engine.model.field('items')?.setHuman(items);
    _engine.fillHuman('remark', '兴盛超市，今天要');
    _engine.fillHuman('signature', true);

    setState(() {
      _aiFilled = true;
    });
    _logAdd('AI 填入：$n 个表头字段（fill-if-empty）');
    _logAdd('扫码插件写入 ${items.length} 条明细，取价链命中【价格方案B】');
    _logAdd('联动重算：数量合计 / 金额合计 / 应收 → 已自动填入');
  }

  /// 提交待审（L1 自动）。
  void _submit() {
    final intent = ActionIntent(
      transitionId: 't_submit',
      actorName: 'AI收银助理',
      actor: ZxActor.ai,
      fields: const {},
      reason: '客户口头下单，表头+明细已齐',
    );
    final ctx = {'_allValid': true, '_stockOk': true};
    final result = _engine.execute(intent, guardCtx: ctx);

    if (result.status == 'executed') {
      _logAdd('提交成功：draft → pending（L1 自动，已留痕）');
      _showResult('提交成功', '单据已进入待审状态\n${result.message}');
    } else {
      _logAdd('提交拦截：${result.message}');
      _showResult('提交未通过', result.message);
    }
  }

  /// 审核通过（L2 确认卡）——演示人机协同。
  void _approve() {
    if (_engine.model.state != 'pending') {
      _showResult('无法审核', '当前状态 ${_engine.model.state}，需先提交待审');
      return;
    }

    final intent = ActionIntent(
      transitionId: 't_approve',
      actorName: 'AI收银助理',
      actor: ZxActor.ai,
      fields: const {},
      reason: '库存充足 + 取价链校验通过，请求审核',
    );
    final ctx = {'_allValid': true, '_stockOk': true};
    final result = _engine.execute(intent, guardCtx: ctx);

    if (result.status == 'need_confirm') {
      _logAdd('触发 L2 确认卡：审核通过需人放行');
      showDialog(
        context: context,
        builder: (_) => ZxConfirmCard(
          engine: _engine,
          rule: result.transition!.rule!,
          outcome: result,
          onDecide: _onConfirmDecide,
        ),
      );
    } else {
      _logAdd('审核未出确认卡：${result.message}');
      _showResult('无法审核', result.message);
    }
  }

  /// 确认卡决策回调。
  void _onConfirmDecide(
    ZxConfirmAction action,
    Map<String, dynamic> edits,
    String note,
  ) {
    if (action == ZxConfirmAction.reject) {
      _logAdd('确认卡：驳回。批注「$note」→ 沉淀商户偏好');
      _showResult('已驳回', '单据退回草稿，批注已沉淀');
      return;
    }
    if (action == ZxConfirmAction.escalate) {
      _logAdd('确认卡：升级给更高权限人');
      _showResult('已升级', '任务卡片已转更高权限人');
      return;
    }

    // 修改后放行 / 放行：应用编辑值（人工写入，最高优先级）
    edits.forEach((key, value) {
      _engine.fillHuman(key, value);
    });
    if (note.isNotEmpty) {
      final remark = _engine.model.value('remark')?.toString() ?? '';
      _engine.fillHuman('remark', '$remark [批注:$note]');
    }

    final intent = ActionIntent(
      transitionId: 't_approve',
      actorName: '老板',
      actor: ZxActor.human,
      fields: const {},
      reason: note.isEmpty ? '确认卡放行' : '确认卡放行+批注：$note',
    );
    final result = _engine.approveAndExecute(
      intent,
      guardCtx: {'_allValid': true, '_stockOk': true},
    );

    if (result.success) {
      _logAdd('确认卡放行：pending → approved（L2，已留痕）');
      _showResult('审核通过', '订单已审核，可流转拣货助理');
    } else {
      _logAdd('放行失败：${result.message}');
      _showResult('放行失败', result.message);
    }
  }

  /// AI 流转拣货（L2，AI 可走的路）。
  void _aiPick() {
    final paths = _engine.aiAvailablePaths();
    _logAdd('AI 可用通道：${paths.map((p) => p.label).join(' / ')}');

    final intent = ActionIntent(
      transitionId: 't_pick',
      actorName: 'AI拣货助理',
      actor: ZxActor.ai,
      fields: const {},
      reason: '订单已审核，库存充足，执行拣货',
    );
    final result = _engine.execute(
      intent,
      guardCtx: {'_allValid': true, '_stockOk': true},
    );
    if (result.status == 'need_confirm') {
      _logAdd('拣货触发 L2 确认卡（拣货员确认）');
      showDialog(
        context: context,
        builder: (_) => ZxConfirmCard(
          engine: _engine,
          rule: result.transition!.rule!,
          outcome: result,
          onDecide: (action, edits, note) {
            if (action == ZxConfirmAction.reject ||
                action == ZxConfirmAction.escalate) {
              _showResult('拣货未执行', '已$action');
              return;
            }
            final r = _engine.approveAndExecute(
              intent,
              guardCtx: {'_allValid': true, '_stockOk': true},
            );
            _logAdd('拣货完成：approved → picked（已留痕）');
            _showResult('拣货完成', r.message);
          },
        ),
      );
    } else if (result.success) {
      _logAdd('拣货完成：${result.message}');
      _showResult('拣货完成', result.message);
    } else {
      _showResult('无法拣货', result.message);
    }
  }

  void _showResult(String title, String msg) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: Text(msg),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = _engine.model.state;
    return Scaffold(
      // 顶部栏：对齐 H5 `.page-hd`（白底 19px 粗标题 + 状态胶囊 + 右侧操作）
      appBar: AppBar(
        backgroundColor: ZxColors.surface,
        foregroundColor: ZxColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 16,
        title: Row(
          children: [
            Text(
              '销售开单',
              style: ZxText.title.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(width: ZxSpacing.sm),
            _statusPill(state),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.receipt_long, color: ZxColors.textSecondary),
            tooltip: '提交快照',
            onPressed: _snapshot,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(top: 12, bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_aiFilled)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                child: Container(
                  padding: const EdgeInsets.all(ZxSpacing.lg),
                  decoration: BoxDecoration(
                    color: ZxColors.aiTint.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(ZxRadius.md),
                  ),
                  child: Column(
                    children: [
                      Icon(Icons.auto_awesome, size: 36, color: Colors.purple.shade400),
                      const SizedBox(height: ZxSpacing.sm),
                      const Text(
                        '「给兴盛超市发 20 箱可乐，今天要」',
                        style: TextStyle(fontSize: 14, fontStyle: FontStyle.italic),
                      ),
                      const SizedBox(height: ZxSpacing.xs),
                      const Text(
                        '点底部「AI 开单」体验端到端链路',
                        style: ZxText.caption,
                      ),
                    ],
                  ),
                ),
              ),
            ZxFormView(
              engine: _engine,
              onChanged: () => setState(() {}),
            ),
            const SizedBox(height: ZxSpacing.base),
            _buildLog(),
            const SizedBox(height: ZxSpacing.base),
            _buildAudit(),
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomBar(state),
    );
  }

  /// 状态胶囊：对齐 H5 `.hd-status`（前置圆点 + 13px 600）
  Widget _statusPill(String state) {
    Color bg = const Color(0xFFFFF7ED);
    Color fg = const Color(0xFFEA580C);
    String text = '草稿';
    if (state == 'pending') {
      bg = const Color(0xFFFFFBEB);
      fg = const Color(0xFFD97706);
      text = '待审';
    } else if (state == 'approved') {
      bg = const Color(0xFFECFDF5);
      fg = const Color(0xFF059669);
      text = '已审核';
    } else if (state == 'picked') {
      bg = const Color(0xFFECFDF5);
      fg = const Color(0xFF059669);
      text = '已拣货';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '● $text',
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }

  /// 底部提交栏：对齐 H5 `.bottom-bar`（透明底 + 等宽胶囊按钮，高 44 / 圆角 22）
  Widget _buildBottomBar(String state) {
    final isDraft = state == 'draft';
    final isPending = state == 'pending';
    final isApproved = state == 'approved';
    final String primaryLabel = isDraft
        ? '完成开单'
        : isPending
            ? '审核'
            : isApproved
                ? '完成拣货'
                : '已完成';
    final VoidCallback? primaryTap = isDraft
        ? _submit
        : isPending
            ? _approve
            : isApproved
                ? _aiPick
                : null;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
        child: Row(
          children: [
            Expanded(child: _bottomBtn('AI 开单', _aiFill, _BtnKind.ghost)),
            const SizedBox(width: 8),
            Expanded(child: _bottomBtn(primaryLabel, primaryTap, _BtnKind.primary)),
            const SizedBox(width: 8),
            Expanded(child: _bottomBtn('快照', _snapshot, _BtnKind.share)),
          ],
        ),
      ),
    );
  }

  Widget _bottomBtn(String label, VoidCallback? onTap, _BtnKind kind) {
    Color bg = ZxColors.surface;
    Color fg = ZxColors.textPrimary;
    Color side = ZxColors.border;
    if (kind == _BtnKind.primary) {
      bg = ZxColors.primary;
      fg = Colors.white;
      side = ZxColors.primary;
    } else if (kind == _BtnKind.share) {
      // H5 .submit-btn.share-btn：mix(primary, white, 12%) 底 + mix(primary, white, 24%) 边
      bg = const Color(0x1F2563EB);
      fg = ZxColors.primary;
      side = const Color(0x3D2563EB);
    }
    final btn = SizedBox(
      height: 44,
      child: ElevatedButton(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          elevation: 0,
          shadowColor: Colors.transparent,
          padding: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ZxRadius.button),
            side: BorderSide(color: side),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: fg),
        ),
      ),
    );
    if (kind == _BtnKind.primary) {
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(ZxRadius.button),
          boxShadow: const [
            BoxShadow(
              color: Color(0x402563EB),
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: btn,
      );
    }
    return btn;
  }

  void _snapshot() {
    final snap = _engine.createSnapshot();
    _showResult('单据快照', '已冻结 schema v${snap['schema']['version']}\n历史单据按此时样子渲染');
  }

  Widget _buildLog() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(ZxRadius.md),
        border: Border.all(color: ZxColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.history, size: 16, color: ZxColors.textSecondary),
              const SizedBox(width: ZxSpacing.xs),
              Text('操作日志（汇报留痕）', style: ZxText.section),
            ],
          ),
          const SizedBox(height: ZxSpacing.sm),
          ..._log.map((l) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.chevron_right, size: 14, color: ZxColors.textHint),
                    Expanded(child: Text(l, style: ZxText.caption)),
                  ],
                ),
              )),
        ],
      ),
    );
  }

  Widget _buildAudit() {
    final audit = _engine.stateMachine.audit;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ZxColors.surface,
        borderRadius: BorderRadius.circular(ZxRadius.md),
        border: Border.all(color: ZxColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.verified_user, size: 16, color: ZxColors.success),
              const SizedBox(width: ZxSpacing.xs),
              Text('状态机审计（${audit.length} 条）', style: ZxText.section),
            ],
          ),
          const SizedBox(height: ZxSpacing.sm),
          if (audit.isEmpty)
            Text('暂无迁移记录', style: ZxText.caption)
          else
            ...audit.map((r) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    '${r.id} ${r.actor}: ${r.from}→${r.to} [${r.gate.wire}] ${r.basis}',
                    style: ZxText.caption,
                  ),
                )),
        ],
      ),
    );
  }
}
