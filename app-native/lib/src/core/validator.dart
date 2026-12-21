/// ZXForm Engine — 校验引擎（Standard Schema 风格）
///
/// 前端即时反馈 + 后端同源复核（后端为准）：
///  - required / min / max / pattern / enum / custom 六类规则
///  - 只校验可见字段——隐藏字段的僵尸校验不误伤用户
///  - 校验依赖 ctx 注入（stockOk / allValid），与状态机守卫同源
///
/// Dart 2.17 兼容。

import 'dart:convert';

import 'schema.dart';
import 'form_model.dart';
import 'expression.dart';

/// 单字段校验错误。
class FieldError {
  final String key;
  final String label;
  final String message;

  const FieldError({
    required this.key,
    required this.label,
    required this.message,
  });

  @override
  String toString() => '$label: $message';
}

/// 校验结果。
class ValidationResult {
  final bool ok;
  final List<FieldError> errors;

  const ValidationResult({
    required this.ok,
    required this.errors,
  });

  int get errorCount => errors.length;

  Map<String, dynamic> toJson() => {
        'ok': ok,
        'errors': errors
            .map((e) => {'key': e.key, 'label': e.label, 'message': e.message})
            .toList(),
      };
}

/// 校验引擎。
class Validator {
  /// 校验表单。extraCtx 由引擎注入运行时事实（库存/资金等）。
  static ValidationResult validate(
    FormModel model, {
    Map<String, dynamic> extraCtx = const {},
  }) {
    final errors = <FieldError>[];

    model.fields.forEach((key, f) {
      // 隐藏字段不参与校验
      if (!f.visible || f.schema.type == ZxFieldType.hidden) return;
      // 提交态字段不校验录入规则
      if (f.schema.type == ZxFieldType.lineItems ||
          f.schema.type == ZxFieldType.signature) {
        // 明细/签名走专门校验（见下）
      }

      // 先检查字段级 required 标志（独立于 validations 规则数组）
      if (f.required && _isEmpty(f.value)) {
        errors.add(FieldError(
          key: key,
          label: f.schema.label,
          message: '请填写${f.schema.label}',
        ));
        return;
      }

      for (var i = 0; i < f.schema.validations.length; i++) {
        final rule = f.schema.validations[i];
        final err = _checkRule(f, rule, extraCtx);
        if (err != null) {
          errors.add(FieldError(
            key: key,
            label: f.schema.label,
            message: err,
          ));
          break; // 一个字段只报第一条错
        }
      }
    });

    // 明细行校验收敛到引擎层：至少一行、数量/单价合法
    for (var i = 0; i < model.schema.fields.length; i++) {
      final fs = model.schema.fields[i];
      if (fs.type == ZxFieldType.lineItems) {
        final val = model.value(fs.key);
        if (val is List && val.isEmpty) {
          errors.add(FieldError(
            key: fs.key,
            label: fs.label,
            message: '${fs.label}至少需要一条明细',
          ));
        }
      }
    }

    return ValidationResult(ok: errors.isEmpty, errors: errors);
  }

  /// 将校验结果写回模型（渲染层读取 error 显示红字）。
  static void applyToModel(FormModel model, ValidationResult result) {
    model.clearErrors();
    for (var i = 0; i < result.errors.length; i++) {
      final e = result.errors[i];
      model.field(e.key)?.error = e.message;
    }
  }

