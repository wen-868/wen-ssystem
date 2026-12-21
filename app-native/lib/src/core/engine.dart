/// ZXForm Engine — 引擎门面（单一入口）
///
/// 对外只暴露这一个门面，渲染层和 AI 编排层都通过它操作：
///  - 加载 Schema（服务端下发 → FormSchema）
///  - 构建模型 → 联动 → 校验
///  - AI 填入（fill-if-empty）/ 人工填入
///  - 受控执行：AI 动作 = 受控迁移，未声明通道不存在
///  - 门禁分级：L1 自动 / L2 确认卡 / L3 强确认
///  - 快照：提交时冻结字段配置版本
///
/// Dart 2.17 兼容。

import 'schema.dart';
import 'form_model.dart';
import 'linkage.dart';
import 'validator.dart';
import 'state_machine.dart';

/// 执行计划——编排层拆任务后，每步一个动作意图。
class ActionIntent {
  final String transitionId;
  final String actorName;
  final ZxActor actor;
  final Map<String, dynamic> fields; // AI 想填的字段
  final String reason;               // AI 说明依据

  const ActionIntent({
    required this.transitionId,
    required this.actorName,
    required this.actor,
    this.fields = const {},
    required this.reason,
  });
}

/// 执行结果——编排层据此汇报/出确认卡/回写。
class ExecutionOutcome {
  final bool success;
  final String status; // executed | need_confirm | denied | invalid
  final String message;
  final TransitionResult? transition;
  final ValidationResult? validation;
  final List<LinkageTrace> traces;
  final int aiFieldsWritten;
  final ZxGateLevel gate;

  const ExecutionOutcome({
    required this.success,
    required this.status,
    required this.message,
    this.transition,
    this.validation,
    required this.traces,
    required this.aiFieldsWritten,
    required this.gate,
  });

  Map<String, dynamic> toJson() => {
        'success': success,
        'status': status,
        'message': message,
        'gate': gate.wire,
        'aiFieldsWritten': aiFieldsWritten,
        'traces': traces.map((t) => t.toString()).toList(),
        if (validation != null) 'validation': validation!.toJson(),
      };
}

/// 引擎门面。
class ZxFormEngine {
  final FormSchema schema;
  late final FormModel model;
  late final StateMachine stateMachine;
  final LinkageEngine _linkage = LinkageEngine();
  List<LinkageTrace> _lastTraces = const [];

  ZxFormEngine(this.schema, {required String tenantId}) {
    model = FormModel(schema: schema, tenantId: tenantId);
    stateMachine = StateMachine(schema);
    // 初始联动（默认值/初始显隐）
    _lastTraces = _linkage.run(model);
  }

  List<LinkageTrace> get lastTraces => _lastTraces;

  /// 从服务端下发 JSON 构建引擎。
  factory ZxFormEngine.fromDownstream(
    Map<String, dynamic> downstream, {
    required String tenantId,
  }) {
    return ZxFormEngine(
      FormSchema.fromJson(downstream),
      tenantId: tenantId,
    );
  }

  /// 人工填字段。
  void fillHuman(String key, dynamic value) {
    model.setHuman(key, value);
    _recompute();
  }

  /// AI 填入（fill-if-empty）——返回实际写入字段数。
  int fillAI(Map<String, dynamic> values) {
    final n = model.fillFromAI(values);
    _recompute();
    return n;
  }

  /// 重新跑联动 + 校验。
  void _recompute() {
    _lastTraces = _linkage.run(model);
  }

  ValidationResult validate({Map<String, dynamic> extraCtx = const {}}) {
    final ctx = Map<String, dynamic>.from(extraCtx);
    ctx['_allValid'] = true; // 守卫用；实际由校验结果决定
    final result = Validator.validate(model, extraCtx: ctx);
    Validator.applyToModel(model, result);
    return result;
  }

