/// ZXForm Engine — 状态机层（单据生命周期轨道）
///
/// 核心原则：非法迁移事前封死，不是事后拦截。
///  - 每条迁移五要素：前置 / 目标 / 触发者 / 守卫 / 门禁
///  - AI 权限精确到"哪条迁移声明了 ai"——未声明即通道不存在
///  - 状态×操作矩阵收编现有单据规则（禁作废删除等）
///  - 审计留痕：谁 / 何时 / 从哪到哪 / 依据什么
///
/// Dart 2.17 兼容。

import 'schema.dart';
import 'form_model.dart';
import 'expression.dart';

/// 迁移裁决结果。
class TransitionResult {
  final bool allowed;
  final String from;
  final String to;
  final String reason;
  final ZxGateLevel gate;
  final TransitionRule? rule;

  const TransitionResult({
    required this.allowed,
    required this.from,
    required this.to,
    required this.reason,
    required this.gate,
    this.rule,
  });

  static TransitionResult denied(String from, String to, String reason) {
    return TransitionResult(
      allowed: false,
      from: from,
      to: to,
      reason: reason,
      gate: ZxGateLevel.l1,
    );
  }
}

/// 审计记录——每一步操作留痕，可回查"当时为什么这么走"。
class AuditRecord {
  final String id;
  final DateTime at;
  final String actor;       // human / ai / system / 具体人
  final String action;      // 迁移 id
  final String from;
  final String to;
  final String basis;       // 依据（守卫表达式 / 批注 / 来源）
  final ZxGateLevel gate;
  final bool approved;

  const AuditRecord({
    required this.id,
    required this.at,
    required this.actor,
    required this.action,
    required this.from,
    required this.to,
    required this.basis,
    required this.gate,
    required this.approved,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'at': at.toIso8601String(),
        'actor': actor,
        'action': action,
        'from': from,
        'to': to,
        'basis': basis,
        'gate': gate.wire,
        'approved': approved,
      };
}

/// 状态机。
class StateMachine {
  final FormSchema schema;
  final List<AuditRecord> _audit = [];
  int _seq = 0;

  StateMachine(this.schema);

  List<AuditRecord> get audit => List.unmodifiable(_audit);

  /// 判定某触发者能否执行某迁移（不实际执行）。
  TransitionResult canTransition(
    FormModel model, {
    required String transitionId,
    required ZxActor actor,
    Map<String, dynamic> guardCtx = const {},
  }) {
    final rule = schema.transition(transitionId);

    if (rule == null) {
      return TransitionResult.denied(
        model.state,
        '?',
        '迁移 $transitionId 未在骨架注册——通道不存在',
      );
    }

    // 前置状态必须匹配
    if (rule.from != model.state) {
      return TransitionResult.denied(
        model.state,
        rule.to,
        '当前状态 ${model.state} 不满足前置 ${rule.from}',
      );
    }

    // 触发者必须在声明清单内
    if (!rule.actorAllowed(actor)) {
      return TransitionResult.denied(
        model.state,
        rule.to,
        '${actor.wire} 无此迁移通道（仅 ${rule.actors.map((a) => a.wire).join('/')} 可触发）',
      );
    }

    // 守卫条件求值
    final ctx = Map<String, dynamic>.from(model.toEvalContext());
    ctx.addAll(guardCtx);
    final guardOk = ExprEvaluator.evalBool(rule.guard, ctx);
    if (!guardOk) {
      return TransitionResult.denied(
        model.state,
        rule.to,
        '守卫未通过：${rule.guard}',
      );
    }

    return TransitionResult(
      allowed: true,
      from: rule.from,
      to: rule.to,
      reason: '守卫通过：${rule.guard}',
      gate: rule.gate,
      rule: rule,
    );
  }

  /// 执行迁移（L1 直接执行；L2/L3 由上层门禁流程放行后调用）。
  TransitionResult execute(
    FormModel model, {
    required String transitionId,
    required ZxActor actor,
    required String actorName,
    Map<String, dynamic> guardCtx = const {},
    bool approved = false,
  }) {
    final verdict = canTransition(
      model,
      transitionId: transitionId,
      actor: actor,
      guardCtx: guardCtx,
    );

    if (!verdict.allowed) return verdict;

    final rule = verdict.rule!;
    // 需要门禁但未放行 → 不执行
    if (rule.gate.needsConfirm && !approved) {
      return TransitionResult.denied(
        model.state,
        rule.to,
        '需 ${rule.gate.wire} 门禁放行后方可执行',
      );
    }

    final from = model.state;
    model.state = rule.to;

    _seq++;
    _audit.add(AuditRecord(
      id: 'AUD-${_seq.toString().padLeft(4, '0')}',
      at: DateTime.now(),
      actor: '$actor/$actorName',
      action: rule.id,
      from: from,
      to: rule.to,
      basis: verdict.reason,
      gate: rule.gate,
      approved: approved || !rule.gate.needsConfirm,
    ));

    return TransitionResult(
      allowed: true,
      from: from,
      to: rule.to,
      reason: '迁移完成，已留痕',
      gate: rule.gate,
      rule: rule,
    );
  }

  /// 查询某状态下某人可用的迁移清单——AI 看到的是"能走哪几条路"。
  List<TransitionRule> available(String state, ZxActor actor) {
    return schema.availableTransitions(state, actor);
  }

  /// 状态×操作矩阵：收编"禁作废删除 / 待审已审可作废删 / 已作废仅可删"。
  bool operationAllowed(String state, String operation) {
    switch (operation) {
      case 'edit':
        return state == 'draft' || state == 'pending';
      case 'delete':
        return state == 'draft' || state == 'pending' || state == 'approved';
      case 'cancel':
        return state == 'pending' || state == 'approved';
      case 'submit':
        return state == 'draft';
      case 'pick':
        return state == 'approved';
      case 'ship':
        return state == 'picked';
      case 'collect':
        return state == 'shipped' || state == 'delivered';
      default:
        return false;
    }
  }
}
