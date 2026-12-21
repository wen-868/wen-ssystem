/// ZXForm Engine — 联动引擎（依赖图 + 声明式规则）
///
/// 字段变化按依赖传播，不做图灵完备脚本：
///  - 构建字段依赖图（显式 dependsOn + 从表达式 $ref 自动提取）
///  - 拓扑排序，按序执行 visibility / required / compute / defaultValue
///  - compute 类型写入标记 computed，AI 不可覆盖、fill-if-empty 不回填
///
/// Dart 2.17 兼容。

import 'schema.dart';
import 'form_model.dart';
import 'expression.dart';

/// 一条联动规则的执行记录——确认卡展示"为什么这么填"用。
class LinkageTrace {
  final String ruleId;
  final String target;
  final String explain;
  final dynamic result;

  const LinkageTrace({
    required this.ruleId,
    required this.target,
    required this.explain,
    required this.result,
  });

  @override
  String toString() => '[$ruleId] $target = $result  // $explain';
}

/// 联动引擎。
class LinkageEngine {
  /// 执行全部联动规则，返回执行轨迹。
  ///
  /// 多轮迭代直到稳定（联动可能级联），上限 5 轮防环。
  List<LinkageTrace> run(FormModel model) {
    final traces = <LinkageTrace>[];
    final rules = _topoSort(model.schema.linkages);

    for (var round = 0; round < 5; round++) {
      var changed = false;

      for (var i = 0; i < rules.length; i++) {
        final rule = rules[i];
        final ctx = model.toEvalContext();

        switch (rule.type) {
          case ZxLinkageType.visibility:
            final visible = ExprEvaluator.evalBool(rule.expr, ctx);
            final f = model.field(rule.target);
            if (f != null && f.visible != visible) {
              f.setVisible(visible);
              changed = true;
              traces.add(LinkageTrace(
                ruleId: rule.id,
                target: rule.target,
                explain: rule.explain,
                result: visible ? '显示' : '隐藏',
              ));
            }
            break;

          case ZxLinkageType.required:
            final req = ExprEvaluator.evalBool(rule.expr, ctx);
            final f = model.field(rule.target);
            if (f != null && f.required != req) {
              f.setRequired(req);
              changed = true;
              traces.add(LinkageTrace(
                ruleId: rule.id,
                target: rule.target,
                explain: rule.explain,
                result: req ? '必填' : '选填',
              ));
            }
            break;

          case ZxLinkageType.compute:
            final val = ExprEvaluator.eval(rule.expr, ctx);
            final f = model.field(rule.target);
            // 计算值始终由引擎产出（金额/小计不允许人工或 AI 覆盖）
            if (f != null && val != null && _notEqual(f.value, val)) {
              f.setComputed(val);
              changed = true;
              traces.add(LinkageTrace(
                ruleId: rule.id,
                target: rule.target,
                explain: rule.explain,
                result: val,
              ));
            } else if (f != null && val != null && _notEqual(f.value, val) == false) {
              // 值相同也可能来源是 human/ai，计算字段强制夺回控制权
              if (f.source == ZxValueSource.human || f.source == ZxValueSource.ai) {
                f.setComputed(val);
              }
            }
            break;

          case ZxLinkageType.defaultValue:
            final val = ExprEvaluator.eval(rule.expr, ctx);
            final f = model.field(rule.target);
            if (f != null && f.isEmpty && val != null) {
              f.fillIfEmpty(val, source: ZxValueSource.defaulted);
              changed = true;
              traces.add(LinkageTrace(
                ruleId: rule.id,
                target: rule.target,
                explain: rule.explain,
                result: val,
              ));
            }
            break;
        }
      }

      if (!changed) break;
    }

    return traces;
  }

  /// 按依赖拓扑排序——被依赖的规则先执行。
  List<LinkageRule> _topoSort(List<LinkageRule> rules) {
    final result = <LinkageRule>[];
    final visited = <String>{};
    final visiting = <String>{}; // 环检测

    void visit(LinkageRule r) {
      if (visited.contains(r.id) || visiting.contains(r.id)) return;
      visiting.add(r.id);

      for (var i = 0; i < r.dependsOn.length; i++) {
        final depId = r.dependsOn[i];
        for (var j = 0; j < rules.length; j++) {
          if (rules[j].id == depId) visit(rules[j]);
        }
      }

      visiting.remove(r.id);
      visited.add(r.id);
      result.add(r);
    }

    for (var i = 0; i < rules.length; i++) {
      visit(rules[i]);
    }
    return result;
  }

  bool _notEqual(dynamic a, dynamic b) {
    if (a is num && b is num) return (a - b).abs() > 0.0001;
    return a != b;
  }

  /// 从表达式提取 $field 引用——用于调试依赖分析。
  static Set<String> extractRefs(String expr) {
    final refs = <String>{};
    for (var i = 0; i < expr.length; i++) {
      if (expr[i] == '\$') {
        final buf = StringBuffer();
        var j = i + 1;
        while (j < expr.length &&
            (expr[j].contains(RegExp(r'[A-Za-z0-9_]')) || expr[j] == '.')) {
          buf.write(expr[j]);
          j++;
        }
        if (buf.isNotEmpty) refs.add(buf.toString());
        i = j - 1;
      }
    }
    return refs;
  }
}