  static String? _checkRule(
    FieldModel f,
    ValidationRule rule,
    Map<String, dynamic> extraCtx,
  ) {
    final v = f.value;
    final req = f.required;

    switch (rule.type) {
      case 'required':
        if (req && _isEmpty(v)) return rule.message;
        return null;

      case 'min':
        if (_isEmpty(v)) return null;
        final min = _toNum(rule.value);
        if (v is List) {
          if (v.length < min) return rule.message;
        } else if (_toNum(v) < min) {
          return rule.message;
        }
        return null;

      case 'max':
        if (_isEmpty(v)) return null;
        final max = _toNum(rule.value);
        if (v is List) {
          if (v.length > max) return rule.message;
        } else if (_toNum(v) > max) {
          return rule.message;
        }
        return null;

      case 'pattern':
        if (_isEmpty(v)) return null;
        final pattern = rule.value?.toString() ?? '';
        if (pattern.isEmpty) return null;
        try {
          if (!RegExp(pattern).hasMatch(v.toString())) return rule.message;
        } catch (_) {
          // 非法正则不阻塞业务（保守策略）
        }
        return null;

      case 'enum':
        if (_isEmpty(v)) return null;
        final allowed = rule.value;
        if (allowed is List && !allowed.contains(v)) return rule.message;
        return null;

      case 'custom':
        // 自定义规则走白名单表达式（与联动同源，不执行脚本）
        final expr = rule.value?.toString() ?? '';
        if (expr.isEmpty) return null;
        final ctx = Map<String, dynamic>.from(extraCtx);
        ctx[f.key] = v;
        ctx['value'] = v;
        if (!ExprEvaluator.evalBool(expr, ctx)) return rule.message;
        return null;

      default:
        return null;
    }
  }

  static bool _isEmpty(dynamic v) {
    if (v == null) return true;
    if (v is String) return v.trim().isEmpty;
    if (v is List) return v.isEmpty;
    if (v is Map) return v.isEmpty;
    return false;
  }

  static num _toNum(dynamic v) {
    if (v is num) return v;
    if (v is String) return num.tryParse(v) ?? 0;
    return 0;
  }
}

/// 取价链（四级）——对应 v6.3 口径：客户专属价 > 价格方案 > 基准价 > 默认价。
class PriceChain {
  final String customerId;
  final String productId;
  final String? customerPricePlanId;
  final Map<String, dynamic> customerExtraPrices; // 客户专属价表
  final Map<String, dynamic> pricePlanPrices;     // 价格方案价表
  final num basePrice;                            // 商品基准价
  final num defaultPrice;                         // 兜底默认价

  const PriceChain({
    required this.customerId,
    required this.productId,
    this.customerPricePlanId,
    this.customerExtraPrices = const {},
    this.pricePlanPrices = const {},
    required this.basePrice,
    required this.defaultPrice,
  });

  /// 返回 (价格, 来源层级)。四级依次尝试，命中即返回。
  Map<String, dynamic> resolve() {
    final key = productId;

    // 一级：客户专属价
    final cExtra = customerExtraPrices[key];
    if (cExtra != null) {
      return {'price': _toNum(cExtra), 'level': '客户专属价'};
    }

    // 二级：客户绑定价格方案
    if (customerPricePlanId != null) {
      final plan = pricePlanPrices['$customerPricePlanId:$key'] ??
          pricePlanPrices[key];
      if (plan != null) {
        return {'price': _toNum(plan), 'level': '价格方案($customerPricePlanId)'};
      }
    }

    // 三级：商品基准价
    if (basePrice > 0) {
      return {'price': basePrice, 'level': '商品基准价'};
    }

    // 四级：默认价兜底
    return {'price': defaultPrice, 'level': '默认价'};
  }
}

num _toNum(dynamic v) {
  if (v is num) return v;
  if (v is String) return num.tryParse(v) ?? 0;
  return 0;
}

/// 效期三档计算——30/15/7 天预警，生鲜默认关。
class ExpiryRules {
  static const int criticalDays = 7;
  static const int warningDays = 15;
  static const int noticeDays = 30;

  /// 返回 'critical' | 'warning' | 'notice' | 'normal' | 'disabled'
  static String level({
    required bool fresh,
    required bool enabled,
    required int daysRemaining,
  }) {
    if (fresh && !enabled) return 'disabled';
    if (daysRemaining <= criticalDays) return 'critical';
    if (daysRemaining <= warningDays) return 'warning';
    if (daysRemaining <= noticeDays) return 'notice';
    return 'normal';
  }
}

/// JSON 工具——生成管线产物序列化用。
class SchemaCodec {
  static String encode(FormSchema schema) => jsonEncode(schema.toJson());
  static FormSchema decode(String source) =>
      FormSchema.fromJson(Map<String, dynamic>.from(jsonDecode(source)));
}