  /// 受控执行——AI 动作的唯一入口。
  ///
  /// 流程：AI 填字段（fill-if-empty）→ 联动 → 校验 → 迁移判定 → 门禁分级
  ///  - L1：直接执行
  ///  - L2/L3：返回 need_confirm，等确认卡放行（不执行）
  ExecutionOutcome execute(
    ActionIntent intent, {
    Map<String, dynamic> guardCtx = const {},
    bool gateApproved = false,
  }) {
    // 1) AI 填字段（绝不覆盖人填字段）
    final written = intent.fields.isEmpty ? 0 : fillAI(intent.fields);

    // 2) 迁移判定（含触发者权限 + 守卫）
    final verdict = stateMachine.canTransition(
      model,
      transitionId: intent.transitionId,
      actor: intent.actor,
      guardCtx: guardCtx,
    );

    if (!verdict.allowed) {
      return ExecutionOutcome(
        success: false,
        status: 'denied',
        message: verdict.reason,
        transition: verdict,
        traces: _lastTraces,
        aiFieldsWritten: written,
        gate: verdict.gate,
      );
    }

    // 3) 校验（提交/审核类动作必须过校验）
    final vResult = validate(extraCtx: guardCtx);
    if (!vResult.ok) {
      return ExecutionOutcome(
        success: false,
        status: 'invalid',
        message: '校验未通过：${vResult.errorCount} 项',
        transition: verdict,
        validation: vResult,
        traces: _lastTraces,
        aiFieldsWritten: written,
        gate: verdict.gate,
      );
    }

    // 4) 门禁判定
    final gate = verdict.gate;
    if (gate.needsConfirm && !gateApproved) {
      return ExecutionOutcome(
        success: false,
        status: 'need_confirm',
        message: gate.needsStrongConfirm
            ? '${gate.wire} 强确认：老板本人 + 二次确认'
            : '${gate.wire} 确认卡：需上级/老板放行',
        transition: verdict,
        validation: vResult,
        traces: _lastTraces,
        aiFieldsWritten: written,
        gate: gate,
      );
    }

    // 5) 执行迁移（守卫 ctx 补 allValid）
    final execCtx = Map<String, dynamic>.from(guardCtx);
    execCtx['_allValid'] = true;
    final executed = stateMachine.execute(
      model,
      transitionId: intent.transitionId,
      actor: intent.actor,
      actorName: intent.actorName,
      guardCtx: execCtx,
      approved: gateApproved,
    );

    return ExecutionOutcome(
      success: executed.allowed,
      status: executed.allowed ? 'executed' : 'denied',
      message: executed.allowed
          ? '已执行 ${executed.from} → ${executed.to}，留痕完成'
          : executed.reason,
      transition: executed,
      validation: vResult,
      traces: _lastTraces,
      aiFieldsWritten: written,
      gate: gate,
    );
  }

  /// 确认卡放行后调用——重放执行。
  ExecutionOutcome approveAndExecute(
    ActionIntent intent, {
    Map<String, dynamic> guardCtx = const {},
  }) {
    return execute(intent, guardCtx: guardCtx, gateApproved: true);
  }

  /// 人工直接操作（不走门禁判定，但仍执行迁移留痕）。
  ExecutionOutcome humanAction(
    String transitionId,
    String actorName, {
    Map<String, dynamic> guardCtx = const {},
  }) {
    final verdict = stateMachine.canTransition(
      model,
      transitionId: transitionId,
      actor: ZxActor.human,
      guardCtx: guardCtx,
    );
    if (!verdict.allowed) {
      return ExecutionOutcome(
        success: false,
        status: 'denied',
        message: verdict.reason,
        transition: verdict,
        traces: _lastTraces,
        aiFieldsWritten: 0,
        gate: verdict.gate,
      );
    }
    final vResult = validate(extraCtx: guardCtx);
    if (!vResult.ok) {
      return ExecutionOutcome(
        success: false,
        status: 'invalid',
        message: '校验未通过：${vResult.errorCount} 项',
        validation: vResult,
        traces: _lastTraces,
        aiFieldsWritten: 0,
        gate: verdict.gate,
      );
    }
    final execCtx = Map<String, dynamic>.from(guardCtx);
    execCtx['_allValid'] = true;
    final executed = stateMachine.execute(
      model,
      transitionId: transitionId,
      actor: ZxActor.human,
      actorName: actorName,
      guardCtx: execCtx,
      approved: true,
    );
    return ExecutionOutcome(
      success: executed.allowed,
      status: executed.allowed ? 'executed' : 'denied',
      message: executed.allowed ? '已执行并留痕' : executed.reason,
      transition: executed,
      validation: vResult,
      traces: _lastTraces,
      aiFieldsWritten: 0,
      gate: verdict.gate,
    );
  }

  /// AI 在某状态下能走的路——编排层据此规划任务（清单外无通道）。
  List<TransitionRule> aiAvailablePaths() =>
      stateMachine.available(model.state, ZxActor.ai);

  /// 提交快照——冻结字段配置版本。
  Map<String, dynamic> createSnapshot() => model.snapshot();

  /// 导出业务数据。
  Map<String, dynamic> payload() => model.toPayload();
}
